//! The channel of the phone's sound, played by the desktop.

use std::io::Write;
use std::process::{Child, ChildStdin, Command, Stdio};

use crate::Outcome;
use crate::direct::flow::Reader;
use crate::screen::decode;

const VERSION: u32 = 7;
const OFFER: u8 = 1;
pub const CHOICE: u8 = 2;
pub const CONTROL: u8 = 3;
const DATA: u8 = 4;
const START: u32 = 0x10;

const OPUS: u32 = 0;
const PCM: u32 = 1;

/// The program that plays, and what goes into it.
struct Player {
    child: Child,
    input: ChildStdin,
    /// Nothing when the phone sends plain samples.
    decoder: Option<decode::Sound>,
}

impl Player {
    fn new(channels: u32, rate: u32, plain: Option<(u32, u32)>) -> Outcome<Self> {
        let format = match plain {
            None | Some((2, 0)) => "s16",
            Some((3, 0)) => "s24",
            Some((4, 0)) => "s32",
            Some((4, _)) => "f32",
            Some(_) => return Err("the phone's sound has an unknown form".into()),
        };
        let decoder = plain.is_none().then(|| decode::Sound::new(rate, channels)).transpose()?;
        let mut child = Command::new("pw-cat")
            .args(["--playback", "--raw", "--latency", "40ms", "--format", format])
            .args(["--rate", &rate.to_string(), "--channels", &channels.to_string()])
            .args(["--properties", r#"{"application.name":"My Phone","media.name":"My Phone"}"#, "-"])
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()?;
        let input = child.stdin.take().ok_or("the player takes nothing")?;
        Ok(Self { child, input, decoder })
    }

    fn play(&mut self, data: &[u8]) -> Outcome {
        match &mut self.decoder {
            None => self.input.write_all(data)?,
            Some(decoder) => {
                let samples: Vec<u8> = decoder.decode(data)?.iter().flat_map(|sample| sample.to_le_bytes()).collect();
                self.input.write_all(&samples)?;
            }
        }
        Ok(())
    }
}

impl Drop for Player {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

#[derive(Default)]
pub struct Sound(Option<Player>);

impl Sound {
    /// Reads one packet; returns the replies, each with its step.
    pub fn receive(&mut self, step: u8, content: &[u8]) -> Outcome<Vec<(u8, Vec<u8>)>> {
        let mut reader = Reader(content);
        match step {
            OFFER => {
                let version = reader.u32()?;
                if version != VERSION {
                    return Err(format!("the phone speaks version {version} of the sound").into());
                }
                reader.take(8)?;
                let mut best: Option<(u32, u32, u32, Option<(u32, u32)>)> = None;
                for _ in 0..reader.u32()? {
                    let (channels, rate, codec) = (reader.u32()?, reader.u32()?, reader.u32()?);
                    let plain = (codec == PCM).then(|| Outcome::Ok((reader.u32()?, reader.u32()?))).transpose()?;
                    let usable = matches!(codec, OPUS | PCM) && (1..=2).contains(&channels);
                    // Compressed first, it is lighter on the network.
                    let value = |(codec, rate, channels, _): (u32, u32, u32, _)| (std::cmp::Reverse(codec), rate, channels);
                    let this = (codec, rate, channels, plain);
                    if usable && best.is_none_or(|best| value(this) > value(best)) {
                        best = Some(this);
                    }
                }
                let (codec, rate, channels, plain) = best.unwrap_or((OPUS, 48_000, 2, None));
                self.0 = Some(Player::new(channels, rate, plain)?);
                let mut choice = vec![rand::random::<u32>(), channels, rate, codec];
                choice.extend(plain.into_iter().flat_map(|(bytes, float)| [bytes, float]));
                let choice = choice.iter().flat_map(|value| value.to_le_bytes()).collect();
                Ok(vec![(CHOICE, choice), (CONTROL, START.to_le_bytes().to_vec())])
            }
            DATA => {
                reader.take(16)?;
                let length = reader.size()?;
                let data = reader.take(length)?;
                if let Some(player) = &mut self.0 {
                    player.play(data)?;
                }
                Ok(Vec::new())
            }
            _ => Ok(Vec::new()),
        }
    }
}
