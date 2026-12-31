use super::*;
use crate::engine::{atomic, load, save, slot, valid, KINDS};
use anyhow::Context;
use std::collections::BTreeSet;
use std::os::unix::fs::PermissionsExt;

fn optional(p: &Path) -> Result<Option<Vec<u8>>> {
    ensure!(!p.is_symlink(), "Unexpected symlink");
    if !p.try_exists()? {
        return Ok(None);
    }
    ensure!(p.is_file(), "Not a regular file");
    Ok(Some(fs::read(p)?))
}
fn nonempty(v: &Value) -> bool {
    v.as_object().is_some_and(|o| !o.is_empty())
}
struct Game<'a> {
    id: String,
    root: &'a Path,
    db: Value,
    app: Value,
    backup: PathBuf,
}
impl Game<'_> {
    fn persist(&mut self) -> Result<()> {
        if nonempty(&self.app["files"])
            || nonempty(&self.app["kinds"])
            || !self.app["added"].is_null()
        {
            self.db["apps"][&self.id] = self.app.clone();
        } else {
            self.db["apps"].as_object_mut().unwrap().remove(&self.id);
        }
        save(&self.root.join("userfix_applied.json"), &self.db)
    }
    fn marker(&self, n: &str, ext: &str) -> PathBuf {
        self.backup.join(format!("{n}.{ext}"))
    }
    fn cleanup(&self, n: &str) {
        for ext in ["orig", "ours", "next"] {
            let _ = fs::remove_file(self.marker(n, ext));
        }
    }
    fn copy(&mut self, dir: &Path, kind: &str, s: &str, name: &str) -> Result<()> {
        let data = fs::read(self.root.join("userfix_files").join(s).join(name))
            .context("stored_file_missing")?;
        let target = dir.join(name);
        let current = optional(&target)?;
        let original = self.marker(name, "orig");
        let ours = self.marker(name, "ours");
        let pending = self.marker(name, "next");
        let fresh = self.app["files"][name].is_null();
        if fresh {
            ensure!(!original.try_exists()?, "backup_failed");
            if let Some(bytes) = &current {
                atomic(&original, bytes, Some(fs::metadata(&target)?.permissions()))?
            }
            self.app["files"][name] = json!({"owners":{},"hadOriginal":current.is_some()});
        } else {
            let bytes = current.context("backup_failed")?;
            if optional(&pending)?.as_ref() == Some(&bytes) {
                fs::rename(&pending, &ours)?
            } else {
                ensure!(bytes == fs::read(&ours)?, "backup_failed")
            }
        }
        self.app["files"][name]["owners"][kind] = json!(true);
        // Write the journal before replacing a file. Keep the previous marker
        // until a replacement succeeds so even an interrupted update is reversible.
        if let Err(e) =
            atomic(if fresh { &ours } else { &pending }, &data, None).and_then(|_| self.persist())
        {
            if fresh {
                self.cleanup(name)
            }
            return Err(e);
        }
        let mode = if data.starts_with(b"#!") {
            0o755
        } else {
            0o644
        };
        if let Err(e) = atomic(&target, &data, Some(fs::Permissions::from_mode(mode))) {
            if fresh {
                self.app["files"].as_object_mut().unwrap().remove(name);
                self.persist()?;
                self.cleanup(name);
            } else {
                let _ = fs::remove_file(pending);
            }
            return Err(e);
        }
        if !fresh {
            fs::rename(pending, ours)?
        }
        Ok(())
    }
    fn release(&mut self, dir: &Path, kind: &str, keep: &BTreeSet<&str>) -> Result<()> {
        for (n, entry) in self.app["files"].as_object().unwrap().clone() {
            if keep.contains(n.as_str()) || entry["owners"][kind] != true {
                continue;
            }
            valid(&n)?;
            let owners = self.app["files"][&n]["owners"]
                .as_object_mut()
                .context("Invalid owners")?;
            owners.remove(kind);
            if !owners.is_empty() {
                continue;
            }
            let target = dir.join(&n);
            let ours = fs::read(self.marker(&n, "ours"))?;
            let current = optional(&target)?;
            let had = entry["hadOriginal"]
                .as_bool()
                .context("Invalid original flag")?;
            if let Some(bytes) = current {
                let owned =
                    bytes == ours || optional(&self.marker(&n, "next"))?.as_ref() == Some(&bytes);
                if had {
                    let path = self.marker(&n, "orig");
                    let old = fs::read(&path)?;
                    if owned {
                        atomic(&target, &old, Some(fs::metadata(path)?.permissions()))?
                    } else {
                        ensure!(old == bytes, "External change. Backup preserved.")
                    }
                } else if owned {
                    fs::remove_file(target)?
                }
            } else {
                ensure!(!had, "Missing target. Backup preserved.")
            }
            self.app["files"].as_object_mut().unwrap().remove(&n);
            self.persist()?;
            self.cleanup(&n);
        }
        self.app["kinds"].as_object_mut().unwrap().remove(kind);
        self.persist()
    }
}
pub fn dispatch(root: &Path, c: &Value, op: &str, a: &Value) -> Result<Value> {
    let id = a[0].as_u64().context("Invalid AppID")?.to_string();
    let s = |i: usize| a[i].as_str().unwrap_or("");
    let mut db = load(&root.join("userfix_applied.json"))?;
    if db["apps"].is_null() || db["apps"] == json!([]) {
        db["apps"] = json!({})
    }
    ensure!(db["apps"].is_object(), "Invalid saved game data");
    let mut app = db["apps"][&id].clone();
    for k in ["files", "kinds"] {
        if app[k].is_null() || app[k] == json!([]) {
            app[k] = json!({})
        }
        ensure!(app[k].is_object(), "Invalid game data")
    }
    let backup = root.join("userfix_backups").join(&id);
    let mut g = Game {
        id,
        root,
        db,
        app,
        backup,
    };
    let kind = s(1);
    let dir = Path::new(if op == "remove_files" { s(1) } else { s(2) });
    if matches!(op, "apply_file" | "release" | "mark" | "files_ready") {
        ensure!(KINDS.contains(&kind), "Invalid kind")
    }
    if matches!(op, "apply_file" | "release" | "remove_files") {
        ensure!(
            dir.is_absolute() && dir.is_dir() && dir.parent().is_some(),
            "Invalid game folder"
        )
    }
    match op {
        "apply_file" | "files_ready" => {
            let slot = slot(c, kind);
            let list = c[slot]["files"].as_array().unwrap();
            let names: BTreeSet<_> = list
                .iter()
                .map(|v| v["fileName"].as_str().unwrap())
                .collect();
            if op == "files_ready" {
                for n in names {
                    if !dir.is_absolute()
                        || g.app["files"][n]["owners"][kind] != true
                        || fs::read(dir.join(n))? != fs::read(g.marker(n, "ours"))?
                    {
                        return Ok(json!(false));
                    }
                }
                return Ok(json!(true));
            }
            g.release(dir, kind, &names)?;
            g.app["kinds"][kind] = json!(true);
            g.persist()?;
            for n in names {
                g.copy(dir, kind, slot, n)?
            }
        }
        "release" => g.release(dir, kind, &BTreeSet::new())?,
        "remove_files" => {
            for k in KINDS {
                g.release(dir, k, &BTreeSet::new())?
            }
        }
        "mark" => {
            g.app["kinds"][kind] = json!(true);
            g.persist()?
        }
        "strip" => return Ok(json!(options::strip(s(1), &g.app["added"]))),
        "forget_line" => {
            for key in ["added", "removing"] {
                g.app.as_object_mut().unwrap().remove(key);
            }
            g.persist()?
        }
        "begin_removal" => {
            if !g.app["added"].is_null() {
                g.app["removing"] = json!(s(1));
                g.persist()?
            }
        }
        "add_lines" => {
            let mut result = s(1).to_owned();
            let mut added = json!({});
            for k in KINDS {
                let cfg = &c[slot(c, k)];
                let line = cfg["line"].as_str().unwrap();
                if g.app["kinds"][k] == true && !line.is_empty() {
                    result = options::merge(
                        &result,
                        &options::full(line, s(2), &cfg["files"]),
                        &mut added,
                    );
                }
            }
            if nonempty(&added) {
                added["original"] = json!(s(1));
                added["merged"] = json!(result);
                g.app["added"] = added;
            } else {
                result = s(1).into();
                g.app.as_object_mut().unwrap().remove("added");
            }
            g.app.as_object_mut().unwrap().remove("removing");
            g.persist()?;
            return Ok(json!(result));
        }
        _ => bail!("Unknown operation"),
    }
    Ok(json!(true))
}
