local T = ...
local A, M, test, eq, check = T.A, T.M, T.test, T.eq, T.check
local function reset()
    T.reset(); M.history = {}; A.db.history = {[M.scope] = M.history}
    A.deValuationDirty, A.profileUntil, A.allocationSample, A.profileStatus = nil, nil, nil, nil
    A.Profession.recipeViewCache = nil
end
local function drain()
    for i = 1, 10000 do
        A.BackgroundTick()
        if not A.HistoryPending() and not A.loadJob and not A.deJob and not A.dealJob and not A.storageJob and #(A.storageQueue or {}) == 0 then return i end
    end
    error('Background jobs did not finish')
end
local function record(count, stamp, id)
    local r = {id = id or 1, interface = 16001, meta = {startedAt = stamp or time(), completedAt = stamp or time(), complete = true, status = 'Complete', fullMarket = true}, market = {}, offers = {}, prices = {}}
    for i = 1, count do r.market[i] = {key = T.key(10000 + i), name = 'Saved ' .. i, price = 100 + i, quantity = i, checked = true, bulk = true, seen = stamp or time()} end
    return r
end
local function archive(records)
    A.db.scanArchive[M.scope] = {schema = 1, scans = records, migrated = true, nextID = #records + 1}
    A.archiveIndex = nil; A.archiveRevision = A.archiveRevision + 1
end
local function serialized(value)
    if type(value) == 'string' then return string.format('%q', value) end
    if type(value) ~= 'table' then return tostring(value) end
    local parts = {}; for k, v in pairs(value) do parts[#parts + 1] = '[' .. serialized(k) .. ']=' .. serialized(v) .. ',' end
    return '{' .. table.concat(parts) .. '}'
end

test('DE cache reuses complete results and invalidates profit filters caps prices and learned data', function()
    reset(); T.archivePrice(1000); A.Rebuild(); drain(); local rows = A.rows
    local old, calls = A.Evaluate, 0
    A.Evaluate = function(...) calls = calls + 1; return old(...) end
    A.Rebuild(); eq(A.rows, rows); eq(calls, 0)
    for _, change in ipairs({function() A.db.settings.minProfit = 1 end, function() A.db.settings.cut = 6 end,
        function() A.db.settings.haircut = 11 end, function() A.db.settings.minROI = 1 end,
        function() A.db.settings.maxBuyout = 99999 end, function() A.prices[10940].price = 900 end,
        function() A.db.priceCaps[10940] = 800 end, function() A.learningRevision = (A.learningRevision or 0) + 1 end,
        function() A.options.useLearned = not A.options.useLearned end, function() A.deSearch = '101' end}) do
        local before = calls; change(); A.Rebuild(); check(calls > before)
    end
    A.Evaluate = old
end)
test('large DE rebuild yields and replaced filters cannot publish stale results', function()
    reset(); T.archivePrice(1000); A.HistoryPending()
    local offer = A.offers[1]; A.offers = {}; for i = 1, 3000 do A.offers[i] = offer end
    A.Rebuild(); check(A.deJob and A.deJob.index <= 257); eq(#A.rows, 0)
    A.db.settings.minProfit = 100000; A.Rebuild(); drain(); eq(#A.rows, 0)
    A.db.settings.minProfit = 0; A.Rebuild(); drain(); eq(#A.rows, 3000)
    local rows = A.rows; A.Rebuild(); eq(A.rows, rows); check(not A.deJob)
end)
test('DE valuation memo preserves exact variant quality level and rounding', function()
    reset(); T.archivePrice(1000)
    local values = {}; local original = A.offers[1]
    for _, variant in ipairs({{10, 2, 1}, {25, 2, 3}, {10, 3, 2}}) do
        local offer = {item = T.armor(101, variant[1], variant[2]), key = T.key(101), quantity = variant[3], buyout = 900}
        local one, reason = A.Evaluate(offer, A.prices, A.db.settings, {}, values)
        local two, reason2 = A.Evaluate(offer, A.prices, A.db.settings, {})
        eq(reason, reason2); eq(one and one.profit, two and two.profit); eq(one and one.net, two and two.net)
    end
end)
test('sorted market views reuse results and invalidate on new prices names direction and source', function()
    reset(); local rows = {{key = T.key(1), price = 200, name = 'B'}, {key = T.key(2), price = 100, name = 'A'}}
    A.features.sorts.Scan = {field = 'price', descending = false}
    local sorted = A.SortTableRows('Scan', rows); eq(A.SortTableRows('Scan', rows), sorted)
    rows[1].price = 50; A.historyRevision = A.historyRevision + 1; eq(A.SortTableRows('Scan', rows)[1], rows[1])
    A.features.sorts.Scan.descending = true; eq(A.SortTableRows('Scan', rows)[1], rows[2])
    A.features.sorts.Scan.field = 'name'; rows[1].name = '0'; A.itemNameRevision = (A.itemNameRevision or 0) + 1
    eq(A.SortTableRows('Scan', rows)[1], rows[2]); check(A.SortTableRows('Scan', {rows[1]}) ~= sorted)
end)

test('sorted saved Shopping results stay reusable while live offers always reflect price changes',function()
    reset();M.view='savedCatalogue';local one={key=T.key(1),name='B',price=200,shoppingBuyout=200};local two={key=T.key(2),name='A',price=100,shoppingBuyout=100}
    M.rows={one,two};A.features.sorts.Shopping={field='price',descending=false}
    local sorted=A.SortTableRows('Shopping',M.rows);eq(sorted[1],two)
    for _=1,20 do eq(A.SortTableRows('Shopping',M.rows),sorted)end
    A.features.sorts.Shopping.descending=true;eq(A.SortTableRows('Shopping',M.rows)[1],one)
    A.features.sorts.Shopping={field='name',descending=false};eq(A.SortTableRows('Shopping',M.rows)[1],two)
    one.name='0';A.itemNameRevision=(A.itemNameRevision or 0)+1;eq(A.SortTableRows('Shopping',M.rows)[1],one)
    M.rows={{key=T.key(3),name='New market',price=50}};eq(A.SortTableRows('Shopping',M.rows)[1].key.itemID,3)
    M.view='offers';M.rows={one,two};A.features.sorts.Shopping={field='price',descending=false}
    eq(A.SortTableRows('Shopping',M.rows)[1],two);one.price=1;eq(A.SortTableRows('Shopping',M.rows)[1],one)
    M.view='saved';one.price=300;eq(A.SortTableRows('Shopping',M.rows)[1],two)
end)

test('Scan filtering keeps identical results and ordering when the chosen sort replaces its default sort',function()
    reset();A.marketSnapshot={{key=T.key(1),name='cloth Z',price=100},{key=T.key(2),name='cloth a',price=100},
        {key=T.key(3),name='ore',price=50},{key=T.key(4),name='cloth B'}}
    local before=A.StorageIdentity(A.marketSnapshot)
    for _,query in ipairs({'','CLOTH','2','absent'})do
        for _,field in ipairs({'name','price'})do for _,descending in ipairs({false,true})do
            A.features.sorts.Scan={field=field,descending=descending}
            local expected=A.SortTableRows('Scan',A.FilterSnapshot(query))
            local actual=A.SortTableRows('Scan',A.FilterSnapshot(query,true))
            eq(#actual,#expected);for i,row in ipairs(expected)do eq(actual[i],row)end
        end end
    end
    A.features.sorts.Scan=nil;eq(A.FilterSnapshot('cloth')[1].name,'cloth B')
    eq(A.StorageIdentity(A.marketSnapshot),before);eq(#T.calls(),0)
end)

test('cached history sources immediately detect replacement removal and interface eligibility changes',function()
    reset();local alt=M.scope:gsub('[^/]+$','Player-HistoryPerf');local token=A.Key(T.key(101))
    local function history(price)return {[token]={key=T.key(101),name='Armor',points={{at=time(),price=price,quantity=1}}}}end
    A.db.features[alt]={interface=16001};A.db.history[alt]=history(1000)
    drain();eq(A.HistorySummary(T.key(101)).unit.price,1000)
    A.db.history[alt]=history(2000);drain();eq(A.HistorySummary(T.key(101)).unit.price,2000)
    A.db.historyInterfaces=A.db.historyInterfaces or {};A.db.historyInterfaces[alt]=999
    drain();check(not A.HistorySummary(T.key(101)).unit)
    A.db.historyInterfaces[alt]=16001;drain();eq(A.HistorySummary(T.key(101)).unit.price,2000)
    A.db.history[alt]=nil;drain();check(not A.HistorySummary(T.key(101)).unit)
    eq(#T.calls(),0)
end)
test('large history starts pending without a synchronous all-market tooltip or false profit quote', function()
    reset(); archive({record(6000)})
    local history, pending = A.PriceHistory(T.key(10001)); eq(#history, 0); check(pending)
    eq(A.archiveIndex.done, 0); check(A.LastAuctionPrice(T.key(10001)).pending)
    check(A.PriceStats(T.key(10001)).pending); check(not A.ConservativePrice(10001, 100))
    local lines = A.AuctionTooltipLines({key = T.key(10001)}); check(lines[1][2]:find('Loading', 1, true))
    A.BackgroundTick(); check(A.archiveIndex.done <= 1200 and not A.archiveIndex.ready)
    drain(); eq(A.LastAuctionPrice(T.key(10001)).unit.price, 101); eq(#A.PriceHistory(T.key(10001)), 1)
end)
test('history summary retains gaps recent quotes extrema partial states and exact variants', function()
    reset(); local base = time() - 100
    for i = 1, 10 do T.archivePrice(i == 10 and nil or i * 100, {at = base + i, complete = i ~= 9}) end
    -- Lua and/or cannot express a nil middle value; explicitly record the gap.
    T.archivePrice(nil, {at = base + 11})
    local rows = A.ArchivedHistoryRows(); eq(#rows, 1); eq(rows[1].low, 100); eq(rows[1].high, 1000)
    eq(#rows[1].points, 6); check(not rows[1].points[6].price)
    eq(A.LastAuctionPrice(T.key(101)).unit.price, 1000); check(not A.PriceStats(T.key(101)).price)
    local variant = T.key(101); variant.itemSuffix = 7; T.archivePrice(9000, {key = variant})
    eq(A.LastAuctionPrice(T.key(101)).unit.price, 1000); eq(A.LastAuctionPrice(variant).unit.price, 9000)
    check(#A.PriceHistory(T.key(101), nil, 'unit', false) < #A.PriceHistory(T.key(101)))
end)
test('background history switches scope or pruned archive without leaking other data', function()
    reset(); local original = record(1000); archive({original}); A.HistoryPending(); A.BackgroundTick()
    local replacement = record(1); replacement.market[1].price = 42; archive({replacement}); drain()
    eq(A.LastAuctionPrice(T.key(10001)).unit.price, 42); eq(#A.ArchivedHistoryRows(), 1)
    replacement.meta.completedAt, replacement.meta.startedAt = time() - A.HISTORY_SECONDS - 1, time() - A.HISTORY_SECONDS - 1
    A.PrunePriceHistory(true); drain(); eq(#A.PriceHistory(T.key(10001)), 0)
end)
test('compaction commits atomically and serialized roundtrip preserves every market and offer field', function()
    reset(); local r = record(300)
    for i = 1, 300 do r.offers[i] = {item = T.armor(101), key = T.key(101), quantity = i, buyout = 0, owned = false, auctionID = 2000 + i,
        link = 'item:101', custom = {note = 'quote " slash \\ newline\n', active = false}} end
    archive({r}); local before = {market = A.StorageIdentity(r.market), offers = A.StorageIdentity(r.offers), meta = A.StorageIdentity(r.meta)}
    local rawBytes = #serialized(r); A.QueueStorage(r); A.StorageWork(A.WorkBudget(10, 100))
    check(not r.packed and r.market and r.offers); check(A.storageJob)
    drain(); check(r.packed and not r.market and not r.offers)
    local encoded = serialized(r); check(#encoded < rawBytes)
    local restored = assert(loadstring('return ' .. encoded))()
    for _, section in ipairs({'market', 'offers'}) do
        local decoded = {}; for i = 1, A.ArchiveCount(restored, section) do decoded[i] = A.ArchiveRow(restored, section, i) end
        eq(A.StorageIdentity(decoded), before[section])
    end
    eq(A.StorageIdentity(restored.meta), before.meta); eq(#T.calls(), 0)
end)
test('interrupted compaction retains the original and mixed-format scan logs still load', function()
    reset(); local r = record(400); archive({r}); A.QueueStorage(r); A.StorageWork(A.WorkBudget(5, 100))
    local reloaded = assert(loadstring('return ' .. serialized(r)))(); check(not reloaded.packed); eq(#reloaded.market, 400)
    A.storageJob, A.storageQueue, A.storageQueued = nil, nil, nil; archive({reloaded, record(1, time(), 2)})
    check(A.LoadArchivedScan(1)); check(A.loadJob); drain(); eq(#A.marketSnapshot, 400)
    check(A.LoadArchivedScan(2)); drain(); eq(#A.marketSnapshot, 1); eq(#A.ScanLog(), 2)
end)
test('loading compact records detaches mutable runtime tables from archived observations', function()
    reset(); local r = record(300); archive({r}); drain(); check(r.packed)
    check(A.LoadArchivedScan(1)); drain(); A.marketSnapshot[1].price = 99999; A.marketSnapshot[1].key.itemID = 99999
    eq(A.ArchiveRow(r, 'market', 1).price, 101); eq(A.ArchiveRow(r, 'market', 1).key.itemID, 10001)
    eq(A.PriceHistory(T.key(10001))[1].price, 101)
end)
test('deadline budgets yield before fixed row counts on a slower client', function()
    reset(); archive({record(2000)}); A.HistoryPending()
    local original, now = debugprofilestop, 0
    debugprofilestop = function() now = now + 1; return now end
    A.HistoryWork(A.WorkBudget(1200, 3)); check(A.archiveIndex.done < 10)
    debugprofilestop = original; drain(); check(A.archiveIndex.ready)
end)
test('bulk finalization yields and never marks a partially finalized market complete', function()
    reset(); local r = record(600)
    local run = {phase = 'bulk_read', method = 'bulk', catalogue = r.market, offers = {}, prices = {}, fullMarket = true,
        startedAt = time(), marketCount = 600, checked = 0, skipped = 0, bulkTotals = {}}
    for _, row in ipairs(run.catalogue) do run.bulkTotals[A.Key(row.key)] = {price = row.price, quantity = row.quantity} end
    A.Scanner.run = run; A.BeginScanArchive(run)
    A.Scanner:Finish(); check(A.Scanner:Busy()); eq(run.checked, 250); check(not A.snapshot)
    A.Scanner:Finish(); check(A.Scanner:Busy()); eq(run.checked, 500)
    A.Scanner:Finish(); check(not A.Scanner:Busy()); eq(A.snapshot.checked, 600); check(A.snapshot.complete)
    drain(); eq(A.ArchiveCount(A.ScanLog()[1], 'market'), 600)
end)
test('derived price caches rotate and stale scan objects release without touching saved prices',function()
    reset()
    local c={}
    for i=1,5 do A.CachePriceResult(c,'k'..i,i,3) end
    eq(c.k1,nil);eq(c.k2,nil);eq(c.k3,3);eq(c.k5,5)
    A.CachePriceResult(c,'k4',40,3);eq(c.k4,40);eq(c.k3,3)
    local old={}
    A.itemNameQueue={source=old};A.linkKeySource=old;A.linkKeyIndex={}
    A.scanViewCache={source=old};A.nextViewCleanup=nil;A.backgroundState=nil
    local before=A.db.history
    A.BackgroundTick()
    eq(A.itemNameQueue,nil);eq(A.linkKeySource,nil);eq(A.scanViewCache,nil);eq(A.db.history,before)
end)
test('runtime checks show page timings, local task samples and the latest missing receipt',function()
    reset();A.timings=nil
    A.StartPerformanceSample();A.RecordTiming('Task / HistoryWork',A.Milliseconds()-2)
    A.RecordTiming('Tab / Crafting',A.Milliseconds()-3)
    A.CostCheck('partial','Flask','missing 2 x reagent #10940')
    local body=A.PerformanceText()
    check(body:find('HistoryWork',1,true) and body:find('Crafting',1,true))
    check(body:find('1 incomplete',1,true) and body:find('reagent #10940',1,true))
    A.detailUntil=nil;A.timings=nil
end)
test('live diagnostics feature-detect profiler and memory APIs and throttle memory collection', function()
    reset(); local oldProfiler, oldEnum, oldUpdate, oldRead = C_AddOnProfiler, Enum, UpdateAddOnMemoryUsage, GetAddOnMemoryUsage
    C_AddOnProfiler, Enum, UpdateAddOnMemoryUsage, GetAddOnMemoryUsage = nil, nil, nil, nil
    A.addonMemoryKB, A.nextMemorySample = nil, nil; check(A.PerformanceText():find('unavailable', 1, true))
    local updates, calls = 0, 0
    Enum = {AddOnProfilerMetric = {RecentAverageTime = 1, PeakTime = 4, CountTimeOver50Ms = 8}}
    C_AddOnProfiler = {IsEnabled = function() return true end, GetAddOnMetric = function(_, id) return id end,
        MeasureCall = function(fn) calls = calls + 1; fn(); return {allocatedBytes = 2048, deallocatedBytes = 1024} end}
    UpdateAddOnMemoryUsage = function() updates = updates + 1 end; GetAddOnMemoryUsage = function() return 2048 end
    A.nextMemorySample = nil; check(A.PerformanceText():find('2.00 MiB', 1, true)); A.PerformanceText(); eq(updates, 1)
    A.StartPerformanceSample(); A.BackgroundTick(); eq(calls, 1); eq(A.allocationSample.bytes, 2048)
    T.advance(16); A.BackgroundTick(); eq(calls, 1); A.PerformanceText(); eq(updates, 2)
    C_AddOnProfiler, Enum, UpdateAddOnMemoryUsage, GetAddOnMemoryUsage = oldProfiler, oldEnum, oldUpdate, oldRead
end)
test('recipe view cache invalidates favorites imported metadata and filter changes', function()
    reset(); local P = A.Profession; local s = P:State()
    s.recipeBook['1'] = {id = 1, name = 'One', key = T.key(1), ownerVerified = false}
    P:Changed(); local rows = P:RecipeRows('', 'All'); eq(P:RecipeRows('', 'All'), rows)
    s.recipeBook['1'].favorite = true; P:Changed(); check(P:RecipeRows('', 'All') ~= rows)
    eq(#P:RecipeRows('Other', 'All'), 0); eq(#P:RecipeRows('', 'Favorites'), 1)
end)
test('pending chart resolves catalogue basis after indexing without losing the selected item', function()
    reset(); local r = record(1000)
    for _, row in ipairs(r.market) do row.checked, row.browsePrice, row.price = false, row.price, nil end
    archive({r}); A.OpenSuite('History'); A.ShowPriceHistory({key = T.key(10001), name = 'Pending item'})
    local chart = A.suite.itemView; check(chart.empty:GetText():find('Preparing', 1, true)); check(chart.autoBasis)
    drain(); A.RefreshSuite(); eq(chart.basis, 'starting'); eq(chart.points[1].price, 101); eq(chart.item.name, 'Pending item')
end)
test('saved scan restore publishes arrays atomically and refreshes exact variant lookup', function()
    reset(); local r = record(600); r.market[600].key.itemLevel = 42
    archive({r}); check(A.LoadArchivedScan(1)); check(A.loadJob); eq(#A.marketSnapshot, 0)
    A.KeyForLink(10600); drain(); eq(#A.marketSnapshot, 600); eq(A.KeyForLink(10600).itemLevel, 42)
    check(not A.loadJob); eq(#T.calls(), 0)
end)
test('large saved-search analysis yields and announces completed opportunities only once', function()
    reset(); local scans = {}
    for i = 1, 4 do
        scans[i] = record(600, time() - (4 - i) * 86400, i)
        for _, row in ipairs(scans[i].market) do row.price = i == 4 and 100 or 1000 end
    end
    archive(scans); A.marketSnapshot = scans[4].market; A.snapshot = {complete = true, startedAt = time()}
    A.SaveDealRule('Saved bargains', '', 60, 0, 0)
    local old, alerts = A.Print, 0; A.Print = function() alerts = alerts + 1 end
    A.CheckDealAlerts(); eq(alerts, 0); check(A.pendingDealAlerts)
    drain(); eq(#A.FindDeals(), 600); eq(alerts, 1); A.CheckDealAlerts(); eq(alerts, 1)
    A.Print = old; eq(#T.calls(), 0)
end)
test('optional detailed-profiler failure does not repeat a work slice or break later progress', function()
    reset(); archive({record(6000)}); A.HistoryPending()
    local original, calls = C_AddOnProfiler, 0
    C_AddOnProfiler = {MeasureCall = function(fn) calls = calls + 1; fn(); error('Unavailable') end}
    A.StartPerformanceSample(); A.BackgroundTick(); eq(calls, 1); check(not A.profileUntil)
    check(A.archiveIndex.done <= 1200); drain(); check(A.archiveIndex.ready)
    C_AddOnProfiler = original
end)
local function finishOverview()
    for _=1,2000 do A.BackgroundTick();if not A.historyOverviewJob then return A.ArchivedHistoryRows()end end
    error('History overview did not finish')
end
test('large History overview builds incrementally without losing or duplicating variant values',function()
    reset();local first,second=record(3000,time()-100,1),record(3000,time(),2)
    for _,r in ipairs(second.market)do r.price=r.price+50 end
    archive({first,second});drain();local original=serialized({first,second})
    A.OpenSuite('History');check(A.historyOverviewJob);eq(#A.suite.data,0)
    local rows=finishOverview();eq(#rows,3000);local seen={}
    for _,r in ipairs(rows)do
        local i=r.key.itemID-10000;check(not seen[i]);seen[i]=true
        eq(r.price,150+i);eq(r.low,100+i);eq(r.high,150+i);eq(r.quantity,i);eq(#r.points,2)
    end
    eq(serialized({first,second}),original);local cached=rows
    A.OpenSuite('Scan');A.OpenSuite('History');check(not A.historyOverviewJob);eq(A.suite.data,cached);eq(#T.calls(),0)
end)
test('History work pauses offscreen and retains completed rows while changed quotes are rebuilt',function()
    reset();archive({record(1000)});drain();A.OpenSuite('History')
    local job=A.historyOverviewJob;check(job);local n=#job.rows
    A.OpenSuite('Scan');for _=1,20 do A.BackgroundTick()end;eq(#job.rows,n)
    A.OpenSuite('History');local old=finishOverview()
    T.advance(1);M:Remember(T.key(10001),'Updated',9000,7)
    local rows,pending=A.ArchivedHistoryRows();eq(rows,old);check(pending)
    rows=finishOverview();check(rows~=old);eq(rows[1].key.itemID,10001);eq(rows[1].price,9000);eq(rows[1].quantity,7)
    eq(#rows,1000);eq(#T.calls(),0)
end)
test('History overview obeys caller budgets and cannot publish results for an obsolete index',function()
    reset();archive({record(1000)});drain();A.OpenSuite('History')
    local job=A.historyOverviewJob;check(job);local n=#job.rows
    A.HistoryOverviewWork(A.WorkBudget(2,100));eq(#job.rows-n,2)
    local old=debugprofilestop;local clock=0
    debugprofilestop=function()clock=clock+.8;return clock end
    n=#job.rows;A.HistoryOverviewWork(function()return true end);check(#job.rows-n<=2)
    debugprofilestop=old
    archive({record(3)});A.HistoryOverviewWork(function()return true end);check(not A.historyOverviewJob)
    drain();A.OpenSuite('History');local rows=finishOverview();eq(#rows,3);eq(#T.calls(),0)
end)
reset()


test('one failing background worker cannot block another and retries back off',function()
    reset();drain();A.OpenSuite('Home');drain()
    local originalLoad,originalStorage=A.LoadWork,A.StorageWork
    local broken={};A.loadJob=broken;A.storageJob={};local errors,healthy=0,0
    A.LoadWork=function()errors=errors+1;error('Injected decode failure')end
    A.StorageWork=function()healthy=healthy+1;A.storageJob=nil end
    A.BackgroundTick();eq(errors,1);eq(healthy,1)
    for _=1,20 do A.BackgroundTick()end;eq(errors,1)
    check(A.PerformanceText():find('Injected decode failure',1,true))
    T.advance(1);A.BackgroundTick();eq(errors,2)
    A.LoadWork=function()A.loadJob=nil end
    A.BackgroundTick();check(not A.loadJob);check(not A.taskFailures.LoadWork)
    A.LoadWork,A.StorageWork=originalLoad,originalStorage
end)
test('background diagnostics are bounded session data and do not touch saved variables',function()
    reset();local before=A.StorageIdentity(A.db)
    for i=1,25 do A.RecordTaskError('Test '..i,'Problem | '..i)end
    eq(#A.taskErrors.rows,8);eq(A.taskErrors.rows[8].name,'Test 25')
    A.RecordTaskError('Test 25','Problem | 25');eq(A.taskErrors.rows[8].count,2)
    eq(A.StorageIdentity(A.db),before);check(A.PerformanceText():find('Problem || 25',1,true))
end)
test('refresh callback failures release sequence guards and allow a subsequent query',function()
    reset();local saved=A.StorageIdentity(M.history);local pending={state='waiting',kind='cancel'};M.pending=pending
    M:StartSequence({entries={1}},function()error('Injected sequence failure')end,function()end)
    check(not M:Busy());check(not M.pumpingSequence);eq(M.pending,pending);eq(A.uiBatchDepth,0)
    M.pending=nil;local completed=0
    M:StartSequence({entries={1}},function(_,seq)M:AdvanceSequence(seq)end,function()completed=completed+1 end)
    eq(completed,1);check(not M:Busy());eq(#T.calls(),0);check(A.StorageIdentity(M.history)==saved,"Price history changed")
    M:StartSequence({entries={}},function()end,function()error('Injected finish failure')end)
    check(not M.pumpingSequence);check(not M:Busy());eq(A.uiBatchDepth,0)
end)
test('visible recipe work gets priority without starving maintenance or exceeding the shared row budget',function()
    reset();drain();A.OpenSuite('Home');drain();A.tabPreload=nil;A.homeJob=nil
    local oldVisible,oldCraft,oldBrowse=A.CraftCatalogueVisible,A.CraftCatalogueWork,A.SavedBrowseWork
    A.CraftCatalogueVisible=function()return true end
    A.craftCatalogueJob={};M.savedBrowse={};local visible,hidden=0,0
    A.CraftCatalogueWork=function(budget)while budget()do visible=visible+1;A.backgroundWorked=true end end
    A.SavedBrowseWork=function(budget)while budget()do hidden=hidden+1;A.backgroundWorked=true end end
    for _=1,12 do
        local v,h=visible,hidden;A.BackgroundTick()
        check(visible>v);check(visible-v+hidden-h<=1200)
    end
    check(hidden>0);check(visible>hidden)
    A.CraftCatalogueVisible,A.CraftCatalogueWork,A.SavedBrowseWork=oldVisible,oldCraft,oldBrowse
    A.craftCatalogueJob,M.savedBrowse=nil,nil
end)
test('background UI requests coalesce while direct user refresh remains immediate',function()
    reset();A.OpenSuite('Home');drain()
    local original=A.UpdateListRefreshButton;local renders=0
    A.UpdateListRefreshButton=function(...)renders=renders+1;return original(...)end
    A.BeginUIBatch();A.BeginUIBatch()
    for _=1,10 do A.RefreshSuite()end
    eq(renders,0);A.EndUIBatch();eq(renders,0);A.EndUIBatch();eq(renders,1)
    A.RefreshSuite();eq(renders,2);eq(A.uiBatchDepth,0)
    A.UpdateListRefreshButton=original
end)
test('recipe expiry collectors restore their caller even after errors',function()
    reset();local parent,child={},{};A.priceExpiryJob=parent
    local ok=pcall(A.WithPriceExpiry,child,function()A.ObservePriceExpiry(time());error('Quote failed')end)
    check(not ok);eq(A.priceExpiryJob,parent);eq(child.refreshAt,time()+86401);A.priceExpiryJob=nil
end)
test('history statistics expire at a rolling window boundary even within the same minute',function()
    reset();local untilBoundary=2
    T.archivePrice(100,{key=T.key(101),at=time()-7*86400+untilBoundary})
    local first=A.PriceStats(T.key(101));eq(first.days7,1)
    T.advance(untilBoundary+1);local later=A.PriceStats(T.key(101))
    check(later~=first);eq(later.days7,0);eq(later.days,1)
end)
reset()

test('asynchronous price callback failure clears material checking without submitting or discarding a trade',function()
    reset();local plan={checking=true,ready=false};A.craftMaterialOrder=plan
    M:StartSequence({entries={1},craftMaterials=plan},function()
        M:Begin('search',function()error('Injected async price callback')end)
    end,function()end)
    local pending={kind='cancel',state='waiting'};M.pending=pending
    M:Complete({rows={}})
    check(not M:Busy());check(not plan.checking);check(not plan.ready);eq(M.pending,pending)
    check(M.status:find('interrupted',1,true));eq(A.uiBatchDepth,0);eq(#T.calls(),0)
    M.pending=nil
end)
test('callback error after starting replacement work cannot clear that new sequence',function()
    reset();local replacement={entries={1}}
    M:StartSequence({entries={}},function()end,function()
        M:StartSequence(replacement,function()M:Begin('search',function()end)end,function()end)
        error('Old callback failed')
    end)
    eq(M.sequence,replacement);check(not M.pumpingSequence);T.tick();check(M.job);M:Stop('Test')
end)
reset()


test('blocked saved-data pages lend their unused frame budget to history indexing',function()
    reset();drain();A.OpenSuite('Home');drain();A.tabPreload,A.homeJob=nil,nil
    local r=record(8000,time(),91);archive({r});A.lastHistoryPrune=time()
    -- Prepare the smaller current-market lookup before testing the old-history dependency.
    while not A.SavedMarketIndex().ready do A.SavedMarketWork(A.WorkBudget(1000,100))end
    check(A.HistoryPending());local before=A.archiveIndex.done
    A.BackgroundTick()
    local worked=A.archiveIndex.done-before
    check(worked>400,'Unused background budget left idle: '..worked)
    check(worked<=1200,'Exceeded the shared frame row budget: '..worked)
end)
