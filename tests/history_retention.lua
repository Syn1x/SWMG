local T=...
local A,M,test,eq,check=T.A,T.M,T.test,T.eq,T.check
local DAY=86400
local function day(n)return math.floor(time()/DAY)*DAY-n*DAY end
local function record(id,at,price,quantity,key)
    return {id=id,ownerScope=M.scope,interface=16001,meta={startedAt=at,completedAt=at,status="Complete",complete=true,fullMarket=true},
        market={{key=key or T.key(101),name="Test armor",price=price,quantity=quantity,checked=true,seen=at}},offers={},prices={}}
end
local function reset(scans)
    T.reset();M.history={};A.db.history={[M.scope]=M.history};A.db.historyInterfaces={[M.scope]=16001}
    A.db.scanArchive={[M.scope]={schema=1,migrated=true,nextID=1000,scans=scans or {}}}
    A.archiveIndex,A.lastHistoryPrune,A.retentionJob,A.retentionNeeded=nil,time(),nil,nil
    A.archiveRevision=A.archiveRevision+1
end
local function drain()
    for _=1,10000 do
        A.HistoryRetentionWork(A.WorkBudget(25,100))
        if not A.retentionJob and not A.retentionNeeded then return end
    end
    error("Retention did not settle")
end
local function index()
    for _=1,10000 do if not A.HistoryPending()then return end;A.HistoryWork(A.WorkBudget(100,100))end
    error("History did not settle")
end
local function history(key,basis,partial)index();return A.PriceHistory(key or T.key(101),90*DAY,basis or "unit",partial)end
local function migrate()A.RequestHistoryRetention();drain();index()end
local function reload()
    A.db=A.DecodeSavedData(A.EncodeSavedData(A.db));M.history=A.db.history[M.scope]
    A.archiveIndex,A.recoveredArchives,A.storageJob,A.storageQueue,A.storageQueued=nil,nil,nil,nil,nil
    A.retentionJob,A.retentionNeeded=nil,nil;A.sharedArchive,A.liveHistorySourceCache=nil,nil
    A.archiveRevision=A.archiveRevision+1;index()
end

test("daily retention averages older observations and keeps seven days detailed plus 90-day boundary",function()
    local scans={record(1,time()-90*DAY+100,90,1),record(2,day(10)+100,100,4),record(3,day(10)+200,200,10),
        record(4,day(7)+1,300,2),record(5,time(),400,3)}
    reset(scans);migrate()
    local points=history();eq(#points,4);eq(points[2].price,150);eq(points[2].samples,2);eq(points[2].quantity,7)
    eq(points[1].price,90);check(points[2].daily and not points[3].daily and not points[4].daily)
    eq(A.HistorySummary(T.key(101)).latestUnit.price,400);eq(A.LatestMarketRecord(),scans[5]);eq(#T.calls(),0)
    local original=A.StorageIdentity(points);reload();eq(A.StorageIdentity(history()),original)
end)

test("old latest catalogue remains offline while daily averages never replace actual unit quotes",function()
    local a,b=record(1,day(12)+1,100,8),record(2,day(12)+2,300,4)
    reset({a,b});A.db.scans={[M.scope]={schema=2,archiveID=2,interface=16001}}
    migrate();local p=history();eq(#p,1);eq(p[1].price,200)
    eq(A.LatestMarketRecord(),b);check(b.meta.historyRolled);eq(A.HistorySummary(T.key(101)).latestUnit.price,300)
    eq(A.PriceStats(T.key(101)).price,300);eq(A.PriceStats(T.key(101)).quantity,4);eq(A.PriceStats(T.key(101)).at,b.meta.completedAt)
    check(A.LoadScan());eq(A.marketSnapshot[1].price,300);eq(#T.calls(),0)
    migrate();eq(#history(),1);eq(history()[1].samples,2)
end)

test("sold-out last observation is preserved independently of positive daily averages and last sold price",function()
    local a,b=record(1,day(9)+10,120,3),record(2,day(9)+20,nil,0)
    reset({a,b});migrate();local h=A.HistorySummary(T.key(101))
    eq(h.latestUnit.price,nil);eq(h.latestUnit.quantity,0);eq(h.unit.price,120)
    eq(history()[1].price,120);eq(history()[1].observations,2);eq(A.PriceStats(T.key(101)).price,nil)
    reload();eq(A.HistorySummary(T.key(101)).latestUnit.quantity,0)
end)

test("daily starting asks variants and partial scans stay separate from unit prices",function()
    local variant=T.key(101);variant.itemSuffix=8
    local a,b,c,d=record(1,day(15)+10,100,1),record(2,day(15)+20,900,1),record(3,day(15)+30,700,1),record(4,day(15)+40,80,1,variant)
    b.meta.complete=false;b.meta.status="Partial";c.market[1].checked=false;c.market[1].browsePrice=700;c.market[1].price=nil
    reset({a,b,c,d});migrate()
    eq(history()[1].price,500);eq(history(nil,"unit",false)[1].price,100)
    eq(history(nil,"starting")[1].price,700);eq(history(variant)[1].price,80)
    eq(A.HistorySummary(T.key(101)).latestUnit.price,900);eq(A.HistorySummary(variant).latestUnit.price,80)
end)

test("live-only history keeps latest actual point and rolls older points exactly once",function()
    reset();A.db.scanArchive={}
    local k=T.key(101);M.history[A.Key(k)]={key=k,name="Live",points={{at=day(10)+1,price=100,quantity=5},{at=day(10)+2,price=200,quantity=3}}}
    migrate();eq(#history(),1);eq(history()[1].samples,2);eq(history()[1].price,150)
    local points=M.history[A.Key(k)].points;eq(#points,1);check(points[1].dailyRolled);eq(points[1].price,200)
    migrate();eq(history()[1].samples,2);reload();eq(A.HistorySummary(k).latestUnit.price,200)
end)

test("incremental daily merges weight sample counts and keep new actual quotes",function()
    reset({record(1,day(11)+1,100,1),record(2,day(11)+2,300,1)});migrate()
    local archive=A.db.scanArchive[M.scope];archive.scans[#archive.scans+1]=record(1100,day(11)+3,800,1)
    archive.nextID=1200;A.archiveRevision=A.archiveRevision+1;migrate()
    eq(#history(),1);eq(history()[1].price,400);eq(history()[1].samples,3)
    eq(A.HistorySummary(T.key(101)).latestUnit.price,800)
end)

test("interrupted or invalidated daily migration retains originals and restarts safely",function()
    local a,b=record(1,day(11),100,2),record(2,day(11)+1,200,2)
    reset({a,b});local archive=A.db.scanArchive[M.scope];local before=A.StorageIdentity(archive)
    A.RequestHistoryRetention();A.HistoryRetentionWork(A.WorkBudget(3,100))
    check(A.retentionJob);eq(A.StorageIdentity(archive),before)
    A.historyRevision=A.historyRevision+1;A.HistoryRetentionWork(A.WorkBudget(100,100))
    check(not A.retentionJob);eq(A.StorageIdentity(archive),before)
    drain();index();eq(#history(),1);eq(history()[1].samples,2)
end)

test("daily averages share market history without mixing other realms or interfaces",function()
    reset({record(1,day(20)+1,100,1)})
    local alt=M.scope:gsub("[^/]+$","alt")
    local r=record(2,day(20)+2,300,1);r.ownerScope=alt
    A.db.scanArchive[alt]={schema=1,migrated=true,nextID=10,scans={r}}
    local other=record(3,day(20)+3,9999,1);other.interface=999
    A.db.scanArchive[M.scope].scans[2]=other
    migrate();eq(#history(),1);eq(history()[1].price,200);eq(history()[1].samples,2)
end)

test("daily stock average preserves scan weighting and ignores partial catalogue quantities",function()
    local a,b,c=record(1,day(20)+1,100,2),record(2,day(20)+2,200,10),record(3,day(20)+3,900,1000)
    c.meta.complete=false;c.meta.status="Partial"
    reset({a,b,c});migrate();A.MarketInsights(T.key(101),90)
    for _=1,1000 do A.MarketInsightsWork(A.WorkBudget(100,100),true);if not A.insightJob then break end end
    local report,pending=A.MarketInsights(T.key(101),90);check(not pending);eq(report.samples,2);eq(report.average,6)
end)

test("retention does not fold recent row timestamps or running scans",function()
    local a=record(1,day(12),100,1);a.market[1].seen=time()
    local b=record(2,day(12),200,1);b.meta.status="Running"
    reset({a,b});migrate();check(not a.meta.historyRolled and not b.meta.historyRolled);eq(#A.db.scanArchive[M.scope].scans,2)
end)
T.reset()

test("daily merge keeps newer actual quotes when two scans share an observation timestamp",function()
    reset({record(1,day(11)+1,100,1)});migrate()
    local archive=A.db.scanArchive[M.scope]
    local fresh=record(1100,day(11)+1,200,2);fresh.meta.completedAt=day(11)+10
    archive.scans[#archive.scans+1]=fresh;archive.nextID=1200;A.archiveRevision=A.archiveRevision+1
    migrate();eq(history()[1].price,150);eq(A.HistorySummary(T.key(101)).latestUnit.price,200)
    eq(A.HistorySummary(T.key(101)).unit.price,200)
end)
T.reset()

test("partial daily samples cannot contaminate the complete-price baseline",function()
    local a,b=record(1,day(10)+1,100,2),record(2,day(10)+2,900,3)
    b.meta.complete=false;b.meta.status="Partial"
    reset({a,b});migrate();local stats=A.PriceStats(T.key(101))
    eq(stats.median30,100);eq(stats.observations,1);eq(stats.price,900);check(stats.partial)
end)
T.reset()

test("zero-price final observation keeps earlier positive quote at the same timestamp",function()
    local at=day(10)+1
    reset({record(1,at,100,3),record(2,at,0,0)});migrate()
    local h=A.HistorySummary(T.key(101));eq(h.latestUnit.price,0);eq(h.latestUnit.quantity,0)
    eq(h.unit.price,100);eq(h.unit.quantity,3)
end)
T.reset()

test("indexed statistics weight daily observations across characters identically to chart history",function()
    reset({record(1,day(10)+1,100,1),record(2,day(10)+2,100,1),record(3,day(10)+3,100,1)})
    local alt=M.scope:gsub("[^/]+$","alt");local other=record(1,day(10)+4,900,1);other.ownerScope=alt
    A.db.scanArchive[alt]={schema=1,migrated=true,nextID=100,scans={other}}
    migrate();local stats=A.PriceStats(T.key(101));eq(stats.median30,300);eq(stats.observations,4)
    eq(history()[1].baselinePrice,stats.median30)
end)
T.reset()
