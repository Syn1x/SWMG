local addonName,A=...
local F={icons={},worldIcons={}}
A.FarmPins=F
local data=A.FarmPinData
local function safe(v) return not issecretvalue or not issecretvalue(v) end
local function number(v) return safe(v) and type(v)=="number" and v==v end
local function outdoor()
    return not IsInInstance or not IsInInstance()
end
-- Some outdoor subzones return a child UiMapID. Use the same coordinate
-- frame as the catalogue when the client can locate the player on its parent.
local function referenceMap(map)
    if data.zones[map] or not C_Map.GetMapInfo then return map end
    if F.childMap==map then return F.parentMap end
    local parent=map
    for _=1,8 do
        local info=C_Map.GetMapInfo(parent)
        local nextMap=info and info.parentMapID
        if not number(nextMap) or nextMap<=0 or nextMap==parent then break end
        parent=nextMap
        if data.zones[parent] then F.childMap,F.parentMap=map,parent;return parent end
    end
    F.childMap,F.parentMap=map,map
    return map
end
local function coordinates(id,unit)
    local pos=C_Map.GetPlayerMapPosition(id,unit or "player")
    if not safe(pos) or not pos then return end
    local x,y=pos:GetXY()
    if number(x) and number(y) and x>0 and y>0 and x<1 and y<1 then return id,x,y end
end
local function position()
    if not outdoor() or not C_Map or not C_Map.GetBestMapForUnit or not C_Map.GetPlayerMapPosition then return end
    local map=C_Map.GetBestMapForUnit("player")
    if not number(map) then return end
    local useMap=referenceMap(map)
    local id,x,y=coordinates(useMap)
    if id then return id,x,y end
    if useMap~=map then return coordinates(map) end
end
local function zoneSize(map)
    if F.sizeMap==map then return F.width,F.height end
    local w,h
    if not C_Map then return end
    if C_Map.GetMapWorldSize then w,h=C_Map.GetMapWorldSize(map) end
    if not (number(w) and w>0 and number(h) and h>0) and C_Map.GetWorldPosFromMapPos and CreateVector2D then
        local a,first=C_Map.GetWorldPosFromMapPos(map,CreateVector2D(0,0))
        local b,mid=C_Map.GetWorldPosFromMapPos(map,CreateVector2D(.5,.5))
        if first and mid and a==b then
            local top,left=first:GetXY();local bottom,right=mid:GetXY()
            if number(top) and number(left) and number(bottom) and number(right) then w,h=2*(left-right),2*(top-bottom) end
        end
    end
    if number(w) and w>0 and number(h) and h>0 then
        F.sizeMap,F.width,F.height=map,w,h
        return w,h
    end
end
function F:Settings()
    local character=A.FeatureState()
    if not character then return end
    if not character.farmPins then character.farmPins={} end
    return character.farmPins
end
local function zoneRows(map)
    if F.zone~=map or not F.rows then
        local rows,count={},0
        for key,name,points in (data.zones[map] or ""):gmatch("([cm]%d+)\t([^\t\n]+)\t([%x]+)") do
            rows[key]={name=name,points=points}
            if key:sub(1,1)=="c" then count=count+#points/6 end
        end
        F.zone,F.rows,F.chestCount=map,rows,count
    end
    return F.rows
end
function F:KnownChestCount()
    local map=position()
    if map then zoneRows(map);return self.chestCount end
end
function F:KnownMobCount(key)
    if not key then return end
    local map=position()
    if map then
        local row=zoneRows(map)[key]
        return row and #row.points/6 or 0
    end
end
local function spots(map)
    return A.db.farmSpots and A.db.farmSpots[map]
end
local function creature(guid)
    if safe(guid) and type(guid)=="string" then
        local kind,id=guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
        if kind=="Creature" or kind=="Vehicle" then return "m"..id end
        if kind=="GameObject" and data.chests[tonumber(id)] then return "c"..id end
    end
end
local function targetMob()
    local attackable = UnitCanAttack and UnitCanAttack("player","target")
    if not UnitGUID or not safe(attackable) or not attackable then return end
    local key=creature(UnitGUID("target"))
    if key and key:sub(1,1)=="m" then
        local name=UnitName and UnitName("target")
        return key,safe(name) and name or nil
    end
end
local function keyName(map,key)
    local group=(spots(map) or {})[key]
    local ref=zoneRows(map)[key]
    return group and group.name or ref and ref.name or (key:sub(1,1)=="c" and data.chests[tonumber(key:sub(2))]) or
        (key=="c0" and "Chest" or "NPC "..key:sub(2))
end

-- Store player positions at the loot source. Merge repeat visits to the same
-- area and keep a bounded set per source and zone across characters/sessions.
local function invalidate(map,key)
    if key:sub(1,1)~="c" then return end
    if F.worldMap==map and F.worldChests then F.worldMap=nil end
    if F.drawMap==map and F.drawChests then F.drawMap=nil end
end
function F:Remember(map,key,name,x,y)
    local w,h=zoneSize(map)
    if not w then return end
    local db=A.db
    db.farmSpots=db.farmSpots or {};db.farmSpots[map]=db.farmSpots[map] or {}
    local bucket=db.farmSpots[map]
    local group=bucket[key] or {};bucket[key]=group
    local renamed = name and name~=group.name
    if renamed then group.name=name end
    local now=time();local oldest=1
    for i,p in ipairs(group) do
        local dx,dy=(p[1]/10000-x)*w,(p[2]/10000-y)*h
        if dx*dx+dy*dy<18*18 then
            if p[3]~=now or renamed then p[3]=now;invalidate(map,key) end
            return true
        end
        if p[3]<group[oldest][3] then oldest=i end
    end
    group[#group<256 and #group+1 or oldest]={math.floor(x*10000+.5),math.floor(y*10000+.5),now}
    invalidate(map,key)
    return true
end
function F:MarkChest()
    local map,x,y=position()
    if map and self:Remember(map,"c0",nil,x,y) then return true end
end
function F:Observe()
    if not GetNumLootItems or not GetLootSourceInfo then return end
    local map,x,y=position();if not map then return end
    local count=GetNumLootItems();if not number(count) then return end
    local sources={}
    for slot=1,count do
        local values={GetLootSourceInfo(slot)}
        for j=1,#values,2 do
            local guid=values[j]
            if safe(guid) and type(guid)=="string" then sources[guid]=true end
        end
    end
    local first=next(sources);if not first then return end
    -- With area loot there is no reliable position for the other corpses.
    local target=UnitGUID and UnitGUID("target")
    if next(sources,first) then
        if not safe(target) or not target or not sources[target] then return end
        first=target
    end
    local key=creature(first);if not key then return end
    local s=self:Settings()
    local session=A.GoldSession.data
    if not s or not (session and session.running or (key:sub(1,1)=="c" and s.chests) or (key:sub(1,1)=="m" and s.mobs)) then return end
    local name
    if safe(target) and first==target and UnitName then name=UnitName("target") end
    self:Remember(map,key,safe(name) and name or nil,x,y)
end

-- Live reports are session-only. A minimap marker has a position; an interact
-- target sometimes supplies only its identity and the player's nearby position.
local live, liveMap = {}, nil
local liveMobs={}
local function publicTable(value)
    return safe(value) and type(value)=="table" and (not canaccesstable or canaccesstable(value))
end
local function namedChest(name)
    if not safe(name) or type(name)~="string" then return end
    for id,label in pairs(data.chests) do
        if label==name then return "c"..id end
    end
end
local function vignetteChest(info)
    local guid=info.objectGUID
    local key=creature(guid)
    if key and key:sub(1,1)=="c" then return key,guid end
    -- Some treasure markers expose only a marker ID, loot atlas and caption.
    local atlas=info.atlasName
    if safe(atlas) and type(atlas)=="string" and atlas:find("VignetteLoot",1,true) then
        return namedChest(info.name)
    end
end
local function mobPosition(map,unit,px,py)
    -- GetPlayerMapPosition only supports the player and party members.
    -- UnitPosition can also be unavailable for an NPC on this client.
    if not UnitPosition then return end
    local ok,north,west,_,instance=pcall(UnitPosition,unit)
    if not ok then return end
    if not (number(north) and number(west) and number(instance)) or (north==0 and west==0) then return end
    local playerOK,pn,pw,_,playerInstance=pcall(UnitPosition,"player")
    if not playerOK or not (number(pn) and number(pw) and number(playerInstance)) or instance~=playerInstance or (pn==0 and pw==0) then return end
    local w,h=zoneSize(map)
    if w then
        local x,y=px+(pw-west)/w,py+(pn-north)/h
        if x>0 and x<1 and y>0 and y<1 then return x,y end
    end
end
local function collectMobUnits(found,map,key,name,px,py)
    if not UnitGUID or not UnitIsDeadOrGhost then return end
    local function observe(unit)
        local guid=UnitGUID(unit)
        if creature(guid)~=key then return end
        local dead=UnitIsDeadOrGhost(unit)
        if not safe(dead) or dead then found[guid]=nil;return end
        local x,y=mobPosition(map,unit,px,py)
        if x then found[guid]={key=key,name=name,x=x,y=y,live=true} end
    end
    observe("target")
    observe("mouseover")
    local plates=C_NamePlate and C_NamePlate.GetNamePlates and C_NamePlate.GetNamePlates()
    if publicTable(plates) then
        for _,plate in ipairs(plates) do
            if publicTable(plate) and not (plate.IsForbidden and plate:IsForbidden()) then
                local token=plate.namePlateUnitToken
                if safe(token) and type(token)=="string" then observe(token) end
            end
        end
    end
end
local function reportsChanged(old,found)
    for guid,p in pairs(found) do
        local prev=old[guid]
        if not prev or prev.key~=p.key or prev.x~=p.x or prev.y~=p.y or prev.approximate~=p.approximate or prev.name~=p.name then return true end
    end
    for guid in pairs(old) do if not found[guid] then return true end end
    return false
end
local function readLive(map,px,py,chests,mob,mobName)
    local found,mobs={},{}
    local api=C_VignetteInfo
    if map and api and api.GetVignettes and api.GetVignetteInfo and api.GetVignettePosition then
        local ids=api.GetVignettes()
        if publicTable(ids) then
            for _,id in ipairs(ids) do
                local info=safe(id) and type(id)=="string" and api.GetVignetteInfo(id)
                if publicTable(info) and safe(info.onMinimap) and info.onMinimap and safe(info.isDead) and not info.isDead then
                    local guid=info.objectGUID
                    local isMob=mob and creature(guid)==mob
                    local key
                    if isMob then key=mob
                    elseif chests then key,guid=vignetteChest(info) end
                    if key then
                        local pos=api.GetVignettePosition(id,map)
                        if safe(pos) and pos then
                            local x,y=pos:GetXY()
                            if number(x) and number(y) and x>0 and y>0 and x<1 and y<1 then
                                if isMob then mobs[guid]={key=key,name=mobName,x=x,y=y,live=true}
                                else found[guid or id]={key=key,x=x,y=y} end
                            end
                        end
                    end
                end
            end
        end
    end
    if map and chests and UnitGUID then
        local guid=UnitGUID("softinteract")
        local key=creature(guid)
        if not key and safe(guid) and UnitIsGameObject and UnitName then
            local object=UnitIsGameObject("softinteract")
            if safe(object) and object then
                key=namedChest(UnitName("softinteract"))
                if key then guid=guid or key end
            end
        end
        if key and key:sub(1,1)=="c" and not found[guid] then
            local _,x,y=coordinates(map,"softinteract")
            local old=liveMap==map and live[guid]
            if x then found[guid]={key=key,x=x,y=y}
            elseif old then found[guid]=old
            else found[guid]={key=key,x=px,y=py,approximate=true} end
        end
    end
    if map and mob then collectMobUnits(mobs,map,mob,mobName,px,py) end
    if reportsChanged(liveMobs,mobs) or (map~=liveMap and next(mobs)) then
        liveMobs=mobs
        F.lastX=nil
    end
    if map~=liveMap or reportsChanged(live,found) then
        if next(live) or next(found) then F.drawMap,F.worldMap=nil,nil end
        live,liveMap=found,map
    end
end

local function markLiveSpots(list,map,w,h)
    if map~=liveMap then return end
    for guid,report in pairs(live) do
        local name=data.chests[tonumber(report.key:sub(2))]
        local object=guid:match("^GameObject%-") and guid
        local match,distance,ambiguous
        for _,p in ipairs(list) do
            if (p.key==report.key or p.name==name or p.key=="c0") and not (object and p.liveObject and object~=p.liveObject) then
                local dx,dy=(p.x-report.x)*w,(p.y-report.y)*h
                local d=dx*dx+dy*dy
                if d<=18*18 then
                    if match and report.approximate then ambiguous=true end
                    if not distance or d<distance then match,distance=p,d end
                end
            end
        end
        if match and not ambiguous then
            match.live=true
            match.liveObject=object or match.liveObject
            if not report.approximate then
                match.x,match.y,match.approximate=report.x,report.y,nil
            end
        else
            list[#list+1]={key=report.key,name=name,x=report.x,y=report.y,live=true,liveObject=object,approximate=report.approximate}
        end
    end
end

local function candidates(map,s,w,h)
    local list, grids = {}, {c={}, m={}}
    local empty={}
    local function included(key)
        return key==s.mob and s.mobs or key:sub(1,1)=="c" and s.chests
    end
    -- A small yard-based grid merges nearby catalogue and personal points.
    -- Observed locations take priority, including manually marked chests.
    local function add(key,name,x,y,seen)
        local grid=grids[key:sub(1,1)]
        local gx,gy=math.floor(x*w/18),math.floor(y*h/18)
        for i=gx-1,gx+1 do
            local column=grid[i]
            if column then
                for j=gy-1,gy+1 do
                    for _,p in ipairs(column[j] or empty) do
                        local dx,dy=(p.x-x)*w,(p.y-y)*h
                        local sameType=key==p.key or key=="c0" or p.key=="c0" or name==p.name
                        local samePlace=(seen or p.seen) and dx*dx+dy*dy<18*18 or dx==0 and dy==0
                        if sameType and samePlace then
                            if seen and (not p.seen or seen>p.seen) then p.key,p.name,p.seen=key,name,seen end
                            return
                        end
                    end
                end
            end
        end
        local p={x=x,y=y,key=key,name=name,seen=seen}
        list[#list+1]=p
        grid[gx]=grid[gx] or {}
        local bucket=grid[gx][gy] or {}
        grid[gx][gy]=bucket
        bucket[#bucket+1]=p
    end
    for key,group in pairs(spots(map) or {}) do
        -- A mob can be pulled or looted away from its spawn. Personal loot
        -- coordinates must never replace or invent a mapped spawn.
        if key:sub(1,1)=="c" and included(key) then
            local name=keyName(map,key)
            for _,p in ipairs(group) do add(key,name,p[1]/10000,p[2]/10000,p[3]) end
        end
    end
    for key,ref in pairs(zoneRows(map)) do
        if included(key) then
            for xHex,yHex in ref.points:gmatch("(%x%x%x)(%x%x%x)") do
                add(key,ref.name,tonumber(xHex,16)/1000,tonumber(yHex,16)/1000)
            end
        end
    end
    if s.chests then markLiveSpots(list,map,w,h) end
    return list
end
local textures={c="Interface\\AddOns\\"..addonName.."\\Art\\FarmChest.tga",m="Interface\\Icons\\Ability_Tracking"}
local function pinEnter(pin)
    local p=pin.spot;if not p or not GameTooltip then return end
    GameTooltip:SetOwner(pin,"ANCHOR_LEFT");GameTooltip:AddLine(p.name)
    if p.live then
        local label=p.key:sub(1,1)=="m" and "Live mob location" or (p.approximate and "Detected nearby (approximate location)" or "Detected nearby")
        GameTooltip:AddLine(label,1,.86,.40)
    end
    if p.seen then GameTooltip:AddLine("Last seen here: "..date("%b %d, %H:%M",p.seen),.8,.8,.8)
    elseif not p.live then GameTooltip:AddLine(p.key:sub(1,1)=="m" and "Mapped mob spawn" or "Possible spawn",.8,.8,.8) end
    GameTooltip:AddLine(string.format("%.1f, %.1f",p.x*100,p.y*100),.85,.85,.85)
    GameTooltip:Show()
end
local function pinLeave(pin)
    if GameTooltip and GameTooltip:IsOwned(pin) then GameTooltip:Hide() end
end
local glowing={}
local function paintGlows()
    if not next(glowing) then return end
    local r,g,b=1,.76,.27
    if A.Option("glow") then r,g,b=A.RainbowColor(A.GlowPhase()) end
    local alpha=.5+.5*A.Option("glowBrightness")
    for pin in pairs(glowing) do pin.halo:SetVertexColor(r,g,b,alpha) end
end
local function displaySpot(pin,spot,size)
    local previous=pin.spot
    pin.spot=spot
    local active=spot and spot.live
    if active then
        if not pin.halo then
            pin.halo=pin:CreateTexture(nil,"OVERLAY")
            pin.halo:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
            pin.halo:SetBlendMode("ADD")
            pin.halo:SetPoint("CENTER")
        end
        pin.halo:SetSize(size,size)
        pin.halo:Show()
        glowing[pin]=true
    elseif glowing[pin] then
        pin.halo:Hide()
        glowing[pin]=nil
    end
    if spot and previous~=spot and GameTooltip and GameTooltip:IsOwned(pin) then pinEnter(pin) end
end
local function icon(pool,parent,i,level)
    local pin=pool[i]
    if not pin then
        pin=CreateFrame("Frame",nil,parent);pin:SetSize(13,13)
        pin.texture=pin:CreateTexture(nil,"ARTWORK");pin.texture:SetPoint("TOPLEFT",1,-1);pin.texture:SetPoint("BOTTOMRIGHT",-1,1)
        pin:EnableMouse(true)
        if pin.SetMouseClickEnabled then pin:SetMouseClickEnabled(false) end
        pin:SetScript("OnEnter",pinEnter);pin:SetScript("OnLeave",pinLeave)
        pin:SetScript("OnHide",pinLeave)
        pool[i]=pin
    elseif pin:GetParent()~=parent then
        pin:SetParent(parent)
    end
    if pin:GetFrameLevel()~=level then pin:SetFrameLevel(level) end
    return pin
end
local function hideFrom(pool,i)
    for j=i,#pool do
        local pin=pool[j]
        if pin.spot then displaySpot(pin,nil);pin:Hide() end
    end
end

local function paintWorldMap(self,s)
    local frame=WorldMapFrame
    local mob=s and s.mobs and s.mob
    local canvas=s and (s.chests or mob) and frame and frame:IsShown() and frame.GetCanvas and frame:GetCanvas()
    local map=canvas and frame:GetMapID()
    if not map then
        if self.worldList then hideFrom(self.worldIcons,1);self.worldList=nil end
        return
    end
    local hostMap=map
    local manager=frame.GetPinFrameLevelsManager and frame:GetPinFrameLevelsManager()
    local level=manager and manager:GetValidFrameLevel("PIN_FRAME_LEVEL_AREA_POI") or 0
    level=math.max(canvas:GetFrameLevel()+8,level)
    local stitched=OpenMapAPI and OpenMapAPI.IsStitched and OpenMapAPI.IsStitched() and OpenMapAPI
    if stitched then
        local top=stitched.ArtTopLevel and stitched.ArtTopLevel()
        if number(top) then level=math.max(level,top+2) end
        if stitched.GetView and stitched.MapAt and stitched.WorldFromMap and stitched.MapFromWorld then
            local u,v=stitched.GetView()
            if number(u) and number(v) then map=stitched.MapAt(u,v) or hostMap end
        end
    end
    local width,height=canvas:GetWidth(),canvas:GetHeight()
    local zoom=(frame:GetEffectiveScale() or 1)/(canvas:GetEffectiveScale() or 1)
    local rebuild=not self.worldList or self.worldMap~=map or self.worldDB~=A.db or self.worldMob~=mob or self.worldChests~=s.chests
    if rebuild then
        self.worldList={}
        if data.zones[map] or spots(map) or (map==liveMap and next(live)) then
            local w,h=zoneSize(map)
            -- Normalized positions can still be plotted if the client cannot give
            -- yard dimensions for the viewed zone. Merge only coinciding points.
            self.worldList=candidates(map,s,w or 180000,h or 180000)
        end
        self.worldMap,self.worldDB,self.worldMob,self.worldChests=map,A.db,mob,s.chests
    end
    local layout=rebuild or self.canvas~=canvas or self.canvasW~=width or self.canvasH~=height or self.canvasZoom~=zoom or self.worldLevel~=level or self.hostMap~=hostMap or self.stitched~=stitched
    local mobs=mob and map==liveMap and liveMobs
    if not layout and self.worldLiveMobs==mobs then return end
    self.worldLiveMobs=mobs
    self.canvas,self.canvasW,self.canvasH,self.canvasZoom=canvas,width,height,zoom
    self.worldLevel,self.hostMap,self.stitched=level,hostMap,stitched
    local shown=0
    local function place(p,pinLevel)
        local x,y=p.x,p.y
        if stitched and map~=hostMap then
            local u,v=stitched.WorldFromMap(map,x,y)
            x,y=nil,nil
            if number(u) and number(v) then x,y=stitched.MapFromWorld(hostMap,u,v) end
        end
        if number(x) and number(y) then
            shown=shown+1
            local pin=icon(self.worldIcons,canvas,shown,pinLevel)
            pin.texture:SetTexture(textures[p.key:sub(1,1)])
            pin:SetSize(16*zoom,16*zoom)
            displaySpot(pin,p,28*zoom)
            pin:ClearAllPoints()
            pin:SetPoint("CENTER",canvas,"TOPLEFT",x*width,-y*height)
            pin:Show()
        end
    end
    if layout then
        for _,p in ipairs(self.worldList) do place(p,level) end
        self.worldStaticCount=shown
    else shown=self.worldStaticCount end
    if mobs then for _,p in pairs(mobs) do place(p,level+1) end end
    hideFrom(self.worldIcons,shown+1)
end
local outdoorRadius={233.333,200,166.667,133.333,100,66.667}
local indoorRadius={150,120,90,60,40,25}
local function viewRadius()
    local r=C_Minimap and C_Minimap.GetViewRadius and C_Minimap.GetViewRadius()
    if number(r) and r>0 then return r end
    local zoom=Minimap:GetZoom()
    if number(zoom) then
        local outsideZoom=GetCVar and tonumber(GetCVar("minimapZoom"))
        local indoor=outsideZoom and outsideZoom~=zoom
        return (indoor and indoorRadius or outdoorRadius)[zoom+1]
    end
end
function F:Paint()
    local s=self:Settings()
    local map,px,py=position()
    local mob=s and s.mobs and s.mob
    local trackingMap=s and (s.chests or mob) and map or nil
    if self.liveDirty or trackingMap~=liveMap or mob~=self.liveMob or (trackingMap and GetTime()>=(self.nextLiveCheck or 0)) then
        local mobName=trackingMap and mob and (s.mobName or keyName(trackingMap,mob))
        readLive(trackingMap,px,py,s and s.chests,mob,mobName)
        self.liveMob=mob
        self.liveDirty=nil
        self.nextLiveCheck=GetTime()+(mob and 1 or 2)
    end
    paintWorldMap(self,s)
    if not s or not map or not Minimap or not Minimap:IsShown() or not (s.chests or s.mobs and s.mob) then
        hideFrom(self.icons,1);self.lastX=nil;return
    end
    local w,h=zoneSize(map)
    local radius=viewRadius()
    if not w or not radius then hideFrom(self.icons,1);self.lastX=nil;return end
    local rotation=GetCVar and GetCVar("rotateMinimap")=="1"
    local facing=rotation and GetPlayerFacing and GetPlayerFacing() or 0
    if not number(facing) then hideFrom(self.icons,1);self.lastX=nil;return end
    local mw,mh=Minimap:GetWidth()/2,Minimap:GetHeight()/2
    if mw<=0 or mh<=0 then hideFrom(self.icons,1);self.lastX=nil;return end
    local left,right,top,bottom=0,0,0,0
    if Minimap.GetHitRectInsets then left,right,top,bottom=Minimap:GetHitRectInsets() end
    -- Keep the entire marker inside the visible terrain, including cropped skins.
    local function edge(half,inset) return half-math.max(0,inset or 0)-9 end
    left,right,top,bottom=edge(mw,left),edge(mw,right),edge(mh,top),edge(mh,bottom)
    local square=GetMinimapShape and GetMinimapShape()=="SQUARE" or false
    local level=Minimap:GetFrameLevel()+16
    if self.drawMap~=map or self.drawDB~=A.db or self.drawChests~=s.chests or self.drawMob~=(s.mobs and s.mob) or self.drawWidth~=w or self.drawHeight~=h then
        self.drawDB,self.drawWidth,self.drawHeight=A.db,w,h
        self.list=candidates(map,s,w,h)
        self.drawMap,self.drawChests,self.drawMob=map,s.chests,s.mobs and s.mob
    elseif self.lastX==px and self.lastY==py and self.facing==facing and self.radius==radius and self.mw==mw and self.mh==mh
        and self.left==left and self.right==right and self.top==top and self.bottom==bottom and self.square==square and self.miniLevel==level and self.miniFrame==Minimap then return end
    self.lastX,self.lastY,self.facing,self.radius,self.mw,self.mh=px,py,facing,radius,mw,mh
    self.left,self.right,self.top,self.bottom,self.miniLevel,self.miniFrame=left,right,top,bottom,level,Minimap
    self.square=square
    local cos,sin=math.cos(facing),math.sin(facing)
    local nearby,closestChest={},nil
    local function consider(p)
        -- A player-position estimate can be useful on the zone map, but would
        -- put a chest icon under the minimap arrow without locating the chest.
        if not p.approximate then
            local dx,dy=(p.x-px)*w,(py-p.y)*h
            local x,y=(dx*cos+dy*sin)*mw/radius,(dy*cos-dx*sin)*mh/radius
            local ex,ey=x<0 and left or right,y<0 and bottom or top
            if ex>0 and ey>0 and math.abs(x)<=ex and math.abs(y)<=ey and (square or (x/ex)^2+(y/ey)^2<=1) then
                p.dx,p.dy,p.distance=x,y,dx*dx+dy*dy
                nearby[#nearby+1]=p
                if p.key:sub(1,1)=="c" and (not closestChest or p.distance<closestChest.distance) then closestChest=p end
            end
        end
    end
    for _,p in ipairs(self.list) do consider(p) end
    if mob and map==liveMap then for _,p in pairs(liveMobs) do consider(p) end end
    if #nearby>40 then table.sort(nearby,function(a,b)
        if a.live~=b.live then return a.live==true end
        if a==closestChest or b==closestChest then return a~=b and a==closestChest end
        return a.distance<b.distance
    end) end
    local n=math.min(#nearby,40)
    for i=1,n do
        local p=nearby[i]
        local pin=icon(self.icons,Minimap,i,p.live and level+1 or level)
        pin:SetSize(16,16)
        displaySpot(pin,p,28)
        pin.texture:SetTexture(textures[p.key:sub(1,1)])
        pin:ClearAllPoints();pin:SetPoint("CENTER",Minimap,"CENTER",p.dx,p.dy);pin:Show()
    end
    hideFrom(self.icons,n+1)
end
local liveEvents={"VIGNETTES_UPDATED","VIGNETTE_MINIMAP_UPDATED","PLAYER_ENTERING_WORLD"}
local chestEvents={"PLAYER_SOFT_INTERACT_CHANGED"}
local mobEvents={"PLAYER_TARGET_CHANGED","UPDATE_MOUSEOVER_UNIT","NAME_PLATE_UNIT_ADDED","NAME_PLATE_UNIT_REMOVED"}
local function listenFor(frame,events,enabled)
    for _,event in ipairs(events) do
        if enabled then pcall(frame.RegisterEvent,frame,event) else pcall(frame.UnregisterEvent,frame,event) end
    end
end
function F:Sync()
    local s=self:Settings()
    local active=A.GoldSession.data and A.GoldSession.data.running
    local draw=s and (s.chests or (s.mobs and s.mob))
    local listen=s and (active or s.chests or s.mobs)
    if not self.driver and not listen then return end
    if not self.driver then
        self.driver=CreateFrame("Frame")
        self.driver:SetScript("OnEvent",function(_,event)
            if event=="LOOT_READY" or event=="LOOT_OPENED" then F:Observe()
            else F.liveDirty=true end
        end)
    end
    local d=self.driver
    if listen then d:RegisterEvent("LOOT_READY");d:RegisterEvent("LOOT_OPENED") else d:UnregisterAllEvents() end
    local track=not not draw
    if track~=self.trackLive then
        listenFor(d,liveEvents,track)
        self.trackLive,self.liveDirty=track,true
    end
    local trackChests=not not (s and s.chests)
    if self.trackChests~=trackChests then
        listenFor(d,chestEvents,trackChests)
        self.trackChests,self.liveDirty=trackChests,true
    end
    local trackMob=not not (s and s.mobs and s.mob)
    if self.trackMob~=trackMob then
        listenFor(d,mobEvents,trackMob)
        self.trackMob,self.liveDirty=trackMob,true
    end
    if draw then
        self:Paint()
        paintGlows()
        d:SetScript("OnUpdate",function(_,dt)
            F.elapsed=(F.elapsed or 0)+dt
            if F.elapsed>=.20 then F.elapsed=0;F:Paint() end
            if next(glowing) then
                F.glowElapsed=(F.glowElapsed or 0)+dt
                if F.glowElapsed>=.05 then F.glowElapsed=0;paintGlows() end
            end
        end)
    else
        readLive(nil)
        d:SetScript("OnUpdate",nil);hideFrom(self.icons,1);self.lastX=nil
        paintWorldMap(self,false)
    end
end
function F:MobChoices(query)
    local map=position()
    local results,seen={},{}
    query=(query or ""):lower()
    local function add(key,name)
        if key:sub(1,1)=="m" and not seen[key] and (name:lower():find(query,1,true) or key:sub(2)==query) then
            results[#results+1]={key=key,name=name};seen[key]=true
        end
    end
    if map then
        for key in pairs(spots(map) or {}) do add(key,keyName(map,key)) end
        for key,ref in pairs(zoneRows(map)) do add(key,ref.name) end
    end
    table.sort(results,function(a,b) if a.name==b.name then return a.key<b.key end return a.name<b.name end)
    return results
end
F.TargetMob=targetMob
