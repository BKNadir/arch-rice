//! The channel of the phone's picture: agreeing on a format, and putting the pictures back together.

use std::collections::BTreeMap;
use std::time::{Duration, Instant};

use crate::Outcome;
use crate::direct::flow::Reader;

const VERSION: u32 = 6;
/// How long a whole picture waits for the ones before it. A lost piece sent again over Wi-Fi takes
/// up to 100 ms, and giving up costs more: nothing moves until the phone makes a whole picture.
const PATIENCE: Duration = Duration::from_millis(150);
const LARGEST: usize = 32 * 1024 * 1024;

const OFFER: u32 = 1;
const CHOICE: u32 = 2;
const CONTROL: u32 = 3;
const DATA: u32 = 4;

const DONE: u32 = 0x01;
const LOST: u32 = 0x02;
const QUEUE: u32 = 0x04;
const STOP: u32 = 0x08;
const START: u32 = 0x10;
const WHOLE_PICTURE: u32 = 0x20;
const SHOWN: u32 = 0x80;
const NEW_FORMAT: u32 = 0x200;
const NEW_RATE: u32 = 0x400;

const IS_WHOLE: u32 = 0x02;
const RGB: u32 = 3;

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Format {
    pub rate: u32,
    pub width: u32,
    pub height: u32,
    pub codec: u32,
}

impl Format {
    fn read(reader: &mut Reader) -> Outcome<Self> {
        let format = Self { rate: reader.u32()?, width: reader.u32()?, height: reader.u32()?, codec: reader.u32()? };
        if format.codec == RGB {
            reader.take(32)?;
        }
        Ok(format)
    }
}

/// The compressions this side can undo: H.264, H.265 and its 10-bit form.
fn known(codec: u32) -> bool {
    matches!(codec, 0 | 1 | 4)
}

struct Part {
    bytes: Vec<u8>,
    /// Where the pieces that came start and end.
    pieces: BTreeMap<usize, usize>,
    /// How many of the first bytes are not the picture.
    extra: usize,
    whole_picture: bool,
    complete: Option<Instant>,
}

/// A picture to decode.
#[derive(Debug, PartialEq)]
pub struct Shot {
    pub number: u32,
    pub data: Vec<u8>,
}

#[derive(Default)]
pub struct Picture {
    generation: u32,
    first: u32,
    next: u32,
    /// Nothing can be decoded before a picture that needs no other.
    started: bool,
    parts: BTreeMap<u32, Part>,
    pub format: Option<Format>,
    replies: Vec<Vec<u8>>,
    pub tally: Tally,
}

/// What happened since the last look, to know why a picture is not smooth.
#[derive(Debug, Default)]
pub struct Tally {
    pub whole: u32,
    pub bytes: usize,
    pub holes: u32,
    pub restarts: u32,
    /// The longest silence between two whole pictures.
    pub silence: Duration,
    last: Option<Instant>,
}

impl Tally {
    fn arrived(&mut self, bytes: usize, now: Instant) {
        self.whole += 1;
        self.bytes += bytes;
        self.silence = self.silence.max(self.last.map_or(Duration::ZERO, |last| now - last));
        self.last = Some(now);
    }

    /// Hands over the counts and starts again.
    pub fn take(&mut self) -> Self {
        let last = self.last;
        std::mem::replace(self, Self { last, ..Self::default() })
    }
}

/// How far `a` is after `b` on the wheel of numbers.
fn after(a: u32, b: u32) -> i32 {
    a.wrapping_sub(b) as i32
}

fn numbers(values: &[u32]) -> Vec<u8> {
    values.iter().flat_map(|value| value.to_le_bytes()).collect()
}

impl Picture {
    fn reply(&mut self, kind: u32, body: &[u8]) {
        let mut packet = numbers(&[kind, self.generation, body.len() as u32]);
        packet.extend_from_slice(body);
        self.replies.push(packet);
    }

    /// What to send to the phone.
    pub fn replies(&mut self) -> Vec<Vec<u8>> {
        std::mem::take(&mut self.replies)
    }

    pub fn stop(&mut self) {
        self.reply(CONTROL, &numbers(&[STOP]));
    }

    /// The decoder lost its way: only a picture that needs no other helps.
    pub fn start_over(&mut self) {
        self.started = false;
        self.tally.restarts += 1;
        self.reply(CONTROL, &numbers(&[WHOLE_PICTURE]));
    }

    pub fn shown(&mut self, number: u32, since_start: Duration) {
        let mut body = numbers(&[DONE | SHOWN, number]);
        body.extend_from_slice(&(since_start.as_micros() as u64).to_le_bytes());
        self.reply(CONTROL, &body);
    }

    pub fn receive(&mut self, content: &[u8], now: Instant) -> Outcome {
        let mut reader = Reader(content);
        let (kind, generation, length) = (reader.u32()?, reader.u32()?, reader.size()?);
        let mut body = Reader(reader.take(length)?);
        match after(generation, self.generation) {
            ..0 => return Ok(()),
            0 => {}
            1.. => {
                self.generation = generation;
                self.parts.clear();
            }
        }
        match kind {
            OFFER => self.choose(&mut body),
            CONTROL => {
                let flags = body.u32()?;
                if flags & (DONE | SHOWN) != 0 {
                    body.take(12)?;
                }
                if flags & QUEUE != 0 {
                    body.take(4)?;
                }
                if flags & LOST != 0 {
                    body.take(8)?;
                }
                if flags & NEW_RATE != 0 {
                    body.take(4)?;
                }
                if flags & NEW_FORMAT != 0 {
                    self.format = Some(Format::read(&mut body)?);
                }
                Ok(())
            }
            DATA => self.piece(&mut body, now),
            _ => Ok(()),
        }
    }

    fn choose(&mut self, body: &mut Reader) -> Outcome {
        let version = body.u32()?;
        if version != VERSION {
            return Err(format!("the phone speaks version {version} of the picture").into());
        }
        // The size and rate of its screen, and its time.
        body.take(20)?;
        let count = body.u32()?;
        let offers = (0..count).map(|_| Format::read(body)).collect::<Outcome<Vec<_>>>()?;
        let usable = offers.iter().filter(|format| known(format.codec) && format.width > 0 && format.height > 0);
        // The biggest and smoothest; H.264 when all else is equal, for it is the lightest.
        crate::direct::trace(|| format!("transfer: formats offered {offers:?}"));
        let best = usable.max_by_key(|format| (format.width * format.height, format.rate, std::cmp::Reverse(format.codec)));
        let format = best.copied().unwrap_or(Format { rate: 30, width: 1280, height: 720, codec: 0 });
        self.first = rand::random::<u32>() >> 1;
        self.reply(CHOICE, &numbers(&[self.first, format.rate, format.width, format.height, format.codec]));
        self.format = Some(format);
        self.next = self.first;
        self.started = false;
        self.parts.clear();
        self.reply(CONTROL, &numbers(&[START | WHOLE_PICTURE]));
        Ok(())
    }

    fn piece(&mut self, body: &mut Reader, now: Instant) -> Outcome {
        let (flags, number) = (body.u32()?, body.u32()?);
        body.take(8)?; // When it was taken.
        let (extra, size) = (body.size()?, body.size()?);
        body.take(4)?; // How many pieces there are.
        let (offset, extra_here, size_here) = (body.size()?, body.size()?, body.size()?);
        let here = body.take(extra_here.checked_add(size_here).ok_or("a piece too big")?)?;
        let total = extra.checked_add(size).filter(|total| *total <= LARGEST).ok_or("a picture too big")?;
        let end = offset.checked_add(here.len()).filter(|end| *end <= total).ok_or("a piece outside its picture")?;
        if self.format.is_none() || after(number, self.next) < 0 {
            return Ok(());
        }
        let part = self.parts.entry(number).or_insert_with(|| Part {
            bytes: vec![0; total],
            pieces: BTreeMap::new(),
            extra,
            whole_picture: false,
            complete: None,
        });
        if part.bytes.len() != total || part.complete.is_some() {
            return Ok(());
        }
        part.whole_picture |= flags & IS_WHOLE != 0;
        part.bytes[offset..end].copy_from_slice(here);
        let known_end = part.pieces.entry(offset).or_insert(end);
        *known_end = end.max(*known_end);
        let filled = part.pieces.iter().try_fold(0, |filled, (start, end)| (*start <= filled).then(|| filled.max(*end)));
        if filled == Some(total) {
            part.complete = Some(now);
            self.tally.arrived(total, now);
        }
        Ok(())
    }

    /// The next picture to decode, once it is whole and its turn has come.
    pub fn next(&mut self, now: Instant) -> Option<Shot> {
        loop {
            let (number, part) = self
                .parts
                .iter()
                .filter(|(_, part)| part.complete.is_some() && (self.started || part.whole_picture))
                .min_by_key(|(number, _)| after(**number, self.next))?;
            let (number, whole_picture) = (*number, part.whole_picture);
            let waited = part.complete.is_some_and(|then| now.duration_since(then) >= PATIENCE);
            if number != self.next && !whole_picture && !waited {
                return None;
            }
            if number != self.next && self.started {
                self.tally.holes += 1;
                self.reply(CONTROL, &numbers(&[LOST, self.next, number.wrapping_sub(1)]));
                if !whole_picture {
                    // What follows the hole would come out broken.
                    self.start_over();
                    self.forget_until(number.wrapping_add(1));
                    continue;
                }
            }
            let part = self.parts.remove(&number)?;
            self.forget_until(number.wrapping_add(1));
            self.started = true;
            return Some(Shot { number, data: part.bytes[part.extra..].to_vec() });
        }
    }

    /// Whether the very next picture is there already.
    pub fn is_ready(&self) -> bool {
        self.started && self.parts.get(&self.next).is_some_and(|part| part.complete.is_some())
    }

    fn forget_until(&mut self, next: u32) {
        self.next = next;
        self.parts.retain(|number, _| after(*number, next) >= 0);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn packet(kind: u32, body: &[u8]) -> Vec<u8> {
        [&numbers(&[kind, 0, body.len() as u32])[..], body].concat()
    }

    fn offer() -> Vec<u8> {
        let mut body = numbers(&[VERSION, 1080, 2400, 60]);
        body.extend_from_slice(&7u64.to_le_bytes());
        body.extend(numbers(&[2, 60, 720, 1600, 0, 60, 1080, 2400, 0]));
        packet(OFFER, &body)
    }

    fn piece(number: u32, flags: u32, total: u32, offset: u32, data: &[u8]) -> Vec<u8> {
        let mut body = numbers(&[flags, number]);
        body.extend_from_slice(&0u64.to_le_bytes());
        body.extend(numbers(&[0, total, 2, offset, 0, data.len() as u32]));
        body.extend_from_slice(data);
        packet(DATA, &body)
    }

    fn started(now: Instant) -> (Picture, u32) {
        let mut picture = Picture::default();
        picture.receive(&offer(), now).unwrap();
        let replies = picture.replies();
        assert_eq!(replies.len(), 2);
        assert_eq!(replies[0][16..], numbers(&[60, 1080, 2400, 0]));
        let first = picture.first;
        (picture, first)
    }

    #[test]
    fn pieces_in_any_order_make_a_picture() {
        let now = Instant::now();
        let (mut picture, first) = started(now);
        picture.receive(&piece(first, IS_WHOLE, 5, 3, b"de"), now).unwrap();
        assert_eq!(picture.next(now), None);
        picture.receive(&piece(first, IS_WHOLE, 5, 0, b"abc"), now).unwrap();
        picture.receive(&piece(first + 1, 0, 1, 0, b"f"), now).unwrap();
        assert_eq!(picture.next(now), Some(Shot { number: first, data: b"abcde".into() }));
        assert!(picture.is_ready());
        assert_eq!(picture.next(now).map(|shot| shot.number), Some(first + 1));
        assert!(!picture.is_ready());
        assert_eq!(picture.next(now), None);
    }

    #[test]
    fn a_hole_is_waited_for_then_reported() {
        let now = Instant::now();
        let (mut picture, first) = started(now);
        picture.receive(&piece(first, IS_WHOLE, 1, 0, b"a"), now).unwrap();
        assert!(picture.next(now).is_some());
        picture.receive(&piece(first + 2, 0, 1, 0, b"c"), now).unwrap();
        assert_eq!(picture.next(now), None);
        assert!(picture.replies().is_empty());
        assert_eq!(picture.next(now + PATIENCE), None);
        let replies = picture.replies();
        assert_eq!(replies[0], packet(CONTROL, &numbers(&[LOST, first + 1, first + 1])));
        assert_eq!(replies[1], packet(CONTROL, &numbers(&[WHOLE_PICTURE])));
        picture.receive(&piece(first + 3, 0, 1, 0, b"d"), now).unwrap();
        assert_eq!(picture.next(now + PATIENCE * 3), None);
        picture.receive(&piece(first + 4, IS_WHOLE, 1, 0, b"e"), now).unwrap();
        assert_eq!(picture.next(now).map(|shot| shot.number), Some(first + 4));
    }

    #[test]
    fn a_piece_outside_its_picture_is_refused() {
        let now = Instant::now();
        let (mut picture, first) = started(now);
        assert!(picture.receive(&piece(first, 0, 3, 2, b"xx"), now).is_err());
        assert!(picture.receive(&piece(first, 0, u32::MAX, 0, b"x"), now).is_err());
    }
}
