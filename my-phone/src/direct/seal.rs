//! The encryption of the direct line: RTP packets sealed with AES-GCM, under a key the phone gives through
//! the relay.

use aes::cipher::{BlockEncrypt, KeyInit};
use aes_gcm::aead::AeadInPlace;
use aes_gcm::Aes128Gcm;

use crate::Outcome;

const HEADER: usize = 12;
const TAG: usize = 16;
/// What sealing adds to a packet: header, sequence number and tag.
pub const OVERHEAD: usize = HEADER + 2 + TAG;

/// A packet without its encryption.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct Packet {
    pub kind: u8,
    pub channel: u32,
    pub sequence: u16,
    pub body: Vec<u8>,
}

pub struct Seal {
    cipher: Aes128Gcm,
    salt: [u8; 12],
    sent: u64,
    /// The highest packet index opened, and which of the 64 up to it were.
    highest: Option<u64>,
    seen: u64,
}

/// The session's own secrets come out of the master key as an AES counter stream, one per purpose.
fn stream(key: &[u8; 16], salt: &[u8; 14], purpose: u8) -> [u8; 16] {
    let mut block = [0; 16];
    block[..14].copy_from_slice(salt);
    block[7] ^= purpose;
    let mut block = aes::Block::from(block);
    aes::Aes128::new(&(*key).into()).encrypt_block(&mut block);
    block.into()
}

impl Seal {
    pub fn new(key: &[u8; 16], salt: &[u8; 14]) -> Self {
        let mut session_salt = [0; 12];
        session_salt.copy_from_slice(&stream(key, salt, 2)[2..14]);
        let cipher = Aes128Gcm::new(&stream(key, salt, 0).into());
        Self { cipher, salt: session_salt, sent: 0, highest: None, seen: 0 }
    }

    fn nonce(&self, channel: u32, index: u64) -> [u8; 12] {
        let mut nonce = [0; 12];
        nonce[2..6].copy_from_slice(&channel.to_be_bytes());
        nonce[6..].copy_from_slice(&index.to_be_bytes()[2..]);
        nonce.iter_mut().zip(self.salt).for_each(|(byte, salt)| *byte ^= salt);
        nonce
    }

    pub fn close(&mut self, packet: &Packet) -> Outcome<Vec<u8>> {
        let index = self.sent;
        self.sent += 1;
        let mut out = Vec::with_capacity(packet.body.len() + OVERHEAD);
        out.extend_from_slice(&[0x80, packet.kind & 0x7f]);
        out.extend_from_slice(&(index as u16).to_be_bytes());
        out.extend_from_slice(&[0; 4]);
        out.extend_from_slice(&packet.channel.to_be_bytes());
        out.extend_from_slice(&packet.body);
        out.extend_from_slice(&packet.sequence.to_le_bytes());
        let nonce = self.nonce(packet.channel, index);
        let (header, body) = out.split_at_mut(HEADER);
        let tag = self.cipher.encrypt_in_place_detached(&nonce.into(), header, body);
        out.extend_from_slice(&tag.map_err(|_| "a packet could not be encrypted")?);
        Ok(out)
    }

    /// Opens a datagram; an error for one that is not the phone's or came before.
    pub fn open(&mut self, datagram: &mut [u8]) -> Outcome<Packet> {
        if datagram.len() < OVERHEAD || datagram[0] != 0x80 {
            return Err("not a packet of this line".into());
        }
        let channel = u32::from_be_bytes(datagram[8..12].try_into()?);
        let index = near(u64::from(u16::from_be_bytes([datagram[2], datagram[3]])), self.highest.unwrap_or(0), 16);
        let age = self.highest.and_then(|highest| highest.checked_sub(index));
        if age.is_some_and(|age| age >= 64 || self.seen >> age & 1 == 1) {
            return Err("a packet came twice".into());
        }
        let kind = datagram[1] & 0x7f;
        let nonce = self.nonce(channel, index);
        let (header, rest) = datagram.split_at_mut(HEADER);
        let (body, tag) = rest.split_at_mut(rest.len() - TAG);
        let tag = <[u8; TAG]>::try_from(&*tag)?;
        self.cipher
            .decrypt_in_place_detached(&nonce.into(), header, body, &tag.into())
            .map_err(|_| "a packet is not the phone's")?;
        match age {
            Some(age) => self.seen |= 1 << age,
            None => {
                let step = self.highest.map_or(64, |highest| index - highest);
                self.seen = self.seen.checked_shl(step.min(64) as u32).unwrap_or(0) | 1;
                self.highest = Some(index);
            }
        }
        let (body, sequence) = body.split_at(body.len() - 2);
        Ok(Packet { kind, channel, sequence: u16::from_le_bytes([sequence[0], sequence[1]]), body: body.to_vec() })
    }
}

/// The number closest to `reference` whose low `bits` bits are `low`.
pub fn near(low: u64, reference: u64, bits: u32) -> u64 {
    let turn = 1u64 << bits;
    let guess = (reference & !(turn - 1)) | low;
    if guess > reference + turn / 2 && guess >= turn {
        guess - turn
    } else if guess + turn / 2 < reference {
        guess + turn
    } else {
        guess
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keys_follow_the_standard() {
        // RFC 3711, appendix B.3.
        let key = [0xE1, 0xF9, 0x7A, 0x0D, 0x3E, 0x01, 0x8B, 0xE0, 0xD6, 0x4F, 0xA3, 0x2C, 0x06, 0xDE, 0x41, 0x39];
        let salt = [0x0E, 0xC6, 0x75, 0xAD, 0x49, 0x8A, 0xFE, 0xEB, 0xB6, 0x96, 0x0B, 0x3A, 0xAB, 0xE6];
        assert_eq!(stream(&key, &salt, 0)[..4], [0xC6, 0x1E, 0x7A, 0x93]);
        assert_eq!(stream(&key, &salt, 2)[..4], [0x30, 0xCB, 0xBC, 0x08]);
    }

    #[test]
    fn a_packet_opens_once_and_only_whole() {
        let (mut ours, mut theirs) = (Seal::new(&[1; 16], &[2; 14]), Seal::new(&[1; 16], &[2; 14]));
        let packet = Packet { kind: 0x23, channel: 7, sequence: 513, body: vec![1, 2, 3] };
        let first = ours.close(&packet).unwrap();
        let second = ours.close(&packet).unwrap();
        assert_eq!(theirs.open(&mut second.clone()).unwrap(), packet);
        assert_eq!(theirs.open(&mut first.clone()).unwrap(), packet);
        assert!(theirs.open(&mut second.clone()).is_err());
        let mut broken = ours.close(&packet).unwrap();
        broken[13] ^= 1;
        assert!(theirs.open(&mut broken).is_err());
    }

    #[test]
    fn numbers_are_found_across_a_turn() {
        assert_eq!(near(2, 0xFFFF, 16), 0x1_0002);
        assert_eq!(near(0xFFFF, 0x1_0002, 16), 0xFFFF);
        assert_eq!(near(0xFFFF, 3, 16), 0xFFFF);
    }
}
