-- Steam LinFix. Copyright (C) 2026 Elio. SPDX-License-Identifier: AGPL-3.0-only
-- Steam LinFix: a layer over the official LuaTools backend. It loads LuaTools
-- unchanged, then wraps a few of its public functions. No LuaTools file is
-- edited, so updates have nothing of ours to overwrite.

local HOME = os.getenv("HOME") or ""
local HERE = os.getenv("FIXEXTRAS_DIR") or (HOME .. "/.local/share/fixextras")
local OFFICIAL = os.getenv("FIXEXTRAS_OFFICIAL")
    or (HOME .. "/.local/share/Lumen/luatools/backend")

-- Ours first (userfix.lua), then the official modules.
package.path = HERE .. "/backend/?.lua;" .. OFFICIAL .. "/?.lua;" .. package.path

-- LuaTools must keep resolving its own scripts and data in its own folder.
local getenv = os.getenv
os.getenv = function(name)
    if name == "LUMEN_BACKEND_DIR" then return OFFICIAL end
    return getenv(name)
end
pcall(function()
    require("utils").get_backend_path = function() return OFFICIAL end
end)

local function warn(message)
    io.stderr:write("[fixextras] " .. tostring(message) .. "\n")
end

local lifecycle = dofile(OFFICIAL .. "/main.lua")

local function install()
    local json = require("json")
    local userfix = require("userfix")
    userfix.set_data_root(HERE .. "/data")
    userfix.set_defaults_root(HERE .. "/defaults")
    if not userfix.seed() then warn("could not load the default settings") end

    -- What the tile in the Fixes Menu turns red for. Failures are kept on disk
    -- so they are still shown after a restart.
    local broken = false -- LuaTools no longer offers something we attach to
    local failed = {} -- "appid" -> { file = true, options = true }
    local health_path = HERE .. "/data/health.json"
    do
        local f = io.open(health_path, "rb")
        if f then
            local ok, value = pcall(json.decode, f:read("*a"))
            f:close()
            if ok and type(value) == "table" then failed = value end
        end
    end
    local function save_health()
        os.execute("mkdir -p -- '" .. (HERE .. "/data"):gsub("'", "'\\''") .. "'")
        local f = io.open(health_path, "wb")
        if not f then return end
        f:write(next(failed) and json.encode(failed) or "{}")
        f:close()
    end
    local function record(appid, what, bad)
        local key = tostring(appid)
        local entry = failed[key] or {}
        if (entry[what] == true) == bad then return end
        entry[what] = bad or nil
        failed[key] = next(entry) and entry or nil
        save_health()
    end

    local function game_dir(appid)
        local steam_utils = require("steam_utils")
        local state = steam_utils.get_game_install_state(appid)
        if type(state) ~= "table" or not state.found or state.directoryExists == false then return nil end
        return steam_utils.game_library_path(state.installPath)
    end

    local function turned_off()
        return userfix.get_config().disabled
    end

    local queued = {}
    local function add_file(appid, kind)
        queued[appid] = nil
        if not turned_off() then userfix.refresh() end
        local dir = game_dir(appid)
        if not dir then
            record(appid, "file", true)
            return warn("game folder not found for " .. appid)
        end
        -- A lua.tools fix switches Spacewar off, so its extras go with it.
        if kind == "luatools" and not userfix.release(appid, "spacewar", dir) then
            record(appid, "file", true)
            return false
        end
        if turned_off() then return end
        local ok, err = userfix.apply_file(appid, kind, dir)
        record(appid, "file", not ok)
        if not ok then warn("could not add the file for " .. appid .. ": " .. tostring(err)) end
        return ok
    end

    local function luatools_receipt(appid)
        local state = require("lua_tools_fix_state")
        local receipt = state.get_pending(appid) or state.get_applied(appid)
        return receipt and state.applied_sources(receipt).luaTools and receipt or nil
    end

    -- LuaTools' reader only finds a section spelled "apps", so on a client that
    -- writes "Apps" it always answers "": fixes then replaced the player's own
    -- options and Unfix removed nothing. Give it, and us, a reader that works.
    require("launchopts").read = function(appid, home)
        return userfix.read_options(appid, home)
    end

    -- nil when Steam's settings cannot be read: then nothing may be written.
    local function current_options(appid)
        return require("launchopts").read(appid)
    end

    local function merge_options(appid, current)
        local merged = userfix.add_lines(appid, userfix.strip(appid, current), game_dir(appid))
        record(appid, "options", not merged)
        return merged
    end

    -- Wrap a global RPC. `after` may return a replacement reply; any error in
    -- our part leaves LuaTools' own reply untouched.
    local function wrap(name, after, before)
        local original = _G[name]
        if type(original) ~= "function" then
            broken = true
            return warn("LuaTools no longer has " .. name)
        end
        _G[name] = function(...)
            local first = ...
            local appid = tonumber(type(first) == "table" and first.appid or first)
            local context
            if before and appid then
                local ok, value = pcall(before, appid, ...)
                if ok then context = value else warn(name .. ": " .. tostring(value)) end
            end
            local reply = original(...)
            local ok, replaced = pcall(function(...)
                local data = json.decode(reply)
                if type(data) ~= "table" or data.success ~= true then return nil end
                return after(data, appid, context, ...)
            end, ...)
            if not ok then warn(name .. ": " .. tostring(replaced)) end
            return ok and replaced or reply
        end
    end

    -- The menu looks up a game's fixes as it opens: that is the game on screen,
    -- so the tile can say whether our extras are on it. Only the label depends
    -- on this, so a missing function is not a fault.
    local opened
    if type(_G.CheckForFixes) == "function" then
        wrap("CheckForFixes", function() end, function(appid) opened = appid end)
    end

    wrap("GetApplyFixStatus", function(data, appid)
        if not (data.state and data.state.status == "done") then return end
        local pending = require("lua_tools_fix_state").get_pending(appid)
        if pending and pending.source == "lua_tools" then add_file(appid, "luatools") end
    end)

    wrap("ApplySpaceFix", function(_, appid)
        if turned_off() then return end
        if not add_file(appid, "spacewar") then return end
        local current = current_options(appid)
        if not current then return record(appid, "options", true) end
        local merged = merge_options(appid, current)
        if not merged then return end
        -- The official menu ignores extra reply fields, so the tick writes it.
        if merged ~= current then queued[appid] = { options = merged, tries = 0 } end
    end)

    wrap("GetFixLaunchOptions", function(data, appid, current)
        if turned_off() or not (current and luatools_receipt(appid)) then return end
        if (failed[tostring(appid)] or {}).file then return end
        if not userfix.files_ready(appid, "luatools", game_dir(appid)) then
            if not add_file(appid, "luatools") then return end
        end
        if not userfix.mark(appid, "luatools") then return record(appid, "options", true) end
        local base = data.apply and data.launchOptions or current
        local merged = merge_options(appid, base)
        if not merged then return end
        if not data.apply and merged == current then return end
        data.apply, data.launchOptions, data.previousLaunchOptions = true, merged, current
        return json.encode(data)
    end, function(appid, ...)
        local first, _, _, given = ...
        if type(first) == "table" then given = first.currentLaunchOptions end
        given = tostring(given or "")
        return given ~= "" and given or current_options(appid)
    end)

    wrap("UnFixGame", function(data, appid, current)
        queued[appid] = nil
        local dir = game_dir(appid)
        local removed = dir and userfix.remove_files(appid, dir)
        record(appid, "file", not removed)
        if not removed then warn("could not remove the added file for " .. appid) end
        if not current then return record(appid, "options", true) end
        local base = data.clearLaunchOptions and data.launchOptions or current
        local cleaned = userfix.strip(appid, base)
        if cleaned == current then
            record(appid, "options", not userfix.forget_line(appid))
            return
        end
        if not userfix.begin_removal(appid, cleaned) then return record(appid, "options", true) end
        data.clearLaunchOptions, data.launchOptions = true, cleaned
        return json.encode(data)
    end, function(appid) return current_options(appid) end)

    -- Settings: two calls of our own, used by the tile in the Fixes Menu.
    local function menu_config()
        local config = userfix.get_config()
        config.hasDefaults = userfix.has_defaults()
        return config
    end

    function GetUserFixConfig()
        return json.encode({ success = true, config = menu_config() })
    end

    function SaveUserFixConfig(payload)
        if type(payload) == "table" then payload = payload.payloadJson end
        local ok, change = pcall(json.decode, payload or "")
        if not ok then return json.encode({ success = false, errorCode = "invalid_request" }) end
        local saved, err = userfix.change(change)
        if not saved then return json.encode({ success = false, errorCode = err }) end
        return json.encode({ success = true, config = menu_config() })
    end

    function GetUserFixHealth()
        local problem = broken and "hooks" or ""
        if problem == "" then
            local split = userfix.get_config().split
            for _, slot in ipairs(split and { "luatools", "spacewar" } or { "all" }) do
                if userfix.file_missing(slot) then problem = "missing" end
            end
        end
        if problem == "" then
            local entry = failed[tostring(opened)]
            if entry then
                problem = entry.file and "file" or "options"
            end
        end
        local applied = problem == "" and opened ~= nil and userfix.is_applied(opened)
        -- Is there anything that a fix would bring with it?
        local config, ready = userfix.get_config(), false
        for _, slot in ipairs(config.split and { "luatools", "spacewar" } or { "all" }) do
            if #config[slot].files > 0 or config[slot].line ~= "" then ready = true end
        end
        if config.disabled then problem, applied, ready = "", false, false end
        return json.encode({ success = true, problem = problem, applied = applied,
            ready = ready, disabled = config.disabled })
    end

    if type(lifecycle) == "table" and type(lifecycle.rpc_methods) == "table" then
        local methods = { "GetUserFixConfig", "SaveUserFixConfig", "GetUserFixHealth" }
        for _, name in ipairs(lifecycle.rpc_methods) do methods[#methods + 1] = name end
        lifecycle.rpc_methods = methods
    end

    -- The Fixes Menu belongs to Lumen. Instead of editing it, add our part to it
    -- while Lumen reads it (this file is loaded before Lumen builds its menu).
    local file = io.open(HERE .. "/backend/menu-addition.js", "rb")
    local addition = file and file:read("*a")
    if file then file:close() end
    local utils = require("utils")
    local read_file = utils.read_file
    local suffix = "/menu/10-fixes-menu.js"
    utils.read_file = function(path, ...)
        local content, extra = read_file(path, ...)
        if addition and content and type(path) == "string" and path:sub(-#suffix) == suffix then
            return content .. "\n" .. addition
        end
        return content, extra
    end

    local tick = type(lifecycle) == "table" and lifecycle.on_tick
    if type(tick) ~= "function" then
        broken = true
        return warn("LuaTools has no background tick")
    end
    local next_check, attempts = 0, {}
    lifecycle.on_tick = function(now, controls)
        local ok, err = pcall(function()
            if os.time() >= next_check then
                next_check = os.time() + 5
                for id, expected in pairs(userfix.removals()) do
                    if current_options(id) == expected then
                        record(id, "options", not userfix.forget_line(id))
                        attempts[id] = nil
                    else
                        attempts[id] = (attempts[id] or 0) + 1
                        if attempts[id] >= 12 then record(id, "options", true) end
                    end
                end
            end
            for appid, job in pairs(queued) do
                job.tries = job.tries + 1
                local done = controls and type(controls.set_launch_options) == "function"
                    and controls.set_launch_options(appid, job.options) == true
                if done or job.tries >= 60 then
                    queued[appid] = nil
                    record(appid, "options", not done)
                end
            end
            -- A rolled back automatic fix leaves no record: take our file back.
            for _, appid in ipairs(userfix.tracked("luatools")) do
                if not luatools_receipt(appid) then
                    local dir = game_dir(appid)
                    if dir then userfix.release(appid, "luatools", dir) end
                end
            end
        end)
        if not ok then warn("tick: " .. tostring(err)) end
        return tick(now, controls)
    end
end

local ok, err = pcall(install)
if not ok then warn("not active: " .. tostring(err)) end

return lifecycle
