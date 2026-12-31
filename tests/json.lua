-- Minimal test codec for the JSON fixtures shared by Lua and the native binary.
local M = {}
local escapes = {['"']='\\"', ['\\']='\\\\', ['\n']='\\n', ['\t']='\\t', ['\r']='\\r'}
function M.encode(v)
    if type(v)=="string" then return '"'..v:gsub('["\\\n\t\r]',escapes)..'"' end
    if type(v)~="table" then return tostring(v) end
    local out={}
    if #v>0 then
        for i,x in ipairs(v) do out[i]=M.encode(x) end
        return "["..table.concat(out,",").."]"
    end
    for k,x in pairs(v) do out[#out+1]=M.encode(tostring(k))..":"..M.encode(x) end
    return "{"..table.concat(out,",").."}"
end
function M.decode(text)
    local i=1
    local function peek()
        i=text:find("%S",i) or #text+1
        return text:sub(i,i)
    end
    local function parse()
        local c=peek()
        i=i+1
        if c=='"' then
            local s=""
            while text:sub(i,i)~='"' do
                assert(i<=#text)
                c=text:sub(i,i)
                if c=="\\" then
                    i=i+1
                    local x=text:sub(i,i)
                    c=({n="\n",r="\r",t="\t"})[x] or x
                end
                s=s..c
                i=i+1
            end
            i=i+1
            return s
        elseif c=="{" or c=="[" then
            local out={}
            while peek()~="}" and peek()~="]" do
                local k=#out+1
                if c=="{" then k=parse(); assert(peek()==":");i=i+1 end
                out[k]=parse()
                if peek()~="," then break end
                i=i+1
            end
            assert(peek()=="}" or peek()=="]")
            i=i+1
            return out
        end
        local v=assert(text:sub(i-1):match("^[%w.-]+"))
        i=i+#v-1
        if v=="true" then return true elseif v=="false" then return false end
        return assert(tonumber(v))
    end
    return parse()
end
return M
