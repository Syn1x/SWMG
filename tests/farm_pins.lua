local T=...
local A,S,F=T.A,T.A.GoldSession,T.A.FarmPins
local function fixture(run)
    T.reset()
    local names={"C_Map","C_Minimap","Minimap","IsInInstance","UnitGUID","UnitName","UnitCanAttack",
        "GetNumLootItems","GetLootSourceInfo","GetCVar","GetPlayerFacing","MouseIsOver","CreateVector2D","WorldMapFrame","OpenMapAPI",
        "C_VignetteInfo","UnitIsGameObject","issecretvalue","GetMinimapShape","C_NamePlate","UnitPosition","UnitIsDeadOrGhost"}
    local old={};for _,k in ipairs(names) do old[k]=_G[k] end
    WorldMapFrame,OpenMapAPI,C_VignetteInfo,UnitIsGameObject=nil,nil,nil,nil
    GetMinimapShape=nil
    C_NamePlate,UnitPosition,UnitIsDeadOrGhost=nil,nil,nil
    local oldZone=A.FarmPinData.zones[98999]
    local state=A.FeatureState()
    local oldSession,oldPins,oldSpots,login=state.goldSession,state.farmPins,A.db.farmSpots,A.walletLoggedIn
    state.goldSession,state.farmPins,A.db.farmSpots=nil,nil,nil
    A.walletLoggedIn=true
    local p={map=1429,x=.398,y=.791,ids={},target="Creature-0-0-0-0-40-00001",name="Kobold Miner",facing=0}
    C_Map={GetBestMapForUnit=function()return p.map end,GetMapWorldSize=function()return 4000,3000 end,
        GetPlayerMapPosition=function()return {GetXY=function()return p.x,p.y end} end}
    C_Minimap={GetViewRadius=function()return 100 end}
    Minimap=T.widget();Minimap.GetWidth=function()return 200 end;Minimap.GetHeight=Minimap.GetWidth;Minimap:Show()
    IsInInstance=function()return p.instance or false end
    UnitGUID=function(unit)if unit=="target" then return p.target end return "Player-Test" end
    UnitName=function()return p.name end
    UnitCanAttack=function()return p.attack~=false end
    GetNumLootItems=function()return #p.ids end
    GetLootSourceInfo=function(i)return p.ids[i],1 end
    GetCVar=function(v)return v=="rotateMinimap" and (p.rotate and "1" or "0") or "0" end
    GetPlayerFacing=function()return p.facing end
    F.drawMap,F.sizeMap,F.icons=nil,nil,{}
    S:Login();S:Toggle()
    local ok,err=xpcall(function()run(p,state,S.frame)end,debug.traceback)
    if S.frame.pinMenu then S.frame.pinMenu:Hide() end
    A.FarmPinData.zones[98999]=oldZone;F.zone=nil
    for _,k in ipairs(names) do _G[k]=old[k] end
    state.goldSession,state.farmPins,A.db.farmSpots=oldSession,oldPins,oldSpots
    A.walletLoggedIn=login;S:Login()
    F.drawMap,F.sizeMap,F.icons=nil,nil,{}
    T.check(ok,err)
end

T.test("SW Farm has a single minimap menu with independent checks and a searchable zone mob picker",function()
    fixture(function(p,state,frame)
        T.eq(frame.pinMenuButton.point[2],frame.historyToggle)
        frame.pinMenuButton.scripts.OnClick()
        local menu=frame.pinMenu;T.check(menu:IsShown())
        local settings=F:Settings()
        T.check(not settings.chests and not settings.mobs)
        menu.chests.scripts.OnClick();T.check(settings.chests and not settings.mobs)
        T.check(menu:IsShown() and not S.data.historyOpen)
        local first=menu.rows[1].choice.key
        menu.nextPage.scripts.OnClick();T.check(menu.rows[1].choice.key~=first)
        menu.previous.scripts.OnClick();T.eq(menu.rows[1].choice.key,first)
        menu.search:SetText("kobold miner");menu.search.scripts.OnTextChanged()
        T.eq(menu.rows[1].choice.key,"m40");T.eq(menu.rows[2].choice,nil)
        menu.rows[1].scripts.OnClick(menu.rows[1]);T.eq(settings.mob,"m40")
        T.check(settings.chests and settings.mobs)
        T.check(F.icons[1] and F.icons[1]:IsShown())
        menu.chests.scripts.OnClick();T.check(settings.mobs and not settings.chests)
        menu.mobs.scripts.OnClick();T.check(not settings.mobs and not F.icons[1]:IsShown())
        T.eq(F.driver.scripts.OnUpdate,nil)
        menu.mobs.scripts.OnClick();T.eq(settings.mob,"m40")
        p.target="Creature-0-0-0-0-278999-ABC";p.name="Forever test mob"
        menu.useTarget.scripts.OnClick();T.eq(settings.mob,"m278999");T.eq(settings.mobName,p.name)
        p.attack=false;menu.scripts.OnEvent(menu,"PLAYER_TARGET_CHANGED");T.eq(menu.useTarget.enabled,false)
        frame.pinMenuButton.scripts.OnClick();T.check(not menu:IsShown())
        frame.pinMenuButton.scripts.OnClick();frame:Hide();T.check(not menu:IsShown())
    end)
end)

T.test("Farm discoveries identify outdoor loot sources, deduplicate, and survive session clear and save round trip",function()
    fixture(function(p,state)
        p.map=98999
        p.ids={p.target}
        F:Observe();T.eq(A.db.farmSpots,nil)
        S:Start();F:Observe();F:Observe()
        local zone=A.db.farmSpots[p.map]
        T.eq(#zone.m40,1);T.eq(zone.m40.name,"Kobold Miner")
        p.x=p.x+.0003;p.ids={"GameObject-0-0-0-0-2843-AAAA"}
        F:Observe();T.eq(#zone.c2843,1)
        p.ids={"GameObject-0-0-0-0-99999-AAAA","Creature-0-0-0-0-8222-AAAA"}
        F:Observe();T.eq(zone.m8222,nil);T.eq(zone.c99999,nil)
        p.ids={"Item-0-0-0-0-2843-AAAA"};F:Observe();T.eq(#zone.c2843,1)
        p.x=.7;p.ids={p.target,"Creature-0-0-0-0-8222-AAAA"};F:Observe()
        T.eq(#zone.m40,2);T.eq(zone.m8222,nil)
        p.instance=true;T.check(not F:MarkChest());F:Observe();T.eq(zone.c0,nil)
        p.instance=false;p.x=0;T.check(not F:MarkChest())
        p.x=.4;T.check(F:MarkChest());T.eq(#zone.c0,1)
        local s=F:Settings();s.mob,s.mobName,s.mobs="m40", "Kobold Miner", true
        S:Clear();T.eq(#zone.m40,2);T.eq(F:Settings().mob,"m40")
        local restored=A.DecodeSavedData(A.EncodeSavedData({farmSpots=A.db.farmSpots,features={one=state}}))
        T.eq(restored.features.one.farmPins.mob,"m40");T.eq(#restored.farmSpots[p.map].m40,2)
        T.eq(F:MobChoices("kobold")[1].key,"m40")
    end)
end)

T.test("Personal chest pins follow minimap zoom, rotation and zone boundaries without Questie",function()
    fixture(function(p,state,frame)
        p.map=98999;p.x,p.y=.5,.5
        -- Exercise the classic fallback for maps without a direct size API.
        CreateVector2D=function(x,y)return {x=x,y=y}end
        C_Map.GetMapWorldSize=nil
        C_Map.GetWorldPosFromMapPos=function(_,v)
            return 1,{GetXY=function()return 1000-v.y*3000,2000-v.x*4000 end}
        end
        frame.pinMenuButton.scripts.OnClick()
        local menu=frame.pinMenu;menu.mark.scripts.OnClick()
        T.eq(menu.mark:GetText(),"Chest saved");T.check(F:Settings().chests)
        T.eq(F.icons[1].spot.key,"c0");T.check(F.icons[1].spot.seen)
        p.x=.49;F:Paint();T.near(F.icons[1].spot.dx,40);T.near(F.icons[1].spot.dy,0)
        p.rotate,p.facing=true,math.pi/2;F:Paint();T.near(F.icons[1].spot.dx,0);T.near(F.icons[1].spot.dy,-40)
        C_Minimap.GetViewRadius=function()return 200 end
        F:Paint();T.near(F.icons[1].spot.dy,-20)
        p.x=.3;F:Paint();T.check(not F.icons[1]:IsShown());T.eq(F.icons[1].spot,nil)
        p.x=.5;p.map=98998;F:Paint();T.check(not F.icons[1]:IsShown())
        p.map=98999;F:Paint();T.check(F.icons[1]:IsShown())
        p.instance=true;F:Paint();T.check(not F.icons[1]:IsShown())
    end)
end)

T.test("Outdoor subzones use parent-zone coordinates and fall back to personal spots on unmapped zones",function()
    fixture(function(p)
        p.map=98001
        C_Map.GetMapInfo=function(id)return {parentMapID=id==98001 and 1429 or 0} end
        C_Map.GetPlayerMapPosition=function(id)
            if id==1429 then return {GetXY=function()return .398,.791 end} end
            return {GetXY=function()return .1,.2 end}
        end
        T.eq(F:MobChoices("kobold miner")[1].key,"m40")
        T.check(F:MarkChest());T.eq(A.db.farmSpots[1429].c0[1][1],3980)
        p.map=98002
        F:MarkChest();T.eq(A.db.farmSpots[p.map].c0[1][1],1000)
    end)
end)

T.test("Eastern Plaguelands chest pins populate both maps on first visit without a running farm or observations",function()
    fixture(function(p,state,frame)
        p.map,p.x,p.y=1423,.82,.60
        local viewed=1423
        local canvas=T.widget()
        canvas.GetWidth=function()return 1000 end
        canvas.GetHeight=function()return 700 end
        local scale=1
        canvas.GetEffectiveScale=function()return scale end
        WorldMapFrame=T.widget()
        WorldMapFrame.GetMapID=function()return viewed end
        WorldMapFrame.GetCanvas=function()return canvas end
        WorldMapFrame.GetEffectiveScale=function()return 1 end
        WorldMapFrame:Show()
        frame.pinMenuButton.scripts.OnClick()
        frame.pinMenu.chests.scripts.OnClick()

        T.eq(frame.pinMenu.chests.caption:GetText(),"Chest spots (35 mapped)")
        local kinds={}
        for _,spot in ipairs(F.worldList) do kinds[spot.name]=(kinds[spot.name] or 0)+1 end
        T.eq(kinds["Solid Chest"],25);T.eq(kinds["Scarlet Footlocker"],10)
        T.eq(#F.worldList,35)
        for i,spot in ipairs(F.worldList) do
            local pin=F.worldIcons[i]
            T.check(pin:IsShown() and not spot.seen)
            T.eq(pin:GetParent(),canvas)
            T.near(pin.point[4],spot.x*1000);T.near(pin.point[5],-spot.y*700)
        end
        for _,pin in ipairs(F.icons) do T.check(not pin:IsShown()) end
        T.eq(A.db.farmSpots,nil);T.check(not S.data.running)

        p.x,p.y=.337,.400
        F:Paint()
        local found=false
        for _,pin in ipairs(F.icons) do
            if pin:IsShown() and pin.spot.name=="Solid Chest" and math.abs(pin.spot.dx)<.001 and math.abs(pin.spot.dy)<.001 then
                found=true
            end
        end
        T.check(found)
        local original=F.worldList
        scale=2;F:Paint();T.eq(F.worldList,original);T.eq(F.canvasZoom,.5)
        p.map=nil;p.instance=true;F:Paint()
        T.eq(#F.worldList,35);T.check(F.worldIcons[1]:IsShown())
        viewed=2548;F:Paint();T.eq(#F.worldList,5)
        viewed=2521;F:Paint();T.check(#F.worldList>=30);T.eq(F.worldList[1].name,"Dented Chest")
        viewed=98999;F:Paint();T.eq(#F.worldList,0);T.check(not F.worldIcons[1]:IsShown())
        viewed=1423;F:Paint();T.eq(#F.worldList,35)
        frame.pinMenu.chests.scripts.OnClick()
        T.eq(F.worldList,nil);T.check(not F.worldIcons[1]:IsShown())
        T.eq(F.driver.scripts.OnUpdate,nil);T.eq(A.db.farmSpots,nil)
    end)
end)

T.test("Plaguewood chest appears only inside the cropped minimap with a usable scale",function()
    fixture(function(p)
        p.map,p.x,p.y=1423,.226,.29
        Minimap.GetHitRectInsets=function()return 0,0,28,28 end
        Minimap:SetFrameLevel(30)
        F:Settings().chests=true;F:Sync()
        for _,pin in ipairs(F.icons) do T.check(not pin:IsShown()) end
        p.y=.255;F:Paint()
        for _,pin in ipairs(F.icons) do T.check(not pin:IsShown()) end
        Minimap.GetHitRectInsets=function()return 0,0,15,15 end
        F:Paint()
        local pin=F.icons[1]
        T.check(pin:IsShown());T.eq(pin.spot.name,"Solid Chest")
        T.near(pin.spot.x,.226);T.near(pin.spot.y,.232);T.near(pin.point[5],69)
        T.check(pin:GetFrameLevel()>Minimap:GetFrameLevel()+10)
        local art
        pin.texture.SetTexture=function(_,v)art=v end
        C_Map.GetMapWorldSize=nil;F.sizeMap=nil;F:Paint()
        T.check(not pin:IsShown())
        p.y=.233;C_Map.GetMapWorldSize=function()return 4000,3000 end
        F:Paint();T.check(pin:IsShown());T.near(pin.point[5],3)
        T.eq(art,"Interface\\AddOns\\SWMG\\Art\\FarmChest.tga")
        C_Minimap.GetViewRadius=function()return 0 end
        F:Paint();T.check(not pin:IsShown())
        T.eq(A.db.farmSpots,nil)
    end)
end)

T.test("Chest and mob pins respect zoom, rotation and the minimap skin's actual corners",function()
    fixture(function(p)
        p.map,p.x,p.y=98999,.5,.5
        A.FarmPinData.zones[p.map]="m40\tKobold Miner\t1e020d"
        A.db.farmSpots={[p.map]={c2843={{5200,4750,123}}}}
        local settings=F:Settings()
        settings.chests,settings.mobs,settings.mob=true,true,"m40"
        F:Sync()
        for _,pin in ipairs(F.icons) do T.check(not pin:IsShown()) end
        GetMinimapShape=function()return "SQUARE" end
        F:Paint()
        local function checkOffsets(sign)
            local coords={}
            for _,pin in ipairs(F.icons) do
                if pin:IsShown() then coords[pin.spot.key]=pin.point end
            end
            T.near(coords.c2843[4],80*sign);T.near(coords.c2843[5],75*sign)
            T.near(coords.m40[4],-80*sign);T.near(coords.m40[5],-75*sign)
        end
        checkOffsets(1)
        p.rotate,p.facing=true,math.pi;F:Paint();checkOffsets(-1)
        C_Minimap.GetViewRadius=function()return 60 end;F:Paint()
        for _,pin in ipairs(F.icons) do T.check(not pin:IsShown());T.eq(pin.spot,nil) end
        C_Minimap.GetViewRadius=function()return 100 end;F:Paint();checkOffsets(-1)
    end)
end)

T.test("OpenMap projects Plaguewood chest pins onto its host canvas above stitched terrain",function()
    fixture(function(p)
        p.map,p.x,p.y=1423,.226,.232
        local canvas=T.widget()
        canvas.GetWidth=function()return 1000 end;canvas.GetHeight=function()return 700 end
        local host,artTop=1415,2200
        WorldMapFrame=T.widget();WorldMapFrame:Show()
        WorldMapFrame.GetCanvas=function()return canvas end
        WorldMapFrame.GetMapID=function()return host end
        WorldMapFrame.GetPinFrameLevelsManager=function()return {GetValidFrameLevel=function()return 2100 end} end
        OpenMapAPI={IsStitched=function()return true end,GetView=function()return .4,.7,2 end,
            MapAt=function()return 1423 end,ArtTopLevel=function()return artTop end,
            WorldFromMap=function(id,x,y)T.eq(id,1423);return x*.05+.2,y*.05+.3 end,
            MapFromWorld=function(id,u,v)T.eq(id,1415);return u,v end}
        F:Settings().chests=true;F:Sync()
        T.eq(#F.worldList,35)
        local index
        for i,point in ipairs(F.worldList) do if point.x==.226 and point.y==.232 then index=i end end
        T.check(index);local pin=F.worldIcons[index]
        T.check(pin:IsShown());T.eq(pin:GetFrameLevel(),2202)
        T.near(pin.point[4],(.226*.05+.2)*1000);T.near(pin.point[5],-(.232*.05+.3)*700)
        local art
        pin.texture.SetTexture=function(_,v)art=v end
        artTop=2300;F:Paint();T.eq(pin:GetFrameLevel(),2302);T.eq(art,"Interface\\AddOns\\SWMG\\Art\\FarmChest.tga")
        host=1423;OpenMapAPI=nil;F:Paint()
        T.eq(pin:GetFrameLevel(),2100);T.near(pin.point[4],226);T.near(pin.point[5],-.232*700)
    end)
end)

local function mapWindow(p)
    local canvas=T.widget()
    WorldMapFrame=T.widget()
    WorldMapFrame.GetMapID=function()return p.viewed or p.map end
    WorldMapFrame.GetCanvas=function()return canvas end
    WorldMapFrame:Show()
end

local function livePins(pool)
    local count,found=0,nil
    for _,pin in ipairs(pool) do
        if pin.halo and pin.halo:IsShown() then
            T.check(pin:IsShown() and pin.spot and pin.spot.live)
            count=count+1
            found=pin
        end
    end
    return count,found
end

T.test("Selected mob spawn pins use individual catalogue locations on both maps, including with chests disabled",function()
    fixture(function(p,state,frame)
        p.map,p.x,p.y=98999,.5,.5
        A.FarmPinData.zones[p.map]="m40\tKobold Miner\t1f41f41f61f4\nm41\tAnother mob\t1f41ff"
        A.db.farmSpots={[p.map]={m40={{5010,5000,123},{5150,5000,123},name="Kobold Miner"}}}
        mapWindow(p)
        frame.pinMenuButton.scripts.OnClick()
        local menu=frame.pinMenu
        menu.search:SetText("Kobold");menu.search.scripts.OnTextChanged()
        menu.rows[1].scripts.OnClick(menu.rows[1])
        T.eq(menu.mobs.caption:GetText(),"Mob spawns (2 mapped)")
        T.eq(#F.worldList,2);T.eq(#F.list,2)
        for i,pin in ipairs(F.worldIcons) do
            if i<=2 then
                T.check(pin:IsShown());T.eq(pin.spot.key,"m40")
                T.near(pin.spot.x,i==1 and .5 or .502)
                T.eq(pin.spot.seen,nil);T.check(not pin.spot.live)
            else T.check(not pin:IsShown()) end
        end
        local s=F:Settings()
        s.mob,s.mobName="m41","Another mob";F:Sync()
        T.eq(#F.worldList,1);T.eq(F.worldIcons[1].spot.key,"m41");T.check(not F.worldIcons[2]:IsShown())
        p.x=.7;F:Paint();T.check(not F.icons[1]:IsShown());T.check(F.worldIcons[1]:IsShown())
        s.mobs=false;F:Sync();T.check(not F.worldIcons[1]:IsShown())
    end)
end)

T.test("Eastern Plaguelands Plaguehound spawns work on first visit without a live mob or an external database",function()
    fixture(function(p)
        p.map,p.x,p.y=1423,.401,.527
        mapWindow(p)
        local s=F:Settings();s.mobs,s.mob,s.mobName=true,"m8597","Plaguehound";F:Sync()
        T.eq(#F.worldList,F:KnownMobCount(s.mob));T.eq(#F.worldList,34)
        local atSpawn=false
        for _,pin in ipairs(F.icons) do
            if pin:IsShown() then
                T.eq(pin.spot.key,"m8597")
                if math.abs(pin.point[4])+math.abs(pin.point[5])<.001 then atSpawn=true end
            end
        end
        T.check(atSpawn);T.eq(livePins(F.worldIcons),0);T.eq(A.db.farmSpots,nil)
    end)
end)

T.test("Live mob pins follow distinct living individuals while patrols and corpse positions leave spawn coordinates intact",function()
    fixture(function(p)
        p.map,p.x,p.y=98999,.5,.5
        A.FarmPinData.zones[p.map]="m40\tKobold Miner\t1f41f4"
        mapWindow(p)
        local guid1,guid2="Creature-0-0-0-0-40-1","Creature-0-0-0-0-40-2"
        local dead,blocked=false,false
        UnitGUID=function(unit)
            if unit=="target" or unit=="nameplate1" then return guid1 end
            if unit=="nameplate2" then return guid2 end
        end
        C_NamePlate={GetNamePlates=function()return {{namePlateUnitToken="nameplate1"},{namePlateUnitToken="nameplate2"}} end}
        UnitIsDeadOrGhost=function(unit)return dead and unit~="nameplate2" end
        local west=1980
        UnitPosition=function(unit)
            if unit=="player" then return 1000,2000,0,0 end
            if blocked then error("position unavailable") end
            if unit=="nameplate2" then return 1010,1990,0,0 end
            return 1000,west,0,0
        end
        local s=F:Settings();s.mobs,s.mob,s.mobName=true,"m40","Kobold Miner";F:Sync()
        T.eq(livePins(F.worldIcons),2);T.eq(livePins(F.icons),2);T.eq(#F.worldList,1)
        local fixed=F.worldList;T.near(fixed[1].x,.5);T.check(not fixed[1].live)
        west=1800;T.advance(1.1);F:Paint()
        T.eq(livePins(F.worldIcons),2);T.eq(livePins(F.icons),1)
        T.eq(F.worldList,fixed);T.near(fixed[1].x,.5)
        dead=true;T.advance(1.1);F:Paint();T.eq(livePins(F.worldIcons),1)
        blocked=true;T.advance(1.1);F:Paint();T.eq(livePins(F.worldIcons),0)
        T.eq(livePins(F.icons),0);T.eq(A.db.farmSpots,nil)
        T.check(F.worldIcons[1]:IsShown());T.eq(F.worldIcons[1].spot,fixed[1])
    end)
end)

T.test("A live mob vignette is filtered by NPC ID and clears independently of the chest layer",function()
    fixture(function(p)
        p.map,p.x,p.y=98999,.5,.5;mapWindow(p)
        local ids={"selected","other","chest"}
        local infos={selected={objectGUID="Creature-0-0-0-0-40-1",onMinimap=true},
            other={objectGUID="Creature-0-0-0-0-41-1",onMinimap=true},
            chest={objectGUID="GameObject-0-0-0-0-2843-1",onMinimap=true}}
        C_VignetteInfo={GetVignettes=function()return ids end,GetVignetteInfo=function(id)return infos[id] end,
            GetVignettePosition=function()return {GetXY=function()return .51,.5 end} end}
        local s=F:Settings();s.mobs,s.mob,s.mobName,s.chests=true,"m40","Kobold Miner",true;F:Sync()
        T.eq(livePins(F.icons),2);T.eq(livePins(F.worldIcons),2)
        s.chests=false;F:Sync()
        local n,pin=livePins(F.worldIcons);T.eq(n,1);T.eq(pin.spot.name,"Kobold Miner")
        infos.selected.onMinimap=false;T.advance(1.1);F:Paint()
        T.eq(livePins(F.icons),0);T.eq(livePins(F.worldIcons),0)
        s.chests,s.mobs=true,false;F:Sync()
        n,pin=livePins(F.icons);T.eq(n,1);T.eq(pin.spot.key,"c2843")
    end)
end)

T.test("Live chest signals light both maps while stationary, animate and clear without changing saved spots",function()
    fixture(function(p)
        p.map,p.x,p.y=1423,.226,.232
        mapWindow(p)
        local pos={GetXY=function()return .226,.232 end}
        local guid="GameObject-0-0-0-0-2850-1"
        local soft,markers=nil,{}
        local info={objectGUID=guid,onMinimap=true}
        C_VignetteInfo={GetVignettes=function()return markers end,GetVignetteInfo=function()return info end,
            GetVignettePosition=function(_,id)T.eq(id,1423);return pos end}
        UnitGUID=function(unit)if unit=="softinteract" then return soft end end
        local function refresh(event)
            F.driver.scripts.OnEvent(F.driver,event)
            F.driver.scripts.OnUpdate(F.driver,.21)
        end
        F:Settings().chests=true;F:Sync()
        T.eq(livePins(F.icons),0);T.eq(livePins(F.worldIcons),0)
        markers={"marker"};refresh("VIGNETTES_UPDATED")
        local n,mini=livePins(F.icons);T.eq(n,1)
        local worldCount,world=livePins(F.worldIcons);T.eq(worldCount,1)
        T.near(world.spot.x,.226);T.near(mini.spot.y,.232);T.eq(#F.worldList,35)
        local color,secondColor
        mini.halo.SetVertexColor=function(_,r,g,b)color=r+2*g+3*b end
        world.halo.SetVertexColor=function(_,r,g,b)secondColor=r+2*g+3*b end
        A.options.glow=true
        F.driver.scripts.OnUpdate(F.driver,.06)
        local initial=color;T.check(initial);T.eq(initial,secondColor)
        T.advance(.4);F.driver.scripts.OnUpdate(F.driver,.06)
        T.check(color~=initial);T.eq(color,secondColor)
        soft=guid;refresh("PLAYER_SOFT_INTERACT_CHANGED")
        T.eq(livePins(F.icons),1)
        info.onMinimap=false;refresh("VIGNETTE_MINIMAP_UPDATED")
        T.eq(livePins(F.worldIcons),1)
        soft=nil;refresh("PLAYER_SOFT_INTERACT_CHANGED")
        T.eq(livePins(F.icons),0);T.eq(livePins(F.worldIcons),0)
        T.eq(#F.worldList,35);T.eq(A.db.farmSpots,nil)
        info.onMinimap=true;info.objectGUID="Creature-0-0-0-0-2850-1";refresh("VIGNETTES_UPDATED")
        T.eq(livePins(F.worldIcons),0)
        info.objectGUID=guid;refresh("VIGNETTES_UPDATED")
        p.viewed=2548;F:Paint();T.eq(livePins(F.worldIcons),0);T.eq(livePins(F.icons),1)
        F:Settings().chests=false;F:Sync()
        T.eq(livePins(F.icons),0);T.eq(livePins(F.worldIcons),0)
    end)
end)

T.test("An unlocated chest stays on the zone map until a precise minimap position is available",function()
    fixture(function(p)
        p.map,p.x,p.y=98999,.5,.5
        mapWindow(p)
        local token="GameObject-0-0-0-0-2843-2"
        local secret={}
        issecretvalue=function(v)return v==secret end
        UnitGUID=function(unit)if unit=="softinteract" then return token end end
        local exact
        C_Map.GetPlayerMapPosition=function(_,unit)
            if unit=="player" then return {GetXY=function()return p.x,p.y end} end
            if exact then return {GetXY=function()return .503,.5 end} end
        end
        F:Settings().chests=true;F:Sync()
        local n,pin=livePins(F.worldIcons);T.eq(n,1);T.check(pin.spot.approximate)
        T.eq(livePins(F.icons),0);T.eq(#F.worldList,1)
        p.x=.501
        T.advance(2.1);F:Paint();T.near(pin.spot.x,.5)
        exact=true;T.advance(2.1);F:Paint()
        local count,mini=livePins(F.icons)
        T.eq(count,1);T.near(mini.point[4],8);T.near(mini.point[5],0)
        token=secret
        T.advance(2.1);F:Paint()
        T.eq(livePins(F.icons),0);T.eq(livePins(F.worldIcons),0);T.eq(#F.worldList,0)
        token=nil;UnitIsGameObject=function()return true end;UnitName=function()return "Battered Chest" end
        T.advance(2.1);F:Paint();T.eq(livePins(F.icons),1)
        p.instance=true;F:Paint()
        T.eq(livePins(F.icons),0);T.eq(livePins(F.worldIcons),0);T.eq(A.db.farmSpots,nil)
    end)
end)

T.test("A detected chest uses its reported position on either side of the minimap boundary",function()
    fixture(function(p)
        p.map,p.x,p.y=98999,.5,.5
        A.db.farmSpots={[p.map]={c2843={{5250,5000,123}}}}
        mapWindow(p)
        local reportedX=.521
        C_VignetteInfo={GetVignettes=function()return {"marker"} end,
            GetVignetteInfo=function()return {objectGUID="GameObject-0-0-0-0-2843-ABC",onMinimap=true} end,
            GetVignettePosition=function()return {GetXY=function()return reportedX,.5 end} end}
        F:Settings().chests=true;F:Sync()
        local n,mini=livePins(F.icons);T.eq(n,1);T.near(mini.point[4],84)
        reportedX=.526;T.advance(2.1);F:Paint()
        T.eq(livePins(F.icons),0);T.check(not mini:IsShown())
        T.eq(livePins(F.worldIcons),1);T.eq(#F.worldList,1);T.near(F.worldList[1].x,.526)
        p.x=.525;F:Paint();T.eq(livePins(F.icons),1);T.near(mini.point[4],4)
        T.eq(A.db.farmSpots[p.map].c2843[1][1],5250)
    end)
end)

T.test("Two nearby chest instances glow independently and a loot marker can supply its public chest name",function()
    fixture(function(p)
        p.map,p.x,p.y=98999,.5,.5
        mapWindow(p)
        local ids={"first","second"}
        local info={first={objectGUID="GameObject-0-0-0-0-2843-AAA",onMinimap=true},
            second={objectGUID="GameObject-0-0-0-0-2843-BBB",onMinimap=true}}
        C_VignetteInfo={GetVignettes=function()return ids end,GetVignetteInfo=function(id)return info[id] end,
            GetVignettePosition=function(id)return {GetXY=function()return id=="first" and .5 or .502,.5 end} end}
        F:Settings().chests=true;F:Sync()
        T.eq(livePins(F.icons),2);T.eq(livePins(F.worldIcons),2)
        info.second.isDead=true
        info.first={atlasName="VignetteLoot",name="Battered Chest",onMinimap=true}
        T.advance(2.1);F:Paint()
        local n,mini=livePins(F.icons)
        T.eq(n,1);T.eq(livePins(F.worldIcons),1);T.near(mini.spot.x,.5)
        ids={};T.advance(2.1);F:Paint()
        T.eq(livePins(F.icons),0);T.eq(livePins(F.worldIcons),0)
    end)
end)

T.test("Bundled spawn records have distinct IDs per zone and complete in-bounds coordinate pairs",function()
    local maps,mobs,chests,points=0,{},{},0
    for map,raw in pairs(A.FarmPinData.zones) do
        local seen={};maps=maps+1
        for line in raw:gmatch("[^\n]+") do
            local key,name,coords=line:match("^([mc]%d+)\t([^\t]+)\t(%x+)$")
            T.check(key and not seen[key] and #name>0 and #coords%6==0,"invalid row on map "..map)
            seen[key]=true
            if key:sub(1,1)=="c" then chests[key]=true;T.check(A.FarmPinData.chests[tonumber(key:sub(2))]) else mobs[key]=true end
            for x,y in coords:gmatch("(%x%x%x)(%x%x%x)") do
                T.check(tonumber(x,16)<=1000 and tonumber(y,16)<=1000);points=points+1
            end
        end
    end
    T.check(maps>=50 and points>90000 and mobs.m40 and chests.c2843)
end)
