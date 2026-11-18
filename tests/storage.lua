local T=...
local A,M,test,eq,check=T.A,T.M,T.test,T.eq,T.check
local function serial(v)
    if type(v)=='string' then return string.format('%q',v)end
    if type(v)=='number' then return string.format('%.17g',v)end
    if type(v)~='table' then return tostring(v)end
    local parts={};for k,x in pairs(v)do parts[#parts+1]='['..serial(k)..']='..serial(x)..',' end
    return '{'..table.concat(parts)..'}'
end
local function reset()
    T.reset();M.history={};A.db.history={[M.scope]=M.history}
end
local function record(id,stamp,rows)
    return {id=id,interface=16001,meta={status='Complete',complete=true,fullMarket=true,startedAt=stamp or time(),completedAt=stamp or time()},
        market=rows or {{key=T.key(101),name='Shared armor',link='item:101',quantity=2,price=123,checked=true}},offers={},prices={}}
end
local function archive(scans,scope)
    scope=scope or M.scope;A.db.scanArchive[scope]={schema=1,migrated=true,nextID=100,scans=scans}
    A.archiveRevision=A.archiveRevision+1
end
local function drain()
    for _=1,100000 do
        A.StorageWork(A.WorkBudget(40,100))
        if not A.storageJob and #(A.storageQueue or {})==0 and not A.storageCleanupNeeded then return end
    end
    error('Storage failed to settle')
end
local function roundtrip()
    A.db=assert(loadstring('return '..serial(A.db)))();ForeverDisenchantDB=A.db
    A.storageJob,A.storageQueue,A.storageQueued,A.storagePoolState,A.storageCleanupNeeded=nil,nil,nil,nil,nil
    A.recoveredArchives,A.archiveIndex=nil,nil
    M.history=A.db.history[M.scope] or {};A.RequestStorageCleanup()
end
local function decoded(r,section)
    local rows={};for i=1,A.ArchiveCount(r,section or 'market')do rows[i]=A.ArchiveRow(r,section or 'market',i)end
    return A.StorageIdentity(rows)
end
local function count(t)local n=0;for _ in pairs(t)do n=n+1 end;return n end

test('shared scan storage preserves typed scalars sparse fields variants and arbitrary metadata after full DB reload',function()
    reset();local suffix=T.key(101);suffix.itemSuffix=7
    local rows={{key=T.key(101),name='Armor; @2 " \\ \n |cffaabbcc\195\169',price=0,quantity=0,checked=false,
        custom={nested={a=false,b=';'},fraction=1/3,big=9007199254740991},fraction=-1/7},
        {key=suffix,price=9007199254740991,checked=true,extra='loadstring("error()")'},{},
        {key=T.key(102),price=-0.00000000001,quantity=2,lateField='last'}}
    local r=record(1,nil,rows);r.offers={{item=T.armor(101),key=T.key(101),buyout=0,owned=false,quantity=1,auctionID=998}}
    archive({r});local before,offers,meta=decoded(r),decoded(r,'offers'),A.StorageIdentity(r.meta)
    A.QueueStorage(r);drain();eq(r.packed.schema,3);check(type(r.packed.market.blocks[1])=='string')
    roundtrip();r=A.db.scanArchive[M.scope].scans[1];drain()
    eq(decoded(r),before);eq(decoded(r,'offers'),offers);eq(A.StorageIdentity(r.meta),meta);eq(#T.calls(),0)
end)

test('legacy per-scan pool migrates losslessly alongside raw and current records and shares exact metadata',function()
    reset();local a=record(1);a.market=nil
    a.packed={schema=1,values={T.key(101),'Shared armor','item:101'},market={columns={'key','name','link','quantity','price','checked'},rows={{1,2,3,2,123,true}}},offers={columns={},rows={}}}
    local b,c=record(2),record(3);c.market[1].key.itemSuffix=8
    archive({a,b,c});local old=decoded(a)
    for _,r in ipairs({a,b,c})do A.QueueStorage(r)end;drain()
    eq(decoded(a),old);eq(decoded(b),old);check(decoded(c)~=old)
    eq(count(A.db.archivePool.values),4)
    local saved=A.StorageIdentity(A.db.archivePool);A.QueueStorage(a);drain();eq(A.StorageIdentity(A.db.archivePool),saved)
    roundtrip();drain();eq(decoded(A.db.scanArchive[M.scope].scans[1]),old)
end)

test('reload during migration preserves old source and resumes with unused staged metadata reclaimed',function()
    reset();local rows={};for i=1,350 do rows[i]={key=T.key(1000+i),name='Name '..i,price=i,seen=time()}end
    local r=record(1,nil,rows);archive({r});local before=decoded(r)
    A.QueueStorage(r);A.StorageWork(A.WorkBudget(7,100));check(A.storageJob);check(not r.packed);check(next(A.db.archivePool.values))
    roundtrip();r=A.db.scanArchive[M.scope].scans[1];eq(decoded(r),before);drain();eq(count(A.db.archivePool.values),0)
    A.InitScanArchive();drain();eq(r.packed.schema,3);roundtrip();drain();eq(decoded(A.db.scanArchive[M.scope].scans[1]),before)
end)

test('90-day pruning retains boundary scans and shared metadata across every character scope',function()
    reset();local cutoff=time()-A.HISTORY_SECONDS
    local old,edge,new=record(1,cutoff-1),record(2,cutoff),record(3,time())
    old.market[2]={key=T.key(999),name='Expired only',price=300}
    local alt=M.scope..'-alt';archive({old,edge});archive({new},alt)
    local edgeBefore,newBefore=decoded(edge),decoded(new)
    for _,r in ipairs({old,edge,new})do A.QueueStorage(r)end;drain();eq(count(A.db.archivePool.values),5)
    A.PrunePriceHistory(true);drain();eq(#A.db.scanArchive[M.scope].scans,1);eq(A.db.scanArchive[M.scope].scans[1],edge)
    eq(decoded(edge),edgeBefore);eq(decoded(new),newBefore);eq(count(A.db.archivePool.values),3)
    roundtrip();drain();eq(decoded(A.db.scanArchive[M.scope].scans[1]),edgeBefore);eq(decoded(A.db.scanArchive[alt].scans[1]),newBefore)
    eq(A.HISTORY_SECONDS,90*86400);eq(#T.calls(),0)
end)

test('pool sweep interrupted by a new scan rebuilds its intern map and preserves new references',function()
    reset();local old=record(1);archive({old});A.QueueStorage(old);drain()
    archive({});A.RequestStorageCleanup()
    for _=1,100 do
        A.StorageWork(A.WorkBudget(1,100))
        if A.storageJob and A.storageJob.phase=='sweep' and A.storageJob.cursor then break end
    end
    check(A.storageJob and A.storageJob.phase=='sweep');local fresh=record(2);local before=decoded(fresh)
    archive({fresh});A.QueueStorage(fresh);drain();roundtrip();drain()
    eq(decoded(A.db.scanArchive[M.scope].scans[1]),before);eq(count(A.db.archivePool.values),3)
end)

test('pool cleanup restarts if scans expire during marking and does not keep orphan metadata',function()
    reset();local a,b=record(1),record(2);b.market[1].name='Different name';archive({a,b})
    A.QueueStorage(a);A.QueueStorage(b);drain();A.RequestStorageCleanup();A.StorageWork(A.WorkBudget(2,100))
    check(A.storageJob and A.storageJob.phase=='mark')
    a.meta.completedAt=time()-A.HISTORY_SECONDS-1;A.PrunePriceHistory(true);drain()
    eq(decoded(b),A.StorageIdentity({{key=T.key(101),name='Different name',link='item:101',quantity=2,price=123,checked=true}}))
    eq(count(A.db.archivePool.values),3)
end)

test('storage verification failure retains the complete original scan and cleans staged entries',function()
    reset();local r=record(1);archive({r});local before=decoded(r);A.QueueStorage(r)
    local reader=A.ArchiveRow
    A.ArchiveRow=function(record,section,index)
        local row=reader(record,section,index)
        if row and record~=r and record.packed and record.packed.schema==2 then row.price=999 end
        return row
    end
    A.StorageWork(A.WorkBudget(10,100));A.ArchiveRow=reader;drain()
    check(not r.packed);eq(decoded(r),before);eq(count(A.db.archivePool.values),0)
end)

test('migration indexing and pool cleanup obey work budgets and old databases cannot commit to a replacement',function()
    reset();local r=record(1);archive({r});A.db.archivePool={schema=1,nextID=1001,values={}}
    for i=1,1000 do A.db.archivePool.values[i]='Unused '..i end
    A.QueueStorage(r);A.StorageWork(A.WorkBudget(5,100));check(A.storageJob);check(not r.packed);check(not A.storagePoolState.ready)
    local old=A.db;A.db={scanArchive={}};A.StorageWork(A.WorkBudget(100,100));check(not A.storageJob);check(not A.db.archivePool);check(not r.packed)
    A.db=old;A.QueueStorage(r);drain();eq(count(A.db.archivePool.values),3)
    A.RequestStorageCleanup();A.StorageWork(A.WorkBudget(1,100));check(A.storageJob);drain()
end)

test('running scans remain raw and recovered interrupted scans can be compacted without becoming complete',function()
    reset();local rows={};for i=1,300 do rows[i]={key=T.key(i),price=i}end
    local r=record(1,nil,rows);r.meta.status='Running';r.meta.complete=false;archive({r})
    A.QueueStorage(r);drain();check(not r.packed)
    A.InitScanArchive();drain();eq(r.meta.status,'Interrupted');eq(r.meta.complete,false);eq(r.packed.schema,3);eq(A.ArchiveCount(r,'market'),300)
end)

test('reload between committed and pending scans retains shared references and finishes mixed-format migration',function()
    reset();local a,b=record(1),record(2);archive({a,b});local beforeA,beforeB=decoded(a),decoded(b)
    A.QueueStorage(a);A.QueueStorage(b)
    for _=1,100 do A.StorageWork(A.WorkBudget(1,100));if a.packed then break end end
    check(a.packed and not b.packed);check(#A.storageQueue==1)
    roundtrip();local scans=A.db.scanArchive[M.scope].scans;drain()
    eq(decoded(scans[1]),beforeA);eq(decoded(scans[2]),beforeB);eq(count(A.db.archivePool.values),3)
    A.QueueStorage(scans[2]);drain();roundtrip();drain()
    scans=A.db.scanArchive[M.scope].scans;eq(decoded(scans[1]),beforeA);eq(decoded(scans[2]),beforeB)
    eq(count(A.db.archivePool.values),3)
end)

test('all 90 days of exact prices and missing-price observations survive compaction and reload without downsampling',function()
    reset();local scans={}
    for day=0,90 do
        local stamp=time()-day*86400
        scans[#scans+1]=record(day+1,stamp,{{key=T.key(101),name='Daily armor',price=day%10~=0 and day*123 or nil,
            quantity=day+1,checked=true,seen=stamp}})
    end
    archive(scans);local function history()
        for _=1,1000 do if not A.HistoryPending()then break end;A.HistoryWork(A.WorkBudget(100,100))end
        local rows=A.PriceHistory(T.key(101),A.HISTORY_SECONDS,'unit',true);eq(#rows,91);return A.StorageIdentity(rows)
    end
    local before=history()
    for _,r in ipairs(scans)do A.QueueStorage(r)end;drain();roundtrip();drain();eq(history(),before)
    eq(#A.db.scanArchive[M.scope].scans,91);eq(#T.calls(),0)
end)
reset()

test("block compression failure keeps the original snapshot and can be retried",function()
    reset();local rows={};for i=1,100 do rows[i]={key=T.key(101),price=123,quantity=i}end
    local r=record(1,nil,rows);archive({r});local before=decoded(r)
    local compressor=A.Deflate.CompressZlib
    A.Deflate.CompressZlib=function()error("simulated compressor failure")end
    A.QueueStorage(r);drain();A.Deflate.CompressZlib=compressor
    check(not r.packed);eq(decoded(r),before)
    A.QueueStorage(r);drain();eq(r.packed.schema,3);eq(decoded(r),before)
end)
