local T=...
local A,eq,check=T.A,T.eq,T.check
local Mage=A.MageTrades

local function withTrade(run)
    T.reset()
    local g={class="MAGE",received=0,given=0,out={},incoming={},timers={},groupSize=2,wallet=100000,bags={},
        partner="Player-1-Customer",npc="Player-1-Customer"}
    local function info(item)
        if item then return item.name or "Trade item",123,item.quantity end
        if g.placeholders then return "",0,0 end
    end
    local function link(item)
        return item and item.id and ("item:"..item.id)
    end
    local mocks={
        TradeFrame=T.widget(),UnitClass=function()return g.class,g.class end,
        UnitName=function()return "Customer","Realm" end,
        IsInRaid=function()return g.raid==true end,GetNumGroupMembers=function()return g.groupSize end,
        UnitGUID=function(unit) if unit=="npc" then return g.npc elseif unit=="party1" then return g.partner else return "Player-1-Mage" end end,
        UnitIsUnit=function(first,second)return first=="npc" and second=="party1" and g.sameUnit==true end,
        GetTradePlayerItemInfo=function(i)return info(g.out[i])end,
        GetTradePlayerItemLink=function(i)return link(g.out[i])end,
        GetTradeTargetItemInfo=function(i)return info(g.incoming[i])end,
        GetTradeTargetItemLink=function(i)return link(g.incoming[i])end,
        GetTargetTradeMoney=function()return g.received end,GetPlayerTradeMoney=function()return g.given end,
        GetMoney=function()return g.wallet end,GetItemCount=function(id)return g.bags[id] or 0 end,
        GetItemInfoInstant=function(name)if name=="Conjured Sparkling Water" then return 8078 end end,
        LE_GAME_ERR_TRADE_COMPLETE=501,issecretvalue=function(value)return value==g.secret and g.secret~=nil end,
        ERR_TRADE_COMPLETE="Trade complete.",ERR_TRADE_CANCELLED="Trade cancelled.",
        C_Timer={After=function(_,fn)g.timers[#g.timers+1]=fn end},
    }
    local saved={}
    for key,value in pairs(mocks) do saved[key]=_G[key];_G[key]=value end
    local events,panel,buttons,trade,window=Mage.events,Mage.panel,Mage.buttons,Mage.trade,Mage.portalWindow
    Mage.events,Mage.panel,Mage.buttons,Mage.trade,Mage.portalWindow=nil,nil,nil,nil,nil
    local function event(name,...)
        Mage.events:GetScript("OnEvent")(Mage.events,name,...)
    end
    local function click(kind)Mage.buttons[kind]:GetScript("OnClick")()end
    function g.cast(id,spell)event("UNIT_SPELLCAST_SUCCEEDED","player",id,spell or 11416) end
    function g.pay(copper,tag)
        g.received=copper;event("TRADE_SHOW")
        if tag then click(tag) end
        event("TRADE_ACCEPT_UPDATE",1,1);event("UI_INFO_MESSAGE",0,ERR_TRADE_COMPLETE);event("TRADE_CLOSED")
    end
    local ok,err=xpcall(function()run(g,event,click,A.FeatureState().ledger)end,debug.traceback)
    for key in pairs(mocks) do _G[key]=saved[key] end
    Mage.events,Mage.panel,Mage.buttons,Mage.trade,Mage.portalWindow=events,panel,buttons,trade,window
    assert(ok,err)
end

T.test("mage trades count actual water units and final payment once, including a receipt after close",function()
    withTrade(function(g,event,click,ledger)
        g.class="WARRIOR";Mage:Login();eq(Mage.events,nil)
        g.class="MAGE";Mage:Login()
        event("TRADE_SHOW")
        g.out={{id=8079,quantity=20},{id=5350,quantity=8}}
        event("TRADE_PLAYER_ITEM_CHANGED")
        check(Mage.buttons.Water.check:IsShown())
        g.received,g.given=10500,500;event("TRADE_MONEY_CHANGED")
        g.out[2].quantity=4;event("TRADE_ACCEPT_UPDATE",1,1)
        event("TRADE_CLOSED");g.received,g.given=0,0;g.out={};event("TRADE_UPDATE")
        eq(#ledger,0);event("UI_INFO_MESSAGE",0,ERR_TRADE_COMPLETE)
        event("UI_INFO_MESSAGE",0,ERR_TRADE_COMPLETE)
        eq(#ledger,1);eq(ledger[1].quantity,24);eq(ledger[1].cash,10000)
        eq(ledger[1].mageService,"Water");check(ledger[1].name:find("Customer-Realm",1,true))
        eq(ledger[1].profit,10000);eq(ledger[1].cost,0)
        A.FeatureState().magePortalCost=1700
        event("TRADE_SHOW");click("Portal");g.timers[1]()
        g.received=5000;event("TRADE_ACCEPT_UPDATE",1,1);event("UI_INFO_MESSAGE",0,ERR_TRADE_COMPLETE)
        event("TRADE_CLOSED");eq(#ledger,2);eq(ledger[2].mageService,"Portal");eq(ledger[2].cash,5000)
        eq(ledger[2].cost,1700);eq(ledger[2].profit,3300)
    end)
end)

T.test("a full six-stack 2g water sale survives slot and money teardown before the window closes",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login();g.groupSize=1;event("TRADE_SHOW")
        for i=1,6 do g.out[i]={id=8079,quantity=20} end
        event("TRADE_PLAYER_ITEM_CHANGED");check(Mage.buttons.Water.check:IsShown())
        g.received=20000;event("TRADE_MONEY_CHANGED");event("TRADE_ACCEPT_UPDATE",1,1)
        g.received,g.out=0,{};event("TRADE_PLAYER_ITEM_CHANGED");event("TRADE_MONEY_CHANGED")
        event("TRADE_ACCEPT_UPDATE",1,1);event("TRADE_CLOSED");T.advance(5)
        event("CHAT_MSG_SYSTEM",ERR_TRADE_COMPLETE);event("UI_INFO_MESSAGE",501,ERR_TRADE_COMPLETE)
        eq(#ledger,1);eq(ledger[1].cash,20000);eq(ledger[1].quantity,120);eq(ledger[1].mageService,"Water")
    end)
end)

T.test("a one-window sale can report the water, the payment and the cleared trade slots separately",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login();g.groupSize=1;g.bags[8078]=120
        event("TRADE_SHOW")
        for i=1,6 do g.out[i]={id=8078,quantity=20} end
        event("TRADE_PLAYER_ITEM_CHANGED");check(Mage.buttons.Water.check:IsShown())
        event("TRADE_ACCEPT_UPDATE",1,0)
        g.out={};g.received=20000;event("TRADE_MONEY_CHANGED")
        g.received=0;event("TRADE_ACCEPT_UPDATE",0,0);event("TRADE_CLOSED")
        event("UI_INFO_MESSAGE",ERR_TRADE_COMPLETE);eq(#ledger,0)
        g.bags[8078]=0;event("BAG_UPDATE_DELAYED");eq(#ledger,0)
        g.wallet=g.wallet+20000;event("PLAYER_MONEY");event("CHAT_MSG_SYSTEM",ERR_TRADE_COMPLETE)
        eq(#ledger,1);eq(ledger[1].quantity,120);eq(ledger[1].cash,20000)
        eq(ledger[1].mageService,"Water");check(A.DiagnosticsText():find("120 water",1,true))
    end)
end)

T.test("a water offer seen before acceptance can settle from bag and wallet changes without the success message",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login();g.groupSize=1;g.bags[8078]=160;event("TRADE_SHOW")
        g.out={{id=8078,quantity=40}};g.received=20000;event("TRADE_MONEY_CHANGED")
        g.received=0;g.out={};event("TRADE_UPDATE");event("TRADE_ACCEPT_UPDATE",0,0)
        g.bags[8078]=120;g.wallet=g.wallet+20000;event("TRADE_CLOSED")
        event("PLAYER_MONEY");eq(#ledger,1);eq(ledger[1].cash,20000);eq(ledger[1].quantity,40)
    end)
end)

T.test("empty slot placeholders and stacks already reserved in bags still identify a water sale",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login();g.placeholders=true;g.bags[8078]=40;event("TRADE_SHOW")
        g.out={{id=8078,quantity=40}};g.bags[8078]=0;g.received=20000
        event("TRADE_PLAYER_ITEM_CHANGED");check(Mage.buttons.Water.check:IsShown())
        event("TRADE_ACCEPT_UPDATE",0,1);g.wallet=g.wallet+20000;event("TRADE_CLOSED")
        eq(#ledger,1);eq(ledger[1].quantity,40)
    end)
end)

T.test("both accept flags before the buyer's gold still allow the final paid offer through",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login();g.bags[8078]=40;g.out={{id=8078,quantity=40}};event("TRADE_SHOW")
        event("TRADE_ACCEPT_UPDATE",1,1);g.received=20000;event("TRADE_MONEY_CHANGED")
        event("UI_INFO_MESSAGE",ERR_TRADE_COMPLETE);event("TRADE_CLOSED")
        eq(#ledger,1);eq(ledger[1].cash,20000);eq(ledger[1].quantity,40)
    end)
end)

T.test("a cached water name identifies a stack before its trade link arrives",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login();g.out={{name="Conjured Sparkling Water",quantity=20}};g.received=1000
        event("TRADE_SHOW");check(Mage.buttons.Water.check:IsShown())
        event("UI_INFO_MESSAGE",ERR_TRADE_COMPLETE)
        eq(#ledger,1);eq(ledger[1].quantity,20);eq(ledger[1].mageService,"Water")
    end)
end)

T.test("an expired water offer explains the mismatch and stays out of the ledger",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login();g.bags[8078]=40;g.out={{id=8078,quantity=40}};g.received=20000
        event("TRADE_SHOW");event("TRADE_ACCEPT_UPDATE",1,0);g.wallet=g.wallet+20000;event("TRADE_CLOSED")
        T.advance(11);g.timers[#g.timers]();eq(#ledger,0)
        check(A.DiagnosticsText():find("Bag change did not match the offered 40 water.",1,true))
    end)
end)

T.test("a confirmed locked water sale survives an empty acceptance reset without inventory APIs",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login();g.received=20000;g.out={{id=8079,quantity=20}};event("TRADE_SHOW")
        event("TRADE_ACCEPT_UPDATE",1,1);g.out={};g.received=0
        event("TRADE_ACCEPT_UPDATE",0,0);event("TRADE_CLOSED");eq(#ledger,0)
        event("UI_INFO_MESSAGE",ERR_TRADE_COMPLETE);event("PLAYER_MONEY")
        eq(#ledger,1);eq(ledger[1].cash,20000);eq(ledger[1].quantity,20)
    end)
end)

T.test("a portal cast cannot claim a water sale when a late update shows only gold",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login();g.cast("Cast-water");g.bags[8078]=40;g.out={{id=8078,quantity=40}}
        event("TRADE_SHOW");g.out={};g.received=20000;event("TRADE_MONEY_CHANGED")
        event("TRADE_CLOSED");event("UI_INFO_MESSAGE",ERR_TRADE_COMPLETE)
        g.wallet=g.wallet+20000;g.bags[8078]=0;event("PLAYER_MONEY");g.timers[#g.timers]()
        eq(#ledger,1);eq(ledger[1].mageService,"Water")
        g.pay(7000);eq(#ledger,2);eq(ledger[2].mageService,"Portal");eq(ledger[2].cash,7000)
    end)
end)

T.test("a genuinely removed water stack still allows a completed gold-only portal tip",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login();g.cast("Cast-portal");g.bags[8078]=40;g.out={{id=8078,quantity=40}}
        event("TRADE_SHOW");g.out={};g.received=20000;event("TRADE_PLAYER_ITEM_CHANGED")
        event("TRADE_ACCEPT_UPDATE",1,1);event("TRADE_CLOSED");event("UI_INFO_MESSAGE",ERR_TRADE_COMPLETE)
        g.wallet=g.wallet+20000;event("PLAYER_MONEY");T.advance(11);g.timers[#g.timers]()
        eq(#ledger,1);eq(ledger[1].mageService,"Portal")
    end)
end)

T.test("without a completion message, water trades require matching wallet and carried water changes",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login();g.received=20000;g.bags={[8079]=100,[5350]=40}
        g.out={{id=8079,quantity=20},{id=5350,quantity=20},{id=8079,quantity=20}}
        event("TRADE_SHOW");event("TRADE_ACCEPT_UPDATE",1,0)
        g.wallet=g.wallet+20000;event("PLAYER_MONEY");eq(#ledger,0)
        g.out,g.received={},0;event("TRADE_UPDATE");event("TRADE_CLOSED");eq(#ledger,0)
        g.bags[8079]=40;event("BAG_UPDATE_DELAYED");eq(#ledger,0)
        g.bags[8079],g.bags[5350]=60,20;event("BAG_UPDATE_DELAYED")
        event("PLAYER_MONEY");event("UI_INFO_MESSAGE",ERR_TRADE_COMPLETE)
        eq(#ledger,1);eq(ledger[1].quantity,60);eq(ledger[1].profit,20000)
    end)
end)

T.test("revised water payments use the accepted terms and either public part of a success message",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login();g.secret={};g.received=20000;g.out={{id=8079,quantity=20}}
        event("TRADE_SHOW");event("TRADE_ACCEPT_UPDATE",1,1)
        event("TRADE_ACCEPT_UPDATE",0,0);g.received=1000;g.out[1].quantity=5
        event("TRADE_UPDATE");event("TRADE_ACCEPT_UPDATE",1,1);event("UI_INFO_MESSAGE",501,g.secret)
        eq(#ledger,1);eq(ledger[1].cash,1000);eq(ledger[1].quantity,5)
        event("TRADE_SHOW");event("TRADE_ACCEPT_UPDATE",1,1);event("UI_INFO_MESSAGE",g.secret,ERR_TRADE_COMPLETE)
        eq(#ledger,2)
    end)
end)

T.test("a hidden trade amount needs explicit completion plus matching water delivery and actual incoming gold",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login();g.secret={};g.received=g.secret;g.bags[8079]=120;g.out={{id=8079,quantity=20}}
        event("TRADE_SHOW");event("TRADE_ACCEPT_UPDATE",0,1);event("TRADE_CLOSED")
        g.bags[8079]=100;event("BAG_UPDATE_DELAYED");g.wallet=g.wallet+20000;event("PLAYER_MONEY")
        eq(#ledger,0);event("UI_INFO_MESSAGE",501,g.secret)
        eq(#ledger,1);eq(ledger[1].quantity,20);eq(ledger[1].profit,20000)
    end)
end)

T.test("adding a non-water item invalidates an earlier water-only offer",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login();g.bags[8079]=20;g.received=20000;g.out={{id=8079,quantity=20}}
        event("TRADE_SHOW");event("TRADE_ACCEPT_UPDATE",1,0)
        g.out[2]={id=765,quantity=1};event("TRADE_PLAYER_ITEM_CHANGED")
        g.bags[8079]=0;g.wallet=g.wallet+20000;event("TRADE_CLOSED")
        event("UI_INFO_MESSAGE",ERR_TRADE_COMPLETE);eq(#ledger,0)
    end)
end)

T.test("cancelled, opted-out, unpaid and expired water trades never create settlement receipts",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login()
        for _,reason in ipairs({"cancel","cleared","free","expired","wrong amount"}) do
            g.bags[8079]=20;g.received=20000;g.out={{id=8079,quantity=20}};event("TRADE_SHOW")
            if reason=="cleared" then click("Water") end
            event("TRADE_ACCEPT_UPDATE",1,1)
            if reason=="free" then
                event("TRADE_ACCEPT_UPDATE",0,0);g.received=0;event("TRADE_MONEY_CHANGED");event("TRADE_ACCEPT_UPDATE",1,1)
            end
            event("TRADE_CLOSED")
            if reason=="cancel" then event("CHAT_MSG_SYSTEM",ERR_TRADE_CANCELLED) end
            if reason=="expired" then T.advance(16) end
            g.wallet=g.wallet+(reason=="wrong amount" and 1000 or 20000);g.bags[8079]=0
            event("BAG_UPDATE_DELAYED");event("PLAYER_MONEY");eq(#ledger,0)
        end
    end)
end)

T.test("mage trade tags reset, allow overrides and clearing, and disregard failed, unpaid and untagged trades",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login();g.received=1000;g.out={{id=8078,quantity=20}}
        event("TRADE_SHOW");click("Water");event("TRADE_MONEY_CHANGED")
        event("UI_INFO_MESSAGE",ERR_TRADE_COMPLETE);eq(#ledger,0)
        g.incoming={{id=765,quantity=1}}
        event("TRADE_SHOW");check(not Mage.buttons.Water.check:IsShown())
        click("Water");click("Portal");event("UI_INFO_MESSAGE",ERR_TRADE_COMPLETE)
        eq(#ledger,1);eq(ledger[1].mageService,"Portal")
        g.incoming={};g.out={};event("TRADE_SHOW");event("UI_INFO_MESSAGE",ERR_TRADE_COMPLETE);eq(#ledger,1)
        event("TRADE_SHOW");click("Portal");event("TRADE_CLOSED")
        event("UI_INFO_MESSAGE",ERR_TRADE_CANCELLED);event("UI_INFO_MESSAGE",ERR_TRADE_COMPLETE);eq(#ledger,1)
        g.given=1000;event("TRADE_SHOW");click("Portal");event("UI_INFO_MESSAGE",ERR_TRADE_COMPLETE);eq(#ledger,1)
        g.given=0;event("TRADE_SHOW");click("Portal");event("TRADE_CLOSED")
        T.advance(16);event("UI_INFO_MESSAGE",ERR_TRADE_COMPLETE);eq(#ledger,1)
        g.out={{name="Uncached item",quantity=1},{id=5350,quantity=5}}
        event("TRADE_SHOW");check(not Mage.buttons.Water.check:IsShown())
        event("UI_INFO_MESSAGE",ERR_TRADE_COMPLETE);eq(#ledger,1)
    end)
end)

T.test("solo customer portal matches both orders within 120 seconds and consumes each cast and payment once",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login()
        local paidAt=time()
        g.pay(10000);eq(#ledger,0);T.advance(120);g.cast("Cast-1")
        eq(#ledger,1);eq(ledger[1].at,paidAt);eq(ledger[1].portalSpellID,11416)
        eq(ledger[1].profit,8000);check(ledger[1].name:find("Ironforge",1,true))
        g.pay(3600);g.cast("Cast-1");eq(#ledger,1)
        g.cast("Cast-2",10059);eq(#ledger,2);eq(ledger[2].cash,3600)
        g.cast("Cast-3",11419);A.FeatureState().magePortalCost=1500;T.advance(120)
        g.received=5000;g.given=200;event("TRADE_SHOW");event("TRADE_ACCEPT_UPDATE",1,1);event("TRADE_CLOSED")
        g.groupSize=1;T.advance(1);event("UI_INFO_MESSAGE",0,ERR_TRADE_COMPLETE)
        eq(#ledger,3);eq(ledger[3].cash,4800);eq(ledger[3].cost,2000)
        event("UI_INFO_MESSAGE",0,ERR_TRADE_COMPLETE);eq(#ledger,3)
        g.groupSize=2;g.cast("Cast-4");T.advance(121);g.pay(10000);eq(#ledger,3)
        T.advance(121);g.cast("Cast-5");eq(#ledger,3)
    end)
end)

T.test("manual portal tags claim one cast either way and cleared or water tags take precedence",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login();g.cast("Cast-1");g.pay(4000,"Portal");g.pay(9000)
        eq(#ledger,1);eq(ledger[1].mageService,"Portal");eq(ledger[1].source,"Completed player trade")
        T.advance(121);g.pay(4000,"Portal");g.cast("Cast-2");g.pay(9000)
        eq(#ledger,2)
        T.advance(121);g.cast("Cast-3");g.pay(7000,"Water")
        eq(#ledger,3);eq(ledger[3].mageService,"Water")
        g.received=8000;event("TRADE_SHOW");click("Portal");click("Portal")
        event("UI_INFO_MESSAGE",0,ERR_TRADE_COMPLETE);eq(#ledger,3)
        g.out={{id=5350,quantity=20}};g.pay(1800)
        eq(#ledger,4);eq(ledger[4].mageService,"Water")
        g.out={};g.pay(10000);eq(#ledger,5);eq(ledger[5].portalSpellID,11416)
    end)
end)

T.test("automatic portals require a real portal, incoming gold only, and the same two-person party at both events",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login();g.pay(10000)
        event("UNIT_SPELLCAST_FAILED","player","bad",11416);event("UNIT_SPELLCAST_SUCCEEDED","party1","other",11416)
        g.cast("self-teleport",3562)
        g.groupSize=3;g.cast("crowd");g.groupSize=2;g.raid=true;g.cast("raid")
        g.raid=false;g.partner="Player-2-Other";g.cast("other-party")
        eq(#ledger,0);T.advance(121);g.partner=g.npc;g.cast("Cast-1")
        g.groupSize=1;g.pay(10000);g.groupSize=3;g.pay(10000)
        g.groupSize=2;g.raid=true;g.pay(10000);g.raid=false;g.npc="Player-2-Other";g.pay(10000)
        g.npc=g.partner;g.incoming={{id=765,quantity=1}};g.pay(10000)
        g.incoming={};g.out={{name="Uncached item",quantity=1}};g.pay(10000)
        g.out={};g.pay(0);event("TRADE_SHOW");g.received=10000;event("TRADE_ACCEPT_UPDATE",1,1)
        event("TRADE_CLOSED");event("UI_INFO_MESSAGE",0,ERR_TRADE_CANCELLED)
        eq(#ledger,0);g.npc=nil;g.sameUnit=true;g.pay(8000);eq(#ledger,1);eq(ledger[1].profit,6000)
    end)
end)

T.test("overlapping unmatched tips or portal casts do not generate speculative service receipts",function()
    withTrade(function(g,event,click,ledger)
        Mage:Login();g.pay(1500);g.pay(6500);g.cast("Cast-1")
        eq(#ledger,0);g.cast("Cast-2");eq(#ledger,0)
        T.advance(121);g.cast("Cast-3");g.cast("Cast-4",10059);g.pay(10000)
        eq(#ledger,0);g.pay(3000);eq(#ledger,0)
        g.cast("Cast-5");eq(#ledger,1);eq(ledger[1].cash,3000)
    end)
end)

T.test("Accounting's mage services filter totals water and portal income and respects the search",function()
    T.reset()
    local state=A.FeatureState()
    for _,receipt in ipairs({{"Water",2000,40},{"Portal",10000,1},{"Water",500,5}}) do
        A.AddLedger({kind="Service",mageService=receipt[1],name=receipt[1],cash=receipt[2],quantity=receipt[3]})
    end
    A.AddLedger({kind="Service",name="Enchant",cash=3000});A.AddLedger({kind="Sale",name="Gloves",cash=4000})
    A.OpenSuite("Ledger");A.SetAccountingFilters("character",7)
    for i=1,300 do if A.AccountingReport() then break end;A.BackgroundTick() end
    A.RefreshSuite()
    A.suite.panels.Ledger.accounting.type:GetScript("OnClick")();T.choose("Mage services")
    local rows,pending,cash,totals=A.AccountingLedgerRows()
    eq(pending,false);eq(#rows,3);eq(cash,12500);eq(totals.Water,2500);eq(totals.Portal,10000)
    check(A.suite.ledgerSummary:GetText():find("Total income",1,true))
    state.filters.ledger="portal";rows,pending,cash,totals=A.AccountingLedgerRows()
    eq(#rows,1);eq(cash,10000);eq(totals.Water,0)
end)

T.test("mage profit windows expire on time, include backfilled receipts, and keep stored rune costs",function()
    local now,day=time(),86400
    local trend=Mage.NewTrend(now)
    local function add(age,kind,cash,cost)
        Mage.AddToTrend(trend,{at=now-age,kind="Service",mageService=kind,cash=cash,cost=cost})
    end
    add(1,"Water",105);add(day-2,"Portal",1000);add(day,"Portal",1500,0)
    add(7*day,"Portal",1000,500);add(30*day-1,"Water",101);add(30*day,"Water",99999)
    add(-5,"Water",50);add(2,"Other",99999)
    for i=1,100 do if Mage.FinishTrend(trend,A.WorkBudget(2,100)) then break end end
    check(trend.ready)
    local r=Mage.TrendAt(trend,now)
    eq(#r.bars,30);eq(r.bars[30],-895);eq(r.week,605);eq(r.month,1206)
    eq(r.expires,now+1);eq(Mage.TrendAt(trend,now),r)
    r=Mage.TrendAt(trend,now+1);eq(r.month,1105)
    r=Mage.TrendAt(trend,now+2);eq(r.bars[30],105);eq(r.week,605)
    r=Mage.TrendAt(trend,now+5);eq(r.bars[30],155);eq(r.month,1155)
    local empty=Mage.NewTrend(now);check(Mage.FinishTrend(empty,A.WorkBudget(1,100)))
    r=Mage.TrendAt(empty,now);eq(r.month,0);eq(#r.bars,30);eq(r.high,0);eq(r.low,0)
    local profit,known=A.RealizedResult({kind="Service",mageService="Portal",cash=1000})
    eq(profit,-1000);eq(known,true)
end)
