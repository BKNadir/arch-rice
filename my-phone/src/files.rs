//! Files sent to the phone and received from it, over the direct line.

use std::collections::{HashMap, HashSet};
use std::fs::File;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::mpsc::{RecvTimeoutError, Sender};
use std::sync::{Arc, Mutex, PoisonError, Weak};
use std::time::{Duration, Instant};

use serde_json::{Value as Json, json};

use crate::Outcome;
use crate::direct::{Direct, Group, Item, Kind, end, trace};
use crate::features::Features;
use crate::hub::Hub;
use crate::companion::Stage;
use crate::link::{Link, Message};
use crate::proto::{self, Field};
use crate::relay::{guid, hex};
use crate::screen::drop::{Files, Told};

const TO_PHONE: &str = "fileShare_FDF73A34-0C30-4CC0-8165-87FC30DB1E35";
const FROM_PHONE: &str = "fileShare_2B0F3A34-0C30-4CC0-8165-87FC30DB1E35";
/// The phone asks this computer to fetch its files.
pub const OFFER: &str = "/fileshare_android2cdeh_phase1";
/// Where both sides say how the transfer goes.
const PROGRESS: &str = "/fileTransfer/platform";
const NAMED_STREAMS: u64 = 1;
const FILES_PERMISSION: u64 = 2;

/// What a file is up to.
const NOT_STARTED: u64 = 1;
const RUNNING: u64 = 2;
const COMPLETED: u64 = 3;

/// How long the phone may take to get ready.
const READY: Duration = Duration::from_secs(30);
/// How long the phone's screen may take to open, its owner included.
const OPENING: Duration = Duration::from_secs(100);
/// How long a transfer may stay without a word from the phone.
const SILENCE: Duration = Duration::from_secs(120);

/// The direct line, shared by what uses it at the same time.
#[derive(Default)]
pub struct Lines {
    current: Mutex<Weak<Direct>>,
    /// Gets what the phone says about a line being opened.
    inbox: Mutex<Option<Sender<proto::Message>>>,
    /// The transfer under way stops when this is set.
    cancelled: AtomicBool,
    busy: AtomicBool,
}

#[derive(Debug, Clone, PartialEq)]
struct Entry {
    id: String,
    name: String,
    size: u64,
    state: u64,
}

/// A word on the transfer.
#[derive(Debug, PartialEq)]
struct Word {
    transfer: String,
    what: String,
    files: Vec<Entry>,
}

impl Word {
    fn encode(&self, sender: &str, received: u64, together: bool) -> Vec<u8> {
        let message = proto::Message::default().text(1, &self.transfer).text(2, &self.what).text(3, sender).number(4, received);
        let message = self.files.iter().fold(message, |message, file| {
            let file = proto::Message::default().text(1, &file.id).text(2, &file.name).number(3, file.size).number(5, file.state);
            message.message(5, &file)
        });
        message.number(7, 1).number(8, u64::from(together)).encode()
    }

    fn decode(bytes: &[u8]) -> Outcome<Self> {
        let message = proto::Message::decode(bytes)?;
        let mut files = Vec::new();
        for field in message.all(5) {
            let Field::Bytes(bytes) = field else { continue };
            let file = proto::Message::decode(bytes)?;
            files.push(Entry {
                id: file.get_text(1).unwrap_or_default(),
                name: file.get_text(2).unwrap_or_default(),
                size: file.get_number(3),
                state: file.get_number(5),
            });
        }
        Ok(Self { transfer: message.get_text(1).unwrap_or_default(), what: message.get_text(2).unwrap_or_default(), files })
    }
}

/// The list of streams one side is about to send.
fn manifest(files: &[Entry], named: bool) -> Vec<u8> {
    let trail = proto::Message::default().text(1, &hex(16)).text(3, &hex(8));
    let list = files.iter().fold(proto::Message::default(), |list, file| {
        let mut entry = proto::Message::default().text(1, &file.id).number(2, file.size);
        if named {
            entry = entry.message(3, &proto::Message::default().text(1, "fileShareDetailItemFileName").text(2, &file.name));
        }
        list.message(1, &proto::Message::default().text(1, &file.id).message(2, &entry))
    });
    list.message(2, &trail).encode()
}

/// A name safe to create in a folder.
fn safe(name: &str) -> String {
    let name: String = name.chars().map(|letter| if letter == '/' || letter.is_control() { '_' } else { letter }).collect();
    let name = name.trim().trim_start_matches('.');
    // The phone may name it as long as it likes; folders take 255 bytes.
    let mut end = name.len().min(200);
    while !name.is_char_boundary(end) {
        end -= 1;
    }
    if name.is_empty() { "file".into() } else { name[..end].into() }
}

/// Creates a file under a name nothing has yet.
fn create(folder: &Path, name: &str) -> Outcome<(PathBuf, File)> {
    let name = safe(name);
    let (stem, end) = name.rfind('.').filter(|at| *at > 0).map_or((name.as_str(), ""), |at| name.split_at(at));
    for number in 0..10_000 {
        let path = folder.join(if number == 0 { name.clone() } else { format!("{stem} ({number}){end}") });
        match File::options().write(true).create_new(true).open(&path) {
            Ok(file) => return Ok((path, file)),
            Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {}
            Err(e) => return Err(e.into()),
        }
    }
    Err("the folder is full of files of this name".into())
}

fn downloads() -> Outcome<PathBuf> {
    let known = std::process::Command::new("xdg-user-dir").arg("DOWNLOAD").output().ok();
    let known = known.and_then(|output| String::from_utf8(output.stdout).ok()).map(|path| PathBuf::from(path.trim()));
    let folder = match known.filter(|path| path.is_absolute()) {
        Some(folder) => folder,
        None => PathBuf::from(std::env::var_os("HOME").ok_or("HOME is not set")?).join("Downloads"),
    };
    std::fs::create_dir_all(&folder)?;
    Ok(folder)
}

/// Copies a file to the downloads, beside those of the same name; returns the copy.
pub fn keep(path: &Path) -> Outcome<PathBuf> {
    let mut from = File::open(path)?;
    let (kept, mut to) = create(&downloads()?, &path.file_name().ok_or("the file has no name")?.to_string_lossy())?;
    if let Err(e) = std::io::copy(&mut from, &mut to) {
        // Half a file, made just now.
        let _ = std::fs::remove_file(&kept);
        return Err(e.into());
    }
    Ok(kept)
}

/// The kind of resource that file sharing is to the phone.
const FILE_SHARE: u64 = 9;

/// The transfer as the interface shows it.
struct Shown<'a> {
    hub: &'a Hub,
    sending: bool,
    names: Vec<String>,
    total: u64,
    done: AtomicU64,
    last: Mutex<Option<Instant>>,
}

impl<'a> Shown<'a> {
    fn new(hub: &'a Hub, sending: bool, files: &[Entry]) -> Self {
        let names = files.iter().map(|file| file.name.clone()).collect();
        let total = files.iter().map(|file| file.size).sum();
        let shown = Self { hub, sending, names, total, done: AtomicU64::new(0), last: Mutex::new(None) };
        shown.publish("running", json!({}));
        shown
    }

    fn publish(&self, state: &str, more: Json) {
        let mut value = json!({
            "state": state, "sending": self.sending, "names": self.names, "total": self.total,
            "done": self.done.load(Ordering::Relaxed),
        });
        if let (Some(value), Json::Object(more)) = (value.as_object_mut(), more) {
            value.extend(more);
        }
        self.hub.set("transfer", value);
    }

    fn add(&self, bytes: u64) {
        self.done.fetch_add(bytes, Ordering::Relaxed);
        let mut last = self.last.lock().unwrap_or_else(PoisonError::into_inner);
        if last.is_none_or(|at| at.elapsed() > Duration::from_millis(200)) {
            *last = Some(Instant::now());
            self.publish("running", json!({}));
        }
    }

    fn finish(&self, result: &Outcome<Vec<PathBuf>>) {
        match result {
            Ok(paths) => self.publish("done", json!({ "paths": paths })),
            Err(e) => self.publish("failed", json!({ "error": e.to_string() })),
        }
    }
}

/// The one transfer at a time; free again when dropped.
struct Turn<'a>(&'a Lines);

impl Drop for Turn<'_> {
    fn drop(&mut self) {
        self.0.busy.store(false, Ordering::SeqCst);
    }
}

impl Lines {
    fn turn(&self) -> Outcome<Turn<'_>> {
        if self.busy.swap(true, Ordering::SeqCst) {
            return Err("another transfer is under way".into());
        }
        self.cancelled.store(false, Ordering::SeqCst);
        Ok(Turn(self))
    }

    pub fn cancel(&self) {
        self.cancelled.store(true, Ordering::SeqCst);
    }

    fn check(&self) -> Outcome {
        if self.cancelled.load(Ordering::SeqCst) { Err("cancelled".into()) } else { Ok(()) }
    }

    /// What the phone says about a line, from the relay.
    pub fn told(&self, message: proto::Message) {
        trace(|| format!("< about the direct line: {}", message.shape()));
        if let Some(inbox) = &*self.inbox.lock().unwrap_or_else(PoisonError::into_inner) {
            let _ = inbox.send(message);
        }
    }
}

impl Features {
    /// The direct line, opened when none is.
    pub fn direct(&self) -> Outcome<Arc<Direct>> {
        let mut current = self.lines.current.lock().unwrap_or_else(PoisonError::into_inner);
        if let Some(line) = current.upgrade().filter(|line| !line.is_over()) {
            return Ok(line);
        }
        self.may_open()?;
        let (sender, inbox) = std::sync::mpsc::channel();
        let slot = || self.lines.inbox.lock().unwrap_or_else(PoisonError::into_inner);
        *slot() = Some(sender);
        let line = self.companion().and_then(|by| Direct::open(&by.link, by.link.phone(), &by.device, inbox));
        *slot() = None;
        let line = line?;
        *current = Arc::downgrade(&line);
        Ok(line)
    }

    /// Whether the phone lets this computer handle its files. With `open`, asks its user if needed, and has the
    /// phone get ready for a direct line.
    fn may_share_files(&self, open: bool) -> Outcome<bool> {
        let wanted = proto::Message::default().numbers(1, &[FILES_PERMISSION]);
        let answer = Self::resource_on(&self.companion()?.link, 3, "/permissions", if open { 4 } else { 1 }, &wanted)?;
        let granted = answer.all(3).any(|field| match field {
            Field::Number(value) => *value == FILES_PERMISSION,
            // Each fits in a byte.
            Field::Bytes(values) | Field::Fixed(values) => values.contains(&(FILES_PERMISSION as u8)),
        });
        trace(|| format!("files permission: status {}, granted {granted}", answer.get_number(1)));
        Ok(granted)
    }

    /// Has the phone get ready to exchange files as soon as it meets the companion, as its share sheet needs.
    /// Nothing is asked of its user.
    pub fn prepare_files(&self) -> Outcome {
        let link = &self.companion()?.link;
        let answer = Self::resource_on(link, FILE_SHARE, "", 1, &proto::Message::default().number(1, 1))?;
        trace(|| format!("files: the phone's word on sharing: {}", answer.get_number(1)));
        if self.may_share_files(false)? {
            self.may_share_files(true)?;
        }
        Ok(())
    }

    /// Waits until the phone takes requests for a direct line.
    fn may_open(&self) -> Outcome {
        let companion = self.companion()?;
        companion.link.reach()?;
        if !companion.reaches(Stage::Met, READY) {
            return Err("the phone does not answer".into());
        }
        if companion.reaches(Stage::Open, Duration::ZERO) {
            return Ok(());
        }
        let granted = self.may_share_files(true)?;
        if companion.reaches(Stage::Open, READY) {
            Ok(())
        } else if granted {
            Err("the phone did not agree on a direct line in time".into())
        } else {
            Err("allow access to files on the phone, then try again".into())
        }
    }

    pub fn send_files(&self, paths: &[PathBuf]) -> Outcome {
        let _turn = self.lines.turn()?;
        let (mut files, mut sources) = (Vec::new(), HashMap::new());
        for path in paths {
            let about = std::fs::metadata(path)?;
            if !about.is_file() {
                return Err("only files can be sent, not folders".into());
            }
            let name = path.file_name().ok_or("the file has no name")?.to_string_lossy().into_owned();
            let entry = Entry { id: guid(), name, size: about.len(), state: NOT_STARTED };
            sources.insert(entry.id.clone(), path.clone());
            files.push(entry);
        }
        if files.is_empty() {
            return Err("no file to send".into());
        }
        let shown = Shown::new(&self.hub, true, &files);
        let result = self.drop_files(paths, &shown);
        shown.finish(&result);
        result.map(|_| ())
    }

    /// Sends files through the line of the phone's screen, which is opened for them when it is not.
    fn drop_files(&self, paths: &[PathBuf], shown: &Shown) -> Outcome<Vec<PathBuf>> {
        let state = || self.hub.get("screen")["state"].as_str().unwrap_or_default().to_owned();
        let app = self.app_names().into_keys().find(|package| package.ends_with(".calculator"));
        let app = app.ok_or("the phone has no app to receive files in")?;
        let borrowed = ["open", "accept", "connecting"].contains(&state().as_str());
        self.open_screen(&app)?;
        let result = self.drop_when_open(&app, paths, shown, state);
        if !borrowed {
            self.close_screen();
        }
        result.map(|()| paths.to_vec())
    }

    fn drop_when_open(&self, app: &str, paths: &[PathBuf], shown: &Shown, state: impl Fn() -> String) -> Outcome {
        let until = Instant::now() + OPENING;
        loop {
            self.lines.check()?;
            let (told, news) = std::sync::mpsc::channel();
            if !self.drop_on_screen(Files { app: app.to_owned(), paths: paths.to_vec(), told }) {
                return Err("the phone's screen was closed".into());
            }
            loop {
                match news.recv_timeout(Duration::from_millis(300)) {
                    Ok(Told::Sent(bytes)) => shown.add(bytes),
                    Ok(Told::Done(result)) => return result.map_err(Into::into),
                    Ok(Told::NotYet) => break,
                    Err(RecvTimeoutError::Timeout) => self.lines.check()?,
                    Err(RecvTimeoutError::Disconnected) => return Err("the phone's screen was closed".into()),
                }
            }
            if ["failed", "closed"].contains(&state().as_str()) {
                return Err(self.hub.get("screen")["error"].as_str().unwrap_or("the phone's screen was closed").into());
            }
            if Instant::now() > until {
                return Err("nobody accepted on the phone".into());
            }
            std::thread::sleep(Duration::from_millis(400));
        }
    }

    fn push(&self, mut files: Vec<Entry>, sources: &HashMap<String, PathBuf>, shown: &Shown) -> Outcome<Vec<PathBuf>> {
        let direct = self.direct()?;
        self.lines.check()?;
        let mut group = direct.group(NAMED_STREAMS, "NamedStreams", TO_PHONE, &[Kind::Messages, Kind::Streams], &[])?;
        let progress = format!("{}{PROGRESS}", group.target());
        let list = Word { transfer: guid(), what: "FileTransferToPhone".into(), files: files.clone() };
        group.send(&progress, &list.encode(&self.name, 0, true))?;
        let streams = group.sender()?;
        std::thread::scope(|threads| {
            let mut pushed = HashSet::new();
            let mut announced = std::collections::VecDeque::new();
            let (failures, failed) = std::sync::mpsc::channel::<String>();
            let mut heard = Instant::now();
            let mut before = 0;
            loop {
                self.lines.check()?;
                if let Ok(reason) = failed.try_recv() {
                    return Err(reason.into());
                }
                let done = shown.done.load(Ordering::Relaxed);
                if done != before {
                    (before, heard) = (done, Instant::now());
                }
                if heard.elapsed() > SILENCE {
                    return Err("the phone went silent".into());
                }
                let Some(item) = group.next(Duration::from_millis(200)) else { continue };
                heard = Instant::now();
                match item {
                    Item::Closed => return Err("the direct line broke".into()),
                    Item::Message(target, body) if target == progress => {
                        let word = Word::decode(&body)?;
                        trace(|| format!("transfer: {} {:?}", word.what, word.files.iter().map(|file| file.state).collect::<Vec<_>>()));
                        for file in &mut files {
                            if let Some(told) = word.files.iter().find(|told| told.id == file.id) {
                                file.state = told.state;
                            }
                        }
                        match word.what.as_str() {
                            "FileTransferToPhoneFile" => {
                                let wanted: Vec<Entry> =
                                    files.iter().filter(|file| file.state == RUNNING && pushed.insert(file.id.clone())).cloned().collect();
                                if !wanted.is_empty() {
                                    group.send(&format!("/{TO_PHONE}/Manifest"), &manifest(&wanted, true))?;
                                    announced.push_back(wanted);
                                }
                            }
                            "FileTransferToPhoneCompleted" => {
                                let arrived = files.iter().filter(|file| file.state == COMPLETED).count();
                                if arrived < files.len() {
                                    return Err(format!("only {arrived} of {} files arrived", files.len()).into());
                                }
                                return Ok(sources.values().cloned().collect());
                            }
                            "FileTransferToPhoneRejected" => return Err("the phone is busy with another transfer".into()),
                            _ => return Err("the phone stopped the transfer".into()),
                        }
                    }
                    Item::Message(target, body) if target.ends_with("/ManifestAck") => {
                        if proto::Message::decode(&body)?.get_number(1) != 1 {
                            return Err("the phone refused the files".into());
                        }
                        let Some(wanted) = announced.pop_front() else { continue };
                        let (streams, failures) = (streams.clone(), failures.clone());
                        threads.spawn(move || {
                            for file in wanted {
                                let mut last = 0;
                                let result = File::open(&sources[&file.id]).map_err(Into::into).and_then(|mut source| {
                                    streams.send(&file.id, file.size, &mut source, |sent| {
                                        shown.add(sent - last);
                                        last = sent;
                                    })
                                });
                                if let Err(e) = result {
                                    let _ = failures.send(e.to_string());
                                    return;
                                }
                            }
                        });
                    }
                    _ => {}
                }
            }
        })
    }

    /// Answers the phone's offer of files, and fetches them.
    pub fn offered(self: &Arc<Self>, link: &Link, message: &Message, request: &proto::Message) -> Outcome {
        let session = request.get_message(3)?.and_then(|request| request.get_text(1)).unwrap_or_default();
        let answer = proto::Message::default().text(1, &session).number(2, 1);
        let body = proto::Message::default().message(1, &answer).number(2, 1);
        link.respond(message, &[("ms-content-type", "application/x-binary")], body.encode())?;
        let this = self.clone();
        std::thread::spawn(move || {
            if let Err(e) = this.fetch() {
                eprintln!("my-phone: receiving files: {e}");
                this.hub.set("transfer", json!({ "state": "failed", "sending": false, "names": [], "error": e.to_string() }));
            }
        });
        Ok(())
    }

    fn fetch(&self) -> Outcome {
        let _turn = self.lines.turn()?;
        let direct = self.direct()?;
        let mut group = direct.group(NAMED_STREAMS, "NamedStreams", FROM_PHONE, &[Kind::Messages, Kind::Streams], &[])?;
        let progress = format!("{}{PROGRESS}", group.target());
        let until = Instant::now() + SILENCE;
        let list = loop {
            self.lines.check()?;
            match group.next(Duration::from_millis(500)) {
                Some(Item::Message(target, body)) if target == progress => break Word::decode(&body)?,
                Some(Item::Closed) => return Err("the direct line broke".into()),
                _ if Instant::now() > until => return Err("the phone sent no list of files".into()),
                _ => {}
            }
        };
        if list.what != "FileTransferToPc" || list.files.is_empty() {
            return Err("the phone stopped the transfer".into());
        }
        let shown = Shown::new(&self.hub, false, &list.files);
        let result = self.pull(&mut group, &progress, list, &shown);
        shown.finish(&result);
        // The phone hangs up itself once it has read the last word.
        let until = Instant::now() + Duration::from_secs(3);
        while result.is_ok() && Instant::now() < until && !matches!(group.next(Duration::from_millis(200)), Some(Item::Closed)) {}
        result.map(|_| ())
    }

    fn pull(&self, group: &mut Group, progress: &str, mut list: Word, shown: &Shown) -> Outcome<Vec<PathBuf>> {
        let folder = downloads()?;
        let streams = group.sender()?;
        list.files.iter().for_each(|file| streams.want(&file.id));
        group.send(&format!("/{FROM_PHONE}/ManifestRequest"), &manifest(&list.files, false))?;
        let mut open: HashMap<String, (PathBuf, File)> = HashMap::new();
        let mut paths = Vec::new();
        let mut heard = Instant::now();
        let result = loop {
            if let Err(e) = self.lines.check() {
                break Err(e);
            }
            if heard.elapsed() > SILENCE {
                break Err("the phone went silent".into());
            }
            let Some(item) = group.next(Duration::from_millis(500)) else { continue };
            heard = Instant::now();
            let step = || -> Outcome<bool> {
                match item {
                    Item::Closed => return Err("the direct line broke".into()),
                    Item::StreamStart(id) => {
                        let file = list.files.iter().find(|file| file.id == id).ok_or("the phone sent an unknown file")?;
                        open.insert(id, create(&folder, &file.name)?);
                    }
                    Item::StreamPiece(id, bytes) => {
                        let (_, file) = open.get_mut(&id).ok_or("the phone sent an unknown file")?;
                        file.write_all(&bytes)?;
                        streams.written(&id)?;
                        shown.add(bytes.len() as u64);
                    }
                    Item::StreamEnd(id, how) => {
                        if how != end::COMPLETE {
                            return Err("the phone stopped the transfer".into());
                        }
                        let entry = list.files.iter_mut().find(|file| file.id == id).ok_or("the phone sent an unknown file")?;
                        let (_, file) = open.get(&id).ok_or("the phone sent an unknown file")?;
                        file.sync_all()?;
                        if file.metadata()?.len() < entry.size {
                            return Err("a file arrived incomplete".into());
                        }
                        streams.end(&id, end::CLOSED)?;
                        entry.state = COMPLETED;
                        paths.extend(open.remove(&id).map(|(path, _)| path));
                        return Ok(paths.len() == list.files.len());
                    }
                    Item::Message(target, body) if target == progress && Word::decode(&body)?.what == "FileTransferToPcCancel" => {
                        return Err("cancelled on the phone".into());
                    }
                    _ => {}
                }
                Ok(false)
            };
            match step() {
                Ok(true) => break Ok(()),
                Ok(false) => {}
                Err(e) => break Err(e),
            }
        };
        if let Err(e) = result {
            for (id, (path, _)) in open {
                let _ = streams.end(&id, end::FAILED);
                // Half a file, made by this very transfer.
                let _ = std::fs::remove_file(path);
            }
            return Err(e);
        }
        list.what = "FileTransferToPcCompleted".into();
        group.send(progress, &list.encode(&self.name, paths.len() as u64, false))?;
        Ok(paths)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_word_survives_the_trip() {
        let file = Entry { id: "a".into(), name: "é.txt".into(), size: 5, state: COMPLETED };
        let word = Word { transfer: "t".into(), what: "FileTransferToPc".into(), files: vec![file.clone(), file] };
        assert_eq!(Word::decode(&word.encode("me", 0, true)).unwrap(), word);
    }

    #[test]
    fn names_stay_inside_the_folder() {
        assert_eq!(safe("../../a/b.txt"), "_.._a_b.txt");
        assert_eq!(safe(".."), "file");
        assert_eq!(safe(&"é".repeat(300)).len(), 200);
        let folder = std::env::temp_dir().join(format!("my-phone-files-{}", std::process::id()));
        std::fs::create_dir_all(&folder).unwrap();
        let names: Vec<_> = (0..2).map(|_| create(&folder, "a.txt").unwrap().0.file_name().unwrap().to_owned()).collect();
        assert_eq!(names, ["a.txt", "a (1).txt"]);
        std::fs::remove_dir_all(&folder).unwrap();
    }
}
