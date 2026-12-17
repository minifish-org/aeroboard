//! Single-Mac smoke test. Refuse to dial or accept any peer other than the
//! other instance generated here, even on a busy network.
#[cfg(target_os = "macos")]
fn main() -> anyhow::Result<()> {
    use aeroboard::{
        nearby::{Event, Radio},
        pairing::Secret,
    };
    use anyhow::{bail, ensure};
    use crossbeam_channel::select;
    use std::time::{Duration, Instant};
    let start = Instant::now();
    let mut radios = [
        Radio::start(Secret::generate()?, None)?,
        Radio::start(Secret::generate()?, None)?,
    ];
    let ids = [radios[0].me(), radios[1].me()];
    let mut links = [None; 2];
    let mut codes = [String::new(), String::new()];
    let mut invited = false;
    let mut dialed = false;
    while start.elapsed() < Duration::from_secs(25) {
        let (i, input) = select! {
            recv(radios[0].inbox()) -> cb => (0, cb?),
            recv(radios[1].inbox()) -> cb => (1, cb?),
            default(Duration::from_millis(500)) => continue,
        };
        for event in radios[i].handle::<String>(input)? {
            match event {
                Event::Peers
                    if !dialed
                        && radios[0].peers().contains(&ids[1])
                        && radios[1].peers().contains(&ids[0]) =>
                {
                    println!("{:?} Mutual Bonjour discovery", start.elapsed());
                    radios[0].dial(ids[1])?;
                    dialed = true;
                }
                Event::Secured {
                    link, peer, code, ..
                } => {
                    ensure!(peer == ids[1 - i], "Unexpected peer");
                    radios[i].exclusive(link);
                    links[i] = Some(link);
                    codes[i] = code;
                    if !invited && links.iter().all(Option::is_some) {
                        ensure!(codes[0] == codes[1], "Channel binding mismatch");
                        invited = true;
                        println!("{:?} Mutual TLS and matching codes", start.elapsed());
                        radios[0].send(links[0].unwrap(), &"invite")?;
                    }
                }
                Event::Message(link, msg) => {
                    println!("{:?} {} received {}", start.elapsed(), i, msg);
                    let reply = match (i, msg.as_str()) {
                        (1, "invite") => "accept",
                        (0, "accept") => "ping",
                        (1, "ping") => "pong",
                        (0, "pong") => return Ok(()),
                        _ => bail!("Unexpected probe data"),
                    };
                    radios[i].send(link, &reply)?;
                }
                Event::Problem(error) | Event::Lost(_, error) => bail!(error),
                _ => {}
            }
        }
    }
    bail!("Probe timed out")
}
#[cfg(not(target_os = "macos"))]
fn main() {
    eprintln!("This smoke test requires macOS.");
}
