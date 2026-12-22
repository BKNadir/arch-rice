//! Joining and leaving the phone's network through NetworkManager. The connection is temporary: it is
//! never saved, and the usual networks come back by themselves once it ends.

use std::collections::HashMap;
use std::time::{Duration, Instant};

use zbus::blocking::{Connection, Proxy};
use zbus::zvariant::{OwnedObjectPath, Value};

use crate::Outcome;
use crate::hotspot::Network;

const NM: &str = "org.freedesktop.NetworkManager";
const ROOT: &str = "/org/freedesktop/NetworkManager";
const ACTIVE: &str = "org.freedesktop.NetworkManager.Connection.Active";
const WIFI_DEVICE: u32 = 2;
const ACTIVATED: u32 = 2;
const DEACTIVATED: u32 = 4;
const METERED: i32 = 1;
/// How long a scan may take.
const FRESH_SCAN: Duration = Duration::from_secs(6);

pub struct Wifi {
    bus: Connection,
}

impl Wifi {
    pub fn connect() -> Outcome<Self> {
        Ok(Self { bus: Connection::system()? })
    }

    fn proxy(&self, path: &str, interface: &str) -> Outcome<Proxy<'static>> {
        Ok(zbus::blocking::proxy::Builder::new(&self.bus)
            .destination(NM)?
            .path(path.to_owned())?
            .interface(interface.to_owned())?
            .cache_properties(zbus::proxy::CacheProperties::No)
            .build()?)
    }

    /// The Wi-Fi adapter: its device, seen as a wireless one.
    fn adapter(&self) -> Outcome<(OwnedObjectPath, Proxy<'static>)> {
        let devices: Vec<OwnedObjectPath> = self.proxy(ROOT, NM)?.call("GetDevices", &())?;
        for path in devices {
            let kind: u32 = self.proxy(&path, "org.freedesktop.NetworkManager.Device")?.get_property("DeviceType")?;
            if kind == WIFI_DEVICE {
                let wireless = self.proxy(&path, "org.freedesktop.NetworkManager.Device.Wireless")?;
                return Ok((path, wireless));
            }
        }
        Err("this computer has no Wi-Fi".into())
    }

    fn sees(&self, wireless: &Proxy<'_>, name: &str) -> Outcome<bool> {
        let points: Vec<OwnedObjectPath> = wireless.call("GetAllAccessPoints", &())?;
        Ok(points.iter().any(|point| {
            self.proxy(point, "org.freedesktop.NetworkManager.AccessPoint")
                .and_then(|point| Ok(point.get_property::<Vec<u8>>("Ssid")?))
                .is_ok_and(|found| found == name.as_bytes())
        }))
    }

    /// Whether the network shows up in a fresh scan.
    pub fn is_near(&self, name: &str) -> bool {
        let fresh = || -> Outcome<bool> {
            let (_, wireless) = self.adapter()?;
            let before: i64 = wireless.get_property("LastScan")?;
            let _ = wireless.call_method("RequestScan", &(HashMap::<&str, Value>::new(),));
            let deadline = Instant::now() + FRESH_SCAN;
            while wireless.get_property::<i64>("LastScan")? == before && Instant::now() < deadline {
                std::thread::sleep(Duration::from_millis(200));
            }
            self.sees(&wireless, name)
        };
        fresh().unwrap_or(false)
    }

    /// Scans until the network shows up.
    pub fn wait_for(&self, name: &str, timeout: Duration) -> Outcome {
        let (_, wireless) = self.adapter()?;
        let deadline = Instant::now() + timeout;
        while !self.sees(&wireless, name)? {
            if Instant::now() > deadline {
                return Err("the phone's network did not show up".into());
            }
            // Refused while a scan runs, which serves as well.
            let _ = wireless.call_method("RequestScan", &(HashMap::<&str, Value>::new(),));
            std::thread::sleep(Duration::from_secs(2));
        }
        Ok(())
    }

    /// Joins the network; returns the active connection, to leave it by.
    pub fn join(&self, network: &Network, timeout: Duration) -> Outcome<String> {
        let (device, _) = self.adapter()?;
        let settings: HashMap<&str, HashMap<&str, Value>> = HashMap::from([
            (
                "connection",
                HashMap::from([
                    ("id", Value::from("My Phone")),
                    ("type", Value::from("802-11-wireless")),
                    ("autoconnect", Value::from(false)),
                    ("metered", Value::from(METERED)),
                ]),
            ),
            ("802-11-wireless", HashMap::from([("ssid", Value::from(network.name.as_bytes().to_vec()))])),
            (
                "802-11-wireless-security",
                HashMap::from([
                    ("key-mgmt", Value::from("wpa-psk")),
                    ("psk", Value::from(network.password.as_str())),
                ]),
            ),
        ]);
        let options = HashMap::from([("persist", Value::from("volatile"))]);
        let any = OwnedObjectPath::try_from("/")?;
        let reply = self.proxy(ROOT, NM)?.call_method("AddAndActivateConnection2", &(settings, device, any, options))?;
        let (_, active, _): (OwnedObjectPath, OwnedObjectPath, HashMap<String, Value>) = reply.body().deserialize()?;

        let deadline = Instant::now() + timeout;
        loop {
            // A connection that failed is gone from the bus.
            let state = self.proxy(&active, ACTIVE)?.get_property::<u32>("State").unwrap_or(DEACTIVATED);
            match state {
                ACTIVATED => return Ok(active.to_string()),
                DEACTIVATED => return Err("the phone's network refused the connection".into()),
                _ if Instant::now() > deadline => {
                    let _ = self.leave(&active);
                    return Err("the phone's network did not answer".into());
                }
                _ => std::thread::sleep(Duration::from_millis(300)),
            }
        }
    }

    pub fn is_active(&self, active: &str) -> bool {
        self.proxy(active, ACTIVE).and_then(|p| Ok(p.get_property::<u32>("State")?)).is_ok_and(|s| s == ACTIVATED)
    }

    pub fn leave(&self, active: &str) -> Outcome {
        let active = OwnedObjectPath::try_from(active)?;
        self.proxy(ROOT, NM)?.call_method("DeactivateConnection", &(active,))?;
        Ok(())
    }
}
