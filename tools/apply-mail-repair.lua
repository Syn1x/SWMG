-- A private repair plan names exact ledger observations from one backed-up
-- character. No market data or other character is part of the transaction.
return function(state,plan,checkpoint)
    local marker="mailReceiptRepair338"
    if state[marker] then return state[marker],false end
    local byID,remove,affected,invalid={},{},{},{}
    local function key(k)
        return k and table.concat({k.itemID,k.itemLevel or 0,k.itemSuffix or 0,k.battlePetSpeciesID or 0},":")
    end
    for _,e in ipairs(state.ledger) do
        assert(e.id and not byID[e.id],"Duplicate ledger ID")
        byID[e.id]=e
    end
    local observed,receipts={},{}
    local function observation(at,name,qty,gross,deposit,fee)
        return table.concat({at,name,qty,gross,deposit,fee},"\031")
    end
    for _,g in ipairs(plan) do
        local survivors=0
        for _,ref in ipairs(g.entries) do
            local e=byID[ref[1]]
            assert(e and e.at==ref[2] and e.kind=="Sale" and e.quantity==g.qty and e.name==g.name
                and e.proceeds==g.proceeds and e.fee==g.fee and e.refund==g.refund
                and e.cash==e.proceeds+e.refund and (not e.buyer or e.buyer==g.buyer)
                and (e.source=="Settled invoice; recorded FIFO cost" or e.source=="Settled invoice; cost basis unknown"),
                "Reviewed sale changed; original ledger preserved")
            local k=observation(e.at,e.name,e.quantity,e.proceeds+e.fee,e.refund,e.fee)
            observed[k]=observed[k] or {};observed[k][#observed[k]+1]=e
            if ref[3] then survivors=survivors+1
            else
                assert(not remove[e.id],"Repeated repair entry")
                remove[e.id]=true
                if e.key then affected[key(e.key)]=true end
            end
        end
        assert(survivors>=1,"Missing original receipt")
    end
    local function bind(m,list)
        for _,e in ipairs(list) do
            if not receipts[e.id] and e.buyer==m.buyer and (not m.ledgerID or m.ledgerID==e.id) then
                receipts[e.id]=m;return
            end
        end
    end
    local unlinked={}
    for _,m in ipairs(state.mailSeen) do
        local name,gross,deposit,fee,qty=(m.signature or ""):match("^seller\031[^\031]+\031[^\031]+\031([^\031]+)\031(%d+)\031(%d+)\031(%d+)\031(%d+)$")
        local list=name and observed[observation(m.at,name,qty,gross,deposit,fee)]
        if list then
            if m.ledgerID then bind(m,list) else unlinked[#unlinked+1]={m,list} end
        end
    end
    for _,pair in ipairs(unlinked) do bind(pair[1],pair[2]) end
    for id in pairs(remove) do
        local m=receipts[id]
        assert(m and not m.active and not m.goldCollected,"Receipt no longer eligible; original ledger preserved")
    end
    local lots={Purchase=true,["Craft output"]=true,["DE output"]=true,["Transfer in"]=true}
    local function close(a,b)
        return a==b or type(a)=="number" and type(b)=="number" and math.abs(a-b)<.001
    end
    -- Replay the original order first. Only change costs for item keys whose
    -- original lots and historical costs can be reproduced from this ledger.
    local deferred={}
    local function replay(skip,opening)
        local queues,balances,sales={},{},{}
        local function consume(k,qty,at)
            local q=queues[k];local want,sum,known=qty,0,0
            while q and want>0 and q.first<=#q do
                local lot=q[q.first];local left=balances[lot]
                if lot.at>at then invalid[k]=true;break end
                if left>0 and at-lot.at<=90*86400 then
                    local n=math.min(left,want);want=want-n;balances[lot]=left-n
                    if lot.unitCost~=nil then sum=sum+n*lot.unitCost;known=known+n end
                end
                if balances[lot]==0 or at-lot.at>90*86400 then q.first=q.first+1 end
            end
            return {cost=known==qty and sum or nil,knownCost=sum,knownQuantity=known}
        end
        for _,e in ipairs(state.ledger) do
            local k=key(e.key)
            local prefix=opening and e.id<=checkpoint.last
            if prefix and opening[k] then
                local n=opening[k][e.id]
                if n then
                    assert(lots[e.kind] and n<=e.quantity,"Invalid opening lot")
                    local q=queues[k] or {first=1};queues[k]=q;q[#q+1]=e;balances[e]=n
                end
            end
            if not (skip and remove[e.id] and not deferred[e.id]) then
                for _,mat in ipairs(e.inputs or {}) do
                    local k=key(mat.key)
                    if affected[k] and not (prefix and opening[k]) then
                        local c=consume(k,mat.quantity,e.at)
                        if not close(c.cost,mat.cost) or not close(c.knownCost,mat.knownCost) then invalid[k]=true end
                    end
                end
                if affected[k] and not (prefix and opening[k]) then
                    if lots[e.kind] then
                        local q=queues[k] or {first=1};queues[k]=q;q[#q+1]=e;balances[e]=e.quantity
                    elseif e.kind=="Sale" then
                        local c=consume(k,e.quantity,e.at);sales[e]=c
                        if not skip and (not close(c.knownCost,e.knownCost) or c.knownQuantity~=e.knownQuantity
                            or e.source~="Settled invoice; your cost basis" and not close(c.cost,e.cost)) then invalid[k]=true end
                    elseif e.kind=="Transfer out" or e.kind=="Disenchant" then
                        local c=consume(k,e.quantity,e.at)
                        if not close(c.cost,e.cost) then invalid[k]=true end
                    end
                end
            end
        end
        if not skip then
            for lot,n in pairs(balances) do if lot.remaining~=n then invalid[key(lot.key)]=true end end
        end
        return balances,sales
    end
    replay(false)
    local opening
    if checkpoint and next(invalid) then
        assert(byID[checkpoint.last] and byID[checkpoint.last].at==checkpoint.stamp,"Checkpoint mismatch")
        opening={}
        for k in pairs(invalid) do
            if checkpoint.keys[k] then opening[k]=checkpoint.keys[k];invalid[k]=nil end
        end
        for id in pairs(remove) do
            if id<=checkpoint.last and opening[key(byID[id].key)] then deferred[id]=true end
        end
        replay(false,opening)
    end
    local balances,sales=replay(true,opening)
    local archive={rows={},receipts={},units=0,net=0,deferred=0}
    local excludedMail={}
    local kept={}
    for _,e in ipairs(state.ledger) do
        if remove[e.id] and not deferred[e.id] and not invalid[key(e.key)] then
            archive.rows[#archive.rows+1]=e;excludedMail[receipts[e.id]]=true
            archive.units=archive.units+e.quantity;archive.net=archive.net+e.proceeds
        else
            kept[#kept+1]=e
            if remove[e.id] then archive.deferred=archive.deferred+1 end
        end
    end
    local keptMail={}
    for _,m in ipairs(state.mailSeen) do
        if excludedMail[m] then archive.receipts[#archive.receipts+1]=m else keptMail[#keptMail+1]=m end
    end
    assert(#archive.receipts==#archive.rows,"Unmatched historical invoice")
    -- Commit after every identity, quantity and replay check. The originals
    -- stay in the archive for inspection, outside all accounting reports.
    for lot,n in pairs(balances) do if not invalid[key(lot.key)] then lot.remaining=n end end
    for e,c in pairs(sales) do
        if not invalid[key(e.key)] and (not close(e.knownCost,c.knownCost) or e.knownQuantity~=c.knownQuantity
            or e.source~="Settled invoice; your cost basis" and not close(c.cost,e.cost)) then
            e.knownCost,e.knownQuantity=c.knownCost,c.knownQuantity
            if e.source~="Settled invoice; your cost basis" then
                e.cost=c.cost;e.profit=c.cost and e.proceeds-c.cost
                e.source=c.cost and "Settled invoice; recorded FIFO cost" or "Settled invoice; cost basis unknown"
            end
        end
    end
    state.ledger=kept;state.mailSeen=keptMail;state[marker]=archive
    return archive,true
end
