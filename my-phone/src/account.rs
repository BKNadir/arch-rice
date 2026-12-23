//! The user's Microsoft account: exchanges the saved sign-in for short-lived tokens of one service.

use std::time::{SystemTime, UNIX_EPOCH};

use aes::Aes256;
use aes::cipher::block_padding::Pkcs7;
use aes::cipher::{BlockDecryptMut, KeyIvInit};
use base64::prelude::{BASE64_STANDARD, Engine as _};
use hmac::{Hmac, Mac};
use rand::RngCore;
use roxmltree::{Document, Node};
use sha2::{Digest, Sha256};

use crate::xml::{Element, element};
use crate::{Outcome, browser, keyring};

const ENDPOINT: &str = "https://login.live.com/RST2.srf";
/// The account service only answers clients it knows.
const AGENT: &str =
    "MSAWindows/55 (OS 10.0.26100.0.0 ge_release; IDK 10.0.26100.5074 ge_release; Cfg 16.000.29325.00; Test 0)";
const CANONICAL: &str = "http://www.w3.org/2001/10/xml-exc-c14n#";
const DERIVATION: &str = "urn:liveid:SP800108_CTR_HMAC_SHA256_DOUBLEDERIVED";
const REQUEST_LIFETIME: u64 = 300;

/// A sign-in bound to a registered device.
pub struct Bound {
    name: String,
    /// The user's sign-in, an encrypted XML element only the service can read.
    token: String,
    device_token: String,
    device_proof: Vec<u8>,
}

/// `2026-12-23T00:00:00Z` for seconds since 1970.
fn date(seconds: u64) -> String {
    let (days, rest) = ((seconds / 86400) as i64, seconds % 86400);
    // Days are counted from a March 1st, so that a leap day ends its year.
    let day = days + 719_468;
    let era = day / 146_097;
    let of_era = day % 146_097;
    let year_of_era = (of_era - of_era / 1460 + of_era / 36524 - of_era / 146_096) / 365;
    let of_year = of_era - (365 * year_of_era + year_of_era / 4 - year_of_era / 100);
    let shifted = (5 * of_year + 2) / 153;
    let month = if shifted < 10 { shifted + 3 } else { shifted - 9 };
    let year = year_of_era + era * 400 + i64::from(month <= 2);
    let day = of_year - (153 * shifted + 2) / 5 + 1;
    format!("{year:04}-{month:02}-{day:02}T{:02}:{:02}:{:02}Z", rest / 3600, rest / 60 % 60, rest % 60)
}

/// The 32-byte key both sides derive from the device's secret and a nonce (NIST SP 800-108, one block).
fn derive(secret: &[u8], nonce: &[u8]) -> Outcome<Vec<u8>> {
    let mut mac = Hmac::<Sha256>::new_from_slice(secret)?;
    mac.update(&1u32.to_be_bytes());
    mac.update(b"WS-SecureConversationWS-SecureConversation\0");
    mac.update(nonce);
    mac.update(&256u32.to_be_bytes());
    Ok(mac.finalize().into_bytes().to_vec())
}

fn method(name: &'static str, algorithm: &str) -> Element {
    element(name).with("Algorithm", algorithm)
}

/// The signature over `parts`, each an element and the id it is referred to by.
fn signature(key: &[u8], parts: &[(&str, &Element)]) -> Outcome<Element> {
    let mut signed = element("SignedInfo")
        .child(method("CanonicalizationMethod", CANONICAL))
        .child(method("SignatureMethod", "http://www.w3.org/2001/04/xmldsig-more#hmac-sha256"));
    for (id, part) in parts {
        let digest = BASE64_STANDARD.encode(Sha256::digest(part.write()));
        signed = signed.child(
            element("Reference")
                .with("URI", id)
                .child(element("Transforms").child(method("Transform", CANONICAL)))
                .child(method("DigestMethod", "http://www.w3.org/2001/04/xmlenc#sha256"))
                .child(element("DigestValue").text(&digest)),
        );
    }
    let mut mac = Hmac::<Sha256>::new_from_slice(key)?;
    mac.update(signed.write().as_bytes());
    let value = BASE64_STANDARD.encode(mac.finalize().into_bytes());
    let key = element("wsse:SecurityTokenReference").child(element("wsse:Reference").with("URI", "#SignKey"));
    Ok(element("Signature")
        .child(signed)
        .child(element("SignatureValue").text(&value))
        .child(element("KeyInfo").child(key)))
}

fn child<'a, 'i>(node: Node<'a, 'i>, name: &str) -> Option<Node<'a, 'i>> {
    node.children().find(|child| child.tag_name().name() == name)
}

fn text_in(node: Node, name: &str) -> Option<String> {
    let found = node.descendants().find(|child| child.tag_name().name() == name)?;
    Some(found.text()?.trim().to_owned())
}

/// Decrypts the reply's `data` with the key named in it, and wraps it so that its prefixes stay known.
fn decrypt(data: Node, secret: &[u8]) -> Outcome<String> {
    let key = data
        .descendants()
        .find_map(|node| node.attribute("URI")?.strip_prefix('#'))
        .ok_or("the account service's reply names no key")?;
    let nonce = data
        .document()
        .descendants()
        .filter(|node| node.tag_name().name() == "DerivedKeyToken")
        .find(|node| node.attributes().any(|a| a.name() == "Id" && a.value() == key))
        .and_then(|node| text_in(node, "Nonce"))
        .ok_or("the account service's reply lacks its key")?;
    let key = derive(secret, &BASE64_STANDARD.decode(nonce)?)?;
    let bytes = BASE64_STANDARD.decode(text_in(data, "CipherValue").ok_or("the account service's reply is empty")?)?;
    let (iv, bytes) = bytes.split_at_checked(16).ok_or("the account service's reply is cut short")?;
    let plain = cbc::Decryptor::<Aes256>::new_from_slices(&key, iv)?
        .decrypt_padded_vec_mut::<Pkcs7>(bytes)
        .map_err(|_| "the account service's reply is unreadable")?;
    let plain = String::from_utf8(plain)?;
    let plain = plain.find("?>").filter(|_| plain.trim_start().starts_with("<?")).map_or(&*plain, |end| &plain[end + 2..]);
    let names: String = data
        .namespaces()
        .filter(|ns| ns.name().is_some_and(|name| name != "xml"))
        .map(|ns| format!(" xmlns:{}=\"{}\"", ns.name().unwrap_or_default(), ns.uri()))
        .collect();
    Ok(format!("<reply{names}>{plain}</reply>"))
}

/// The token for `address` in the reply, or the service's reason for refusing.
fn issued(reply: &str, secret: &[u8], address: &str) -> Outcome<String> {
    let document = Document::parse(reply)?;
    let body = child(document.root_element(), "Body").ok_or("the account service's reply is empty")?;
    let decrypted;
    let opened;
    let body = match child(body, "EncryptedData") {
        Some(data) => {
            decrypted = decrypt(data, secret)?;
            opened = Document::parse(&decrypted)?;
            opened.root_element()
        }
        None => body,
    };
    let token = body
        .descendants()
        .filter(|node| node.tag_name().name() == "RequestSecurityTokenResponse")
        .find(|node| text_in(*node, "Address").as_deref() == Some(address))
        .and_then(|node| text_in(node, "BinarySecurityToken"));
    token.ok_or_else(|| {
        let reason = text_in(body, "Text").unwrap_or_else(|| "no reason given".into());
        let code = body.descendants().filter(|n| n.tag_name().name() == "code").find_map(|n| n.text()).unwrap_or("?");
        format!("the Microsoft account refused: {reason} ({code})").into()
    })
}

/// How this computer is signed in to the account.
pub enum Account {
    Bound(Bound),
    /// The sign-in made in the browser: a lasting token that is exchanged, and renewed, at each use.
    Browser(String),
}

impl Account {
    pub fn load() -> Outcome<Self> {
        Self::named("account")
    }

    pub fn named(name: &str) -> Outcome<Self> {
        let saved = keyring::load(name)?.ok_or("no Microsoft account is signed in")?;
        let text = |name: &str| saved[name].as_str().map(str::to_owned).ok_or("the saved account is incomplete");
        if let Ok(token) = text("refreshToken") {
            return Ok(Self::Browser(token));
        }
        Ok(Self::Bound(Bound {
            name: text("name")?,
            token: text("token")?,
            device_token: text("deviceToken")?,
            device_proof: BASE64_STANDARD.decode(text("deviceProof")?)?,
        }))
    }

    /// A token for `scope`, asked for by the application `client`.
    pub fn token(&self, scope: &str, client: &str) -> Outcome<String> {
        match self {
            Self::Bound(account) => account.token(scope, client),
            // The browser's token only serves the application it was made for.
            Self::Browser(token) => {
                let tokens = browser::renew(token, scope, crate::relay::CLIENT)?;
                keyring::save("account", &tokens.saved())?;
                Ok(tokens.access)
            }
        }
    }
}

impl Bound {
    fn request(&self, client: &str, address: &str, nonce: &[u8], now: u64) -> Outcome<String> {
        let id = |name, id: &str| element(name).with("wsu:Id", id);
        let wanted = element("wst:RequestSecurityToken")
            .with("Id", "RST0")
            .child(element("wst:RequestType").text("http://schemas.xmlsoap.org/ws/2005/02/trust/Issue"))
            .child(
                element("wsp:AppliesTo")
                    .child(element("wsa:EndpointReference").child(element("wsa:Address").text(address))),
            )
            .child(element("wsp:PolicyReference").with("URI", "TOKEN_BROKER"));
        let time = id("wsu:Timestamp", "Timestamp")
            .child(element("wsu:Created").text(&date(now)))
            .child(element("wsu:Expires").text(&date(now + REQUEST_LIFETIME)));
        let mut about = element("ps:AuthInfo").with("Id", "PPAuthInfo");
        for (name, value) in [
            ("ps:SSOFlags", "SsoRestr"),
            ("ps:HostingApp", client),
            ("ps:BinaryVersion", "55"),
            ("ps:UIVersion", "1"),
            ("ps:InlineUX", "Silent"),
            ("ps:IsAdmin", "1"),
            ("ps:Cookies", ""),
            ("ps:RequestParams", "AQAAAAIAAABsYwQAAAAxMDMz"),
            ("ps:WindowsClientString", "b4d/QB7Zy5pjUAY9ByQ1echTyTITx6ZCErOEztuIVtw="),
            ("ps:ClientCapabilities", "1"),
        ] {
            about = about.child(element(name).text(value));
        }

        let key = derive(&self.device_proof, nonce)?;
        let signature = signature(&key, &[("#RST0", &wanted), ("#Timestamp", &time), ("#PPAuthInfo", &about)])?;
        let assertion = "http://docs.oasis-open.org/wss/2004/XX/oasis-2004XX-wss-saml-token-profile-1.0#SAMLAssertionID";
        let security = element("wsse:Security")
            .child(
                id("wsse:UsernameToken", "user")
                    .child(element("wsse:UsernameHint").text(&self.name))
                    .child(element("wsse:LoginOption").text("1")),
            )
            .raw(&self.token)
            .child(
                element("wsse:BinarySecurityToken")
                    .with("id", "DeviceDAToken")
                    .with("ValueType", "urn:liveid:device")
                    .text(&self.device_token),
            )
            .child(
                id("wssc:DerivedKeyToken", "SignKey")
                    .with("Algorithm", DERIVATION)
                    .child(
                        element("wsse:RequestedTokenReference")
                            .child(element("wsse:KeyIdentifier").with("ValueType", assertion))
                            .child(element("wsse:Reference").with("URI", "#DeviceDAToken")),
                    )
                    .child(element("wssc:Nonce").text(&BASE64_STANDARD.encode(nonce))),
            )
            .child(time)
            .child(signature);
        let must = |name| element(name).with("s:mustUnderstand", "1");
        let header = element("s:Header")
            .child(must("wsa:Action").text("http://schemas.xmlsoap.org/ws/2005/02/trust/RST/Issue"))
            .child(must("wsa:To").text("https://login.live.com:443/RST2.srf"))
            .child(element("wsa:MessageID").text(&now.to_string()))
            .child(about)
            .child(security);
        Ok(element("s:Envelope").child(header).child(element("s:Body").child(wanted)).write())
    }

    fn token(&self, scope: &str, client: &str) -> Outcome<String> {
        let address = format!("scope={scope}&api-version=2.0&clientid={client}");
        let mut nonce = [0; 32];
        rand::rngs::OsRng.fill_bytes(&mut nonce);
        let now = SystemTime::now().duration_since(UNIX_EPOCH)?.as_secs();
        let body = self.request(client, &address, &nonce, now)?;
        let reply = ureq::post(ENDPOINT)
            .config()
            .http_status_as_error(false)
            .timeout_global(Some(std::time::Duration::from_secs(30)))
            .build()
            .header("User-Agent", AGENT)
            .header("Content-Type", "application/soap+xml")
            .send(body)?
            .body_mut()
            .read_to_string()?;
        issued(&reply, &self.device_proof, &address)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dates_are_right_around_leap_days() {
        assert_eq!(date(0), "1970-01-01T00:00:00Z");
        assert_eq!(date(951_782_400), "2000-02-29T00:00:00Z");
        assert_eq!(date(1_798_761_599), "2026-12-31T23:59:59Z");
    }

    #[test]
    fn a_refusal_tells_its_reason() {
        let reply = "<E><Body><Fault><Reason><Text>Nope</Text></Reason><code>0x1</code></Fault></Body></E>";
        let error = issued(reply, &[], "a").unwrap_err().to_string();
        assert!(error.contains("Nope (0x1)"), "{error}");
    }

    #[test]
    fn a_plain_token_is_found_by_its_address() {
        let reply = "<E><Body><RequestSecurityTokenResponse><Address>a&amp;b</Address>\
                     <BinarySecurityToken>T</BinarySecurityToken></RequestSecurityTokenResponse></Body></E>";
        assert_eq!(issued(reply, &[], "a&b").unwrap(), "T");
    }
}
