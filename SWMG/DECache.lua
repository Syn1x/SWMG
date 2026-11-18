local _, A = ...
local function copy(t)
    local r={};for k,v in pairs(t)do if type(v)~="table" then r[k]=v end end;return r
end
local function valid(at)
    return type(at)=="number" and at>=time()-A.HISTORY_SECONDS and at<=time()+60
end
local function itemStore()
    local interface=select(4,GetBuildInfo())
    local store=A.db.deItemCache
    if not store or store.interface~=interface then store={interface=interface,items={}};A.db.deItemCache=store end
    return store.items
end
function A.RememberDEItem(key,item)
    if item and item.name and item.quality and item.level and item.classID then
        itemStore()[A.Key(key)]={item=copy(item),at=time()}
    end
end
function A.PruneDEItems(cutoff)
    local store=A.db.deItemCache
    if store then for k,v in pairs(store.items or {})do
        if type(v.at)~="number" or v.at<cutoff then store.items[k]=nil end
    end end
end
local function quote(cache,id,price,at,quantity,complete)
    if type(price)~="number" or price~=price or price<=0 or price>=1e14 or not valid(at) then return end
    local old=cache.prices[id]
    if not old or at>=old.at then
        cache.prices[id]={price=price,at=at,quantity=quantity,savedFallback=true,complete=complete==true}
    end
end
-- Only retained, compatible, same-market records are eligible. Work is bounded;
-- no auction queries, new price observations or changes to archived scans.
function A.DEReferenceWork(budget)
    local archive=A.SharedArchive();if not archive then return end
    local c=A.deReferences
    if not c or c.db~=A.db or c.archive~=archive or c.revision~=A.archiveRevision or c.history~=A.historyRevision then
        c={db=A.db,archive=archive,revision=A.archiveRevision,record=1,index=1,phase="prices",items={},prices={},
            materials=A.MaterialSet(),history=A.historyRevision}
        A.deReferences=c
    end
    if c.ready then return c end
    if A.HistoryPending() then
        if A.CurrentPricesPending() then return end
        -- Use today's catalogue/material checks immediately. Older metadata
        -- recovery remains available after the history revision completes.
        c.prices=A.MaterialQuotes();c.ready=true;c.recent=true;return c
    end
    while budget()do
        A.backgroundWorked=true
        local record=archive.scans[c.record]
        if not record then
            if A.HistoryPending() then return end
            local id=next(c.materials,c.materialCursor);c.materialCursor=id
            if not id then c.ready=true;return c end
            local key,ambiguous=A.HistoricalItemKey(id,0)
            if key and not ambiguous then
                local h=A.HistorySummary(key);local p=h.latestUnit
                if p then quote(c,id,p.price,p.at,p.quantity,p.complete and p.fullMarket) end
            end
        elseif record.interface~=select(4,GetBuildInfo()) or record.meta.status=="Running"
            or not valid(record.meta.completedAt or record.meta.startedAt) then
            c.record,c.index,c.phase,c.priceCursor=c.record+1,1,"prices",nil
        elseif c.phase=="prices" then
            local id,p=next(record.prices or {},c.priceCursor);c.priceCursor=id
            if not id then c.phase="offers"
            elseif c.materials[id] then
                quote(c,id,p.price,p.at or record.meta.completedAt or record.meta.startedAt,p.quantity,record.meta.complete and record.meta.fullMarket)
            end
        else
            local offer=A.ArchiveRow(record,"offers",c.index)
            if not offer then c.record,c.index,c.phase,c.priceCursor=c.record+1,1,"prices",nil
            else
                c.index=c.index+1
                if offer.item and offer.key then
                    local token=A.Key(offer.key);local at=record.meta.completedAt or record.meta.startedAt
                    local old=c.items[token]
                    if not old or at>=old.at then c.items[token]={item=offer.item,at=at} end
                end
            end
        end
    end
end
function A.SavedDEItem(key)
    local token=A.Key(key);local saved=itemStore()[token]
    if not saved or not valid(saved.at) then saved=A.deReferences and A.deReferences.items[token] end
    if saved and valid(saved.at) then return copy(saved.item) end
end
function A.RefreshDEMaterialPrices(view)
    local revision=A.PriceRevision()
    if view.priceRevision==revision or A.CurrentPricesPending() then return end
    local changed=false
    for id in pairs(view.materials)do
        local p=A.MarketEstimate(A.BasicKey(id));if p.pending then return end
        local old=view.prices[id]
        if not p.ambiguous and p.at and (not old or p.at>=old.at) then
            if p.price then
                if not old or old.price~=p.price or old.at~=p.at or old.starting~=p.starting or old.checked~=p.checked then
                    view.prices[id]={price=p.price,at=p.at,quantity=p.quantity,checked=p.checked,starting=p.starting,complete=p.complete,savedFallback=p.historical}
                    changed=true
                end
            elseif (p.checked or p.quantity==0) and old then view.prices[id]=nil;changed=true end
        end
    end
    view.priceRevision=revision
    if changed then A.RequestDERebuild(nil,true);A.DEPreviewStatus() end
end
