use super::*;
use anyhow::Context;
use base64::{engine::general_purpose::STANDARD, Engine};
use flate2::read::GzDecoder;
use sha2::{Digest, Sha256};
use std::io::Read;

const API: &str = "https://api.github.com/repos/just1elio/steam-linfix/releases/latest";
const NAME: &str = "Steam-LinFix-installer.tar.gz";
const LIMIT: usize = 64 * 1024 * 1024;

// Only a first installation may fall back on transport failure. HTTP and
// integrity errors must never be treated as an offline installation.
fn get(url: &str, limit: usize, offline: bool) -> Result<Option<Vec<u8>>> {
    let response = Command::new("curl")
        .args([
            "-q",
            "-fsSL",
            "--proto",
            "=https",
            "--proto-redir",
            "=https",
            "--connect-timeout",
            "10",
            "--max-time",
            "90",
            "--max-filesize",
            &limit.to_string(),
            "-A",
            "Steam-LinFix-Updater",
            url,
        ])
        .output();
    let o = match response {
        Err(e) if offline && e.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        r => r.context("Download requires curl")?,
    };
    if offline && matches!(o.status.code(), Some(5 | 6 | 7 | 28 | 52 | 55 | 56)) {
        return Ok(None);
    }
    ensure!(
        o.status.success(),
        "GitHub download failed: {}",
        String::from_utf8_lossy(&o.stderr)
    );
    ensure!(
        !o.stdout.is_empty() && o.stdout.len() <= limit,
        "Invalid download size"
    );
    Ok(Some(o.stdout))
}

pub fn latest(dest: &Path, offline: bool) -> Result<bool> {
    let Some(raw) = get(API, 2 * 1024 * 1024, offline)? else {
        return Ok(false);
    };
    let release: Value = serde_json::from_slice(&raw)?;
    ensure!(
        release["draft"] == false && release["prerelease"] == false,
        "No stable release available"
    );
    let tag = release["tag_name"].as_str().context("No version")?;
    let version = semver::Version::parse(tag.trim_start_matches('v'))?;
    ensure!(
        version.pre.is_empty() && tag == format!("v{version}"),
        "Invalid stable version"
    );
    // Never install an older public build over the bundled release.
    if version < semver::Version::parse(env!("CARGO_PKG_VERSION"))? {
        return Ok(false);
    }
    let asset = release["assets"]
        .as_array()
        .context("Missing release assets")?
        .iter()
        .find(|a| a["name"] == NAME && a["state"] == "uploaded")
        .context("Missing installer")?;
    let size = asset["size"].as_u64().context("Missing installer size")? as usize;
    ensure!((1..=LIMIT).contains(&size), "Invalid archive size");
    let hash = asset["digest"]
        .as_str()
        .context("Missing SHA-256 checksum")?;
    ensure!(
        hash.starts_with("sha256:") && hash.len() == 71,
        "Missing SHA-256 checksum"
    );
    let url = format!("https://github.com/just1elio/steam-linfix/releases/download/{tag}/{NAME}");
    let Some(data) = get(&url, size, offline)? else {
        return Ok(false);
    };
    ensure!(
        data.len() == size && format!("sha256:{:x}", Sha256::digest(&data)) == hash,
        "Installer verification failed"
    );
    unpack(&data, dest)?;
    let config: Value = serde_json::from_slice(&fs::read(dest.join("defaults/defaults.json"))?)?;
    ensure!(
        config["version"] == tag
            && config["files"]
                .as_array()
                .is_some_and(|a| a.iter().any(|f| f == "fix.so"))
            && config["line"].as_str().is_some_and(|s| !s.is_empty()),
        "Incorrect release contents"
    );
    Ok(true)
}

fn unpack(data: &[u8], dest: &Path) -> Result<()> {
    let mut outer = tar::Archive::new(GzDecoder::new(data).take((2 * LIMIT) as u64));
    let mut entries = outer.entries()?;
    let mut item = entries.next().context("Empty archive")??;
    ensure!(
        item.path()?.as_ref() == Path::new("Steam-LinFix-installer.desktop")
            && item.header().entry_type().is_file()
            && item.size() <= 2 * LIMIT as u64,
        "Invalid installer"
    );
    let mut desktop = String::new();
    item.read_to_string(&mut desktop)?;
    let payload = STANDARD.decode(
        desktop
            .lines()
            .filter_map(|l| l.strip_prefix("#P "))
            .collect::<String>(),
    )?;
    let mut inner = tar::Archive::new(GzDecoder::new(&payload[..]).take(LIMIT as u64));
    for entry in inner.entries()? {
        let mut file = entry?;
        if file.header().entry_type().is_dir() {
            continue;
        }
        let path = file.path()?.strip_prefix("installer")?.to_owned();
        ensure!(
            file.header().entry_type().is_file()
                && path
                    .components()
                    .all(|p| matches!(p, std::path::Component::Normal(_))),
            "Unexpected archive entry"
        );
        let name = path.to_str().context("Invalid path")?;
        if name == "setup.sh" {
            continue;
        }
        ensure!(
            matches!(
                name,
                "backend/main.lua"
                    | "backend/userfix.lua"
                    | "backend/menu-addition.js"
                    | "install.sh"
                    | "uninstall.sh"
            ) || (path.starts_with("defaults") && path.components().count() == 2),
            "Unexpected package file"
        );
        let target = dest.join(path);
        fs::create_dir_all(target.parent().unwrap())?;
        let mut out = fs::File::create_new(target)?;
        ensure!(
            std::io::copy(&mut file, &mut out)? > 0,
            "Empty package file"
        );
    }
    for name in [
        "defaults/fix.so",
        "defaults/linfix",
        "defaults/defaults.json",
    ] {
        ensure!(dest.join(name).is_file(), "Incomplete release")
    }
    Ok(())
}
