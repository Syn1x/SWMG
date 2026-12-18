local _, A = ...
local AH = C_AuctionHouse
local S = {}
A.Scanner = S
local BULK_TIMEOUT, RESPONSE_TIMEOUT, THROTTLE_TIMEOUT = 90, 45, 30

local function waitState(r)
    local now = GetTime()
    if r.keyWaitSince then return string.format("Loading search metadata: %ds / 20s", now-r.keyWaitSince) end
    if r.throttleSince then return string.format("Server throttle: %ds | stops safely in %ds", now-r.throttleSince, math.max(0,THROTTLE_TIMEOUT-(now-r.throttleSince))) end
    if r.waiting then
        local timeout = r.waiting == "bulk_wait" and BULK_TIMEOUT or RESPONSE_TIMEOUT
        return string.format("Waiting for server: %ds / %ds", now-(r.sentAt or now), timeout)
    end
    if r.action then return r.action.notBefore and now<r.action.notBefore and "Retry queued; waiting for throttle" or "Query queued" end
    return "Processing locally"
end

local function report(message)
    A.status = message
    if A.Refresh and A.FrameVisible(A.window) then A.Refresh() end
end

function S:Busy() return self.run ~= nil end

function S:BulkAvailable()
    if not self.bulkEventRegistered then return false end
    for _, name in ipairs({"ReplicateItems", "GetNumReplicateItems", "GetReplicateItemInfo", "GetReplicateItemLink"}) do
        if not AH or type(AH[name]) ~= "function" then return false end
    end
    return true
end

function S:ModeDescription(mode)
    if not mode or mode == "summary" then return "Market: scan the entire AH in pages and save prices/quantities. DE and crafting have their own price checks." end
    if mode == "detailed" then return "Exhaustive: detailed listings for every market variant. This can take a long time." end
    if mode ~= "bulk" then return "Market + DE: full market catalogue, then detailed DE gear/material queries. No bulk-replication wait; details can take time." end
    if not self:BulkAvailable() then return "Bulk unavailable in this client; saves the market catalogue instead." end
    local remaining = 900 - (time() - (A.db.lastBulkRequest or 0))
    if remaining > 0 then return string.format("Bulk retry in %dm %ds; saves market catalogue prices until then.", math.floor(remaining / 60), remaining % 60) end
    return "Bulk (optional): server snapshot with a 90s response limit. Saves catalogue prices if unavailable."
end

function S:ModeLabel(mode)
    return (not mode or mode == "summary") and "Scan: Market" or mode == "bulk" and "Scan: Bulk"
        or mode == "detailed" and "Scan: Exhaustive" or "Scan: Market + DE"
end

function S:Progress()
    local r = self.run
    if not r then
        if A.DEVisible() and A.dePreviewJob then return (A.dePreviewJob.index-1)/math.max(1,A.dePreviewJob.count), "Finding DE possibilities locally; no auction queries...", false end
        if A.Market.sequence and A.Market.sequence.craftCandidates then return A.CraftCandidateProgress() end
        if A.loadJob then return A.loadJob.done / math.max(1, A.loadJob.total), "Loading saved market data...", false end
        if A.DEVisible() and A.deJob then return (A.deJob.index - 1) / math.max(1, #A.deJob.source), "Preparing DE profits from saved data...", false end
        if A.CurrentPricesPending and A.CurrentPricesPending() then return 0, "Preparing saved price history...", true end
        local s = A.snapshot
        if s and s.preview then return 1, s.gearSummary
            and (s.complete and "DE gear updated" or "Partial DE gear update").." | saved material prices | Check prices to verify"
            or "Saved-price possibilities | no auction queries | View listings to verify", false end
        if s and s.gearOnly then return s.complete and 1 or 0,
            string.format("%s gear refresh | %d gear checks | material prices reused",s.complete and "Complete" or "Partial",s.checked or 0),false end
        if s and s.method == "summary" then return s.complete and 1 or 0,
            (s.complete and "Market prices saved" or "Partial market prices")..string.format(" | %d variants | saved to history",s.marketCount or 0),false end
        if s and s.method == "candidates" then return s.complete and 1 or 0,
            string.format("%s DE check | %d queries | %d ruled out by saved prices",s.complete and "Complete" or "Partial",s.checked or 0,s.candidateExcluded or 0),false end
        return s and s.complete and 1 or 0, s and (s.complete and "Complete" or "Partial scan")
            .. string.format(" | %d variants checked | %d skipped", s.checked or 0, s.skipped or 0) or "No scan yet", false
    end
    if r.throttleSince then return 0,waitState(r).." | keep AH open; Stop preserves partial data",true end
    if r.phase == "prepare_candidates" then return (r.sourceIndex-1)/math.max(1,r.sourceCount),"Reading the saved market catalogue locally...",false
    elseif r.phase == "candidate_filter" then return (r.candidateIndex-1)/math.max(1,#r.pendingGear),
        A.CurrentPricesPending() and "Preparing saved price history for DE screening..." or "Finding possible DE profits using refreshed material prices...",false
    elseif r.phase == "gear_prices" then return 0,"Reading saved material prices locally; no material queries...",true
    elseif r.phase == "gear_catalogue" then return (r.gearReadIndex-1)/math.max(1,r.gearReadCount),
        string.format("Saving gear page locally: %d / %d variants",r.gearReadIndex-1,r.gearReadCount),false
    elseif r.phase == "summary" then return 1,"Saving market prices locally...",false
    elseif r.phase == "prepare_bulk" then return 0,"Catalogue ready; preparing one bulk request...",true
    elseif r.phase == "finalize" then
        return (r.finalizeIndex or 1) / math.max(1, #r.catalogue), "Finalizing market prices locally...", false
    elseif r.phase == "browse" then
        return (GetTime() % 2) / 2, string.format((r.gearSummary and "DE gear pages" or "Market index")..": %d variants; total not known | %s", r.marketCount,waitState(r)), true
    elseif r.phase == "bulk_wait" then
        return (GetTime() % 2) / 2, "Bulk snapshot | "..waitState(r), true
    elseif r.phase == "bulk_read" then
        local done, total = r.bulkDone or 0, r.bulkCount or 0
        return total > 0 and done / total or 0,
            string.format("Processing bulk snapshot locally: %d / %d listings | %d skipped%s", done, total, r.skipped,
                r.bulkDeadline and (" | Item data: "..math.max(0,math.ceil(r.bulkDeadline-GetTime())).."s left") or ""), false
    elseif r.phase == "classify" then
        local total = math.max(1, r.classifyTotal or r.marketCount)
        local count = r.classified or 0
        return math.min(1, count / total), string.format("Loading metadata: %d / %d variants", count, r.classifyTotal or r.marketCount), false
    end
    local total = #(r.queue or {})
    local done = math.min(total, math.max(0, (r.queueIndex or 1) - 1))
    local fraction = total > 0 and done / total or 0
    local state = r.phase == "read" and string.format("Reading listing %d / %d",math.min(r.readIndex or 1,r.readCount or 0),r.readCount or 0) or waitState(r)
    if r.phase=="read" and r.readRetry and #r.readRetry>0 then state="Waiting for item data: "..math.max(0,math.ceil(r.readDeadline-GetTime())).."s left" end
    return fraction, string.format((r.gearOnly and "DE gear only" or r.method == "detailed" and "All variants" or "DE gear + materials") .. ": %d / %d | %s | %d skipped",
        done,total,state,r.skipped), false
end

function S:Stop(reason)
    if not self.run then return end
    local run = self.run
    self.run = nil
    A.snapshot = {startedAt = run.startedAt, completedAt = time(), complete = false,
        marketCount = run.marketCount or 0, checked = run.checked or 0,
        skipped = run.skipped or 0, reason = reason or "Stopped", fullMarket = run.fullMarket, method = run.method,
        archiveID = run.archiveID, lastSkip = run.lastSkip, bulkFallbackReason = run.bulkFallbackReason,
        metadataMissing = run.metadataMissing, networkFailures = run.networkFailures,
        sourceScanID=run.sourceScanID,sourceScope=run.sourceScope,sourceAt=run.sourceAt,sourceComplete=run.sourceComplete,
        candidateExcluded=run.candidateExcluded,candidateUncertain=run.candidateUncertain,candidateSettings=run.candidateSettings,
        gearOnly=run.gearOnly,gearSummary=run.gearSummary,materialPricesAt=run.materialPricesAt}
    A.offers, A.prices = run.offers, run.prices
    A.marketSnapshot = run.catalogue or {}
    if A.SaveScan then A.SaveScan() end
    if A.RequestDERebuild then A.RequestDERebuild() end
    report("Partial scan: " .. (reason or "Stopped") .. ". Start a new scan to refresh.")
end

function S:Queue(name, ...)
    local run = self.run
    if not run then return end
    run.action = {name = name, args = {...}, queuedAt = GetTime()}
    run.waiting = nil
    run.throttleSince = nil
    run.keyWaitSince = nil
end

function S:Start(mode)
    mode = mode or "summary"
    if self:Busy() then return end
    if A.Market and (A.Market:Busy() or A.Market.pending) then
        report("Finish or stop the current auction-suite task first."); return
    end
    if not A.ahOpen then report("Open an auction house first."); return end
    local bulkFallbackReason
    if mode=="bulk" and (not self:BulkAvailable() or time()-(A.db.lastBulkRequest or 0)<900) then
        mode="summary";bulkFallbackReason="Bulk unavailable or on cooldown; using market pages."
    end
    local source
    if mode == "candidates" or mode=="gear" then
        source = mode=="candidates" and A.LatestDECatalogue() or A.LatestMarketRecord()
        if not source then report("Scan market once with Update market, then refresh DE gear or verify candidates from that saved catalogue.");return end
    end
    local interface = select(4, GetBuildInfo())
    if not interface or interface < 16000 or interface >= 17000 then
        report("This build targets WoW Forever (interface 16001)."); return
    end
    local required = {"IsThrottledMessageSystemReady"}
    for _,name in ipairs({"SendBrowseQuery","RequestMoreBrowseResults","HasFullBrowseResults","GetBrowseResults"}) do required[#required+1]=name end
    if mode ~= "summary" and mode~="gear" then
        for _, name in ipairs({"GetItemKeyInfo", "SendSearchQuery",
        "GetNumItemSearchResults", "GetItemSearchResultInfo", "HasFullItemSearchResults",
        "RequestMoreItemSearchResults"}) do required[#required+1] = name end
        if mode~="gear" then
            for _,name in ipairs({"GetNumCommoditySearchResults","GetCommoditySearchResultInfo","HasFullCommoditySearchResults","RequestMoreCommoditySearchResults"}) do required[#required+1]=name end
        end
    end
    for _, name in ipairs(required) do
        if not AH or type(AH[name]) ~= "function" then
            report("Client API unavailable: C_AuctionHouse." .. name); return
        end
    end
    self.run = {phase = "browse", startedAt = time(), offers = {}, prices = {},
        fullMarket = mode ~= "de" and mode ~= "candidates" and mode~="gear", catalogue = {}, marketByKey = {}, classified = 0,
        method = (mode=="gear" or mode=="candidates") and mode or mode == "summary" and "summary" or mode == "detailed" and "detailed" or "targeted",
        gearOnly=mode=="gear" or nil,gearSummary=mode=="gear" or nil,
        useBulk = mode == "bulk" and self:BulkAvailable()
            and time() - (A.db.lastBulkRequest or 0) >= 900,
        skipped = 0, checked = 0, marketCount = 0, lastCount = 0, noProgress = 0,
        materialSet = A.MaterialSet(), seenAuctions = {}, metadataMissing = 0,
        lastRequest = GetTime() - 1, bulkFallbackReason=bulkFallbackReason}
    if A.BeginScanArchive then A.BeginScanArchive(self.run) end
    A.offers, A.prices, A.rows, A.snapshot, A.marketSnapshot = {}, {}, {}, nil, {}
    A.deTop, A.homeDETop = nil, nil
    if A.ClearSelection then A.ClearSelection() end
    if mode=="gear" then
        local r=self.run
        r.sourceScanID,r.sourceScope=source.id,source.ownerScope or A.Market.scope
        r.sourceAt,r.sourceComplete=source.meta.completedAt or source.meta.startedAt,source.meta.complete
        local filters={}
        local quality=Enum and Enum.AuctionHouseFilter
        if quality and quality.UncommonQuality and quality.RareQuality and quality.EpicQuality then
            filters={quality.UncommonQuality,quality.RareQuality,quality.EpicQuality}
        end
        -- Use the same paged catalogue protocol as Update market, restricted
        -- to weapons/armor. Never open a detailed search for every variant.
        self:Queue("SendBrowseQuery",{searchString="",sorts={},filters=filters,
            itemClassFilters={{classID=2},{classID=4}}})
        report("Refreshing gear prices in pages. Saved material prices are reused; buyouts are checked only when requested.")
        return
    end
    if source then
        local r=self.run
        r.phase,r.sourceRecord,r.sourceIndex,r.sourceCount="prepare_candidates",source,1,A.ArchiveCount(source,"market")
        r.sourceScanID,r.sourceScope=source.id,source.ownerScope or A.Market.scope
        r.sourceAt,r.sourceComplete=source.meta.completedAt or source.meta.startedAt,source.meta.complete
        r.browse,r.materialQueue,r.gearQueue,r.classifyRetry,r.seenKeys={},{},{},{},{}
        r.classifyIndex,r.candidateExcluded,r.candidateUncertain=1,0,0
        r.candidateSettings={};for k,v in pairs(A.db.settings) do r.candidateSettings[k]=v end
        if source.meta.gearSummary then r.materialSource=A.LatestMarketRecord() end
        report(r.gearOnly and "Refreshing disenchantable gear from the saved catalogue. Materials use saved prices; no full-market scan."
            or "Checking DE candidates from the latest saved market. Material prices are refreshed first; update market to discover new listings.");return
    end
    self:Queue("SendBrowseQuery", {searchString = "", sorts = {}, filters = {}, itemClassFilters = {}})
    report("Scanning the entire market index. Leave other AH searches idle.")
end

function S:PrepareCandidatesTick()
    local r=self.run;local budget=A.WorkBudget(250,2)
    while r.sourceIndex<=r.sourceCount and budget() do
        local row=A.ArchiveRow(r.sourceRecord,"market",r.sourceIndex)
        if not r.materialsOnly or r.materialSet[row.key.itemID] then
            local key=A.Market.CopyKey(row.key)
            -- Keep old observation dates. Copying a catalogue is not a new quote.
            local saved={key=key,name=row.name,link=row.link,quantity=row.quantity,price=row.price,
                checked=row.checked,browsePrice=row.browsePrice,listingBid=row.listingBid,listingBuyout=row.listingBuyout,commodity=row.commodity,
                seen=row.seen or r.sourceRecord.meta.completedAt or r.sourceRecord.meta.startedAt,bulk=row.bulk}
            r.catalogue[#r.catalogue+1]=saved
            r.marketByKey[A.Key(key)]=saved
            r.browse[#r.browse+1]={key=key,link=row.link}
        end
        r.sourceIndex=r.sourceIndex+1;r.marketCount=#r.catalogue
    end
    if r.sourceIndex>r.sourceCount then
        if r.materialSource then
            -- Verify candidates still explicitly refreshes materials. Focused
            -- gear pages do not contain them, so take their keys from market.
            r.sourceRecord,r.materialSource,r.materialsOnly=r.materialSource,nil,true
            r.sourceIndex,r.sourceCount=1,A.ArchiveCount(r.sourceRecord,"market")
        else r.sourceRecord=nil;r.classifyTotal=#r.browse;r.phase="classify" end
    end
end

-- The server pages a moving market. Boundary rows can repeat, and each
-- occurrence already describes the whole variant, not extra stock.
local function copyBrowseRow(run,row,at,previous,bulkByID)
    local key=row and row.itemKey
    if not key or type(key.itemID)~="number" or key.itemID<=0 then return false end
    local token=A.Key(key)
    local saved=run.marketByKey[token]
    if not saved then
        saved=previous and previous[token] or {key=A.Market.CopyKey(key),checked=false}
        run.marketCount=run.marketCount+1
        run.catalogue[run.marketCount]=saved
        run.marketByKey[token]=saved
        if bulkByID then
            local variants=bulkByID[key.itemID]
            if variants then variants[#variants+1]=saved else bulkByID[key.itemID]={saved} end
        end
    elseif A.CatalogueAsk(saved) and (not row.minPrice or row.minPrice<=0 or row.totalQuantity==0) then
        return true
    end
    local name=row.itemName or row.name
    if not saved.name or saved.link~=row.appearanceLink or (name and saved.name~=name) then
        saved.name=A.CachedItemName(saved.key,row.appearanceLink,name)
    end
    saved.link,saved.quantity,saved.browsePrice,saved.seen=row.appearanceLink,row.totalQuantity,row.minPrice,at
    return true
end
function S:BrowseEvent()
    local run = self.run
    if not run or run.phase ~= "browse" or run.waiting ~= "browse" then return end
    local results = AH.GetBrowseResults()
    if type(results)~="table" then self:Stop("Missing auction catalogue response");return end
    if run.gearSummary then
        run.gearResults=results
        run.gearReadIndex,run.gearReadCount=1,#run.gearResults
        run.gearPageComplete=AH.HasFullBrowseResults()
        run.gearClearIndex=run.gearPageComplete and #run.catalogue or nil
        run.phase,run.waiting="gear_catalogue",nil
        return
    end
    local complete = AH.HasFullBrowseResults()
    local summary = run.method == "summary" or run.useBulk and #results == 0
    -- Replicate rows have item IDs and links, not modern auction keys. Build
    -- only the lookup this scan actually uses, once, from the final page.
    local bulkByID=complete and run.useBulk and not summary and {}
    -- Page offsets are raw result counts. The saved array is shorter when
    -- pages overlap. Reconcile the final cumulative response by exact key.
    local first = complete and 1 or run.lastCount + 1
    local previous
    if complete then
        previous,run.marketByKey,run.marketCount=run.marketByKey,{},0
    end
    local observedAt = time()
    local invalid=0
    for i = first, #results do
        if not copyBrowseRow(run,results[i],observedAt,previous,bulkByID) then invalid=invalid+1 end
    end
    if complete then
        for i = #run.catalogue, run.marketCount + 1, -1 do run.catalogue[i] = nil end
        if invalid>0 then
            run.skipped=invalid
            self:Stop(string.format("%d auction rows missing item IDs",invalid));return
        end
        run.waiting = nil
        -- Only per-variant searches need this lookup after reconciliation.
        if summary or bulkByID then run.marketByKey={} end
        if summary then
            run.method, run.phase = "summary", "summary"
            report(string.format("Market catalogue received: %d variants. Saving starting prices and quantities...", run.marketCount))
            return
        end
        if bulkByID then
            run.phase,run.bulkByID="prepare_bulk",bulkByID
            report(string.format("Market index complete: %d item variants. Preparing bulk snapshot...",run.marketCount))
            return
        end
        run.browse = run.catalogue
        run.classifyIndex, run.materialQueue, run.gearQueue = 1, {}, {}
        run.classifyRetry, run.seenKeys = {}, {}
        run.phase = "classify"
        report(string.format("Market index complete: %d item variants. Loading item details...",run.marketCount))
        return
    end
    if #results <= run.lastCount then run.noProgress = run.noProgress + 1 else run.noProgress = 0 end
    if run.noProgress >= 3 then self:Stop("Browse pagination stopped making progress"); return end
    run.lastCount = #results
    self:Queue("RequestMoreBrowseResults")
    report(string.format("Scanning market index: %d item variants...", run.marketCount))
end

function S:GearCatalogueTick()
    local r=self.run
    local budget=A.WorkBudget(200,2)
    -- The final response is authoritative even if auctions vanished between
    -- pages. Clear in bounded work while retaining the archive-owned table.
    if r.gearClearIndex then
        while r.gearClearIndex>0 and budget() do
            r.catalogue[r.gearClearIndex]=nil;r.gearClearIndex=r.gearClearIndex-1
        end
        if r.gearClearIndex>0 then return end
        r.gearClearIndex=nil;r.marketByKey={};r.marketCount=0
    end
    -- Results may reorder as more pages arrive. Merge by exact key rather
    -- than assuming the newest rows were appended. No next request is sent
    -- until this page has been copied out of the shared AH result tables.
    local at=time()
    while r.gearReadIndex<=r.gearReadCount and budget() do
        local row=r.gearResults[r.gearReadIndex]
        if not copyBrowseRow(r,row,at) and r.gearPageComplete then r.skipped=r.skipped+1 end
        r.gearReadIndex=r.gearReadIndex+1
    end
    if r.gearReadIndex<=r.gearReadCount then return end
    r.gearResults=nil
    r.responseRetries=0
    if r.gearPageComplete then r.phase="gear_prices";return end
    if r.marketCount<=r.lastCount then r.noProgress=r.noProgress+1 else r.noProgress=0 end
    if r.noProgress>=3 then self:Stop("Gear pagination stopped making progress");return end
    r.lastCount=r.marketCount;r.phase="browse"
    self:Queue("RequestMoreBrowseResults")
    report(string.format("Refreshing DE gear in pages: %d variants received...",r.marketCount))
end

function S:Classify(entry)
    local run = self.run
    local key = entry.key
    local keyString = A.Key(key)
    if run.seenKeys[keyString] then return true end
    local info = AH.GetItemKeyInfo(key)
    if not info then
        -- Instant class metadata can rule out non-gear without warming every
        -- herb, recipe and trade-good name just to build a DE query queue.
        if run.method~="detailed" and not run.materialSet[key.itemID] and not A.ItemYields[key.itemID]
            and C_Item.GetItemInfoInstant then
            local classID=select(6,C_Item.GetItemInfoInstant(key.itemID))
            if classID and classID~=2 and classID~=4 then
                run.seenKeys[keyString]=true;run.classified=run.classified+1;return true
            end
        end
        A.RequestItemData(key.itemID)
        return false
    end
    local candidate = (info.quality and info.quality >= 2 and info.quality <= 4 and info.isEquipment)
        or A.ItemYields[key.itemID]
    local gear, item = false, nil
    if candidate and not info.isCommodity then
        local link = AH.GetItemKeySampleLink and AH.GetItemKeySampleLink(key) or entry.link
        item = A.ReadItem(link, key.itemID)
        if not item then return false end
        -- The search result's real link is evaluated again before showing an offer.
        if key.itemLevel and key.itemLevel > 0 then item.level = key.itemLevel end
        local yields = A.GetYields(item)
        gear = yields ~= nil
        if not gear then run.unsupported = (run.unsupported or 0) + 1 end
    end
    local query = {key = key, material = run.materialSet[key.itemID], commodity = info.isCommodity, gear = gear,
        candidateItem = run.method == "candidates" and item or nil}
    local saved = run.marketByKey[keyString]
    if saved then
        saved.gear, saved.commodity = gear, info.isCommodity
        saved.name = A.ResolveName(key, entry.link, saved.name,info)
        if run.gearOnly and gear then run.catalogue[#run.catalogue+1]=saved;run.marketCount=#run.catalogue end
    end
    if query.material then run.materialQueue[#run.materialQueue + 1] = query
    elseif gear or run.method == "detailed" then run.gearQueue[#run.gearQueue + 1] = query
    end
    run.seenKeys[keyString] = true
    run.classified = run.classified + 1
    return true
end

function S:ClassifyTick()
    local run = self.run
    local done = 0
    local budget = A.WorkBudget(100, 2)
    while run.classifyIndex <= #run.browse and done < 100 and budget() do
        local entry = run.browse[run.classifyIndex]
        if not self:Classify(entry) then run.classifyRetry[#run.classifyRetry + 1] = entry end
        run.classifyIndex = run.classifyIndex + 1
        done = done + 1
    end
    if run.classifyIndex <= #run.browse then return end
    if #run.classifyRetry > 0 then
        run.metadataDeadline = run.metadataDeadline or GetTime() + 20
        if GetTime() < run.metadataDeadline then
            run.browse, run.classifyRetry, run.classifyIndex = run.classifyRetry, {}, 1
            return
        end
        run.metadataMissing = #run.classifyRetry
        run.skipped = run.skipped + run.metadataMissing
    end
    run.browse, run.classifyRetry = nil, nil
    run.queue = run.materialQueue
    if run.method == "candidates" then run.pendingGear=run.gearQueue
    else for _, entry in ipairs(run.gearQueue) do run.queue[#run.queue + 1] = entry end end
    run.materialQueue, run.gearQueue = nil, nil
    run.queueIndex, run.phase = 0, "search"
    if run.gearOnly then run.phase="gear_prices";return end
    self:NextSearch()
end

function S:GearPricesTick()
    local run=self.run
    if not run or not run.gearOnly then return end
    local index=A.SavedMarketIndex()
    if index and not index.ready or A.CurrentPricesPending() then return end
    local prices,oldest=A.MaterialQuotes()
    for id,quote in pairs(prices) do
        run.prices[id]={price=quote.price,quantity=quote.quantity,at=quote.at,
            checked=quote.checked,starting=quote.starting,complete=quote.complete}
    end
    run.materialPricesAt=oldest
    if run.gearSummary then self:Finish() else self:NextSearch() end
end

function S:FilterCandidatesTick()
    local r=self.run
    if A.CurrentPricesPending() then return end
    local budget=A.WorkBudget(100,2)
    while r.candidateIndex<=#r.pendingGear and budget() do
        local entry=r.pendingGear[r.candidateIndex]
        local saved=r.marketByKey[A.Key(entry.key)]
        local minimum=saved and (saved.checked and saved.price or not saved.checked and saved.browsePrice)
        local estimate
        -- A starting ask may be a bid or a stack total. Only known single-item
        -- gear gives a safe lower bound for screening; all ambiguity stays in.
        if entry.candidateItem and entry.candidateItem.maxStack==1 and type(minimum)=="number" and minimum>0 then
            estimate=A.Evaluate({item=entry.candidateItem,key=entry.key,quantity=1,buyout=minimum},r.prices,r.candidateSettings,A.db.priceCaps)
        end
        if not estimate or A.Passes(estimate,r.candidateSettings) then
            r.candidateQueue[#r.candidateQueue+1]=entry
            if not estimate then r.candidateUncertain=r.candidateUncertain+1 end
        else r.candidateExcluded=r.candidateExcluded+1 end
        r.candidateIndex=r.candidateIndex+1
    end
    if r.candidateIndex>#r.pendingGear then
        r.queue,r.pendingGear,r.candidateQueue=r.candidateQueue,nil,nil
        r.queueIndex=0;self:NextSearch()
    end
end

function S:BulkFallback(reason)
    local r = self.run
    if not r then return end
    r.bulkFallbackReason=reason
    r.useBulk,r.method,r.phase=false,"summary","summary"
    r.waiting,r.action,r.throttleSince=nil,nil,nil
    r.browse,r.classifyRetry=nil,nil
    report(reason .. " Saving the full market catalogue; no DE searches are started.")
end

function S:BulkEvent()
    local r = self.run
    if not r or r.phase~="bulk_wait" or r.waiting~="bulk_wait" then return end
    local ok, count = pcall(AH.GetNumReplicateItems)
    if not ok or type(count)~="number" or count<=0 or count>=math.huge or count~=math.floor(count) then
        self:BulkFallback("Bulk snapshot was unavailable or empty."); return
    end
    r.waiting, r.phase, r.method = nil, "bulk_read", "bulk"
    r.action,r.throttleSince,r.browse,r.classifyRetry=nil,nil,nil,nil
    r.skipped,r.metadataMissing,r.classified=0,0,0
    r.bulkCount, r.bulkIndex, r.bulkDone = count, 0, 0
    r.bulkRetry, r.bulkTotals, r.bulkObservedAt = {}, {}, time()
    report(string.format("Bulk snapshot received: %d listings. Processing locally...", count))
end

local function bulkKey(r, id, link, item)
    local candidates = r.bulkByID[id]
    if not candidates then return nil end
    -- Use actual browse keys for live searches; the legacy snapshot has no
    -- modern key or auction ID. Never guess among ambiguous variants.
    local suffix = tonumber(link:match("item:%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([%-]?%d+)")) or 0
    local species = tonumber(link:match("battlepet:(%d+)")) or 0
    local match
    for _, saved in ipairs(candidates) do
        local key = saved.key
        if (key.itemSuffix or 0) == suffix and (key.battlePetSpeciesID or 0) == species
            and ((key.itemLevel or 0) == 0 or item and key.itemLevel == item.level) then
            if match then return nil end
            match = saved
        end
    end
    return match
end

local function bulkOwned(owner, fullOwner)
    if not UnitName then return false end
    local name = UnitName("player")
    if not name then return false end
    local realm = GetNormalizedRealmName and GetNormalizedRealmName() or (GetRealmName() or ""):gsub("%s", "")
    if fullOwner and fullOwner ~= "" then return fullOwner == name .. "-" .. realm or fullOwner == name end
    return owner == name
end

function S:ReadBulkResult(index)
    local r = self.run
    -- Replicate APIs use zero-based indices and return whole-stack buyouts.
    local name,_,quantity,quality,_,_,_,minBid,_,buyout,bid,_,_,owner,fullOwner,_,id,complete=AH.GetReplicateItemInfo(index)
    if not id or id<=0 or not quantity or quantity <= 0 then return false end
    -- A valid item outside the frozen catalogue cannot be resolved by
    -- repeatedly requesting its metadata. Preserve the partial-scan flag.
    if complete~=false and not r.bulkByID[id] then return false,true end
    local link = AH.GetReplicateItemLink(index)
    if not link or complete == false then
        A.RequestItemData(id)
        return false
    end
    local needsLevel=false
    for _,candidate in ipairs(r.bulkByID[id] or {}) do if (candidate.key.itemLevel or 0)>0 then needsLevel=true;break end end
    local needsItem=needsLevel or quality==nil or quality>=2 and quality<=4 or A.ItemYields[id]~=nil
    local item=needsItem and A.ReadItem(link,id) or nil
    if needsItem and (not item or needsLevel and not item.level) then return false end
    local saved = bulkKey(r, id, link, item)
    if not saved then return false,true end
    saved.name=A.CachedItemName(saved.key,link,name) or item and item.name or saved.name
    saved.link=saved.link or link
    saved.gear=item and A.GetYields(item)~=nil or false
    local keyString = A.Key(saved.key)
    local total = r.bulkTotals[keyString] or {quantity = 0}
    r.bulkTotals[keyString] = total
    total.quantity = total.quantity + quantity
    A.ObserveListingPrices(total,(bid or 0)>0 and bid or minBid,buyout)
    if buyout and buyout > 0 then
        local unit = buyout / quantity
        total.price = math.min(total.price or unit, unit)
        if r.materialSet[id] then A.AddPrice(r.prices, id, unit, quantity)
        elseif saved.gear and not bulkOwned(owner,fullOwner) then
            r.offers[#r.offers + 1] = {item = item, key = saved.key, quantity = quantity, buyout = buyout,
                seenAt = r.bulkObservedAt, snapshotOnly = true, ownershipUnknown = not owner and not fullOwner}
        end
    end
    return true
end

function S:ReadBulkTick()
    local r = self.run
    local processed = 0
    local budget = A.WorkBudget(250, 2)
    while r.bulkIndex < r.bulkCount and processed < 250 and budget() do
        local ok, loaded, unmatched = pcall(self.ReadBulkResult, self, r.bulkIndex)
        if not ok then self:Stop("Bulk data error: " .. tostring(loaded)); return end
        if unmatched then r.skipped,r.bulkDone=r.skipped+1,r.bulkDone+1
        elseif not loaded then table.insert(r.bulkRetry, r.bulkIndex)
        else r.bulkDone = r.bulkDone + 1 end
        r.bulkIndex, processed = r.bulkIndex + 1, processed + 1
    end
    if r.bulkIndex < r.bulkCount then return end
    if #r.bulkRetry > 0 then
        -- Retry a bounded batch, not the entire missing-item set every tick.
        r.bulkDeadline = r.bulkDeadline or GetTime() + 20
        r.bulkRetryHead, r.bulkPending = r.bulkRetryHead or 1, r.bulkPending or {}
        local last = math.min(#r.bulkRetry, r.bulkRetryHead + 249)
        local i = r.bulkRetryHead
        while i <= last and budget() do
            local index = r.bulkRetry[i]
            local ok, loaded, unmatched = pcall(self.ReadBulkResult, self, index)
            if not ok then self:Stop("Bulk data error: " .. tostring(loaded)); return end
            if loaded then r.bulkDone = r.bulkDone + 1
            elseif unmatched or GetTime() >= r.bulkDeadline then
                r.skipped, r.bulkDone = r.skipped + 1, r.bulkDone + 1
            else table.insert(r.bulkPending, index) end
            i = i + 1
        end
        r.bulkRetryHead = i
        if r.bulkRetryHead <= #r.bulkRetry then return end
        r.bulkRetry, r.bulkPending, r.bulkRetryHead = r.bulkPending, {}, 1
        if #r.bulkRetry > 0 then return end
    end
    self:Finish()
end

function S:NextSearch()
    local run = self.run
    run.phase = "search"
    run.waiting, run.action = nil, nil
    run.throttleSince,run.responseRetries,run.lastAction,run.keyWaitSince,run.emptyRetries=nil,0,nil,nil,0
    run.queueIndex = run.queueIndex + 1
    local entry = run.queue[run.queueIndex]
    if not entry then
        if run.pendingGear then run.phase,run.candidateIndex,run.candidateQueue="candidate_filter",1,{};return end
        self:Finish(); return
    end
    run.current = entry
    run.currentPrices, run.currentOffers, run.currentSeen = {}, {}, {}
    run.currentMinimum, run.currentQuantity, run.priceSeen = nil, 0, {}
    run.currentListingPrices={}
    run.lastCount, run.noProgress = 0, 0
    self:Queue("SendSearchQuery", entry.key, {}, true)
    report(string.format("Checking %d / %d: %s", run.queueIndex, #run.queue,
        A.ResolveName(entry.key) or "Loading item name..."))
end

function S:SkipCurrent(reason)
    local run = self.run
    run.skipped = run.skipped + 1
    run.lastSkip = reason
    -- Never merge a partial material quote or partially loaded item into results.
    self:NextSearch()
end

function S:NetworkFailure(reason)
    local r=self.run;if not r then return end
    r.networkFailures=(r.networkFailures or 0)+1
    r.consecutiveFailures=(r.consecutiveFailures or 0)+1
    r.lastSkip=reason
    if r.consecutiveFailures>=3 then
        r.skipped=r.skipped+1
        self:Stop(reason.."; three consecutive queries failed. Close and reopen the AH before scanning again");return
    end
    self:SkipCurrent(reason)
end

function S:NetworkEvent(event)
    local r=self.run
    if not r or not r.waiting or r.waiting=="bulk_wait" then return end
    if event=="AUCTION_HOUSE_BROWSE_FAILURE" and r.waiting~="browse" then return end
    local action=r.lastAction
    if action and (r.responseRetries or 0)<1 then
        r.responseRetries=(r.responseRetries or 0)+1
        self:Queue(action.name,unpack(action.args));r.action.notBefore=GetTime()+2
        report("Server dropped the scan query. One retry queued; waiting for the AH throttle.")
    elseif r.waiting=="browse" then self:Stop("Browse request failed twice. Close and reopen the AH before scanning again")
    else self:NetworkFailure("Server dropped the search query") end
end

function S:SearchEvent(commodity, keyOrID)
    local run = self.run
    if not run or run.phase ~= "search" or run.waiting ~= "search" then return end
    local current = run.current
    if current.commodity ~= commodity then return end
    if commodity then
        if keyOrID ~= current.key.itemID then return end
    elseif not keyOrID or A.Key(keyOrID) ~= A.Key(current.key) then return end
    run.waiting = nil
    -- Some clients signal an update before the search exists. Auctionator's
    -- installed scanner treats this as an unaccepted search, not a next page.
    local count,full,missing=A.SearchResultState(current.key,commodity)
    if missing then
        if run.emptyRetries < 1 then
            run.emptyRetries=run.emptyRetries+1
            self:Queue("SendSearchQuery",current.key,{},true);run.action.notBefore=GetTime()+2
        else self:NetworkFailure("Server did not populate search results after one retry") end
        return
    end
    run.consecutiveFailures=0
    if full then
        -- Read only after all pages have arrived; price levels can merge across pages.
        run.phase, run.readIndex, run.readCount = "read", 1, count
        run.readRetry, run.readDeadline = {}, GetTime() + 20
        run.readRetryHead, run.readPending = 1, {}
        return
    end
    if count <= run.lastCount then run.noProgress = run.noProgress + 1 else run.noProgress = 0 end
    if run.noProgress >= 3 then self:SkipCurrent("Search pagination stalled"); return end
    run.lastCount = count
    self:Queue(commodity and "RequestMoreCommoditySearchResults" or "RequestMoreItemSearchResults",
        commodity and current.key.itemID or current.key)
end

function S:ReadResult(index)
    local run = self.run
    local c = run.current
    local row = A.ReadSearchListing(c.key,index,c.commodity)
    if not row then return false end
    if row.quantity==0 then return true end
    local price,lot=A.SearchListingAmounts(row,c.commodity)
    if A.FirstListingObservation(run.priceSeen,row.auctionID,index) then
        run.currentQuantity = run.currentQuantity + row.quantity
        local bid=not c.commodity and ((row.bidAmount or 0)>0 and row.bidAmount or row.minBid)
        A.ObserveListingPrices(run.currentListingPrices,bid,c.commodity and row.unitPrice or row.buyoutAmount)
        if price and price > 0 then run.currentMinimum = math.min(run.currentMinimum or price, price) end
        if c.material then A.AddPrice(run.currentPrices,c.key.itemID,price,row.quantity) end
    end
    if not c.material and c.gear and row.auctionID and row.auctionID>0
        and row.buyoutAmount and row.buyoutAmount > 0 and row.quantity > 0
        and not row.containsOwnerItem and not row.containsAccountItem then
        if not row.itemLink then return false end
        local item = A.ReadItem(row.itemLink, c.key.itemID)
        if not item then return false end
        if not run.currentSeen[row.auctionID] and not run.seenAuctions[row.auctionID] then
            run.currentSeen[row.auctionID] = true
            run.currentOffers[#run.currentOffers + 1] = {item = item, key = c.key,
                auctionID = row.auctionID, quantity = lot, buyout = row.buyoutAmount,
                seenAt = time()}
        end
    end
    return true
end

function S:ReadTick()
    local run = self.run
    local count = 0
    local budget = A.WorkBudget(100, 2)
    while run.readIndex <= run.readCount and count < 100 and budget() do
        local ok,loaded=pcall(self.ReadResult,self,run.readIndex)
        if not ok then self:SkipCurrent("Listing data error: "..tostring(loaded));return end
        if not loaded then run.readRetry[#run.readRetry + 1] = run.readIndex end
        run.readIndex = run.readIndex + 1
        count = count + 1
    end
    if run.readIndex <= run.readCount then return end
    if #run.readRetry > 0 then
        if GetTime() >= run.readDeadline then self:SkipCurrent("Item data did not load"); return end
        -- Share the initial read's frame budget. A large uncached set must not
        -- turn every retry into another full-market metadata pass.
        local last = math.min(#run.readRetry, run.readRetryHead + (100 - count) - 1)
        local i = run.readRetryHead
        while i <= last and budget() do
            local index = run.readRetry[i]
            local ok,loaded=pcall(self.ReadResult,self,index)
            if not ok then self:SkipCurrent("Listing data error: "..tostring(loaded));return end
            if not loaded then run.readPending[#run.readPending + 1] = index end
            i = i + 1
        end
        run.readRetryHead = i
        if run.readRetryHead <= #run.readRetry then return end
        run.readRetry, run.readPending, run.readRetryHead = run.readPending, {}, 1
        if #run.readRetry > 0 then return end
    end
    for id, price in pairs(run.currentPrices) do
        A.AddPrice(run.prices, id, price.price, price.quantity)
    end
    for _, offer in ipairs(run.currentOffers) do
        run.offers[#run.offers + 1] = offer
        run.seenAuctions[offer.auctionID] = true
    end
    local saved = run.marketByKey[A.Key(run.current.key)]
    if saved then
        saved.price, saved.quantity, saved.checked, saved.seen = run.currentMinimum, run.currentQuantity, true, time()
        saved.commodity=run.current.commodity
        saved.listingBid,saved.listingBuyout=run.currentListingPrices.listingBid,run.currentListingPrices.listingBuyout or false
        saved.name = A.ResolveName(saved.key, saved.link, saved.name)
    end
    run.checked = run.checked + 1
    run.consecutiveFailures=0
    run.phase = "search"
    self:NextSearch()
end

function S:Finish()
    local run = self.run
    if run.method == "bulk" then
        run.phase, run.finalizeIndex = "finalize", run.finalizeIndex or 1
        run.bulkObservedAt=run.bulkObservedAt or time()
        local budget = A.WorkBudget(250, 2)
        while run.finalizeIndex <= #run.catalogue and budget() do
            local saved = run.catalogue[run.finalizeIndex]
            local total = run.bulkTotals[A.Key(saved.key)]
            if total then
                saved.price, saved.quantity, saved.checked, saved.bulk = total.price, total.quantity, true, true
                saved.listingBid,saved.listingBuyout=total.listingBid,total.listingBuyout or false
                saved.seen = run.bulkObservedAt; run.checked = run.checked + 1
            end
            run.finalizeIndex = run.finalizeIndex + 1
        end
        if run.finalizeIndex <= #run.catalogue then return end
    end
    self.run = nil
    A.offers, A.prices = run.offers, run.prices
    A.marketSnapshot = run.catalogue
    local complete=run.skipped==0 and (run.gearSummary or (run.method~="candidates" and not run.gearOnly) or run.sourceComplete==true)
    A.snapshot = {startedAt = run.startedAt, completedAt = time(), complete = complete,
        reason=(run.method=="candidates" or run.gearOnly and not run.gearSummary) and not run.sourceComplete and "Source market scan is partial" or nil,
        marketCount = run.marketCount, checked = run.checked, skipped = run.skipped,
        unsupported = run.unsupported or 0, metadataMissing = run.metadataMissing, fullMarket = run.fullMarket,
        method = run.method, bulkListings = run.bulkCount, archiveID = run.archiveID,
        lastSkip = run.lastSkip, bulkFallbackReason = run.bulkFallbackReason, networkFailures = run.networkFailures,
        sourceScanID=run.sourceScanID,sourceScope=run.sourceScope,sourceAt=run.sourceAt,sourceComplete=run.sourceComplete,
        candidateExcluded=run.candidateExcluded,candidateUncertain=run.candidateUncertain,candidateSettings=run.candidateSettings,
        gearOnly=run.gearOnly,gearSummary=run.gearSummary,materialPricesAt=run.materialPricesAt}
    if A.Market then A.Market:PruneHistory() end
    if A.SaveScan then A.SaveScan() end
    if run.fullMarket and A.QueueTabPreload then A.QueueTabPreload() end
    if run.gearSummary then
        A.BuildDEPreview(true)
        return
    end
    if A.RequestDERebuild then A.RequestDERebuild() end
    if run.method == "summary" then
        report((run.bulkFallbackReason and run.bulkFallbackReason.." " or "")..string.format("Market updated: %d variants saved to 90-day price history. Open an item to check current listings.",run.marketCount))
        return
    elseif run.gearOnly then
        report(string.format("%s gear refresh: %d gear checks, %d skipped. Material prices reused (%s). Update market to discover new gear variants.",
            complete and "Complete" or "Partial",run.checked,run.skipped,A.PriceAge(run.materialPricesAt)))
        return
    elseif run.method == "candidates" then
        report(string.format("%s DE check: %d queries; %d ruled out by saved prices; %d skipped. Source market: %s. Find DE profits uses saved prices; Verify candidates updates live prices.",
            complete and "Complete" or "Partial",run.checked,run.candidateExcluded,run.skipped,(run.sourceComplete and "" or "Partial; ")..A.PriceAge(run.sourceAt)))
        if A.CheckDealAlerts then A.pendingDealAlerts=true end
        return
    end
    report(string.format("%s: %d market variants; %d " .. (run.method == "bulk" and "bulk-priced variants" or "detailed searches") .. "; %d skipped. %d opportunities.",
        run.skipped == 0 and "Scan finished" or "Partial scan", run.marketCount, run.checked,
        run.skipped, #(A.rows or {})))
    if A.CheckDealAlerts then A.pendingDealAlerts = true end
end

-- Advance bounded, local work on spare frames. Loading retries and all
-- requests still use the ordinary polling interval and server throttle.
function S:HasLocalWork()
    local r=self.run
    if not r then return false end
    local phase=r.phase
    return phase=="summary" or phase=="prepare_candidates" or phase=="gear_catalogue" or phase=="finalize"
        or phase=="read" and r.readIndex<=r.readCount
        or phase=="bulk_read" and r.bulkIndex<r.bulkCount
        or phase=="candidate_filter" and r.candidateIndex>1
        or phase=="classify" and not r.metadataDeadline
end
function S:Tick()
    local run = self.run
    if not run then return end
    if not A.ahOpen then self:Stop("Auction house closed"); return end
    if InCombatLockdown and InCombatLockdown() then self:Stop("Combat started"); return end
    if run.phase=="prepare_candidates" then self:PrepareCandidatesTick();return end
    if run.phase=="gear_prices" then self:GearPricesTick();return end
    if run.phase=="gear_catalogue" then self:GearCatalogueTick();return end
    if run.phase=="candidate_filter" then self:FilterCandidatesTick();return end
    if run.phase=="prepare_bulk" then
        run.phase="bulk_wait";self:Queue("ReplicateItems");report("Requesting one bulk market snapshot; no per-item metadata pass is needed first.");return
    end
    if run.phase == "finalize" or run.phase == "summary" then self:Finish(); return end
    if run.phase == "classify" then self:ClassifyTick(); return end
    if run.phase == "read" then self:ReadTick(); return end
    if run.phase == "bulk_read" then self:ReadBulkTick(); return end
    local now = GetTime()
    if run.waiting and now - run.sentAt > (run.phase=="bulk_wait" and BULK_TIMEOUT or RESPONSE_TIMEOUT) then
        if run.phase == "bulk_wait" then run.bulkTimedOut=true;self:BulkFallback("Bulk request timed out or is on server cooldown.")
        elseif run.phase == "browse" then self:Stop("No browse response from server")
        else self:NetworkFailure("Search timed out") end
        return
    end
    local action = run.action
    if not action then return end
    -- The client can silently ignore SendSearchQuery while its key metadata
    -- is unavailable, even when the shared network throttle is ready.
    if action.name == "SendSearchQuery" and not AH.GetItemKeyInfo(action.args[1]) then
        run.keyWaitSince=run.keyWaitSince or now
        A.RequestItemData(action.args[1].itemID)
        if now-run.keyWaitSince>=20 then self:SkipCurrent("Search item metadata did not load within 20s") end
        return
    end
    run.keyWaitSince=nil
    if not AH.IsThrottledMessageSystemReady() then
        run.throttleSince=run.throttleSince or now
        if now-run.throttleSince>=THROTTLE_TIMEOUT then self:Stop("Auction server throttle stayed busy for 30s. Close and reopen the AH before scanning again") end
        return
    end
    run.throttleSince=nil
    -- Shared AH throttle plus a local ceiling of 75 requests per minute.
    if now - math.max(run.lastRequest, A.lastAHRequest or -1) < .8 or action.notBefore and now<action.notBefore then return end
    run.action = nil
    run.lastAction=action
    run.lastRequest, run.sentAt = now, now
    A.lastAHRequest = now
    run.waiting = run.phase == "bulk_wait" and "bulk_wait" or (run.phase == "browse" and "browse" or "search")
    if action.name == "ReplicateItems" then A.db.lastBulkRequest = time() end
    self.ownQuery = true
    local ok, result = pcall(AH[action.name], unpack(action.args))
    self.ownQuery = false
    if not ok and action.name == "ReplicateItems" then self:BulkFallback("Bulk scan unavailable: " .. tostring(result))
    elseif not ok then self:Stop("API error: " .. tostring(result))
    elseif self.run == run and result == true and run.waiting == "search" then
        self:SearchEvent(run.current.commodity, run.current.commodity and run.current.key.itemID or run.current.key)
    elseif self.run == run and result == true and run.waiting == "browse" then self:BrowseEvent()
    end
end

function S:InstallHooks()
    if self.hooked or not AH or not hooksecurefunc then return end
    self.hooked = true
    -- Another addon or the default UI can replace shared query data. Stop before
    -- accepting that data as part of our scan. No original functions are replaced.
    for _, name in ipairs({"SendBrowseQuery", "SendSearchQuery", "SendSellSearchQuery",
        "SearchForItemKeys", "SearchForFavorites", "RefreshItemSearchResults",
        "RefreshCommoditySearchResults", "RequestMoreBrowseResults",
        "RequestMoreItemSearchResults", "RequestMoreCommoditySearchResults", "ReplicateItems"}) do
        if type(AH[name]) == "function" then
            hooksecurefunc(AH, name, function()
                if name=="ReplicateItems" and A.db then A.db.lastBulkRequest=time() end
                if self.run and not self.ownQuery then self:Stop("Another AH search interrupted this scan") end
            end)
        end
    end
end
