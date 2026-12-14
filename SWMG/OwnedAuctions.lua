local _, A = ...
local M,AH=A.Market,C_AuctionHouse
function M:ForgetAuctionStock(id)
    -- The optional crafting badge must never interrupt a confirmed trade.
    if type(A.ForgetAuctionStock)~="function" then return end
    local ok,why=pcall(A.ForgetAuctionStock,id)
    self.auctionStockError=not ok and tostring(why) or nil
end
function M:IsCancelledAuction(id)
    local cache=self.cancelledStock
    return cache and cache.db==A.db and cache.scope==self.scope and cache.ids[id] or false
end
function M:RemoveCancelledAuction(id)
    -- A successful receipt wins over the client's temporarily stale owned list.
    -- Share the suppression set with the crafting auction-stock indicator.
    local cache=self.cancelledStock
    if not cache or cache.db~=A.db or cache.scope~=self.scope then
        cache={db=A.db,scope=self.scope,ids={}};self.cancelledStock=cache
    end
    cache.ids[id]=true
    self:ForgetAuctionStock(id)
    -- Receipt-backed removal keeps other rows and their undercut checks
    -- intact, even when the client's owned-auction cache updates later.
    for i=#self.owned,1,-1 do
        local row=self.owned[i]
        if row.auctionID==id and not row.sold then
            row.cancelled,row.check,row.undercut=true,"Cancelled",false
            table.remove(self.owned,i)
        end
    end
    if A.suite and A.suite.selected and A.suite.selected.auctionID==id and not A.suite.selected.sold then A.suite.selected=nil end
    A.uiRevision=(A.uiRevision or 0)+1
end
-- Sold portions may share the active remainder's auction ID. All trading
-- lookups must prefer the active record, independent of native row order.
function M:OwnedIndex(trackSales,targetID)
    local rows,conflicts,sales,complete={},{},trackSales and {} or nil,true
    local count=AH.GetNumOwnedAuctions()
    if type(count)~="number" or count<0 or count~=math.floor(count) then return rows,false,sales end
    for i=1,count do
        local r=AH.GetOwnedAuctionInfo(i)
        if not r or not r.auctionID or not r.itemKey then complete=false
        elseif not targetID or r.auctionID==targetID then
            -- Cancellation still checks completeness, but only needs this ID's
            -- active identity and sold portions, not every other listing's map.
            local id,previous=r.auctionID,rows[r.auctionID]
            if trackSales and r.status==1 then
                local parts=sales[id] or {};sales[id]=parts
                local signature=table.concat({A.Key(r.itemKey),r.quantity or 0,r.buyoutAmount or 0,r.bidAmount or 0},"/")
                parts[signature]=(parts[signature] or 0)+1
            end
            if not conflicts[id] then
                if not previous or previous.status==1 and r.status~=1 then rows[id]=r
                elseif previous.status~=1 and r.status~=1 and (A.Key(previous.itemKey)~=A.Key(r.itemKey)
                    or previous.quantity~=r.quantity or previous.buyoutAmount~=r.buyoutAmount) then
                    -- Conflicting active identities cannot safely identify a target.
                    rows[id],conflicts[id],complete=nil,true,false
                end
            end
        end
    end
    return rows,complete,sales
end
function M:OwnedAuction(id,trackSales)
    local rows,complete,sales=self:OwnedIndex(trackSales,id)
    return rows[id],sales and sales[id],complete
end
function M:SameOwnedAuction(row,live)
    return row and not row.sold and not row.cancelled and live and live.auctionID==row.auctionID
        and live.status~=1 and live.itemKey and row.key and A.Key(live.itemKey)==A.Key(row.key)
        and live.quantity==row.quantity and live.buyoutAmount==row.total
end
-- A cancellation batch is session-only. Only a physical button click sends
-- an auction request; acknowledgements advance the position, never transact.
local function checkedCancellation(r,mode)
    local age=r.checked and time()-r.checked
    return age and age>=0 and age<=120
        and not r.sold and not r.cancelled and r.key and r.auctionID
        and type(r.price)=="number" and type(r.competitor)=="number"
        and r.competitor>0 and r.price>0 and (r.quantity or 0)>0
        and not A.IsProtected(r.key)
        and ((mode=="tied" or mode=="both") and r.check=="Tied lowest" and r.undercut==false and r.price==r.competitor
                -- A missing queue count does not invalidate a verified price tie.
                and M:ItemsAhead(r)~=0
            or (mode=="undercut" or mode=="both") and r.check=="Undercut" and r.undercut==true and r.price>r.competitor)
end
local function batchMode(q) return q and q.mode or "undercut" end
local function batchName(mode) return mode=="both" and "tied or undercut" or mode end
function A.ValidCancelCost(cost)
    return type(cost)=="number" and cost>=0 and cost<=1e12 and cost==math.floor(cost)
end
local function batchEntryValid(q,e,live)
    local source=e.source
    return q.source==M.owned and checkedCancellation(source,batchMode(q)) and source.checked==e.checked
        and source.price==e.price and source.competitor==e.competitor
        and (source.check~="Tied lowest" or M:ItemsAhead(source)==e.itemsAhead)
        and M:SameOwnedAuction(e,live) and AH.CanCancelAuction(e.auctionID)
        and AH.GetCancelCost(e.auctionID)==e.cost
end
function A.StopUndercutCancellation()
    A.TradeProgressStop(A.cancelUndercutBatch)
    A.cancelUndercutBatch=nil
end
local function prepareCancellations(mode,deferReview)
    if not M:Ready()then return end
    if not AH.HasFullOwnedAuctionResults()then M:Status("Refresh your auctions, then check undercuts first.");return end
    local live,seen=M:OwnedIndex(),{}
    local q={mode=mode,source=M.owned,entries={},index=1,confirmed=0,cost=0,quantity=0}
    for _,r in ipairs(M.owned)do
        if checkedCancellation(r,mode) and not seen[r.auctionID] and M:SameOwnedAuction(r,live[r.auctionID])
            and AH.CanCancelAuction(r.auctionID)then
            local cost=AH.GetCancelCost(r.auctionID)
            if A.ValidCancelCost(cost)then
                q.entries[#q.entries+1]={source=r,auctionID=r.auctionID,key=M.CopyKey(r.key),name=r.name,link=r.link,
                    quantity=r.quantity,total=r.total,price=r.price,competitor=r.competitor,checked=r.checked,cost=cost,itemsAhead=M:ItemsAhead(r)}
                q.cost=q.cost+cost;q.quantity=q.quantity+r.quantity;seen[r.auctionID]=true
            end
        end
    end
    if #q.entries==0 then M:Status(mode=="both" and "No eligible tied or undercut auctions. Click Check undercuts first. Ties with zero estimated units ahead, sold, protected and stale listings are skipped."
        or mode=="tied" and "No eligible tied auctions. Click Check undercuts first. Only Tied lowest listings qualify. Ties with zero estimated units ahead, sold, protected and stale listings are skipped."
        or "No freshly checked, cancellable undercuts. Click Check undercuts first. Tied, sold and protected items are excluded.");return end
    if q.cost>GetMoney()then M:Status("Not enough money for the batch cancellation fees.");return end
    local lines={"Cancel "..#q.entries.." checked "..batchName(mode).." auctions ("..q.quantity.." items)?",
        "Fees: "..A.MoneyText(q.cost,"cost")..". Original deposits are forfeited."}
    for i=1,math.min(3,#q.entries)do
        local e=q.entries[i];lines[#lines+1]=e.quantity.." x "..A.ItemLabel(e)
    end
    if #q.entries>3 then lines[#lines+1]="...and "..(#q.entries-3).." more checked "..batchName(mode).." auctions." end
    lines[#lines+1]="One click per auction. Collect returns from your mailbox."
    A.cancelUndercutBatch=q
    A.CancelProgress(q)
    A.TradeProgressStage(q,"Ready to cancel","Click Cancel to start.")
    M.pending={kind="cancelUndercuts",state="review",batch=q,at=GetTime()}
    if not deferReview then M:Review(table.concat(lines,"\n")) end
    return q
end
function A.PrepareCancelUndercuts(deferReview) return prepareCancellations("undercut",deferReview) end
function A.PrepareCancelTied(deferReview) return prepareCancellations("tied",deferReview) end
function A.PrepareCancelTiedUndercuts(deferReview) return prepareCancellations("both",deferReview) end
local function cancelNext(mode)
    local q=A.cancelUndercutBatch
    if q and batchMode(q)~=mode then
        M:Status("Finish or stop the current cancellation batch before switching categories.");return
    end
    if not q or not q.approved then
        if not q then q=prepareCancellations(mode,true) end
        if q and M.pending and M.pending.kind=="cancelUndercuts" then M:Confirm() end
        return
    end
    if not M:Ready(true)then return end
    local ready=AH.IsThrottledMessageSystemReady
    -- A confirmed request and the native ready signal permit the next click.
    -- Keep a conservative interval only for clients without that signal.
    if (ready and not ready()) or (not ready and q.lastSent and GetTime()-q.lastSent<.8) then
        A.TradeProgressStage(q,"Ready for next click","Server busy. Nothing sent; click Cancel next again when ready.")
        M:Status("Server busy. Nothing sent; click Cancel next again when ready.");return
    end
    local e=q.entries[q.index]
    if not e or not AH.HasFullOwnedAuctionResults() or not batchEntryValid(q,e,M:OwnedAuction(e.auctionID)) then
        A.StopUndercutCancellation();M:Status("Cancellation batch stopped: an auction changed or its check expired. Check undercuts again.");return
    end
    if e.cost>GetMoney()then A.StopUndercutCancellation();M:Status("Cancellation batch stopped: not enough money for the next fee.");return end
    local p={kind="cancel",state="review",row=e,cost=e.cost,cancelBatch=q,at=GetTime()}
    M.pending=p;q.lastSent=GetTime()
    M:Confirm()
    if M.pending==p and p.state=="waiting"then M:Status("Cancelling "..(q.confirmed+1).." / "..#q.entries..". Waiting for the server...")end
end
function A.CancelNextUndercut() return cancelNext("undercut") end
function A.CancelNextTied() return cancelNext("tied") end
function A.CancelNextTiedUndercut() return cancelNext("both") end
function A.ConfirmCancelUndercuts(p)
    local q=p.batch
    if A.cancelUndercutBatch~=q or q.approved or not AH.HasFullOwnedAuctionResults()then
        M:ClearTrade();M:Status("Cancellation batch changed. Check undercuts again.");return
    end
    local live=M:OwnedIndex()
    for _,e in ipairs(q.entries)do if not batchEntryValid(q,e,live[e.auctionID])then
        M:ClearTrade();M:Status("An auction, fee or undercut check changed. Nothing cancelled; check undercuts again.");return
    end end
    if q.cost>GetMoney()then M:ClearTrade();M:Status("Not enough money for the batch cancellation fees. Nothing cancelled.");return end
    if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady()then
        A.ReviewNotice("Server busy. Click Cancel again when ready.");return
    end
    q.approved=true;M.pending=nil
    cancelNext(batchMode(q))
    if not M.pending then A.HideReview() end
end
function A.UndercutCancellationCompleted(p)
    local q=p.cancelBatch
    q.confirmed=q.confirmed+1;q.index=q.index+1
    if p.removalVerified then q.verifiedRemovals=(q.verifiedRemovals or 0)+1 end
    p.row.source.cancelled=true;p.row.source.check="Cancelled";p.row.source.undercut=false
    if A.cancelUndercutBatch~=q then M:Status(p.removalVerified and "Auction no longer listed. Batch stopped; check your mailbox."
        or "Cancellation confirmed. Batch stopped; collect returns from your mailbox.")
    elseif q.index>#q.entries then
        A.StopUndercutCancellation();M:Status(q.verifiedRemovals and ("All "..q.confirmed.." checked "..batchName(batchMode(q)).." auctions are no longer listed. Check your mailbox.")
            or ("Cancelled all "..q.confirmed.." checked "..batchName(batchMode(q)).." auctions. Collect returns from your mailbox."))
    else
        A.TradeProgressStage(q,"Ready for next click","Next: "..A.ItemLabel(q.entries[q.index])..". Click Cancel next.")
        M:Status((q.verifiedRemovals and "Removed " or "Cancelled ")..q.confirmed.." / "..#q.entries..". Next: "..A.ItemLabel(q.entries[q.index])..". Click Cancel next.")
    end
end
