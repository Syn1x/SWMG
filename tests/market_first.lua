local T=...
local A,M,S,F,test,eq,check=T.A,T.M,T.A.Scanner,T.scan,T.test,T.eq,T.check
local function reset()T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.Mailbox.job=nil end
local function count(name)local n=0;for _,c in ipairs(T.calls())do if c.name==name then n=n+1 end end;return n end
local function drain()for _=1,2000 do A.BackgroundTick()end end
local function gear(id,price,stack,suffix)
    local r=T.setupItem(id,2,4,10);r.minPrice=price;r.totalQuantity=3
    r.itemKey.itemSuffix=suffix or 0;F.item(id).maxStack=stack or 1;return r
end
local function seed(extra)
    local rows={T.setupItem(10940,1,7,1),T.setupItem(10938,1,7,1)}
    rows[1].minPrice=1;rows[2].minPrice=1 -- deliberately not usable unit quotes
    for _,r in ipairs(extra or {})do rows[#rows+1]=r end
    F.start(rows,'summary');drain();return A.LatestMarketRecord()
end
local function complete(respond)
    -- These scan fixtures also inspect DE results: explicitly display that page.
    A.OpenSuite("Disenchant")
    for i=1,5000 do
        A.BackgroundTick()
        local r=S.run
        if not r then drain();return end
        if r.waiting=='search' then
            local c=r.current;local id=c.key.itemID
            local rows=respond and respond(c)
            if not rows then
                if c.commodity then rows={{unitPrice=id==10940 and 1000 or 4000,quantity=20}}
                else rows={{auctionID=id,quantity=1,buyoutAmount=1000,itemLink='item:'..id}}end
            end
            F.listings(id,rows,c.commodity,true)
            T.event(c.commodity and 'COMMODITY_SEARCH_RESULTS_UPDATED' or 'ITEM_SEARCH_RESULTS_UPDATED',c.commodity and id or c.key)
        end
        T.tick()
    end
    error('Candidate scan did not finish: '..tostring(S.run and S.run.phase))
end

test('market updates use the Settings scan mode on Home and keep that page open',function()
    for _,choice in ipairs({'Scan: Market','Scan: Bulk','Scan: Exhaustive'})do
        reset();F.enableBulk();A.OpenSuite('Settings')
        A.suite.scanMode.scripts.OnClick();if choice=='Scan: Market' then A.CloseActionMenu()else T.choose(choice)end
        local expected=choice=='Scan: Bulk' and 'bulk' or choice=='Scan: Exhaustive' and 'detailed' or 'summary'
        A.InitFeatures();eq(A.scanMode or 'summary',expected)
        A.OpenSuite('Home');local requests=#T.calls()
        A.suite.updateMarket.scripts.OnClick();eq(S.run.method,expected=='bulk' and 'targeted' or expected);eq(A.suite.tab,'Home')
        eq(S.run.useBulk,expected=='bulk');eq(#T.calls(),requests)
        T.tick();eq(count('browse'),1);S:Stop('test')
    end
end)

test('DE candidates reuse the saved catalogue and refresh materials before profitable gear only',function()
    reset();local source=seed({gear(101,1000),gear(102,5000)})
    local before=A.StorageIdentity(source);local oldPointer=A.db.scans[M.scope]
    local browses=count('browse');S:Start('candidates');eq(S.run.sourceScanID,source.id);complete()
    eq(count('browse'),browses);eq(count('moreBrowse'),0);eq(count('bulk'),0);eq(count('search'),3)
    local ids={};for _,c in ipairs(T.calls())do if c.name=='search'then ids[#ids+1]=c.args[1].itemID end end
    eq(ids[1],10940);eq(ids[2],10938);eq(ids[3],101)
    eq(A.prices[10940].price,1000);eq(A.prices[10938].price,4000);eq(#A.offers,1);eq(#A.rows,1);eq(A.rows[1].profit,1052)
    eq(A.snapshot.method,'candidates');check(A.snapshot.complete);check(not A.snapshot.fullMarket)
    eq(A.snapshot.sourceScanID,source.id);eq(A.snapshot.candidateExcluded,1);eq(A.db.scans[M.scope],oldPointer)
    eq(A.StorageIdentity(source),before);eq(A.LatestMarketRecord(),source)
end)

test('candidate screening uses fees buffer ROI and the selected copper minimum',function()
    reset();seed({gear(101,1500),gear(102,1600),gear(103,1000),gear(104,99999)})
    A.db.settings.minProfit=500;A.db.settings.minROI=50;A.db.settings.maxBuyout=1200
    S:Start('candidates');complete();eq(count('search'),3);eq(A.snapshot.candidateExcluded,3)
    eq(A.offers[1].key.itemID,103);eq(A.snapshot.candidateSettings.minProfit,500)
end)

test('stackable and unknown-price gear stays in the shortlist and actual stack buyouts determine profit',function()
    reset();seed({gear(101,100000,20),gear(102,nil),gear(103,5000)})
    S:Start('candidates');complete(function(c)
        if c.key.itemID==101 then return {{auctionID=101,quantity=2,buyoutAmount=2000,itemLink='item:101'}}end
    end)
    eq(count('search'),4);eq(A.snapshot.candidateExcluded,1);eq(A.snapshot.candidateUncertain,2)
    eq(#A.rows,2);eq(A.rows[1].profit,2104);eq(A.rows[1].quantity,2)
end)

test('missing material prices do not rule out gear or fabricate profitable deals',function()
    reset();seed({gear(101,1000),gear(102,5000)});S:Start('candidates')
    complete(function(c)if c.key.itemID==10938 then return {}end end)
    eq(count('search'),4);eq(A.snapshot.candidateExcluded,0);eq(A.snapshot.candidateUncertain,2)
    eq(#A.offers,2);eq(#A.rows,0);check(not A.prices[10938])
end)

test('changed live prices and sold listings remove candidate estimates from the final DE list',function()
    reset();seed({gear(101,500),gear(102,500)});S:Start('candidates')
    complete(function(c)
        if c.key.itemID==101 then return {{auctionID=101,quantity=1,buyoutAmount=9000,itemLink='item:101'}}end
        if c.key.itemID==102 then return {}end
    end)
    eq(#A.rows,0);eq(#A.offers,1);eq(A.offers[1].buyout,9000);check(A.snapshot.complete)
    local id=A.snapshot.archiveID;check(A.UseLatestDEScan());drain();eq(A.snapshot.archiveID,id);eq(#A.rows,0)
end)

test('screening keeps item suffix variants separate',function()
    reset();seed({gear(101,5000,1,7),gear(101,500,1,9)})
    S:Start('candidates');complete();eq(count('search'),3);eq(A.snapshot.candidateExcluded,1)
    local last;for _,c in ipairs(T.calls())do if c.name=='search'then last=c.args[1]end end
    eq(last.itemID,101);eq(last.itemSuffix,9);eq(A.offers[1].key.itemSuffix,9)
end)

test('candidate refresh requires a saved market and leaves existing data intact when absent',function()
    reset();local offers=A.offers;S:Start('candidates');check(not S:Busy());eq(#T.calls(),0);eq(A.offers,offers)
    check(A.status:find('Scan market once',1,true))
    seed({gear(101,1000)});local source=A.LatestMarketRecord()
    source.meta.completedAt=time()-A.HISTORY_SECONDS-1;source.meta.startedAt=source.meta.completedAt;A.archiveRevision=A.archiveRevision+1
    S:Start('candidates');check(not S:Busy());eq(count('search'),0)
end)

test('candidate preparation is bounded and cancellation preserves source history and market pointer',function()
    reset();local rows={};for id=1,1500 do rows[id]={itemKey=T.key(20000+id),minPrice=100,totalQuantity=1}end
    F.start(rows,'summary');drain();local source=A.LatestMarketRecord();local identity=A.StorageIdentity(source);local saved=A.db.scans[M.scope]
    S:Start('candidates');T.tick();eq(S.run.phase,'prepare_candidates');check(S.run.sourceIndex<=251);eq(count('search'),0)
    S:Stop('Stopped by you');check(not A.snapshot.complete);check(not A.snapshot.fullMarket)
    eq(A.db.scans[M.scope],saved);drain();eq(A.StorageIdentity(source),identity);eq(A.LatestMarketRecord(),source)
end)

test('Scan navigation returns from DE to latest market without querying while explicit history stays selected',function()
    reset();seed({gear(101,500)});local market=A.LatestMarketRecord();S:Start('candidates');complete()
    local deID=A.snapshot.archiveID;A.OpenSuite('Disenchant');drain();eq(A.snapshot.archiveID,deID)
    local calls=#T.calls();A.OpenSuite('Scan');drain();eq(A.snapshot.archiveID,market.id);eq(#T.calls(),calls)
    check(A.UseLatestDEScan());drain();eq(A.snapshot.archiveID,deID)
    A.snapshot.explicitArchive=true;A.OpenSuite('Scan');eq(A.snapshot.archiveID,deID)
    check(A.UseLatestMarketScan(true));drain();eq(A.snapshot.archiveID,market.id)
end)

test('market dashboard stays on market provenance after a focused DE refresh',function()
    reset();seed({gear(101,500),gear(102,5000)});local source=A.LatestMarketRecord();S:Start('candidates');complete()
    A.OpenSuite('Home');drain();A.RefreshSuite()
    eq(A.suite.home.cards[2].title:GetText(),'Market variants');eq(A.suite.home.cards[2].value:GetText(),'4')
    eq(A.suite.home.cards[3].title:GetText(),'Selling queue');eq(A.suite.home.cards[4].title:GetText(),'Profitable recipes')
    check(A.HomeScanText():find('4 variants',1,true));eq(A.LatestMarketRecord(),source);eq(count('browse'),1)
end)

test('candidate scans retain source observation dates and do not overwrite excluded prices as freshly checked',function()
    reset();local source=seed({gear(101,500),gear(102,5000)})
    local stamp=A.ArchiveRow(source,'market',4).seen;T.advance(3600);S:Start('candidates');complete()
    local excluded;for _,r in ipairs(A.marketSnapshot)do if r.key.itemID==102 then excluded=r end end
    eq(excluded.seen,stamp);check(not excluded.checked);check(not excluded.price)
    eq(A.snapshot.sourceAt,source.meta.completedAt);check(A.snapshot.completedAt>stamp)
end)

test('a known empty gear quote is uncertain instead of falling back to an obsolete high starting price',function()
    reset();local source=seed({gear(101,9000)})
    -- Small fixture is unpacked; model an empty completed unit check.
    source.market[3].checked=true;source.market[3].price=nil
    S:Start('candidates');complete();eq(count('search'),3);eq(A.snapshot.candidateExcluded,0)
end)

test('empty saved markets finish focused DE checks without sending any queries',function()
    reset();F.start({},'summary');local n=#T.calls();S:Start('candidates');complete()
    check(A.snapshot.complete);eq(A.snapshot.method,'candidates');eq(#T.calls(),n);eq(#A.rows,0)
end)

test('partial source markets cannot become complete coverage through a candidate refresh',function()
    reset();local source=seed({gear(101,500)})
    source.meta.complete=false;source.meta.status='Partial';A.archiveRevision=A.archiveRevision+1
    S:Start('candidates');complete();check(not A.snapshot.complete);check(not A.snapshot.sourceComplete)
    eq(A.snapshot.reason,'Source market scan is partial');check(A.status:find('Partial DE check',1,true));eq(#A.rows,1)
end)

test('fresh candidate observations can restore the DE list without restarting market or material queries',function()
    reset();seed({gear(101,500),gear(102,5000)});S:Start('candidates');complete();local id=A.snapshot.archiveID
    A.OpenSuite('Scan');drain();eq(A.snapshot.method,'summary');local requests=#T.calls()
    A.OpenSuite('Disenchant');drain();eq(A.snapshot.archiveID,id);eq(#A.rows,1);eq(#T.calls(),requests)
end)
