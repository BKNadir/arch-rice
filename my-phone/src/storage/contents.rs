//! What the files hold: fetched as they are read, sent once written.

use std::fs::File;
use std::io::{Seek, Write};
use std::os::unix::fs::FileExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{Arc, Condvar, Mutex, PoisonError};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use sha2::{Digest, Sha256};

use super::catalog::Entry;
use super::refused;
use crate::Outcome;
use crate::direct::{Direct, Group, Item, Kind, end};
use crate::features::Features;
use crate::files::NAMED_STREAMS;
use crate::proto::Message;
use crate::relay::guid;

const SCENARIO: &str = "fileTransfer_1EAA053C-0354-4DF8-AA05-888312CCC57E";
/// Endings of the messages about a file.
const STORED: &str = ".create_file_response";
const BROKEN: &str = ".files_stream_error";
/// How long a transfer may stay without a word from the phone.
const SILENCE: Duration = Duration::from_secs(60);
/// Copies of the phone's files kept here; the oldest go first.
const KEPT: u64 = 2 << 30;

#[derive(Default)]
struct Progress {
    started: bool,
    here: u64,
    ended: Option<Result<(), String>>,
}

/// A file being fetched, or already here.
pub struct Download {
    entry: Entry,
    file: File,
    kept: PathBuf,
    progress: Mutex<Progress>,
    changed: Condvar,
    /// How many have it open; nobody left, the transfer stops.
    pub readers: AtomicUsize,
}

impl Download {
    pub fn new(cache: &Path, entry: &Entry) -> Outcome<Self> {
        let digest = Sha256::digest(format!("{}\n{}\n{}\n{}", entry.uri, entry.checksum, entry.modified, entry.size));
        let kept = cache.join(digest.iter().take(16).map(|byte| format!("{byte:02x}")).collect::<String>());
        let mut progress = Progress::default();
        let file = if let Ok(file) = File::open(&kept) {
            let _ = std::fs::File::options().append(true).open(&kept).and_then(|file| file.set_modified(SystemTime::now()));
            progress = Progress { started: true, here: entry.size, ended: Some(Ok(())) };
            file
        } else {
            make_room(cache, entry.size);
            nameless(cache)?
        };
        Ok(Self { entry: entry.clone(), file, kept, progress: Mutex::new(progress), changed: Condvar::new(), readers: AtomicUsize::new(0) })
    }

    fn progress(&self) -> std::sync::MutexGuard<'_, Progress> {
        self.progress.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Whether the fetching has to be started, by whoever asks first.
    pub fn claim(&self) -> bool {
        !std::mem::replace(&mut self.progress().started, true)
    }

    fn holds(&self, progress: &Progress, until: u64) -> bool {
        progress.ended.is_some() || progress.here >= until.min(self.entry.size)
    }

    pub fn has(&self, until: u64) -> bool {
        self.holds(&self.progress(), until)
    }

    pub fn failed(&self) -> bool {
        matches!(self.progress().ended, Some(Err(_)))
    }

    /// Reads a part, once it is here.
    pub fn read(&self, offset: u64, size: usize) -> Outcome<Vec<u8>> {
        let progress = self.changed.wait_while(self.progress(), |progress| !self.holds(progress, offset + size as u64));
        let progress = progress.unwrap_or_else(PoisonError::into_inner);
        if let Some(Err(e)) = &progress.ended {
            return Err(e.clone().into());
        }
        drop(progress);
        let mut bytes = vec![0; size];
        let mut got = 0;
        while got < size {
            match self.file.read_at(&mut bytes[got..], offset + got as u64)? {
                0 => break,
                more => got += more,
            }
        }
        bytes.truncate(got);
        Ok(bytes)
    }

    /// The whole content, in `to`.
    pub fn copy(&self, to: &mut File) -> Outcome {
        let mut offset = 0;
        loop {
            let bytes = self.read(offset, 1 << 20)?;
            if bytes.is_empty() {
                return Ok(());
            }
            to.write_all(&bytes)?;
            offset += bytes.len() as u64;
        }
    }

    fn finish(&self, result: Outcome) {
        let result = result.and_then(|()| self.keep()).map_err(|e| e.to_string());
        self.progress().ended = Some(result);
        self.changed.notify_all();
    }

    /// Gives the whole file its name in the cache.
    fn keep(&self) -> Outcome {
        use std::os::fd::AsRawFd;
        let from = format!("/proc/self/fd/{}", self.file.as_raw_fd());
        let flags = rustix::fs::AtFlags::SYMLINK_FOLLOW;
        match rustix::fs::linkat(rustix::fs::CWD, from.as_str(), rustix::fs::CWD, &self.kept, flags) {
            Err(e) if e != rustix::io::Errno::EXIST => Err(e.into()),
            _ => Ok(()),
        }
    }
}

/// A file without a name yet: nothing stays behind when it is dropped.
pub fn nameless(folder: &Path) -> Outcome<File> {
    use rustix::fs::{Mode, OFlags};
    Ok(rustix::fs::open(folder, OFlags::RDWR | OFlags::TMPFILE | OFlags::CLOEXEC, Mode::RUSR | Mode::WUSR)?.into())
}

/// Removes the copies used longest ago, to make room for `more` bytes.
fn make_room(cache: &Path, more: u64) {
    let mut files: Vec<_> = std::fs::read_dir(cache)
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|file| {
            let about = file.metadata().ok()?;
            Some((about.modified().ok()?, about.len(), file.path()))
        })
        .collect();
    files.sort();
    let mut total: u64 = files.iter().map(|(_, size, _)| size).sum::<u64>() + more;
    for (_, size, path) in files {
        if total <= KEPT {
            break;
        }
        if std::fs::remove_file(path).is_ok() {
            total -= size;
        }
    }
}

fn millis(time: SystemTime) -> String {
    time.duration_since(UNIX_EPOCH).unwrap_or_default().as_millis().to_string()
}

/// A list of one file: to ask for it, or to announce it with what the phone must know.
fn manifest(id: &str, size: u64, about: &[(&str, &str)]) -> Vec<u8> {
    let entry = Message::default().text(1, id).number(2, size);
    let entry = about.iter().fold(entry, |entry, (name, value)| entry.message(3, &Message::default().text(1, name).text(2, value)));
    let trail = Message::default().text(1, &guid().replace('-', "")).text(3, &guid()[..8]);
    Message::default().message(1, &Message::default().text(1, id).message(2, &entry)).message(2, &trail).encode()
}

impl Features {
    /// The direct line, kept a while between two files: opening it takes seconds.
    pub fn storage_line(&self) -> Outcome<Arc<Direct>> {
        let line = self.direct()?;
        *self.storage.line.lock().unwrap_or_else(PoisonError::into_inner) = Some((line.clone(), Instant::now()));
        Ok(line)
    }

    fn storage_group(&self) -> Outcome<Group> {
        let open = |features: &Self| features.storage_line()?.group(NAMED_STREAMS, "NamedStreams", SCENARIO, &[Kind::Messages, Kind::Streams], &[]);
        // A line that slept too long only shows it is dead when used.
        open(self).or_else(|_| open(self))
    }

    /// Fetches a file; whoever reads it is told as it comes.
    pub fn fetch_content(&self, download: &Download) {
        let result = if download.entry.size == 0 { Ok(()) } else { self.fetch_stream(download) };
        if let Err(e) = &result {
            eprintln!("my-phone: reading a file of the phone: {e}");
        }
        download.finish(result);
    }

    fn fetch_stream(&self, download: &Download) -> Outcome {
        // The phone serves one file at a time.
        let _turn = self.storage.turn.lock().unwrap_or_else(PoisonError::into_inner);
        let wanted = || download.readers.load(Ordering::SeqCst) > 0;
        if !wanted() {
            return Err("nobody reads the file any more".into());
        }
        let uri = &download.entry.uri;
        let mut group = self.storage_group()?;
        let streams = group.sender()?;
        streams.want(uri);
        group.send(&format!("/{SCENARIO}/ManifestRequest"), &manifest(uri, download.entry.size, &[]))?;
        let mut heard = Instant::now();
        let mut file = &download.file;
        loop {
            if !wanted() {
                let _ = streams.end(uri, end::FAILED);
                return Err("nobody reads the file any more".into());
            }
            let Some(item) = group.next(Duration::from_millis(200)) else {
                if heard.elapsed() > SILENCE {
                    return Err("the phone went silent".into());
                }
                continue;
            };
            heard = Instant::now();
            match item {
                Item::StreamPiece(_, bytes) => {
                    file.write_all(&bytes)?;
                    streams.written(uri)?;
                    download.progress().here += bytes.len() as u64;
                    download.changed.notify_all();
                }
                Item::StreamEnd(_, how) => {
                    if how != end::COMPLETE || download.progress().here < download.entry.size {
                        return Err("the phone stopped the transfer".into());
                    }
                    streams.end(uri, end::CLOSED)?;
                    return Ok(());
                }
                Item::Message(target, _) if target.ends_with(BROKEN) => return Err(refused(3).into()),
                Item::Closed => return Err("the direct line broke".into()),
                _ => {}
            }
        }
    }

    /// Writes a file on the phone; returns what the phone then says of it.
    pub fn store_content(&self, path: &str, source: &File) -> Outcome<(String, Entry)> {
        let _turn = self.storage.turn.lock().unwrap_or_else(PoisonError::into_inner);
        let mut group = self.storage_group()?;
        let streams = group.sender()?;
        let (id, size, now) = (guid(), source.metadata()?.len(), millis(SystemTime::now()));
        let about = [
            ("fileTransferPath", path),
            ("fileTransferModifiedTimestamp", &now),
            ("fileTransferAccessedTimestamp", &now),
            ("fileTransferCreationTimestamp", &now),
        ];
        group.send(&format!("/{SCENARIO}/Manifest"), &manifest(&id, size, &about))?;
        let mut source = source.try_clone()?;
        source.rewind()?;
        let (moving, sent) = (AtomicBool::new(true), Mutex::new(Ok(())));
        std::thread::scope(|threads| {
            let mut heard = Instant::now();
            loop {
                if let Err(e) = std::mem::replace(&mut *sent.lock().unwrap_or_else(PoisonError::into_inner), Ok(())) {
                    return Err(e);
                }
                if moving.swap(false, Ordering::SeqCst) {
                    heard = Instant::now();
                }
                let Some(item) = group.next(Duration::from_millis(200)) else {
                    if heard.elapsed() > SILENCE {
                        return Err("the phone went silent".into());
                    }
                    continue;
                };
                heard = Instant::now();
                match item {
                    Item::Message(target, body) if target.ends_with("/ManifestAck") => {
                        if Message::decode(&body)?.get_number(1) != 1 {
                            return Err("the phone refused the file".into());
                        }
                        let (streams, id, source, moving, sent) = (&streams, &id, &mut source.try_clone()?, &moving, &sent);
                        let mut source = source.try_clone()?;
                        threads.spawn(move || {
                            let result = streams.send(id, size, &mut source, |_| moving.store(true, Ordering::SeqCst));
                            *sent.lock().unwrap_or_else(PoisonError::into_inner) = result;
                        });
                    }
                    Item::Message(target, body) if target.ends_with(STORED) => return super::answered(&Message::decode(&body)?),
                    Item::Closed => return Err("the direct line broke".into()),
                    _ => {}
                }
            }
        })
    }
}
