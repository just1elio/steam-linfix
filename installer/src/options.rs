use super::*;
use anyhow::Context;
fn tokens(input: &str) -> Vec<String> {
    let mut out = vec![];
    let mut word = String::new();
    let mut quote = None;
    let mut chars = input.chars();
    while let Some(c) = chars.next() {
        if c == '\\' && quote != Some('\'') {
            word.push(c);
            if let Some(n) = chars.next() {
                word.push(n)
            }
            continue;
        }
        if quote == Some(c) {
            quote = None
        } else if quote.is_none() {
            if c == '"' || c == '\'' {
                quote = Some(c)
            } else if c.is_ascii_whitespace() {
                if !word.is_empty() {
                    out.push(std::mem::take(&mut word))
                }
                continue;
            }
        }
        word.push(c)
    }
    if !word.is_empty() {
        out.push(word)
    }
    out
}
fn assignment(s: &str) -> Option<(&str, &str)> {
    let (name, v) = s.split_once('=')?;
    (!name.is_empty()
        && !name.as_bytes()[0].is_ascii_digit()
        && name.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'_'))
    .then_some((name, v))
}
fn unquote(s: &str) -> &str {
    for q in ['"', '\''] {
        if let Some(t) = s.strip_prefix(q).and_then(|x| x.strip_suffix(q)) {
            return t;
        }
    }
    s
}
pub fn full(line: &str, dir: &str, files: &Value) -> String {
    if dir.is_empty() || dir.contains(':') || line.trim_start().starts_with(['-', '+']) {
        return line.into();
    }
    let mut words = tokens(line);
    for word in &mut words {
        if word == "%command%" {
            break;
        }
        let (prefix, v) =
            assignment(word).map_or(("", word.as_str()), |(n, v)| (&word[..n.len() + 1], v));
        let bare = unquote(v);
        let mut found = false;
        let mut quoted = v != bare;
        let mut parts = vec![];
        for part in bare.split(':') {
            if let Some(file) = part.strip_prefix("./").filter(|f| {
                files
                    .as_array()
                    .is_some_and(|a| a.iter().any(|x| x["fileName"] == *f))
            }) {
                found = true;
                let path = format!("{dir}/{file}");
                quoted |= path
                    .bytes()
                    .any(|c| !(c.is_ascii_alphanumeric() || b"-._/+,@".contains(&c)));
                let mut safe = String::new();
                for c in path.chars() {
                    if "\\\"$`".contains(c) {
                        safe.push('\\')
                    }
                    safe.push(c)
                }
                parts.push(safe)
            } else {
                parts.push(part.to_owned())
            }
        }
        if found {
            let value = parts.join(":");
            *word = if quoted {
                format!("{prefix}\"{value}\"")
            } else {
                format!("{prefix}{value}")
            };
        }
    }
    words.join(" ")
}
#[derive(Default)]
struct Parts {
    env: Vec<String>,
    dll: Vec<String>,
    wrap: Vec<String>,
    args: Vec<String>,
}
impl Parts {
    fn parse(s: &str) -> Self {
        let mut p = Self::default();
        let words = tokens(s);
        let args_only = words.first().is_some_and(|v| v.starts_with(['-', '+']))
            && !words.iter().any(|v| v == "%command%");
        let mut after = args_only;
        for w in words {
            if after {
                p.args.push(w)
            } else if w == "%command%" {
                after = true
            } else if p.wrap.is_empty() && assignment(&w).is_some() {
                if let Some(v) = w.strip_prefix("WINEDLLOVERRIDES=") {
                    p.dll.extend(
                        unquote(v)
                            .split(';')
                            .filter(|s| !s.is_empty())
                            .map(str::to_string),
                    )
                } else {
                    p.env.push(w)
                }
            } else {
                p.wrap.push(w)
            }
        }
        p
    }
    fn build(mut self) -> String {
        if !self.dll.is_empty() {
            self.env
                .push(format!("WINEDLLOVERRIDES=\"{}\"", self.dll.join(";")))
        }
        self.env.extend(self.wrap);
        if !self.env.is_empty() {
            self.env.push("%command%".into())
        }
        self.env.extend(self.args);
        self.env.join(" ")
    }
}
pub fn merge(current: &str, line: &str, added: &mut Value) -> String {
    let mut p = Parts::parse(current);
    let e = Parts::parse(line);
    for (key, list, extra) in [
        ("env", &mut p.env, e.env),
        ("dll", &mut p.dll, e.dll),
        ("wrap", &mut p.wrap, e.wrap),
        ("args", &mut p.args, e.args),
    ] {
        if extra.is_empty() {
            continue;
        }
        let mut new = vec![];
        if key == "env" || key == "dll" {
            for x in extra {
                if !list.contains(&x) {
                    list.push(x.clone());
                    new.push(x)
                }
            }
        } else if !list.windows(extra.len()).any(|w| w == extra) {
            if key == "wrap" {
                list.splice(0..0, extra.clone());
            } else {
                list.extend(extra.clone())
            }
            new = extra;
        }
        if !new.is_empty() {
            if !added[key].is_array() {
                added[key] = json!([])
            }
            added[key]
                .as_array_mut()
                .unwrap()
                .extend(new.into_iter().map(Value::String))
        }
    }
    p.build()
}
pub fn strip(current: &str, added: &Value) -> String {
    if added.is_null() {
        return current.to_owned();
    }
    if added["merged"] == current {
        if let Some(s) = added["original"].as_str() {
            return s.into();
        }
    }
    let mut p = Parts::parse(current);
    for (key, list) in [
        ("env", &mut p.env),
        ("dll", &mut p.dll),
        ("wrap", &mut p.wrap),
        ("args", &mut p.args),
    ] {
        let Some(a) = added[key].as_array() else {
            continue;
        };
        if a.is_empty() {
            continue;
        }
        if key == "env" || key == "dll" {
            for item in a {
                if let Some(i) = list.iter().position(|w| item == w) {
                    list.remove(i);
                }
            }
        } else if let Some(i) = list
            .windows(a.len())
            .position(|w| w.iter().zip(a).all(|(x, y)| y == x))
        {
            list.drain(i..i + a.len());
        }
    }
    p.build()
}

// Steam KeyValues: keep case-insensitive keys and preserve escaped command lines.
fn vdf(path: &Path) -> Result<Value> {
    let raw = fs::read_to_string(path)?;
    let mut chars = raw.chars();
    let mut stack = vec![(String::new(), json!({}))];
    let mut key = None;
    while let Some(c) = chars.next() {
        match c {
            '/' => {
                if chars.as_str().starts_with('/') {
                    for c in chars.by_ref() {
                        if c == '\n' {
                            break;
                        }
                    }
                }
            }
            '{' => {
                let k: String = key.take().context("Missing key")?;
                ensure!(stack.len() < 128, "Invalid nesting");
                let prev = stack.last_mut().unwrap().1[&k].take();
                stack.push((k, if prev.is_object() { prev } else { json!({}) }))
            }
            '}' => {
                ensure!(key.is_none() && stack.len() > 1, "Invalid VDF");
                let (k, v) = stack.pop().unwrap();
                stack.last_mut().unwrap().1[k] = v
            }
            '"' => {
                let mut text = String::new();
                loop {
                    match chars.next().context("Incomplete VDF")? {
                        '"' => break,
                        '\\' => match chars.next().context("Incomplete escape")? {
                            'n' => text.push('\n'),
                            't' => text.push('\t'),
                            c @ ('"' | '\\') => text.push(c),
                            c => {
                                text.push('\\');
                                text.push(c)
                            }
                        },
                        c => text.push(c),
                    }
                }
                if let Some(k) = key.take() {
                    stack.last_mut().unwrap().1[k] = json!(text)
                } else {
                    key = Some(text.to_ascii_lowercase())
                }
            }
            _ => (),
        }
    }
    ensure!(stack.len() == 1 && key.is_none(), "Incomplete VDF");
    Ok(stack.pop().unwrap().1)
}
pub fn read(home: &Path, id: &str) -> Result<Value> {
    for path in [
        ".local/share/Steam",
        ".steam/steam",
        ".steam/debian-installation",
    ] {
        let root = home.join(path);
        let users = root.join("userdata");
        if !users.is_dir() {
            continue;
        }
        let mut paths = vec![];
        for entry in fs::read_dir(&users)? {
            let p = entry?.path().join("config/localconfig.vdf");
            if p.is_file() {
                paths.push(p)
            }
        }
        let path = match paths.len() {
            0 => continue,
            1 => paths.pop().unwrap(),
            _ => {
                let login = vdf(&root.join("config/loginusers.vdf"))?;
                let mut recent = login["users"]
                    .as_object()
                    .context("Missing accounts")?
                    .iter()
                    .filter(|(_, v)| v["mostrecent"] == "1");
                let uid = recent.next().context("Unknown account")?.0.parse::<u64>()? as u32;
                ensure!(recent.next().is_none(), "Ambiguous Steam account");
                users.join(uid.to_string()).join("config/localconfig.vdf")
            }
        };
        let cfg = vdf(&path)?;
        let apps = &cfg["userlocalconfigstore"]["software"]["valve"]["steam"]["apps"];
        ensure!(apps.is_object(), "Missing Steam settings");
        return Ok(json!(apps[id]["launchoptions"].as_str().unwrap_or("")));
    }
    bail!("No Steam settings")
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn command_paths_and_arguments() {
        let files = json!([{"fileName":"fix.so"}]);
        assert_eq!(
            full("LD_AUDIT=./fix.so %command%", "/games/My Game", &files),
            r#"LD_AUDIT="/games/My Game/fix.so" %command%"#
        );
        assert_eq!(
            full("LD_AUDIT=./fix.so %command%", "/games/test", &files),
            "LD_AUDIT=/games/test/fix.so %command%"
        );
        assert_eq!(full("-file ./fix.so", "/test", &files), "-file ./fix.so");
    }
    #[test]
    fn preserve_user_flags() {
        let start = r#"VAR=1 WINEDLLOVERRIDES="a=b" gamescope %command% -lang "test here""#;
        let mut add = json!({});
        let line = merge(
            start,
            r#"VAR=1 TEST=2 WINEDLLOVERRIDES="a=b;c=d" env %command% -log"#,
            &mut add,
        );
        assert_eq!(
            line,
            r#"VAR=1 TEST=2 WINEDLLOVERRIDES="a=b;c=d" env gamescope %command% -lang "test here" -log"#
        );
        assert_eq!(
            strip(&(line + " -later"), &add),
            start.to_owned() + " -later"
        );
    }
}
