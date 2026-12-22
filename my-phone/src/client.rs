//! The command line's side of the socket.

use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;

use serde_json::{Value, json};

use crate::{Outcome, socket};

fn open() -> Outcome<UnixStream> {
    UnixStream::connect(socket::path()?).map_err(|e| format!("the daemon does not answer ({e})").into())
}

pub fn watch() -> Outcome {
    for line in BufReader::new(open()?).lines() {
        println!("{}", line?);
    }
    Ok(())
}

pub fn state() -> Outcome {
    let mut line = String::new();
    BufReader::new(open()?).read_line(&mut line)?;
    let first: Value = serde_json::from_str(&line)?;
    println!("{:#}", first["state"]);
    Ok(())
}

pub fn command(name: &str, value: Option<&str>) -> Outcome {
    let mut stream = open()?;
    // Numbers and objects are given as JSON; the rest is text.
    let value = value.map(|value| serde_json::from_str(value).unwrap_or_else(|_| json!(value)));
    writeln!(stream, "{}", json!({ "id": 1, "do": name, "value": value }))?;
    for line in BufReader::new(stream).lines() {
        let answer: Value = serde_json::from_str(&line?)?;
        if answer["id"] == 1 {
            return match answer["error"].as_str() {
                Some(error) => Err(error.into()),
                None => Ok(()),
            };
        }
    }
    Err("the daemon closed the connection".into())
}
