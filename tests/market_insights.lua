local T=...
local A,M,test,eq,check,near=T.A,T.M,T.test,T.eq,T.check,T.near
local function reset()
    T.reset();M.history={};A.db.history={[M.scope]=M.history};T.bag(nil)
    A.insightJob,A.insightCache=nil,nil;A.archiveIndex=nil
    if A.suite then A.suite.craftMarketView=nil end
end
local function scan(quantity,age,opts)
    opts=opts or {};local at=time()-(age or 0)
    local id=T.archivePrice(opts.price or 100,{quantity=quantity,at=at,method=opts.method or 'bulk',checked=opts.checked,complete=opts.complete,key=opts.key,
        browsePrice=opts.checked==false and (opts.price or 100) or nil})
    local r=A.InitScanArchive().scans[#A.InitScanArchive().scans]
    if opts.missing then r.market={} end
    if opts.unknown then r.market[1].quantity=nil end
    if opts.oldSeen then r.market[1].seen=at-86400 end
    if opts.gear then r.meta.fullMarket=false;r.meta.gearOnly=true end
    if opts.copied then r.meta.sourceScanID=1 end
    if opts.interface then r.interface=opts.interface end
    return r,id
end
local function finish(key,days)
    for _=1,2000 do
        local report,pending=A.MarketInsights(key or T.key(101),days or 30)
        if not pending then return report end
        if A.HistoryPending() then A.HistoryWork(A.WorkBudget(500,100))end
        A.MarketInsightsWork(A.WorkBudget(500,100),true)
    end
    error('market insights did not finish')
end

test('volume uses complete summary and bulk quantities without treating catalogue prices as unit prices',function()
    reset();scan(1000,86400,{price=200});scan(800,0,{method='summary',checked=false,price=50})
    local snapshot=A.snapshot;local r=finish()
    eq(r.samples,2);eq(r.latest.quantity,800);eq(r.change,-200);eq(r.average,900);eq(r.lastPrice,200)
    eq(r.points[2].price,nil);eq(r.points[2].quantity,800);eq(A.snapshot,snapshot);eq(#T.calls(),0)
end)
test('partial absent unknown and carried-forward quantities remain gaps while explicit zero is retained',function()
    reset();scan(100,500);scan(99999,400,{complete=false});scan(500,300,{missing=true});scan(50,200,{unknown=true});scan(90,100,{oldSeen=true});scan(0,0)
    local r=finish();eq(r.samples,2);eq(r.latest.quantity,0);eq(r.change,-100);eq(r.average,50)
    local gaps=0;for _,p in ipairs(r.points)do if p.quantity==nil then gaps=gaps+1 else check(p.quantity==0 or p.quantity==100)end end
    check(gaps>0);check(r.points[1].volumeSegment~=r.points[#r.points].volumeSegment);eq(#T.calls(),0)
end)
test('volume excludes focused copied incompatible expired and future scans',function()
    reset();scan(999,91*86400);scan(200,0,{gear=true});scan(300,0,{copied=true});scan(400,0,{interface=99999});scan(500,-1000);scan(75,0)
    local r=finish();eq(r.samples,1);eq(r.latest.quantity,75);eq(r.change,nil)
end)
test('7 30 and 90 day ranges keep separate cached results and exact variants',function()
    reset();scan(10,60*86400);scan(20,15*86400);scan(30,86400)
    local variant=T.key(101);variant.itemSuffix=3;scan(900,0,{key=variant})
    eq(finish(nil,7).samples,1);eq(finish(nil,30).samples,2);eq(finish(nil,90).samples,3)
    eq(finish(variant).latest.quantity,900);eq(finish().latest.quantity,30)
    check(A.SaveViewChoice('marketDays',90));eq(A.ViewChoice('marketDays'),90);check(not A.SaveViewChoice('marketDays',365))
end)
test('compatible characters share stock but only matched current-character sales count',function()
    reset();local r=scan(400,100);local alt=M.scope:gsub('[^/]+$','Player-Alt')
    A.db.scanArchive[alt]={migrated=true,nextID=2,scans={{id=1,interface=16001,ownerScope=alt,meta={startedAt=time(),completedAt=time(),complete=true,fullMarket=true,method='summary',status='Complete'},market={{key=T.key(101),quantity=300,seen=time(),checked=false}},offers={},prices={}}}}
    A.AddLedger({kind='Sale',key=T.key(101),quantity=14});A.AddLedger({kind='Sale',name='Unmatched',quantity=500})
    local variant=T.key(101);variant.itemSuffix=9;A.AddLedger({kind='Sale',key=variant,quantity=500})
    A.AddLedger({kind='Expiration',key=T.key(101),quantity=20});A.AddLedger({kind='Cancellation',key=T.key(101),quantity=30})
    A.db.features[alt]={ledger={{kind='Sale',key=T.key(101),quantity=900,at=time()}}}
    local report=finish(nil,7);eq(report.samples,2);eq(report.latest.quantity,300);eq(report.change,-100)
    eq(report.sold,14);eq(report.sales,1);eq(report.perDay,2);eq(report.expired,1);eq(report.cancelled,1)
end)
test('competition excludes own stock includes the selected price and preserves fractional unit prices',function()
    reset();scan(100,0)
    T.marketSearch(101,true,{{unitPrice=100,quantity=12,numOwnerItems=2,containsOwnerItem=true},{unitPrice=200,quantity=20}})
    local r=finish();eq(A.InsightCompetition(r,99),0);eq(A.InsightCompetition(r,100),10);eq(A.InsightCompetition(r,200),30)
    A.RememberDepth({key=T.key(101),seen=time(),commodity=false,rows={{available=2,quantity=2,price=.5,total=1,auctionID=1},{available=10,price=.1,own=true}}})
    r=finish();eq(A.InsightCompetition(r,.5),2);check(not A.InsightCompetition(r,nil))
    T.advance(91*86400);r=finish();check(not A.InsightCompetition(r,100));eq(#r.points,0)
end)
test('batch warnings compare guaranteed whole-craft output with observed supply without inventing demand',function()
    reset();scan(40,0);local r=finish()
    local recipe={key=T.key(101),output=5,minimumOutput=4,reagents={{id=201,quantity=1}}}
    local b=A.InsightBatch(r,recipe,10);eq(b.amount,12);eq(b.percent,30);eq(b.stock,40)
    b=A.InsightBatch({latest={quantity=0,at=time()}},recipe,10);eq(b.stock,0);eq(b.percent,nil)
    b=A.InsightBatch({},recipe,10);eq(b.stock,nil);recipe.minimumOutput=nil;check(not A.InsightBatch(r,recipe,10))
end)
test('insights reuse caches and invalidate for new scans ledger depth and range expiration',function()
    reset();scan(50,0);local r=finish();eq(finish(),r);check(not A.insightJob)
    A.AddLedger({kind='Sale',key=T.key(101),quantity=5});local updated=finish();check(updated~=r);eq(updated.sold,5)
    scan(75,0);updated=finish();eq(updated.latest.quantity,75);eq(updated.samples,2)
    A.RememberDepth({key=T.key(101),seen=time(),commodity=true,rows={{price=100,available=5}}});updated=finish();eq(A.InsightCompetition(updated,100),5)
    eq(#T.calls(),0)
end)
test('large selected-item histories yield and retain bounded chart samples without copying scans into saved data',function()
    reset();local first=scan(100,0);local archive=A.InitScanArchive();archive.scans={}
    for i=1,2000 do archive.scans[i]={id=i,interface=16001,meta={startedAt=time()-2000+i,completedAt=time()-2000+i,fullMarket=true,complete=true,status='Complete'},
        market={{key=T.key(101),quantity=i,price=i,checked=true,seen=time()-2000+i}},offers={},prices={}}end
    archive.nextID=2001;A.archiveRevision=(A.archiveRevision or 0)+1
    local r,pending=A.MarketInsights(T.key(101));check(pending);check(not r)
    for _=1,100 do A.HistoryWork(A.WorkBudget(100,100))end
    A.MarketInsights(T.key(101));local j=A.insightJob;A.MarketInsightsWork(A.WorkBudget(5,100),true);check(A.insightJob==j);check(j.cursor<=6)
    r=finish();eq(r.samples,2000);eq(r.latest.quantity,2000);check(#r.points<=336);eq(#archive.scans,2000)
    check(not A.db.insightCache and not A.features.insights);eq(#T.calls(),0)
end)
test('market view stays in item details and crafting can return to ingredient buying without a query',function()
    reset();scan(100,0);T.setupItem(101,1,7,1);A.OpenSuite('Shopping')
    A.SelectItemRow({key=T.key(101),name='Sample',price=100});local pane=A.suite.itemPane
    check(pane.shoppingCard:IsShown());check(pane.shoppingCard.range.faMenuAlignRight)
    pane.marketToggle.scripts.OnClick();check(not pane.shoppingCard:IsShown());check(pane.insights:IsShown())
    check(not pane.plot:IsShown());finish(nil,A.ViewChoice("marketDays",7));A.RefreshSuite();check(pane.insights.stock:GetText():find('100 units',1,true))
    pane.marketToggle.scripts.OnClick();check(pane.shoppingCard:IsShown());check(not pane.insights:IsShown())
    local r={id=1,key=T.key(101),itemID=101,link='item:101',name='Sample',profession='Alchemy',ownerVerified=true,output=1,minimumOutput=1,reagents={{id=201,quantity=1}}}
    T.setupItem(201,1,7,1);M:Remember(T.key(201),'Ingredient',50,100);A.options.conservative=false
    A.FeatureState().recipes['1']=r;A.Profession:Changed();A.OpenSuite('Crafting')
    for _=1,1000 do A.BackgroundTick();if not A.craftCatalogueJob then break end end
    A.RefreshSuite();local selected
    for _,row in ipairs(A.suite.data)do if row.recipe.id==1 then selected=row end end
    check(selected);A.SelectItemRow(selected)
    A.suite.craftCount:SetText('30');A.RefreshSuite();check(A.suite.craftMaterials:IsShown());check(not pane.insights:IsShown())
    pane.marketToggle.scripts.OnClick();finish();A.RefreshSuite();check(pane.insights:IsShown());check(not A.suite.craftMaterials:IsShown())
    check(pane.insights.batch:GetText():find('30.0',1,true) or pane.insights.batch:GetText():find('30%',1,true))
    pane.marketToggle.scripts.OnClick();check(A.suite.craftMaterials:IsShown());check(not pane.insights:IsShown());eq(#T.calls(),0)
end)
test('hidden insight jobs do no work and selecting another item cancels stale report publication',function()
    reset();scan(100,0);A.OpenSuite('Shopping');A.SelectItemRow({key=T.key(101),name='Sample',price=100})
    while A.HistoryPending()do A.HistoryWork(A.WorkBudget(500,100))end
    A.MarketInsights(T.key(101));local old=A.insightJob
    A.OpenSuite('Home');A.MarketInsightsWork(A.WorkBudget(500,100));eq(old.cursor,1)
    A.MarketInsights(T.key(102));check(A.insightJob~=old);local r=finish(T.key(102));eq(r.samples,0);eq(#T.calls(),0)
end)
test('summary-only saved scans draw starting prices without inventing unit prices or normalizing by market stock',function()
    reset();scan(496,300,{price=8500,method='summary',checked=false});scan(3,0,{price=6979,method='summary',checked=false})
    local r=finish();eq(r.priceBasis,'starting');eq(#r.pricePoints,1);eq(r.pricePoints[1].price,(8500+6979)/2);eq(r.lastAsk.price,6979)
    eq(r.lastPrice,nil);eq(r.samples,2);eq(r.latest.quantity,3);eq(#A.PriceHistory(T.key(101),nil,'unit'),0)
    local detached=A.suiteDetached
    T.setupItem(101,1,7,1);A.SetSuiteDetached(true);A.ahOpen=false;A.OpenSuite('Shopping')
    A.SelectItemRow({key=T.key(101),name='Elixir of Greater Defense',price=6979,starting=true});A.RefreshSuite()
    finish(nil,A.ViewChoice("marketDays",7));A.RefreshSuite()
    local v=A.suite.itemPane.shoppingCard;eq(v.trendTitle:GetText(),'Starting ask change');eq(v.chart.empty:GetText(),'');check(v.chart.dot:IsShown())
    A.SaveViewChoice('historyBasis',nil);A.ShowPriceHistory({key=T.key(101),name='Elixir of Greater Defense'})
    eq(A.suite.itemView.basis,'starting');eq(#A.suite.itemView.points,2);eq(#T.calls(),0)
    A.ahOpen=true;check(A.SetSuiteDetached(detached==true))
end)
test('auto chart and item details use the longer trend without blending a single unit check into scans',function()
    reset()
    local key=T.key(101);key.itemLevel=35
    scan(30,2*86400,{key=key,checked=false,price=1200,method='summary'})
    scan(40,86400,{key=key,checked=false,price=1100,method='summary'})
    M:Remember(key,'Actual check',800,12)
    local report=finish(T.key(101))
    eq(report.priceBasis,'starting');eq(#report.pricePoints,2);eq(report.pricePoints[1].price,1200)
    eq(report.lastPrice,800);eq(report.latest.quantity,40)
    A.OpenSuite('Shopping');A.SaveViewChoice('historyBasis',nil)
    A.ShowPriceHistory({key=T.key(101)})
    local v=A.suite.itemView
    eq(v.basis,'starting');eq(#v.points,2);eq(v.points[2].price,1100)
    v.basisButton.scripts.OnClick();T.choose('Unit asks')
    eq(v.basis,'unit');eq(#v.points,1);eq(v.points[1].price,800)
    v.basisButton.scripts.OnClick();T.choose('Automatic')
    eq(A.ViewChoice('historyBasis'),nil);eq(v.basis,'starting');eq(#v.points,2)
    A.HideItemHistory();eq(#T.calls(),0)
end)
test('history finds a unique variant from a base link and never merges different levels or suffixes',function()
    reset()
    local a,b,c=T.key(101),T.key(101),T.key(101)
    a.itemLevel=22;b.itemLevel=24;c.itemLevel=28;c.itemSuffix=123
    scan(4,100,{key=a,price=3200});scan(8,60,{key=c,price=9000})
    eq(A.Key(A.ChartHistoryKey(T.key(101))),A.Key(a))
    scan(9,40,{key=b,price=8200})
    eq(A.Key(A.ChartHistoryKey(T.key(101))),A.Key(T.key(101)))
    eq(#A.ChartHistory(A.ChartHistoryKey(T.key(101))),0)
    eq(finish(a).lastPrice,3200);eq(finish(b).lastPrice,8200);eq(finish(c).lastPrice,9000)
end)
test('price chart selects the newest observed basis and never joins starting asks to checked unit quotes',function()
    reset();scan(5,300,{price=500});scan(20,100,{method='summary',checked=false,price=1200})
    local r=finish();eq(r.priceBasis,'starting');eq(#r.pricePoints,1);eq(r.pricePoints[1].price,1200);eq(r.lastPrice,500)
    for _,range in ipairs({86400,30*86400})do
        local pts,pending,basis=A.ChartHistory(T.key(101),range)
        check(not pending);eq(basis,'starting');eq(#pts,1);eq(pts[1].price,1200)
        local units,_,chosen=A.ChartHistory(T.key(101),range,'unit')
        eq(chosen,'unit');eq(#units,1);eq(units[1].price,500)
    end
    M:Remember(T.key(101),'Checked stack',.5,20)
    local pts,_,basis=A.ChartHistory(T.key(101),86400)
    eq(basis,'unit');eq(#pts,2);eq(pts[2].price,.5)
    r=finish();eq(r.priceBasis,'unit');eq(#r.pricePoints,1);eq(r.pricePoints[1].price,250.25);eq(r.pricePoints[1].samples,2)
    eq(r.lastPrice,.5);eq(r.samples,2);eq(r.latest.quantity,20);eq(#T.calls(),0)
end)
test('24-hour automatic history uses the latest scan even after multiple older unit checks',function()
    reset()
    scan(5,10800,{price=100});scan(5,7200,{price=200})
    scan(20,60,{method='summary',checked=false,price=350})
    local newest,_,basis=A.ChartHistory(T.key(101),86400)
    eq(basis,'starting');eq(#newest,1);eq(newest[1].price,350)
    local fixed=A.ChartHistory(T.key(101),86400,'unit')
    eq(#fixed,2);eq(fixed[2].price,200)
    M:Remember(T.key(101),'Live quote',325,10)
    newest,_,basis=A.ChartHistory(T.key(101),86400)
    eq(basis,'unit');eq(newest[#newest].price,325)
end)
test('list refresh prices invalidate the item chart immediately without adding full-market stock observations',function()
    reset();scan(50,100,{price=1000,method='summary',checked=false});local original=finish()
    M:Remember(T.key(101),'Refreshed item',800,30,false,{basis='starting',source='List refresh',commodity=false})
    local r=finish();check(r~=original);eq(r.priceBasis,'starting');eq(r.pricePoints[#r.pricePoints].price,900);eq(r.lastAsk.price,800)
    eq(r.samples,1);eq(r.latest.quantity,50);eq(finish(),r)
    T.advance(1);M:Remember(T.key(101),'Refreshed item',600,25,false,{basis='unit',source='List refresh',commodity=true})
    r=finish();eq(r.priceBasis,'unit');eq(#r.pricePoints,1);eq(r.lastPrice,600);eq(r.latest.quantity,50);eq(#T.calls(),0)
end)
test('live-only saved prices plot offline while empty searches remain gaps instead of zero-price bargains',function()
    reset();M:Remember(T.key(101),'Item',200,10);T.advance(1);M:Remember(T.key(101),'Item',nil,0)
    T.advance(1);M:Remember(T.key(101),'Item',300,20)
    local r=finish();eq(r.samples,0);eq(r.latest,nil);eq(r.priceBasis,'unit');eq(#r.pricePoints,1)
    eq(r.pricePoints[1].price,250);check(r.pricePoints[1].gap);eq(r.pricePoints[1].samples,2)
    eq(r.lastPrice,300);eq(#T.calls(),0)
end)
test('saved price chart respects variant range and incompatible realm histories',function()
    reset();scan(5,8*86400,{price=100,checked=false});scan(8,0,{price=200,checked=false})
    local variant=T.key(101);variant.itemSuffix=3;scan(10,0,{price=900,checked=false,key=variant})
    local other=M.scope:gsub('/[^/]+/[^/]+/','/OtherRealm/Alliance/')
    A.db.history[other]={[A.Key(T.key(101))]={key=T.key(101),points={{at=time(),price=99999,quantity=1}}}}
    local r=finish(nil,7);eq(#r.pricePoints,1);eq(r.pricePoints[1].price,200)
    eq(#finish(nil,30).pricePoints,2);eq(finish(variant).pricePoints[1].price,900)
    T.advance(91*86400);eq(#finish(nil,90).pricePoints,0);eq(#T.calls(),0)
end)
test('large live price histories yield and cache bounded chart data without repeated queries',function()
    reset();local points={};for i=1,2000 do points[i]={at=time()-2000+i,price=i,quantity=1,basis='starting'}end
    M.history[A.Key(T.key(101))]={key=T.key(101),name='Sample',points=points}
    while A.HistoryPending()do A.HistoryWork(A.WorkBudget(500,100))end
    A.MarketInsights(T.key(101));A.MarketInsightsWork(A.WorkBudget(5,100),true)
    check(A.insightJob);check(A.insightJob.cursor<=6)
    local r=finish();eq(r.priceBasis,'starting');eq(#r.pricePoints,1);eq(r.pricePoints[1].price,1000.5);eq(r.pricePoints[1].samples,2000);eq(r.lastAsk.price,2000)
    eq(r.samples,0);eq(#M.history[A.Key(T.key(101))].points,2000);eq(finish(),r);check(not A.insightJob);eq(#T.calls(),0)
end)
reset()

test("price and stock charts share a single archive row read per observation", function()
    reset()
    scan(20,1000,{price=100})
    scan(30,100,{price=200})
    while A.HistoryPending() do A.HistoryWork(A.WorkBudget(500,100)) end
    local reader, reads = A.ArchiveRow, 0
    A.ArchiveRow = function(...) reads = reads + 1; return reader(...) end
    local ok, result = pcall(finish)
    A.ArchiveRow = reader
    check(ok); eq(reads,2); eq(result.samples,2); eq(result.change,10); eq(result.lastPrice,200)
end)

test("selected item compares dated observations and reuses the provider result across repaints",function()
    reset()
    local row={key=T.key(101),name="Cloth"}
    T.setupItem(101,1,7,12)
    M:Remember(row.key,row.name,140,9)
    T.advance(30)
    local calls,age=0,10
    BootyBayBrokerAPI={VERSION=1,GetItemPrice=function(ref)
        eq(ref,101);calls=calls+1;return 160,"delivered",age
    end}
    local r=A.SelectedItemPrices(row)
    eq(r.first,r.bbb);eq(r.second,r.swmg);eq(r.bbb.at,time()-10);eq(r.swmg.price,140)
    eq(r.swmg.quantity,9);check(r.facts:find("Item level 12",1,true))
    eq(A.SelectedItemPrices(row),r);eq(calls,1)
    M:Remember(row.key,row.name,125,7)
    r=A.SelectedItemPrices(row);eq(r.first,r.swmg);eq(r.first.price,125)
    age=16;T.advance(16)
    r=A.SelectedItemPrices(row);eq(r.first,r.swmg);eq(r.swmg.at,r.bbb.at)
    age=nil;T.advance(16)
    r=A.SelectedItemPrices(row);eq(r.first,r.swmg);eq(r.bbb.at,nil)
    eq(#T.calls(),0);BootyBayBrokerAPI=nil
end)

test("selected item keeps a sold out observation and distinguishes unchecked stack prices from unit values",function()
    reset()
    local row={key=T.key(101),name="Gear"}
    BootyBayBrokerAPI={VERSION=1,GetItemPrice=function()return 100,"scan",600 end}
    M:Remember(row.key,row.name,1000,5,false,{basis="starting",source="List refresh",commodity=false})
    local r=A.SelectedItemPrices(row)
    check(r.swmg.catalogue);eq(r.first,r.bbb);eq(r.second.price,1000)
    T.advance(2);M:Remember(row.key,row.name,nil,0)
    r=A.SelectedItemPrices(row);eq(r.first,r.swmg);check(r.first.empty);eq(r.first.price,nil)
    eq(r.second.price,100);eq(#T.calls(),0);BootyBayBrokerAPI=nil
end)

test("item information passes an exact suffix and tolerates missing or unavailable providers",function()
    reset()
    local variant=T.key(101);variant.itemSuffix=-13
    local wrong="|cff00ff00|Hitem:101::::::7|h[Other variant]|h|r"
    local right="|cff00ff00|Hitem:101::::::-13|h[This variant]|h|r"
    local row={key=variant,link=wrong};local last,calls=nil,0
    BootyBayBrokerAPI={VERSION=1,GetItemPrice=function(ref) last=ref;calls=calls+1;return 150,"scan",nil end}
    local r=A.SelectedItemPrices(row);eq(last,"item:101::::::-13");eq(r.first.price,150)
    row.link=right;r=A.SelectedItemPrices(row);eq(last,right)
    local pet=T.key(101);pet.battlePetSpeciesID=44
    eq(A.SelectedItemPrices({key=pet}).bbb,nil);eq(calls,2);eq(A.BrokerItemURL({key=pet}),nil)
    M:Remember(variant,"This variant",75,5)
    for _,getter in ipairs({function() error("Provider unavailable") end,function() return nil end,function() return 0,"scan",1 end})do
        BootyBayBrokerAPI.GetItemPrice=getter;r=A.SelectedItemPrices(row)
        eq(r.bbb,nil);eq(r.first.price,75)
    end
    BootyBayBrokerAPI=nil;r=A.SelectedItemPrices(row);eq(r.bbb,nil);eq(r.first.price,75);eq(#T.calls(),0)
end)

test("offline item details expose source history and a copyable report even without BBB prices",function()
    reset()
    local row={key=T.key(4306),name="Silk Cloth"}
    local detached=A.suiteDetached
    A.SetSuiteDetached(true);A.ahOpen=false;A.OpenSuite("Shopping")
    M:Remember(row.key,row.name,189,20)
    A.SelectItemRow(row);A.RefreshSuite()
    local pane=A.suite.itemPane;local card=pane.shoppingCard
    check(card:IsShown());eq(card.price:GetText(),A.Money(189));check(card.head:GetText():find("SWMG",1,true))
    card.brokerLink.scripts.OnClick();check(card.urlField:GetText():find("/4306/silk-cloth",1,true))
    pane.history.scripts.OnClick()
    local v=A.suite.itemView
    check(v:IsShown());check(v.caption:GetText():find("SWMG unit ask",1,true))
    check(v.facts:GetText():find("Last seen stock 20",1,true));check(not v.brokerMarket:IsShown())
    v.brokerLink.scripts.OnClick(v.brokerLink)
    check(v.urlField:GetText():find("https://bootybaybroker.com/forever/item/4306/silk-cloth",1,true));check(v.urlField:IsShown())
    local cmd
    BootyBayBrokerAPI={VERSION=1,GetItemPrice=function()return nil end}
    SlashCmdList.ACECONSOLE_BBB=function(input)cmd=input end;SLASH_ACECONSOLE_BBB1="/bbb"
    A.RefreshItemPriceCaption(v);check(v.brokerMarket:IsShown());v.brokerMarket.scripts.OnClick(v.brokerMarket)
    eq(cmd,"market Silk Cloth");eq(#T.calls(),0)
    SlashCmdList.ACECONSOLE_BBB=nil;SLASH_ACECONSOLE_BBB1=nil;BootyBayBrokerAPI=nil
    A.HideItemHistory();A.ahOpen=true;A.SetSuiteDetached(detached==true)
end)

test("full scan prices show up on the first Shopping item click before an offer is selected",function()
    reset();T.setupItem(101,1,7,10)
    local row={key=T.key(101),name="Test Vest"}
    scan(8,120,{price=220});finish()
    for _=1,500 do local index=A.SavedMarketIndex();if not index or index.ready then break end;A.BackgroundTick() end
    BootyBayBrokerAPI={VERSION=1,GetItemPrice=function()return 290,"scan",900 end}
    local r=A.SelectedItemPrices(row);eq(r.first,r.swmg);eq(r.first.price,220);eq(r.swmg.quantity,8)
    A.OpenSuite("Shopping");M:OpenListings(row);A.RefreshSuite()
    local pane=A.suite.itemPane
    eq(A.suite.selected,nil);check(pane.shoppingCard:IsShown());eq(pane.shoppingCard.row.key.itemID,101)
    local card=pane.shoppingCard
    eq(card.price:GetText(),A.Money(220));eq(card.comparison.title:GetText(),"BBB value")
    check(card.comparison.value:IsShown());eq(card.comparison.value:GetText(),A.Money(290))
    eq(card.week.title:GetText(),"7-day median");eq(card.month.title:GetText(),"30-day median")
    BootyBayBrokerAPI.GetItemPrice=function()return 320,"delivered",1 end
    A.RefreshSuite();eq(card.price:GetText(),A.Money(320));eq(card.comparison.title:GetText(),"SWMG scan")
    eq(card.comparison.value:GetText(),A.Money(220))
    BootyBayBrokerAPI=nil;A.RefreshSuite();check(not card.comparison.title:IsShown());check(not card.comparison.value:IsShown())
    pane.history.scripts.OnClick()
    eq(A.suite.itemView.item.key.itemID,101)
    BootyBayBrokerAPI=nil
    A.HideItemHistory()
end)
test("Shopping price overview plots comparable changes and clears stale fields when the item changes",function()
    reset();A.OpenSuite("Shopping");A.SaveViewChoice("marketDays",7)
    local row={key=T.key(101),name="Cloth"}
    scan(50,86400,{price=100});scan(40,300,{price=80});T.setupItem(101,1,7,10)
    A.SelectItemRow(row);finish(row.key,7);A.RefreshSuite()
    local pane=A.suite.itemPane;local card=pane.shoppingCard
    check(card:IsShown());eq(T.plain(card.change:GetText()),"-20.0%");check(card.chart.dot:IsShown())
    check(card.chart.low:GetText()~="" and card.chart.high:GetText()~="");check(card.chart.lines[1]:IsShown())
    eq(card.afterFee.value:GetText(),A.Money(76));eq(card.stock.title:GetText(),"Listed units");eq(card.stock.value:GetText(),"40")
    eq(card.salesPerDay.value:GetText(),"0");eq(card.week.value:GetText(),A.Money(A.PriceStats(row.key).median7))
    eq(card.month.value:GetText(),A.Money(A.PriceStats(row.key).median30));eq(card.price.faTextRole,"title")
    local savedRealm=GetRealmName;GetRealmName=function()return "" end
    A.RefreshSuite();check(not card.age:GetText():find("|",1,true));GetRealmName=savedRealm
    card.range.scripts.OnClick();T.choose("30 days");eq(card.range:GetText(),"30 days")
    M:Remember(row.key,row.name,nil,0);finish(row.key,30);A.RefreshSuite()
    eq(card.price:GetText(),"No listings");eq(card.change:GetText(),"--")
    pane.marketToggle.scripts.OnClick();check(pane.insights:IsShown())
    A.SelectItemRow({key=T.key(102),name="Another item"});A.RefreshSuite()
    check(card:IsShown());check(not pane.insights:IsShown());eq(card.price:GetText(),"--");eq(card.change:GetText(),"--")
    check(not card.chart.dot:IsShown());eq(#T.calls(),0)
end)
test("Companion history uses completed UTC days for the selected base item only",function()
    reset()
    local original=LibStub
    local calls=0
    local day=math.floor(time()/86400)-1
    local addon={PriceMarketByDay=function(self,id)
        calls=calls+1;eq(id,101)
        return {[1]=17,[8]=60,[10]=0,[11]=math.huge,[13]=80,[14]=100},day
    end}
    LibStub={GetLibrary=function(_,name) if name=="AceAddon-3.0" then
        return {GetAddon=function(_,id) if id=="BootyBayBroker" then return addon end end}
    end end}
    local key=T.key(101)
    eq(A.BrokerDailyHistory(key,7),nil);eq(calls,0)
    A.SaveViewChoice("brokerHistory",true)
    local series=A.BrokerDailyHistory(key,7)
    eq(#series.points,3);eq(series.first,(day-6)*86400);eq(series.last,day*86400)
    eq(series.low,60);eq(series.high,100)
    eq(A.BrokerDailyHistory(key,7),series);eq(calls,1)
    T.advance(16);eq(A.BrokerDailyHistory(key,7),series);eq(calls,2)
    local variant=T.key(101);variant.itemSuffix=3
    eq(A.BrokerDailyHistory(variant,7),nil);eq(calls,2)
    eq(#A.BrokerDailyHistory(key,30).points,4)
    addon.PriceMarketByDay=function()return {50,60,70},day+2 end
    eq(A.BrokerDailyHistory(key,30),nil)
    addon.PriceMarketByDay=function()error("unavailable")end
    eq(A.BrokerDailyHistory(key,30),nil)
    LibStub=nil;eq(A.BrokerDailyHistory(key,30),nil)
    A.SaveViewChoice("brokerHistory",false);LibStub=original
end)
test("Shopping and expanded charts show Companion values without recording them as auction observations",function()
    reset();local original=LibStub
    local day=math.floor(time()/86400)-1
    local addon={PriceMarketByDay=function(self,id)
        if id==101 then return {[10]=50,[13]=80,[14]=100},day end
    end}
    LibStub={GetLibrary=function(_,name) if name=="AceAddon-3.0" then return {GetAddon=function()return addon end} end end}
    A.OpenSuite("Settings");local f=A.suite
    f.brokerHistory.scripts.OnClick();eq(A.ViewChoice("brokerHistory"),true)
    A.OpenSuite("Shopping")
    local row={key=T.key(101),name="Cloth"}
    A.SelectItemRow(row);finish(row.key,7);A.RefreshSuite()
    local card=f.itemPane.shoppingCard
    eq(card.chart.empty:GetText(),"");eq(card.week.title:GetText(),"7-day median")
    eq(T.plain(card.change:GetText()),"+100.0%");eq(#card.chart.brokerDots,3);eq(#card.chart.brokerLines,1)
    check(card.chart.brokerDots[3]:IsShown());check(not card.chart.dot:IsShown())
    A.ShowPriceHistory(row)
    local v=f.itemView
    eq(v.empty:GetText(),"");check(v.legend:GetText():find("BBB daily",1,true));eq(#v.points,0)
    check(v.plot.brokerDots[3]:IsShown());eq(v.plot.brokerDots[3].pointData.price,100)
    A.HideItemHistory();M:Remember(row.key,row.name,200,10)
    finish(row.key,7);A.RefreshSuite();check(card.chart.dot:IsShown());eq(card.price:GetText(),A.Money(200))
    check(card.chart.brokerDots[1]:IsShown());eq(#A.PriceHistory(row.key,nil,"unit",true),1)
    addon.PriceMarketByDay=function()return nil end
    A.RefreshSuite();check(not card.chart.brokerDots[1]:IsShown());check(card.chart.dot:IsShown())
    addon.PriceMarketByDay=function()return {[10]=50,[13]=80,[14]=100},day end
    A.RefreshSuite();check(card.chart.brokerDots[1]:IsShown())
    A.OpenSuite("Settings");f.brokerHistory.scripts.OnClick();eq(A.ViewChoice("brokerHistory"),false)
    A.OpenSuite("Shopping");A.SelectItemRow(row);finish(row.key,7);A.RefreshSuite()
    check(not card.chart.brokerDots[1]:IsShown());check(card.chart.dot:IsShown())
    LibStub=original
end)
reset()
