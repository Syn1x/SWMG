local T=...
local A,M,S,F,test,check,eq=T.A,T.M,T.A.Scanner,T.scan,T.test,T.check,T.eq
local function reset()T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.Mailbox.job=nil end
local function count(name)local n=0;for _,c in ipairs(T.calls())do if c.name==name then n=n+1 end end;return n end
local function drain()for _=1,2000 do A.BackgroundTick() end end
local function row(id,price,quantity)return {itemKey=T.key(id),minPrice=price,totalQuantity=quantity}end
test('overlapping market pages save one fresh price per exact variant through an offline reload',function()
    reset()
    local a,b,c=row(101,200,7),row(101,250,9),row(101,280,8)
    b.itemKey.itemSuffix=17;c.itemKey.itemLevel=42
    local nextPrice,empty=row(101,170,4),row(101,nil,0)
    for _,item in ipairs({a,b,nextPrice,empty})do item.itemKey.itemLevel=41 end
    F.browse({a,b},false);S:Start('summary');T.tick();T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
    F.browse({a,b,b,c},false);T.tick();T.event('AUCTION_HOUSE_BROWSE_RESULTS_ADDED')
    eq(#S.run.catalogue,3);eq(S.run.lastCount,4)
    F.browse({a,b,b,c,nextPrice,empty,row(104,123,2)},true)
    T.tick();T.event('AUCTION_HOUSE_BROWSE_RESULTS_ADDED');T.tick()
    check(A.snapshot.complete);eq(A.snapshot.marketCount,4);eq(#A.marketSnapshot,4)
    eq(count('browse'),1);eq(count('moreBrowse'),2);eq(count('search'),0)
    A.db=A.DecodeSavedData(A.EncodeSavedData(A.db));M.history=A.db.history[M.scope]
    A.ahOpen=false;A.archiveIndex=nil;A.savedMarketIndex=nil
    for _,r in ipairs({nextPrice,b,c,row(104,123,2)})do
        local points,pending=A.PriceHistory(r.itemKey,nil,'starting')
        check(not pending);eq(#points,1);eq(points[1].price,r.minPrice);eq(points[1].quantity,r.totalQuantity)
        eq(A.MarketEstimate(r.itemKey).price,r.minPrice)
    end
    eq(#T.calls(),3);check(A.MarketEstimate(T.key(101)).ambiguous)
end)
test('an invalid browse key cannot discard later items or replace a complete scan',function()
    reset();T.archivePrice(1000);local previous=A.db.scans[M.scope]
    F.browse({row(101,225,4),{},row(102,315,3)},true)
    S:Start('summary');T.tick();T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');T.tick()
    check(not S:Busy() and not A.snapshot.complete);eq(A.snapshot.skipped,1)
    eq(A.db.scans[M.scope],previous);eq(A.snapshot.marketCount,2)
    local points=A.PriceHistory(T.key(102),nil,'starting',true)
    eq(#points,1);eq(points[1].price,315);eq(points[1].complete,false)
end)
test('final browse page reuses stable rows and replaces changed variants, quantities and prices',function()
    reset();local first=row(101,200,2);first.itemName='Unchanged'
    local second=row(102,300,3);second.itemName='Original'
    F.browse({first,second,row(103,40,4)},false);S:Start('summary');T.tick();T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
    local stable=S.run.catalogue[1];local changed=S.run.catalogue[2]
    first.minPrice,first.totalQuantity=180,8
    second.itemKey.itemSuffix=17;second.itemName='Replacement'
    F.browse({first,second},true);T.tick();T.event('AUCTION_HOUSE_BROWSE_RESULTS_ADDED');T.tick()
    eq(#A.marketSnapshot,2);eq(A.marketSnapshot[1],stable);eq(stable.browsePrice,180);eq(stable.quantity,8)
    local replacement=A.marketSnapshot[2]
    check(replacement~=changed);eq(replacement.key.itemSuffix,17);eq(replacement.name,'Replacement')
    second.itemKey.itemSuffix=0;eq(replacement.key.itemSuffix,17)
end)

test('default market scan never requests replicate or detailed searches even when available',function()
    reset();F.enableBulk();F.browse({T.setupItem(10940,1,7,1),T.setupItem(101,2,4,10)},true)
    S:Start();T.tick();T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');T.tick()
    eq(A.snapshot.method,'summary');check(A.snapshot.complete);eq(count('search'),0);eq(count('bulk'),0)
    local snapshot=A.snapshot;T.event('REPLICATE_ITEM_LIST_UPDATE');eq(A.snapshot,snapshot)
end)

test('market-only paginates a cold 6000-item catalogue without bulk or detailed queries',function()
    reset();F.enableBulk();local rows={};for i=1,6000 do rows[i]=row(20000+i,100+i,20)end
    local loads,old=0,C_Item.RequestLoadItemDataByID
    C_Item.RequestLoadItemDataByID=function()loads=loads+1 end
    local ok,err=pcall(function()
        S:Start('summary');T.tick()
        for page=1,12 do
            local received={};for i=1,page*500 do received[i]=rows[i]end
            F.browse(received,page==12);T.event(page==1 and 'AUCTION_HOUSE_BROWSE_RESULTS_UPDATED' or 'AUCTION_HOUSE_BROWSE_RESULTS_ADDED');T.tick()
        end
        check(not S:Busy());check(A.snapshot.complete);eq(A.snapshot.method,'summary');eq(A.snapshot.checked,0)
        eq(#A.marketSnapshot,6000);eq(A.marketSnapshot[6000].browsePrice,6100);eq(A.marketSnapshot[6000].quantity,20)
        eq(count('browse'),1);eq(count('moreBrowse'),11);eq(count('search'),0);eq(count('bulk'),0);eq(loads,0)
        eq(#A.offers,0);check(not next(A.prices));check(not A.marketSnapshot[1].checked)
    end)
    C_Item.RequestLoadItemDataByID=old;assert(ok,err)
end)

test('scan labels and starting asks survive save and reload for every cold catalogue entry',function()
    reset()
    local rows={}
    for i=1,400 do
        local r=row(40000+i,120+i,30)
        r.itemKey.itemLevel=10+i%50
        r.itemName='Uncached sample '..i
        rows[i]=r
    end
    F.start(rows,'summary');drain()
    local requests=#T.calls()
    A.db=A.DecodeSavedData(A.EncodeSavedData(A.db))
    A.ahOpen=false;A.archiveIndex=nil;A.savedMarketIndex=nil;A.nameCache={}
    A.marketSnapshot=nil;A.snapshot=nil;A.sharedArchive=nil
    local function work()return true end
    A.SavedMarketWork(work);A.HistoryWork(work)
    local names=A.SavedHistoryNames()
    for i,r in ipairs(rows)do
        local token=A.Key(r.itemKey)
        eq(names[token],r.itemName);eq(A.savedMarketIndex.byKey[token].quantity,30)
        local points,pending,basis=A.ChartHistory(r.itemKey)
        check(not pending);eq(basis,'starting');eq(#points,1);eq(points[1].price,120+i)
        eq(#A.PriceHistory(r.itemKey,nil,'unit'),0)
    end
    eq(#T.calls(),requests)
end)

test('market-only history preserves starting-price basis and cannot fabricate unit or DE values',function()
    reset();F.start({row(10940,500,50),row(101,2000,3)},'summary');drain()
    local starting=A.PriceHistory(T.key(10940),A.HISTORY_SECONDS,'starting',true)
    eq(#starting,1);eq(starting[1].price,500);eq(starting[1].quantity,50)
    eq(#A.PriceHistory(T.key(10940),A.HISTORY_SECONDS,'unit',true),0);eq(#A.rows,0);check(not A.prices[10940])
    local _,message=S:Progress();check(message:find('saved to history',1,true))
end)

test('newer summary scans show local possibilities while preserving previous detailed DE archives',function()
    reset();local id=T.archivePrice(1000);local before=A.InitScanArchive().scans[1]
    F.start({row(101,6000,3)},'summary');local summary=A.snapshot.archiveID
    check(summary~=id);eq(A.db.scans[M.scope].archiveID,summary)
    local requests=#T.calls();check(A.UseLatestDEScan());drain()
    eq(A.snapshot.archiveID,summary);check(A.snapshot.preview);eq(#A.rows,0)
    local dust=A.prices[10940];eq(dust.price,1000);check(dust.savedFallback)
    eq(dust.at,before.meta.completedAt);eq(dust.quantity,nil)
    eq(#T.calls(),requests);eq(A.InitScanArchive().scans[1],before);eq(#A.ScanLog(),2)
    check(A.LoadScan());drain();eq(A.snapshot.archiveID,summary);eq(A.marketSnapshot[1].browsePrice,6000)
end)

test('first market-only scan explains the DE refresh and empty markets finish without replication',function()
    reset();F.start({row(101,500,2)},'summary');check(A.UseLatestDEScan())
    check(A.snapshot.preview);eq(#T.calls(),1)
    reset();F.enableBulk();F.start({},'summary');check(A.snapshot.complete);eq(A.snapshot.marketCount,0);eq(#T.calls(),1)
end)

test('interrupted summary retains received pages without replacing last complete scan',function()
    reset();T.archivePrice(1000);local saved=A.db.scans[M.scope]
    S:Start('summary');T.tick();F.browse({row(2447,100,10)},false);T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
    T.event('AUCTION_HOUSE_CLOSED');check(not S:Busy());check(not A.snapshot.complete)
    eq(A.snapshot.method,'summary');eq(#A.marketSnapshot,1);eq(A.db.scans[M.scope],saved)
    local partial=A.snapshot;T.event('AUCTION_HOUSE_BROWSE_RESULTS_ADDED');eq(A.snapshot,partial)
end)

test('DE refresh ignores summary and bulk modes while market modes remain explicit',function()
    reset();T.archivePrice(1000);F.enableBulk();A.OpenSuite('Settings');local mode=A.suite.scanMode
    for _,expected in ipairs({'bulk','detailed','default'})do
        mode.scripts.OnClick(mode);T.choose(expected=='default' and S:ModeLabel() or S:ModeLabel(expected));eq(A.scanMode or 'default',expected);eq(mode:GetText(),S:ModeLabel(A.scanMode))
    end
    for _,modeName in ipairs({'summary','bulk'})do
        A.scanMode=modeName;A.OpenSuite('Disenchant');A.window.options.scripts.OnClick();T.choose('Verify candidates')
        check(S:Busy());eq(S.run.method,'candidates');check(not S.run.useBulk);check(not S.run.fullMarket)
        S:Stop('test');A.scanMode=nil
    end
end)

test('search dispatch waits for lost key metadata and resumes only when throttle is ready',function()
    reset();F.start({T.setupItem(101,2,4,10)});F.info(101,nil);T.tick();eq(count('search'),0)
    local _,message=S:Progress();check(message:find('Loading search metadata',1,true))
    T.tick(10);eq(count('search'),0);T.setupItem(101,2,4,10);F.ready(false);T.tick();eq(count('search'),0)
    F.ready(true);T.tick();eq(count('search'),1);eq(S.run.waiting,'search');check(not S.run.keyWaitSince)
end)

test('missing search metadata times out locally without sending an ignored request',function()
    reset();F.start({T.setupItem(101,2,4,10),T.setupItem(102,2,4,10)})
    F.info(101,nil);T.tick();T.tick(20);eq(S.run.skipped,1);eq(S.run.current.key.itemID,102)
    check(S.run.lastSkip:find('metadata',1,true));eq(count('search'),0);T.tick();eq(count('search'),1)
end)

test('empty incomplete search signals retry once with backoff instead of requesting a nonexistent page',function()
    reset();F.start({T.setupItem(101,2,4,10),T.setupItem(102,2,4,10)});T.tick()
    T.event('ITEM_SEARCH_RESULTS_UPDATED',T.key(101));eq(S.run.action.name,'SendSearchQuery')
    T.tick(.5);eq(count('search'),1);F.ready(false);T.tick(2);eq(count('search'),1)
    F.ready(true);T.tick();eq(count('search'),2);T.event('ITEM_SEARCH_RESULTS_UPDATED',T.key(101))
    eq(S.run.skipped,1);eq(S.run.current.key.itemID,102);eq(count('moreItem'),0)
end)

test('search result existence is checked and genuine completed empty results remain valid',function()
    reset();local old=C_AuctionHouse.HasSearchResults
    C_AuctionHouse.HasSearchResults=function()return false end
    local ok,err=pcall(function()
        F.start({T.setupItem(10940,1,7,1)});T.tick();F.listings(10940,{},true,true)
        T.event('COMMODITY_SEARCH_RESULTS_UPDATED',10940);eq(S.run.action.name,'SendSearchQuery');check(not A.snapshot)
        C_AuctionHouse.HasSearchResults=function()return true end
        T.tick(2);T.event('COMMODITY_SEARCH_RESULTS_UPDATED',10940);T.tick();check(A.snapshot.complete);eq(count('search'),2)
    end)
    C_AuctionHouse.HasSearchResults=old;assert(ok,err)
end)

test('repeated unaccepted searches stop after three variants rather than traversing a dead queue',function()
    reset();local rows={};for id=101,110 do rows[#rows+1]=T.setupItem(id,2,4,10)end;F.start(rows)
    for id=101,103 do
        T.tick();T.event('ITEM_SEARCH_RESULTS_UPDATED',T.key(id));T.tick(2);T.event('ITEM_SEARCH_RESULTS_UPDATED',T.key(id))
    end
    check(not S:Busy());eq(A.snapshot.networkFailures,3);eq(count('search'),6);check(not A.snapshot.complete)
end)

test('active scan dashboard does not show a stale DE opportunity beside zero current offers',function()
    reset();T.archivePrice(1000);A.Rebuild();drain();check(#A.HomeOpportunities({})>0)
    S:Start();eq(#A.HomeOpportunities({}),0);check(A.HomeScanText():find('scan in progress',1,true))
end)

test("final market page replaces reordered partial rows and copies the native item keys", function()
    reset()
    local first, second = row(101,120,5), row(102,240,3)
    S:Start("summary"); T.tick()
    F.browse({first,second},false); T.event("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); T.tick()
    second.minPrice = 210
    F.browse({second},true); T.event("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    second.itemKey.itemID = 999
    T.tick()
    eq(#A.marketSnapshot,1); eq(A.marketSnapshot[1].key.itemID,102); eq(A.marketSnapshot[1].browsePrice,210)
    eq(count("search"),0)
end)
