//! My Phone: links the phone to the DE. This daemon talks to the phone and publishes what it knows on a
//! socket; the Quickshell interface shows it and sends commands back.
//!
//!   my-phone                         run the daemon
//!   my-phone state | watch           print the current state, or follow every change
//!   my-phone do <command> [value]    ask the daemon to do something

mod account;
mod banners;
mod bluez;
mod browser;
mod calls;
mod client;
mod clipboard;
mod companion;
mod covers;
mod direct;
mod features;
mod files;
mod hotspot;
mod hub;
mod identity;
mod keyring;
mod link;
mod pipe;
mod players;
mod proto;
mod relay;
mod rfcomm;
mod screen;
mod settings;
mod setup;
mod socket;
mod status;
mod storage;
mod tables;
mod token;
mod values;
mod wifi;
mod xml;

use std::process::ExitCode;
use std::sync::Arc;

/// Checks the way to the phone through the relay, without the daemon.
fn check() -> Outcome {
    let (link, _events) = link::Link::new(relay::Client::new(identity::Identity::load()?, &relay::MAIN));
    let runner = link.clone();
    std::thread::spawn(move || runner.run());
    link.reach()?;
    println!("the phone is on the relay");
    link.validate()?;
    println!("the phone answers");
    Ok(())
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let args: Vec<&str> = args.iter().map(String::as_str).collect();
    let result = match args[..] {
        [] => daemon(),
        ["check"] => check(),
        ["state"] => client::state(),
        ["watch"] => client::watch(),
        ["do", command] => client::command(command, None),
        ["do", command, value] => client::command(command, Some(value)),
        _ => Err("usage: my-phone [check | state | watch | do <command> [value]]".into()),
    };
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("my-phone: {e}");
            ExitCode::FAILURE
        }
    }
}

type Outcome<T = ()> = Result<T, Box<dyn std::error::Error + Send + Sync>>;

/// Starts the link through the relay; the Bluetooth part works without it.
fn relay_link(hub: &Arc<hub::Hub>) -> Outcome<Arc<features::Features>> {
    let identity = identity::Identity::load()?;
    let device = identity.device.clone();
    let phone = identity.phone.clone();
    let (link, events) = link::Link::new(relay::Client::new(identity, &relay::MAIN));
    let features = Arc::new(features::Features::new(link.clone(), hub.clone(), &device)?);
    let follower = features.clone();
    std::thread::spawn(move || follower.follow(events));
    let runner = link.clone();
    std::thread::spawn(move || runner.run());
    let watcher = features.clone();
    std::thread::spawn(move || watcher.watch_clipboard());
    let listener = features.clone();
    std::thread::spawn(move || listener.watch_banners());
    std::thread::spawn(move || link.keep());
    let files = features.clone();
    std::thread::spawn(move || match setup::companion(&phone) {
        Ok(identity) => {
            let (companion, events) = companion::Companion::new(identity);
            let (runner, keeper) = (companion.link.clone(), companion.link.clone());
            let _ = files.companion.set(companion);
            std::thread::spawn(move || runner.run());
            std::thread::spawn(move || keeper.keep());
            files.follow_companion(events);
        }
        Err(e) => eprintln!("my-phone: no way for files: {e}"),
    });
    Ok(features)
}

fn daemon() -> Outcome {
    let hub = Arc::new(hub::Hub::default());
    hub.set("linked", serde_json::json!(false));
    let phone = Arc::new(bluez::Phone::connect(hub.clone())?);
    let listener = socket::listen()?;
    // This is the only service now that it listens.
    storage::clean();
    let watcher = phone.clone();
    std::thread::spawn(move || watcher.watch_hotspot());
    let caller = phone.clone();
    std::thread::spawn(move || caller.connect_at_start());
    let features = relay_link(&hub).inspect_err(|e| eprintln!("my-phone: no link through the relay: {e}")).ok();
    if let Some(features) = features.clone() {
        let _ = phone.resume.set(Box::new(move |key| {
            if let Err(e) = features.play("play", key) {
                eprintln!("my-phone: the music did not start again: {e}");
            }
        }));
    }
    let commands = phone.clone();
    let setup = Arc::new(setup::Setup::new(hub.clone()));
    let calls = Arc::new(calls::Calls::new(hub.clone())?);
    let follower = calls.clone();
    std::thread::spawn(move || follower.follow());
    std::thread::spawn(move || {
        socket::serve(&listener, &hub, move |name, value| {
            // The Bluetooth part knows these; the rest goes through the relay.
            if ["media.", "hotspot.", "sound."].iter().any(|group| name.starts_with(group)) || ["phone.connect", "phone.disconnect"].contains(&name) {
                return commands.command(name, value);
            }
            if name.starts_with("setup.") {
                return setup.command(name);
            }
            if name.starts_with("call.") {
                return calls.command(name, value);
            }
            features.as_ref().ok_or("this computer is not linked to the phone yet")?.command(name, value)
        });
    });
    phone.follow()
}
