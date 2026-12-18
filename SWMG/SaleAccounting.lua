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
            p.removedAt=time()
            return
        end
    end
end

local function observedUnits(post)
    local n=0
    for _,part in pairs(post.soldParts or {}) do
        if not part.used then n=n+part.quantity end
    end
    return n
end

local function earlier(a,b)
    local at,bt=a.removedAt or a.at or 0,b.removedAt or b.at or 0
    if at~=bt then return at<bt end
    return (a.ledgerID or 0)<(b.ledgerID or 0)
end

local function returnUnits(post,n,cancelled)
    local deposit=post.remaining==n and post.deposit or nil
    post.pendingReturn,post.removedAt=nil,nil
    post.remaining,post.deposit=post.remaining-n,0
    if post.remaining==0 then post.status=cancelled and "Cancelled" or "Expired" end
    A.ReturnPostedCosts(post,n)
    return deposit
end

function A.ReleaseReturnedItem(state,key,quantity,cancelled)
    if not key then return end
    -- Outside the AH an uncached item link can lack its item level. Only
    -- resolve that missing level from a unique, confirmed removal. Never
    -- cross a suffix, pet species, or a second possible item level.
    if cancelled and (key.itemLevel or 0)==0 and (key.battlePetSpeciesID or 0)==0 then
        local resolved
        for _,p in ipairs(state.posts) do
            if p.key and p.key.itemID==key.itemID and (p.key.itemSuffix or 0)==(key.itemSuffix or 0)
                and (p.key.battlePetSpeciesID or 0)==0 and (p.returned or p.pendingReturn) then
                if resolved and A.Key(resolved)~=A.Key(p.key) then
                    A.CostCheck("returns",p.name,"ambiguous return variant")
                    return
                end
                resolved=p.key
            end
        end
        key=resolved or key
    end
    local match,rank,tied
    local pending,total={},0
    for _,p in ipairs(state.posts) do
        if p.key and p.key.itemID==key.itemID and A.Key(p.key)==A.Key(key) then
            local score
            local active=p.status=="Active" and p.remaining>0
            local available=active and p.remaining-observedUnits(p) or 0
            local n=cancelled and (p.returned or active and p.pendingReturn)
            if n and n>0 and (p.returned or available>=n) then
                pending[#pending+1]=p
                total=total+n
                -- Old unresolved removals can linger for weeks. Prefer a
                -- timestamped cancellation over those legacy placeholders.
                if n==quantity then score=p.returned and 4 or p.removedAt and 3 or 2 end
            elseif active and not p.pendingReturn and available==p.remaining and available==quantity then
                if p.lots then score=1 elseif not cancelled then score=0 end
            end
            if score and (not rank or score>rank) then match,rank,tied=p,score,false
            elseif score and score==rank then
                tied=true
                if earlier(p,match) then match=p end
            end
        end
    end
    -- One real return per receipt. Identical verified removals are fungible
    -- for this exact key. Never guess between ordinary active auctions.
    if rank==4 then match.returned=nil;return end
    if rank and rank>=2 then return returnUnits(match,quantity,true) end
    if total>0 then
        if total==quantity then
            for _,p in ipairs(pending) do
                if p.returned then p.returned=nil else returnUnits(p,p.pendingReturn,true) end
            end
        end
        return
    end
    if match and not tied then return returnUnits(match,quantity,cancelled) end
end

-- A removal can be a sale or a cancellation. Prefer stock that is still
-- available, unless an auction ID or observed sale identifies the removal.
-- Index the notices at most once even after many same-price reposts.
function A.SaleCandidates(state,invoice,candidates,now)
    local eligible,notices
    for i,p in ipairs(candidates) do
        if p.remaining-(p.pendingReturn or 0)<invoice.quantity and not observedPart(p,invoice.quantity) then
            if not notices then
                notices={}
                for _,m in ipairs(state.saleMoments or {}) do
                    if m.auctionID and m.name==invoice.name and m.at<=now and m.at>=now-WINDOW
                        and (not m.quantity or m.quantity==invoice.quantity)
                        and (not invoice.key or not m.itemID or m.itemID==invoice.key.itemID) then
                        notices[m.auctionID]=math.max(notices[m.auctionID] or 0,m.at)
                    end
                end
            end
            local at=notices[p.auctionID]
            if not at or at<(p.at or 0)-2 or at>(p.endsAt or now)+60 then
                if not eligible then
                    eligible={}
                    for j=1,i-1 do eligible[j]=candidates[j] end
                end
            elseif eligible then eligible[#eligible+1]=p end
        elseif eligible then eligible[#eligible+1]=p end
    end
    return eligible or candidates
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
                    if not post or (post.pendingReturn and not p.pendingReturn) then post=p end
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
    if not chosen or ambiguous or not (notice and notice.auctionID) then
        local fallback=not ambiguous and chosen
        chosen=nil
        for _,p in ipairs(candidates) do
            local seen=observedPart(p,invoice.quantity)
            if seen and (not part or seen.at<part.at) then chosen,part=p,seen end
        end
        if chosen and chosen~=fallback and notice and not notice.auctionID then notice=nil end
        chosen=chosen or fallback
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
            if preferred.pendingReturn and not p.pendingReturn then preferred=p end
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
    if taken<post.remaining then
        lots[#lots+1]={quantity=post.remaining-taken}
        A.CostCheck("posts",post.name,"missing receipts for "..(post.remaining-taken).." posted units")
    end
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

-- Forever can put multiple auctions into one invoice. The invoice is still
-- ONE sale. Consume the posted lots, never a second copy from carried stock.
local function partsFor(post,before)
    local parts={}
    for _,part in pairs(post.soldParts or {}) do
        if not part.used and part.at<=before then parts[#parts+1]=part end
    end
    table.sort(parts,earlier)
    return parts
end

local function takeFromPost(post,n,deposit)
    post.remaining=post.remaining-n
    post.deposit=math.max(0,(post.deposit or 0)-deposit)
    if post.pendingReturn then post.pendingReturn=math.min(post.pendingReturn,post.remaining) end
    if post.remaining==0 then post.status="Sold";post.pendingReturn=nil end
    return A.SettlePostedCosts(post,n)
end

-- A combined invoice may arrive tomorrow. Use sale notices for its date
-- only when they cover the entire group on one day, by auction ID.
local function groupedSaleTime(state,invoice,targets,now)
    local notices=state.saleMoments
    if not notices or #notices==0 then return end
    local byID,first,last,seen={},now,0,0
    for _,v in ipairs(targets) do
        local id=v.post.auctionID
        if id then
            local t=byID[id] or {n=0,post=v.post}
            t.n=t.n+v.quantity
            byID[id]=t
        end
    end
    for i=#notices,1,-1 do
        local m=notices[i]
        local t=byID[m.auctionID]
        if t and m.name==invoice.name and (not m.itemID or m.itemID==t.post.key.itemID)
            and m.at<=now and m.at>=(t.post.at or 0)-2 and m.at<=(t.post.endsAt or now)+60 then
            local n=m.quantity or (t.post.remaining==t.n and t.n)
            if n and n>0 and n<=t.n then
                first,last=math.min(first,m.at),math.max(last,m.at)
                seen,t.n=seen+n,t.n-n
                table.remove(notices,i)
            end
        end
    end
    if seen==invoice.quantity and date("%Y-%m-%d",first)==date("%Y-%m-%d",last) then return last end
end

function A.GroupedSale(state,invoice,posts,single,now,observedOnly)
    if invoice.quantity<2 or #posts==0 or invoice.gross%invoice.quantity~=0 then return end
    local observed,available,amount,capacity={},{},0,0
    local first=posts[1]
    local start,finish,hasCost=0,now,false
    for _,post in ipairs(posts) do
        if A.Key(first.key)~=A.Key(post.key) or (not not first.neutral)~=(not not post.neutral) then return end
        if post.lots and post.price*invoice.quantity==invoice.gross then
            local left=post.remaining
            for _,part in ipairs(partsFor(post,now)) do
                if part.quantity>left or (post.at and part.at<post.at) then return end
                observed[#observed+1]={post=post,part=part,quantity=part.quantity,at=part.at}
                amount=amount+part.quantity
                left=left-part.quantity
            end
            if observedOnly and left<post.remaining then
                local wanted=post.remaining-left
                for _,lot in ipairs(post.lots) do
                    if wanted<=0 then break end
                    if lot.quantity>0 and lot.unitCost then hasCost=true end
                    wanted=wanted-lot.quantity
                end
                if wanted>0 then return end
            end
            local n=math.max(0,post.remaining-(post.pendingReturn or 0))
            if n>0 then
                available[#available+1]={post=post,quantity=n}
                capacity=capacity+n
                start=math.max(start,post.at or 0)
                finish=math.min(finish,post.endsAt or now)
            end
        end
    end
    local targets,at,clock
    if observedOnly and not hasCost then return end
    if amount==invoice.quantity and #observed>1 then
        targets=observed
        table.sort(targets,earlier)
        local last=targets[#targets].at
        if date("%Y-%m-%d",last)==date("%Y-%m-%d",targets[1].at) then
            at,clock=last,"First observed sold"
        end
    elseif not observedOnly and amount==0 and #single==0 and #available>1 and capacity==invoice.quantity and start<=finish then
        -- Without observations, require an exact, contemporaneous group.
        targets=available
        if date("%Y-%m-%d",start)==date("%Y-%m-%d",finish) and date("%Y-%m-%d",finish)~=date("%Y-%m-%d",now) then
            at,clock=finish,"Listing day"
        end
    else return end
    local notice=groupedSaleTime(state,invoice,targets,now)
    if notice then at,clock=notice,"Sale notification" end
    local cost,known,refunded,count=0,0,0,0
    for _,v in ipairs(targets) do
        local post=v.post
        if v.part then v.part.used=true end
        count=count+v.quantity
        local refund=math.floor((invoice.deposit or 0)*count/invoice.quantity)
        local value,n=takeFromPost(post,v.quantity,refund-refunded)
        cost,known,refunded=cost+value,known+n,refund
    end
    return {at=at or now,clock=clock,key=first.key,link=first.link,cost=cost,known=known}
end

-- Older receipts required one post large enough for the invoice. Recover
-- only exact sets of observed sales with the same variant and unit price.
-- Never add a sale, change its proceeds, or consume current inventory here.
function A.ReconcileSaleReceipts(state)
    if not state or state.splitInvoicesChecked then return 0 end
    local groups,changes={},0
    for _,p in ipairs(state.posts) do
        if p.status=="Active" and p.key and p.price and p.soldParts and p.lots and p.remaining>0 then
            local token=A.Key(p.key).."/"..p.price
            local g=groups[token] or {posts={}}
            groups[token]=g
            g.posts[#g.posts+1]=p
        end
    end
    if next(groups) then
        for _,e in ipairs(state.ledger) do
            if e.kind=="Sale" and e.key and e.recordedAt and e.quantity and e.quantity>1 and e.proceeds and e.fee
                and not e.cost and not e.profit and (e.knownQuantity or 0)==0
                and e.source=="Settled invoice; cost basis unknown" then
                local gross=e.proceeds+e.fee
                local g=groups[A.Key(e.key).."/"..(gross/e.quantity)]
                if g then
                    if g.sale then g.ambiguous=true end
                    g.sale=e
                end
            end
        end
        for _,g in pairs(groups) do
            local e=g.sale
            if e and not g.ambiguous then
                local invoice={name=e.name,quantity=e.quantity,gross=e.proceeds+e.fee,deposit=e.refund or 0}
                local result=A.GroupedSale(state,invoice,g.posts,{},e.recordedAt,true)
                if result then
                    e.knownCost,e.knownQuantity=result.cost,result.known
                    if result.known==e.quantity then e.cost,e.profit=result.cost,e.proceeds-result.cost end
                    e.source="Settled invoice matched to observed listings"
                    changes=changes+1
                end
            end
        end
    end
    state.splitInvoicesChecked=true
    if changes>0 then A.ledgerRevision=(A.ledgerRevision or 0)+1 end
    return changes
end

-- On cancellation the unsold tail returns. The sold part can arrive by
-- mail later under the same auction ID, with its original costs intact.
function A.ReturnPostedCosts(post,quantity)
    if not post.lots then return end
    local returned={}
    for i=#post.lots,1,-1 do
        local lot=post.lots[i]
        local n=math.min(lot.quantity,quantity)
        if n>0 and lot.id then returned[lot.id]=(returned[lot.id] or 0)+n end
        lot.quantity,quantity=lot.quantity-n,quantity-n
        if quantity==0 then break end
    end
    if next(returned) then
        for _,e in ipairs(A.CostEntries(A.FeatureState(),post.key)) do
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
