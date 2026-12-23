//! The phone's storage, shown as a folder of this computer.

mod catalog;
mod contents;
mod mount;

use std::collections::HashMap;
use std::fs::File;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, OnceLock, PoisonError, Weak};
use std::time::{Duration, Instant};

use fuser::MountOption;
use serde_json::json;

use crate::Outcome;
use crate::direct::{Direct, trace};
use crate::features::Features;
use crate::proto::{Field, Message};
use crate::relay::guid;
use catalog::{Catalog, Entry, parent};
use contents::Download;
use mount::{Draft, Folder};

/// The phone's resource for its files, and what can be done with it.
const FILES: u64 = 1;
const PATH: &str = "/filesmetadata";
const GET: u64 = 1;
const UPDATE: u64 = 2;
const DELETE: u64 = 3;

const EVERYTHING: u64 = 1;
const CHANGES: u64 = 2;

const DONE: u64 = 1;
const NO_PERMISSION: u64 = 2;
const GONE: u64 = 3;
const CHANGED: u64 = 4;
const START_AGAIN: u64 = 12;

/// How old the list may be when a folder is opened.
const STALE: Duration = Duration::from_secs(60);
/// How long opening a folder waits for the phone's word; what comes later is announced in the topic.
const SHORTLY: Duration = Duration::from_secs(1);
/// How long the direct line is kept for the next file.
const IDLE: Duration = Duration::from_secs(60);

#[derive(Default)]
pub struct Known {
    pub catalog: Catalog,
    /// The last change the catalog has; 0 before the first list.
    sequence: u64,
    /// Changed since the list was last kept on the disk.
    unsaved: bool,
    /// Bytes free and in all.
    pub room: (u64, u64),
}

#[derive(Default)]
pub struct Storage {
    known: Mutex<Known>,
    drafts: Mutex<HashMap<String, Arc<Draft>>>,
    downloads: Mutex<HashMap<String, Weak<Download>>>,
    cache: OnceLock<PathBuf>,
    /// One transfer at a time.
    turn: Mutex<()>,
    line: Mutex<Option<(Arc<Direct>, Instant)>>,
    /// Held while asking for changes.
    asking: Mutex<()>,
    /// Counts the changes that came from the phone, for who shows its files.
    version: AtomicU64,
    /// When the list was last brought up to date.
    updated: Mutex<Option<Instant>>,
    mounted: Mutex<Option<(fuser::BackgroundSession, PathBuf)>>,
    /// Where, once it is.
    place: OnceLock<PathBuf>,
}

/// Where the phone's storage is mounted, under its name.
fn mounts() -> Outcome<PathBuf> {
    Ok(PathBuf::from(std::env::var_os("XDG_RUNTIME_DIR").ok_or("XDG_RUNTIME_DIR is not set")?).join("my-phone"))
}

/// Takes away what a service that was killed left mounted: it answers nobody any more.
pub fn clean() {
    let Ok(places) = mounts().and_then(|mounts| Ok(std::fs::read_dir(mounts)?)) else { return };
    for place in places.flatten() {
        let _ = std::process::Command::new("fusermount3").arg("-uzq").arg(place.path()).stderr(std::process::Stdio::null()).status();
        // Only goes when it is empty.
        let _ = std::fs::remove_dir(place.path());
    }
}

impl Storage {
    pub fn known(&self) -> MutexGuard<'_, Known> {
        self.known.lock().unwrap_or_else(PoisonError::into_inner)
    }

    pub fn drafts(&self) -> MutexGuard<'_, HashMap<String, Arc<Draft>>> {
        self.drafts.lock().unwrap_or_else(PoisonError::into_inner)
    }

    pub fn cache(&self) -> Outcome<&Path> {
        Ok(self.cache.get().ok_or("the phone's storage is not open")?)
    }
}

/// What a refusal of the phone means.
fn refused(status: u64) -> &'static str {
    match status {
        NO_PERMISSION => "the phone needs a permission: access to all its files",
        GONE => "the phone no longer has this file",
        CHANGED => "the file changed on the phone",
        6 | 8 => "the phone does not offer this",
        13 => "the folder is not empty",
        _ => "the phone could not do it",
    }
}

/// A path as the phone wants it: it takes the first part for the name of the device, and drops it.
fn wire(path: &str) -> String {
    format!("/phone{}", path.strip_prefix(catalog::ROOT).unwrap_or(path))
}

/// The phone's word on a change: what the file is now.
fn answered(answer: &Message) -> Outcome<(String, Entry)> {
    match answer.get_number(1) {
        DONE => Entry::read(&answer.get_message(2)?.ok_or("the phone says nothing of the file")?),
        status => Err(refused(status).into()),
    }
}

impl Features {
    /// One page of the phone's list: everything, or what changed since `sequence`.
    fn files_page(&self, kind: u64, sequence: u64, token: &str) -> Outcome<Result<Message, u64>> {
        let wanted = Message::default().number(1, kind).number(2, sequence).number(4, 1).text(5, token);
        let request = Message::default().message(2, &wanted).text(4, &guid());
        let answer = self.resource(FILES, PATH, GET, &request)?;
        trace(|| format!("files: status {}, {} bytes", answer.get_number(1), answer.encode().len()));
        match answer.get_number(1) {
            DONE => Ok(Ok(answer.get_message(3)?.unwrap_or_default())),
            status => Ok(Err(status)),
        }
    }

    /// Gets the whole list of files.
    fn list_files(&self) -> Outcome {
        let mut attempts = 0;
        'again: loop {
            attempts += 1;
            let (mut found, mut token) = (Vec::new(), String::new());
            let sequence = loop {
                let page = match self.files_page(EVERYTHING, 0, &token)? {
                    Ok(page) => page,
                    Err(START_AGAIN) if attempts < 4 => continue 'again,
                    Err(status) => return Err(refused(status).into()),
                };
                let page = page.get_message(1)?.unwrap_or_default();
                for about in page.all(1) {
                    let Field::Bytes(about) = about else { continue };
                    let about = Message::decode(about)?;
                    if found.is_empty() {
                        trace(|| format!("files: one is {}", about.shape()));
                    }
                    found.push(Entry::read(&about)?);
                }
                trace(|| format!("files: page {} with {} so far, about {}", page.get_number(6), found.len(), page.get_number(7)));
                // Once it is open, a new list comes without a word.
                if self.storage.place.get().is_none() {
                    self.tell_storage("loading", json!({ "done": found.len(), "total": page.get_number(7) }));
                }
                token = page.get_text(5).unwrap_or_default();
                if page.get_number(4) == 0 || token.is_empty() {
                    break page.get_number(2).max(page.get_number(8));
                }
            };
            let mut known = self.storage.known();
            known.catalog.clear();
            for (path, entry) in found {
                known.catalog.insert(&path, entry);
            }
            known.sequence = sequence;
            trace(|| format!("files: {} known, at {sequence}", known.catalog.len()));
            known.unsaved = true;
            return Ok(());
        }
    }

    /// Brings the list up to date.
    fn update_files(&self) -> Outcome {
        // Those who come meanwhile wait for this one.
        let mut updated = self.storage.updated.lock().unwrap_or_else(PoisonError::into_inner);
        if updated.is_some_and(|at| at.elapsed() < STALE) {
            return Ok(());
        }
        let result = self.catch_up();
        // A phone that is away is not waited for at each folder.
        *updated = Some(Instant::now());
        result
    }

    fn catch_up(&self) -> Outcome {
        let _alone = self.storage.asking.lock().unwrap_or_else(PoisonError::into_inner);
        let sequence = self.storage.known().sequence;
        if sequence == 0 {
            return self.list_files();
        }
        let page = self.files_page(CHANGES, sequence, "")?.map_err(refused)?;
        match page.get_message(2)? {
            Some(changes) => {
                trace(|| format!("files: {} changes", changes.all(1).count()));
                let mut known = self.storage.known();
                known.catalog.apply(&changes)?;
                known.sequence = changes.get_number(3).max(sequence);
                if changes.all(1).next().is_some() {
                    known.unsaved = true;
                    drop(known);
                    self.storage.version.fetch_add(1, Ordering::Relaxed);
                    self.tell_open();
                }
                Ok(())
            }
            // Too far behind: the phone answers with everything.
            None => self.list_files(),
        }
    }

    /// Before a folder is shown. An old list is better than none.
    pub fn refresh_files(self: &Arc<Self>) {
        let (features, (done, wait)) = (self.clone(), std::sync::mpsc::channel());
        std::thread::spawn(move || {
            if let Err(e) = features.update_files() {
                eprintln!("my-phone: updating the phone's files: {e}");
            }
            let _ = done.send(());
        });
        let _ = wait.recv_timeout(SHORTLY);
    }

    /// The list, as it is kept for the next start.
    fn list_path(&self) -> PathBuf {
        self.cache.join("storage.list")
    }

    fn save_list(&self) {
        let mut known = self.storage.known();
        if !std::mem::take(&mut known.unsaved) {
            return;
        }
        // What is being written is not on the phone yet.
        let list = known.catalog.all().filter(|(_, entry)| entry.folder || !entry.uri.is_empty());
        let list = list.fold(Message::default().number(2, known.sequence).text(3, self.link.phone()), |list, (path, entry)| list.message(1, &entry.write(path)));
        drop(known);
        let (path, new) = (self.list_path(), self.list_path().with_extension("new"));
        if let Err(e) = std::fs::write(&new, list.encode()).and_then(|()| std::fs::rename(&new, &path)) {
            eprintln!("my-phone: keeping the list of files: {e}");
        }
    }

    fn load_list(&self) -> Outcome {
        let list = Message::decode(&std::fs::read(self.list_path())?)?;
        if list.get_text(3).as_deref() != Some(self.link.phone()) {
            return Err("the list is another phone's".into());
        }
        let mut known = self.storage.known();
        known.catalog.clear();
        for about in list.all(1) {
            let Field::Bytes(about) = about else { continue };
            let (path, entry) = Entry::read(&Message::decode(about)?)?;
            known.catalog.insert(&path, entry);
        }
        known.sequence = list.get_number(2);
        Ok(())
    }

    /// The phone says how much room it has, or that its files changed.
    pub fn files_news(self: &Arc<Self>, news: &Message) -> Outcome {
        let last = news.get_message(2)?.map_or(0, |update| update.get_number(2));
        let known = self.storage.known().sequence;
        if known > 0 && last > known {
            let features = self.clone();
            std::thread::spawn(move || {
                if let Err(e) = features.catch_up() {
                    eprintln!("my-phone: updating the phone's files: {e}");
                }
            });
        }
        if let Some(room) = news.get_message(3)? {
            self.storage.known().room = (room.get_number(1), room.get_number(2));
        }
        Ok(())
    }

    fn tell_storage(&self, state: &str, more: serde_json::Value) {
        let mut value = json!({ "state": state });
        if let (Some(value), serde_json::Value::Object(more)) = (value.as_object_mut(), more) {
            value.extend(more);
        }
        self.hub.set("storage", value);
    }

    fn tell_open(&self) {
        if let Some(path) = self.storage.place.get() {
            self.tell_storage("open", json!({ "path": path, "version": self.storage.version.load(Ordering::Relaxed) }));
        }
    }

    /// Shows the phone's storage as a folder; the topic `storage` says where.
    pub fn open_storage(self: &Arc<Self>) -> Outcome {
        let result = self.mount_storage();
        match &result {
            Ok(_) => self.tell_open(),
            Err(e) => self.tell_storage("failed", json!({ "error": e.to_string() })),
        }
        result.map(|_| ())
    }

    fn mount_storage(self: &Arc<Self>) -> Outcome<PathBuf> {
        let mut mounted = self.storage.mounted.lock().unwrap_or_else(PoisonError::into_inner);
        if let Some((_, path)) = &*mounted {
            return Ok(path.clone());
        }
        let cache = self.cache.join("storage");
        std::fs::create_dir_all(&cache)?;
        let _ = self.storage.cache.set(cache);
        if self.storage.known().sequence == 0 && self.load_list().is_err() {
            self.tell_storage("loading", json!({ "done": 0, "total": 0 }));
            self.update_files()?;
        }
        let name = self.hub.get("phone")["name"].as_str().unwrap_or("Phone").replace('/', "_");
        let place = mounts()?.join(name);
        std::fs::create_dir_all(&place)?;
        let about = std::fs::metadata(&place)?;
        let mut options = fuser::Config::default();
        options.mount_options =
            vec![MountOption::FSName("my-phone".into()), MountOption::Subtype("my-phone".into()), MountOption::NoDev, MountOption::NoSuid, MountOption::NoExec, MountOption::DefaultPermissions];
        let session = fuser::spawn_mount(Folder::new(self.clone(), (about.uid(), about.gid())), &place, &options)?;
        *mounted = Some((session, place.clone()));
        let _ = self.storage.place.set(place.clone());
        drop(mounted);
        // The first file should not have to wait for the line.
        let features = self.clone();
        std::thread::spawn(move || {
            if let Err(e) = features.storage_line() {
                eprintln!("my-phone: opening the direct line: {e}");
            }
        });
        let this = Arc::downgrade(self);
        std::thread::spawn(move || {
            while let Some(features) = this.upgrade() {
                let mut line = features.storage.line.lock().unwrap_or_else(PoisonError::into_inner);
                // Not in the middle of a transfer.
                if line.as_ref().is_some_and(|(_, used)| used.elapsed() > IDLE) && features.storage.turn.try_lock().is_ok() {
                    *line = None;
                }
                drop(line);
                features.save_list();
                drop(features);
                std::thread::sleep(Duration::from_secs(2));
            }
        });
        Ok(place)
    }

    /// The content of a file, shared by all who read it.
    pub fn download(&self, entry: &Entry) -> Outcome<Arc<Download>> {
        let mut downloads = self.storage.downloads.lock().unwrap_or_else(PoisonError::into_inner);
        downloads.retain(|_, known| known.strong_count() > 0);
        let key = format!("{} {}", entry.uri, entry.checksum);
        // One that failed is tried again.
        if let Some(download) = downloads.get(&key).and_then(Weak::upgrade).filter(|download| !download.failed()) {
            return Ok(download);
        }
        let download = Arc::new(Download::new(self.storage.cache()?, entry)?);
        downloads.insert(key, Arc::downgrade(&download));
        Ok(download)
    }

    fn known_file(&self, path: &str) -> Outcome<Entry> {
        let entry = self.storage.known().catalog.get(path).cloned();
        let entry = entry.ok_or("the phone no longer has this file")?;
        if entry.uri.is_empty() { Err("the phone does not say how to reach this file".into()) } else { Ok(entry) }
    }

    /// Asks for a change to a file, again with fresh knowledge when it changed meanwhile.
    fn change_file(&self, path: &str, kind: u64, request: impl Fn(&Entry) -> Message) -> Outcome<Message> {
        let entry = self.known_file(path)?;
        let answer = self.resource(FILES, PATH, kind, &request(&entry))?;
        match answer.get_number(1) {
            CHANGED if entry.folder => self.make_folder(path)?,
            CHANGED => self.catch_up()?,
            // The list is wrong: the phone's own is needed again.
            GONE => self.list_files()?,
            _ => return Ok(answer),
        }
        self.resource(FILES, PATH, kind, &request(&self.known_file(path)?))
    }

    /// Notes what this computer changed: the phone does not tell it back.
    fn note(&self, change: impl FnOnce(&mut Catalog)) {
        let mut known = self.storage.known();
        change(&mut known.catalog);
        known.unsaved = true;
    }

    /// Makes a folder. For one that is there already, the phone only says what it is now: the list of changes leaves
    /// out that a folder received something, and the phone refuses to touch what it does not recognise.
    pub fn make_folder(&self, path: &str) -> Outcome {
        let above = parent(path);
        let ask = || {
            // The root has no address: none means the root.
            let above = if above == catalog::ROOT { Entry::default() } else { self.known_file(above)? };
            let wanted = Message::default().text(1, &above.uri).number(2, above.checksum).text(3, &path[parent(path).len() + 1..]);
            self.resource(FILES, PATH, UPDATE, &Message::default().message(2, &wanted))
        };
        let mut answer = ask()?;
        match answer.get_number(1) {
            CHANGED if above != catalog::ROOT => {
                self.make_folder(above)?;
                answer = ask()?;
            }
            GONE => {
                self.list_files()?;
                answer = ask()?;
            }
            _ => {}
        }
        let (_, entry) = answered(&answer)?;
        self.note(|catalog| catalog.insert(path, entry));
        Ok(())
    }

    /// Deletes a file; the phone keeps it a while in its own bin.
    pub fn delete_file(&self, path: &str) -> Outcome {
        if self.storage.known().catalog.get(path).is_some_and(|entry| !entry.uri.is_empty()) {
            let answer = self.change_file(path, DELETE, |entry| Message::default().text(1, &entry.uri).number(2, entry.checksum))?;
            if ![DONE, GONE].contains(&answer.get_number(1)) {
                return Err(refused(answer.get_number(1)).into());
            }
        }
        self.note(|catalog| catalog.remove(path));
        Ok(())
    }

    pub fn move_file(&self, from: &str, to: &str) -> Outcome {
        if self.storage.known().catalog.get(to).is_some() {
            self.delete_file(to)?;
        }
        let answer = self.change_file(from, UPDATE, |entry| {
            Message::default().message(3, &Message::default().text(1, &entry.uri).number(2, entry.checksum).text(3, &wire(to)))
        })?;
        let (_, entry) = answered(&answer)?;
        self.note(|catalog| {
            catalog.rename(from, to);
            if let Some(known) = catalog.get_mut(to) {
                *known = entry;
            }
        });
        Ok(())
    }

    /// Writes a file on the phone. One that replaces another arrives whole beside it first.
    pub fn store_file(&self, path: &str, content: &File) -> Outcome {
        let replaces = self.storage.known().catalog.get(path).is_some_and(|entry| !entry.uri.is_empty());
        if !replaces {
            let (_, entry) = self.store_content(&wire(path), content)?;
            self.note(|catalog| catalog.insert(path, entry));
            return Ok(());
        }
        let beside = format!("{path}.{}", &guid()[..8]);
        let (_, entry) = self.store_content(&wire(&beside), content)?;
        self.note(|catalog| catalog.insert(&beside, entry));
        self.delete_file(path)?;
        self.move_file(&beside, path)
    }
}
