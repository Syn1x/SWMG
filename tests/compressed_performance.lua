local T=...
local A,M,test,eq,check=T.A,T.M,T.test,T.eq,T.check
local function reset()
    T.reset();M.history={};A.db.history={[M.scope]=M.history};A.retentionJob,A.retentionNeeded=nil,nil
end
local function compressed(id,at,price,checked)
    local r={id=id,interface=16001,meta={status="Complete",complete=true,fullMarket=true,startedAt=at,completedAt=at},
        market={},offers={},prices={}}
    for i=1,130 do
        r.market[i]={key=T.key(i),name="Item "..i,price=checked and price or nil,browsePrice=not checked and price or nil,
            checked=checked,quantity=10,seen=at}
    end
    return r
end
local function prepare(records)
    A.db.scanArchive[M.scope]={schema=1,migrated=true,nextID=100,scans=records};A.lastHistoryPrune=time()
    A.archiveRevision=A.archiveRevision+1;A.archiveIndex=nil
    for _,r in ipairs(records)do A.QueueStorage(r)end
    for _=1,10000 do
        A.StorageWork(A.WorkBudget(100,100))
        if not A.storageJob and #(A.storageQueue or {})==0 and not A.storageCleanupNeeded then break end
    end
    for _=1,10000 do if not A.HistoryPending()then break end;A.HistoryWork(A.WorkBudget(200,100))end
    check(not A.HistoryPending())
end
local function withoutReads(fn)
    local reader=A.ArchiveRow
    A.ArchiveRow=function()error("Unexpected historical row read in a prepared price lookup")end
    local ok,err=pcall(fn);A.ArchiveRow=reader;check(ok,err)
end

test("prepared price statistics read no compressed rows even after a cache invalidation",function()
    reset();prepare({compressed(1,time()-1000,100,true),compressed(2,time()-900,300,true),compressed(3,time()-800,900,false)})
    local saved=A.StorageIdentity(A.db)
    withoutReads(function()
        for i=1,130 do
            local stats=A.PriceStats(T.key(i));eq(stats.price,300);eq(stats.median30,200);eq(stats.observations,2)
        end
        A.priceStatsCache=nil
        eq(A.PriceStats(T.key(1)).median30,200)
    end)
    eq(#T.calls(),0);eq(A.StorageIdentity(A.db),saved)
end)

test("catalogue-only unit charts and recipe estimates skip compressed starting-price rows",function()
    reset();prepare({compressed(1,time()-1000,100,false),compressed(2,time()-900,300,false)})
    withoutReads(function()
        local points,pending=A.PriceHistory(T.key(1),nil,"unit",true);eq(#points,0);check(not pending)
        eq(A.PriceStats(T.key(1)).observations,0)
    end)
    eq(#A.PriceHistory(T.key(1),nil,"starting",true),2)
end)

test("statistics cache survives minute changes while age and real expiry boundaries remain correct",function()
    reset();prepare({compressed(1,time()-100,200,true)})
    local first=A.PriceStats(T.key(1));local age=first.age
    T.advance(61)
    withoutReads(function()local next=A.PriceStats(T.key(1));eq(next,first);eq(next.age,age+61)end)
    T.advance(86400)
    local stale=A.PriceStats(T.key(1));check(stale~=first and stale.stale)
end)

test("immutable compressed blocks survive archive revisions and do not mix metadata mappings",function()
    reset();prepare({compressed(1,time()-1000,100,true)})
    local r=A.db.scanArchive[M.scope].scans[1]
    eq(A.ArchiveRow(r,"market",1).price,100)
    local inflate=A.Deflate.DecompressZlib;local count=0
    A.Deflate.DecompressZlib=function(...)count=count+1;return inflate(...)end
    A.archiveRevision=A.archiveRevision+1
    eq(A.ArchiveRow(r,"market",2).price,100);eq(count,0)
    A.Deflate.DecompressZlib=inflate
    local p=r.packed;local pool=A.db.archivePool.values;local replacement
    for id,value in pairs(pool)do if type(value)=="table" and value.itemID==2 then replacement=id;break end end
    check(replacement)
    local values={};for i,id in ipairs(p.values)do
        local value=pool[id];values[i]=type(value)=="table" and value.itemID==1 and replacement or id
    end
    local copy={packed={schema=3,values=values,market=p.market,offers=p.offers}}
    eq(A.ArchiveRow(copy,"market",1).key.itemID,2);eq(A.ArchiveRow(r,"market",1).key.itemID,1)
end)

test("live price refresh invalidates statistics without unpacking old scans",function()
    reset();prepare({compressed(1,time()-1000,100,true)})
    local first=A.PriceStats(T.key(1));eq(first.price,100)
    M.history[A.Key(T.key(1))]={key=T.key(1),points={{at=time(),price=250,quantity=3}}}
    A.historyRevision=A.historyRevision+1
    withoutReads(function()
        local stats=A.PriceStats(T.key(1));eq(stats.price,250);eq(stats.quantity,3);check(stats~=first);eq(stats.observations,2)
    end)
end)
T.reset()

test("decompressed block cache evicts old entries within its fixed block limit",function()
    reset();local records={}
    for i=1,130 do
        local raw=string.rep(i..";\n",64)
        local encoded="z"..A.Deflate:EncodeForPrint(A.Deflate:CompressZlib(raw,{level=1}))
        records[i]={packed={schema=3,values={},market={columns={"price"},count=64,blocks={encoded}}}}
    end
    local inflate=A.Deflate.DecompressZlib;local count=0
    A.Deflate.DecompressZlib=function(...)count=count+1;return inflate(...)end
    for i,r in ipairs(records)do eq(A.ArchiveRow(r,"market",1).price,i)end
    local after=count
    eq(A.ArchiveRow(records[130],"market",1).price,130);eq(count,after)
    eq(A.ArchiveRow(records[1],"market",1).price,1);eq(count,after+1)
    A.Deflate.DecompressZlib=inflate
end)
T.reset()

test("short unit-price charts do not unpack checked rows outside the requested dates", function()
    reset()
    prepare({compressed(1,time()-14*86400,100,true), compressed(2,time()-5*86400,200,true)})
    local reader, reads = A.ArchiveRow, 0
    A.ArchiveRow = function(...) reads = reads + 1; return reader(...) end
    local ok, points = pcall(A.PriceHistory,T.key(1),7*86400,"unit",true)
    A.ArchiveRow = reader
    check(ok); eq(reads,1); eq(#points,1); eq(points[1].price,200)
end)
T.reset()
