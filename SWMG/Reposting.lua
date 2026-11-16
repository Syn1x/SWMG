local _, A = ...
local M,AH=A.Market,C_AuctionHouse
function A.RepostQueue()
    local s=A.FeatureState();s.repostQueue=s.repostQueue or {};s.nextRepostID=s.nextRepostID or 1
    if A.repostState~=s then A.repostCurrent,A.repostID=nil,nil;A.repostState=s end
    return s.repostQueue
end
function A.RepostEntry(id)
    for _,e in ipairs(A.RepostQueue())do if e.id==id then return e end end
end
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
function A.QueueUndercuts()
    if not M:Ready()then return end
    local q,s,added=A.RepostQueue(),A.FeatureState(),0;local seen={}
    for _,e in ipairs(q)do seen[e.auctionID]=true end
    for _,r in ipairs(M.owned)do
        if #q<500 and r.undercut and r.checked and time()-r.checked<=120 and not seen[r.auctionID]
            and not r.sold and not A.IsProtected(r.key) and r.quantity and r.quantity>0 then
            q[#q+1]={id=s.nextRepostID,auctionID=r.auctionID,key=M.CopyKey(r.key),name=r.name,link=r.link,
                quantity=r.quantity,remaining=r.quantity,total=r.total,at=time(),stage="Review cancellation",collected=0}
            s.nextRepostID=s.nextRepostID+1;seen[r.auctionID]=true;added=added+1
        end
    end
    M:Status(added.." undercut auctions added. Each cancellation and posting needs your review.")
    return added
end
function A.ReviewRepostCancel(id)
    local p=M.pending
    if p and p.kind=="cancel" and p.state=="review" and p.repostID==id then M:Confirm();return true end
    local e=A.RepostEntry(id)
    if not e or (e.stage~="Review cancellation" and e.stage~="No longer undercut" and e.stage~="Auction changed") or not M:Ready()then return false end
    if A.IsProtected(e.key)then M:Status("This item is protected. Remove it from this queue or change its protection first.");return false end
    M:Search(e.key,function(result,reason)
        if A.RepostEntry(id)~=e then return end
        local live=M:OwnedAuction(e.auctionID)
        if not M:SameOwnedAuction(e,live)then e.stage="Auction changed";M:Status("The owned auction changed or is gone. Refresh your auctions; no cancellation was sent.");return end
        if not result then M:Status(reason or "Could not check competitors. Try again.");return end
        local price=M:OwnedUnitPrice(e,result)
        if not price then M:Status("Your unit price could not be verified. Refresh auctions and check undercuts again; no cancellation was sent.");return end
        if not result.competitor or result.competitor>=price then
            e.stage="No longer undercut";M:Status("This auction is no longer undercut. It remains listed.");return
        end
        e.stage="Review cancellation"
        local row={auctionID=e.auctionID,key=e.key,name=e.name,link=e.link,quantity=e.quantity,total=e.total}
        M:PrepareCancel(row)
        if M.pending and M.pending.kind=="cancel" and M.pending.row==row then
            M.pending.repostID=id
            M:Status("Price checked. Click Cancel auction to cancel this listing.")
        end
    end)
    return true
end
function A.RepostSent(p)
    local e=p.repostID and A.RepostEntry(p.repostID);if not e then return end
    e.stage=p.kind=="cancel" and "Cancel sent" or "Post sent";e.sentAt=time();e.sentQuantity=p.quantity
end
function A.RepostServerReview(p)
    local e=p.repostID and A.RepostEntry(p.repostID);if e then e.stage="Ready to repost";e.sentAt,e.sentQuantity=nil,nil end
end
function A.RepostTradeCompleted(p)
    local e=p.repostID and A.RepostEntry(p.repostID);if not e then return end
    if p.kind=="cancel" and e.stage=="Cancel sent" then
        e.stage,e.cancelledAt="Collect return",time();e.sentAt=nil
    elseif p.kind=="post" and e.stage=="Post sent" then
        e.remaining=math.max(0,e.remaining-p.quantity);e.collected=math.max(0,(e.collected or 0)-p.quantity)
        e.sentAt,e.sentQuantity=nil,nil
        e.stage=e.remaining==0 and "Complete" or e.collected>0 and "Ready to repost" or "Collect return"
        if e.remaining==0 then e.completedAt=time()end
        A.repostCurrent,A.repostID=nil,nil
    end
end
function A.RepostReturnCollected(link,quantity)
    local key,ambiguous=A.KeyForLink(link,true);if not key or ambiguous then return end
    for _,e in ipairs(A.RepostQueue())do
        if quantity>0 and (e.stage=="Collect return" or e.stage=="Ready to repost") and A.Key(e.key)==A.Key(key)then
            local n=math.min(quantity,math.max(0,e.remaining-(e.collected or 0)))
            e.collected=(e.collected or 0)+n;quantity=quantity-n
            if e.collected>0 then e.stage="Ready to repost"end
        end
    end
end
function A.UseRepostBags(id)
    local e=A.RepostEntry(id)
    if not e or e.stage~="Collect return" or not M:Ready()then return false end
    M:ReadBags()
    local available=0
    for _,r in ipairs(M.bags)do if A.Key(r.key)==A.Key(e.key)then
        if r.commodity then available=math.max(available,r.quantity)else available=available+r.quantity end
    end end
    for _,other in ipairs(A.RepostQueue())do
        if other~=e and A.Key(other.key)==A.Key(e.key)then available=available-(other.collected or 0)end
    end
    if available<=0 then M:Status("No unreserved matching items are available in your bags.");return false end
    e.collected=math.min(e.remaining,available);e.stage="Ready to repost"
    M:Status("Using "..e.collected.." matching items from your bags for this repost.");return true
end
function A.ValidateRepostPost(row,quantity)
    if row~=A.repostCurrent or not A.repostID then return true end
    local e=A.RepostEntry(A.repostID)
    if not e or (e.stage~="Ready to repost" and not (e.stage=="Post sent" and M.pending and M.pending.repostID==e.id))
        or quantity>e.remaining or quantity>(e.collected or 0) or A.Key(row.key)~=A.Key(e.key)then
        return false,"The repost entry changed or the quantity exceeds its collected return. Select it again."
    end
    return true
end
function A.SelectRepost(id)
    local e=A.RepostEntry(id)
    if not e or e.stage~="Ready to repost" or not M:Ready()then return false end
    A.OpenSuite("Selling");if not A.suite or A.suite.tab~="Selling"then return false end
    for _,r in ipairs(M.bags)do if A.Key(r.key)==A.Key(e.key) and not A.IsProtected(r.key)then
        A.sellSelection=nil
        A.repostCurrent,A.repostID=r,id;A.sellQueueCurrent,A.sellQueueID=nil,nil
        A.SelectItemRow(r);A.SetSellQuantity(math.min(r.commodity and r.quantity or 1,e.remaining,e.collected or 0),false)
        return true
    end end
    M:Status("The returned item is unavailable or protected. Refresh bags before reposting.");return false
end
function A.ReconcileRepost(id,posted)
    if M.pending or M:Busy() or A.Scanner:Busy()then return false end
    local e=A.RepostEntry(id);if not e or not e.sentAt then return false end
    if posted and e.stage=="Post sent"then
        A.RepostTradeCompleted({kind="post",repostID=id,quantity=e.sentQuantity or 0})
    elseif not posted then
        e.stage=e.stage=="Cancel sent" and "Review cancellation" or "Ready to repost";e.sentAt,e.sentQuantity=nil,nil
    else return false end
    M:Status("Queue updated from your confirmation. Check the next action before sending it.");return true
end
function A.RemoveRepost(id)
    if M.pending or M:Busy()then return false end
    for i,e in ipairs(A.RepostQueue())do if e.id==id then
        table.remove(A.RepostQueue(),i);if A.repostID==id then A.repostCurrent,A.repostID=nil,nil end;return true
    end end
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
local function batchButton(mode) return mode=="both" and "Cancel all tied + undercut" or mode=="tied" and "Cancel all tied" or "Cancel all undercut" end
local function batchName(mode) return mode=="both" and "tied or undercut" or mode end
local function validCancelCost(cost)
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
            if validCancelCost(cost)then
                q.entries[#q.entries+1]={source=r,auctionID=r.auctionID,key=M.CopyKey(r.key),name=r.name,link=r.link,
                    quantity=r.quantity,total=r.total,price=r.price,competitor=r.competitor,checked=r.checked,cost=cost,itemsAhead=M:ItemsAhead(r)}
                q.cost=q.cost+cost;q.quantity=q.quantity+r.quantity;seen[r.auctionID]=true
            end
        end
    end
    if #q.entries==0 then M:Status(mode=="both" and "No eligible tied or undercut auctions. Click Check undercuts first. Confirmed front-of-line ties, sold, protected and stale listings are skipped."
        or mode=="tied" and "No eligible tied auctions. Click Check undercuts first. Only Tied lowest listings are included; confirmed front-of-line, sold, protected and stale listings are skipped."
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
    A.TradeProgressStage(q,"Ready to cancel","Click "..batchButton(mode).." to start.")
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
    for _,r in ipairs(A.FeatureState().repostQueue or {})do
        if r.auctionID==e.auctionID and (r.stage=="Review cancellation" or r.stage=="No longer undercut" or r.stage=="Auction changed")then p.repostID=r.id;break end
    end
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
        A.ReviewNotice("Server busy. Nothing cancelled; click "..batchButton(batchMode(q)).." again when ready.");return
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
