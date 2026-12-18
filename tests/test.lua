local passed = 0
ERR_AUCTION_DATABASE_ERROR = 'Test auction failure'
-- UI assertions compare the visible content independently of display colors.
local function plain(text) return type(text)=='string' and (text:gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')) or text end
local function check(condition, message)
    assert(condition, message or 'assertion failed')
end
local function eq(actual, expected, message)
    assert(actual == expected, (message or 'mismatch') .. ': expected ' .. tostring(expected) .. ', got ' .. tostring(actual))
end
local function near(actual, expected)
    check(math.abs(actual - expected) < .00001, tostring(actual) .. ' ~= ' .. tostring(expected))
end
local function test(name, callback)
    local ok, err = xpcall(callback, debug.traceback)
    if not ok then error('FAIL ' .. name .. ': ' .. tostring(err), 0) end
    passed = passed + 1
    print('PASS ' .. name)
end
local now, clock, ready, combat = 0, 1700000000, true, false
GetTime = function() return now end
_G.time = function(day) return day and os.time(day) or clock + math.floor(now) end
GetBuildInfo = function() return '1.60.1', '70755', '2026-11-03', 16001 end
InCombatLockdown = function() return combat end
local function noop() end
local methods = {}
function methods:SetText(v) self.text = tostring(v) end
function methods:GetText() return self.text or '' end
function methods:SetScript(name, fn) self.scripts[name] = fn end
function methods:HookScript(name, fn)
    local old = self.scripts[name]
    self.scripts[name] = function(...) if old then old(...) end; fn(...) end
end
function methods:Show() self.shown = true; if self.scripts.OnShow then self.scripts.OnShow(self) end end
function methods:Hide() local was = self.shown; self.shown = false; if was and self.scripts.OnHide then self.scripts.OnHide(self) end end
function methods:SetShown(value) if value then self:Show() else self:Hide() end end
function methods:IsShown() return self.shown end
function methods:SetEnabled(value) self.enabled = value end
function methods:GetWidth() return 1920 end
function methods:GetHeight() return 1080 end
function methods:SetParent(parent) self.parent = parent end
function methods:GetParent() return self.parent end
function methods:SetFrameStrata(value) self.frameStrata=value end
function methods:GetFrameStrata() return self.frameStrata or self.parent and self.parent:GetFrameStrata() or 'MEDIUM' end
function methods:SetFrameLevel(value) self.frameLevel=value end
function methods:GetFrameLevel() return self.frameLevel or self.parent and self.parent:GetFrameLevel()+1 or 0 end
function methods:EnableMouse(value) self.mouseEnabled=value end
function methods:EnableMouseWheel(value) self.wheelEnabled=value end
function methods:SetBackdropColor(...) self.backdropColor={...} end
function methods:SetPoint(...)
    local point = {...}
    assert(point[2] ~= self, 'A frame cannot anchor to itself')
    self.point = point
end
function methods:SetValue(value)
    local previous=self.value;self.value=value
    if previous~=value and self.scripts.OnValueChanged then self.scripts.OnValueChanged(self,value)end
end
function methods:GetValue() return self.value end
function methods:SetMinMaxValues(minimum,maximum)
    self.minimum,self.maximum=minimum,maximum
    if self.value then self:SetValue(math.max(minimum,math.min(maximum,self.value)))end
end
function methods:SetThickness(value) self.thickness = value end
function methods:SetStartPoint(...) self.startPoint = {...} end
function methods:SetEndPoint(...) self.endPoint = {...} end
local function widget()
    return setmetatable({scripts = {}, text = '', shown = false}, {__index = function(_, key)
        if methods[key] then return methods[key] end
        if key:match('^[A-Z]') then return noop end
    end})
end
function methods:CreateFontString() return widget() end
function methods:SetJustifyV(value)
    assert(value == 'TOP' or value == 'MIDDLE' or value == 'BOTTOM', 'Invalid SetJustifyV alignment: ' .. tostring(value))
    self.justifyV = value
end
function methods:GetScript(name) return self.scripts[name] end
function methods:CreateTexture() return widget() end
function methods:SetThumbTexture(texture) self.thumb=self:CreateTexture();self.thumb:SetTexture(texture)end
function methods:GetThumbTexture() return self.thumb end
function methods:CreateLine() return widget() end
function methods:SetFont(path,size,flags) self.fontPath,self.fontSize,self.fontFlags=path,size,flags;return true end
function methods:GetFontString() self.font = self.font or widget(); return self.font end
function methods:SetFontString(font) self.font = font end
CreateFrame = function(_, _, parent, template)
    local w = widget(); w.parent = parent; w.template = template; w.TitleText = widget(); w.CloseButton = widget()
    -- The real AH template inherits parentArray="Tabs". Omitting this hid
    -- a self-anchor bug in the standalone (Auctionator disabled) path.
    if template == 'AuctionHouseFrameDisplayModeTabTemplate' then
        parent.Tabs = rawget(parent, 'Tabs') or {}
        table.insert(parent.Tabs, w)
    end
    return w
end
UIParent = widget()
UISpecialFrames, SlashCmdList = {}, {}
tinsert = table.insert
DEFAULT_CHAT_FRAME = {AddMessage = noop}
GameTooltip = widget()
IsShiftKeyDown = function() return false end
date = os.date
GetMoney = function() return 10000000 end
GetRealmName = function() return 'TestRealm' end
GetCurrentRegion = function() return 1 end
UnitFactionGroup = function() return 'Alliance' end
UnitGUID = function() return 'Player-Test' end
AuctionHouseFrame = widget()
AuctionHouseFrame.Tabs = {widget(), widget(), widget()}
AuctionHouseFrameDisplayMode = {Buy = {'SearchBar', 'BrowseResultsFrame'}, ItemSell = {'ItemSellFrame'}}
AuctionHouseFrame.SetDisplayMode = function(self, mode) self.displayMode = mode end
AuctionHouseFrame.SetTitle = function(self, text) self.title = text end
PanelTemplates_SelectTab = function(tab) tab.selected = true end
PanelTemplates_DeselectTab = function(tab) tab.selected = false end
PanelTemplates_TabResize = noop

local items, keyInfos, browse, itemRows, commodityRows = {}, {}, {}, {}, {}
local browseFull, searchFull, calls, lastCall = false, false, {}, nil
C_Item = {
    GetItemInfo = function(ref)
        local id = type(ref) == 'number' and ref or tonumber(ref:match('item:(%d+)'))
        local i = items[id]
        if not i or i.uncached then return end
        local requiredLevel=i.requiredLevel or 0;if i.unknownLevel then requiredLevel=nil end
        return i.name or ('Item ' .. id), 'item:' .. id, i.quality or 1, i.level or 1,
            requiredLevel, '', '', i.maxStack or 1, i.slot or '', 1234, i.vendor or 50, i.class or 7, i.subclass or 0, i.bindType or 2, 0
    end,
    RequestLoadItemDataByID = noop,
}
local function record(name, ...)
    calls[#calls + 1] = {name = name, args = {...}, at = now}
    lastCall = calls[#calls]
end
C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return ready end,
    SendBrowseQuery = function(q) record('browse', q) end,
    GetBrowseResults = function() return browse end,
    HasFullBrowseResults = function() return browseFull end,
    RequestMoreBrowseResults = function() record('moreBrowse') end,
    GetItemKeyInfo = function(key) return keyInfos[key.itemID] end,
    GetItemKeySampleLink = function(key) return 'item:' .. key.itemID end,
    SendSearchQuery = function(key) record('search', key) end,
    GetNumItemSearchResults = function(key) return #(itemRows[key.itemID] or {}) end,
    GetItemSearchResultInfo = function(key, index) return (itemRows[key.itemID] or {})[index] end,
    HasFullItemSearchResults = function() return searchFull end,
    RequestMoreItemSearchResults = function(key) record('moreItem', key); return searchFull end,
    GetNumCommoditySearchResults = function(id) return #(commodityRows[id] or {}) end,
    GetCommoditySearchResultInfo = function(id, index) return (commodityRows[id] or {})[index] end,
    HasFullCommoditySearchResults = function() return searchFull end,
    RequestMoreCommoditySearchResults = function(id) record('moreCommodity', id); return searchFull end,
}
hooksecurefunc = function(target, name, callback)
    local original = target[name]
    target[name] = function(...)
        local result = original(...)
        callback(...)
        return result
    end
end
local A = {}
for file in io.lines('SWMG/SWMG.toc') do
    if file:match('%.lua$') then assert(loadfile('SWMG/' .. file))('SWMG', A) end
end
local function event(name, ...) A.eventFrame.scripts.OnEvent(A.eventFrame, name, ...) end
local builtinRecipes = A.BuiltinRecipes
event('ADDON_LOADED', 'SWMG')
local settings = {minProfit = 0, minROI = 0, haircut = 10, cut = 5, maxBuyout = 0}
local function armor(id, level, quality)
    return {id = id or 1, level = level or 10, quality = quality or 2, classID = 4,
        subclassID = 1, equipLoc = 'INVTYPE_CHEST', bindType = 2, expansionID = 0, name = 'Armor', link = 'item:101'}
end
local function reset()
    A.persistenceBlocked=nil
    A.sniperActivity=nil
    A.deValuationDirty=nil
    A.Profession.knownRecipeSync=nil
    A.Market.cancelReceiptGuard=nil
    A.Market.cancelledStock,A.Market.craftAuctionStock=nil,nil
    A.purchaseRevision=0
    A.pageMemory=nil;A.Market.shoppingOrigin=nil
    A.Market.shoppingBack=nil
    A.Market.purchasedAuctions,A.Market.postedBagCaps,A.Market.bagRefreshAt,A.Market.ownedDirty=nil,nil,nil,nil
    A.tradeProgress=nil
    A.saleAlertReceipts = nil
    A.craftMaterialLimits,A.craftMaterialLimitRevision=nil,0
    A.Profession.writCache,A.Profession.writJob,A.writQuestRevision=nil,nil,0
    A.Profession.crateCache,A.Profession.crateJob,A.Profession.crateOrder,A.Profession.cratePurchaseRecipe=nil,nil,nil,nil
    A.Profession.firstAidCache,A.Profession.firstAidJob=nil,nil
    if A.Profession then A.CancelRecipeImportSync(true); A.Profession.learnedRecipeJob = nil end
    A.cancelUndercutBatch=nil
    A.dePurchase=nil
    if A.HideReview then A.HideReview() end
    A.vendorBargainCache,A.vendorBargainJob,A.vendorBargainRequestAt,A.vendorBargainRequests=nil,nil,nil,nil
    -- Isolate unit fixtures from the real bundled dataset. Integration/replay
    -- checks restore featureHarness.builtinRecipes explicitly.
    A.BuiltinRecipes = nil
    A.craftCatalogueJob = nil
    A.tabPreload,A.dePreviewWarm,A.dePreloadedPreview=nil,nil,nil
    if A.Profession then A.Profession.craftDEJob, A.Profession.craftDECache, A.Profession.craftDECheck = nil, nil, nil end
    A.deBatchJob=nil
    if A.window and A.window.breakdown then A.window.breakdown.showBatch=nil end
    A.deReferences,A.db.deItemCache,A.itemDataSignalDB,A.itemDataSignals=nil,nil,nil,nil
    A.db.itemNames=nil
    A.savedMarketIndex,A.marketEstimateRevision,A.craftUseScanOnly,A.craftSelectedReport=nil,0,nil,nil
    A.Market.savedBrowse,A.Market.savedBrowseSource,A.Market.view=nil,nil,nil
    A.dePreviewJob, A.dePreviewCache, A.nextDEPreview = nil, nil, nil
    A.retentionJob,A.retentionNeeded=nil,nil
    A.deJob, A.deCache, A.storageQueue, A.storageQueued, A.storageJob, A.sortedTables = nil, nil, nil, nil, nil, nil
    A.storageCleanupNeeded,A.storagePoolState,A.db.archivePool=nil,nil,nil
    A.pendingDealAlerts, A.dealJob, A.materialQuoteCache = nil, nil, nil
    A.loadJob, A.homeJob, A.homeCache, A.homeDETop, A.deTop, A.profilePreview = nil, nil, nil, nil, nil, nil
    A.homeScanPair,A.homeScanChanges,A.homeScanJob,A.deCompactJob=nil,nil,nil,nil
    if A.suite and A.suite.home then A.suite.home.showOpportunities=nil end
    A.scanViewJob,A.scanViewCache,A.loadedScanCache=nil,nil,nil
    A.listRefreshStatus=nil
    A.accountJob,A.accountCache,A.sharedArchive,A.transferPreview,A.repostCurrent,A.repostID=nil,nil,nil,nil,nil,nil
    if A.suite and A.suite.profitLoss then A.suite.profitLoss.accountSelection=nil end
    A.db.profileLibrary, A.db.profileUndo, A.qualityRevision, A.deQualityHidden = nil, nil, 0, 0
    A.Scanner.run = nil
    A.scanMode = nil
    A.craftCandidateReport,A.craftRefreshRevision=nil,0
    A.nameCache, A.nameRequests, A.itemLoadRequests, A.marketSnapshot, A.deSearch = {}, {}, {}, {}, ''
    A.Market.job, A.Market.sequence, A.Market.pending = nil, nil, nil
    A.Market.rows, A.Market.owned, A.Market.bags, A.Market.sellResult = {}, {}, {}, nil
    A.offers, A.prices, A.rows, A.snapshot = {}, {}, {}, nil
    A.ahOpen = true
    now, ready, combat = now + 100, true, false
    browse, itemRows, commodityRows, items, keyInfos = {}, {}, {}, {}, {}
    browseFull, searchFull, calls, lastCall = false, false, {}, nil
    A.db.settings = {minProfit = 0, minROI = 0, haircut = 10, cut = 5, maxBuyout = 0}
    A.db.priceCaps = {}
    A.db.features, A.db.options, A.db.inventory = {}, {}, {}
    A.features, A.options, A.dealCache = nil, nil, nil
    A.InitFeatures(); A.options.autoCompetitors = false
    A.budgetSpent, A.ledgerRevision, A.inventoryRevision = 0, 0, 0
    A.learningRun, A.mailOpen, A.sellQueue, A.sellQueueCurrent = nil, nil, nil, nil
    if A.Mailbox then A.Mailbox.ledgerScan, A.Mailbox.ledgerError = nil, nil end
    A.db.scans = {}
    A.db.scanArchive = {}
    A.archiveIndex, A.recoveredArchives, A.historyOverviewJob = nil, nil, nil
    A.archiveRevision, A.historyRevision = 0, 0
    A.lastHistoryPrune = nil
    A.db.lastBulkRequest = nil
    A.Scanner.bulkEventRegistered = false
end
local function tick(seconds)
    now = now + (seconds or 1)
    A.Scanner:Tick()
    A.Market:Tick()
end
local function key(id) return {itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0} end
local function setupItem(id, quality, class, level)
    items[id] = {quality = quality, class = class, level = level, slot = class == 4 and 'INVTYPE_CHEST' or ''}
    keyInfos[id] = {quality = quality, isCommodity = class == 7, isEquipment = class == 4}
    return {itemKey = key(id)}
end
local function startCompleteBrowse(rows, mode)
    browse, browseFull = rows, true
    A.Scanner:Start(mode or 'targeted'); tick()
    event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
    tick()
end
local function chooseMenu(text)
    local menu=A.actionMenu;check(menu and menu:IsShown(),'No open menu')
    for _,row in ipairs(menu.rows)do
        if row:IsShown() and row:GetText()==text then
            check(row.enabled,'Disabled choice: '..text);row.scripts.OnClick(row);return
        end
    end
    error('Missing menu choice: '..text)
end

test('Lua 5.1 startup and TOC order', function()
    eq(_VERSION, 'Lua 5.1'); check(A.db); check(SlashCmdList.FOREVERDISENCHANT)
end)
test('green armor and weapon yield probabilities differ', function()
    local i = armor()
    local y = A.GetYields(i)
    near(y[1].expected, 1.2); near(y[2].expected, .3)
    i.classID = 2; i.equipLoc = 'INVTYPE_WEAPON'
    y = A.GetYields(i)
    near(y[1].expected, .3); near(y[2].expected, 1.2)
end)
test('dust bracket boundaries and weapon essence exception', function()
    for _, x in ipairs({{25, 10940}, {26, 11083}, {35, 11083}, {36, 11137}, {45, 11137}, {46, 11176}, {55, 11176}, {56, 16204}}) do
        eq(A.GetYields(armor(1, x[1]))[1].id, x[2])
    end
    local i = armor(1, 25); i.classID = 2; i.equipLoc = 'INVTYPE_WEAPON'
    eq(A.GetYields(i)[2].id, 10939)
    eq(A.GetYields(armor(1, 25))[2].id, 10998)
end)
test('unsupported levels, non-gear, exclusions and custom yields', function()
    check(not A.GetYields(armor(1, 90)))
    local i = armor(); i.equipLoc = 'INVTYPE_TABARD'; check(not A.GetYields(i))
    check(not A.GetYields(armor(11287)))
    A.ItemYields[999] = {{id = 10940, expected = 2}}
    eq(A.GetYields(armor(999, 100))[1].expected, 2)
    A.ItemYields[999] = nil
end)
test('rare and epic brackets', function()
    eq(A.GetYields(armor(1, 30, 3))[1].id, 11084)
    near(A.GetYields(armor(1, 60, 3))[1].expected, .99)
    eq(A.GetYields(armor(1, 50, 4))[1].expected, 3)
    eq(A.GetYields(armor(1, 60, 4))[1].expected, 1)
end)
test('whole-stack profit, commission and price buffer', function()
    local offer = {item = armor(), quantity = 2, buyout = 1000, auctionID = 1}
    local row = A.Evaluate(offer, {[10940] = {price = 1000}, [10938] = {price = 2000}}, settings)
    near(row.gross, 3600); eq(row.net, 3078); eq(row.profit, 2078); near(row.roi, 207.8)
end)
test('baseline material probabilities retain armor, weapon, rare and epic outcomes', function()
    local prices = {[10940] = {price = 1000}, [10938] = {price = 4000}}
    local _, _, outputs = A.Value(armor(), prices)
    near(outputs[1].chance, .8); near(outputs[1].average, 1.5)
    near(outputs[2].chance, .2); near(outputs[2].average, 1.5)
    local weapon = armor(); weapon.classID = 2; weapon.equipLoc = 'INVTYPE_WEAPON'
    local _, _, weaponOutputs = A.Value(weapon, prices)
    near(weaponOutputs[1].chance, .2); near(weaponOutputs[2].chance, .8)
    for _, quality in ipairs({2, 3, 4}) do
        for _, level in ipairs({5, 15, 20, 25, 30, 35, 40, 45, 50, 55, 56, 60, 65, 80}) do
            local yields = A.GetYields(armor(101, level, quality))
            if yields then
                local total = 0
                for _, output in ipairs(yields) do total = total + output.chance; check(output.expected >= output.chance) end
                near(total, 1)
            end
        end
    end
    local rare = A.GetYields(armor(101, 60, 3))
    near(rare[1].chance, .99); near(rare[2].chance, .01)
    local epic = A.GetYields(armor(101, 65, 4))[1]
    eq(epic.chance, 1); eq(epic.expected, 1.5)
end)

test('breakdown values reconcile caps, fees, buffer and final copper rounding', function()
    local row = A.Evaluate({item = armor(), quantity = 2, buyout = 2000},
        {[10940] = {price = 1000}, [10938] = {price = 4000}}, settings)
    near(row.breakdown[1].value, 1200); near(row.breakdown[2].value, 1200)
    near(row.gross, 4800); near(row.fee, 240); near(row.buffer, 456); eq(row.net, 4104); eq(row.profit, 2104)
    near(row.gross - row.fee - row.buffer - row.rounding - row.buyout, row.profit)
    local capped = A.Evaluate({item = armor(), quantity = 2, buyout = 2000},
        {[10940] = {price = 1000}, [10938] = {price = 4000}}, settings, {[10940] = 800})
    eq(capped.breakdown[1].marketPrice, 1000); eq(capped.breakdown[1].price, 800); check(capped.breakdown[1].capped)
    eq(capped.net, 3693); near(capped.rounding, .6)
    near(capped.gross - capped.fee - capped.buffer - capped.rounding - capped.buyout, capped.profit)
end)

test('custom expected yields do not invent probabilities and accept optional valid chances', function()
    A.ItemYields[999] = {{id = 10940, expected = 1.125}}
    local function output() local _, _, b = A.Value(armor(999), {[10940] = {price = 1000}}); return b[1] end
    check(not output().chance); check(not output().average); near(output().value, 1125)
    A.ItemYields[999][1].chance = .75
    near(output().chance, .75); near(output().average, 1.5)
    for _, invalid in ipairs({0, -.1, 1.1, '75%', 0/0}) do
        A.ItemYields[999][1].chance = invalid; check(not output().chance); near(output().value, 1125)
    end
    A.ItemYields[999][1].chance, A.ItemYields[999][1].expected = 1, .2
    check(not output().chance)
    A.ItemYields[999] = nil
end)

test('missing material price excludes the entire estimate', function()
    local value, reason = A.Value(armor(), {[10940] = {price = 1000}}, {[10938] = 2000})
    check(not value); eq(reason, 'unpriced')
end)
test('caps only reduce fresh prices and lowest ask wins', function()
    local prices = {}
    A.AddPrice(prices, 10940, 5000, 100); A.AddPrice(prices, 10940, 1000, 1)
    eq(prices[10940].price, 1000); eq(prices[10940].quantity, 101)
    prices[10938] = {price = 2000}
    near(A.Value(armor(), prices, {[10940] = 500}), 1200)
    near(A.Value(armor(), prices, {[10940] = 9000}), 1800)
end)
test('bid-only, owned auctions and filters', function()
    check(not A.Evaluate({item = armor(), buyout = 0, quantity = 1}, {}, settings))
    check(not A.Evaluate({item = armor(), buyout = 100, quantity = 1, owned = true}, {}, settings))
    check(not A.Passes({profit = -1, roi = -1, buyout = 1}, settings))
    check(not A.Passes({profit = 1000, roi = 100, buyout = 500}, {minProfit = 100, minROI = 10, maxBuyout = 100}))
end)
test('profit sorting and ROI sorting', function()
    local rows = {{profit = 10, roi = 50, buyout = 20}, {profit = 20, roi = 20, buyout = 100}}
    A.SortRows(rows, 'profit'); eq(rows[1].profit, 20)
    A.SortRows(rows, 'roi'); eq(rows[1].roi, 50)
end)
test('closed AH and wrong client refuse a scan', function()
    reset(); A.ahOpen = false; A.Scanner:Start(); check(not A.Scanner:Busy())
    A.ahOpen = true
    local original = GetBuildInfo; GetBuildInfo = function() return '', '', '', 120000 end
    A.Scanner:Start(); check(not A.Scanner:Busy()); GetBuildInfo = original
end)
test('shared throttle and minimum request interval', function()
    reset(); A.Scanner:Start(); ready = false; tick(); eq(#calls, 0)
    ready = true; tick(); eq(#calls, 1)
    event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
    tick(.2); eq(#calls, 1); tick(.7); eq(#calls, 2)
end)
test('browse pages finish only after server says complete', function()
    reset(); A.Scanner:Start('detailed'); tick()
    browse = {setupItem(200, 1, 7, 1)}
    event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED'); check(A.Scanner:Busy())
    event('AUCTION_HOUSE_BROWSE_RESULTS_ADDED'); eq(#calls, 1)
    tick(); eq(lastCall.name, 'moreBrowse')
    browseFull = true; event('AUCTION_HOUSE_BROWSE_RESULTS_ADDED'); tick()
    check(A.Scanner:Busy()); tick(); searchFull = true
    event('COMMODITY_SEARCH_RESULTS_UPDATED', 200); tick()
    check(not A.Scanner:Busy()); check(A.snapshot.complete); eq(A.snapshot.marketCount, 1)
end)
test('end-to-end material pagination and real gear listings', function()
    reset()
    local rows = {setupItem(10940, 1, 7, 1), setupItem(10938, 1, 7, 1), setupItem(101, 2, 4, 10)}
    startCompleteBrowse(rows); tick(); eq(lastCall.args[1].itemID, 10940)
    commodityRows[10940] = {{unitPrice = 1000, quantity = 10, auctionID = 1}}
    event('COMMODITY_SEARCH_RESULTS_UPDATED', 10940)
    tick(); eq(lastCall.name, 'moreCommodity')
    commodityRows[10940][2] = {unitPrice = 900, quantity = 20, auctionID = 2}
    searchFull = true; event('COMMODITY_SEARCH_RESULTS_ADDED', 10940); tick(); tick()
    eq(lastCall.args[1].itemID, 10938)
    commodityRows[10938] = {{unitPrice = 2000, quantity = 50, auctionID = 3}}
    event('COMMODITY_SEARCH_RESULTS_UPDATED', 10938); tick(); tick()
    eq(lastCall.args[1].itemID, 101)
    itemRows[101] = {
        {auctionID = 4, itemLink = 'item:101', quantity = 2, buyoutAmount = 1000},
        {auctionID = 5, itemLink = 'item:101', quantity = 1, buyoutAmount = 200, containsOwnerItem = true},
        {auctionID = 6, itemLink = 'item:101', quantity = 1, buyoutAmount = 200, containsAccountItem = true},
        {auctionID = 7, itemLink = 'item:101', quantity = 1, buyoutAmount = 0},
        {auctionID = 4, itemLink = 'item:101', quantity = 2, buyoutAmount = 1000},
    }
    event('ITEM_SEARCH_RESULTS_UPDATED', key(999)); eq(A.Scanner.run.phase, 'search')
    event('ITEM_SEARCH_RESULTS_UPDATED', key(101)); tick()
    check(not A.Scanner:Busy()); check(A.snapshot.complete); eq(A.snapshot.checked, 3)
    A.Rebuild()
    eq(#A.rows, 1); eq(A.rows[1].buyout, 1000); eq(A.rows[1].quantity, 2)
    eq(A.prices[10940].price, 900); eq(A.prices[10940].quantity, 30)
    eq(A.rows[1].profit, math.floor(3360 * .95 * .90) - 1000)
end)
test('item search pagination and non-commodity stack material price', function()
    reset()
    local rows = {setupItem(10940, 1, 7, 1)}; keyInfos[10940].isCommodity = false
    startCompleteBrowse(rows); tick()
    itemRows[10940] = {{auctionID = 1, quantity = 5, buyoutAmount = 2500}}
    event('ITEM_SEARCH_RESULTS_UPDATED', key(10940)); tick(); eq(lastCall.name, 'moreItem')
    searchFull = true; event('ITEM_SEARCH_RESULTS_ADDED', key(10940)); tick()
    eq(A.prices[10940].price, 500); eq(A.prices[10940].quantity, 5)
end)
test('uncached browse metadata is retried', function()
    reset(); local rows = {setupItem(101, 2, 4, 10)}; items[101].uncached = true
    startCompleteBrowse(rows); eq(A.Scanner.run.phase, 'classify')
    items[101].uncached = false; tick(); tick(); eq(lastCall.name, 'search')
end)
test('uncached listing recovers without duplicate price or offer', function()
    reset(); startCompleteBrowse({setupItem(101, 2, 4, 10)}); tick()
    itemRows[101] = {{auctionID = 1, quantity = 1, buyoutAmount = 200, itemLink = 'item:101'}}
    searchFull = true; items[101].uncached = true
    event('ITEM_SEARCH_RESULTS_UPDATED', key(101)); tick(); eq(A.Scanner.run.phase, 'read')
    items[101].uncached = false; tick(); eq(#A.offers, 1); check(A.snapshot.complete)
end)
test('failed item cache skips current search and continues', function()
    reset(); startCompleteBrowse({setupItem(101, 2, 4, 10), setupItem(102, 2, 4, 10)}); tick()
    itemRows[101] = {{auctionID = 1, quantity = 1, buyoutAmount = 200, itemLink = 'item:101'}}
    items[101].uncached = true; searchFull = true
    event('ITEM_SEARCH_RESULTS_UPDATED', key(101)); tick(21); tick()
    eq(lastCall.args[1].itemID, 102); eq(A.Scanner.run.phase, 'search')
    event('ITEM_SEARCH_RESULTS_UPDATED', key(102)); tick()
    check(not A.snapshot.complete); eq(A.snapshot.skipped, 1)
end)
test('query timeout skips and stale events do not finish next query', function()
    reset(); startCompleteBrowse({setupItem(101, 2, 4, 10), setupItem(102, 2, 4, 10)}); tick()
    tick(46); tick(); eq(lastCall.args[1].itemID, 102)
    searchFull = true; event('ITEM_SEARCH_RESULTS_UPDATED', key(101)); check(A.Scanner:Busy())
    event('ITEM_SEARCH_RESULTS_UPDATED', key(102)); tick(); check(not A.snapshot.complete)
end)
test('AH close, external searches and combat cancel safely', function()
    reset(); A.Scanner:Start(); tick(); event('AUCTION_HOUSE_CLOSED'); check(not A.Scanner:Busy()); check(not A.snapshot.complete)
    reset(); A.Scanner:Start(); tick(); C_AuctionHouse.SendBrowseQuery({searchString = 'external'}); check(not A.Scanner:Busy())
    reset(); A.Scanner:Start(); combat = true; tick(); check(not A.Scanner:Busy()); combat = false
end)
test('browse timeout and pagination stall are explicit partial results', function()
    reset(); A.Scanner:Start(); tick(); tick(46); check(not A.Scanner:Busy()); check(not A.snapshot.complete)
    reset(); A.Scanner:Start(); tick()
    for i = 1, 3 do event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED'); tick() end
    check(not A.Scanner:Busy()); check(not A.snapshot.complete)
end)
test('new scan does not reuse old prices', function()
    reset(); A.prices[10940] = {price = 9999}; A.Scanner:Start(); check(not A.prices[10940])
end)
test('UI builds, filters update, materials and slash commands work', function()
    reset(); SlashCmdList.FOREVERDISENCHANT(''); eq(A.suite.tab,'Home'); check(A.suite.panels.Home:IsShown()); A.OpenSuite('Disenchant'); check(A.window:IsShown()); eq(#A.window.rows, A.DEPageSize())
    A.window.profitInputs[1]:SetText('0'); A.window.profitInputs[2]:SetText('75'); A.window.profitInputs[3]:SetText('0')
    A.ApplySettings(); eq(A.db.settings.minProfit, 7500)
    A.window.inputs[2]:SetText('150'); A.ApplySettings(); eq(A.db.settings.haircut, 99)
    SlashCmdList.FOREVERDISENCHANT('cap 10940 0.12'); eq(A.db.priceCaps[10940], 1200)
    SlashCmdList.FOREVERDISENCHANT('cap 10940 0'); check(not A.db.priceCaps[10940])
    SlashCmdList.FOREVERDISENCHANT('materials'); check(A.priceWindow:IsShown())
end)
local M, AH = A.Market, C_AuctionHouse
local owned, ownedFull, quoteSeconds, deposit = {}, true, 10, 100
local bagInfo = {itemID = 101, hyperlink = 'item:101'}
local postConfirmation = false
Enum = {ItemCommodityStatus = {Commodity = 2}}
ItemLocation = {CreateFromBagAndSlot = function(_, bag, slot) return {bag = bag, slot = slot} end}
C_Container = {
    GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end,
    GetContainerItemInfo = function(bag, slot) if bag == 0 and slot == 1 then return bagInfo end end,
}
C_Item.DoesItemExist = function() return bagInfo ~= nil end
AH.GetAvailablePostCount = function() return 20 end
AH.GetItemKeyFromItem = function() return key(bagInfo.itemID) end
AH.GetItemCommodityStatus = function() return bagInfo.itemID == 10940 and 2 or 1 end
AH.CalculateCommodityDeposit = function(...) record('depositCommodity', ...); return deposit end
AH.CalculateItemDeposit = function(...) record('depositItem', ...); return deposit end
AH.QueryOwnedAuctions = function(...) record('owned', ...) end
AH.HasFullOwnedAuctionResults = function() return ownedFull end
AH.GetNumOwnedAuctions = function() return #owned end
AH.GetOwnedAuctionInfo = function(i) return owned[i] end
AH.CanCancelAuction = function(id) for _, r in ipairs(owned) do if r.auctionID == id then return r.status == 0 end end; return false end
AH.GetCancelCost = function() return 50 end
AH.GetQuoteDurationRemaining = function() return quoteSeconds end
AH.StartCommoditiesPurchase = function(...) record('startPurchase', ...) end
AH.CancelCommoditiesPurchase = function(...) record('cancelQuote', ...) end
AH.ConfirmCommoditiesPurchase = function(...) record('confirmPurchase', ...) end
AH.PlaceBid = function(...) record('buyItem', ...) end
AH.PostItem = function(...) record('postItem', ...); return postConfirmation end
AH.PostCommodity = function(...) record('postCommodity', ...); return postConfirmation end
AH.ConfirmPostItem = function(...) record('confirmPostItem', ...) end
AH.ConfirmPostCommodity = function(...) record('confirmPostCommodity', ...) end
AH.CancelAuction = function(...) record('cancelAuction', ...) end
AH.GetAuctionInfoByID = function(id)
    for itemID, rows in pairs(itemRows) do for _, r in ipairs(rows) do
        if r.auctionID == id then return {itemKey = key(itemID), buyoutAmount = r.buyoutAmount} end
    end end
end
local function marketSearch(id, commodity, rows)
    setupItem(id, commodity and 1 or 2, commodity and 7 or 4, 10)
    if commodity then commodityRows[id] = rows else itemRows[id] = rows end
    searchFull = true
    local result
    M:Search(key(id), function(r) result = r end); tick()
    event(commodity and 'COMMODITY_SEARCH_RESULTS_UPDATED' or 'ITEM_SEARCH_RESULTS_UPDATED', commodity and id or key(id))
    return result
end
local function itemOffer(id, price, qty, own)
    return {auctionID = id, buyoutAmount = price, quantity = qty, itemLink = 'item:101', containsOwnerItem = own}
end

test('shopping browse paginates and saves only complete catalogue observations', function()
    reset(); setupItem(10940, 1, 7, 1); M.history = {}
    browse = {{itemKey = key(10940), minPrice = 100, totalQuantity = 10}}
    M:Browse('dust'); tick(); eq(lastCall.args[1].searchString, 'dust')
    event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED'); check(not next(M.history)); tick(); eq(lastCall.name, 'moreBrowse')
    browseFull = true; event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
    eq(#M.rows, 1); eq(M.history[A.Key(key(10940))].price, 100); check(not M:Busy())
end)
test('shopping search paginates, normalizes stacks and rejects wrong-key events', function()
    reset(); setupItem(101, 2, 4, 10)
    itemRows[101] = {itemOffer(11, 1000, 2), itemOffer(12, 900, 1, true)}
    local result
    M:Search(key(101), function(r) result = r end); tick()
    event('ITEM_SEARCH_RESULTS_UPDATED', key(999)); check(M:Busy())
    event('ITEM_SEARCH_RESULTS_UPDATED', key(101)); tick(); eq(lastCall.name, 'moreItem')
    searchFull = true; event('ITEM_SEARCH_RESULTS_UPDATED', key(101))
    eq(#result.rows, 2); eq(result.competitor, 500); eq(result.byID[11].total, 1000)
end)
test('commodity mixed-owner bucket counts only available competitor quantity', function()
    reset()
    local result = marketSearch(10940, true, {{unitPrice = 100, quantity = 20, numOwnerItems = 5, containsOwnerItem = true}, {unitPrice = 90, quantity = 5, numOwnerItems = 5, containsOwnerItem = true}})
    eq(result.competitor, 100); eq(result.rows[2].available, 15)
end)
test('saved lists validate budgets, preserve variants and check price ceilings', function()
    reset(); M:SaveList('Materials'); A.db.lists.Materials = {}
    M:AddWatch({key = key(10940), name = 'Dust'}, '10', 120)
    M:AddWatch({key = key(10940), name = 'Dust'}, '20', 110); eq(#A.db.lists.Materials, 1)
    M:AddWatch({key = key(10940), name = 'Dust'}, '1.5', 100); eq(A.db.lists.Materials[1].quantity, 20)
    setupItem(10940, 1, 7, 1); commodityRows[10940] = {{unitPrice = 100, quantity = 25}}; searchFull = true
    M:ScanList(); tick(); event('COMMODITY_SEARCH_RESULTS_UPDATED', 10940)
    check(M.rows[1].deal); eq(M.rows[1].maximum, 110); check(not M:Busy())
end)
test('history retains every observation and separates item variants', function()
    reset(); M.history = {}
    local k = key(101); M:Remember(k, 'Armor', 100, 2); M:Remember(k, 'Armor', 120, 3)
    eq(#M.history[A.Key(k)].points, 2); eq(M.history[A.Key(k)].price, 120)
    k.itemSuffix = 9; M:Remember(k, 'Suffix', 150, 2); eq(#M:HistoryRows(), 2)
    for i = 1, 110 do now = now + 3600; M:Remember(k, 'Suffix', i, 1) end
    eq(#M.history[A.Key(k)].points, 111)
end)
test('suite and disenchant share query ownership and throttle', function()
    reset(); M:Browse('dust'); tick(); A.Scanner:Start(); check(not A.Scanner:Busy())
    C_AuctionHouse.SendBrowseQuery({searchString = 'external'}); check(not M:Busy())
    A.Scanner:Start(); tick(); M:Browse('dust'); check(not M:Busy()); check(A.Scanner:Busy())
    A.Scanner:Stop(); M:Browse('dust'); local count = #calls; tick(.2); eq(#calls, count); tick(1); check(#calls > count)
end)
test('suite timeout and close never leave a query or quote active', function()
    reset(); M:Browse('dust'); tick(); tick(46); check(not M:Busy())
    M:Browse('dust'); event('AUCTION_HOUSE_CLOSED'); check(not M:Busy()); check(not M.pending)
end)
test('fresh item buyout submits on the purchase click without a confirmation dialog',function()
    reset();local result=marketSearch(101,false,{itemOffer(11,1000,2)})
    M:Buy(result.rows[1],1,0);eq(M.pending.total,1000);eq(M.pending.state,'waiting')
    eq(lastCall.name,'buyItem');eq(lastCall.args[2],1000);check(not A.suite.review:IsShown())
    local count=#calls;M:Buy(result.rows[1],1,0);M:Confirm();eq(#calls,count)
    event('ITEM_PURCHASED',101);check(not M.pending)
end)
test('changed buyout and externally replaced results cannot be bought',function()
    reset();local result=marketSearch(101,false,{itemOffer(11,1000,2)})
    itemRows[101][1].buyoutAmount=2000;M:Buy(result.rows[1],1,0);check(not M.pending);check(lastCall.name~='buyItem')
    itemRows[101][1].buyoutAmount=1000;C_AuctionHouse.SendBrowseQuery({})
    M:Buy(result.rows[1],1,0);check(not M.pending);check(lastCall.name~='buyItem')
end)
test('commodity quote enforces selected ceiling and whole order budget', function()
    reset(); local r = marketSearch(10940, true, {{unitPrice = 100, quantity = 100}}).rows[1]
    M:Buy(r, 10, 110); eq(lastCall.name, 'startPurchase'); event('COMMODITY_PRICE_UPDATED', 101, 1010); check(not M.pending)
    quoteSeconds = 0; M:Buy(r, 10, 0); event('COMMODITY_PRICE_UPDATED', 100, 1000); check(not M.pending); check(lastCall.name ~= 'confirmPurchase')
    quoteSeconds = 10; M:Buy(r, 10, 0); event('COMMODITY_PRICE_UPDATED', 100, 1000); M:Confirm()
    eq(lastCall.name, 'confirmPurchase'); eq(lastCall.args[2], 10)
    event('COMMODITY_PURCHASE_SUCCEEDED'); check(not M.pending)
end)
test('commodity invalid quantities and stale quote rows are rejected', function()
    reset(); local r = marketSearch(10940, true, {{unitPrice = 100, quantity = 100}}).rows[1]
    M:Buy(r, 1.5, 0); check(not M.pending)
    now = now + 61; M:Buy(r, 10, 0); check(not M.pending)
end)
test('item purchase budget and changed price are enforced before the direct buy',function()
    reset();local r=marketSearch(101,false,{itemOffer(11,1000,2)}).rows[1]
    M:Buy(r,1,499);check(not M:Busy());check(not M.pending)
    itemRows[101][1].buyoutAmount=1001;M:Buy(r,1,500)
    check(not M.pending);check(lastCall.name~='buyItem')
end)
test('owned scan waits for complete results and equal prices are not undercuts', function()
    reset(); setupItem(101, 2, 4, 10)
    owned = {{auctionID = 11, itemKey = key(101), quantity = 2, buyoutAmount = 1000, status = 0}}
    itemRows[101] = {itemOffer(11, 1000, 2, true), itemOffer(12, 500, 1)}; searchFull = true
    ownedFull = false; M:LoadOwned(true); tick(); event('OWNED_AUCTIONS_UPDATED'); eq(#M.owned, 0)
    ownedFull = true; event('OWNED_AUCTIONS_UPDATED'); tick(); event('ITEM_SEARCH_RESULTS_UPDATED', key(101))
    check(not M.owned[1].undercut); eq(M.owned[1].check, 'Tied lowest')
end)
test('bag posting reviews deposit and refuses a moved item', function()
    reset(); setupItem(101, 2, 4, 10); bagInfo = {itemID = 101, hyperlink = 'item:101'}
    M:ReadBags(); eq(#M.bags, 1); eq(M.bags[1].quantity, 1)
    M:PreparePost(M.bags[1], 1, 1000, 2); eq(M.pending.deposit, 100)
    bagInfo = {itemID = 102, hyperlink = 'item:102'}; M:Confirm(); check(not M.pending); check(lastCall.name ~= 'postItem')
end)
test('selling selection keeps posting controls visible and history returns to the same draft', function()
    reset(); setupItem(101, 2, 4, 10); bagInfo = {itemID = 101, hyperlink = 'item:101'}
    A.OpenSuite('Selling'); local f = A.suite
    check(not f.itemPane.history.enabled); check(not f.post.enabled)
    f.rows[1].scripts.OnClick(f.rows[1]); local row = f.selected
    eq(row, M.bags[1]); check(not f.itemView or not f.itemView:IsShown()); check(f.panels.Selling:IsShown())
    check(f.post.enabled); check(f.itemPane.history.enabled); eq(f.sellQty:GetText(), '1')
    A.RememberDepth({key=row.key,seen=time(),rows={}})
    f.sellPrice:SetCopper(1000); f.durationIndex = 3
    local requests = #calls
    f.itemPane.history.scripts.OnClick(); check(f.itemView:IsShown()); eq(f.itemView.back:GetText(), 'Back to Selling')
    f.itemView.back.scripts.OnClick()
    check(not f.itemView:IsShown()); check(f.panels.Selling:IsShown()); eq(f.selected, row)
    eq(f.sellPrice:GetCopper(), 1000); eq(f.sellQty:GetText(), '1'); eq(f.durationIndex, 3); eq(#calls, requests)
    f.post.scripts.OnClick(); check(M.pending); eq(M.pending.kind, 'post'); eq(M.pending.state, 'waiting')
    eq(M.pending.row, row); eq(M.pending.price, 1000); eq(M.pending.duration, 3)
    eq(#calls, requests + 3); eq(lastCall.name, 'postItem')
    check(not f.review:IsShown()); M:ClearTrade()
end)
test('item posting uses duration indexes and handles server confirmation explicitly', function()
    reset(); setupItem(101, 2, 4, 10); bagInfo = {itemID = 101, hyperlink = 'item:101'}; M:ReadBags()
    M:PreparePost(M.bags[1], 2, 1000, 2); check(not M.pending)
    postConfirmation = true; M:PreparePost(M.bags[1], 1, 1000, 3); M:Confirm()
    eq(lastCall.name, 'postItem'); eq(lastCall.args[2], 3); eq(lastCall.args[5], 1000); eq(M.pending.state, 'serverReview')
    M:Confirm(); eq(lastCall.name, 'confirmPostItem'); event('AUCTION_HOUSE_AUCTION_CREATED', 900); check(not M.pending)
    postConfirmation = false
end)
test('commodity posting uses unit price and chosen stack quantity', function()
    reset(); setupItem(10940, 1, 7, 1); bagInfo = {itemID = 10940, hyperlink = 'item:10940'}; M:ReadBags()
    M:PreparePost(M.bags[1], 10, 100, 1); M:Confirm()
    eq(lastCall.name, 'postCommodity'); eq(lastCall.args[3], 10); eq(lastCall.args[4], 100)
    event('UI_ERROR_MESSAGE', 1, ERR_AUCTION_DATABASE_ERROR); check(not M.pending)
end)
test('owned undercut check compares unit prices and excludes own listings', function()
    reset(); setupItem(101, 2, 4, 10)
    owned = {{auctionID = 11, itemKey = key(101), quantity = 2, buyoutAmount = 1000, status = 0}}
    itemRows[101] = {itemOffer(11, 1000, 2, true), itemOffer(12, 450, 1)}; searchFull = true
    M:LoadOwned(true); tick(); eq(lastCall.name, 'owned'); event('OWNED_AUCTIONS_UPDATED'); tick()
    event('ITEM_SEARCH_RESULTS_UPDATED', key(101)); check(M.owned[1].undercut); eq(M.owned[1].price, 500)
    eq(M.owned[1].competitor, 450); check(not M:Busy())
end)
test('cancelling needs review and checks active auction again', function()
    reset(); owned = {{auctionID = 11, itemKey = key(101), quantity = 1, buyoutAmount = 1000, status = 0}}
    local r = {auctionID = 11, key = key(101), quantity = 1, total = 1000, name = 'Armor'}
    M:PrepareCancel(r); eq(M.pending.cost, 50); owned[1].status = 1; M:Confirm(); check(not M.pending)
    owned[1].status = 0; M:PrepareCancel(r); M:Confirm(); eq(lastCall.name, 'cancelAuction')
    event('AUCTION_CANCELED', 12); check(M.pending); event('AUCTION_CANCELED', 11); check(not M.pending)
end)
test('auction-house buttons open all main tabs without slash-command registration', function()
    reset(); M.history = {}; bagInfo = {itemID = 101, hyperlink = 'item:101'}; setupItem(101, 2, 4, 10)
    check(not SlashCmdList.FOREVERAUCTION); check(not SLASH_FOREVERAUCTION1); check(not SLASH_FOREVERAUCTION2)
    A.OpenSuite('Home')
    for _, tab in ipairs({'Home', 'Shopping', 'Selling', 'My Auctions', 'Disenchant', 'Materials', 'Deals', 'Crafting', 'Ledger', 'Settings', 'History'}) do
        A.suite.tabs[tab].scripts.OnClick(); eq(A.suite.tab, tab=='Crafting' and 'Disenchant' or tab); check(A.suite:IsShown()); A.RefreshSuite()
    end
    eq(A.suite.tab, 'History'); SlashCmdList.FOREVERDISENCHANT(''); eq(A.suite.tab, 'Home')
end)
test('native AH tab embeds all panels and native Buy restores the normal view', function()
    reset(); A.OpenSuite('Scan')
    eq(A.suite:GetParent(), A.suiteHost); eq(A.suiteHost:GetParent(), AuctionHouseFrame)
    check(A.suiteHost:IsShown())
    check(A.auctionButton.selected); eq(AuctionHouseFrame.displayMode, A.auctionMode)
    A.ShowMaterials(); eq(A.suite.tab, 'Materials'); eq(A.priceWindow:GetParent(), A.suite)
    A.NativeBuy(); check(not A.suite:IsShown()); check(not A.auctionButton.selected)
    check(not A.suiteHost:IsShown(), 'the custom background must leave with SWMG')
    A.OpenSuite('Disenchant'); check(A.window:IsShown()); eq(A.window:GetParent(), A.suite)
    event('AUCTION_HOUSE_CLOSED'); check(not A.suite:IsShown())
end)

test('standalone SWMG tab stays separate and aligns with the right edge and native row', function()
    reset(); A.AttachAuctionButton()
    eq(#AuctionHouseFrame.Tabs, 3, 'native tab array must remain unchanged')
    eq(#A.auctionTabHost.Tabs, 1)
    eq(A.auctionTabHost.Tabs[1], A.auctionButton)
    eq(A.auctionButton:GetParent(), A.auctionTabHost)
    eq(A.auctionTabHost:GetParent(), AuctionHouseFrame)
    eq(A.auctionButton.point[1], 'BOTTOMRIGHT')
    eq(A.auctionButton.point[2], AuctionHouseFrame)
    eq(A.auctionButton.point[4], -20)
    eq(A.auctionTabHost.point[2], AuctionHouseFrame)
    check(A.auctionButton:IsShown())
    A.auctionButton.scripts.OnClick(); check(A.suite:IsShown())
    A.NativeBuy(); check(not A.suite:IsShown())
    event('AUCTION_HOUSE_CLOSED'); event('AUCTION_HOUSE_SHOW')
    eq(#AuctionHouseFrame.Tabs, 3); eq(#A.auctionTabHost.Tabs, 1)
    A.auctionButton.scripts.OnClick(); check(A.suite:IsShown())
end)
test('suite controls keep their own theme before and after an AH skin loads', function()
    reset();A.AttachAuctionButton()
    local parent=widget()
    local function controls()
        local button=A.CreateActionButton(parent);local field=A.CreateTextField(parent)
        eq(button.template,nil);eq(field.template,'InputBoxScriptTemplate')
        local label=button:GetFontString()
        eq(label.fontPath,'Interface\\AddOns\\SWMG\\Fonts\\BarlowSemiCondensed-SemiBold.ttf');eq(label.fontSize,13)
        eq(field.fontPath,label.fontPath);eq(field.fontSize,13)
        local shade
        label.SetTextColor=function(_,r)shade=r end
        button.scripts.OnDisable(button);eq(shade,.50)
        button.scripts.OnEnable(button);eq(shade,.93)
        return button
    end
    local first=controls();local styled,selected=0,0
    A.OpenSuite('Selling')
    local f=A.suite
    eq(f.post:GetFontString().fontPath,first:GetFontString().fontPath)
    eq(f.sellQty.fontPath,first:GetFontString().fontPath)
    local previous,previousSkin,previousRegistered=EllesmereUI,A.skin,A.skinRegistered
    EllesmereUI={RegisterSkin=function(name,apply)
        eq(name,'ForeverAuction')
        apply(setmetatable({
            Tab=function(tab)eq(tab,A.auctionButton);styled=styled+1 end,
            SetTabSelection=function(tab)eq(tab,A.auctionButton);selected=selected+1 end,
        },{__index=function(_,key)error('Unexpected external styling: '..key)end}))
    end}
    A.skinRegistered=nil;A.RegisterSkin()
    eq(styled,1);eq(selected,1);controls()
    A.OpenSuite('My Auctions')
    eq(f.refreshList:GetFontString().fontPath,first:GetFontString().fontPath)
    eq(first:GetFontString().fontPath,'Interface\\AddOns\\SWMG\\Fonts\\BarlowSemiCondensed-SemiBold.ttf')
    EllesmereUI,A.skin,A.skinRegistered=previous,previousSkin,previousRegistered
end)
test('item names retry uncached data and replace stored numeric placeholders', function()
    reset(); setupItem(232, 1, 7, 1); items[232].uncached = true
    local requests = 0; local request = C_Item.RequestLoadItemDataByID
    C_Item.RequestLoadItemDataByID = function(id) eq(id, 232); requests = requests + 1 end
    local r = {key = key(232), name = 'Item 232'}
    eq(A.ItemLabel(r), 'Loading item name...'); eq(A.ItemLabel(r), 'Loading item name...'); eq(requests, 1)
    items[232].uncached = false; items[232].name = 'Fine Cloth'
    event('ITEM_DATA_LOAD_RESULT', 232, true)
    check(not A.nameRequests[232])
    eq(A.ItemLabel(r), '|cffffffffFine Cloth|r'); eq(r.name, 'Fine Cloth')
    C_Item.RequestLoadItemDataByID = request
end)
test('item labels preserve suffix names from actual hyperlinks', function()
    reset(); setupItem(101, 2, 4, 10); items[101].name = 'Base Armor'
    eq(A.ItemLabel({key = key(101), link = '|cff1eff00|Hitem:101:0:0:0:0:0:9|h[Armor of the Eagle]|h|r'}), '|cff1eff00|Hitem:101:0:0:0:0:0:9|h[Armor of the Eagle]|h|r')
    eq(A.ResolveName(key(101), '|Hitem:101|h[Armor of the Eagle]|h'), 'Armor of the Eagle')
end)
test('gold silver copper minimums are exact and reject invalid coin fields', function()
    eq(A.CoinsToCopper('1', '25', '7'), 12507); eq(A.CoinsToCopper('0', '0', '1'), 1)
    check(not A.CoinsToCopper('0', '100', '0')); check(not A.CoinsToCopper('0', '0', '-1'))
    check(not A.CoinsToCopper('0.5', '0', '0')); check(not A.CoinsToCopper('', '0', '0'))
    local g, s, c = A.CopperToCoins(12507); eq(g, 1); eq(s, 25); eq(c, 7)
    reset(); A.OpenSuite('Disenchant')
    A.window.profitInputs[1]:SetText('0'); A.window.profitInputs[2]:SetText('0'); A.window.profitInputs[3]:SetText('50')
    check(A.ApplySettings()); eq(A.db.settings.minProfit, 50)
    A.window.profitInputs[2]:SetText('100'); A.window.scan.scripts.OnClick()
    check(not A.Scanner:Busy()); eq(A.db.settings.minProfit, 50)
    A.window.profitInputs[2]:SetText('0')
end)
test('selecting a DE deal shows per-item chances and whole-auction values without queries', function()
    reset(); A.OpenSuite('Disenchant')
    A.offers = {{item = armor(101), key = key(101), quantity = 2, buyout = 2000, auctionID = 1}}
    A.prices = {[10940] = {price = 1000}, [10938] = {price = 4000}}
    A.Rebuild(); eq(#A.rows, 1)
    A.window.deDetailsExpanded=false;A.window.breakdown.showBatch=true
    local queries = #calls; A.window.rows[1].scripts.OnClick(A.window.rows[1])
    local panel = A.window.breakdown
    check(A.window.deDetailsExpanded);check(not panel.showBatch);check(A.window.detail:IsShown())
    eq(A.window.itemPane.details:GetText(),'Hide materials')
    check(panel:IsShown()); eq(#calls, queries)
    local dust, essence = panel.rows[1].cells, panel.rows[2].cells
    eq(dust[1]:GetText(), 'Strange Dust'); eq(plain(dust[2]:GetText()), '80%'); eq(dust[3]:GetText(), '1.5')
    eq(plain(dust[4]:GetText()), '10s 00c'); eq(dust[5]:GetText(), '2.4'); eq(plain(dust[6]:GetText()), '24s 00c')
    eq(plain(essence[2]:GetText()), '20%'); eq(essence[5]:GetText(), '0.6'); eq(plain(essence[6]:GetText()), '24s 00c')
    check(not panel.rows[3]:IsShown()); check(not panel.next:IsShown())
    local summary = plain(panel.summary:GetText())
    check(summary:find('Gross 48s 00c', 1, true)); check(summary:find('AH fee (5%): -2s 40c', 1, true))
    check(summary:find('Buffer (10%): -4s 56c', 1, true)); check(summary:find('Profit 21s 04c', 1, true))
    check(panel.note:GetText():find('unverified on Forever', 1, true))
    A.db.priceCaps[10940] = 800; A.Rebuild(); check(not panel:IsShown())
    A.ShowDetails(A.rows[1]); check(panel.rows[1].cells[4]:GetText():find('(cap)', 1, true))
    check(plain(panel.summary:GetText()):find('Buffer (10%): -4s 10.4c', 1, true))
    check(plain(panel.summary:GetText()):find('Rounding: -0s 0.6c', 1, true))
    panel.rows[1].scripts.OnEnter(panel.rows[1]); panel.rows[1].scripts.OnLeave()
    eq(#calls, queries); A.ClearSelection(); check(not panel:IsShown())
end)

test('custom DE breakdown paginates every output and displays unknown chances honestly', function()
    reset(); A.OpenSuite('Disenchant')
    A.ItemYields[999] = {{id = 10940, expected = 1}, {id = 10938, expected = 1, chance = .25},
        {id = 10978, expected = 1, chance = .25}, {id = 11083, expected = 1, chance = .25}}
    local prices = {}; for _, output in ipairs(A.ItemYields[999]) do prices[output.id] = {price = 1000} end
    local row = A.Evaluate({item = armor(999), key = key(999), quantity = 1, buyout = 100}, prices, settings)
    A.ShowDetails(row); local panel = A.window.breakdown
    eq(plain(panel.rows[1].cells[2]:GetText()), 'Unknown'); eq(panel.rows[1].cells[3]:GetText(), '--')
    check(panel.next:IsShown()); panel.next.scripts.OnClick()
    eq(panel.rows[3].data.id, 11083); check(not panel.next.enabled)
    panel.previous.scripts.OnClick(); eq(panel.rows[1].data.id, 10940)
    A.ItemYields[999] = nil; A.ClearSelection()
end)

test('full scan queries unrelated goods and saves one coherent market snapshot', function()
    reset()
    startCompleteBrowse({setupItem(10940, 1, 7, 1), setupItem(10938, 1, 7, 1), setupItem(101, 2, 4, 10), setupItem(2447, 1, 7, 1)}, 'detailed')
    items[101].name = 'Test Vest'; items[2447].name = 'Peacebloom'
    commodityRows[10940] = {{unitPrice = 1000, quantity = 100, auctionID = 1}}
    commodityRows[10938] = {{unitPrice = 4000, quantity = 100, auctionID = 2}}
    commodityRows[2447] = {{unitPrice = 70, quantity = 40, auctionID = 4}}
    itemRows[101] = {itemOffer(3, 1000, 1)}; searchFull = true
    for _, id in ipairs({10940, 10938, 101, 2447}) do
        tick(); eq(lastCall.args[1].itemID, id)
        event(id == 101 and 'ITEM_SEARCH_RESULTS_UPDATED' or 'COMMODITY_SEARCH_RESULTS_UPDATED', id == 101 and key(id) or id)
        tick()
    end
    check(A.snapshot.complete); check(A.snapshot.fullMarket); eq(A.snapshot.checked, 4); eq(#A.marketSnapshot, 4)
    eq(A.rows[1].profit, 1052); eq(A.FilterSnapshot('peace')[1].price, 70)
    local saved = A.db.scans[M.scope]; check(saved); eq(A.db.scanArchive[M.scope].scans[saved.archiveID].offers[1].buyout, 1000)
    local queryCount = #calls
    A.deSearch = 'vest'; A.Rebuild(); eq(#A.rows, 1)
    A.deSearch = 'no match'; A.Rebuild(); eq(#A.rows, 0); eq(#calls, queryCount)
    A.deSearch = ''; A.offers, A.prices, A.marketSnapshot, A.snapshot = {}, {}, {}, nil
    check(A.LoadScan()); eq(#A.rows, 1); check(A.snapshot.restored); eq(#calls, queryCount)
    A.Scanner:Start(); tick(); A.Scanner:Stop('test interruption')
    eq(A.db.scans[M.scope], saved); check(not A.snapshot.complete); check(A.LoadScan()); eq(A.rows[1].profit, 1052)
    local scope = M.scope; M.scope = scope .. '-other'; check(not A.LoadScan()); M.scope = scope
end)
test('scan progress reports unknown catalogue totals and measured query completion', function()
    reset(); A.Scanner:Start(); tick()
    local fraction, message, unknown = A.Scanner:Progress(); check(unknown); check(fraction >= 0 and fraction <= 1); check(message:find('total not known', 1, true))
    A.Scanner:Stop(); startCompleteBrowse({setupItem(10940, 1, 7, 1), setupItem(2447, 1, 7, 1)}, 'detailed')
    tick(); searchFull = true; event('COMMODITY_SEARCH_RESULTS_UPDATED', 10940); tick()
    fraction, message, unknown = A.Scanner:Progress(); near(fraction, .5); check(not unknown); check(message:find('1 / 2', 1, true))
    tick(); event('COMMODITY_SEARCH_RESULTS_UPDATED', 2447); tick()
    eq(A.Scanner:Progress(), 1)
end)
test('saved-scan failures and material selection remain visible during refresh', function()
    reset(); A.OpenSuite('Settings'); A.suite.scanMode.scripts.OnClick(); chooseMenu('Load complete scan')
    check(A.suite.settingsStatus:GetText():find('No compatible complete scan', 1, true))
    A.OpenSuite('Materials')
    local display = A.suite.rows[1]; local id = display.data.key.itemID
    display.scripts.OnClick(display); eq(A.suite.capID:GetText(), tostring(id))
    A.RefreshSuite(); eq(A.suite.selected.key.itemID, id)
    check(A.suite.rows[1].faSelection:IsShown() and A.suite.rows[1].faMarker:IsShown())
end)
test('native transaction completion matches the auction and native errors release waiting state', function()
    reset(); local row = marketSearch(101, false, {itemOffer(11, 1000, 1)}).rows[1]
    M:Buy(row, 1, 0); tick(); event('ITEM_SEARCH_RESULTS_UPDATED', key(101)); M:Confirm()
    event('AUCTION_HOUSE_PURCHASE_COMPLETED', 12); check(M.pending)
    event('AUCTION_HOUSE_PURCHASE_COMPLETED', 11); check(not M.pending)
    row = marketSearch(10940, true, {{unitPrice = 100, quantity = 20}}).rows[1]
    M:Buy(row, 1, 0); event('AUCTION_HOUSE_SHOW_ERROR', 7)
    check(not M.pending); check(M.status:find('Auction house error', 1, true))
end)
test('synchronous commodity quotes preserve the submitted purchase status', function()
    reset(); local row = marketSearch(10940, true, {{unitPrice = 100, quantity = 20}}).rows[1]
    local original = AH.StartCommoditiesPurchase
    AH.StartCommoditiesPurchase = function(...)
        original(...); event('COMMODITY_PRICE_UPDATED', 100, 100)
    end
    M:Buy(row, 1, 0); AH.StartCommoditiesPurchase = original
    eq(M.pending.state, 'waiting'); check(M.status:find('Waiting for the server', 1, true))
end)
local bulkRows, bulkReadIndices = {}, {}
local function enableBulk()
    A.Scanner.bulkEventRegistered = true
    bulkRows, bulkReadIndices = {}, {}
    C_AuctionHouse.ReplicateItems = function() record('bulk') end
    C_AuctionHouse.GetNumReplicateItems = function() return #bulkRows end
    C_AuctionHouse.GetReplicateItemInfo = function(index)
        bulkReadIndices[#bulkReadIndices + 1] = index
        return unpack(bulkRows[index + 1] or {}, 1, 18)
    end
    C_AuctionHouse.GetReplicateItemLink = function(index) return bulkRows[index + 1] and bulkRows[index + 1].link end
    UnitName = function() return 'Tester' end
end
local function bulkRow(id, quantity, buyout, owner, suffix)
    return {[3] = quantity, [10] = buyout, [14] = owner or 'Other', [17] = id, [18] = true,
        link = 'item:' .. id .. ':0:0:0:0:0:' .. (suffix or 0)}
end

test('explicit targeted scans retain every catalogue row but query only DE gear and materials', function()
    reset()
    local herb = setupItem(2447, 1, 7, 1); herb.minPrice, herb.totalQuantity = 70, 40
    startCompleteBrowse({setupItem(10940, 1, 7, 1), setupItem(101, 2, 4, 10), herb})
    eq(#A.Scanner.run.queue, 2)
    commodityRows[10940] = {{unitPrice = 1000, quantity = 100, auctionID = 1}}
    itemRows[101] = {itemOffer(2, 1000, 1)};itemRows[101][1].minBid=55; searchFull = true
    tick(); event('COMMODITY_SEARCH_RESULTS_UPDATED', 10940); tick()
    tick(); event('ITEM_SEARCH_RESULTS_UPDATED', key(101)); tick()
    check(A.snapshot.complete); eq(A.snapshot.method, 'targeted'); eq(#A.marketSnapshot, 3)
    local herbSaved = A.FilterSnapshot('2447')[1]
    local gear=A.FilterSnapshot('101')[1];eq(gear.listingBid,55);eq(gear.listingBuyout,1000)
    eq(herbSaved.browsePrice, 70); check(not herbSaved.checked); check(not herbSaved.price)
    check(A.db.scans[M.scope])
    A.OpenSuite('Settings'); A.suite.scanMode.scripts.OnClick(A.suite.scanMode)
    chooseMenu('Scan: Bulk');eq(A.scanMode, 'bulk'); A.suite.scanMode.scripts.OnClick(A.suite.scanMode);chooseMenu('Scan: Exhaustive'); eq(A.scanMode, 'detailed')
    A.suite.scanMode.scripts.OnClick(A.suite.scanMode);chooseMenu('Scan: Market'); check(not A.scanMode)
end)

local function startBulkBrowse(rows) startCompleteBrowse(rows, 'bulk') end
test('bulk snapshot uses one request, zero-based rows and correct stack profit', function()
    reset(); A.OpenSuite('Disenchant'); enableBulk()
    startBulkBrowse({setupItem(10940, 1, 7, 1), setupItem(10938, 1, 7, 1), setupItem(101, 2, 4, 10)})
    bulkRows = {bulkRow(10940, 100, 100000), bulkRow(10938, 100, 400000),
        bulkRow(101, 2, 2000), bulkRow(101, 1, 1, 'Tester'), bulkRow(101, 1, 0)}
    bulkRows[3][8],bulkRows[3][11]=100,150
    tick(); eq(lastCall.name, 'bulk'); eq(A.Scanner.run.waiting, 'bulk_wait')
    event('REPLICATE_ITEM_LIST_UPDATE'); tick()
    check(not A.Scanner:Busy()); check(A.snapshot.complete); eq(A.snapshot.method, 'bulk')
    eq(bulkReadIndices[1], 0); eq(bulkReadIndices[5], 4)
    local gear=A.FilterSnapshot('101')[1];eq(gear.listingBid,150);eq(gear.listingBuyout,1)
    eq(#calls, 2, 'one browse request plus one bulk request, no per-item searches')
    eq(A.prices[10940].price, 1000); eq(A.prices[10938].price, 4000)
    eq(#A.rows, 1); eq(A.rows[1].profit, 2104); check(A.rows[1].snapshotOnly)
    check(not A.rows[1].auctionID); eq(A.rows[1].quantity, 2)
    eq(A.db.lastBulkRequest, time() - 1); check(A.db.scans[M.scope])
    local callCount = #calls; check(A.LoadScan()); eq(#calls, callCount); eq(A.rows[1].profit, 2104)
end)

test('bulk processing yields after a bounded batch and retries missing metadata once', function()
    reset(); enableBulk(); startBulkBrowse({setupItem(10940, 1, 7, 1), setupItem(101, 2, 4, 10)})
    for i = 1, 300 do bulkRows[i] = bulkRow(10940, 1, 1000) end
    bulkRows[301] = bulkRow(101, 1, 1000)
    tick(); event('REPLICATE_ITEM_LIST_UPDATE'); items[101].uncached = true
    tick(); check(A.Scanner:Busy()); eq(A.Scanner.run.bulkDone, 250)
    local p, text, unknown = A.Scanner:Progress(); check(p > .8 and p < 1); check(not unknown)
    check(text:find('locally', 1, true))
    tick(); check(A.Scanner:Busy()); eq(A.Scanner.run.prices[10940].quantity, 300)
    items[101].uncached = false; tick(); check(not A.Scanner:Busy())
    eq(A.prices[10940].quantity, 300); eq(#A.offers, 1)
end)

test('bulk timeout and request errors save the catalogue without using stale bulk data', function()
    reset(); enableBulk(); startBulkBrowse({setupItem(10940, 1, 7, 1)})
    tick(); tick(91); eq(A.Scanner.run.phase, 'summary'); eq(A.Scanner.run.method, 'summary')
    event('REPLICATE_ITEM_LIST_UPDATE'); eq(A.Scanner.run.phase, 'summary')
    tick(); eq(lastCall.name, 'bulk'); eq(A.snapshot.method,'summary');eq(#A.offers,0)
    reset(); enableBulk(); C_AuctionHouse.ReplicateItems = function() error('unsupported') end
    startBulkBrowse({setupItem(10940, 1, 7, 1)}); tick()
    eq(A.Scanner.run.method, 'summary'); eq(A.Scanner.run.phase, 'summary')
end)

test('bulk cooldown and missing APIs choose market pages before requesting', function()
    reset(); enableBulk(); A.db.lastBulkRequest = time()
    startBulkBrowse({setupItem(10940, 1, 7, 1)}); tick(); eq(lastCall.name, 'browse');eq(A.snapshot.method,'summary')
    reset(); enableBulk(); C_AuctionHouse.GetReplicateItemInfo = nil
    startBulkBrowse({setupItem(10940, 1, 7, 1)}); tick(); eq(lastCall.name, 'browse');eq(A.snapshot.method,'summary')
end)

test('unresolved bulk variants remain partial and never replace a complete save', function()
    reset(); enableBulk()
    local existing = {}; A.db.scans[M.scope] = existing
    local row = setupItem(101, 2, 4, 10); row.itemKey.itemSuffix = 9
    startBulkBrowse({row}); bulkRows = {bulkRow(101, 1, 1000, 'Other', 10)}
    tick(); event('REPLICATE_ITEM_LIST_UPDATE'); tick(); tick(21)
    check(not A.snapshot.complete); eq(A.snapshot.skipped, 1); eq(#A.offers, 0)
    eq(A.db.scans[M.scope], existing)
end)

test('cancelled bulk scans ignore late data and restore the native AH surface', function()
    reset(); enableBulk(); A.OpenSuite('Scan')
    startBulkBrowse({setupItem(10940, 1, 7, 1)}); tick()
    A.NativeBuy(); check(not A.Scanner:Busy()); check(not A.suiteHost:IsShown())
    local partial = A.snapshot; event('REPLICATE_ITEM_LIST_UPDATE'); eq(A.snapshot, partial)
end)

test('bulk reader errors stop cleanly without replacing a saved complete scan', function()
    reset(); enableBulk(); local saved = {}; A.db.scans[M.scope] = saved
    startBulkBrowse({setupItem(10940, 1, 7, 1)}); bulkRows = {bulkRow(10940, 1, 1000)}
    tick(); event('REPLICATE_ITEM_LIST_UPDATE')
    C_AuctionHouse.GetReplicateItemInfo = function() error('reader unavailable') end
    tick(); check(not A.Scanner:Busy()); check(not A.snapshot.complete); eq(A.db.scans[M.scope], saved)
    check(A.status:find('Bulk data error', 1, true))
end)

test('existing Auctionator tab library is reused without replacing native tabs', function()
    reset()
    local library = {}
    function library:CreateTab(id, frame, title)
        eq(id, 'ForeverAuction'); eq(title, 'SWMG'); self.frame, self.button = frame, widget()
    end
    function library:GetButton() return self.button end
    function library:SetSelected(id)
        self.selectCalls = (self.selectCalls or 0) + 1
        eq(id, 'ForeverAuction'); self.frame:Hide(); AuctionHouseFrame:SetDisplayMode({}); self.frame:Show()
    end
    LibStub = {GetLibrary = function(_, name) eq(name, 'LibAHTab-1-0'); return library end}
    A.auctionButton, A.suite, A.suiteHost, A.window, A.priceWindow = nil, nil, nil, nil, nil
    A.OpenSuite('Scan'); eq(A.tabLibrary, library); check(A.suite:IsShown()); eq(#AuctionHouseFrame.Tabs, 3)
    eq(library.frame:GetParent(), A.suiteHost)
    AuctionHouseFrame:SetDisplayMode({}); check(not A.suite:IsShown())
    A.OpenSuite('Materials'); eq(A.suite.tab, 'Materials'); check(A.suite:IsShown())
    local callsBefore = library.selectCalls
    M.pending = {kind = 'item', state = 'review', at = GetTime()}
    A.OpenSuite('Shopping'); check(M.pending); eq(A.suite.tab, 'Materials'); eq(library.selectCalls, callsBefore)
    library.button.scripts.OnClick(); check(M.pending); eq(library.selectCalls, callsBefore)
    M:ClearTrade()
end)
local function archivePrice(price, options)
    options = options or {}
    A.snapshot = {startedAt = options.at or time(), completedAt = options.at or time(), complete = options.complete ~= false,
        fullMarket = true, method = options.method or 'bulk', checked = 1, marketCount = 1,
        reason = options.reason, skipped = 0}
    A.marketSnapshot = {{key = options.key or key(101), name = 'Test Vest', price = price, quantity = options.quantity or 2,
        checked = options.checked ~= false, browsePrice = options.browsePrice, seen = options.at or time(), bulk = options.method ~= 'detailed'}}
    A.offers = {{item = armor(101), key = key(101), quantity = 1, buyout = price or 1000, auctionID = 1}}
    A.prices = {[10940] = {price = 1000}, [10938] = {price = 4000}}
    A.SaveScan()
    return A.snapshot.archiveID
end

test('every scan has a separate immutable archive even within the same second', function()
    reset(); M.history = {}
    local first = archivePrice(1000); local latest = A.db.scans[M.scope]
    local second = archivePrice(1200, {complete = false, reason = 'Stopped by you'})
    eq(first, 1); eq(second, 2); eq(#A.ScanLog(), 2); eq(A.db.scans[M.scope], latest)
    A.SaveScan(); eq(#A.ScanLog(), 2)
    A.offers[1].buyout = 999; A.marketSnapshot[1].price = 999
    eq(A.ScanLog()[1].offers[1].buyout, 1200); eq(A.ScanLog()[1].market[1].price, 1200)
    check(A.LoadArchivedScan(second)); check(not A.snapshot.complete); eq(A.marketSnapshot[1].price, 1200)
    A.marketSnapshot[1].price = 888; check(A.LoadArchivedScan(second)); eq(A.marketSnapshot[1].price, 1200)
    check(A.LoadScan()); eq(A.snapshot.archiveID, first); eq(A.marketSnapshot[1].price, 1000)
    eq(#A.ScanLog(), 2); eq(#calls, 0)
end)

test('retained legacy snapshot migrates once and legacy history remains available', function()
    reset(); M.history = {}
    local legacy = {schema = 1, interface = 16001, meta = {startedAt = time(), completedAt = time(), complete = true, fullMarket = true},
        market = {{key = key(101), name = 'Old vest', price = 800, quantity = 1, checked = true, seen = time()}}, offers = {}, prices = {}}
    A.db.scans[M.scope] = legacy
    M.history[A.Key(key(101))] = {key = key(101), name = 'Old vest', points = {{at = time() - 60, price = 750}}}
    A.InitScanArchive(); A.InitScanArchive(); eq(#A.ScanLog(), 1); eq(A.db.scans[M.scope].schema, 2)
    legacy.market[1].price = 1; check(A.LoadScan()); eq(A.marketSnapshot[1].price, 800)
    local points = A.PriceHistory(key(101)); eq(#points, 2); eq(points[1].source, 'Legacy history'); eq(points[2].price, 800)
end)

test('charts separate variants, catalogue starting prices, unit asks and partial scans', function()
    reset(); M.history = {}
    archivePrice(1000, {at = time() - 60})
    archivePrice(1200, {complete = false, at = time() - 30})
    archivePrice(nil, {checked = false, browsePrice = 9999})
    local suffix = key(101); suffix.itemSuffix = 7; archivePrice(77, {key = suffix})
    eq(#A.PriceHistory(key(101), nil, 'unit', true), 2)
    eq(#A.PriceHistory(key(101), nil, 'unit', false), 1)
    eq(A.PriceHistory(key(101), nil, 'starting', true)[1].price, 9999)
    eq(A.PriceHistory(suffix)[1].price, 77)
    local scope = M.scope; M.scope = scope .. '/different-market'; eq(#A.PriceHistory(key(101)), 0); M.scope = scope
    local rows = M:HistoryRows(); local found
    for _, r in ipairs(rows) do if A.Key(r.key) == A.Key(key(101)) then found = r end end
    eq(found.price, 9999); check(found.starting); eq(found.low, 1000); eq(found.high, 1200); eq(found.seen, time())
    A.db.scanArchive[M.scope].scans[1].interface = 999; A.archiveIndex = nil
    eq(#A.PriceHistory(key(101)), 1)
end)

test('cancelled catalogue discovery preserves received rows and logout finalizes the log', function()
    reset(); M.history = {}; A.Scanner:Start(); tick()
    browse = {{itemKey = key(2447), totalQuantity = 40, minPrice = 70}}; browseFull = false
    event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED'); eq(A.ScanLog()[1].meta.status, 'Running')
    event('PLAYER_LOGOUT'); check(not A.Scanner:Busy())
    local record = A.ScanLog()[1]; eq(record.meta.status, 'Partial'); eq(record.meta.reason, 'Logout / reload')
    eq(#record.market, 1); eq(record.market[1].browsePrice, 70); check(not A.db.scans[M.scope])
    local points = A.PriceHistory(key(2447), nil, 'starting'); eq(#points, 1); check(not points[1].complete)
    check(A.LoadArchivedScan(record.id)); eq(A.marketSnapshot[1].key.itemID, 2447)
end)

test('unfinished records recovered after login are marked interrupted', function()
    reset(); M.history = {}
    A.db.scanArchive[M.scope] = {schema = 1, migrated = true, scans = {{id = 9, interface = 16001,
        meta = {status = 'Running', startedAt = time() - 60, complete = false},
        market = {{key = key(101), name = 'Vest', price = 900, checked = true, seen = time() - 30}}, offers = {}, prices = {}}}}
    local archive = A.InitScanArchive(); eq(archive.scans[1].meta.status, 'Interrupted'); eq(archive.nextID, 10)
    eq(#A.PriceHistory(key(101), nil, 'unit', false), 0); eq(#A.PriceHistory(key(101)), 1)
    check(A.LoadArchivedScan(9)); check(not A.snapshot.complete)
end)

test('90-day retention removes old scans and live observations across every scope without reusing scan IDs', function()
    reset(); M.history = {}; A.db.history = {[M.scope] = M.history}
    archivePrice(1000); archivePrice(1100); archivePrice(1200)
    local archive, cutoff = A.db.scanArchive[M.scope], time() - A.HISTORY_SECONDS
    archive.scans[1].meta.completedAt = cutoff - 1; archive.scans[1].market[1].seen = cutoff - 1
    archive.scans[2].meta.completedAt = cutoff; archive.scans[2].market[1].seen = cutoff
    local other = M.scope .. '/other'
    A.db.scanArchive[other] = {schema = 1, nextID = 6, scans = {{id = 5, interface = 16001, meta = {complete = true, status = 'Complete', completedAt = cutoff - 1}, market = {}}}}
    A.db.scans[other] = {schema = 2, archiveID = 5, interface = 16001}
    A.db.scans.legacy = {schema = 1, meta = {complete = true, completedAt = cutoff - 1}}
    M.history[A.Key(key(10940))] = {key = key(10940), name = 'Dust', points = {{at = cutoff - 1, price = 1}, {at = cutoff, price = 2}, {at = time(), price = 3}}}
    A.db.history[other] = {old = {points = {{at = cutoff - 1, price = 4}}}}
    A.PriceHistory(key(101)); A.PrunePriceHistory(true)
    eq(#archive.scans, 2); eq(archive.scans[1].id, 2); eq(archive.scans[2].id, 3)
    eq(#A.db.scanArchive[other].scans, 0); eq(A.db.scanArchive[other].nextID, 6)
    check(not A.db.scans[other]); check(not A.db.scans.legacy); check(not A.db.history[other].old)
    eq(#M.history[A.Key(key(10940))].points, 2); eq(#A.PriceHistory(key(101)), 2)
    check(A.LoadScan()); eq(A.snapshot.archiveID, 3); check(not A.LoadArchivedScan(1))
    eq(archivePrice(1300), 4); eq(#A.ScanLog(), 3); check(A.LoadArchivedScan(2)); eq(A.marketSnapshot[1].price, 1100)
end)

test('hourly upkeep expires history during a long session and All never shows older prices', function()
    reset(); M.history = {}; A.db.history = {[M.scope] = M.history}
    local cutoff = time() - A.HISTORY_SECONDS
    M.history[A.Key(key(101))] = {key = key(101), points = {{at = cutoff - 1, price = 1}, {at = cutoff + 1, price = 2}}}
    eq(#A.PriceHistory(key(101)), 1)
    A.PrunePriceHistory(true); now = now + 3601
    A.eventFrame.scripts.OnUpdate(A.eventFrame, 1)
    check(not M.history[A.Key(key(101))]); eq(#A.PriceHistory(key(101)), 0)
end)

test('bounded chart sampling retains extremes, gaps and endpoints without changing stored observations', function()
    local points = {}; for i = 1, 10000 do points[i] = {at = i, price = 100} end
    points[123].price, points[4567].price, points[6000].price = 1, 99999, nil
    local sampled, found = A.ChartSample(points, 240), {}
    check(#sampled <= 240)
    for _, p in ipairs(sampled) do found[p.at] = true end
    check(found[1] and found[10000] and found[123] and found[4567] and found[6000]); eq(#points, 10000)
end)

test('item price chart groups time intervals and weights daily summaries without inventing hourly prices',function()
    local inputs={{at=3600,price=300},{at=3640,price=500,complete=false},{at=3650},{at=7199,price=400},
        {at=7200},{at=10800,price=750},{at=10900,price=200,samples=12,daily=true}}
    local h=A.ChartPrices(inputs,3600)
    eq(#h,3);eq(h[1].at,3600);eq(h[1].price,400);eq(h[1].samples,3);eq(h[1].complete,false);check(h[1].gap)
    eq(h[2].price,nil);check(h[2].gap);eq(h[3].price,750)
    local d=A.ChartPrices(inputs,86400)
    eq(#d,1);eq(d[1].samples,16);eq(d[1].price,(1200+750+2400)/16);eq(inputs[2].price,500)
end)

test('item chart draws time averages, filters ranges and partial scans, and pages every observation', function()
    reset(); M.history = {}; A.OpenSuite('Scan')
    archivePrice(500, {at = time() - 2 * 86400})
    for i = 1, 7 do archivePrice(1000 + i, {at = time() - 100 + i, complete = i ~= 7}) end
    A.OpenSuite('Scan'); local selected = A.suite.rows[1].data; local requests = #calls
    A.suite.rows[1].scripts.OnClick(A.suite.rows[1])
    check(A.suite.tablePanel:IsShown()); check(A.suite.itemPane.history.enabled)
    A.suite.itemPane.history.scripts.OnClick()
    local v = A.suite.itemView
    check(v:IsShown()); check(not A.suite.tablePanel:IsShown()); eq(#v.points, 8)
    eq(v.observations[1].data.price, 1007); check(v.lines[1]:IsShown())
    for _, line in ipairs(v.lines) do if line:IsShown() then
        check(line.startPoint[3] >= 0 and line.startPoint[3] <= 916); check(line.endPoint[4] >= 0 and line.endPoint[4] <= 220)
    end end
    v.next.scripts.OnClick(); eq(v.observations[5].data.price, 500); check(not v.next.enabled)
    v.range.scripts.OnClick(); chooseMenu('24 hours'); eq(#v.points, 7)
    eq(v.dots[1].data.price,1004);eq(v.dots[1].data.samples,7);check(not v.dots[2]:IsShown())
    check(v.legend:GetText():find('Hourly averages',1,true));eq(v.observations[1].data.price,1007)
    local tips,add={},GameTooltip.AddLine
    GameTooltip.AddLine=function(_,text)tips[#tips+1]=text end
    v.dots[1].scripts.OnEnter(v.dots[1]);v.observations[1].scripts.OnEnter(v.observations[1])
    GameTooltip.AddLine=add
    local tooltip=table.concat(tips," ");check(tooltip:find("7 priced observations",1,true));check(tooltip:find("Unit ask:",1,true))
    v.partialButton.scripts.OnClick(); chooseMenu('Complete scans only'); eq(#v.points, 6)
    v.range.scripts.OnClick(); chooseMenu('90 days'); eq(#v.points, 7)
    v.partialButton.scripts.OnClick(); chooseMenu('Include partial scans'); eq(#v.points, 8)
    v.basisButton.scripts.OnClick(); chooseMenu('Catalogue starting'); eq(#v.points, 0); check(v.empty:GetText():find('No priced observations', 1, true))
    v.basisButton.scripts.OnClick(); chooseMenu('Unit asks'); eq(#v.points, 8)
    v.back.scripts.OnClick(); check(not v:IsShown()); check(A.suite.tablePanel:IsShown()); eq(A.suite.selected, selected); eq(#calls, requests)
end)

test('chart handles one observation, a missing offer and live refresh without a zero-price sale', function()
    reset(); M.history = {}; A.OpenSuite('History')
    archivePrice(1000); A.ShowPriceHistory({key = key(101), name = 'Vest'})
    local v = A.suite.itemView; eq(#v.points, 1); check(v.dots[1]:IsShown())
    archivePrice(nil); A.RefreshSuite(); eq(#v.points, 2); check(v.observations[1].cells[2]:GetText():find('No priced offer', 1, true))
    M:Remember(key(101), 'Vest', 1250, 3); A.RefreshSuite(); eq(#v.points, 3); eq(v.points[3].source, 'Live query')
    v.back.scripts.OnClick()
end)

test('DE chart returns to the selected profit breakdown and tab changes dismiss it', function()
    reset(); M.history = {}; archivePrice(1000); A.Rebuild(); A.OpenSuite('Disenchant')
    A.window.rows[1].scripts.OnClick(A.window.rows[1])
    if not A.window.deDetailsExpanded then A.window.itemPane.details.scripts.OnClick() end
    check(A.window:IsShown()); check(A.window.breakdown:IsShown())
    A.window.itemPane.history.scripts.OnClick()
    local v = A.suite.itemView
    check(v:IsShown()); check(v.de:IsShown()); check(not A.window:IsShown())
    v.de.scripts.OnClick(); check(not v:IsShown()); check(A.window:IsShown()); check(A.window.breakdown:IsShown())
    check(plain(A.window.breakdown.summary:GetText()):find('Profit 10s 52c', 1, true))
    A.ShowPriceHistory(A.rows[1], true); A.SelectSuiteTab('Shopping'); check(not v:IsShown()); eq(A.suite.tab, 'Shopping')
end)

test('scan log selects, pages and restores an old snapshot without changing the archive', function()
    reset(); M.history = {}
    for i = 1, 15 do archivePrice(1000 + i, {complete = i ~= 15}) end
    local latest = A.db.scans[M.scope]; A.OpenSuite('History'); A.ShowScanLog()
    local v = A.suite.itemView; eq(#v.logData, 15); eq(v.logRows[1].data.id, 15); check(not v.loadScan.enabled)
    v.logRows[1].scripts.OnClick(v.logRows[1]); eq(v.logSelected, 15); check(v.loadScan.enabled)
    local requests = #calls; v.loadScan.scripts.OnClick(); eq(A.snapshot.archiveID, 15); check(not A.snapshot.complete)
    eq(A.db.scans[M.scope], latest); eq(#A.ScanLog(), 15); eq(#calls, requests); eq(A.suite.tab, 'Scan')
    A.ShowScanLog(); v.logNext.scripts.OnClick(); eq(v.logRows[12].data.id, 1); check(not v.logNext.enabled)
    v.logRows[12].scripts.OnClick(v.logRows[12]); v.loadScan.scripts.OnClick(); eq(A.snapshot.archiveID, 1)
end)

local featureHarness = {A = A, M = M, test = test, reset = reset, eq = eq, check = check, near = near, plain = plain,
    builtinRecipes = builtinRecipes, choose=chooseMenu,
    key = key, setupItem = setupItem, archivePrice = archivePrice, armor = armor, event = event, tick = tick,
    widget = widget, marketSearch = marketSearch, itemOffer = itemOffer,
    bag = function(value) bagInfo = value end, advance = function(seconds) now = now + seconds end,
    clockTest = function(name,run)
        test(name,function()
            local previous=now
            local ok,err=xpcall(run,debug.traceback)
            now=previous
            if not ok then error(err) end
        end)
    end,
    calls = function() return calls end}
featureHarness.scan={enableBulk=enableBulk,bulkRow=bulkRow,start=startCompleteBrowse,
    item=function(id)return items[id]end,
    bulk=function(rows)bulkRows=rows end,ready=function(value)ready=value end,
    info=function(id,value)keyInfos[id]=value end,
    browse=function(rows,full)browse,browseFull=rows,full end,
    listings=function(id,rows,commodity,full)if commodity then commodityRows[id]=rows else itemRows[id]=rows end;searchFull=full end}
assert(loadfile('tests/features.lua'))(featureHarness)
assert(loadfile('tests/tooltipstacks.lua'))(featureHarness)
assert(loadfile('tests/workflow.lua'))(featureHarness)
assert(loadfile('tests/profit.lua'))(featureHarness)
assert(loadfile('tests/crafting.lua'))(featureHarness)
assert(loadfile('tests/mailbox.lua'))(featureHarness)
assert(loadfile('tests/ui_performance.lua'))(featureHarness)
assert(loadfile('tests/review.lua'))(featureHarness)
assert(loadfile('tests/professions.lua'))(featureHarness)
assert(loadfile('tests/windowing.lua'))(featureHarness)
assert(loadfile('tests/performance.lua'))(featureHarness)
assert(loadfile('tests/dashboard.lua'))(featureHarness)
assert(loadfile('tests/accounts.lua'))(featureHarness)
assert(loadfile('tests/mage_trades.lua'))(featureHarness)
assert(loadfile('tests/mage_requests.lua'))(featureHarness)
assert(loadfile('tests/gold_session.lua'))(featureHarness)
assert(loadfile('tests/loot_rolls.lua'))(featureHarness)
assert(loadfile('tests/farm_pins.lua'))(featureHarness)
assert(loadfile('tests/scan_recovery.lua'))(featureHarness)
assert(loadfile('tests/summary_scan.lua'))(featureHarness)
assert(loadfile('tests/market_first.lua'))(featureHarness)
assert(loadfile('tests/craft_candidates.lua'))(featureHarness)
assert(loadfile('tests/craft_de.lua'))(featureHarness)
assert(loadfile('tests/de_preview.lua'))(featureHarness)
assert(loadfile('tests/saved_market.lua'))(featureHarness)
assert(loadfile('tests/offline_search.lua'))(featureHarness)
assert(loadfile('tests/offline_prices.lua'))(featureHarness)
assert(loadfile('tests/gear_refresh.lua'))(featureHarness)
assert(loadfile('tests/de_batch.lua'))(featureHarness)
assert(loadfile('tests/craft_de_batch.lua'))(featureHarness)
assert(loadfile('tests/selling.lua'))(featureHarness)
assert(loadfile('tests/scan_view.lua'))(featureHarness)
assert(loadfile('tests/de_purchase.lua'))(featureHarness)
assert(loadfile('tests/progress.lua'))(featureHarness)
assert(loadfile('tests/vendor_flips.lua'))(featureHarness)
assert(loadfile('tests/profession_navigation.lua'))(featureHarness)
assert(loadfile('tests/essential_controls.lua'))(featureHarness)
assert(loadfile('tests/streamline.lua'))(featureHarness)
assert(loadfile('tests/storage.lua'))(featureHarness)
assert(loadfile('tests/history_retention.lua'))(featureHarness)
assert(loadfile('tests/compressed_performance.lua'))(featureHarness)
assert(loadfile('tests/profession_cleanup.lua'))(featureHarness)
assert(loadfile('tests/recipe_catalogue.lua'))(featureHarness)
assert(loadfile('tests/craft_catalogue.lua'))(featureHarness)
assert(loadfile('tests/craft_de_filters.lua'))(featureHarness)
assert(loadfile('tests/crafting_filters.lua'))(featureHarness)
assert(loadfile('tests/own_skill_filters.lua'))(featureHarness)
assert(loadfile('tests/dropdowns.lua'))(featureHarness)
assert(loadfile('tests/market_navigation.lua'))(featureHarness)
assert(loadfile('tests/craft_consistency.lua'))(featureHarness)
assert(loadfile('tests/craft_shopping.lua'))(featureHarness)
assert(loadfile('tests/craft_material_limits.lua'))(featureHarness)
assert(loadfile('tests/preload.lua'))(featureHarness)
assert(loadfile('tests/market_insights.lua'))(featureHarness)
assert(loadfile('tests/usability.lua'))(featureHarness)
assert(loadfile('tests/workflow_followup.lua'))(featureHarness)
assert(loadfile('tests/undercuts.lua'))(featureHarness)
assert(loadfile('tests/recipe_discovery.lua'))(featureHarness)
assert(loadfile('tests/favor_recipes.lua'))(featureHarness)
assert(loadfile('tests/writs.lua'))(featureHarness)
assert(loadfile('tests/writ_cooldowns.lua'))(featureHarness)
assert(loadfile('tests/writ_buying.lua'))(featureHarness)
assert(loadfile('tests/crates.lua'))(featureHarness)
assert(loadfile('tests/first_aid.lua'))(featureHarness)
assert(loadfile('tests/first_aid_buying.lua'))(featureHarness)
assert(loadfile('tests/item_names.lua'))(featureHarness)
assert(loadfile('tests/cross_ui_review.lua'))(featureHarness)
assert(loadfile('tests/cancel_undercuts.lua'))(featureHarness)
assert(loadfile('tests/vendor_bargains.lua'))(featureHarness)
assert(loadfile('tests/craft_import_recovery.lua'))(featureHarness)
assert(loadfile('tests/auto_recipe_import.lua'))(featureHarness)
assert(loadfile('tests/recipe_learning.lua'))(featureHarness)
assert(loadfile('tests/full_audit.lua'))(featureHarness)
assert(loadfile('tests/native_trades.lua'))(featureHarness)
assert(loadfile('tests/sniper.lua'))(featureHarness)
assert(loadfile('tests/profit_receipts.lua'))(featureHarness)
assert(loadfile('tests/sale_alerts.lua'))(featureHarness)
assert(loadfile('tests/list_refresh.lua'))(featureHarness)
assert(loadfile('tests/recipe_persistence.lua'))(featureHarness)
assert(loadfile('tests/profession_autoload.lua'))(featureHarness)
assert(loadfile('tests/price_refresh.lua'))(featureHarness)
assert(loadfile('tests/trade_progress.lua'))(featureHarness)
assert(loadfile('tests/trade_updates.lua'))(featureHarness)
assert(loadfile('tests/craft_auction_stock.lua'))(featureHarness)
assert(loadfile('tests/current_refresh.lua'))(featureHarness)
assert(loadfile('tests/shopping_navigation.lua'))(featureHarness)
assert(loadfile('tests/navigation_cleanup.lua'))(featureHarness)
assert(loadfile('tests/sale_history.lua'))(featureHarness)
assert(loadfile('tests/profession_choices.lua'))(featureHarness)
assert(loadfile('tests/recent_prices.lua'))(featureHarness)
assert(loadfile('tests/character_scope.lua'))(featureHarness)
assert(loadfile('tests/persistence.lua'))(featureHarness)
print(string.format('\n%d tests passed under %s. Live WoW validation is still required.', passed, _VERSION))
