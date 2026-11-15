local _, A = ...
-- Age-sensitive DE signatures include the current minute. Recheck them after
-- the other pages so a minute boundary during warmup cannot waste that cache.
local stages={"Scan","Disenchant","Crafting","Craft -> DE","History","VendorFlips","Deals","Home","Disenchant"}
local function visible(tab)
    return A.FrameVisible(A.suite) and A.suite.tab==tab
end
local function cancel()
    A.tabPreload,A.dePreviewWarm,A.dePreloadedPreview=nil,nil,nil
    if A.dealJob and A.dealJob.preload and not visible("Deals") and not A.pendingDealAlerts then A.dealJob=nil end
    if A.homeJob and A.homeJob.preload and not visible("Home") then A.homeJob=nil end
    if A.vendorBargainJob and A.vendorBargainJob.preload and not visible("Deals") then A.vendorBargainJob=nil end
end
-- Merge sorting also yields: the final publication cannot hide a large sort.
function A.PreloadSort(job,budget,before)
    local n=#job.rows
    local s=job.preloadSort
    if not s then s={width=1,left=1,buffer={}};job.preloadSort=s end
    while budget() do
        if s.width>=n then job.preloadSort=nil;return true end
        for _=1,8 do
            if s.left>n then
                job.rows,s.buffer=s.buffer,job.rows;s.width,s.left=s.width*2,1;break
            end
            if not s.write then
                s.mid=math.min(n,s.left+s.width-1);s.finish=math.min(n,s.left+2*s.width-1)
                s.a,s.b,s.write=s.left,s.mid+1,s.left
            end
            if s.b>s.finish or s.a<=s.mid and not before(job.rows[s.b],job.rows[s.a]) then
                s.buffer[s.write]=job.rows[s.a];s.a=s.a+1
            else s.buffer[s.write]=job.rows[s.b];s.b=s.b+1 end
            s.write=s.write+1
            if s.write>s.finish then s.left,s.write=s.left+2*s.width,nil end
        end
    end
end
function A.QueueTabPreload()
    local source=A.LatestMarketRecord()
    if not source then return end
    cancel()
    A.tabPreload={source=source,scope=A.Market.scope,state=A.FeatureState(),stage=1,started=GetTime()}
end
local function step(p,budget)
    local P=A.Profession
    local stage=stages[p.stage]
    if stage=="Scan" then
        -- Never switch the global snapshot away from a DE or archived view.
        if A.snapshot and not A.snapshot.preview and A.snapshot.archiveID==p.source.id
            and (A.snapshot.ownerScope or A.Market.scope)==(p.source.ownerScope or A.Market.scope) then
            local _,pending=A.ScanViewRows(A.suite and A.suite.scanQuery or p.state.filters.scan or "",true)
            if pending or A.scanViewJob then
                if not visible("Scan") then A.ScanViewWork(budget,true) end
                return not A.scanViewJob
            end
        end
        return true
    elseif stage=="Disenchant" then
        if A.FrameVisible(A.window) or visible("Disenchant") then
            A.dePreviewWarm=nil
            return not (A.dePreviewJob or A.deJob)
        end
        local source=A.LatestDECatalogue()
        if not source or source.meta.method~="summary" and not source.meta.gearSummary then return true end
        -- A tab opened during warmup owns its foreground job and finished cache.
        if A.dePreviewJob then return false end
        local view=A.dePreloadedPreview
        if not view and A.dePreviewCache and A.dePreviewCache.source==source then
            A.dePreviewWarm=nil;view=A.dePreviewCache
        end
        if not view or view.source~=source then
            if not A.dePreviewWarm or A.dePreviewWarm.source~=source then A.BuildDEPreview(false,nil,true) end
            if A.dePreviewWarm then A.DEPreviewWork(budget,A.dePreviewWarm) end
            return false
        end
        A.DEPreviewWarmMetadata(view,budget)
        if view.retry or view.head<=view.tail then return false end
        local q=view.valuation
        if not q or q.signature~=A.DESignature(view.prices) then q=A.NewDEPreload(view);view.valuation=q end
        if not q.done then A.DEWork(budget,q) end
        return q.done
    elseif stage=="Crafting" then
        local _,_,pending=A.CraftingRows(p.state.filters.crafting,true)
        if pending and not A.CraftCatalogueVisible() then A.CraftCatalogueWork(budget,true) end
        return not pending or not A.craftCatalogueJob
    elseif stage=="Craft -> DE" then
        local v=A.professionPanel
        local query=v and v.choiceState==p.state and v.page=="Craft -> DE" and v.queryText or P:CraftDESearch()
        local _,_,pending=P:CraftDERows(query,A.ViewChoice("craftDEAccess","All recipes"))
        if pending and not A.CraftDEVisible() then A.CraftDEWork(budget,true) end
        return not pending or not P.craftDEJob
    elseif stage=="History" then
        local _,pending=A.ArchivedHistoryRows(true)
        if pending and not visible("History") then A.HistoryOverviewWork(budget,true) end
        return not pending or not A.historyOverviewJob
    elseif stage=="VendorFlips" then
        local _,_,pending=A.VendorFlipRows(p.state.filters.vendorFlips)
        if pending and not visible("VendorFlips") then A.VendorFlipWork(budget,true) end
        return not pending or not A.vendorFlipJob
    elseif stage=="Deals" then
        A.FindDeals(true)
        if A.dealJob and not visible("Deals") then A.dealJob.preload=true;A.DealWork(budget) end
        local _,_,pending=A.VendorBargainRows()
        if A.vendorBargainJob and (not visible("Deals") or A.DealMode()~="Vendor bargains") then
            A.vendorBargainJob.preload=true;A.VendorBargainWork(budget,true)
        end
        return not A.dealJob and (not pending or not A.vendorBargainJob)
    elseif stage=="Home" then
        A.HomeData()
        if A.homeJob and not visible("Home") then A.homeJob.preload=true;A.HomeWork(budget) end
        return not A.homeJob
    end
    return true
end
function A.TabPreloadWork(sharedBudget)
    local p=A.tabPreload;if not p then return end
    if p.scope~=A.Market.scope or p.state~=A.FeatureState() or p.source~=A.LatestMarketRecord() then
        cancel();return
    end
    if A.Scanner:Busy() or A.Market:Busy() or A.Market.pending or A.Mailbox.job
        or InCombatLockdown and InCombatLockdown() then return end
    if A.loadJob or A.HistoryPending() or A.savedMarketIndex and not A.savedMarketIndex.ready then return end
    if not sharedBudget() then return end
    local started=A.Milliseconds()
    local slice=A.WorkBudget(128,.5)
    local function budget()return slice() and sharedBudget()end
    -- Preparation publishes caches, never opens UI or changes the selected tab.
    -- Hidden slices should not repaint the active page on every iteration.
    local foreground=A.backgroundWorked
    if step(p,budget) then p.stage=p.stage+1 end
    A.backgroundWorked=foreground
    A.RecordTiming("Tab preload",started)
    if p.stage>#stages then A.tabPreload=nil end
end
