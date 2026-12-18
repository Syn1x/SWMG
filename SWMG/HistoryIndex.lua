local _, A = ...
local function addKey(keys, key)
    local k = key.itemID .. ":" .. (key.itemSuffix or 0); local old = keys[k]
    if old == nil then keys[k] = key elseif old ~= false and old ~= key and A.Key(old) ~= A.Key(key) then keys[k] = false end
end
local function point(row, record)
    local complete,full=record.meta.complete,record.meta.fullMarket
    if record.meta.daily then complete,full=row.dailyLastComplete,row.dailyLastFull end
    return {at = row.seen or record.meta.completedAt or record.meta.startedAt or 0,
        price = row.checked and row.price or (not row.checked and row.browsePrice or nil),
        quantity = row.quantity, basis = row.checked and "unit" or "starting",
        source = row.dailyLastLive and "Live query" or row.bulk and "Bulk snapshot" or (row.checked and "Detailed scan" or "Catalogue"),
        scanID = row.dailyLastRecordID or record.id, recordAt = row.dailyLastRecordAt or record.meta.completedAt or record.meta.startedAt,
        live = row.dailyLastLive, ownerScope = record.ownerScope, complete = complete, fullMarket = full,
        status = record.meta.status, method = record.meta.method, interface = record.interface}
end
-- A newly created daily record can sit after an individual scan in archive
-- order. Resolve ties using the original observation, not the rollup's new ID.
local function asRecent(p, old)
    if not old or p.at ~= old.at then return not old or p.at > old.at end
    if not p.scanID then return true end
    if not old.scanID then return false end
    if (p.live == true) ~= (old.live == true) then return p.live == true end
    local a, b = p.recordAt or p.at, old.recordAt or old.at
    if a ~= b then return a > b end
    if p.ownerScope ~= old.ownerScope then return (p.ownerScope or "") >= (old.ownerScope or "") end
    return p.scanID >= old.scanID
end
local function accumulate(h, p, record)
    if asRecent(p, h.last) then h.last,h.lastRecord = p,record end
    local basis = p.basis or "unit"
    if basis == "unit" then
        if asRecent(p, h.latestUnit) then h.latestUnit = p end
        local recent = h.recent; local index = #recent + 1
        while index > 1 and not asRecent(p, recent[index - 1]) do index = index - 1 end
        if #recent < 6 or index > 1 then
            table.insert(recent, index, p); if #recent > 6 then table.remove(recent, 1) end
        end
        if type(p.price) == "number" and p.price > 0 then
            h.low, h.high = math.min(h.low or p.price, p.price), math.max(h.high or p.price, p.price)
        end
    end
    if type(p.price) == "number" and p.price > 0 and asRecent(p, h[basis]) then h[basis] = p end
end
local function recordObservation(h,row,record,rowIndex,at,cutoff)
    -- Older scans can repeat a price across a page boundary. Keep the
    -- last stock count for that price in that scan, even if it changed.
    local last=h.last
    if h.lastRecord==record and record.meta.method=="summary" and not row.checked
        and last.basis=="starting" and last.at==at and last.price==row.browsePrice
        and type(last.quantity)=="number" and type(row.quantity)=="number" then
        local previous=h.points[#h.points]
        previous[2],last.quantity=rowIndex,row.quantity
        return previous
    end
    local entry={record,rowIndex}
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
        positive.recordAt,positive.scanID,positive.live=row.dailyPositiveRecordAt or positive.at,row.dailyPositiveRecordID or 0,row.dailyPositiveLive
        accumulate(h,positive,record)
    end
    accumulate(h, point(row, record),record)
    return entry
end
local function ensure()
    local archive = A.SharedArchive(); if not archive then return end
    local cache = A.archiveIndex
    -- A new completed scan on a shared market replaces the merged array. Keep
    -- the indexed prefix only if every already-read record is still identical.
    if cache and cache.archive~=archive and cache.db==A.db and cache.scope==A.Market.scope and cache.interface==select(4,GetBuildInfo()) then
        local last=cache.row>1 and cache.record or cache.record-1
        local same=last<=#archive.scans
        for i=1,last do if cache.scans[i]~=archive.scans[i] then same=false;break end end
        if same then cache.archive,cache.scans,cache.target,cache.focus=archive,archive.scans,nil,nil end
    end
    if not cache or cache.archive ~= archive or cache.scans ~= archive.scans or cache.expires and cache.expires <= time() then
        cache = {archive = archive, scans = archive.scans, rows = {}, keys = {}, searchNames = {}, db=A.db,scope=A.Market.scope,interface=select(4,GetBuildInfo()), record = 1, row = 1, indexed = 0, total = 0, done = 0}
        A.archiveIndex = cache
    end
    if cache.target == nil or cache.revision ~= A.archiveRevision then
        cache.quotes,cache.materialPoints=nil,nil
        cache.revision, cache.target, cache.total = A.archiveRevision, 0, 0
        for i, record in ipairs(archive.scans) do
            if record.meta.status == "Running" then break end
            cache.target = i
            if not record.meta.historyRolled then cache.total = cache.total + A.ArchiveCount(record, "market") end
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
            cache.finishedTarget,cache.ready,cache.focus,cache.quotes=cache.target,true,nil,nil
            A.PublishHistoryNames(cache.searchNames)
            A.historyRevision = (A.historyRevision or 0) + 1
            -- Scan/name filters prepared before this index finished must
            -- get one chance to use its recovered labels.
            A.itemNameRevision = (A.itemNameRevision or 0) + 1
            if A.suite then A.suite.historyRows = nil end
            A.deValuationDirty = true
            return
        else
        -- The latest catalogue worker has already decoded these immutable rows.
        local market = A.savedMarketIndex
        local row = not record.meta.historyRolled and
            ((market and market.source == record and market.rows[cache.row]) or A.ArchiveRow(record, "market", cache.row))
        if not row then
            if cache.locator and not record.itemLocator then A.PublishHistoryLocator(record,cache.locator) end
            cache.locator=nil
            cache.indexed, cache.record, cache.row = cache.record, cache.record + 1, 1
        else
            if not record.itemLocator and A.ArchiveCount(record,"market")>8 then
                cache.locator=A.AppendHistoryLocator(cache.locator,row.key)
            end
            local at = row.seen or record.meta.completedAt or record.meta.startedAt or 0
            if record.interface == interface and at >= cutoff then
                local k = A.Key(row.key); local h = cache.rows[k]
                if not h then h = {key = row.key, name = row.name, points = {}, recent = {}}; cache.rows[k] = h end
                h.name = A.SavedItemName(row.link,row.name) or h.name or A.CachedItemName(row.key)
                recordObservation(h,row,record,cache.row,at,cutoff)
                local label=h.name or false
                if cache.searchNames[k]~=label then
                    cache.searchNames[k]=label
                    local shopping=A.Market
                    local search=shopping.view=="savedCatalogue" and (shopping.savedBrowse or shopping.savedBrowseDeferred)
                    if search then A.DiscoverShoppingHistory(search,k,row,h.name) end
                end
                addKey(cache.keys, row.key)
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
-- Shared, session-only results for requested prices. Catalogue hits stay on
-- the normal fast path. Missing inputs share one job even across several tabs.
local function quoteState(cache)
    local s=cache.quotes
    if not s or s.target~=cache.target or s.revision~=cache.revision then
        s={target=cache.target,revision=cache.revision,requests={},first=1,last=0,exact={},bases={},queued={}}
        cache.quotes=s
    end
    return s
end
function A.RequestItemHistory(key,base)
    local cache=A.archiveIndex
    if not cache or cache.ready or not key then return end
    local s=quoteState(cache)
    local token=base and (key.itemID..":"..(key.itemSuffix or 0)) or A.Key(key)
    if (base and s.bases[token] or not base and s.exact[token]~=nil) or s.queued[token] then return end
    local job={key=key,token=token,base=base,record=1}
    s.queued[token]=true;s.last=s.last+1;s.requests[s.last]=job
end
-- A v1 packed locator only knows exact item keys. The shared metadata pool is
-- a superset of their possible variants; the locator verifies actual membership.
local function poolVariants(s,budget)
    local pool=A.db.archivePool
    local index=s.pool
    if not index then index={cursor=1,keys={}};s.pool=index end
    while index.cursor<(pool.nextID or 1) and budget() do
        local key=pool.values[index.cursor];index.cursor=index.cursor+1
        if type(key)=="table" and type(key.itemID)=="number" then
            local token=key.itemID..":"..(key.itemSuffix or 0)
            local group=index.keys[token] or {};index.keys[token]=group;group[A.Key(key)]=key
        end
    end
    if index.cursor>=(pool.nextID or 1) then return index.keys end
end
local function lookupRecord(s,job,r,budget,visit)
    local function locate(key,token)
        local supported,more=A.LocateHistoryRows(r,key,token,visit,job.block,4)
        job.block=more
        return supported,not more
    end
    if not job.base or not r.itemLocator or r.itemLocator.byBase or A.ArchiveCount(r,"market")<=8 then
        local supported,done=locate(job.key,not job.base and job.token or nil)
        if supported then return done end
    end
    local p=r.packed
    if job.base and r.itemLocator and not r.itemLocator.byBase and p and (p.schema==2 or p.schema==3) then
        local keys=poolVariants(s,budget)
        if not keys then return false end
        local group=keys[job.token]
        if not group then return true end
        while budget() do
            local token,key=next(group,job.variant)
            if not key then return true end
            local supported,done=locate(key,token)
            if not supported then break end
            if not done then return false end
            job.variant=token
        end
        if not budget() then return false end
    end
    -- Older, unindexed saves need only the item-key column to build their
    -- permanent locator. Yield between rows and publish complete records only.
    local builder=s.builder
    local count=A.ArchiveCount(r,"market")
    while (not builder or builder.count<count) and budget() do
        builder=A.AppendHistoryLocator(builder,A.ArchiveMarketKey(r,(builder and builder.count or 0)+1))
    end
    s.builder=builder
    if builder and builder.count==count then
        A.PublishHistoryLocator(r,builder);s.builder=nil
        local _,done=locate(job.key,not job.base and job.token or nil)
        return done
    end
    return false
end
function A.HistoryQuoteWork(frameBudget)
    local slice=A.WorkBudget(256,.8)
    local function budget() return slice() and frameBudget() end
    local cache=A.archiveIndex
    local s=cache and cache.quotes
    if not s or cache.ready or s.target~=cache.target or s.revision~=cache.revision then return end
    local cutoff=time()-A.HISTORY_SECONDS
    -- Publish between active valuation passes. Every list observes the same
    -- revision without repeatedly restarting a partially evaluated catalogue.
    local function publish()
        if not s.dirty or s.first<=s.last and GetTime()<(s.nextPublish or 0) then return end
        if A.craftCatalogueJob and A.CraftCatalogueVisible() or A.Profession.craftDEJob and A.CraftDEVisible()
            or A.deJob and A.DEVisible() or A.Profession.writJob and A.WritsVisible()
            or A.Profession.crateJob and A.CratesVisible() or A.Profession.firstAidJob and A.FirstAidVisible() then return end
        if A.FrameVisible(A.suite) then
            local tab=A.suite.tab
            if tab=="Deals" and (A.DealMode()=="Vendor bargains" and A.vendorBargainJob or A.dealJob)
                or tab=="VendorFlips" and A.vendorFlipJob or tab=="Home" and A.homeJob then return end
        end
        s.dirty=nil;s.nextPublish=GetTime()+1
        A.marketEstimateRevision=(A.marketEstimateRevision or 0)+1
        A.deValuationDirty=true
    end
    publish()
    while s.first<=s.last and budget() do
        A.backgroundWorked=true;s.progress=(s.progress or 0)+1
        local job=s.requests[s.first];local r=cache.scans[job.record]
        if job.record>s.target or job.ambiguous then
            if job.base then s.bases[job.token]={key=job.h and job.h.key,ambiguous=job.ambiguous} end
            if not job.ambiguous then s.exact[job.exact or A.Key(job.key)]=job.h or false end
            s.queued[job.token]=nil;s.requests[s.first]=nil;s.first=s.first+1;s.dirty=true
        elseif r.meta.historyRolled or r.interface~=cache.interface then job.record=job.record+1
        else
            local function visit(row,pos)
                local at=row.seen or r.meta.completedAt or r.meta.startedAt or 0
                if at<cutoff or job.ambiguous then return end
                local token=A.Key(row.key)
                if job.exact and job.exact~=token then job.ambiguous=true;return end
                if not job.h then job.exact=token;job.h={key=row.key,points={},recent={}} end
                recordObservation(job.h,row,r,pos,at,cutoff)
                cache.expires=math.min(cache.expires or math.huge,at+A.HISTORY_SECONDS+1)
            end
            if lookupRecord(s,job,r,budget,visit) then
                s.builder=nil;job.variant=nil;job.record=job.record+1
            end
        end
    end
    if s.first>s.last then s.first,s.last=1,0 end
    publish()
end
-- Some older scans kept the checked DE-material price only in their small
-- materials table. Read those headers once per archive revision.
function A.ArchivedMaterialPoint(key)
    local cache=A.archiveIndex
    if not cache or (key.itemSuffix or 0)~=0 or (key.battlePetSpeciesID or 0)~=0 then return end
    if not cache.materialPoints then
        local points={};local cutoff=time()-A.HISTORY_SECONDS
        for i=1,cache.target do
            local r=cache.scans[i]
            if r.interface==cache.interface and not r.meta.daily then
                for id,q in pairs(r.prices or {}) do
                    local at=q.at or r.meta.materialPricesAt or r.meta.completedAt or r.meta.startedAt or 0
                    if at>=cutoff and at<=time()+60 and type(q.price)=="number" and q.price>0 then
                        local p={at=at,price=q.price,quantity=q.quantity,basis=q.starting and "starting" or "unit",
                            complete=r.meta.complete,fullMarket=r.meta.fullMarket,scanID=r.id,
                            recordAt=r.meta.completedAt or r.meta.startedAt,ownerScope=r.ownerScope,record=r}
                        if asRecent(p,points[id]) then points[id]=p end
                    end
                end
            end
        end
        cache.materialPoints=points
    end
    local p=cache.materialPoints[key.itemID]
    if p and p.record.interface==cache.interface and p.at>=time()-A.HISTORY_SECONDS then return p end
end
-- Clicked charts can still read their own series immediately.
function A.FocusHistory(key)
    local cache=index()
    local token=A.Key(key)
    if not cache then return nil,true end
    local base=cache.rows[token]
    if cache.ready then cache.focus=nil;return base,false end
    local prepared=cache.quotes
    if prepared and prepared.target==cache.target and prepared.revision==cache.revision and prepared.exact[token]~=nil then
        return prepared.exact[token] or nil,false
    end
    local f=cache.focus
    if not f or f.token~=token then
        f={token=token,located={},indexedRows={}};cache.focus=f
    end
    local count=base and #base.points or 0
    if f.total==count and f.indexed==cache.indexed and f.target==cache.target and f.market==A.marketEstimateRevision then
        return f.h,f.pending
    end
    local h={key=key,points={},recent={}}
    local cutoff=time()-A.HISTORY_SECONDS
    local function include(r,row,pos)
        local at=row.seen or r.meta.completedAt or r.meta.startedAt or 0
        if at>=cutoff then
            local entry=recordObservation(h,row,r,pos,at,cutoff);entry.chartRow=row
            cache.expires=math.min(cache.expires or math.huge,at+A.HISTORY_SECONDS+1)
        end
    end
    local baseToken=key.itemID..":"..(key.itemSuffix or 0)
    local indexedKey=cache.keys[baseToken]
    local uniqueBase=(key.itemLevel or 0)==0 and (key.battlePetSpeciesID or 0)==0
        and (indexedKey==nil or indexedKey and A.Key(indexedKey)==token)
    local current=cache.scans[cache.record]
    local function includeIndexed(entry)
        local row=f.indexedRows[entry] or A.ArchiveRow(entry[1],"market",entry[2])
        f.indexedRows[entry]=row;include(entry[1],row,entry[2])
    end
    if base then for _,entry in ipairs(base.points) do
        if entry[1]~=current then includeIndexed(entry) end
    end end
    local pending=false
    for i=cache.record,cache.target do
        local r=cache.scans[i]
        if not r.meta.historyRolled and r.interface==select(4,GetBuildInfo()) then
            local found=f.located[r]
            if not found then
                local probe=uniqueBase and (A.ArchiveCount(r,"market")<=8 or r.itemLocator and r.itemLocator.byBase)
                local hits={unique=probe}
                local filter=token
                if probe then filter=nil end
                if A.LocateHistoryRows(r,key,filter,function(row,pos)
                    if A.Key(row.key)==token then hits[#hits+1]={row,pos}
                    elseif (row.seen or r.meta.completedAt or r.meta.startedAt or 0)>=cutoff then hits.unique=false end
                end) then
                    found=hits;f.located[r]=hits
                end
            end
            if found then
                uniqueBase=uniqueBase and found.unique
                for _,hit in ipairs(found)do include(r,hit[1],hit[2]) end
            else
                pending=true
                if r==current and base then for _,entry in ipairs(base.points) do
                    if entry[1]==r then includeIndexed(entry) end
                end end
            end
        end
    end
    f.total,f.indexed,f.target,f.market=count,cache.indexed,cache.target,A.marketEstimateRevision
    f.h,f.pending=h,pending
    if uniqueBase and not pending and #h.points>0 then
        local s=quoteState(cache);s.bases[baseToken]={key=key};s.exact[token]=h
    end
    return h,pending
end
function A.ReadyItemHistory(key)
    local cache=index()
    if not cache then return nil,false end
    local token=A.Key(key)
    if cache.ready then return cache.rows[token],true end
    local prepared=cache.quotes
    if prepared and prepared.target==cache.target and prepared.revision==cache.revision and prepared.exact[token]~=nil then
        return prepared.exact[token] or nil,true
    end
    local f=cache.focus
    if f and f.token==token and not f.pending and f.target==cache.target then return f.h,true end
    if prepared and prepared.target==cache.target and prepared.revision==cache.revision then
        local base=prepared.bases[key.itemID..":"..(key.itemSuffix or 0)]
        if base and not base.ambiguous and (not base.key or A.Key(base.key)~=token) then return nil,true end
    end
    return nil,false
end
function A.ItemStatsReady(key)
    local _,ready=A.ReadyItemHistory(key)
    return ready
end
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
    if name=='older history' then return string.format('Latest prices ready | Older history: %d%% indexed in background',percent) end
    return string.format('Loading saved %s: %d%% (%d / %d)',name,percent,math.min(done,total),total)
end
function A.HistoricalItemKey(itemID, suffix, request)
    local cache=index();if not cache then return nil,true,true end
    local k=itemID..":"..(suffix or 0)
    local a,b=cache.keys[k],cache.liveKeys and cache.liveKeys[k]
    if not cache.ready then
        local s=cache.quotes
        local answer=s and s.revision==cache.revision and s.target==cache.target and s.bases[k]
        if not answer or not cache.liveDone then
            if request~=false then local key=A.BasicKey(itemID);key.itemSuffix=suffix or 0;A.RequestItemHistory(key,true) end
            return nil,true,true
        end
        if answer.ambiguous then return nil,true end
        a=answer.key
    end
    if a == false or b == false or a and b and A.Key(a) ~= A.Key(b) then return nil, true end
    return (a or b) and A.Market.CopyKey(a or b) or nil, false
end
-- Recipes and bag links can omit the level used by the auction catalogue.
-- Only display a different exact key when the retained market has a single
-- variant for this ID and suffix. Never use this to authorize a transaction.
function A.ChartHistoryKey(key)
    if (key.itemLevel or 0)~=0 or (key.battlePetSpeciesID or 0)~=0 then return key end
    local resolved,_,pending=A.HistoricalItemKey(key.itemID,key.itemSuffix)
    if resolved and (resolved.battlePetSpeciesID or 0)==0 then return resolved end
    return key,pending
end
-- Visit the unit-price inputs prepared by HistoryWork. These session-only
-- scalars live beside the existing archive references; full charts retain the
-- original rows and daily records, without adding anything to SavedVariables.
function A.VisitPriceStats(key,cutoff,visit)
    local h,ready=A.ReadyItemHistory(key);if not ready then return false end
    local cache,k,daily=A.archiveIndex,A.Key(key),{}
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
-- A chart with legacy records still being indexed repaints as matches arrive.
function A.ItemHistoryProgress(token)
    local cache = A.archiveIndex
    local h = cache and cache.rows[token]
    local market = A.savedMarketIndex
    return h and #h.points or 0, market and market.byKey[token] or nil, cache and cache.indexed
end
function A.PriceHistory(key, seconds, basis, includePartial, rowCache)
    local cache = index(); if not cache then return {}, true end
    local k, points = A.Key(key), {}
    local cutoff = time() - math.min(seconds or A.HISTORY_SECONDS, A.HISTORY_SECONDS)
    local function add(p)
        if p.at < cutoff or (p.basis or "unit") ~= (basis or "unit") or includePartial == false and p.complete == false then return end
        p.order = #points + 1; points[#points + 1] = p
    end
    local h, pending = A.FocusHistory(key)
    local market = pending and A.SavedMarketIndex()
    local latest = market and not market.source.meta.historyRolled and market.byKey[k]
    if h then for _, entry in ipairs(h.points) do
        if latest and entry[1] == market.source then latest = nil end
        -- Basis is known from the index. Empty unit-price charts must not
        -- decompress every catalogue-only row just to discover no unit quotes.
        local unitAt = entry[3]
        if (unitAt ~= nil) == ((basis or "unit") == "unit") and (not unitAt or unitAt >= cutoff) then
            local r = entry[1]
            local row = entry.chartRow or rowCache and rowCache[entry] or A.ArchiveRow(r,"market",entry[2])
            if rowCache and not entry.chartRow then rowCache[entry] = row end
            add(r.meta.daily and A.DailyHistoryPoint(row,r,includePartial) or point(row,r))
        end
    end end
    if latest then
        add(market.source.meta.daily and A.DailyHistoryPoint(latest,market.source,includePartial) or point(latest,market.source))
    end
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
    table.sort(points, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        if a.daily ~= b.daily then return a.daily == true end
        return a.order < b.order
    end)
    return points, pending
end
-- Keep catalogue asks and verified unit prices separate. Show the freshest
-- series over 24 hours. Longer trends favor more days, then the newest price.
local function pricedPeriods(points,interval)
    local n,last,latest=0
    for _,p in ipairs(points) do
        if type(p.price)=="number" and p.price>0 and (not p.daily or interval==86400) then
            local bucket=math.floor(p.at/interval)
            if bucket~=last then n,last=n+1,bucket end
            latest=p.at
        end
    end
    return n,latest
end
function A.ChartHistory(key,seconds,preferred,includePartial,rows)
    local basis=preferred or "unit"
    local points,pending=A.PriceHistory(key,seconds,basis,includePartial,rows)
    local interval=seconds==86400 and 3600 or 86400
    local n,latest=pricedPeriods(points,interval)
    if not preferred or n==0 and not pending then
        local other=basis=="unit" and "starting" or "unit"
        local alternatives,loading=A.PriceHistory(key,seconds,other,includePartial,rows)
        pending=pending or loading
        local count,newest=pricedPeriods(alternatives,interval)
        local switch=count>n
        if interval==3600 or count==n then
            switch=newest and (not latest or newest>latest)
        end
        if switch or n==0 and #points==0 and #alternatives>0 then
            points,basis=alternatives,other
        end
    end
    return points,pending,basis
end
local function summary(cache, k, base)
    base = base or cache.rows[k]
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
    local h,ready=A.ReadyItemHistory(key);if not ready then return {pending=true} end
    return summary(A.archiveIndex,A.Key(key),h)
end
function A.HistorySummaryToken(token)
    local cache=index();if not cache or not cache.ready then return {pending=true}end
    return summary(cache,token)
end
function A.ArchivedHistoryRows(defer)
    local cache=index();if not cache then return {},true end
    local early=not cache.ready
    if early and A.CurrentPricesPending() then return cache.overview or {},true end
    local revision=A.historyRevision or 0
    if cache.overview and cache.overviewRevision==revision and cache.overviewArchive==cache.revision
        and cache.overviewEarly==early then return cache.overview end
    local job = A.historyOverviewJob
    if not job or job.cache~=cache or job.revision~=revision or job.archive~=cache.revision or job.early~=early then
        local market=early and A.savedMarketIndex
        job={cache=cache,revision=revision,archive=cache.revision,early=early,market=market,
            primary=early and (market and market.byKey or {}) or cache.rows,
            phase="primary",rows={},empty={}}
        A.historyOverviewJob = job
        if not defer then A.HistoryOverviewWork(A.WorkBudget(32,.5),true) end
    end
    return cache.overview or job.empty, A.historyOverviewJob ~= nil
end
local function byNewestObservation(a, b) return a.seen > b.seen end
function A.HistoryOverviewWork(budget, quiet)
    local job=A.historyOverviewJob; if not job then return end
    if job.cache~=A.archiveIndex or job.revision~=(A.historyRevision or 0) or job.archive~=job.cache.revision
        or job.early==job.cache.ready then
        A.historyOverviewJob=nil;return
    end
    if not quiet and not (A.FrameVisible(A.suite) and A.suite.tab=="History") then return end
    local slice=A.WorkBudget(768,1.5)
    local function available() return slice() and budget() end
    while job.phase ~= "sort" and available() do
        A.backgroundWorked = true
        local primary=job.phase=="primary"
        local source=primary and job.primary or job.cache.liveRows
        local k=next(source,job.cursor);job.cursor=k
        if not k then
            job.phase=primary and "live" or "sort"
        elseif primary and job.early then
            local row=A.RefreshedMarketRow(source[k],job.market.source)
            job.rows[#job.rows+1]={key=row.key,name=row.name,price=A.CatalogueAsk(row),quantity=row.quantity,
                seen=row.seen or job.market.source.meta.completedAt or job.market.source.meta.startedAt,
                starting=not row.checked,rangePending=true}
        elseif primary or not job.primary[k] then
            local h=summary(job.cache,k)
            if h.last then job.rows[#job.rows+1]={key=h.key,name=h.name,points=h.recent,price=h.last.price,
                starting=h.last.basis=="starting",quantity=h.last.quantity or 0,seen=h.last.at,low=h.low,high=h.high,
                rangePending=job.early or nil} end
        end
    end
    if job.phase ~= "sort" then return end
    A.backgroundWorked = true
    if not A.PreloadSort(job, available, byNewestObservation) then return end
    job.cache.overview,job.cache.overviewRevision=job.rows,job.revision
    job.cache.overviewArchive,job.cache.overviewEarly=job.archive,job.early
    A.historyOverviewJob = nil
    if A.suite then A.suite.historyRows = nil end
    if not quiet and A.FrameVisible(A.suite) and A.suite.tab == "History" then A.RefreshSuite() end
end
