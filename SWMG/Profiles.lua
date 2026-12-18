local _, A = ...
local M = A.Market
local MAX = 262144
local function copy(v) if type(v) ~= "table" then return v end; local r = {}; for k, x in pairs(v) do r[k] = copy(x) end; return r end
local function whole(n, low, high) return type(n) == "number" and n == n and n >= low and n <= high and n == math.floor(n) end
local function text(s, max, empty) return type(s) == "string" and #s <= max and (empty or #s > 0) and not s:find("[%c|]") end
local function fields(t, allowed)
    if type(t) ~= "table" then return false end
    for k in pairs(t) do if allowed[k] == nil then return false end end
    return true
end
local function key(k)
    return fields(k, {itemID=true,itemLevel=true,itemSuffix=true,battlePetSpeciesID=true}) and whole(k.itemID,1,1e8)
        and whole(k.itemLevel or 0,0,1e5) and whole(k.itemSuffix or 0,-1e8,1e8) and whole(k.battlePetSpeciesID or 0,0,1e8)
end
local function keyString(k)
    if type(k) ~= "string" then return false end
    local a,b,c,d = k:match("^(%d+):(%d+):(-?%d+):(%d+)$")
    return a and key({itemID=tonumber(a),itemLevel=tonumber(b),itemSuffix=tonumber(c),battlePetSpeciesID=tonumber(d)})
end
local function count(t) local n=0; for _ in pairs(t or {}) do n=n+1 end; return n end
local allowed = {schema=true,settings=true,options=true,priceCaps=true,lists=true,profiles=true,rules=true,sellGroups=true,craftRestock=true,quality=true}
function A.CaptureProfile()
    local state = A.Profession:State()
    local p = {schema = 1, settings = {}, options = {}, priceCaps = copy(A.db.priceCaps), lists = {}, profiles = copy(state.profiles),
        rules = copy(state.rules), sellGroups = copy(state.sellGroups), craftRestock = copy(state.craftRestock), quality = copy(A.QualitySettings())}
    for k in pairs(A.Defaults) do p.settings[k] = A.db.settings[k] end
    for k in pairs(A.OptionDefaults) do p.options[k] = A.Option(k) end
    for name, entries in pairs(A.db.lists) do
        p.lists[name] = {}
        for _, e in ipairs(entries) do p.lists[name][#p.lists[name]+1] = {key=M.CopyKey(e.key),name=e.name,quantity=e.quantity,maximum=e.maximum,restock=e.restock == true} end
    end
    return p
end
-- Preferences added after the first profile format. Preserve the player's
-- current choice when importing a profile that predates one of these fields.
local optionalPreferences={"farmTransparency","fontSize","craftSafePrices","lootRolls"}
function A.ValidateProfile(p)
    if not fields(p, allowed) or p.schema ~= 1 then return false, "Unsupported profile format." end
    for k in pairs(allowed) do if k ~= "schema" and type(p[k]) ~= "table" then return false, "Missing section: " .. k end end
    if not fields(p.settings, A.Defaults) or count(p.settings) ~= count(A.Defaults) then return false, "Invalid DE settings." end
    for k,v in pairs(p.settings) do
        local hi = (k == "cut" or k == "haircut") and 99 or 1e12
        if type(v) ~= "number" or v ~= v or v < 0 or v > hi then return false, "Invalid DE value: " .. k end
    end
    local expectedOptions = count(A.OptionDefaults)
    for _,name in ipairs(optionalPreferences) do
        if p.options[name] == nil then expectedOptions = expectedOptions - 1 end
    end
    if not fields(p.options, A.OptionDefaults) or count(p.options) ~= expectedOptions then return false, "Invalid preferences." end
    local bounds=A.OptionBounds
    for k,v in pairs(p.options) do
        if type(v) ~= type(A.OptionDefaults[k]) then return false, "Invalid preference: " .. k end
        local b=bounds[k]; if b and (v ~= v or v < b[1] or v > b[2]) then return false, "Preference out of range: " .. k end
        if (k=="minDESamples" or k=="budget" or k=="farmTransparency" or k=="fontSize") and v~=math.floor(v) then return false,"Use a whole value for "..k end
    end
    if count(p.priceCaps)>500 or count(p.lists)>100 or count(p.profiles)>1000 or count(p.rules)>100 or count(p.sellGroups)>100 or count(p.craftRestock)>1000 then return false,"Too many profile entries." end
    for id,v in pairs(p.priceCaps) do if not whole(id,1,1e8) or not whole(v,1,1e12) then return false,"Invalid material cap." end end
    local total = 0
    for name,list in pairs(p.lists) do
        if not text(name,40) or type(list)~="table" or #list~=count(list) or #list>1000 then return false,"Invalid shopping list." end
        total=total+#list; if total>2000 then return false,"Too many shopping entries." end
        local seen={}
        for _,r in ipairs(list) do
            if not fields(r,{key=true,name=true,quantity=true,maximum=true,restock=true}) or not key(r.key)
                or (r.name ~= nil and not text(r.name,200,true)) or not whole(r.quantity,1,100000) or not whole(r.maximum,0,1e12)
                or (r.restock~=nil and type(r.restock)~="boolean") then return false,"Invalid shopping item." end
            local k=A.Key(r.key); if seen[k] then return false,"Duplicate shopping variant." end; seen[k]=true
        end
    end
    for k,r in pairs(p.profiles) do
        if not keyString(k) or not fields(r,{quantity=true,price=true,floor=true,duration=true,fixedDuration=true})
            or (r.fixedDuration~=nil and type(r.fixedDuration)~="boolean")
            or (r.quantity~=nil and not whole(r.quantity,1,100000)) or (r.price~=nil and not whole(r.price,1,1e12))
            or not whole(r.floor,0,1e12) or not whole(r.duration,1,3) then return false,"Invalid item selling settings." end
    end
    for name,r in pairs(p.rules) do
        if not text(name,50) or not fields(r,{name=true,query=true,percent=true,maximum=true,target=true}) or r.name~=name or not text(r.query,200,true)
            or type(r.percent)~="number" or r.percent~=r.percent or r.percent<=0 or r.percent>100 or not whole(r.maximum,0,1e12) or not whole(r.target,0,100000) then return false,"Invalid saved search." end
    end
    local assigned={}
    for name,g in pairs(p.sellGroups) do
        if not text(name,40) or not fields(g,{minimum=true,normal=true,maximum=true,cap=true,keep=true,expirations=true,duration=true,items=true})
            or not whole(g.minimum,0,1e12) or not whole(g.normal,math.max(1,g.minimum),1e12) or not whole(g.maximum,g.normal,1e12)
            or not whole(g.cap,1,100000) or not whole(g.keep,0,100000) or not whole(g.expirations,0,10000)
            or not whole(g.duration,1,3) or type(g.items)~="table" or count(g.items)>1000 then return false,"Invalid selling group." end
        for k,v in pairs(g.items) do
            if not key(v) or k~=A.Key(v) or assigned[k] then return false,"Invalid / duplicate group item." end
            assigned[k]=true
        end
    end
    for id,r in pairs(p.craftRestock) do
        if not fields(r,{recipeID=true,target=true,minimum=true,cap=true}) or not (whole(r.recipeID,1,1e8) or type(r.recipeID)=="string" and #r.recipeID>0 and #r.recipeID<=512 and not r.recipeID:find("[%c]")) or tostring(r.recipeID)~=id
            or not whole(r.target,0,100000) or not whole(r.minimum,0,1e12) or not whole(r.cap,1,10000) then return false,"Invalid restock rule." end
    end
    local q=p.quality
    if not fields(q,{maxAgeHours=true,fullScan=true,minDays=true,minSamples=true}) or not whole(q.maxAgeHours,0,2160)
        or type(q.fullScan)~="boolean" or not whole(q.minDays,0,30) or not whole(q.minSamples,0,1000) then return false,"Invalid quality filters." end
    return true, string.format("%d shopping lists / %d items, %d saved searches, %d item settings, %d selling groups, %d restock rules.",count(p.lists),total,count(p.rules),count(p.profiles),count(p.sellGroups),count(p.craftRestock))
end
-- A bounded, length-prefixed data format. Imported text is never evaluated as Lua.
local function encode(v, depth)
    if depth>10 then error("Profile is too deeply nested.") end
    local t=type(v)
    if t=="string" then return "s"..#v..":"..v end
    if t=="number" then local s=string.format("%.17g",v); return "n"..#s..":"..s end
    if t=="boolean" then return v and "y" or "z" end
    if t~="table" then error("Invalid profile value.") end
    local keys={}; for k in pairs(v) do keys[#keys+1]=k end
    table.sort(keys,function(a,b) return type(a)==type(b) and a<b or type(a)<type(b) end)
    local parts={"t"..#keys..":"}; for _,k in ipairs(keys) do parts[#parts+1]=encode(k,depth+1);parts[#parts+1]=encode(v[k],depth+1) end
    return table.concat(parts)
end
function A.ExportProfile(p)
    p=p or A.CaptureProfile(); local ok,why=A.ValidateProfile(p); if not ok then return nil,why end
    local raw=encode(p,0)
    if #raw*2+4>MAX then return nil,"Profile is too large to share." end
    return "FA1:"..raw:gsub(".",function(c) return string.format("%02x",string.byte(c)) end)
end
function A.DecodeProfile(input)
    if type(input)~="string" or #input>MAX+4096 then return nil,"Profile text is too large." end
    input=input:gsub("%s","")
    local body=input:match("^FA1:([0-9a-fA-F]+)$")
    if not body or #body%2~=0 or #input>MAX then return nil,"Paste a complete profile code." end
    local raw=body:gsub("..",function(h) return string.char(tonumber(h,16)) end)
    local pos,nodes=1,0
    local function read(depth)
        nodes=nodes+1; if depth>10 or nodes>20000 then error("Profile nesting / entry limit exceeded.") end
        local tag=raw:sub(pos,pos); pos=pos+1
        if tag=="y" then return true elseif tag=="z" then return false end
        if tag~="t" and tag~="n" and tag~="s" then error("Invalid profile token.") end
        local finish=raw:find(":",pos,true)
        if not finish or finish-pos>7 then error("Invalid profile length.") end
        local digits=raw:sub(pos,finish-1); if not digits:match("^%d+$") then error("Invalid profile length.") end
        local len=tonumber(digits); pos=finish+1
        if tag=="t" then
            if len>5000 then error("Too many profile entries.") end
            local result={}
            for _=1,len do
                local k=read(depth+1)
                if type(k)~="string" and type(k)~="number" then error("Invalid profile key.") end
                if result[k]~=nil then error("Duplicate profile key.") end
                result[k]=read(depth+1)
            end
            return result
        end
        if len>4096 or pos+len-1>#raw then error("Truncated / oversized profile value.") end
        local value=raw:sub(pos,pos+len-1);pos=pos+len
        if tag=="s" then return value end
        local n=tonumber(value);if not n or n~=n or n==math.huge or n==-math.huge then error("Invalid profile number.") end
        return n
    end
    local ok,result=pcall(read,0)
    if not ok then return nil,"Invalid or damaged profile code." end
    if pos~=#raw+1 then return nil,"Unexpected data after profile." end
    local valid,why=A.ValidateProfile(result);if not valid then return nil,why end
    return result,why
end
function A.SaveNamedProfile(name)
    if not text(name,40) then return false,"Use a name of 1-40 characters." end
    local p=A.CaptureProfile();local ok,why=A.ValidateProfile(p);if not ok then return false,why end
    A.db.profileLibrary=A.db.profileLibrary or {}
    if not A.db.profileLibrary[name] and count(A.db.profileLibrary)>=25 then return false,"Keep at most 25 named profiles." end
    A.db.profileLibrary[name]={data=p,at=time()}
    return true,"Saved "..name..". It is available on your other characters."
end
local function install(p)
    p=copy(p);local s=A.Profession:State()
    for _,name in ipairs(optionalPreferences) do
        if p.options[name] == nil then p.options[name] = A.Option(name) end
    end
    A.db.settings,A.db.options,A.options,A.db.priceCaps,A.db.lists=p.settings,p.options,p.options,p.priceCaps,p.lists
    A.db.lists.Default=A.db.lists.Default or {};M.listName="Default"
    s.profiles,s.rules,s.sellGroups,s.craftRestock=p.profiles,p.rules,p.sellGroups,p.craftRestock
    A.SaveQuality(p.quality);A.Profession:Changed()
    A.priceStatsCache,A.lastAuctionCache,A.deCache,A.profilePreview={},{},nil,nil
    A.workflowRevision=(A.workflowRevision or 0)+1
    M.rows, M.view, M.sellResult = {}, "saved", nil
    if A.suite then
        A.suite.selected=nil
        if A.suite.listName then A.suite.listName:SetText("Default") end
        for _,field in ipairs(A.suite.optionFields or {}) do field:SetText(tostring(A.Option(field.key)*field.factor)) end
    end
    A.GoldSession:ApplyTransparency()
    A.LootRolls:Configure()
    A.ApplyFontSize()
    if A.SyncSettingsFields then A.SyncSettingsFields() end
    if A.SyncQualityUI then A.SyncQualityUI() end
    A.RelayoutWindows()
end
function A.StageProfile(p, name)
    local ok,why=A.ValidateProfile(p);if not ok then A.profilePreview=nil;return false,why end
    A.profilePreview={data=copy(p),name=name or "Imported profile",scope=M.scope}
    return true,why.."\nApplying replaces preferences, DE settings, caps and shared shopping lists; selling/search/restock rules and quality filters change on this character. Histories, ledger and recipes are kept."
end
function A.ApplyProfile()
    local preview=A.profilePreview
    if not preview or preview.scope~=M.scope then return false,"Preview a profile on this character first." end
    if M.pending or M:Busy() or A.Scanner:Busy() or A.Mailbox.job or A.Profession.craftRun then return false,"Finish the current task before applying a profile." end
    local ok,why=A.ValidateProfile(preview.data);if not ok then return false,why end
    A.db.profileUndo={data=A.CaptureProfile(),scope=M.scope}
    install(preview.data);A.FeatureState().activeProfile=preview.name
    return true,"Applied "..preview.name..". Undo is available here."
end
function A.UndoProfile()
    local undo=A.db.profileUndo
    if not undo or undo.scope~=M.scope then return false,"No profile change to undo on this character." end
    if M.pending or M:Busy() or A.Scanner:Busy() or A.Mailbox.job or A.Profession.craftRun then return false,"Finish the current task first." end
    local ok,why=A.ValidateProfile(undo.data);if not ok then return false,why end
    install(undo.data);A.db.profileUndo=nil;A.FeatureState().activeProfile=nil
    return true,"Previous settings restored."
end
