//! Bluetooth channels to a service on the phone. BlueZ connects them and hands the socket over through a
//! profile object this daemon registers.

use std::collections::HashMap;
use std::io::{Read, Write};
use std::os::fd::OwnedFd;
use std::os::unix::net::UnixStream;
use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Mutex, PoisonError};
use std::time::{Duration, Instant};

use zbus::blocking::{Connection, Proxy};
use zbus::zvariant::{self, ObjectPath, OwnedObjectPath, OwnedValue, Value};

use crate::Outcome;
use crate::proto::{put_varint, take_varint};

const CONNECT_TIMEOUT: Duration = Duration::from_secs(30);
/// No answer on these channels comes near this size.
const LARGEST_FRAME: u64 = 64 * 1024;

struct Handler(Mutex<Sender<OwnedFd>>);

#[zbus::interface(name = "org.bluez.Profile1")]
impl Handler {
    fn new_connection(&self, _device: OwnedObjectPath, fd: zvariant::OwnedFd, _options: HashMap<String, OwnedValue>) {
        let _ = self.0.lock().unwrap_or_else(PoisonError::into_inner).send(fd.into());
    }

    fn request_disconnection(&self, _device: OwnedObjectPath) {}

    fn release(&self) {}
}

/// An open channel, closed when dropped.
pub struct Channel {
    stream: UnixStream,
    unread: Vec<u8>,
    /// The bus connection holds the profile: BlueZ forgets it with the connection.
    _bus: Connection,
}

impl Channel {
    /// Connects to `service` on the phone at the BlueZ path `phone`.
    pub fn open(phone: &str, service: &str) -> Outcome<Self> {
        let bus = Connection::system()?;
        let (sender, opened): (_, Receiver<OwnedFd>) = channel();
        let path = ObjectPath::try_from("/org/simplearch/myphone/profile")?;
        bus.object_server().at(&path, Handler(Mutex::new(sender)))?;
        let options = HashMap::from([
            ("Role", Value::from("client")),
            ("AutoConnect", Value::from(false)),
            ("RequireAuthentication", Value::from(true)),
        ]);
        Proxy::new(&bus, "org.bluez", "/org/bluez", "org.bluez.ProfileManager1")?
            .call_method("RegisterProfile", &(&path, service, options))?;

        let (caller, phone, service) = (bus.clone(), phone.to_owned(), service.to_owned());
        let (failed, failure) = channel();
        std::thread::spawn(move || {
            let connected = Proxy::new(&caller, "org.bluez", phone, "org.bluez.Device1")
                .and_then(|device| device.call_method("ConnectProfile", &(service,)));
            if let Err(e) = connected {
                let _ = failed.send(e.to_string());
            }
        });
        let deadline = Instant::now() + CONNECT_TIMEOUT;
        let socket = loop {
            if let Ok(socket) = opened.recv_timeout(Duration::from_millis(50)) {
                break socket;
            }
            if let Ok(reason) = failure.try_recv() {
                return Err(format!("the phone's Bluetooth service did not open: {reason}").into());
            }
            if Instant::now() > deadline {
                return Err("the phone's Bluetooth service did not answer".into());
            }
        };
        let stream = UnixStream::from(socket);
        stream.set_nonblocking(false)?;
        Ok(Self { stream, unread: Vec::new(), _bus: bus })
    }

    /// Sends one message behind its length.
    pub fn send(&mut self, message: &[u8]) -> Outcome {
        let mut frame = Vec::with_capacity(message.len() + 5);
        put_varint(&mut frame, message.len() as u64);
        frame.extend_from_slice(message);
        Ok(self.stream.write_all(&frame)?)
    }

    /// The next whole message.
    pub fn receive(&mut self, timeout: Duration) -> Outcome<Vec<u8>> {
        let deadline = Instant::now() + timeout;
        loop {
            if let Some(message) = take_frame(&mut self.unread)? {
                return Ok(message);
            }
            let left = deadline.saturating_duration_since(Instant::now());
            if left.is_zero() {
                return Err("the phone did not answer".into());
            }
            self.stream.set_read_timeout(Some(left))?;
            let mut piece = [0; 4096];
            match self.stream.read(&mut piece) {
                Ok(0) => return Err("the phone closed the channel".into()),
                Ok(length) => self.unread.extend_from_slice(&piece[..length]),
                Err(e) if matches!(e.kind(), std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut) => {}
                Err(e) => return Err(e.into()),
            }
        }
    }
}

impl Drop for Channel {
    fn drop(&mut self) {
        let _ = self.stream.shutdown(std::net::Shutdown::Both);
    }
}

fn take_frame(unread: &mut Vec<u8>) -> Outcome<Option<Vec<u8>>> {
    let Some((length, header)) = take_varint(unread)? else { return Ok(None) };
    if length > LARGEST_FRAME {
        return Err("the phone's answer is too large".into());
    }
    let end = header + length as usize;
    if unread.len() < end {
        return Ok(None);
    }
    let message = unread[header..end].to_vec();
    unread.drain(..end);
    Ok(Some(message))
}

#[cfg(test)]
mod tests {
    use super::take_frame;

    #[test]
    fn frames_are_cut_out_of_a_stream_of_pieces() {
        let mut unread = vec![3, b'a', b'b'];
        assert_eq!(take_frame(&mut unread).unwrap(), None);
        unread.extend([b'c', 1, b'd', 200]);
        assert_eq!(take_frame(&mut unread).unwrap().unwrap(), b"abc");
        assert_eq!(take_frame(&mut unread).unwrap().unwrap(), b"d");
        assert_eq!(take_frame(&mut unread).unwrap(), None);
    }
}
