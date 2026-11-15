local T=...
local A,M,test,eq,check=T.A,T.M,T.test,T.eq,T.check
local function reset()
    T.reset();M.history={};A.db.history={[M.scope]=M.history};A.scanViewJob,A.scanViewCache,A.loadedScanCache=nil,nil,nil
    if A.suite then A.suite.scanQuery='' end
end
local function market(n)
    local rows={};for i=1,n do rows[i]={key=T.key(20000+i),name=string.format('Saved item %05d',n-i),price=i%99,
        quantity=1,checked=true,seen=time()}end;return rows
end
local function drain()
    for _=1,30000 do A.BackgroundTick()
        if not A.loadJob and not A.scanViewJob and not A.deJob and not A.HistoryPending() then return end
    end;error('Scan view did not finish')
end
test('returning to Scan cannot filter the whole large market in a UI refresh',function()
    reset();A.marketSnapshot=market(20000)
    local read,reads=A.CachedItemName,0
    A.CachedItemName=function(...)reads=reads+1;return read(...)end
    A.OpenSuite('Scan');A.CachedItemName=read
    check(reads<=256,'Scan UI synchronously inspected '..reads..' saved rows')
    drain();A.RefreshSuite();eq(#A.suite.data,20000);eq(A.suite.data[1].key.itemID,40000);eq(#T.calls(),0)
end)

test('Scan background filtering and sorting preserve search results and every selected order',function()
    reset();A.marketSnapshot=market(1200);A.OpenSuite('Scan');drain()
    for _,query in ipairs({'Saved item 00','20100','not found',''})do
        for _,field in ipairs({'name','price','quantity','coverage','seen'})do for _,descending in ipairs({false,true})do
            A.features.sorts.Scan={field=field,descending=descending};A.suite.scanQuery=query;A.RefreshSuite();drain();A.RefreshSuite()
            local expected=A.SortTableRows('Scan',A.FilterSnapshot(query,true));eq(#A.suite.data,#expected)
            for i,row in ipairs(expected)do eq(A.suite.data[i],row)end
        end end
    end
    eq(#T.calls(),0)
end)

test('metadata waves cannot restart Scan preparation and replacement searches do not publish stale results',function()
    reset();A.marketSnapshot=market(3000);A.OpenSuite('Scan');local first=A.scanViewJob;check(first)
    for _=1,40 do
        A.itemNameRevision=(A.itemNameRevision or 0)+1;A.RefreshSuite()
        eq(A.scanViewJob,first);A.ScanViewWork(A.WorkBudget(3,2));check(first.index<=121)
    end
    A.suite.scanQuery='20017';A.RefreshSuite();check(A.scanViewJob~=first);drain();A.RefreshSuite()
    eq(#A.suite.data,1);eq(A.suite.data[1].key.itemID,20017)
    local visible=A.suite.data;A.itemNameRevision=A.itemNameRevision+1;T.advance(1);A.RefreshSuite()
    eq(A.suite.data,visible);check(A.scanViewJob);drain();eq(#T.calls(),0)
end)

test('Scan tab return reuses its loaded catalogue and sorted view while explicit reload remains fresh',function()
    reset();local rows=market(3000)
    local record={id=1,ownerScope=M.scope,interface=16001,market=rows,offers={},prices={},
        meta={startedAt=time(),completedAt=time(),complete=true,status='Complete',fullMarket=true,method='summary'}}
    A.db.scanArchive[M.scope]={scans={record},nextID=2,migrated=true,schema=1};A.archiveRevision=A.archiveRevision+1
    A.OpenSuite('Scan');drain();A.RefreshSuite();drain();A.RefreshSuite()
    local loaded,sorted=A.marketSnapshot,A.suite.data;eq(#sorted,3000)
    A.OpenSuite('Disenchant');for _=1,10000 do A.BackgroundTick()end
    A.OpenSuite('Scan');check(not A.loadJob);eq(A.marketSnapshot,loaded);eq(A.suite.data,sorted)
    check(not A.scanViewJob);eq(#T.calls(),0)
    A.marketSnapshot[1].price=999999;A.UseLatestMarketScan(true);drain();A.RefreshSuite();drain()
    check(A.marketSnapshot~=loaded);eq(A.marketSnapshot[1].price,1);eq(A.ArchiveRow(record,'market',1).price,1)
end)

test('returning to a cached Scan search cancels an obsolete in-progress filter',function()
    reset();A.marketSnapshot=market(3000);A.OpenSuite('Scan');drain();A.RefreshSuite();local all=A.suite.data
    A.suite.scanQuery='20017';A.RefreshSuite();check(A.scanViewJob)
    A.suite.scanQuery='';A.RefreshSuite();check(not A.scanViewJob);eq(A.suite.data,all)
    for _=1,30 do A.BackgroundTick()end;A.RefreshSuite();eq(A.suite.data,all);eq(#T.calls(),0)
end)

test('late Scan names sort in the background without flashing preparing or resetting progress',function()
    reset();A.marketSnapshot=market(3000);A.OpenSuite('Scan');drain();A.RefreshSuite()
    local displayed=A.suite.data;local progress=A.suite.progress.text:GetText();local requests=#T.calls()
    for i=1,8 do
        A.itemNameRevision=A.itemNameRevision+1;T.advance(1);A.RefreshSuite()
        check(A.scanViewJob and A.scanViewJob.background);eq(A.suite.data,displayed)
        eq(A.suite.progress.text:GetText(),progress)
        check(not A.suite.count:GetText():find('Preparing',1,true));drain();A.RefreshSuite();displayed=A.suite.data
    end
    A.suite.scanQuery='does not exist';A.RefreshSuite()
    check(A.scanViewJob and not A.scanViewJob.background)
    drain();A.RefreshSuite();eq(#A.suite.data,0);eq(#T.calls(),requests)
end)
