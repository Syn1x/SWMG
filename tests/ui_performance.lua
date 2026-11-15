local T = ...
local A, test, eq, check = T.A, T.test, T.eq, T.check
local function reset()
    T.reset()
    A.itemNameQueue, A.snapshotFilterCache, A.itemNameRevision = nil, nil, 0
    A.metadataRefreshPending, A.nextMetadataRefresh = nil, nil
end
test('large saved snapshot filtering performs no client metadata calls and reuses its result', function()
    reset()
    local oldKey, oldInfo, oldLoad = C_AuctionHouse.GetItemKeyInfo, C_Item.GetItemInfo, C_Item.RequestLoadItemDataByID
    local calls = 0
    C_AuctionHouse.GetItemKeyInfo = function() calls = calls + 1 end
    C_Item.GetItemInfo = C_AuctionHouse.GetItemKeyInfo; C_Item.RequestLoadItemDataByID = C_Item.GetItemInfo
    for id = 1, 10000 do A.marketSnapshot[id] = {key = T.key(id), name = id % 2 == 0 and ('Saved item name ' .. id) or ('Item ' .. id)} end
    local ok, err = pcall(function()
        local rows = A.FilterSnapshot(''); eq(#rows, 10000); eq(calls, 0)
        eq(A.FilterSnapshot(''), rows); eq(calls, 0)
        local found = A.FilterSnapshot('name 10000'); eq(#found, 1); eq(found[1].key.itemID, 10000)
        eq(A.FilterSnapshot('9999')[1].key.itemID, 9999); eq(calls, 0)
    end)
    C_AuctionHouse.GetItemKeyInfo, C_Item.GetItemInfo, C_Item.RequestLoadItemDataByID = oldKey, oldInfo, oldLoad
    if not ok then error(err) end
end)
test('missing snapshot names warm in bounded batches and become searchable after asynchronous data arrives', function()
    reset()
    local oldSuite, oldResolve = A.suite, A.ResolveName
    A.suite = T.widget(); A.suite:Show()
    local attempts, ready = 0, false
    A.ResolveName = function(key)
        attempts = attempts + 1
        if ready then return A.CachedItemName(key, nil, 'Loaded name ' .. key.itemID) end
    end
    for id = 1, 50 do A.marketSnapshot[id] = {key = T.key(id), name = 'Item ' .. id} end
    local ok, err = pcall(function()
        A.FilterSnapshot(''); A.WarmItemNames(); eq(attempts, 4)
        ready = true; A.ItemDataLoaded(1, true); eq(attempts, 4)
        for _ = 1, 13 do A.WarmItemNames() end
        eq(#A.FilterSnapshot('Loaded name 1'), 11)
        eq(A.FilterSnapshot('Loaded name 1')[1].key.itemID, 1)
        local before = attempts; A.WarmItemNames(); eq(attempts, before)
        A.marketSnapshot = {{key = T.key(99999)}}; A.FilterSnapshot(''); A.suite:Hide()
        A.WarmItemNames(); eq(attempts, before)
    end)
    A.suite, A.ResolveName = oldSuite, oldResolve
    if not ok then error(err) end
end)
test('metadata event bursts coalesce and a synchronous callback cannot recursively redraw', function()
    reset()
    local oldSuite, oldWindow, oldRefresh, oldDE = A.suite, A.window, A.RefreshSuite, A.Refresh
    A.suite, A.window = T.widget(), T.widget(); A.suite:Show(); A.window:Hide()
    local refreshes, de = 0, 0
    A.RefreshSuite = function() refreshes = refreshes + 1; A.ItemDataLoaded(777, true) end
    A.Refresh = function() de = de + 1 end
    local ok, err = pcall(function()
        for id = 1, 5000 do A.ItemDataLoaded(id, true) end
        eq(refreshes, 0); eq(de, 0)
        A.FlushMetadataRefresh(); eq(refreshes, 1)
        A.FlushMetadataRefresh(); eq(refreshes, 1)
        T.advance(.3); A.FlushMetadataRefresh(); eq(refreshes, 1); eq(de, 0)
        A.suite:Hide(); T.advance(.3); A.FlushMetadataRefresh(); eq(refreshes, 1)
        A.suite:Show(); A.window:Show(); A.suite.tab = 'Disenchant'
        A.ItemDataLoaded(5001, true); T.advance(.3); A.FlushMetadataRefresh(); eq(refreshes, 2); eq(de, 0)
    end)
    A.suite, A.window, A.RefreshSuite, A.Refresh = oldSuite, oldWindow, oldRefresh, oldDE
    if not ok then error(err) end
end)
test('parent-hidden frames do not trigger metadata refreshes', function()
    reset()
    local oldSuite, oldWindow, oldRefresh = A.suite, A.window, A.RefreshSuite
    A.suite, A.window = T.widget(), nil; A.suite:Show()
    A.suite.IsVisible = function() return false end
    local calls = 0; A.RefreshSuite = function() calls = calls + 1 end
    A.ItemDataLoaded(1, true); A.FlushMetadataRefresh(); eq(calls, 0)
    A.suite, A.window, A.RefreshSuite = oldSuite, oldWindow, oldRefresh
end)
test('duplicate item notifications do not invalidate analytics but new load attempts do',function()
    reset();A.ItemDataLoaded(712346,true);local revision=A.itemDataRevision
    for _=1,500 do A.ItemDataLoaded(712346,true) end
    eq(A.itemDataRevision,revision)
    A.itemLoadRequests=A.itemLoadRequests or {};A.itemLoadRequests[712346]=GetTime()+10
    A.ItemDataLoaded(712346,true);eq(A.itemDataRevision,revision+1)
    A.ItemDataLoaded(712346,false);A.ItemDataLoaded(712346,true);eq(A.itemDataRevision,revision+3)
end)
test('snapshot filtering invalidates when names, the source or the filter change', function()
    reset(); local first = {key = T.key(9001), name = 'Item 9001'}
    A.marketSnapshot = {first}; local rows = A.FilterSnapshot('')
    eq(#A.FilterSnapshot('Cloth'), 0)
    A.CachedItemName(first.key, nil, 'Cloth'); eq(A.FilterSnapshot('Cloth')[1], first)
    A.marketSnapshot = {{key = T.key(9002), name = 'Cloth'}}
    eq(A.FilterSnapshot('Cloth')[1].key.itemID, 9002)
    check(A.FilterSnapshot('') ~= rows)
end)
test('AH layout callbacks cannot recurse and unchanged layouts avoid repeated scale or anchor writes', function()
    reset()
    local oldSuite, oldHost, oldLayout = A.suite, A.suiteHost, A.LayoutAuctionTab
    A.suite, A.suiteHost = T.widget(), T.widget(); A.LayoutAuctionTab = function() end
    local scales, points = 0, 0
    A.suite.SetScale = function() scales = scales + 1; check(scales < 5); A.LayoutSuite() end
    A.suite.ClearAllPoints = function() points = points + 1; check(points < 5); A.LayoutSuite() end
    local ok, err = pcall(function()
        A.LayoutSuite(); eq(scales, 1); eq(points, 1)
        A.LayoutSuite(); eq(scales, 1); eq(points, 1)
        A.options.uiScale = .8; A.LayoutSuite(); eq(scales, 2); eq(points, 1)
    end)
    A.suite, A.suiteHost, A.LayoutAuctionTab = oldSuite, oldHost, oldLayout
    A.layingOutSuite = nil
    if not ok then error(err) end
end)
test('shared tab activation restores a hidden parent without hiding it during library selection', function()
    reset()
    local suite, host = A.suite, A.suiteHost
    local oldVisible, oldLib, oldMode = suite.IsVisible, A.tabLibrary, A.auctionMode
    suite.IsVisible = function(self) return self:IsShown() and host:IsShown() end
    local selections = 0
    A.tabLibrary = {SetSelected = function()
        selections = selections + 1; suite:Hide(); check(host:IsShown(), 'selection hid the shared content parent'); suite:Show()
    end}
    suite:Show(); host:Hide()
    local ok, err = pcall(function()
        check(A.ActivateSuite()); eq(selections, 1); check(suite:IsVisible())
        check(A.ActivateSuite()); eq(selections, 1)
        A.activatingSuite = true; check(not A.ActivateSuite()); A.activatingSuite = false
    end)
    suite.IsVisible, A.tabLibrary, A.auctionMode, A.activatingSuite = oldVisible, oldLib, oldMode, false
    if not ok then error(err) end
end)
