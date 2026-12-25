//! The direct line itself: UDP packets between this computer and the phone on the same network, carrying
//! numbered channels the phone creates.

use std::collections::{BTreeMap, VecDeque};
use std::io::{Read, Write};
use std::net::{Ipv4Addr, Ipv6Addr, SocketAddr, UdpSocket};
use std::os::fd::AsRawFd;
use std::os::unix::net::UnixStream;
use std::sync::mpsc::{self, Receiver, Sender};
use std::sync::{Arc, Condvar, Mutex, MutexGuard};
use std::time::{Duration, Instant};

use rustix::event::{PollFd, PollFlags, Timespec, poll};

use super::flow::{FIRST, Flow, LONGEST_HEADER, Reader};
use super::seal::{OVERHEAD, Packet, Seal, near};
use crate::Outcome;

/// Kinds of packets.
pub const CONTENT: u8 = 0x23;
/// Sound channels tell their steps by the packet's kind.
const CONTENT_END: u8 = CONTENT + 5;
const CONTROL: u8 = 0x61;
const GREETING: u8 = 0x64;
const ALIVE: u8 = 0x65;
const SIZE: u8 = 0x66;

/// Kinds of control packets.
const CREATE: u32 = 2;
const OPEN: u32 = 3;
const CLOSE: u32 = 4;

/// What a UDP packet carries on an ordinary network.
const LARGEST: usize = 1472 - OVERHEAD;
/// The most this side puts in a packet, whatever the phone would take.
const CAREFUL: usize = 1368;
const RETRY: Duration = Duration::from_millis(800);
const TRIES: u32 = 10;
/// Content waiting to leave before a sender has to wait.
const WAITING: usize = 512;
const ORDER: usize = 8;

#[derive(Debug, PartialEq)]
pub enum Event {
    /// The phone made a channel; the text says what for.
    Created(u32, String),
    /// Both sides opened it.
    Opened(u32),
    /// With the step its packet kind names, 0 for the channels that say it inside.
    Content(u32, u8, Vec<u8>),
    Closed(u32),
    /// The line is gone.
    Ended(String),
}

enum Outgoing {
    Content(u8, Vec<u8>),
    Control(u32),
}

/// The room for what arrives while this side is busy.
const BURST: usize = 4 * 1024 * 1024;

#[derive(Default)]
struct Waiting {
    /// In the order it leaves: a channel closes after its last content.
    content: VecDeque<(u32, Outgoing)>,
    size: usize,
    hang_up: bool,
    over: bool,
}

/// This side's handle on the line; hangs up when dropped.
pub struct Line {
    waiting: Arc<(Mutex<Waiting>, Condvar)>,
    wake: UnixStream,
}

/// The network card whose own network holds this address, from the kernel's main list of routes.
fn neighbour(routes: &str, phone: Ipv4Addr) -> Option<&str> {
    const UP: u32 = 1;
    // The kernel writes addresses as they lie in memory.
    let phone = u32::from_ne_bytes(phone.octets());
    let near = routes.lines().skip(1).filter_map(|line| {
        let fields: Vec<&str> = line.split_whitespace().collect();
        let hex = |index: usize| u32::from_str_radix(fields.get(index)?, 16).ok();
        let (network, gateway, flags, mask) = (hex(1)?, hex(2)?, hex(3)?, hex(7)?);
        let metric: u32 = fields.get(6)?.parse().ok()?;
        let holds = gateway == 0 && mask != 0 && flags & UP != 0 && phone & mask == network;
        holds.then_some((std::cmp::Reverse(mask.count_ones()), metric, *fields.first()?))
    });
    near.min().map(|(_, _, card)| card)
}

/// Keeps a socket on one network card, whatever the other routes say.
#[allow(unsafe_code)]
fn keep_on(socket: &UdpSocket, card: &str) -> Outcome {
    let length = libc::socklen_t::try_from(card.len())?;
    // SAFETY: the kernel reads `length` bytes of the name, which outlives the call.
    let done = unsafe {
        libc::setsockopt(socket.as_raw_fd(), libc::SOL_SOCKET, libc::SO_BINDTODEVICE, card.as_ptr().cast(), length)
    };
    if done == 0 { Ok(()) } else { Err(std::io::Error::last_os_error().into()) }
}

impl Line {
    /// Connects to the phone; returns once both sides are ready.
    ///
    /// A VPN may take over the route to the home network. Its packets are smaller: the phone's pictures
    /// would be lost in it, so a phone on the same network is reached directly first.
    pub fn connect(phone: SocketAddr, key: &[u8; 16], salt: &[u8; 14]) -> Outcome<(Self, Receiver<Event>)> {
        let routes = std::fs::read_to_string("/proc/net/route").unwrap_or_default();
        let card = if let SocketAddr::V4(phone) = phone { neighbour(&routes, *phone.ip()) } else { None };
        if let Some(card) = card {
            match Self::connect_on(Some(card), phone, key, salt) {
                Ok(line) => return Ok(line),
                Err(e) => super::trace(|| format!("no direct line on {card}: {e}")),
            }
        }
        Self::connect_on(None, phone, key, salt)
    }

    fn connect_on(card: Option<&str>, phone: SocketAddr, key: &[u8; 16], salt: &[u8; 14]) -> Outcome<(Self, Receiver<Event>)> {
        let any: SocketAddr = if phone.is_ipv4() { (Ipv4Addr::UNSPECIFIED, 0).into() } else { (Ipv6Addr::UNSPECIFIED, 0).into() };
        let socket = UdpSocket::bind(any)?;
        if let Some(card) = card {
            keep_on(&socket, card)?;
        }
        socket.connect(phone)?;
        socket.set_nonblocking(true)?;
        // A whole picture comes in one burst, far more than sockets hold by default.
        if let Err(e) = rustix::net::sockopt::set_socket_recv_buffer_size(&socket, BURST) {
            super::trace(|| format!("the socket stays small: {e}"));
        }
        let (wake, woken) = UnixStream::pair()?;
        wake.set_nonblocking(true)?;
        woken.set_nonblocking(true)?;
        let waiting = Arc::new((Mutex::new(Waiting::default()), Condvar::new()));
        let (events, receiver) = mpsc::channel();
        let (ready, is_ready) = mpsc::channel();
        let carrier = Carrier::new(socket, Seal::new(key, salt), woken, waiting.clone(), events);
        std::thread::spawn(move || carrier.run(&ready));
        is_ready.recv().map_err(|_| "the direct line broke")??;
        Ok((Self { waiting, wake }, receiver))
    }

    fn waiting(&self) -> MutexGuard<'_, Waiting> {
        self.waiting.0.lock().unwrap_or_else(std::sync::PoisonError::into_inner)
    }

    fn wake(&self) {
        // A full pipe wakes just as well.
        let _ = (&self.wake).write(&[1]);
    }

    /// The most content one packet takes.
    pub fn room(&self) -> usize {
        self.waiting().size
    }

    /// Queues content; waits while too much is waiting already.
    pub fn send(&self, channel: u32, content: Vec<u8>) -> Outcome {
        self.send_step(channel, 0, content)
    }

    pub fn send_step(&self, channel: u32, step: u8, content: Vec<u8>) -> Outcome {
        let mut waiting = self.waiting();
        while waiting.content.len() >= WAITING && !waiting.over {
            waiting = self.waiting.1.wait(waiting).unwrap_or_else(std::sync::PoisonError::into_inner);
        }
        if waiting.over {
            return Err("the direct line is closed".into());
        }
        waiting.content.push_back((channel, Outgoing::Content(step, content)));
        drop(waiting);
        self.wake();
        Ok(())
    }

    fn control(&self, channel: u32, control: u32) {
        self.waiting().content.push_back((channel, Outgoing::Control(control)));
        self.wake();
    }

    pub fn open(&self, channel: u32) {
        self.control(channel, OPEN);
    }

    pub fn close(&self, channel: u32) {
        self.control(channel, CLOSE);
    }

    pub fn is_over(&self) -> bool {
        self.waiting().over
    }

    pub fn hang_up(&self) {
        self.waiting().hang_up = true;
        self.wake();
    }
}

impl Drop for Line {
    fn drop(&mut self) {
        self.hang_up();
    }
}

/// Content that waits for what must come before it.
struct Held {
    number: u64,
    kind: u8,
    after: u64,
    body: Vec<u8>,
}

/// One channel: the order of its packets both ways.
#[derive(Default)]
struct Channel {
    opened: (bool, bool),
    sent: u64,
    highest: Option<u64>,
    /// The last sure packet delivered, and the last one that others may wait for.
    sure: Option<u64>,
    fence: Option<u64>,
    held: Vec<Held>,
}

impl Channel {
    /// The number of the next packet and its eight bytes in front.
    fn order(&mut self) -> (u16, [u8; ORDER]) {
        let number = self.sent;
        self.sent += 1;
        let mut order = [0; ORDER];
        order[0] = if number == 0 { 2 } else { 3 };
        order[2..].copy_from_slice(&number.saturating_sub(1).to_le_bytes()[..6]);
        (number as u16, order)
    }

    fn may_go(&self, held: &Held) -> bool {
        match held.kind {
            1 => self.fence.is_some_and(|fence| held.after <= fence),
            3 | 5 => self.sure.is_some_and(|sure| held.after <= sure),
            _ => true,
        }
    }

    /// Takes a packet; returns what can be delivered now, in order.
    fn take(&mut self, sequence: u16, body: &[u8]) -> Outcome<Vec<Vec<u8>>> {
        let mut reader = Reader(body);
        let kind = reader.number(2)? as u8;
        let after = reader.number(6)?;
        if kind > 5 {
            return Err("a packet of an unknown order".into());
        }
        let number = near(sequence.into(), self.highest.unwrap_or(0), 16);
        self.highest = self.highest.max(Some(number));
        let known = self.sure.is_some_and(|sure| number <= sure) || self.held.iter().any(|held| held.number == number);
        if kind >= 2 && known {
            return Ok(Vec::new());
        }
        self.held.push(Held { number, kind, after, body: reader.0.to_vec() });
        let mut out = Vec::new();
        while let Some(at) = self.held.iter().position(|held| self.may_go(held)) {
            let held = self.held.remove(at);
            if held.kind >= 2 {
                self.sure = self.sure.max(Some(held.number));
            }
            if held.kind >= 4 {
                self.fence = self.fence.max(Some(held.number));
            }
            out.push(held.body);
        }
        Ok(out)
    }
}

/// How far the two sides are.
enum Stage {
    /// Finding out how large packets may be.
    Sizing { burst: usize },
    Sized,
    /// Exchanging first numbers.
    Greeting { sent: Vec<Instant> },
    Greeted { sent: Vec<Instant>, theirs: u64, echoed: u16 },
    Ready(Box<Flow>),
}

struct Carrier {
    socket: UdpSocket,
    seal: Seal,
    woken: UnixStream,
    waiting: Arc<(Mutex<Waiting>, Condvar)>,
    events: Sender<Event>,
    stage: Stage,
    tries: u32,
    retry: Instant,
    /// The largest packet the phone sent.
    largest: usize,
    heard: Instant,
    patience: Duration,
    interval: Duration,
    /// Every so many beats, one is as large as a packet may be.
    large_beats: u64,
    beats: u64,
    beat: Instant,
    size: usize,
    leaving: Option<Instant>,
    channels: BTreeMap<u32, Channel>,
    /// Controls of channels not made yet.
    early: Vec<(u32, Vec<u8>)>,
}

impl Carrier {
    fn new(socket: UdpSocket, seal: Seal, woken: UnixStream, waiting: Arc<(Mutex<Waiting>, Condvar)>, events: Sender<Event>) -> Self {
        let now = Instant::now();
        Self {
            socket,
            seal,
            woken,
            waiting,
            events,
            stage: Stage::Sizing { burst: LARGEST },
            tries: 0,
            retry: now,
            largest: 0,
            heard: now,
            patience: Duration::from_secs(1),
            interval: Duration::from_millis(100),
            large_beats: 1,
            beats: 0,
            beat: now,
            size: 0,
            leaving: None,
            channels: BTreeMap::new(),
            early: Vec::new(),
        }
    }

    fn waiting(&self) -> MutexGuard<'_, Waiting> {
        self.waiting.0.lock().unwrap_or_else(std::sync::PoisonError::into_inner)
    }

    fn transmit(&mut self, packet: &Packet) -> Outcome {
        let datagram = self.seal.close(packet)?;
        // What does not leave counts as lost on the way.
        let _ = self.socket.send(&datagram);
        Ok(())
    }

    fn say(&mut self, kind: u8, body: Vec<u8>) -> Outcome {
        self.transmit(&Packet { kind, body, ..Packet::default() })
    }

    fn run(mut self, ready: &Sender<Outcome>) {
        let mut ready = Some(ready);
        let mut datagram = vec![0; 1 << 16];
        let reason = loop {
            match self.turn(&mut datagram) {
                Ok(true) => {}
                Ok(false) => break None,
                Err(e) => break Some(e),
            }
            if matches!(self.stage, Stage::Ready(_)) && let Some(ready) = ready.take() {
                let _ = ready.send(Ok(()));
            }
        };
        let mut bye = u32::MAX.to_le_bytes().to_vec();
        bye.extend_from_slice(&4u32.to_le_bytes());
        for _ in 0..3 {
            let _ = self.say(ALIVE, bye.clone());
        }
        {
            let mut waiting = self.waiting();
            waiting.over = true;
            waiting.content.clear();
        }
        self.waiting.1.notify_all();
        let reason = reason.map_or_else(|| "hung up".to_owned(), |e| e.to_string());
        if let Some(ready) = ready {
            let _ = ready.send(Err(reason.clone().into()));
        }
        let _ = self.events.send(Event::Ended(reason));
    }

    /// One round: receive, keep time, send, wait. False once this side hung up.
    fn turn(&mut self, datagram: &mut [u8]) -> Outcome<bool> {
        while let Ok(length) = self.socket.recv(datagram) {
            match self.seal.open(&mut datagram[..length]) {
                Ok(packet) => self.receive(packet)?,
                Err(e) => super::trace(|| format!("dropped: {e}")),
            }
        }
        let now = Instant::now();
        self.keep_time(now)?;
        let more = self.send(now)?;
        let busy = matches!(&self.stage, Stage::Ready(flow) if !flow.is_quiet());
        if self.waiting().hang_up {
            // The last words get a moment to arrive.
            let since = *self.leaving.get_or_insert(now);
            if (!busy && self.waiting().content.is_empty()) || now - since > Duration::from_secs(2) {
                return Ok(false);
            }
        }
        let wait = if more { 1 } else if busy { 4 } else { 40 };
        let wait = Timespec { tv_sec: 0, tv_nsec: wait * 1_000_000 };
        poll(&mut [PollFd::new(&self.socket, PollFlags::IN), PollFd::new(&self.woken, PollFlags::IN)], Some(&wait))?;
        let _ = (&self.woken).read(&mut [0; 256]);
        Ok(true)
    }

    fn keep_time(&mut self, now: Instant) -> Outcome {
        if !matches!(self.stage, Stage::Ready(_)) && now >= self.retry {
            if self.tries == TRIES {
                return Err("the phone does not answer on this network".into());
            }
            self.tries += 1;
            self.retry = now + RETRY;
            self.knock(now)?;
        }
        if matches!(self.stage, Stage::Sizing { .. } | Stage::Sized) {
            return Ok(());
        }
        if now - self.heard > self.patience {
            return Err("the phone left the network".into());
        }
        if now >= self.beat {
            self.beat = now + self.interval;
            self.beats += 1;
            let large = self.beats % self.large_beats == 0;
            self.alive(0, if large { self.size } else { 8 })?;
        }
        if let Stage::Ready(flow) = &mut self.stage {
            flow.check(now)?;
        }
        Ok(())
    }

    fn alive(&mut self, flags: u32, size: usize) -> Outcome {
        let mut body = (self.largest as u32).to_le_bytes().to_vec();
        body.extend_from_slice(&flags.to_le_bytes());
        body.resize(size.max(8), 0);
        self.say(ALIVE, body)
    }

    /// Says again what the phone has not answered.
    fn knock(&mut self, now: Instant) -> Outcome {
        match &mut self.stage {
            Stage::Sizing { burst } => {
                let largest = *burst;
                let sizes = if largest < 600 { vec![600] } else { (0..6).map(|step| largest - 16 * step).collect() };
                *burst = largest.saturating_sub(100);
                let last = sizes.len() - 1;
                for (index, size) in sizes.into_iter().enumerate() {
                    let mut body = vec![0; size];
                    body[0] = 1;
                    body[2] = u8::from(index == last);
                    self.say(SIZE, body)?;
                }
                Ok(())
            }
            Stage::Sized => self.sized(),
            Stage::Greeting { sent } => {
                let mut body = [0u16.to_le_bytes(), 3u16.to_le_bytes()].concat();
                body.push(14);
                body.extend_from_slice(&FIRST.to_le_bytes());
                body.extend_from_slice(&5u16.to_le_bytes());
                body.extend_from_slice(&(sent.len() as u16).to_le_bytes());
                sent.push(now);
                self.say(GREETING, body)
            }
            Stage::Greeted { sent, echoed, .. } => {
                let since = sent.get(usize::from(*echoed)).map_or(Duration::ZERO, |at| now - *at);
                let mut body = 1u16.to_le_bytes().to_vec();
                body.extend_from_slice(&(since.as_micros() as u32).to_le_bytes());
                body.extend_from_slice(&echoed.to_le_bytes());
                self.say(GREETING, body)
            }
            Stage::Ready(_) => Ok(()),
        }
    }

    fn sized(&mut self) -> Outcome {
        let mut body = 2u16.to_le_bytes().to_vec();
        body.extend_from_slice(&(self.largest as u16).to_le_bytes());
        self.say(SIZE, body)
    }

    fn enter(&mut self, now: Instant, stage: Stage) -> Outcome {
        self.stage = stage;
        self.tries = 1;
        self.retry = now + RETRY;
        self.knock(now)
    }

    fn receive(&mut self, packet: Packet) -> Outcome {
        let now = Instant::now();
        self.heard = now;
        self.largest = self.largest.max(packet.body.len());
        let mut reader = Reader(&packet.body);
        if packet.kind == SIZE {
            return match (reader.number(2)?, &self.stage) {
                (1, Stage::Sizing { .. }) => self.enter(now, Stage::Sized),
                (1, _) => self.sized(),
                (2, Stage::Sized) => {
                    let size = reader.number(2)? as usize;
                    self.size_known(now, size)
                }
                _ => Ok(()),
            };
        }
        match self.stage {
            Stage::Sizing { .. } => return Ok(()),
            Stage::Sized => self.size_known(now, self.largest)?,
            _ => {}
        }
        match packet.kind {
            ALIVE => return self.heartbeat(&packet.body),
            GREETING => {
                let step = reader.number(2)?;
                match &mut self.stage {
                    Stage::Greeting { sent } if step == 0 => {
                        reader.take(3)?;
                        let theirs = reader.number(8)?;
                        reader.take(2)?;
                        let echoed = reader.number(2)? as u16;
                        let sent = std::mem::take(sent);
                        return self.enter(now, Stage::Greeted { sent, theirs, echoed });
                    }
                    Stage::Greeted { theirs, .. } if step == 2 => self.stage = Stage::Ready(Box::new(Flow::new(now, *theirs))),
                    _ => {}
                }
                return Ok(());
            }
            _ => {}
        }
        if let Stage::Greeted { theirs, .. } = self.stage {
            self.stage = Stage::Ready(Box::new(Flow::new(now, theirs)));
        }
        let Stage::Ready(flow) = &mut self.stage else { return Ok(()) };
        // One strange packet does not end the line.
        let content = flow.receive(now, &packet.body).unwrap_or_else(|e| {
            super::trace(|| format!("dropped: {e}"));
            None
        });
        let Some(content) = content else { return Ok(()) };
        let result = match packet.kind {
            CONTROL => self.controlled(packet.channel, content),
            CONTENT..CONTENT_END => match self.channels.get_mut(&packet.channel) {
                Some(channel) => channel.take(packet.sequence, content).map(|bodies| {
                    for body in bodies {
                        let _ = self.events.send(Event::Content(packet.channel, packet.kind - CONTENT, body));
                    }
                }),
                None => Ok(()),
            },
            _ => Ok(()),
        };
        if let Err(e) = result {
            super::trace(|| format!("dropped: {e}"));
        }
        Ok(())
    }

    fn size_known(&mut self, now: Instant, size: usize) -> Outcome {
        self.size = size.clamp(600, CAREFUL);
        super::trace(|| format!("path open, packets of {}", self.size));
        self.waiting().size = self.size - LONGEST_HEADER - ORDER;
        self.beat = now;
        self.enter(now, Stage::Greeting { sent: Vec::new() })
    }

    fn heartbeat(&mut self, body: &[u8]) -> Outcome {
        let mut reader = Reader(body);
        let word = reader.u32()?;
        let flags = reader.u32()?;
        if word == u32::MAX || flags & 4 != 0 {
            return Err("the phone hung up".into());
        }
        if flags & 1 != 0 {
            self.interval = Duration::from_millis(reader.number(8)?.max(10));
            self.patience = Duration::from_millis(reader.number(8)?.max(500));
            let small = flags & 8 != 0;
            self.large_beats = if small { reader.number(4)?.max(1) } else { 1 };
            super::trace(|| format!("beats every {:?}, patience {:?}", self.interval, self.patience));
            self.alive(if small { 0x12 } else { 2 }, 8)?;
        }
        Ok(())
    }

    fn controlled(&mut self, id: u32, body: &[u8]) -> Outcome {
        let mut reader = Reader(body);
        let kind = reader.u32()?;
        if kind == CREATE {
            let length = reader.number(2)? as usize;
            let name = String::from_utf8_lossy(reader.take(length)?).into_owned();
            if self.channels.contains_key(&id) {
                return Ok(());
            }
            self.channels.insert(id, Channel::default());
            let _ = self.events.send(Event::Created(id, name));
            for (early, body) in std::mem::take(&mut self.early) {
                self.controlled(early, &body)?;
            }
            return Ok(());
        }
        let Some(channel) = self.channels.get_mut(&id) else {
            if self.early.len() < 64 {
                self.early.push((id, body.to_vec()));
            }
            return Ok(());
        };
        match kind {
            OPEN if !channel.opened.1 => {
                channel.opened.1 = true;
                if channel.opened.0 {
                    let _ = self.events.send(Event::Opened(id));
                }
            }
            CLOSE => {
                self.channels.remove(&id);
                let _ = self.events.send(Event::Closed(id));
            }
            _ => {}
        }
        Ok(())
    }

    fn next(&mut self) -> Option<Packet> {
        loop {
            let mut waiting = self.waiting.0.lock().unwrap_or_else(std::sync::PoisonError::into_inner);
            let (id, outgoing) = waiting.content.pop_front()?;
            self.waiting.1.notify_all();
            // What is for a channel closed meanwhile has nowhere to go.
            let Some(channel) = self.channels.get_mut(&id) else { continue };
            let (step, content) = match outgoing {
                Outgoing::Content(step, content) => (step, content),
                Outgoing::Control(control) => {
                    let mut body = control.to_le_bytes().to_vec();
                    body.extend_from_slice(&0u32.to_le_bytes());
                    if control == OPEN {
                        body.extend_from_slice(&1f64.to_le_bytes());
                        channel.opened.0 = true;
                        if channel.opened.1 {
                            let _ = self.events.send(Event::Opened(id));
                        }
                    } else {
                        self.channels.remove(&id);
                    }
                    return Some(Packet { kind: CONTROL, channel: id, sequence: 0, body });
                }
            };
            let (sequence, order) = channel.order();
            let mut body = order.to_vec();
            body.extend_from_slice(&content);
            return Some(Packet { kind: CONTENT + step, channel: id, sequence, body });
        }
    }

    /// Sends what may leave; true when more is waiting.
    fn send(&mut self, now: Instant) -> Outcome<bool> {
        for _ in 0..64 {
            let Stage::Ready(flow) = &mut self.stage else { return Ok(false) };
            if !flow.open() {
                break;
            }
            let packet = match flow.again(now) {
                Some(packet) => packet,
                None => {
                    let Some(packet) = self.next() else {
                        break;
                    };
                    let Stage::Ready(flow) = &mut self.stage else { return Ok(false) };
                    flow.send(now, packet)
                }
            };
            self.transmit(&packet)?;
        }
        let Stage::Ready(flow) = &mut self.stage else { return Ok(false) };
        let more = !flow.is_quiet() && flow.open() && !self.waiting.0.lock().is_ok_and(|waiting| waiting.content.is_empty());
        if let Some(packet) = flow.acknowledgement(now) {
            self.transmit(&packet)?;
        }
        Ok(more)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_phone_on_the_same_network_has_its_card() {
        let routes = "Iface\tDestination\tGateway\tFlags\tRefCnt\tUse\tMetric\tMask\tMTU\tWindow\tIRTT\n\
            wlan0\t00000000\t010200C0\t0003\t0\t0\t600\t00000000\t0\t0\t0\n\
            wlan0\t000200C0\t00000000\t0001\t0\t0\t600\t00FFFFFF\t0\t0\t0\n\
            eth0\t000200C0\t00000000\t0001\t0\t0\t100\t00FFFFFF\t0\t0\t0\n";
        assert_eq!(neighbour(routes, Ipv4Addr::new(192, 0, 2, 50)), Some("eth0"));
        assert_eq!(neighbour(routes, Ipv4Addr::new(198, 51, 100, 7)), None);
        assert_eq!(neighbour("", Ipv4Addr::new(192, 0, 2, 50)), None);
    }

    #[test]
    fn a_socket_can_be_kept_on_a_card() {
        let socket = UdpSocket::bind("127.0.0.1:0").unwrap();
        keep_on(&socket, "lo").unwrap();
        assert!(keep_on(&socket, "no-such-card").is_err());
    }

    #[test]
    fn sure_packets_come_in_order_and_once() {
        let (mut ours, mut theirs) = (Channel::default(), Channel::default());
        let mut packets: Vec<(u16, Vec<u8>)> = (0..4u8)
            .map(|byte| {
                let (sequence, order) = ours.order();
                (sequence, [&order[..], &[byte]].concat())
            })
            .collect();
        packets.swap(1, 3);
        packets.push(packets[0].clone());
        let out: Vec<Vec<u8>> = packets.iter().flat_map(|(sequence, body)| theirs.take(*sequence, body).unwrap()).collect();
        assert_eq!(out, [[0], [1], [2], [3]]);
    }
}
