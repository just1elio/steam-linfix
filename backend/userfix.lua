-- Steam LinFix. Copyright (C) 2026 Elio. SPDX-License-Identifier: AGPL-3.0-only
-- userfix.lua: an extra file and extra Launch Options that the user configures,
-- added when a fix is applied and removed again by Unfix.
--
-- Slots: "all" (default, both fixes) or, when split, "luatools" and "spacewar".

local cjson = require("json")

local userfix = {}

local KINDS = { "luatools", "spacewar" }
local SLOTS = { all = true, luatools = true, spacewar = true }
local MAX_FILE_BYTES = 8 * 1024 * 1024
local MAX_LINE_BYTES = 2000

-- ── files ───────────────────────────────────────────────────────────────────

local function read_file(path)
    local f, _, errno = io.open(path, "rb")
    if not f then return nil, errno end
    local data = f:read("*a")
    f:close()
    return data
end

local function quote(value)
    return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

local function run(command)
    local ok = os.execute(command)
    return ok == true or ok == 0
end

local function write_file(path, data, mode_source)
    local pipe = io.popen("mktemp -- " .. quote(path .. ".XXXXXXXXXX"))
    if not pipe then return false end
    local temp = pipe:read("*l")
    pipe:close()
    if not temp then return false end
    local f = io.open(temp, "wb")
    if not f then os.remove(temp); return false end
    local ok = f:write(data)
    ok = f:close() and ok
    if ok and mode_source then
        ok = run("chmod --reference=" .. quote(mode_source) .. " -- " .. quote(temp))
    end
    if not ok or not os.rename(temp, path) then
        os.remove(temp)
        return false
    end
    return true
end

local root_override
local function data_path(name)
    local root = root_override or require("paths").backend_path("data")
    return root .. "/" .. name
end

function userfix.set_data_root(path) root_override = path end

local function mkdir(path) return run("mkdir -p -- " .. quote(path)) end

local function load_json(name)
    local raw, errno = read_file(data_path(name))
    if not raw and errno == 2 then return {} end
    local ok, value = pcall(cjson.decode, raw)
    if not ok or type(value) ~= "table" then error("Cannot read " .. name) end
    return value
end

local function save_json(name, value)
    if not mkdir(data_path("")) then return false end
    return write_file(data_path(name), cjson.encode(value))
end

local function safe_name(name)
    name = tostring(name or "")
    if name == "" or name == "." or name == ".." or #name > 200 then return nil end
    if name:find("[/\\%z\r\n]") then return nil end
    return name
end

-- ── config ──────────────────────────────────────────────────────────────────

function userfix.get_config()
    local raw = load_json("userfix.json")
    local config = { split = raw.split == true, disabled = raw.disabled == true }
    for slot in pairs(SLOTS) do
        local saved = type(raw[slot]) == "table" and raw[slot] or {}
        -- An earlier version kept a single fileName and sourcePath per slot.
        local list = type(saved.files) == "table" and saved.files or { saved }
        local files = {}
        for _, f in ipairs(list) do
            if type(f) == "table" and safe_name(f.fileName) then
                files[#files + 1] = {
                    fileName = f.fileName, sourcePath = tostring(f.sourcePath or ""),
                    bundledHash = f.bundledHash
                }
            end
        end
        config[slot] = { files = files, line = tostring(saved.line or "") }
    end
    return config
end

local staging
local function files_root() return staging or data_path("userfix_files") end
local function slot_file(slot, name) return files_root() .. "/" .. slot .. "/" .. name end

local function find_file(files, name)
    for i, f in ipairs(files) do
        if f.fileName == name then return i end
    end
end

-- Keep a copy of one file in the slot; the same name replaces the old copy.
local function store_file(config, slot, name, data, source, bundledHash)
    name = safe_name(name)
    if not name then return false, "invalid_name" end
    if type(data) ~= "string" then return false, "unreadable_file" end
    if #data > MAX_FILE_BYTES then return false, "file_too_large" end
    if not mkdir(files_root() .. "/" .. slot)
        or not write_file(slot_file(slot, name), data) then
        return false, "write_failed"
    end
    local files = config[slot].files
    files[find_file(files, name) or #files + 1] = {
        fileName = name, sourcePath = source or "", bundledHash = bundledHash
    }
    return true
end

local function clear_files(config, slot)
    if not run("rm -rf -- " .. quote(files_root() .. "/" .. slot)) then error("write_failed") end
    config[slot].files = {}
end

local function decode_base64(text)
    local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    local lookup, chunks, bytes = {}, {}, {}
    for i = 1, #alphabet do lookup[alphabet:byte(i)] = i - 1 end
    if #text % 4 ~= 0 or text:find("[^A-Za-z0-9+/=]") then return nil end
    for i = 1, #text, 4 do
        local a, b, c, d = text:byte(i, i + 3)
        if not lookup[a] or not lookup[b] or (c == 61 and d ~= 61)
            or (d == 61 and i + 3 ~= #text) then return nil end
        local n = lookup[a]*262144 + lookup[b]*4096 + (lookup[c] or 0)*64 + (lookup[d] or 0)
        bytes[#bytes + 1] = string.char(math.floor(n/65536), math.floor(n/256)%256, n%256)
        if #bytes == 1024 then
            chunks[#chunks + 1] = table.concat(bytes)
            bytes = {}
        end
    end
    chunks[#chunks + 1] = table.concat(bytes)
    local padding = text:sub(-2) == "==" and 2 or (text:sub(-1) == "=" and 1 or 0)
    return table.concat(chunks):sub(1, #text / 4 * 3 - padding)
end

-- ── defaults ────────────────────────────────────────────────────────────────
-- Optional folder shipped next to the add-on:
--   defaults.json  { "fileName": "name-of-the-file", "line": "launch options",
--                    "split": true, "luatools": { "line": ".." }, "spacewar": { "line": ".." } }
--   <that file>
-- With "split", each fix starts with its own line; "line" is the shared one.

local defaults_root
function userfix.set_defaults_root(path) defaults_root = path end

local function default_settings()
    local raw = defaults_root and read_file(defaults_root .. "/defaults.json")
    if not raw then return nil end
    local ok, value = pcall(cjson.decode, raw)
    if not ok or type(value) ~= "table" then return nil end
    local function clean(text)
        local one_line = tostring(text or ""):gsub("[\r\n]+", " ")
        return one_line:match("^%s*(.-)%s*$")
    end
    local files = {}
    for _, name in ipairs(type(value.files) == "table" and value.files or { value.fileName }) do
        files[#files + 1] = safe_name(name)
    end
    local out = { line = clean(value.line), files = files, split = value.split == true }
    for _, kind in ipairs(KINDS) do
        local own = type(value[kind]) == "table" and value[kind].line
        out[kind] = own and clean(own) or out.line
    end
    if out.line == "" and #out.files == 0 and not out.split then return nil end
    return out
end

function userfix.has_defaults() return default_settings() ~= nil end

-- Version 1.0.0 had no origin field. Only its exact shipped bytes qualify.
local LEGACY_HASH = "8e2bf1388069d44a8aac5e8291249782fd84759ecd3a90156264b91ebc02405d"
local function checksum(path)
    local pipe = io.popen("sha256sum < " .. quote(path))
    if not pipe then return nil end
    local line = pipe:read("*l")
    pipe:close()
    local hash = line and line:match("^(%x+)%s")
    if hash and #hash == 64 then return hash end
end

-- Put every setting back to the shipped one.
local function apply_defaults(config)
    local defaults = default_settings()
    if not defaults then return false, "no_defaults" end
    local data = {}
    for _, name in ipairs(defaults.files) do
        data[name] = read_file(defaults_root .. "/" .. name)
        if not data[name] then return false, "default_file_missing" end
    end
    for slot in pairs(SLOTS) do
        clear_files(config, slot)
        config[slot].line = ""
    end
    config.disabled = false
    config.split = defaults.split
    config.all.line = defaults.line
    local hash = data["fix.so"] and checksum(defaults_root .. "/fix.so")
    if data["fix.so"] and not hash then return false, "unreadable_file" end
    local slots = { "all" }
    if defaults.split then
        for _, kind in ipairs(KINDS) do
            config[kind].line = defaults[kind]
            slots[#slots + 1] = kind
        end
    end
    for _, slot in ipairs(slots) do
        for _, name in ipairs(defaults.files) do
            local ok, err = store_file(config, slot, name, data[name], nil,
                name == "fix.so" and hash or nil)
            if not ok then return false, err end
        end
    end
    return true
end

-- change = { action = "split"|"disable"|"line"|"path"|"upload"|"clear"|"defaults", slot, ... }
local function change_config(change)
    if type(change) ~= "table" then return false, "invalid_request" end
    local config = userfix.get_config()
    local action, slot = change.action, change.slot
    if action == "defaults" then
        local ok, err = apply_defaults(config)
        if not ok then return false, err end
    elseif action == "disable" then
        -- The settings are kept; fixes are just applied without them.
        config.disabled = change.disabled == true
    elseif action == "split" then
        config.split = change.split == true
        if config.split then
            -- Start both halves from the shared setting instead of from nothing.
            for _, kind in ipairs(KINDS) do
                local target, shared = config[kind], config.all
                if #target.files == 0 and target.line == "" then
                    target.line = shared.line
                    for _, f in ipairs(shared.files) do
                        local ok, err = store_file(config, kind, f.fileName,
                            read_file(slot_file("all", f.fileName)), f.sourcePath, f.bundledHash)
                        if not ok then return false, err end
                    end
                end
            end
        end
    elseif not SLOTS[slot] then
        return false, "invalid_request"
    elseif action == "line" then
        local line = tostring(change.line or ""):gsub("[\r\n]+", " ")
        line = line:match("^%s*(.-)%s*$")
        if #line > MAX_LINE_BYTES then return false, "line_too_long" end
        config[slot].line = line
    elseif action == "path" then
        local path = tostring(change.path or ""):match("^%s*(.-)%s*$")
        if path:sub(1, 2) == "~/" then path = (os.getenv("HOME") or "") .. path:sub(2) end
        if path:sub(1, 1) ~= "/" then return false, "path_not_absolute" end
        local data, name = read_file(path), path:match("[^/]+$")
        -- Saving again after the original was deleted keeps the copy we have.
        local at = find_file(config[slot].files, name)
        local kept = not data and at and config[slot].files[at].sourcePath == path
            and read_file(slot_file(slot, name))
        if not kept then
            local ok, err = store_file(config, slot, name, data, path, "custom")
            if not ok then return false, err end
        end
    elseif action == "upload" then
        local text = tostring(change.data or "")
        if #text > math.ceil(MAX_FILE_BYTES / 3) * 4 then return false, "file_too_large" end
        local ok, err = store_file(config, slot, change.name, decode_base64(text), nil, "custom")
        if not ok then return false, err end
    elseif action == "clear" then
        local at = change.name and find_file(config[slot].files, change.name)
        if at then
            if not os.remove(slot_file(slot, change.name)) then return false, "write_failed" end
            table.remove(config[slot].files, at)
        elseif not change.name then
            clear_files(config, slot)
        end
    else
        return false, "invalid_request"
    end
    if staging then return true, config end
    if not save_json("userfix.json", config) then return false, "write_failed" end
    return true
end

-- Stage file changes together. Keep the old directory until settings are durable.
local function commit_files(reset, apply)
    local live = files_root()
    local old, stage = live .. ".previous", live .. ".stage"
    if not mkdir(data_path("")) or run("test -e " .. quote(old))
        or not run("rm -rf -- " .. quote(stage)) then return false, "write_failed" end
    local exists = run("test -d " .. quote(live))
    if exists and not reset then
        if not run("cp -a -- " .. quote(live) .. " " .. quote(stage)) then return false, "write_failed" end
    elseif not mkdir(stage) then return false, "write_failed" end
    staging = stage
    local called, ok, config = pcall(apply)
    staging = nil
    if not called or not ok then
        run("rm -rf -- " .. quote(stage))
        return false, called and config or "write_failed"
    end
    if exists and not os.rename(live, old) then return false, "write_failed" end
    if os.rename(stage, live) then
        local saved, done = pcall(save_json, "userfix.json", config)
        if saved and done then
            if exists then run("rm -rf -- " .. quote(old)) end
            return true
        end
        os.rename(live, stage)
    end
    if exists then os.rename(old, live) end
    return false, "write_failed"
end

function userfix.change(change)
    if type(change) ~= "table" or change.action == "line" or change.action == "disable"
        or (change.action == "split" and not change.split) then return change_config(change) end
    return commit_files(change.action == "defaults", function() return change_config(change) end)
end

-- Run on startup for both manual and installer upgrades. Never seed deleted
-- entries, follow source paths, or rewrite files already copied into games.
function userfix.seed()
    local defaults = default_settings()
    if not defaults then return true end
    local raw, errno = read_file(data_path("userfix.json"))
    if not raw then
        if errno ~= 2 then return false end
        return userfix.change({ action = "defaults" })
    end
    local config, pending = userfix.get_config(), {}
    local bundled = false
    for _, name in ipairs(defaults.files) do
        if name == "fix.so" then bundled = true end
    end
    if not bundled then return true end
    local path = defaults_root .. "/fix.so"
    local data = read_file(path)
    if not data or #data == 0 or #data > MAX_FILE_BYTES then return false end
    local hash = checksum(path)
    if not hash then return false end
    for slot in pairs(SLOTS) do
        local files = config[slot].files
        local at = find_file(files, "fix.so")
        local entry = at and files[at]
        if entry and entry.sourcePath == "" and entry.bundledHash ~= "custom"
            and entry.bundledHash ~= hash then
            local saved = slot_file(slot, "fix.so")
            local expected = entry.bundledHash or LEGACY_HASH
            if run("test -f " .. quote(saved) .. " && test ! -L " .. quote(saved))
                and checksum(saved) == expected then
                pending[slot] = true
            end
        end
    end
    if not next(pending) then return true end
    return commit_files(false, function()
        for slot in pairs(pending) do
            local ok, err = store_file(config, slot, "fix.so", data, nil, hash)
            if not ok then return false, err end
        end
        return true, config
    end)
end

-- Copy again from where each file came, when it is still there.
function userfix.refresh()
    local config = userfix.get_config()
    for slot in pairs(SLOTS) do
        for _, f in ipairs(config[slot].files) do
            if f.sourcePath ~= "" and read_file(f.sourcePath) then
                userfix.change({ action = "path", slot = slot, path = f.sourcePath })
            end
        end
    end
end

-- Is a saved copy gone? The file it was copied from does not matter.
function userfix.file_missing(slot)
    for _, f in ipairs(userfix.get_config()[slot].files) do
        if not read_file(slot_file(slot, f.fileName)) then return true end
    end
    return false
end

local function settings_for(kind)
    local config = userfix.get_config()
    return config.split and config[kind] or config.all, config.split and kind or "all"
end

-- ── applied record ──────────────────────────────────────────────────────────
-- apps[appid] = { files = { name = { owners = {kind=true}, hadOriginal } },
--                 kinds = { kind = true }, added = { env, wrap, args, dll } }

local function load_app(appid)
    local db = load_json("userfix_applied.json")
    db.apps = type(db.apps) == "table" and db.apps or {}
    local app = db.apps[tostring(appid)] or {}
    app.files = app.files or {}
    app.kinds = app.kinds or {}
    return db, app
end

local function save_app(db, appid, app)
    local empty = not next(app.files) and not next(app.kinds) and not app.added
    db.apps[tostring(appid)] = not empty and app or nil
    return save_json("userfix_applied.json", db)
end

local function backup_path(appid, name, suffix)
    return data_path("userfix_backups/" .. tostring(appid) .. "/" .. name .. suffix)
end

-- Undo one copied file, but only while the file on disk is still the one we
-- wrote. A game update or a fix rollback that replaced it wins.
local function remove_copy(appid, game_dir, name, entry)
    local target = game_dir .. "/" .. name
    local ours = read_file(backup_path(appid, name, ".ours"))
    local current, errno = read_file(target)
    if not ours or run("test -L " .. quote(target)) then return false end
    if not current then return errno == 2 and not entry.hadOriginal end
    if current == ours or current == read_file(backup_path(appid, name, ".next")) then
        if entry.hadOriginal then
            local path = backup_path(appid, name, ".orig")
            local original = read_file(path)
            if not original or not write_file(target, original, path) then return false end
        elseif not os.remove(target) then return false end
    elseif entry.hadOriginal then
        -- Preserve externally changed files and the original for manual recovery.
        if current ~= read_file(backup_path(appid, name, ".orig")) then return false end
    end
    return true
end

-- Drop `kind`'s ownership of every file whose name is not in `keep`.
local function drop_files(appid, app, kind, game_dir, keep)
    local ok, removed = true, {}
    for name, entry in pairs(app.files) do
        if not (keep and keep[name]) and entry.owners[kind] then
            entry.owners[kind] = nil
            if not next(entry.owners) then
                if remove_copy(appid, game_dir, name, entry) then
                    app.files[name] = nil
                    removed[#removed + 1] = name
                else
                    entry.owners[kind], ok = true, false
                end
            end
        end
    end
    return ok, removed
end

local function cleanup(appid, removed)
    for _, name in ipairs(removed) do
        for _, suffix in ipairs({ ".ours", ".orig", ".next" }) do
            os.remove(backup_path(appid, name, suffix))
        end
    end
end

-- Put one configured file into the game folder, keeping what was there.
local function copy_in(db, app, appid, kind, slot, game_dir, name)
    local data = read_file(slot_file(slot, name))
    if not data then return false, "stored_file_missing" end
    if not mkdir(data_path("userfix_backups/" .. tostring(appid))) then
        return false, "backup_failed"
    end
    local target = game_dir .. "/" .. name
    local current, errno = read_file(target)
    local entry = app.files[name]
    local ours = backup_path(appid, name, ".ours")
    local pending = backup_path(appid, name, ".next")
    if run("test -L " .. quote(target)) or (not current and errno ~= 2) then
        return false, "backup_failed"
    end
    if entry then
        if current and current == read_file(pending) then
            if not os.rename(pending, ours) then return false, "backup_failed" end
        elseif not current or current ~= read_file(ours) then
            return false, "backup_failed"
        end
    else
        local original = backup_path(appid, name, ".orig")
        if run("test -e " .. quote(original)) then return false, "backup_failed" end
        if current and not write_file(original, current, target) then return false, "backup_failed" end
        entry = { owners = {}, hadOriginal = current ~= nil }
    end
    local fresh = not app.files[name]
    entry.owners[kind] = true
    app.files[name] = entry
    local marker = fresh and ours or pending
    if not write_file(marker, data) or not save_app(db, appid, app) then
        if fresh then app.files[name] = nil; cleanup(appid, {name}) end
        return false, "backup_failed"
    end
    if not write_file(target, data) then
        if fresh then
            app.files[name] = nil
            if save_app(db, appid, app) then cleanup(appid, {name}) end
        else os.remove(pending) end
        return false, "copy_failed"
    end
    if not fresh and not os.rename(pending, ours) then return false, "backup_failed" end
    if data:sub(1, 2) == "#!" then run("chmod +x -- " .. quote(target)) end
    return true
end

-- Copy the configured files for `kind` into the game folder.
function userfix.apply_file(appid, kind, game_dir)
    local settings, slot = settings_for(kind)
    local db, app = load_app(appid)
    local wanted = {}
    for _, f in ipairs(settings.files) do wanted[f.fileName] = true end
    local dropped, removed = drop_files(appid, app, kind, game_dir, wanted)
    app.kinds[kind] = true
    if not save_app(db, appid, app) then return false, "backup_failed" end
    cleanup(appid, removed)
    if not dropped then return false, "remove_failed" end
    local ok, problem = true, nil
    for _, f in ipairs(settings.files) do
        local done, err = copy_in(db, app, appid, kind, slot, game_dir, f.fileName)
        if not done then ok, problem = false, err end
    end
    return ok, problem
end

-- Remove one kind (its file; its line goes on the next merge).
function userfix.release(appid, kind, game_dir)
    local db, app = load_app(appid)
    local ok, removed = drop_files(appid, app, kind, game_dir, nil)
    if ok then app.kinds[kind] = nil end
    if not save_app(db, appid, app) then return false end
    cleanup(appid, removed)
    return ok
end

-- Remove every copied file. The launch-option record is cleared by strip().
function userfix.remove_files(appid, game_dir)
    local ok = true
    for _, kind in ipairs(KINDS) do ok = userfix.release(appid, kind, game_dir) and ok end
    return ok
end

-- ── launch options ──────────────────────────────────────────────────────────

local function tokenize(text)
    local tokens, current, quoted, i = {}, "", nil, 1
    text = tostring(text or "")
    while i <= #text do
        local c = text:sub(i, i)
        if c == "\\" and quoted ~= "'" then
            current = current .. text:sub(i, i + 1)
            i = i + 1
        elseif quoted then
            current = current .. c
            if c == quoted then quoted = nil end
        elseif c == '"' or c == "'" then
            quoted, current = c, current .. c
        elseif c:match("%s") then
            if current ~= "" then tokens[#tokens + 1] = current end
            current = ""
        else
            current = current .. c
        end
        i = i + 1
    end
    if current ~= "" then tokens[#tokens + 1] = current end
    return tokens
end

local function is_env(token) return token:match("^[%a_][%w_]*=") ~= nil end

local function dll_entries(token)
    local value = token:match("^WINEDLLOVERRIDES=(.*)$")
    if not value then return nil end
    value = value:gsub('^"(.*)"$', "%1"):gsub("^'(.*)'$", "%1")
    local out = {}
    for entry in value:gmatch("[^;]+") do out[#out + 1] = entry end
    return out
end

-- -> { env, wrap, args, dll, command }
local function parse(text)
    local tokens = tokenize(text)
    local p = { env = {}, wrap = {}, args = {}, dll = {}, command = false }
    local before, after = {}, {}
    for _, token in ipairs(tokens) do
        if token == "%command%" and not p.command then
            p.command = true
        else
            local list = p.command and after or before
            list[#list + 1] = token
        end
    end
    -- Without %command%, a line starting with - or + is game arguments only.
    if not p.command and before[1] and before[1]:match("^[-+]") then
        before, after = {}, before
    end
    for _, token in ipairs(before) do
        local entries = #p.wrap == 0 and dll_entries(token)
        if entries then
            for _, e in ipairs(entries) do p.dll[#p.dll + 1] = e end
        elseif #p.wrap == 0 and is_env(token) then
            p.env[#p.env + 1] = token
        else
            p.wrap[#p.wrap + 1] = token
        end
    end
    p.args = after
    return p
end

local function build(p)
    local out = {}
    local function add(list) for _, v in ipairs(list) do out[#out + 1] = v end end
    add(p.env)
    if #p.dll > 0 then out[#out + 1] = 'WINEDLLOVERRIDES="' .. table.concat(p.dll, ";") .. '"' end
    add(p.wrap)
    if #out > 0 then out[#out + 1] = "%command%" end
    add(p.args)
    -- "%command%" alone means nothing.
    if #out == 1 and out[1] == "%command%" then return "" end
    return table.concat(out, " ")
end

local function find_run(list, run_)
    if #run_ == 0 then return nil end
    for i = 1, #list - #run_ + 1 do
        local match = true
        for j = 1, #run_ do
            if list[i + j - 1] ~= run_[j] then match = false break end
        end
        if match then return i end
    end
end

local function remove_run(list, run_)
    local at = find_run(list, run_ or {})
    if at then
        for _ = 1, #run_ do table.remove(list, at) end
    end
end

-- Add `line` to `current`; returns the result and only what was really added.
function userfix.merge(current, line)
    local p, extra = parse(current), parse(line)
    local added = { env = {}, wrap = {}, args = {}, dll = {} }
    for _, key in ipairs({ "env", "dll" }) do
        for _, value in ipairs(extra[key]) do
            if not find_run(p[key], { value }) then
                p[key][#p[key] + 1] = value
                added[key][#added[key] + 1] = value
            end
        end
    end
    if #extra.wrap > 0 and not find_run(p.wrap, extra.wrap) then
        for i, value in ipairs(extra.wrap) do table.insert(p.wrap, i, value) end
        added.wrap = extra.wrap
    end
    if #extra.args > 0 and not find_run(p.args, extra.args) then
        for _, value in ipairs(extra.args) do p.args[#p.args + 1] = value end
        added.args = extra.args
    end
    added.original, added.merged = current, build(p)
    return added.merged, added
end

-- Take out exactly what an earlier merge added, keeping everything else.
function userfix.unmerge(current, added)
    if added.original and current == added.merged then return added.original end
    local p = parse(current)
    for _, key in ipairs({ "env", "dll" }) do
        for _, value in ipairs(added[key] or {}) do remove_run(p[key], { value }) end
    end
    remove_run(p.wrap, added.wrap)
    remove_run(p.args, added.args)
    return build(p)
end

-- ── reading Steam's launch options ──────────────────────────────────────────

-- Steam's text format as nested tables. Key case is ignored, as Steam does:
-- the same section is written "apps" by one client and "Apps" by another.
local function parse_vdf(raw)
    local stack, key, i = { {} }, nil, 1
    while true do
        local at = raw:find('["{}]', i)
        if not at then break end
        local char = raw:sub(at, at)
        if char == "{" then
            local top = stack[#stack]
            local child = type(top[key or ""]) == "table" and top[key or ""] or {}
            top[key or ""] = child
            stack[#stack + 1] = child
            key, i = nil, at + 1
        elseif char == "}" then
            if #stack == 1 then return nil end
            stack[#stack] = nil
            key, i = nil, at + 1
        else
            local j = at + 1
            while true do
                j = raw:find('["\\]', j)
                if not j then return nil end
                if raw:sub(j, j) == '"' then break end
                j = j + 2
            end
            local text = raw:sub(at + 1, j - 1)
                :gsub("\\(.)", { ['"'] = '"', ["\\"] = "\\", n = "\n", t = "\t" })
            if key then
                stack[#stack][key] = text
                key = nil
            else
                key = text:lower()
            end
            i = j + 1
        end
    end
    return #stack == 1 and stack[1] or nil
end

-- The game's Launch Options from the most recently logged-in account. "" means the
-- game has none; nil means Steam's settings could not be read at all.
function userfix.read_options(appid, home)
    home = home or os.getenv("HOME") or ""
    for _, root in ipairs({ "/.local/share/Steam", "/.steam/steam", "/.steam/debian-installation" }) do
        local pipe = io.popen("ls -1 -- " .. quote(home .. root .. "/userdata")
            .. "/*/config/localconfig.vdf 2>/dev/null")
        local newest = pipe and pipe:read("*l")
        local multiple = newest and pipe:read("*l")
        if pipe then pipe:close() end
        if multiple then
            local login = parse_vdf(read_file(home .. root .. "/config/loginusers.vdf") or "")
            local account
            for id, user in pairs(login and login.users or {}) do
                if type(user) == "table" and user.mostrecent == "1" and id:match("^%d+$") then
                    if account then return nil end
                    account = 0
                    for digit in id:gmatch(".") do account = (account * 10 + tonumber(digit)) % 4294967296 end
                end
            end
            if not account then return nil end
            newest = home .. root .. "/userdata/" .. tostring(account) .. "/config/localconfig.vdf"
        end
        if newest then
            local node = parse_vdf(read_file(newest) or "")
            for _, name in ipairs({ "userlocalconfigstore", "software", "valve", "steam", "apps" }) do
                node = type(node) == "table" and node[name]
            end
            if type(node) ~= "table" then return nil end
            local app = node[tostring(appid)]
            return type(app) == "table" and type(app.launchoptions) == "string"
                and app.launchoptions or ""
        end
    end
    return nil
end

-- current -> current without our additions. Returns the string unchanged when
-- nothing of ours was recorded.
function userfix.strip(appid, current)
    local _, app = load_app(appid)
    if not app.added then return current end
    return userfix.unmerge(current, app.added)
end

function userfix.begin_removal(appid, expected)
    local db, app = load_app(appid)
    if not app.added then return true end
    app.removing = expected
    return save_app(db, appid, app)
end

function userfix.removals()
    local out = {}
    for id, app in pairs(load_json("userfix_applied.json").apps or {}) do
        if app.removing then out[tonumber(id)] = app.removing end
    end
    return out
end

function userfix.forget_line(appid)
    local db, app = load_app(appid)
    app.added, app.removing = nil, nil
    return save_app(db, appid, app)
end

-- A game may start from a folder inside its own, where "./fix.so" points at
-- nothing. So the line written for a game names our copied files by full path;
-- the saved setting keeps the short form.
local function full_paths(line, game_dir, files)
    -- ":" separates the entries of LD_AUDIT, and "-..." is only game arguments.
    if not game_dir or game_dir:find(":", 1, true) or line:match("^%s*[-+]") then return line end
    local ours = {}
    for _, f in ipairs(files) do ours["./" .. f.fileName] = game_dir .. "/" .. f.fileName end
    local tokens = tokenize(line)
    for i, token in ipairs(tokens) do
        if token == "%command%" then break end
        local name = token:match("^[%a_][%w_]*=") or ""
        local value = token:sub(#name + 1)
        local quoted = value:match('^"(.*)"$') or value:match("^'(.*)'$")
        local parts, found, plain = {}, false, true
        for item in ((quoted or value) .. ":"):gmatch("([^:]*):") do
            local part = item
            local full = ours[part]
            if full then
                found = true
                plain = plain and not full:find("[^%w%-%._/+,@]")
                part = full:gsub('[\\"$`]', "\\%0") -- safe inside double quotes
            end
            parts[#parts + 1] = part
        end
        if found then
            local joined = table.concat(parts, ":")
            if quoted or not plain then joined = '"' .. joined .. '"' end
            tokens[i] = name .. joined
        end
    end
    return table.concat(tokens, " ")
end

-- Append the configured line of every active kind to `base` (which must already
-- be stripped) and remember what was added.
function userfix.add_lines(appid, base, game_dir)
    local db, app = load_app(appid)
    local result, total, any = base, { env = {}, wrap = {}, args = {}, dll = {} }, false
    for _, kind in ipairs(KINDS) do
        local settings = app.kinds[kind] and settings_for(kind)
        if settings and settings.line ~= "" then
            local merged, added = userfix.merge(result, full_paths(settings.line, game_dir, settings.files))
            result = merged
            for key in pairs(total) do
                local values = added[key]
                for _, v in ipairs(values) do
                    total[key][#total[key] + 1] = v
                    any = true
                end
            end
        end
    end
    if not any then result = base end
    total.original, total.merged = base, result
    app.added = any and total or nil
    app.removing = nil
    if not save_app(db, appid, app) then return nil end
    return result
end

-- Has anything of ours been put into this game (a file or part of the line)?
function userfix.is_applied(appid)
    local _, app = load_app(appid)
    return next(app.files) ~= nil or app.added ~= nil
end

function userfix.files_ready(appid, kind, dir)
    local settings = settings_for(kind)
    if #settings.files == 0 then return true end
    local _, app = load_app(appid)
    for _, f in ipairs(settings.files) do
        local entry = app.files[f.fileName]
        local data = dir and read_file(dir .. "/" .. f.fileName)
        if not entry or not entry.owners[kind] or not data
            or data ~= read_file(backup_path(appid, f.fileName, ".ours")) then return false end
    end
    return true
end

function userfix.mark(appid, kind)
    local db, app = load_app(appid)
    app.kinds[kind] = true
    return save_app(db, appid, app)
end

-- Apps that still carry something of `kind`.
function userfix.tracked(kind)
    local db, out = load_json("userfix_applied.json"), {}
    for appid, app in pairs(type(db.apps) == "table" and db.apps or {}) do
        if app.kinds and app.kinds[kind] then out[#out + 1] = tonumber(appid) end
    end
    return out
end

return userfix
