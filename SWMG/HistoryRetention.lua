local _, A = ...
local DAY=86400
local function stamp(r)return r.meta.completedAt or r.meta.startedAt or 0 end
local function copy(t)local r={};for k,v in pairs(t)do r[k]=v end;return r end
local function positive(n)return type(n)=="number" and n>0 and n<math.huge end
local FULL_SCAN_LIMIT=5
local function fullScan(r)
    return r.meta.fullMarket and r.meta.complete and not r.meta.daily and r.meta.status~="Running"
end
-- Match the shared archive's time, owner and local-ID ordering. IDs are only
-- unique within an owner. Switching characters must not grant five extra slots.
local function detailedFullScans(db,cutoff)
    local markets,keep={},{}
    for scope,archive in pairs(db.scanArchive)do
        local group=A.MarketGroup(scope) or scope
        for _,r in ipairs(archive.scans)do
            if fullScan(r) and stamp(r)>=cutoff then
                local id=group..":"..tostring(r.interface)
                local scans=markets[id] or {};markets[id]=scans
                local pos=#scans+1
                while pos>1 do
                    local prev=scans[pos-1]
                    if stamp(prev.record)>stamp(r) or stamp(prev.record)==stamp(r) and
                        (prev.scope>scope or prev.scope==scope and prev.record.id>=r.id) then break end
                    pos=pos-1
                end
                if pos<=FULL_SCAN_LIMIT then
                    table.insert(scans,pos,{record=r,scope=scope})
                    scans[FULL_SCAN_LIMIT+1]=nil
                end
            end
            coroutine.yield()
        end
    end
    for _,scans in pairs(markets)do
        for _,entry in ipairs(scans)do keep[entry.record]=true end
    end
    return keep
end
function A.RequestHistoryRetention()
    if A.db then A.retentionNeeded=true end
end
local function migrate(job)
    local db=job.db
    db.scanArchive=db.scanArchive or {}
    for scope in pairs(db.history or {})do
        if not db.scanArchive[scope] then
            db.scanArchive[scope]={schema=1,scans={},nextID=1}
        end
        coroutine.yield()
    end
    local detailed=detailedFullScans(db,job.cutoff)
    for scope,archive in pairs(db.scanArchive) do
        local original=archive.scans
        local protected,latest={},{}
        local function protect(kind,r)
            local k=tostring(r.interface)..":"..kind
            if not latest[k] or stamp(r)>=stamp(latest[k]) then latest[k]=r end
        end
        for _,r in ipairs(original)do
            if r.packed or A.ArchiveCount(r,"market")+A.ArchiveCount(r,"offers")>256 then A.QueueStorage(r) end
            if not r.meta.daily and r.meta.status~="Running" then
                if r.meta.fullMarket then protect("market",r) end
                if r.meta.gearSummary then protect("gear",r) end
                if r.meta.complete and r.meta.method~="summary" or A.ArchiveCount(r,"offers")>0 then protect("de",r) end
            end
            coroutine.yield()
        end
        for _,r in pairs(latest)do protected[r]=true end
        local saved=db.scans and db.scans[scope]
        for _,r in ipairs(original)do if saved and saved.schema==2 and saved.archiveID==r.id then protected[r]=true end end
        local groups,removed,folded,liveChanges={}, {}, {}, {}
        local changed=false
        local function group(row,at,interface)
            local day=math.floor(at/DAY)*DAY
            local id=interface..":"..day
            local g=groups[id]
            if not g then g={day=day,interface=interface,rows={}};groups[id]=g end
            local key=A.Key(row.key)..(row.checked and ":unit" or ":starting")
            return g,key
        end
        local function add(row,at,interface,complete,fullMarket,fresh,recordAt,recordID,live,summary)
            recordAt=row.dailyLastRecordAt or recordAt or at
            recordID=row.dailyLastRecordID or recordID or 0
            live=row.dailyLastLive or live or false
            local function newer(atA,liveA,orderA,idA,atB,liveB,orderB,idB)
                if not atB or atA~=atB then return not atB or atA>atB end
                if liveA~=(liveB or false)then return liveA end
                if orderA~=(orderB or 0)then return orderA>(orderB or 0)end
                return idA>=(idB or 0)
            end
            local g,k=group(row,at,interface)
            local a=g.rows[k]
            -- Older pages could repeat a variant with a revised quantity.
            -- Replace its stock contribution without counting the price twice.
            if summary and a and not row.checked and a.dailyLastRecordID==recordID
                and a.seen==at and a.browsePrice==row.browsePrice
                and type(a.quantity)=="number" and type(row.quantity)=="number" then
                if fullMarket and complete and fresh then
                    a.dailyStockSum=a.dailyStockSum+row.quantity-a.quantity
                end
                a.quantity=row.quantity
                return
            end
            if not a then
                a={key=row.key,name=row.name,link=row.link,checked=row.checked==true,
                    dailySum=0,dailyCount=0,dailyObservations=0,dailyCompleteSum=0,dailyCompleteCount=0,
                    dailyStockSum=0,dailyStockCount=0,dailyDay=g.day}
                g.rows[k]=a
            end
            local price=row.checked and row.price or not row.checked and row.browsePrice
            local n=row.dailyObservations or 1
            a.dailyObservations=a.dailyObservations+n
            a.dailySum=a.dailySum+(row.dailySum or (positive(price) and price or 0))
            a.dailyCount=a.dailyCount+(row.dailyCount or (positive(price) and 1 or 0))
            a.dailyCompleteSum=a.dailyCompleteSum+(row.dailyCompleteSum or (complete~=false and positive(price) and price or 0))
            a.dailyCompleteCount=a.dailyCompleteCount+(row.dailyCompleteCount or (complete~=false and positive(price) and 1 or 0))
            local stock=fullMarket and complete and fresh and type(row.quantity)=="number" and row.quantity>=0
            a.dailyStockSum=a.dailyStockSum+(row.dailyStockSum or (stock and row.quantity or 0))
            a.dailyStockCount=a.dailyStockCount+(row.dailyStockCount or (stock and 1 or 0))
            local positiveAt=row.dailyPositiveAt or (positive(price) and at)
            local positiveLive=live
            if row.dailyPositiveAt then positiveLive=row.dailyPositiveLive==true end
            local positiveOrder=row.dailyPositiveRecordAt or recordAt
            local positiveID=row.dailyPositiveRecordID or recordID
            if positiveAt and newer(positiveAt,positiveLive,positiveOrder,positiveID,
                a.dailyPositiveAt,a.dailyPositiveLive,a.dailyPositiveRecordAt,a.dailyPositiveRecordID) then
                a.dailyPositiveAt=positiveAt;a.dailyPositivePrice=row.dailyPositivePrice or price
                if row.dailyPositiveAt then
                    a.dailyPositiveQuantity,a.dailyPositiveComplete,a.dailyPositiveFull=row.dailyPositiveQuantity,row.dailyPositiveComplete,row.dailyPositiveFull
                else a.dailyPositiveQuantity,a.dailyPositiveComplete,a.dailyPositiveFull=row.quantity,complete,fullMarket end
                a.dailyPositiveLive,a.dailyPositiveRecordAt,a.dailyPositiveRecordID=positiveLive,positiveOrder,positiveID
            end
            if newer(at,live,recordAt,recordID,a.seen,a.dailyLastLive,a.dailyLastRecordAt,a.dailyLastRecordID) then
                a.dailyLastLive,a.dailyLastRecordAt,a.dailyLastRecordID=live,recordAt,recordID
                a.seen,a.price,a.browsePrice,a.quantity=at,row.price,row.browsePrice,row.quantity
                a.name,a.link=row.name or a.name,row.link or a.link
                a.dailyLastComplete=row.dailyLastComplete
                if a.dailyLastComplete==nil then a.dailyLastComplete=complete end
                a.dailyLastFull=row.dailyLastFull
                if a.dailyLastFull==nil then a.dailyLastFull=fullMarket end
                a.commodity,a.bulk=row.commodity,row.bulk
            end
        end
        -- Staging never mutates the source records or live point arrays.
        for _,r in ipairs(original)do
            local full=fullScan(r)
            local overLimit=full and not detailed[r]
            local aged=not full and not r.meta.daily and r.meta.status~="Running" and stamp(r)<job.detailCutoff
            if overLimit or aged then
                if r.meta.historyRolled then
                    if overLimit or not protected[r] then removed[r]=true;changed=true end
                else
                    local eligible=true
                    if not overLimit then
                        for i=1,A.ArchiveCount(r,"market")do
                            local row=A.ArchiveRow(r,"market",i)
                            if (row.seen or stamp(r))>=job.detailCutoff then eligible=false;break end
                            coroutine.yield()
                        end
                    end
                    if eligible then
                        for i=1,A.ArchiveCount(r,"market")do
                            local row=A.ArchiveRow(r,"market",i);local at=row.seen or stamp(r)
                            if at>=job.cutoff then add(row,at,r.interface,r.meta.complete,r.meta.fullMarket,
                                not row.seen or row.seen>=(r.meta.startedAt or stamp(r)),stamp(r),r.id,false,r.meta.method=="summary") end
                            coroutine.yield()
                        end
                        folded[r]=true;removed[r]=overLimit or not protected[r];changed=true
                    end
                end
            end
            coroutine.yield()
        end
        local history=db.history and db.history[scope]
        local state=db.features and db.features[scope]
        local historyInterface=db.historyInterfaces and db.historyInterfaces[scope] or state and state.interface
            or scope==A.Market.scope and select(4,GetBuildInfo())
        for _,h in pairs(history or {})do
            local points,kept=h.points or {},{}
            local foldedAny=false
            for i,p in ipairs(points)do
                if historyInterface and not p.dailyRolled and p.at>=job.cutoff and p.at<job.detailCutoff then
                    local row={key=h.key,name=h.name,link=h.link,checked=(p.basis or "unit")=="unit",
                        price=p.price,quantity=p.quantity,commodity=p.commodity}
                    if not row.checked then row.browsePrice=p.price;row.price=nil end
                    add(row,p.at,historyInterface,nil,false,false,p.at,i,true)
                    foldedAny,changed=true,true
                    if i==#points then local last=copy(p);last.dailyRolled=true;kept[#kept+1]=last end
                elseif p.dailyRolled and i<#points then foldedAny,changed=true,true
                else kept[#kept+1]=p end
                coroutine.yield()
            end
            if foldedAny then liveChanges[#liveChanges+1]={h=h,points=kept} end
        end
        if changed then
            for _,r in ipairs(original)do
                if r.meta.daily and (not r.meta.day or groups[r.interface..":"..r.meta.day]) then
                    removed[r]=true
                    for i=1,A.ArchiveCount(r,"market")do
                        local row=A.ArchiveRow(r,"market",i)
                        if row.seen>=job.cutoff then add(row,row.seen,r.interface,nil,false,false) end
                        coroutine.yield()
                    end
                end
            end
            local scans,nextID={},archive.nextID or 1
            local redirect=false
            for _,r in ipairs(original)do
                if not removed[r] then scans[#scans+1]=r
                elseif saved and saved.schema==2 and saved.archiveID==r.id then redirect=true end
            end
            local created={}
            for _,g in pairs(groups)do
                local rows,last,locator={},g.day,nil
                for _,row in pairs(g.rows)do
                    rows[#rows+1]=row;last=math.max(last,row.seen)
                    locator=A.AppendHistoryLocator(locator,row.key)
                    coroutine.yield()
                end
                local r={id=nextID,ownerScope=scope,interface=g.interface,
                    meta={daily=true,day=g.day,completedAt=last,startedAt=g.day,status="Complete",complete=true,fullMarket=false,method="daily"},
                    market=rows,offers={},prices={}}
                if #rows>8 then A.PublishHistoryLocator(r,locator) end
                nextID=nextID+1;scans[#scans+1]=r;created[#created+1]=r
                coroutine.yield()
            end
            table.sort(scans,function(a,b)return stamp(a)<stamp(b) or stamp(a)==stamp(b) and a.id<b.id end)
            -- The caller checks revisions before every resume, including commit.
            coroutine.yield()
            for r in pairs(folded)do if not removed[r] then r.meta.historyRolled=true end end
            for _,change in ipairs(liveChanges)do change.h.points=change.points end
            archive.scans,archive.nextID=scans,nextID
            if redirect then db.scans[scope]={schema=2,sharedMarket=true,interface=saved.interface} end
            A.archiveRevision=(A.archiveRevision or 0)+1
            A.historyRevision=(A.historyRevision or 0)+1
            job.archiveRevision,job.historyRevision=A.archiveRevision,A.historyRevision
            A.archiveIndex,A.sharedArchive,A.priceStatsCache=nil,nil,{}
            for _,r in ipairs(created)do A.QueueStorage(r) end
            A.RequestStorageCleanup()
        end
        coroutine.yield()
    end
end
function A.HistoryRetentionWork(budget)
    local j=A.retentionJob
    if j and (j.db~=A.db or j.archiveRevision~=A.archiveRevision or j.historyRevision~=A.historyRevision) then
        A.retentionJob=nil;A.retentionNeeded=true;return
    end
    if not j then
        if not A.retentionNeeded or A.Scanner:Busy() or A.Market:Busy() then return end
        j={db=A.db,archiveRevision=A.archiveRevision,historyRevision=A.historyRevision,
            detailCutoff=math.floor((time()-7*DAY)/DAY)*DAY,cutoff=time()-A.HISTORY_SECONDS}
        j.thread=coroutine.create(function()migrate(j)end);A.retentionJob=j;A.retentionNeeded=nil
    end
    while budget()do
        A.backgroundWorked=true
        local ok,err=coroutine.resume(j.thread)
        if not ok then A.retentionJob=nil;error(err,0) end
        if coroutine.status(j.thread)=="dead" then A.retentionJob=nil;return end
    end
end
-- A daily chart point is never an executable/current quote.
function A.DailyHistoryPoint(row,record,includePartial)
    local sum,n=row.dailySum,row.dailyCount
    if includePartial==false then sum,n=row.dailyCompleteSum,row.dailyCompleteCount end
    return {at=row.seen,price=n>0 and sum/n or nil,basis=row.checked and "unit" or "starting",
        quantity=row.dailyStockCount>0 and row.dailyStockSum/row.dailyStockCount or nil,
        daily=true,day=row.dailyDay,samples=n,observations=row.dailyObservations,
        baselinePrice=row.dailyCompleteCount>0 and row.dailyCompleteSum/row.dailyCompleteCount or nil,
        baselineSamples=row.dailyCompleteCount,stockSamples=row.dailyStockCount,
        complete=includePartial==false or row.dailyCompleteCount==row.dailyCount,fullMarket=row.dailyStockCount>0,
        source="Daily average",ownerScope=record.ownerScope,interface=record.interface}
end
