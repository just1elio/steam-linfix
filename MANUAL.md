# Install by hand

For those who prefer not to run an installer. Same requirements as in the [README](README.md).

## Install

1. Close Steam.
2. Download `Steam-LinFix-manual.tar.gz` from the [latest release](https://github.com/just1elio/steam-linfix/releases/latest).
3. Extract it into `~/.local/share` (press Ctrl+H in your file manager to see hidden folders). You should now have:

   ```
   ~/.local/share/fixextras/backend/main.lua
   ```

   Keep the folder name.

If your archive tool removed the Rust engine’s executable permission, restore it with this command.

```bash
chmod +x ~/.local/share/fixextras/defaults/linfix
```

4. Make a copy of this file, then open the original in a text editor:

   ```
   ~/.local/share/SLSsteam/path/steam
   ```

5. Find this line:

   ```bash
   LUMEN_BACKEND_DIR="$LUMEN_DIR/luatools/backend" \
   ```

   Replace it with this one. Keep the spaces in front of it and the `\` at the end:

   ```bash
   LUMEN_BACKEND_DIR="$([ -f "$HOME/.local/share/fixextras/backend/main.lua" ] && echo "$HOME/.local/share/fixextras/backend" || echo "$LUMEN_DIR/luatools/backend")" \
   ```

6. Log out and back in, so nothing old stays running. Then start Steam as usual.

## If the tile does not show

Check that `public` and `plugin.json` inside `fixextras` are links. Some archive tools skip them; these two commands create them:

```bash
ln -sfn ../Lumen/luatools/public ~/.local/share/fixextras/public
```

```bash
ln -sfn ../Lumen/luatools/plugin.json ~/.local/share/fixextras/plugin.json
```

A slsteam-moon update rewrites the launcher: repeat steps 4 and 5.

## Remove

**Unfix your games first.** Close Steam, put the original line back, then delete `~/.local/share/fixextras`. That also deletes your settings and the backups of game files.
