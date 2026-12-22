//! The daemon's socket, `$XDG_RUNTIME_DIR/my-phone.sock`: JSON lines both ways. A client sends
//! `{"id": 1, "do": "media.next", "value": ...}` and gets `{"id": 1, "ok": true}` or an `error`.

use std::io::{self, BufRead, BufReader, Read, Write};
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::PathBuf;
use std::sync::mpsc::SyncSender;

use serde_json::{Value, json};

use crate::Outcome;
use crate::hub::Hub;

const LONGEST_REQUEST: u64 = 1024 * 1024;

pub fn path() -> io::Result<PathBuf> {
    let dir = std::env::var_os("XDG_RUNTIME_DIR").ok_or_else(|| io::Error::other("XDG_RUNTIME_DIR is not set"))?;
    Ok(PathBuf::from(dir).join("my-phone.sock"))
}

/// Opens the socket, unless another daemon answers on it.
pub fn listen() -> Outcome<UnixListener> {
    let path = path()?;
    if UnixStream::connect(&path).is_ok() {
        return Err("the daemon already runs".into());
    }
    let _ = std::fs::remove_file(&path);
    let listener = UnixListener::bind(&path)?;
    std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o600))?;
    Ok(listener)
}

pub fn serve(
    listener: &UnixListener,
    hub: &Hub,
    run: impl Fn(&str, &Value) -> Outcome + Clone + Send + 'static,
) {
    for stream in listener.incoming().flatten() {
        let Ok(mut output) = stream.try_clone() else { continue };
        let (answers, lines) = hub.follow();
        std::thread::spawn(move || {
            for line in lines {
                if writeln!(output, "{line}").is_err() {
                    break;
                }
            }
            let _ = output.shutdown(std::net::Shutdown::Both);
        });
        let run = run.clone();
        std::thread::spawn(move || {
            requests(&stream, &answers, &run);
            let _ = stream.shutdown(std::net::Shutdown::Both);
        });
    }
}

fn requests(
    stream: &UnixStream,
    answers: &SyncSender<String>,
    run: &(impl Fn(&str, &Value) -> Outcome + Clone + Send + 'static),
) {
    let mut input = BufReader::new(stream);
    loop {
        let mut line = String::new();
        match input.by_ref().take(LONGEST_REQUEST).read_line(&mut line) {
            Ok(_) if line.ends_with('\n') => {}
            _ => return,
        }
        // Each command has its own thread: a phone that answers late must not hold up the others.
        let (answers, run) = (answers.clone(), run.clone());
        std::thread::spawn(move || {
            let request: Value = serde_json::from_str(&line).unwrap_or(Value::Null);
            let result = match request["do"].as_str() {
                Some(name) => run(name, &request["value"]),
                None => Err("not a request".into()),
            };
            let answer = match result {
                Ok(()) => json!({ "id": request["id"], "ok": true }),
                Err(e) => json!({ "id": request["id"], "error": e.to_string() }),
            };
            let _ = answers.try_send(answer.to_string());
        });
    }
}

