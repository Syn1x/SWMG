local addonName, A = ...
function A.Milliseconds()
    return debugprofilestop and debugprofilestop() or GetTime() * 1000
end
-- Both limits apply: a slow client yields early; a static/mock clock still ends.
function A.WorkBudget(limit, milliseconds)
    local untilTime, count = A.Milliseconds() + (milliseconds or 2), 0
    return function()
        count = count + 1
        return count <= (limit or 400) and (count == 1 or A.Milliseconds() < untilTime)
    end
end
function A.RecordTiming(name, started)
    A.timings = A.timings or {}
    local t = A.timings[name] or {count = 0, total = 0, peak = 0}
    local elapsed = math.max(0, A.Milliseconds() - started)
    t.count, t.total, t.last, t.peak = t.count + 1, t.total + elapsed, elapsed, math.max(t.peak, elapsed)
    A.timings[name] = t
end
-- Bound derived results, never the saved prices or the searchable item
-- catalogue. Keep the cursor in each cache so house switches isolate them.
function A.CachePriceResult(cache,key,result,limit)
    if not cache[key] then
        local order=cache.order
        if not order then order={};cache.order=order end
        local cursor=cache.cursor or 1
        if order[cursor] then cache[order[cursor]]=nil end
        order[cursor]=key
        cache.cursor=cursor%limit+1
    end
    cache[key]=result
end
local function releaseOldViews()
    local snapshot=A.marketSnapshot
    if A.linkKeySource and A.linkKeySource~=snapshot then A.linkKeySource,A.linkKeyIndex=nil,nil end
    if A.itemNameQueue and A.itemNameQueue.source~=snapshot then A.itemNameQueue=nil end
    if A.scanViewCache and A.scanViewCache.source~=snapshot then A.scanViewCache=nil end
    if A.scanViewJob and A.scanViewJob.source~=snapshot then A.scanViewJob=nil end
    -- Drop error tokens that would otherwise keep an entire failed job
    -- alive indefinitely once the page was closed or the job superseded.
    local failures=A.taskFailures
    if failures then
        for k,v in pairs(failures) do
            if k~="db" and k~="scope" and v.retryAt and GetTime()>v.retryAt+60 then failures[k]=nil end
        end
    end
end
-- Failures are session-only and bounded. Backoff prevents a bad row from
-- throwing every frame while unrelated background work continues normally.
function A.RecordTaskError(name,err)
    local log=A.taskErrors
    if not log or log.db~=A.db or log.scope~=A.Market.scope then
        log={db=A.db,scope=A.Market.scope,rows={}};A.taskErrors=log
    end
    local message=tostring(err):match("[^\r\n]+") or "Unknown error"
    message=message:sub(1,240):gsub("|","||")
    local row=log.rows[#log.rows]
    if row and row.name==name and row.message==message then row.count=row.count+1;row.at=GetTime()
    else
        row={name=name,message=message,count=1,at=GetTime()};log.rows[#log.rows+1]=row
        if #log.rows>8 then table.remove(log.rows,1) end
    end
    A.uiRevision=(A.uiRevision or 0)+1
end
function A.RunBackgroundTask(name,token,fn,...)
    local state=A.taskFailures
    if not state or state.db~=A.db or state.scope~=A.Market.scope then
        state={db=A.db,scope=A.Market.scope};A.taskFailures=state
    end
    local failed=state[name]
    if failed and failed.token==token and failed.fn==fn and GetTime()<failed.retryAt then return false end
    local ok,result=pcall(fn,...)
    if ok then state[name]=nil;return true,result end
    local attempts=failed and failed.token==token and failed.fn==fn and failed.attempts+1 or 1
    state[name]={token=token,fn=fn,attempts=attempts,retryAt=GetTime()+math.min(30,2^math.min(attempts-1,5))}
    A.RecordTaskError(name,result)
    return false
end
function A.WithPriceExpiry(job,fn,...)
    local previous=A.priceExpiryJob
    A.priceExpiryJob=job
    local ok,result,reason=pcall(fn,...)
    A.priceExpiryJob=previous
    if not ok then error(result,0) end
    return result,reason
end
function A.ObservePriceExpiry(at,expiresAt)
    local job=A.priceExpiryJob
    if not job then return end
    local now=time()
    local function boundary(stamp)
        if stamp and stamp>now then job.refreshAt=math.min(job.refreshAt or math.huge,stamp) end
    end
    boundary(expiresAt)
    if type(at)=="number" then
        boundary(at+86401) -- stale display flag
        boundary(at+(A.HISTORY_SECONDS or 90*86400)+1)
        local hours=A.QualitySettings().maxAgeHours
        if hours>0 then boundary(at+hours*3600+1);boundary(at-60) end
    end
end
function A.DeferUIRefresh(name)
    if (A.uiBatchDepth or 0)>0 then
        A.pendingUIRefresh=A.pendingUIRefresh or {}
        A.pendingUIRefresh[name]=true
        return true
    end
    if A.pendingUIRefresh then A.pendingUIRefresh[name]=nil end
    return false
end
function A.BeginUIBatch()A.uiBatchDepth=(A.uiBatchDepth or 0)+1 end
function A.EndUIBatch()
    A.uiBatchDepth=math.max(0,(A.uiBatchDepth or 0)-1)
    if A.uiBatchDepth>0 then return end
    local pending=A.pendingUIRefresh;A.pendingUIRefresh=nil
    if not pending then return end
    local suite=pending.Suite and A.FrameVisible(A.suite)
    local profession=suite and A.suite.tab=="Profession"
    local de=suite and A.suite.tab=="Disenchant"
    if suite then A.RunBackgroundTask("Suite display",A.suite,A.RefreshSuite) end
    if pending.Professions and not profession and A.FrameVisible(A.professionPanel) then
        A.RunBackgroundTask("Profession display",A.professionPanel,A.RefreshProfessions)
    end
    if pending.DE and not de and A.FrameVisible(A.window) then A.RunBackgroundTask("DE display",A.window,A.Refresh) end
end
function A.LocalViewPreparing()
    if not A.FrameVisible(A.suite) then return false end
    local tab,P=A.suite.tab,A.Profession
    if tab=="Crafting" then return A.craftCatalogueJob~=nil end
    if tab=="Disenchant" then return A.dePreviewJob~=nil or A.deJob~=nil end
    if tab=="Shopping" then return A.Market.savedBrowse~=nil or A.Market.savedPriceJob~=nil end
    if tab=="History" then return A.historyOverviewJob~=nil end
    if tab=="GoldOverview" then return A.accountJob~=nil end
    if tab=="Profession" then
        local page=A.professionPanel and A.professionPanel.page
        return page=="First Aid" and P.firstAidJob~=nil or page=="Craft -> DE" and P.craftDEJob~=nil
            or page=="Writs" and P.writJob~=nil or page=="Crates" and P.crateJob~=nil
    end
    return false
end
-- Reuse the dispatch slots instead of allocating one table per job per frame.
local workQueue,workCount,maintenanceCursor,workFrame={},0,0,0
local function queue(name,token,priority)
    workCount=workCount+1
    local entry=workQueue[workCount] or {};workQueue[workCount]=entry
    entry.name,entry.token,entry.priority=name,token,priority
end
local function limited(parent,units,ms)
    local slice=A.WorkBudget(units,ms)
    return function()return slice() and parent()end
end
local function runWork(entry,budget)
    local previous=A.backgroundWorked;A.backgroundWorked=nil
    local start=A.detailUntil and GetTime()<A.detailUntil and A.Milliseconds()
    A.RunBackgroundTask(entry.name,entry.token,A[entry.name],budget)
    if start then A.RecordTiming("Task / "..entry.name,start) end
    local worked=A.backgroundWorked
    A.backgroundWorked=previous or worked
    if worked and entry.priority==1 and entry.name~="HistoryQuoteWork" then A.uiRevision=(A.uiRevision or 0)+1 end
end
local function maintenance(budget)
    local count=workCount
    local start=maintenanceCursor%math.max(1,count)
    for offset=1,count do
        local index=(start+offset-1)%count+1
        local entry=workQueue[index]
        if entry.priority==2 then
            if not budget() then return end
            runWork(entry,budget);maintenanceCursor=index
        end
    end
end
local function background()
    if not A.db then return end
    local M,P,now=A.Market,A.Profession,GetTime()
    local state=A.backgroundState
    -- Changes wake indexes immediately. The one-second fallback also catches
    -- expiration and externally replaced history tables without per-frame walks.
    local check=not state or state.db~=A.db or state.scope~=M.scope or state.archive~=A.archiveRevision
        or state.history~=A.historyRevision or state.market~=A.marketEstimateRevision or state.live~=M.history or now>=state.nextCheck
    local started=A.Milliseconds()
    if check then
        if not A.nextViewCleanup or now>=A.nextViewCleanup then
            releaseOldViews();A.nextViewCleanup=now+10
        end
        A.RunBackgroundTask("Market lookup",A.archiveRevision,A.SavedMarketIndex)
        A.RunBackgroundTask("History lookup",A.historyRevision,A.HistoryPending)
        state=state or {};A.backgroundState=state
        state.db,state.scope,state.archive,state.history,state.live,state.nextCheck=A.db,M.scope,A.archiveRevision,A.historyRevision,M.history,now+1
        state.market=A.marketEstimateRevision
    end
    local suiteVisible=A.FrameVisible(A.suite)
    local scanView=A.scanViewJob and suiteVisible and A.suite.tab=="Scan"
    local craftDE=P.craftDEJob and A.CraftDEVisible()
    local writs=P.writJob and A.WritsVisible()
    local crates=P.crateJob and A.CratesVisible()
    local firstAid=P.firstAidJob and A.FirstAidVisible()
    local crafting=A.craftCatalogueJob and A.CraftCatalogueVisible()
    local vendor=A.vendorFlipJob and suiteVisible and A.suite.tab=="VendorFlips"
    local bargains=A.vendorBargainJob and suiteVisible and A.suite.tab=="Deals" and A.DealMode()=="Vendor bargains"
    local cache=A.dePreviewCache
    local deVisible=A.DEVisible()
    local de=A.deJob and (not A.deJob.visibleOnly or deVisible) and A.deJob
    local preview=A.dePreviewJob and (not A.dePreviewJob.visibleOnly or deVisible) or cache and deVisible
        and (check or state.preview~=cache or cache.retry or cache.head<=cache.tail and now>=(A.nextDEPreview or 0) or now>=(cache.nextPoll or 0))
    local history=A.archiveIndex and not A.archiveIndex.ready
    local insights=A.insightJob and A.InsightsVisible()
    local overview=A.historyOverviewJob and suiteVisible and A.suite.tab=="History"
    local market=A.savedMarketIndex and not A.savedMarketIndex.ready
    local savedPrices=M.savedPriceJob and not M:Busy() and not M.pending
    local savedBrowse=M.savedBrowse or M.savedBrowseDeferred and not history and M.view=="savedCatalogue" and not M:Busy() and not M.pending
        and M.savedBrowseDeferred
    local batch=A.deBatchJob or A.deBatchPending
    local retention=A.retentionNeeded or A.retentionJob
    local storage=A.storageJob or A.storageCleanupNeeded or A.storageQueue and #A.storageQueue>0
    local deals=A.dealJob and (not A.dealJob.preload or suiteVisible and A.suite.tab=="Deals" or A.pendingDealAlerts)
    local home=A.homeJob and (not A.homeJob.preload or suiteVisible and A.suite.tab=="Home")
    local changes=A.homeScanJob and suiteVisible and A.suite.tab=="Home" and A.suite.home and not A.suite.home.showOpportunities
    local deCache=A.db.deItemCache
    local compact=deCache and deCache.items and deCache.format~=2
    if not (A.loadJob or market or savedBrowse or savedPrices or scanView or preview or history or overview or de or batch
        or A.vendorCapture or vendor or bargains or craftDE or writs or crates or firstAid or crafting or deals or home or changes or compact or A.accountJob or storage or retention or A.pendingDealAlerts or A.tabPreload or insights) then return end
    workCount=0
    if A.loadJob then queue("LoadWork",A.loadJob,0) end
    if market then queue("SavedMarketWork",A.savedMarketIndex,0) end
    if history then
        queue("HistoryWork",A.archiveIndex,0)
        local quotes=A.archiveIndex.quotes
        if quotes and (quotes.dirty or quotes.first<=quotes.last) then queue("HistoryQuoteWork",quotes,1) end
    end
    if savedBrowse then queue("SavedBrowseWork",savedBrowse,suiteVisible and A.suite.tab=="Shopping" and 1 or 2) end
    if savedPrices then queue("SavedBrowsePriceWork",M.savedPriceJob,suiteVisible and A.suite.tab=="Shopping" and 1 or 2) end
    if scanView then queue("ScanViewWork",A.scanViewJob,1) end
    if preview then state.preview=cache;queue("DEPreviewWork",A.dePreviewJob or cache,A.FrameVisible(A.window) and 1 or 2) end
    if insights then queue("MarketInsightsWork",A.insightJob,1) end
    if overview then queue("HistoryOverviewWork",A.historyOverviewJob,1) end
    if de then queue("DEWork",de,deVisible and 1 or 2) end
    if batch then queue("DEBatchWork",A.deBatchJob,(A.FrameVisible(A.window) or craftDE) and 1 or 2) end
    if A.vendorCapture then queue("VendorCaptureWork",A.vendorCapture,2) end
    if vendor then queue("VendorFlipWork",A.vendorFlipJob,1) end
    if bargains then queue("VendorBargainWork",A.vendorBargainJob,1) end
    if craftDE then queue("CraftDEWork",P.craftDEJob,1) end
    if writs then queue("WritWork",P.writJob,1) end
    if crates then queue("CrateWork",P.crateJob,1) end
    if firstAid then queue("FirstAidWork",P.firstAidJob,1) end
    if crafting then queue("CraftCatalogueWork",A.craftCatalogueJob,1) end
    if deals then queue("DealWork",A.dealJob,suiteVisible and A.suite.tab=="Deals" and 1 or 2) end
    if home then queue("HomeWork",A.homeJob,suiteVisible and A.suite.tab=="Home" and 1 or 2) end
    if changes then queue("HomeScanWork",A.homeScanJob,1) end
    if compact then queue("CompactDECacheWork",deCache,2) end
    if A.accountJob then queue("AccountWork",A.accountJob,suiteVisible and (A.AccountingPages[A.suite.tab] or A.suite.tab=="SaleHistory") and 1 or 2) end
    if retention then queue("HistoryRetentionWork",A.retentionJob,2) end
    if storage then queue("StorageWork",A.storageJob,2) end
    if A.tabPreload then queue("TabPreloadWork",A.tabPreload,2) end
    local budget=A.WorkBudget(1200,3)
    workFrame=workFrame+1
    -- Reserve a small rotating maintenance slice every fourth frame so an
    -- open page cannot starve storage or hidden-tab preloading indefinitely.
    local reserved=workFrame%4==0
    if reserved then maintenance(limited(budget,100,.4)) end
    local dependencies=limited(budget,400,1)
    for i=1,workCount do if workQueue[i].priority==0 then runWork(workQueue[i],dependencies) end end
    for i=1,workCount do if workQueue[i].priority==1 then runWork(workQueue[i],budget) end end
    -- Views waiting for history consume almost none of their budget. Give
    -- that unused time back to their dependencies instead of leaving them
    -- capped at 1ms for the entire cold archive. Reuse the SAME 3ms/1200-row
    -- frame budget; visible work and the reserved maintenance slice keep their turns.
    for i=1,workCount do
        if workQueue[i].priority==0 and budget() then runWork(workQueue[i],budget) end
    end
    if not reserved then maintenance(budget) end
    -- Do not retain large completed job graphs in dispatch slots. Keep tokens
    -- through both passes so a failed worker retains its normal retry backoff.
    for i=1,#workQueue do workQueue[i].token=nil end
    local waiting=A.dealCache
    if A.pendingDealAlerts and not A.dealJob and not A.CurrentPricesPending()
        and not (waiting and waiting.pendingPrices and waiting.revision==A.AnalyticsRevision()) then
        A.pendingDealAlerts = nil; A.RunBackgroundTask("Deal alerts",A.historyRevision,A.CheckDealAlerts)
    end
    if A.backgroundWorked then
        A.RecordTiming("Background slice", started); A.backgroundWorked = nil
    end
end
local function changed(owner,...)
    local state=owner.faRefreshState
    if not state then state={};owner.faRefreshState=state end
    local dirty=false
    for i=1,select("#",...) do
        local value=select(i,...)
        if state[i]~=value then dirty=true;state[i]=value end
    end
    return dirty
end
function A.UIRefreshNeeded(owner,live)
    local M,P=A.Market,A.Profession
    local dirty=changed(owner,A.db,M.scope,A.uiRevision,A.archiveRevision,A.historyRevision,A.inventoryRevision,
        A.recipeRevision,A.learningRevision,A.qualityRevision,A.itemNameRevision,A.itemDataRevision,A.marketEstimateRevision,
        A.ledgerRevision,A.workflowRevision,P.revision,A.status,M.status,P.status,A.craftingStatus,A.Mailbox.status,
        A.marketSnapshot,A.rows,A.snapshot,M.rows,M.owned,M.bags,A.loadJob,A.deJob,A.dePreviewJob,
        A.homeJob,A.accountJob,A.dealJob,A.scanViewJob,A.historyOverviewJob,M.pending,M.job,M.sequence,A.Scanner.run,
        P.importJob,P.resale,P.craftDEJob,P.firstAidJob,P.writJob,P.crateJob,A.craftCatalogueJob,A.profilePreview,A.transferPreview,A.budgetSpent,A.ahOpen,
        A.dealCache,A.vendorBargainCache,A.vendorFlipCache,owner.tab,owner.page,math.floor(time()/60),
        owner.tab=="Sniper" and A.SniperPreviewFresh(owner.sniper))
    return live or dirty
end
function A.BackgroundTick()
    A.BeginUIBatch()
    local p = C_AddOnProfiler
    if A.profileUntil and GetTime() < A.profileUntil and p and type(p.MeasureCall) == "function" then
        local ok, result = pcall(p.MeasureCall, background)
        if ok and type(result) == "table" then
            local sample = A.allocationSample
            sample.calls = sample.calls + 1
            sample.bytes = sample.bytes + (tonumber(result.allocatedBytes) or 0)
            sample.freed = sample.freed + (tonumber(result.deallocatedBytes) or 0)
        else A.profileUntil = nil; A.profileStatus = "Detailed profiler unavailable; local timings remain active." end
    else A.RunBackgroundTask("Background dispatcher",A.db,background) end
    A.EndUIBatch()
end
function A.StartPerformanceSample()
    A.detailUntil=GetTime()+15
    for k in pairs(A.timings or {}) do if k:find("^Task / ") then A.timings[k]=nil end end
    if C_AddOnProfiler and type(C_AddOnProfiler.MeasureCall) == "function" then
        A.profileUntil, A.allocationSample = GetTime() + 15, {calls = 0, bytes = 0, freed = 0}
        A.profileStatus = nil
    else A.profileStatus = "Local task timings only. Client allocation profiler unavailable." end
end
local function showTimings(lines,prefix,title)
    local rows={}
    for name,t in pairs(A.timings or {}) do
        if name:sub(1,#prefix)==prefix then rows[#rows+1]={name=name:sub(#prefix+1),t=t} end
    end
    if #rows==0 then return end
    table.sort(rows,function(a,b) return a.t.peak>b.t.peak end)
    lines[#lines+1]=title
    for i=1,math.min(#rows,5) do
        local row=rows[i]
        lines[#lines+1]=string.format("  %s   %.2f ms average   %.2f ms peak   %d calls",
            row.name,row.t.total/row.t.count,row.t.peak,row.t.count)
    end
end
local function metric(name)
    local p, e = C_AddOnProfiler, Enum and Enum.AddOnProfilerMetric
    if not p or not p.GetAddOnMetric or not e or e[name] == nil then return end
    if p.IsEnabled then local ok, enabled = pcall(p.IsEnabled); if not ok or not enabled then return end end
    local ok, value = pcall(p.GetAddOnMetric, addonName, e[name])
    if ok and type(value) == "number" then return value end
end
function A.PerformanceText()
    -- Only called on Diagnostics. Memory collection is throttled, never on hover.
    local stamp = GetTime()
    if not A.nextMemorySample or stamp >= A.nextMemorySample then
        A.nextMemorySample = stamp + 10
        local update = C_AddOns and C_AddOns.UpdateAddOnMemoryUsage or UpdateAddOnMemoryUsage
        local read = C_AddOns and C_AddOns.GetAddOnMemoryUsage or GetAddOnMemoryUsage
        if type(update) == "function" then pcall(update) end
        if type(read) == "function" then local ok, kb = pcall(read, addonName); if ok and type(kb) == "number" then A.addonMemoryKB = kb end end
    end
    local recent, peak, slow = metric("RecentAverageTime"), metric("PeakTime"), metric("CountTimeOver50Ms")
    local text = {"Performance (this session)", recent and string.format("Client CPU: recent %.2f ms/tick | peak %.2f ms | >50 ms ticks %d", recent, peak or 0, slow or 0)
        or "Client CPU profiler unavailable in this build; local timings below.",
        A.addonMemoryKB and string.format("Addon memory: %.2f MiB (sampled every 10s here)", A.addonMemoryKB / 1024) or "Addon memory counter unavailable."}
    for _, name in ipairs({"Background slice", "DE rebuild", "Table sort", "Scan slice", "Tab preload"}) do
        local t = A.timings and A.timings[name]
        if t then text[#text + 1] = string.format("%s: last %.2f / avg %.2f / peak %.2f ms (%d calls)", name, t.last, t.total / t.count, t.peak, t.count) end
    end
    text[#text + 1] = "Local timings measure work slices, not FPS or server latency."
    showTimings(text,"Tab / ","Slowest tab draws this session")
    if A.detailUntil then
        text[#text+1]=stamp<A.detailUntil and "Sampling background tasks..." or "Last 15-second sample"
        showTimings(text,"Task / ","Slowest background tasks")
    end
    local d=A.costChecks
    if d and d.state==A.FeatureState() then
        text[#text+1]=string.format("Crafts this session   %d fully priced   %d incomplete   %d unmatched",
            d.complete or 0,d.partial or 0,d.missed or 0)
        text[#text+1]=string.format("Cost gaps   %d listings   %d sales   %d ambiguous returns",
            d.posts or 0,d.sales or 0,d.returns or 0)
        if d.last then text[#text+1]="Latest cost gap   "..d.last end
    end
    if type(ForeverDisenchantDB)=="table" and type(ForeverDisenchantDB.bytes)=="number" then
        text[#text+1]=string.format("Saved data at login   %.1f MiB",ForeverDisenchantDB.bytes/1048576)
    end
    if A.allocationSample then
        local s = A.allocationSample
        text[#text + 1] = string.format("%s background sample: allocated %.2f / freed %.2f MiB (%d slices)",
            A.profileUntil and stamp < A.profileUntil and "Recording" or "Last", s.bytes / 1048576, s.freed / 1048576, s.calls)
    elseif A.profileStatus then text[#text + 1] = A.profileStatus end
    text[#text + 1] = A.HistoryPending and A.HistoryPending() and "Preparing history index..." or "History index ready."
    if A.deJob then text[#text + 1] = string.format("DE analysis: %d / %d offers", A.deJob.index - 1, #A.deJob.source) end
    if A.storageJob then text[#text + 1] = "Compacting saved scans in the background (original kept until verified)." end
    local errors=A.taskErrors
    if errors and errors.db==A.db and errors.scope==A.Market.scope and #errors.rows>0 then
        text[#text+1]="Recent task errors (this session; automatic retries are limited):"
        for i=math.max(1,#errors.rows-2),#errors.rows do
            local r=errors.rows[i]
            text[#text+1]=r.name.." ("..r.count.."x): "..r.message
        end
    end
    return table.concat(text, "\n")
end
