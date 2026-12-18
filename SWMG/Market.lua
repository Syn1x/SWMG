local _, A = ...
local AH = C_AuctionHouse
local M = {rows = {}, owned = {}, bags = {}, serial = 0}
A.Market = M
local SNIPER_RESPONSE_SECONDS=8
local SNIPER_RECHECK_SECONDS=2

local function copyKey(k)
    return {itemID = k.itemID, itemLevel = k.itemLevel or 0,
        itemSuffix = k.itemSuffix or 0, battlePetSpeciesID = k.battlePetSpeciesID or 0}
end
M.CopyKey = copyKey
local function valid(n, minimum, maximum)
    return type(n) == "number" and n == n and n >= minimum and n <= maximum
end
function M:Status(text)
    self.status = text
    if A.CaptureTradeProgressStatus then A.CaptureTradeProgressStatus(text) end
    if A.suite then
        local row=A.suite.selected
        A.suite.inlineStatus={tab=A.suite.tab,row=row,recipeID=row and row.recipe and row.recipe.id,text=text}
    end
    -- DE actions use the same transaction engine; keep its feedback visible
    -- on that page as well as in the Shopping status line.
    if A.suite and A.suite.tab=="Disenchant" then A.status=text end
    local suiteVisible=A.FrameVisible(A.suite)
    local professionVisible=A.FrameVisible(A.professionPanel) and (suiteVisible and A.suite.tab=="Profession"
        or A.FrameVisible(A.professionHost))
    -- Profession pages hide the suite footer. Deliver blocked requests and
    -- server failures to the status line the user can actually see there.
    if professionVisible then A.Profession.status=text end
    if not self.pumpingSequence then
        if A.RefreshSuite and suiteVisible then A.RefreshSuite() end
        if professionVisible and A.FrameVisible(A.professionHost) then A.RefreshProfessions() end
    end
end
function M:Busy() return self.job ~= nil or self.sequence ~= nil or self.materialPricing ~= nil end
function M:Ready(allowCancelBatch)
    if not A.ahOpen then self:Status("Open the auction house first."); return false end
    if self.deferredHouse~=nil then self:Status("Finishing the previous auction house visit."); return false end
    if InCombatLockdown() then self:Status("Leave combat first."); return false end
    if A.cancelUndercutBatch and not allowCancelBatch then self:Status("Finish or stop the cancellation batch first.");return false end
    if A.Scanner:Busy() or self:Busy() or self.pending then
        self:Status("Finish or stop the current task first."); return false
    end
    return true
end
function M:Init()
    A.db.lists = type(A.db.lists) == "table" and A.db.lists or {}
    A.db.lists.Default = A.db.lists.Default or {}
    A.db.history = type(A.db.history) == "table" and A.db.history or {}
    self.listName = "Default"
    -- Conservative character scope also separates rulesets that share a realm name.
    self.scope = A.ResolveCharacterScope(tostring(GetCurrentRegion and GetCurrentRegion() or "?"),
        GetRealmName and GetRealmName(), UnitFactionGroup and UnitFactionGroup("player") or "?",
        UnitGUID and UnitGUID("player") or "?", select(4, GetBuildInfo()))
    if not self.scope then return false end
    A.db.history[self.scope] = A.db.history[self.scope] or {}
    self.history = A.db.history[self.scope]
    A.db.historyInterfaces = A.db.historyInterfaces or {}
    A.db.historyInterfaces[self.scope] = select(4, GetBuildInfo())
    if A.InitScanArchive then A.InitScanArchive() end
    return true
end
function M:PruneHistory()
    if A.PrunePriceHistory then A.PrunePriceHistory() end
end
function M:Remember(key, name, price, quantity, batch, observation)
    -- A completed empty search is an observation of no buyout offers. Keep it
    -- as a gap in history so older prices cannot masquerade as a current quote.
    -- Whole-auction copper is integral, but a stack's unit price can be less
    -- than one copper. Preserve that unit quote instead of keeping an old one.
    if not self.history or (price ~= nil and (not valid(price, 0, 1e14) or price <= 0)) or (price == nil and (quantity ~= 0 or batch)) then return end
    self:PruneHistory()
    if self.historyRef ~= self.history then
        self.historyRef, self.historyCount = self.history, 0
        for _ in pairs(self.history) do self.historyCount = self.historyCount + 1 end
    end
    local k, stamp = A.Key(key), time()
    if not self.history[k] then self.historyCount = self.historyCount + 1 end
    local h = self.history[k] or {key = copyKey(key), points = {}}
    h.name, h.price, h.quantity, h.seen = name, price, quantity or 0, stamp
    local point={at=stamp,price=price,quantity=quantity or 0,source="Live query"}
    if observation then point.source,point.basis,point.commodity=observation.source,observation.basis,observation.commodity end
    local market=observation and observation.market
    if market==nil and not batch and A.LatestMarketRecord then market=A.LatestMarketRecord() end
    if market then point.marketID,point.marketScope,point.marketAt=market.id,market.ownerScope or self.scope,market.meta.completedAt or market.meta.startedAt end
    h.points[#h.points + 1] = point
    self.history[k] = h
    if A.OnLiveQuote then A.OnLiveQuote(key) end
    A.historyRevision = (A.historyRevision or 0) + 1
    A.deValuationDirty=true
end
function M:HistoryRows()
    if A.ArchivedHistoryRows then return A.ArchivedHistoryRows() end
    local rows = {}
    for _, h in pairs(self.history or {}) do rows[#rows + 1] = h end
    table.sort(rows, function(a, b) return a.seen > b.seen end)
    return rows
end
function M:SaveList(name)
    name = (name or ""):match("^%s*(.-)%s*$")
    if name == "" or #name > 40 then self:Status("Use a list name of 1-40 characters."); return end
    A.db.lists[name] = A.db.lists[name] or {}
    self.listName = name
    A.SaveViewChoice("savedList",name)
    self:Status("Shopping list: " .. name)
end
function M:AddWatch(row, quantity, maximum)
    if self:Busy() then self:Status("Finish the current list check before editing the list."); return end
    if not row or not row.key then self:Status("Select an item first."); return end
    quantity, maximum = tonumber(quantity), tonumber(maximum)
    if not valid(quantity, 1, 100000) or quantity ~= math.floor(quantity)
        or not valid(maximum, 0, 1e12) then self:Status("Enter a whole quantity and a non-negative maximum price."); return end
    local list, k = A.db.lists[self.listName], A.Key(row.key)
    for i = #list, 1, -1 do if A.Key(list[i].key) == k then table.remove(list, i) end end
    list[#list + 1] = {key = copyKey(row.key), name = row.name, quantity = quantity, maximum = maximum,
        restock = A.FeatureState and A.FeatureState().restock or false}
    A.homeWatchRevision=(A.homeWatchRevision or 0)+1
    self:Status("Saved " .. (row.name or tostring(row.key.itemID)) .. " to " .. self.listName .. ".")
end
function M:ClearTrade(releaseQuote)
    local pending = self.pending
    if pending and pending.sniperOrder and not pending.sniperEnded then
        A.LogSniperActivity(pending.sniperOrder,"warning","Stopped",pending.state=="waiting" and "Local tracking ended before a receipt arrived."
            or "Order cleared before purchase confirmation.",pending.quantity,pending.total or pending.previewTotal or pending.maxTotal)
    end
    if pending and pending.shoppingOrder and pending.listingResult then pending.listingResult.shoppingOrder=nil end
    if pending then A.TradeProgressStop(pending) end
    self.ownTrade=false
    if pending and (pending.cancelBatch or pending.kind=="cancelUndercuts") then A.StopUndercutCancellation() end
    if pending and pending.craftOrder then A.StopCraftMaterialOrder() end
    self.pending = nil
    if pending and pending.kind=="commodity" and (releaseQuote or not pending.quoteEnded and pending.state~="waiting")
        and AH.CancelCommoditiesPurchase then AH.CancelCommoditiesPurchase() end
    if A.HideReview then A.HideReview() end
end
function M:Stop(reason)
    if A.suite then A.suite.undercutCheck=nil end
    local sniper=self.pending and self.pending.sniperOrder or self.job and self.job.sniperRequest
    if sniper then sniper.buyOnMatchUntil,sniper.blockedBuy=nil,nil end
    self.lastInteractiveKey=nil
    if self.result and self.result.shoppingOrder then
        local order=self.result.shoppingOrder
        self.result.shoppingMessage=string.format("Stopped. Bought %d of %d.",order.requested-order.remaining,order.requested)
        self.result.shoppingOrder=nil
        if A.suite and A.suite.tab=="Shopping" then A.suite.selected=nil end
    end
    local listRefresh=self.sequence and self.sequence.listRefresh and self.sequence
    local viewRefresh=self.job and self.job.viewRefresh
    if A.StopUndercutCancellation then A.StopUndercutCancellation() end
    if A.StopCraftMaterialOrder then A.StopCraftMaterialOrder() end
    if self.sequence and self.sequence.craftCandidates then
        A.craftCache=nil;A.craftRefreshRevision=(A.craftRefreshRevision or 0)+1
    end
    if self.sequence and self.sequence.undercuts then
        if self.ownedDirty then self.ownedDirty.saleSince=nil end
        for _,row in ipairs(self.owned) do if row.check=="Waiting" or row.check=="Checking" then row.check="Not checked" end end
    end
    self.job, self.sequence = nil, nil
    self.serial = self.serial + 1
    if self.pending and self.pending.state == "waiting" then
        self:Status("A transaction was already sent. Waiting for the server; stopping cannot undo it."); return
    end
    self:ClearTrade()
    if listRefresh then A.FinishListRefresh(listRefresh,reason or "Stopped");return end
    if viewRefresh then A.FinishViewRefresh(viewRefresh,reason or "Stopped");return end
    self:Status(reason or "Stopped. Refresh before trading.")
end
function M:Queue(name, ...)
    self.job.action = {name = name, args = {...}, at = GetTime()}
    self.job.waiting = false
end
function M:StartSequence(sequence, step, finished)
    sequence.index, sequence.advance, sequence.step, sequence.finished = 0, true, step, finished
    self.sequence = sequence
    self:PumpSequence(sequence)
end
function M:AdvanceSequence(sequence)
    if self.sequence ~= sequence then return end
    sequence.advance = true
    self:PumpSequence(sequence)
end
local function pumpSequence(self,sequence)
    local processed = 0
    -- An unavailable item can call back synchronously. Bound the work per
    -- update and never recurse once per list/recipe/auction entry.
    while self.sequence == sequence and sequence.advance and not self.job and processed < 20 do
        sequence.advance, sequence.index = false, sequence.index + 1
        local entry = sequence.entries[sequence.index]
        if not entry then self.sequence = nil; sequence.finished(sequence); break end
        processed = processed + 1
        sequence.step(entry, sequence)
    end
end
function M:ReadTaskFailed(sequence,err)
    A.RecordTaskError("Market callback",err)
    if self.sequence~=sequence and self.sequence~=nil then return end
    self.sequence,self.job=nil,nil;self.serial=self.serial+1
    if sequence and sequence.craftMaterials==A.craftMaterialOrder then A.StopCraftMaterialOrder() end
    if sequence and sequence.undercuts then
        for _,row in ipairs(self.owned) do if row.check=="Waiting" or row.check=="Checking" then row.check="Not checked" end end
    end
    local text="Price check interrupted. Saved prices kept; see Settings > Runtime checks."
    if sequence and sequence.listRefresh then A.listRefreshStatus={scope=self.scope,at=time(),text=text} end
    -- The outstanding transaction, if any, still needs its real server receipt.
    self:Status(text)
end
function M:PumpSequence(sequence)
    if self.sequence ~= sequence or self.pumpingSequence then return end
    self.pumpingSequence = true
    A.BeginUIBatch()
    local ok,err=pcall(pumpSequence,self,sequence)
    self.pumpingSequence = nil
    if not ok then self:ReadTaskFailed(sequence,err) end
    if A.RefreshSuite and A.FrameVisible(A.suite) then A.RefreshSuite() end
    A.EndUIBatch()
end
function M:Begin(kind, callback, key, commodity)
    self.lastInteractiveKey=nil
    self.serial = self.serial + 1
    self.job = {kind = kind, callback = callback, key = key and copyKey(key), commodity = commodity,
        lastCount = 0, stalls = 0, started = GetTime()}
end
-- Only the initial request for a single interactive lookup gets priority.
-- Pages, retries and multi-item scans keep their existing pacing.
function M:StartRead(status)
    local job=self.job
    if job.interactive then
        job.action.interactive=true
        self:DispatchRead(job)
    end
    if self.job==job then self:Status(status) end
end
function M:Browse(text)
    if not self:Ready() then return end
    text = (text or ""):match("^%s*(.-)%s*$")
    local id = tonumber(text) or tonumber(text:match("item:(%d+)"))
    if id then
        local name = C_Item.GetItemInfo(id)
        if not name then A.RequestItemData(id); self:Status("Loading item name; search again in a moment."); return end
        text = name
    end
    self.rows, self.view, self.selected = {}, "catalogue", nil
    self:Begin("browse", function(rows, reason)
        if not rows then self:Status(reason); return end
        self.rows = rows; self:Status(#rows .. " item variants. Click an item to see its listings.")
    end)
    self:Queue("SendBrowseQuery", {searchString = text, sorts = {}, filters = {}, itemClassFilters = {}})
    self:Status("Searching the market catalogue...")
end
function M:Search(key, callback, internal, waitForInfo, trackPosition, context)
    if not internal and not self:Ready() then return end
    local info = AH.GetItemKeyInfo(key)
    if not info then A.RequestItemData(key.itemID) end
    if not info and not waitForInfo then
        self:Status("Item details are loading; try again.")
        if callback then callback(nil, "Item details unavailable") end
        return
    end
    local previousKey=self.lastInteractiveKey
    self:Begin(info and "search" or "searchMetadata",callback,key,info and info.isCommodity)
    local job=self.job
    job.interactive=not self.sequence and (not internal or context and context.interactive)
    job.liveSell=context and context.liveSell
    job.viewRefresh=context and context.viewRefresh
    job.listingTarget=context and context.listingTarget
    job.sniperRequest=context and context.sniperRequest
    job.quoteRecheck=context and context.quoteRecheck
    if job.sniperRequest and (job.sniperRequest.failedBuy or job.quoteRecheck or context.sniperRecheckUntil) then
        job.sniperRecheckUntil=context.sniperRecheckUntil or job.started+(job.quoteRecheck and SNIPER_RESPONSE_SECONDS or SNIPER_RECHECK_SECONDS)
    end
    job.trackPosition=trackPosition
    if info then
        job.name=A.ResolveName(key) or "Loading item name..."
        job.sorts=(trackPosition or job.liveSell) and {{sortOrder=info.isCommodity and 0 or 4,reverseSort=false}} or {}
        local refresh=info.isCommodity and "RefreshCommoditySearchResults" or "RefreshItemSearchResults"
        -- Selling must start a new, price-sorted search with our stock split
        -- out. Refreshing a prior search can reuse a different view's results.
        if job.interactive and not job.liveSell and not job.sniperRecheckUntil and not trackPosition
            and previousKey==A.Key(key) and type(AH[refresh])=="function"
            and not (self.unsupportedRefresh and self.unsupportedRefresh[refresh])
            and AH.HasSearchResults and AH.HasSearchResults(key) then
            job.nativeRefresh=refresh
            self:Queue(refresh,info.isCommodity and key.itemID or key)
        else
            self:Queue("SendSearchQuery",key,job.sorts,true)
        end
        self:StartRead("Checking all listings: "..job.name)
    else
        job.metadataUntil,job.metadataPoll=GetTime()+5,GetTime()+.2
        self:Status("Loading item details before checking prices...")
    end
    return job
end
function M:OpenListings(row)
    if not row or not row.key then return end
    local f=A.suite
    local shopping=f and f.tab=="Shopping"
    local offline=shopping and not A.ahOpen
    if offline then
        if self:Busy() or self.pending or A.Scanner:Busy() then return end
    elseif not self:Ready() then return end
    if shopping and self.view~="offers" then
        local sort=A.FeatureState().sorts.Shopping
        -- One return snapshot, by reference: no copy or rebuild of a large search.
        self.shoppingBack={scope=self.scope,view=self.view,rows=self.rows,selected=f.selected,offset=f.offset,
            query=f.search:GetText(),filter=A.FeatureState().filters.shopping,listName=self.listName,
            sort=sort and {field=sort.field,descending=sort.descending},
            quantity=f.buyQty:GetText(),maximum=f.maximum:GetText(),
            source=self.savedBrowseSource,revision=self.savedBrowseRevision,priceRevision=self.savedBrowsePriceRevision,
            browse=self.savedBrowse}
    end
    local target
    if shopping then
        target=self:SavedListingResult(row)
        self.savedBrowse,self.savedPriceJob=nil,nil
        self.result,self.rows,self.view,self.selected=target,target.rows,"offers",nil
        f.selected,f.offset,f.restoreSelection,f.restorePlace=nil,0,nil,nil
        if offline then
            local source = target.sourceCharacter and (" ("..target.sourceCharacter..")") or ""
            self:Status(target.seen and "Showing saved price levels from "..A.PriceAge(target.seen)..source.."." or "No detailed listing check has been saved for this item.")
            return
        end
    end
    self:SearchShoppingTarget(target or row, function(result, reason)
        if shopping and (A.suite~=f or f.tab~="Shopping" or self.view~="offers" or self.result~=target) then return end
        if not result then
            if target then target.lookupError=reason or "Listing check failed." end
            self:Status(reason);return
        end
        result.link=result.link or row.link
        if shopping and self.shoppingBack and self.shoppingBack.view=="catalogue" then
            row.shoppingBid,row.shoppingBuyout=result.listingBid,result.listingBuyout
            row.buyoutAt,row.noneListed=result.seen,result.listingUnits==0
            row.quantity=result.listingUnits
        end
        self.result, self.rows, self.view, self.selected = result, result.rows, "offers", nil
        self:Status(result.name..": listings updated.")
    end)
end
function M:CanBackToShopping()
    local f=A.suite
    if not f or f.tab~="Shopping" or self.view~="offers" or self.pending or A.Scanner:Busy() or A.cancelUndercutBatch then return false end
    if not self:Busy() then return true end
    local j=self.job
    return not self.sequence and j and self.result and (j.listingTarget==self.result
        or (j.kind=="search" or j.kind=="searchMetadata") and j.key and A.Key(j.key)==A.Key(self.result.key)) or false
end
function M:BackToShopping()
    if not self:CanBackToShopping() then return false end
    if self:Busy() then self:Stop("Listing lookup stopped.") end
    if self.result and self.result.stackPrice then
        self.result.stackPrice=nil
        A.suite.selected,A.suite.offset=nil,self.result.levelOffset or 0
        self:Status("All unit prices for this item.");return true
    end
    if A.ReturnFromShopping() then return true end
    local f,back=A.suite,self.shoppingBack
    self.shoppingBack,self.result,self.selected,self.savedPriceJob=nil,nil,nil,nil
    f.selected,f.offset=nil,0
    if not back or back.scope~=self.scope then self:BrowseSaved(f.search:GetText());return true end
    self.view,self.rows,self.listName=back.view,back.rows,back.listName
    self.savedBrowseSource,self.savedBrowseRevision,self.savedBrowsePriceRevision=back.source,back.revision,back.priceRevision
    self.savedBrowse=back.browse
    -- Resume a partially loaded saved search without losing its accumulated rows.
    if self.savedBrowse then self.savedBrowse.historyRevision=A.historyRevision end
    f.search:SetText(back.query);f.listName:SetText(back.listName)
    A.FeatureState().filters.shopping=back.filter
    A.FeatureState().sorts.Shopping=back.sort
    if A.sortedTables then A.sortedTables.Shopping=nil end
    f.selected,f.offset=back.selected,back.offset
    f.buyQty:SetText(back.quantity);f.maximum:SetText(back.maximum)
    self:Status("Back to Shopping results. Click an item to see its listings.")
    return true
end
local function readCallback(self,job,value,reason)
    if not job or not job.callback then return end
    local sequence=self.sequence
    A.BeginUIBatch()
    local ok,err=pcall(job.callback,value,reason)
    if not ok then self:ReadTaskFailed(sequence,err) end
    A.EndUIBatch()
end
function M:Complete(value)
    local job = self.job
    self.job = nil
    readCallback(self,job,value)
end
function M:Fail(reason)
    local job = self.job
    self.job = nil
    if job and job.sniperRequest then job.sniperRequest.buyOnMatchUntil=nil end
    self:Status(reason .. ". Refresh to try again.")
    readCallback(self,job,nil,reason)
end
local function recheckExpired(market,job)
    if job.sniperRecheckUntil and GetTime()>=job.sniperRecheckUntil then
        market:Fail(job.quoteRecheck and "The price recheck expired" or "Fresh listings unavailable after the purchase failed")
        return true
    end
end
local function disableNativeRefresh(market,job)
    market.unsupportedRefresh=market.unsupportedRefresh or {}
    market.unsupportedRefresh[job.nativeRefresh]=true
    job.nativeRefresh=nil
end
function M:SniperReadError(event,message)
    local job=self.job
    if self.pending or not job or not job.sniperRequest or not (job.waiting or job.sniperRecheckUntil) then return end
    if job.quoteRecheck and not job.waiting then return end
    -- A rejected trade can emit both a numbered error and a localized UI error.
    local recovery=job.sniperRequest.errorRefresh
    if recovery and not self.ownQuery and recovery.at==GetTime() and recovery.event~=event and not recovery.paired
        and A.SniperDatabaseError(event,message,message) then
        recovery.paired=true
        return
    end
    if event=="AUCTION_HOUSE_BROWSE_FAILURE" then
        -- The native Buy pane can report its own browse failure while our
        -- keyed item search is still receiving valid listing results.
        if job.kind~="browse" then return end
    elseif event=="UI_ERROR_MESSAGE" then
        if not message or (message~=ERR_AUCTION_DATABASE_ERROR and message~=ERR_AUCTION_HOUSE_BUSY
            and message~=ERR_AUCTION_HOUSE_UNAVAILABLE) then return end
    end
    if job.nativeRefresh then disableNativeRefresh(self,job) end
    if job.commodity and A.SniperDatabaseError(event,message,message) then
        A.MarkSniperRefresh(job.sniperRequest,event,job.key,job.name)
    end
    self:Fail(event=="AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" and "The auction house dropped the price check"
        or "The auction house rejected the price check")
end
function M:More(count, full, name, argument)
    local job = self.job
    if full then return false end
    job.stalls = count <= job.lastCount and job.stalls + 1 or 0
    job.lastCount = count
    if job.stalls >= 3 then self:Fail("Pagination stopped making progress"); return true end
    self:Queue(name, argument)
    if job.sniperRequest then
        job.action.interactive=true
        self:DispatchRead(job)
    end
    return true
end
function M:ListBrowseFailed()
    local job=self.job
    local request=job and job.listRequest
    if not request or not job.waiting then return end
    if request.retried then
        self:Fail("Auction house dropped the list request twice; saved prices kept")
        return
    end
    self:Queue(request.name,unpack(request.args))
    job.action.retried=true
    job.action.notBefore=GetTime()+2
end
function M:BrowseEvent()
    local job = self.job
    if not job or (job.kind ~= "browse" and job.kind ~= "listBrowse") or not job.waiting then return end
    local raw = AH.GetBrowseResults()
    if self:More(#raw, AH.HasFullBrowseResults(), "RequestMoreBrowseResults") then return end
    -- The shared client result table can change after another query. Copy only
    -- cheap fields here, then resolve metadata in bounded batches.
    job.browseRows, job.rows, job.browseIndex = {}, {}, 1
    local stamp=time()
    for _, r in ipairs(raw) do
        if r.itemKey and (not job.allowedIDs or job.allowedIDs[r.itemKey.itemID])
            and (not job.allowed or job.allowed[A.Key(r.itemKey)]) then
            job.browseRows[#job.browseRows + 1] = {key = copyKey(r.itemKey), price = r.minPrice,
                quantity = r.totalQuantity, link = r.appearanceLink, seen = stamp, name = r.itemName or r.name}
        end
    end
    job.waiting = false
    -- The bulk list consumer already resolves prices in bounded slices.
    -- It needs no display sort, and recipe lookups need only the keys.
    if job.kind=="listBrowse" then self:Complete(job.browseRows);return end
    self:ProcessBrowse()
end
function M:ProcessBrowse()
    local job = self.job
    if not job or not job.browseRows then return end
    for _ = 1, 100 do
        local row = job.browseRows[job.browseIndex]
        if not row then break end
        local info = AH.GetItemKeyInfo(row.key)
        row.name = A.ResolveName(row.key, row.link, row.name,info or false)
        row.starting,row.commodity=true,info and info.isCommodity==true
        A.ShoppingCataloguePrices(row)
        job.rows[#job.rows + 1] = row
        -- Browse rows lack a per-auction stack size. Only commodity browse prices
        -- are unambiguously unit prices; record gear after its detailed search.
        if row.commodity then self:Remember(row.key, row.name, row.price, row.quantity, true) end
        job.browseIndex = job.browseIndex + 1
    end
    if job.browseIndex <= #job.browseRows then
        self:Status(string.format("Loading catalogue details: %d / %d", job.browseIndex - 1, #job.browseRows)); return
    end
    table.sort(job.rows, function(a, b) return (a.price or math.huge) < (b.price or math.huge) end)
    self:PruneHistory()
    self:Complete(job.rows)
end
-- One price level can contain several sellers or several auctions from us.
local function aheadLevel(levels,price)
    local level=levels[price]
    if not level then
        level={total=0,player=0,account=0,owned=0}
        levels[price]=level
    end
    return level
end
local function collectAheadStock(level,r)
    local quantity=r.listedQuantity or r.quantity
    level.total=level.total+quantity
    local playerUnits=r.ownerQuantity
    if not valid(playerUnits,0,quantity) or playerUnits~=math.floor(playerUnits) then playerUnits=0 end
    if r.own and not r.ownerItem and r.singleOwner and playerUnits==0 then
        level.account=level.account+quantity
    else
        if r.ownerItem and r.singleOwner and playerUnits==0 then playerUnits=quantity end
        level.player=level.player+playerUnits
    end
end
function M:ItemsAhead(row)
    local age=row.checked and time()-row.checked
    local count=row.itemsAhead
    if not row.sold and not row.cancelled and age and age>=0
        and valid(count,0,1e12) and count==math.floor(count) then return count end
end
function M:ReadListingBook(key,commodity,name,count,trackPosition,nativeRows)
    local result = {key = copyKey(key), name = name, rows = {}, commodity = commodity, seen = time(), serial = self.serial, byID = {}, nativeCount=count}
    result.listingUnits=0
    local quantity, seen, hasExactLots = 0, {}, false
    local previousPrice,needsSort
    for i = 1, count do
        local r
        if nativeRows then
            r=nativeRows[i]
            if not A.ValidSearchListing(r,commodity) then return end
        else
            r=A.ReadSearchListing(key,i,commodity)
            if not r then return end
        end
        local price,lot,listed=A.SearchListingAmounts(r,commodity)
        local fresh=r.quantity>0 and A.FirstListingObservation(seen,r.auctionID,i)
        if fresh then
            result.listingUnits=result.listingUnits+r.quantity
            local bid=not commodity and ((r.bidAmount or 0)>0 and r.bidAmount or r.minBid)
            A.ObserveListingPrices(result,bid,commodity and r.unitPrice or r.buyoutAmount)
        end
        if fresh and price and price > 0 then
            if previousPrice and price<previousPrice then needsSort=true end
            previousPrice=price
            if listed then result.individualListings=true elseif not commodity then hasExactLots=true end
            local available,own=A.CompetingSearchQuantity(r,commodity,lot)
            -- Every row in this item-specific result uses the same immutable key.
            local row = {key = result.key, name = name, link = r.itemLink, price = price,
                quantity = lot, listedQuantity=listed, available = available, total = r.buyoutAmount,
                sellers = r.owners, sellerCount = r.totalNumberOfOwners,
                auctionID = r.auctionID~=0 and r.auctionID or nil,
                own = own, ownerQuantity = r.numOwnerItems, ownerItem = r.containsOwnerItem or (r.owners and r.owners[1] == "player"),
                commodity = commodity, seen = result.seen, serial = result.serial}
            if own then
                row.multipleOwners=(r.totalNumberOfOwners or 0)>1 or (r.owners and #r.owners>1)
                row.singleOwner=(not r.owners or #r.owners<=1) and (r.totalNumberOfOwners==1
                    or not r.totalNumberOfOwners and not commodity and not listed)
            end
            result.rows[#result.rows + 1] = row
            if row.auctionID then result.byID[row.auctionID] = row end
            quantity = quantity + r.quantity
            result.minimum = math.min(result.minimum or price, price)
            if available > 0 then result.competitor = math.min(result.competitor or price, price) end
        end
    end
    if needsSort then table.sort(result.rows, function(a, b) return a.price < b.price end) end
    if hasExactLots then result.individualListings=nil end
    result.listedBuyoutUnits=quantity
    return result
end
function M:SearchEvent(commodity, keyOrID)
    local job = self.job
    if not job or job.kind ~= "search" or not job.waiting or job.commodity ~= commodity then return end
    if commodity then
        if keyOrID ~= job.key.itemID then return end
    elseif not keyOrID or A.Key(keyOrID) ~= A.Key(job.key) then return end
    if recheckExpired(self,job) then return end
    local id, key = job.key.itemID, job.key
    local count,full,missing=A.SearchResultState(key,commodity)
    if missing then
        if job.sniperRequest then
            if job.nativeRefresh then disableNativeRefresh(self,job) end
            self:Fail("The server did not return listings");return
        end
        if job.nativeRefresh then self:FallbackSearch(job);return end
        if job.retriedEmpty then self:Fail("The server did not load these listings. Previous prices kept");return end
        job.retriedEmpty=true
        self:Queue("SendSearchQuery",key,job.sorts,true)
        self.job.action.notBefore=GetTime()+2
        return
    end
    job.nativeRefresh=nil
    if self:More(count, full, commodity and "RequestMoreCommoditySearchResults" or "RequestMoreItemSearchResults", commodity and id or key) then return end
    local result=self:ReadListingBook(key,commodity,job.name,count,job.trackPosition)
    if not result then self:Fail("A listing disappeared during the query");return end
    if job.liveSell then self:RememberSellingDepth(result)
    elseif A.RememberDepth then A.RememberDepth(result) end
    local quantity=result.listedBuyoutUnits
    local observation
    if self.sequence and self.sequence.listRefresh then observation={basis="unit",source="List refresh",commodity=commodity} end
    -- Repeated Sniper clicks can return the same snapshot many times a minute.
    -- Keep its live depth current, and record price or supply changes immediately.
    local previous=job.sniperRequest and job.sniperRequest.repeatCheck and self.history and self.history[A.Key(key)]
    if not previous or previous.price~=result.minimum or previous.quantity~=quantity or not previous.seen
        or result.seen<previous.seen or result.seen-previous.seen>=60 then
        self:Remember(key, result.name, result.minimum, quantity, false, observation)
    end
    if job.interactive and not job.trackPosition then self.lastInteractiveKey=A.Key(key) end
    self:Complete(result)
end
function M:TradeTick()
    -- This flag protects only the synchronous quote-start hook. Clear it
    -- after a Lua error unwinds a direct call, without losing a late receipt.
    local pending=self.pending
    local interruptedStart=self.ownTrade
    self.ownTrade=false
    if interruptedStart and pending and pending.sniperOrder and pending.action=="StartCommoditiesPurchase" and pending.state~="waiting" then
        self:FailTrade("The price quote was interrupted before submission. Click Refresh / Buy to retry.")
        return
    end
    if pending and pending.call and pending.call.state=="Calling" then
        pending.call.state="Call interrupted"
        A.TradeProgressStage(pending,"Not confirmed","The call was interrupted. No confirmation received; check your auctions or mail before retrying.")
        -- Submission unwound before the normal post-call UI update. Retain
        -- the pending receipt, but retire the old approval controls now.
        if pending.craftOrder then A.ShowCraftPurchaseState(pending)
        elseif A.HideReview then A.HideReview() end
        self:Status(pending.call.action.." was interrupted. No confirmation received; check your auctions or mail before retrying.")
    end
    pending=self.pending
    if pending and GetTime()-pending.at<(pending.timeout or 45) then self:CancelVerificationTick(pending) end
    pending=self.pending
    if pending and pending.sniperOrder and pending.state=="quote" and GetTime()-pending.at>=SNIPER_RESPONSE_SECONDS then
        self:FailTrade("The auction house did not return a purchase quote. Click Refresh / Buy to retry.")
        return
    end
    if pending and pending.sniperOrder and pending.state=="review" and pending.kind=="commodity"
        and (GetTime()-pending.at>=30 or AH.GetQuoteDurationRemaining()<=0) then
        self:FailTrade("The unsubmitted quote expired. Click Refresh / Buy for current listings.")
        return
    end
    if pending and GetTime()-pending.at >= (pending.timeout or 45) then
        if pending.kind=="commodity" and pending.state=="waiting" then self:RememberMissingCommodityReceipt(pending) end
        self:FailTrade(pending.kind=="cancel"
            and "Cancellation not confirmed. Refresh your auctions before retrying; no automatic retry was sent."
            or "Action timed out. Check your bags and auctions before trying again.")
    end
end
function M:Tick()
    self:TradeTick()
    if (self.job or self.sequence) and (not A.ahOpen or InCombatLockdown()) then self:Stop("Auction task stopped"); return end
    if self.sequence and self.sequence.listRefresh and self.sequence.phase~="queries" then
        A.ListRefreshTick(self.sequence);return
    end
    if self.sequence and self.sequence.craftCandidates then
        local sequence=self.sequence;local phase,waiting=sequence.phase,sequence.keyWait;A.CraftCandidateTick(sequence)
        if self.sequence~=sequence or phase~="queries" or waiting then return end
    end
    if self.sequence and self.sequence.advance and not self.job then self:PumpSequence(self.sequence) end
    local job = self.job
    if not job then return end
    if not A.ahOpen or InCombatLockdown() then self:Stop("Auction task stopped"); return end
    if recheckExpired(self,job) then return end
    if job.kind=="searchMetadata" then
        -- Material purchases need item metadata before selecting
        -- item or commodity queries. Bounded polling sends no auction requests.
        if GetTime()<job.metadataPoll then return end
        job.metadataPoll=GetTime()+.2
        if AH.GetItemKeyInfo(job.key) then
            self:Search(job.key,job.callback,true,false,job.trackPosition,job)
        elseif GetTime()>=job.metadataUntil then self:Fail("Item details unavailable; check prices again")end
        return
    end
    if job.browseRows then self:ProcessBrowse(); return end
    if job.sniperRequest then
        local since=job.waiting and job.sent or job.action and job.action.at
        if since and GetTime()-since>=SNIPER_RESPONSE_SECONDS then
            self:Fail(job.waiting and "The auction house did not return listings" or "The auction house is still busy")
            return
        end
    end
    if job.nativeRefresh and job.waiting and GetTime()-job.sent>=2 then self:FallbackSearch(job);return end
    if job.liveSell and job.waiting and GetTime()-job.sent>=5 then
        self:Fail("No live listings received. Nothing posted");return
    end
    if job.waiting and GetTime() - job.sent > 45 then self:Fail("Server response timed out"); return end
    if job.waiting and self.sequence and self.sequence.listRefresh then A.ListRefreshWaiting(self.sequence,GetTime()-job.sent,true) end
    self:DispatchRead(job)
end
-- Some Forever clients expose the refresh API without delivering a keyed
-- update. Use the full search for that result type for the rest of the visit.
function M:FallbackSearch(job)
    disableNativeRefresh(self,job)
    if job.sniperRequest then self:Fail("The auction house did not refresh this item");return end
    self:Queue("SendSearchQuery",job.key,job.sorts,true)
    job.action.interactive=true
    self:DispatchRead(job)
end
function M:DispatchRead(job)
    local action = job.action
    if not action or self.ownQuery or not A.ahOpen or InCombatLockdown() then return end
    if recheckExpired(self,job) then return end
    if action.notBefore and GetTime()<action.notBefore then return end
    if action.notReadyAt and GetTime()-action.notReadyAt>=30 or GetTime()-action.at>=90 then
        self:Stop("Auction server stayed busy. Close and reopen the AH, then retry. Saved prices kept.");return
    end
    if not action.interactive and GetTime() - math.max(self.lastRequest or -1, A.lastAHRequest or -1) < .8 then return end
    if not AH.IsThrottledMessageSystemReady() then
        if job.sniperRecheckUntil and not job.quoteRecheck then self:Fail("The auction house is busy");return end
        action.notReadyAt=action.notReadyAt or GetTime()
        if self.sequence and self.sequence.listRefresh then A.ListRefreshWaiting(self.sequence,GetTime()-action.notReadyAt,false) end
        return
    end
    action.notReadyAt=nil
    job.action, job.waiting, job.sent = nil, true, GetTime()
    if job.kind=="listBrowse" and self.sequence and self.sequence.listRefresh then job.listRequest=action end
    self.lastRequest, self.ownQuery = GetTime(), true
    A.lastAHRequest = GetTime()
    local ok, answer = pcall(AH[action.name], unpack(action.args))
    self.ownQuery = false
    if self.job~=job then
        if job.sniperRequest and job.sniperRequest.buyOnMatchUntil then A.BuyDetectedSniperStack(job.sniperRequest) end
        return
    end
    if not ok and job.nativeRefresh then self:FallbackSearch(job)
    elseif not ok then self:Fail("Auction API error: " .. tostring(answer))
    elseif answer == true and job.waiting and (job.kind == "listBrowse" or job.kind == "browse") then
        -- As on a full scan, a ready browse page can arrive without a later event.
        self:BrowseEvent()
    -- A ready search can expose the previous book. For a live sell check,
    -- wait for the item's update event before using any of those prices.
    elseif answer == true and job.waiting and job.kind == "search" and not job.nativeRefresh and not job.sniperRecheckUntil
        and (not job.liveSell or action.name~="SendSearchQuery") then
        self:SearchEvent(job.commodity, job.commodity and job.key.itemID or job.key)
    end
end
function M:ScanList()
    if not self:Ready() then return end
    local list = A.db.lists[self.listName]
    self.rows, self.view, self.selected = {}, "watch", nil
    local sequence = {entries = list, failures = 0}
    self:StartSequence(sequence, function(entry, seq)
        self:Search(entry.key, function(result)
            if self.sequence ~= seq then return end
            local r = {key = entry.key, name = entry.name, quantity = entry.quantity, maximum = entry.maximum}
            if entry.restock and A.InventoryCount then r.quantity = math.max(0, entry.quantity - A.InventoryCount(entry.key, A.Option("includeAlts"))) end
            if result then
                r.price, r.seen, r.shoppingBuyout = result.competitor, result.seen, result.competitor
                r.deal = r.quantity > 0 and r.price and (entry.maximum == 0 or r.price <= entry.maximum)
            else seq.failures = seq.failures + 1; r.failed = true end
            self.rows[#self.rows + 1] = r
            self:AdvanceSequence(seq)
        end, true)
    end, function(seq) self:Status("List checked: " .. #list .. " items; " .. seq.failures .. " unavailable.") end)
end
local function undercutSummary(rows)
    local counts = {}
    for _, row in ipairs(rows) do
        if not row.sold and row.checked then counts[row.check] = (counts[row.check] or 0) + 1 end
    end
    if not next(counts) then return end
    local parts = {(counts.Undercut or 0) .. " undercut"}
    for _, entry in ipairs({{"Tied lowest","tied lowest"},{"Lowest","lowest"},{"No rivals","no rivals"}}) do
        if counts[entry[1]] then parts[#parts + 1] = counts[entry[1]] .. " " .. entry[2] end
    end
    local unresolved = (counts["Query failed"] or 0) + (counts["Auction changed"] or 0) + (counts["Price unclear"] or 0)
    if unresolved > 0 then parts[#parts + 1] = unresolved .. " unresolved" end
    return "Undercut check: " .. table.concat(parts," | ") .. "."
end

-- A sale may split one native auction ID into a sold portion and an active
-- remainder. Only active listings with the same terms can share a check.
local function reconcileOwnedChecks(previous, rows, saleSince)
    local old, changed, reviewed = {}, {}, {}
    for _, row in ipairs(previous) do
        if row.auctionID and not row.sold and not row.cancelled then
            old[row.auctionID] = row
            if saleSince and row.checked and row.checked >= saleSince then reviewed[A.Key(row.key)] = true end
        end
    end
    for _, row in ipairs(rows) do
        if not row.sold and row.auctionID then
            local prior = old[row.auctionID]
            local key = A.Key(row.key)
            if prior and A.Key(prior.key) == key and prior.quantity == row.quantity and prior.total == row.total then
                if prior.check == "Auction changed" then changed[key] = true end
                row.checked, row.check, row.price = prior.checked, prior.check, prior.price
                row.competitor, row.undercut = prior.competitor, prior.undercut
                row.itemsAhead, row.aheadCheaper, row.aheadTied = prior.itemsAhead, prior.aheadCheaper, prior.aheadTied
            else
                changed[key] = true
                if prior then changed[A.Key(prior.key)] = true end
            end
            old[row.auctionID] = nil
        end
    end
    for _, row in pairs(old) do changed[A.Key(row.key)] = true end
    local recheck = {}
    for _, row in ipairs(rows) do
        if not row.sold and (row.total or 0) > 0 and (row.quantity or 0) > 0 then
            local key = A.Key(row.key)
            if changed[key] and reviewed[key] then recheck[#recheck + 1] = row end
        end
    end
    return recheck
end

function M:LoadOwned(checkPrices,keepRows,completed,saleSince)
    if not self:Ready() then return end
    self.ownedDirty=nil
    if not keepRows then self.owned = {} end
    self:Begin("owned", function(rows,reason)
        if not rows then if completed then completed(nil,reason) end;return end
        local recheck = keepRows and reconcileOwnedChecks(self.owned, rows, saleSince)
        self.owned = rows
        local f = A.suite
        if keepRows and f and f.tab == "My Auctions" and f.selected then
            local selected = f.selected
            f.selected = nil
            for _, row in ipairs(rows) do
                if A.SameRow(selected, row) then f.selected = row; break end
            end
        end
        self:Status(saleSince and undercutSummary(rows) or #rows .. " owned auctions loaded.")
        if completed then completed(rows) end
        if checkPrices then self:CheckUndercuts()
        elseif recheck and #recheck > 0 and A.FrameVisible(f) and f.tab == "My Auctions" then
            self:CheckUndercuts(recheck, saleSince)
        end
    end)
    self:Queue("QueryOwnedAuctions", {})
    self:Status("Loading your auctions...")
end
function A.AuctionBuyerName(name,hidden)
    if hidden or type(name)~="string" or (issecretvalue and issecretvalue(name)) then return end
    name=name:match("^%s*(.-)%s*$")
    if name=="" or name==UNKNOWN or name==UNKNOWNOBJECT or name==AUCTION_HOUSE_MAIL_MULTIPLE_BUYERS
        or name:find("[|%c]") or name:match("^Player%-%d+%-%x+$") then return end
    return name
end
function M:OwnedEvent()
    local job = self.job
    if not job or job.kind ~= "owned" or not job.waiting or not AH.HasFullOwnedAuctionResults() then return end
    local rows,portions = {},{}
    local stock=A.db.inventory and A.db.inventory[self.scope]
    local listed=stock and stock[A.AuctionStockKey()]
    local soldOrder=listed and listed.soldOrder
    for i = 1, AH.GetNumOwnedAuctions() do
        local r = AH.GetOwnedAuctionInfo(i)
        if r and A.AuctionBelongsHere(r) and (r.status==1 or not self:IsCancelledAuction(r.auctionID)) then
            local portion,occurrence
            if r.status==1 then portion,occurrence=A.SoldPortionKey(r,portions) end
            rows[#rows + 1] = {key = copyKey(r.itemKey), auctionID = r.auctionID,soldOccurrence=occurrence,
            soldOrder=portion and soldOrder and soldOrder[portion],
            name = A.ResolveName(r.itemKey, r.itemLink) or "Loading item name...",
            link = r.itemLink, quantity = r.quantity, total = r.buyoutAmount,
            sold = r.status == 1, bidder = r.bidder, buyer = r.status==1 and A.AuctionBuyerName(r.bidder) or nil,
            check = r.status == 1 and "Sold" or "Not checked"} end
    end
    self:Complete(rows)
end
-- Owned buyouts are kept raw in row.total for cancellation identity checks.
-- Resolve commodity unit/stack conventions against our live price buckets;
-- never divide a unit quote by the number we have listed a second time.
function M:OwnedUnitPrice(row, result)
    local amount, quantity = row.total, row.quantity
    if not valid(amount, 1, 1e14) or not valid(quantity, 1, 1e6) then return end
    local commodity = result and result.commodity
    if commodity == nil then
        local info = AH.GetItemKeyInfo(row.key)
        if not info then return end
        commodity = info.isCommodity
    end
    if not commodity then return amount / quantity end
    if quantity == 1 then return amount end
    if not result then return end
    local exact = result.byID and result.byID[row.auctionID]
    if exact and (exact.ownerItem or (exact.ownerQuantity or 0)>0) then return exact.price end
    local posted = row.auctionID and A.PostedAuctionUnitPrice(row.auctionID,A.Key(row.key))
    if posted and (posted==amount or posted==amount/quantity) then return posted end
    if not result.ownedPrices then
        result.ownedPrices = {}
        for _, offer in ipairs(result.rows or {}) do
            if offer.price and (offer.ownerItem or (offer.ownerQuantity or 0)>0) then result.ownedPrices[offer.price] = true end
        end
    end
    local unit, stack = result.ownedPrices[amount], result.ownedPrices[amount / quantity]
    if unit and not stack then return amount end
    if stack and not unit then return amount / quantity end
end

-- Subtract owned stock once per price, including other active listings of the
-- same variant. Ownership flags and the owned-auctions list overlap.
local function estimateAhead(result,owned,key)
    local levels={}
    for _,offer in ipairs(result.rows) do collectAheadStock(aheadLevel(levels,offer.price),offer) end
    local token=A.Key(key)
    local positions={}
    for id,auction in pairs(owned) do
        if auction.status~=1 and auction.itemKey and auction.itemKey.itemID==key.itemID and A.Key(auction.itemKey)==token
            and not M:IsCancelledAuction(id) and (auction.buyoutAmount or 0)>0 and (auction.quantity or 0)>0 then
            local row={auctionID=id,key=key,total=auction.buyoutAmount,quantity=auction.quantity}
            local price=M:OwnedUnitPrice(row,result)
            -- A commodity buyout can be reported per unit or per stack. An
            -- inferred tier may provide a count but cannot authorize a cancel.
            local estimate=price or row.total
            local stack=levels[row.total/row.quantity]
            local unit=levels[row.total]
            if not price and stack and stack.total>0 and not (unit and unit.total>0) then estimate=row.total/row.quantity end
            local level=aheadLevel(levels,estimate)
            level.owned=level.owned+row.quantity
            positions[id]={price=price,level=level}
        end
    end
    local prices={}
    for price in pairs(levels) do prices[#prices+1]=price end
    table.sort(prices)
    local cheaper,lowest=0,nil
    for _,price in ipairs(prices) do
        local level=levels[price]
        level.tied=math.max(0,level.total-math.max(level.player,level.owned)-level.account)
        level.cheaper=cheaper
        cheaper=cheaper+level.tied
        if level.tied>0 and not lowest then lowest=price end
    end
    return lowest,positions
end
function M:CheckUndercuts(candidates, started)
    if not self:Ready() then return end
    local groups, entries = {}, {}
    for _, row in ipairs(candidates or self.owned) do
        row.competitor, row.checked, row.undercut = nil, nil, nil
        row.itemsAhead,row.aheadCheaper,row.aheadTied=nil,nil,nil
        row.price = self:OwnedUnitPrice(row)
        row.check = row.sold and "Sold" or (not row.total or row.total<=0) and "Bid only" or "Waiting"
        if not row.sold and row.total and row.total>0 and (row.quantity or 0)>0 then
            local id = A.Key(row.key)
            if not groups[id] then groups[id] = {}; entries[#entries + 1] = row.key end
            groups[id][#groups[id] + 1] = row
        end
    end
    if #entries == 0 then self:Status("No active buyout auctions to check."); return end
    self:StartSequence({entries = entries, undercuts=true, started=started or time()}, function(k, seq)
        for _,row in ipairs(groups[A.Key(k)]) do row.check="Checking" end
        self:Search(k, function(result)
            if self.sequence ~= seq then return end
            local owned = result and self:OwnedIndex() or {}
            local competitor,positions
            if result then competitor,positions=estimateAhead(result,owned,k) end
            for _, row in ipairs(groups[A.Key(k)]) do
                local live = owned[row.auctionID]
                local unchanged = self:SameOwnedAuction(row,live)
                local position=unchanged and positions and positions[row.auctionID]
                local price=position and position.price or nil
                row.price, row.competitor, row.checked = price, competitor, time()
                if price then A.RememberOwnedUnitPrice(row) end
                local level=position and position.level
                if level then
                    row.itemsAhead,row.aheadCheaper,row.aheadTied=level.cheaper+level.tied,level.cheaper,level.tied
                end
                row.undercut = price and competitor and competitor < price or false
                row.check = not result and "Query failed" or not unchanged and "Auction changed" or not price and "Price unclear"
                    or row.undercut and "Undercut" or not row.competitor and "No rivals"
                    or row.competitor==price and "Tied lowest" or "Lowest"
            end
            self:AdvanceSequence(seq)
        end, true, false, true)
    end, function()
        self:Status(undercutSummary(self.owned) or "No active buyout auctions to check.")
    end)
end
function M:ReadBags(quiet, selected)
    local selectedLoading
    self.bags = {}
    local groups={}
    for bag = 0, A.LastCarriedBag() do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local isSelected = selected and selected.bag == bag and selected.slot == slot and info and info.itemID == selected.itemID
                and (not info.hyperlink or info.hyperlink == selected.link)
            if isSelected and (info.isLocked or not info.hyperlink) then selectedLoading = true end
            if info and info.hyperlink and not info.isLocked then
                local location = ItemLocation:CreateFromBagAndSlot(bag, slot)
                local count = AH.GetAvailablePostCount(location)
                if isSelected and count == nil then selectedLoading = true end
                if count and count > 0 then
                    local key = AH.GetItemKeyFromItem(location)
                    if isSelected and not key then selectedLoading = true end
                    if key then
                        local commodity = AH.GetItemCommodityStatus(location) == Enum.ItemCommodityStatus.Commodity
                        local row = {key = copyKey(key), name = A.ResolveName(key, info.hyperlink) or "Loading item name...",
                            link = info.hyperlink, itemID = info.itemID, bag = bag, slot = slot, location = location,
                            stackQuantity = info.stackCount or 1, quantity = commodity and count or 1, commodity = commodity}
                        row.quantity=self:PostedBagCount(row,row.quantity)
                        if row.quantity>0 then
                            -- Commodity post counts already include all matching stacks.
                            -- Item links keep non-commodity enchants and variants distinct.
                            local variant=not commodity and (info.hyperlink or tostring(info.itemID)) or ""
                            if not commodity then variant=variant:match("(item:[^|]+)") or variant end
                            row.sellGroup=(commodity and "c:" or "i:")..A.Key(key)..":"..variant
                            local group=groups[row.sellGroup]
                            if group then
                                group.quantity=commodity and math.max(group.quantity,row.quantity) or group.quantity+row.quantity
                            else
                                groups[row.sellGroup]=row;self.bags[#self.bags+1]=row
                            end
                        end
                    end
                end
            end
        end
    end
    A.sellBagsRevision = A.inventoryRevision
    self.bagsDirty = self:PostedBagsPending() or nil
    self.bagRefreshAt = self.bagsDirty and GetTime()+.5 or nil
    if not quiet then self:Status(#self.bags .. " sellable items. Select an item to set a price or check competing listings.") end
    return selectedLoading
end
function M:RefreshDirtyBags()
    local f = A.suite
    if not self.bagsDirty or self.bagRefreshAt and GetTime()<self.bagRefreshAt or not A.ahOpen or not A.FrameVisible(f)
        or (f.tab ~= "Selling" and f.tab ~= "Home")
        or self:Busy() or self.pending or A.Scanner:Busy() then return end
    local selected = f.tab == "Selling" and f.selected
    local selectedLoading = self:ReadBags(true, selected)
    if not self.status or self.status:match("^%d+ sellable items%.") then
        self.status = #self.bags .. " sellable items. Select an item to set a price or check competing listings."
    end
    if selected then
        local found
        for i, row in ipairs(self.bags) do
            if A.SameRow(row,selected) then
                -- Keep the draft and selected group, even if its first stack moved.
                -- The representative location always comes from the fresh bag read.
                for key, value in pairs(row) do selected[key] = value end
                self.bags[i], found = selected, true
                if selected.waitingForPostInfo then
                    selected.waitingForPostInfo = nil
                    self.status = "Bag details updated. You can post this item now."
                end
                A.SyncSellQuantity(selected,true)
                break
            end
        end
        if not found and selectedLoading then
            self.bags[#self.bags + 1] = selected
        elseif not found then f.selected = nil; self.sellResult = nil end
    end
    A.RefreshSuite()
end
function M:SellSearch(row, callback, keepPrice)
    if not row then return end
    local draftPrice = A.suite and A.suite.sellPrice:Signature()
    self:Search(row.key, function(result, reason)
        self.sellResult = result
        if result then
            row.price = result.minimum
            row.livePriceAt,row.savedEstimate=result.seen,false
            if not keepPrice and A.SetSellPrice and (not A.suite or (A.suite.selected == row and A.suite.sellPrice:Signature() == draftPrice)) then A.SetSellPrice(row.price) end
            if result.unknownSplit then self:Status("Seller counts unavailable. Matching your price of "..A.MoneyText(result.minimum)..".")
            elseif result.matchOwn then self:Status("Only yours at the lowest price. Matching "..A.MoneyText(result.minimum)..".")
            elseif result.tiedLowest then self:Status("Tied lowest at "..A.MoneyText(result.minimum)..". Your undercut applies.")
            else self:Status(result.competitor and ("Lowest other-seller unit ask: " .. A.MoneyText(result.competitor)) or "No competing buyout found. Enter your own unit price.") end
        else self:Status(reason) end
        if callback then callback(result, reason) end
    end, false, true, false, {liveSell=true})
end
function M:InstallHooks()
    if self.hooked then return end
    self.hooked = true
    for _, name in ipairs({"SendBrowseQuery", "SendSearchQuery", "SendSellSearchQuery", "SearchForItemKeys",
        "SearchForFavorites", "RefreshItemSearchResults", "RefreshCommoditySearchResults",
        "RequestMoreBrowseResults", "RequestMoreItemSearchResults", "RequestMoreCommoditySearchResults", "ReplicateItems"}) do
        if type(AH[name]) == "function" then hooksecurefunc(AH, name, function()
            if not self.ownQuery then
                self.lastInteractiveKey=nil
                self.serial = self.serial + 1
                if self:Busy() or self.pending then self:Stop("Another AH search interrupted this task") end
            end
        end) end
    end
    if AH.StartCommoditiesPurchase then hooksecurefunc(AH, "StartCommoditiesPurchase", function()
        -- A native or third-party order can also produce an unkeyed receipt.
        if self.missingCommodityReceipts and not self.ownTrade then self.missingCommodityReceipts.overlap=true end
        if self.pending and not self.ownTrade then
            self.pending.quoteEnded=true
            self:Stop("Another commodity purchase replaced this quote")
        end
    end) end
    if AH.CancelCommoditiesPurchase then hooksecurefunc(AH,"CancelCommoditiesPurchase",function()
        local p=self.pending
        if p and p.sniperOrder and p.kind=="commodity" and p.state~="waiting" then
            self:FailTrade("The active quote was cancelled before submission. Click Refresh / Buy to check again.",p,true)
        end
    end) end
end
