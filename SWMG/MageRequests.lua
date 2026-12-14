local _, A = ...
local Requests = {}
A.MageRequests = Requests

local channels = {CHAT_MSG_CHANNEL=true, CHAT_MSG_SAY=true, CHAT_MSG_YELL=true,
    CHAT_MSG_WHISPER=true, CHAT_MSG_GUILD=true}
local lifetime, repeatCooldown, maxPending = 20, 120, 8
local function readable(v) return not issecretvalue or not issecretvalue(v) end

local cityAliases = {sw="Stormwind", iforge="Ironforge", ["if"]="Ironforge", darn="Darnassus", darnasus="Darnassus",
    org="Orgrimmar", uc="Undercity", tb="Thunder Bluff", ["storm wind"]="Stormwind", ["iron forge"]="Ironforge"}
local portalFaction = {Stormwind="Alliance",Ironforge="Alliance",Darnassus="Alliance",
    Orgrimmar="Horde",Undercity="Horde",["Thunder Bluff"]="Horde"}
Requests.originChoices={{text="Any city",value="Any city"}}
for _,city in ipairs({"Stormwind","Ironforge","Darnassus","Orgrimmar","Undercity","Thunder Bluff"}) do
    cityAliases[city:lower()]=city
    table.insert(Requests.originChoices,{text=city,value=city})
end
function Requests.ValidOrigin(value)
    return type(value)=="string" and (value=="Any city" or cityAliases[value:lower()]==value)
end

local function cityAtStart(place)
    local first,second=place:match("^(%w+)%s*(%w*)")
    if first then return cityAliases[first.." "..second] or cityAliases[first] end
end
local function statedLocation(text)
    for word,ending in text:gmatch("(%w+)()") do
        if word=="in" or word=="at" then
            local city=cityAtStart(text:sub(ending+1))
            if city then return city end
        end
    end
end
local function departure(text,message)
    -- An explicit "from" wins even when the destination is mentioned first.
    -- False denotes a stated pickup outside the supported cities.
    local place=text:match(" from (.+)")
    if place then return cityAtStart(place) or false end
    local outOf=text:match(" out of (.+)")
    local pickup=outOf and cityAtStart(outOf)
    if pickup then return pickup end
    local before=text:match("^(.-) to ")
    if not before then return statedLocation(text) end
    local location=text:match(" i m (.+)") or text:match(" im (.+)") or text:match(" i am (.+)")
        or text:match(" currently (.+)") or text:match(" standing (.+)")
    place=location and (location:match("^in (.+)") or location:match("^at (.+)"))
    local city=place and cityAtStart(place) or statedLocation(before)
    if city then return city end
    -- A separate note such as "(in IF)" supplies a pickup even for an
    -- unfamiliar destination. Keep "port to the AH in IF" destination-only.
    local lower=message:lower()
    for word,start in lower:gmatch("[,;.!?%(]%s*(%a+)%s+()") do
        if word=="in" or word=="at" then
            city=cityAtStart(lower:sub(start))
            if city then return city end
        end
    end
    local routeOrigin
    for start in text:gmatch(" to ()") do
        local source=text:sub(1,start-5)
        routeOrigin=routeOrigin or cityAliases[source:match("(%w+ %w+)$")] or cityAliases[source:match("(%w+)$")]
        local destination=text:sub(start)
        if cityAtStart(destination) then
            city=statedLocation(destination)
            if city then return city end
        end
    end
    return routeOrigin
end
local function matchesOrigin(origin,selected)
    return selected=="Any city" or origin==nil or origin==selected
end

local function plainMessage(text)
    -- Keep the visible item/spell name. Chat formatting must not render textures
    -- or links inside the prompt or match against the hidden link payload.
    return (text:gsub("|H.-|h(.-)|h","%1"):gsub("|T.-|t",""):gsub("|A.-|a","")
        :gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("%c"," "):gsub("|","||"))
end

local requests = {"lf","wtb","looking for","looking to buy","need","buying","can anyone","could anyone",
    "anyone have","anyone got","anyone selling","anyone able","can someone","could someone","can you","could you",
    "can i get","could i get","can i buy","any mage","any mages","can a mage","will tip","paying","please","pls","plz"}
local offers = {"lfm","selling ports","selling portals","selling water","ports available","portals available",
    "tips appreciated","i sell","i can port","i can make","my services","anyone need","anybody need",
    "if you need","who needs","whisper me for"}
local function contains(text,phrase) return text:find(" "..phrase.." ",1,true) ~= nil end
local function any(text,phrases)
    for _,phrase in ipairs(phrases) do if contains(text,phrase) then return true end end
    return false
end
local portalWords = {"port","portal","ports","portals","teleport"}
local foodWords = {"water","food","bread"}
local otherGoods = {"essence of water","water elemental","elemental water","water breathing","water walking",
    "living water","transmute water","water strider","dark portal","portal deck","portal rune","rune of portals"}
local mageWords = {"mage","mages","conjure","conjured","crystal water","sparkling water"}

-- Skip item descriptions when finding the words that directly ask for water:
-- "WTB two stacks of level 55 mage water" has the same intent as "WTB water".
local waterModifiers = {a=true,an=true,some=true,any=true,spare=true,extra=true,few=true,couple=true,
    one=true,two=true,three=true,stack=true,stacks=true,of=true,lvl=true,level=true,rank=true,max=true,
    high=true,best=true,mage=true,mages=true,conjured=true,crystal=true,sparkling=true,mineral=true,
    spring=true,fresh=true,purified=true,me=true,us=true,please=true,pls=true,plz=true,
    food=true,bread=true,["and"]=true,["or"]=true}
local waterBuyPhrases = {"wtb","lf","looking for","looking to buy","buying","need","want to buy",
    "need to buy","would like","could use","can i get","could i get","can i buy","could i buy","can i have",
    "could i have","may i have","may i get","will tip for","tipping for","paying for",
    "lf mage for","lf a mage for","looking for a mage for","any mage for","any mages for"}
local providerVerbs = {selling=true,making=true,sell=true,trade=true,make=true,conjure=true,spare=true,
    have=true,has=true,got=true,with=true,give=true}
local waterProviders = {"anyone","anybody","someone","somebody","any mage","any mages","a mage",
    "mages","can you","could you","would you","do you","anyone here","any mages here",
    "mage to","mage that can","mage who can","mages that can","mages who can","mage able to",
    "anyone able to","anyone who can","anyone that can"}
local notAsking = {t=true,["not"]=true,dont=true,never=true,no=true,than=true,you=true,they=true,
    people=true,players=true,who=true,why=true,anyone=true,anybody=true,someone=true,
    stop=true,stopped=true,avoid=true,without=true}
local function endsWithPhrase(text,phrases)
    for _,phrase in ipairs(phrases) do
        local suffix=" "..phrase.." "
        if text:sub(-#suffix)==suffix then return text:sub(1,-#suffix-1),phrase end
    end
end
local function asksForWater(before,after,whisper,question,clause)
    -- A price comparison or description has water as its subject, even when it
    -- starts with "buying" or "tipping for". A separate request can still match.
    local following=after:match("^ (%w+)")
    if following=="was" or following=="costs" or following=="seems" or following=="worth"
        or following=="is" and not after:match("^ is anyone ") then return false end
    local lead,phrase=endsWithPhrase(before,waterBuyPhrases)
    if lead and not notAsking[lead:match("(%w+)$")] and not lead:match(" do i$") and not lead:match(" do we$") then
        if phrase=="need" and question and lead=="" then return false end
        if (phrase=="buying" or phrase=="tipping for" or phrase=="paying for")
            and after:match("^ from .- is ") then return false end
        return true
    end
    local provider,verb=before:match("^(.- )(%w+) $")
    if providerVerbs[verb] then
        if verb=="got" and provider==" you " and question and whisper then return true end
        local intro=endsWithPhrase(provider,waterProviders)
        if intro and not intro:match(" saw$") and not intro:match(" know$") then return true end
    end
    -- "water pls" in public chat and "mage water?" in a whisper are requests.
    if before==" " or before==" hey " or before==" hi " then
        return after:match("^ pl[sz] ") or after:match("^ please ") or after:match("^ for sale ")
            or after==" " and (clause:match("^ please ") or question and (whisper or clause:match("^ any ")))
    end
end
local function waterRequest(message,whisper)
    for clause,ending in message:lower():gmatch("([^.!?;]+)([.!?;]*)") do
        local text=" "..clause:gsub("[^%w]+"," "):match("^%s*(.-)%s*$").." "
        local lastWordEnd=1
        for word,finish in text:gmatch("(%w+)()") do
            if word=="water" and asksForWater(text:sub(1,lastWordEnd),text:sub(finish),whisper,ending:find("?",1,true),text) then
                return true
            end
            local serviceVerb=word=="spare" and endsWithPhrase(text:sub(1,lastWordEnd),waterProviders)
            if serviceVerb or not waterModifiers[word] and not word:match("^%d+$") then lastWordEnd=finish end
        end
    end
end

-- Shorthand can put the city on either side of "port". These words commonly
-- occupy those positions in requests that leave the destination open.
local beforePortal = {a=true,an=true,the=true,mage=true,mages=true,wtb=true,lf=true,need=true,["for"]=true,
    buy=true,buying=true,you=true,someone=true,anyone=true,who=true,can=true,to=true,please=true,free=true,
    cast=true,open=true,me=true,us=true,any=true}
local afterPortal = {from=true,["in"]=true,at=true,please=true,pls=true,plz=true,["for"]=true,will=true,
    paying=true,tip=true,tipping=true,thanks=true,anyone=true,anybody=true,pst=true,can=true,
    i=true,im=true,we=true,available=true,happy=true,willing=true}
local beneficiary = {me=true,us=true,my=true,our=true,a=true,an=true,tips=true,tip=true,gold=true,free=true}
local conditional = {possible=true,you=true,someone=true,anyone=true,anybody=true,available=true,so=true}

local function portalCity(place)
    -- "the AH in Stormwind" names a landmark at the destination. A pickup
    -- note such as "Dalaran (in SW)" must never qualify Dalaran.
    place=place:gsub("^the ","")
    place=place:match("^ah in (.+)") or place:match("^auction house in (.+)") or place:match("^city of (.+)") or place
    return cityAtStart(place) or false
end

local function portalDestination(text,first,last)
    local after=text:sub(last+1)
    local before=text:sub(1,first-1)
    for start in after:gmatch(" to ()") do
        local place=after:sub(start)
        local verb=place:match("^(%w+)")
        if verb~="pay" and verb~="tip" and verb~="go" and verb~="get" and verb~="travel" then
            return portalCity(place)
        end
    end
    local place=after:match(" into (.+)") or before:match(" get to (.+)") or before:match(" travel to (.+)")
    if place then return portalCity(place) end
    local tail=after:gsub("^ me "," "):gsub("^ us "," ")
    local forPlace=tail:match("^ for (.+)")
    if forPlace and not forPlace:match("^%d") and not beneficiary[forPlace:match("^(%w+)")] then
        return portalCity(forPlace)
    end
    local word=tail:match("^ (%w+)")
    if word and not afterPortal[word] and not (word=="if" and conditional[tail:match("^ if (%w+)")]) then
        return portalCity(tail:sub(2))
    end
    local previous=before:match(" (%w+) $")
    if not previous or beforePortal[previous] then return end
    local pair=before:match(" (%w+ %w+) $")
    local name=pair and cityAliases[pair] and pair or previous
    local prep=before:sub(1,-#name-2):match(" (%w+) $")
    if prep=="in" or prep=="at" or prep=="from" then return end
    return cityAliases[name] or false
end

local function service(message,whisper)
    local s=" "..message:lower():gsub("%-*>+"," to "):gsub("→"," to "):gsub("[^%w]+"," "):gsub("^%s+",""):gsub("%s+$","").." "
    local portal,portalEnd
    for _,word in ipairs(portalWords) do
        local first,last=s:find(" "..word.." ",1,true)
        if first and (not portal or first+1<portal) then portal,portalEnd=first+1,last-1 end
    end
    if not portal and not any(s,foodWords) then return end
    if contains(s,"wts") or s:match(" lf%d+m ") or any(s,otherGoods) then return end
    local asks=any(s,requests)
    local routeRequest
    if portal and not asks then
        -- A bare route and a price can be a seller's ad. A question or an
        -- explicit offer to tip identifies the buyer in short Trade messages.
        local intro=s:sub(1,portal-1)
        local place=s:match(" to (.+)")
        local askedCity=message:lower():match(" to (%a[%a ]-)%s*%?")
        routeRequest=place and cityAtStart(place) and (s:match("^ tipping %d") or
            (intro==" " or intro==" mage ") and (s:match(" tipping %d") or cityAliases[askedCity]))
    end
    local shortQuestion=message:find("?",1,true) and (whisper or portal and (s:match("^ port to ") or s:match("^ portal to ")))
    local water=not portal and contains(s,"water")
    if not water and not asks and not shortQuestion and not routeRequest then return end
    if not water and any(s,offers) and not (contains(s,"anyone selling") or contains(s,"any mage selling")) then return end
    if s:match("^ selling ") or s:match("^ offering ") then return end
    if portal then
        local city=portalDestination(s,portal,portalEnd)
        if city==false or city and portalFaction[city]~=UnitFactionGroup("player") then return end
        local alternative=s:match(" or (.+)")
        if alternative and cityAtStart((alternative:gsub("^to ",""))) then city=nil end
        return "Portal",departure(s,message),city
    end
    if water and waterRequest(message,whisper) or not water and (whisper or any(s,mageWords)) then
        local from=s:match(" from (.+)")
        return water and "Water" or "Food",statedLocation(s) or (from and cityAtStart(from))
    end
end

function Requests:RestorePosition(frame)
    frame=frame or self.current and self.current.joined and self.partyPanel or self.panel
    if not frame or frame.dragging or frame==self.partyPanel and InCombatLockdown() then return end
    local pos=A.WindowState(frame.faWindowID)
    frame:ClearAllPoints()
    if type(pos.x)=="number" and pos.x>=0 and pos.x<=1 and type(pos.y)=="number" and pos.y>=0 and pos.y<=1 then
        local width,height=A.WindowScreen()
        frame:SetPoint("CENTER",UIParent,"BOTTOMLEFT",pos.x*width,pos.y*height)
    else
        frame:SetPoint("TOP",UIParent,"TOP",0,-150)
    end
end
local function finishDrag(frame)
    if not frame.dragging then return end
    if frame==Requests.partyPanel and InCombatLockdown() then return end
    frame:StopMovingOrSizing()
    frame.dragging=nil
    A.SaveWindowGeometry(frame)
end
local autoInviteOptions={Water="mageAutoWater",Portal="mageAutoPortal"}

function Requests:CreateAutoInviteCheck(parent,kind)
    local key=autoInviteOptions[kind]
    local caption=kind=="Water" and "Auto-invite for water" or "Auto-invite for portals"
    local box=A.CreateCheckbox(parent,caption,194)
    local pressed
    box:SetChecked(A.ViewChoice(key,false))
    box:SetScript("OnMouseDown",function() pressed=self.current end)
    box:SetScript("OnClick",function()
        local req=pressed or self.current
        pressed=nil
        local enabled=not A.ViewChoice(key,false)
        A.SaveViewChoice(key,enabled)
        box:SetChecked(enabled)
        A.RefreshSettings()
        if enabled and self.enabled and req and req==self.current and req.kind==kind and not req.preview and not req.invited then
            self:Respond(true,true)
        end
    end)
    A.HelpTip(box,caption,"Invite the sender as soon as their request matches your Mage alerts. Checking this for the current request also sends its invite. Saved for this mage.")
    return box
end

local function sizePrompt(frame)
    local senderHeight=math.max(16,frame.sender:GetStringHeight() or 16)
    frame:SetHeight(84+senderHeight+math.max(16,frame.message:GetStringHeight() or 16))
end
function Requests:LayoutFonts()
    if self.panel and self.panel:IsShown() then sizePrompt(self.panel) end
    if self.partyPanel and not InCombatLockdown() and self.partyPanel:IsShown() then
        sizePrompt(self.partyPanel)
    end
end
local function setGroupLayout(frame,grouped)
    local second=frame.portal or frame.decline
    second:SetWidth(grouped and 170 or 89)
    frame.title:SetWidth(grouped and 310 or 332)
    frame.dismiss:SetShown(grouped)
    sizePrompt(frame)
end
local function makePrompt(grouped)
    local frame=CreateFrame("Frame",nil,UIParent,grouped and "SecureHandlerStateTemplate" or nil)
    if grouped then
        -- The client hides the protected cast control in combat. Only a fresh
        -- roster check may show it again after combat ends.
        frame:Hide()
        frame:SetAttribute("_onstate-combat",[[if newstate == "hide" then self:Hide() end]])
        RegisterStateDriver(frame,"combat","[combat] hide; idle")
    end
    frame.faWindowID="mageRequest"
    frame:SetWidth(360);frame:SetMovable(true);frame:SetDontSavePosition(true);frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart",function(self) self.dragging=true;self:StartMoving() end)
    frame:SetScript("OnDragStop",finishDrag)
    frame:SetScript("OnHide",finishDrag)
    frame:SetFrameStrata("DIALOG");frame:SetClampedToScreen(true);frame:EnableMouse(true)
    local border=frame:CreateTexture(nil,"BACKGROUND")
    border:SetAllPoints(frame);border:SetColorTexture(.28,.26,.22,1)
    local fill=frame:CreateTexture(nil,"BORDER")
    fill:SetPoint("TOPLEFT",1,-1);fill:SetPoint("BOTTOMRIGHT",-1,1);fill:SetColorTexture(.065,.065,.065,1)
    local function line(role,y)
        local label=frame:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
        A.TextRole(label,role);label:SetWidth(332);label:SetPoint("TOPLEFT",14,y)
        label:SetJustifyH("LEFT");label:SetJustifyV("TOP")
        return label
    end
    frame.title=line("heading",-10)
    frame.sender=line("title",-30)
    frame.sender:SetWordWrap(true);frame.sender:SetNonSpaceWrap(true)
    frame.message=line("number",-53);frame.message:SetWordWrap(true);frame.message:SetNonSpaceWrap(true)
    frame.message:ClearAllPoints();frame.message:SetPoint("TOPLEFT",frame.sender,"BOTTOMLEFT",0,-7)
    local function action(caption,x,callback)
        local button=A.CreateActionButton(frame)
        button:SetPoint("BOTTOMLEFT",x,10);button:SetSize(89,24);button:SetText(caption)
        local pressed
        button:SetScript("OnMouseDown",function() pressed=Requests.current end)
        button:SetScript("OnClick",function()
            local target=pressed
            pressed=nil
            if not target or target==Requests.current then callback() end
        end)
        return button
    end
    if grouped then
        frame.leave=action("Leave group",14,function() Requests:LeaveCustomerGroup() end)
        frame.portal=A.CreateActionButton(frame,"SecureActionButtonTemplate")
        frame.portal:SetHeight(24);frame.portal:SetPoint("BOTTOMLEFT",111,10)
        frame.portal:RegisterForClicks("LeftButtonDown","LeftButtonUp")
        frame.portal:SetScript("PreClick",function(button) Requests:CheckPortalClick(button) end)
    else
        frame.invite=action("Invite",14,function() Requests:Respond(true) end)
        frame.decline=action("Decline",111,function()
            if Requests.current and Requests.current.previewJoined then
                frame.headingSuffix="  ·  Portal previewed"
                A.RefreshPromptGlow(frame)
            else
                Requests:Respond(false)
            end
        end)
    end
    frame.dismiss=action("×",0,function() Requests:Respond(false) end)
    frame.dismiss:ClearAllPoints();frame.dismiss:SetPoint("TOPRIGHT",-8,-6);frame.dismiss:SetSize(24,22)
    A.HelpTip(frame.dismiss,"Dismiss","Close this popup and stay in the group.")
    setGroupLayout(frame,grouped==true)
    frame.age=frame:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    A.TextRole(frame.age,"muted")
    frame.age:SetPoint("RIGHT",frame,"BOTTOMRIGHT",-14,22)
    return frame
end

local function inGroup(name)
    local party=UnitInParty and UnitInParty(name)
    local raid=UnitInRaid and UnitInRaid(name)
    return not readable(party) or not readable(raid) or party or raid
end

local function identity(name,realm)
    if not name:find("-",1,true) and realm then name=name.."-"..realm end
    return name:lower():gsub("[%s']","")
end

local function customerUnit(req)
    local raid=IsInRaid and IsInRaid()
    local unknown=false
    for i=1,(raid and GetNumGroupMembers() or 4) do
        local unit=(raid and "raid" or "party")..i
        local guid=UnitGUID(unit)
        if not readable(guid) then unknown=true
        elseif req.guid and guid then
            if req.guid==guid then return unit end
        else
            local name,realm=(UnitFullName or UnitName)(unit)
            if not readable(name) or not readable(realm) then unknown=true
            elseif name and identity(name,realm and realm~="" and realm or req.homeRealm)==req.key then return unit end
        end
    end
    if not unknown then return false end
end

local function inServiceGroup()
    local grouped=IsInGroup(LE_PARTY_CATEGORY_HOME)
    if readable(grouped) then return not not grouped end
end

function Requests:LeaveCustomerGroup()
    local req=self.current
    if not req or not req.joined or InCombatLockdown() or not inServiceGroup() then return end
    if C_PartyInfo and C_PartyInfo.LeaveParty then C_PartyInfo.LeaveParty(LE_PARTY_CATEGORY_HOME)
    elseif LeaveParty then LeaveParty() end
end

function Requests:CheckPortalClick(button)
    if InCombatLockdown() then return end
    local req=self.current
    if not req or not req.joined or button.customer~=req or not customerUnit(req) then
        button:SetAttribute("type1",nil)
        C_Timer.After(0,function() self:RefreshParty() end)
    end
end

function Requests:RefreshGlow()
    if self.current and self.current.joined then
        if self.partyPanel and not InCombatLockdown() then A.RefreshPromptGlow(self.partyPanel) end
    elseif self.panel then A.RefreshPromptGlow(self.panel) end
end

local function ageText(seconds)
    if seconds==0 then return "Just now" end
    if seconds<60 then return seconds.."s ago" end
    return math.floor(seconds/60).."m ago"
end

local function customerLocation(unit)
    if not unit then return end
    local connected=UnitIsConnected and UnitIsConnected(unit)
    if readable(connected) and connected==false then return "Offline" end
    local mapID=C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit(unit)
    if readable(mapID) and type(mapID)=="number" and mapID>0 and C_Map.GetMapInfo then
        local info=C_Map.GetMapInfo(mapID)
        if readable(info) and info and readable(info.name) and type(info.name)=="string" and info.name~="" then return info.name end
    end
    local raidIndex=unit:match("^raid(%d+)$")
    if raidIndex and GetRaidRosterInfo then
        local zone=select(7,GetRaidRosterInfo(tonumber(raidIndex)))
        if readable(zone) and type(zone)=="string" and zone~="" then return zone end
    end
end

local function senderWithLocation(name,location)
    return name.." || "..(location or "Location unavailable")
end

local function updateLocation(panel,req,unit)
    local location=customerLocation(unit)
    req.nextLocationCheck=GetTime()+((location or unit==false) and 5 or 1)
    local caption=senderWithLocation(req.sender,location)
    if panel.sender:GetText()~=caption then
        panel.sender:SetText(caption)
        return true
    end
end

function Requests:RefreshParty()
    local req=self.current
    if not req or not req.invited then return end
    local member=customerUnit(req)
    if req.joined and not member and inServiceGroup()==false then self:ShowNext();return end
    if member then
        req.joined=true
        req.expiresAt=nil
        self.panel:Hide()
    end
    if InCombatLockdown() then return end
    if not req.joined then
        if self.partyPanel then self.partyPanel:Hide() end
        return
    end
    self.partyPanel=self.partyPanel or makePrompt(true)
    local panel=self.partyPanel
    local city=req.destination
    local spell=city and A.MageTrades.PortalSpellID(city)
    local knows=C_SpellBook and C_SpellBook.IsSpellKnown or IsPlayerSpell or IsSpellKnown
    local canCast=member and spell and knows and knows(spell)
    req.memberUnit=member
    panel.portal.customer=req
    panel.portal:SetAttribute("type1",canCast and "spell" or nil)
    panel.portal:SetAttribute("spell1",canCast and spell or nil)
    panel.portal:SetText(city and ("Create portal: "..city) or "Create portal")
    panel.portal:SetEnabled(not not canCast);panel.portal:SetShown(req.kind=="Portal")
    local status="In group"
    if member==false then status="Customer left"
    elseif not member then status="Checking roster"
    elseif req.kind=="Portal" and not city then status="Destination unspecified"
    elseif city and not canCast then status="Portal not learned" end
    panel.headingText="Mage request  ·  "..req.kind;panel.headingSuffix="  ·  "..status
    panel.message:SetText(req.message)
    updateLocation(panel,req,member)
    panel.age:SetText(ageText(math.floor(GetTime()-req.receivedAt)))
    sizePrompt(panel)
    self:RestorePosition(panel);panel:Show();A.RefreshPromptGlow(panel)
end

local function updateAge(req)
    if Requests.current~=req then return end
    local now=GetTime()
    local elapsed=now-req.receivedAt
    if req.expiresAt and now>=req.expiresAt then
        -- The roster can already contain the customer before its update event arrives.
        if req.invited then Requests:RefreshParty() end
        if not req.joined then Requests:ShowNext();return end
    end
    local seconds=math.floor(elapsed)
    local panel=req.joined and Requests.partyPanel or Requests.panel
    if panel and panel:IsShown() then
        A.UpdateText(panel.age,ageText(seconds))
        if req.joined and not InCombatLockdown() and now>=(req.nextLocationCheck or 0) then
            local unit=customerUnit(req)
            if unit~=req.memberUnit or not unit and inServiceGroup()==false then
                Requests:RefreshParty()
                if Requests.current~=req then return end
            elseif updateLocation(panel,req,unit) then sizePrompt(panel) end
        end
    end
    local delay=seconds+1-elapsed
    if req.expiresAt then delay=math.min(delay,req.expiresAt-now) end
    C_Timer.After(delay,function() updateAge(req) end)
end

local function inviteControls(panel,req)
    panel.invite:SetText(req.invited and "Invited" or "Invite")
    panel.invite:SetEnabled(not req.invited)
    panel.decline:SetText(req.invited and "Dismiss" or req.preview and "Close" or "Decline")
end

function Requests:ShowPrompt(req)
    self.current=req
    self.panel=self.panel or makePrompt()
    local panel=self.panel
    panel.headingText=(req.preview and "Mage request preview" or "Mage request").."  ·  "..req.kind
    panel.headingSuffix=""
    if not req.preview and req.kind=="Portal" and req.origin==nil then
        panel.headingSuffix="  ·  "..A.WarningText("Pickup unconfirmed")
    end
    panel.sender:SetText(req.sender);panel.message:SetText(req.message)
    setGroupLayout(panel,false)
    inviteControls(panel,req)
    self:RestorePosition()
    panel:Show()
    A.RefreshPromptGlow(panel)
    updateAge(req)
    if req.invited then self:RefreshParty() end
end

function Requests:ShowPreview()
    if not self.current then
        local now=GetTime()
        self:ShowPrompt({preview=true,receivedAt=now,expiresAt=now+lifetime,kind="Portal",destination="Darnassus",sender="Example player",
            message="Looking for a mage port from Stormwind to Darnassus, please!"})
    end
    return self.current.preview==true
end

local function availableRequest(req,now)
    local expired=req.expiresAt and now>=req.expiresAt
    if req.invited then
        return A.ViewChoice("mageKeepInvite",false) and (not expired or customerUnit(req))
    end
    return not expired and not inGroup(req.sender)
end

function Requests:ShowNext()
    self.current=nil
    if self.partyPanel and not InCombatLockdown() then self.partyPanel:Hide() end
    local now=GetTime()
    while self.pending and #self.pending>0 do
        local req=table.remove(self.pending,1)
        if availableRequest(req,now) then
            self:ShowPrompt(req)
            return
        end
    end
    if self.panel then self.panel:Hide() end
end

local function sendInvite(req)
    local invite=C_PartyInfo and C_PartyInfo.InviteUnit or InviteUnit
    local ok,sent
    if invite then ok,sent=pcall(invite,req.sender) end
    if ok and sent~=false then
        req.invited=true
        req.repeatEntry.untilTime=GetTime()+repeatCooldown
        local dialog=StaticPopupDialogs and StaticPopupDialogs.PARTY_INVITE
        local timeout=dialog and dialog.timeout or STATICPOPUP_TIMEOUT or 60
        req.expiresAt=timeout>0 and GetTime()+timeout or nil
        return true
    end
    A.Print("Could not send a group invite to "..req.sender..".")
    return false
end

function Requests:Respond(accept,automatic)
    local req=self.current
    if not req or req.invited and accept then return end
    if req.expiresAt and GetTime()>=req.expiresAt then self:ShowNext();return end
    if req.preview then
        if accept and not req.previewJoined then
            req.previewJoined=true
            req.expiresAt=nil
            local panel=self.panel
            panel.sender:SetText(senderWithLocation(req.sender,"Stormwind City"))
            setGroupLayout(panel,true)
            panel.invite:SetText("Leave group")
            panel.decline:SetText("Create portal: "..req.destination)
            panel.headingSuffix="  ·  In group"
            A.RefreshPromptGlow(panel)
            if self.pending and #self.pending>0 then self:ShowNext() end
        else
            self:ShowNext()
        end
        return
    end
    if accept and not inGroup(req.sender) then
        if sendInvite(req) and A.ViewChoice("mageKeepInvite",false) then
            inviteControls(self.panel,req);self:RefreshParty()
            return
        end
        if automatic and not req.invited then return end
    elseif not accept then
        req.repeatEntry.untilTime=GetTime()+repeatCooldown
    end
    self:ShowNext()
end

function Requests:SetKeepInvite(enabled)
    A.SaveViewChoice("mageKeepInvite",enabled)
    local req=self.current
    if not enabled and req and req.invited then
        self:ShowNext()
    end
end
function Requests:SetOrigin(city)
    if not A.SaveViewChoice("magePortalOrigin",city) then return end
    -- Drop old-city prompts immediately, including their repeat suppression.
    for _,list in ipairs({self.pending,self.recent}) do
        for i=#list,1,-1 do
            if not matchesOrigin(list[i].origin,city) then table.remove(list,i) end
        end
    end
    if self.current and not self.current.preview and not self.current.invited and not matchesOrigin(self.current.origin,city) then self:ShowNext() end
end
local function onChat(_,event,text,sender,...)
    if not Requests.enabled or A.persistenceBlocked or not channels[event] then return end
    if not readable(text) or not readable(sender) or type(text)~="string" or type(sender)~="string"
        or sender=="" or #sender>128 or #text>4096 or sender:find("[%c|]") then return end
    local message=plainMessage(text)
    local kind,origin,destination=service(message,event=="CHAT_MSG_WHISPER")
    if not kind or not matchesOrigin(origin,A.ViewChoice("magePortalOrigin","Any city")) then return end
    local guid=select(10,...) -- CHAT_MSG_* argument 12
    if not readable(guid) then return end
    local ownGUID=UnitGUID("player")
    if guid and guid~="" and readable(ownGUID) and guid==ownGUID then return end
    local ownName,realm=UnitName("player")
    if not readable(ownName) or not readable(realm) then return end
    if not realm or realm=="" then realm=GetRealmName() end
    if not readable(realm) then return end
    local key=identity(sender,realm)
    if ownName and key==identity(ownName,realm) or inGroup(sender) then return end
    local now=GetTime()
    local current=Requests.current
    if current and not current.invited and current.expiresAt and current.expiresAt<=now then Requests:ShowNext() end
    if Requests.current and Requests.current.key==key then return end
    for i=#Requests.recent,1,-1 do
        local seen=Requests.recent[i]
        if seen.untilTime<=now then table.remove(Requests.recent,i)
        elseif seen.key==key then return end
    end
    for i=#Requests.pending,1,-1 do
        local pending=Requests.pending[i]
        if pending.expiresAt and now>=pending.expiresAt and not availableRequest(pending,now) then table.remove(Requests.pending,i) end
    end
    if #Requests.pending>=maxPending then return end
    if #Requests.recent>=64 then table.remove(Requests.recent,1) end
    -- An unanswered request can be advertised again after its popup expires.
    -- A deliberate decline or a sent invitation extends repeat suppression.
    local repeatEntry={key=key,untilTime=now+lifetime,origin=origin}
    table.insert(Requests.recent,repeatEntry)
    local req={sender=sender,message=message,kind=kind,origin=origin,destination=destination,
        guid=guid~="" and guid or nil,key=key,homeRealm=realm,receivedAt=now,expiresAt=now+lifetime,repeatEntry=repeatEntry}
    local option=autoInviteOptions[kind]
    if option and A.ViewChoice(option,false) and sendInvite(req) and not A.ViewChoice("mageKeepInvite",false) then return end
    table.insert(Requests.pending,req)
    if not Requests.current or Requests.current.previewJoined then Requests:ShowNext() end
end

function Requests:Configure()
    local enabled=A.MageTrades.IsMage() and A.ViewChoice("mageRequests",true)
    if enabled==self.enabled then return end
    self.enabled=enabled
    self.pending,self.recent,self.current={},{},nil
    if self.panel then self.panel:Hide() end
    if self.partyPanel and not InCombatLockdown() then self.partyPanel:Hide() end
    if not enabled then
        if self.events then self.events:UnregisterAllEvents() end
        return
    end
    self.events=self.events or CreateFrame("Frame")
    self.events:SetScript("OnEvent",function(frame,event,...)
        if channels[event] then onChat(frame,event,...)
        elseif event=="GROUP_LEFT" then
            local category=...
            if readable(category) and category==LE_PARTY_CATEGORY_HOME and self.current and self.current.joined then self:ShowNext() end
        else
            if event=="PLAYER_REGEN_ENABLED" and self.partyPanel then finishDrag(self.partyPanel) end
            self:RefreshParty()
        end
    end)
    for event in pairs(channels) do self.events:RegisterEvent(event) end
    for _,event in ipairs({"GROUP_ROSTER_UPDATE","GROUP_LEFT","PLAYER_REGEN_ENABLED","SPELLS_CHANGED","PLAYER_ENTERING_WORLD"}) do
        self.events:RegisterEvent(event)
    end
end
