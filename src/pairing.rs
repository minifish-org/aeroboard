//! TLS 1.3 with mutual RFC 7250 raw public keys. Discovery pins a provisional
//! key. Trust requires an in-person comparison of the RFC 9266 channel binding
//! or an exact match with a previously verified opponent's saved pin.
use std::sync::Arc;

use anyhow::{Context, Result, ensure};
use ring::{
    digest,
    rand::{SecureRandom, SystemRandom},
    signature::{ED25519, Ed25519KeyPair, KeyPair, UnparsedPublicKey},
};
use rustls::{
    ClientConfig, ClientConnection, Connection, DigitallySignedStruct, DistinguishedName, Error,
    ServerConfig, ServerConnection, SignatureScheme,
    client::{
        AlwaysResolvesClientRawPublicKeys,
        danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier},
    },
    crypto::{ring::sign::any_eddsa_type, verify_tls13_signature_with_raw_key},
    pki_types::{
        CertificateDer, PrivatePkcs8KeyDer, ServerName, SubjectPublicKeyInfoDer, UnixTime,
    },
    server::{
        AlwaysResolvesServerRawPublicKeys,
        danger::{ClientCertVerified, ClientCertVerifier},
    },
    sign::CertifiedKey,
    version::TLS13,
};
use serde::{Deserialize, Serialize};

// These short-lived local games use ring's classical key exchanges. The
// provider is deprecated in favor of larger hybrid post-quantum suites.
#[allow(deprecated)]
fn provider() -> rustls::crypto::CryptoProvider {
    rustls::crypto::ring::default_provider()
}

/// The Ed25519 public key authenticated by the TLS CertificateVerify.
pub type Pin = [u8; 32];

// RFC 8410 Ed25519 SubjectPublicKeyInfo. The whole DER value is checked
// independently by rustls when it verifies the handshake signature.
fn public_key(spki: &[u8]) -> Result<Pin, Error> {
    let prefix = [
        0x30, 0x2a, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x03, 0x21, 0x00,
    ];
    spki.strip_prefix(&prefix)
        .and_then(|raw| raw.try_into().ok())
        .ok_or_else(|| Error::General("Expected an Ed25519 public key".into()))
}

pub fn verify(pin: Pin, digest: &[u8; 32], signature: &str) -> Result<()> {
    let mut bytes = [0; 64];
    hex::decode_to_slice(signature, &mut bytes)?;
    UnparsedPublicKey::new(&ED25519, pin)
        .verify(digest, &bytes)
        .map_err(|_| anyhow::anyhow!("Invalid action signature"))
}

pub fn sha256(bytes: &[u8]) -> [u8; 32] {
    digest::digest(&digest::SHA256, bytes)
        .as_ref()
        .try_into()
        .expect("SHA-256 size")
}

pub fn random<const N: usize>() -> Result<[u8; N]> {
    let mut bytes = [0; N];
    SystemRandom::new()
        .fill(&mut bytes)
        .map_err(|_| anyhow::anyhow!("Random source unavailable"))?;
    Ok(bytes)
}

/// Only the local save may hold this key. It never appears in a wire message.
#[derive(Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(transparent)]
pub struct Secret(Vec<u8>);

impl Secret {
    pub fn generate() -> Result<Self> {
        let key = Ed25519KeyPair::generate_pkcs8(&SystemRandom::new())
            .map_err(|_| anyhow::anyhow!("Could not create a pairing key"))?;
        Ok(Self(key.as_ref().to_vec()))
    }

    fn certified(&self) -> Result<Arc<CertifiedKey>> {
        let signer = any_eddsa_type(&PrivatePkcs8KeyDer::from(self.0.as_slice()))?;
        let spki = signer.public_key().context("Missing public key")?.to_vec();
        Ok(Arc::new(CertifiedKey::new(
            vec![CertificateDer::from(spki)],
            signer,
        )))
    }

    fn pair(&self) -> Result<Ed25519KeyPair> {
        Ed25519KeyPair::from_pkcs8(&self.0).map_err(|_| anyhow::anyhow!("Invalid pairing key"))
    }

    pub fn pin(&self) -> Result<Pin> {
        Ok(self.pair()?.public_key().as_ref().try_into()?)
    }

    pub fn sign(&self, digest: &[u8; 32]) -> Result<String> {
        Ok(hex::encode(self.pair()?.sign(digest).as_ref()))
    }
}

/// DNS-SD instance name, rotated even when resuming with the same match key.
/// Salt and 160 bits of a hash fit comfortably in one DNS label.
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Debug)]
pub struct Peer {
    resume: bool,
    salt: [u8; 8],
    tag: [u8; 20],
}

impl Peer {
    pub fn new(pin: Pin, resume: bool) -> Result<Self> {
        Ok(Self::with_salt(pin, resume, random()?))
    }

    fn with_salt(pin: Pin, resume: bool, salt: [u8; 8]) -> Self {
        let hash = sha256(&[&[u8::from(resume)][..], &salt, &pin].concat());
        Self {
            resume,
            salt,
            tag: hash[..20].try_into().expect("tag size"),
        }
    }

    pub fn matches(self, pin: Pin) -> bool {
        self == Self::with_salt(pin, self.resume, self.salt)
    }

    pub fn name(self) -> String {
        format!(
            "{}-{}{}",
            if self.resume { "r1" } else { "p1" },
            hex::encode(self.salt),
            hex::encode(self.tag)
        )
    }

    pub fn parse(name: &str, resume: bool) -> Option<Self> {
        let label = name.strip_prefix(if resume { "r1-" } else { "p1-" })?;
        if label.len() != 56 || !label.is_ascii() {
            return None;
        }
        Some(Self {
            resume,
            salt: hex::decode(&label[..16]).ok()?.try_into().ok()?,
            tag: hex::decode(&label[16..]).ok()?.try_into().ok()?,
        })
    }

    pub fn label(self) -> String {
        let names = [
            "Swift", "Kite", "Crane", "Puffin", "Finch", "Robin", "Tern", "Swan",
        ];
        format!(
            "{} {}",
            names[usize::from(self.salt[0] % 8)],
            hex::encode_upper(&self.tag[..3])
        )
    }

    /// If both people invite at once, keep the connection dialed by the
    /// smaller full service ID. Short labels are never used for arbitration.
    pub fn prefers_outgoing(self, other: Peer) -> bool {
        self < other
    }
}

#[derive(Debug)]
struct Trust {
    allowed: Vec<Peer>,
    opponent: Option<Pin>,
}

impl Trust {
    fn check(&self, key: &CertificateDer<'_>, chain: &[CertificateDer<'_>]) -> Result<(), Error> {
        let pin = public_key(key)?;
        if !chain.is_empty()
            || self.opponent.is_some_and(|known| known != pin)
            || !self.allowed.iter().any(|peer| peer.matches(pin))
        {
            return Err(Error::General("Unrecognized peer key".into()));
        }
        Ok(())
    }
}

// Both roles require proof of possession from rustls/webpki. Only raw Ed25519
// keys are negotiated, so neither an X.509 chain nor TLS 1.2 is a fallback.
macro_rules! raw_signatures {
    () => {
        fn requires_raw_public_keys(&self) -> bool {
            true
        }
        fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
            vec![SignatureScheme::ED25519]
        }
        fn verify_tls12_signature(
            &self,
            _: &[u8],
            _: &CertificateDer<'_>,
            _: &DigitallySignedStruct,
        ) -> Result<HandshakeSignatureValid, Error> {
            Err(Error::General("TLS 1.3 required".into()))
        }
        fn verify_tls13_signature(
            &self,
            msg: &[u8],
            key: &CertificateDer<'_>,
            signature: &DigitallySignedStruct,
        ) -> Result<HandshakeSignatureValid, Error> {
            verify_tls13_signature_with_raw_key(
                msg,
                &SubjectPublicKeyInfoDer::from(key.as_ref()),
                signature,
                &provider().signature_verification_algorithms,
            )
        }
    };
}

impl ServerCertVerifier for Trust {
    raw_signatures!();
    fn verify_server_cert(
        &self,
        key: &CertificateDer<'_>,
        chain: &[CertificateDer<'_>],
        _: &ServerName<'_>,
        _: &[u8],
        _: UnixTime,
    ) -> Result<ServerCertVerified, Error> {
        self.check(key, chain)?;
        Ok(ServerCertVerified::assertion())
    }
}

impl ClientCertVerifier for Trust {
    raw_signatures!();
    fn root_hint_subjects(&self) -> &[DistinguishedName] {
        &[]
    }
    fn verify_client_cert(
        &self,
        key: &CertificateDer<'_>,
        chain: &[CertificateDer<'_>],
        _: UnixTime,
    ) -> Result<ClientCertVerified, Error> {
        self.check(key, chain)?;
        Ok(ClientCertVerified::assertion())
    }
}

pub fn client(key: &Secret, peer: Peer, opponent: Option<Pin>) -> Result<Connection> {
    let config = ClientConfig::builder_with_provider(Arc::new(provider()))
        .with_protocol_versions(&[&TLS13])?
        .dangerous()
        .with_custom_certificate_verifier(Arc::new(Trust {
            allowed: vec![peer],
            opponent,
        }))
        .with_client_cert_resolver(Arc::new(AlwaysResolvesClientRawPublicKeys::new(
            key.certified()?,
        )));
    Ok(ClientConnection::new(Arc::new(config), "aeroboard.local".try_into()?)?.into())
}

pub fn server(key: &Secret, allowed: Vec<Peer>, opponent: Option<Pin>) -> Result<Connection> {
    let config = ServerConfig::builder_with_provider(Arc::new(provider()))
        .with_protocol_versions(&[&TLS13])?
        .with_client_cert_verifier(Arc::new(Trust { allowed, opponent }))
        .with_cert_resolver(Arc::new(AlwaysResolvesServerRawPublicKeys::new(
            key.certified()?,
        )));
    Ok(ServerConnection::new(Arc::new(config))?.into())
}

pub fn authenticated(connection: &Connection) -> Result<(Pin, String)> {
    ensure!(!connection.is_handshaking(), "TLS handshake incomplete");
    let key = connection
        .peer_certificates()
        .and_then(|keys| keys.first())
        .context("Missing peer key")?;
    let binding =
        connection.export_keying_material([0u8; 32], b"EXPORTER-Channel-Binding", Some(&[]))?;
    Ok((
        public_key(key)?,
        format!(
            "{} {}",
            hex::encode_upper(&binding[..3]),
            hex::encode_upper(&binding[3..6])
        ),
    ))
}
