//! This computer's second place on the account. The phone keeps the direct line, which files travel over, for
//! a client that says it takes files; that client has its own identity and its own way through the relay.

use std::sync::mpsc::Receiver;
use std::sync::{Arc, Condvar, Mutex, PoisonError};
use std::time::Duration;

use crate::Outcome;
use crate::features::Features;
use crate::identity::Identity;
use crate::link::{Event, Link};
use crate::relay::{COMPANION, Client};

/// How far the phone went with the companion since it joined.
#[derive(Default, Clone, Copy, PartialEq, PartialOrd)]
pub enum Stage {
    #[default]
    Away,
    /// Both sides know what the other supports.
    Met,
    /// The phone takes requests for a direct line.
    Open,
}

pub struct Companion {
    pub link: Arc<Link>,
    pub device: String,
    stage: Mutex<Stage>,
    changed: Condvar,
}

impl Companion {
    pub fn new(identity: Identity) -> (Self, Receiver<Event>) {
        let device = identity.device.clone();
        let (link, events) = Link::new(Client::new(identity, &COMPANION));
        (Self { link, device, stage: Mutex::default(), changed: Condvar::new() }, events)
    }

    pub fn set(&self, stage: Stage) {
        *self.stage.lock().unwrap_or_else(PoisonError::into_inner) = stage;
        self.changed.notify_all();
    }

    /// Whether the phone reaches `stage` within `patience`.
    pub fn reaches(&self, stage: Stage, patience: Duration) -> bool {
        let now = self.stage.lock().unwrap_or_else(PoisonError::into_inner);
        let waited = self.changed.wait_timeout_while(now, patience, |now| *now < stage);
        *waited.unwrap_or_else(PoisonError::into_inner).0 >= stage
    }
}

impl Features {
    pub fn companion(&self) -> Outcome<&Companion> {
        Ok(self.companion.get().ok_or("this computer cannot exchange files yet")?)
    }

    /// Follows the companion's link, for ever.
    pub fn follow_companion(self: &Arc<Self>, events: Receiver<Event>) {
        for event in events {
            let Ok(companion) = self.companion() else { return };
            match event {
                Event::Present(false) => companion.set(Stage::Away),
                Event::Present(true) => {
                    self.link.hurry();
                    let this = self.clone();
                    std::thread::spawn(move || {
                        let Ok(companion) = this.companion() else { return };
                        match companion.link.validate() {
                            Ok(()) => {
                                companion.set(Stage::Met);
                                if let Err(e) = this.prepare_files() {
                                    eprintln!("my-phone: preparing file exchange: {e}");
                                }
                            }
                            Err(e) => eprintln!("my-phone: meeting the phone for files: {e}"),
                        }
                    });
                }
                Event::Request(message) => {
                    let result = if message.platform { self.platform(&companion.link, &message) } else { companion.link.refuse(&message) };
                    if let Err(e) = result {
                        eprintln!("my-phone: answering the phone: {e}");
                    }
                }
            }
        }
    }
}
