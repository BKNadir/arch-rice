//! The covers of the songs, over Bluetooth: far better than the tiny ones of the notifications. The phone numbers the
//! cover of each song for whoever is connected to its picture service when the song starts.

use std::collections::HashMap;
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
    /// The music stays on the phone: what plays has to be asked for.
    pub away: bool,
}

/// The service that tells what a device offers, always at the same place.
const DIRECTORY: u16 = 1;
/// The pictures' service, in the phone's words.
const PICTURES: [u8; 16] = [0x71, 0x63, 0xdd, 0x54, 0x4a, 0x7e, 0x11, 0xe2, 0xb4, 0x7c, 0x00, 0x50, 0xc2, 0x49, 0x00, 0x48];
/// The remote control's service, always at the same place too.
const REMOTE: u16 = 23;
const PATIENCE: Duration = Duration::from_secs(8);
const BETWEEN_ATTEMPTS: Duration = Duration::from_secs(30);
/// How often the song is looked at while the music stays on the phone, and how often one song is asked for.
const PACE: Duration = Duration::from_millis(250);
const ASKS: u32 = 4;
/// How many covers are kept, for the songs that come back.
const KEPT: usize = 100;
const BEHIND: Duration = Duration::from_secs(1);
const AFTER_A_FAILURE: Duration = Duration::from_secs(4);
/// What the phone needs to notice a remote control.
const NOTICED: Duration = Duration::from_millis(300);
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
/// "Send it all without being asked for each part", and its acceptance.
const IN_ONE_GO: [u8; 2] = [0x97, 1];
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
        // The system only answers at once when the window is nearly full: a large one makes the phone wait 0.2 s each time.
        let window = 4u16.to_ne_bytes();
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

/// The question "what plays?" of a remote control: the title and the number of the cover.
const QUESTION: [u8; 30] = [
    0x00, 0x11, 0x0e, // first message, to the remote control's service
    0x01, 0x48, 0x00, 0x00, 0x19, 0x58, // a question, in the words of the Bluetooth group
    0x20, 0x00, 0x00, 0x11, // the song's details, whole, 17 bytes
    0, 0, 0, 0, 0, 0, 0, 0, 2, // of the song that plays, two of them
    0, 0, 0, 1, 0, 0, 0, 8,
];

/// The title and the cover's number in the phone's answer; nothing in its other messages.
fn details(message: &[u8]) -> Option<(Option<String>, Option<String>)> {
    // An answer to the first message, whole, that is not a refusal.
    if message.len() < 14 || message[0] != 0x02 || message[3] != 0x0c || message[9] != 0x20 || message[10] != 0 {
        return None;
    }
    let (mut title, mut handle, mut rest) = (None, None, &message[14..]);
    for _ in 0..message[13] {
        let size = usize::from(u16::from_be_bytes([*rest.get(6)?, *rest.get(7)?]));
        let value = Some(String::from_utf8_lossy(rest.get(8..8 + size)?).into_owned()).filter(|value| !value.is_empty());
        match rest[3] {
            1 => title = value,
            8 => handle = value,
            _ => {}
        }
        rest = &rest[8 + size..];
    }
    Some((title, handle))
}

/// The cover of the song with that title, asked for in one short exchange: a remote control that stays makes the phone
/// move its music here. The phone only numbers the covers for a pictures' line opened after the remote control's.
fn cover_from_afar(address: &str, service: u16, title: &str) -> Outcome<Option<Vec<u8>>> {
    let mut remote = dial(address, REMOTE, false)?;
    std::thread::sleep(NOTICED);
    let mut pictures = Pictures::open(address, service)?;
    remote.write_all(&QUESTION)?;
    let mut message = vec![0; 4096];
    // The phone has questions of its own meanwhile.
    for _ in 0..8 {
        let size = remote.read(&mut message)?;
        if size == 0 {
            break;
        }
        if let Some((found, handle)) = details(&message[..size]) {
            // The notification may be ahead of the player, or tell of another one.
            return match handle.filter(|_| found.is_some_and(|found| found.trim() == title)) {
                Some(handle) => pictures.cover(&handle),
                None => Ok(None),
            };
        }
    }
    Err("the phone did not tell what plays".into())
}

/// The title and the artist of what plays, as the notifications tell them.
fn playing(hub: &Hub) -> Option<(String, String)> {
    let players = hub.get("players");
    let first = players.as_array()?.first()?;
    let title = first["title"].as_str()?.trim();
    (!title.is_empty()).then(|| (title.to_owned(), first["artist"].as_str().unwrap_or_default().to_owned()))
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
    fn open(address: &str, service: u16) -> Outcome<Self> {
        let mut this = Self { line: dial(address, service, true)?, connection: Vec::new() };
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
        self.listen()
    }

    fn listen(&mut self) -> Outcome<(u8, Vec<u8>)> {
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
        let mut request = [self.connection.clone(), IN_ONE_GO.to_vec(), header(TYPE, b"x-bt/img-thm\0"), header(HANDLE, &handle)].concat();
        let (mut cover, mut in_one_go) = (Vec::new(), false);
        loop {
            let (code, reply) = if in_one_go { self.listen()? } else { self.ask(GET, &request)? };
            if ![OK, MORE].contains(&code) || cover.len() > TOO_BIG {
                return Ok(None);
            }
            for (name, part) in headers(&reply)? {
                if BODY.contains(&name) {
                    cover.extend(part);
                }
                in_one_go |= [&[name], part].concat() == IN_ONE_GO;
            }
            if code == OK {
                return Ok(Some(cover).filter(|cover| !cover.is_empty()));
            }
            request.clear();
        }
    }
}

/// The cover in a file of its own: another cover has another name, so that the interface sees it. The oldest ones go.
fn keep(folder: &Path, cover: &[u8]) -> Outcome<PathBuf> {
    let mut hasher = DefaultHasher::new();
    cover.hash(&mut hasher);
    let path = folder.join(format!("{:016x}", hasher.finish()));
    save_image(&path, cover)?;
    let mut files: Vec<_> = std::fs::read_dir(folder)?.flatten().filter_map(|file| Some((file.metadata().ok()?.modified().ok()?, file.path()))).collect();
    files.sort_by(|a, b| b.cmp(a));
    for (_, file) in files.into_iter().skip(KEPT).filter(|(_, file)| *file != path) {
        let _ = std::fs::remove_file(file);
    }
    Ok(path)
}

/// Stays connected to the pictures' service while the phone is there, and publishes the cover of each song.
pub fn follow(songs: &Receiver<Song>, hub: &Arc<Hub>, folder: &Path) {
    let (mut song, mut shown) = (Song::default(), Song::default());
    let mut pictures: Option<Pictures> = None;
    let mut tried: Option<Instant> = None;
    let mut asked = (Default::default(), 0);
    // While the music stays on the phone: the covers that came, by title and artist, and where the service is.
    let mut known: HashMap<(String, String), PathBuf> = HashMap::new();
    let (mut last, mut service) = (None, None);
    loop {
        match songs.recv_timeout(if song.away { PACE } else { BETWEEN_ATTEMPTS }) {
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
        if song.away {
            pictures = None;
            // Nothing plays or the song is the same: the phone is left alone.
            let Some(playing) = playing(hub).filter(|playing| !shown.away || last.as_ref() != Some(playing)) else { continue };
            if let Some(path) = known.get(&playing).filter(|path| path.exists()) {
                hub.set("cover", json!({ "title": playing.0, "image": path }));
                (shown, last) = (song.clone(), Some(playing));
                continue;
            }
            asked = if asked.0 == playing { (asked.0, asked.1 + 1) } else { (playing.clone(), 1) };
            if asked.1 > ASKS {
                continue;
            }
            // The service is looked for before all the rest, and once: the exchange has to be over before the phone
            // thinks of its music.
            let cover = service.map_or_else(|| find_service(address), Ok).and_then(|place| {
                service = Some(place);
                cover_from_afar(address, place, &playing.0)
            });
            match cover.and_then(|cover| cover.map(|cover| keep(folder, &cover)).transpose()) {
                Ok(Some(path)) => {
                    hub.set("cover", json!({ "title": playing.0, "image": path }));
                    known.insert(playing.clone(), path);
                    (shown, last) = (song.clone(), Some(playing));
                }
                // The player is a little behind the notification.
                Ok(None) => std::thread::sleep(BEHIND),
                Err(e) => {
                    eprintln!("my-phone: a cover did not come: {e}");
                    service = None;
                    std::thread::sleep(AFTER_A_FAILURE);
                }
            }
            continue;
        }
        if pictures.is_none() && tried.is_none_or(|at| at.elapsed() >= BETWEEN_ATTEMPTS) {
            tried = Some(Instant::now());
            pictures = find_service(address).and_then(|service| Pictures::open(address, service)).inspect_err(|e| eprintln!("my-phone: no covers over Bluetooth: {e}")).ok();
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
    fn the_song_is_read_in_the_answer_only() {
        let detail = |name: u8, value: &[u8]| [&[0, 0, 0, name, 0, 0x6a, 0, value.len() as u8][..], value].concat();
        let start = [0x02, 0x11, 0x0e, 0x0c, 0x48, 0x00, 0x00, 0x19, 0x58, 0x20, 0x00, 0x00, 0x1b, 2];
        let answer = [&start[..], &detail(1, b"Song"), &detail(8, b"0000012")].concat();
        assert_eq!(details(&answer), Some((Some("Song".into()), Some("0000012".into()))));
        assert_eq!(details(&answer[..answer.len() - 1]), None);
        assert_eq!(details(&QUESTION), None);
        assert_eq!(QUESTION[12] as usize, QUESTION.len() - 13);
        let untitled = [&start[..], &detail(1, b""), &detail(8, b"")].concat();
        assert_eq!(details(&untitled), Some((None, None)));
    }

    #[test]
    fn the_latest_covers_are_kept() {
        let folder = std::env::temp_dir().join(format!("my-phone-test-{}-artwork", std::process::id()));
        let last = (0..KEPT + 5).map(|n| keep(&folder, format!("cover {n}").as_bytes()).unwrap()).last().unwrap();
        assert!(last.exists());
        assert_eq!(std::fs::read_dir(&folder).unwrap().count(), KEPT);
        std::fs::remove_dir_all(&folder).unwrap();
    }

    #[test]
    fn headers_of_every_kind_are_read() {
        let message = [&[0xcb, 0, 0, 0, 1][..], &header(0x49, b"end"), &[0x97, 1]].concat();
        assert_eq!(headers(&message).unwrap(), [(0xcb, &[0, 0, 0, 1][..]), (0x49, b"end"), (0x97, &[1])]);
        assert!(headers(&[0x49, 0, 9, 1]).is_err());
        assert!(headers(&[0x49, 0, 0]).is_err());
    }
}
