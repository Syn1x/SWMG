local _, A = ...
local P=A.Profession
local yield=coroutine.yield

local function recentPair()
    local archive=A.SharedArchive()
    local scans=archive and archive.scans
    local n=scans and #scans or 0
    local cache=A.homeScanPair
    if cache and cache.scans==scans and cache.count==n and cache.rev==A.archiveRevision
        and cache.scope==A.Market.scope and time()<cache.expires then return cache end
    cache={scans=scans,count=n,rev=A.archiveRevision,scope=A.Market.scope,expires=math.huge}
    local cutoff=time()-A.HISTORY_SECONDS
    for i=n,1,-1 do
        local record=scans[i];local m=record.meta;local at=m.completedAt or m.startedAt or 0
        if m.fullMarket and m.complete and not m.daily and not m.historyRolled and not m.gearOnly
            and not m.sourceScanID and m.status~="Running" and at>=cutoff and at<=time()+60
            and record.interface==select(4,GetBuildInfo()) then
            cache.expires=at+A.HISTORY_SECONDS+1
            if cache.latest then cache.previous=record;break end
            cache.latest=record
        end
    end
    A.homeScanPair=cache
    return cache
end

local function favoriteRecipes(state)
    local recipes,unresolved={},{}
    for id,flag in pairs(state.recipeFavorites or {}) do if flag then unresolved[tostring(id)]=true end;yield() end
    for _,source in ipairs({state.recipes or {},state.recipeBook or {}}) do
        for _,r in pairs(source) do
            if r.id and A.RecipeFavorite({recipe=r},state) then
                local id=tostring(r.id)
                if not recipes[id] or recipes[id].incomplete then recipes[id]=r end
                if not r.incomplete then unresolved[id]=nil end
            end
            yield()
        end
    end
    if next(unresolved) then
        local index=P:CraftCatalogue()
        while index.phase~="ready" do P:DECatalogueStep(index);yield() end
        for _,entry in ipairs(index.entries) do
            local r=entry.currentRecipe or entry.recipe
            if r and unresolved[tostring(r.id)] then recipes[tostring(r.id)]=r end
            yield()
        end
    end
    return recipes
end

-- Read only the watched item IDs. Older archives without an item locator
-- get one bounded pass per scan, irrespective of the number of favorites.
local function observations(record,wanted,count)
    local exact,byBase={},{}
    local function capture(row)
        local k=row and row.key
        if not k or not wanted[k.itemID] then return end
        local token=A.Key(k)
        exact[token]=row
        if not row.quantity or row.quantity<=0 then return end
        local base=k.itemID..":"..(k.itemSuffix or 0)..":"..(k.battlePetSpeciesID or 0)
        if byBase[base]==nil then byBase[base]=row else byBase[base]=false end
    end
    local function useLocator()
        for _,keys in pairs(wanted) do
            for _,key in pairs(keys) do
                local supported,block=true,1
                repeat
                    supported,block=A.LocateHistoryRows(record,key,nil,capture,block,2)
                    if not supported then return false end
                    yield()
                until not block
            end
        end
        return true
    end
    if count<=32 and useLocator() then return exact,byBase end
    exact,byBase={},{}
    for i=1,A.ArchiveCount(record,"market") do
        local key=A.ArchiveMarketKey(record,i)
        if key and wanted[key.itemID] then capture(A.ArchiveRow(record,"market",i)) end
        yield()
    end
    return exact,byBase
end

local function unit(row)
    if not row or not row.quantity or row.quantity<=0 then return end
    if row.checked or row.commodity then return A.CatalogueAsk(row) end
    local info=C_AuctionHouse.GetItemKeyInfo and C_AuctionHouse.GetItemKeyInfo(row.key)
    if info and info.isCommodity then return A.CatalogueAsk(row) end
end
local function observed(key,exact,byBase)
    local row=exact[A.Key(key)]
    if not row and (key.itemLevel or 0)==0 then
        return byBase[key.itemID..":"..(key.itemSuffix or 0)..":"..(key.battlePetSpeciesID or 0)]
    end
    return row
end
local function recipeMargin(recipe,exact,byBase,cut)
    if not recipe.key or recipe.incomplete or recipe.disabled or recipe.ambiguous or recipe.service or not recipe.output
        or not recipe.reagents or #recipe.reagents==0 then return end
    local sell=unit(observed(recipe.key,exact,byBase))
    if not sell then return end
    local cost=0
    for _,r in ipairs(recipe.reagents) do
        local p=r.id and unit(observed(A.BasicKey(r.id),exact,byBase))
        if not p or not r.quantity or r.quantity<=0 then return end
        cost=cost+p*r.quantity
    end
    return math.floor(sell*(recipe.minimumOutput or recipe.output)*(100-cut)/100)-math.ceil(cost)
end

local function compare(job)
    local wanted,count={},0
    local function add(key)
        if not key or not key.itemID then return end
        if not wanted[key.itemID] then wanted[key.itemID]={};count=count+1 end
        wanted[key.itemID][key.itemSuffix or 0]=key
    end
    local recipes=favoriteRecipes(job.state)
    for _,list in pairs(job.lists or {}) do for _,w in ipairs(list) do add(w.key);yield() end end
    for _,r in pairs(recipes) do
        add(r.key)
        for _,mat in ipairs(r.reagents or {}) do if mat.id then add(A.BasicKey(mat.id)) end end
        yield()
    end
    if count==0 then job.message="Save a Shopping list item or favorite a crafting recipe to track it here.";return end
    local before,oldBases=observations(job.previous,wanted,count)
    local after,newBases=observations(job.latest,wanted,count)
    local rows=job.rows
    for listName,list in pairs(job.lists or {}) do for _,w in ipairs(list) do
        local old=w.key and observed(w.key,before,oldBases)
        local new=w.key and observed(w.key,after,newBases)
        local oldPrice,newPrice=unit(old),unit(new)
        local label
        if new and (new.quantity or 0)>0 and (old==nil or old and old.quantity==0) then label="Back in stock"
        elseif oldPrice and newPrice and (w.maximum or 0)>0 and oldPrice>w.maximum and newPrice<=w.maximum then label="Reached target price" end
        if label then rows[#rows+1]={name=w.name or new.name,key=w.key,kind="Shopping",detail=label.." | "..listName,
            value=newPrice and A.MoneyText(newPrice) or new.quantity.." listed",row=w} end
        yield()
    end end
    for _,r in pairs(recipes) do
        local old=recipeMargin(r,before,oldBases,job.cut)
        if old and old<=0 then
            local new=recipeMargin(r,after,newBases,job.cut)
            if new and new>0 then rows[#rows+1]={name=r.name,key=r.key,kind="Crafting",detail="Became profitable to craft",
                value=A.ProfitText("+"..A.Money(new),new),row={name=r.name,recipe=r,key=r.key,link=r.link}} end
        end
        yield()
    end
    table.sort(rows,function(a,b)
        if a.detail~=b.detail then return a.detail<b.detail end
        if a.name~=b.name then return (a.name or "")<(b.name or "") end
        return A.Key(a.key)<A.Key(b.key)
    end)
    job.message="No tracked items crossed a target, returned to stock, or became profitable."
end

function A.HomeScanChanges()
    local pair=recentPair()
    local state=A.FeatureState()
    local job=A.homeScanChanges
    if job and job.previous==pair.previous and job.latest==pair.latest and job.state==state and job.lists==A.db.lists
        and job.watch==A.homeWatchRevision and job.prof==P.revision and job.recipes==A.recipeRevision and job.cut==A.db.settings.cut then return job end
    job={state=state,lists=A.db.lists,cut=A.db.settings.cut,watch=A.homeWatchRevision,prof=P.revision,recipes=A.recipeRevision,
        previous=pair.previous,latest=pair.latest,rows={}}
    A.homeScanChanges=job
    if pair.previous then job.thread=coroutine.create(compare);A.homeScanJob=job
    else job.ready=true;job.message="Complete two full market scans to see changes.";A.homeScanJob=nil end
    return job
end
function A.HomeScanWork(budget)
    local job=A.HomeScanChanges()
    if not job.thread then return end
    while budget() do
        local ok,why=coroutine.resume(job.thread,job)
        if not ok then error(why) end
        if coroutine.status(job.thread)=="dead" then
            job.thread=nil;job.ready=true;A.homeScanJob=nil;A.uiRevision=(A.uiRevision or 0)+1;return
        end
    end
end
