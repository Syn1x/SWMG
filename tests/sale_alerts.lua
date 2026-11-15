local T = ...
local A, test, eq, check = T.A, T.test, T.eq, T.check
local item = "|cff1eff00|Hitem:101:0:0:0|h[Green Vest]|h|r"
local function fixture(run)
    T.reset()
    local oldChat, oldEnum, oldFormat = DEFAULT_CHAT_FRAME, Enum, ERR_AUCTION_SOLD_S
    local messages = {}
    DEFAULT_CHAT_FRAME = {AddMessage = function(_, text) messages[#messages + 1] = text end}
    Enum = {AuctionHouseNotification = {AuctionSold = 4, AuctionWon = 2, AuctionExpired = 5, AuctionRemoved = 1}}
    ERR_AUCTION_SOLD_S = "Your auction of %s sold."
    local ok, err = xpcall(function() run(messages) end, debug.traceback)
    DEFAULT_CHAT_FRAME, Enum, ERR_AUCTION_SOLD_S = oldChat, oldEnum, oldFormat
    A.saleAlertReceipts = nil
    if not ok then error(err) end
end
local function modern(value)
    T.event("AUCTION_HOUSE_SHOW_NOTIFICATION", Enum.AuctionHouseNotification.AuctionSold, value or item)
end
local function legacy(value)
    T.event("CHAT_MSG_SYSTEM", string.format(ERR_AUCTION_SOLD_S, value or "Green Vest"))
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
        check(messages[1]:find("Shadow Wizard Money Gang:", 1, true))
        check(messages[1]:find("Sold:|r " .. item, 1, true))
        check(not messages[1]:find("profit", 1, true))
        eq(#T.calls(), 0); eq(#A.FeatureState().ledger, 0)
        eq(A.uiRevision, revision); eq(A.ledgerRevision, ledger)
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
        eq(#A.saleAlertReceipts, 0); eq(#T.calls(), 0)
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

T.reset()
