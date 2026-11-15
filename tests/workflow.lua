local T = ...
local A, M, test, eq, check, near = T.A, T.M, T.test, T.eq, T.check, T.near
local key, setup, archive, armor = T.key, T.setupItem, T.archivePrice, T.armor
local function reset()
    T.reset(); M.history = {}; A.db.history = {[M.scope] = M.history}
    A.linkKeyIndex, A.workbenchSnapshot = nil, nil
    A.learningRevision = 0; T.bag(nil)
end
local function purchase(id, quantity, total)
    A.RecordTrade({kind = 'commodity', key = key(id), name = 'Item ' .. id, quantity = quantity, total = total})
end
local function clearLoaded() A.offers, A.prices, A.rows, A.marketSnapshot, A.snapshot = {}, {}, {}, {}, nil end
local function noPurchases()
    for _, call in ipairs(T.calls()) do check(call.name ~= 'buyItem' and call.name ~= 'confirmPurchase' and call.name ~= 'postItem') end
end
test('DE reload restores a partial saved scan with offers and prices without an AH query', function()
    reset(); local id = archive(1000, {complete = false}); clearLoaded()
    check(not A.LoadScan()); check(A.UseLatestDEScan()); eq(A.snapshot.archiveID, id)
    check(not A.snapshot.complete); eq(#A.rows, 1); eq(A.rows[1].profit, 1052); eq(#T.calls(), 0)
    A.OpenSuite('Shopping'); A.OpenSuite('Disenchant'); eq(#A.rows, 1); eq(#T.calls(), 0)
    A.db.settings.minProfit = 1053; A.OpenSuite('Disenchant'); eq(#A.rows, 0); eq(#T.calls(), 0)
end)
test('DE prefers newer usable partial data over an older complete snapshot', function()
    reset(); local old = archive(1000, {at = time() - 60}); local latest = archive(1200, {complete = false})
    clearLoaded(); check(A.UseLatestDEScan()); eq(A.snapshot.archiveID, latest); eq(A.offers[1].buyout, 1200)
    check(A.LoadArchivedScan(old)); A.OpenSuite('Disenchant'); eq(A.snapshot.archiveID, old)
    A.window.options.scripts.OnClick(); T.choose('Use latest scan'); eq(A.snapshot.archiveID, latest); eq(#T.calls(), 0)
end)
test('empty aborted scans do not discard useful DE data and complete empty scans supersede old offers', function()
    reset(); local usable = archive(1000, {at = time() - 60})
    A.snapshot = {startedAt = time(), completedAt = time(), complete = false, fullMarket = true, reason = 'Cancelled'}
    A.offers, A.prices, A.marketSnapshot = {}, {}, {}; A.SaveScan(); clearLoaded()
    check(A.UseLatestDEScan()); eq(A.snapshot.archiveID, usable)
    A.snapshot = {startedAt = time(), completedAt = time(), complete = true, fullMarket = true}
    A.offers, A.prices, A.marketSnapshot = {}, {}, {}; A.SaveScan(); local empty = A.snapshot.archiveID; clearLoaded()
    check(A.UseLatestDEScan()); eq(A.snapshot.archiveID, empty); eq(#A.rows, 0); eq(#T.calls(), 0)
end)
test('saved DE restoration respects retention interface and active query ownership', function()
    reset(); archive(1000); A.ScanLog()[1].interface = 99999; clearLoaded(); check(not A.UseLatestDEScan()); eq(#A.rows, 0)
    reset(); archive(1000); A.LoadArchivedScan(1); T.advance(91 * 86400)
    check(not A.UseLatestDEScan()); eq(#A.rows, 0); check(not A.snapshot)
    reset(); archive(1000); M:Browse('dust'); local before = A.offers
    check(not A.UseLatestDEScan(true)); eq(A.offers, before); M:Stop()
end)
test('bag workbench uses non-consuming FIFO costs and leaves incomplete acquisition costs unknown', function()
    reset(); setup(101, 2, 4, 10); archive(1000); purchase(101, 1, 500)
    T.bag({itemID = 101, hyperlink = 'item:101', stackCount = 1})
    local row = A.WorkbenchRows()[1]; eq(row.cost, 500); eq(row.deNet, 2052); eq(row.profit, 1552)
    A.WorkbenchRows(); eq(A.features.ledger[1].remaining, 1)
    T.bag({itemID = 101, hyperlink = 'item:101', stackCount = 2}); A.CaptureInventory(false)
    row = A.WorkbenchRows()[1]; check(not row.cost and not row.profit); eq(row.knownQuantity, 1); eq(row.deNet, 4104)
    A.features.filters.workbench = 'no match'; eq(#A.WorkbenchRows(), 0)
end)
test('keep protection separates variants and blocks posting and already queued items', function()
    reset(); setup(101, 2, 4, 10); T.bag({itemID = 101, hyperlink = 'item:101', stackCount = 1})
    M:ReadBags(); local row = M.bags[1]; A.QueueSellItem(row); eq(#A.sellQueue, 1)
    check(A.SetProtected(row.key, true)); local other = key(101); other.itemSuffix = 3; check(not A.IsProtected(other))
    local deposit, reason = M:ValidatePost(row, 1, 1000, 1); check(not deposit); check(reason:find('protected', 1, true))
    A.NextSellItem(); eq(#A.sellQueue, 1); check(not A.sellQueueCurrent)
    A.QueueSellItem(row); eq(#A.sellQueue, 1); eq(A.WorkbenchRows()[1].status, 'Keep / protected')
    A.SetProtected(row.key, false); check(M:ValidatePost(row, 1, 1000, 1)); noPurchases()
end)
test('DE result records pre-outcome expectation actual materials and no realized profit', function()
    reset(); archive(1000); local item = armor(101); item.key = key(101); A.options.minDESamples = 5
    for i = 1, 4 do A.RecordDisenchant(item, {[10940] = 2}) end
    purchase(101, 1, 500); check(A.RecordDisenchant(item, {[10940] = 2}))
    local row = A.WorkbenchResults()[1]; local entry = row.entry
    eq(entry.cost, 500); eq(entry.expectedNet, 2052); eq(entry.actualNet, 1710); eq(entry.outputs[10940], 2)
    eq(entry.outputPrices[10940], 1000); check(not entry.profit); eq(row.profit, 1210); eq(A.LedgerTotals().profit, 0)
    near(A.RecordedCost(key(10940), 2), 500); check(not A.RecordedCost(key(101), 1))
    local _, source = A.GetYields(item); check(source:find('n=5', 1, true))
end)
test('depth uses weighted levels excludes own stock and never treats shortages as zero cost', function()
    reset(); T.marketSearch(10940, true, {{unitPrice = 100, quantity = 5, numOwnerItems = 2, containsOwnerItem = true}, {unitPrice = 200, quantity = 4}})
    local quote = A.DepthQuote(key(10940), 5); eq(quote.cost, 700); eq(quote.average, 140); eq(quote.highest, 200); eq(quote.available, 7)
    quote = A.DepthQuote(key(10940), 8); check(not quote.cost); eq(quote.missing, 1); eq(quote.quotedCost, 1100)
    check(not A.DepthQuote(key(10940), 0)); check(not A.DepthQuote(key(10940), 0/0))
    T.advance(91 * 86400); check(not A.DepthQuote(key(10940), 1))
end)
test('sales report groups actual outcomes and shows known profit with incomplete-cost counts', function()
    reset(); local k = key(101)
    A.AddLedger({kind = 'Sale', key = k, name = 'Vest', quantity = 2, proceeds = 950, fee = 50, profit = 650})
    A.AddLedger({kind = 'Sale', key = k, name = 'Vest', quantity = 1, proceeds = 475, fee = 25})
    A.AddLedger({kind = 'Cancellation', key = k, name = 'Vest', lostDeposit = 60, cash = -10, profit = -70})
    A.AddLedger({kind = 'Expiration', key = k, name = 'Vest', lostDeposit = 20, cash = 0, profit = -20})
    A.AddLedger({kind = 'Disenchant', key = k, expectedNet = 9999, actualNet = 8888})
    local r = A.PerformanceRows(30)[1]; eq(r.quantity, 3); eq(r.price, 1425); eq(r.fee, 85); eq(r.profit, 560)
    eq(r.lost, 80); eq(r.unknown, 1); eq(r.expired, 1); eq(r.cancelled, 1)
    T.advance(8 * 86400); eq(#A.PerformanceRows(7), 0); eq(#A.PerformanceRows(30), 1)
end)
test('workflow pages stay embedded and expose details controls and diagnostics without transactions', function()
    reset(); archive(1000); setup(101, 2, 4, 10); purchase(101, 1, 500)
    T.bag({itemID = 101, hyperlink = 'item:101', stackCount = 1})
    A.OpenSuite('Workbench'); local f = A.suite; eq(f.tab, 'Workbench'); check(f.panels.Workbench:IsShown())
    A.SelectItemRow(f.data[1]); check(f.itemPane.summary:GetText():find('Expected DE net', 1, true)); check(f.workbenchProtect.enabled)
    f.workbenchProtect.scripts.OnClick(); check(A.IsProtected(key(101)))
    A.OpenSuite('Performance'); eq(f.tab, 'Performance'); check(f.performanceSummary:GetText():find('30 days', 1, true))
    A.OpenSuite('Diagnostics'); check(not f.tablePanel:IsShown()); check(f.diagnosticsText:GetText():find('Loaded scan:', 1, true))
    check(not M.pending); noPurchases()
end)
test('depth expires at 90 days and FIFO cannot consume expired acquisition lots', function()
    reset(); purchase(101, 1, 500)
    A.RememberDepth({key = key(10940), seen = time(), commodity = true, rows = {{price = 100, available = 2}}})
    T.advance(91 * 86400); check(not A.RecordedCost(key(101), 1)); check(not A.TakeRecordedCost(key(101), 1))
    A.PruneFeatureHistory(time() - A.HISTORY_SECONDS); check(not next(A.features.depth)); eq(#A.features.ledger, 0)
end)

test('removing legacy baskets preserves saved shopping recipes prices and purchase history in all scopes', function()
    reset(); archive(1000); purchase(101, 1, 500)
    M:SaveList('Materials'); local lists, scans, history = A.db.lists, A.SharedArchive().scans, M.history
    local current = A.FeatureState()
    local alt = {recipes = {kept = {name = 'Alt recipe'}}, ledger = {{at = time(), kind = 'Purchase', total = 100}},
        depth = {kept = {at = time(), levels = {{price = 100, quantity = 2}}}}, sorts = {Crafting = {field = 'profit'}}}
    A.db.features['legacy-alt'] = alt
    for _, state in ipairs({current, alt}) do
        state.basket, state.nextBasketID = {{id = 1, quantity = 5}}, 2
        state.sorts.Basket = {field = 'profit'}
    end
    current.recipes.kept = {name = 'Current recipe'}
    local ledger, recipes, depth, altLedger, altRecipes, altDepth = current.ledger, current.recipes, current.depth, alt.ledger, alt.recipes, alt.depth
    A.InitFeatures(); A.InitFeatures()
    for _, state in ipairs({current, alt}) do check(not state.basket and not state.nextBasketID and not state.sorts.Basket) end
    eq(A.features, current); eq(current.ledger, ledger); eq(current.recipes, recipes); eq(current.depth, depth)
    eq(ledger[1].unitCost, 500); eq(ledger[1].cash, -500); eq(ledger[1].remaining, 1); eq(recipes.kept.name, 'Current recipe')
    eq(alt.ledger, altLedger); eq(alt.recipes, altRecipes); eq(alt.depth, altDepth)
    eq(alt.ledger[1].total, 100); eq(alt.recipes.kept.name, 'Alt recipe'); eq(alt.depth.kept.levels[1].price, 100)
    eq(alt.sorts.Crafting.field, 'profit'); eq(A.db.lists, lists); check(lists.Materials)
    eq(A.SharedArchive().scans, scans); eq(#scans, 1); eq(M.history, history); eq(#T.calls(), 0)
end)
