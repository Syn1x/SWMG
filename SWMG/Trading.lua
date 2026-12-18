local addonName, A = ...
local M, AH = A.Market, C_AuctionHouse
local function integer(value, low, high)
    return type(value) == "number" and value == value and value >= low and value <= high and value == math.floor(value)
end
local function affordable(cost) return cost <= GetMoney() end
-- The generic success has no item or quantity. Once an order times out,
-- require the item-specific receipt for overlapping purchases in this session.
local function receiptGuard()
    local guard=M.missingCommodityReceipts
    return guard and guard.scope==M.scope and guard.state==A.FeatureState() and guard
end
local function receiptKey(id,quantity) return id.."/"..quantity end
function M:RememberMissingCommodityReceipt(p)
    local guard=receiptGuard() or {scope=self.scope,state=A.FeatureState(),orders={}}
    self.missingCommodityReceipts=guard
    guard.orders[receiptKey(p.key.itemID,p.quantity)]={kind="commodity",key=self.CopyKey(p.key),quantity=p.quantity,
        total=p.total,link=p.link,name=p.name,sniperOrder=p.sniperOrder and true}
end
-- Activity is diagnostic. An observer error cannot strand an order before
-- its native call or prevent a confirmed receipt from reaching the ledger.
local function recordActivity(callback,...)
    local ok,entry=pcall(callback,...)
    if ok then return entry end
    A.RecordTaskError("Sniper activity",entry)
end
local function callState(p,state,detail)
    if p and p.call then p.call.state,p.call.detail=state,detail end
end
local function beginCall(p,action)
    local call={action=action,state="Calling",at=time(),started=GetTime()}
    p.action,p.call,M.lastTradeCall=action,call,call
    A.TradeProgressBegin(p,action)
    if type(AH[action])~="function" then
        M:FailTrade("This client does not provide "..action..". Nothing submitted.")
        return
    end
    if p.sniperOrder and action=="StartCommoditiesPurchase" then
        recordActivity(A.SniperQuoteRequested,p)
    elseif p.sniperOrder then
        recordActivity(A.LogSniperActivity,p.sniperOrder,"sent","Buy submitted",action,
            p.quantity or p.row.quantity,p.total or p.maxTotal)
    end
    return call
end
local function returned(call)
    -- Native success/failure/quote events can fire before the API returns.
    if call.state=="Calling" then call.state="Waiting for server" end
end
local auctionErrorNames = {"ERR_NOT_ENOUGH_MONEY", "ERR_ITEM_NOT_FOUND", "ERR_RESTRICTED_ACCOUNT_TRIAL", "ERR_HAS_RESTRICTION",
    "ERR_AUCTION_HIGHER_BID", "ERR_AUCTION_BID_INCREMENT", "ERR_AUCTION_BID_OWN", "ERR_AUCTION_HOUSE_BUSY",
    "ERR_AUCTION_HOUSE_UNAVAILABLE", "ERR_AUCTION_ITEM_HAS_QUOTE", "ERR_AUCTION_DATABASE_ERROR", "ERR_AUCTION_MIN_BID",
    "ERR_AUCTION_ENOUGH_ITEMS", "ERR_AUCTION_REPAIR_ITEM", "ERR_AUCTION_USED_CHARGES", "ERR_AUCTION_QUEST_ITEM",
    "ERR_AUCTION_BOUND_ITEM", "ERR_AUCTION_CONJURED_ITEM", "ERR_AUCTION_LIMITED_DURATION_ITEM", "ERR_AUCTION_BAG",
    "ERR_AUCTION_EQUIPPED_BAG", "ERR_AUCTION_WRAPPED_ITEM", "ERR_AUCTION_LOOT_ITEM", "ERR_AUCTION_DOUBLE_BID", "ERR_NOT_SAME_ACCOUNT"}
local function auctionUIError(message)
    if type(message) ~= "string" or message == "" then return false end
    -- UI_ERROR_MESSAGE also reports spells, movement and other unrelated
    -- actions. Those cannot invalidate a trade already sent to the server.
    for _,name in ipairs(auctionErrorNames) do if message == _G[name] then return true end end
    return false
end
function M:Review(text, status)
    -- Keep prepared/required actions in the page status; never open a modal.
    self.reviewError=nil
    if A.CloseActionMenu then A.CloseActionMenu() end
    if A.HideReview then A.HideReview() end
    local ok,reason=pcall(self.Status,self,status or text)
    if not ok then self.reviewError=tostring(reason) end
    return ok
end
function M:FailTrade(reason, trade, quoteEnded, event, code, serverText)
    local p=trade or self.pending
    local databaseError=p and p==self.pending and p.sniperOrder and p.kind=="commodity" and A.SniperDatabaseError(event,code,serverText)
    -- The native dialog releases its quote when dismissed after a failure.
    -- Only release our current order on a definitive commodity rejection.
    local releaseQuote=p and p==self.pending and p.sniperOrder and not p.quoteEnded
        and (event=="COMMODITY_PURCHASE_FAILED" or event=="COMMODITY_PRICE_UNAVAILABLE"
            or databaseError and AH.GetQuoteDurationRemaining and (AH.GetQuoteDurationRemaining() or 0)>0)
    if databaseError and A.MarkSniperRefresh(p.sniperOrder,event) then
        reason=reason..". Click Refresh to check this item's listings again."
    end
    if p and quoteEnded then p.quoteEnded=true end
    if p and p.sniperOrder and p.call and p.call.started then
        local stage=p.call.action=="StartCommoditiesPurchase" and "Price quote" or "Purchase confirmation"
        reason=string.format("%s (%.2fs) | %s",stage,GetTime()-p.call.started,reason)
    end
    callState(p,"Not confirmed",reason)
    if p and p.sniperOrder then
        p.sniperEnded=true
        recordActivity(A.SniperTradeFailed,p,reason,event,code,serverText)
    end
    self:ClearTrade(releaseQuote)
    if p and p.shoppingOrder and p.listingResult==self.result and self.result then
        local order=p.shoppingOrder
        self.result.shoppingMessage=string.format("%d of %d confirmed. %s",order.requested-order.remaining,order.requested,reason)
        if A.suite and A.suite.tab=="Shopping" then A.suite.selected=nil end
    end
    if p and p.craftOrder then A.StopCraftMaterialOrder() end
    A.TradeProgressFailed(p,reason)
    self:Status(reason)
    if p and p.craftOrder then A.ShowCraftPurchaseState(p,reason) end
    if quoteEnded and p and p.sniperOrder and p.state=="waiting" and p.action=="ConfirmCommoditiesPurchase" then
        A.SniperPurchaseRejected(p.sniperOrder,reason,p.limit,p.quantity,p.total)
    end
end
function A.PreparedDEPurchase(selected)
    local p=A.dePurchase
    if p and p.selected==selected and p.snapshot==A.snapshot and p.serial==M.serial
        and p.quantity==selected.quantity and p.key==A.Key(selected.key)
        and GetTime()-p.at>=0 and GetTime()-p.at<=30 then return p end
end
local function deValue(live,selected)
    local item=A.ReadItem(live.link or selected.item.link,selected.key.itemID)
    if not item then return nil,"Loading gear details. Check prices again in a moment." end
    local estimate=A.Evaluate({key=selected.key,item=item,auctionID=live.auctionID,quantity=live.quantity,
        buyout=live.total,seenAt=live.seen},A.prices,A.db.settings,A.db.priceCaps)
    if not estimate then return nil,"DE value is unavailable. Check material prices or use View listings." end
    if not A.Passes(estimate,A.db.settings) then return nil,"The live buyout no longer meets your DE profit, return or cost filters." end
    local ok,why=A.QualityDE(estimate)
    if not ok then return nil,"DE buyout stopped: "..why.."." end
    if not affordable(live.total) then return nil,"Not enough money for this buyout." end
    if not A.BudgetAllows(live.total) then return nil,"This buyout exceeds your remaining shopping budget." end
    return estimate
end
function A.ReviewDEPurchase(selected)
    if not selected or not selected.key or not selected.item then M:Status("Select a DE result first.");return end
    if not M:Ready() then return end
    if A.loadJob or A.dePreviewJob then M:Status("Wait for the saved DE list to finish preparing.");return end
    local prepared=A.PreparedDEPurchase(selected)
    if prepared then
        local estimate,why=deValue(prepared.row,selected)
        if not estimate then A.dePurchase=nil;M:Status(why);return end
        -- The live price is already shown on the page. This click buys the
        -- checked auction; search callbacks only prepare it.
        A.dePurchase=nil
        M:Buy(prepared.row,prepared.row.quantity,0,nil,nil,true)
        return
    end
    A.dePurchase=nil
    local key=M.CopyKey(selected.key)
    local quantity=selected.quantity
    if not integer(quantity,1,100000) then M:Status("This result has no known auction quantity. Use View listings.");return end
    local auctionID=not selected.snapshotOnly and not selected.savedEstimate and selected.auctionID or nil
    local snapshot=A.snapshot
    M:Search(key,function(result,reason)
        if not result then M:Status(reason or "Live listings are unavailable. Try again.");return end
        if not A.suite or A.suite.tab~="Disenchant" or A.snapshot~=snapshot or A.selected~=selected then
            M:Status("DE price check cancelled because the selection, page or saved scan changed.");return
        end
        if not M:Ready() then return end
        if result.commodity then M:Status("This is not an individual gear listing. Use View listings to inspect it.");return end
        local live
        for _,row in ipairs(result.rows) do
            if not row.own and row.available>0 and row.quantity==quantity and row.auctionID
                and A.Key(row.key)==A.Key(key) and (not auctionID or row.auctionID==auctionID) then live=row;break end
        end
        if not live then M:Status("That gear auction is no longer available at the selected quantity. Use View listings to see other offers.");return end
        local estimate,why=deValue(live,selected)
        if not estimate then M:Status(why);return end
        A.dePurchase={selected=selected,row=live,snapshot=snapshot,serial=M.serial,at=GetTime(),quantity=quantity,key=A.Key(key)}
        M:Status("Buy "..live.quantity.." x "..A.ItemLabel(live).." for "..A.MoneyText(live.total,"cost")
            .." | Est. profit: "..A.ProfitText(A.Money(estimate.profit),estimate.profit)..". Click Buy now.")
    end)
end
function M:Buy(row, quantity, maximum, expectedCost, craftOrder, dePurchase, shoppingOrder, sniperOrder)
    if not row or not row.key or not row.price then self:Status("Select a priced listing."); return end
    if row.savedTier or row.stacks then self:Status("Select a live listing before buying.");return end
    if row.own and row.commodity and (row.available or 0)<=0 then self:Status("There are no other sellers at this price.");return end
    if not self:Ready() then return end
    maximum = tonumber(maximum) or 0
    if not integer(maximum, 0, 1e12) or (maximum > 0 and row.price > maximum) then
        self:Status("This listing exceeds your maximum unit price."); return
    end
    if row.serial~=self.serial or not row.seen or time()-row.seen<0 or time()-row.seen>60 then
        self:Status("Refresh these listings before buying.");return
    end
    -- The native commodity Buy button requests its quote directly. A busy
    -- search channel after a completed book is not a rejected purchase.
    if not (sniperOrder and row.commodity) and AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then
        self:Status("Server busy. Nothing bought; click Buy again when ready.");return
    end
    if row.commodity then
        quantity = tonumber(quantity)
        maximum = tonumber(maximum) or 0
        if not integer(quantity, 1, 100000) or not integer(maximum, 0, 1e12) then self:Status("Enter a whole quantity and a valid maximum unit price."); return end
        local limit = maximum > 0 and math.min(maximum, row.price) or row.price
        local maxTotal=expectedCost
        if sniperOrder then
            -- The listing total is an estimate; each unit may reprice up to the entered cap.
            limit=maximum
            maxTotal=quantity*limit
        end
        if row.vendorBargain then
            local ok,why=A.ValidateVendorPurchase({row=row,quantity=quantity,total=quantity*limit})
            if not ok then self:Status(why);return end
        end
        local estimate = integer(expectedCost, 1, 1e14) and expectedCost or quantity * limit
        if A.BudgetAllows and not A.BudgetAllows(estimate) then self:Status("This order exceeds your remaining shopping budget."); return end
        local expectedUnit=limit
        if sniperOrder then
            local sanitize=AuctionHouseUtil and AuctionHouseUtil.SanitizeAuctionHousePrice
            expectedUnit=sanitize and sanitize(estimate/quantity) or math.ceil(estimate/quantity)
        end
        self.pending = {kind = "commodity", state = "quote", key = row.key, name = row.name,
            quantity = quantity, limit = limit, at = GetTime(),craftOrder=craftOrder,maxTotal=maxTotal,sniperOrder=sniperOrder,
            previewTotal=sniperOrder and estimate,vendorBargain=row.vendorBargain,link=row.link}
        local p=self.pending
        A.CapturePurchaseView(p,row)
        local call=beginCall(p,"StartCommoditiesPurchase")
        if not call then return end
        if sniperOrder then sniperOrder.used=true end
        self.ownTrade = true
        AH.StartCommoditiesPurchase(row.key.itemID, quantity, expectedUnit)
        self.ownTrade = false
        returned(call)
        -- Keep the clicked approval button and its parents intact through
        -- submission. Synchronous replies may already have replaced the UI.
        if self.pending~=p then return end
        if sniperOrder and p.state=="review" then self:Confirm(p);return end
        if craftOrder then A.ShowCraftPurchaseState(p) end
        if p.state == "quote" then
            self:Status("Requesting a live quote for " .. quantity .. " x " .. A.ItemLabel(row) .. ".")
        end
    else
        if row.own then self:Status("Your own auctions cannot be purchased.");return end
        if not row.auctionID or row.auctionID<=0 then
            self:Status("Auction ID unavailable. Refresh listings before buying.");return
        end
        if not integer(row.total,1,1e14) or not integer(row.quantity,1,100000) then self:Status("Refresh this auction before buying.");return end
        if not affordable(row.total) then self:Status("Not enough money for this buyout.");return end
        if not A.BudgetAllows(row.total) then self:Status("This buyout exceeds your remaining shopping budget.");return end
        local vendorOK,vendorWhy=A.ValidateVendorPurchase({row=row,total=row.total})
        if not vendorOK then self:Status(vendorWhy);return end
        self.pending={kind="item",state="review",row=row,total=row.total,at=GetTime(),craftOrder=craftOrder,dePurchase=dePurchase,shoppingOrder=shoppingOrder,sniperOrder=sniperOrder}
        A.CapturePurchaseView(self.pending,row)
        if shoppingOrder and self.pending.listingResult then self.pending.listingResult.shoppingOrder=shoppingOrder end
        if sniperOrder then sniperOrder.used=true end
        self:Confirm()
    end
end
function M:CommodityQuote(unit, total)
    local p = self.pending
    if not p or p.kind ~= "commodity" or not (p.state=="quote" or p.sniperOrder and p.state=="review") then return end
    if p.sniperOrder and type(total)=="number" and total<p.quantity then
        self:FailTrade("Invalid quote total for this quantity.");return
    end
    callState(p,"Quote received","COMMODITY_PRICE_UPDATED")
    if p.craftOrder and p.craftOrder.plan.buyFullBatch and integer(unit,1,1e12) and unit>p.limit then
        -- The server can report an average here, not a specific listing tier.
        p.craftOrder.entry.nextAboveLimit=nil
        self:FailTrade("Server quote "..A.Money(unit).." per unit exceeds your limit of "..A.Money(p.limit)..". Check prices again.")
        return
    end
    if not integer(unit, 1, 1e12) or not integer(total, 1, 1e14)
        or unit > p.limit or total > p.quantity * p.limit or p.maxTotal and total>p.maxTotal or not affordable(total) then
        if p.sniperOrder and integer(unit,1,1e12) and integer(total,1,1e14) then
            local detail="WoW quoted "..A.Money(unit).." per unit and "..A.Money(total).." for "..p.quantity
                ..". Your cap is "..A.Money(p.limit).." per unit ("..A.Money(p.maxTotal).." for this quantity)."
            if unit>p.limit then p.sniperFailureTitle="Quoted unit above cap"
            elseif total>p.maxTotal then p.sniperFailureTitle="Stack total above cap"
            else p.sniperFailureTitle="Insufficient gold";detail=detail.." Insufficient gold." end
            p.rejectedQuote,p.unit=total,unit
            if total>p.maxTotal then detail=detail.." Stack is "..A.Money(total-p.maxTotal).." over cap." end
            if unit>p.limit or total>p.maxTotal then p.sniperOrder.overCapQuantity=p.quantity end
            detail=detail.." Listed estimate: "..A.Money(p.previewTotal).."."
            self:FailTrade(detail,p,false,"COMMODITY_PRICE_UPDATED")
            return
        end
        self:FailTrade("Live quote exceeds the selected price, maximum budget, or your available money. Refresh listings."); return
    end
    if p.state=="quote" and not p.sniperOrder then p.at=GetTime() end
    p.total, p.unit, p.state = total, unit, "review"
    if A.BudgetAllows and not A.BudgetAllows(total) then
        if p.sniperOrder then
            p.sniperFailureTitle="Budget reached"
        end
        self:FailTrade("Live quote exceeds your remaining shopping budget.");return
    end
    local vendorOK,vendorWhy=A.ValidateVendorPurchase(p)
    if not vendorOK then self:FailTrade(vendorWhy);return end
    -- A matching quote completes the order the player already authorized.
    -- If the native start call is still on the stack, its caller submits as
    -- soon as it returns. This avoids a nested native call or a second click.
    if not (p.sniperOrder and self.ownTrade) then self:Confirm(p) end
end
function M:ValidatePost(row, quantity, price, duration)
    if not row or not integer(price, 1, 1e12) or not integer(quantity, 1, 100000)
        or not integer(duration, 1, 3) then return nil, "Enter a positive unit price and whole quantity." end
    if quantity~=1 and A.SellOneOnly() then return nil, "One only is on. Set quantity to 1 or untick One only." end
    if A.IsProtected and A.IsProtected(row.key) then return nil, "This item is marked Keep / protected. Unprotect it in the DE workbench before posting with SWMG." end
    if A.SellProfile and price < (A.SellProfile(row.key).floor or 0) then return nil, "This price is below your saved minimum for this item." end
    if A.Profession then local ok, reason = A.Profession:ValidateGroup(row, quantity, price); if not ok then return nil, reason end end
    local info = C_Container.GetContainerItemInfo(row.bag, row.slot)
    if not info or info.itemID ~= row.itemID or info.hyperlink and info.hyperlink ~= row.link or not C_Item.DoesItemExist(row.location) then
        return nil, "The selected bag slot changed. Refresh bags."
    end
    local key = AH.GetItemKeyFromItem(row.location)
    local count = AH.GetAvailablePostCount(row.location)
    if info.isLocked or not info.hyperlink or not key or not integer(count, 0, 1e12) then
        row.waitingForPostInfo = true
        return nil, "Bag details are loading. Try posting again when the item is ready."
    end
    row.waitingForPostInfo = nil
    if A.Key(key) ~= A.Key(row.key) then return nil, "The selected item moved. Refresh bags." end
    if quantity > count then return nil, "That quantity is no longer available." end
    if not row.commodity and quantity ~= 1 then return nil, "Equipment is posted one item at a time." end
    local deposit
    if row.commodity then deposit = AH.CalculateCommodityDeposit(row.itemID, duration, quantity)
    else deposit = AH.CalculateItemDeposit(row.location, duration, quantity) end
    if not deposit then return nil, "The server could not calculate a deposit." end
    if not affordable(deposit) then return nil, "Not enough money for the deposit." end
    return deposit
end
function M:PreparePost(row, quantity, price, duration, deferReview, source)
    if not self:Ready() then return end
    local deposit, reason = self:ValidatePost(row, quantity, price, duration)
    if not deposit then self:Status(reason); return end
    if source~="Sniper" and A.SaveSellProfile then A.SaveSellProfile(row, quantity, price, A.SellProfile(row.key).floor or 0, duration, true) end
    self.pending = {kind = "post", state = "review", row = row, quantity = quantity, price = price,
        duration = duration, deposit = deposit, at = GetTime(), source=source}
    local net = math.floor(price * quantity * (1 - A.db.settings.cut / 100))
    local warning = ""
    local _, _, _, _, _, _, _, _, _, _, vendor = C_Item.GetItemInfo(row.link)
    if vendor and price < vendor then warning = "\nCAUTION: unit price is below vendor value." end
    if self.sellResult and self.sellResult.competitor and price < self.sellResult.competitor * .5
        and A.Key(self.sellResult.key) == A.Key(row.key) then warning = warning .. "\nCAUTION: below half the observed competing ask." end
    local text="Post " .. quantity .. " x " .. A.ItemLabel(row) .. "\nUnit price: " .. A.MoneyText(price)
        .. " | Total: " .. A.MoneyText(price * quantity) .. "\nDuration: " .. ({2, 8, 24})[duration]
        .. " hours | Deposit charged now: " .. A.MoneyText(deposit,"cost")
        .. "\nProceeds if sold, after configured fee: " .. A.MoneyText(net) .. warning
    if not deferReview then self:Review(text) end
    if source~="Sniper" then A.CaptureSelectedPost(self.pending) end
    return self.pending, warning
end
local function validUndercut(amount)
    return type(amount) == "number" and amount == amount and amount >= 0 and amount <= 1e12 and amount == math.floor(amount)
end
function A.SellingUndercut()
    local state = A.FeatureState()
    local amount = state and state.sellUndercut
    return validUndercut(amount) and amount or 10
end
function A.SaveSellingUndercut(amount)
    if not validUndercut(amount) or M:Busy() or M.pending or A.Scanner:Busy() then return false end
    local state = A.FeatureState()
    if not state then return false end
    state.sellUndercut = amount
    return true
end
local invalidUndercut = "Undercut needs whole gold, silver and copper. Silver and copper must be 0-99."
-- Some price buckets say they contain our items without reporting how many.
-- Use the client's already loaded active auctions only for those buckets.
local function ownedAtLowest(result)
    if not AH.HasFullOwnedAuctionResults or not AH.HasFullOwnedAuctionResults() then return end
    local owned,complete=M:OwnedIndex()
    if not complete then return end
    local token,count=A.Key(result.key),0
    for id,r in pairs(owned) do
        if (not r.status or r.status==0) and A.AuctionBelongsHere(r) and not M:IsCancelledAuction(id)
            and (r.timeLeftSeconds==nil or r.timeLeftSeconds>0) and r.itemKey and A.Key(r.itemKey)==token
            and (r.quantity or 0)>0 and (r.buyoutAmount==result.minimum or r.buyoutAmount==result.minimum*r.quantity) then
            local price=M:OwnedUnitPrice({auctionID=id,key=r.itemKey,total=r.buyoutAmount,quantity=r.quantity},result)
            if not price then return end
            if price==result.minimum then count=count+r.quantity end
        end
    end
    return count
end

function M:RememberSellingDepth(result)
    A.RememberDepth(result)
    local lowest=result.minimum
    if not lowest then return end
    -- A split result can have several rows at the same price. A grouped
    -- result can represent both us and competitors in a single row.
    local total,rivals,ours,unclear=0,0,false,false
    for _,r in ipairs(result.rows) do
        if r.price~=lowest then break end
        local qty=r.listedQuantity or r.quantity
        total=total+qty
        local mine=integer(r.ownerQuantity,1,qty) and r.ownerQuantity or nil
        if r.own or mine then
            ours=true
            if mine and mine<qty then rivals=rivals+qty-mine
            elseif r.multipleOwners then rivals=rivals+1
            elseif not mine and qty>1 and not r.singleOwner and r.ownerItem then unclear=true end
        else
            rivals=rivals+qty
        end
    end
    if not ours then return end
    if unclear and rivals==0 then
        local owned=ownedAtLowest(result)
        if owned and owned>0 and owned<=total then rivals=total-owned
        else result.unknownSplit=true end
    end
    if rivals==0 then
        result.matchOwn=true
        return
    end
    result.tiedLowest=true
    result.competitor=lowest
    -- Mixed groups can prove a rival exists without exposing a buyable
    -- auction ID. Include the tier in the gap warning only, never in Shopping.
    local book=A.MarketDepth()[A.Key(result.key)]
    if book and book.levels[1] and book.levels[1].price>lowest then
        local levels={{price=lowest,quantity=rivals}}
        for _,level in ipairs(book.levels) do levels[#levels+1]=level end
        result.gapDepth={base=book,levels=levels,at=book.at}
    end
end

local function undercutFromResult(result, amount)
    if result.matchOwn then
        if result.minimum>=1 and result.minimum<=1e12 then return math.floor(result.minimum) end
        return nil,"Your listing has no valid unit price."
    end
    local lowest = result.competitor
    if not lowest then return nil, "No other seller has a buyout. Enter your own price." end
    -- Some item-stack unit asks contain fractions of a copper. Posting only
    -- accepts whole copper; round down to subtract at least the chosen amount.
    if type(lowest) ~= "number" or lowest ~= lowest or lowest > 1e12 or lowest - amount < 1 then
        return nil, "The lowest ask is too low for this undercut. Lower the undercut or enter a unit price."
    end
    return math.floor(lowest - amount)
end

-- Only the response to this button's own request can enable its next click.
-- Time bounds the confirmation gesture, never the reuse of a previous search.
local UNDERCUT_CLICK_SECONDS = 2
local function sameSellDraft(f, check)
    return f == A.suite and f.tab == "Selling" and f.selected == check.row
        and check.unit == f.sellPrice:Signature() and check.quantity == f.sellQty:GetText()
        and check.floor == f.sellFloor:GetCopper() and check.duration == f.durationIndex
        and check.undercut == f.sellUndercut:GetCopper()
end
function A.UndercutPrice(row)
    local f = A.suite
    local check = f and f.undercutCheck
    if not row or not check or check.row ~= row or not check.result then return end
    local result = check.result
    if not sameSellDraft(f, check) or GetTime() >= check.expires
        or M.sellResult ~= result or result.serial ~= M.serial or A.Key(result.key) ~= A.Key(row.key)
        or check.book ~= A.FreshSellingDepth(row) then
        f.undercutCheck = nil
        return
    end
    return check.price
end
function A.CheckSellUndercut(suggestOnly, amount)
    local f = A.suite
    local row = f and f.tab == "Selling" and f.selected
    if not row then M:Status("Select a bag item first."); return end
    if not M:Ready() then return end
    f.undercutCheck = nil
    if amount == nil then amount = f.sellUndercut:GetCopper() end
    if not validUndercut(amount) then M:Status(invalidUndercut); return end
    local check = {row=row, unit=f.sellPrice:Signature(), quantity=f.sellQty:GetText(),
        floor=f.sellFloor:GetCopper(), duration=f.durationIndex, undercut=f.sellUndercut:GetCopper()}
    f.undercutCheck = check
    M:SellSearch(row, function(result)
        if f.undercutCheck ~= check then return end
        f.undercutCheck = nil
        if not result or not sameSellDraft(f, check) or not A.ahOpen or not A.FrameVisible(f)
            or result.serial ~= M.serial or A.Key(result.key) ~= A.Key(row.key) then return end
        local price, reason = undercutFromResult(result, amount)
        if not price then M:Status(reason); return end
        if suggestOnly then A.SetSellPrice(price); return end
        if not check.floor then M:Status("Enter a valid minimum price."); return end
        if price < check.floor then M:Status("Undercutting would go below your minimum. Nothing posted."); return end
        check.book = A.FreshSellingDepth(row)
        if not check.book then M:Status("No live price levels received. Check again."); return end
        check.result, check.price, check.expires = result, price, GetTime() + UNDERCUT_CLICK_SECONDS
        f.undercutCheck = check
        A.RefreshSellingDraft()
    end, true)
end
local GAP_PERCENT = 30
function A.IsLowPriceGap(low,higher)
    return low*100<=higher*(100-GAP_PERCENT)
end

function A.FreshSellingDepth(row)
    if not row or not row.key then return end
    local book = A.MarketDepth()[A.Key(row.key)]
    local age = book and time() - book.at
    if age and age >= 0 and age <= 30 then
        local gap=M.sellResult and M.sellResult.gapDepth
        return gap and gap.base==book and gap or book
    end
end

local function lowPriceGap(book, price)
    local levels = book.levels
    local low, following = levels[1], levels[2]
    if not following or not A.IsLowPriceGap(math.max(low.price,price),following.price) then return end
    if low.quantity == 1 then return true end
    local higher = 0
    for i = 2, #levels do
        higher = higher + levels[i].quantity
        if higher > low.quantity then return true end
    end
end

function A.ContinueInlinePost()
    local p=M.pending
    if p and p.kind=="post" and p.state=="serverReview" then M:Confirm();return true end
end
function A.PostSelectedItem()
    if A.ContinueInlinePost() then return end
    local f=A.suite
    if not f or f.tab~="Selling" or not M:Ready() then return end
    f.undercutCheck = nil
    local row = f.selected
    if not row then M:Status("Select a bag item first."); return end
    if not A.FreshSellingDepth(row) then
        M:SellSearch(row, function(result)
            if result and f.tab=="Selling" and f.selected==row then
                M:Status("Listings checked. Set your unit price, then click Post now.")
            end
        end, true)
        return
    end
    local price, quantity = f.sellPrice:GetCopper(), tonumber(f.sellQty:GetText())
    if not price or price<=0 or not A.SaveSellProfile(row,quantity,price,f.sellFloor:GetCopper(),f.durationIndex,true) then
        M:Status("Enter a valid quantity, price and minimum.");return
    end
    if M:PreparePost(row,quantity,price,f.durationIndex,true) then M:Confirm() end
end
function A.CancelAuctionNow(row)
    local p=M.pending
    if p and p.kind=="cancel" and p.state=="review" and row and A.SameRow(p.row,row) then M:Confirm();return end
    M:PrepareCancel(row,true)
    p=M.pending;if p and p.kind=="cancel" and p.state=="review" and p.row==row then M:Confirm() end
end
function A.UndercutAndPost()
    if A.ContinueInlinePost() then return end
    local f = A.suite
    local row = f and f.tab == "Selling" and f.selected
    if not row then M:Status("Select a bag item first."); return end
    if not M:Ready() then return end
    local price = A.UndercutPrice(row)
    if not price then return A.CheckSellUndercut() end
    local result = f.undercutCheck.result
    f.undercutCheck = nil
    -- The client can replace results without a second update event. Read
    -- its current listings on the click, without a second network round trip.
    local count, full, missing = A.SearchResultState(result.key, result.commodity)
    local latest = full and not missing and M:ReadListingBook(result.key, result.commodity, result.name, count)
    if latest then M:RememberSellingDepth(latest) end
    -- A new seller can tie us without changing the displayed minimum.
    if not latest or latest.minimum~=result.minimum or latest.matchOwn~=result.matchOwn
        or undercutFromResult(latest,f.sellUndercut:GetCopper())~=price then return A.CheckSellUndercut() end
    M.sellResult=latest
    local floor, quantity = f.sellFloor:GetCopper(), tonumber(f.sellQty:GetText())
    if not floor then M:Status("Minimum price needs whole gold, silver and copper; silver/copper must be 0-99."); return end
    if price < floor then M:Status("Undercutting would go below your minimum. No posting sent."); return end
    if not A.SaveSellProfile(row, quantity, price, floor, f.durationIndex, true) then
        M:Status("Enter a whole quantity and a valid minimum and duration."); return
    end
    local pending = M:PreparePost(row, quantity, price, f.durationIndex, true)
    if not pending then return end
    -- Only this explicit button click sends the post. Search completion,
    -- tab changes and selection advancement never post automatically.
    M:Confirm()
    if f.selected==row then f.sellPrice:SetCopper(price) end
end
function M:PrepareCancel(row, deferReview)
    if not row or not self:Ready() then return end
    local live = self:OwnedAuction(row.auctionID)
    if not self:SameOwnedAuction(row,live) or not AH.CanCancelAuction(row.auctionID) then self:Status("This auction changed or cannot be cancelled. Refresh your auctions."); return end
    local cost = AH.GetCancelCost(row.auctionID)
    if not A.ValidCancelCost(cost) then self:Status("Cancellation fee unavailable. Wait for the auction house, then click Cancel again.");return end
    if not affordable(cost) then self:Status("Not enough money for the cancellation fee."); return end
    self.pending = {kind = "cancel", state = "review", row = row, cost = cost, at = GetTime()}
    if not deferReview then self:Review("Cancel " .. row.quantity .. " x " .. A.ItemLabel(row) .. "\nCancellation fee: " .. A.MoneyText(cost,"cost")
        .. "\nThe original deposit is forfeited. Recover the item from your mailbox before reposting.") end
end
function M:Confirm(approvedPost)
    local p = self.pending
    if not p or approvedPost and approvedPost ~= p then return end
    local overriding = p.kind == "post" and p.state == "priceGapWarning" and approvedPost == p
    if not overriding and p.state ~= "review" and p.state ~= "serverReview" then return end
    if not A.ahOpen or InCombatLockdown() or self:Busy() or A.Scanner:Busy() then self:FailTrade("Action cancelled; auction house unavailable or busy."); return end
    if GetTime() - p.at > 30 then self:FailTrade("Review expired. Refresh and try again."); return end
    if p.kind=="cancelUndercuts" then A.ConfirmCancelUndercuts(p);return end
    if p.craftOrder then local ok,why=A.ValidateCraftPurchase(p);if not ok then self:FailTrade(why);return end end
    if p.sniperOrder then
        local valid,why,title=A.SniperQuoteCurrent(p)
        if not valid then p.sniperFailureTitle=title;self:FailTrade(why);return end
    end
    local vendorOK,vendorWhy=A.ValidateVendorPurchase(p)
    if not vendorOK then self:FailTrade(vendorWhy);return end
    if (p.kind == "item" or p.kind == "commodity") and A.BudgetAllows and not A.BudgetAllows(p.total) then
        if p.sniperOrder then p.sniperFailureTitle="Budget reached" end
        self:FailTrade("Purchase exceeds the remaining shopping budget."); return
    end
    local action, args
    if p.kind == "commodity" then
        if AH.GetQuoteDurationRemaining() <= 0 or not affordable(p.total) then self:FailTrade("The quote expired or your money changed. Request a new quote."); return end
        local guard=receiptGuard()
        if guard and guard.orders[receiptKey(p.key.itemID,p.quantity)] then
            self:FailTrade("An earlier purchase of this item and quantity still has an outstanding receipt.");return
        end
        if guard then guard.overlap=true end
        action, args = "ConfirmCommoditiesPurchase", {p.key.itemID, p.quantity}
    elseif p.kind == "item" then
        local live = AH.GetAuctionInfoByID(p.row.auctionID)
        if p.row.serial ~= self.serial or not live or live.buyoutAmount ~= p.total
            or not live.itemKey or A.Key(live.itemKey) ~= A.Key(p.row.key) or not affordable(p.total) then
            if p.sniperOrder then p.sniperFailureTitle=live and "Listing changed" or "Listing unavailable" end
            self:FailTrade(p.sniperOrder and not live and "The selected auction ID is no longer available." or "The auction changed. Refresh listings."); return
        end
        action, args = "PlaceBid", {p.row.auctionID, p.total}
    elseif p.kind == "post" then
        local deposit, reason = self:ValidatePost(p.row, p.quantity, p.price, p.duration)
        if not deposit or deposit ~= p.deposit then self:ClearTrade(); self:Status(reason or "The deposit changed. Review the posting again."); return end
        if p.state ~= "serverReview" then
            local book = A.FreshSellingDepth(p.row)
            if overriding and not book then
                self:ClearTrade()
                self:Status("The price check expired. Check this item again before posting.")
                return
            end
            if book and book ~= p.reviewedDepth and lowPriceGap(book, p.price) then
                p.reviewedDepth, p.state = book, "priceGapWarning"
                A.ShowPriceGapWarning(p)
                return
            end
        end
        if p.row.commodity then
            action = p.state == "serverReview" and "ConfirmPostCommodity" or "PostCommodity"
            args = {p.row.location, p.duration, p.quantity, p.price}
        else
            action = p.state == "serverReview" and "ConfirmPostItem" or "PostItem"
            -- Buyout-only equipment posts omit the bid but must still pass the fifth argument.
            args = {p.row.location, p.duration, 1, nil, p.price, n = 5}
        end
    elseif p.kind == "cancel" then
        if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then
            local message="Server busy. Try cancelling again when ready."
            if p.cancelBatch then
                message="Server busy. Nothing cancelled; click Cancel next again when ready."
                self.pending=nil;A.HideReview()
                A.TradeProgressStage(p.cancelBatch,"Ready for next click",message)
            else A.ReviewNotice(message) end
            self:Status(message);return
        end
        local live,soldBefore = self:OwnedAuction(p.row.auctionID,true)
        if not self:SameOwnedAuction(p.row,live) or not AH.CanCancelAuction(p.row.auctionID)
            or AH.GetCancelCost(p.row.auctionID) ~= p.cost or not affordable(p.cost) then
            self:ClearTrade(); self:Status("Cancellation conditions changed. Refresh your auctions."); return
        end
        p.cancelSoldBefore=soldBefore
        action, args = "CancelAuction", {p.row.auctionID}
    end
    if not action then return end
    p.state, p.at = "waiting", GetTime()
    p.timeout=p.kind=="cancel" and 15 or 45
    local call=beginCall(p,action)
    if not call then return end
    -- Submit before hiding/replacing the button which owns this click.
    local confirmation=AH[action](unpack(args, 1, args.n or #args))
    returned(call)
    if self.pending ~= p then return end
    if p.kind == "post" and confirmation == true then
        callState(p,"Additional confirmation required")
        p.state = "serverReview"
        self:Review("The server requires another click. Click Complete posting on this page.\n" .. p.quantity .. " x " .. A.ItemLabel(p.row)
            .. "\nUnit price: " .. A.MoneyText(p.price) .. " | Deposit: " .. A.MoneyText(p.deposit,"cost"))
    else
        if p.craftOrder then A.ShowCraftPurchaseState(p)
        elseif A.HideReview then A.HideReview() end
        if not p.craftOrder then
            if p.kind=="item" or p.kind=="commodity" then
                self:Status("Buying "..(p.quantity or p.row.quantity).." x "..A.ItemLabel(p.row or p)
                    .." for "..A.MoneyText(p.total,"cost")..". Waiting for the server result...")
            else self:Status("Request sent. Waiting for the server result...") end
        end
    end
end
function M:CompleteTrade(p,event,cancelled,arg)
    if self.pending~=p then return end
    -- Don't cancel a completed commodity purchase while clearing local state.
    callState(p,p.removalVerified and "Removal verified" or "Confirmed",event)
    self.pending = nil
    if p.sniperOrder then
        recordActivity(A.LogSniperActivity,p.sniperOrder,"success","Bought",event,p.quantity or p.row.quantity,p.total)
        local result=p.sniperOrder.result
        result.resaleFill={quantity=p.quantity or p.row.quantity,total=p.total,price=p.kind=="item" and p.row.price}
        result.resaleChecked=nil
    end
    if cancelled then
        self:RemoveCancelledAuction(p.row.auctionID)
        -- Native money/coin sound (MONEYFRAMEOPEN), once per completed request.
        -- Audio failures must never prevent the list or batch from advancing.
        if type(PlaySound)=="function" then pcall(PlaySound,891) end
    end
    A.TradeProgressConfirmed(p)
    if p.removalVerified and p.kind=="cancel" then A.MarkPostedRemoval(p.row)
    elseif A.RecordTrade then A.RecordTrade(p,arg) end
    self.serial = self.serial + 1
    if A.HideReview then A.HideReview() end
    if p.cancelBatch then A.UndercutCancellationCompleted(p);return end
    self:Status(p.removalVerified and "Auction no longer listed. Check your mailbox for its return."
        or cancelled and "Cancellation confirmed. Collect returns from your mailbox."
        or p.kind=="post" and "Posting confirmed. Updating your bags."
        or "Purchase confirmed. Collect purchases from your mailbox.")
    if A.AfterTrade then A.AfterTrade(p.kind, p) end
end
function M:TradeEvent(event, arg, message, auctionID)
    local p = self.pending
    if event == "COMMODITY_PRICE_UPDATED" then self:CommodityQuote(arg, message); return end
    if event=="COMMODITY_PURCHASED" then
        local guard=receiptGuard()
        -- In normal operation use the generic completion, which also works
        -- on clients without this detailed event. Never consume both.
        if not guard or not integer(arg,1,2147483647) or not integer(message,1,100000) then return end
        local key=receiptKey(arg,message)
        local previous=guard.orders[key]
        if previous then
            guard.orders[key]=nil
            A.RecordTrade(previous)
            if A.suite and A.FrameVisible(A.suite) then A.RefreshSuite() end
        elseif p and p.kind=="commodity" and p.state=="waiting" and p.key.itemID==arg and p.quantity==message then
            self:CompleteTrade(p,event)
        end
        return
    end
    if event=="COMMODITY_PURCHASE_SUCCEEDED" then
        local guard=receiptGuard()
        if guard then
            local key,only=next(guard.orders)
            if only and not guard.overlap and not next(guard.orders,key) then
                self.missingCommodityReceipts=nil
                A.RecordTrade(only)
                if A.suite and A.FrameVisible(A.suite) then A.RefreshSuite() end
            end
            return
        end
    end
    if not p then
        if event=="AUCTION_HOUSE_SHOW_ERROR" or event=="UI_ERROR_MESSAGE" and auctionUIError(message or arg) then
            local text=event=="UI_ERROR_MESSAGE" and (message or arg)
                or AuctionHouseUtil and AuctionHouseUtil.GetErrorText and AuctionHouseUtil.GetErrorText(arg)
            if A.sniperActivity then A.SniperFailureDetail(event,arg,text) end
            local s=A.suite and A.suite.sniper and A.suite.sniper.request
            if s and not self.job and not s.errorRefresh and (s.blockedBuy or s.rejectedBuy)
                and A.SniperDatabaseError(event,arg,text) and A.MarkSniperRefresh(s,event) then
                self:Status("Internal auction error. Click Refresh to check this item's listings again.")
            end
        end
        return
    end
    -- Depending on the client, cancellation acknowledgement arrives as an
    -- auction ID, the zero-ID sentinel, or the explicit AuctionRemoved notice.
    -- Generic notices belong only to our one submitted cancellation, never
    -- an unsent review, a purchase, or a sold/expired auction notification.
    local cancelSent=p.action=="CancelAuction" and p.call and p.call.action=="CancelAuction"
    local notifications=Enum and Enum.AuctionHouseNotification
    local formatted=event=="AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION"
    local removed=event=="CHAT_MSG_SYSTEM" and type(ERR_AUCTION_REMOVED)=="string" and arg==ERR_AUCTION_REMOVED
        or (event=="AUCTION_HOUSE_SHOW_NOTIFICATION" or formatted) and notifications and notifications.AuctionRemoved~=nil
            and arg==notifications.AuctionRemoved
    local targetID=p.kind=="cancel" and p.row and p.row.auctionID
    local exact=targetID and (event=="AUCTION_CANCELED" and arg==targetID
        or removed and formatted and auctionID==targetID)
    local generic=event=="AUCTION_CANCELED" and (arg==0 or arg==nil)
        or removed and (not formatted or auctionID==nil or auctionID==0)
    local cancelled=p.kind=="cancel" and p.state=="waiting"
        and (exact or generic and cancelSent and not self:AmbiguousCancelReceiptBlocked())
    -- Forever's buyout path can use the localized bid acknowledgement. Only
    -- the one submitted PlaceBid buyout may consume this generic receipt.
    local buyout=event=="CHAT_MSG_SYSTEM" and type(ERR_AUCTION_BID_PLACED)=="string" and arg==ERR_AUCTION_BID_PLACED
        and p.kind=="item" and p.state=="waiting" and p.action=="PlaceBid" and p.call and p.call.action=="PlaceBid"
    if event == "COMMODITY_PRICE_UNAVAILABLE" and p.kind == "commodity" then
        -- Quotes can expire after confirmation has already been submitted.
        -- Only the active quote stage can consume this unkeyed price event.
        if p.sniperOrder and p.state~="quote" and p.state~="review" then return end
        self:FailTrade("The commodity quote is unavailable. Refresh and try again.",p,true,event)
    elseif event == "COMMODITY_PURCHASE_FAILED" and p.kind == "commodity" then
        local guard=receiptGuard()
        if guard and next(guard.orders) then
            if p.state~="waiting" then return end
            self:RememberMissingCommodityReceipt(p)
            p.sniperFailureTitle="Receipt ambiguous"
            self:FailTrade("WoW reported an unidentified failure while another receipt was outstanding. Waiting for an item-specific receipt.",p,true,event)
            return
        end
        self:FailTrade(p.sniperOrder and "Commodity purchase failed." or "Commodity purchase failed. Refresh listings.",p,true,event)
    elseif (event == "COMMODITY_PURCHASE_SUCCEEDED" and p.kind == "commodity" and p.state == "waiting")
        or (event == "AUCTION_HOUSE_AUCTION_CREATED" and p.kind == "post" and p.state == "waiting")
        or cancelled or buyout
        or (event == "AUCTION_HOUSE_PURCHASE_COMPLETED" and p.kind == "item" and p.state == "waiting" and arg == p.row.auctionID)
        or (event == "ITEM_PURCHASED" and p.kind == "item" and p.state == "waiting" and arg == p.row.key.itemID) then
        self:CompleteTrade(p,event,cancelled,arg)
    elseif event == "AUCTION_HOUSE_SHOW_ERROR" and (p.state == "waiting" or p.state == "quote" or p.sniperOrder and p.state=="review") then
        local errorText = AuctionHouseUtil and AuctionHouseUtil.GetErrorText and AuctionHouseUtil.GetErrorText(arg)
        self:FailTrade("Auction house error: " .. (errorText and errorText ~= "" and errorText or tostring(arg)),p,true,event,arg,errorText)
    elseif event == "AUCTION_HOUSE_POST_ERROR" and p.kind == "post" and (p.state == "waiting" or p.state == "serverReview") then
        self:FailTrade("The server rejected this posting. Refresh bags and auctions before trying again.")
    elseif event == "UI_ERROR_MESSAGE" and (p.state == "waiting" or p.state == "quote" or p.sniperOrder and p.state=="review") and auctionUIError(message or arg) then
        self:FailTrade("Client error: " .. tostring(message or arg),p,true,event,arg,message or arg)
    elseif (event=="ADDON_ACTION_BLOCKED" or event=="ADDON_ACTION_FORBIDDEN")
        and (arg==addonName or p.call and p.call.state=="Calling") then
        local action=p.action or p.kind=="commodity" and (p.state=="quote" and "StartCommoditiesPurchase" or "ConfirmCommoditiesPurchase")
            or p.kind=="item" and "PlaceBid"
            or p.kind=="cancel" and "CancelAuction"
        local unknown=message=="UNKNOWN()" or message=="UNKNOWN"
        if action and type(message)=="string" and (message:find(action,1,true)
            or unknown and p.call and p.call.state=="Calling") then
            if p.sniperOrder and p.state=="quote" and action=="StartCommoditiesPurchase" then
                local s=p.sniperOrder
                p.quoteEnded,p.sniperEnded=true,true
                self:ClearTrade()
                if A.SniperOrderCurrent(p) then
                    s.used,s.blockedBuy=nil,true
                    local detail="WoW requires a button press for this purchase. Click Buy to request the displayed quantity."
                    recordActivity(A.LogSniperActivity,s,"warning","Click to continue",detail,p.quantity,p.previewTotal)
                    self:Status(detail)
                end
                return
            end
            local source=arg~=addonName and (" ("..tostring(arg)..")") or ""
            self:FailTrade("WoW blocked "..action..source..". "..(p.kind=="cancel" and "Cancellation" or p.kind=="post" and "Posting" or "Purchase").." not confirmed; reload the UI before trying again.",p,false,event)
        end
    end
end
