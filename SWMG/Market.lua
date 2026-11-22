local _, A = ...
local AH = C_AuctionHouse
local M = {rows = {}, owned = {}, bags = {}, serial = 0}
A.Market = M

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
function M:Busy() return self.job ~= nil or self.sequence ~= nil end
function M:Ready(allowCancelBatch)
    if not A.ahOpen then self:Status("Open the auction house first."); return false end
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
    self.scope = table.concat({tostring(GetCurrentRegion and GetCurrentRegion() or "?"),
        GetRealmName and GetRealmName() or "?", UnitFactionGroup and UnitFactionGroup("player") or "?",
        UnitGUID and UnitGUID("player") or "?"}, "/")
    A.db.history[self.scope] = A.db.history[self.scope] or {}
    self.history = A.db.history[self.scope]
    A.db.historyInterfaces = A.db.historyInterfaces or {}
    A.db.historyInterfaces[self.scope] = select(4, GetBuildInfo())
    if A.InitScanArchive then A.InitScanArchive() end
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
    local market=not batch and A.LatestMarketRecord and A.LatestMarketRecord()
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
    self:Status("Saved " .. (row.name or tostring(row.key.itemID)) .. " to " .. self.listName .. ".")
end
function M:ClearTrade()
    local pending = self.pending
    if pending then A.TradeProgressStop(pending) end
    self.ownTrade=false
    if pending and (pending.cancelBatch or pending.kind=="cancelUndercuts") then A.StopUndercutCancellation() end
    if pending and pending.craftOrder then A.StopCraftMaterialOrder() end
    self.pending = nil
    if pending and pending.kind == "commodity" and AH.CancelCommoditiesPurchase then AH.CancelCommoditiesPurchase() end
    if A.HideReview then A.HideReview() end
end
function M:Stop(reason)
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
    self.serial = self.serial + 1
    self.job = {kind = kind, callback = callback, key = key and copyKey(key), commodity = commodity,
        lastCount = 0, stalls = 0, started = GetTime()}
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
function M:Search(key, callback, internal, waitForInfo, trackPosition)
    if not internal and not self:Ready() then return end
    local info = AH.GetItemKeyInfo(key)
    if not info then
        A.RequestItemData(key.itemID)
        if waitForInfo then
            self:Begin("searchMetadata",callback,key)
            self.job.metadataUntil,self.job.metadataPoll=GetTime()+5,GetTime()+.2
            self.job.trackPosition=trackPosition
            self:Status("Loading item details before checking prices...")
            return
        end
        self:Status("Item details are loading; try again.")
        if callback then callback(nil, "Item details unavailable") end
        return
    end
    self:Begin("search", callback, key, info.isCommodity)
    self.job.name = A.ResolveName(key) or "Loading item name..."
    self.job.trackPosition=trackPosition
    local sorts=trackPosition and {{sortOrder=info.isCommodity and 0 or 4,reverseSort=false}} or {}
    self:Queue("SendSearchQuery", key, sorts, true)
    self:Status("Checking all listings: " .. self.job.name)
end
function M:OpenListings(row)
    if not row or not row.key or not self:Ready() then return end
    local f=A.suite
    local shopping=f and f.tab=="Shopping"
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
        target={key=copyKey(row.key),name=row.name,rows={}}
        self.savedBrowse,self.savedPriceJob=nil,nil
        self.result,self.rows,self.view,self.selected=target,target.rows,"offers",nil
        f.selected,f.offset=nil,0
    end
    self:Search(row.key, function(result, reason)
        if shopping and (A.suite~=f or f.tab~="Shopping" or self.view~="offers" or self.result~=target) then return end
        if not result then self:Status(reason); return end
        self.result, self.rows, self.view, self.selected = result, result.rows, "offers", nil
        self:Status(string.format("%s: %d price rows. Prices are per item; item buyouts buy the entire auction.", result.name, #result.rows))
    end,false,true)
end
function M:CanBackToShopping()
    local f=A.suite
    if not f or f.tab~="Shopping" or self.view~="offers" or self.pending or A.Scanner:Busy() or A.cancelUndercutBatch then return false end
    if not self:Busy() then return true end
    local j=self.job
    return not self.sequence and j and (j.kind=="search" or j.kind=="searchMetadata")
        and self.result and j.key and A.Key(j.key)==A.Key(self.result.key) or false
end
function M:BackToShopping()
    if not self:CanBackToShopping() then return false end
    if self:Busy() then self:Stop("Listing lookup stopped.") end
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
    self:Status(reason .. ". Refresh to try again.")
    readCallback(self,job,nil,reason)
end
function M:More(count, full, name, argument)
    local job = self.job
    if full then return false end
    job.stalls = count <= job.lastCount and job.stalls + 1 or 0
    job.lastCount = count
    if job.stalls >= 3 then self:Fail("Pagination stopped making progress"); return true end
    self:Queue(name, argument)
    return true
end
function M:BrowseEvent()
    local job = self.job
    if not job or (job.kind ~= "browse" and job.kind ~= "listBrowse") or not job.waiting then return end
    local raw = AH.GetBrowseResults()
    if self:More(#raw, AH.HasFullBrowseResults(), "RequestMoreBrowseResults") then return end
    -- The shared client result table can change after another query. Copy only
    -- cheap fields here, then resolve metadata in bounded batches.
    job.browseRows, job.rows, job.browseIndex = {}, {}, 1
    for _, r in ipairs(raw) do
        if r.itemKey and (not job.allowed or job.allowed[A.Key(r.itemKey)]) then
        job.browseRows[#job.browseRows + 1] = {key = copyKey(r.itemKey), price = r.minPrice,
            quantity = r.totalQuantity, link = r.appearanceLink, seen = time()}
        end
    end
    job.waiting = false
    self:ProcessBrowse()
end
function M:ProcessBrowse()
    local job = self.job
    if not job or not job.browseRows then return end
    for _ = 1, 100 do
        local row = job.browseRows[job.browseIndex]
        if not row then break end
        local info = AH.GetItemKeyInfo(row.key)
        row.name = A.ResolveName(row.key, row.link)
        job.rows[#job.rows + 1] = row
        -- Browse rows lack a per-auction stack size. Only commodity browse prices
        -- are unambiguously unit prices; record gear after its detailed search.
        if job.kind~="listBrowse" and info and info.isCommodity then self:Remember(row.key, row.name, row.price, row.quantity, true) end
        job.browseIndex = job.browseIndex + 1
    end
    if job.browseIndex <= #job.browseRows then
        self:Status(string.format("Loading catalogue details: %d / %d", job.browseIndex - 1, #job.browseRows)); return
    end
    table.sort(job.rows, function(a, b) return (a.price or math.huge) < (b.price or math.huge) end)
    self:PruneHistory()
    self:Complete(job.rows)
end
-- Read server order before the display sort. A mixed/aggregated price level
-- cannot establish which same-price competitors precede an individual auction.
local function capturePosition(state,r,price)
    if not state.valid then return end
    local quantity=r.quantity
    if not valid(price,0.000001,1e12) or not valid(quantity,1,1e12) or quantity~=math.floor(quantity)
        or state.price and price<state.price or r.auctionID and state.ids[r.auctionID] then
        state.valid=false;return
    end
    if r.auctionID then state.ids[r.auctionID]=true end
    if state.price~=price then
        state.price=price;state.group={before=state.total,competing=0}
    end
    local group=state.group
    local many=(r.totalNumberOfOwners or 0)>1 or r.owners and #r.owners>1
    local player=r.containsOwnerItem or r.owners and r.owners[1]=="player"
    local own=player or r.containsAccountItem
    local ownerQuantity=r.numOwnerItems
    if ownerQuantity~=nil and (not valid(ownerQuantity,0,quantity) or ownerQuantity~=math.floor(ownerQuantity)) then
        state.valid=false;return
    end
    -- Account-only stock is also ours. Without a split, a mixed account bucket
    -- leaves even the count of competing units uncertain.
    if own and (ownerQuantity==nil or r.containsAccountItem and not player) then
        if many then state.valid=false;return end
        ownerQuantity=quantity
    end
    ownerQuantity=ownerQuantity or 0
    local competing=quantity-ownerQuantity
    if many or not r.auctionID or ownerQuantity>0 and competing>0 then group.ambiguous=true end
    if player and r.auctionID and ownerQuantity==quantity and not many then
        state.byID[r.auctionID]={count=group.before+group.competing,cheaper=group.before,tied=group.competing,
            quantity=quantity,price=price,group=group}
    end
    group.competing=group.competing+competing;state.total=state.total+competing
end
function M:ItemsAhead(row)
    local age=row.checked and time()-row.checked
    local count=row.itemsAhead
    if not row.sold and not row.cancelled and age and age>=0 and age<=120
        and valid(count,0,1e12) and count==math.floor(count) then return count end
end
function M:SearchEvent(commodity, keyOrID)
    local job = self.job
    if not job or job.kind ~= "search" or not job.waiting or job.commodity ~= commodity then return end
    if commodity then
        if keyOrID ~= job.key.itemID then return end
    elseif not keyOrID or A.Key(keyOrID) ~= A.Key(job.key) then return end
    local id, key = job.key.itemID, job.key
    local count = commodity and AH.GetNumCommoditySearchResults(id) or AH.GetNumItemSearchResults(key)
    local full = commodity and AH.HasFullCommoditySearchResults(id) or (not commodity and AH.HasFullItemSearchResults(key))
    if self:More(count, full, commodity and "RequestMoreCommoditySearchResults" or "RequestMoreItemSearchResults", commodity and id or key) then return end
    local result = {key = copyKey(key), name = job.name, rows = {}, commodity = commodity, seen = time(), serial = self.serial, byID = {}}
    if job.trackPosition then result.positions={valid=true,total=0,ids={},byID={}} end
    local quantity, seen = 0, {}
    for i = 1, count do
        local r = commodity and AH.GetCommoditySearchResultInfo(id, i) or AH.GetItemSearchResultInfo(key, i)
        if not r then self:Fail("A listing disappeared during the query"); return end
        local price = commodity and r.unitPrice or (r.buyoutAmount and r.quantity > 0 and r.buyoutAmount / r.quantity)
        if result.positions and price and price>0 then capturePosition(result.positions,r,price) end
        if price and price > 0 and r.quantity > 0 and not seen[r.auctionID or i] then
            seen[r.auctionID or i] = true
            local own = r.containsOwnerItem or r.containsAccountItem or (r.owners and r.owners[1] == "player")
            -- Commodity price buckets can combine our stock with other sellers.
            local available = commodity and math.max(0, r.quantity - (r.numOwnerItems or (own and r.quantity or 0))) or (own and 0 or r.quantity)
            local row = {key = copyKey(key), name = job.name, link = r.itemLink, price = price,
                quantity = r.quantity, available = available, total = r.buyoutAmount, auctionID = r.auctionID,
                own = own, ownerQuantity = r.numOwnerItems, ownerItem = r.containsOwnerItem or (r.owners and r.owners[1] == "player"),
                commodity = commodity, seen = result.seen, serial = result.serial}
            result.rows[#result.rows + 1] = row
            if row.auctionID then result.byID[row.auctionID] = row end
            quantity = quantity + r.quantity
            result.minimum = math.min(result.minimum or price, price)
            if available > 0 then result.competitor = math.min(result.competitor or price, price) end
        end
    end
    table.sort(result.rows, function(a, b) return a.price < b.price end)
    if A.RememberDepth then A.RememberDepth(result) end
    self:Remember(key, result.name, result.minimum, quantity)
    self:Complete(result)
end
function M:TradeTick()
    -- This flag protects only the synchronous quote-start hook. Clear it
    -- after a Lua error unwinds a direct call, without losing a late receipt.
    self.ownTrade=false
    local pending=self.pending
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
    if pending and GetTime()-pending.at >= (pending.timeout or 45) then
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
    if job.kind=="searchMetadata" then
        -- Opt-in for writ purchases: cold metadata must load before selecting
        -- item or commodity queries. Bounded polling sends no auction requests.
        if GetTime()<job.metadataPoll then return end
        job.metadataPoll=GetTime()+.2
        if AH.GetItemKeyInfo(job.key) then
            self:Search(job.key,job.callback,true,false,job.trackPosition)
            if self.job then self.job.viewRefresh=job.viewRefresh end
        elseif GetTime()>=job.metadataUntil then self:Fail("Item details unavailable; check prices again")end
        return
    end
    if job.browseRows then self:ProcessBrowse(); return end
    if job.waiting and GetTime() - job.sent > 45 then self:Fail("Server response timed out"); return end
    if job.waiting and self.sequence and self.sequence.listRefresh then A.ListRefreshWaiting(self.sequence,GetTime()-job.sent,true) end
    local action = job.action
    if not action then return end
    if action.notReadyAt and GetTime()-action.notReadyAt>=30 or GetTime()-action.at>=90 then
        self:Stop("Auction server stayed busy. Close and reopen the AH, then retry. Saved prices kept.");return
    end
    if GetTime() - math.max(self.lastRequest or -1, A.lastAHRequest or -1) < .8 then return end
    if not AH.IsThrottledMessageSystemReady() then
        action.notReadyAt=action.notReadyAt or GetTime()
        if self.sequence and self.sequence.listRefresh then A.ListRefreshWaiting(self.sequence,GetTime()-action.notReadyAt,false) end
        return
    end
    action.notReadyAt=nil
    job.action, job.waiting, job.sent = nil, true, GetTime()
    self.lastRequest, self.ownQuery = GetTime(), true
    A.lastAHRequest = GetTime()
    local ok, answer = pcall(AH[action.name], unpack(action.args))
    self.ownQuery = false
    if not ok then self:Fail("Auction API error: " .. tostring(answer))
    elseif self.job == job and answer == true and job.kind == "search" then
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
                r.price, r.seen = result.competitor, result.seen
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
function M:OwnedEvent()
    local job = self.job
    if not job or job.kind ~= "owned" or not job.waiting or not AH.HasFullOwnedAuctionResults() then return end
    local rows,portions = {},{}
    local stock=A.db.inventory and A.db.inventory[self.scope]
    local soldOrder=stock and stock.auctions and stock.auctions.soldOrder
    for i = 1, AH.GetNumOwnedAuctions() do
        local r = AH.GetOwnedAuctionInfo(i)
        if r and (r.status==1 or not self:IsCancelledAuction(r.auctionID)) then
            local portion,occurrence
            if r.status==1 then portion,occurrence=A.SoldPortionKey(r,portions) end
            rows[#rows + 1] = {key = copyKey(r.itemKey), auctionID = r.auctionID,soldOccurrence=occurrence,
            soldOrder=portion and soldOrder and soldOrder[portion],
            name = A.ResolveName(r.itemKey, r.itemLink) or "Loading item name...",
            link = r.itemLink, quantity = r.quantity, total = r.buyoutAmount,
            sold = r.status == 1, bidder = r.bidder, check = r.status == 1 and "Sold" or "Not checked"} end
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
            for _, row in ipairs(groups[A.Key(k)]) do
                local live = owned[row.auctionID]
                local unchanged = self:SameOwnedAuction(row,live)
                local price = result and unchanged and self:OwnedUnitPrice(row,result) or nil
                row.price, row.competitor, row.checked = price, result and result.competitor, time()
                if price then A.RememberOwnedUnitPrice(row) end
                local positions=result and result.positions
                local position=positions and positions.valid and positions.byID[row.auctionID]
                if price and position and not position.group.ambiguous and position.price==price and position.quantity==row.quantity then
                    row.itemsAhead,row.aheadCheaper,row.aheadTied=position.count,position.cheaper,position.tied
                end
                row.undercut = price and result and result.competitor and result.competitor < price or false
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
function M:ReadBags(quiet)
    self.bags = {}
    local groups={}
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and not info.isLocked then
                local location = ItemLocation:CreateFromBagAndSlot(bag, slot)
                local count = AH.GetAvailablePostCount(location)
                if count and count > 0 then
                    local key = AH.GetItemKeyFromItem(location)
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
end
function M:RefreshDirtyBags()
    local f = A.suite
    if not self.bagsDirty or self.bagRefreshAt and GetTime()<self.bagRefreshAt or not A.ahOpen or not A.FrameVisible(f)
        or (f.tab ~= "Selling" and f.tab ~= "SellQueue" and f.tab ~= "Home")
        or self:Busy() or self.pending or A.Scanner:Busy() then return end
    local selected = f.tab == "Selling" and f.selected
    self:ReadBags(true)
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
                A.SyncSellQuantity(selected,true)
                break
            end
        end
        if not found then f.selected = nil; self.sellResult = nil end
    end
    A.RefreshSuite()
end
function M:SellSearch(row, callback, keepPrice)
    if not row then return end
    local draftPrice = A.suite and A.suite.sellPrice:Signature()
    self:Search(row.key, function(result, reason)
        self.sellResult = result
        if result then
            row.price = result.competitor or result.minimum
            row.livePriceAt,row.savedEstimate=result.seen,false
            if not keepPrice and A.SetSellPrice and (not A.suite or (A.suite.selected == row and A.suite.sellPrice:Signature() == draftPrice)) then A.SetSellPrice(row.price) end
            self:Status(result.competitor and ("Lowest other-seller unit ask: " .. A.MoneyText(result.competitor)) or "No competing buyout found. Enter your own unit price.")
        else self:Status(reason) end
        if callback then callback(result, reason) end
    end)
end
function M:InstallHooks()
    if self.hooked then return end
    self.hooked = true
    for _, name in ipairs({"SendBrowseQuery", "SendSearchQuery", "SendSellSearchQuery", "SearchForItemKeys",
        "SearchForFavorites", "RefreshItemSearchResults", "RefreshCommoditySearchResults",
        "RequestMoreBrowseResults", "RequestMoreItemSearchResults", "RequestMoreCommoditySearchResults", "ReplicateItems"}) do
        if type(AH[name]) == "function" then hooksecurefunc(AH, name, function()
            if not self.ownQuery then
                self.serial = self.serial + 1
                if self:Busy() or self.pending then self:Stop("Another AH search interrupted this task") end
            end
        end) end
    end
    if AH.StartCommoditiesPurchase then hooksecurefunc(AH, "StartCommoditiesPurchase", function()
        if self.pending and not self.ownTrade then self:Stop("Another commodity purchase replaced this quote") end
    end) end
end
