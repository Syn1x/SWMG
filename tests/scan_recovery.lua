local T=...
local A,M,S,test,check,eq=T.A,T.M,T.A.Scanner,T.test,T.check,T.eq
local F=T.scan
local function reset()T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.Mailbox.job=nil end
local function callCount(name)local n=0;for _,c in ipairs(T.calls())do if c.name==name then n=n+1 end end;return n end
local function beginBulk()
    F.enableBulk();F.start({T.setupItem(10940,1,7,1),T.setupItem(10938,1,7,1),T.setupItem(101,2,4,10)},'bulk')
    F.bulk({F.bulkRow(10940,10,10000),F.bulkRow(10938,10,40000),F.bulkRow(101,1,1000)})
    T.tick();eq(S.run.waiting,'bulk_wait')
end
test('cold market catalogue goes directly to bulk without loading unrelated metadata',function()
    reset();F.enableBulk();local rows={}
    for i=1,6000 do rows[i]={itemKey=T.key(20000+i),totalQuantity=1,minPrice=100}end
    local loads,old=0,C_Item.RequestLoadItemDataByID
    C_Item.RequestLoadItemDataByID=function()loads=loads+1 end
    local ok,err=pcall(function()
        F.start(rows,'bulk');eq(S.run.phase,'bulk_wait');eq(S.run.skipped,0);eq(loads,0)
        T.tick();eq(callCount('bulk'),1);eq(callCount('search'),0);eq(loads,0);eq(#S.run.catalogue,6000)
    end)
    C_Item.RequestLoadItemDataByID=old;assert(ok,err)
end)
test('bulk DE valuation works without browse key metadata and has no false skipped catalogue rows',function()
    reset();beginBulk();F.info(101,nil);F.info(10940,nil);F.info(10938,nil)
    T.event('REPLICATE_ITEM_LIST_UPDATE');T.tick();check(not S:Busy());check(A.snapshot.complete)
    eq(A.snapshot.skipped,0);eq(#A.offers,1);eq(A.prices[10940].price,1000);eq(A.prices[10938].price,4000)
    eq(callCount('search'),0);eq(A.marketSnapshot[3].gear,true)
end)
test('bulk non-equipment unit asks do not depend on full item cache records',function()
    reset();F.enableBulk();F.start({{itemKey=T.key(2447),minPrice=50,totalQuantity=20}},'bulk')
    local herb=F.bulkRow(2447,20,1000);herb[1],herb[4]='Peacebloom',1;F.bulk({herb})
    T.tick();T.event('REPLICATE_ITEM_LIST_UPDATE');T.tick()
    check(A.snapshot.complete);eq(A.marketSnapshot[1].price,50);eq(A.marketSnapshot[1].name,'Peacebloom');eq(#A.offers,0)
end)
test('slow bulk responses get a visible wait and still finish after the old timeout',function()
    reset();beginBulk();T.tick(60);eq(S.run.phase,'bulk_wait')
    local _,text=S:Progress();check(text:find('60s / 90s',1,true))
    T.event('REPLICATE_ITEM_LIST_UPDATE');T.tick();check(A.snapshot.complete);eq(A.snapshot.method,'bulk')
end)
test('late bulk responses cannot replace catalogue fallback or trigger DE queries',function()
    reset();beginBulk();T.tick(91);eq(S.run.phase,'summary')
    T.event('REPLICATE_ITEM_LIST_UPDATE');eq(S.run.phase,'summary');T.tick();eq(A.snapshot.method,'summary');check(A.snapshot.complete);eq(callCount('search'),0)
    local saved=A.snapshot;T.event('REPLICATE_ITEM_LIST_UPDATE');eq(A.snapshot,saved);eq(#A.offers,0)
end)
test('stuck shared throttle stops with useful instructions and preserves the last completed scan',function()
    reset();T.archivePrice(500);local saved=A.db.scans[M.scope]
    S:Start();F.ready(false);T.tick();local _,message,unknown=S:Progress();check(unknown);check(message:find('Server throttle',1,true))
    T.tick(30);check(not S:Busy());check(not A.snapshot.complete);check(A.snapshot.reason:find('Close and reopen',1,true));eq(A.db.scans[M.scope],saved);eq(#T.calls(),0)
    F.ready(true)
end)
test('throttle readiness resumes a queued request without bypassing the server',function()
    reset();S:Start();F.ready(false);T.tick();T.tick(10);eq(#T.calls(),0)
    F.ready(true);T.tick();eq(callCount('browse'),1);check(not S.run.throttleSince)
end)
test('dropped searches retry once with backoff and then skip safely',function()
    reset();F.start({T.setupItem(101,2,4,10),T.setupItem(102,2,4,10)})
    T.tick();eq(callCount('search'),1);T.event('AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED');check(S.run.action);check(not S.run.waiting)
    T.tick(.5);eq(callCount('search'),1);F.ready(false);T.tick(2);eq(callCount('search'),1)
    F.ready(true);T.tick();eq(callCount('search'),2);T.event('AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED')
    eq(S.run.queueIndex,2);eq(S.run.skipped,1);eq(S.run.networkFailures,1)
end)
test('three consecutive unanswered searches stop rather than walking a huge dead queue',function()
    reset();local rows={};for i=1,20 do rows[i]=T.setupItem(100+i,2,4,10)end;F.start(rows)
    for i=1,3 do T.tick();T.tick(46)end
    check(not S:Busy());eq(callCount('search'),3);eq(A.snapshot.skipped,3);eq(A.snapshot.networkFailures,3)
    check(A.snapshot.reason:find('three consecutive',1,true));check(not A.snapshot.complete)
end)
test('browse failure retries once and a synchronous cached browse completion advances immediately',function()
    reset();S:Start();T.tick();T.event('AUCTION_HOUSE_BROWSE_FAILURE');T.tick(2);eq(callCount('browse'),2)
    T.event('AUCTION_HOUSE_BROWSE_FAILURE');check(not S:Busy());check(A.snapshot.reason:find('failed twice',1,true))
    reset();local old=C_AuctionHouse.RequestMoreBrowseResults
    C_AuctionHouse.RequestMoreBrowseResults=function()return true end
    local ok,err=pcall(function()
        S:Start('targeted');T.tick();T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
        F.browse({T.setupItem(2447,1,7,1)},true);T.tick();eq(S.run.phase,'classify');T.tick();check(A.snapshot.complete)
    end)
    C_AuctionHouse.RequestMoreBrowseResults=old;assert(ok,err)
end)
test('non-gear instant metadata keeps DE fallback from skipping unrelated uncached items',function()
    reset();local old=C_Item.GetItemInfoInstant
    C_Item.GetItemInfoInstant=function(id)return id,'Trade Goods','Herb','',123,7,9 end
    local ok,err=pcall(function()
        F.start({{itemKey=T.key(2447)}});check(not S:Busy());check(A.snapshot.complete);eq(A.snapshot.skipped,0);eq(#A.marketSnapshot,1);eq(callCount('search'),0)
    end)
    C_Item.GetItemInfoInstant=old;assert(ok,err)
end)
test('bad listing data is skipped once without leaving the scan stuck in its read phase',function()
    reset();F.start({T.setupItem(101,2,4,10),T.setupItem(102,2,4,10)});T.tick()
    F.listings(101,{{auctionID=1,quantity=1,buyoutAmount=1000,itemLink='item:101'}},false,true)
    T.event('ITEM_SEARCH_RESULTS_UPDATED',T.key(101));local old=C_AuctionHouse.GetItemSearchResultInfo
    C_AuctionHouse.GetItemSearchResultInfo=function()error('simulated malformed listing')end
    local ok,err=pcall(function()T.tick();eq(S.run.phase,'search');eq(S.run.queueIndex,2);eq(S.run.skipped,1);check(S.run.lastSkip:find('Listing data error',1,true))end)
    C_AuctionHouse.GetItemSearchResultInfo=old;assert(ok,err)
end)
