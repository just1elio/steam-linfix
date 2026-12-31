// Steam LinFix. Copyright (C) 2026 Elio. SPDX-License-Identifier: AGPL-3.0-only

// Steam LinFix: appended to the Fixes Menu fragment at run time (the file on disk
// is not edited). Adds one tile to the window and a small settings view.
;try {
  (function () {
    if (window.__fixExtrasObserver) return;
    var OVERLAY = "lumen-fixes-overlay";
    var ERRORS = {
      no_defaults: "There are no default settings",
      default_file_missing: "The default file is missing",
      path_not_absolute: "Write the full path, starting with /",
      unreadable_file: "That file could not be read",
      invalid_name: "That file name cannot be used",
      file_too_large: "The file is larger than 8 MB",
      line_too_long: "The line is too long"
    };
    // Laid out like Steam's own settings pages: rows, quiet fields, flat buttons.
    var CSS = [
      ".fixextras-view{display:flex;flex-direction:column;gap:16px}",
      ".fixextras-help{font-size:12px;line-height:1.45;color:var(--lumen-theme-muted,#8b929a)}",
      ".fixextras-view h4{margin:4px 0 0;font-size:13px;color:var(--lumen-theme-text,#fff)}",
      ".fixextras-row{display:flex;align-items:center;gap:14px;padding:0 0 14px;cursor:pointer;",
      "border-bottom:1px solid rgba(255,255,255,.07)}",
      ".fixextras-grow{flex:1 1 auto;min-width:0}",
      ".fixextras-name{font-size:13px;color:var(--lumen-theme-text,#dcdedf);overflow:hidden;",
      "text-overflow:ellipsis;white-space:nowrap}",
      ".fixextras-sub{margin-top:3px;font-size:11.5px;color:var(--lumen-theme-muted,#8b929a);",
      "overflow:hidden;text-overflow:ellipsis;white-space:nowrap}",
      ".fixextras-row input[type=checkbox]{appearance:none;-webkit-appearance:none;flex:0 0 auto;",
      "position:relative;width:38px;height:20px;margin:0;border-radius:10px;cursor:pointer;",
      "background:#3d4450;transition:background .15s}",
      ".fixextras-row input[type=checkbox]::after{content:'';position:absolute;top:2px;left:2px;",
      "width:16px;height:16px;border-radius:50%;background:#fff;transition:left .15s}",
      ".fixextras-row input[type=checkbox]:checked{background:var(--lumen-theme-accent,#1a9fff)}",
      ".fixextras-row input[type=checkbox]:checked::after{left:20px}",
      ".fixextras-field{display:flex;flex-direction:column;gap:7px}",
      ".fixextras-field label{font-size:11px;font-weight:700;letter-spacing:.8px;text-transform:uppercase;",
      "color:var(--lumen-theme-muted,#b8bcbf)}",
      ".fixextras-file,.fixextras-view input[type=text]{border-radius:2px;background:rgba(0,0,0,.28);",
      "border:1px solid transparent}",
      ".fixextras-btn.fixextras-add{align-self:flex-start}",
      ".fixextras-file{display:flex;align-items:center;gap:11px;padding:9px 9px 9px 12px}",
      ".fixextras-file>svg{flex:0 0 auto;width:20px;height:20px;color:var(--lumen-theme-muted,#8b929a)}",
      ".fixextras-file.empty .fixextras-name{color:var(--lumen-theme-muted,#8b929a)}",
      ".fixextras-view input[type=text]{width:100%;box-sizing:border-box;padding:10px 12px;",
      "color:var(--lumen-theme-text,#dcdedf);font:12.5px inherit;outline:none}",
      ".fixextras-view input[type=text]:focus{border-color:var(--lumen-theme-accent,#1a9fff)}",
      ".fixextras-btn{flex:0 0 auto;cursor:pointer;font:500 12px inherit;padding:8px 16px;border:0;",
      "border-radius:2px;background:var(--lumen-theme-raised,#3d4450);color:var(--lumen-theme-text,#dfe3e6)}",
      ".fixextras-btn:hover,.fixextras-btn.active-focus{filter:brightness(1.18)}",
      ".fixextras-btn.primary{min-width:88px;background:var(--lumen-theme-accent,#1a9fff);color:#fff}",
      ".fixextras-btn:disabled{opacity:.6;cursor:default}",
      ".fixextras-btn.primary.done{background:rgba(92,156,62,.35);color:#9bdc7c}",
      ".fixextras-btn.fixextras-link{padding:8px 0;background:none;color:var(--lumen-theme-muted,#8b929a)}",
      ".fixextras-btn.fixextras-link:hover,.fixextras-btn.fixextras-link.active-focus{",
      "color:var(--lumen-theme-text,#fff);text-decoration:underline}",
      ".fixextras-foot{position:relative;display:flex;align-items:center;gap:8px;padding-top:4px}",
      ".fixextras-by{position:absolute;left:50%;bottom:0;transform:translateX(-50%);font-size:11px;line-height:1;white-space:nowrap;opacity:.75;color:var(--lumen-theme-muted,#8b929a)}",
      // a message shares that spot, so the name steps aside while one is up
      ".fixextras-by:has(~.fixextras-status:not(:empty)){visibility:hidden}",
      ".fixextras-status{flex:1 1 auto;text-align:right;padding-right:6px;font-size:12px;",
      "color:var(--lumen-theme-muted,#8f98a0)}",
      ".fixextras-status.err{color:var(--lumen-theme-danger,#ec5c5c)}",
      ".fixextras-status.ok{color:#9bdc7c}",
      ".lumen-fx-grid>.lumen-fx-tile>.lumen-fx-badge.fixextras-pill{top:9px;right:8px;padding:4px 7px;white-space:nowrap;border:1px solid var(--lumen-theme-border,#46515e);border-radius:999px;background:var(--lumen-theme-raised,#2b3038);color:var(--lumen-theme-text,#cdd3da);font:700 10px 'Motiva Sans',Arial;letter-spacing:.1px}",
      ".lumen-fx-grid>.lumen-fx-tile.fixextras-tile:has(>.lumen-fx-badge){padding-top:15px}",
      ".lumen-fx-grid>.lumen-fx-tile.fixextras-bad{border-color:rgba(236,92,92,.65)}",
      ".lumen-fx-grid>.lumen-fx-tile.fixextras-bad .ds{color:#f07a7a}"
    ].join("");

    function el(tag, cls, text) {
      var n = document.createElement(tag);
      if (cls) n.className = cls;
      if (text) n.textContent = text;
      return n;
    }
    function button(label, onClick, primary) {
      var b = el("button", "fixextras-btn" + (primary ? " primary" : ""), label);
      b.type = "button";
      b.addEventListener("click", function (e) { e.preventDefault(); e.stopPropagation(); onClick(); });
      return b;
    }
    function parse(res) {
      try { return typeof res === "string" ? JSON.parse(res) : res; } catch (e) { return null; }
    }
    function request(change) {
      return call("SaveUserFixConfig", { payloadJson: JSON.stringify(change) }).then(function (res) {
        var p = parse(res);
        if (p && p.success) return p.config;
        throw new Error((p && (ERRORS[p.errorCode] || p.errorCode)) || "Could not save");
      });
    }

    var BLURB = "Your file and launch options, added with a fix";
    // Drawn in the same 24px style as the other tiles' icons.
    var ICON = '<svg viewBox="0 0 24 24" width="100%" height="100%" fill="currentColor" aria-hidden="true">' +
      '<path d="M3 5h9v2H3zM18 5h3v2h-3zM3 11h3v2H3zM12 11h9v2h-9zM3 17h11v2H3zM20 17h1v2h-1z"/>' +
      '<circle cx="15" cy="6" r="2.6"/><circle cx="9" cy="12" r="2.6"/><circle cx="17" cy="18" r="2.6"/></svg>';
    var FILE_ICON = '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">' +
      '<path d="M6 2h8l6 6v12a2 2 0 01-2 2H6a2 2 0 01-2-2V4a2 2 0 012-2zm7 1.5V9h5.5z"/></svg>';
    var PROBLEMS = {
      missing: "Problem: your file was not found",
      file: "Problem: your file could not be added",
      options: "Problem: launch options were not set",
      hooks: "Problem: not connected to the fixes"
    };
    // Like the other tiles: green with a label only when something is on this
    // game; red (with the reason) when something went wrong.
    function paint(tile) {
      var show = function (problem, applied, ready, disabled) {
        var text = disabled ? "Disabled" : applied ? "Applied \u2713"
          : ready && !problem ? "Auto with fixes" : "";
        var badge = tile.querySelector(".lumen-fx-badge");
        if (badge) tile.removeChild(badge);
        if (text) tile.appendChild(el("div", "lumen-fx-badge" + (disabled || !applied ? " fixextras-pill" : ""), text));
        tile.classList.toggle("applied", !!applied);
        tile.classList.toggle("fixextras-bad", !!problem);
        tile.querySelector(".ds").textContent = problem || BLURB;
      };
      var silent = "Problem: extras are not responding";
      call("GetUserFixHealth", {}).then(function (res) {
        var p = parse(res);
        if (!p || !p.success) show(silent);
        else show(p.problem ? PROBLEMS[p.problem] || silent : "", p.applied === true, p.ready === true, p.disabled === true);
      }).catch(function () { show(silent); });
    }

    function openView(body, onClose) {
      var hidden = [];
      for (var i = 0; i < body.children.length; i++) {
        hidden.push([body.children[i], body.children[i].style.display]);
        body.children[i].style.display = "none";
      }
      var view = el("div", "fixextras-view");
      var content = el("div", "fixextras-view");
      var foot = el("div", "fixextras-foot");
      var status = el("span", "fixextras-status");
      var fields = [];
      var config = null;

      function say(text, bad) {
        status.textContent = text && !bad ? "\u2713 " + text : text;
        status.className = "fixextras-status" + (bad ? " err" : " ok");
      }
      function close() {
        view.remove();
        hidden.forEach(function (h) { h[0].style.display = h[1]; });
        onClose();
      }
      function busy(value) {
        view.inert = value;
        view.querySelectorAll("button,input").forEach(function (field) { field.disabled = value; });
      }
      function save() {
        busy(true);
        var changes = [];
        fields.forEach(function (f) {
          changes.push({ action: "line", slot: f.slot, line: f.line.value });
        });
        return changes.reduce(function (chain, change) {
          return chain.then(function () {
            return request(change).then(function (c) { config = c; });
          });
        }, Promise.resolve());
      }
      function failed(e) { busy(false); say(String((e && e.message) || e), true); }

      // The Save button says what is happening: idle, saving, saved.
      var saveButton, savedTimer, restoreButton;
      function saveState(state) {
        clearTimeout(savedTimer);
        saveButton.disabled = state === "busy";
        saveButton.textContent = state === "busy" ? "Saving\u2026" : state === "done" ? "\u2713 Saved" : "Save";
        saveButton.classList.toggle("done", state === "done");
        if (state === "done") savedTimer = setTimeout(function () { saveState(""); }, 2000);
      }
      // anything typed or ticked means "Saved" is no longer true
      view.addEventListener("input", function () { say(""); saveState(""); });

      function slot(name, title, data) {
        var box = el("div", "fixextras-view");
        if (title) box.appendChild(el("h4", "", title));

        var fileField = el("div", "fixextras-field");
        fileField.appendChild(el("label", "", "Files"));
        var files = Array.isArray(data.files) ? data.files : [];
        function fileRow(title, note, empty) {
          var row = el("div", "fixextras-file" + (empty ? " empty" : ""));
          row.innerHTML = FILE_ICON;
          var about = el("div", "fixextras-grow");
          about.appendChild(el("div", "fixextras-name", title));
          about.appendChild(el("div", "fixextras-sub", note));
          row.appendChild(about);
          fileField.appendChild(row);
          return row;
        }
        files.forEach(function (f) {
          var row = fileRow(f.fileName, f.sourcePath || "Copied into the game folder");
          row.appendChild(button("Remove", function () {
            save().then(function () { return request({ action: "clear", slot: name, name: f.fileName }); })
              .then(function (c) { draw(c); say("Removed"); }).catch(failed);
          }));
        });
        if (!files.length) {
          fileRow("No files added", "Add the files to copy into the game folder", true);
        }
        var picker = el("input");
        picker.type = "file";
        picker.multiple = true;
        picker.style.display = "none";
        function upload(file) {
          return new Promise(function (resolve, reject) {
            var reader = new FileReader();
            reader.onload = function () {
              var url = String(reader.result || "");
              request({ action: "upload", slot: name, name: file.name,
                        data: url.slice(url.indexOf(",") + 1) })
                .then(function (c) { config = c; resolve(); }, reject);
            };
            reader.onerror = function () { reject(new Error(ERRORS.unreadable_file)); };
            reader.readAsDataURL(file);
          });
        }
        picker.addEventListener("change", function () {
          var chosen = Array.prototype.slice.call(picker.files || []);
          if (!chosen.length) return;
          if (chosen.some(function (f) { return f.size > 8 * 1024 * 1024; })) {
            say(ERRORS.file_too_large, true);
            return;
          }
          chosen.reduce(function (chain, file) {
            return chain.then(function () { return upload(file); });
          }, save()).then(function () {
            draw(config);
            say(chosen.length > 1 ? chosen.length + " files added" : "File added");
          }).catch(function (e) { draw(config); failed(e); });
        });
        var add = button("Add file\u2026", function () { picker.click(); });
        add.classList.add("fixextras-add");
        fileField.appendChild(add);
        fileField.appendChild(picker);
        box.appendChild(fileField);

        var lineField = el("div", "fixextras-field");
        lineField.appendChild(el("label", "", "Launch Options"));
        var line = el("input");
        line.type = "text";
        line.spellcheck = false;
        line.placeholder = "PROTON_LOG=1 %command%";
        line.value = data.line || "";
        lineField.appendChild(line);
        // LuaTools works out the DLL override from the fix itself.
        if (name !== "spacewar") {
          lineField.appendChild(el("div", "fixextras-help",
            "No need to add WINEDLLOVERRIDES: LuaTools adds it when a fix needs it."));
        }
        box.appendChild(lineField);

        fields.push({ slot: name, line: line });
        content.appendChild(box);
      }

      function draw(c) {
        busy(false);
        config = c;
        restoreButton.style.display = c.hasDefaults ? "" : "none";
        fields = [];
        content.textContent = "";
        var check = el("input");
        check.type = "checkbox";
        check.checked = !!c.split;
        check.addEventListener("change", function () {
          var split = check.checked;
          save().then(function () { return request({ action: "split", split: split }); })
            .then(function (next) { draw(next); say(""); })
            .catch(function (e) { check.checked = !split; failed(e); });
        });
        var on = el("input");
        on.type = "checkbox";
        on.checked = !c.disabled;
        on.addEventListener("change", function () {
          var off = !on.checked;
          save().then(function () { return request({ action: "disable", disabled: off }); })
            .then(function (next) { draw(next); say(off ? "Disabled" : "Enabled"); })
            .catch(function (e) { on.checked = off; failed(e); });
        });
        var power = el("label", "fixextras-row");
        var powerWords = el("div", "fixextras-grow");
        powerWords.appendChild(el("div", "fixextras-name", "Add with fixes"));
        powerWords.appendChild(el("div", "fixextras-sub", c.disabled
          ? "Disabled: fixes are applied without your files and line"
          : "Turn off to apply fixes without them"));
        power.appendChild(powerWords);
        power.appendChild(on);
        content.appendChild(power);

        var toggle = el("label", "fixextras-row");
        var words = el("div", "fixextras-grow");
        words.appendChild(el("div", "fixextras-name", "Separate settings for each fix"));
        words.appendChild(el("div", "fixextras-sub", "LuaTools Fixes and Spacewar get their own"));
        toggle.appendChild(words);
        toggle.appendChild(check);
        content.appendChild(toggle);
        if (c.split) {
          slot("luatools", "LuaTools Fixes", c.luatools);
          slot("spacewar", "Spacewar Simulation", c.spacewar);
        } else {
          slot("all", "", c.all);
        }
      }

      view.appendChild(el("div", "fixextras-help",
        "Added when you apply a fix, removed by Unfix. Used for every game."));
      view.appendChild(content);
      // Two clicks, so a stray one does not throw the player's settings away.
      var armed;
      restoreButton = button("Restore defaults", function () {
        if (!armed) {
          restoreButton.textContent = "Click again to restore";
          armed = setTimeout(disarm, 3000);
          return;
        }
        disarm();
        saveState("");
        busy(true);
        request({ action: "defaults" })
          .then(function (c) { draw(c); say("Defaults restored"); }).catch(failed);
      });
      restoreButton.style.display = "none";
      function disarm() {
        clearTimeout(armed);
        armed = null;
        restoreButton.textContent = "Restore defaults";
      }
      restoreButton.classList.add("fixextras-link");
      foot.appendChild(restoreButton);
      foot.appendChild(el("span", "fixextras-by", "Made by Elio"));
      foot.appendChild(status);
      foot.appendChild(button("Back", close));
      saveButton = button("Save", function () {
        if (!config) return;
        say("");
        saveState("busy");
        save().then(function () { draw(config); saveState("done"); })
          .catch(function (e) { saveState(""); failed(e); });
      }, true);
      foot.appendChild(saveButton);
      view.appendChild(foot);
      body.appendChild(view);

      call("GetUserFixConfig", {}).then(function (res) {
        var p = parse(res);
        if (p && p.success) draw(p.config);
        else say("Could not load the settings", true);
      }).catch(function () { say("Could not load the settings", true); });
    }

    function addTile() {
      var overlay = document.getElementById(OVERLAY);
      var grid = overlay && overlay.querySelector(".lumen-fx-grid");
      if (!grid || grid.querySelector(".fixextras-tile")) return;
      if (!document.getElementById("fixextras-style")) {
        var style = el("style", "", CSS);
        style.id = "fixextras-style";
        (document.head || document.documentElement).appendChild(style);
      }
      var tile = el("div", "lumen-fx-tile fixextras-tile");
      var icon = el("div", "ic");
      icon.innerHTML = ICON;
      tile.appendChild(icon);
      tile.appendChild(el("div", "tl", "Steam LinFix"));
      tile.appendChild(el("div", "ds", BLURB));
      tile.addEventListener("click", function (e) {
        e.preventDefault();
        openView(grid.parentNode, function () { paint(tile); });
      });
      grid.appendChild(tile);
      paint(tile);
    }

    window.__fixExtrasObserver = new MutationObserver(addTile);
    window.__fixExtrasObserver.observe(document.documentElement, { childList: true, subtree: true });
    addTile();
  })();
} catch (e) {}
