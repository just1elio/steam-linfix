-- Steam LinFix. Copyright (C) 2026 Elio. SPDX-License-Identifier: AGPL-3.0-only
-- Bridge for the LuaTools host. Keep frequent read-only tick queries in-process.
local json = require("json")
local M = {}
local root, defaults
function M.set_data_root(path) root = path end
function M.set_defaults_root(path) defaults = path end

local function quote(s) return "'" .. s:gsub("'", "'\\''") .. "'" end
local function read(path)
    local file = io.open(path, "rb")
    if not file then return nil end
    local text = file:read("*a")
    file:close()
    return json.decode(text)
end

-- A private input file avoids passing launch options or large uploads as shell arguments.
local function rpc(op, ...)
    local request = json.encode({root=root, defaults=defaults, op=op, args={...}})
    local tmp = io.popen("mkdir -p -- " .. quote(root) .. " && mktemp -- " .. quote(root .. "/.request.XXXXXXXX"))
    if not tmp then return nil, "write_failed" end
    local path = tmp:read("*l")
    tmp:close()
    if not path then return nil, "write_failed" end
    local file = io.open(path, "wb")
    if not file then os.remove(path); return nil, "write_failed" end
    local ok = file:write(request)
    if not file:close() or not ok then os.remove(path); return nil, "write_failed" end
    local cmd = quote(defaults .. "/linfix") .. " rpc < " .. quote(path)
    local pipe = io.popen(cmd)
    local result = pipe and pipe:read("*a")
    if pipe then pipe:close() end
    os.remove(path)
    local valid, reply = pcall(json.decode, result or "")
    if not valid or type(reply) ~= "table" then return nil, "Rust backend unavailable" end
    if not reply.ok then return nil, reply.error end
    return reply.value
end

for _, name in ipairs({"seed","refresh","change","apply_file","files_ready","release",
    "remove_files","mark","begin_removal","forget_line","add_lines","unmerge"}) do
    M[name] = function(...) return rpc(name, ...) end
end
function M.read_options(id, home)
    return rpc("read_options", tonumber(id), home or os.getenv("HOME"))
end
function M.strip(id, current)
    local value, err = rpc("strip", id, current)
    if not value then error(err) end
    return value
end
function M.merge(current, line)
    local value, err = rpc("merge", current, line)
    if not value then error(err) end
    return value[1], value[2]
end
function M.has_defaults()
    local d = read(defaults .. "/defaults.json")
    return type(d) == "table"
end
function M.get_config()
    local c = read(root .. "/userfix.json") or {}
    c.disabled, c.split = c.disabled == true, c.split == true
    for _, name in ipairs({"all","luatools","spacewar"}) do
        local s = c[name] or {}
        s.files = s.files or (s.fileName and {{fileName=s.fileName,sourcePath=s.sourcePath or ""}} or {})
        s.line = s.line or ""
        c[name] = s
    end
    return c
end
function M.file_missing(slot)
    for _, f in ipairs(M.get_config()[slot].files) do
        local file = io.open(root .. "/userfix_files/" .. slot .. "/" .. f.fileName, "rb")
        if not file then return true end
        file:close()
    end
    return false
end
local function apps()
    return (read(root .. "/userfix_applied.json") or {}).apps or {}
end
function M.tracked(kind)
    local ids = {}
    for id, app in pairs(apps()) do
        if app.kinds and app.kinds[kind] then ids[#ids+1] = tonumber(id) end
    end
    return ids
end
function M.is_applied(id)
    local app = apps()[tostring(id)] or {}
    return next(app.files or {}) ~= nil or app.added ~= nil
end
function M.removals()
    local out = {}
    for id, app in pairs(apps()) do
        if app.removing then out[tonumber(id)] = app.removing end
    end
    return out
end
return M
