local _,A=...

-- Notices establish timing only. Receipts from the inbox still control
-- quantity, revenue, fees and deduplication, even with chat alerts disabled.
local WINDOW=31*86400
function A.RememberSaleTime(receipt)
    local s=A.FeatureState()
    if not s then return end
    local pending=s.saleMoments or {}
    s.saleMoments=pending
    if not receipt.moment then
        while #pending>=2048 or pending[1] and pending[1].at<receipt.stamp-WINDOW do table.remove(pending,1) end
        receipt.moment={at=receipt.stamp,name=receipt.name}
        pending[#pending+1]=receipt.moment
    end
    local m=receipt.moment
    m.auctionID=receipt.auctionID or m.auctionID
    m.itemID=receipt.itemID or m.itemID
    m.quantity=receipt.quantity or m.quantity
end

-- A sold portion in the owned list proves it was sold by the time we saw
-- it, even if the original alert never arrived. Repeated snapshots are inert.
function A.ObserveSoldPortion(post,token,row,amount,now)
    if not post or post.status~="Active" or not row.quantity or row.quantity<1
        or not amount or amount~=post.price*row.quantity then return end
    post.soldParts=post.soldParts or {}
    post.soldParts[token]=post.soldParts[token] or {at=now,quantity=row.quantity}
end

local function observedPart(post,quantity)
    local first
    for _,part in pairs(post.soldParts or {}) do
        if not part.used and part.quantity==quantity and (not first or part.at<first.at) then first=part end
    end
    return first
end

-- A client can confirm removal before the cancellation response. Wait for
-- the actual returned item before releasing costs in this case.
function A.MarkPostedRemoval(row)
    local state=A.FeatureState()
    if not state then return end
    for i=#state.posts,1,-1 do
        local p=state.posts[i]
        if p.auctionID==row.auctionID and p.status=="Active" and p.lots then
            p.pendingReturn=row.quantity
            return
        end
    end
end

function A.ReleaseReturnedItem(state,key,quantity,cancelled)
    local match,rank,tied
    for _,p in ipairs(state.posts) do
        if p.key and p.key.itemID==key.itemID and A.Key(p.key)==A.Key(key) then
            local score
            if cancelled and p.returned==quantity then score=3
            elseif p.status=="Active" and p.remaining>=quantity then
                if cancelled and p.pendingReturn==quantity then score=2
                elseif p.remaining==quantity then
                    if p.lots then score=1 elseif not cancelled then score=0 end
                end
            end
            if score and (not rank or score>rank) then match,rank,tied=p,score,false
            elseif score and score==rank then tied=true end
        end
    end
    if not match then return end
    if rank==3 then match.returned=nil;return end
    if tied then return end
    local deposit=match.remaining==quantity and match.deposit or nil
    match.pendingReturn=nil
    match.remaining,match.deposit=match.remaining-quantity,0
    if match.remaining==0 then match.status=cancelled and "Cancelled" or "Expired" end
    A.ReturnPostedCosts(match,quantity)
    return deposit
end

function A.ResolveSaleTime(state,invoice,candidates)
    local now=time()
    local pending=state.saleMoments or {}
    -- Legacy posts often survived a cancellation marked "Active". Never
    -- let one displace a newer costed post solely because it was saved first.
    local current={}
    for _,p in ipairs(candidates) do
        if p.lots or p.soldParts then current[#current+1]=p end
    end
    if #current>0 then candidates=current end
    local best,rank,chosen,ambiguous
    for i,m in ipairs(pending) do
        if m.at<=now and m.at>=now-WINDOW and m.name==invoice.name and (not m.quantity or m.quantity==invoice.quantity)
            and (not m.itemID or not invoice.key or invoice.key.itemID==m.itemID) then
            local post
            for _,p in ipairs(candidates) do
                if (not m.auctionID or p.auctionID==m.auctionID) and (not m.itemID or p.key.itemID==m.itemID)
                    and (not p.at or p.at<=m.at+2) and (not p.endsAt or p.endsAt+60>=m.at) then
                    if post and A.Key(post.key)~=A.Key(p.key) then post=nil;break end
                    post=post or p
                    if m.auctionID then break end
                end
            end
            if post or #candidates==0 then
                local score=(m.auctionID and post and 4 or 0)+(m.quantity and 2 or 0)+(m.itemID and 1 or 0)
                if not rank or score>rank then
                    best,rank,chosen,ambiguous=i,score,post,false
                elseif score==rank and date("%Y-%m-%d",m.at)~=date("%Y-%m-%d",pending[best].at) then
                    ambiguous=true
                end
            end
        end
    end
    local notice=best and table.remove(pending,best)
    local part
    if not chosen or ambiguous then
        chosen=nil
        for _,p in ipairs(candidates) do
            local seen=observedPart(p,invoice.quantity)
            if seen and (not part or seen.at<part.at) then chosen,part=p,seen end
        end
    else part=observedPart(chosen,invoice.quantity) end
    if part then part.used=true end
    if notice and not ambiguous and (not part or notice.at<=part.at+2) then
        return notice.at,chosen,"Sale notification"
    end
    if part then return part.at,chosen,"First observed sold" end
    -- If the entire possible listing window is on one earlier day, that
    -- day is certain even for an offline sale. Never infer it from mail TTL.
    local preferred=#current==1 and current[1] or nil
    if #current>1 then
        preferred=current[1]
        for _,p in ipairs(current) do
            if A.Key(preferred.key)~=A.Key(p.key) then preferred=nil;break end
        end
    end
    local day,latest
    for _,p in ipairs(candidates) do
        if not p.endsAt or not p.at then return now,preferred end
        local last=math.min(now,p.endsAt)
        local first=date("%Y-%m-%d",p.at)
        if date("%Y-%m-%d",last)~=first or day and day~=first then return now,preferred end
        day,latest=first,math.max(latest or 0,last)
    end
    if latest and day~=date("%Y-%m-%d",now) then return latest,preferred,"Listing day" end
    return now,preferred
end

-- Move the recorded FIFO units out of carried stock at posting. Drinking
-- another flask while the payout is pending must not spend these same costs.
function A.HoldPostedCosts(post)
    if not post.auctionID or not post.key or not post.remaining or post.remaining<1 then return end
    local lots={}
    local _,_,_,taken=A.CostLots(post.key,post.remaining,true,nil,lots)
    if taken<post.remaining then lots[#lots+1]={quantity=post.remaining-taken} end
    post.lots=lots
end

function A.SettlePostedCosts(post,quantity)
    local cost,known=0,0
    for _,lot in ipairs(post.lots) do
        local used=math.min(quantity,lot.quantity)
        if lot.unitCost then cost,known=cost+used*lot.unitCost,known+used end
        quantity,lot.quantity=quantity-used,lot.quantity-used
        if quantity==0 then break end
    end
    if post.remaining==0 then post.lots,post.soldParts=nil,nil end
    return cost,known
end

-- On cancellation the unsold tail returns. The sold part can arrive by
-- mail later under the same auction ID, with its original costs intact.
function A.ReturnPostedCosts(post,quantity)
    if not post.lots then return end
    local returned={}
    for i=#post.lots,1,-1 do
        local lot=post.lots[i]
        local n=math.min(lot.quantity,quantity)
        if n>0 and lot.id then returned[lot.id]=n end
        lot.quantity,quantity=lot.quantity-n,quantity-n
        if quantity==0 then break end
    end
    if next(returned) then
        for _,e in ipairs(A.FeatureState().ledger) do
            local n=returned[e.id]
            if n and e.remaining and e.key and A.Key(e.key)==A.Key(post.key) then
                e.remaining=math.min(e.quantity,e.remaining+n)
                returned[e.id]=nil
                if not next(returned) then break end
            end
        end
        A.ledgerRevision=(A.ledgerRevision or 0)+1
    end
    if post.remaining==0 then post.lots,post.soldParts=nil,nil end
end
