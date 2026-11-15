local T = ...
local A, M, test, eq, check = T.A, T.M, T.test, T.eq, T.check
local AH, key = C_AuctionHouse, T.key
local function reset()
    T.reset(); M.history = {}; A.db.history = {[M.scope] = M.history}
    M.pumpingSequence = nil; A.craftCache, A.priceStatsCache, A.lastAuctionCache = nil, nil, nil
    if A.suite then A.suite:Hide() end
    if A.window then A.window:Hide() end
    T.bag(nil)
end
local function fields(lines)
    local result = {}; for _, line in ipairs(lines) do result[line[1]] = line[2] end; return result
end
local function noTransactions()
    for _, call in ipairs(T.calls()) do
        check(call.name ~= 'buyItem' and call.name ~= 'confirmPurchase' and call.name ~= 'startPurchase'
            and call.name ~= 'postItem' and call.name ~= 'postCommodity' and call.name ~= 'cancelAuction')
    end
end
test('a successful empty live query clears the current valuation and retains the last known tooltip price', function()
    reset(); T.archivePrice(450, {key = key(10940), at = time() - 10})
    eq(A.PriceStats(key(10940)).price, 450)
    local result = T.marketSearch(10940, true, {})
    eq(#result.rows, 0); check(not A.PriceStats(key(10940)).price)
    eq(A.PriceStats(key(10940)).quantity, 0); eq(#A.PriceHistory(key(10940)), 2)
    check(not A.MaterialQuotes()[10940]); eq(A.LastAuctionPrice(key(10940)).unit.price, 450)
    eq(fields(A.AuctionTooltipLines({key = key(10940), quantity = 20}))['AH last stack price (20)'], A.Money(9000))
    local history = M.history[A.Key(key(10940))]; eq(#history.points, 1); check(not history.price)
    M:Remember(key(10940), 'Dust', nil, 20); M:Remember(key(10940), 'Dust', nil, 0, true)
    eq(#history.points, 1); noTransactions()
end)
test('empty item buyout results invalidate crafting output prices without losing earlier observations', function()
    reset(); T.setupItem(10940, 1, 7, 1); T.archivePrice(100, {key = key(10940), at = time() - 10})
    T.archivePrice(1000, {key = key(101), at = time() - 10})
    T.marketSearch(101, false, {})
    local quote = A.CraftQuote({key = key(101), itemID = 101, link = 'item:101', name = 'Crafted item', output = 1, reagents = {{id = 10940, quantity = 1}}}, 1)
    check(not quote.price and not quote.profit); check(not A.PriceStats(key(101)).price)
    eq(A.LastAuctionPrice(key(101)).unit.price, 1000); noTransactions()
end)
local function finishBatches(limit)
    local updates = 0
    while M:Busy() do
        local seq, index = M.sequence, M.sequence.index
        T.tick(.1); updates = updates + 1; check(updates <= limit)
        if M.sequence == seq then check(seq.index - index <= 20) end
    end
    noTransactions()
end
test('five thousand unavailable shopping entries yield per frame and finish with accurate failure counts', function()
    reset(); M:SaveList('Review stress'); A.db.lists['Review stress'] = {}
    for id = 40000, 44999 do A.db.lists['Review stress'][#A.db.lists['Review stress'] + 1] = {key = key(id), name = 'Missing', quantity = 1, maximum = 0} end
    M:ScanList(); eq(#M.rows, 20); check(M:Busy()); finishBatches(251)
    eq(#M.rows, 5000); check(M.status:find('5000 unavailable', 1, true)); eq(#T.calls(), 0)
end)
test('large unavailable undercut checks yield without recursive callbacks or transactions', function()
    reset(); local entries = M.owned
    for id = 50000, 51999 do entries[#entries + 1] = {key = key(id), quantity = 1, maximum = 100, total = 100, auctionID = id} end
    M:CheckUndercuts(); eq(M.sequence.index, 20); finishBatches(101)
    eq(entries[2000].check, 'Query failed'); eq(#T.calls(), 0)
end)

test('stopping a yielded list or receiving an obsolete callback cannot restart the sequence', function()
    reset(); local oldSearch = M.Search; local callback
    M.Search = function(_, _, done) callback = done end
    M:SaveList('Cancellation test'); A.db.lists['Cancellation test'] = {{key = key(555), quantity = 1, maximum = 0}}
    local ok, err = pcall(function()
        M:ScanList(); check(M:Busy()); M:Stop('Stopped'); callback(nil); T.tick()
        check(not M:Busy()); eq(#M.rows, 0); eq(#T.calls(), 0)
    end)
    M.Search = oldSearch; if not ok then error(err) end
    reset(); M:SaveList('Yield stop'); A.db.lists['Yield stop'] = {}
    for id = 60000, 60099 do A.db.lists['Yield stop'][#A.db.lists['Yield stop'] + 1] = {key = key(id), quantity = 1, maximum = 0} end
    M:ScanList(); eq(#M.rows, 20); T.event('AUCTION_HOUSE_CLOSED'); T.tick()
    eq(#M.rows, 20); check(not M:Busy()); eq(#T.calls(), 0)
end)
test('failed async queries advance to the next list entry without overwriting its status or the final result', function()
    reset(); T.setupItem(101, 2, 4, 10); T.setupItem(102, 2, 4, 10)
    M:SaveList('Async test'); A.db.lists['Async test'] = {{key = key(101), quantity = 1, maximum = 0}, {key = key(102), quantity = 1, maximum = 0}}
    M:ScanList(); eq(M.job.key.itemID, 101); M:Fail('Timed out')
    eq(M.job.key.itemID, 102); check(M.status:find('Checking all listings', 1, true))
    M:Fail('Timed out'); check(not M:Busy()); eq(#M.rows, 2); check(M.status:find('2 unavailable', 1, true)); noTransactions()
end)
test('sent commodity purchases stay tracked across AH closure and duplicate success events count only once', function()
    reset(); local result = T.marketSearch(10940, true, {{unitPrice = 100, quantity = 20}})
    M:Buy(result.rows[1], 5, 100); M:CommodityQuote(100, 500); M:Confirm()
    eq(M.pending.state, 'waiting'); local requests = #T.calls()
    T.event('AUCTION_HOUSE_CLOSED'); eq(M.pending.state, 'waiting'); check(not M:Ready())
    T.event('COMMODITY_PURCHASE_SUCCEEDED'); check(not M.pending); eq(A.budgetSpent, 500)
    eq(#A.FeatureState().ledger, 1); eq(#T.calls(), requests)
    T.event('COMMODITY_PURCHASE_SUCCEEDED'); eq(#A.FeatureState().ledger, 1); eq(A.budgetSpent, 500)
end)
test('sent item purchases survive combat while unsent quotes clear and sent requests still time out', function()
    reset(); local result = T.marketSearch(101, false, {T.itemOffer(900, 1000, 1)})
    M:Buy(result.rows[1], 1, 0); T.tick(); T.event('ITEM_SEARCH_RESULTS_UPDATED', key(101)); M:Confirm()
    eq(M.pending.state, 'waiting'); T.event('PLAYER_REGEN_DISABLED'); eq(M.pending.state, 'waiting')
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED', 901); check(M.pending)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED', 900); check(not M.pending); eq(A.budgetSpent, 1000)
    T.event('ITEM_PURCHASED', 101); eq(#A.FeatureState().ledger, 1)
    reset(); result = T.marketSearch(10940, true, {{unitPrice = 100, quantity = 20}})
    M:Buy(result.rows[1], 5, 100); T.event('AUCTION_HOUSE_CLOSED'); check(not M.pending); eq(A.budgetSpent, 0)
    reset(); result = T.marketSearch(10940, true, {{unitPrice = 100, quantity = 20}})
    M:Buy(result.rows[1], 5, 100); M:CommodityQuote(100, 500); M:Confirm(); T.event('AUCTION_HOUSE_CLOSED'); T.tick(46)
    check(not M.pending); eq(A.budgetSpent, 0); check(M.status:find('timed out', 1, true))
end)
test('late post and cancellation confirmations are recorded after closing without restarting AH work', function()
    for _, kind in ipairs({'post', 'cancel'}) do
        reset(); T.setupItem(101, 2, 4, 10)
        local row = {key = key(101), name = 'Armor', quantity = 1, auctionID = 999}
        -- The request is already in flight; verify event lifecycle separately
        -- from posting/cancellation validation covered by the trade tests.
        M.pending = {kind = kind, state = 'waiting', row = row, quantity = 1, price = 1000, deposit = 100, cost = 50, at = GetTime()}
        T.event('AUCTION_HOUSE_CLOSED'); check(M.pending)
        T.event(kind == 'post' and 'AUCTION_HOUSE_AUCTION_CREATED' or 'AUCTION_CANCELED', 999)
        check(not M.pending); eq(#A.FeatureState().ledger, 1); eq(#T.calls(), 0)
    end
end)
test('selling tooltip prices the physical stack while posting retains all available commodity stock', function()
    reset(); T.setupItem(10940, 1, 7, 1); T.archivePrice(125, {key = key(10940)})
    T.bag({itemID = 10940, hyperlink = 'item:10940', stackCount = 7})
    local oldCount, oldAppend = AH.GetAvailablePostCount, A.AppendValueTooltip
    local hovered
    AH.GetAvailablePostCount = function() return 100 end
    A.AppendValueTooltip = function(_, row) hovered = row end
    local ok, err = pcall(function()
        A.OpenSuite('Selling'); M:ReadBags(); A.RefreshSuite()
        eq(M.bags[1].quantity, 100); eq(M.bags[1].stackQuantity, 7)
        A.suite.rows[1].scripts.OnEnter(A.suite.rows[1]); eq(hovered.quantity, 7)
        eq(fields(A.AuctionTooltipLines(hovered))['AH last stack price (7)'], A.Money(875))
        noTransactions()
    end)
    AH.GetAvailablePostCount, A.AppendValueTooltip = oldCount, oldAppend
    if not ok then error(err) end
end)
test('disappearing bag metadata is skipped without crashing or manufacturing a post row', function()
    reset(); T.bag({itemID = 101, hyperlink = 'item:101', stackCount = 1})
    local oldKey = AH.GetItemKeyFromItem; AH.GetItemKeyFromItem = function() end
    local ok, err = pcall(function() M:ReadBags(); eq(#M.bags, 0); noTransactions() end)
    AH.GetItemKeyFromItem = oldKey; if not ok then error(err) end
end)
test('shopping commodity price buckets never appear as physical stacks while whole item auctions do', function()
    reset(); T.setupItem(10940, 1, 7, 1); T.archivePrice(125, {key = key(10940)})
    local oldAppend, hovered = A.AppendValueTooltip
    A.AppendValueTooltip = function(_, row) hovered = row end
    local ok, err = pcall(function()
        M.view = 'offers'; M.rows = {{key = key(10940), name = 'Dust', commodity = true, price = 125, quantity = 5000, auctionID = 77}}
        M.listName = 'Default'; A.OpenSuite('Shopping'); A.suite.rows[1].scripts.OnEnter(A.suite.rows[1])
        check(not hovered.quantity); eq(#A.AuctionTooltipLines(hovered), 2)
        M.rows[1].commodity = false; M.rows[1].quantity = 5; A.RefreshSuite()
        A.suite.rows[1].scripts.OnEnter(A.suite.rows[1]); eq(hovered.quantity, 5)
        eq(fields(A.AuctionTooltipLines(hovered))['AH last stack price (5)'], A.Money(625)); noTransactions()
    end)
    A.AppendValueTooltip = oldAppend; if not ok then error(err) end
end)
test('item metadata requests are shared across names icons queries and DE estimates with a bounded retry', function()
    reset(); local oldLoad = C_Item.RequestLoadItemDataByID; local requests = {}
    C_Item.RequestLoadItemDataByID = function(id) requests[id] = (requests[id] or 0) + 1 end
    local ok, err = pcall(function()
        for _ = 1, 50 do
            A.ReadItem(nil, 70001); A.ResolveName(key(70001)); A.SetItemIcon(T.widget(), {key = key(70001)})
            M:Search(key(70001), function() end)
        end
        eq(requests[70001], 1); A.ItemDataLoaded(70001, true); A.ReadItem(nil, 70001); eq(requests[70001], 1)
        A.ReadItem(nil, 70002); eq(requests[70002], 1)
        T.advance(5); A.ReadItem(nil, 70001); eq(requests[70001], 2)
        T.setupItem(70001, 2, 4, 10); check(A.ReadItem(nil, 70001))
        A.CachedItemName(key(70001), nil, 'Loaded gear'); eq(A.ResolveName(key(70001)), 'Loaded gear'); eq(requests[70001], 2)
        noTransactions()
    end)
    C_Item.RequestLoadItemDataByID = oldLoad; if not ok then error(err) end
end)
test('a large market catalogue defers client metadata until bounded classification and preserves cancelled data', function()
    reset(); local oldResults, oldFull, oldKey, oldInfo, oldLoad = AH.GetBrowseResults, AH.HasFullBrowseResults, AH.GetItemKeyInfo, C_Item.GetItemInfo, C_Item.RequestLoadItemDataByID
    local rows, lookups = {}, 0
    for id = 80001, 83000 do rows[#rows + 1] = {itemKey = key(id), minPrice = 100, totalQuantity = 1} end
    AH.GetBrowseResults = function() return rows end; AH.HasFullBrowseResults = function() return true end
    AH.GetItemKeyInfo = function() lookups = lookups + 1 end
    C_Item.GetItemInfo = function() lookups = lookups + 1 end; C_Item.RequestLoadItemDataByID = function() end
    local ok, err = pcall(function()
        A.Scanner:Start('de'); T.tick(); T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
        eq(lookups, 0); eq(#A.Scanner.run.catalogue, 3000); eq(A.Scanner.run.phase, 'classify')
        T.tick(.1); eq(lookups, 100); A.Scanner:Stop('Review stop')
        eq(#A.marketSnapshot, 3000); check(not A.Scanner:Busy()); noTransactions()
    end)
    AH.GetBrowseResults, AH.HasFullBrowseResults, AH.GetItemKeyInfo, C_Item.GetItemInfo, C_Item.RequestLoadItemDataByID = oldResults, oldFull, oldKey, oldInfo, oldLoad
    if not ok then error(err) end
end)
test('shopping catalogue metadata is batched and captured keys survive mutation of the client results', function()
    reset(); local oldResults, oldFull, oldResolve = AH.GetBrowseResults, AH.HasFullBrowseResults, A.ResolveName
    local raw, resolved = {}, 0
    for id = 90001, 90500 do raw[#raw + 1] = {itemKey = key(id), minPrice = id, totalQuantity = 1} end
    AH.GetBrowseResults = function() return raw end; AH.HasFullBrowseResults = function() return true end
    A.ResolveName = function(k) resolved = resolved + 1; return 'Name ' .. k.itemID end
    local ok, err = pcall(function()
        M:Browse(''); T.tick(); T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED'); eq(resolved, 100); check(M:Busy())
        raw[500].itemKey.itemID = 1
        for _ = 1, 4 do T.tick(.1) end
        eq(resolved, 500); check(not M:Busy()); eq(#M.rows, 500); eq(M.rows[500].key.itemID, 90500)
        noTransactions()
    end)
    AH.GetBrowseResults, AH.HasFullBrowseResults, A.ResolveName = oldResults, oldFull, oldResolve
    if not ok then error(err) end
end)
test('three thousand uncached detailed listings retry within the frame budget and recover without duplicates', function()
    reset(); T.setupItem(101, 2, 4, 10)
    local oldResults, oldFull, oldSearchFull, oldCount, oldRow, oldInfo = AH.GetBrowseResults, AH.HasFullBrowseResults,
        AH.HasFullItemSearchResults, AH.GetNumItemSearchResults, AH.GetItemSearchResultInfo, C_Item.GetItemInfo
    local reads, missing = 0, false
    AH.GetBrowseResults = function() return {{itemKey = key(101), totalQuantity = 3000, minPrice = 100}} end
    AH.HasFullBrowseResults = function() return true end; AH.HasFullItemSearchResults = function() return true end
    AH.GetNumItemSearchResults = function() return 3000 end
    AH.GetItemSearchResultInfo = function(_, i) reads = reads + 1; return T.itemOffer(i, 100, 1) end
    C_Item.GetItemInfo = function(...) if not missing then return oldInfo(...) end end
    local ok, err = pcall(function()
        A.Scanner:Start('de'); T.tick(); T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED'); T.tick(); T.tick()
        T.event('ITEM_SEARCH_RESULTS_UPDATED', key(101)); eq(A.Scanner.run.phase, 'read'); missing = true
        for _ = 1, 35 do local before = reads; T.tick(.1); check(reads - before <= 100) end
        check(A.Scanner:Busy()); eq(#A.Scanner.run.offers, 0)
        missing = false
        for _ = 1, 60 do
            if not A.Scanner:Busy() then break end
            local before = reads; T.tick(.1); check(reads - before <= 100)
        end
        check(not A.Scanner:Busy()); eq(#A.offers, 3000); eq(A.snapshot.checked, 1); check(A.snapshot.complete)
        eq(A.marketSnapshot[1].quantity, 3000); eq(A.marketSnapshot[1].price, 100); noTransactions()
    end)
    AH.GetBrowseResults, AH.HasFullBrowseResults, AH.HasFullItemSearchResults, AH.GetNumItemSearchResults, AH.GetItemSearchResultInfo, C_Item.GetItemInfo =
        oldResults, oldFull, oldSearchFull, oldCount, oldRow, oldInfo
    if not ok then error(err) end
end)
test('hidden suite and disenchant status changes store state without redrawing either panel', function()
    reset(); local oldSuite, oldWindow, oldRefresh, oldDE = A.suite, A.window, A.RefreshSuite, A.Refresh
    local oldClear = A.ClearSelection; A.ClearSelection = function() end
    local suiteCalls, deCalls = 0, 0
    A.suite, A.window = T.widget(), T.widget(); A.suite:Hide(); A.window:Hide()
    A.RefreshSuite = function() suiteCalls = suiteCalls + 1 end; A.Refresh = function() deCalls = deCalls + 1 end
    local ok, err = pcall(function()
        M:Status('Hidden status'); A.Rebuild(); A.Scanner:Stop('Hidden scan status')
        eq(M.status, 'Hidden status'); eq(suiteCalls, 0); eq(deCalls, 0)
        A.suite:Show(); M:Status('Visible status'); eq(suiteCalls, 1)
        A.window:Show(); A.Rebuild(); eq(deCalls, 1)
    end)
    A.suite, A.window, A.RefreshSuite, A.Refresh = oldSuite, oldWindow, oldRefresh, oldDE
    A.ClearSelection = oldClear
    if not ok then error(err) end
end)
