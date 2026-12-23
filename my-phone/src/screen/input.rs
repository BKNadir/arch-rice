//! The channel of this computer's keys and pointer. Every press and release is counted; the phone gets
//! the counts that changed since the last ones it confirmed.

use std::collections::{BTreeMap, VecDeque};
use std::time::{Instant, SystemTime, UNIX_EPOCH};

use crate::Outcome;
use crate::direct::flow::Reader;
use crate::direct::frame;

const OLD_OFFER: u32 = 1;
const CONFIRMED: u32 = 3;
const OFFER: u32 = 5;
const CHOICE: u32 = 6;
const CHANGES: u32 = 7;

const OLDEST: u32 = 4;
/// The versions worth speaking, best first.
const VERSIONS: [u32; 3] = [8, 4, 3];
const FINGERS: u32 = 10;
/// States kept while the phone confirms none.
const UNCONFIRMED: usize = 512;

pub const LEFT: usize = 0;
pub const MIDDLE: usize = 1;
pub const RIGHT: usize = 2;

#[derive(Clone, Copy, Default, PartialEq)]
struct Mouse {
    buttons: [u8; 8],
    /// Across, down, then the wheel's two totals.
    place: [i32; 4],
}

#[derive(Clone, Copy, Default, PartialEq)]
struct Finger {
    place: [i32; 2],
    near: u8,
    down: u8,
}

/// Everything held and pointed at.
#[derive(Clone, PartialEq)]
pub struct Hands {
    mouse: Mouse,
    fingers: BTreeMap<u8, Finger>,
    keys: [u8; 256],
}

impl Default for Hands {
    fn default() -> Self {
        Self { mouse: Mouse::default(), fingers: BTreeMap::new(), keys: [0; 256] }
    }
}

/// An odd count is held.
fn hold(count: &mut u8, held: bool) {
    if (*count % 2 == 1) != held {
        *count = count.wrapping_add(1);
    }
}

impl Hands {
    pub fn point(&mut self, x: i32, y: i32) {
        self.mouse.place[0] = x;
        self.mouse.place[1] = y;
    }

    pub fn button(&mut self, button: usize, held: bool) {
        hold(&mut self.mouse.buttons[button], held);
    }

    pub fn wheel(&mut self, across: i32, up: i32) {
        self.mouse.place[2] = self.mouse.place[2].wrapping_add(across);
        self.mouse.place[3] = self.mouse.place[3].wrapping_add(up);
    }

    pub fn key(&mut self, key: u8, held: bool) {
        hold(&mut self.keys[usize::from(key)], held);
    }

    pub fn finger(&mut self, finger: u8, x: i32, y: i32, down: bool) {
        let finger = self.fingers.entry(finger).or_default();
        finger.place = [x, y];
        hold(&mut finger.near, down);
        hold(&mut finger.down, down);
    }

    /// Lets go of everything.
    pub fn release(&mut self) {
        self.mouse.buttons.iter_mut().chain(&mut self.keys).for_each(|count| hold(count, false));
        for finger in self.fingers.values_mut() {
            hold(&mut finger.near, false);
            hold(&mut finger.down, false);
        }
    }

    fn since(&self, known: &Self, version: u32) -> Vec<u8> {
        let fingers = self.fingers.iter().filter(|(id, finger)| known.fingers.get(id).copied().unwrap_or_default() != **finger);
        let fingers: Vec<(&u8, &Finger)> = fingers.collect();
        let mouse = self.mouse != known.mouse;
        let keys: Vec<u8> = (0..=255).filter(|key| self.keys[usize::from(*key)] != known.keys[usize::from(*key)]).collect();
        // First which devices changed: fingers, mice, gamepads, keyboards, then two later kinds.
        let mut out = vec![fingers.len() as u8];
        out.extend(fingers.iter().map(|(id, _)| **id));
        out.extend_from_slice(if mouse { &[1, 0] } else { &[0] });
        out.push(0);
        out.extend_from_slice(if keys.is_empty() { &[0] } else { &[1, 0] });
        if version >= 8 {
            out.extend_from_slice(&[0, 0]);
        }
        for (_, finger) in fingers {
            out.extend(finger.place.iter().flat_map(|value| value.to_le_bytes()));
            // No size, pressure or angle.
            out.extend_from_slice(&[finger.near, finger.down, 0]);
        }
        if mouse {
            out.extend_from_slice(&self.mouse.buttons);
            out.extend(self.mouse.place.iter().flat_map(|value| value.to_le_bytes()));
            if version >= 8 {
                out.extend_from_slice(&[0; 8]);
            }
        }
        if !keys.is_empty() {
            out.push(keys.len() as u8);
            keys.iter().for_each(|key| out.extend_from_slice(&[*key, self.keys[usize::from(*key)]]));
            out.extend_from_slice(&[0; 8]);
        }
        out
    }
}

pub struct Input {
    version: Option<u32>,
    /// The size of the phone's screen, as it said it at the start.
    pub size: Option<(u32, u32)>,
    pub hands: Hands,
    known: Hands,
    sent: VecDeque<(u32, Hands)>,
    next: u32,
    start: Instant,
}

impl Input {
    pub fn new() -> Self {
        let hands = Hands::default();
        Self { version: None, size: None, known: hands.clone(), hands, sent: VecDeque::new(), next: 0, start: Instant::now() }
    }

    /// Reads what the phone says; returns the reply when there is one.
    pub fn receive(&mut self, content: &[u8]) -> Outcome<Option<Vec<u8>>> {
        let mut reader = Reader(content);
        let (kind, length) = (reader.u32()?, reader.size()?);
        let mut body = Reader(reader.take(length)?);
        match kind {
            OFFER | OLD_OFFER => {
                let oldest = body.u32()?;
                let newest = if kind == OFFER { body.u32()? } else { oldest };
                let version = VERSIONS.into_iter().find(|version| (oldest..=newest).contains(version));
                let version = version.filter(|version| *version >= OLDEST).ok_or("the phone speaks another version of keys")?;
                self.size = Some((body.u32()?, body.u32()?));
                let fingers = body.u32()?.max(FINGERS);
                self.next = body.u32()?.wrapping_add(1);
                self.version = Some(version);
                let now = SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default();
                let start = now.saturating_sub(self.start.elapsed()).as_millis() as u64;
                let numbers = [OLDEST, version, fingers].map(u32::to_le_bytes);
                Ok(Some(frame(CHOICE, &[&numbers.concat(), &start.to_le_bytes()])))
            }
            CONFIRMED => {
                let number = body.u32()?;
                while let Some((_, hands)) = self.sent.pop_front_if(|(sent, _)| number.wrapping_sub(*sent) as i32 >= 0) {
                    self.known = hands;
                }
                Ok(None)
            }
            _ => Ok(None),
        }
    }

    /// What to tell the phone after a change of `hands`; nothing when it changed nothing.
    pub fn changes(&mut self) -> Option<Vec<u8>> {
        let version = self.version?;
        if self.sent.back().map_or(&self.known, |(_, hands)| hands) == &self.hands {
            return None;
        }
        let number = self.next;
        self.next = number.wrapping_add(1);
        let time = self.start.elapsed().as_micros() as u64;
        let changes = self.hands.since(&self.known, version);
        self.sent.push_back((number, self.hands.clone()));
        if self.sent.len() > UNCONFIRMED {
            self.sent.pop_front();
        }
        Some(frame(CHANGES, &[&number.to_le_bytes(), &time.to_le_bytes(), &changes]))
    }
}

/// The number USB gives a key, from the number Linux gives it.
pub fn usb_key(key: u32) -> Option<u8> {
    /// The keys from Linux's 1 to 88, in its order; 0 has none.
    const FIRST: [u8; 88] = [
        0x29, 0x1e, 0x1f, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x2d, 0x2e, 0x2a, 0x2b, 0x14, 0x1a, 0x08, 0x15,
        0x17, 0x1c, 0x18, 0x0c, 0x12, 0x13, 0x2f, 0x30, 0x28, 0xe0, 0x04, 0x16, 0x07, 0x09, 0x0a, 0x0b, 0x0d, 0x0e, 0x0f,
        0x33, 0x34, 0x35, 0xe1, 0x31, 0x1d, 0x1b, 0x06, 0x19, 0x05, 0x11, 0x10, 0x36, 0x37, 0x38, 0xe5, 0x55, 0xe2, 0x2c,
        0x39, 0x3a, 0x3b, 0x3c, 0x3d, 0x3e, 0x3f, 0x40, 0x41, 0x42, 0x43, 0x53, 0x47, 0x5f, 0x60, 0x61, 0x56, 0x5c, 0x5d,
        0x5e, 0x57, 0x59, 0x5a, 0x5b, 0x62, 0x63, 0, 0, 0x64, 0x44, 0x45,
    ];
    let usb = match key {
        1..=88 => FIRST[key as usize - 1],
        96 => 0x58,  // Enter of the number pad.
        97 => 0xe4,  // Right control.
        98 => 0x54,  // Slash of the number pad.
        99 => 0x46,  // Print screen.
        100 => 0xe6, // Right alt.
        102 => 0x4a, // Home.
        103 => 0x52,
        104 => 0x4b, // Page up.
        105 => 0x50,
        106 => 0x4f,
        107 => 0x4d, // End.
        108 => 0x51,
        109 => 0x4e, // Page down.
        110 => 0x49, // Insert.
        111 => 0x4c, // Delete.
        125 => 0xe3,
        126 => 0xe7,
        127 => 0x65, // Menu.
        _ => 0,
    };
    (usb != 0).then_some(usb)
}

/// The keys that stand for the phone's own buttons.
pub mod button {
    pub const BACK: u8 = 0x6e;
    pub const HOME: u8 = 0x6a;
    pub const RECENT: u8 = 0x6d;
}

#[cfg(test)]
mod tests {
    use super::*;

    fn numbers(values: &[u32]) -> Vec<u8> {
        values.iter().flat_map(|value| value.to_le_bytes()).collect()
    }

    fn agreed() -> Input {
        let mut input = Input::new();
        let reply = input.receive(&frame(OFFER, &[&numbers(&[3, 9, 1080, 2400, 10, 41])])).unwrap().unwrap();
        assert_eq!(reply[..20], numbers(&[CHOICE, 20, 4, 8, 10]));
        assert_eq!(input.size, Some((1080, 2400)));
        input
    }

    #[test]
    fn only_changes_the_phone_does_not_know_are_told() {
        let mut input = agreed();
        assert_eq!(input.changes(), None);
        input.hands.key(4, true);
        let first = input.changes().unwrap();
        assert_eq!(first[8..12], numbers(&[42]));
        assert_eq!(first[20..], [&[0, 0, 0, 1, 0, 0, 0, 1, 4, 1][..], &[0; 8]].concat());
        input.hands.key(4, true);
        assert_eq!(input.changes(), None);
        input.hands.key(4, false);
        assert_eq!(input.changes().unwrap()[27..30], [1, 4, 2]);
        input.receive(&frame(CONFIRMED, &[&numbers(&[43])])).unwrap();
        input.hands.point(5, 6);
        let third = input.changes().unwrap();
        assert_eq!(third[20..27], [0, 1, 0, 0, 0, 0, 0]);
        assert_eq!(third.len(), 27 + 8 + 16 + 8);
    }

    #[test]
    fn letting_go_leaves_nothing_held() {
        let mut hands = Hands::default();
        hands.key(4, true);
        hands.button(LEFT, true);
        hands.finger(3, 1, 1, true);
        hands.release();
        assert!(hands.keys.iter().chain(&hands.mouse.buttons).all(|count| count % 2 == 0));
        assert!(hands.fingers.values().all(|finger| finger.near % 2 == 0 && finger.down % 2 == 0));
    }

    #[test]
    fn keys_have_their_usb_number() {
        // A (30), Enter (28), Space (57), the key left of W on this keyboard (86), F12 (88), up (103).
        let keys = [30, 28, 57, 86, 88, 103, 54, 16, 53, 87].map(|key| usb_key(key).unwrap());
        assert_eq!(keys, [0x04, 0x28, 0x2c, 0x64, 0x45, 0x52, 0xe5, 0x14, 0x38, 0x44]);
        assert_eq!(usb_key(0).or(usb_key(500)).or(usb_key(84)), None);
    }
}
