-- Offline only. Use when the owner confirms postings were made through SWMG.
-- An active post's depleted "remaining" is not independent sale evidence.
return function(state)
    local byID,byObservation,groups,pools={},{},{},{}
    local function key(...) return table.concat({...},"\031") end
    local function identity(e) return e.key and key(e.key.itemID,e.key.itemLevel or 0,e.key.itemSuffix or 0,e.key.battlePetSpeciesID or 0) end
    local function poolFor(name,unit)
        local k=key(name,unit)
        if not pools[k] then pools[k]={capacity=0,minimum=0,posts={}} end
        return pools[k]
    end
    local function observe(at,name,q,gross,deposit,fee)
        return key(at,name,q,gross,deposit,fee)
    end
    for _,e in ipairs(state.ledger) do
        assert(e.id and not byID[e.id],"Ambiguous ledger IDs");byID[e.id]=e
        if e.kind=="Sale" and e.quantity and e.quantity>0 and e.proceeds and e.fee and e.refund then
            local gross=e.proceeds+e.fee
            local k=observe(e.at,e.name,e.quantity,gross,e.refund,e.fee)
            local obs=byObservation[k] or {};byObservation[k]=obs;obs[#obs+1]=e
            local pool=poolFor(e.name,gross/e.quantity)
            local sig=key(e.name,e.quantity,gross,e.refund,e.fee)
            local g=groups[sig]
            if not g then
                g={pool=pool,q=e.quantity,events={},buyers={},first=e.at,last=e.at};groups[sig]=g
                pool.minimum=pool.minimum+g.q
            end
            g.events[#g.events+1]=e;g.first=math.min(g.first,e.at);g.last=math.max(g.last,e.at)
            if e.buyer then g.buyers[e.buyer]=true end
            local id=identity(e)
            if pool.key and id and pool.key~=id then pool.ambiguous=true end
            pool.key=pool.key or id
        end
    end
    local linked={}
    for _,p in ipairs(state.posts) do
        local e=byID[p.ledgerID]
        if e and e.kind=="Posting" and e.source=="Server confirmed" and e.name==p.name and p.auctionID and p.price then
            local pool=poolFor(p.name,p.price)
            if pool.posts[p.auctionID] or not identity(e) or (pool.key and pool.key~=identity(e)) then pool.ambiguous=true end
            pool.posts[p.auctionID]=true;linked[e.id]=true
            pool.key=pool.key or identity(e)
            pool.capacity=pool.capacity+e.quantity
            pool.first=math.min(pool.first or e.at,e.at)
        end
    end
    local unmatched={}
    for _,e in ipairs(state.ledger) do
        if e.kind=="Posting" and not linked[e.id] then unmatched[e.name or "?"]=true end
    end
    local receipts,unlinked={},{}
    local function match(m,list)
        for _,e in ipairs(list or {}) do
            if not receipts[e.id] and (not m.ledgerID or m.ledgerID==e.id) and e.buyer==m.buyer then
                receipts[e.id]=m
                return
            end
        end
    end
    for _,m in ipairs(state.mailSeen) do
        local name,gross,deposit,fee,q=(m.signature or ""):match("^seller\031[^\031]+\031[^\031]+\031([^\031]+)\031(%d+)\031(%d+)\031(%d+)\031(%d+)$")
        if name then
            local list=byObservation[observe(m.at,name,q,gross,deposit,fee)]
            if m.ledgerID then match(m,list)
            elseif list then unlinked[#unlinked+1]={m,list} end
        end
    end
    -- Older named receipts have no ledger ID. The importer appends one mail
    -- record per ledger row in the same order; only pair identical fields.
    for _,pair in ipairs(unlinked) do match(pair[1],pair[2]) end
    local plan={}
    for _,g in pairs(groups) do
        local pool=g.pool
        local excess=pool.capacity-pool.minimum
        local maximum=1+math.floor(excess/g.q)
        if maximum>=1 and #g.events>maximum and not unmatched[g.events[1].name] and not pool.ambiguous and pool.first and pool.first<=g.first
            and os.date("%Y-%m-%d",g.first)==os.date("%Y-%m-%d",g.last)
            and g.last-g.first<=6*3600 and g.last-g.first>=120 then
            local count=0;for _ in pairs(g.buyers)do count=count+1 end
            local keeper,signature,anchor,reobserved,protected,ok=nil,nil,nil,false,0,count<=1
            for _,e in ipairs(g.events) do
                local m=receipts[e.id]
                if not m or not m.expires or (signature and signature~=m.signature) then ok=false;break end
                signature=m.signature
                if not keeper then keeper=e;anchor=m.expires
                elseif e.at-keeper.at>=120 and math.abs(m.expires-anchor)<=5 then reobserved=true end
                if m.goldCollected then protected=protected+1 end
                if e.source~="Settled invoice; recorded FIFO cost" and e.source~="Settled invoice; cost basis unknown" then ok=false end
            end
            if ok and reobserved and protected<=maximum then
                -- Reserve every proven collection, then retain up to the full
                -- independently posted capacity, even if some are also rereads.
                local keep,retained={},0
                local function retain(e)
                    if not keep[e.id] and retained<maximum then keep[e.id]=true;retained=retained+1 end
                end
                for _,e in ipairs(g.events) do if receipts[e.id].goldCollected then retain(e) end end
                for _,e in ipairs(g.events) do if e.buyer then retain(e) end end
                for _,e in ipairs(g.events) do retain(e) end
                local first=g.events[1]
                local group={keep=first.id,name=first.name,qty=g.q,proceeds=first.proceeds,fee=first.fee,
                    refund=first.refund,buyer=next(g.buyers),entries={}}
                for _,e in ipairs(g.events) do group.entries[#group.entries+1]={e.id,e.at,keep[e.id] or false} end
                plan[#plan+1]=group
            end
        end
    end
    table.sort(plan,function(a,b)return a.keep<b.keep end)
    return plan
end
