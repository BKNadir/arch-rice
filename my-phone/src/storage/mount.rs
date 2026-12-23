//! The folder itself: what the system asks of it, answered from the catalog and the phone.

use std::collections::HashMap;
use std::ffi::OsStr;
use std::fs::File;
use std::os::unix::fs::FileExt;
use std::sync::atomic::Ordering;
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use fuser::{
    Errno, FileAttr, FileHandle, FileType, Filesystem, FopenFlags, Generation, INodeNo, LockOwner, OpenAccMode, OpenFlags, RenameFlags,
    ReplyAttr, ReplyCreate, ReplyData, ReplyDirectory, ReplyEmpty, ReplyEntry, ReplyOpen, ReplyStatfs, ReplyWrite, Request, TimeOrNow,
    WriteFlags,
};

use super::catalog::{Entry, parent};
use super::contents::{Download, nameless};
use crate::Outcome;
use crate::features::Features;

/// How long the system may keep an answer about a file.
const FRESH: Duration = Duration::from_secs(1);

/// A file being written: kept here until it is closed.
pub struct Draft {
    file: File,
    dirty: Mutex<bool>,
}

enum Opened {
    Folder(Vec<(u64, bool, String)>),
    Reading(Arc<Download>),
    Writing(Arc<Draft>),
}

type Answer<T = ()> = Result<T, Errno>;

pub struct Folder {
    features: Arc<Features>,
    owner: (u32, u32),
    opened: Arc<Mutex<HashMap<u64, Opened>>>,
    next: std::sync::atomic::AtomicU64,
}

impl Folder {
    pub fn new(features: Arc<Features>, owner: (u32, u32)) -> Self {
        Self { features, owner, opened: Arc::default(), next: std::sync::atomic::AtomicU64::new(1) }
    }

    fn opened(&self) -> MutexGuard<'_, HashMap<u64, Opened>> {
        self.opened.lock().unwrap_or_else(PoisonError::into_inner)
    }

    fn keep(&self, opened: Opened) -> FileHandle {
        let handle = self.next.fetch_add(1, Ordering::Relaxed);
        self.opened().insert(handle, opened);
        FileHandle(handle)
    }

    fn path(&self, number: INodeNo) -> Answer<String> {
        self.features.storage.known().catalog.path(number.0).map(str::to_owned).ok_or(Errno::ENOENT)
    }

    fn child(&self, folder: INodeNo, name: &OsStr) -> Answer<String> {
        Ok(format!("{}/{}", self.path(folder)?, name.to_str().ok_or(Errno::EINVAL)?))
    }

    fn entry(&self, path: &str) -> Answer<Entry> {
        self.features.storage.known().catalog.get(path).cloned().ok_or(Errno::ENOENT)
    }

    fn about(&self, path: &str) -> Answer<FileAttr> {
        let draft = self.features.storage.drafts().get(path).cloned();
        let mut known = self.features.storage.known();
        let entry = known.catalog.get(path).cloned().ok_or(Errno::ENOENT)?;
        let number = known.catalog.number(path);
        drop(known);
        let size = draft.and_then(|draft| Some(draft.file.metadata().ok()?.len())).unwrap_or(entry.size);
        let time = UNIX_EPOCH + Duration::from_secs(entry.modified);
        Ok(FileAttr {
            ino: INodeNo(number),
            size: if entry.folder { 0 } else { size },
            blocks: size.div_ceil(512),
            atime: time,
            mtime: time,
            ctime: time,
            crtime: time,
            kind: if entry.folder { FileType::Directory } else { FileType::RegularFile },
            perm: if entry.folder { 0o700 } else { 0o600 },
            nlink: 1,
            uid: self.owner.0,
            gid: self.owner.1,
            rdev: 0,
            blksize: 128 * 1024,
            flags: 0,
        })
    }

    /// Does something slow without holding up the rest of the folder.
    fn aside(&self, work: impl FnOnce(&Self) + Send + 'static) {
        let folder = Self { features: self.features.clone(), owner: self.owner, opened: self.opened.clone(), next: 0.into() };
        std::thread::spawn(move || work(&folder));
    }

    /// The draft of a file, begun with its content unless `empty`.
    fn draft(&self, path: &str, empty: bool) -> Outcome<Arc<Draft>> {
        if let Some(draft) = self.features.storage.drafts().get(path) {
            if empty {
                draft.file.set_len(0)?;
                *draft.dirty.lock().unwrap_or_else(PoisonError::into_inner) = true;
            }
            return Ok(draft.clone());
        }
        let mut file = nameless(self.features.storage.cache()?)?;
        let entry = self.features.storage.known().catalog.get(path).cloned().ok_or("the file is gone")?;
        if !empty && entry.size > 0 {
            let download = self.features.download(&entry)?;
            download.readers.fetch_add(1, Ordering::SeqCst);
            let result = self.start(&download).copy(&mut file);
            download.readers.fetch_sub(1, Ordering::SeqCst);
            result?;
        }
        let draft = Arc::new(Draft { file, dirty: Mutex::new(empty) });
        self.features.storage.drafts().insert(path.to_owned(), draft.clone());
        Ok(draft)
    }

    /// Has the content come, if nobody did yet.
    fn start<'a>(&self, download: &'a Arc<Download>) -> &'a Arc<Download> {
        if download.claim() {
            let (features, wanted) = (self.features.clone(), download.clone());
            std::thread::spawn(move || features.fetch_content(&wanted));
        }
        download
    }

    /// Sends what was written, if anything was.
    fn send(&self, draft: &Arc<Draft>) -> Outcome {
        let mut dirty = draft.dirty.lock().unwrap_or_else(PoisonError::into_inner);
        if !*dirty {
            return Ok(());
        }
        let path = self.features.storage.drafts().iter().find(|(_, known)| Arc::ptr_eq(known, draft)).map(|(path, _)| path.clone());
        let Some(path) = path else { return Ok(()) };   // removed since
        self.features.store_file(&path, &draft.file)?;
        *dirty = false;
        Ok(())
    }

    fn change(result: Outcome, reply: ReplyEmpty) {
        match result {
            Ok(()) => reply.ok(),
            Err(e) => reply.error(complain(&*e)),
        }
    }
}

fn complain(e: &(dyn std::error::Error + Send + Sync)) -> Errno {
    let text = e.to_string();
    eprintln!("my-phone: the phone's folder: {text}");
    match text.as_str() {
        text if text.starts_with("the phone needs a permission") => Errno::EACCES,
        "the phone no longer has this file" => Errno::ENOENT,
        "the folder is not empty" => Errno::ENOTEMPTY,
        _ => Errno::EIO,
    }
}

/// Answers with a value, or with why there is none.
macro_rules! given {
    ($value:expr, $reply:expr) => {
        match $value {
            Ok(value) => value,
            Err(e) => return $reply.error(e),
        }
    };
}

impl Filesystem for Folder {
    fn lookup(&self, _: &Request, folder: INodeNo, name: &OsStr, reply: ReplyEntry) {
        let about = given!(self.child(folder, name).and_then(|path| self.about(&path)), reply);
        reply.entry(&FRESH, &about, Generation(0));
    }

    fn getattr(&self, _: &Request, number: INodeNo, _: Option<FileHandle>, reply: ReplyAttr) {
        let about = given!(self.path(number).and_then(|path| self.about(&path)), reply);
        reply.attr(&FRESH, &about);
    }

    fn setattr(
        &self, _: &Request, number: INodeNo, _: Option<u32>, _: Option<u32>, _: Option<u32>, size: Option<u64>, _: Option<TimeOrNow>,
        modified: Option<TimeOrNow>, _: Option<SystemTime>, _: Option<FileHandle>, _: Option<SystemTime>, _: Option<SystemTime>,
        _: Option<SystemTime>, _: Option<fuser::BsdFileFlags>, reply: ReplyAttr,
    ) {
        let path = given!(self.path(number), reply);
        self.aside(move |folder| {
            if let Some(size) = size {
                let result = folder.draft(&path, size == 0).and_then(|draft| {
                    draft.file.set_len(size)?;
                    *draft.dirty.lock().unwrap_or_else(PoisonError::into_inner) = true;
                    // Cut without being open: nobody will close it.
                    let open = folder.opened().values().any(|opened| matches!(opened, Opened::Writing(open) if Arc::ptr_eq(open, &draft)));
                    if open { Ok(()) } else { folder.send(&draft).inspect(|()| drop(folder.features.storage.drafts().remove(&path))) }
                });
                if let Err(e) = result {
                    return reply.error(complain(&*e));
                }
            }
            // The phone has no way to be told a time: it only shows here, until the next list.
            if let Some(time) = modified {
                let time = match time {
                    TimeOrNow::SpecificTime(time) => time,
                    TimeOrNow::Now => SystemTime::now(),
                };
                if let Some(entry) = folder.features.storage.known().catalog.get_mut(&path) {
                    entry.modified = time.duration_since(UNIX_EPOCH).unwrap_or_default().as_secs();
                }
            }
            let about = given!(folder.about(&path), reply);
            reply.attr(&FRESH, &about);
        });
    }

    fn mkdir(&self, _: &Request, folder: INodeNo, name: &OsStr, _: u32, _: u32, reply: ReplyEntry) {
        let path = given!(self.child(folder, name), reply);
        if self.entry(&path).is_ok() {
            return reply.error(Errno::EEXIST);
        }
        self.aside(move |folder| {
            if let Err(e) = folder.features.make_folder(&path) {
                return reply.error(complain(&*e));
            }
            let about = given!(folder.about(&path), reply);
            reply.entry(&FRESH, &about, Generation(0));
        });
    }

    fn unlink(&self, _: &Request, folder: INodeNo, name: &OsStr, reply: ReplyEmpty) {
        let path = given!(self.child(folder, name), reply);
        if given!(self.entry(&path), reply).folder {
            return reply.error(Errno::EISDIR);
        }
        self.aside(move |folder| {
            folder.features.storage.drafts().remove(&path);
            Self::change(folder.features.delete_file(&path), reply);
        });
    }

    fn rmdir(&self, _: &Request, folder: INodeNo, name: &OsStr, reply: ReplyEmpty) {
        let path = given!(self.child(folder, name), reply);
        if !given!(self.entry(&path), reply).folder {
            return reply.error(Errno::ENOTDIR);
        }
        if self.features.storage.known().catalog.children(&path).next().is_some() {
            return reply.error(Errno::ENOTEMPTY);
        }
        self.aside(move |folder| Self::change(folder.features.delete_file(&path), reply));
    }

    fn rename(&self, _: &Request, folder: INodeNo, name: &OsStr, to: INodeNo, new: &OsStr, flags: RenameFlags, reply: ReplyEmpty) {
        let from = given!(self.child(folder, name), reply);
        let to = given!(self.child(to, new), reply);
        given!(self.entry(&from), reply);
        if flags.contains(RenameFlags::RENAME_EXCHANGE) {
            return reply.error(Errno::EINVAL);
        }
        if let Ok(there) = self.entry(&to) {
            if flags.contains(RenameFlags::RENAME_NOREPLACE) {
                return reply.error(Errno::EEXIST);
            }
            if there.folder && self.features.storage.known().catalog.children(&to).next().is_some() {
                return reply.error(Errno::ENOTEMPTY);
            }
        }
        self.aside(move |folder| Self::change(folder.features.move_file(&from, &to), reply));
    }

    fn open(&self, _: &Request, number: INodeNo, flags: OpenFlags, reply: ReplyOpen) {
        let path = given!(self.path(number), reply);
        let entry = given!(self.entry(&path), reply);
        let draft = self.features.storage.drafts().get(&path).cloned();
        if flags.acc_mode() == OpenAccMode::O_RDONLY && draft.is_none() {
            return match self.features.download(&entry) {
                Ok(download) => {
                    download.readers.fetch_add(1, Ordering::SeqCst);
                    reply.opened(self.keep(Opened::Reading(download)), FopenFlags::empty());
                }
                Err(e) => reply.error(complain(&*e)),
            };
        }
        let next = self.next.fetch_add(1, Ordering::Relaxed);
        self.aside(move |folder| match draft.map_or_else(|| folder.draft(&path, false), Ok) {
            Ok(draft) => {
                folder.opened().insert(next, Opened::Writing(draft));
                reply.opened(FileHandle(next), FopenFlags::empty());
            }
            Err(e) => reply.error(complain(&*e)),
        });
    }

    fn create(&self, _: &Request, folder: INodeNo, name: &OsStr, _: u32, _: u32, _: i32, reply: ReplyCreate) {
        let path = given!(self.child(folder, name), reply);
        let new = self.entry(&path).is_err();
        if new {
            let now = SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default().as_secs();
            self.features.storage.known().catalog.insert(&path, Entry { modified: now, ..Entry::default() });
        }
        match self.draft(&path, true) {
            Ok(draft) => {
                let about = given!(self.about(&path), reply);
                let handle = self.keep(Opened::Writing(draft));
                reply.created(&FRESH, &about, Generation(0), handle, FopenFlags::empty());
            }
            Err(e) => reply.error(complain(&*e)),
        }
    }

    fn read(&self, _: &Request, _: INodeNo, handle: FileHandle, offset: u64, size: u32, _: OpenFlags, _: Option<LockOwner>, reply: ReplyData) {
        let download = match self.opened().get(&handle.0) {
            Some(Opened::Reading(download)) => download.clone(),
            Some(Opened::Writing(draft)) => {
                let mut bytes = vec![0; size as usize];
                return match draft.file.read_at(&mut bytes, offset) {
                    Ok(got) => reply.data(&bytes[..got]),
                    Err(_) => reply.error(Errno::EIO),
                };
            }
            _ => return reply.error(Errno::EBADF),
        };
        self.start(&download);
        let read = move |download: &Download| match download.read(offset, size as usize) {
            Ok(bytes) => reply.data(&bytes),
            Err(_) => reply.error(Errno::EIO),
        };
        if download.has(offset + u64::from(size)) {
            read(&download);
        } else {
            std::thread::spawn(move || read(&download));
        }
    }

    fn write(
        &self, _: &Request, _: INodeNo, handle: FileHandle, offset: u64, data: &[u8], _: WriteFlags, _: OpenFlags, _: Option<LockOwner>,
        reply: ReplyWrite,
    ) {
        let draft = match self.opened().get(&handle.0) {
            Some(Opened::Writing(draft)) => draft.clone(),
            _ => return reply.error(Errno::EBADF),
        };
        if draft.file.write_all_at(data, offset).is_err() {
            return reply.error(Errno::ENOSPC);
        }
        *draft.dirty.lock().unwrap_or_else(PoisonError::into_inner) = true;
        reply.written(data.len() as u32);
    }

    /// Closing a file sends it: its writer learns whether the phone has it.
    fn flush(&self, _: &Request, _: INodeNo, handle: FileHandle, _: LockOwner, reply: ReplyEmpty) {
        let draft = match self.opened().get(&handle.0) {
            Some(Opened::Writing(draft)) => draft.clone(),
            _ => return reply.ok(),
        };
        self.aside(move |folder| Self::change(folder.send(&draft), reply));
    }

    fn fsync(&self, _: &Request, _: INodeNo, _: FileHandle, _: bool, reply: ReplyEmpty) {
        reply.ok();
    }

    fn release(&self, _: &Request, _: INodeNo, handle: FileHandle, _: OpenFlags, _: Option<LockOwner>, _: bool, reply: ReplyEmpty) {
        let opened = self.opened().remove(&handle.0);
        match opened {
            Some(Opened::Reading(download)) => {
                download.readers.fetch_sub(1, Ordering::SeqCst);
            }
            Some(Opened::Writing(draft)) => {
                let still = self.opened().values().any(|opened| matches!(opened, Opened::Writing(open) if Arc::ptr_eq(open, &draft)));
                if !still {
                    let mut drafts = self.features.storage.drafts();
                    let gone: Vec<String> = drafts.iter().filter(|(_, known)| Arc::ptr_eq(known, &draft)).map(|(path, _)| path.clone()).collect();
                    gone.iter().for_each(|path| drop(drafts.remove(path)));
                    drop(drafts);
                    // Never reached the phone.
                    let mut known = self.features.storage.known();
                    for path in gone {
                        if known.catalog.get(&path).is_some_and(|entry| entry.uri.is_empty()) {
                            known.catalog.remove(&path);
                        }
                    }
                }
            }
            _ => {}
        }
        reply.ok();
    }

    fn opendir(&self, _: &Request, number: INodeNo, _: OpenFlags, reply: ReplyOpen) {
        let path = given!(self.path(number), reply);
        let next = self.next.fetch_add(1, Ordering::Relaxed);
        self.aside(move |folder| {
            folder.features.refresh_files();
            let mut known = folder.features.storage.known();
            let names: Vec<String> = known.catalog.children(&path).cloned().collect();
            let mut list = vec![(known.catalog.number(&path), true, ".".to_owned())];
            let above = if number.0 == 1 { path.clone() } else { parent(&path).to_owned() };
            list.push((known.catalog.number(&above), true, "..".to_owned()));
            for name in names {
                let path = format!("{path}/{name}");
                let is_folder = known.catalog.get(&path).is_some_and(|entry| entry.folder);
                list.push((known.catalog.number(&path), is_folder, name));
            }
            drop(known);
            folder.opened().insert(next, Opened::Folder(list));
            reply.opened(FileHandle(next), FopenFlags::empty());
        });
    }

    fn readdir(&self, _: &Request, _: INodeNo, handle: FileHandle, offset: u64, mut reply: ReplyDirectory) {
        let opened = self.opened();
        let Some(Opened::Folder(list)) = opened.get(&handle.0) else { return reply.error(Errno::EBADF) };
        for (at, (number, folder, name)) in list.iter().enumerate().skip(offset as usize) {
            let kind = if *folder { FileType::Directory } else { FileType::RegularFile };
            if reply.add(INodeNo(*number), at as u64 + 1, kind, name) {
                break;
            }
        }
        reply.ok();
    }

    fn releasedir(&self, _: &Request, _: INodeNo, handle: FileHandle, _: OpenFlags, reply: ReplyEmpty) {
        self.opened().remove(&handle.0);
        reply.ok();
    }

    fn statfs(&self, _: &Request, _: INodeNo, reply: ReplyStatfs) {
        let (free, total) = self.features.storage.known().room;
        let (free, total) = (free / 4096, total / 4096);
        reply.statfs(total, free, free, 0, 0, 4096, 255, 4096);
    }
}
