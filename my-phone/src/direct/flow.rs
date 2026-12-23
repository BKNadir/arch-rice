//! Acknowledgements of the direct line: what arrived, what must be sent again, and how much may be under way.

use std::collections::{BTreeMap, BTreeSet, VecDeque};
use std::time::{Duration, Instant};

use super::seal::{Packet, near};
use crate::Outcome;

const ACK: u16 = 0x001;
const DATA: u16 = 0x004;
const ACK_LIST: u16 = 0x008;
const FORGOTTEN: u16 = 0x010;
const OVERHEAD: u16 = 0x040;
const ACK_DELAY: u16 = 0x100;
const EXTENSION: u16 = 0x200;

/// This side's first number.
pub const FIRST: u64 = 100;
/// The room this side announces, as a power of two.
const ROOM: u16 = 13;
const ATTEMPTS: u32 = 50;
/// Packets under way: at the start, and at most.
const START: f64 = 32.0;
const MOST: f64 = 2048.0;
/// How many acknowledgement bytes a header may hold.
const LIST: usize = 21;
pub const LONGEST_HEADER: usize = 47;

/// Little-endian fields read one after the other.
pub struct Reader<'a>(pub &'a [u8]);

impl<'a> Reader<'a> {
    pub fn take(&mut self, length: usize) -> Outcome<&'a [u8]> {
        let (taken, rest) = self.0.split_at_checked(length).ok_or("a packet is cut short")?;
        self.0 = rest;
        Ok(taken)
    }

    pub fn number(&mut self, length: usize) -> Outcome<u64> {
        Ok(self.take(length)?.iter().rev().fold(0, |value, byte| value << 8 | u64::from(*byte)))
    }

    pub fn u32(&mut self) -> Outcome<u32> {
        Ok(self.number(4)? as u32)
    }

    pub fn size(&mut self) -> Outcome<usize> {
        Ok(self.number(4)? as usize)
    }
}

/// What a header says, with numbers still cut to 16 bits.
#[derive(Debug, Default, PartialEq)]
struct Header {
    number: Option<u16>,
    /// Everything up to this one arrived.
    acked: Option<u16>,
    /// From this missing one on, what arrived.
    list: Option<(u16, Vec<bool>)>,
    /// The sender no longer waits for anything before this one.
    forgotten: Option<u16>,
}

fn read(bytes: &[u8]) -> Outcome<(Header, usize)> {
    let mut reader = Reader(bytes);
    let mut header = Header::default();
    let flags = reader.number(2)? as u16;
    if flags & ACK != 0 {
        header.acked = Some(reader.number(2)? as u16);
        reader.take(4)?;
        let gaps = reader.number(1)? & 0xf;
        reader.take(gaps as usize)?;
    }
    if flags & OVERHEAD != 0 {
        reader.take(1)?;
    }
    if flags & ACK_DELAY != 0 {
        reader.take(3)?;
    }
    if flags & FORGOTTEN != 0 {
        header.forgotten = Some(reader.number(2)? as u16);
    }
    if flags & DATA != 0 {
        header.number = Some(reader.number(2)? as u16);
    }
    if flags & ACK_LIST != 0 {
        let base = reader.number(2)? as u16;
        let length = reader.number(1)?;
        if length & 0x80 != 0 {
            reader.take(4)?;
        }
        let mut states = Vec::new();
        for byte in reader.take((length & 0x7f) as usize)? {
            if byte & 0x80 != 0 {
                states.extend(std::iter::repeat_n(byte & 0x40 != 0, usize::from(byte & 0x3f)));
            } else {
                states.extend((0..7).map(|bit| byte >> bit & 1 == 1));
            }
        }
        header.list = Some((base, states));
    }
    if flags & EXTENSION != 0 && flags & (ACK | ACK_LIST) != 0 {
        reader.take(8)?;
    }
    Ok((header, bytes.len() - reader.0.len()))
}

fn list(states: &[bool]) -> Vec<u8> {
    let mut out = Vec::new();
    let mut rest = states;
    while let Some(first) = rest.first().filter(|_| out.len() < LIST) {
        let same = rest.iter().take_while(|state| *state == first).count().min(63);
        let taken = if same >= 8 {
            out.push(0x80 | u8::from(*first) << 6 | same as u8);
            same
        } else {
            let taken = rest.len().min(7);
            out.push(rest[..taken].iter().enumerate().fold(0, |byte, (bit, state)| byte | u8::from(*state) << bit));
            taken
        };
        rest = &rest[taken..];
    }
    out
}

struct Sent {
    packet: Packet,
    attempts: u32,
    at: Instant,
}

pub struct Flow {
    start: Instant,
    // What arrives.
    /// The lowest number that has not arrived.
    next: u64,
    /// Those after it that have.
    early: BTreeSet<u64>,
    /// When the last number before `next` arrived.
    arrived: Instant,
    /// Numbers up to here were acknowledged.
    acked: u64,
    /// Numbers that came again: their acknowledgement was lost.
    again: Option<u64>,
    owed: u32,
    owed_since: Instant,
    urgent: bool,
    // What leaves.
    number: u64,
    under_way: BTreeMap<u64, Sent>,
    lost: VecDeque<Sent>,
    /// The phone holds everything before this one.
    floor: u64,
    round_trip: Option<Duration>,
    window: f64,
    /// Growth is fast until the first loss.
    calm: bool,
    slowed: Instant,
    room: usize,
    packets: u64,
}

impl Flow {
    pub fn new(now: Instant, first: u64) -> Self {
        Self {
            start: now,
            next: first,
            early: BTreeSet::new(),
            arrived: now,
            acked: first,
            again: None,
            owed: 0,
            owed_since: now,
            urgent: false,
            number: FIRST,
            under_way: BTreeMap::new(),
            lost: VecDeque::new(),
            floor: FIRST,
            round_trip: None,
            window: START,
            calm: true,
            slowed: now,
            room: 1 << 12,
            packets: 0,
        }
    }

    /// Reads the header of a packet; returns its content when it is new.
    pub fn receive<'a>(&mut self, now: Instant, bytes: &'a [u8]) -> Outcome<Option<&'a [u8]>> {
        let (header, length) = read(bytes)?;
        self.room = (1usize << (bytes[1] >> 4).min(14)) - 2;
        if let Some(forgotten) = header.forgotten {
            let forgotten = near(forgotten.into(), self.next, 16);
            if forgotten > self.next {
                self.next = forgotten;
                self.early = self.early.split_off(&forgotten);
                self.arrived = now;
                self.advance();
                self.urgent = true;
            }
        }
        let mut arrived = Vec::new();
        if let Some(acked) = header.acked {
            let acked = near(acked.into(), self.number, 16);
            arrived.extend(self.under_way.range(..=acked).map(|(number, _)| *number));
            self.floor = self.floor.max(acked + 1);
        }
        if let Some((base, states)) = header.list {
            let base = near(base.into(), self.number, 16);
            self.floor = self.floor.max(base);
            arrived.extend(states.iter().zip(base..).filter(|(state, _)| **state).map(|(_, number)| number));
        }
        self.confirm(now, &arrived);

        let content = Some(&bytes[length..]).filter(|content| !content.is_empty());
        let Some(number) = header.number else { return Ok(content) };
        let number = near(number.into(), self.next, 16);
        if self.owed == 0 {
            self.owed_since = now;
        }
        self.owed += 1;
        if number < self.next || self.early.contains(&number) {
            // An acknowledgement speaks for all before it too: one after a hole goes in the list.
            if number < self.next {
                self.again = Some(self.next - 1);
            }
            self.urgent = true;
            return Ok(None);
        }
        if number > self.next {
            self.early.insert(number);
            self.urgent = true;
        } else {
            self.next += 1;
            self.arrived = now;
            self.advance();
        }
        Ok(content)
    }

    fn advance(&mut self) {
        while self.early.remove(&self.next) {
            self.next += 1;
        }
    }

    fn confirm(&mut self, now: Instant, numbers: &[u64]) {
        for number in numbers {
            let Some(sent) = self.under_way.remove(number) else { continue };
            let sample = now - sent.at;
            self.round_trip = Some(self.round_trip.map_or(sample, |known| (known * 7 + sample) / 8));
            self.window = (self.window + if self.calm { 1.0 } else { 1.0 / self.window }).min(MOST);
        }
        // One well before a confirmed one will not come any more.
        let Some(highest) = numbers.iter().max() else { return };
        let gone: Vec<u64> = self.under_way.range(..highest.saturating_sub(3)).map(|(number, _)| *number).collect();
        self.lose(now, &gone);
    }

    fn lose(&mut self, now: Instant, numbers: &[u64]) {
        for number in numbers {
            if let Some(sent) = self.under_way.remove(number) {
                self.lost.push_back(sent);
            }
        }
        if !numbers.is_empty() && now - self.slowed > self.patience() {
            self.slowed = now;
            self.calm = false;
            self.window = (self.window * 0.7).max(8.0);
        }
    }

    fn patience(&self) -> Duration {
        self.round_trip.map_or(Duration::from_millis(500), |known| known * 2 + Duration::from_millis(40))
    }

    /// Whether nothing is under way or owed.
    pub fn is_quiet(&self) -> bool {
        self.under_way.is_empty() && self.lost.is_empty() && self.owed == 0
    }

    /// Whether another packet may leave.
    pub fn open(&self) -> bool {
        self.under_way.len() < self.room.min(self.window as usize)
    }

    /// Gives up on packets that got no answer; an error once one was tried too often.
    pub fn check(&mut self, now: Instant) -> Outcome {
        let patience = self.patience();
        let late: Vec<u64> = self
            .under_way
            .iter()
            .filter(|(_, sent)| now - sent.at > patience * sent.attempts.min(6))
            .map(|(number, _)| *number)
            .collect();
        if late.iter().any(|number| self.under_way[number].attempts >= ATTEMPTS) {
            return Err("the phone does not acknowledge what it is sent".into());
        }
        self.lose(now, &late);
        Ok(())
    }

    fn header(&mut self, now: Instant, number: Option<u64>) -> Vec<u8> {
        let mut flags = ROOM << 12;
        let mut fields = Vec::new();
        let stamp = |at: Instant| ((at - self.start).as_micros() as u64 >> 2 & 0xff_ffff).to_le_bytes();
        let delay = |at: Instant| (now - at).as_millis().min(255) as u8;
        let mut acknowledge = |number: u64| {
            flags |= ACK;
            fields.extend_from_slice(&(number as u16).to_le_bytes());
            fields.extend_from_slice(&stamp(self.arrived)[..3]);
            fields.extend_from_slice(&[delay(self.arrived), 0]);
        };
        let holes = !self.early.is_empty();
        let acks = self.next > self.acked;
        if acks {
            acknowledge(self.next - 1);
            self.acked = self.next;
        } else if let Some(again) = self.again.take() {
            acknowledge(again);
        }
        if self.packets % 16 == 0 {
            flags |= ACK_DELAY;
            fields.extend_from_slice(&[2, 10, 0]);
        }
        let lowest = self.under_way.keys().next().copied().unwrap_or(self.number);
        if lowest > self.floor {
            flags |= FORGOTTEN;
            fields.extend_from_slice(&(lowest as u16).to_le_bytes());
        }
        if let Some(number) = number {
            flags |= DATA;
            fields.extend_from_slice(&(number as u16).to_le_bytes());
        }
        // A header holds one kind of acknowledgement; the list follows in the next.
        let listed = holes && flags & ACK == 0;
        if let Some(last) = self.early.last().filter(|_| listed) {
            flags |= ACK_LIST;
            let states: Vec<bool> = (self.next..=*last).map(|number| self.early.contains(&number)).collect();
            let states = list(&states);
            fields.extend_from_slice(&(self.next as u16).to_le_bytes());
            fields.push(states.len() as u8);
            fields.extend_from_slice(&states);
        }
        self.urgent = self.again.is_some() || (holes && !listed);
        self.owed = 0;
        self.packets += 1;
        let mut out = flags.to_le_bytes().to_vec();
        out.extend_from_slice(&fields);
        out
    }

    fn launch(&mut self, now: Instant, mut sent: Sent) -> Packet {
        let number = self.number;
        let mut body = self.header(now, Some(number));
        self.number += 1;
        body.extend_from_slice(&sent.packet.body);
        let packet = Packet { body, ..sent.packet.clone() };
        sent.at = now;
        sent.attempts += 1;
        self.under_way.insert(number, sent);
        packet
    }

    /// The next lost packet, to send again.
    pub fn again(&mut self, now: Instant) -> Option<Packet> {
        self.lost.pop_front().map(|sent| self.launch(now, sent))
    }

    pub fn send(&mut self, now: Instant, packet: Packet) -> Packet {
        self.launch(now, Sent { packet, attempts: 0, at: now })
    }

    /// An acknowledgement on its own, when one is due.
    pub fn acknowledgement(&mut self, now: Instant) -> Option<Packet> {
        let due = self.urgent || self.owed >= 2 || (self.owed > 0 && now - self.owed_since >= Duration::from_millis(8));
        due.then(|| Packet { kind: super::line::CONTENT, body: self.header(now, None), ..Packet::default() })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn packet(byte: u8) -> Packet {
        Packet { kind: 0x23, body: vec![byte], ..Packet::default() }
    }

    #[test]
    fn a_list_tells_what_arrived() {
        let mut states = vec![false, true, true, false];
        states.extend([true; 70]);
        let mut bytes = ACK_LIST.to_le_bytes().to_vec();
        let coded = list(&states);
        bytes.extend_from_slice(&[5, 0, coded.len() as u8]);
        bytes.extend_from_slice(&coded);
        let (base, read) = read(&bytes).unwrap().0.list.unwrap();
        assert_eq!((base, &read[..states.len()]), (5, &states[..]));
    }

    fn everything_arrives(seed: u32) {
        let start = Instant::now();
        let (mut here, mut there) = (Flow::new(start, FIRST), Flow::new(start, FIRST));
        let mut arrived = Vec::new();
        let mut sent = 0;
        let mut dice = seed;
        // One packet in four is lost, both ways.
        let mut passes = move || {
            dice = dice.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
            dice >> 16 & 3 != 0
        };
        for step in 0..6000u32 {
            let now = start + Duration::from_millis(u64::from(step) * 2);
            here.check(now).unwrap();
            let out = if !here.open() {
                None
            } else if let Some(lost) = here.again(now) {
                Some(lost)
            } else if sent < 200 {
                sent += 1;
                Some(here.send(now, packet(sent)))
            } else {
                None
            };
            if let Some(out) = out.filter(|_| passes()) {
                arrived.extend(there.receive(now, &out.body).unwrap().map(|content| content[0]));
            }
            if let Some(answer) = there.acknowledgement(now).filter(|_| passes()) {
                here.receive(now, &answer.body).unwrap();
            }
        }
        assert!(here.is_quiet(), "seed {seed}");
        arrived.sort_unstable();
        // What came twice under two numbers is told apart by the channel above.
        arrived.dedup();
        assert_eq!(arrived, (1..=200).collect::<Vec<u8>>(), "seed {seed}");
    }

    #[test]
    fn everything_arrives_over_a_bad_line() {
        (0..300).for_each(everything_arrives);
    }
}
