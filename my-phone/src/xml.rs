//! Small XML documents written in their exclusive canonical form, the form signatures are computed over: a
//! prefix is declared where it is first used, and attributes are given in canonical order by the caller.

/// The prefixes in use; "" is the default namespace, used by signatures alone.
const NAMESPACES: [(&str, &str); 9] = [
    ("", "http://www.w3.org/2000/09/xmldsig#"),
    ("ps", "http://schemas.microsoft.com/Passport/SoapServices/PPCRL"),
    ("s", "http://www.w3.org/2003/05/soap-envelope"),
    ("wsa", "http://www.w3.org/2005/08/addressing"),
    ("wsp", "http://schemas.xmlsoap.org/ws/2004/09/policy"),
    ("wssc", "http://schemas.xmlsoap.org/ws/2005/02/sc"),
    ("wsse", "http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-secext-1.0.xsd"),
    ("wst", "http://schemas.xmlsoap.org/ws/2005/02/trust"),
    ("wsu", "http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd"),
];

#[derive(Debug, Clone)]
enum Child {
    Element(Element),
    Text(String),
    /// XML from elsewhere, kept byte for byte.
    Raw(String),
}

#[derive(Debug, Clone)]
pub struct Element {
    name: &'static str,
    attributes: Vec<(&'static str, String)>,
    children: Vec<Child>,
}

fn prefix(name: &str) -> &str {
    name.split_once(':').map_or("", |(prefix, _)| prefix)
}

fn escape(text: &str, quoted: bool) -> String {
    let mut out = String::with_capacity(text.len());
    for c in text.chars() {
        match c {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' if !quoted => out.push_str("&gt;"),
            '"' if quoted => out.push_str("&quot;"),
            '\r' => out.push_str("&#xD;"),
            '\n' if quoted => out.push_str("&#xA;"),
            '\t' if quoted => out.push_str("&#x9;"),
            c => out.push(c),
        }
    }
    out
}

/// An element named `prefix:name`, or `name` in the default namespace.
pub fn element(name: &'static str) -> Element {
    Element { name, attributes: Vec::new(), children: Vec::new() }
}

impl Element {
    pub fn with(mut self, attribute: &'static str, value: &str) -> Self {
        self.attributes.push((attribute, value.to_owned()));
        self
    }

    pub fn child(mut self, child: Self) -> Self {
        self.children.push(Child::Element(child));
        self
    }

    pub fn text(mut self, text: &str) -> Self {
        self.children.push(Child::Text(text.to_owned()));
        self
    }

    pub fn raw(mut self, xml: &str) -> Self {
        self.children.push(Child::Raw(xml.to_owned()));
        self
    }

    pub fn write(&self) -> String {
        let mut out = String::new();
        self.write_into(&mut out, &[]);
        out
    }

    fn write_into(&self, out: &mut String, declared: &[&'static str]) {
        let mut declared = declared.to_vec();
        out.push('<');
        out.push_str(self.name);
        let prefixed = self.attributes.iter().map(|(name, _)| prefix(name)).filter(|prefix| !prefix.is_empty());
        let used: Vec<&str> = std::iter::once(prefix(self.name)).chain(prefixed).collect();
        for (prefix, uri) in NAMESPACES {
            if used.contains(&prefix) && !declared.contains(&prefix) {
                let colon = if prefix.is_empty() { "" } else { ":" };
                out.push_str(&format!(" xmlns{colon}{prefix}=\"{uri}\""));
                declared.push(prefix);
            }
        }
        for (name, value) in &self.attributes {
            out.push_str(&format!(" {name}=\"{}\"", escape(value, true)));
        }
        out.push('>');
        for child in &self.children {
            match child {
                Child::Element(child) => child.write_into(out, &declared),
                Child::Text(text) => out.push_str(&escape(text, false)),
                Child::Raw(xml) => out.push_str(xml),
            }
        }
        out.push_str(&format!("</{}>", self.name));
    }
}

#[cfg(test)]
mod tests {
    use super::element;

    #[test]
    fn a_prefix_is_declared_once_where_it_is_first_used() {
        let xml = element("wsa:To").with("s:mustUnderstand", "1").child(element("wsa:Address").text("a<b&c>")).write();
        assert_eq!(
            xml,
            "<wsa:To xmlns:s=\"http://www.w3.org/2003/05/soap-envelope\" xmlns:wsa=\"http://www.w3.org/2005/08/addressing\" \
             s:mustUnderstand=\"1\"><wsa:Address>a&lt;b&amp;c&gt;</wsa:Address></wsa:To>"
        );
    }

    #[test]
    fn signatures_live_in_the_default_namespace() {
        let xml = element("SignedInfo").child(element("DigestValue")).write();
        assert_eq!(xml, "<SignedInfo xmlns=\"http://www.w3.org/2000/09/xmldsig#\"><DigestValue></DigestValue></SignedInfo>");
    }
}
