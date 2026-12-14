local _, A = ...
A.HISTORY_SECONDS = 90 * 24 * 60 * 60
local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}; for k, v in pairs(value) do result[k] = copy(v) end
    return result
end
local function validScope(scope)
    scope = scope or A.Market.scope
    return type(scope)=="string" and (not scope:find("?",1,true) or A.db and A.db.marketAliases and A.db.marketAliases[scope]) and scope
end
local function recordByID(archive, id)
    if not archive or not id then return end
    for i = #archive.scans, 1, -1 do
        if archive.scans[i].id == id then return archive.scans[i], i end
    end
end
function A.PrunePriceHistory(force)
    if not A.db then return end
    local stamp = time()
    if not force and A.lastHistoryPrune and stamp - A.lastHistoryPrune < 3600 then return end
    A.lastHistoryPrune = stamp
    local cutoff, changed = stamp - A.HISTORY_SECONDS, false
    if A.PruneDEItems then A.PruneDEItems(cutoff) end
    if A.PruneItemNames then A.PruneItemNames(cutoff) end
    if A.PruneFeatureHistory then A.PruneFeatureHistory(cutoff) end
    for scope, archive in pairs(A.db.scanArchive or {}) do
        local kept, ids, highest = {}, {}, (archive.nextID or 1) - 1
        for _, record in ipairs(archive.scans) do
            highest = math.max(highest, record.id)
            local live = A.Market.scope == scope and A.Scanner.run and A.Scanner.run.archiveID == record.id
            if live or (record.meta.completedAt or record.meta.startedAt or 0) >= cutoff then
                kept[#kept + 1] = record; ids[record.id] = true
            else changed = true end
        end
        archive.nextID = highest + 1
        if #kept ~= #archive.scans then archive.scans = kept end
        local latest = A.db.scans and A.db.scans[scope]
        if latest and latest.schema == 2 and not latest.sharedMarket and not ids[latest.archiveID] then A.db.scans[scope] = nil end
    end
    -- Also expire legacy snapshots before migration and observations from every
    -- character scope, including characters that have not logged in recently.
    for scope, saved in pairs(A.db.scans or {}) do
        if saved.schema == 1 and saved.meta and (saved.meta.completedAt or saved.meta.startedAt or 0) < cutoff then
            A.db.scans[scope] = nil; changed = true
        end
    end
    for _, history in pairs(A.db.history or {}) do
        for k, h in pairs(history) do
            local count, points = 0, h.points or {}
            for i = 1, #points do
                if (points[i].at or 0) >= cutoff then count = count + 1; points[count] = points[i] else changed = true end
            end
            for i = #points, count + 1, -1 do points[i] = nil end
            if count == 0 then history[k] = nil
            else local p = points[count]; h.price, h.quantity, h.seen = p.price, p.quantity, p.at end
        end
    end
    if changed then
        A.archiveIndex = nil
        A.archiveRevision = (A.archiveRevision or 0) + 1
        if A.suite then A.suite.historyRows = nil end
    end
    A.RequestStorageCleanup()
    A.RequestHistoryRetention()
end
function A.InitScanArchive(requestedScope)
    local scope = validScope(requestedScope)
    if not scope then return end
    A.PrunePriceHistory()
    A.db.scanArchive = A.db.scanArchive or {}
    local archive = A.db.scanArchive[scope]
    if not archive then archive = {schema = 1, scans = {}, nextID = 1}; A.db.scanArchive[scope] = archive end
    if not archive.nextID then
        local highest = 0; for _, record in ipairs(archive.scans) do highest = math.max(highest, record.id) end
        archive.nextID = highest + 1
    end
    -- Migrate the one snapshot retained by older versions, exactly once.
    if not archive.migrated then
        local old = A.db.scans and A.db.scans[scope]
        if old and old.schema == 1 and old.meta and old.meta.complete then
            local record = copy(old)
            record.id = archive.nextID; archive.nextID = record.id + 1
            record.meta.status = "Complete"
            archive.scans[#archive.scans + 1] = record
            A.db.scans[scope] = {schema = 2, archiveID = record.id, interface = record.interface}
        end
        archive.migrated = true
    end
    -- A running record surviving a reload is an interrupted scan, never a
    -- completed snapshot. Do not change the current live run during re-init.
    A.recoveredArchives = A.recoveredArchives or setmetatable({}, {__mode = "k"})
    if not A.recoveredArchives[archive] then
        for _, record in ipairs(archive.scans) do
            record.ownerScope = scope
            if record.meta.status == "Running" and not (scope == A.Market.scope and A.Scanner.run and A.Scanner.run.archiveID == record.id) then
                record.meta.status, record.meta.complete = "Interrupted", false
                record.meta.reason = "Session ended before scan completion"
                record.meta.completedAt = record.meta.completedAt or record.meta.startedAt
            end
            if A.ArchiveCount(record, "market") + A.ArchiveCount(record, "offers") > 256 then A.QueueStorage(record) end
        end
        A.recoveredArchives[archive] = true
    end
    return archive
end
function A.BeginScanArchive(run)
    local archive = A.InitScanArchive()
    if not archive then return end
    run.archiveID = archive.nextID; archive.nextID = run.archiveID + 1
    archive.scans[#archive.scans + 1] = {id = run.archiveID, ownerScope = A.Market.scope, interface = select(4, GetBuildInfo()),
        meta = {startedAt = run.startedAt, complete = false, status = "Running", method = run.method,
            fullMarket = run.fullMarket}, market = run.catalogue, offers = run.offers, prices = run.prices}
    A.archiveRevision = (A.archiveRevision or 0) + 1
end
local function archiveSnapshot()
    local scope = validScope()
    if not scope or not A.snapshot or A.snapshot.restored and A.snapshot.ownerScope and A.snapshot.ownerScope ~= scope then return end
    local archive = A.InitScanArchive()
    local id = A.snapshot.archiveID
    local existing, index = recordByID(archive, id)
    if existing and existing.meta.status ~= "Running" then
        return existing, scope
    end
    if (A.snapshot.completedAt or A.snapshot.startedAt or 0) < time() - A.HISTORY_SECONDS then return end
    if not id then
        id = archive.nextID; archive.nextID = id + 1
        A.snapshot.archiveID = id
    end
    local meta = copy(A.snapshot)
    meta.status = meta.complete and "Complete" or "Partial"
    -- A live scan already owns its archived tables. Freeze that ownership instead
    -- of deep-copying the whole market in the completion event. Large records
    -- are encoded and verified incrementally; manual snapshots still copy.
    local owned = existing and existing.market == A.marketSnapshot and existing.offers == A.offers
    local record = {id = id, ownerScope = scope, interface = select(4, GetBuildInfo()), meta = meta,
        market = owned and A.marketSnapshot or copy(A.marketSnapshot or {}),
        offers = owned and A.offers or copy(A.offers or {}), prices = copy(A.prices or {})}
    archive.scans[index or #archive.scans + 1] = record
    A.archiveRevision = (A.archiveRevision or 0) + 1
    if A.ArchiveCount(record, "market") + A.ArchiveCount(record, "offers") > 256 then A.QueueStorage(record) end
    return record, scope
end
function A.SaveScan()
    if A.snapshot and A.snapshot.preview then return end
    local record, scope = archiveSnapshot()
    if not record or not record.meta.complete or not record.meta.fullMarket then return end
    A.db.scans = A.db.scans or {}
    -- A pointer avoids serializing the last complete scan twice.
    A.db.scans[scope] = {schema = 2, archiveID = record.id, interface = record.interface}
    A.RequestHistoryRetention()
end
local function loadRecord(saved, force, disenchant)
    if A.Scanner:Busy() or A.Market:Busy() or A.Market.pending then return false end
    if type(saved) ~= "table" or not saved.meta
        or saved.interface ~= select(4, GetBuildInfo()) then return false end
    A.dePreviewJob = nil
    A.offers, A.prices, A.marketSnapshot, A.rows = {}, copy(saved.prices or {}), {}, {}
    A.snapshot = copy(saved.meta)
    A.snapshot.archiveID = saved.id or A.snapshot.archiveID
    A.snapshot.restored = true
    A.snapshot.ownerScope = saved.ownerScope or A.Market.scope
    A.status = (A.snapshot.complete and "Complete" or "Partial") .. " archived scan loaded. Refresh live listings before buying."
    local cache=A.loadedScanCache
    if not force and cache and cache.record==saved and cache.meta==saved.meta and cache.scope==A.Market.scope
        and cache.marketCount==A.ArchiveCount(saved,"market") and cache.offerCount==A.ArchiveCount(saved,"offers") then
        A.marketSnapshot,A.offers,A.loadJob=cache.market,cache.offers,nil
        if disenchant then A.Rebuild() else A.RequestDERebuild() end;return true
    end
    A.loadJob = {disenchant=disenchant, visibleOnly=A.DEVisible(), record = saved, snapshot = A.snapshot, section = "market", index = 1, scope = A.Market.scope,
        total = A.ArchiveCount(saved, "market") + A.ArchiveCount(saved, "offers"), done = 0, market = {}, offers = {}}
    A.LoadWork(A.WorkBudget(256, 2))
    return true
end
function A.LoadWork(budget)
    local job = A.loadJob; if not job then return end
    if job.snapshot ~= A.snapshot or job.scope ~= A.Market.scope or A.Scanner:Busy() then A.loadJob = nil; return end
    while budget() do
        A.backgroundWorked = true
        local row = A.ArchiveRow(job.record, job.section, job.index)
        if row then
            local destination = job[job.section]
            destination[job.index] = copy(row); job.index, job.done = job.index + 1, job.done + 1
        elseif job.section == "market" then job.section, job.index = "offers", 1
        else
            A.marketSnapshot, A.offers = job.market, job.offers
            A.loadedScanCache={record=job.record,meta=job.record.meta,scope=job.scope,market=job.market,offers=job.offers,
                marketCount=#job.market,offerCount=#job.offers}
            A.linkKeyIndex, A.snapshotFilterCache, A.loadJob = nil, nil, nil
            if job.disenchant and not job.visibleOnly then A.Rebuild() else A.RequestDERebuild() end; return
        end
    end
end
function A.LoadScan()
    local current=A.Market.scope
    local saved,latest
    local function consider(scope)
        local archive=A.InitScanArchive(scope)
        local pointer=A.db.scans and A.db.scans[scope]
        local record
        if pointer and pointer.schema==2 then
            if pointer.sharedMarket and pointer.interface==select(4,GetBuildInfo()) then
                local shared=A.SharedArchive()
                for i=#shared.scans,1,-1 do
                    local r=shared.scans[i]
                    if r.interface==pointer.interface and r.meta.fullMarket and r.meta.complete and r.meta.status~="Running" then record=r;break end
                end
            elseif pointer.archiveID then record=recordByID(archive,pointer.archiveID) end
        end
        if record and record.interface==select(4,GetBuildInfo()) and record.meta and record.meta.complete then
            local stamp=record.meta.completedAt or record.meta.startedAt or 0
            if not saved or stamp>latest then saved,latest=record,stamp end
        end
    end
    consider(current)
    for scope,owner in pairs(A.db.marketAliases or {}) do if owner==current then consider(scope) end end
    if not saved then return false end
    return loadRecord(saved,true)
end

-- Market navigation and profession refreshes use the newest compatible market
-- catalogue, independently of whichever DE/archive view is currently loaded.
function A.LatestMarketRecord()
    local archive = A.SharedArchive()
    local cutoff = time() - A.HISTORY_SECONDS
    for i = #(archive and archive.scans or {}), 1, -1 do
        local record = archive.scans[i]
        if record.interface==select(4,GetBuildInfo()) and record.meta.fullMarket and record.meta.status ~= "Running"
            and (record.meta.completedAt or record.meta.startedAt or 0) >= cutoff
            and (record.meta.complete or A.ArchiveCount(record,"market") > 0) then return record end
    end
end

function A.UseLatestMarketScan(force)
    if A.Scanner:Busy() or A.Market:Busy() or A.Market.pending then return false end
    if not force and A.snapshot and A.snapshot.explicitArchive
        and (A.snapshot.completedAt or A.snapshot.startedAt or 0)>=time()-A.HISTORY_SECONDS then return true end
    local record = A.LatestMarketRecord()
    if not record then return false end
    if not force and A.snapshot and not A.snapshot.preview and A.snapshot.archiveID == record.id
        and (A.snapshot.ownerScope or A.Market.scope) == (record.ownerScope or A.Market.scope) then return true end
    return loadRecord(record,force)
end
function A.LoadArchivedScan(id)
    local archive = A.SharedArchive()
    local record
    for _,candidate in ipairs(archive and archive.scans or {}) do if A.ScanIdentity(candidate) == id then record = candidate; break end end
    if not record or record.meta.daily or record.meta.status == "Running" then return false end
    local loaded = record.meta.gearSummary and A.BuildDEPreview(true,record) or loadRecord(record,true)
    if loaded then A.snapshot.explicitArchive = true end
    return loaded
end

-- Focused gear catalogues must never replace the full-market pointer used by
-- Scan/crafting, but DE should keep using them until a newer market scan exists.
function A.LatestDECatalogue()
    local archive=A.SharedArchive()
    local cutoff=time()-A.HISTORY_SECONDS
    for i=#(archive and archive.scans or {}),1,-1 do
        local record=archive.scans[i]
        if record.interface==select(4,GetBuildInfo()) and (record.meta.fullMarket or record.meta.gearSummary)
            and record.meta.status~="Running" and (record.meta.completedAt or record.meta.startedAt or 0)>=cutoff
            and (record.meta.complete or A.ArchiveCount(record,"market")>0) then return record end
    end
end

function A.UseLatestDEScan(force)
    if A.Scanner:Busy() or A.Market:Busy() or A.Market.pending then return false end
    local cutoff, interface = time() - A.HISTORY_SECONDS, select(4, GetBuildInfo())
    if not force and A.snapshot and A.snapshot.explicitArchive
        and (A.snapshot.completedAt or A.snapshot.startedAt or 0) >= cutoff then A.Rebuild(); return true end
    local archive, latest, fallback = A.SharedArchive()
    local function newer(a, b)
        local at, bt = a.meta.completedAt or a.meta.startedAt or 0, b and (b.meta.completedAt or b.meta.startedAt or 0) or 0
        return not b or at > bt or (at == bt and a.id > b.id)
    end
    for _, record in ipairs(archive and archive.scans or {}) do
        if not record.meta.daily and record.interface == interface and record.meta.status ~= "Running"
            and (record.meta.completedAt or record.meta.startedAt or 0) >= cutoff then
            local data = A.ArchiveCount(record, "offers") > 0 and next(record.prices or {}) ~= nil
            if (record.meta.complete and record.meta.method ~= "summary" or data
                or record.meta.gearSummary and A.ArchiveCount(record,"market")>0) and newer(record, latest) then latest = record end
            if (A.ArchiveCount(record, "market") > 0 or A.ArchiveCount(record, "offers") > 0) and newer(record, fallback) then fallback = record end
        end
    end
    local market = A.LatestMarketRecord()
    if market and market.meta.method == "summary" and (not latest or newer(market,latest)) then
        return A.BuildDEPreview(force)
    end
    latest = latest or fallback
    if latest and (latest.meta.method == "summary" or latest.meta.gearSummary) then return A.BuildDEPreview(force) end
    if latest then
        if A.snapshot and A.snapshot.archiveID == latest.id and (A.snapshot.ownerScope or A.Market.scope) == (latest.ownerScope or A.Market.scope) and not force then
            A.Rebuild()
            return true
        end
        local loaded=loadRecord(latest,force,true)
        return loaded
    end
    if A.snapshot and (A.snapshot.completedAt or A.snapshot.startedAt or 0) >= cutoff then A.Rebuild(); return true end
    A.offers, A.prices, A.marketSnapshot, A.snapshot = {}, {}, {}, nil
    A.Rebuild()
    A.status = "No saved market data yet. Update prices once to collect it; future DE lists reuse saved data."
    return false
end
function A.ScanLog()
    local archive = A.SharedArchive()
    local rows = {}
    for i = #(archive and archive.scans or {}), 1, -1 do if not archive.scans[i].meta.daily then rows[#rows + 1] = archive.scans[i] end end
    return rows
end
-- Input is already time-sorted and filtered to one price basis. Daily archive
-- rows carry the number of priced observations used to calculate their mean.
function A.AddChartPrice(buckets, point, interval)
    if point.daily and interval<86400 then return end
    local start=math.floor(point.at/interval)*interval
    local b=buckets[#buckets]
    if not b or b.at~=start then
        b={at=start,interval=interval,samples=0,sum=0}
        buckets[#buckets+1]=b
    end
    local price=point.price
    if type(price)=="number" and price>0 and price<math.huge then
        local weight=point.samples or 1
        if weight>0 then
            b.sum=b.sum+price*weight
            b.samples=b.samples+weight
            b.price=b.sum/b.samples
            if point.complete==false then b.complete=false end
        end
    else
        -- Keep the average visible, but do not draw a continuous price line
        -- through a period with a recorded no-offer observation.
        b.gap=true
    end
end
function A.ChartPrices(points,interval)
    local buckets={}
    for _,point in ipairs(points)do A.AddChartPrice(buckets,point,interval) end
    return buckets
end
-- Keep extrema while limiting rendering work for stock observations.
function A.ChartSample(points, limit)
    if #points <= limit then return points end
    local buckets, selected = math.max(1, math.floor(limit / 5)), {}
    for b = 1, buckets do
        local first = math.floor((b - 1) * #points / buckets) + 1
        local last = math.floor(b * #points / buckets)
        local lo, hi, gap = first, first, nil
        for i = first, last do
            if (points[i].price or math.huge) < (points[lo].price or math.huge) then lo = i end
            if (points[i].price or -1) > (points[hi].price or -1) then hi = i end
            if not points[i].price then gap = i end
        end
        selected[first], selected[last], selected[lo], selected[hi] = true, true, true, true
        if gap then selected[gap] = true end
    end
    local result = {}; for i, p in ipairs(points) do if selected[i] then result[#result + 1] = p end end
    return result
end
function A.FilterSnapshot(text, orderedLater)
    text = (text or ""):lower():match("^%s*(.-)%s*$")
    local source = A.marketSnapshot
    orderedLater=orderedLater==true
    local cached = A.snapshotFilterCache
    if cached and cached.source == source and cached.text == text and cached.count == #(source or {})
        and cached.names == (A.itemNameRevision or 0) and cached.archive == (A.archiveRevision or 0)
        and cached.orderedLater==orderedLater then return cached.rows end
    local rows = {}
    for _, row in ipairs(source or {}) do
        local name = A.CachedItemName(row.key, row.link, row.name)
        if name then row.name = name else A.QueueItemName(row) end
        if text == "" or tostring(row.key.itemID) == text or (row.name or ""):lower():find(text, 1, true) then
            rows[#rows + 1] = row
        end
    end
    if not orderedLater then table.sort(rows, function(a, b)
        if a.name ~= b.name then return (a.name or "~") < (b.name or "~") end
        return A.Key(a.key) < A.Key(b.key)
    end) end
    A.snapshotFilterCache = {source = source, text = text, count = #(source or {}), names = A.itemNameRevision or 0,
        archive = A.archiveRevision or 0, rows = rows, orderedLater=orderedLater}
    return rows
end

-- Scan UI uses a bounded view of the loaded snapshot. Metadata may arrive
-- throughout preparation; finish the current pass before scheduling a refresh.
local function scanOrder()
    local order=A.FeatureState().sorts.Scan
    return order and order.field or "defaultName",order and order.descending==true or false
end
local function sameScanView(view,text,field,descending,allowOldPrices)
    return view and view.source==A.marketSnapshot and view.scope==A.Market.scope and view.count==#(A.marketSnapshot or {})
        and view.text==text and view.field==field and view.descending==descending and view.archive==(A.archiveRevision or 0)
        and (view.explicit==true)==(A.snapshot and A.snapshot.explicitArchive==true or false)
        and (allowOldPrices or view.explicit or view.prices==A.PriceRevision())
end
function A.ScanViewRows(text,defer)
    text=(text or ""):lower():match("^%s*(.-)%s*$")
    local field,descending=scanOrder()
    local cache=A.scanViewCache
    local same=sameScanView(cache,text,field,descending)
    local compatible=sameScanView(cache,text,field,descending,true)
    if same and (cache.names==(A.itemNameRevision or 0) or GetTime()<(cache.refreshAt or 0)) then
        if not sameScanView(A.scanViewJob,text,field,descending) then A.scanViewJob=nil end
        return cache.rows,false
    end
    if not sameScanView(A.scanViewJob,text,field,descending) then
        A.scanViewJob={source=A.marketSnapshot or {},scope=A.Market.scope,count=#(A.marketSnapshot or {}),index=1,
            text=text,field=field,descending=descending,archive=A.archiveRevision or 0,
            quoteSource=A.LatestMarketRecord(),explicit=A.snapshot and A.snapshot.explicitArchive,prices=A.PriceRevision(),
            names=A.itemNameRevision or 0,observedNames=A.itemNameRevision or 0,phase="filter",rows={},values={},keys={},background=compatible}
        if not defer and A.scanViewJob.count<=256 then A.ScanViewWork(A.WorkBudget(768,2),true) end
    end
    if not A.scanViewJob then return A.scanViewCache.rows,false end
    return compatible and cache.rows or {},not compatible
end
local function scanBefore(job,a,b)
    local av,bv=job.values[a],job.values[b]
    if av==nil then return false end
    if bv==nil then return true end
    if av==bv then return job.keys[a]<job.keys[b] end
    if job.descending then return av>bv end
    return av<bv
end
function A.ScanViewWork(budget,quiet)
    local job=A.scanViewJob;if not job then return end
    local field,descending=scanOrder()
    if not sameScanView(job,job.text,field,descending) then A.scanViewJob=nil;return end
    if not quiet and (not A.FrameVisible(A.suite) or A.suite.tab~="Scan") then return end
    if job.observedNames~=(A.itemNameRevision or 0) then job.dirtyNames=true;job.observedNames=A.itemNameRevision or 0 end
    while budget() do
        A.backgroundWorked=true
        if job.phase=="filter" then
            local row=job.source[job.index]
            if row then
                local name=A.CachedItemName(row.key,row.link,row.name)
                if name then row.name=name else A.QueueItemName(row) end
                if job.text=="" or tostring(row.key.itemID)==job.text or (row.name or ""):lower():find(job.text,1,true) then
                    row=A.RefreshedMarketRow(row,job.quoteSource,job.explicit)
                    job.rows[#job.rows+1]=row
                    job.values[row]=job.field=="defaultName" and (row.name or "~") or A.TableSortValue(row,job.field)
                    job.keys[row]=A.Key(row.key)
                end
                job.index=job.index+1;job.observedNames=A.itemNameRevision or 0
            else job.phase,job.width,job.left,job.buffer="sort",1,1,{} end
        else
            local n=#job.rows
            if job.width>=n then
                A.scanViewCache={source=job.source,scope=job.scope,count=job.count,text=job.text,field=job.field,
                    descending=job.descending,archive=job.archive,rows=job.rows,prices=job.prices,explicit=job.explicit,
                    names=job.dirtyNames and job.names or (A.itemNameRevision or 0),refreshAt=GetTime()+.5}
                A.scanViewJob=nil
                if not quiet and A.FrameVisible(A.suite) and A.suite.tab=="Scan" then A.RefreshSuite() end
                return
            end
            -- Eight constant-time merge steps per budget check. No full-list
            -- table.sort, metadata requests, or allocations in the comparator.
            for _=1,8 do
                if job.left>n then
                    job.rows,job.buffer=job.buffer,job.rows;job.width,job.left=job.width*2,1
                    break
                end
                if not job.write then
                    job.mid=math.min(n,job.left+job.width-1);job.finish=math.min(n,job.left+2*job.width-1)
                    job.a,job.b,job.write=job.left,job.mid+1,job.left
                end
                if job.b>job.finish or job.a<=job.mid and not scanBefore(job,job.rows[job.b],job.rows[job.a]) then
                    job.buffer[job.write]=job.rows[job.a];job.a=job.a+1
                else job.buffer[job.write]=job.rows[job.b];job.b=job.b+1 end
                job.write=job.write+1
                if job.write>job.finish then job.left,job.write=job.left+2*job.width,nil end
            end
        end
    end
end
