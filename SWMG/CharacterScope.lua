local _, A = ...

local function identity(scope)
    if type(scope) ~= "string" then return end
    local region, faction, guid = scope:match("^(%d+)/[^/]*/([^/]+)/(Player%-%d+%-%x+)$")
    if region and faction ~= "?" then return region.."/"..faction.."/"..guid end
end
A.CharacterIdentity = identity

local function copyMap(src)
    local dst = {}
    for k,v in pairs(src or {}) do dst[k]=v end
    return dst
end

local function stamp(value)
    return type(value)=="table" and tonumber(value.at) or 0
end

local function overlay(older,newer,choose)
    local result=copyMap(older)
    for k,v in pairs(newer or {}) do
        local old=result[k]
        result[k]=old~=nil and choose and choose(old,v) or v
    end
    return result
end

local function freshest(a,b)
    return stamp(a)>stamp(b) and a or b
end

local function recipe(a,b)
    if a.ownerVerified~=b.ownerVerified then
        if a.ownerVerified then return a elseif b.ownerVerified then return b end
    end
    if a.incomplete and not b.incomplete then return b end
    if b.incomplete and not a.incomplete then return a end
    return freshest(a,b)
end

local function append(dst,src,transform)
    for _,value in ipairs(src or {}) do dst[#dst+1]=transform and transform(value) or value end
end

local function scopeInterface(db,scope)
    local state=db.features and db.features[scope]
    local inv=db.inventory and db.inventory[scope]
    return state and state.interface or db.historyInterfaces and db.historyInterfaces[scope] or inv and inv.interface
end

local function latestReceipt(s)
    local last=0
    for _,entry in ipairs(s.ledger or {}) do last=math.max(last,stamp(entry)) end
    return last
end

-- Build replacements before publishing them. Source-local receipt IDs may overlap,
-- even for two genuine purchases with the same item, price and timestamp.
local function mergeState(primary,alias)
    if primary==alias then return primary end
    local old,new=alias,primary
    if latestReceipt(old)>latestReceipt(new) then old,new=new,old end
    local merged=overlay(old,new)
    for field,values in pairs(old) do
        if type(values)=="table" and type(new[field])=="table" then
            merged[field]=overlay(values,new[field],(field=="recipes" or field=="recipeBook") and recipe or freshest)
        end
    end
    local nextID=math.max(primary.nextLedgerID or 1,alias.nextLedgerID or 1)
    local ledger,ids={},{}
    append(ledger,primary.ledger)
    for _,entry in ipairs(ledger) do nextID=math.max(nextID,(entry.id or 0)+1) end
    local imported=alias.ledger
    if imported and imported==primary.ledger then
        for _,entry in ipairs(imported) do if entry.id then ids[entry.id]=entry.id end end
        imported=nil
    end
    for _,entry in ipairs(imported or {}) do
        local row=copyMap(entry)
        if row.id then ids[row.id]=nextID end
        row.id=nextID;nextID=nextID+1;ledger[#ledger+1]=row
    end
    table.sort(ledger,function(a,b)
        if stamp(a)~=stamp(b) then return stamp(a)<stamp(b) end
        return (a.id or 0)<(b.id or 0)
    end)
    merged.ledger=ledger
    for _,field in ipairs({"posts","serviceLog","mailSeen","saleMoments","gatherSessions","walletHistory"}) do
        if primary[field] or alias[field] then
            local rows={};append(rows,primary[field])
            local extra=alias[field]~=primary[field] and alias[field] or nil
            append(rows,extra,function(v)
                if v.ledgerID then
                    -- An expired ledger row may still have a surviving reference.
                    if not ids[v.ledgerID] then ids[v.ledgerID]=nextID;nextID=nextID+1 end
                    local row=copyMap(v);row.ledgerID=ids[v.ledgerID]
                    if v.lots then
                        row.lots={}
                        for i,lot in ipairs(v.lots) do
                            local copy=copyMap(lot)
                            copy.id=ids[lot.id]
                            row.lots[i]=copy
                        end
                    end
                    return row
                end
                return v
            end)
            table.sort(rows,function(a,b)return stamp(a)<stamp(b) end)
            merged[field]=rows
        end
    end
    merged.nextLedgerID=nextID
    if primary.sniperSession or alias.sniperSession then
        merged.sniperSession=math.max(primary.sniperSession or 0,alias.sniperSession or 0)
    end
    merged.learning=overlay(old.learning,new.learning,function(a,b)
        if a.events==b.events then return b end
        local record=copyMap(b);record.events={}
        append(record.events,a.events);append(record.events,b.events)
        return record
    end)
    if old.filters and new.filters and old.filters.views and new.filters.views then
        merged.filters.views=overlay(old.filters.views,new.filters.views)
    end
    if old.craftShopping and new.craftShopping then
        merged.craftShopping=overlay(old.craftShopping,new.craftShopping)
        for _,field in ipairs({"items","orders"}) do
            merged.craftShopping[field]=overlay(old.craftShopping[field],new.craftShopping[field],freshest)
        end
    end
    return merged
end

function A.ResolveCharacterScope(region,realm,faction,guid,interface)
    local db=A.db
    if not region or region=="?" or not faction or faction=="" or faction=="?" or not guid or guid=="" or guid=="?" then return end
    local raw=table.concat({region,realm or "",faction,guid},"/")
    local who=identity(raw)
    if not who then return realm and realm~="" and realm~="?" and raw or nil end
    local sources={}
    -- Keep the archive owners intact. Live observations reference both their
    -- original owner and scan ID; two archives can each contain scan #1.
    local function collect(records)
        for scope in pairs(records or {}) do
            if scope~=raw and identity(scope)==who then
                local version=scopeInterface(db,scope)
                if not version or version==interface then sources[scope]=true end
            end
        end
    end
    collect(db.features);collect(db.inventory);collect(db.history);collect(db.scanArchive);collect(db.scans)
    local ordered={}
    for scope in pairs(sources) do ordered[#ordered+1]=scope end
    table.sort(ordered)
    local canonical=raw
    if not realm or realm=="" or realm=="?" then
        canonical=nil
        for _,scope in ipairs(ordered) do
            local label=scope:match("^[^/]+/([^/]*)/")
            if label~="" and label~="?" and not label:match("^@realm%-") then
                canonical=scope
                if db.features and db.features[scope] then break end
            end
        end
        canonical=canonical or table.concat({region,"@realm-"..guid:match("^Player%-(%d+)"),faction,guid},"/")
        local version=scopeInterface(db,raw)
        if canonical~=raw and (not version or version==interface) then ordered[#ordered+1]=raw end
    end
    local version=scopeInterface(db,canonical)
    if version and version~=interface then
        canonical=canonical:gsub("^([^/]+/[^/]*)/", "%1@build-"..interface.."/",1)
    end
    for _,scope in ipairs(ordered) do
        if scope~=canonical then
            local old=db.features and db.features[scope]
            if old and (not old.interface or old.interface==interface) then
                if db.history and db.history[scope] and old.interface then
                    db.historyInterfaces=db.historyInterfaces or {}
                    db.historyInterfaces[scope]=db.historyInterfaces[scope] or old.interface
                end
                local current=db.features[canonical]
                db.features[canonical]=current and mergeState(current,old) or old
                db.features[scope]=nil
            end
            local inv=db.inventory and db.inventory[scope]
            if inv and inv.interface==interface then
                db.inventory[canonical]=overlay(inv,db.inventory[canonical],freshest)
                db.inventory[scope]=nil
            end
            if (db.history and db.history[scope]) or (db.scanArchive and db.scanArchive[scope]) or (db.scans and db.scans[scope]) then
                db.marketAliases=db.marketAliases or {}
                db.marketAliases[scope]=canonical
            end
        end
    end
    if db.marketAliases then db.marketAliases[canonical]=nil end
    return canonical
end
