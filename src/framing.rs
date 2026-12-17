//! TCP is a stream. Decode one bounded big-endian length and payload at a time.
use anyhow::{Result, ensure};
use serde::{Serialize, de::DeserializeOwned};

pub const MAX_FRAME: usize = 32 * 1024;

pub fn encode(message: &impl Serialize) -> Result<Vec<u8>> {
    let mut buf = vec![0; 4];
    serde_json::to_writer(&mut buf, message)?;
    let size = buf.len() - 4;
    ensure!(size <= MAX_FRAME, "Message too large");
    buf[..4].copy_from_slice(&(size as u32).to_be_bytes());
    Ok(buf)
}

#[derive(Default)]
pub struct Decoder {
    buffer: Vec<u8>,
}

impl Decoder {
    pub fn partial(&self) -> bool {
        !self.buffer.is_empty()
    }

    /// An error is fatal to this connection. Never resynchronize on untrusted data.
    pub fn push<T: DeserializeOwned>(&mut self, mut bytes: &[u8]) -> Result<Vec<T>> {
        let mut messages = Vec::new();
        while !bytes.is_empty() {
            if self.buffer.len() < 4 {
                self.take(&mut bytes, 4);
                if self.buffer.len() < 4 {
                    break;
                }
            }
            let len = u32::from_be_bytes(self.buffer[..4].try_into()?) as usize;
            ensure!((1..=MAX_FRAME).contains(&len), "Invalid frame length");
            self.take(&mut bytes, 4 + len);
            if self.buffer.len() == 4 + len {
                messages.push(serde_json::from_slice(&self.buffer[4..])?);
                self.buffer.clear();
            }
        }
        Ok(messages)
    }

    fn take(&mut self, bytes: &mut &[u8], total: usize) {
        let n = bytes.len().min(total - self.buffer.len());
        self.buffer.extend_from_slice(&bytes[..n]);
        *bytes = &bytes[n..];
    }
}
