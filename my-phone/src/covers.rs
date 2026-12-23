//! The covers of the songs, over Bluetooth: far better than the tiny ones of the notifications. The phone numbers the
//! cover of each song for whoever is connected to its picture service when the song starts.

use std::collections::hash_map::DefaultHasher;
use std::fs::File;
use std::hash::{Hash, Hasher};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::mpsc::{Receiver, RecvTimeoutError};
use std::time::{Duration, Instant};

use serde_json::{Value, json};

use crate::Outcome;
use crate::hub::Hub;
use crate::tables::save_image;

/// What plays, as far as covers go. The phone's address is only there while it is connected and has a player.
#[derive(Clone, Default, PartialEq)]
pub struct Song {
    pub address: Option<String>,
    pub title: Option<String>,
    pub handle: Option<String>,
}

/// The service that tells what a device offers, always at the same place.
const DIRECTORY: u16 = 1;
/// The pictures' service, in the phone's words.
const PICTURES: [u8; 16] = [0x71, 0x63, 0xdd, 0x54, 0x4a, 0x7e, 0x11, 0xe2, 0xb4, 0x7c, 0x00, 0x50, 0xc2, 0x49, 0x00, 0x48];
const PATIENCE: Duration = Duration::from_secs(8);
const BETWEEN_ATTEMPTS: Duration = Duration::from_secs(30);
/// No cover weighs that much.
const TOO_BIG: usize = 8 << 20;

// The parts of an exchange with the pictures' service (OBEX).
const CONNECT: u8 = 0x80;
const GET: u8 = 0x83;
const OK: u8 = 0xa0;
const MORE: u8 = 0x90;
const TARGET: u8 = 0x46;
const TYPE: u8 = 0x42;
const HANDLE: u8 = 0x30;
const CONNECTION: u8 = 0xcb;
const BODY: [u8; 2] = [0x48, 0x49];

/// A connection to a service of the phone (L2CAP). `reliable` as the pictures' service demands.
#[allow(unsafe_code)]
fn dial(address: &str, service: u16, reliable: bool) -> Outcome<File> {
    use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
    const L2CAP: i32 = 0;
    const LEVEL: i32 = 6;
    const OPTIONS: i32 = 1;
    let mut bytes = [0u8; 6];
    let mut parts = address.split(':').rev();
    for byte in &mut bytes {
        *byte = u8::from_str_radix(parts.next().ok_or("not a Bluetooth address")?, 16)?;
    }
    let check = |result: i32| if result < 0 { Err(std::io::Error::last_os_error()) } else { Ok(result) };
    // SAFETY: a plain system call; the descriptor is new and nobody else has it.
    let socket = unsafe { OwnedFd::from_raw_fd(check(libc::socket(libc::AF_BLUETOOTH, libc::SOCK_SEQPACKET | libc::SOCK_CLOEXEC, L2CAP))?) };
    let set = |level: i32, name: i32, value: &[u8]| {
        // SAFETY: the system reads `value.len()` bytes of `value`, which outlives the call.
        check(unsafe { libc::setsockopt(socket.as_raw_fd(), level, name, value.as_ptr().cast(), value.len() as u32) })
    };
    let time: Vec<u8> = [PATIENCE.as_secs().to_ne_bytes(), 0u64.to_ne_bytes()].concat();
    set(libc::SOL_SOCKET, libc::SO_RCVTIMEO, &time)?;
    set(libc::SOL_SOCKET, libc::SO_SNDTIMEO, &time)?;
    if reliable {
        // Sizes of the messages both ways, no expiry, retransmission, checksum, tries, window.
        let size = 4096u16.to_ne_bytes();
        let window = 63u16.to_ne_bytes();
        set(LEVEL, OPTIONS, &[size[0], size[1], size[0], size[1], 0xff, 0xff, 3, 1, 3, 0, window[0], window[1]])?;
    }
    let mut place = (libc::AF_BLUETOOTH as u16).to_ne_bytes().to_vec();
    place.extend(service.to_le_bytes());
    place.extend(bytes);
    place.extend([0; 4]);
    // SAFETY: `place` is a whole `sockaddr_l2`, and outlives the call.
    check(unsafe { libc::connect(socket.as_raw_fd(), place.as_ptr().cast(), place.len() as u32) })?;
    Ok(socket.into())
}

/// Finds where the pictures' service is in what the phone says of its remote control: beside the word for "pictures".
fn service_in(answer: &[u8]) -> Option<u16> {
    const OBEX: [u8; 5] = [0x35, 0x03, 0x19, 0x00, 0x08];
    let found = answer.windows(11).find(|part| part[..4] == [0x19, 0x01, 0x00, 0x09] && part[6..] == OBEX)?;
    Some(u16::from_be_bytes([found[4], found[5]]))
}

fn find_service(address: &str) -> Outcome<u16> {
    let mut line = dial(address, DIRECTORY, false)?;
    let (mut answer, mut next) = (Vec::new(), vec![0]);
    loop {
        // Everything (0 to ffff) about the remote control's target (110c), 1008 bytes at a time.
        let mut request = vec![0x35, 3, 0x19, 0x11, 0x0c, 0x03, 0xf0, 0x35, 5, 0x0a, 0, 0, 0xff, 0xff];
        request.extend(&next);
        line.write_all(&[&[6, 0, 1, 0, request.len() as u8][..], &request].concat())?;
        let mut reply = vec![0; 4096];
        let size = line.read(&mut reply)?;
        reply.truncate(size);
        let count = reply.get(5..7).map(|size| usize::from(u16::from_be_bytes([size[0], size[1]]))).ok_or("a message is cut short")?;
        answer.extend(reply.get(7..7 + count).ok_or("a message is cut short")?);
        next = reply[7 + count..].to_vec();
        if next.first().is_none_or(|more| *more == 0) || answer.len() > 1 << 16 {
            break;
        }
    }
    service_in(&answer).ok_or_else(|| "the phone has no covers over Bluetooth".into())
}

/// A header of a message: its name, and its content with the size in front.
fn header(name: u8, content: &[u8]) -> Vec<u8> {
    [&[name][..], &(content.len() as u16 + 3).to_be_bytes(), content].concat()
}

/// The headers of a message.
fn headers(mut bytes: &[u8]) -> Outcome<Vec<(u8, &[u8])>> {
    let mut found = Vec::new();
    while let Some(name) = bytes.first() {
        let (start, end) = match name >> 6 {
            0 | 1 => (3, bytes.get(1..3).map_or(0, |size| usize::from(u16::from_be_bytes([size[0], size[1]])))),
            2 => (1, 2),
            _ => (1, 5),
        };
        found.push((*name, bytes.get(start..end).ok_or("a message is cut short")?));
        bytes = &bytes[end..];
    }
    Ok(found)
}

struct Pictures {
    line: File,
    connection: Vec<u8>,
}

impl Pictures {
    fn open(address: &str) -> Outcome<Self> {
        let mut this = Self { line: dial(address, find_service(address)?, true)?, connection: Vec::new() };
        // Version 1.0, no flags, messages of 4096 bytes at most.
        let (code, reply) = this.ask(CONNECT, &[&[0x10, 0, 0x10, 0][..], &header(TARGET, &PICTURES)].concat())?;
        if code != OK {
            return Err("the phone refused to give covers".into());
        }
        let number = headers(reply.get(4..).ok_or("a message is cut short")?)?.into_iter().find(|(name, _)| *name == CONNECTION);
        this.connection = [&[CONNECTION], number.ok_or("a connection without a number")?.1].concat();
        Ok(this)
    }

    fn ask(&mut self, code: u8, content: &[u8]) -> Outcome<(u8, Vec<u8>)> {
        self.line.write_all(&[&[code][..], &(content.len() as u16 + 3).to_be_bytes(), content].concat())?;
        let mut reply = Vec::new();
        loop {
            let mut part = vec![0; 1 << 16];
            let size = self.line.read(&mut part)?;
            if size == 0 {
                return Err("the phone closed the line".into());
            }
            reply.extend(&part[..size]);
            if reply.len() >= 3 && reply.len() >= usize::from(u16::from_be_bytes([reply[1], reply[2]])) {
                return Ok((reply[0], reply.split_off(3)));
            }
        }
    }

    /// The cover with this number; none when the phone no longer has it.
    fn cover(&mut self, handle: &str) -> Outcome<Option<Vec<u8>>> {
        let handle: Vec<u8> = handle.encode_utf16().chain([0]).flat_map(u16::to_be_bytes).collect();
        let mut request = [self.connection.clone(), header(TYPE, b"x-bt/img-thm\0"), header(HANDLE, &handle)].concat();
        let mut cover = Vec::new();
        loop {
            let (code, reply) = self.ask(GET, &request)?;
            if ![OK, MORE].contains(&code) || cover.len() > TOO_BIG {
                return Ok(None);
            }
            for (_, part) in headers(&reply)?.into_iter().filter(|(name, _)| BODY.contains(name)) {
                cover.extend(part);
            }
            if code == OK {
                return Ok(Some(cover).filter(|cover| !cover.is_empty()));
            }
            request.clear();
        }
    }
}

/// The cover in a file of its own, alone in the folder: another cover has another name, so that the interface sees it.
fn keep(folder: &Path, cover: &[u8]) -> Outcome<PathBuf> {
    let mut hasher = DefaultHasher::new();
    cover.hash(&mut hasher);
    let path = folder.join(format!("{:016x}", hasher.finish()));
    save_image(&path, cover)?;
    for file in std::fs::read_dir(folder)?.flatten().map(|file| file.path()).filter(|file| *file != path) {
        let _ = std::fs::remove_file(file);
    }
    Ok(path)
}

/// Stays connected to the pictures' service while the phone is there, and publishes the cover of each song.
pub fn follow(songs: &Receiver<Song>, hub: &Arc<Hub>, folder: &Path) {
    let (mut song, mut shown) = (Song::default(), Song::default());
    let mut pictures: Option<Pictures> = None;
    let mut tried: Option<Instant> = None;
    loop {
        match songs.recv_timeout(BETWEEN_ATTEMPTS) {
            // Only the latest matters.
            Ok(new) => song = songs.try_iter().last().unwrap_or(new),
            Err(RecvTimeoutError::Timeout) => {}
            Err(RecvTimeoutError::Disconnected) => return,
        }
        let Some(address) = &song.address else {
            (pictures, tried, shown) = (None, None, Song::default());
            hub.set("cover", Value::Null);
            continue;
        };
        if pictures.is_none() && tried.is_none_or(|at| at.elapsed() >= BETWEEN_ATTEMPTS) {
            tried = Some(Instant::now());
            pictures = Pictures::open(address).inspect_err(|e| eprintln!("my-phone: no covers over Bluetooth: {e}")).ok();
        }
        let (Some(line), Some(handle)) = (&mut pictures, &song.handle) else { continue };
        if song == shown {
            continue;
        }
        match line.cover(handle).and_then(|cover| cover.map(|cover| keep(folder, &cover)).transpose()) {
            Ok(path) => {
                hub.set("cover", path.map_or(Value::Null, |path| json!({ "title": song.title, "image": path })));
                shown = song.clone();
            }
            Err(e) => {
                eprintln!("my-phone: a cover did not come: {e}");
                pictures = None;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_pictures_service_is_found_among_the_others() {
        let browsing = [0x35, 0x06, 0x19, 0x01, 0x00, 0x09, 0x00, 0x1b, 0x35, 0x06, 0x19, 0x00, 0x17, 0x09, 0x01, 0x04];
        let pictures = [0x35, 0x06, 0x19, 0x01, 0x00, 0x09, 0x10, 0x01, 0x35, 0x03, 0x19, 0x00, 0x08];
        assert_eq!(service_in(&[&browsing[..], &pictures].concat()), Some(0x1001));
        assert_eq!(service_in(&browsing), None);
    }

    #[test]
    fn headers_of_every_kind_are_read() {
        let message = [&[0xcb, 0, 0, 0, 1][..], &header(0x49, b"end"), &[0x97, 1]].concat();
        assert_eq!(headers(&message).unwrap(), [(0xcb, &[0, 0, 0, 1][..]), (0x49, b"end"), (0x97, &[1])]);
        assert!(headers(&[0x49, 0, 9, 1]).is_err());
        assert!(headers(&[0x49, 0, 0]).is_err());
    }
}
