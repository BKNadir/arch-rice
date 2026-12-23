//! Linking this computer to the phone, and unlinking it: the Microsoft sign-in, this computer's own
//! identity on the account, then the code the phone scans. The topic `setup` says where it stands.

use std::os::unix::process::CommandExt;
use std::process::Command;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Arc;
use std::time::Duration;

use base64::prelude::{BASE64_STANDARD, Engine as _};
use p384::ecdsa::SigningKey;
use p384::pkcs8::EncodePrivateKey;
use qrcode::{Color, QrCode};
use serde_json::{Value, json};

use crate::account::Account;
use crate::hub::Hub;
use crate::identity::{Identity, certificate_key, new_key};
use crate::relay::{Access, App, CLIENT, COMPANION, MAIN, SCOPE, SYSTEM_VERSION, Service, guid};
use crate::{Outcome, browser, keyring, token};

const DEVICES: &str = "DeviceAuthProxy";
const SESSIONS: &str = "DevicePairingProxy/PairingSessions";
const POLL: Duration = Duration::from_secs(2);
/// How many calls in a row may fail before the pairing ends.
const PATIENCE: u32 = 5;
const STOPPED: &str = "the linking was stopped";

pub struct Setup {
    hub: Arc<Hub>,
    /// The number of the linking in progress: another number stops it.
    run: AtomicU64,
    busy: AtomicBool,
    /// Set when the user asks for a new confirmation code.
    again: AtomicBool,
}

/// This computer's new identity, on its way into the account.
struct Computer {
    service: Service,
    logical_device: String,
    device: String,
    sign_in_key: SigningKey,
    sign_in_certificate: String,
    key: SigningKey,
    certificate: String,
    owner: String,
    relay: String,
}

/// The code as rows of `1` (dark) and `0`.
fn picture(text: &str) -> Outcome<Vec<String>> {
    let code = QrCode::new(text)?;
    let dark = |color: &Color| if *color == Color::Dark { '1' } else { '0' };
    Ok(code.to_colors().chunks(code.width()).map(|row| row.iter().map(dark).collect()).collect())
}

/// The phone writes its certificate on several lines.
fn one_line(certificate: &str) -> String {
    certificate.split_whitespace().collect()
}

fn computer_name() -> String {
    let name = std::fs::read_to_string("/proc/sys/kernel/hostname").unwrap_or_default();
    let name = name.trim();
    if name.is_empty() { "Linux".into() } else { name.into() }
}

fn devices(action: &str, rest: &str) -> String {
    format!("{DEVICES}/{action}?api-version=1.5.0{rest}")
}

/// How this computer presents itself on the account.
fn about(app: &App, certificate: &str) -> Value {
    json!({
        "metadata": {
            "capabilities": app.capabilities,
            "clientType": app.kind,
            "clientVersion": app.version,
            "consentVersion": 0,
            "customData": "",
            "displayName": computer_name(),
            "isEnabled": true,
            "manufacture": "Unknown",
            "modelName": "Unknown",
            "modelVersion": "Unknown",
            "osName": "Windows",
            "osVersion": SYSTEM_VERSION,
        },
        "certificates": { "SelfSigned": [certificate] },
    })
}

/// Starts the daemon again in this process: every part then uses the new identity, or none.
fn restart() -> Outcome {
    let program = std::env::current_exe()?;
    // An update may have replaced the file since the start.
    let program = program.to_string_lossy().trim_end_matches(" (deleted)").to_owned();
    Err(Command::new(program).exec().into())
}

/// Puts the present link aside once, the first time another one replaces it.
fn keep_aside() -> Outcome {
    for name in ["identity", "account"] {
        let aside = format!("{name}-before");
        if let (Some(value), None) = (keyring::load(name)?, keyring::load(&aside)?) {
            keyring::save(&aside, &value)?;
        }
    }
    Ok(())
}

impl Computer {
    /// Makes this computer known to the account, under a new identity.
    fn enroll(owner: String, app: &'static App) -> Outcome<Self> {
        let (logical_device, device) = (guid(), guid());
        let service = Service::new(logical_device.clone(), app);
        let (sign_in_key, sign_in_certificate) = new_key(&device)?;
        let sign_in_certificate = BASE64_STANDARD.encode(sign_in_certificate);
        let relay = service.enter(&owner, "CreateIdentity", &device, |nonce| {
            token::prove(&device, &sign_in_key, &sign_in_certificate, nonce)
        })?;
        let (key, certificate) = new_key(&format!("trust_{device}"))?;
        let certificate = BASE64_STANDARD.encode(certificate);
        let computer = Self {
            service, logical_device, device, sign_in_key, sign_in_certificate, key, certificate, owner, relay,
        };
        let about = about(app, &computer.certificate);
        computer.service.call("POST", &devices("EnrollDevice", "&pop-device-key="), computer.access(), Some(&about))?;
        Ok(computer)
    }

    fn access(&self) -> Access<'_> {
        Access::Computer { owner: &self.owner, relay: &self.relay }
    }

    /// Takes this computer, and nothing else, off the account.
    fn leave(&self) -> Outcome {
        self.service.call("DELETE", &devices("DeleteDeviceInfo", "&device-id="), self.access(), None).map(|_| ())
    }

    fn session(&self, method: &str, rest: &str, body: Option<&Value>) -> Outcome<Value> {
        self.service.call(method, &format!("{SESSIONS}{rest}?Api-Version=3.0.0"), Access::Owner(&self.owner), body)
    }

    /// What the keyring keeps, now that `phone` accepted this computer.
    fn saved(&self, phone: &str) -> Outcome<Value> {
        let list = devices("GetDeviceInfoList", "&filter=&top=20");
        let list = self.service.call("GET", &list, Access::Owner(&self.owner), None)?;
        let listed = |device: &&Value| device["id"].as_str().is_some_and(|id| id.eq_ignore_ascii_case(phone));
        let found = list.as_array().and_then(|all| all.iter().find(listed)).ok_or("the account does not list the phone")?;
        let certificates = &found["certificates"];
        let certificate = [&certificates["PKI"][0], &certificates["SelfSigned"][0]]
            .into_iter()
            .find_map(Value::as_str)
            .ok_or("the phone has no certificate on the account")?;
        let certificate = one_line(certificate);
        certificate_key(&BASE64_STANDARD.decode(&certificate)?)?;
        let secret = |key: &SigningKey| -> Outcome<String> { Ok(BASE64_STANDARD.encode(key.to_pkcs8_der()?.as_bytes())) };
        Ok(json!({
            "own": true,
            "device": self.device,
            "signer": format!("trust_{}", self.device),
            "key": secret(&self.key)?,
            "phone": found["id"],
            "phoneName": found["name"],
            "phoneSigner": format!("trust_{phone}"),
            "phoneCertificate": certificate,
            "logicalDevice": self.logical_device,
            "signInKey": secret(&self.sign_in_key)?,
            "signInCertificate": self.sign_in_certificate,
        }))
    }
}

/// Whether the relay refused because the computer is off the account already, removed from the phone for instance.
fn gone(error: &str) -> bool {
    error.contains("\"DeviceUnlinked\"")
}

/// Takes a saved identity off the account; one that is off it already is no failure.
fn withdraw(own: &Identity, app: &'static App) -> Outcome {
    let service = Service::new(own.logical_device.clone(), app);
    let owner = Account::load()?.token(SCOPE, app.client)?;
    let relay = service.enter(&owner, "SignIn", &own.device, |nonce| {
        token::prove(&own.device, &own.sign_in_key, &own.sign_in_certificate, nonce)
    });
    let relay = match relay {
        Err(e) if gone(&e.to_string()) => return Ok(()),
        relay => relay?,
    };
    service.call("DELETE", &devices("DeleteDeviceInfo", "&device-id="), Access::Computer { owner: &owner, relay: &relay }, None)?;
    Ok(())
}

/// The companion's identity beside the one linked to `phone`; it joins the account the first time.
pub fn companion(phone: &str) -> Outcome<Identity> {
    if let Some(known) = Identity::named("companion")? {
        if known.phone.eq_ignore_ascii_case(phone) {
            return Ok(known);
        }
        // It belongs to an earlier link.
        withdraw(&known, &COMPANION)?;
        keyring::forget("companion")?;
    }
    let computer = Computer::enroll(Account::load()?.token(SCOPE, COMPANION.client)?, &COMPANION)?;
    let saved = computer.saved(phone).and_then(|saved| {
        keyring::save("companion", &saved)?;
        Identity::read(&saved)
    });
    if saved.is_err() {
        computer.leave()?;
    }
    saved
}

impl Setup {
    pub fn new(hub: Arc<Hub>) -> Self {
        let setup = Self { hub, run: AtomicU64::new(0), busy: AtomicBool::new(false), again: AtomicBool::new(false) };
        setup.rest(None);
        setup
    }

    /// Shows whether this computer is linked, while no linking is in progress.
    fn rest(&self, error: Option<String>) {
        let saved = keyring::load("identity");
        let known = matches!(saved, Ok(Some(_)));
        let name = saved.ok().flatten().map_or(Value::Null, |saved| saved["phoneName"].clone());
        self.hub.set("setup", json!({ "state": if known { "linked" } else { "none" }, "phone": name, "error": error }));
    }

    fn show(&self, state: &str, mut more: Value) {
        more["state"] = json!(state);
        self.hub.set("setup", more);
    }

    pub fn command(self: &Arc<Self>, name: &str) -> Outcome {
        match name {
            "setup.start" => {
                if self.busy.swap(true, Ordering::SeqCst) {
                    return Err("the linking has already started".into());
                }
                let number = self.run.fetch_add(1, Ordering::SeqCst) + 1;
                let setup = self.clone();
                std::thread::spawn(move || {
                    let result = setup.link(number);
                    let error = result.err().map(|e| e.to_string()).filter(|e| e != STOPPED);
                    if let Some(error) = &error {
                        eprintln!("my-phone: linking: {error}");
                    }
                    setup.rest(error);
                    setup.busy.store(false, Ordering::SeqCst);
                });
                Ok(())
            }
            "setup.stop" => {
                self.run.fetch_add(1, Ordering::SeqCst);
                Ok(())
            }
            "setup.again" => {
                self.again.store(true, Ordering::SeqCst);
                Ok(())
            }
            "setup.unlink" => self.unlink(),
            _ => Err("unknown command".into()),
        }
    }

    fn go_on(&self, number: u64) -> Outcome {
        if self.run.load(Ordering::SeqCst) == number { Ok(()) } else { Err(STOPPED.into()) }
    }

    fn link(&self, number: u64) -> Outcome {
        self.show("starting", json!({}));
        let code = browser::ask(SCOPE, CLIENT)?;
        self.show("code", json!({ "code": code.code, "address": code.address }));
        let tokens = code.wait(CLIENT, || self.go_on(number))?;
        self.show("starting", json!({}));
        let computer = Computer::enroll(tokens.access.clone(), &MAIN)?;
        let linked = self.pair(&computer, number).and_then(|phone| computer.saved(&phone));
        let identity = match linked {
            Ok(identity) => identity,
            Err(e) => {
                // An unfinished linking must leave no trace on the account.
                if let Err(e) = computer.leave() {
                    eprintln!("my-phone: this computer is still on the account: {e}");
                }
                return Err(e);
            }
        };
        keep_aside()?;
        keyring::save("account", &tokens.saved())?;
        keyring::save("identity", &identity)?;
        restart()
    }

    /// Shows the code to scan and follows the phone; returns the phone's id once it has accepted.
    fn pair(&self, computer: &Computer, number: u64) -> Outcome<String> {
        let wanted = json!({ "flow": "QRLINK_CHALLENGEPIN_SIGNIN", "optionalPermission": ["ALL"] });
        let mut session = computer.session("POST", "", Some(&wanted))?;
        let id = session["pairingSessionId"].as_str().ok_or("the relay started no pairing")?.to_owned();
        let link = session["pairingLink"].as_str().ok_or("the relay gave no code to scan")?;
        let rows = picture(link)?;
        self.again.store(false, Ordering::SeqCst);
        let mut failures = 0;
        loop {
            self.go_on(number)?;
            let mut next = ("GET", format!("/{id}"));
            match session["state"].as_str().unwrap_or_default() {
                "PENDING_PAIRING_LINK_VISIT" => self.show("scan", json!({ "rows": rows })),
                "PENDING_CHALLENGE_PIN_VALIDATE" => self.show("pin", json!({ "pin": session["challengePIN"] })),
                "CHALLENGE_PIN_EXPIRED" | "CHALLENGE_PIN_VALIDATE_FAILED" => {
                    self.show("again", json!({}));
                    if self.again.swap(false, Ordering::SeqCst) {
                        next = ("POST", format!("/{id}/RefreshChallengePIN"));
                    }
                }
                "READY_FOR_COMPLETE" => {
                    self.show("accept", json!({}));
                    next = ("POST", format!("/{id}/Complete"));
                }
                "PENDING_PAIRING_PERMISSION_APPROVE" => self.show("accept", json!({})),
                "DEVICE_PAIRED" => {
                    let phone = session["partnerDcgClientId"].as_str().ok_or("the relay did not name the phone")?;
                    return Ok(phone.to_owned());
                }
                "PAIRING_ACCOUNT_MISMATCHED" => return Err("the phone uses another Microsoft account".into()),
                "PAIRING_REQUIRED_PERMISSION_DENIED" => return Err("refused on the phone".into()),
                "PAIRING_LINK_EXPIRED" | "PAIRING_SESSION_EXPIRED" | "PAIRING_PIN_EXPIRED" => {
                    return Err("the code to scan has expired".into());
                }
                other => return Err(format!("the pairing failed: {other}").into()),
            }
            std::thread::sleep(POLL);
            match computer.session(next.0, &next.1, None) {
                Ok(answer) => (session, failures) = (answer, 0),
                Err(e) => {
                    failures += 1;
                    if failures == PATIENCE {
                        return Err(e);
                    }
                }
            }
        }
    }

    /// Forgets the phone. Only this computer leaves the account: the other computers keep their link.
    fn unlink(&self) -> Outcome {
        if self.busy.load(Ordering::SeqCst) {
            return Err("the linking has already started".into());
        }
        let saved = keyring::load("identity")?.ok_or("this computer is not linked to the phone yet")?;
        if let Some(companion) = Identity::named("companion")? {
            withdraw(&companion, &COMPANION)?;
            keyring::forget("companion")?;
        }
        // An identity shared with another program is still in use there.
        if saved["own"] == true {
            withdraw(&Identity::load()?, &MAIN)?;
        } else {
            keep_aside()?;
        }
        keyring::forget("identity")?;
        keyring::forget("account")?;
        restart()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_removed_computer_counts_as_gone() {
        let refusal = |code: &str| format!("the relay refused Auth/SignIn: 403 Forbidden {{\"error\":{{\"code\":\"{code}\"}}}}");
        assert!(gone(&refusal("DeviceUnlinked")));
        assert!(!gone(&refusal("InvalidParameters")));
    }

    /// Run by hand: walks through an unlinking up to the removal itself, and changes nothing.
    #[test]
    #[ignore = "talks to the real account"]
    fn an_unlinking_would_be_accepted() {
        for (name, app) in [("companion", &COMPANION), ("identity", &MAIN)] {
            let Some(saved) = keyring::load(name).unwrap() else {
                println!("{name}: none");
                continue;
            };
            println!("{name}: own {}", saved["own"]);
            let own = Identity::read(&saved).unwrap();
            let service = Service::new(own.logical_device.clone(), app);
            let owner = match Account::load().and_then(|account| account.token(SCOPE, app.client)) {
                Ok(owner) => owner,
                Err(e) => {
                    println!("{name}: account: {e}");
                    continue;
                }
            };
            let relay = service.enter(&owner, "SignIn", &own.device, |nonce| {
                token::prove(&own.device, &own.sign_in_key, &own.sign_in_certificate, nonce)
            });
            println!("{name}: sign-in {:?}", relay.map(|_| ()).map_err(|e| e.to_string()));
            let list = service.call("GET", &devices("GetDeviceInfoList", "&filter=&top=20"), Access::Owner(&owner), None);
            match list {
                Ok(list) => {
                    let all = list.as_array().cloned().unwrap_or_default();
                    let here = all.iter().any(|one| one["id"].as_str().is_some_and(|id| id.eq_ignore_ascii_case(&own.device)));
                    println!("{name}: {} devices listed, this one {here}", all.len());
                    // The phone files a computer under this id, and cannot send files to one without it.
                    for one in &all {
                        let filed = one["distinguishedDeviceId"].as_str().unwrap_or_default();
                        let own = one["id"].as_str().is_some_and(|id| id.eq_ignore_ascii_case(&own.device));
                        println!("  {} own {own}, filed under {:?}, {} long", one["type"], filed.get(..2), filed.len());
                    }
                }
                Err(e) => println!("{name}: list: {e}"),
            }
        }
    }

    /// Run by hand, on a linked computer: joins the account as a new computer, then leaves it.
    #[test]
    #[ignore = "talks to the real account"]
    fn a_new_computer_joins_and_leaves() {
        let owner = Account::load().unwrap().token(SCOPE, CLIENT).unwrap();
        let ids = |service: &Service| -> Vec<String> {
            let list = service.call("GET", &devices("GetDeviceInfoList", "&filter=&top=20"), Access::Owner(&owner), None);
            list.unwrap().as_array().unwrap().iter().map(|one| one["id"].as_str().unwrap().to_owned()).collect()
        };
        let before = ids(&Service::new(guid(), &MAIN));
        let computer = Computer::enroll(owner.clone(), &MAIN).unwrap();
        let during = ids(&computer.service);
        let session = computer.session("POST", "", Some(&json!({ "flow": "QRLINK_CHALLENGEPIN_SIGNIN", "optionalPermission": ["ALL"] })));
        let polled = session.as_ref().map(|one| computer.session("GET", &format!("/{}", one["pairingSessionId"].as_str().unwrap()), None));
        computer.leave().unwrap();
        assert!(during.contains(&computer.device));
        assert_eq!(polled.unwrap().unwrap()["state"], "PENDING_PAIRING_LINK_VISIT");
        assert_eq!(ids(&computer.service), before);
    }

    /// Run by hand, on a linked computer: whether a sign-in bound to a device gives this computer its id.
    #[test]
    #[ignore = "talks to the real account"]
    fn a_bound_sign_in_gives_the_id() {
        for (name, app) in [("companion", &COMPANION), ("identity", &MAIN)] {
            println!("{name}:");
            give_id(name, app);
        }
    }

    fn give_id(name: &str, app: &'static App) {
        let own = Identity::named(name).unwrap().unwrap();
        let service = Service::new(own.logical_device.clone(), app);
        let owner = Account::named("account-before").unwrap().token(SCOPE, app.client).unwrap();
        println!("the bound sign-in still works");
        let relay = service
            .enter(&owner, "SignIn", &own.device, |nonce| token::prove(&own.device, &own.sign_in_key, &own.sign_in_certificate, nonce))
            .unwrap();
        let card = || -> Value {
            let list = service.call("GET", &devices("GetDeviceInfoList", "&filter=&top=20"), Access::Owner(&owner), None).unwrap();
            list.as_array().unwrap().iter().find(|one| one["id"].as_str().unwrap().eq_ignore_ascii_case(&own.device)).unwrap().clone()
        };
        let before = card();
        let certificate = before["certificates"]["SelfSigned"][0].as_str().expect("the own certificate");
        let about = about(app, certificate);
        let access = Access::Computer { owner: &owner, relay: &relay };
        let set = service.call("POST", &devices("SetDeviceInfo", "&pop-device-key="), access, Some(&about));
        println!("set: {:?}", set.map(|_| ()).map_err(|e| e.to_string()));
        let after = card();
        for (name, value) in after.as_object().unwrap() {
            if before[name] != *value {
                println!("changed: {name}");
            }
        }
        println!("id given: {:?}", after["distinguishedDeviceId"].as_str().and_then(|id| id.get(..2)));
        assert_eq!(before["certificates"], after["certificates"]);
    }

    #[test]
    fn a_certificate_on_several_lines_is_read() {
        let (key, certificate) = new_key("trust_d1").unwrap();
        let text = BASE64_STANDARD.encode(certificate);
        let lines: Vec<&str> = text.as_bytes().chunks(76).map(|line| std::str::from_utf8(line).unwrap()).collect();
        let read = BASE64_STANDARD.decode(one_line(&(lines.join("\n") + "\n"))).unwrap();
        assert_eq!(certificate_key(&read).unwrap(), *key.verifying_key());
    }

    #[test]
    fn a_code_is_square_and_has_its_corners() {
        let rows = picture("https://example.org/a-link-to-scan").unwrap();
        assert!(rows.iter().all(|row| row.len() == rows.len()));
        assert!(rows[0].starts_with("11111110") && rows[0].ends_with("01111111"));
    }
}
