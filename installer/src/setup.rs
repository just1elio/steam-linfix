use super::*;
use anyhow::Context;
use std::os::unix::fs::{symlink, PermissionsExt};

const OLD: &str = r#"LUMEN_BACKEND_DIR="$LUMEN_DIR/luatools/backend" \"#;
const NEW: &str = r#"LUMEN_BACKEND_DIR="$([ -f "$HOME/.local/share/fixextras/backend/main.lua" ] && echo "$HOME/.local/share/fixextras/backend" || echo "$LUMEN_DIR/luatools/backend")" \"#;

fn uid() -> Result<String> {
    Ok(
        String::from_utf8(run(Command::new("id").arg("-u"))?.stdout)?
            .trim()
            .into(),
    )
}
pub fn steam_running() -> Result<bool> {
    let status = Command::new("pgrep")
        .args(["-u", &uid()?, "-x", "steam"])
        .output()?
        .status;
    match status.code() {
        Some(0) => Ok(true),
        Some(1) => Ok(false),
        _ => bail!("Cannot check Steam status"),
    }
}
fn stop_lumen(root: &Path) -> Result<()> {
    let _ = Command::new("pkill")
        .args(["-u", &uid()?, "-xf"])
        .arg(root.join("Lumen/lumen"))
        .status();
    Ok(())
}
fn wrapper(root: &Path) -> Result<(PathBuf, String)> {
    ensure!(!steam_running()?, "Close Steam first.");
    let path = root.join("SLSsteam/path/steam");
    ensure!(!path.is_symlink(), "Unsupported launcher symlink");
    let text =
        fs::read_to_string(&path).context("Install slsteam-moon, Lumen and LuaTools first.")?;
    ensure!(
        text.matches(OLD).count() + text.matches(NEW).count() == 1,
        "Unrecognized Steam launcher. Nothing changed."
    );
    Ok((path, text))
}
fn replace(path: &Path, text: &str) -> Result<()> {
    let tmp = tempfile::NamedTempFile::new_in(path.parent().unwrap())?;
    fs::write(tmp.path(), text)?;
    fs::set_permissions(tmp.path(), fs::metadata(path)?.permissions())?;
    run(Command::new("bash").arg("-n").arg(tmp.path()))?;
    tmp.persist(path)?;
    Ok(())
}

pub fn install(root: &Path, src: &Path) -> Result<()> {
    let (wrapper, text) = wrapper(root)?;
    let here = root.join("fixextras");
    let tools = root.join("Lumen/luatools");
    ensure!(
        tools.join("backend/main.lua").is_file(),
        "Install LuaTools first."
    );
    ensure!(
        !here.is_symlink() && !here.join("data").is_symlink(),
        "Unsafe installation path"
    );
    if src == here {
        if text.contains(OLD) {
            replace(&wrapper, &text.replace(OLD, NEW))?
        }
        return stop_lumen(root);
    }
    let stage = tempfile::tempdir_in(root)?;
    let dir = stage.path();
    fs::create_dir(dir.join("backend"))?;
    fs::create_dir(dir.join("defaults"))?;
    for name in [
        "backend/main.lua",
        "backend/menu-addition.js",
        "backend/userfix.lua",
        "install.sh",
        "uninstall.sh",
        "defaults/linfix",
    ] {
        ensure!(
            fs::copy(src.join(name), dir.join(name)).with_context(|| format!("Missing {name}"))?
                > 0,
            "Empty {name}"
        );
    }
    fs::set_permissions(
        dir.join("defaults/linfix"),
        fs::Permissions::from_mode(0o755),
    )?;
    for entry in fs::read_dir(src.join("defaults"))? {
        let entry = entry?;
        ensure!(entry.file_type()?.is_file(), "Unsupported default file");
        if entry.file_name() != "linfix" {
            fs::copy(entry.path(), dir.join("defaults").join(entry.file_name()))?;
        }
    }
    for name in ["public", "plugin.json"] {
        symlink(tools.join(name), dir.join(name))?
    }
    let mut parts = vec![
        "defaults",
        "backend",
        "install.sh",
        "uninstall.sh",
        "public",
        "plugin.json",
    ];
    if text.contains(OLD) {
        fs::copy(&wrapper, dir.join("steam-wrapper.backup"))?;
        parts.push("steam-wrapper.backup");
    }
    let legacy = root.join("slsteam-userfix");
    if legacy.join("remove.sh").is_file() {
        ensure!(
            !legacy.with_extension("old").try_exists()?,
            "Previous migration backup exists."
        );
        run(Command::new("bash").arg(legacy.join("remove.sh")))?;
        fs::rename(&legacy, legacy.with_extension("old"))?;
    }
    fs::create_dir_all(here.join("data"))?;
    let backup = dir.join("previous");
    fs::create_dir(&backup)?;
    let mut changed = Vec::new();
    let operation = (|| -> Result<()> {
        for name in parts {
            let target = here.join(name);
            if target.is_symlink() || target.try_exists()? {
                ensure!(
                    target.is_symlink()
                        || matches!(name, "backend" | "defaults")
                        || target.is_file(),
                    "Unexpected directory"
                );
                fs::rename(&target, backup.join(name))?;
            }
            changed.push(name);
            fs::rename(dir.join(name), target)?;
        }
        if text.contains(OLD) {
            replace(&wrapper, &text.replace(OLD, NEW))?
        }
        Ok(())
    })();
    if let Err(e) = operation {
        for name in changed.into_iter().rev() {
            let target = here.join(name);
            if !dir.join(name).exists() {
                let _ = fs::rename(&target, dir.join(name));
            }
            let old = backup.join(name);
            if (old.is_symlink() || old.exists()) && fs::rename(&old, target).is_err() {
                bail!(
                    "Rollback failed. Backup saved in {}",
                    stage.keep().display()
                )
            }
        }
        return Err(e);
    }
    stop_lumen(root)
}

fn empty_tree(p: &Path) -> Result<bool> {
    for item in fs::read_dir(p)? {
        let entry = item?;
        if !entry.file_type()?.is_dir() || !empty_tree(&entry.path())? {
            return Ok(false);
        }
    }
    Ok(true)
}
pub fn remove(root: &Path) -> Result<()> {
    let (launcher, text) = wrapper(root)?;
    let here = root.join("fixextras");
    ensure!(
        !here.is_symlink() && !here.join("data").is_symlink(),
        "Unsafe installation path"
    );
    let db = here.join("data/userfix_applied.json");
    if db.try_exists()? {
        let v: Value = serde_json::from_slice(&fs::read(db)?)?;
        ensure!(
            v == json!({}) || v == json!({"apps":{}}) || v == json!({"apps":[]}),
            "Unfix all games and let Steam save the launch options first."
        );
    }
    let backups = here.join("data/userfix_backups");
    ensure!(
        !backups.try_exists()? || empty_tree(&backups)?,
        "Restore game backups before removing."
    );
    if text.contains(NEW) {
        replace(&launcher, &text.replace(NEW, OLD))?
    }
    stop_lumen(root)?;
    fs::remove_dir_all(here)?;
    Ok(())
}
