//! A short-lived Apple radio owned by the game worker, created only by an
//! explicit Nearby or shared Resume action. The probe uses this same path.
mod native;
pub mod room;

use anyhow::{Context, Result, ensure};
use crossbeam_channel::{Receiver, bounded};
use dispatch2::{DispatchQueue, DispatchRetained};
use serde::{Serialize, de::DeserializeOwned};
use std::{
    collections::BTreeMap,
    io::{self, Read, Write},
    sync::atomic::Ordering,
    time::{Duration, Instant},
};

use crate::{
    framing::{self, Decoder},
    pairing::{self, Peer, Pin, Secret},
};
pub use native::Callback;
use native::{Discovery, Endpoint, Sink, Socket};
pub type Link = u64;

#[derive(Debug)]
pub enum Event<M> {
    Peers,
    Secured {
        link: Link,
        peer: Peer,
        pin: Pin,
        code: String,
        outgoing: bool,
    },
    Message(Link, M),
    Viability(Link, bool),
    Lost(Link, String),
    Problem(String),
}

struct Stream {
    socket: Socket,
    tls: rustls::Connection,
    outgoing: Option<Peer>,
    peer: Option<Peer>,
    decoder: Decoder,
    started: Instant,
    partial_since: Option<Instant>,
}

pub struct Radio {
    me: Peer,
    key: Secret,
    opponent: Option<Pin>,
    directory: BTreeMap<Peer, Endpoint>,
    discovery: Option<Discovery>,
    links: BTreeMap<Link, Stream>,
    next: Link,
    queue: DispatchRetained<DispatchQueue>,
    sink: Sink,
    inbox: Receiver<Callback>,
}

impl Radio {
    pub fn start(key: Secret, opponent: Option<Pin>) -> Result<Self> {
        let me = Peer::new(key.pin()?, opponent.is_some())?;
        let queue = DispatchQueue::new("org.minifish.aeroboard.nearby", None);
        let (tx, inbox) = bounded(128);
        let sink = Sink {
            tx,
            overflow: Default::default(),
        };
        let discovery = Some(Discovery::start(&me.name(), &queue, sink.clone())?);
        Ok(Self {
            me,
            key,
            opponent,
            directory: BTreeMap::new(),
            discovery,
            links: BTreeMap::new(),
            next: 0,
            queue,
            sink,
            inbox,
        })
    }

    pub fn me(&self) -> Peer {
        self.me
    }
    pub fn peers(&self) -> Vec<Peer> {
        self.directory.keys().copied().collect()
    }
    pub fn inbox(&self) -> &Receiver<Callback> {
        &self.inbox
    }

    pub fn dial(&mut self, peer: Peer) -> Result<Link> {
        let endpoint = self.directory.get(&peer).context("Player left Nearby")?;
        self.add(Socket::dial(endpoint)?, Some(peer))
    }

    fn add(&mut self, socket: Socket, outgoing: Option<Peer>) -> Result<Link> {
        ensure!(self.links.len() < 4, "Too many pending invitations");
        let tls = match outgoing {
            Some(peer) => pairing::client(&self.key, peer, self.opponent)?,
            None => pairing::server(&self.key, self.peers(), self.opponent)?,
        };
        self.next += 1;
        let id = self.next;
        socket.start(id, &self.queue, self.sink.clone());
        self.links.insert(
            id,
            Stream {
                socket,
                tls,
                outgoing,
                peer: None,
                decoder: Decoder::default(),
                started: Instant::now(),
                partial_since: None,
            },
        );
        Ok(id)
    }

    pub fn close(&mut self, link: Link) {
        self.links.remove(&link);
    }

    pub fn exclusive(&mut self, link: Link) {
        self.discovery = None;
        self.directory.clear();
        self.links.retain(|&id, _| id == link);
    }

    pub fn send(&mut self, id: Link, message: &impl Serialize) -> Result<()> {
        let stream = self.links.get_mut(&id).context("Disconnected")?;
        ensure!(stream.peer.is_some(), "Pairing unavailable");
        stream.tls.writer().write_all(&framing::encode(message)?)?;
        stream.flush(id, &self.sink)
    }

    pub fn expired(&mut self) -> Vec<Link> {
        let mut expired = Vec::new();
        self.links.retain(|&id, stream| {
            let timed_out = (stream.peer.is_none()
                && stream.started.elapsed() > Duration::from_secs(12))
                || stream
                    .partial_since
                    .is_some_and(|start| start.elapsed() > Duration::from_secs(10));
            if timed_out {
                expired.push(id);
            }
            !timed_out
        });
        expired
    }

    pub fn handle<M: DeserializeOwned>(&mut self, input: Callback) -> Result<Vec<Event<M>>> {
        ensure!(
            !self.sink.overflow.swap(false, Ordering::AcqRel),
            "Nearby is busy. Please reconnect."
        );
        let mut events = Vec::new();
        match input {
            Callback::Browse(name, endpoint) if self.discovery.is_some() => {
                let Some(peer) = Peer::parse(&name, self.opponent.is_some()) else {
                    return Ok(events);
                };
                if peer == self.me || self.opponent.is_some_and(|pin| !peer.matches(pin)) {
                    return Ok(events);
                }
                if let Some(ep) = endpoint {
                    if self.directory.len() < 64 || self.directory.contains_key(&peer) {
                        self.directory.insert(peer, ep);
                    }
                } else {
                    self.directory.remove(&peer);
                }
                events.push(Event::Peers);
            }
            Callback::Incoming(socket) if self.discovery.is_some() && self.links.len() < 4 => {
                self.add(socket, None)?;
            }
            Callback::Problem(message) if self.discovery.is_some() => {
                events.push(Event::Problem(message))
            }
            Callback::Ready(id) => {
                if let Some(stream) = self.links.get_mut(&id) {
                    stream.flush(id, &self.sink)?;
                    stream.socket.receive(id, self.sink.clone());
                }
            }
            // A new connection can initially have no route. Only signal
            // changes for authenticated streams that still belong to us.
            Callback::Viability(id, viable)
                if self.links.get(&id).is_some_and(|s| s.peer.is_some()) =>
            {
                events.push(Event::Viability(id, viable));
            }
            Callback::Data(id, bytes) => {
                if let Some(stream) = self.links.get_mut(&id) {
                    match stream.read(id, &bytes, &self.directory, &self.sink) {
                        Ok(received) => {
                            events = received;
                            stream.socket.receive(id, self.sink.clone());
                        }
                        Err(error) => {
                            self.close(id);
                            events.push(Event::Lost(id, error.to_string()));
                        }
                    }
                }
            }
            Callback::Closed(id, reason) if self.links.remove(&id).is_some() => {
                events.push(Event::Lost(id, reason));
            }
            _ => {}
        }
        Ok(events)
    }
}

impl Stream {
    fn flush(&mut self, id: Link, sink: &Sink) -> Result<()> {
        let mut records = Vec::new();
        while self.tls.wants_write() {
            self.tls.write_tls(&mut records)?;
        }
        if !records.is_empty() {
            self.socket.send(id, &records, sink.clone());
        }
        Ok(())
    }

    fn read<M: DeserializeOwned>(
        &mut self,
        id: Link,
        mut data: &[u8],
        peers: &BTreeMap<Peer, Endpoint>,
        sink: &Sink,
    ) -> Result<Vec<Event<M>>> {
        let mut events = Vec::new();
        while !data.is_empty() {
            ensure!(self.tls.read_tls(&mut data)? > 0, "TLS input stopped");
            let state = self.tls.process_new_packets()?;
            self.flush(id, sink)?;
            if !self.tls.is_handshaking() && self.peer.is_none() {
                let (pin, code) = pairing::authenticated(&self.tls)?;
                let peer = self
                    .outgoing
                    .or_else(|| peers.keys().find(|p| p.matches(pin)).copied())
                    .context("Peer left before pairing")?;
                self.peer = Some(peer);
                events.push(Event::Secured {
                    link: id,
                    peer,
                    pin,
                    code,
                    outgoing: self.outgoing.is_some(),
                });
            }
            let mut buf = [0; 4096];
            loop {
                match self.tls.reader().read(&mut buf) {
                    Ok(0) => break,
                    Ok(n) => {
                        let decoded = self.decoder.push::<M>(&buf[..n])?;
                        ensure!(events.len() + decoded.len() <= 128, "Too many messages");
                        events.extend(decoded.into_iter().map(|msg| Event::Message(id, msg)));
                        if self.decoder.partial() {
                            self.partial_since.get_or_insert_with(Instant::now);
                        } else {
                            self.partial_since = None;
                        }
                    }
                    Err(e) if e.kind() == io::ErrorKind::WouldBlock => break,
                    Err(e) => return Err(e.into()),
                }
            }
            ensure!(!state.peer_has_closed(), "Peer closed the session");
        }
        Ok(events)
    }
}
