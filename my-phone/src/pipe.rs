//! The relay hub's WebSocket: MessagePack arrays, each behind its length, both ways (SignalR).

use std::collections::VecDeque;
use std::io::{ErrorKind, Read, Write};
use std::net::{TcpStream, UdpSocket};
use std::os::unix::net::UnixStream;
use std::sync::{Arc, Mutex, PoisonError};
use std::time::{Duration, Instant};

use rmpv::Value;
use rustix::event::{PollFd, PollFlags, Timespec, poll};
use tungstenite::client::IntoClientRequest;
use tungstenite::http::{HeaderName, HeaderValue};
use tungstenite::protocol::WebSocketConfig;
use tungstenite::stream::MaybeTlsStream;
use tungstenite::{Error, Message, WebSocket};

use crate::Outcome;
use crate::proto::{put_varint, take_varint};

const PING: Duration = Duration::from_secs(15);
const SILENCE: Duration = Duration::from_secs(30);
/// How often the way to the network is looked at.
const LOOK: Duration = Duration::from_secs(3);
const HANDSHAKE_END: u8 = 0x1e;
/// More than any photo or file part the phone sends at once.
const LARGEST: usize = 512 * 1024 * 1024;

/// Queues frames for the hub from any thread.
#[derive(Clone)]
pub struct Sender {
    queue: Arc<Mutex<VecDeque<Vec<u8>>>>,
    bell: Arc<UnixStream>,
}

impl Sender {
    pub fn send(&self, frame: &Value) -> Outcome {
        self.queue.lock().unwrap_or_else(PoisonError::into_inner).push_back(pack(frame)?);
        // A full pipe already rings.
        let _ = (&*self.bell).write(&[1]);
        Ok(())
    }
}

pub struct Pipe {
    socket: WebSocket<MaybeTlsStream<TcpStream>>,
    sender: Sender,
    bell: UnixStream,
    input: Vec<u8>,
}

fn pack(frame: &Value) -> Outcome<Vec<u8>> {
    let mut body = Vec::new();
    rmpv::encode::write_value(&mut body, frame)?;
    let mut out = Vec::with_capacity(body.len() + 5);
    put_varint(&mut out, body.len() as u64);
    out.extend_from_slice(&body);
    Ok(out)
}

/// Takes the first whole frame off `input`.
fn unpack(input: &mut Vec<u8>) -> Outcome<Option<Value>> {
    let Some((length, start)) = take_varint(input)? else { return Ok(None) };
    let end = start + usize::try_from(length)?;
    if input.len() < end {
        return Ok(None);
    }
    let frame = rmpv::decode::read_value(&mut &input[start..end])?;
    input.drain(..end);
    Ok(Some(frame))
}

fn tcp(stream: &MaybeTlsStream<TcpStream>) -> Outcome<&TcpStream> {
    match stream {
        MaybeTlsStream::Plain(stream) => Ok(stream),
        MaybeTlsStream::Rustls(stream) => Ok(&stream.sock),
        _ => Err("the connection has an unknown form".into()),
    }
}

fn would_block(error: &Error) -> bool {
    matches!(error, Error::Io(e) if e.kind() == ErrorKind::WouldBlock)
}

/// What a connection says when it ends because the computer's way to the network is another one now.
pub const MOVED: &str = "the network changed";

/// Whether a connection to the same place would leave by another address today: another Wi-Fi, a VPN going up or down.
fn moved(stream: &TcpStream) -> Outcome<bool> {
    let (own, peer) = (stream.local_addr()?, stream.peer_addr()?);
    let probe = UdpSocket::bind(if own.is_ipv4() { "0.0.0.0:0" } else { "[::]:0" })?;
    // Nothing is sent; without any network there is nowhere to move to yet.
    Ok(probe.connect(peer).is_ok() && probe.local_addr()?.ip() != own.ip())
}

impl Pipe {
    pub fn open(address: &str, headers: &[(&'static str, String)]) -> Outcome<Self> {
        let mut request = address.into_client_request()?;
        for (name, value) in headers {
            request.headers_mut().insert(HeaderName::from_bytes(name.as_bytes())?, HeaderValue::from_str(value)?);
        }
        let config = WebSocketConfig::default().max_message_size(Some(LARGEST)).max_frame_size(Some(LARGEST));
        let (mut socket, _) = tungstenite::client::connect_with_config(request, Some(config), 0)?;
        tcp(socket.get_ref())?.set_read_timeout(Some(SILENCE))?;

        let mut hello = br#"{"protocol":"messagepack","version":2}"#.to_vec();
        hello.push(HANDSHAKE_END);
        socket.send(Message::Binary(hello.into()))?;
        let mut input = Vec::new();
        let end = loop {
            if let Some(end) = input.iter().position(|byte| *byte == HANDSHAKE_END) {
                break end;
            }
            match socket.read()? {
                Message::Binary(data) => input.extend_from_slice(&data),
                Message::Text(text) => input.extend_from_slice(text.as_bytes()),
                Message::Close(_) => return Err("the hub closed the connection".into()),
                _ => {}
            }
        };
        let answer: serde_json::Value = serde_json::from_slice(&input[..end])?;
        if let Some(error) = answer["error"].as_str() {
            return Err(format!("the hub refused this computer: {error}").into());
        }
        input.drain(..=end);

        tcp(socket.get_ref())?.set_nonblocking(true)?;
        let (bell, ring) = UnixStream::pair()?;
        bell.set_nonblocking(true)?;
        ring.set_nonblocking(true)?;
        let sender = Sender { queue: Arc::default(), bell: Arc::new(ring) };
        Ok(Self { socket, sender, bell, input })
    }

    pub fn sender(&self) -> Sender {
        self.sender.clone()
    }

    /// Carries frames both ways until the connection ends; `receive` must not block.
    pub fn run(mut self, mut receive: impl FnMut(Value) -> Outcome) -> Outcome {
        let mut heard = Instant::now();
        let mut pinged = Instant::now();
        let mut looked = Instant::now();
        loop {
            while let Some(frame) = unpack(&mut self.input)? {
                receive(frame)?;
            }
            if pinged.elapsed() >= PING {
                pinged = Instant::now();
                self.sender.send(&Value::Array(vec![6.into()]))?;
            }
            if looked.elapsed() >= LOOK {
                looked = Instant::now();
                if moved(tcp(self.socket.get_ref())?)? {
                    return Err(MOVED.into());
                }
            }
            if heard.elapsed() >= SILENCE {
                return Err("the hub went silent".into());
            }

            let queued = std::mem::take(&mut *self.sender.queue.lock().unwrap_or_else(PoisonError::into_inner));
            for frame in queued {
                match self.socket.write(Message::Binary(frame.into())) {
                    Err(e) if !would_block(&e) => return Err(e.into()),
                    _ => {}
                }
            }
            let unsent = match self.socket.flush() {
                Ok(()) => false,
                Err(e) if would_block(&e) => true,
                Err(e) => return Err(e.into()),
            };

            match self.socket.read() {
                Ok(message) => {
                    heard = Instant::now();
                    match message {
                        Message::Binary(data) => self.input.extend_from_slice(&data),
                        Message::Close(_) => return Err("the hub closed the connection".into()),
                        _ => {}
                    }
                    continue;
                }
                Err(e) if would_block(&e) => {}
                Err(e) => return Err(e.into()),
            }
            self.wait(unsent)?;
        }
    }

    /// Sleeps until the hub or this computer has something to say, or a ping is due.
    fn wait(&mut self, unsent: bool) -> Outcome {
        let stream = tcp(self.socket.get_ref())?;
        let wanted = if unsent { PollFlags::IN | PollFlags::OUT } else { PollFlags::IN };
        let mut watched = [PollFd::new(stream, wanted), PollFd::new(&self.bell, PollFlags::IN)];
        match poll(&mut watched, Some(&Timespec { tv_sec: 5, tv_nsec: 0 })) {
            Ok(_) | Err(rustix::io::Errno::INTR) => {}
            Err(e) => return Err(e.into()),
        }
        let mut rings = [0; 64];
        while self.bell.read(&mut rings).is_ok_and(|count| count > 0) {}
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn frames_come_out_whole_and_in_order() {
        let first = Value::Array(vec![6.into()]);
        let second = Value::Array(vec![1.into(), "x".repeat(300).into()]);
        let bytes = [pack(&first).unwrap(), pack(&second).unwrap()].concat();
        let mut input = bytes[..bytes.len() - 1].to_vec();
        assert_eq!(unpack(&mut input).unwrap(), Some(first));
        assert_eq!(unpack(&mut input).unwrap(), None);
        input.push(bytes[bytes.len() - 1]);
        assert_eq!(unpack(&mut input).unwrap(), Some(second));
        assert!(input.is_empty());
    }

    #[test]
    fn a_connection_whose_way_is_the_same_has_not_moved() {
        let there = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let here = TcpStream::connect(there.local_addr().unwrap()).unwrap();
        assert!(!moved(&here).unwrap());
    }
}
