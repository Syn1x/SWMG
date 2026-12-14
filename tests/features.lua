local T = ...
local A, M, test, eq, check, near = T.A, T.M, T.test, T.eq, T.check, T.near
local key, setup, archive, armor = T.key, T.setupItem, T.archivePrice, T.armor
local function reset()
    T.reset(); M.history = {}; A.db.history = {[M.scope] = M.history}
    A.craftCache, A.linkKeyIndex, A.alertedDeals = nil, nil, nil
    A.recipeRevision, A.learningRevision = 0, 0
    T.bag(nil)
end
local function history(id, prices)
    for _, point in ipairs(prices) do archive(point[2], {key = key(id), at = time() - point[1] * 86400, complete = point[3] ~= false}) end
end
local function purchase(id, quantity, total)
    A.RecordTrade({kind = 'commodity', key = key(id), name = 'Item ' .. id, quantity = quantity, total = total})
end
local function post(id, quantity, price, deposit, auctionID)
    A.RecordTrade({kind = 'post', row = {key = key(id), name = 'Item ' .. id}, quantity = quantity, price = price, deposit = deposit}, auctionID)
end
test('daily medians prevent repeated same-day scans from dominating and exclude partial scans', function()
    reset(); history(101, {{5, 100}, {4, 200}, {3, 300}, {2, 400}})
    for i = 1, 30 do archive(10000, {at = time() - 86400 + i}) end
    archive(90000, {complete = false})
    local stats = A.PriceStats(key(101))
    eq(stats.median7, 300); eq(stats.median30, 300); eq(stats.days, 5); eq(stats.observations, 34)
    eq(stats.price, 90000); check(stats.partial and stats.spike)
    eq(A.ConservativePrice(101, 10000), 375)
    A.options.conservative = false; eq(A.ConservativePrice(101, 10000), 10000)
end)
test('latest no-offer observation suppresses old quotes without deleting history', function()
    reset(); archive(1000, {at = time() - 60}); archive(nil)
    local stats = A.PriceStats(key(101)); check(not stats.price); eq(stats.median7, 1000)
    eq(#A.PriceHistory(key(101)), 2)
end)
test('tooltip DE net includes caps fee buffer and exact stack rounding', function()
    reset(); setup(101, 2, 4, 10); archive(1000)
    A.db.priceCaps[10940] = 701
    local item = A.ReadItem('item:101', 101)
    local value = A.CompareItem({key = key(101), item = item})
    local evaluated = A.Evaluate({key = key(101), item = item, quantity = 3, buyout = 100}, A.prices, A.db.settings, A.db.priceCaps)
    eq(value.de, math.floor((1.2 * 701 + .3 * 4000) * .95 * .9))
    local lines = A.EstimateLines({key = key(101), item = item, quantity = 3}); local stack
    for _, line in ipairs(lines) do if line[1]:find('/ stack', 1, true) then stack = line[2] end end
    eq(stack, A.Money(evaluated.net)); eq(value.ah, 950); eq(value.vendor, 50)
end)
test('missing material prices never become zero-cost DE profits', function()
    reset(); setup(101, 2, 4, 10); A.prices = {[10940] = {price = 1000}}
    local value = A.CompareItem({key = key(101), link = 'item:101'})
    check(not value.de); eq(value.source, 'unpriced')
    local lines = A.EstimateLines({key = key(101), link = 'item:101'}); local found
    for _, line in ipairs(lines) do if line[2] == 'Missing material prices' then found = true end end
    check(found)
end)
test('bound gear keeps DE value and ambiguous item variants hide AH estimates', function()
    reset(); setup(101, 2, 4, 10); archive(1000)
    local item = A.ReadItem('item:101', 101); item.bindType = 1
    local value = A.CompareItem({key = key(101), item = item}); check(value.de); check(not value.ah)
    local first, second = key(101), key(101); first.itemLevel, second.itemLevel = 10, 20
    A.marketSnapshot = {{key = first}, {key = second}}
    local resolved, ambiguous = A.KeyForLink('item:101'); check(ambiguous)
    value = A.CompareItem({key = resolved, ambiguous = ambiguous, link = 'item:101'}); check(not value.ah)
end)
test('modern tooltip hooks append once per item and survive missing optional tooltips', function()
    reset(); setup(101, 2, 4, 10); archive(1000)
    local callback, tip, old = nil, T.widget(), GameTooltip
    tip.GetItem = function() return 'Vest', 'item:101' end
    tip.lines = {}; tip.AddLine = function(self, ...) self.lines[#self.lines + 1] = {...} end; tip.AddDoubleLine = tip.AddLine
    GameTooltip = tip; A.tooltipInstalled = nil
    Enum.TooltipDataType = {Item = 0}; TooltipDataProcessor = {AddTooltipPostCall = function(_, fn) callback = fn end}
    A.InstallTooltips(); check(callback); callback(tip, {id = 101})
    local count = #tip.lines; eq(count, 5)
    callback(tip, {id = 101}); eq(#tip.lines, count)
    A.AppendValueTooltip(tip, {key = key(101), quantity = 3}); eq(#tip.lines, count + 2)
    A.AppendValueTooltip(tip, {key = key(101), quantity = 3}); eq(#tip.lines, count + 2)
    tip.scripts.OnTooltipCleared(tip); callback(tip, {id = 101}); eq(#tip.lines, count * 2 + 2)
    A.options.tooltips = false; tip.scripts.OnTooltipCleared(tip); callback(tip, {id = 101}); eq(#tip.lines, count * 2 + 2)
    GameTooltip, TooltipDataProcessor, A.tooltipInstalled = old, nil, nil
end)
test('legacy tooltip hook uses cached prices without auction queries', function()
    reset(); setup(101, 2, 4, 10); archive(1000)
    local old, tip = GameTooltip, T.widget(); GameTooltip = tip; A.tooltipInstalled = nil
    tip.GetItem = function() return 'Vest', 'item:101' end
    local count = 0; tip.AddDoubleLine = function() count = count + 1 end
    A.InstallTooltips(); check(tip.scripts.OnTooltipSetItem); tip.scripts.OnTooltipSetItem(tip)
    eq(count, 3); eq(#T.calls(), 0)
    GameTooltip, A.tooltipInstalled = old, nil
end)
test('DE learning waits for threshold and custom overrides retain precedence', function()
    reset(); local item = armor(101); item.key = key(101); A.options.minDESamples = 5
    for i = 1, 4 do check(A.RecordDisenchant(item, {[10940] = 2})) end
    local _, source = A.GetYields(item); eq(source, 'Classic estimate')
    A.RecordDisenchant(item, {[10938] = 1})
    local yields; yields, source = A.GetYields(item); check(source:find('n=5', 1, true))
    local outputs = {}; for _, output in ipairs(yields) do outputs[output.id] = output end
    near(outputs[10940].expected, 1.6); near(outputs[10940].chance, .8); near(outputs[10938].chance, .2)
    A.ItemYields[101] = {{id = 10940, expected = 9}}; eq(A.GetYields(item)[1].expected, 9); A.ItemYields[101] = nil
    check(not A.RecordDisenchant(item, {[10940] = 0})); eq(A.LearningStats(item).count, 5)
end)
test('DE recorder requires completed cast consumed item collected loot and bag receipt', function()
    reset(); setup(101, 2, 4, 10); setup(10940, 1, 7, 1)
    GetNumLootItems = function() return 1 end; GetLootSlotLink = function() return 'item:10940' end
    GetLootSlotInfo = function() return 1, 'Dust', 2 end
    T.bag({itemID = 101, hyperlink = 'item:101', stackCount = 1})
    T.event('UNIT_SPELLCAST_START', 'player', 'cast1', 13262)
    T.event('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast1', 13262)
    T.event('LOOT_OPENED'); T.event('LOOT_SLOT_CLEARED', 1); T.bag(nil); T.event('LOOT_CLOSED')
    check(A.learningRun); eq(A.LearningStats(armor(101)).count, 0)
    T.bag({itemID = 10940, hyperlink = 'item:10940', stackCount = 2}); T.event('BAG_UPDATE_DELAYED')
    check(not A.learningRun); eq(A.LearningStats(armor(101)).count, 1)
    T.event('LOOT_CLOSED'); eq(A.LearningStats(armor(101)).count, 1)
end)
test('other units do not invalidate the auction UI and DE waits for changed bags before rereading them',function()
    reset();setup(101,2,4,10);setup(10940,1,7,1)
    local revision=A.uiRevision
    for _,event in ipairs({'UNIT_SPELLCAST_START','UNIT_SPELLCAST_SUCCEEDED','UNIT_SPELLCAST_FAILED','UNIT_SPELLCAST_INTERRUPTED'}) do
        T.event(event,'party1','other',13262)
    end
    eq(A.uiRevision,revision);check(not A.learningRun)
    T.bag({itemID=101,hyperlink='item:101'})
    T.event('UNIT_SPELLCAST_START','player','de',13262)
    T.event('UNIT_SPELLCAST_SUCCEEDED','player','de',13262)
    local run=A.learningRun;check(run);run.outputs={[10940]=2};run.closed=true
    local reads,snapshot=0,A.BagSnapshot
    A.BagSnapshot=function(...) reads=reads+1;return snapshot(...) end
    local ok,err=pcall(function()
        for i=1,100 do A.TryFinishLearning() end
        eq(reads,1);eq(A.LearningStats(armor(101)).count,0)
        T.bag({itemID=10940,hyperlink='item:10940',stackCount=2})
        A.LearningEvent('BAG_UPDATE_DELAYED')
        eq(reads,2);eq(A.LearningStats(armor(101)).count,1);check(not A.learningRun)
    end)
    A.BagSnapshot=snapshot;check(ok,err)
end)
test('interrupted or uncollected disenchant loot never becomes a learned sample', function()
    reset(); setup(101, 2, 4, 10); T.bag({itemID = 101, hyperlink = 'item:101'})
    T.event('UNIT_SPELLCAST_START', 'player', 'cast2', 13262); T.event('UNIT_SPELLCAST_INTERRUPTED', 'player', 'cast2', 13262)
    check(not A.learningRun)
    T.event('UNIT_SPELLCAST_START', 'player', 'cast3', 13262); T.event('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast3', 13262)
    T.event('LOOT_OPENED'); T.event('LOOT_CLOSED'); check(not A.learningRun); eq(A.LearningStats(armor(101)).count, 0)
end)
test('inventory counts separate variants and ignore stale or other-market alt stock', function()
    reset(); setup(10940, 1, 7, 1); T.bag({itemID = 10940, hyperlink = 'item:10940', stackCount = 7}); A.CaptureInventory(false)
    eq(A.InventoryCount(key(10940), false), 7)
    local alt = M.scope:gsub('/[^/]+$', '/Player-Alt')
    A.db.inventory[alt] = {interface = 16001, bags = {at = time(), counts = {[A.Key(key(10940))] = 3}}, bank = {at = time() - 91 * 86400, counts = {[A.Key(key(10940))] = 99}}}
    eq(A.InventoryCount(key(10940), true), 10)
    local suffix = key(10940); suffix.itemSuffix = 9; eq(A.InventoryCount(suffix, true), 0)
    A.db.inventory[alt].interface = 999; eq(A.InventoryCount(key(10940), true), 7)
end)
test('confirmed purchases enter ledger once and consume session buying budget', function()
    reset(); local result = T.marketSearch(101, false, {T.itemOffer(11, 1000, 2)})
    M:Buy(result.rows[1], 1, 0); T.tick(); T.event('ITEM_SEARCH_RESULTS_UPDATED', key(101))
    eq(#A.features.ledger, 0); M:Confirm(); eq(#A.features.ledger, 0)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED', 11); T.event('ITEM_PURCHASED', 101)
    eq(#A.features.ledger, 1); eq(A.features.ledger[1].unitCost, 500); eq(A.budgetSpent, 1000)
    A.options.budget = 1500; check(A.BudgetAllows(500)); check(not A.BudgetAllows(501))
end)
test('remaining session budget is enforced by the direct purchase button',function()
    reset();local result=T.marketSearch(101,false,{T.itemOffer(11,1000,1)})
    A.options.budget,A.budgetSpent=1500,600;local calls=#T.calls();M:Buy(result.rows[1],1,0)
    check(not M.pending);eq(#T.calls(),calls);eq(#A.features.ledger,0)
end)
test('sales use FIFO cost and actual invoice fee with deposits treated as refunds', function()
    reset(); purchase(101, 2, 200); purchase(101, 1, 250); post(101, 3, 500, 60, 11)
    local sale = A.RecordSale({name = 'Item 101', quantity = 3, gross = 1500, deposit = 60, fee = 75})
    eq(sale.cost, 450); eq(sale.profit, 975); eq(sale.cash, 1485); eq(sale.refund, 60)
    eq(A.LedgerTotals().cash, 975); eq(A.LedgerTotals().profit, 975)
    check(not A.TakeRecordedCost(key(101), 1))
end)
test('unknown acquisition costs remain unknown and can be completed manually', function()
    reset(); purchase(101, 1, 100); post(101, 2, 500, 20, 11)
    local sale = A.RecordSale({name = 'Item 101', quantity = 2, gross = 1000, deposit = 20, fee = 50})
    check(not sale.profit); eq(sale.knownCost, 100); eq(sale.knownQuantity, 1); eq(A.LedgerTotals().unknown, 1)
    check(A.SetLedgerCost(sale, 300)); eq(sale.profit, 650); check(not A.SetLedgerCost(sale, 0/0))
end)
test('cancelled auctions record lost deposit without guessing untracked postings', function()
    reset(); post(101, 1, 500, 60, 11)
    A.RecordTrade({kind = 'cancel', row = {key = key(101), name = 'Item 101', quantity = 1, auctionID = 11}, cost = 10})
    eq(A.features.ledger[2].profit, -70)
    A.RecordTrade({kind = 'cancel', row = {key = key(102), quantity = 1, auctionID = 12}, cost = 0})
    check(not A.features.ledger[3].profit)
end)
test('DE consumes input cost once and allocates known cost to actual material outputs', function()
    reset(); archive(1000); purchase(101, 1, 500); local item = armor(101); item.key = key(101)
    A.RecordDisenchant(item, {[10940] = 2, [10938] = 1})
    check(not A.TakeRecordedCost(key(101), 1))
    local dust = A.TakeRecordedCost(key(10940), 2); local essence = A.TakeRecordedCost(key(10938), 1)
    near(dust + essence, 500); near(dust, 500 / 3)
end)
local inbox, loaded, total, missingHeaders, missingInvoice = {}, 0, 0, false, false
local function mailbox()
    A.mailOpen = true
    GetInboxNumItems = function() return loaded, total end
    GetInboxHeaderInfo = function(i)
        if missingHeaders then return end
        return nil, nil, 'Auction House', inbox[i].subject or 'Auction successful: Item 101', 950, 0, (inbox[i].expires - time()) / 86400
    end
    GetInboxInvoiceInfo = function(i)
        if missingInvoice then return end
        return inbox[i].kind or 'seller', 'Item 101', 'Buyer', 1000, 1000, 20, 50, nil, nil, nil, 2
    end
end
test('mailbox imports identical invoices once each and survives reopen paging and uncached data', function()
    reset(); missingHeaders, missingInvoice = false, false; inbox = {{expires = time() + 30 * 86400}, {expires = time() + 30 * 86400}}
    loaded, total = 2, 2; mailbox(); A.ScanMailbox(); eq(#A.features.ledger, 2)
    T.advance(60); A.ScanMailbox(); eq(#A.features.ledger, 2)
    A.mailOpen = false; A.ScanMailbox(); A.mailOpen = true; A.ScanMailbox(); eq(#A.features.ledger, 2)
    loaded = 1; A.ScanMailbox(); loaded = 2; A.ScanMailbox(); eq(#A.features.ledger, 2)
    missingHeaders = true; A.ScanMailbox(); missingHeaders = false
    missingInvoice = true; A.ScanMailbox(); missingInvoice = false; A.ScanMailbox(); eq(#A.features.ledger, 2)
    loaded, total = 0, 0; A.ScanMailbox(); inbox = {{expires = time() + 30 * 86400}}; loaded, total = 1, 1; A.ScanMailbox(); eq(#A.features.ledger, 3)
end)
test('temporary sale invoices are excluded until settled', function()
    reset(); inbox = {{kind = 'seller_temp_invoice', expires = time() + 30 * 86400}}; loaded, total = 1, 1; mailbox()
    A.ScanMailbox(); eq(#A.features.ledger, 0); inbox[1].kind = 'seller'; A.ScanMailbox(); eq(#A.features.ledger, 1)
end)
test('old transactions samples and mailbox fingerprints are removed at 90 days', function()
    reset(); local item = armor(101); A.RecordDisenchant(item, {[10940] = 2})
    local samples = A.features.learning[A.Key(key(101)) .. ':2:10']; samples.events[1].at = time() - 91 * 86400
    A.features.ledger[1].at = time() - 91 * 86400
    A.features.mailSeen = {{at = time() - 91 * 86400}}; A.PruneFeatureHistory(time() - 90 * 86400)
    eq(A.LearningStats(item).count, 0); eq(#A.features.ledger, 0); eq(#A.features.mailSeen, 0)
end)
test('selling profiles persist quantity duration floor and reject below-floor postings', function()
    reset(); setup(101, 2, 4, 10); T.bag({itemID = 101, hyperlink = 'item:101'}); A.OpenSuite('Selling')
    local row = M.bags[1]; check(A.SaveSellProfile(row, 1, 3000, 2000, 3)); A.SelectItemRow(row)
    eq(A.suite.sellPrice:GetCopper(), 3000); eq(A.suite.durationIndex, 3); eq(A.suite.sellFloor:GetCopper(), 2000)
    local deposit, reason = M:ValidatePost(row, 1, 1999, 3); check(not deposit); check(reason:find('minimum', 1, true))
    A.SetSellPrice(1500); eq(A.suite.sellPrice:GetCopper(), 2000)
    check(not A.SaveSellProfile(row, 1, 3000, 0/0, 2)); check(not A.SaveSellProfile(row, 1, 3000, 0, 1.5))
end)
test('selling selection stays local even when an old profile enabled automatic competitor checks', function()
    reset(); setup(101, 2, 4, 10); T.bag({itemID = 101, hyperlink = 'item:101'}); A.OpenSuite('Selling')
    A.options.autoCompetitors = true; A.SelectItemRow(M.bags[1]); check(not M:Busy()); check(not M.pending)
    M:Stop('Test done')
end)
test('saved deal rules use history thresholds fresh prices inventory and budgets', function()
    reset(); history(101, {{4, 1000}, {3, 1000}, {2, 1000}}); archive(500)
    check(A.SaveDealRule('Half', '101', 60, 550, 5))
    A.db.inventory[M.scope] = {interface = 16001, bags = {at = time(), counts = {[A.Key(key(101))] = 2}}}
    local rows = A.FindDeals(); eq(#rows, 1); eq(rows[1].quantity, 3); eq(rows[1].maximum, 550); near(rows[1].discount, 50)
    A.options.budget = 1000; rows = A.FindDeals(); eq(rows[1].status, 'Over remaining budget')
    A.features.rules.Half.target = 2; A.dealCache = nil; eq(#A.FindDeals(), 0)
    A.features.rules.Half.target = 5; A.dealCache = nil; T.advance(86401); eq(#A.FindDeals(), 0)
end)
test('sparse history never creates false discount deals and alerts are deduplicated', function()
    reset(); archive(500); A.SaveDealRule('Deals', '', 80, 0, 0); eq(#A.FindDeals(), 0)
    history(101, {{4, 1000}, {3, 1000}, {2, 1000}}); archive(500)
    local old, messages = A.Print, 0; A.Print = function() messages = messages + 1 end
    A.CheckDealAlerts(); A.CheckDealAlerts(); eq(messages, 1)
    A.Print = old
end)
test('shopping list restock targets retain inventory-aware semantics', function()
    reset(); M:SaveList('Restock test'); A.features.restock = true
    M:AddWatch({key = key(10940), name = 'Dust'}, 20, 1000)
    eq(A.db.lists['Restock test'][1].restock, true); eq(A.db.lists['Restock test'][1].quantity, 20)
end)
test('crafting counts owned reagents as costs and builds only missing shopping quantities', function()
    reset(); setup(101, 2, 4, 10)
    M:Remember(key(10940),'Dust',100,1);M:Remember(key(10938),'Essence',200,1);M:Remember(key(101),'Vest',1000,1)
    A.db.inventory[M.scope] = {interface = 16001, bags = {at = time(), counts = {[A.Key(key(10940))] = 3}}}
    local recipe = {id = 1, key = key(101), itemID = 101, name = 'Vest', output = 2, at = time(), reagents = {{id = 10940, quantity = 2}, {id = 10938, quantity = 1}}}
    local quote = A.CraftQuote(recipe); eq(quote.cost, 400); eq(quote.proceeds, 1900); eq(quote.profit, 1500)
    eq(#quote.missing, 1); eq(quote.missing[1].quantity, 1)
    check(A.ShopRecipe(recipe, 2)); eq(#A.db.lists['Crafting reagents'], 2)
    eq(A.db.lists['Crafting reagents'][1].quantity, 1); eq(A.db.lists['Crafting reagents'][2].quantity, 2)
    local unknown = {key = key(101), itemID = 101, output = 1, reagents = {{id = 9999, quantity = 1}}}
    check(not A.CraftQuote(unknown).profit)
end)
test('profession import skips headings preserves yields and flags missing reagent metadata', function()
    reset(); GetNumTradeSkills = function() return 3 end
    GetTradeSkillInfo = function(i) return i == 1 and 'Armor' or 'Vest', i == 1 and 'header' or 'optimal' end
    GetTradeSkillItemLink = function(i) return 'item:' .. (100 + i) end
    GetTradeSkillNumMade = function() return 1, 3 end; GetTradeSkillNumReagents = function() return 1 end
    GetTradeSkillReagentInfo = function() return 'Dust', 1, 4 end
    GetTradeSkillReagentItemLink = function(i) if i == 2 then return 'item:10940' end end
    eq(A.ImportRecipes(), 2); local recipe = A.features.recipes['item:102']; eq(recipe.output, 2); eq(recipe.reagents[1].quantity, 4)
    check(A.features.recipes['item:103'].incomplete)
    GetNumTradeSkills, GetTradeSkillInfo, GetTradeSkillItemLink, GetTradeSkillNumMade, GetTradeSkillNumReagents, GetTradeSkillReagentInfo, GetTradeSkillReagentItemLink = nil, nil, nil, nil, nil, nil, nil
end)
test('new tabs build alongside persistent details and remembered table sorting', function()
    reset(); for _, name in ipairs({'Deals', 'Crafting', 'Ledger', 'Settings'}) do A.OpenSuite(name); eq(A.suite.tab, name) end
    check(not A.suite.tablePanel:IsShown()); check(A.suite.optionButtons.tooltips)
    A.suite.optionButtons.tooltips.scripts.OnClick(); eq(A.Option('tooltips'), false)
    A.suite.optionButtons.glow.scripts.OnClick(); eq(A.Option('glow'), false); check(not A.sectionGlow:IsShown())
    A.ToggleTableSort('Scan', 'price'); local sorted = A.SortTableRows('Scan', {{key = key(1), price = 300}, {key = key(2), price = 100}})
    eq(sorted[1].price, 100); A.ToggleTableSort('Scan', 'price'); sorted = A.SortTableRows('Scan', sorted); eq(sorted[1].price, 300)
end)
test('uncached item tooltip can populate after metadata arrives', function()
    reset(); local tip, lines = T.widget(), 0
    tip.AddDoubleLine = function() lines = lines + 1 end
    A.AppendValueTooltip(tip, {key = key(101), link = 'item:101'}); eq(lines, 0); check(not tip.faValueSignature)
    setup(101, 2, 4, 10); archive(1000); A.AppendValueTooltip(tip, {key = key(101), link = 'item:101'})
    eq(lines, 3); check(tip:IsShown())
end)
test('expired auction invoices account for known deposits exactly once', function()
    reset(); setup(101, 2, 4, 10); post(101, 2, 1000, 75, 11)
    inbox = {{subject = 'Auction expired: Item 101', expires = time() + 30 * 86400}}; loaded, total = 1, 1; mailbox()
    AUCTION_EXPIRED_MAIL_SUBJECT = 'Auction expired: %s'
    GetInboxInvoiceInfo = function() return nil end
    GetInboxItemLink = function() return 'item:101' end
    GetInboxItem = function() return 'Item 101', 101, 1, 2 end
    A.ScanMailbox(); A.ScanMailbox(); eq(#A.features.ledger, 2)
    eq(A.features.ledger[2].kind, 'Expiration'); eq(A.features.ledger[2].profit, -75)
end)
test('posting review applies the edited minimum and records only confirmed posts', function()
    reset(); setup(101, 2, 4, 10); T.bag({itemID = 101, hyperlink = 'item:101'}); A.OpenSuite('Selling')
    A.SelectItemRow(M.bags[1])
    A.RememberDepth({key=M.bags[1].key,seen=time(),rows={}})
    A.suite.sellFloor:SetCopper(2000); A.suite.sellPrice:SetCopper(1000); A.suite.post.scripts.OnClick(); check(not M.pending and not M:Busy())
    A.suite.sellPrice:SetCopper(3000); A.suite.post.scripts.OnClick(); eq(M.pending.state, 'waiting'); eq(#A.features.ledger, 0)
    M:Confirm(); eq(M.pending.state, 'waiting'); T.bag(nil); T.event('AUCTION_HOUSE_AUCTION_CREATED', 888)
    eq(#A.features.ledger, 1); eq(A.features.ledger[1].kind, 'Posting'); check(not M.pending)
end)
test('modern recipe import handles choice reagents and unavailable schematics without false profit', function()
    reset(); C_TradeSkillUI = {
        GetAllRecipeIDs = function() return {1, 2, 3} end,
        GetRecipeInfo = function(id) return {name = 'Recipe ' .. id, learned = true} end,
        GetRecipeSchematic = function(id)
            if id == 3 then return nil end
            return {outputItemID = 101, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
                {quantityRequired = 2, reagents = id == 1 and {{itemID = 10940}} or {{itemID = 10940}, {itemID = 10938}}}}}
        end}
    eq(A.ImportRecipes(), 2); check(not A.features.recipes['1'].incomplete); check(A.features.recipes['2'].incomplete)
    check(not A.CraftQuote(A.features.recipes['2']).profit); C_TradeSkillUI = nil
end)
test('inventory retention physically removes expired bank and alt snapshots', function()
    reset(); A.db.inventory[M.scope] = {interface = 16001, bags = {at = time(), counts = {}}, bank = {at = time() - 91 * 86400, counts = {}}}
    A.db.inventory.old = {bags = {at = time() - 91 * 86400, counts = {}}}
    A.PruneFeatureHistory(time() - 90 * 86400)
    check(A.db.inventory[M.scope].bags); check(not A.db.inventory[M.scope].bank); check(not A.db.inventory.old)
end)
local function tooltipFields(row)
    local fields = {}; for _, line in ipairs(A.EstimateLines(row)) do fields[line[1]] = line[2] end
    return fields
end
test('every item category gets its last raw AH price while DE appears only when applicable', function()
    reset(); setup(2447, 1, 7, 1); archive(875, {key = key(2447)})
    local fields = tooltipFields({key = key(2447), link = 'item:2447'})
    eq(fields['AH last unit price'], A.Money(875)); check(fields['AH last seen']:find('0m old', 1, true))
    check(not fields['Vendor / item']); check(not fields['DE estimate']); check(not fields['DE estimate / item'])
    setup(101, 2, 4, 10); archive(1000)
    fields = tooltipFields({key = key(101), link = 'item:101'})
    eq(fields['AH last unit price'], A.Money(1000)); check(fields['DE estimate / item'])
end)
test('last recorded AH prices remain uncapped and before fees', function()
    reset(); setup(101, 2, 4, 10); history(101, {{4, 1000}, {3, 1000}, {2, 1000}}); archive(10000)
    local fields = tooltipFields({key = key(101), link = 'item:101'})
    eq(fields['AH last unit price'], A.Money(10000))
    check(not fields['AH estimate after fee / item'])
    eq(A.CompareItem({key = key(101), link = 'item:101'}).ah, math.floor(1250 * .95))
end)
test('last AH price uses the full retained 90 days without reviving expired data', function()
    reset(); setup(2447, 1, 7, 1); archive(2222, {key = key(2447), at = time() - 45 * 86400})
    local fields = tooltipFields({key = key(2447), link = 'item:2447'})
    eq(fields['AH last unit price'], A.Money(2222)); check(fields['AH last seen']:find('45d old', 1, true))
    check(not A.PriceStats(key(2447)).price); check(not fields['AH estimate after fee / item'])
    T.advance(46 * 86400); fields = tooltipFields({key = key(2447), link = 'item:2447'})
    eq(fields['AH last price'], 'No recorded price'); check(not fields['AH last unit price'])
end)
test('latest empty scan keeps the last known tooltip price but does not restore a live valuation', function()
    reset(); setup(101, 2, 4, 10); archive(1234, {at = time() - 60}); archive(nil)
    local fields = tooltipFields({key = key(101), link = 'item:101'})
    eq(fields['AH last unit price'], A.Money(1234)); check(fields['AH last seen']:find('1m old', 1, true))
    check(not fields['Latest unit check'])
    check(not A.CompareItem({key = key(101), link = 'item:101'}).ah)
end)
test('catalogue-only items show a labeled starting price without pretending it is per unit', function()
    reset(); setup(2447, 1, 7, 1); archive(nil, {key = key(2447), checked = false, browsePrice = 9000, complete = false})
    local fields = tooltipFields({key = key(2447), link = 'item:2447'})
    eq(fields['AH catalogue starting price'], 'From ' .. A.Money(9000))
    check(not fields['AH price basis']); check(not fields['AH price source'])
    check(not fields['AH last unit price']); check(not fields['AH estimate after fee / item'])
end)
test('tooltip resolves retained variants absent from the current market snapshot without mixing suffixes', function()
    reset(); local exact = key(101); exact.itemLevel, exact.itemSuffix = 40, 7
    archive(4444, {key = exact}); archive(800, {key = key(2447)})
    local resolved, ambiguous = A.KeyForLink('item:101:0:0:0:0:0:7', true)
    eq(A.Key(resolved), A.Key(exact)); check(not ambiguous); eq(A.LastAuctionPrice(resolved).unit.price, 4444)
    local plain = A.KeyForLink('item:101', true); check(not A.LastAuctionPrice(plain).unit)
    local alternate = key(101); alternate.itemLevel, alternate.itemSuffix = 50, 7
    archive(9999, {key = alternate}); archive(800, {key = key(2447)})
    resolved, ambiguous = A.KeyForLink('item:101:0:0:0:0:0:7', true); check(ambiguous)
    local fields = A.AuctionTooltipLines({key = resolved, ambiguous = ambiguous}); eq(fields[1][2], 'Exact variant not identified')
end)
test('last AH quote updates from live queries and survives loading an older scan', function()
    reset(); setup(101, 2, 4, 10); local old = archive(1000, {at = time() - 60})
    eq(A.LastAuctionPrice(key(101)).unit.price, 1000)
    M:Remember(key(101), 'Vest', 1500, 4); eq(A.LastAuctionPrice(key(101)).unit.price, 1500)
    check(A.LoadArchivedScan(old)); eq(A.LastAuctionPrice(key(101)).unit.price, 1500)
    local scope = M.scope; M.scope = scope .. '/other'; M.history = {}; check(not A.LastAuctionPrice(key(101)).unit)
    M.scope = scope
end)
test('normal non-gear item hover gets AH values away from the auction house without queries', function()
    reset(); setup(2447, 1, 7, 1); archive(9876, {key = key(2447)})
    A.ahOpen = false
    local tip, fields = T.widget(), {}
    tip.AddDoubleLine = function(_, label, value) fields[T.plain(label)] = T.plain(value) end
    A.AppendValueTooltip(tip, {key = key(2447), link = 'item:2447'})
    eq(fields['AH last unit price'], A.PlainMoney(9876)); check(not fields['DE estimate / item']); eq(#T.calls(), 0)
    setup(9999, 1, 7, 1); eq(tooltipFields({key = key(9999), link = 'item:9999'})['AH last price'], 'No recorded price')
end)

test("inventory counts match a full bag snapshot without looking up item metadata", function()
    reset()
    setup(10940,1,7,1); T.bag({itemID=10940,hyperlink="item:10940",stackCount=7})
    local detailed=A.BagSnapshot()
    local read=A.ReadItem
    A.ReadItem=function() error("count-only scan requested item metadata") end
    local ok, counts=pcall(A.CaptureInventory,false,true)
    A.ReadItem=read
    check(ok); eq(counts.counts[A.Key(key(10940))],7)
    eq(A.StorageIdentity(counts.counts),A.StorageIdentity(detailed.counts))
    check(next(detailed.items)); check(not next(counts.items))
end)
