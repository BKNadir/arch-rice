//! My Phone: links the phone to the DE. This daemon talks to the phone and publishes what it knows on a
//! socket; the Quickshell interface shows it and sends commands back.
//!
//!   my-phone                         run the daemon
//!   my-phone state | watch           print the current state, or follow every change
//!   my-phone do <command> [value]    ask the daemon to do something

mod account;
mod bluez;
mod client;
mod hotspot;
mod hub;
mod identity;
mod keyring;
mod link;
mod pipe;
mod proto;
mod relay;
mod rfcomm;
mod socket;
mod token;
mod values;
mod wifi;
mod xml;

use std::process::ExitCode;
use std::sync::Arc;

/// Checks the way to the phone through the relay, without the daemon.
fn check() -> Outcome {
    let (link, _events) = link::Link::new(relay::Client::new(identity::Identity::load()?));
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

fn daemon() -> Outcome {
    let hub = Arc::new(hub::Hub::default());
    let phone = Arc::new(bluez::Phone::connect(hub.clone())?);
    let listener = socket::listen()?;
    let watcher = phone.clone();
    std::thread::spawn(move || watcher.watch_hotspot());
    let commands = phone.clone();
    std::thread::spawn(move || socket::serve(&listener, &hub, move |name, value| commands.command(name, value)));
    phone.follow()
}
