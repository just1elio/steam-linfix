use super::*;
use anyhow::Context;
use base64::{engine::general_purpose::STANDARD, Engine};
use sha2::{Digest, Sha256};
use std::io::{Read, Write};
pub const KINDS: [&str; 2] = ["luatools", "spacewar"];
const SLOTS: [&str; 3] = ["all", "luatools", "spacewar"];
const LEGACY: &str = "8e2bf1388069d44a8aac5e8291249782fd84759ecd3a90156264b91ebc02405d";
const MAX: usize = 8 * 1024 * 1024;
pub fn valid(s: &str) -> Result<&str> {
    ensure!(
        !matches!(s, "" | "." | "..")
            && s.len() <= 200
            && !s.contains(['/', '\\', '\0', '\r', '\n']),
        "invalid_name"
    );
    Ok(s)
}
pub fn atomic(path: &Path, bytes: &[u8], mode: Option<fs::Permissions>) -> Result<()> {
    let parent = path.parent().context("invalid path")?;
    fs::create_dir_all(parent)?;
    let mut f = tempfile::NamedTempFile::new_in(parent)?;
    f.write_all(bytes)?;
    if let Some(m) = mode {
        f.as_file().set_permissions(m)?
    }
    f.as_file().sync_all()?;
    f.persist(path)?;
    Ok(())
}
pub fn load(path: &Path) -> Result<Value> {
    if !path.try_exists()? {
        return Ok(json!({}));
    }
    let v: Value = serde_json::from_slice(&fs::read(path)?)?;
    ensure!(v.is_object(), "Invalid saved data");
    Ok(v)
}
pub fn save(p: &Path, v: &Value) -> Result<()> {
    atomic(p, &serde_json::to_vec(v)?, None)
}
pub fn config(root: &Path) -> Result<Value> {
    let mut c = load(&root.join("userfix.json"))?;
    for flag in ["disabled", "split"] {
        c[flag] = json!(c[flag] == true)
    }
    for slot in SLOTS {
        let s = &mut c[slot];
        if !s.is_object() {
            *s = json!({})
        }
        if !s["files"].is_array() {
            s["files"] = if s["fileName"].is_string() {
                json!([{"fileName":s["fileName"],"sourcePath":s["sourcePath"]}])
            } else {
                json!([])
            };
        }
        if !s["line"].is_string() {
            s["line"] = json!("")
        }
        for f in s["files"].as_array_mut().unwrap() {
            valid(f["fileName"].as_str().context("invalid_name")?)?;
            if !f["sourcePath"].is_string() {
                f["sourcePath"] = json!("")
            }
        }
    }
    Ok(c)
}
pub fn slot<'a>(cfg: &Value, kind: &'a str) -> &'a str {
    if cfg["split"] == true {
        kind
    } else {
        "all"
    }
}
fn digest(b: &[u8]) -> String {
    format!("{:x}", Sha256::digest(b))
}
fn read_file(p: &Path) -> Result<Vec<u8>> {
    let f = fs::File::open(p).context("unreadable_file")?;
    ensure!(f.metadata()?.is_file(), "unreadable_file");
    let mut bytes = Vec::new();
    f.take((MAX + 1) as u64).read_to_end(&mut bytes)?;
    ensure!(bytes.len() <= MAX, "file_too_large");
    Ok(bytes)
}
fn put(
    dir: &Path,
    c: &mut Value,
    slot: &str,
    name: &str,
    data: &[u8],
    source: &str,
    hash: &str,
) -> Result<()> {
    valid(name)?;
    ensure!(data.len() <= MAX, "file_too_large");
    atomic(&dir.join(slot).join(name), data, None)?;
    let files = c[slot]["files"].as_array_mut().unwrap();
    let entry = json!({"fileName":name,"sourcePath":source,"bundledHash":hash});
    if let Some(old) = files.iter_mut().find(|f| f["fileName"] == name) {
        *old = entry
    } else {
        files.push(entry)
    }
    Ok(())
}
fn names(d: &Value) -> Vec<&str> {
    d["files"]
        .as_array()
        .map(|v| v.iter().filter_map(Value::as_str).collect())
        .unwrap_or_else(|| d["fileName"].as_str().into_iter().collect())
}
fn clean(line: &str) -> Result<String> {
    let s = line.replace(['\r', '\n'], " ").trim().to_owned();
    ensure!(s.len() <= 2000, "line_too_long");
    Ok(s)
}

fn change(root: &Path, defaults: &Path, c: &mut Value, q: &Value, internal: &str) -> Result<()> {
    let path = root.join("userfix.json");
    let live = root.join("userfix_files");
    let slot = q["slot"].as_str().unwrap_or("");
    let action = if internal == "change" {
        q["action"].as_str().unwrap_or("")
    } else {
        internal
    };
    if internal == "change" {
        ensure!(!matches!(action, "seed" | "refresh"), "invalid_request")
    }
    let mut reset = action == "defaults";
    let mut updates = Vec::new();
    let d = if reset || action == "seed" {
        load(&defaults.join("defaults.json"))?
    } else {
        json!({})
    };
    if action == "seed" {
        if d == json!({}) {
            return Ok(());
        }
        reset = !path.try_exists()?;
        if !reset {
            if !names(&d).contains(&"fix.so") {
                return Ok(());
            }
            let data = read_file(&defaults.join("fix.so"))?;
            ensure!(!data.is_empty(), "default_file_missing");
            let hash = digest(&data);
            for slot in SLOTS {
                for f in c[slot]["files"].as_array().unwrap() {
                    let prev = f["bundledHash"].as_str().unwrap_or(LEGACY);
                    if f["fileName"] != "fix.so"
                        || f["sourcePath"] != ""
                        || prev == "custom"
                        || prev == hash
                    {
                        continue;
                    }
                    let p = live.join(slot).join("fix.so");
                    if !p.is_symlink() && read_file(&p).is_ok_and(|v| digest(&v) == prev) {
                        updates.push((
                            slot,
                            "fix.so".to_owned(),
                            data.clone(),
                            String::new(),
                            hash.clone(),
                        ))
                    }
                }
            }
            if updates.is_empty() {
                return Ok(());
            }
        }
    }
    if action == "refresh" {
        for s in SLOTS {
            for f in c[s]["files"].as_array().unwrap() {
                let src = f["sourcePath"].as_str().unwrap();
                if !src.is_empty() {
                    if let Ok(data) = read_file(Path::new(src)) {
                        updates.push((
                            s,
                            f["fileName"].as_str().unwrap().to_owned(),
                            data,
                            src.into(),
                            "custom".into(),
                        ))
                    }
                }
            }
        }
        if updates.is_empty() {
            return Ok(());
        }
    }
    if action == "disable" {
        c["disabled"] = json!(q["disabled"] == true);
        return save(&path, c);
    }
    if action == "line" {
        ensure!(SLOTS.contains(&slot), "invalid_request");
        c[slot]["line"] = json!(clean(q["line"].as_str().unwrap_or(""))?);
        return save(&path, c);
    }
    if action == "split" && q["split"] != true {
        c["split"] = json!(false);
        return save(&path, c);
    }
    let tmp = tempfile::tempdir_in(root)?;
    let stage = tmp.path().join("files");
    fs::create_dir(&stage)?;
    if !reset {
        for s in SLOTS {
            let dir = live.join(s);
            if !dir.try_exists()? {
                continue;
            }
            ensure!(!dir.is_symlink(), "Unsafe settings path");
            fs::create_dir(stage.join(s))?;
            for item in fs::read_dir(dir)? {
                let item = item?;
                ensure!(item.file_type()?.is_file(), "Unexpected settings entry");
                fs::copy(item.path(), stage.join(s).join(item.file_name()))?;
            }
        }
    }
    if reset {
        ensure!(d != json!({}), "no_defaults");
        c["disabled"] = json!(false);
        c["split"] = json!(d["split"] == true);
        for s in SLOTS {
            c[s] = json!({"files":[],"line":""});
            if s != "all" && c["split"] != true {
                continue;
            }
            c[s]["line"] = json!(clean(
                d[s]["line"].as_str().or(d["line"].as_str()).unwrap_or("")
            )?);
            for name in names(&d) {
                let bytes =
                    read_file(&defaults.join(valid(name)?)).context("default_file_missing")?;
                put(&stage, c, s, name, &bytes, "", &digest(&bytes))?;
            }
        }
    } else if action == "split" {
        c["split"] = json!(true);
        for s in KINDS {
            if c[s]["files"] == json!([]) && c[s]["line"] == "" {
                c[s] = c["all"].clone();
                fs::create_dir_all(stage.join(s))?;
                for f in c[s]["files"].as_array().unwrap() {
                    let n = f["fileName"].as_str().unwrap();
                    fs::copy(stage.join("all").join(n), stage.join(s).join(n))?;
                }
            }
        }
    } else if !updates.is_empty() {
        for (s, name, data, source, hash) in updates {
            put(&stage, c, s, &name, &data, &source, &hash)?
        }
    } else {
        ensure!(SLOTS.contains(&slot), "invalid_request");
        match action {
            "upload" => {
                let text = q["data"].as_str().context("unreadable_file")?;
                ensure!(text.len() <= MAX.div_ceil(3) * 4, "file_too_large");
                put(
                    &stage,
                    c,
                    slot,
                    q["name"].as_str().context("invalid_name")?,
                    &STANDARD.decode(text)?,
                    "",
                    "custom",
                )?;
            }
            "path" => {
                let path = q["path"].as_str().context("path_not_absolute")?.trim();
                let p = if let Some(rel) = path.strip_prefix("~/") {
                    PathBuf::from(env::var("HOME")?).join(rel)
                } else {
                    PathBuf::from(path)
                };
                ensure!(p.is_absolute(), "path_not_absolute");
                let name = p
                    .file_name()
                    .and_then(|x| x.to_str())
                    .context("invalid_name")?;
                if !p.try_exists()?
                    && c[slot]["files"].as_array().unwrap().iter().any(|f| {
                        f["sourcePath"] == p.to_string_lossy().as_ref() && f["fileName"] == name
                    })
                    && stage.join(slot).join(name).is_file()
                {
                    return Ok(());
                }
                put(
                    &stage,
                    c,
                    slot,
                    name,
                    &read_file(&p)?,
                    p.to_str().unwrap(),
                    "custom",
                )?;
            }
            "clear" => {
                let files = c[slot]["files"].as_array_mut().unwrap();
                for f in files.iter() {
                    if q["name"].is_null() || q["name"] == f["fileName"] {
                        let file = stage.join(slot).join(f["fileName"].as_str().unwrap());
                        if file.try_exists()? {
                            fs::remove_file(file)?
                        }
                    }
                }
                files.retain(|f| !q["name"].is_null() && q["name"] != f["fileName"]);
            }
            _ => bail!("invalid_request"),
        }
    }
    let old = tmp.path().join("old");
    if live.try_exists()? {
        fs::rename(&live, &old)?
    }
    if let Err(e) = fs::rename(&stage, &live)
        .map_err(anyhow::Error::from)
        .and_then(|_| save(&path, c))
    {
        if live.exists() {
            let _ = fs::rename(&live, &stage);
        }
        if old.exists() && fs::rename(&old, &live).is_err() {
            bail!("Settings backup: {}", tmp.keep().display())
        }
        return Err(e);
    }
    Ok(())
}
pub fn request() -> Result<Value> {
    let q: Value = serde_json::from_reader(std::io::BufReader::new(
        std::io::stdin().lock().take(16 * 1024 * 1024),
    ))?;
    let root = Path::new(q["root"].as_str().context("Missing data folder")?);
    let defaults = Path::new(q["defaults"].as_str().context("Missing defaults folder")?);
    let op = q["op"].as_str().context("Missing operation")?;
    let args = &q["args"];
    let s = |i: usize| args[i].as_str().unwrap_or("");
    fs::create_dir_all(root)?;
    let lock = fs::File::options()
        .create(true)
        .truncate(false)
        .write(true)
        .open(root.join(".lock"))?;
    lock.lock()?;
    let mut c = config(root)?;
    match op {
        "seed" | "refresh" | "change" => {
            change(root, defaults, &mut c, &args[0], op)?;
            Ok(json!(true))
        }
        "merge" => {
            let mut added = json!({});
            let line = options::merge(s(0), s(1), &mut added);
            added["original"] = json!(s(0));
            added["merged"] = json!(line);
            Ok(json!([line, added]))
        }
        "unmerge" => Ok(json!(options::strip(s(0), &args[1]))),
        "read_options" => options::read(Path::new(s(1)), &args[0].to_string()),
        _ => files::dispatch(root, &c, op, args),
    }
}
