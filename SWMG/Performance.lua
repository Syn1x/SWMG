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
        A.SavedMarketIndex();A.HistoryPending()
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
    local preview=A.dePreviewJob or cache and A.FrameVisible(A.window)
        and (check or state.preview~=cache or cache.retry or cache.head<=cache.tail and now>=(A.nextDEPreview or 0) or now>=(cache.nextPoll or 0))
    local history=A.archiveIndex and not A.archiveIndex.ready
    local insights=A.insightJob and A.InsightsVisible()
    local overview=A.historyOverviewJob and suiteVisible and A.suite.tab=="History"
    local market=A.savedMarketIndex and not A.savedMarketIndex.ready
    local savedPrices=M.savedPriceJob and not M:Busy() and not M.pending
    local batch=A.deBatchJob or A.deBatchPending
    local storage=A.storageJob or A.storageCleanupNeeded or A.storageQueue and #A.storageQueue>0
    local deals=A.dealJob and (not A.dealJob.preload or suiteVisible and A.suite.tab=="Deals" or A.pendingDealAlerts)
    local home=A.homeJob and (not A.homeJob.preload or suiteVisible and A.suite.tab=="Home")
    if not (A.loadJob or market or M.savedBrowse or savedPrices or scanView or preview or history or overview or A.deJob or batch
        or A.vendorCapture or vendor or bargains or craftDE or writs or crates or firstAid or crafting or deals or home or A.accountJob or storage or A.pendingDealAlerts or A.tabPreload or insights) then return end
    local budget=A.WorkBudget(1200,3)
    if A.loadJob then A.LoadWork(budget) end
    if market then A.SavedMarketWork(budget) end
    if M.savedBrowse then A.SavedBrowseWork(budget) end
    if savedPrices then A.SavedBrowsePriceWork(budget) end
    if scanView then A.ScanViewWork(budget) end
    if preview then state.preview=cache;A.DEPreviewWork(budget) end
    if history then A.HistoryWork(budget) end
    if insights then A.MarketInsightsWork(budget) end
    if overview then A.HistoryOverviewWork(budget) end
    if A.deJob then A.DEWork(budget) end
    if batch then A.DEBatchWork(budget) end
    if A.vendorCapture then A.VendorCaptureWork(budget) end
    if vendor then A.VendorFlipWork(budget) end
    if bargains then A.VendorBargainWork(budget) end
    if craftDE then A.CraftDEWork(budget) end
    if writs then A.WritWork(budget) end
    if crates then A.CrateWork(budget) end
    if firstAid then A.FirstAidWork(budget) end
    if crafting then A.CraftCatalogueWork(budget) end
    if deals then A.DealWork(budget) end
    if home then A.HomeWork(budget) end
    if A.accountJob then A.AccountWork(budget) end
    if storage then A.StorageWork(budget) end
    if A.pendingDealAlerts and not A.HistoryPending() and not A.dealJob then
        A.pendingDealAlerts = nil; A.CheckDealAlerts()
    end
    if A.tabPreload then A.TabPreloadWork(budget) end
    if A.backgroundWorked then
        A.RecordTiming("Background slice", started); A.backgroundWorked = nil
        A.uiRevision=(A.uiRevision or 0)+1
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
        P.importJob,P.resale,P.craftDEJob,A.craftCatalogueJob,A.profilePreview,A.transferPreview,A.budgetSpent,A.ahOpen,
        owner.tab,owner.page,math.floor(time()/60))
    return live or dirty
end
function A.BackgroundTick()
    local p = C_AddOnProfiler
    if A.profileUntil and GetTime() < A.profileUntil and p and type(p.MeasureCall) == "function" then
        local ok, result = pcall(p.MeasureCall, background)
        if ok and type(result) == "table" then
            local sample = A.allocationSample
            sample.calls = sample.calls + 1
            sample.bytes = sample.bytes + (tonumber(result.allocatedBytes) or 0)
            sample.freed = sample.freed + (tonumber(result.deallocatedBytes) or 0)
        else A.profileUntil = nil; A.profileStatus = "Detailed profiler unavailable; local timings remain active." end
    else background() end
end
function A.StartPerformanceSample()
    if C_AddOnProfiler and type(C_AddOnProfiler.MeasureCall) == "function" then
        A.profileUntil, A.allocationSample = GetTime() + 15, {calls = 0, bytes = 0, freed = 0}
        A.profileStatus = nil
    else A.profileStatus = "Detailed profiler unavailable in this client." end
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
    if A.allocationSample then
        local s = A.allocationSample
        text[#text + 1] = string.format("%s background sample: allocated %.2f / freed %.2f MiB (%d slices)",
            A.profileUntil and stamp < A.profileUntil and "Recording" or "Last", s.bytes / 1048576, s.freed / 1048576, s.calls)
    elseif A.profileStatus then text[#text + 1] = A.profileStatus end
    text[#text + 1] = A.HistoryPending and A.HistoryPending() and "Preparing history index..." or "History index ready."
    if A.deJob then text[#text + 1] = string.format("DE analysis: %d / %d offers", A.deJob.index - 1, #A.deJob.source) end
    if A.storageJob then text[#text + 1] = "Compacting saved scans in the background (original kept until verified)." end
    return table.concat(text, "\n")
end
