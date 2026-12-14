local _, A = ...
local function positive(n) return type(n) == "number" and n == n and n > 0 and n < 1e14 end
local function status()
    local s = A.snapshot
    if not s or not s.preview then return end
    A.status = string.format((s.gearSummary and "DE gear updated | " or "Saved estimates | market ").."%s%s | %d missing item/stack data | %d gear missing material prices. Select a result to review a buyout.",
        s.sourceComplete and "" or "PARTIAL / ", A.PriceAge(s.sourceAt), s.previewSkipped or 0, A.unpriced or 0)
    local count,oldest=0
    for _,p in pairs(A.prices or {})do if p.savedFallback then count=count+1;oldest=math.min(oldest or p.at,p.at) end end
    if count>0 then A.status=string.format("Saved market %s | %d earlier material quotes reused (oldest %s) | %d items awaiting details | %d gear missing prices.",
        A.PriceAge(s.sourceAt),count,A.PriceAge(oldest),s.previewSkipped or 0,A.unpriced or 0) end
end
A.DEPreviewStatus = status

local function activate(job)
    A.loadJob,A.deJob,A.dePreviewCache,A.dePreviewWarm=nil,nil,nil,nil
    A.offers,A.prices,A.rows,A.marketSnapshot,A.snapshot={},job.prices,{},{},job.snapshot
    A.deTop,A.homeDETop,A.deCache=nil,nil,nil
    A.ClearSelection();A.dePreviewJob=job
    A.status="Finding DE possibilities in saved prices locally; no auction queries."
    A.DEPreviewWork(A.WorkBudget(100,2))
    if A.FrameVisible(A.window) then A.Refresh() end
    return true
end
-- This is an ephemeral view, never a new market observation or auction offer.
function A.BuildDEPreview(force, requestedSource, preload)
    if A.Scanner:Busy() or A.Market:Busy() or A.Market.pending then return false end
    local source = requestedSource or A.LatestDECatalogue()
    if not source then A.status="Scan market once, then find DE possibilities from saved prices."; return false end
    if not force and A.dePreviewJob and A.dePreviewJob.source == source and A.dePreviewJob.scope == A.Market.scope then return true end
    local cache = A.dePreviewCache
    local prepared = A.dePreloadedPreview
    if not preload and not force and not requestedSource and prepared and prepared.source==source and prepared.scope==A.Market.scope then
        cache,A.dePreviewCache,A.dePreloadedPreview=prepared,prepared,nil
    end
    if not preload and not force and cache and cache.source == source and cache.scope == A.Market.scope then
        A.dePreviewJob = nil
        A.loadJob = nil
        if A.offers~=cache.offers then A.deJob=nil;A.ClearSelection() end
        A.offers, A.prices, A.marketSnapshot, A.snapshot = cache.offers, cache.prices, {}, cache.snapshot
        local ready=cache.valuation
        if ready and ready.done and ready.signature==A.DESignature(cache.prices) then
            A.rows,A.unpriced,A.deTop,A.deQualityHidden=ready.rows,ready.unpriced,ready.top,ready.hidden
            A.deCache={source=cache.offers,count=#cache.offers,signature=ready.signature,rows=ready.rows}
            A.deJob=nil
        elseif ready and ready.signature==A.DESignature(cache.prices) then
            -- A user opening DE owns the partially prepared valuation now.
            ready.preloadSort=nil;A.deJob=ready;cache.valuation=nil
            A.rows,A.deTop,A.deCache={},nil,nil
        end
        A.Rebuild(); status(); return true
    end
    local warm=A.dePreviewWarm
    if not preload and not force and not requestedSource and warm and warm.source==source and warm.scope==A.Market.scope then
        return activate(warm)
    end
    if not preload then A.loadJob, A.deJob, A.dePreviewCache = nil, nil, nil end
    local at = source.meta.completedAt or source.meta.startedAt
    local snapshot = {preview=true, method="preview", restored=true, fullMarket=false, complete=source.meta.complete,
        startedAt=source.meta.startedAt, completedAt=at, sourceAt=at, sourceComplete=source.meta.complete,
        archiveID=source.id, ownerScope=source.ownerScope or A.Market.scope, marketCount=A.ArchiveCount(source,"market"),
        gearOnly=source.meta.gearOnly,gearSummary=source.meta.gearSummary,sourceFullMarket=source.meta.fullMarket,
        materialPricesAt=source.meta.materialPricesAt,explicitArchive=requestedSource~=nil}
    local prices = {}
    for id,quote in pairs(source.prices or {}) do
        if positive(quote.price) then prices[id]={price=quote.price, quantity=quote.quantity, at=quote.at or at,
            checked=quote.checked~=false and not quote.starting,starting=quote.starting,complete=quote.complete} end
    end
    local job = {visibleOnly=A.DEVisible(), source=source, scope=A.Market.scope, snapshot=snapshot, index=1,
        count=snapshot.marketCount, offers={}, prices=prices, missing=0, materials=A.MaterialSet(), seen={}, pending={},
        queue={},queued={},head=1,tail=0,pollIDs={},pollIndex=1,attempts={}}
    if preload then A.dePreviewWarm=job;return true end
    return activate(job)
end

local function readRow(job, row)
    row=A.RefreshedMarketRow(row,job.source,job.snapshot.explicitArchive)
    local key, at = row.key, row.seen or job.snapshot.sourceAt
    local id = key.itemID
    local info = C_AuctionHouse.GetItemKeyInfo and C_AuctionHouse.GetItemKeyInfo(key)
    if job.materials[id] then
        local price = A.CatalogueAsk(row)
        if positive(price) and (key.itemSuffix or 0)==0 and (key.battlePetSpeciesID or 0)==0 then
            local old = job.prices[id]
            if not old or at>old.at or at==old.at and (row.checked or not old.checked) then
                job.prices[id]={price=price,quantity=row.quantity,at=at,checked=row.checked==true,
                    starting=not row.checked,complete=job.snapshot.sourceComplete}; return false,false,true
            end
        elseif (row.checked or row.quantity==0) and (key.itemSuffix or 0)==0 and (key.battlePetSpeciesID or 0)==0 then
            local old=job.prices[id]
            if old and at>=old.at then job.prices[id]=nil;return false,false,true end
        elseif (key.itemSuffix or 0)==0 and (key.battlePetSpeciesID or 0)==0 then
            local fallback=job.references and job.references.prices[id]
            if fallback and not job.prices[id] then
                job.prices[id]={price=fallback.price,at=fallback.at,quantity=fallback.quantity,
                    savedFallback=true,checked=true,complete=fallback.complete}
                return false,false,true
            end
        end
        return
    end
    if info and (info.isCommodity or not info.isEquipment or (info.quality or 0)<2 or (info.quality or 0)>4)
        and not A.ItemYields[id] then return end
    if not info and C_Item.GetItemInfoInstant and not A.ItemYields[id] then
        local class = select(6,C_Item.GetItemInfoInstant(id))
        if class and class~=2 and class~=4 then return end
    end
    -- Catalogue quantity is total supply, not the size of any auction. Never
    -- multiply it into DE value or guess an unverified stack's unit price.
    local minimum = row.checked and row.price or not row.checked and row.browsePrice
    if row.quantity==0 or not positive(minimum) then return end
    -- Register pending rows before requesting data, including clients that
    -- deliver a synchronous metadata callback from the request itself.
    local item = A.ReadItem(row.link, id, true)
    local recovered
    if not item then item=A.SavedDEItem(key);recovered=item~=nil end
    if not item then return true,true end
    item.key = A.Market.CopyKey(key)
    if (key.itemLevel or 0)>0 then item.level=key.itemLevel end
    if not A.GetYields(item) then return end
    -- Legacy archived gear can lack maxStack. Charge the entire starting ask
    -- against ONE item: never divide by total supply or inflate DE output.
    local legacyGear=recovered and item.maxStack==nil and (item.classID==2 or item.classID==4)
    if item.maxStack~=1 and not row.checked and not legacyGear then return false,true end
    if not recovered then A.RememberDEItem(key,item) end
    job.offers[#job.offers+1] = {item=item,key=item.key,quantity=1,buyout=minimum,
        snapshotOnly=true,ownershipUnknown=true,savedEstimate=true,seenAt=at}
    return false,false,true
end

local function pollMetadata(view)
    if GetTime()<(view.nextPoll or 0) then return end
    for _=1,8 do
        local id=view.pollIDs[view.pollIndex]
        if not id then view.pollIndex=1;view.nextPoll=GetTime()+5;return end
        view.pollIndex=view.pollIndex+1
        if view.pending[id] and (view.attempts[id] or 0)<3 then
            view.attempts[id]=(view.attempts[id] or 0)+1
            A.RequestItemData(id)
            -- Some clients populate the cache without delivering either event.
            if C_Item.GetItemInfo(id) then A.DEPreviewItemDataLoaded(id,true) end
        end
    end
end

function A.DEPreviewItemDataLoaded(id,success)
    local function queue(view)
        if not success or not view or not view.pending[id] or view.queued[id] then return end
        view.tail=view.tail+1; view.queue[view.tail]=id; view.queued[id]=true
    end
    queue(A.dePreviewJob or A.dePreviewCache)
    queue(A.dePreviewWarm or A.dePreloadedPreview)
end

local function retryMetadata(view,budget,preload)
    -- Finish the first valuation before merging late metadata. Never replace
    -- its source, reset catalogue progress, or empty the displayed results.
    if A.deJob or A.loadJob or A.CurrentPricesPending() then return end
    local retry=view.retry
    if not retry then
        if view.head>view.tail or not preload and GetTime()<(A.nextDEPreview or 0) then return end
        retry={limit=view.tail}; view.retry=retry
    end
    while budget() do
        A.backgroundWorked=true
        local current=retry.current
        if not current then
            if view.head>retry.limit then
                view.retry=nil; if not preload then A.nextDEPreview=GetTime()+.5 end
                if view.head>view.tail then view.queue,view.head,view.tail={},1,0 end
                view.snapshot.previewSkipped=view.missing
                if retry.changed then
                    if preload then view.valuation=nil else A.Rebuild(nil,true) end
                end
                if not preload then status() end;return
            end
            local id=view.queue[view.head]; view.queue[view.head]=nil; view.head=view.head+1
            local rows=view.pending[id]
            if rows then retry.current={id=id,rows=rows,index=1,remaining={}}
            else view.queued[id]=nil end
        else
            local index=current.rows[current.index]
            local pending,missing,changed=readRow(view,A.ArchiveRow(view.source,"market",index))
            if pending then current.remaining[#current.remaining+1]=index end
            if not missing then view.missing=math.max(0,view.missing-1) end
            retry.changed=retry.changed or changed
            current.index=current.index+1
            if current.index>#current.rows then
                view.pending[current.id]=#current.remaining>0 and current.remaining or nil
                view.queued[current.id]=nil; retry.current=nil
            end
        end
    end
end

function A.DEPreviewWarmMetadata(view,budget)
    if view.retry or view.head<=view.tail then retryMetadata(view,budget,true) end
end
function A.DEPreviewWork(budget, preload)
    local job = preload or A.dePreviewJob
    if not job then
        local cache=A.dePreviewCache
        -- Metadata events queue only the affected missing rows. They cannot
        -- launch another full catalogue pass, even if the client repeats them.
        if cache
            and cache.snapshot==A.snapshot and cache.scope==A.Market.scope
            and (cache.snapshot.explicitArchive or cache.source==A.LatestDECatalogue()) and A.FrameVisible(A.window)
            and not A.Scanner:Busy() and not A.Market:Busy() and not A.Market.pending then
            if not cache.snapshot.explicitArchive then A.RefreshDEMaterialPrices(cache) end
            pollMetadata(cache)
            if cache.retry or cache.head<=cache.tail then retryMetadata(cache,budget) end
        end
        return
    end
    if job.scope~=A.Market.scope or not preload and job.snapshot~=A.snapshot or A.Scanner:Busy() or A.Market:Busy()
        or A.Market.pending or not job.snapshot.explicitArchive and job.source~=A.LatestDECatalogue() then
        if preload then A.dePreviewWarm=nil else A.dePreviewJob=nil end;return
    end
    if not job.references then job.references=A.DEReferenceWork(budget);if not job.references then return end end
    if job.snapshot.gearSummary and not job.materialsReady then
        local index=A.SavedMarketIndex()
        if index and not index.ready or A.CurrentPricesPending() then return end
        -- Interrupted page scans may not have reached the material-copy phase.
        -- Recover saved quotes locally, preserving their observation dates.
        if not job.snapshot.explicitArchive or next(job.prices)==nil then
            local prices,oldest=A.MaterialQuotes()
            for id in pairs(job.prices) do job.prices[id]=nil end
            for id,quote in pairs(prices) do job.prices[id]=quote end
            job.snapshot.materialPricesAt=oldest
        end
        job.materialsReady=true
    end
    local requests=0
    while job.index<=job.count and budget() do
        A.backgroundWorked=true
        local row=A.ArchiveRow(job.source,"market",job.index)
        local token=A.Key(row.key)
        if not job.seen[token] then
            job.seen[token]=true
            local pending,missing=readRow(job,row)
            if missing then job.missing=job.missing+1 end
            if pending then
                local id=row.key.itemID
                if not job.pending[id] then job.pending[id]={};job.pollIDs[#job.pollIDs+1]=id end
                job.pending[id][#job.pending[id]+1]=job.index
                A.RequestItemData(id)
                requests=requests+1
            end
        end
        job.index=job.index+1
        if requests>=16 then break end
    end
    if job.index>job.count then
        if not job.snapshot.explicitArchive then A.RefreshDEMaterialPrices(job,true) end
        job.snapshot.previewSkipped=job.missing
        if preload then
            job.seen=nil;job.nextPoll=GetTime()+5;A.dePreloadedPreview,A.dePreviewWarm=job,nil;return
        end
        A.offers,A.prices,A.dePreviewJob=job.offers,job.prices,nil
        job.seen=nil;job.nextPoll=GetTime()+5; A.dePreviewCache=job
        A.Rebuild(); status()
    end
end
