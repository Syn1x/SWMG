local T=...
local A,M,test,eq,check=T.A,T.M,T.test,T.eq,T.check
local DAY=86400
local function day(n)return math.floor(time()/DAY)*DAY-n*DAY end
local function record(id,at,price,quantity,key)
    return {id=id,ownerScope=M.scope,interface=16001,meta={startedAt=at,completedAt=at,status="Complete",complete=true,fullMarket=true},
        market={{key=key or T.key(101),name="Test armor",price=price,quantity=quantity,checked=true,seen=at}},offers={},prices={}}
end
local function withNewerScans(scans,n)
    for i=1,n or 5 do scans[#scans+1]=record(700+i,time()-6+i,40,1,T.key(999)) end
    return scans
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

test("old page overlaps count once per scan before and after daily consolidation",function()
    local at=day(12)+30
    local a,b,c=record(1,at,100,4),record(2,at,100,4),record(3,at+60,400,10)
    for _,r in ipairs({a,b,c})do
        local v=r.market[1];v.checked=false;v.browsePrice=v.price;v.price=nil
        r.meta.method="summary"
    end
    a.market[2]={key=T.key(101),browsePrice=100,quantity=7,checked=false,seen=at}
    reset(withNewerScans({a,b,c}));A.ahOpen=false
    local raw=history(nil,"starting")
    eq(#raw,3);eq(raw[1].quantity,7);eq(#a.market,2)
    migrate();reload()
    local points=history(nil,"starting")
    eq(#points,1);eq(points[1].price,200);eq(points[1].quantity,7)
    eq(points[1].samples,3);eq(points[1].stockSamples,3)
    eq(A.LastAuctionPrice(T.key(101)).starting.price,400)
end)

test("90 days of offline prices survive daily rollup and two compact reloads without AH traffic",function()
    local scans={}
    for i=1,90 do scans[i]=record(i,time()-(90-i)*DAY,100+i,i) end
    reset(scans);A.ahOpen=false
    local calls=#T.calls()
    local key=T.key(10940);local points={}
    for i=1,12 do points[i]={at=time()-12+i,price=200+i,quantity=5,basis="unit",commodity=true,source="Live query"} end
    M.history[A.Key(key)]={key=key,name="Dust",points=points,price=212,seen=time(),quantity=5}
    migrate()
    for _=1,2 do
        reload()
        local series=history()
        eq(#series,90)
        for i=1,90 do eq(series[i].price,100+i) end
        eq(A.LastAuctionPrice(key).unit.price,212)
        eq(A.LastAuctionPrice(T.key(101)).unit.price,190)
        eq(#T.calls(),calls)
    end
end)
test("daily retention keeps five full scans and the oldest in-window day",function()
    local scans={record(1,time()-90*DAY+100,90,1),record(2,day(10)+100,100,4),record(3,day(10)+200,200,10),
        record(4,day(7)+1,300,2),record(5,time(),400,3)}
    reset(withNewerScans(scans,3));migrate()
    local points=history();eq(#points,4);eq(points[2].price,150);eq(points[2].samples,2);eq(points[2].quantity,7)
    eq(points[1].price,90);check(points[2].daily and not points[3].daily and not points[4].daily)
    eq(A.HistorySummary(T.key(101)).latestUnit.price,400);eq(A.LatestMarketRecord(),scans[5]);eq(#T.calls(),0)
    local original=A.StorageIdentity(points);reload();eq(A.StorageIdentity(history()),original)
end)

test("infrequent full scans stay detailed and preserve the exact offline catalogue",function()
    local a,b=record(1,day(12)+1,100,8),record(2,day(12)+2,300,4)
    reset({a,b});A.db.scans={[M.scope]={schema=2,archiveID=2,interface=16001}}
    migrate();local p=history();eq(#p,2);eq(p[1].price,100);eq(p[2].price,300)
    eq(A.LatestMarketRecord(),b);check(not b.meta.historyRolled);eq(A.HistorySummary(T.key(101)).latestUnit.price,300)
    eq(A.PriceStats(T.key(101)).price,300);eq(A.PriceStats(T.key(101)).quantity,4);eq(A.PriceStats(T.key(101)).at,b.meta.completedAt)
    check(A.LoadScan());eq(A.marketSnapshot[1].price,300);eq(#T.calls(),0)
    migrate();eq(#history(),2);check(not history()[1].daily)
end)

test("sold-out last observation is preserved independently of positive daily averages and last sold price",function()
    local a,b=record(1,day(9)+10,120,3),record(2,day(9)+20,nil,0)
    reset(withNewerScans({a,b}));migrate();local h=A.HistorySummary(T.key(101))
    eq(h.latestUnit.price,nil);eq(h.latestUnit.quantity,0);eq(h.unit.price,120)
    eq(history()[1].price,120);eq(history()[1].observations,2);eq(A.PriceStats(T.key(101)).price,nil)
    reload();eq(A.HistorySummary(T.key(101)).latestUnit.quantity,0)
end)

test("daily starting asks variants and partial scans stay separate from unit prices",function()
    local variant=T.key(101);variant.itemSuffix=8
    local a,b,c,d=record(1,day(15)+10,100,1),record(2,day(15)+20,900,1),record(3,day(15)+30,700,1),record(4,day(15)+40,80,1,variant)
    b.meta.complete=false;b.meta.status="Partial";c.market[1].checked=false;c.market[1].browsePrice=700;c.market[1].price=nil
    reset(withNewerScans({a,b,c,d}));migrate()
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
    reset(withNewerScans({record(1,day(11)+1,100,1),record(2,day(11)+2,300,1)}));migrate()
    local archive=A.db.scanArchive[M.scope];archive.scans[#archive.scans+1]=record(1100,day(11)+3,800,1)
    archive.nextID=1200;A.archiveRevision=A.archiveRevision+1;migrate()
    eq(#history(),1);eq(history()[1].price,400);eq(history()[1].samples,3)
    eq(A.HistorySummary(T.key(101)).latestUnit.price,800)
end)

test("interrupted or invalidated daily migration retains originals and restarts safely",function()
    local a,b=record(1,day(11),100,2),record(2,day(11)+1,200,2)
    reset(withNewerScans({a,b}));local archive=A.db.scanArchive[M.scope];local before=A.StorageIdentity(archive)
    A.RequestHistoryRetention();A.HistoryRetentionWork(A.WorkBudget(3,100))
    check(A.retentionJob);eq(A.StorageIdentity(archive),before)
    A.historyRevision=A.historyRevision+1;A.HistoryRetentionWork(A.WorkBudget(100,100))
    check(not A.retentionJob);eq(A.StorageIdentity(archive),before)
    drain();index();eq(#history(),1);eq(history()[1].samples,2)
end)

test("daily averages share market history without mixing other realms or interfaces",function()
    reset(withNewerScans({record(1,day(20)+1,100,1)}))
    local alt=M.scope:gsub("[^/]+$","alt")
    local r=record(2,day(20)+2,300,1);r.ownerScope=alt
    A.db.scanArchive[alt]={schema=1,migrated=true,nextID=10,scans={r}}
    local other=record(3,day(20)+3,9999,1);other.interface=999
    table.insert(A.db.scanArchive[M.scope].scans,2,other)
    migrate();eq(#history(),1);eq(history()[1].price,200);eq(history()[1].samples,2)
end)

test("daily stock average preserves scan weighting and ignores partial catalogue quantities",function()
    local a,b,c=record(1,day(20)+1,100,2),record(2,day(20)+2,200,10),record(3,day(20)+3,900,1000)
    c.meta.complete=false;c.meta.status="Partial"
    reset(withNewerScans({a,b,c}));migrate();A.MarketInsights(T.key(101),90)
    for _=1,1000 do A.MarketInsightsWork(A.WorkBudget(100,100),true);if not A.insightJob then break end end
    local report,pending=A.MarketInsights(T.key(101),90);check(not pending);eq(report.samples,2);eq(report.average,6)
end)

test("retention does not fold recent row timestamps or running scans",function()
    local a=record(1,day(12),100,1);a.meta.fullMarket=false;a.market[1].seen=time()
    local b=record(2,day(12),200,1);b.meta.status="Running"
    reset({a,b});migrate();check(not a.meta.historyRolled and not b.meta.historyRolled);eq(#A.db.scanArchive[M.scope].scans,2)
end)
T.reset()

test("daily merge keeps newer actual quotes when two scans share an observation timestamp",function()
    reset(withNewerScans({record(1,day(11)+1,100,1)}));migrate()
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
    reset(withNewerScans({a,b}));migrate();local stats=A.PriceStats(T.key(101))
    eq(stats.median30,100);eq(stats.observations,1);eq(stats.price,900);check(stats.partial)
end)
T.reset()

test("zero-price final observation keeps earlier positive quote at the same timestamp",function()
    local at=day(10)+1
    reset(withNewerScans({record(1,at,100,3),record(2,at,0,0)}));migrate()
    local h=A.HistorySummary(T.key(101));eq(h.latestUnit.price,0);eq(h.latestUnit.quantity,0)
    eq(h.unit.price,100);eq(h.unit.quantity,3)
end)
T.reset()

test("the sixth full scan folds its predecessor immediately and reuses untouched UTC days",function()
    local at=day(0)-7200
    local scans={record(1,at-DAY,50,1),record(2,at,100,2),record(3,at+1,300,6)}
    for id=4,7 do scans[#scans+1]=record(id,at+id,400+id,1) end
    reset(scans);migrate()
    local function daysAndRaw()
        local days,raw={},{}
        for _,r in ipairs(A.db.scanArchive[M.scope].scans)do
            if r.meta.daily then days[r.meta.day]=r else raw[#raw+1]=r.id end
        end
        return days,table.concat(raw,",")
    end
    local before,ids=daysAndRaw();eq(ids,"3,4,5,6,7")
    A.snapshot={archiveID=8,startedAt=at+8,completedAt=at+8,fullMarket=true,complete=true}
    A.marketSnapshot=record(8,at+8,408,1).market;A.offers={};A.prices={}
    A.retentionNeeded=nil;A.SaveScan();check(A.retentionNeeded);drain();index()
    local after,newIDs=daysAndRaw();eq(newIDs,"4,5,6,7,8")
    eq(after[day(2)],before[day(2)])
    local points=history();eq(#points,7);eq(points[2].samples,2);eq(points[2].price,200);eq(points[2].quantity,4)
    local digest=A.StorageIdentity(points);migrate();reload();eq(A.StorageIdentity(history()),digest)
    eq(#T.calls(),0)
end)

test("a daily rollup cannot supersede a newer retained scan at the same second",function()
    local scans={};local at=time()-60
    for i=1,8 do scans[i]=record(i,at,100*i,1) end
    scans[8].market[1].price=nil;scans[8].market[1].quantity=0
    reset(scans);migrate()
    local points=history();eq(#points,6);check(points[1].daily);eq(points[1].samples,3)
    eq(points[1].price,200);eq(points[6].price,nil)
    local h=A.HistorySummary(T.key(101))
    eq(h.unit.price,700);eq(h.latestUnit.quantity,0);eq(h.latestUnit.scanID,8)
end)

test("alts share five detailed scans while partials, running scans and other markets have separate retention",function()
    local at=time()-100
    local oldest=record(7,at,100,8)
    reset({oldest})
    local alt=M.scope:gsub("[^/]+$","ZZZ");local foreign="2/AnotherRealm/Alliance/Other"
    local otherBuild=record(1,at,530,1);otherBuild.interface=999
    local others={};for i=1,5 do others[i]=record(i,at+i,200+i,1);others[i].ownerScope=alt end
    local partial=record(11,at+50,999,1);partial.meta.status,partial.meta.complete="Partial",false
    local running=record(12,at+51,nil,0);running.meta.status="Running"
    local gear=record(10,at+49,650,1);gear.meta.fullMarket,gear.meta.gearSummary=false,true
    A.db.scanArchive[M.scope].scans={otherBuild,oldest,gear,partial,running}
    A.db.scanArchive[alt]={schema=1,migrated=true,nextID=100,scans=others}
    A.db.scanArchive[foreign]={schema=1,migrated=true,nextID=100,scans={record(7,at,540,1)}}
    A.db.scans={[M.scope]={schema=2,archiveID=7,interface=16001}}
    A.RequestHistoryRetention();drain()
    local found={}
    for _,r in ipairs(A.db.scanArchive[M.scope].scans)do found[r]=true end
    check(not found[oldest] and found[otherBuild] and found[partial] and found[running] and found[gear])
    eq(#A.db.scanArchive[alt].scans,5);eq(#A.db.scanArchive[foreign].scans,1)
    check(A.db.scans[M.scope].sharedMarket);A.PrunePriceHistory(true)
    check(A.LoadScan());eq(A.snapshot.ownerScope,alt);eq(A.marketSnapshot[1].price,205);eq(#T.calls(),0)
end)

test("indexed statistics weight daily observations across characters identically to chart history",function()
    reset(withNewerScans({record(1,day(10)+1,100,1),record(2,day(10)+2,100,1),record(3,day(10)+3,100,1)}))
    local alt=M.scope:gsub("[^/]+$","alt");local other=record(1,day(10)+4,900,1);other.ownerScope=alt
    A.db.scanArchive[alt]={schema=1,migrated=true,nextID=100,scans={other}}
    migrate();local stats=A.PriceStats(T.key(101));eq(stats.median30,300);eq(stats.observations,4)
    eq(history()[1].baselinePrice,stats.median30)
end)
T.reset()
