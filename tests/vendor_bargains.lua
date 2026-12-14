local T=...
local A,M,F,test,eq,check=T.A,T.M,T.scan,T.test,T.eq,T.check
local function reset()
    A.CloseActionMenu();T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.Mailbox.job=nil
    A.options.conservative=false
end
local function drain()for _=1,3000 do A.BackgroundTick()end end
local function seed(id,price,vendor)
    T.setupItem(id,2,4,10);F.item(id).vendor=vendor;F.item(id).name='Bargain '..id
    A.marketSnapshot[#A.marketSnapshot+1]={key=T.key(id),link='item:'..id,price=price,checked=true,quantity=20,seen=time()}
    M:Remember(T.key(id),'Bargain '..id,price,20)
end
local function rows()
    A.OpenSuite('Deals');drain();A.RefreshSuite();return A.suite.data
end
local function count(name)local n=0;for _,c in ipairs(T.calls())do if c.name==name then n=n+1 end end;return n end

test('vendor bargains rank positive vendor margins without fees rules or multi-day history',function()
    reset();seed(101,25,100);seed(102,10,150);seed(103,100,100);seed(104,100,0);seed(105,200,100)
    A.db.settings.cut=90;A.db.settings.haircut=90
    local list=rows();eq(#list,2);eq(list[1].key.itemID,102);eq(list[1].profit,140)
    eq(list[2].profit,75);eq(list[2].quantity,1);eq(list[2].supply,20);eq(#T.calls(),0)
    eq(A.DealMode(),'Vendor bargains');check(not A.suite.dealRules:IsShown());check(not A.suite.savedSearch:IsShown())
    eq(T.plain(A.suite.headers[4]:GetText()),'Vendor / item');check(A.suite.rows[1].cells[5]:GetText():find('|cff',1,true))
    A.SelectItemRow(list[1]);check(A.suite.dealListings.enabled);check(A.suite.itemPane.summary:GetText():find('no AH sale fee',1,true))
    check(A.suite.itemPane.insights.batch:GetText():find('total observed supply',1,true))
end)

test('vendor bargains use saved summary asks and label unverified bid prices',function()
    reset();T.setupItem(101,2,4,10);F.item(101).vendor=100
    T.archivePrice(nil,{checked=false,browsePrice=20,method='summary'});local list=rows()
    eq(#list,1);eq(list[1].profit,80);check(list[1].starting)
    check(T.plain(A.suite.rows[1].cells[3]:GetText()):find('From ',1,true));eq(#T.calls(),0)
end)

test('new market and explicit live quotes invalidate vendor margins including empty results',function()
    reset();T.setupItem(101,2,4,10);F.item(101).vendor=100
    T.archivePrice(20);eq(#rows(),1);T.advance(1);M:Remember(T.key(101),'Vest',120,20);eq(#rows(),0)
    T.advance(1);T.archivePrice(10);eq(rows()[1].profit,90)
    T.advance(1);M:Remember(T.key(101),'Vest',nil,0);eq(#rows(),0);eq(#T.calls(),0)
end)

test('vendor bargains reject expired unknown protected and mismatched variant prices',function()
    reset();seed(101,20,100);seed(102,20,100);seed(103,20,100)
    A.marketSnapshot[2].key.itemLevel=30;A.marketSnapshot[3].key.battlePetSpeciesID=123
    local protect=A.IsProtected;A.IsProtected=function(key)return key.itemID==101 end
    eq(#rows(),0);A.IsProtected=protect
    T.advance(A.HISTORY_SECONDS+1);eq(#rows(),0);eq(#T.calls(),0)
end)

test('quality age expiry removes cached vendor bargains without rescanning',function()
    reset();seed(101,20,100);A.SaveQuality({maxAgeHours=1,fullScan=false,minDays=0,minSamples=0})
    eq(#rows(),1);T.advance(3601);eq(#rows(),0);eq(#T.calls(),0)
end)

test('vendor analysis is bounded pauses offscreen and warm sorts reuse completed rows',function()
    reset();for id=1001,1600 do seed(id,20,100)end
    A.OpenSuite('Deals');local job=A.vendorBargainJob;check(job)
    A.VendorBargainWork(A.WorkBudget(4,100));eq(job.summary.scanned,4)
    A.OpenSuite('Shopping');drain();eq(job.summary.scanned,4)
    local list=rows();eq(#list,600);local cache=A.vendorBargainCache
    for _=1,30 do A.RefreshSuite()end;eq(A.vendorBargainCache,cache);eq(A.suite.data,list)
    A.ToggleTableSort('Deals','vendor');local sorted=A.suite.data;A.RefreshSuite();eq(A.suite.data,sorted)
    T.advance(61);A.RefreshSuite();eq(A.vendorBargainCache,cache);eq(#T.calls(),0)
end)

test('missing vendor metadata never becomes a profit and requests stay bounded',function()
    reset();for id=1001,1100 do seed(id,20,100);F.item(id).uncached=true end
    local original=C_Item.RequestLoadItemDataByID;local requested=0
    C_Item.RequestLoadItemDataByID=function()requested=requested+1 end
    eq(#rows(),0);check(requested<=4);local cache=A.vendorBargainCache;check(cache.summary.loading>0)
    for _=1,30 do A.RefreshSuite();A.BackgroundTick()end;eq(A.vendorBargainCache,cache)
    F.item(1050).uncached=false;A.itemDataRevision=(A.itemDataRevision or 0)+1
    A.RefreshSuite();local job=A.vendorBargainJob;check(job)
    A.itemDataRevision=A.itemDataRevision+1;A.RefreshSuite();eq(A.vendorBargainJob,job)
    drain();A.RefreshSuite();drain();A.RefreshSuite();eq(#A.suite.data,1);eq(A.suite.data[1].key.itemID,1050)
    C_Item.RequestLoadItemDataByID=original;eq(#T.calls(),0)
end)

test('vendor Deals mode preserves saved searches and recalculation stays local',function()
    reset();seed(101,20,100);A.OpenSuite('Shopping');A.suite.findSaved:Show()
    rows();A.suite.dealMode.scripts.OnClick();T.choose('Saved searches')
    eq(A.DealMode(),'Saved searches');check(A.suite.dealRules:IsShown());check(A.suite.savedSearch:IsShown())
    A.suite.dealMode.scripts.OnClick();T.choose('Vendor bargains');drain();A.RefreshSuite()
    A.suite.dealRefresh.scripts.OnClick();drain();A.RefreshSuite();eq(#A.suite.data,1);eq(#T.calls(),0)
    A.ahOpen=false;A.SelectItemRow(A.suite.data[1]);A.RefreshSuite();check(not A.suite.dealListings.enabled)
    A.ahOpen=true;A.OpenSuite('Shopping');check(A.suite.findSaved.shown~=false)
end)

test('vendor live listings check only the selected item and exclude own or losing buyouts',function()
    reset();seed(101,20,100);local selected=rows()[1]
    local result=T.marketSearch(101,false,{{auctionID=1,buyoutAmount=90,quantity=1,itemLink='item:101'},
        {auctionID=2,buyoutAmount=100,quantity=1,itemLink='item:101'},
        {auctionID=3,buyoutAmount=10,quantity=1,itemLink='item:101',containsOwnerItem=true}})
    F.item(101).vendor=100;A.OpenSuite('Deals');local n=count('search')
    A.OpenVendorBargain(selected);T.tick();T.event('ITEM_SEARCH_RESULTS_UPDATED',T.key(101))
    eq(A.suite.tab,'Shopping');eq(#M.rows,1);eq(M.rows[1].auctionID,1);check(M.rows[1].vendorBargain)
    eq(count('search'),n+1);check(not M.pending);eq(count('buyItem'),0);eq(count('startPurchase'),0)
    A.SelectItemRow(M.rows[1]);local card=A.suite.itemPane.shoppingCard
    check(card:IsShown());eq(card.outcome.title:GetText(),'Profit / stack');eq(card.outcome.value:GetText(),A.Money(10))
    eq(card.stock.value:GetText(),'3')
end)

test('vendor item purchases preserve fractional stack profit and require explicit confirmation',function()
    reset();local result=T.marketSearch(101,false,{{auctionID=1,buyoutAmount=3,quantity=2,itemLink='item:101'}})
    F.item(101).vendor=2;local row=result.rows[1];row.vendorBargain=true
    A.OpenSuite('Shopping');M:Buy(row,1,0);T.tick();T.event('ITEM_SEARCH_RESULTS_UPDATED',T.key(101))
    check(M.pending and M.pending.row.vendorBargain);eq(count('buyItem'),1)
    check(not A.suite.review:IsShown())
    M:Confirm();eq(count('buyItem'),1)
end)

test('vendor purchase confirmation rejects changed vendor values without placing an order',function()
    reset();local result=T.marketSearch(101,false,{{auctionID=1,buyoutAmount=90,quantity=1,itemLink='item:101'}})
    F.item(101).vendor=100;result.rows[1].vendorBargain=true;A.OpenSuite('Shopping')
    F.item(101).vendor=90;M:Buy(result.rows[1],1,0);check(not M.pending);eq(count('buyItem'),0)
    check(M.status:find('vendor profit',1,true))
end)

test('vendor commodity purchase keeps price caps and revalidates final total profit',function()
    reset();local result=T.marketSearch(10940,true,{{unitPrice=20,quantity=30}})
    F.item(10940).vendor=50;local row=result.rows[1];row.vendorBargain=true;A.OpenSuite('Shopping')
    M:Buy(row,5,49);eq(count('startPurchase'),1);check(M.pending.vendorBargain)
    F.item(10940).vendor=20;M:CommodityQuote(20,100);eq(count('confirmPurchase'),0);check(not M.pending)
    F.item(10940).vendor=50;M:Buy(row,5,49);M:CommodityQuote(20,100);M:Confirm();eq(count('confirmPurchase'),1)
end)

test('empty vendor markets settle without repeated preparing jobs or auction queries',function()
    reset();eq(#rows(),0);for _=1,30 do A.RefreshSuite();A.BackgroundTick();check(not A.vendorBargainJob)end
    eq(#T.calls(),0)
end)

test('vendor metadata retries touch only unresolved rows and preserve completed bargains',function()
    reset();seed(101,20,100);seed(102,10,100);F.item(102).uncached=true
    eq(#rows(),1);local old=A.vendorBargainCache
    F.item(102).uncached=false;A.itemDataRevision=(A.itemDataRevision or 0)+1
    A.RefreshSuite();eq(A.vendorBargainJob.retrySource,old.missing);eq(A.suite.data,old.rows)
    drain();A.RefreshSuite();eq(#A.suite.data,2);eq(A.vendorBargainCache.summary.scanned,2)
    eq(A.vendorBargainCache.summary.loading,0);eq(#T.calls(),0)
end)

test('protecting a vendor bargain invalidates the cached list without an AH request',function()
    reset();seed(101,20,100);eq(#rows(),1)
    A.SetProtected(T.key(101),true);eq(#rows(),0)
    A.SetProtected(T.key(101),false);eq(#rows(),1);eq(#T.calls(),0)
end)
