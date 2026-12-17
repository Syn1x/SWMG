local T = ...
local A, test, eq, check = T.A, T.test, T.eq, T.check
local item = "|cff1eff00|Hitem:101:0:0:0|h[Green Vest]|h|r"
local function fixture(run)
    T.reset();A.saleQuantityState=nil
    local oldChat, oldEnum, oldFormat, oldSound = DEFAULT_CHAT_FRAME, Enum, ERR_AUCTION_SOLD_S, PlaySound
    local messages,sounds = {},{}
    PlaySound=function(id,channel)sounds[#sounds+1]={id=id,channel=channel}end
    DEFAULT_CHAT_FRAME = {AddMessage = function(_, text) messages[#messages + 1] = text end}
    Enum = {AuctionHouseNotification = {AuctionSold = 4, AuctionWon = 2, AuctionExpired = 5, AuctionRemoved = 1}}
    ERR_AUCTION_SOLD_S = "Your auction of %s sold."
    local ok, err = xpcall(function() run(messages,sounds) end, debug.traceback)
    DEFAULT_CHAT_FRAME, Enum, ERR_AUCTION_SOLD_S = oldChat, oldEnum, oldFormat
    PlaySound=oldSound
    A.saleAlertReceipts = nil
    if not ok then error(err) end
end
local function modern(value)
    T.event("AUCTION_HOUSE_SHOW_NOTIFICATION", Enum.AuctionHouseNotification.AuctionSold, value or item)
end
local function legacy(value)
    T.event("CHAT_MSG_SYSTEM", string.format(ERR_AUCTION_SOLD_S, value or "Green Vest"))
end
local function stampColor(message)
    return assert(message:match("^|cff(%x%x%x%x%x%x)%[%d%d:%d%d:%d%d%]|r "))
end

test("auction sale alerts work outside AH with colored item links and no queries or accounting changes", function()
    fixture(function(messages)
        A.ahOpen = false
        if A.suite then A.suite:Hide() end
        local revision, ledger = A.uiRevision, A.ledgerRevision
        local professionEvent, refresh = A.Profession.Event, A.RefreshSuite
        A.Profession.Event = function() error("Sale alerts must not run profession work") end
        A.RefreshSuite = function() error("Sale alerts must not redraw the suite") end
        local ok, err = pcall(modern)
        A.Profession.Event, A.RefreshSuite = professionEvent, refresh
        check(ok, err); eq(#messages, 1)
        eq(messages[1]:find("|cff"..stampColor(messages[1]).."["..date("%H:%M:%S",time()).."]|r |cff5fe3a1Sold:|r ",1,true),1)
        check(messages[1]:find(item,1,true))
        check(not messages[1]:find("profit", 1, true))
        eq(#T.calls(), 0); eq(#A.FeatureState().ledger, 0)
        eq(A.uiRevision, revision); eq(A.ledgerRevision, ledger)
    end)
end)
test("sale timestamps cycle once per displayed sale even within one second",function()
    fixture(function(messages)
        local seen,stamp={},date("%H:%M:%S",time())
        for i=1,12 do
            modern()
            if i==1 then legacy() end
            eq(#messages,i)
            local color=stampColor(messages[i])
            check(not seen[color]); seen[color]=true
            check(messages[i]:find("["..stamp.."]|r |cff5fe3a1Sold:|r ",1,true))
        end
        modern()
        eq(stampColor(messages[13]),stampColor(messages[1]))
        eq(#T.calls(),0)
    end)
end)
test("sale alert previews follow the timestamp colors and Rainbow accents setting",function()
    fixture(function(messages)
        A.options.glow=false
        modern(); A.TestSaleChat()
        eq(stampColor(messages[1]),"a8bde5"); eq(stampColor(messages[2]),"a8bde5")
        A.options.glow=true
        A.TestSaleChat(); A.TestSaleChat()
        check(stampColor(messages[3])~=stampColor(messages[4]))
        check(messages[4]:find("]|r |cff5fe3a1Test:|r ",1,true))
    end)
end)
test("sale icons sit before intact links and a missing icon never suppresses chat or sound",function()
    fixture(function(messages,sounds)
        local icon,instant,info=C_Item.GetItemIconByID,C_Item.GetItemInfoInstant,C_Item.GetItemInfo
        local requested
        C_Item.GetItemIconByID=function(id)requested=id;return 456789 end
        modern()
        C_Item.GetItemIconByID=nil
        C_Item.GetItemInfoInstant=function()return 101,"Armor","Cloth","INVTYPE_CHEST",987654 end
        modern()
        C_Item.GetItemInfoInstant=nil;C_Item.GetItemInfo=function()end
        modern()
        C_Item.GetItemIconByID=function()error("Icon unavailable")end
        modern()
        C_Item.GetItemIconByID,C_Item.GetItemInfoInstant,C_Item.GetItemInfo=icon,instant,info
        eq(requested,101);eq(#messages,4);eq(#sounds,4);eq(#T.calls(),0)
        check(messages[1]:find("Sold:|r |T456789:14:14",1,true))
        check(messages[2]:find("Sold:|r |T987654:14:14",1,true))
        for i=1,2 do check(messages[i]:find("|t "..item,1,true)) end
        for i=3,4 do check(messages[i]:find("Sold:|r "..item,1,true)) end
    end)
end)
test("only server sale notices produce auction alerts", function()
    fixture(function(messages)
        for _, kind in ipairs({1, 2, 3, 5, 999}) do
            T.event("AUCTION_HOUSE_SHOW_NOTIFICATION", kind, item)
        end
        modern(""); modern({}); T.event("AUCTION_HOUSE_SHOW_NOTIFICATION", 4)
        T.event("CHAT_MSG_SYSTEM", "Your auction of Green Vest expired.")
        A.AuctionSaleAlert("CHAT_MSG_WHISPER", "Your auction of Green Vest sold.")
        eq(#messages, 0); eq(A.saleAlertReceipts, nil); eq(#T.calls(), 0)
    end)
end)
test("duplicate modern and system sale events are paired in either order", function()
    fixture(function(messages)
        modern(); legacy(); eq(#messages, 1)
        legacy(); modern(); eq(#messages, 2)
        modern(); modern(); legacy(); legacy(); eq(#messages, 4)
        eq(#A.saleAlertReceipts, 4); eq(#T.calls(), 0)
    end)
end)
test("multiple genuine same-item sales are never throttled as duplicates", function()
    fixture(function(messages)
        modern(); modern(); modern(); eq(#messages, 3)
        T.advance(3)
        legacy(); legacy(); eq(#messages, 5)
        modern(); modern(); eq(#messages, 5)
        T.advance(3); legacy(); eq(#messages, 6)
    end)
end)
test("legacy sale parsing supports localized punctuation and positional names without modern enums", function()
    fixture(function(messages)
        Enum = nil
        ERR_AUCTION_SOLD_S = "Vente (AH)+ : %s !"
        T.event("CHAT_MSG_SYSTEM", "Vente (AH)+ : Robe verte !")
        eq(#messages, 1); check(messages[1]:find("Robe verte", 1, true))
        T.event("CHAT_MSG_SYSTEM", "prefix Vente (AH)+ : Robe verte !"); eq(#messages, 1)
        ERR_AUCTION_SOLD_S = "Vendu : %1$s."
        T.event("CHAT_MSG_SYSTEM", "Vendu : Robe verte."); eq(#messages, 2)
        ERR_AUCTION_SOLD_S = nil
        T.event("CHAT_MSG_SYSTEM", "Vendu : Robe verte."); eq(#messages, 2)
    end)
end)
test("sale alerts have bounded session-only duplicate memory and stay idle between events", function()
    fixture(function(messages)
        for i = 1, 100 do modern("Item " .. i) end
        eq(#messages, 100); eq(#A.saleAlertReceipts, 64)
        T.advance(3); modern("Another item"); eq(#A.saleAlertReceipts, 1)
        eq(A.db.saleAlertReceipts, nil); eq(A.FeatureState().saleAlertReceipts, nil)
        eq(#T.calls(), 0)
    end)
end)
test("sale chat preference defaults on and disabling it is preserved through settings initialization", function()
    fixture(function(messages)
        check(A.Option("saleAlerts"))
        A.OpenSuite("Settings"); local button = A.suite.optionButtons.saleAlerts
        check(button and button:GetText():find("ON", 1, true))
        button.scripts.OnClick(); eq(A.Option("saleAlerts"), false); eq(A.db.options.saleAlerts, false)
        A.InitFeatures(); eq(A.Option("saleAlerts"), false)
        modern(); legacy(); eq(#messages, 0); eq(A.saleAlertReceipts, nil)
        button.scripts.OnClick(); modern(); eq(#messages, 1)
    end)
end)
test("reading and rereading settled sale mail never repeats live sale chat alerts", function()
    fixture(function(messages)
        modern()
        local oldCount, oldHeader, oldInvoice = GetInboxNumItems, GetInboxHeaderInfo, GetInboxInvoiceInfo
        GetInboxNumItems = function() return 1, 1 end
        GetInboxHeaderInfo = function() return nil, nil, "Auction House", "Auction successful: Green Vest", 970, 0, 30 end
        GetInboxInvoiceInfo = function() return "seller", "Green Vest", "Buyer", 1000, 1000, 20, 50, nil, nil, nil, 1 end
        A.mailOpen = true
        local ok, err = pcall(function() A.ScanMailbox(); A.ScanMailbox() end)
        GetInboxNumItems, GetInboxHeaderInfo, GetInboxInvoiceInfo = oldCount, oldHeader, oldInvoice
        A.mailOpen = false
        check(ok, err); eq(#messages, 1); eq(#A.FeatureState().ledger, 1)
        eq(A.FeatureState().ledger[1].kind, "Sale"); eq(A.FeatureState().ledger[1].proceeds, 950)
        eq(#T.calls(), 0)
    end)
end)

local function chatFixture(run)
    fixture(function(messages,sounds)
        local names = {"GetChatWindowInfo", "NUM_CHAT_WINDOWS"}
        for i = 1, 6 do names[#names + 1] = "ChatFrame" .. i end
        local old = {}; for _, name in ipairs(names) do old[name] = _G[name] end
        local scope = A.Market.scope
        local windows = {
            [1] = {name = "General", shown = true},
            [2] = {name = "Combat Log", shown = true},
            [3] = {name = "Auctions", shown = false, docked = 1},
            [4] = {name = "Closed tab", shown = false, docked = 0},
            [5] = {name = "Whisper", shown = true, temporary = true},
        }
        local output = {[1] = messages}
        NUM_CHAT_WINDOWS = 6
        for i = 1, 6 do
            output[i] = output[i] or {}
            local inbox = output[i]
            _G["ChatFrame" .. i] = windows[i] and {isTemporary = windows[i].temporary,
                AddMessage = function(_, text) inbox[#inbox + 1] = text end} or nil
        end
        ChatFrame1 = DEFAULT_CHAT_FRAME
        GetChatWindowInfo = function(id)
            local w = windows[id]
            if w then return w.name, 12, 1, 1, 1, 1, w.shown, false, w.docked end
        end
        local ok, err = xpcall(function() run(messages, output, windows,sounds) end, debug.traceback)
        A.CloseActionMenu()
        for _, name in ipairs(names) do _G[name] = old[name] end
        A.Market.scope = scope; A.InitFeatures()
        if not ok then error(err) end
    end)
end

test("sale chat choices include inactive docked tabs and exclude closed temporary and missing windows", function()
    chatFixture(function()
        local choices = A.SaleChatChoices()
        eq(#choices, 4); eq(choices[1].value, 0); eq(choices[1].text, "Default chat")
        eq(choices[4].value, 3); eq(choices[4].text, "Auctions (3)")
        eq(#T.calls(), 0)
    end)
end)
test("sale chat dropdown routes only sale alerts and retains selection after initialization", function()
    chatFixture(function(messages, output)
        A.OpenSuite("Settings")
        local dropdown = A.suite.saleChatWindow
        check(dropdown and dropdown.faDropdown)
        dropdown.scripts.OnClick(); T.choose("Auctions (3)")
        eq(A.ViewChoice("saleChatWindow"), 3)
        eq(A.suite.saleChatWindow:GetText(), "Sale alerts: Auctions (3)")
        A.InitFeatures(); eq(A.ViewChoice("saleChatWindow"), 3)
        modern(); legacy()
        eq(#output[3], 1); eq(#messages, 0)
        check(output[3][1]:find(item, 1, true))
        A.Print("Regular addon message"); eq(#messages, 1); eq(#output[3], 1)
        check(messages[1]:find("SWMG:",1,true))
        eq(#T.calls(), 0)
        dropdown.scripts.OnClick(); T.choose("Default chat"); modern()
        eq(#messages, 2); eq(#output[3], 1)
    end)
end)
test("sale chat destination is saved per character instead of changing other characters", function()
    chatFixture(function(messages, output)
        local scope = A.Market.scope
        check(A.SaveViewChoice("saleChatWindow", 3))
        A.Market.scope = scope .. "-Alt"; A.InitFeatures()
        eq(A.ViewChoice("saleChatWindow", 0), 0); modern()
        eq(#messages, 1); eq(#output[3], 0)
        A.Market.scope = scope; A.InitFeatures(); modern()
        eq(A.ViewChoice("saleChatWindow"), 3); eq(#output[3], 1)
    end)
end)
test("renamed selected chat windows retain delivery and update their displayed names", function()
    chatFixture(function(messages, output, windows)
        check(A.SaveViewChoice("saleChatWindow", 3))
        windows[3].name = "Sales log"
        A.OpenSuite("Settings")
        eq(A.suite.saleChatWindow:GetText(), "Sale alerts: Sales log (3)")
        modern(); eq(#output[3], 1); eq(#messages, 0)
    end)
end)
test("missing or closed sale chat tabs safely fall back without overwriting the saved selection", function()
    chatFixture(function(messages, output, windows)
        A.SaveViewChoice("saleChatWindow", 3)
        windows[3].docked = 0
        modern(); eq(#messages, 1); eq(#output[3], 0)
        A.OpenSuite("Settings"); check(A.suite.saleChatWindow:GetText():find("unavailable", 1, true))
        windows[3].docked = 1; ChatFrame3 = nil
        modern(); eq(#messages, 2); eq(A.ViewChoice("saleChatWindow"), 3)
        ChatFrame3 = {isTemporary = true, AddMessage = function() error("Temporary chat must not receive saved alerts") end}
        modern(); eq(#messages, 3)
    end)
end)
test("invalid saved sale chat preferences and missing chat APIs fall back to the default window", function()
    chatFixture(function(messages)
        for _, value in ipairs({-1, 1.5, 51, math.huge, "3"}) do
            check(not A.SaveViewChoice("saleChatWindow", value))
        end
        A.SaveViewChoice("saleChatWindow", 3)
        A.FeatureState().filters.views.saleChatWindow = 0/0
        modern(); eq(#messages, 1)
        A.SaveViewChoice("saleChatWindow", 3); GetChatWindowInfo = nil
        eq(#A.SaleChatChoices(), 1); modern(); eq(#messages, 2)
        eq(#T.calls(), 0)
    end)
end)


local function formatted(value)
    T.event("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION",Enum.AuctionHouseNotification.AuctionSold,value or item)
end

test("formatted auction sales reach the chosen chat away from AH without queries or accounting changes",function()
    chatFixture(function(messages,output)
        A.SaveViewChoice('saleChatWindow',3);A.ahOpen=false
        local revision,ledger=A.uiRevision,A.ledgerRevision
        formatted();eq(#output[3],1);eq(#messages,0)
        check(output[3][1]:gsub('|T.-|t ',''):find('Sold:|r '..item,1,true))
        local original=output[3][1]
        check(original:find('['..date('%H:%M:%S',time())..']',1,true))
        T.advance(65);eq(output[3][1],original)
        check(A.Market.ownedDirty);eq(A.Market.ownedDirty.scope,A.Market.scope)
        eq(#T.calls(),0);eq(#A.FeatureState().ledger,0)
        eq(A.uiRevision,revision);eq(A.ledgerRevision,ledger)
    end)
end)

test("plain formatted and system sale duplicates print once in every arrival order",function()
    local orders={{modern,formatted,legacy},{modern,legacy,formatted},{formatted,modern,legacy},
        {formatted,legacy,modern},{legacy,modern,formatted},{legacy,formatted,modern}}
    for _,order in ipairs(orders)do fixture(function(messages)
        for _,send in ipairs(order)do send()end;eq(#messages,1)
        for _,send in ipairs(order)do send()end;eq(#messages,2)
        eq(#T.calls(),0);eq(#A.FeatureState().ledger,0)
    end)end
end)

test("multiple formatted sales of the same item are retained while all companion notices are paired",function()
    fixture(function(messages)
        for _=1,3 do formatted()end;eq(#messages,3)
        for _=1,3 do modern()end;for _=1,3 do legacy()end;eq(#messages,3)
        T.advance(3);formatted();eq(#messages,4);eq(#A.saleAlertReceipts,1)
    end)
end)

test("formatted non-sales invalid payloads and disabled alerts never print a sale",function()
    fixture(function(messages)
        for _,kind in ipairs({1,2,3,5,999})do T.event('AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION',kind,item)end
        formatted('');formatted({});T.event('AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION',4)
        eq(#messages,0);check(not A.saleAlertReceipts)
        A.options.saleAlerts=false;formatted();eq(#messages,0);check(not A.saleAlertReceipts)
        check(A.Market.ownedDirty);eq(#T.calls(),0)
    end)
end)

test("sale-chat menu test verifies the selected destination without fabricating a sale or changing preferences",function()
    chatFixture(function(messages,output)
        A.SaveViewChoice('saleChatWindow',3);A.OpenSuite('Settings')
        local f=A.suite;local calls=#T.calls();A.Market.ownedDirty=nil
        f.saleChatWindow.scripts.OnClick();T.choose('Send test message')
        eq(#output[3],1);eq(#messages,0)
        check(output[3][1]:find('Test:',1,true));check(not output[3][1]:find('Sold:',1,true))
        check(output[3][1]:find('|TInterface\\Icons\\INV_Potion_76:14:14',1,true))
        check(output[3][1]:find('|cffffd166x5|r',1,true))
        check(output[3][1]:find('['..date('%H:%M:%S',time())..']',1,true))
        check(f.settingsStatus:GetText():find('Test sent to Auctions (3)',1,true))
        eq(A.ViewChoice('saleChatWindow'),3);check(A.Option('saleAlerts'))
        check(not A.saleAlertReceipts and not A.Market.ownedDirty)
        eq(#A.FeatureState().ledger,0);eq(#T.calls(),calls)
        formatted();eq(#output[3],2)
    end)
end)

test("sale-chat test uses the existing fallback and explains disabled alerts without enabling them",function()
    chatFixture(function(messages,output,windows)
        A.SaveViewChoice('saleChatWindow',3);A.options.saleAlerts=false
        local status=A.TestSaleChat();eq(#output[3],1);eq(#messages,0)
        check(status:find('OFF',1,true));check(output[3][1]:find('OFF',1,true))
        eq(A.Option('saleAlerts'),false);eq(A.ViewChoice('saleChatWindow'),3)
        windows[3].docked=0;status=A.TestSaleChat();eq(#messages,1)
        check(status:find('selected tab unavailable',1,true));eq(#output[3],1)
        formatted();eq(#messages,1);eq(#output[3],1)
        eq(#T.calls(),0);eq(#A.FeatureState().ledger,0)
    end)
end)


test("sale sound plays once per confirmed sale across every notification order outside AH",function()
    local orders={{modern,formatted,legacy},{modern,legacy,formatted},{formatted,modern,legacy},
        {formatted,legacy,modern},{legacy,modern,formatted},{legacy,formatted,modern}}
    for _,order in ipairs(orders)do fixture(function(messages,sounds)
        A.ahOpen=false;check(A.Option('saleSound'));eq(A.Option('alertSound'),false)
        for _,send in ipairs(order)do send()end;eq(#sounds,1);eq(#messages,1);eq(sounds[1].id,891)
        for _=1,3 do formatted()end;eq(#sounds,4);eq(#messages,4)
        for _=1,3 do modern();legacy()end;eq(#sounds,4);eq(#messages,4)
        eq(#T.calls(),0);eq(#A.FeatureState().ledger,0)
    end)end
end)

test("sale sound toggle preserves chat and destination and persists separately from deal sound",function()
    chatFixture(function(messages,output,windows,sounds)
        A.SaveViewChoice('saleChatWindow',3);A.OpenSuite('Settings');local f=A.suite
        f.saleChatWindow.scripts.OnClick();T.choose('Sale sound: ON')
        eq(A.Option('saleSound'),false);eq(A.db.options.saleSound,false)
        A.InitFeatures();eq(A.Option('saleSound'),false);eq(A.Option('alertSound'),false)
        formatted();eq(#output[3],1);eq(#messages,0);eq(#sounds,0)
        eq(A.ViewChoice('saleChatWindow'),3);check(A.Option('saleAlerts'))
        f.saleChatWindow.scripts.OnClick();T.choose('Sale sound: OFF')
        formatted();eq(#output[3],2);eq(#sounds,1);eq(sounds[1].id,891)
        A.options.saleAlerts=false;formatted();eq(#sounds,1);eq(#output[3],2)
        eq(#T.calls(),0)
    end)
end)

test("test message previews the enabled sale sound without recording a sale",function()
    chatFixture(function(messages,output,windows,sounds)
        A.SaveViewChoice('saleChatWindow',3);A.OpenSuite('Settings');local f=A.suite
        f.saleChatWindow.scripts.OnClick();T.choose('Send test message')
        eq(#sounds,1);eq(sounds[1].id,891);eq(#output[3],1)
        check(not A.saleAlertReceipts);eq(#A.FeatureState().ledger,0)
        A.options.saleSound=false;A.TestSaleChat();eq(#sounds,1);eq(#output[3],2)
        A.options.saleSound=true;A.options.saleAlerts=false;A.TestSaleChat()
        eq(#sounds,1);eq(#output[3],3);eq(#T.calls(),0)
    end)
end)

test("missing or failing sale audio cannot interrupt chat or replay duplicate alerts",function()
    fixture(function(messages,sounds)
        local attempts=0;PlaySound=function()attempts=attempts+1;error('Audio unavailable')end
        formatted();modern();legacy();eq(attempts,1);eq(#messages,1)
        PlaySound=nil;formatted();eq(#messages,2)
        PlaySound=false;formatted();eq(#messages,3)
        eq(#T.calls(),0);eq(#A.FeatureState().ledger,0)
    end)
end)

T.reset()

local function quantityFixture(run)
    chatFixture(function(messages,output,windows,sounds)
        local api=C_AuctionHouse
        local oldCount,oldInfo,oldFull,oldTimer=api.GetNumOwnedAuctions,api.GetOwnedAuctionInfo,api.HasFullOwnedAuctionResults,C_Timer
        local rows,timers,full={}, {},true
        api.GetNumOwnedAuctions=function()return #rows end
        api.GetOwnedAuctionInfo=function(i)return rows[i]end
        api.HasFullOwnedAuctionResults=function()return full end
        C_Timer={After=function(delay,fn)eq(delay,.25);timers[#timers+1]=fn end}
        local function set(value,complete)rows=value;full=complete~=false end
        local function flush(seconds)
            T.advance(seconds or .3);local batch=timers;timers={};for _,fn in ipairs(batch)do fn()end
        end
        local ok,why=xpcall(function()run(messages,output,sounds,set,flush)end,debug.traceback)
        api.GetNumOwnedAuctions,api.GetOwnedAuctionInfo,api.HasFullOwnedAuctionResults,C_Timer=oldCount,oldInfo,oldFull,oldTimer
        A.saleQuantityState=nil
        check(ok,why)
    end)
end
local function portion(id,quantity,sold)
    return {auctionID=id,itemKey=T.key(101),itemLink=item,quantity=quantity,status=sold and 1 or 0,buyoutAmount=1234}
end
local function sold(id)T.event('AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION',Enum.AuctionHouseNotification.AuctionSold,item,id)end
local function hasQuantity(message,n)return message:find('|cffffd166x'..n..'|r',1,true)~=nil end

test('a plain sale notice can get its icon from the matched sold portion',function()
    quantityFixture(function(messages,output,sounds,set,flush)
        local old=C_Item.GetItemIconByID
        C_Item.GetItemIconByID=function(id)if id==101 then return 997733 end end
        set({portion(42,10)});A.CaptureSaleQuantities(true)
        set({portion(42,6),portion(42,4,true)});legacy();flush()
        C_Item.GetItemIconByID=old
        eq(#messages,1);eq(#sounds,1);check(hasQuantity(messages[1],4))
        check(messages[1]:find('|T997733:14:14',1,true));check(messages[1]:find('|t Green Vest',1,true))
        eq(#T.calls(),0)
    end)
end)

test('quantity alert uses the new sold portion rather than the remaining or original stack',function()
    quantityFixture(function(messages,output,sounds,set,flush)
        A.SaveViewChoice('saleChatWindow',3);A.ahOpen=false
        set({portion(42,20),portion(42,7,true)});A.CaptureSaleQuantities(true)
        set({portion(42,15),portion(42,7,true),portion(42,5,true)})
        sold(42);modern();legacy();eq(#output[3],0);flush()
        eq(#output[3],1);eq(#messages,0);eq(#sounds,1);check(hasQuantity(output[3][1],5))
        check(output[3][1]:find(item,1,true));check(not output[3][1]:gsub('|T.-|t',''):find('1234',1,true))
        eq(#T.calls(),0);eq(#A.FeatureState().ledger,0)
    end)
end)
test('system-first sale pairs its later auction ID and preserves the first timestamp',function()
    quantityFixture(function(messages,output,sounds,set,flush)
        set({portion(42,20)});A.CaptureSaleQuantities(true)
        local stamp=date('%H:%M:%S',time());legacy()
        set({portion(42,15),portion(42,5,true)});T.event('OWNED_AUCTIONS_UPDATED');sold(42);modern();flush(1.1)
        eq(#messages,1);eq(#sounds,1);check(hasQuantity(messages[1],5))
        check(messages[1]:find('['..stamp..']',1,true));check(messages[1]:find(item,1,true));eq(#T.calls(),0)
    end)
end)
test('subsequent partial sales report each new portion without reusing sold history',function()
    quantityFixture(function(messages,output,sounds,set,flush)
        set({portion(42,20)});A.CaptureSaleQuantities(true)
        set({portion(42,15),portion(42,5,true)});sold(42);flush();check(hasQuantity(messages[1],5))
        set({portion(42,13),portion(42,5,true),portion(42,2,true)});sold(42);flush();check(hasQuantity(messages[2],2))
        sold(42);flush();check(messages[3]:find('quantity unavailable',1,true));eq(#sounds,3);eq(#T.calls(),0)
    end)
end)
test('identical sold portions remain distinct while mixed new sizes remain ambiguous',function()
    quantityFixture(function(messages,output,sounds,set,flush)
        set({portion(42,20)});A.CaptureSaleQuantities(true)
        set({portion(42,10),portion(42,5,true),portion(42,5,true)});sold(42);sold(42);flush()
        eq(#messages,2);check(hasQuantity(messages[1],5));check(hasQuantity(messages[2],5))
        set({portion(42,5,true),portion(42,5,true),portion(42,2,true),portion(42,8,true)})
        sold(42);flush();check(messages[3]:find('quantity unavailable',1,true));eq(#T.calls(),0)
    end)
end)
test('old sold rows active quantities and auction IDs never become invented sale quantities',function()
    quantityFixture(function(messages,output,sounds,set,flush)
        set({portion(42,20),portion(42,7,true)});A.CaptureSaleQuantities(true)
        sold(42);flush();check(messages[1]:find('quantity unavailable',1,true))
        set({portion(42,20),portion(42,7,true),portion(99,5,true)});sold(42);flush()
        check(messages[2]:find('quantity unavailable',1,true));eq(#T.calls(),0)
    end)
end)
test('incomplete owned data cannot claim quantity and merged sold portions stay unknown',function()
    quantityFixture(function(messages,output,sounds,set,flush)
        set({portion(42,15),portion(42,5,true)});A.CaptureSaleQuantities(true)
        set({portion(42,13),portion(42,7,true)},false);sold(42);flush()
        check(messages[1]:find('quantity unavailable',1,true))
        set({portion(42,13),portion(42,7,true)});sold(42);flush()
        check(messages[2]:find('quantity unavailable',1,true));eq(#T.calls(),0)
    end)
end)
test('deferred sale delivery respects disabled alerts and changed character scopes',function()
    quantityFixture(function(messages,output,sounds,set,flush)
        set({});A.CaptureSaleQuantities(true);sold(42);A.options.saleAlerts=false;flush()
        eq(#messages,0);eq(#sounds,0);A.options.saleAlerts=true
        sold(42);local scope=A.Market.scope;A.Market.scope=scope..'-Other';flush();A.Market.scope=scope
        eq(#messages,0);eq(#sounds,0);eq(#T.calls(),0)
    end)
end)
test('unavailable owned-cache APIs preserve the sale alert and its sound',function()
    quantityFixture(function(messages,output,sounds,set,flush)
        local read=C_AuctionHouse.GetOwnedAuctionInfo
        set({portion(42,5,true)});C_AuctionHouse.GetOwnedAuctionInfo=function()error('Cache unavailable')end
        sold(42);flush();C_AuctionHouse.GetOwnedAuctionInfo=read
        eq(#messages,1);eq(#sounds,1);check(messages[1]:find('quantity unavailable',1,true));eq(#T.calls(),0)
    end)
end)
T.reset();A.saleQuantityState=nil
