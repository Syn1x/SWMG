-- Receipt-driven list updates; queries refresh data and never submit trades.
local _,A=...
local M=A.Market
function A.CapturePurchaseView(p,row)
    local f=A.suite
    if f and f.tab=="Shopping" and M.view=="offers" and M.result and M.rows==M.result.rows
        and A.Key(M.result.key)==A.Key(row.key) then p.listingResult=M.result end
    if p.dePurchase then p.deSnapshot=A.snapshot end
end
function A.PurchasedAuctionHidden(offer,snapshot)
    local s=M.purchasedAuctions
    return not (snapshot and snapshot.explicitArchive) and s and s.db==A.db and s.scope==M.scope
        and offer.auctionID and s.ids[offer.auctionID]
end
local function forgetOffer(result,id)
    if not result then return end
    for i=#result.rows,1,-1 do
        local row=result.rows[i]
        if id and row.auctionID==id or A.PurchasedAuctionHidden(row) then
            if result.byID then result.byID[row.auctionID]=nil end
            table.remove(result.rows,i)
        end
    end
end
function A.ReplaceShoppingListings(expected,fresh,resetScroll)
    local f=A.suite
    if not f or f.tab~="Shopping" or M.view~="offers" or M.result~=expected then return false end
    local selected=f.selected
    forgetOffer(fresh)
    local choice
    for _,row in ipairs(fresh.rows)do
        -- A refreshed gear list must not silently switch sellers if the
        -- selected auction disappeared or WoW regrouped the price level.
        if row.available>0 and not row.own and not (selected and selected.gearIndex) then choice=choice or row end
        if selected and (row.auctionID and row.auctionID==selected.auctionID
            or row.commodity and selected.commodity and row.price==selected.price) then choice=row;break end
    end
    fresh.stackPrice,fresh.levelOffset=expected.stackPrice,expected.levelOffset
    local order=expected.shoppingOrder
    if order then
        choice=nil
        if order.remaining>0 then
            for _,row in ipairs(fresh.rows)do
                if not row.commodity and row.auctionID and not row.own and row.available==1
                    and row.quantity==1 and row.price<=order.limit and A.Key(row.key)==A.Key(expected.key) then
                    if order.vendor then row.vendorBargain,row.vendor=true,order.vendor end
                    choice=row;fresh.shoppingOrder=order
                    if not row.listedQuantity then fresh.stackPrice=row.price end
                    break
                end
            end
        end
        if not choice then
            local summary=string.format("Bought %d of %d.",order.requested-order.remaining,order.requested)
            fresh.shoppingMessage=order.remaining>0 and (summary.." No more individual auctions within your price limit.") or summary
        end
    elseif expected.shoppingMessage and not resetScroll then
        fresh.shoppingMessage=expected.shoppingMessage
        choice=nil
    end
    M.rows,M.result=fresh.rows,fresh
    if expected.savedOnly then f.selected=nil else f.selected=choice end
    if resetScroll then A.sortedTables=nil;f.offset=0 end
    return true
end
function A.UpdatePurchaseLists(p)
    local f=A.suite
    local key=p.key or p.row and p.row.key
    if p.kind=="item" then
        local s=M.purchasedAuctions
        if not s or s.db~=A.db or s.scope~=M.scope then s={db=A.db,scope=M.scope,ids={}};M.purchasedAuctions=s end
        s.ids[p.row.auctionID]=true
        A.purchaseRevision=(A.purchaseRevision or 0)+1;A.deValuationDirty=true
        if not (A.snapshot and A.snapshot.explicitArchive) then
            for i=#A.rows,1,-1 do if A.rows[i].auctionID==p.row.auctionID then table.remove(A.rows,i)end end
        end
        if A.selected and A.selected.auctionID==p.row.auctionID then A.ClearSelection()end
    end
    if p.craftOrder then return end -- Its existing order refreshes the next required material.
    local result=p.listingResult
    local shopping=f and f.tab=="Shopping" and M.view=="offers" and M.result==result and result~=nil
    local disenchant=p.dePurchase and f and f.tab=="Disenchant" and A.snapshot==p.deSnapshot
    if shopping then
        if p.shoppingOrder then
            local order=p.shoppingOrder
            order.remaining=order.remaining-1
            if result.shoppingOrder==order then
                f.buyQty:SetText(tostring(math.max(1,order.remaining)))
            else
                result.shoppingMessage=string.format("Stopped. Bought %d of %d.",order.requested-order.remaining,order.requested)
            end
        end
        forgetOffer(result,p.kind=="item" and p.row.auctionID)
        if f.selected and p.kind=="item" and (f.selected.gearOffer or f.selected).auctionID==p.row.auctionID then f.selected=nil end
    elseif disenchant then A.ClearSelection();A.Refresh() end
    if not shopping and not disenchant then return end
    if not A.ahOpen or InCombatLockdown() or M:Busy() or M.pending or A.Scanner:Busy() then return end
    M:Search(key,function(fresh,reason)
        if A.suite~=f or shopping and (f.tab~="Shopping" or M.view~="offers" or M.result~=result)
            or disenchant and (f.tab~="Disenchant" or A.snapshot~=p.deSnapshot) then return end
        if not fresh then
            if shopping and result.shoppingOrder then
                local order=result.shoppingOrder
                result.shoppingMessage=string.format("Bought %d of %d. Refresh listings to continue.",order.requested-order.remaining,order.requested)
                result.shoppingOrder=nil;f.selected=nil
            end
            M:Status("Purchase confirmed; listings could not refresh. "..(reason or "Check prices before buying again."));return
        end
        if shopping then A.ReplaceShoppingListings(result,fresh)
        else A.Rebuild(nil,true) end
        M:Status(fresh.shoppingMessage or (fresh.shoppingOrder and ("Purchase confirmed. "..fresh.shoppingOrder.remaining.." left. Click Buy next.")
            or "Purchase confirmed. Listings updated; collect purchases from your mailbox."))
    end)
    if M:Busy() then M:Status("Purchase confirmed. Updating this item's listings; collect purchases from your mailbox.") end
end
local function postCaps()
    local s=M.postedBagCaps
    if s and (s.db~=A.db or s.scope~=M.scope) then M.postedBagCaps=nil;return end
    return s
end
local function bagKey(row)
    return row.commodity and ("item:"..A.Key(row.key)) or ("slot:"..row.bag..":"..row.slot..":"..tostring(row.link or row.itemID))
end
function M:PostedBagCount(row,count)
    local s=postCaps();if not s then return count end
    local k=bagKey(row);local cap=s.entries[k]
    if not cap then return count end
    if GetTime()>=cap.untilAt or count<=cap.remaining then s.entries[k]=nil;return count end
    return math.min(count,cap.remaining)
end
function M:PostedBagsPending()
    local s=postCaps();if not s then return false end
    local pending=false
    for k,cap in pairs(s.entries)do
        local row=cap.row
        local info=not row.commodity and C_Container.GetContainerItemInfo(row.bag,row.slot)
        local gone=not row.commodity and (not info or info.hyperlink~=row.link)
        if gone or GetTime()>=cap.untilAt then s.entries[k]=nil else pending=true end
    end
    if not pending then self.postedBagCaps=nil end
    return pending
end
function M:UpdatePostedBags(p)
    local s=postCaps()
    if not s then s={db=A.db,scope=self.scope,entries={}};self.postedBagCaps=s end
    local row=p.row
    if row and row.key and row.bag~=nil and row.slot~=nil and type(row.quantity)=="number" and type(p.quantity)=="number" then
        -- A grouped equipment row may contain several copies, but this request
        -- posted only its representative slot. Keep that slot immutable as the
        -- selected group advances to the next copy after confirmation.
        local source={commodity=row.commodity,bag=row.bag,slot=row.slot,link=row.link}
        s.entries[bagKey(row)]={row=source,remaining=math.max(0,(row.commodity and row.quantity or 1)-p.quantity),untilAt=GetTime()+5}
    end
    self.ownedDirty={db=A.db,scope=self.scope}
    self.bagsDirty,self.bagRefreshAt=true,nil
    if not A.ahOpen then return end
    if A.FrameVisible(A.suite) and (A.suite.tab=="Selling" or A.suite.tab=="Home") then
        self:RefreshDirtyBags()
    else self:ReadBags(true) end
end
function M:RefreshDirtyOwned()
    local dirty=self.ownedDirty
    if not dirty then return end
    if dirty.db~=A.db or dirty.scope~=self.scope then self.ownedDirty=nil;return end
    if not A.ahOpen or InCombatLockdown() or not A.FrameVisible(A.suite)
        or self:Busy() or self.pending or A.Scanner:Busy() or A.cancelUndercutBatch then return end
    if A.suite.tab=="Selling" then
        -- A read-only refresh must not take over the selling buttons or the active selection.
        if dirty.sellingChecked then return end
        local now=GetTime()
        if now-math.max(self.lastRequest or -1,A.lastAHRequest or -1)<.8 or not C_AuctionHouse.IsThrottledMessageSystemReady() then return end
        dirty.sellingChecked=true
        self.lastRequest,A.lastAHRequest=now,now
        local ok,why=pcall(C_AuctionHouse.QueryOwnedAuctions,{})
        if not ok then A.RecordTaskError("Selling auction total",why) end
        return
    end
    if A.suite.tab~="My Auctions" and A.suite.tab~="Crafting" then return end
    self.ownedDirty=nil
    self:LoadOwned(false,true,nil,A.suite.tab=="My Auctions" and dirty.saleSince)
end
