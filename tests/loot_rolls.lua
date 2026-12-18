local T=...
local A,R,eq,check=T.A,T.A.LootRolls,T.eq,T.check
local function event(name,...)
    R.events.scripts.OnEvent(R.events,name,...)
end
local function mock(run)
    T.reset()
    local old={}
    local function set(name,v)
        old[#old+1]={name,_G[name]};_G[name]=v
    end
    local state={kind="party",links={},drops={}}
    set("IsInInstance",function()return state.kind~="none",state.kind end)
    set("GetLootRollItemLink",function(id)return state.links[id] end)
    set("GetLootRollItemInfo",function(id)
        if state.links[id] then return 123,state.links[id]:match("%[(.-)%]"),1,3 end
    end)
    set("C_LootHistory",{
        GetAllEncounterInfos=function()return {{encounterID=11}} end,
        GetSortedDropsForEncounter=function(id)if id==11 then return state.drops end end,
    })
    set("UnitName",function()return "Mira" end)
    set("RollOnLoot",function()error("Tracker must never submit a roll")end)
    set("LOOT_ROLL_NEED","%s chose Need for %s")
    set("LOOT_ROLL_GREED_SELF","You chose Greed for %s")
    set("LOOT_ROLL_ROLLED_NEED","Need Roll - %d for %s by %s")
    set("LOOT_ROLL_ROLLED_GREED_SELF","You rolled %1$d on %2$s")
    set("LOOT_ROLL_WON","%s won %s")
    set("LOOT_ROLL_ALL_PASSED","Everyone passed on %s")
    local saved=A.db.windows
    A.db.windows={}
    R:Clear();R.frame=nil;R.rules=nil;R:Configure()
    function state:start(id,item,name)
        if item then self.links[id]="|cff0070dd|Hitem:"..item.."|h["..(name or "Band").."]|h|r" end
        event("START_LOOT_ROLL",id,60000)
    end
    function state:drop(id,k,players)
        local d={lootListKey=k,itemHyperlink=self.links[id],rollInfos=players or {},startTime=GetTime()}
        self.drops[#self.drops+1]=d
        return d
    end
    function state:update(k)event("LOOT_HISTORY_UPDATE_DROP",11,k)end
    local ok,err=xpcall(function()run(state)end,debug.traceback)
    R:Clear();R.frame=nil;R.rules=nil;A.db.windows=saved
    for _,v in ipairs(old)do _G[v[1]]=v[2]end
    check(ok,err)
end

T.test("dungeon rolls appear independently of SW Farm and ignore normal loot and other instance types",function()
    mock(function(s)
        for _,kind in ipairs({"none","raid","pvp","arena"})do s.kind=kind;s:start(42,101);eq(#R.rolls,0)end
        eq(R.frame,nil);s.kind="party"
        event("CHAT_MSG_LOOT","You receive loot: item:101.");eq(R.frame,nil)
        s:start(42,101,"Cobalt Ring");s:start(42,101,"Cobalt Ring")
        eq(#R.rolls,1);check(R.frame:IsShown())
        local c=R.frame.cards[1]
        check(c.item.name:GetText():find("Cobalt Ring"));eq(c.time:GetText(),"60s")
        T.advance(11);R.frame.scripts.OnUpdate(nil,.3);eq(c.time:GetText(),"49s")
        event("PLAYER_ENTERING_WORLD");eq(#R.rolls,0);check(not R.frame:IsShown())
    end)
end)

T.test("Settings toggle dungeon rolls and tooltip values independently and remember both switches",function()
    mock(function(s)
        A.OpenSuite("Settings")
        local buttons=A.suite.optionButtons
        local loot,values=buttons.lootRolls,buttons.tooltips
        eq(values.point[3],loot.point[3]);check(values.point[2]+241<=loot.point[2])
        check(A.Option("lootRolls") and A.Option("tooltips"))
        s:start(1,101);check(R.frame:IsShown())
        local events=R.events
        loot.scripts.OnClick()
        check(loot:GetText():find("OFF") and A.Option("tooltips"))
        check(not R.frame:IsShown());eq(#R.rolls,0)
        s:start(2,102);eq(#R.rolls,0)
        values.scripts.OnClick()
        A.InitFeatures();R:Configure()
        eq(A.Option("lootRolls"),false);eq(A.Option("tooltips"),false)
        loot.scripts.OnClick()
        check(loot:GetText():find("ON") and not A.Option("tooltips"))
        eq(R.events,events);check(not R.frame:IsShown())
        s:start(3,103);check(R.frame:IsShown());eq(#R.rolls,1)
        values.scripts.OnClick();check(R.frame:IsShown() and A.Option("tooltips"))
    end)
end)

T.test("profiles apply and undo SW Loot immediately and older profiles preserve its setting",function()
    mock(function(s)
        s:start(1,101)
        local p=A.CaptureProfile()
        p.options.lootRolls=false
        check(A.StageProfile(p,"Quiet"));check(A.ApplyProfile())
        check(not R.enabled and not R.frame:IsShown())
        check(A.UndoProfile());s:start(2,102);check(R.frame:IsShown())
        A.options.lootRolls=false;R:Configure()
        p.options.lootRolls=nil
        check(A.StageProfile(p,"Legacy"));check(A.ApplyProfile())
        eq(A.Option("lootRolls"),false);check(not R.enabled)
    end)
end)

T.test("loot history shows reported choices and scores, never declares a leader, and keeps a winner for 30 seconds",function()
    mock(function(s)
        s:start(44,201)
        local need={playerName="Mira",state=0,roll=7,playerClass="MAGE"}
        local greed={playerName="Lia",state=3,roll=98}
        local d=s:drop(44,5,{greed,{playerName="Ty",state=5,roll=0},need,{playerName="Fenn",state=4}})
        d.currentLeader=greed
        s:update(5)
        local r,c=R.rolls[1],R.frame.cards[1]
        eq(#r.players,4);eq(r.winner,nil);eq(r.players[1].name,"Mira")
        eq(r.byName.Mira.choice,"Need");eq(r.byName.Lia.choice,"Greed")
        eq(r.byName.Ty.choice,"Pass");eq(r.byName.Fenn.choice,"Waiting")
        eq(c.rows[1].value:GetText(),"7");eq(c.rows[2].value:GetText(),"98")
        eq(c.rows[3].value:GetText(),"--")
        event("CANCEL_LOOT_ROLL",44)
        d.winner=need;s:update(5)
        eq(r.winner.name,"Mira");check(c.rows[1].highlight:IsShown())
        check(c.status:GetText():find("Won by Mira"));eq(c.time:GetText(),"")
        T.advance(29);s:update(5);R:Tick();check(R.frame:IsShown())
        T.advance(1);R:Tick();eq(#R.rolls,0);check(not R.frame:IsShown())
    end)
end)

T.test("two identical copies, a different item with a shared loot key and older results stay separate",function()
    mock(function(s)
        s.links[1]="|cff0070dd|Hitem:301|h[Band]|h|r"
        local previous=s:drop(1,1);previous.winner={playerName="Old",state=0,roll=100}
        local second=s:drop(1,7,{{playerName="Anne",state=1,roll=18}})
        local first=s:drop(1,4,{{playerName="Fenn",state=3,roll=90}})
        s:start(1,301);s:start(2,301);s:start(3,302,"Other")
        local other=s:drop(3,4,{{playerName="Jia",state=5}})
        other.allPassed=true;first.winner=first.rollInfos[1]
        second.rollInfos[1].isWinner=true
        s:update(4);s:update(7)
        eq(R.rolls[3].winner.name,"Fenn");eq(R.rolls[2].winner.name,"Anne")
        eq(#R.rolls[3].players,1);check(R.rolls[1].passed)
        eq(R.frame.cards[1].status:GetText(),"Everyone passed")
        check(R.frame.down:IsShown());R.frame.down.scripts.OnClick()
        eq(R.offset,1);eq(R.frame.cards[2].item.data.id,1)
        R.frame.scripts.OnMouseWheel(nil,1);eq(R.offset,0)
        event("CANCEL_ALL_LOOT_ROLLS");eq(#R.rolls,0)
    end)
end)

T.test("cold loot links retry, late results still appear after the native prompt closes, and incomplete rolls expire",function()
    mock(function(s)
        s:start(4);eq(R.rolls[1].itemID,nil)
        s.links[4]="|Hitem:406|h[Moonstone]|h"
        local d=s:drop(4,2,{{playerName="Ty",state=3}})
        d.lootListID=2;d.lootListKey=nil
        T.advance(.5);R:Tick()
        eq(R.rolls[1].name,"Moonstone");eq(R.rolls[1].byName.Ty.choice,"Greed")
        s:start(5,407);event("CANCEL_LOOT_ROLL",5)
        local result=s:drop(5,3)
        result.winner={playerName="Q",state=0,roll=32}
        s:update(3);eq(R.rolls[1].winner.roll,32)
        T.advance(31);R:Tick();eq(#R.rolls,1);eq(R.rolls[1].id,4)
        T.advance(40);R:Tick();check(not R.frame:IsShown())
    end)
end)

T.test("localized loot messages can supply results without history and cannot cross two identical active rolls",function()
    mock(function(s)
        C_LootHistory=nil
        s:start(1,88)
        local link=s.links[1]
        local function chat(t)event("CHAT_MSG_LOOT",t)end
        chat("You receive loot: "..link..".");chat("Eve chose Need for item:55")
        local r=R.rolls[1];eq(#r.players,0)
        chat("You chose Greed for "..link)
        chat("You rolled 91 on "..link)
        chat("Eve chose Need for "..link)
        chat("Need Roll - 9 for "..link.." by Eve")
        chat("Eve won "..link)
        eq(#r.players,2);eq(r.winner.name,"Eve");eq(r.winner.roll,9);eq(r.byName.Mira.roll,91)
        s:start(2,88);chat("Someone won "..link);eq(R.rolls[1].winner,nil)
        s:start(3,89);chat("Everyone passed on "..s.links[3]);check(R.rolls[1].passed)
    end)
end)

T.test("late messages cannot insert players or change the native result and a cold winner still binds",function()
    mock(function(s)
        s:start(1)
        s.links[1]="|Hitem:72|h[Blade]|h"
        local winner={playerName="Mira-Home",state=1,roll=28}
        local d=s:drop(1,10,{winner})
        d.winner=winner;s:update(10)
        T.advance(.3);R:Tick()
        local r=R.rolls[1]
        eq(r.itemID,72);eq(r.winner.name,"Mira-Home")
        event("CHAT_MSG_LOOT","Need Roll - 100 for "..s.links[1].." by Mira")
        event("CHAT_MSG_LOOT","Eve won "..s.links[1])
        eq(r.winner.roll,28);eq(r.winner.name,"Mira-Home");eq(#r.players,1)
    end)
end)

T.test("restricted loot values are skipped and direct history lookup can finish a roll",function()
    local old=issecretvalue
    mock(function(s)
        local secret={}
        issecretvalue=function(value)return value==secret end
        s:start(1,79)
        local d=s:drop(1,9,{{playerName=secret,roll=secret},{playerName="Luna",state=0,roll=secret}})
        C_LootHistory.GetSortedDropsForEncounter=nil
        C_LootHistory.GetSortedInfoForDrop=function(e,k)if e==11 and k==9 then return d end end
        event("CHAT_MSG_LOOT",secret)
        s:update(9)
        local r=R.rolls[1]
        eq(#r.players,1);eq(r.players[1].roll,nil)
        d.winner={playerName="Luna",state=0,roll=55}
        s:update(9);eq(r.winner.name,"Luna");eq(r.winner.roll,55)
    end)
    issecretvalue=old
end)

T.test("SW Loot top wave spans the frame, follows the shared phase and stops painting while hidden",function()
    mock(function(s)
        local original=CreateColor
        CreateColor=function(r,g,b,a)return {r=r,g=g,b=b,a=a or 1}end
        s:start(1,79)
        CreateColor=original
        local line=R.frame.accent
        eq(line.parent,R.frame);eq(line.faProgressValue,1);eq(line.mouseEnabled,false)
        local width,paints=248,0
        line.GetWidth=function()return width end
        line.GetHeight=function()return 1 end
        line.IsVisible=function()return R.frame:IsShown()end
        local first=line.faSegments[1]
        for _,seg in ipairs(line.faSegments) do
            seg.texture.SetSize=function(self,w,h)self.width,self.height=w,h end
            seg.texture.SetGradient=function()paints=paints+1 end
        end
        for _,w in ipairs({248,324}) do
            width=w;line.scripts.OnSizeChanged(line)
            local sum=0
            for _,seg in ipairs(line.faSegments)do
                check(seg.texture:IsShown());eq(seg.texture.height,1)
                sum=sum+seg.texture.width
            end
            T.near(sum,w)
        end
        local old=first.left
        A.options.glowSpeed=.5;A.options.glowBrightness=.75
        T.advance(1);line.scripts.OnUpdate(line,.06)
        eq(first.left,old)
        local r,g,b=A.SatinColor(-A.GlowPhase())
        T.near(first.left.r,r);T.near(first.left.g,g);T.near(first.left.b,b)
        T.near(first.left.a,.60*.75)
        A.options.glow=false;line.scripts.OnUpdate(line,.06);eq(first.left.r,.2)
        paints=0;line.scripts.OnUpdate(line,.2);eq(paints,0)
        A.options.glow=true;line.scripts.OnUpdate(line,.06);check(paints>0)
        event("PLAYER_ENTERING_WORLD")
        paints=0;line.scripts.OnUpdate(line,.2);eq(paints,0)
    end)
end)

T.test("loot frame drag is restored independently of the farm position and no loot is persisted",function()
    mock(function(s)
        s:start(1,300)
        local f=R.frame
        f.GetCenter=function()return 960,280 end;f.GetTop=function()return 810 end
        f.scripts.OnDragStart(f);f.scripts.OnDragStop(f)
        eq(A.db.windows.lootRolls.x,.5);eq(A.db.windows.lootRolls.top,.75)
        eq(A.db.windows.lootRolls.rolls,nil);eq(A.db.windows.goldSession,nil)
        event("PLAYER_ENTERING_WORLD");R.frame=nil;s:start(2,400)
        eq(R.frame.point[4],960);eq(R.frame.point[5],810)
    end)
end)
