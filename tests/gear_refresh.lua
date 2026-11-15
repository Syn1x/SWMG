local T=...
local A,M,S,F,test,eq,check=T.A,T.M,T.A.Scanner,T.scan,T.test,T.eq,T.check
local function reset()T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.Mailbox.job=nil end
local function drain()for _=1,2000 do A.BackgroundTick()end end
local function count(name)local n=0;for _,c in ipairs(T.calls())do if c.name==name then n=n+1 end end;return n end
local function gear(id,price,suffix)
    local r=T.setupItem(id,2,4,10);r.minPrice,r.totalQuantity=price,3
    r.itemKey.itemSuffix=suffix or 0;F.item(id).maxStack=1;return r
end
local function seed(extra,missingMaterial)
    local rows={T.setupItem(10940,1,7,1),T.setupItem(10938,1,7,1)}
    rows[1].minPrice,rows[2].minPrice=1000,4000
    if missingMaterial then rows[2].minPrice=nil end
    for _,r in ipairs(extra or {gear(101,1000),gear(102,5000)})do rows[#rows+1]=r end
    F.start(rows,'summary');drain();return A.LatestMarketRecord()
end
local function waitBrowse()
    for _=1,100 do
        T.tick();A.BackgroundTick()
        if S.run and S.run.waiting=='browse' then return end
    end
    error('No gear page request: '..tostring(S.run and S.run.phase))
end
local function page(rows,full)
    waitBrowse();F.browse(rows,full);T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
    T.event('AUCTION_HOUSE_BROWSE_RESULTS_ADDED')
end
local function complete(rows)
    page(rows or {gear(101,1000),gear(102,500)},true)
    for _=1,5000 do
        A.BackgroundTick()
        if not S:Busy() then drain();return end
        T.tick()
    end
    error('Gear pages did not finish: '..tostring(S.run and S.run.phase))
end
local function noSearch()
    eq(count('search'),0);eq(count('moreItem'),0);eq(count('moreCommodity'),0);eq(count('bulk'),0)
end

test('gear refresh uses a filtered catalogue request and never opens each variant',function()
    reset();local source=seed();local identity=A.StorageIdentity(source);local pointer=A.db.scans[M.scope]
    local oldEnum=Enum;Enum=Enum or {};local oldQuality=Enum.AuctionHouseFilter
    Enum.AuctionHouseFilter={UncommonQuality=6,RareQuality=7,EpicQuality=8}
    local browses=count('browse');S:Start('gear');waitBrowse()
    local q=T.calls()[#T.calls()].args[1]
    eq(q.searchString,'');eq(#q.itemClassFilters,2);eq(q.itemClassFilters[1].classID,2);eq(q.itemClassFilters[2].classID,4)
    for _,filter in ipairs(q.itemClassFilters)do check(not filter.subClassID and not filter.inventoryType)end
    check(not q.minLevel and not q.maxLevel and not q.itemIDs)
    eq(#q.filters,3);eq(q.filters[1],6);eq(q.filters[3],8)
    local _,progress=S:Progress();check(progress:find('DE gear pages',1,true))
    complete();Enum.AuctionHouseFilter=oldQuality;Enum=oldEnum
    eq(count('browse'),browses+1);eq(count('moreBrowse'),0);noSearch()
    eq(#A.rows,2);eq(A.rows[1].item.id,102);eq(A.rows[1].profit,1552);eq(A.rows[2].profit,1052)
    check(A.snapshot.gearOnly and A.snapshot.gearSummary and A.snapshot.complete and A.snapshot.preview)
    check(not A.snapshot.fullMarket);eq(A.LatestDECatalogue().meta.checked,0);eq(#A.LatestDECatalogue().market,2)
    eq(A.LatestDECatalogue().meta.sourceScanID,source.id);eq(A.db.scans[M.scope],pointer)
    eq(A.LatestMarketRecord(),source);eq(A.StorageIdentity(source),identity)
    for _,r in ipairs(A.LatestDECatalogue().market)do check(not r.checked)end
    for _,offer in ipairs(A.offers)do check(offer.savedEstimate and offer.snapshotOnly);check(not offer.auctionID);eq(offer.quantity,1)end
end)

test('every gear refresh starts a fresh all-category browse even after a narrow search or prior refresh',function()
    reset();seed({gear(101,1000)});S:Start('gear');complete({gear(101,500)})
    local browseCount=count('browse');T.advance(60)
    -- Simulate another page owning the global browse results. The refresh
    -- must send its own empty-name query, not reuse those results or keys.
    F.browse({gear(999,9000)},true)
    S:Start('gear');waitBrowse()
    eq(count('browse'),browseCount+1)
    local q=T.calls()[#T.calls()].args[1];eq(q.searchString,'');eq(#q.itemClassFilters,2)
    for _,class in ipairs(q.itemClassFilters)do
        check(class.classID==2 or class.classID==4)
        check(not class.subClassID and not class.inventoryType)
    end
    page({gear(102,800)},false);complete({gear(103,600),gear(102,700)})
    local found={};for _,o in ipairs(A.offers)do found[o.key.itemID]=o.buyout end
    eq(found[102],700);eq(found[103],600);check(not found[101] and not found[999])
    check(A.snapshot.complete);noSearch()
end)

test('gear pages discover new variants and reordering does not lose or duplicate rows',function()
    reset();seed({gear(101,1000)});S:Start('gear')
    page({gear(101,900),gear(102,800)},false)
    complete({gear(103,300),gear(102,700),gear(101,1000)})
    eq(count('moreBrowse'),1);noSearch();eq(#A.rows,3);eq(#A.LatestDECatalogue().market,3)
    local prices={};for _,o in ipairs(A.offers)do prices[o.key.itemID]=o.buyout end
    eq(prices[101],1000);eq(prices[102],700);eq(prices[103],300)
end)

test('the final gear page removes a variant that disappeared while pages were loading',function()
    reset();seed();S:Start('gear');page({gear(101,1000),gear(102,500)},false)
    complete({gear(102,700)})
    eq(#A.LatestDECatalogue().market,1);eq(#A.offers,1);eq(A.offers[1].key.itemID,102);noSearch()
end)

test('unsupported gear and non-gear never become DE possibilities',function()
    reset();seed();local white=T.setupItem(103,1,4,10);local grey=T.setupItem(104,0,4,10)
    local high=T.setupItem(105,2,4,100);local herb=T.setupItem(106,1,7,1)
    local weapon=T.setupItem(107,2,2,10);F.info(107,{quality=2,isEquipment=true,isCommodity=false});F.item(107).slot='INVTYPE_WEAPON'
    local rare=T.setupItem(108,3,4,10);local epic=T.setupItem(109,4,4,40)
    for _,r in ipairs({white,grey,high,herb,weapon,rare,epic})do r.minPrice,r.totalQuantity=1000,1 end
    S:Start('gear');complete({gear(101,1000),white,grey,high,herb,weapon,rare,epic})
    noSearch();local ids={};for _,o in ipairs(A.offers)do ids[o.key.itemID]=true end
    eq(#A.offers,4);check(ids[101] and ids[107] and ids[108] and ids[109])
end)

test('gear refresh reuses material observation dates and does not create material price history',function()
    reset();local source=seed();local at=source.market[1].seen;local identity=A.StorageIdentity(source)
    local points=#A.PriceHistory(T.key(10940),A.HISTORY_SECONDS,'starting',true)
    T.advance(7200);S:Start('gear');complete();eq(A.prices[10940].at,at);eq(A.snapshot.materialPricesAt,at)
    check(A.offers[1].seenAt>at+7200);eq(A.StorageIdentity(source),identity)
    eq(#A.PriceHistory(T.key(10940),A.HISTORY_SECONDS,'starting',true),points);noSearch()
    check(A.prices[10940].starting);check(not A.prices[10940].checked)
    check(A.SaveQuality({maxAgeHours=1,fullScan=false,minDays=0,minSamples=0}));A.Rebuild();drain()
    eq(#A.rows,0);eq(A.deQualityHidden,2);A.Refresh();check(A.window.age:GetText():find('Materials reused: 2h old',1,true))
end)

test('gear refresh uses newer saved material checks without querying materials',function()
    reset();seed({gear(101,1000)});T.advance(60);local at=time();M:Remember(T.key(10940),'Dust',2000,10)
    S:Start('gear');complete({gear(101,1000)});noSearch();eq(A.prices[10940].price,2000);eq(A.prices[10940].at,at)
    eq(#A.rows,1);eq(A.rows[1].profit,2078)
end)

test('missing material prices withhold profits after a gear refresh',function()
    reset();seed({gear(101,1000)},true);S:Start('gear');complete({gear(101,1000)})
    noSearch();eq(#A.offers,1);eq(#A.rows,0);check(not A.prices[10938]);check(A.snapshot.complete)
end)

test('gear page estimates keep suffixes separate and never divide by market supply',function()
    reset();seed();local first,second=gear(101,1000,7),gear(101,9000,9)
    first.totalQuantity=200
    S:Start('gear');complete({first,second});noSearch()
    eq(#A.offers,2);eq(#A.rows,1);eq(A.rows[1].key.itemSuffix,7);eq(A.rows[1].quantity,1);eq(A.rows[1].profit,1052)
end)

test('gear pages need no detailed search API and ignore unrelated listing events',function()
    reset();seed();local removed={}
    for _,name in ipairs({'SendSearchQuery','GetNumItemSearchResults','RequestMoreItemSearchResults',
        'GetCommoditySearchResultInfo','RequestMoreCommoditySearchResults'})do removed[name]=C_AuctionHouse[name];C_AuctionHouse[name]=nil end
    S:Start('gear');check(S:Busy());T.event('ITEM_SEARCH_RESULTS_UPDATED',T.key(101));T.event('COMMODITY_SEARCH_RESULTS_UPDATED',10940)
    complete();eq(#A.rows,2);noSearch()
    for name,fn in pairs(removed)do C_AuctionHouse[name]=fn end
end)

test('gear refresh requires a retained compatible market and never silently runs a full scan',function()
    reset();local offers=A.offers;S:Start('gear');check(not S:Busy());eq(#T.calls(),0);eq(A.offers,offers)
    check(A.status:find('Update market',1,true));local source=seed()
    source.meta.completedAt=time()-A.HISTORY_SECONDS-1;source.meta.startedAt=source.meta.completedAt;A.archiveRevision=A.archiveRevision+1
    local requests=#T.calls();S:Start('gear');check(not S:Busy());eq(#T.calls(),requests)
end)

test('sold-out gear stays absent after refresh, tab switches and local DE rebuilds',function()
    reset();local source=seed();S:Start('gear');complete({})
    eq(#A.rows,0);check(A.snapshot.complete and A.snapshot.gearOnly)
    local record=A.LatestDECatalogue();eq(#record.market,0);local requests=#T.calls()
    A.UseLatestMarketScan();drain();eq(A.snapshot.archiveID,source.id)
    check(A.UseLatestDEScan());drain();eq(A.snapshot.archiveID,record.id);eq(#A.rows,0)
    A.BuildDEPreview(true);drain();eq(A.snapshot.archiveID,record.id);eq(#A.rows,0);eq(#T.calls(),requests)
end)

test('partial gear pages preserve history and recover saved materials without another scan',function()
    reset();local source=seed();local identity=A.StorageIdentity(source);local pointer=A.db.scans[M.scope]
    S:Start('gear');page({gear(101,500)},false);T.tick();S:Stop('Stopped by you');drain()
    check(not A.snapshot.complete and A.snapshot.gearSummary)
    local id=A.snapshot.archiveID;local requests=#T.calls()
    A.UseLatestDEScan(true);drain();eq(A.snapshot.archiveID,id);check(not A.snapshot.sourceComplete)
    eq(#A.rows,1);eq(A.prices[10940].price,1000);eq(#T.calls(),requests)
    eq(A.db.scans[M.scope],pointer);eq(A.StorageIdentity(source),identity)
end)

test('complete gear pages are independent of a partial earlier market and do not claim full-market coverage',function()
    reset();local source=seed();source.meta.complete=false;A.archiveRevision=A.archiveRevision+1
    S:Start('gear');complete();check(A.snapshot.complete and A.snapshot.gearSummary);eq(A.snapshot.sourceFullMarket,false)
    check(A.SaveQuality({maxAgeHours=0,fullScan=true,minDays=0,minSamples=0}));A.Rebuild();drain();eq(#A.rows,0)
end)

test('newer full market supersedes gear pages while historical gear pages remain viewable',function()
    reset();seed();S:Start('gear');complete({gear(101,500)})
    local focused=A.LatestDECatalogue();T.advance(60);local newer=seed({gear(101,1500)})
    A.BuildDEPreview(true);drain();eq(A.snapshot.archiveID,newer.id);eq(A.offers[1].buyout,1500)
    local requests=#T.calls();check(A.LoadArchivedScan(A.ScanIdentity(focused)));drain()
    eq(A.snapshot.archiveID,focused.id);check(A.snapshot.explicitArchive);eq(A.offers[1].buyout,500);eq(#T.calls(),requests)
end)

test('DE refresh button stays explicit and local refresh keeps the newest gear prices',function()
    reset();seed();A.OpenSuite('Disenchant');drain();local requests=#T.calls()
    eq(A.window.gearRefresh:GetText(),'Refresh DE gear');check(A.window.gearRefresh.enabled)
    A.window.scan.scripts.OnClick();drain();eq(#T.calls(),requests);check(not S:Busy())
    A.window.gearRefresh.scripts.OnClick();check(S.run.gearSummary);A.Refresh();check(not A.window.gearRefresh.enabled)
    complete();A.Refresh();check(A.window.gearRefresh.enabled);noSearch()
    A.UpdateProgress(A.window.progress);eq(A.window.progress.text:GetText(),'DE gear updated')
    requests=#T.calls();A.window.scan.scripts.OnClick();drain();eq(#A.rows,2);eq(#T.calls(),requests)
    A.ahOpen=false;A.Refresh();check(not A.window.gearRefresh.enabled)
end)

test('checking a paged DE possibility prepares only that variant without buying',function()
    reset();seed();A.OpenSuite('Disenchant');S:Start('gear');complete({gear(101,500)})
    A.ShowDetails(A.rows[1]);eq(count('search'),0)
    F.listings(101,{T.itemOffer(77,1000,1)},false,true)
    A.window.reviewBuy.scripts.OnClick();T.tick();T.event('ITEM_SEARCH_RESULTS_UPDATED',T.key(101))
    eq(count('search'),1);check(not M.pending);eq(A.dePurchase.row.total,1000)
    eq(count('buyItem'),0);eq(A.dePurchase.row.auctionID,77);check(not A.suite.review:IsShown())
end)

test('explicit candidate verification uses refreshed gear plus material keys from the full market',function()
    reset();seed({gear(101,1000)});S:Start('gear');complete({gear(102,500)})
    S:Start('candidates')
    for _=1,500 do
        T.tick();A.BackgroundTick()
        local r=S.run
        if not r then break end
        if r.waiting=='search' then
            local c=r.current;local id=c.key.itemID
            if c.material then
                F.listings(id,{{auctionID=id,unitPrice=id==10940 and 1000 or 4000,quantity=20}},true,true)
                T.event('COMMODITY_SEARCH_RESULTS_UPDATED',id)
            else
                eq(id,102);F.listings(id,{T.itemOffer(87,500,1)},false,true)
                T.event('ITEM_SEARCH_RESULTS_UPDATED',c.key)
            end
        end
    end
    check(not S:Busy());drain();eq(count('search'),3);eq(#A.rows,1);eq(A.rows[1].item.id,102)
    eq(A.prices[10940].price,1000);eq(A.prices[10938].price,4000)
end)

test('gear pagination respects server readiness and retries only the dropped page',function()
    reset();seed();local before=#T.calls();F.ready(false);S:Start('gear')
    T.tick();T.tick();eq(#T.calls(),before);check(S.run.throttleSince)
    F.ready(true);waitBrowse();T.event('AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED')
    before=#T.calls();T.tick(.5);eq(#T.calls(),before)
    page({gear(101,1000)},false)
    waitBrowse();T.event('AUCTION_HOUSE_BROWSE_FAILURE')
    complete({gear(101,1000),gear(102,500)})
    eq(count('browse'),3);eq(count('moreBrowse'),2);noSearch();eq(#A.rows,2)
end)

test('gear paging stops after repeated non-progress or a permanently busy server',function()
    reset();seed();S:Start('gear');page({},false);page({},false);page({},false)
    T.tick();check(not S:Busy());check(not A.snapshot.complete);check(A.snapshot.reason:find('progress',1,true));noSearch()
    local requests=#T.calls();S:Start('gear');F.ready(false);T.tick();T.tick(31)
    check(not S:Busy());check(A.snapshot.reason:find('throttle',1,true));eq(#T.calls(),requests)
end)

test('large gear catalogues are copied in bounded slices with no metadata preflight',function()
    reset();seed();local rows={}
    for i=1,1200 do local r=gear(1000+i,500);F.item(1000+i).uncached=true;rows[i]=r end
    S:Start('gear');page(rows,true);eq(S.run.phase,'gear_catalogue')
    T.tick();check(S:Busy());eq(S.run.phase,'gear_catalogue');check(S.run.gearReadIndex<=201)
    for _=1,100 do if not S:Busy()then break end;T.tick();A.BackgroundTick()end
    check(not S:Busy());drain();eq(A.ArchiveCount(A.LatestDECatalogue(),'market'),1200);noSearch()
    check(A.snapshot.preview);check((A.snapshot.previewSkipped or 0)>0)
end)
