local addonName, A = ...
local M, AH = A.Market, C_AuctionHouse
local function integer(value, low, high)
    return type(value) == "number" and value == value and value >= low and value <= high and value == math.floor(value)
end
local function affordable(cost) return cost <= GetMoney() end
local function callState(p,state,detail)
    if p and p.call then p.call.state,p.call.detail=state,detail end
end
local function beginCall(p,action)
    local call={action=action,state="Calling",at=time()}
    p.action,p.call,M.lastTradeCall=action,call,call
    A.TradeProgressBegin(p,action)
    if type(AH[action])~="function" then
        M:FailTrade("This client does not provide "..action..". Nothing submitted.")
        return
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
function M:FailTrade(reason, trade)
    local p=trade or self.pending
    callState(p,"Not confirmed",reason)
    self:ClearTrade()
    if p and p.craftOrder then A.StopCraftMaterialOrder() end
    A.TradeProgressFailed(p,reason)
    self:Status(reason)
    if p and p.craftOrder then A.ShowCraftPurchaseState(p,reason) end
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
function M:Buy(row, quantity, maximum, expectedCost, craftOrder, dePurchase)
    if not row or not row.key or not row.price then self:Status("Select a priced listing."); return end
    if not self:Ready() then return end
    maximum = tonumber(maximum) or 0
    if not integer(maximum, 0, 1e12) or (maximum > 0 and row.price > maximum) then
        self:Status("This listing exceeds your maximum unit price."); return
    end
    if row.serial~=self.serial or not row.seen or time()-row.seen<0 or time()-row.seen>60 then
        self:Status("Refresh these listings before buying.");return
    end
    if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then
        self:Status("Server busy. Nothing bought; click Buy again when ready.");return
    end
    if row.commodity then
        quantity = tonumber(quantity)
        maximum = tonumber(maximum) or 0
        if not integer(quantity, 1, 100000) or not integer(maximum, 0, 1e12) then self:Status("Enter a whole quantity and a valid maximum unit price."); return end
        local limit = maximum > 0 and math.min(maximum, row.price) or row.price
        if row.vendorBargain then
            local ok,why=A.ValidateVendorPurchase({row=row,quantity=quantity,total=quantity*limit})
            if not ok then self:Status(why);return end
        end
        local estimate = integer(expectedCost, 1, 1e14) and expectedCost or quantity * limit
        if A.BudgetAllows and not A.BudgetAllows(estimate) then self:Status("This order exceeds your remaining shopping budget."); return end
        self.pending = {kind = "commodity", state = "quote", key = row.key, name = row.name,
            quantity = quantity, limit = limit, at = GetTime(),craftOrder=craftOrder,maxTotal=craftOrder and expectedCost,vendorBargain=row.vendorBargain,link=row.link}
        local p=self.pending
        A.CapturePurchaseView(p,row)
        local call=beginCall(p,"StartCommoditiesPurchase")
        if not call then return end
        self.ownTrade = true
        -- Restricted auction APIs must stay in the original button-click
        -- call chain, without pcall/xpcall or a timer around submission.
        AH.StartCommoditiesPurchase(row.key.itemID, quantity, limit)
        self.ownTrade = false
        returned(call)
        -- Keep the clicked approval button and its parents intact through
        -- submission. Synchronous replies may already have replaced the UI.
        if self.pending~=p then return end
        if craftOrder then A.ShowCraftPurchaseState(p) end
        if p.state == "quote" then
            self:Status("Requesting a live quote for " .. quantity .. " x " .. A.ItemLabel(row) .. ".")
        end
    else
        if row.own or not row.auctionID then self:Status("Your own auctions cannot be purchased."); return end
        if not integer(row.total,1,1e14) or not integer(row.quantity,1,100000) then self:Status("Refresh this auction before buying.");return end
        if not affordable(row.total) then self:Status("Not enough money for this buyout.");return end
        if not A.BudgetAllows(row.total) then self:Status("This buyout exceeds your remaining shopping budget.");return end
        local vendorOK,vendorWhy=A.ValidateVendorPurchase({row=row,total=row.total})
        if not vendorOK then self:Status(vendorWhy);return end
        self.pending={kind="item",state="review",row=row,total=row.total,at=GetTime(),craftOrder=craftOrder,dePurchase=dePurchase}
        A.CapturePurchaseView(self.pending,row)
        self:Confirm()
    end
end
function M:CommodityQuote(unit, total)
    local p = self.pending
    if not p or p.kind ~= "commodity" or p.state ~= "quote" then return end
    callState(p,"Quote received","COMMODITY_PRICE_UPDATED")
    if not integer(unit, 1, 1e12) or not integer(total, 1, 1e14)
        or unit > p.limit or total > p.quantity * p.limit or p.maxTotal and total>p.maxTotal or not affordable(total) then
        self:FailTrade("Live quote exceeds the selected price, maximum budget, or your available money. Refresh listings."); return
    end
    p.total, p.unit, p.state, p.at = total, unit, "review", GetTime()
    if A.BudgetAllows and not A.BudgetAllows(total) then self:FailTrade("Live quote exceeds your remaining shopping budget."); return end
    local vendorOK,vendorWhy=A.ValidateVendorPurchase(p)
    if not vendorOK then self:FailTrade(vendorWhy);return end
    -- The purchase button already approved the quantity and ceiling. Only
    -- this unrestricted quote confirmation runs after the server response.
    self:Confirm()
end
function M:ValidatePost(row, quantity, price, duration)
    if not row or not integer(price, 1, 1e12) or not integer(quantity, 1, 100000)
        or not integer(duration, 1, 3) then return nil, "Enter a positive unit price and whole quantity." end
    local repostOK,repostReason=A.ValidateRepostPost(row,quantity)
    if not repostOK then return nil,repostReason end
    if A.IsProtected and A.IsProtected(row.key) then return nil, "This item is marked Keep / protected. Unprotect it in the DE workbench before posting with SWMG." end
    if A.SellProfile and price < (A.SellProfile(row.key).floor or 0) then return nil, "This price is below your saved minimum for this item." end
    if A.Profession then local ok, reason = A.Profession:ValidateGroup(row, quantity, price); if not ok then return nil, reason end end
    local info = C_Container.GetContainerItemInfo(row.bag, row.slot)
    if not info or info.isLocked or info.itemID ~= row.itemID or info.hyperlink ~= row.link then return nil, "The selected bag slot changed. Refresh bags." end
    if not C_Item.DoesItemExist(row.location) or A.Key(AH.GetItemKeyFromItem(row.location)) ~= A.Key(row.key) then return nil, "The selected item moved. Refresh bags." end
    if quantity > AH.GetAvailablePostCount(row.location) then return nil, "That quantity is no longer available." end
    if not row.commodity and quantity ~= 1 then return nil, "Equipment is posted one item at a time." end
    local deposit
    if row.commodity then deposit = AH.CalculateCommodityDeposit(row.itemID, duration, quantity)
    else deposit = AH.CalculateItemDeposit(row.location, duration, quantity) end
    if not deposit then return nil, "The server could not calculate a deposit." end
    if not affordable(deposit) then return nil, "Not enough money for the deposit." end
    return deposit
end
function M:PreparePost(row, quantity, price, duration, deferReview)
    if not self:Ready() then return end
    local deposit, reason = self:ValidatePost(row, quantity, price, duration)
    if not deposit then self:Status(reason); return end
    if A.SaveSellProfile then A.SaveSellProfile(row, quantity, price, A.SellProfile(row.key).floor or 0, duration) end
    self.pending = {kind = "post", state = "review", row = row, quantity = quantity, price = price,
        duration = duration, deposit = deposit, at = GetTime(), queueID = row == A.sellQueueCurrent and A.sellQueueID or nil,
        repostID = row == A.repostCurrent and A.repostID or nil}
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
    A.CaptureSelectedPost(self.pending)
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
function A.UndercutPrice(row, amount)
    if amount == nil then
        local field = A.suite and A.suite.sellUndercut
        if field then amount = field:GetCopper() else amount = A.SellingUndercut() end
    end
    if not validUndercut(amount) then return nil, "Undercut needs whole gold, silver and copper; silver/copper must be 0-99." end
    local selectedQuote=A.SellSelectionQuote(row)
    local result = selectedQuote or M.sellResult
    if not row or not result or A.Key(result.key) ~= A.Key(row.key) or (not selectedQuote and result.serial ~= M.serial)
        or not result.seen or time() - result.seen < 0 or time() - result.seen > 30 then return nil, "refresh" end
    local lowest = result.competitor
    if not lowest then return nil, "No other seller has a buyout. Enter your own price." end
    -- Some item-stack unit asks contain fractions of a copper. Posting only
    -- accepts whole copper; round down to subtract at least the chosen amount.
    if type(lowest) ~= "number" or lowest ~= lowest or lowest > 1e12 or lowest - amount < 1 then
        return nil, "The lowest ask is too low for this undercut. Lower the undercut or enter a unit price."
    end
    return math.floor(lowest - amount)
end
local GAP_PERCENT = 30

function A.FreshSellingDepth(row)
    if not row or not row.key then return end
    local book = A.FeatureState().depth[A.Key(row.key)]
    local age = book and time() - book.at
    if age and age >= 0 and age <= 30 then return book end
end

local function lowPriceGap(book, price)
    local levels = book.levels
    local low, following = levels[1], levels[2]
    if not following or math.max(low.price, price) * 100 > following.price * (100 - GAP_PERCENT) then return end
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
    if not price or price<=0 or not A.SaveSellProfile(row,quantity,price,f.sellFloor:GetCopper(),f.durationIndex) then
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
    local price, reason = A.UndercutPrice(row)
    if not price then
        if reason == "refresh" then
            M:SellSearch(row, function(result)
                if not result or not A.suite or A.suite.tab ~= "Selling" or A.suite.selected ~= row then return end
                local target, why = A.UndercutPrice(row)
                M:Status(target and ("Prices checked. Click Undercut & post to list at " .. A.MoneyText(target) .. " each.") or why)
            end)
        else M:Status(reason) end
        return
    end
    local floor, quantity = f.sellFloor:GetCopper(), tonumber(f.sellQty:GetText())
    if not floor then M:Status("Minimum price needs whole gold, silver and copper; silver/copper must be 0-99."); return end
    if price < floor then M:Status("Undercutting would go below your minimum. No posting sent."); return end
    if not A.SaveSellProfile(row, quantity, price, floor, f.durationIndex) then
        M:Status("Enter a whole quantity and a valid minimum and duration."); return
    end
    local pending, warning = M:PreparePost(row, quantity, price, f.durationIndex, true)
    if not pending then return end
    -- Only this explicit button click sends the post. Search completion,
    -- tab changes and queue advancement never post automatically.
    M:Confirm()
    if f.selected==row then f.sellPrice:SetCopper(price) end
end
function M:PrepareCancel(row, deferReview)
    if not row or not self:Ready() then return end
    local live = self:OwnedAuction(row.auctionID)
    if not self:SameOwnedAuction(row,live) or not AH.CanCancelAuction(row.auctionID) then self:Status("This auction changed or cannot be cancelled. Refresh your auctions."); return end
    local cost = AH.GetCancelCost(row.auctionID)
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
    local vendorOK,vendorWhy=A.ValidateVendorPurchase(p)
    if not vendorOK then self:FailTrade(vendorWhy);return end
    if (p.kind == "item" or p.kind == "commodity") and A.BudgetAllows and not A.BudgetAllows(p.total) then
        self:FailTrade("Purchase exceeds the remaining shopping budget."); return
    end
    local action, args
    if p.kind == "commodity" then
        if AH.GetQuoteDurationRemaining() <= 0 or not affordable(p.total) then self:FailTrade("The quote expired or your money changed. Request a new quote."); return end
        action, args = "ConfirmCommoditiesPurchase", {p.key.itemID, p.quantity}
    elseif p.kind == "item" then
        local live = AH.GetAuctionInfoByID(p.row.auctionID)
        if p.row.serial ~= self.serial or not live or live.buyoutAmount ~= p.total
            or not live.itemKey or A.Key(live.itemKey) ~= A.Key(p.row.key) or not affordable(p.total) then
            self:FailTrade("The auction changed. Refresh listings."); return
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
            local message="Server busy. Nothing cancelled; click Cancel auction again when ready."
            if p.cancelBatch then
                message="Server busy. Nothing cancelled; click Cancel next again when ready."
                self.pending=nil;A.HideReview()
                A.TradeProgressStage(p.cancelBatch,"Ready for next click",message)
            else A.ReviewNotice(message) end
            self:Status(message);return
        end
        local live,soldBefore = self:OwnedAuction(p.row.auctionID,true)
        if p.repostID and A.IsProtected(p.row.key) then self:ClearTrade(); self:Status("This repost item is now protected; cancellation stopped."); return end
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
    A.RepostSent(p)
    if p.kind == "post" and p.queueID then
        local entry = A.SellQueueEntry(p.queueID)
        if entry then entry.sentAt = time() end
    end
    local call=beginCall(p,action)
    if not call then return end
    -- Submit before hiding/replacing the button which owns this click.
    local confirmation=AH[action](unpack(args, 1, args.n or #args))
    returned(call)
    if self.pending ~= p then return end
    if p.kind == "post" and confirmation == true then
        callState(p,"Additional confirmation required")
        p.state = "serverReview"
        A.RepostServerReview(p)
        local entry = p.queueID and A.SellQueueEntry(p.queueID); if entry then entry.sentAt = nil end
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
    if cancelled then
        self:RemoveCancelledAuction(p.row.auctionID)
        -- Native money/coin sound (MONEYFRAMEOPEN), once per completed request.
        -- Audio failures must never prevent the list or batch from advancing.
        if type(PlaySound)=="function" then pcall(PlaySound,891) end
    end
    A.TradeProgressConfirmed(p)
    if A.RecordTrade and not p.removalVerified then A.RecordTrade(p, arg) end
    A.FinishQueuedSale(p)
    A.RepostTradeCompleted(p)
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
    if not p then return end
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
        self:FailTrade("The commodity quote is unavailable. Refresh and try again.")
    elseif event == "COMMODITY_PURCHASE_FAILED" and p.kind == "commodity" then
        self:FailTrade("Commodity purchase failed. Refresh listings.")
    elseif (event == "COMMODITY_PURCHASE_SUCCEEDED" and p.kind == "commodity" and p.state == "waiting")
        or (event == "AUCTION_HOUSE_AUCTION_CREATED" and p.kind == "post" and p.state == "waiting")
        or cancelled or buyout
        or (event == "AUCTION_HOUSE_PURCHASE_COMPLETED" and p.kind == "item" and p.state == "waiting" and arg == p.row.auctionID)
        or (event == "ITEM_PURCHASED" and p.kind == "item" and p.state == "waiting" and arg == p.row.key.itemID) then
        self:CompleteTrade(p,event,cancelled,arg)
    elseif event == "AUCTION_HOUSE_SHOW_ERROR" and (p.state == "waiting" or p.state == "quote") then
        local errorText = AuctionHouseUtil and AuctionHouseUtil.GetErrorText and AuctionHouseUtil.GetErrorText(arg)
        self:FailTrade("Auction house error: " .. (errorText and errorText ~= "" and errorText or tostring(arg)))
    elseif event == "AUCTION_HOUSE_POST_ERROR" and p.kind == "post" and (p.state == "waiting" or p.state == "serverReview") then
        self:FailTrade("The server rejected this posting. Refresh bags and auctions before trying again.")
    elseif event == "UI_ERROR_MESSAGE" and (p.state == "waiting" or p.state == "quote") and auctionUIError(message or arg) then
        self:FailTrade("Client error: " .. tostring(message or arg))
    elseif (event=="ADDON_ACTION_BLOCKED" or event=="ADDON_ACTION_FORBIDDEN")
        and (arg==addonName or p.call and p.call.state=="Calling") then
        local action=p.action or p.kind=="commodity" and (p.state=="quote" and "StartCommoditiesPurchase" or "ConfirmCommoditiesPurchase")
            or p.kind=="item" and "PlaceBid"
            or p.kind=="cancel" and "CancelAuction"
        local unknown=message=="UNKNOWN()" or message=="UNKNOWN"
        if action and type(message)=="string" and (message:find(action,1,true)
            or unknown and p.call and p.call.state=="Calling") then
            local source=arg~=addonName and (" ("..tostring(arg)..")") or ""
            self:FailTrade("WoW blocked "..action..source..". "..(p.kind=="cancel" and "Cancellation" or p.kind=="post" and "Posting" or "Purchase").." not confirmed; reload the UI before trying again.")
        end
    end
end
