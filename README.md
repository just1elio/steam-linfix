# 🐧 Steam LinFix

Both the installer and the manual package include `fix.so` and its launch options. Install Steam LinFix and apply a fix from the LuaTools Fixes Menu. Steam LinFix handles the rest.

by Elio · [🇸🇦 العربية](README.ar.md)

> [!CAUTION]
> - Don't use `fix.so` in any game with anti-cheat: you risk a ban.
> - It is not guaranteed to work 100% with every game.

![Steam LinFix in the Fixes Menu](docs/demo.gif)

| Fixes Menu | Settings |
|---|---|
| ![The Steam LinFix tile in the Fixes Menu](docs/menu.png) | ![The Steam LinFix settings page](docs/settings.png) |

## 🪶 Lightweight and Built with Rust

Rust powers the installer, updater, file backups and launch options. Lua connects the engine to Lumen, and JavaScript displays the settings inside Steam.

| v1.1.0 on Linux x86_64 | Measurement |
|---|---:|
| Installer download | 371 KiB |
| Extracted Rust executable | 665 KiB |
| Start the engine and merge one launch command | 0.69 ms |
| Peak memory during that test | 2.9 MiB |

The time is the median of 31 runs after one warm-up. Peak RSS covers the Rust process. These measurements exclude Steam, the graphical interface and network downloads. [Benchmark source](installer/examples/measure.rs)

## 🌐 fix.so and online play

On Linux, Spacewar Simulation or an Online Fix can fail to connect when the game uses a different AppID from its own. I made Steam LinFix to add `fix.so` to your games to help with this issue.

## ✨ What it does

- Keeps a local copy of `fix.so` and copies it into the game folder when you apply a fix.
- Adds its launch line, merged with whatever the game already had.
- Backs up a game file that has the same name, and puts it back on Unfix.
- One setting for both fixes, or separate ones for LuaTools Fixes and Spacewar.
- Can be switched off without losing your settings.
- Shows its state on the tile: `Auto with fixes`, `Applied`, `Disabled`, or a red border, which means something is wrong, with the reason written.
- If you like, you can also have it add files and launch options that you upload yourself.

## 📋 Requirements

Linux on x86_64, with Steam installed from your distribution's packages (**Flatpak and Snap Steam are not supported**), and these installed and working:

- [slsteam-moon](https://github.com/swwayps/slsteam-moon)
- [Lumen](https://github.com/swwayps/lumen)
- [LuaTools for Linux](https://github.com/swwayps/luatools-moon)

### 🧩 Don't have them yet?

Install them first: Steam LinFix does nothing without them. Their own one-line installer, from [LuaTools for Linux](https://github.com/swwayps/luatools-moon#install), sets up all three. Run it in a terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/swwayps/luatools-moon/main/install.sh | bash
```

Check their page for the current command. Start Steam once and make sure the Fixes Menu works, then continue below.

## 📥 Install

1. Download `Steam-LinFix-installer.tar.gz` from the [latest release](https://github.com/just1elio/steam-linfix/releases/latest).
2. Extract it (right-click, then Extract).
3. Close Steam.
4. Double-click `Steam-LinFix-installer.desktop`. If your system asks whether to run it, accept.
5. Click **Install**. The installer downloads and installs the latest stable release from GitHub. If you’re offline, it installs the bundled version. Once it finishes, start Steam as usual.

You can delete the archive and installer after installation. Keep the installer if you’d like to reuse it for updates and repairs, even after a new release comes out.

The installer includes the compiled engine. You don’t need Rust or Python to run it. It uses `kdialog` or `zenity` for dialogs and `curl` for downloads. Older v1.0.x installers still need Python 3 to fetch updates.

### 🔧 Double-clicking doesn’t work?

Right-click the installer and choose **Run** if available. If you see **Allow Launching**, select it and then double-click the installer.

If neither option appears, try moving the installer to your desktop and right-clicking it there.

If it still won’t start, open a terminal in the folder containing the installer and try this command.

```bash
gio launch ./Steam-LinFix-installer.desktop
```

**Don’t have `gio` or prefer to install by hand?** Download `Steam-LinFix-manual.tar.gz` from the [latest release](https://github.com/just1elio/steam-linfix/releases/latest) and follow the [manual installation instructions](MANUAL.md).

## 🎮 Use

1. After installation, open the LuaTools Fixes Menu for your game.
2. Apply a fix as usual. Steam LinFix automatically copies `fix.so` into the game folder and merges its launch options with yours.

You can skip the settings page. **Unfix** removes what Steam LinFix added and restores any original file with the same name.

### ⚙️ Customize (optional)

Open **Steam LinFix** in the Fixes Menu to change your settings.

- Select **Add file…** to add other files or choose your own copy of `fix.so`.
- Edit **Launch Options** and press **Save**.
- Turn on **Separate settings for each fix** to configure LuaTools Fixes and Spacewar independently.
- Turn off **Add with fixes** to apply fixes without the extras and keep your settings.

To build from source, install Rust 1.89 or newer and Cargo. Run `bash build.sh` to create both packages in `dist/`, or `bash install.sh` to install directly. After building, run `cargo run --release --locked --manifest-path installer/Cargo.toml --example measure` to repeat the benchmark.

The repository does not include `fix.so`. Put it in `defaults/fix.so` before building or add it after installation. Select it with **Add file…**, enter the following line in **Launch Options** and press **Save**.

```
LD_AUDIT=./fix.so %command%
```

### 💡 You might also like

If you want to manage your Steam launch options without typing commands yourself, check out [**Zinad (زناد)**](https://github.com/itsjustVi/zinad/releases), made by [Vi](https://github.com/itsjustVi) 💗

Pick a game and toggle what you need, from performance tweaks to an FPS overlay. Supports both English and Arabic.

## 🔄 Update or repair

Close Steam, open the installer you saved and choose **Update**. It downloads and installs the latest stable release from GitHub. If you’re already up to date, it reinstalls that release to repair missing or damaged files.

Try **Update** if the tile disappears after a Steam or slsteam-moon update. Repairs also need an internet connection. If the download fails, your installed version stays in place.

If your installer predates automatic downloads, get the [new installer](https://github.com/just1elio/steam-linfix/releases/latest) once and keep it for future updates.

### 📦 What happens to `fix.so` after an update?

Starting with **v1.0.1**, Steam LinFix checks for a new bundled `fix.so` the first time you start Steam after **Update**. If you use the bundled file, your saved copy updates automatically. You don’t need **Restore defaults**.

- Your own copy of `fix.so` stays in place. If you removed it from settings, it stays removed.
- Your launch options, other files and settings stay intact. Separate LuaTools Fixes and Spacewar settings are handled independently.
- Games you already fixed keep their existing copies. To use the new file in a game, select **Unfix** and then apply **Fix** again.

> [!WARNING]
> Only choose **Restore defaults** if you want to reset all settings. Confirming removes your custom files from the add-on and resets your launch options to the bundled defaults.

## 🗑️ Uninstall

**Unfix your games first.** Uninstalling deletes your settings and the backups of your game files that the add-on made.

Close Steam, double-click the installer and press **Remove**.

## 📂 What it touches

- Its own folder, `~/.local/share/fixextras`.
- One line in the Steam launcher, `~/.local/share/SLSsteam/path/steam`.
- The launch options and game folders of the games you apply fixes to.

No LuaTools or Lumen file is edited.

## 🛠️ Custom defaults for source builds (optional)

To ship your own starting setup, create a `defaults` folder next to `install.sh` before installing, with your files and a `defaults.json`:

```json
{ "files": ["my-fix.dll"], "line": "PROTON_LOG=1 %command%" }
```

They are applied on the first start, and **Restore defaults** brings them back.

## 🤝 Credits

- Steam LinFix is made by **Elio**.
- [yesyes0649](https://github.com/yesyes0649) developed the bundled `fix.so` as part of [steamnetsock-patch](https://github.com/yesyes0649/steamnetsock-patch).
- Moral support: **Vi**. Strictly moral, not a single line of code.

Our tool runs on top of other developers' tools, and the credit is theirs:

- [Lumen](https://github.com/swwayps/lumen) and [slsteam-moon](https://github.com/swwayps/slsteam-moon)
- [LuaTools for Linux](https://github.com/swwayps/luatools-moon), a fork of ltsteamplugin by piqseu, originally by madoiscool
- [SLSsteam](https://github.com/AceSLS/SLSsteam) by AceSLS

## 📜 License

Copyright (C) 2026 Elio.

[GNU AGPL v3.0](LICENSE). You may use, change and share it, as long as you keep the copyright notice and publish your source under the same license.
