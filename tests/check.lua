-- A small in-memory codec isolates state snapshots from the runtime JSON module.
local snapshots = {}
local function clone(t)
    if type(t) ~= "table" then return t end
    local copy = {}
    for k,v in pairs(t) do copy[k] = clone(v) end
    return copy
end
package.loaded.json = {
    encode = function(t)
        snapshots[#snapshots+1] = clone(t)
        return tostring(#snapshots)
    end,
    decode = function(k) return clone(assert(snapshots[tonumber(k)])) end
}
local u = require("userfix")
local root = arg[1]
u.set_data_root(root)
local function write(p, data)
    local f = assert(io.open(root.."/"..p, "wb"))
    assert(f:write(data))
    assert(f:close())
end
local function read(p)
    local f = assert(io.open(root.."/"..p, "rb"))
    local d = f:read("*a")
    f:close()
    return d
end
local function shell(cmd)
    local ok = os.execute("cd '"..root.."' && "..cmd)
    assert(ok == true or ok == 0)
end
shell("mkdir game defaults")
write("game/test","original")
write("game/test.userfix-tmp","unrelated")
shell("chmod 751 game/test")
for _,line in ipairs({"%command% map1", "%command% -foo", "-foo", "A=1   %command% -foo"}) do
    local merged, added = u.merge(line, "TEST=1 %command%")
    assert(u.unmerge(merged, added) == line)
end
local function upload(data)
    assert(u.change{action="upload", slot="all", name="test", data=data})
end
local function apply() return u.apply_file(1,"luatools",root.."/game") end
upload("YQ==")
assert(apply())
assert(read("game/test")=="a")
upload("Yg==")
local rename = os.rename
os.rename = function(a,b)
    if b == root.."/game/test" then return nil end
    return rename(a,b)
end
assert(not apply())
os.rename = rename
assert(u.remove_files(1,root.."/game"))
assert(read("game/test")=="original" and read("game/test.userfix-tmp")=="unrelated")
shell('test "$(stat -c %a game/test)" = 751')
assert(apply())
local marker = root.."/userfix_backups/1/test.ours"
assert(rename(marker,marker..".hidden"))
assert(not u.remove_files(1,root.."/game"))
assert(read("userfix_backups/1/test.orig")=="original")
assert(rename(marker..".hidden",marker))
assert(u.remove_files(1,root.."/game"))
u.set_defaults_root(root.."/defaults")
write("defaults/defaults.json",package.loaded.json.encode{files={"test"},line="TEST=1 %command%"})
write("defaults/test","default")
os.rename = function(a,b)
    if b == root.."/userfix.json" then return nil end
    return rename(a,b)
end
assert(not u.change{action="defaults"})
os.rename = rename
assert(read("userfix_files/all/test")=="b")
assert(u.seed())
assert(read("userfix_files/all/test")=="b")
assert(u.change{action="defaults"})
assert(u.change{action="split",split=true})
assert(read("userfix_files/spacewar/test")=="default")
assert(apply())
local opts = u.add_lines(1,"%command% -foo",root.."/game")
assert(opts == "TEST=1 %command% -foo")
assert(u.strip(1,opts)=="%command% -foo")
assert(u.begin_removal(1,""))
assert(u.removals()[1]=="")
assert(u.forget_line(1))
assert(u.remove_files(1,root.."/game"))
local steam = ".local/share/Steam/"
shell("mkdir -p "..steam.."config "..steam.."userdata/1/config "..steam.."userdata/2/config")
for i=1,2 do
    write(steam.."userdata/"..i.."/config/localconfig.vdf", '"UserLocalConfigStore" { "Software" { "Valve" { "Steam" { "Apps" { "1" { "LaunchOptions" "-account'..i..'" } } } } } }')
end
assert(u.read_options(1,root)==nil)
write(steam.."config/loginusers.vdf",'"users" { "76561197960265730" { "MostRecent" "1" } }')
assert(u.read_options(1,root)=="-account2")
print(_VERSION, "passed")

-- Exercise the RPC wrappers against an isolated host.
local json = package.loaded.json
local getenv = os.getenv
os.getenv = function(k)
    if k=="FIXEXTRAS_DIR" or k=="FIXEXTRAS_OFFICIAL" then return root end
    if k=="HOME" then return root end
    return getenv(k)
end
write("main.lua","return {rpc_methods={},on_tick=function() end}")
package.loaded.utils = {}
package.loaded.launchopts = {}
package.loaded.steam_utils = {
    get_game_install_state=function(id) return {found=id==1,installPath=root.."/game"} end,
    game_library_path=function(p) return p end
}
package.loaded.lua_tools_fix_state = {
    get_pending=function() return {source="lua_tools"} end,
    applied_sources=function() return {luaTools=true} end
}
for _,name in ipairs({"CheckForFixes","GetApplyFixStatus","GetFixLaunchOptions","ApplySpaceFix","UnFixGame"}) do
    _G[name]=function() return json.encode{success=true,state={status="done"}} end
end
local host=dofile("backend/main.lua")
assert(read("data/userfix_files/all/test")=="default")
assert(u.get_config().all.line=="TEST=1 %command%")
local function health(id)
    CheckForFixes(id)
    return json.decode(GetUserFixHealth()).problem
end
ApplySpaceFix(2)
assert(health(2)=="file" and health(1)=="")
assert(json.decode(SaveUserFixConfig(json.encode{action="disable",disabled=false})).success)
assert(health(2)=="file")
local current="-foo"
u.read_options=function() return current end
ApplySpaceFix(1)
host.on_tick(0,{set_launch_options=function(id,line)
    assert(id==1)
    current=line
    return true
end})
assert(current=="TEST=1 %command% -foo" and read("game/test")=="default")
local reply=json.decode(UnFixGame(1))
assert(reply.clearLaunchOptions and reply.launchOptions=="-foo")
assert(u.removals()[1]=="-foo" and read("game/test")=="original")
current=reply.launchOptions
local time=os.time
os.time=function() return time()+10 end
host.on_tick(1,{})
assert(not u.removals()[1])
GetApplyFixStatus(1)
assert(json.decode(GetFixLaunchOptions(1)).launchOptions=="TEST=1 %command% -foo")
current="TEST=1 %command% -foo"
assert(json.decode(UnFixGame(1)).launchOptions=="-foo")
os.rename=function(a,b)
    if b==root.."/game/test" then return nil end
    return rename(a,b)
end
ApplySpaceFix(1)
os.rename=rename
local called=false
host.on_tick(2,{set_launch_options=function() called=true end})
assert(not called and health(1)=="file")
print("RPC checks passed")

-- A release change updates the bundled copy, never a user's own copy.
os.rename = rename
u.set_data_root(root.."/upgrade")
local function bundled(bytes)
    write("defaults/fix.so",bytes)
    write("defaults/defaults.json",json.encode{files={"fix.so"},line="DEFAULT=1 %command%"})
end
local function saved(slot)
    return read("upgrade/userfix_files/"..slot.."/fix.so")
end
bundled("a")
assert(u.seed())
assert(u.change{action="line",slot="all",line="CUSTOM=1 %command%"})
assert(u.change{action="split",split=true})
assert(u.change{action="disable",disabled=true})
-- An explicit upload that is byte-identical to the old default is still custom.
assert(u.change{action="upload",slot="spacewar",name="fix.so",data="YQ=="})
assert(u.change{action="upload",slot="all",name="extra",data="Yg=="})
assert(u.change{action="clear",slot="luatools",name="fix.so"})
bundled("b")
os.rename=function(a,b)
    if b==root.."/upgrade/userfix.json" then return nil end
    return rename(a,b)
end
assert(not u.seed())
os.rename=rename
assert(saved("all")=="a")
assert(u.seed() and u.seed())
assert(saved("all")=="b" and saved("spacewar")=="a")
assert(read("upgrade/userfix_files/all/extra")=="b")
local cfg=u.get_config()
assert(cfg.disabled and cfg.split and cfg.all.line=="CUSTOM=1 %command%")
assert(#cfg.luatools.files==0 and not io.open(root.."/upgrade/userfix_files/luatools/fix.so","rb"))
assert(u.change{action="defaults"})
assert(u.change{action="split",split=true})
write("upgrade/userfix_files/luatools/fix.so","manual")
write("fix.so","b")
assert(u.change{action="path",slot="spacewar",path=root.."/fix.so"})
assert(u.apply_file(3,"luatools",root.."/game"))
bundled("c")
assert(u.seed())
assert(saved("all")=="c" and saved("luatools")=="manual" and saved("spacewar")=="b")
assert(read("game/fix.so")=="manual")
assert(u.remove_files(3,root.."/game"))
assert(u.change{action="split",split=false})
assert(u.apply_file(3,"luatools",root.."/game"))
assert(read("game/fix.so")=="c")
-- An old configuration has no bundledHash. Unknown content must be preserved.
write("upgrade/userfix.json",json.encode{all={files={{fileName="fix.so",sourcePath=""}},line="keep"}})
bundled("d")
assert(u.seed() and saved("all")=="c")
if arg[2] then
    local file=assert(io.open(arg[2],"rb"))
    write("upgrade/userfix_files/all/fix.so",file:read("*a"))
    file:close()
    assert(u.seed() and saved("all")=="d")
    assert(u.get_config().all.line=="keep")
    print("v1.0.0 migration passed")
end
print("Bundled and custom file checks passed")
