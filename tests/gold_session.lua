local T = ...
local A,S = T.A,T.A.GoldSession

local function fixture(run)
    T.reset()
    T.M.history = {}; A.db.history = {[T.M.scope]=T.M.history}
    A.db.historyInterfaces = {[T.M.scope]=16001}
    local oldMoney,loggedIn=GetMoney,A.walletLoggedIn
    local balance=10000
    GetMoney=function() return balance end
    A.walletLoggedIn=true
    local state=A.FeatureState()
    state.goldSession=nil
    S:Login()
    local function wallet(n) balance=n; T.event('PLAYER_MONEY') end
    local function toggle() SlashCmdList.SWMGGOLDSESSION('') end
    local ok,err=xpcall(function() run(wallet,toggle,state) end,debug.traceback)
    GetMoney,A.walletLoggedIn=oldMoney,loggedIn
    state.goldSession=nil; S:Login()
    T.check(ok,err)
end

local function event(name,...)
    S.events.scripts.OnEvent(nil,name,...)
end

T.test('gold tracker slash and buttons work away from the AH and keep a hidden session running',function()
    fixture(function(wallet,toggle,state)
        A.ahOpen=false
        T.eq(SLASH_SWMGGOLDSESSION1,'/swf');toggle()
        local f=S.frame
        T.check(f:IsShown()); T.eq(f.StartStop:GetText(),'Start')
        f.StartStop.scripts.OnClick();T.eq(f.StartStop:GetText(),'Stop');wallet(11500);T.advance(30);toggle()
        T.check(not f:IsShown());wallet(11000);T.advance(30)
        event('PARTY_KILL','Player-1','Creature-1')
        event('CHAT_MSG_MONEY','You loot 1 Gold, 2 Silver, 3 Copper.')
        event('QUEST_TURNED_IN',42,0,250)
        toggle()
        T.eq(f.values[1]:GetText(),'1')
        T.eq(f.values[3]:GetText(),A.Money(250));T.eq(f.values[4]:GetText(),A.Money(10203))
        T.eq(f.values[6]:GetText(),A.Money(10453*60));T.eq(f.values[7]:GetText(),A.Money(10453))
        f.StartStop.scripts.OnClick();T.eq(f.StartStop:GetText(),'Start');wallet(15000);T.advance(90)
        event('PARTY_KILL','Player-1','Creature-2');event('CHAT_MSG_MONEY','You loot 10 Gold.')
        T.eq(S:Elapsed(),60);T.eq(state.goldSession.quests,250);T.eq(state.goldSession.kills,1);T.eq(state.goldSession.raw,10203)
        f.StartStop.scripts.OnClick();wallet(12000);T.advance(10)
        S:Refresh();T.eq(f.values[7]:GetText(),A.Money(10453))
        local hist=A.FeatureState().walletHistory
        f.Clear.scripts.OnClick();T.check(f:IsShown() and not S.data.running);T.eq(S:Elapsed(),0)
        T.eq(S.data.kills,0);T.eq(S.data.raw,0);T.eq(S.data.quests,0);T.eq(A.FeatureState().walletHistory,hist)
        T.eq(#T.calls(),0)
    end)
end)

T.test('gold tracker preserves playtime across reloads and excludes offline changes and other characters',function()
    fixture(function(wallet,toggle,state)
        toggle();S:Start();event('CHAT_MSG_MONEY','Your share of the loot is 3 Silver.');wallet(10300);T.advance(12);toggle()
        S:Checkpoint();T.eq(state.goldSession.elapsed,12);T.check(state.goldSession.running)
        T.advance(3600)
        local old=GetMoney;GetMoney=function() return 25000 end
        S:Login();GetMoney=old
        T.check(not S.frame:IsShown());wallet(25100);T.advance(8);S:Stop()
        T.eq(S:Elapsed(),20);T.eq(S.data.raw,300)
        local scope=A.Market.scope
        A.Market.scope=scope:gsub('[^/]+$','Player-AltTracker');A.InitFeatures();S:Login()
        T.check(not S.data);toggle();T.eq(S.data.raw,0)
        A.Market.scope=scope;A.InitFeatures();S:Login()
        T.eq(S.data,state.goldSession);T.eq(S.data.raw,300);T.check(not S.frame:IsShown())
    end)
end)

local function settle()
    for i=1,20 do A.BackgroundTick(); S:Tick() end
end

T.test('gold tracker values personal loot from saved prices with a cold item cache',function()
    fixture(function(wallet,toggle)
        local one,multi=LOOT_ITEM_SELF,LOOT_ITEM_SELF_MULTIPLE
        LOOT_ITEM_SELF,LOOT_ITEM_SELF_MULTIPLE='Mine: %s.','Mine: %2$d x %1$s.'
        S.multi=nil
        local ok,err=pcall(function()
            T.archivePrice(77); A.ahOpen=false
            toggle();S:Start()
            event('CHAT_MSG_LOOT','Someone else: item:101.')
            event('CHAT_MSG_LOOT','Mine: 5 x |cff1eff00|Hitem:101|h[Cloth]|h|r.')
            event('CHAT_MSG_LOOT','Mine: |cffffffff|Hitem:102|h[Silk]|h|r.')
            settle()
            T.eq(S.data.items,6);T.eq(S.itemValue,385);T.eq(S.pricedCount,5)
            event('CHAT_MSG_MONEY','You loot 2 Silver.');event('QUEST_TURNED_IN',42,0,250)
            wallet(10450);S:Stop()
            T.eq(S.frame.values[7]:GetText(),A.Money(835))
            T.advance(1);T.archivePrice(19,{key=T.key(102)});settle()
            T.eq(S.itemValue,404);T.eq(S.pricedCount,6)
            T.eq(S.frame.values[7]:GetText(),A.Money(854));T.eq(#T.calls(),0)
            S:Clear();T.eq(S.itemValue,0);T.eq(#S.data.loot,0)
        end)
        LOOT_ITEM_SELF,LOOT_ITEM_SELF_MULTIPLE=one,multi
        S.multi=nil;T.check(ok,err)
    end)
end)

T.test('SW Farm counts stacked personal loot by rarity across hiding, pause, clear and reload',function()
    fixture(function(_,toggle)
        toggle();S:Start();toggle()
        local function award(id,quality,count)
            local prefix=quality==3 and '|cnIQ3:' or '|c'..A.ItemQualityHex(quality)
            event('CHAT_MSG_LOOT','You receive loot: '..prefix..'|Hitem:'..id..'|h[Drop]|h|rx'..count..'.')
        end
        award(83101,1,6);award(83101,1,3);award(83102,2,4);award(83103,3,2);award(83104,4,1)
        award(83105,0,7);award(83106,5,2)
        event('CHAT_MSG_LOOT','A friend receives loot: item:83102.')
        S:Pause();award(83103,3,6);toggle()
        local expected='|cffa335ee1|r  |cff0070dd2|r  |cff1eff004|r  |cffffffff9|r'
        T.eq(S.frame.values[2]:GetText(),expected);T.eq(S.data.items,25)
        S:Login();settle();T.eq(S.frame.values[2]:GetText(),expected)
        S:Clear();T.eq(T.plain(S.frame.values[2]:GetText()),'0  0  0  0');T.eq(S.data.items,0)
        T.eq(#T.calls(),0)
    end)
end)

T.test('existing farm sessions recover the rarity for all units from a later colored drop link',function()
    fixture(function(_,_,state)
        state.goldSession={visible=true,elapsed=5,items=120,quests=0,raw=0,kills=0,
            loot={{key=T.key(83110),count=120,link='item:83110'}},
            drops={{group=1,itemID=83110,count=1,link='|cffa335ee|Hitem:83110|h[Drop]|h|r'}}}
        S:Login();T.eq(T.plain(S.frame.values[2]:GetText()),'120  0  0  0')
        settle();S:Login();T.eq(T.plain(S.frame.values[2]:GetText()),'120  0  0  0');T.eq(#T.calls(),0)
    end)
end)

T.test('farm counts correct all earlier units once when rarity arrives after the drawer has rolled over',function()
    fixture(function(_,toggle)
        toggle();S:Start()
        for i=1,105 do event('CHAT_MSG_LOOT','You receive loot: item:83201x2.') end
        S:Refresh();T.eq(T.plain(S.frame.values[2]:GetText()),'0  0  0  0')
        event('CHAT_MSG_LOOT','You receive loot: |cnIQ2:|Hitem:83201|h[Drop]|h|r.')
        S:Pause();T.eq(T.plain(S.frame.values[2]:GetText()),'0  0  211  0')
        T.setupItem(83201,3,4,10)
        T.event('GET_ITEM_INFO_RECEIVED',83201,true);T.event('ITEM_DATA_LOAD_RESULT',83201,true);settle()
        T.eq(#S.data.drops,100);T.eq(T.plain(S.frame.values[2]:GetText()),'0  211  0  0')
        T.scan.item(83201).uncached=true;T.scan.info(83201,nil);S:Login();settle()
        T.eq(T.plain(S.frame.values[2]:GetText()),'0  211  0  0');T.eq(#T.calls(),0)
    end)
end)

T.test('gold tracker reads the personal share in localized guild loot messages',function()
    fixture(function(_,toggle)
        local guild,split,small=YOU_LOOT_MONEY_GUILD,LOOT_MONEY_SPLIT_GUILD,COPPER_AMOUNT
        YOU_LOOT_MONEY_GUILD='Guild gets %2$s and you loot %1$s.'
        LOOT_MONEY_SPLIT_GUILD='Your share of the loot is %s. (%s to vault).'
        COPPER_AMOUNT='%d Kupfer'
        S.coinRules=nil
        local ok,err=pcall(function()
            toggle();S:Start()
            event('CHAT_MSG_MONEY','Guild gets 20 Gold and you loot 4 Kupfer.')
            event('CHAT_MSG_MONEY','Your share of the loot is 2 Silver. (10 Gold to vault).')
            event('CHAT_MSG_MONEY','Someone else loots 1 Gold.')
            event('CHAT_MSG_SYSTEM','Received 90 Gold.')
            T.eq(S.data.raw,204)
        end)
        YOU_LOOT_MONEY_GUILD,LOOT_MONEY_SPLIT_GUILD,COPPER_AMOUNT=guild,split,small
        S.coinRules=nil;T.check(ok,err)
    end)
end)

T.test('gold tracker counts credited mobs and recognizes a restricted PvE kill',function()
    fixture(function(_,toggle)
        local instance,secret=IsInInstance,issecretvalue
        local kind='party'
        local restricted={}
        IsInInstance=function() return kind~='none',kind end
        issecretvalue=function(v) return v==restricted end
        local ok,err=pcall(function()
            toggle();S:Start()
            event('PARTY_KILL','Player-You','Creature-1')
            event('PARTY_KILL','Pet-Yours','Vehicle-1')
            event('PARTY_KILL','Player-Party',restricted)
            event('UNIT_DIED','Creature-1');event('CHAT_MSG_COMBAT_XP_GAIN','XP')
            event('PARTY_KILL','Player-Party','Player-Opponent')
            event('PARTY_KILL','Player-Party','Pet-Opponent')
            kind='pvp';event('PARTY_KILL','Player-Party',restricted)
            event('CHAT_MSG_MONEY',restricted);event('QUEST_TURNED_IN',123,0,restricted)
            T.eq(S.data.kills,3);T.eq(S.data.raw,0);T.eq(S.data.quests,0)
        end)
        IsInInstance,issecretvalue=instance,secret;T.check(ok,err)
    end)
end)

T.test('gold tracker discards coins from identified non-mob loot sources',function()
    fixture(function(_,toggle)
        local count,slotType,sources=GetNumLootItems,GetLootSlotType,GetLootSourceInfo
        local guid='GameObject-Chest'
        GetNumLootItems=function() return guid and 1 or 0 end
        GetLootSlotType=function() return Enum and Enum.LootSlotType and Enum.LootSlotType.Money or LOOT_SLOT_MONEY or 2 end
        GetLootSourceInfo=function() return guid,1 end
        local ok,err=pcall(function()
            toggle();S:Start()
            event('LOOT_READY');guid=nil;event('LOOT_OPENED');event('CHAT_MSG_MONEY','You loot 90 Gold.')
            event('LOOT_CLOSED');event('CHAT_MSG_MONEY','You loot 90 Gold.')
            guid='Creature-1';event('LOOT_READY');event('CHAT_MSG_MONEY','You loot 3 Copper.')
            event('LOOT_CLOSED');event('CHAT_MSG_MONEY','Your share of the loot is 9 Copper.')
            T.eq(S.data.raw,12)
        end)
        GetNumLootItems,GetLootSlotType,GetLootSourceInfo=count,slotType,sources;T.check(ok,err)
    end)
end)

T.test('gold tracker retains old sessions without guessing the source of wallet gains',function()
    fixture(function(wallet,toggle,state)
        state.goldSession={visible=false,running=true,elapsed=30,gained=990000,spent=300,quests=50,
            items=2,vendor=24,pending={},unpriced=0}
        S:Login();toggle()
        T.eq(S:Elapsed(),30);T.eq(S.data.kills,0);T.eq(S.data.raw,0);T.eq(S.data.items,2)
        T.eq(S.frame.values[7]:GetText(),A.Money(50));T.eq(T.plain(S.frame.values[2]:GetText()),'0  0  0  0');T.eq(S.pricedCount,0)
        wallet(11000);event('CHAT_MSG_MONEY','You loot 1 Silver.');S:Checkpoint();S:Login()
        T.eq(S.data.raw,100);T.eq(S.frame.values[7]:GetText(),A.Money(150))
        T.eq(#S.data.drops,0)
    end)
end)

T.test('gold tracker pause preserves its session across hiding and reloads',function()
    fixture(function(_,toggle,state)
        toggle()
        local f = S.frame
        T.eq(f.StartStop:GetText(),'Start'); T.check(not rawget(f,'Start') and not rawget(f,'Stop'))
        T.eq(f.Pause:GetText(),'P'); T.eq(f.Clear:GetText(),'CLR')
        T.check(not f.Pause.enabled)
        f.StartStop.scripts.OnClick(); T.advance(10)
        event('CHAT_MSG_LOOT','You receive loot: item:101.')
        event('CHAT_MSG_MONEY','You loot 3 Silver.')
        f.Pause.scripts.OnClick(); T.check(S.data.paused and not S.data.running)
        T.eq(f.sessionStatus:GetText(),'Paused'); T.check(f.Pause.enabled); T.eq(f.StartStop:GetText(),'Stop')
        toggle(); T.advance(60)
        event('CHAT_MSG_LOOT','You receive loot: item:102.'); event('PARTY_KILL','Player-1','Creature-1')
        event('QUEST_TURNED_IN',42,0,200); event('CHAT_MSG_MONEY','You loot 2 Gold.')
        S:Checkpoint(); S:Login(); T.advance(120); toggle(); T.eq(f.StartStop:GetText(),'Stop')
        T.eq(S:Elapsed(),10); T.eq(#state.goldSession.drops,1)
        T.eq(S.data.raw,300); T.eq(S.data.quests,0); T.eq(S.data.kills,0)
        f.Pause.scripts.OnClick(); T.advance(5); f.Pause.scripts.OnClick()
        f.StartStop.scripts.OnClick(); T.check(not S.data.paused and not f.Pause.enabled); T.eq(f.StartStop:GetText(),'Start')
        T.eq(S:Elapsed(),15); T.eq(S.data.items,1)
        f.StartStop.scripts.OnClick(); T.advance(2); T.eq(S:Elapsed(),17)
        f.Clear.scripts.OnClick(); T.eq(#S.data.drops,0); T.eq(S:Elapsed(),0); T.eq(f.StartStop:GetText(),'Start')
    end)
end)

T.test('SW Farm animates only the visible Running label and respects glow settings',function()
    fixture(function(_,toggle)
        A.options.glow = true
        toggle()
        local f = S.frame
        T.eq(f.sessionStatus:GetText(),'Stopped'); T.eq(f:GetScript('OnUpdate'),nil)
        S:Start()
        local first = f.sessionStatus:GetText()
        T.eq(T.plain(first),'Running'); T.eq(f.clock:GetText(),'00:00:00')
        local function checkWave(text)
            local colors, count, peak = {}, 0, 0
            for red,green,blue in text:gmatch('|cff(%x%x)(%x%x)(%x%x)') do
                local r,g,b = tonumber(red,16),tonumber(green,16),tonumber(blue,16)
                local high,low = math.max(r,g,b),math.min(r,g,b)
                T.check(low <= .49 * high, 'Running wave lost saturation')
                if b == high then T.check(g >= .42 * high, 'Blue letter is too dark') end
                colors[red..green..blue] = true
                peak = math.max(peak,high)
            end
            for _ in pairs(colors) do count = count + 1 end
            T.eq(count,7)
            return peak
        end
        local bright = checkWave(first)
        T.advance(1); f:GetScript('OnUpdate')(f,.1)
        local nextText = f.sessionStatus:GetText()
        T.check(first ~= nextText); T.eq(T.plain(nextText),'Running')
        A.options.glowBrightness = .15; f:GetScript('OnUpdate')(f,.1)
        T.check(checkWave(f.sessionStatus:GetText()) < bright)
        S:Tick(); T.eq(f.clock:GetText(),'00:00:01')
        A.options.glow = false; S:Refresh()
        T.eq(f.sessionStatus:GetText(),'Running'); T.eq(f:GetScript('OnUpdate'),nil)
        A.options.glow = true; S:Refresh()
        toggle(); T.eq(f:GetScript('OnUpdate'),nil)
        toggle(); T.check(f:GetScript('OnUpdate'))
        S:Pause(); T.eq(f.sessionStatus:GetText(),'Paused'); T.eq(f:GetScript('OnUpdate'),nil)
        S:Pause(); T.check(f:GetScript('OnUpdate'))
        S:Stop(); T.eq(f.sessionStatus:GetText(),'Stopped'); T.eq(f:GetScript('OnUpdate'),nil)
    end)
end)

T.test('gold tracker drawer lists personal drops newest first and keeps the reader in place',function()
    fixture(function(_,toggle)
        toggle(); local f=S.frame
        T.check(not S.data.historyOpen and f.historyToggle.down:IsShown())
        f.historyToggle.scripts.OnClick()
        local panel=f.dropsPanel
        T.check(panel:IsShown() and f.historyToggle.up:IsShown()); T.eq(panel.hint:GetText(),'No drops recorded yet')
        f.StartStop.scripts.OnClick()
        local function take(i)
            local link='|cff1eff00|Hitem:'..i..'|h[Drop '..i..']|h|r'
            event('CHAT_MSG_LOOT','You receive loot: '..link..'x2.')
        end
        for i=1,8 do take(i) end
        event('CHAT_MSG_LOOT','A friend receives loot: item:500.')
        take(8); S:Refresh()
        T.eq(#S.data.drops,9); T.eq(#panel.rows,6); T.eq(panel.rows[1].drop.itemID,8)
        T.eq(rawget(panel.rows[1],'source'),nil); T.eq(f.layoutWidth,246)
        T.eq(panel.rows[2].drop.itemID,8); T.eq(panel.rows[1].qty:GetText(),'2')
        T.eq(T.plain(panel.rows[1].label:GetText()),'Drop 8')
        panel.rows[1].scripts.OnMouseWheel(nil,-1); panel.scripts.OnMouseWheel(nil,-1)
        T.eq(panel.rows[1].drop.itemID,7)
        take(9); S:Refresh(); T.eq(panel.rows[1].drop.itemID,7)
        panel.scripts.OnMouseWheel(nil,100); T.eq(panel.rows[1].drop.itemID,9)
        f.historyToggle.scripts.OnClick(); T.check(not panel:IsShown())
        for i=10,113 do take(i) end
        S:Refresh(); T.eq(#S.data.drops,100); T.eq(S.data.items,228)
        f.historyToggle.scripts.OnClick(); T.eq(panel.rows[1].drop.itemID,113)
        panel.scripts.OnMouseWheel(nil,-200); T.eq(panel.rows[6].drop.itemID,14)
        S:Checkpoint(); S:Login(); T.check(S.data.historyOpen and panel:IsShown())
        T.eq(panel.rows[1].drop.itemID,113)
        f.Clear.scripts.OnClick(); T.eq(#S.data.drops,0)
        T.check(panel:IsShown() and not panel.rows[1]:IsShown())
    end)
end)

T.test('gold tracker reprices every stack and its hourly rate while paused and offline',function()
    fixture(function(_,toggle)
        A.ahOpen=false;T.setupItem(109,1,7,10)
        toggle(); local f=S.frame; f.StartStop.scripts.OnClick()
        local stack='You receive loot: |cffffffff|Hitem:109|h[Cloth]|h|rx4.'
        for i=1,105 do event('CHAT_MSG_LOOT',stack) end
        T.advance(60);f.historyToggle.scripts.OnClick();f.Pause.scripts.OnClick();settle()
        local row=f.dropsPanel.rows[1]
        T.eq(row.value:GetText(),A.Money(4*50)); T.eq(S.sources[row.drop.group],'Vendor')
        T.eq(S.itemValue,420*50); T.eq(S.data.items,420)
        T.eq(#S.data.drops,100);T.eq(#S.data.loot,1)
        T.archivePrice(nil,{key=T.key(109),checked=false,browsePrice=90});settle()
        T.eq(row.value:GetText(),A.Money(360));T.eq(S.sources[row.drop.group],'AH');T.eq(S.itemValue,420*90)
        T.eq(f.values[6]:GetText(),A.Money(420*90*60))
        T.advance(1);T.M:Remember(T.key(109),'Cloth',25,8);settle()
        T.eq(row.value:GetText(),A.Money(100));T.eq(S.itemValue,420*25)
        S:Login();settle();T.eq(S.itemValue,420*25);T.eq(S.pricedCount,420)
        T.advance(1);T.M:Remember(T.key(109),'Cloth',nil,0);settle()
        T.eq(row.value:GetText(),A.Money(4*50));T.eq(S.sources[row.drop.group],'Vendor')
        T.eq(S.itemValue,420*50);T.eq(S.pricedCount,420);T.eq(#T.calls(),0)
    end)
end)

T.test('gold tracker migrates known drops and pending units without counting them twice',function()
    fixture(function(_,_,state)
        T.scan.info(101,{quality=1})
        T.archivePrice(19)
        state.goldSession={visible=true,running=false,elapsed=200,items=18,quests=10,raw=20,kills=3,
            vendor=350,unpriced=10,drops={{itemID=101,link='item:101',count=2,value=350},
            {itemID=101,link='item:101',count=4}},pending={[101]={['item:101']=10}}}
        S:Login();settle()
        T.eq(S.pricedCount,12);T.eq(S.itemValue,12*19);T.eq(#S.data.drops,2)
        T.eq(T.plain(S.frame.values[2]:GetText()),'0  0  0  12');T.eq(S.data.items-S.pricedCount,6)
        S:Login();settle();T.eq(S.frame.values[7]:GetText(),A.Money(12*19+30))
    end)
end)

T.test('farm drops respect random suffixes and distinct auction variants',function()
    fixture(function(_,toggle)
        T.scan.info(101,{quality=2})
        local variant=T.key(101);variant.itemSuffix=-7;variant.itemLevel=11
        T.archivePrice(200,{key=variant})
        toggle();S:Start()
        event('CHAT_MSG_LOOT','You receive loot: item:101:0:0:0:0:0:-7.')
        event('CHAT_MSG_LOOT','You receive loot: item:101:0:0:0:0:0:-8.')
        settle();T.eq(S.pricedCount,1);T.eq(S.itemValue,200);T.eq(#S.data.loot,2)
        T.advance(1);variant=T.key(101);variant.itemSuffix=-7;variant.itemLevel=22
        T.archivePrice(999,{key=variant})
        T.advance(1);T.archivePrice(3,{key=T.key(404)})
        settle();T.eq(S.pricedCount,0);T.eq(S.itemValue,0)
    end)
end)

T.test('gray drop always uses its vendor sell price even if AH price is higher',function()
    fixture(function(_,toggle)
        A.ahOpen=false; T.setupItem(340,0,7,10); T.scan.item(340).vendor=12
        T.archivePrice(10000,{key=T.key(340)})
        toggle(); S:Start()
        event('CHAT_MSG_LOOT','You receive loot: |cff9d9d9d|Hitem:340|h[Broken fang]|h|rx3.')
        T.advance(60); S.frame.historyToggle.scripts.OnClick(); S:Pause(); settle()
        local row=S.frame.dropsPanel.rows[1]
        T.eq(S.sources[row.drop.group],'Vendor'); T.eq(row.value:GetText(),A.Money(36))
        T.eq(S.frame.values[5]:GetText(),A.Money(36)); T.eq(S.frame.values[6]:GetText(),A.Money(36*60))
        T.advance(1); T.M:Remember(T.key(340),'Broken fang',50000,4); settle()
        S:Login();settle()
        T.eq(S.sources[row.drop.group],'Vendor');T.eq(S.itemValue,36);T.eq(S.pricedCount,3);T.eq(#T.calls(),0)
    end)
end)

T.test('farm prices recover cold gray metadata while paused with drop history closed',function()
    fixture(function(_,toggle)
        A.ahOpen=false; T.archivePrice(9999,{key=T.key(341)})
        toggle(); S:Start()
        event('CHAT_MSG_LOOT','You receive loot: |cnIQ0:|Hitem:341|h[Broken claw]|h|rx2.')
        S:Pause();settle();T.eq(S.itemValue,0);T.eq(S.pricedCount,0)
        T.setupItem(341,0,7,10);T.scan.item(341).vendor=17
        T.event('GET_ITEM_INFO_RECEIVED',341,true);T.event('ITEM_DATA_LOAD_RESULT',341,true);settle()
        T.eq(S.itemValue,34);T.eq(S.pricedCount,2)
        S.frame.historyToggle.scripts.OnClick()
        T.eq(S.frame.dropsPanel.rows[1].value:GetText(),A.Money(34));T.eq(#T.calls(),0)
    end)
end)

T.test('same-price changes update the source and unsellable drops stay unpriced',function()
    fixture(function(_,toggle)
        A.ahOpen=false;T.setupItem(342,2,4,10);T.scan.item(342).vendor=42
        T.setupItem(343,1,7,10);T.scan.item(343).vendor=0
        toggle();S:Start()
        event('CHAT_MSG_LOOT','You receive loot: item:343.')
        event('CHAT_MSG_LOOT','You receive loot: item:342x2.')
        S.frame.historyToggle.scripts.OnClick();S:Stop();settle()
        local rows=S.frame.dropsPanel.rows
        T.eq(S.sources[rows[2].drop.group],nil);T.eq(rows[2].value:GetText(),'--')
        T.eq(S.sources[rows[1].drop.group],'Vendor');T.eq(S.itemValue,84)
        T.archivePrice(42,{key=T.key(342)});settle()
        T.eq(S.sources[rows[1].drop.group],'AH');T.eq(S.pricedCount,2);T.eq(S.itemValue,84)
        T.advance(1);T.M:Remember(T.key(342),'Gear',nil,0);settle()
        T.eq(S.sources[rows[1].drop.group],'Vendor');T.eq(S.itemValue,84);T.eq(#T.calls(),0)
    end)
end)

T.test('farm controls use equal gaps and give CLR room at wider font metrics',function()
    fixture(function(_,toggle)
        local savedFrame,build=S.frame,A.CreateActionButton
        local widths={Start=26,Stop=32,P=8,CLR=27}
        S.frame=nil
        A.CreateActionButton=function(parent)
            local b=build(parent)
            local font=b:GetFontString()
            font.GetStringWidth=function()return widths[b:GetText()] or 0 end
            b.SetSize=function(self,w,h)self.testWidth,self.testHeight=w,h end
            return b
        end
        local ok,err=pcall(function()
            toggle();local f=S.frame
            local buttons={f.StartStop,f.Pause,f.Clear}
            local gap=f.Pause.point[4]
            for i,b in ipairs(buttons) do
                T.eq(b.testHeight,20)
                T.check(b.testWidth>=widths[b:GetText()]+10)
                if i>1 then
                    T.eq(b.point[1],'LEFT');T.eq(b.point[2],buttons[i-1]);T.eq(b.point[3],'RIGHT')
                    T.eq(b.point[4],gap);T.eq(b.point[5],0)
                end
            end
            T.eq(f.StartStop.testWidth,42); f.StartStop.scripts.OnClick()
            T.eq(f.StartStop:GetText(),'Stop'); T.eq(f.StartStop.testWidth,42)
            T.eq(f.Pause.testWidth,20);T.eq(f.Clear.testWidth,37);T.check(gap>0)
            T.check(f.layoutWidth>=f.controlsWidth)
        end)
        if S.frame then S.frame:Hide() end
        S.frame,A.CreateActionButton=savedFrame,build
        T.check(ok,err)
    end)
end)

T.test('live font changes resize farm rows and retain a running session and drop history',function()
    fixture(function(_,toggle)
        toggle()
        local f=S.frame
        f.StartStop.scripts.OnClick()
        f.historyToggle.scripts.OnClick()
        A.OpenSuite('Settings')
        local box=A.suite.fontSize
        local initialWidth=f.controlsWidth
        box:SetText('18');box.scripts.OnEnterPressed(box)
        T.eq(f.values[1].fontSize,18);T.eq(f.labels[1].fontSize,18)
        T.eq(f.labels[1].point[5]-f.labels[2].point[5],19)
        T.eq(f.dropsPanel.rows[1].label.fontSize,18)
        T.check(S.data.running and S.data.historyOpen and f.layoutWidth>=f.controlsWidth)
        T.eq(f.StartStop:GetText(),'Stop')
        box:SetText('13');box.scripts.OnEnterPressed(box)
        T.eq(f.controlsWidth,initialWidth);T.eq(f.labels[1].point[5]-f.labels[2].point[5],14)
    end)
end)

T.test('farm transparency changes the previous default once and preserves a later slider choice',function()
    fixture(function()
        A.db.farmTransparencyMigrated=nil; A.db.options.farmTransparency=80
        A.InitFeatures();T.eq(A.Option('farmTransparency'),20)
        A.options.farmTransparency=80;A.InitFeatures();T.eq(A.Option('farmTransparency'),80)
        A.db.farmTransparencyMigrated=nil; A.options.farmTransparency=47
        A.InitFeatures();T.eq(A.Option('farmTransparency'),47)
    end)
end)

T.test('main settings slider adjusts both farm backgrounds immediately and survives reloads',function()
    fixture(function(_,toggle)
        toggle();local f=S.frame; f.historyToggle.scripts.OnClick()
        A.OpenSuite('Settings');local suite=A.suite
        local slider=suite.farmTransparency;T.eq(slider.minimum,0);T.eq(slider.maximum,100)
        local tracker,drawer=f.background,f.dropsPanel.background
        local oldTracker,oldDrawer=rawget(tracker,'SetAlpha'),rawget(drawer,'SetAlpha')
        tracker.SetAlpha=function(self,n)self.opacity=n end
        drawer.SetAlpha=tracker.SetAlpha
        local ok,err=pcall(function()
            T.eq(A.Option('farmTransparency'),20);T.eq(slider:GetValue(),20)
            S:Login();T.near(tracker.opacity,.8);T.near(drawer.opacity,.8)
            slider:SetValue(0);T.eq(tracker.opacity,1);T.eq(drawer.opacity,1)
            slider:SetValue(100);T.eq(tracker.opacity,0);T.eq(drawer.opacity,0)
            slider:SetValue(35);T.eq(A.db.options.farmTransparency,35)
            T.check(suite.farmTransparencyLabel:GetText():find('35%',1,true))
            S:Clear();A.InitFeatures();S:Login()
            T.near(tracker.opacity,.65);T.near(drawer.opacity,.65)
            local profile=A.CaptureProfile()
            profile.options.farmTransparency=nil;T.check(A.StageProfile(profile,'Older profile'))
            T.check(A.ApplyProfile());T.eq(A.Option('farmTransparency'),35)
            profile.options.farmTransparency=101;T.check(not A.ValidateProfile(profile))
            profile.options.farmTransparency=65;T.check(A.StageProfile(profile,'New profile'))
            T.check(A.ApplyProfile());T.near(tracker.opacity,.35);T.near(drawer.opacity,.35)
        end)
        tracker.SetAlpha,drawer.SetAlpha=oldTracker,oldDrawer
        T.check(ok,err)
    end)
end)
