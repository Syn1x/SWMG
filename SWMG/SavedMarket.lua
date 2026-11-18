local _, A = ...
local function positive(n) return type(n)=="number" and n==n and n>0 and n<1e14 end
-- The modern browse catalogue exposes the price displayed by the native AH.
-- Auctionator's summary scan also records minPrice directly for all item keys,
-- including non-commodities. It remains a starting estimate, not a checked buyout.
function A.CatalogueAsk(row)
    if not row or row.quantity==0 then return end
    local price=row.checked and row.price or not row.checked and row.browsePrice
    return positive(price) and price or nil
end
local function changed()
    A.marketEstimateRevision=(A.marketEstimateRevision or 0)+1
    -- Derived views carry PriceRevision in their signatures. Keep their last
    -- completed rows available until the replacement calculation finishes.
end
function A.ResetMarketPriceCache(preserveCatalogue)
    local cache=A.savedMarketIndex
    local valid=preserveCatalogue and cache and cache.scope==A.Market.scope
        and cache.source==A.LatestMarketRecord() and cache.count==A.ArchiveCount(cache.source,"market")
        and type(cache.rows)=="table" and type(cache.byKey)=="table" and type(cache.byItem)=="table"
        and (cache.ready and #cache.rows==cache.count or not cache.ready and type(cache.index)=="number"
            and cache.index>=1 and cache.index<=cache.count+1 and #cache.rows==cache.index-1)
    -- A list refresh updates live observations, not the immutable scan catalogue.
    -- Keep valid in-progress lookups too: an early live refresh must not restart
    -- the cold catalogue. Explicit recovery and replacement scans still rebuild.
    if not valid then A.savedMarketIndex=nil end
    A.priceStatsCache=nil
    changed()
end
function A.SavedMarketIndex()
    local source=A.LatestMarketRecord()
    if not source then
        if A.savedMarketIndex then A.savedMarketIndex=nil;changed() end
        return nil
    end
    local cache=A.savedMarketIndex
    if not cache or cache.source~=source or cache.scope~=A.Market.scope then
        cache={source=source,scope=A.Market.scope,index=1,count=A.ArchiveCount(source,"market"),rows={},byKey={},byItem={}}
        A.savedMarketIndex=cache;changed()
    end
    return cache
end
function A.SavedMarketWork(budget)
    local cache=A.SavedMarketIndex()
    if not cache or cache.ready then return end
    while cache.index<=cache.count and budget() do
        A.backgroundWorked=true
        local row=A.ArchiveRow(cache.source,"market",cache.index)
        cache.rows[#cache.rows+1]=row;cache.byKey[A.Key(row.key)]=row
        local token=row.key.itemID..":"..(row.key.itemSuffix or 0)
        local old=cache.byItem[token]
        if old==nil then cache.byItem[token]=row.key
        elseif old~=false and A.Key(old)~=A.Key(row.key) then cache.byItem[token]=false end
        cache.index=cache.index+1
    end
    if cache.index>cache.count then cache.ready=true;changed() end
end
function A.SavedMarketRows()
    local cache=A.SavedMarketIndex()
    if not cache then return A.marketSnapshot or {} end
    if not cache.ready and cache.count<=256 then A.SavedMarketWork(A.WorkBudget(256,2)) end
    return cache.ready and cache.rows or {},not cache.ready
end
function A.CurrentPricesPending()
    local cache=A.SavedMarketIndex()
    if cache and not cache.ready and cache.count<=256 then A.SavedMarketWork(A.WorkBudget(256,2)) end
    return cache and not cache.ready or A.LivePricesPending()
end
function A.SavedMarketKey(key)
    local cache=A.SavedMarketIndex()
    if not key then return nil,true,cache end
    if cache and not cache.ready and cache.count<=256 then A.SavedMarketWork(A.WorkBudget(256,2)) end
    if not cache then
        if (key.itemLevel or 0)==0 and (key.itemSuffix or 0)==0 and (key.battlePetSpeciesID or 0)==0 then
            if A.HistoryPending() then
                local resolved,ambiguous=A.LiveItemKey(key.itemID,0);return resolved or key,ambiguous,nil
            end
            local resolved,ambiguous=A.KeyForLink(key.itemID,true);return resolved,ambiguous,nil
        end
        return key,false,nil
    end
    if not cache.ready then return key,false,cache end
    local found=cache.byItem[key.itemID..":"..(key.itemSuffix or 0)]
    if (key.itemLevel or 0)==0 and (key.battlePetSpeciesID or 0)==0 then
        if found==false then return key,true,cache end
        if found then return found,false,cache end
        if A.HistoryPending() then
            local recent,unclear=A.LiveItemKey(key.itemID,key.itemSuffix or 0)
            if unclear then return key,true,cache end
            if recent then return recent,false,cache end
        else
            local historical,unclear=A.HistoricalItemKey(key.itemID,key.itemSuffix or 0)
            if unclear then return key,true,cache end
            if historical then return historical,false,cache end
        end
    end
    return key,false,cache
end

local function historicalEstimate(result,key,scanOnly)
    if A.HistoryPending() then result.pending=true;return result end
    local h
    if scanOnly then h=A.archiveIndex and A.archiveIndex.rows[A.Key(key)]
    else h=A.HistorySummary(key) end
    local p=h and h.last
    -- The newest explicit empty observation remains empty. Never reach past
    -- it to an older buyout, invent available stock, or renew the timestamp.
    if not p or not positive(p.price) or p.quantity==0 or p.at<time()-A.HISTORY_SECONDS
        or h.lastRecord and h.lastRecord.interface~=select(4,GetBuildInfo()) then return result end
    result.price,result.at,result.quantity=p.price,p.at,nil
    result.historical,result.savedEstimate,result.savedFallback=true,true,true
    result.starting,result.checked=p.basis=="starting",p.basis~="starting"
    result.mayBeBid=result.starting
    result.age=math.max(0,time()-p.at);result.stale=result.age>86400
    result.complete,result.partial=p.complete==true and p.fullMarket==true,p.complete==false
    return result
end

-- The historical series stays untouched. This separate view uses the latest
-- catalogue plus newer saved unit observations from explicit live checks.
-- Items absent from that catalogue can use explicitly dated history references.
function A.NewerLivePoint(key, stamp, source)
    local latest, token=nil,A.Key(key)
    for _,entry in ipairs(A.LiveHistorySources()) do
        local h=entry.history[token];local p=h and h.points and h.points[#h.points]
        if p and p.at>=time()-A.HISTORY_SECONDS and (not latest or p.at>=latest.at) then latest=p end
    end
    if not latest then return end
    local same=source and latest.marketID==source.id and latest.marketScope==(source.ownerScope or A.Market.scope)
        and latest.marketAt==(source.meta.completedAt or source.meta.startedAt)
    if latest.at>(stamp or 0) or latest.at==stamp and same then return latest end
end
function A.RefreshedMarketRow(row, source, explicit)
    if explicit or not row or not row.key then return row end
    local at=row.seen or source and (source.meta.completedAt or source.meta.startedAt) or 0
    local p=A.NewerLivePoint(row.key,at,source)
    if not p then return row end
    local copy={};for k,v in pairs(row) do copy[k]=v end
    copy.seen,copy.quantity,copy.commodity=p.at,p.quantity,p.commodity
    copy.checked=p.basis~='starting';copy.browsePrice=p.price
    copy.price=copy.checked and p.price or nil;copy.bulk=nil
    return copy
end
local function marketEstimate(key, scanOnly)
    if not key then return {ambiguous=true,stale=true} end
    local resolved,ambiguous,cache=A.SavedMarketKey(key)
    local history=A.PriceStats(resolved)
    local result={};for k,v in pairs(history) do result[k]=v end
    result.key,result.ambiguous=resolved,ambiguous
    if not scanOnly and not ambiguous and (not cache or cache.ready) then
        local source=cache and cache.source
        local at=source and (source.meta.completedAt or source.meta.startedAt) or 0
        local p=A.NewerLivePoint(resolved,at,source)
        if p and (p.source=='List refresh' or history.pending) then
            result.price,result.quantity,result.at=p.price,p.quantity,p.at
            result.starting,result.checked=p.basis=='starting',p.basis~='starting'
            result.savedEstimate,result.commodity=result.starting,p.commodity==true
            result.mayBeBid=result.starting and not result.commodity
            result.historyPending=history.pending
            result.age=math.max(0,time()-p.at);result.stale=result.age>86400;result.pending=false
            return result
        end
    end
    if not cache then
        if ambiguous then result.price=nil;return result end
        if result.at then return result end
        return historicalEstimate(result,resolved,scanOnly)
    end
    result.price,result.quantity,result.at=nil,nil,nil
    result.savedEstimate=true;result.pending=not cache.ready
    if result.pending or ambiguous then return result end
    local source=cache.source
    local sourceAt=source.meta.completedAt or source.meta.startedAt
    local row=cache.byKey[A.Key(resolved)]
    local live=A.Market.history and A.Market.history[A.Key(resolved)]
    local last=live and live.points and live.points[#live.points]
    local afterSource=last and last.at==history.at and last.marketID==source.id
        and last.marketScope==(source.ownerScope or A.Market.scope) and last.marketAt==sourceAt
    if not scanOnly and history.at and (history.at>sourceAt or history.at==sourceAt and afterSource) then
        result.price,result.quantity,result.at=history.price,history.quantity,history.at
        result.savedEstimate=false;result.checked=true;return result
    end
    result.at=row and row.seen or sourceAt
    result.complete=source.meta.complete==true;result.partial=not result.complete
    result.stale=not result.at or time()-result.at>86400
    result.age=result.at and math.max(0,time()-result.at)
    result.historyPending=history.pending;result.sourceAt=sourceAt
    if not row then
        local material=source.prices and source.prices[resolved.itemID]
        if material and positive(material.price) and (resolved.itemSuffix or 0)==0 then
            result.price,result.quantity,result.checked=material.price,material.quantity,true
            return result
        end
        return historicalEstimate(result,resolved,scanOnly)
    end
    if row.quantity==0 then result.quantity=0;return result end
    result.quantity=row.quantity
    if row.checked then result.price=positive(row.price) and row.price or nil;result.checked=true;return result end
    if not positive(row.browsePrice) then return result end
    result.startingPrice=row.browsePrice;result.starting=true
    local info=C_AuctionHouse.GetItemKeyInfo and C_AuctionHouse.GetItemKeyInfo(resolved)
    local commodity=row.commodity or info and info.isCommodity
    result.price=A.CatalogueAsk(row);result.commodity=commodity==true
    result.mayBeBid=not commodity
    return result
end
function A.MarketEstimate(key,scanOnly)
    local result=marketEstimate(key,scanOnly)
    A.ObservePriceExpiry(result.at,result.expiresAt)
    return result
end
-- Saved DE possibilities remain estimates; a fresh quote cannot become an
-- exact auction ID or authorize a purchase. Explicit archive views stay frozen.
function A.RefreshedDEOffer(offer,snapshot,source)
    if offer and A.PurchasedAuctionHidden(offer,snapshot) then return nil end
    if not offer or not offer.key or not positive(offer.quantity) or not offer.snapshotOnly or not offer.savedEstimate
        or not snapshot or snapshot.explicitArchive then return offer end
    local p=A.NewerLivePoint(offer.key,offer.seenAt or snapshot.sourceAt or 0,source)
    if not p then return offer end
    if not positive(p.price) or p.quantity==0 then return nil end
    local updated={};for k,v in pairs(offer)do updated[k]=v end
    updated.buyout,updated.seenAt=p.price*offer.quantity,p.at
    return updated
end
function A.SavedMarketText()
    local cache=A.SavedMarketIndex()
    if not cache then return "No saved market. Click Update market once." end
    if not cache.ready then return "Preparing saved market locally..." end
    local m=cache.source.meta
    return "Saved market: "..(m.complete and "" or "PARTIAL / ")..A.PriceAge(m.completedAt or m.startedAt)..". Live checks are optional."
end
function A.FindCraftProfits()
    if A.Scanner:Busy() or A.Market:Busy() or A.Market.pending then return false end
    A.craftCandidateReport,A.craftSelectedReport=nil,nil;A.craftUseScanOnly=true
    A.craftRefreshRevision=(A.craftRefreshRevision or 0)+1;A.craftCache=nil
    A.Market.status=A.SavedMarketText()
    if A.suite then A.suite.selected=nil;A.suite.offset=0;A.RefreshSuite() end
    return true
end

function A.Market:BrowseSaved(text)
    if self:Busy() or self.pending or A.Scanner:Busy() then return end
    text=(text or ""):lower():match("^%s*(.-)%s*$")
    self.shoppingBack,self.savedBrowseDeferred=nil,nil
    self.savedBrowseRevision,self.savedBrowsePriceRevision,self.savedPriceJob=nil,nil,nil
    self.savedBrowse={query=text,id=tonumber(text) or tonumber(text:match("item:(%d+)")),index=1,phase="market",
        rows={},seen={},names={},nameIDs={},nameIndex=1,waiting=0,scope=self.scope}
    self.rows,self.view,self.selected=self.savedBrowse.rows,"savedCatalogue",nil
    self:Status("Searching saved market and price history locally...")
end
local function savedMatch(job,row,name)
    return job.query=="" or job.id==row.key.itemID or not job.id and name and name:lower():find(job.query,1,true)
end
local function addSavedResult(job,row,name,historical)
    local key=A.Key(row.key)
    job.matches=job.matches or {}
    local existing=job.matches[key]
    if existing then if name then existing.name=name end;return end
    if not savedMatch(job,row,name)then return end
    local quote
    if historical then quote=job.early and A.NewerLivePoint(row.key,0) or A.HistorySummary(row.key).last
    else quote=A.MarketEstimate(row.key) end
    if not quote then return end
    local result={key=A.Market.CopyKey(row.key),name=name,link=row.link,
        quantity=not historical and quote.quantity or nil,price=quote.price,seen=quote.at,
        starting=historical and quote.basis=="starting" or not historical and quote.starting==true,
        checked=historical and quote.basis~="starting" or not historical and quote.checked==true,
        historical=historical or quote.historical,savedEstimate=true}
    job.rows[#job.rows+1]=result;job.matches[key]=result
end
local function savedCandidate(job,row,historical)
    local key=A.Key(row.key)
    if job.seen[key]then return end;job.seen[key]=true
    if job.id and job.id~=row.key.itemID then return end
    local h=A.archiveIndex.rows[key]
    local name=A.CachedItemName(row.key,row.link,row.name) or h and A.CachedItemName(row.key,nil,h.name)
    if not name then
        for _,source in ipairs(A.archiveIndex.liveSources)do
            local live=source.history[key]
            name=live and A.CachedItemName(row.key,live.link,live.name)
            if name then break end
        end
    end
    addSavedResult(job,row,name,historical)
    -- An unfiltered list can resolve visible names normally. A name/ID search
    -- loads missing names by item ID, never one metadata request per variant.
    if not name and job.query~="" then
        local id=row.key.itemID;local group=job.names[id]
        if not group then
            group={rows={}};job.names[id]=group;job.nameIDs[#job.nameIDs+1]=id
            job.unresolved=(job.unresolved or 0)+1
        end
        group.rows[#group.rows+1]={row=row,historical=historical}
    end
end
function A.SavedBrowseItemDataLoaded(id,success)
    local job=A.Market.savedBrowse;local group=job and job.names[id]
    if group and group.requested and not group.done then group.ready=true;group.failed=not success end
end
local function savedNames(job,budget)
    local processed=0
    while job.nameIndex<=#job.nameIDs and processed<4 and budget()do
        local id=job.nameIDs[job.nameIndex];local group=job.names[id]
        if not group.requested then
            if group.done then job.nameIndex=job.nameIndex+1
            else
                local name=C_Item.GetItemInfo(id)
                name=A.CachedItemName(A.BasicKey(id),nil,name)
                if name then group.name,group.ready=name,true
                else
                    if GetTime()>=(job.nextNameRequest or 0)then job.nextNameRequest,job.nameWindowLoads=GetTime()+.1,0 end
                    if job.nameWindowLoads>=4 then break end
                    group.requested=true;group.deadline=GetTime()+15;job.waiting=job.waiting+1
                    job.nameWindowLoads=job.nameWindowLoads+1;A.RequestItemData(id)
                end
                job.nameIndex=job.nameIndex+1;processed=processed+1
                A.backgroundWorked=true
            end
        else job.nameIndex=job.nameIndex+1 end
    end
    -- Check only a bounded slice of outstanding IDs, including asynchronous
    -- replies. Keep already found results visible throughout name loading.
    job.resolveIndex=job.resolveIndex or 1
    processed=0
    while job.resolveIndex<=#job.nameIDs and processed<16 and budget()do
        local id=job.nameIDs[job.resolveIndex];local group=job.names[id]
        if group.ready and not group.done then
            if not group.name and not group.failed then group.name=A.CachedItemName(A.BasicKey(id),nil,C_Item.GetItemInfo(id))end
            group.index=group.index or 1
            while group.index<=#group.rows and budget()do
                local entry=group.rows[group.index]
                local name=A.CachedItemName(entry.row.key,entry.row.link,entry.row.name)
                    or group.name and A.CachedItemName(entry.row.key,nil,group.name)
                if name then A.RememberResolvedName(entry.row.key,name) end
                addSavedResult(job,entry.row,name,entry.historical)
                group.index=group.index+1;A.backgroundWorked=true
            end
            if group.index<=#group.rows then return false end
            group.done=true;job.unresolved=job.unresolved-1
            if group.requested then job.waiting=job.waiting-1 end
            if not group.name then job.unavailable=(job.unavailable or 0)+1 end
        elseif group.requested and not group.done and GetTime()>=group.deadline then
            group.ready,group.failed=true,false -- One final cached check; no retry loop.
            group.deadline=math.huge
        end
        job.resolveIndex=job.resolveIndex+1;processed=processed+1
    end
    if job.resolveIndex>#job.nameIDs then job.resolveIndex=1 end
    return job.nameIndex>#job.nameIDs and (job.unresolved or 0)==0
end
function A.SavedBrowseWork(budget)
    local M=A.Market;local job=M.savedBrowse
    if not job and M.savedBrowseDeferred and not A.HistoryPending() and M.view=="savedCatalogue" and not M:Busy() and not M.savedPriceJob then
        job=M.savedBrowseDeferred;M.savedBrowseDeferred=nil
        if job.scope~=M.scope or M.rows~=job.rows or job.source~=A.LatestMarketRecord() then return end
        -- Extend the same visible result table; keep selected rows and scroll.
        job.early,job.phase,job.index,job.cursor=false,job.rebuildMatches and "existing" or "market",1,nil
        if job.rebuildMatches then job.matches={};job.rebuildMatches=nil end
        job.unavailable=0
        job.seen,job.names,job.nameIDs,job.nameIndex,job.waiting,job.unresolved={}, {}, {},1,0,0
        job.resolveIndex,job.historyRevision=nil,A.historyRevision
        M.savedBrowse=job
    end
    if not job then return end
    if job.scope~=M.scope or M.view~="savedCatalogue" or M:Busy() or A.Scanner:Busy() then M.savedBrowse=nil;return end
    local cache=A.SavedMarketIndex()
    if A.CurrentPricesPending() then return end
    local source=cache and cache.source
    if not job.initialized then job.early=A.HistoryPending() end
    if job.initialized and (job.source~=source or job.historyRevision~=A.historyRevision)then M:BrowseSaved(job.query);return end
    job.source,job.historyRevision,job.initialized=source,A.historyRevision,true
    while job.phase~="names" and budget() do
        A.backgroundWorked=true
        if job.phase=="existing" then
            local row=job.rows[job.index]
            if row then job.matches[A.Key(row.key)]=row;job.index=job.index+1
            else job.phase,job.index="market",1 end
        elseif job.phase=="market" then
            local row=cache and cache.rows[job.index];job.index=job.index+1
            if row then savedCandidate(job,row,false)else job.phase=job.early and "live" or "archive" end
        else
            local index=A.archiveIndex
            local candidates=job.phase=="archive" and index.rows or index.liveRows
            local key,value=next(candidates,job.cursor);job.cursor=key
            if key then
                local row=job.phase=="archive" and value or job.early and A.RecentHistoryRow(key) or A.HistorySummaryToken(key)
                if row and row.key then savedCandidate(job,row,true)end
            elseif job.phase=="archive" then job.phase="live"
            else job.phase="names" end
        end
    end
    if job.phase=="names" and savedNames(job,budget)then
        M.rows,M.savedBrowse,M.savedBrowseSource,M.savedBrowseRevision=job.rows,nil,source,A.historyRevision
        M.savedBrowsePriceRevision=A.PriceRevision()
        M.savedBrowseDeferred=job.early and job or nil
        M:Status(#job.rows..(job.early and " saved variants; latest prices ready, older history loading." or " saved variants (latest scan + 90-day history).")
            ..((job.unavailable or 0)>0 and (" "..job.unavailable.." item names unavailable; try an item link or ID.") or "")
            ..(A.ahOpen and " Click an item for current buyouts." or " Prices are saved observations; live checks need the auction house."))
    elseif job.phase=="names" then
        M.status=#job.rows.." matches so far. Loading item names ("..(#job.nameIDs-(job.unresolved or 0)).."/"..#job.nameIDs.."); no auction queries."
    end
end
function A.RefreshSavedBrowsePrices()
    local M=A.Market
    if M.view~="savedCatalogue" or M.savedBrowse or M:Busy() or M.pending then return end
    if M.savedBrowseDeferred and not A.HistoryPending() then return end
    local revision=A.PriceRevision()
    if M.savedBrowsePriceRevision==revision then return end
    local job=M.savedPriceJob
    if not job or job.source~=M.rows or job.scope~=M.scope or job.revision~=revision then
        M.savedPriceJob={source=M.rows,scope=M.scope,revision=revision,index=1,rows={},replacements={}}
    end
    if #M.rows<=128 then A.SavedBrowsePriceWork(A.WorkBudget(128,1))end
end
function A.SavedBrowsePriceWork(budget)
    local M=A.Market;local job=M.savedPriceJob;if not job then return end
    if M.view~="savedCatalogue" or M.savedBrowse or job.source~=M.rows or job.scope~=M.scope or job.revision~=A.PriceRevision() then
        M.savedPriceJob=nil;return
    end
    if M:Busy() or M.pending or A.Scanner:Busy() then return end
    if A.CurrentPricesPending() then return end
    while budget()do
        A.backgroundWorked=true
        local row=job.source[job.index]
        if not row then
            local deferred=M.savedBrowseDeferred
            if deferred and deferred.rows==job.source then deferred.rows,deferred.rebuildMatches=job.rows,true end
            M.rows,M.savedPriceJob,M.savedBrowsePriceRevision=job.rows,nil,job.revision
            M.savedBrowseRevision=A.historyRevision
            local f=A.suite
            if f and f.tab=="Shopping" and f.selected then f.selected=job.replacements[f.selected] or f.selected end
            if A.sortedTables then A.sortedTables.Shopping=nil end
            return
        end
        local q=A.MarketEstimate(row.key);local updated={}
        for k,v in pairs(row)do updated[k]=v end
        updated.price,updated.quantity,updated.seen=q.price,q.quantity,q.at
        updated.starting,updated.checked,updated.historical=q.starting,q.checked,q.historical
        updated.savedEstimate=true;job.rows[#job.rows+1]=updated;job.replacements[row]=updated
        job.index=job.index+1
    end
end
function A.SavedListRows()
    local rows={}
    for _,entry in ipairs(A.db.lists[A.Market.listName] or {}) do
        local row={};for k,v in pairs(entry) do row[k]=v end
        local quote=A.MarketEstimate(row.key)
        row.price,row.seen,row.savedEstimate=quote.price,quote.at,true
        if row.restock then row.quantity=math.max(0,row.quantity-A.InventoryCount(row.key,A.Option("includeAlts"))) end
        row.deal=row.quantity>0 and row.price and (not row.maximum or row.maximum==0 or row.price<=row.maximum)
        rows[#rows+1]=row
    end
    return rows
end
