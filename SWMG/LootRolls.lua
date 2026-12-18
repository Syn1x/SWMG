local _, A = ...
-- Observation only. The game and any roll replacement keep their own buttons.
local R = {rolls={},offset=0}
A.LootRolls = R
local KEEP = 30
local function read(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end
local function call(fn,...)
    if not fn then return end
    local ok,v=pcall(fn,...)
    if ok then return read(v) end
end
local function itemID(link)
    return type(link)=="string" and tonumber(link:match("item:(%d+)")) or nil
end
local function dungeon()
    if not IsInInstance then return false end
    local inside,kind=IsInInstance()
    return read(inside) and read(kind)=="party"
end
local function loadItem(r)
    local link=call(GetLootRollItemLink,r.id)
    if itemID(link) then r.link,r.itemID=link,itemID(link) end
    if GetLootRollItemInfo then
        local ok,icon,name,count,quality=pcall(GetLootRollItemInfo,r.id)
        if ok then
            r.icon,r.name=read(icon) or r.icon,read(name) or r.name
            r.count,r.quality=read(count) or r.count,read(quality) or r.quality
        end
    end
    if r.link then r.name=r.name or r.link:match("%[(.-)%]") end
end

local state=Enum and Enum.EncounterLootDropRollState or {}
local choices={
    [state.NeedMainSpec or 0]="Need", [state.NeedOffSpec or 1]="Need",
    [state.Transmog or 2]="Transmog", [state.Greed or 3]="Greed",
    [state.NoRoll or 4]="Waiting", [state.Pass or 5]="Pass",
}
local rank={Need=1,Transmog=2,Greed=3,Disenchant=4,Pass=5,Waiting=6}
local function order(a,b)
    if a.won~=b.won then return a.won end
    if a.choice~=b.choice then return rank[a.choice]<rank[b.choice] end
    if a.roll~=b.roll then return (a.roll or 0)>(b.roll or 0) end
    return a.name<b.name
end
local function player(r,name,choice,roll,class)
    if type(name)~="string" or name=="" then return end
    local p=r.byName[name]
    if not p then
        p={name=name,choice="Waiting"}
        r.players[#r.players+1]=p
        r.byName[name]=p
    end
    p.class=class or p.class
    if choice and choice~="Waiting" then p.choice=choice end
    if type(roll)=="number" and roll>0 and roll<=100 then p.roll=roll end
    if p.choice=="Pass" then p.roll=nil end
    return p
end
local function finish(r,winner,passed)
    if r.winner then r.winner.won=nil end
    r.winner,r.passed=winner,passed
    if winner then winner.won=true end
    if not r.finished then r.finished=GetTime() end
    r.expires=r.finished+KEEP
end
local function historyPlayer(r,info)
    if type(info)~="table" then return end
    return player(r,read(info.playerName),choices[read(info.state)],read(info.roll),read(info.playerClass))
end
local function applyDrop(r,drop)
    local winner
    for _,info in ipairs(read(drop.rollInfos) or {}) do
        if read(info) then
            local p=historyPlayer(r,info)
            if p and read(info.isWinner) then winner=p end
        end
    end
    winner=historyPlayer(r,read(drop.winner)) or winner
    -- A leader can still lose a tie or be superseded by Need.
    if winner then finish(r,winner,false)
    elseif read(drop.allPassed) then finish(r,nil,true) end
    table.sort(r.players,order)
end

-- Roll IDs and history keys are different. Match only rolls opened by a
-- START_LOOT_ROLL event. Forever can reuse one loot list key across corpses.
local function bind(self,token,link,drop,updated)
    local id=itemID(link)
    local target
    for i=#self.rolls,1,-1 do
        local r=self.rolls[i]
        if r.token==token then target=r;break end
        if not r.token and (not r.finished or updated) and r.itemID==id and (not target or r.link==link and target.link~=link) then
            target=r
        end
    end
    if not target then
        -- The last history event can arrive before the item link is cached.
        if updated then
            for _,r in ipairs(self.rolls) do
                if not r.itemID and r.retryUntil>=GetTime() then
                    r.pending=r.pending or {}
                    r.pending[id]={token=token,link=link,drop=drop}
                end
            end
        end
        return
    end
    if not target.token then
        if not updated then
            if read(drop.winner) or read(drop.allPassed) then return end
            for _,info in ipairs(read(drop.rollInfos) or {}) do
                if read(info) and read(info.isWinner) then return end
            end
        end
        target.token=token
        -- Avoid duplicating a chat-only name when history adds a realm.
        if #target.players>0 and read(drop.rollInfos) and #drop.rollInfos>0 then
            target.players,target.byName={},{}
        end
    end
    applyDrop(target,drop)
    return true
end

function R:Encounter(encounter,key)
    local api=C_LootHistory
    if not api or type(encounter)~="number" then return end
    local drops=call(api.GetSortedDropsForEncounter,encounter)
    if key and (not drops or #drops==0) then drops={call(api.GetSortedInfoForDrop,encounter,key)} end
    if not drops then return end
    local candidates,counts,wanted={},{},{}
    local cold=false
    for _,r in ipairs(self.rolls) do
        if r.itemID then wanted[r.itemID]=true else cold=true end
    end
    for _,entry in ipairs(drops) do
        local d=read(entry)
        local k=d and (read(d.lootListKey) or read(d.lootListID))
        local link=d and read(d.itemHyperlink)
        local id=itemID(link)
        if id and (wanted[id] or cold and k==key) and type(k)=="number" then
            local base=table.concat({encounter,k,id,read(d.startTime) or 0},":")
            counts[base]=(counts[base] or 0)+1
            candidates[#candidates+1]={drop=d,key=k,link=link,token=base..":"..counts[base]}
        end
    end
    -- History is sorted for presentation. Pair identical items in drop order.
    table.sort(candidates,function(a,b)
        if a.key~=b.key then return a.key<b.key end
        return a.token<b.token
    end)
    local changed
    for _,c in ipairs(candidates) do
        if bind(self,c.token,c.link,c.drop,c.key==key) then changed=true end
    end
    return changed
end
function R:FindActive()
    local api=C_LootHistory
    local encounters=api and call(api.GetAllEncounterInfos)
    if not encounters then return end
    -- Read only on a new roll or after its item link becomes available.
    for _,enc in ipairs(encounters) do
        if read(enc) then self:Encounter(read(enc.encounterID)) end
        local wanted=false
        for _,r in ipairs(self.rolls) do
            if r.itemID and not r.token and not r.finished then wanted=true;break end
        end
        if not wanted then break end
    end
end

-- On clients that omit a history entry, recognize only the client's own
-- localized loot messages. Match by item, never by player chat or /roll.
local function pattern(format)
    local parts,pos,kinds={},1,{}
    local function literal(s) return (s:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])","%%%1")) end
    while true do
        local i,j,kind=format:find("%%%d*%$?([sd])",pos)
        if not i then parts[#parts+1]=literal(format:sub(pos));break end
        parts[#parts+1]=literal(format:sub(pos,i-1))
        parts[#parts+1]=kind=="d" and "(%d+)" or "(.-)"
        kinds[#kinds+1]=kind
        pos=j+1
    end
    return "^"..table.concat(parts).."$",kinds
end
local function chatRules()
    local rules={}
    local function add(key,choice,me,won,passed)
        local fmt=_G["LOOT_ROLL_"..key]
        if type(fmt)~="string" then return end
        local match,kinds=pattern(fmt)
        rules[#rules+1]={match=match,kinds=kinds,choice=choice,me=me,won=won,passed=passed}
    end
    for key,choice in pairs({NEED="Need",GREED="Greed",DISENCHANT="Disenchant",TRANSMOG="Transmog",PASSED="Pass"}) do
        for _,prefix in ipairs({"","ROLLED_"}) do
            add(prefix..key.."_SELF",choice,true)
            add(prefix..key,choice)
        end
    end
    add("ALL_PASSED",nil,false,false,true)
    add("YOU_WON",nil,true,true)
    add("WON",nil,false,true)
    return rules
end
function R:Chat(message)
    local id=itemID(message)
    if not id then return end
    local r
    for _,v in ipairs(self.rolls) do
        if v.itemID==id then
            if r then return end -- indistinguishable copies need history IDs
            r=v
        end
    end
    if not r or r.passed or r.token and r.finished then return end
    self.rules=self.rules or chatRules()
    for _,rule in ipairs(self.rules) do
        local fields={message:match(rule.match)}
        if fields[1] then
            local name,roll
            for i,value in ipairs(fields) do
                if rule.kinds[i]=="d" then roll=tonumber(value)
                elseif not itemID(value) then
                    name=value:match("|Hplayer:([^:|]+)") or value:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")
                end
            end
            if rule.me then name=call(UnitName,"player") end
            -- A native roster may use qualified names that differ from chat.
            -- Fill gaps only for an exact match and prefer a reported score.
            local known=r.byName[name]
            if r.token and #r.players>0 and not rule.passed then
                if not known or known.roll and not rule.won then return end
                if known.choice~="Waiting" and known.choice~=rule.choice and not rule.won then return end
            end
            local p=player(r,name,rule.choice,roll)
            if not r.finished and (rule.passed or rule.won and p) then finish(r,p,rule.passed) end
            table.sort(r.players,order)
            return true
        end
    end
end

local watch={"LOOT_HISTORY_UPDATE_DROP","LOOT_HISTORY_UPDATE_ENCOUNTER","CANCEL_LOOT_ROLL","CANCEL_ALL_LOOT_ROLLS","CHAT_MSG_LOOT"}
function R:Clear()
    self.rolls,self.offset={},0
    if self.frame then
        self.frame:Hide()
        for _,c in ipairs(self.frame.cards) do c.item.data=nil end
    end
    if self.events then
        for _,event in ipairs(watch) do pcall(self.events.UnregisterEvent,self.events,event) end
    end
end
function R:Start(id,ms)
    if not self.enabled or type(id)~="number" or not dungeon() then return end
    for _,r in ipairs(self.rolls) do if r.id==id then return end end
    if #self.rolls==0 then
        for _,event in ipairs(watch) do pcall(self.events.RegisterEvent,self.events,event) end
    end
    local t=GetTime()
    local duration=type(ms)=="number" and ms>0 and ms/1000 or 60
    local r={id=id,players={},byName={},deadline=t+duration,expires=t+duration+8,retryUntil=t+5}
    loadItem(r)
    table.insert(self.rolls,1,r)
    self.offset=0
    if r.itemID then self:FindActive() end
    self:Render()
end

function R:Tick()
    local now=GetTime()
    local dirty,lookup
    for i=#self.rolls,1,-1 do
        local r=self.rolls[i]
        if now>=r.expires then
            table.remove(self.rolls,i)
            if i<=self.offset then self.offset=self.offset-1 end
            dirty=true
        elseif not r.finished and now<=r.retryUntil and (not r.link or not r.name or not r.icon) then
            local before=r.link
            loadItem(r)
            if not before and r.link then
                local p=r.pending and r.pending[r.itemID]
                r.pending=nil
                if p then bind(self,p.token,p.link,p.drop,true) end
                if not r.token then lookup=true end
            end
            dirty=true
        end
    end
    if #self.rolls==0 then self:Clear();return end
    if lookup then self:FindActive() end
    if dirty then self:Render() else self:UpdateTimers(now) end
end
local function event(_,name,a,b)
    if name=="START_LOOT_ROLL" then R:Start(read(a),read(b));return end
    if #R.rolls==0 then return end
    if name=="PLAYER_ENTERING_WORLD" or name=="CANCEL_ALL_LOOT_ROLLS" then R:Clear();return end
    if name=="CANCEL_LOOT_ROLL" then
        -- The native prompt can close before the winner update.
        for _,r in ipairs(R.rolls) do
            if r.id==read(a) and not r.finished and not r.token and #r.players==0 then
                r.expires=math.min(GetTime()+5,r.expires)
            end
        end
    elseif name=="CHAT_MSG_LOOT" then
        if R:Chat(read(a)) then R:Render() end
    elseif R:Encounter(read(a),read(b)) then R:Render() end
end
function R:Configure()
    local enabled=A.Option("lootRolls")
    if self.enabled==enabled then return end
    self.enabled=enabled
    if not enabled then
        self:Clear()
        if self.events then self.events:UnregisterAllEvents() end
        return
    end
    if not self.events then
        self.events=CreateFrame("Frame")
        self.events:SetScript("OnEvent",event)
    end
    self.events:RegisterEvent("START_LOOT_ROLL")
    self.events:RegisterEvent("PLAYER_ENTERING_WORLD")
end
