//! My Phone's entries in the session's keyring, each one JSON object by name.

use std::collections::HashMap;

use serde_json::Value;
use zbus::blocking::{Connection, Proxy};
use zbus::zvariant::{OwnedObjectPath, OwnedValue, Value as Variant};

use crate::Outcome;

const SECRETS: &str = "org.freedesktop.secrets";
const ROOT: &str = "/org/freedesktop/secrets";
const DEFAULT: &str = "/org/freedesktop/secrets/aliases/default";

type Secret = (OwnedObjectPath, Vec<u8>, Vec<u8>, String);

fn attributes(name: &str) -> HashMap<&str, &str> {
    HashMap::from([("application", "my-phone"), ("item", name)])
}

fn open() -> Outcome<(Connection, OwnedObjectPath)> {
    let bus = Connection::session()?;
    let service = Proxy::new(&bus, SECRETS, ROOT, "org.freedesktop.Secret.Service")?;
    let (_, session): (OwnedValue, OwnedObjectPath) = service.call("OpenSession", &("plain", Variant::from("")))?;
    Ok((bus, session))
}

/// The entry `name`; `None` when it was never saved.
pub fn load(name: &str) -> Outcome<Option<Value>> {
    let (bus, session) = open()?;
    let service = Proxy::new(&bus, SECRETS, ROOT, "org.freedesktop.Secret.Service")?;
    let (found, locked): (Vec<OwnedObjectPath>, Vec<OwnedObjectPath>) =
        service.call("SearchItems", &(attributes(name),))?;
    let Some(item) = found.first() else {
        return if locked.is_empty() { Ok(None) } else { Err("the keyring is locked".into()) };
    };
    let item = Proxy::new(&bus, SECRETS, item, "org.freedesktop.Secret.Item")?;
    let (secret,): (Secret,) = item.call_method("GetSecret", &(session,))?.body().deserialize()?;
    Ok(Some(serde_json::from_slice(&secret.2)?))
}

/// Saves the entry `name`, in place of an earlier one.
pub fn save(name: &str, value: &Value) -> Outcome {
    let (bus, session) = open()?;
    let properties = HashMap::from([
        ("org.freedesktop.Secret.Item.Label", Variant::from("My Phone")),
        ("org.freedesktop.Secret.Item.Attributes", Variant::from(attributes(name))),
    ]);
    let secret = (session, Vec::<u8>::new(), value.to_string().into_bytes(), "application/json");
    Proxy::new(&bus, SECRETS, DEFAULT, "org.freedesktop.Secret.Collection")?
        .call_method("CreateItem", &(properties, secret, true))?;
    Ok(())
}

/// Removes the entry `name`, if there is one.
pub fn forget(name: &str) -> Outcome {
    let bus = Connection::session()?;
    let service = Proxy::new(&bus, SECRETS, ROOT, "org.freedesktop.Secret.Service")?;
    let (found, locked): (Vec<OwnedObjectPath>, Vec<OwnedObjectPath>) =
        service.call("SearchItems", &(attributes(name),))?;
    if found.is_empty() && !locked.is_empty() {
        return Err("the keyring is locked".into());
    }
    for item in found {
        Proxy::new(&bus, SECRETS, item, "org.freedesktop.Secret.Item")?.call_method("Delete", &())?;
    }
    Ok(())
}
