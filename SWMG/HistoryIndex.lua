local _, A = ...
local function addKey(keys, key)
    local k = key.itemID .. ":" .. (key.itemSuffix or 0); local old = keys[k]
    if old == nil then keys[k] = key elseif old ~= false and A.Key(old) ~= A.Key(key) then keys[k] = false end
end
local function point(row, record)
    local complete,full=record.meta.complete,record.meta.fullMarket
    if record.meta.daily then complete,full=row.dailyLastComplete,row.dailyLastFull end
    return {at = row.seen or record.meta.completedAt or record.meta.startedAt or 0,
        price = row.checked and row.price or (not row.checked and row.browsePrice or nil),
        quantity = row.quantity, basis = row.checked and "unit" or "starting",
        source = row.dailyLastLive and "Live query" or row.bulk and "Bulk snapshot" or (row.checked and "Detailed scan" or "Catalogue"),
        scanID = record.id, ownerScope = record.ownerScope, complete = complete, fullMarket = full, status = record.meta.status, method = record.meta.method, interface = record.interface}
end
local function accumulate(h, p, record)
    if not h.last or p.at >= h.last.at then h.last,h.lastRecord = p,record end
    local basis = p.basis or "unit"
    if basis == "unit" then
        if not h.latestUnit or p.at >= h.latestUnit.at then h.latestUnit = p end
        local recent = h.recent; local index = #recent + 1
        while index > 1 and recent[index - 1].at > p.at do index = index - 1 end
        if #recent < 6 or index > 1 then
            table.insert(recent, index, p); if #recent > 6 then table.remove(recent, 1) end
        end
        if type(p.price) == "number" and p.price > 0 then
            h.low, h.high = math.min(h.low or p.price, p.price), math.max(h.high or p.price, p.price)
        end
    end
    if type(p.price) == "number" and p.price > 0 and (not h[basis] or p.at >= h[basis].at) then h[basis] = p end
end
local function ensure()
    local archive = A.SharedArchive(); if not archive then return end
    local cache = A.archiveIndex
    if not cache or cache.archive ~= archive or cache.scans ~= archive.scans or cache.expires and cache.expires <= time() then
        cache = {archive = archive, scans = archive.scans, rows = {}, keys = {}, record = 1, row = 1, indexed = 0, total = 0, done = 0}
        A.archiveIndex = cache
    end
    if cache.target == nil or cache.revision ~= A.archiveRevision then
        cache.revision, cache.target, cache.total = A.archiveRevision, 0, 0
        for i, record in ipairs(archive.scans) do
            if record.meta.status == "Running" then break end
            cache.target = i; cache.total = cache.total + A.ArchiveCount(record, "market")
        end
        cache.ready = cache.record > cache.target
    end
    local sources = A.LiveHistorySources()
    if cache.liveSources ~= sources then
        cache.liveSources, cache.liveSource, cache.liveCursor = sources, 1, nil
        cache.liveDone, cache.liveKeys, cache.liveRows, cache.ready = false, {}, {}, false
    end
    cache.ready = cache.record > cache.target and cache.liveDone and cache.finishedTarget==cache.target
    return cache
end
function A.HistoryWork(budget)
    local cache = ensure(); if not cache or cache.ready then return end
    local cutoff, interface = time() - A.HISTORY_SECONDS, select(4, GetBuildInfo())
    while budget() do
        A.backgroundWorked = true
        local record = cache.scans[cache.record]
        if not cache.liveDone then
            local source = cache.liveSources[cache.liveSource]
            if source then
                local k,h = next(source.history, cache.liveCursor); cache.liveCursor = k
                if h then
                    for _,p in ipairs(h.points or {}) do if p.at >= cutoff then
                        addKey(cache.liveKeys,h.key); cache.liveRows[k] = true
                        cache.expires = math.min(cache.expires or math.huge,p.at+A.HISTORY_SECONDS+1); break
                    end end
                else cache.liveSource,cache.liveCursor = cache.liveSource+1,nil end
            else
                cache.liveDone=true
                A.marketEstimateRevision=(A.marketEstimateRevision or 0)+1
            end
        elseif cache.record > cache.target or not record then
            cache.finishedTarget,cache.ready=cache.target,true
            A.historyRevision = (A.historyRevision or 0) + 1
            -- Scan/name filters prepared before this index finished must
            -- get one chance to use its recovered labels.
            A.itemNameRevision = (A.itemNameRevision or 0) + 1
            if A.suite then A.suite.historyRows = nil end
            A.deValuationDirty = true
            return
        else
        local row = not record.meta.historyRolled and A.ArchiveRow(record, "market", cache.row)
        if not row then cache.indexed, cache.record, cache.row = cache.record, cache.record + 1, 1
        else
            local at = row.seen or record.meta.completedAt or record.meta.startedAt or 0
            if record.interface == interface and at >= cutoff then
                local k = A.Key(row.key); local h = cache.rows[k]
                if not h then h = {key = row.key, name = row.name, points = {}, recent = {}}; cache.rows[k] = h end
                h.name = A.SavedItemName(row.link,row.name) or h.name
                local entry={record,cache.row}
                if row.checked then
                    -- Reuse this reference's array slots for valuation inputs.
                    -- Recipe quotes never need to decompress historical rows.
                    entry[3]=at
                    if record.meta.daily then
                        entry[4]=row.dailyCompleteCount>0 and row.dailyCompleteSum/row.dailyCompleteCount or false
                        entry[5]=row.dailyStockCount>0
                        entry[6]=row.dailyCompleteCount
                        entry[7]=row.dailyDay
                    else
                        entry[4]=row.price or false
                        entry[5]=record.meta.complete==true and record.meta.fullMarket==true
                        entry[6]=record.meta.complete==false and 0 or 1
                    end
                end
                h.points[#h.points + 1]=entry
                if row.dailyPositiveAt and row.dailyPositiveAt>=cutoff and (row.dailyPositiveAt~=at or row.dailyPositivePrice~=(row.checked and row.price or row.browsePrice)) then
                    local positive=point(row,record);positive.at=row.dailyPositiveAt;positive.price=row.dailyPositivePrice
                    positive.quantity,positive.complete,positive.fullMarket=row.dailyPositiveQuantity,row.dailyPositiveComplete,row.dailyPositiveFull
                    accumulate(h,positive,record)
                end
                accumulate(h, point(row, record),record); addKey(cache.keys, row.key)
                cache.expires = math.min(cache.expires or math.huge, at + A.HISTORY_SECONDS + 1)
            end
            cache.row, cache.done = cache.row + 1, cache.done + 1
        end
        end
    end
end
local function index()
    local cache = ensure()
    -- Tiny datasets stay synchronous; a tooltip never builds a large market index.
    if cache and not cache.ready and cache.total - cache.done <= 256 then A.HistoryWork(A.WorkBudget(768, 2)) end
    return cache
end
function A.HistoryPending()
    local cache = index(); return cache and not cache.ready or false
end
-- Recent live checks are indexed before older scans. Current-price views
-- need variant identity from these checks, but never the old chart series.
function A.LivePricesPending()
    local cache=index();return cache and not cache.liveDone or false
end
function A.LiveItemKey(itemID,suffix)
    local cache=index();if not cache or not cache.liveDone then return nil,true end
    local key=cache.liveKeys[itemID..":"..(suffix or 0)]
    return key or nil,key==false
end
function A.RecentHistoryRow(token)
    local cache=index();if not cache or not cache.liveDone then return end
    local row,at
    for _,source in ipairs(cache.liveSources)do
        local h=source.history[token];local p=h and h.points and h.points[#h.points]
        if p and p.at>=time()-A.HISTORY_SECONDS and (not at or p.at>=at)then row,at=h,p.at end
    end
    return row
end
-- Read existing worker counters only; painting status must not start or
-- advance indexing, decode rows, or invalidate the lists it describes.
function A.SavedPriceLoadingText()
    local cache=A.savedMarketIndex
    local name,done,total,worker
    if cache and not cache.ready then
        name,done,total,worker='market prices',cache.index-1,cache.count,'SavedMarketWork'
    elseif A.archiveIndex and not A.archiveIndex.ready then
        cache=A.archiveIndex
        name,done,total,worker='older history',cache.done,cache.total,'HistoryWork'
        if not cache.liveDone then name='recent price checks' end
    else return end
    local failures=A.taskFailures
    if failures and failures.db==A.db and failures.scope==A.Market.scope and failures[worker] then
        return 'Saved price loading interrupted; see Settings > Runtime checks'
    end
    if name=='recent price checks' then return 'Loading recent price checks...' end
    local percent=total>0 and math.min(99,math.floor(done/total*100)) or 0
    if name=='older history' then return string.format('Latest prices ready | Older history: %d%%',percent) end
    return string.format('Loading saved %s: %d%% (%d / %d)',name,percent,math.min(done,total),total)
end
function A.HistoricalItemKey(itemID, suffix)
    local cache = index(); if not cache or not cache.ready then return nil, true end
    local k = itemID .. ":" .. (suffix or 0); local a, b = cache.keys[k], cache.liveKeys[k]
    if a == false or b == false or a and b and A.Key(a) ~= A.Key(b) then return nil, true end
    return (a or b) and A.Market.CopyKey(a or b) or nil, false
end
-- Visit the unit-price inputs prepared by HistoryWork. These session-only
-- scalars live beside the existing archive references; full charts retain the
-- original rows and daily records, without adding anything to SavedVariables.
function A.VisitPriceStats(key,cutoff,visit)
    local cache=index();if not cache or not cache.ready then return false end
    local k=A.Key(key);local h=cache.rows[k];local daily={}
    if h then for _,entry in ipairs(h.points)do
        local at=entry[3]
        if at and at>=cutoff then
            if entry[7] then
                local day=entry[7];local d=daily[day] or {at=at,sum=0,count=0};daily[day]=d
                d.at=math.max(d.at,at);d.sum=d.sum+(entry[4] or 0)*entry[6];d.count=d.count+entry[6]
                d.full=d.full or entry[5]
            else visit(at,entry[4],entry[5],entry[6]) end
        end
    end end
    for _,d in pairs(daily)do visit(d.at,d.count>0 and d.sum/d.count or nil,d.full,d.count) end
    for _,source in ipairs(cache.liveSources)do
        local live=source.history[k]
        if live then for _,p in ipairs(live.points or {})do
            if not p.dailyRolled and (p.basis or "unit")=="unit" and p.at>=cutoff then visit(p.at,p.price,false,1) end
        end end
    end
    return true
end
function A.PriceHistory(key, seconds, basis, includePartial)
    local cache = index(); if not cache or not cache.ready then return {}, true end
    local k, points = A.Key(key), {}
    local cutoff = time() - math.min(seconds or A.HISTORY_SECONDS, A.HISTORY_SECONDS)
    local function add(p)
        if p.at < cutoff or (p.basis or "unit") ~= (basis or "unit") or includePartial == false and p.complete == false then return end
        p.order = #points + 1; points[#points + 1] = p
    end
    local h = cache.rows[k]
    if h then for _, entry in ipairs(h.points) do
        -- Basis is known from the index. Empty unit-price charts must not
        -- decompress every catalogue-only row just to discover no unit quotes.
        if (entry[3]~=nil)==((basis or "unit")=="unit") then
            local r=entry[1];local row=A.ArchiveRow(r,"market",entry[2])
            add(r.meta.daily and A.DailyHistoryPoint(row,r,includePartial) or point(row,r))
        end
    end end
    for _,source in ipairs(cache.liveSources) do
        local live = source.history[k]
        if live then for _, p in ipairs(live.points or {}) do if not p.dailyRolled then add({at = p.at, price = p.price, quantity = p.quantity, basis = p.basis or "unit", commodity=p.commodity, ownerScope = source.scope, source = p.source or "Legacy history"}) end end end
    end
    local merged,daily={},{}
    for _,p in ipairs(points)do
        if p.daily then
            local old=daily[p.day]
            if old then
                local n=old.samples+p.samples
                old.price=n>0 and ((old.price or 0)*old.samples+(p.price or 0)*p.samples)/n or nil
                local baselineN=old.baselineSamples+p.baselineSamples
                old.baselinePrice=baselineN>0 and ((old.baselinePrice or 0)*old.baselineSamples+
                    (p.baselinePrice or 0)*p.baselineSamples)/baselineN or nil
                old.baselineSamples=baselineN
                local stockN=old.stockSamples+p.stockSamples
                old.quantity=stockN>0 and ((old.quantity or 0)*old.stockSamples+(p.quantity or 0)*p.stockSamples)/stockN or nil
                old.stockSamples=stockN;old.complete=old.complete and p.complete;old.fullMarket=stockN>0
                old.samples=n;old.observations=old.observations+p.observations;old.at=math.max(old.at,p.at)
            else daily[p.day]=p;merged[#merged+1]=p end
        else merged[#merged+1]=p end
    end
    points=merged
    table.sort(points, function(a, b) if a.at ~= b.at then return a.at < b.at end; return a.order < b.order end)
    return points, false
end
local function summary(cache, k)
    local base = cache.rows[k]
    local h = {recent = {}}
    if base then
        for field, value in pairs(base) do if field ~= "points" and field ~= "recent" then h[field] = value end end
        for i, p in ipairs(base.recent) do h.recent[i] = p end
    end
    for _,source in ipairs(cache.liveSources) do
    local live = source.history[k]
    if live then
        h.key, h.name = live.key, A.SavedItemName(live.link,live.name) or h.name
        for _, p in ipairs(live.points or {}) do
            if p.at >= time() - A.HISTORY_SECONDS then accumulate(h, {at = p.at, price = p.price, quantity = p.quantity, basis = p.basis or "unit", commodity=p.commodity, ownerScope = source.scope, source = p.source or "Live query"}) end
        end
    end
    end
    return h
end
function A.HistorySummary(key)
    local cache = index(); if not cache or not cache.ready then return {pending = true} end
    return summary(cache, A.Key(key))
end
function A.HistorySummaryToken(token)
    local cache=index();if not cache or not cache.ready then return {pending=true}end
    return summary(cache,token)
end
function A.ArchivedHistoryRows(defer)
    local cache = index(); if not cache or not cache.ready then return {}, true end
    local revision = A.historyRevision or 0
    if cache.overview and cache.overviewRevision == revision then return cache.overview end
    local job = A.historyOverviewJob
    if not job or job.cache ~= cache or job.revision ~= revision then
        job = {cache=cache,revision=revision,phase="archive",rows={},empty={}}
        A.historyOverviewJob = job
        if not defer then A.HistoryOverviewWork(A.WorkBudget(32,.5),true) end
    end
    return cache.overview or job.empty, A.historyOverviewJob ~= nil
end
function A.HistoryOverviewWork(budget, quiet)
    local job=A.historyOverviewJob; if not job then return end
    if job.cache~=A.archiveIndex or job.revision~=(A.historyRevision or 0) or not job.cache.ready then
        A.historyOverviewJob=nil;return
    end
    if not quiet and not (A.FrameVisible(A.suite) and A.suite.tab=="History") then return end
    local slice=A.WorkBudget(768,1.5)
    while slice() and budget() do
        A.backgroundWorked=true
        if job.phase~="sort" then
            local source=job.phase=="archive" and job.cache.rows or job.cache.liveRows
            local k=next(source,job.cursor);job.cursor=k
            if not k then
                if job.phase=="archive" then job.phase="live"
                else job.phase,job.width,job.left,job.buffer="sort",1,1,{} end
            elseif job.phase=="archive" or not job.cache.rows[k] then
                local h=summary(job.cache,k)
                if h.last then job.rows[#job.rows+1]={key=h.key,name=h.name,points=h.recent,price=h.last.price,
                    starting=h.last.basis=="starting",quantity=h.last.quantity or 0,seen=h.last.at,low=h.low,high=h.high} end
            end
        else
            local n=#job.rows
            if job.width>=n then
                job.cache.overview,job.cache.overviewRevision=job.rows,job.revision
                A.historyOverviewJob=nil
                if A.suite then A.suite.historyRows=nil end
                if not quiet and A.FrameVisible(A.suite) and A.suite.tab=="History" then A.RefreshSuite() end
                return
            end
            -- Merge incrementally; opening History never sorts the entire
            -- market in a single click handler. Keep six quotes per variant.
            for _=1,8 do
                if job.left>n then
                    job.rows,job.buffer=job.buffer,job.rows;job.width,job.left=job.width*2,1;break
                end
                if not job.write then
                    job.mid=math.min(n,job.left+job.width-1);job.finish=math.min(n,job.left+2*job.width-1)
                    job.a,job.b,job.write=job.left,job.mid+1,job.left
                end
                if job.b>job.finish or job.a<=job.mid and job.rows[job.a].seen>=job.rows[job.b].seen then
                    job.buffer[job.write]=job.rows[job.a];job.a=job.a+1
                else job.buffer[job.write]=job.rows[job.b];job.b=job.b+1 end
                job.write=job.write+1
                if job.write>job.finish then job.left,job.write=job.left+2*job.width,nil end
            end
        end
    end
end
