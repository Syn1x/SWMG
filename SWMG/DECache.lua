local _, A = ...
local function copy(t)
    local r={};for k,v in pairs(t)do if type(v)~="table" then r[k]=v end end;return r
end
local function valid(at)
    return type(at)=="number" and at>=time()-A.HISTORY_SECONDS and at<=time()+60
end
-- Dense rows share identical equipment attributes across suffix variants.
-- Keep names and complete item links per variant, including custom realm data.
local fields={"id","quality","level","requiredLevel","equipLoc","icon","vendor","classID","subclassID","bindType","expansionID","maxStack"}
local schema={name=true,link=true}
for _,field in ipairs(fields) do schema[field]=true end
local traitsByID=setmetatable({}, {__mode="v"})
local function pack(item,at)
    local traits=item.id and traitsByID[item.id]
    for i,field in ipairs(fields) do
        if not traits or traits[i]~=(item[field] or false) then
            traits={}
            for j,key in ipairs(fields) do traits[j]=item[key] or false end
            if item.id then traitsByID[item.id]=traits end
            break
        end
    end
    local row={at,item.name or false,item.link or false,traits}
    for k,value in pairs(item) do
        if not schema[k] and type(value)~="table" then
            row[5]=row[5] or {};row[5][k]=value
        end
    end
    return row
end
local function unpackItem(row)
    if row.item then return copy(row.item) end
    local item=copy(row[5] or {})
    item.name=row[2] or nil;item.link=row[3] or nil
    for i,key in ipairs(fields) do item[key]=row[4][i] or nil end
    return item
end
local function itemStore()
    local interface=select(4,GetBuildInfo())
    local store=A.db.deItemCache
    if not store or store.interface~=interface then store={interface=interface,items={},format=2};A.db.deItemCache=store end
    return store.items
end
function A.RememberDEItem(key,item)
    if item and item.name and item.quality and item.level and item.classID then
        itemStore()[A.Key(key)]=pack(item,time())
    end
end
function A.PruneDEItems(cutoff)
    local store=A.db.deItemCache
    if store then for k,v in pairs(store.items or {})do
        local at=v.at or v[1]
        if type(at)~="number" or at<cutoff then store.items[k]=nil end
    end end
end
function A.CompactDECacheWork(budget)
    local store=A.db.deItemCache
    if not store or store.format==2 then return end
    local job=A.deCompactJob
    if not job or job.store~=store then job={store=store};A.deCompactJob=job end
    local items=store.items
    if job.cursor and not items[job.cursor] then job.cursor=nil end
    while budget() do
        local key,entry=next(items,job.cursor)
        if not key then store.format=2;A.deCompactJob=nil;return end
        if entry.item then items[key]=pack(entry.item,entry.at) end
        job.cursor=key;A.backgroundWorked=true
    end
end
-- Only retained, compatible, same-market records are eligible. Work is bounded;
-- no auction queries, new price observations or changes to archived scans.
function A.DEReferenceWork(budget)
    local archive=A.SharedArchive();if not archive then return end
    local c=A.deReferences
    if not c or c.db~=A.db or c.archive~=archive or c.revision~=A.archiveRevision or c.history~=A.historyRevision then
        c={db=A.db,archive=archive,revision=A.archiveRevision,record=1,index=1,items={},prices={},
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
            c.prices[id]=A.SavedMaterialReference(id)
        elseif record.interface~=select(4,GetBuildInfo()) or record.meta.status=="Running"
            or not valid(record.meta.completedAt or record.meta.startedAt) then
            c.record,c.index=c.record+1,1
        else
            local offer=A.ArchiveRow(record,"offers",c.index)
            if not offer then c.record,c.index=c.record+1,1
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
    if not saved or not valid(saved.at or saved[1]) then saved=A.deReferences and A.deReferences.items[token] end
    if saved and valid(saved.at or saved[1]) then return unpackItem(saved) end
end
function A.RefreshDEMaterialPrices(view,quiet)
    local revision=A.PriceRevision()
    if view.priceRevision==revision or A.CurrentPricesPending() then return end
    local changed=false
    for id in pairs(view.materials)do
        local old=view.prices[id]
        local p=A.SavedMaterialQuote(id,old,view.snapshot.materialPricesAt or view.snapshot.completedAt)
        if (p==nil)~=(old==nil) or p and (p.price~=old.price or p.at~=old.at or p.checked~=old.checked
            or p.starting~=old.starting or p.complete~=old.complete or p.savedFallback~=old.savedFallback) then
            view.prices[id]=p;changed=true
        end
    end
    view.priceRevision=revision
    if changed and not quiet then A.RequestDERebuild(nil,true);A.DEPreviewStatus() end
end
