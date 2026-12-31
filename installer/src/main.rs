// Steam LinFix. Copyright (C) 2026 Elio. SPDX-License-Identifier: AGPL-3.0-only
mod engine;
mod files;
mod options;
mod setup;
mod update;
use anyhow::{bail, ensure, Result};
use serde_json::{json, Value};
use std::{
    env, fs,
    path::{Path, PathBuf},
    process::{Command, Output},
};

fn run(cmd: &mut Command) -> Result<Output> {
    let o = cmd.output()?;
    ensure!(
        o.status.success(),
        "{} failed: {}",
        cmd.get_program().to_string_lossy(),
        String::from_utf8_lossy(&o.stderr)
    );
    Ok(o)
}
fn main() {
    let mut args = env::args_os().skip(1);
    let mode = args.next().unwrap_or_default();
    if mode == "rpc" {
        let reply = match engine::request() {
            Ok(v) => json!({"ok":true,"value":v}),
            Err(e) => json!({"ok":false,"error":e.to_string()}),
        };
        println!("{reply}");
        return;
    }
    if mode == "--version" {
        println!("Steam LinFix {}", env!("CARGO_PKG_VERSION"));
        return;
    }
    let res = (|| -> Result<()> {
        let home =
            PathBuf::from(env::var_os("HOME").ok_or_else(|| anyhow::anyhow!("Missing HOME"))?);
        ensure!(
            home.is_absolute() && home.parent().is_some(),
            "Invalid HOME"
        );
        let root = home.join(".local/share");
        match mode.to_str() {
            Some("gui") => gui(
                &root,
                Path::new(
                    &args
                        .next()
                        .ok_or_else(|| anyhow::anyhow!("Missing package"))?,
                ),
            ),
            Some("install-local") => setup::install(
                &root,
                Path::new(
                    &args
                        .next()
                        .ok_or_else(|| anyhow::anyhow!("Missing source"))?,
                ),
            ),
            Some("remove") => setup::remove(&root),
            _ => bail!("Open Steam-LinFix-installer.desktop to install."),
        }
    })();
    if let Err(e) = res {
        eprintln!("{e:#}");
        std::process::exit(1)
    }
}

const TITLE: &str = "Steam LinFix";
fn dialog(kde: bool, k: &[&str], z: &[&str]) -> Result<Output> {
    let mut cmd = Command::new(if kde { "kdialog" } else { "zenity" });
    cmd.args(["--title", TITLE]).args(if kde { k } else { z });
    Ok(cmd.output()?)
}
fn gui(root: &Path, src: &Path) -> Result<()> {
    let available = |name: &str| {
        env::split_paths(&env::var_os("PATH").unwrap_or_default()).any(|d| d.join(name).is_file())
    };
    let kde = available("kdialog");
    if !kde && !available("zenity") {
        let msg = "Steam LinFix needs kdialog or zenity. Install one or use the manual package.";
        let _ = Command::new("notify-send").args([TITLE, msg]).status();
        bail!(msg)
    }
    let ask = |text: &str, label: &str| -> Result<bool> {
        Ok(dialog(
            kde,
            &["--warningcontinuecancel", text, "--continue-label", label],
            &[
                "--question",
                "--no-markup",
                "--text",
                text,
                "--ok-label",
                label,
                "--cancel-label",
                "Cancel",
            ],
        )?
        .status
        .success())
    };
    let here = root.join("fixextras");
    let installed = ["backend/main.lua", "install.sh", "data/userfix.json"]
        .iter()
        .any(|p| here.join(p).is_file());
    let remove = if installed {
        let msg = "Steam LinFix is already installed.";
        let choice = dialog(
            kde,
            &[
                "--yesnocancel",
                msg,
                "--yes-label",
                "Update",
                "--no-label",
                "Remove",
            ],
            &[
                "--question",
                "--no-markup",
                "--text",
                msg,
                "--ok-label",
                "Update",
                "--cancel-label",
                "Cancel",
                "--extra-button",
                "Remove",
            ],
        )?;
        if (kde && choice.status.code() == Some(1))
            || (!kde && String::from_utf8_lossy(&choice.stdout).trim() == "Remove")
        {
            if !ask("Unfix your games first.\n\nRemoving also deletes your Steam LinFix settings and the backups of game files.","Remove")?{return Ok(())}
            true
        } else if choice.status.success() {
            false
        } else {
            return Ok(());
        }
    } else {
        if !ask("Install Steam LinFix?", "Install")? {
            return Ok(());
        }
        false
    };
    let action = || -> Result<()> {
        if remove {
            return setup::remove(root);
        }
        let temp = tempfile::tempdir()?;
        let source = if update::latest(temp.path(), !installed)? {
            temp.path()
        } else {
            src
        };
        setup::install(root, source)
    };
    while setup::steam_running()? {
        if !ask(
            "Close Steam (Steam menu, then Exit), then press Try again.",
            "Try again",
        )? {
            return Ok(());
        }
    }
    if let Err(e) = action() {
        let msg = format!("Nothing was finished.\n\n{e:#}");
        dialog(
            kde,
            &["--error", &msg],
            &["--error", "--no-markup", "--text", &msg],
        )?;
        return Err(e);
    }
    let msg = if remove {
        "Removed. Open Steam as usual."
    } else {
        "Installed. Open Steam as usual."
    };
    dialog(
        kde,
        &["--msgbox", msg],
        &["--info", "--no-markup", "--text", msg],
    )?;
    Ok(())
}
