-- Build opening FIFO balances from an independently saved earlier session.
return function(older,newer,plan)
    local function key(k)
        return k and table.concat({k.itemID,k.itemLevel or 0,k.itemSuffix or 0,k.battlePetSpeciesID or 0},":")
    end
    local keys,byID={},{}
    for _,e in ipairs(newer.ledger)do byID[e.id]=e end
    for _,g in ipairs(plan) do for _,r in ipairs(g.entries) do
        local k=key(byID[r[1]].key)
        if k then keys[k]=keys[k] or {} end
    end end
    local last=older.ledger[#older.ledger]
    for _,e in ipairs(older.ledger)do
        local n=byID[e.id]
        assert(n and n.at==e.at and n.name==e.name and n.kind==e.kind and n.quantity==e.quantity
            and n.unitCost==e.unitCost and n.cash==e.cash,"Backup ledger diverges before checkpoint")
        local k=key(e.key)
        if keys[k] and e.remaining and e.remaining>0 then keys[k][e.id]=e.remaining end
    end
    return {last=last.id,stamp=last.at,keys=keys}
end
