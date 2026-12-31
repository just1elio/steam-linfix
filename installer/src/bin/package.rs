// Steam LinFix. Copyright (C) 2026 Elio. SPDX-License-Identifier: AGPL-3.0-only
//! Build both release assets. Keep the v1.0.x payload names and #P records.
use anyhow::{ensure, Result};
use base64::{engine::general_purpose::STANDARD, Engine};
use flate2::{write::GzEncoder, Compression};
use serde_json::{json, Value};
use std::{env, fs, io::Write, os::unix::fs::PermissionsExt, path::Path};
use tar::{Builder, Header};
type Archive = Builder<GzEncoder<Vec<u8>>>;
fn archive() -> Archive {
    Builder::new(GzEncoder::new(Vec::new(), Compression::best()))
}
fn finish(a: Archive) -> Result<Vec<u8>> {
    Ok(a.into_inner()?.finish()?)
}
fn add(a: &mut Archive, name: &str, data: &[u8], mode: u32) -> Result<()> {
    let mut h = Header::new_gnu();
    h.set_mode(mode);
    h.set_size(data.len() as u64);
    h.set_cksum();
    a.append_data(&mut h, name, data)?;
    Ok(())
}
fn files(folder: &str) -> Result<Vec<String>> {
    let mut names = vec![];
    for entry in fs::read_dir(folder)? {
        let item = entry?;
        ensure!(
            item.file_type()?.is_file(),
            "Expected regular files in {folder}"
        );
        names.push(
            item.file_name()
                .into_string()
                .map_err(|_| anyhow::anyhow!("Non-UTF8 filename"))?,
        )
    }
    names.sort();
    Ok(names)
}
fn save(path: &Path, data: &[u8], mode: u32) -> Result<()> {
    let parent = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    fs::create_dir_all(parent)?;
    let mut file = tempfile::NamedTempFile::new_in(parent)?;
    file.write_all(data)?;
    file.as_file()
        .set_permissions(fs::Permissions::from_mode(mode))?;
    file.persist(path)?;
    println!("Built {} ({} bytes)", path.display(), data.len());
    Ok(())
}
fn main() -> Result<()> {
    let binary = fs::read(env::current_exe()?.with_file_name("steam-linfix"))?;
    let out = env::args()
        .nth(1)
        .unwrap_or_else(|| "dist/Steam-LinFix-installer.desktop".into());
    let config = Path::new("defaults/defaults.json");
    let mut defaults: Value = if config.is_file() {
        serde_json::from_slice(&fs::read(config)?)?
    } else if Path::new("defaults/fix.so").is_file() {
        json!({"files":["fix.so"],"line":"LD_AUDIT=./fix.so %command%"})
    } else {
        Value::Null
    };
    if !defaults.is_null() {
        ensure!(defaults.is_object(), "Invalid defaults.json");
        defaults["version"] = json!(format!("v{}", env!("CARGO_PKG_VERSION")));
    }
    if out == "--core" {
        save(Path::new("defaults/linfix"), &binary, 0o755)?;
        if !config.exists() && !defaults.is_null() {
            save(config, &serde_json::to_vec(&defaults)?, 0o644)?
        }
        return Ok(());
    }
    let mut payload = archive();
    let mut manual = archive();
    for (a, base) in [(&mut payload, "installer"), (&mut manual, "fixextras")] {
        for name in [
            "backend/main.lua",
            "backend/menu-addition.js",
            "backend/userfix.lua",
        ] {
            add(a, &format!("{base}/{name}"), &fs::read(name)?, 0o644)?;
        }
        add(a, &format!("{base}/defaults/linfix"), &binary, 0o755)?;
        if !defaults.is_null() {
            add(
                a,
                &format!("{base}/defaults/defaults.json"),
                &serde_json::to_vec(&defaults)?,
                0o644,
            )?;
            let mut names = if let Some(list) = defaults["files"].as_array() {
                list.iter()
                    .map(|v| {
                        v.as_str()
                            .ok_or_else(|| anyhow::anyhow!("Invalid default filename"))
                    })
                    .collect::<Result<Vec<_>>>()?
            } else {
                defaults["fileName"].as_str().into_iter().collect()
            };
            names.sort();
            names.dedup();
            for file in names {
                ensure!(
                    !file.is_empty()
                        && !matches!(file, "." | ".." | "linfix" | "defaults.json")
                        && !file.contains(['/', '\\'])
                        && !Path::new("defaults").join(file).is_symlink(),
                    "Invalid default filename"
                );
                {
                    add(
                        a,
                        &format!("{base}/defaults/{file}"),
                        &fs::read(format!("defaults/{file}"))?,
                        0o644,
                    )?;
                }
            }
        }
    }
    for name in ["install.sh", "uninstall.sh", "installer/setup.sh"] {
        add(
            &mut payload,
            &format!("installer/{}", name.trim_start_matches("installer/")),
            &fs::read(name)?,
            0o755,
        )?;
    }
    let mut desktop = include_bytes!("../../launcher.desktop").to_vec();
    for chunk in STANDARD.encode(finish(payload)?).as_bytes().chunks(76) {
        desktop.extend_from_slice(b"#P ");
        desktop.extend_from_slice(chunk);
        desktop.push(b'\n');
    }
    let mut packed = archive();
    add(
        &mut packed,
        "Steam-LinFix-installer.desktop",
        &desktop,
        0o755,
    )?;
    for name in [
        "README.md",
        "README.ar.md",
        "MANUAL.md",
        "MANUAL.ar.md",
        "LICENSE",
    ] {
        add(
            &mut manual,
            &format!("fixextras/{name}"),
            &fs::read(name)?,
            0o644,
        )?;
    }
    add(
        &mut manual,
        "fixextras/installer/examples/measure.rs",
        include_bytes!("../../examples/measure.rs"),
        0o644,
    )?;
    for file in files("docs")? {
        let name = format!("docs/{file}");
        add(
            &mut manual,
            &format!("fixextras/{name}"),
            &fs::read(&name)?,
            0o644,
        )?;
    }
    for name in ["public", "plugin.json"] {
        let mut h = Header::new_gnu();
        h.set_entry_type(tar::EntryType::Symlink);
        h.set_mode(0o777);
        h.set_size(0);
        manual.append_link(
            &mut h,
            format!("fixextras/{name}"),
            format!("../Lumen/luatools/{name}"),
        )?;
    }
    let out = Path::new(&out);
    save(out, &desktop, 0o755)?;
    save(
        &out.with_file_name("Steam-LinFix-installer.tar.gz"),
        &finish(packed)?,
        0o644,
    )?;
    save(
        &out.with_file_name("Steam-LinFix-manual.tar.gz"),
        &finish(manual)?,
        0o644,
    )
}
