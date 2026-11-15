local T=...
local A,M,P,test,eq,check,near=T.A,T.M,T.A.Profession,T.test,T.eq,T.check,T.near
local primary=M.scope
local function reset()
    M.scope=primary;T.reset();T.bag(nil);M.history={};A.db.history={[primary]=M.history};A.db.lists={Default={}};M.listName='Default'
    A.salesSummaryCache=nil
end
local function calls(name)
    local n=0;for _,c in ipairs(T.calls())do if c.name==name then n=n+1 end end;return n
end
local function sale(key,quantity,profit,at)
    return A.AddLedger({kind='Sale',key=key,name='Sample',quantity=quantity,proceeds=quantity*100,fee=0,profit=profit,at=at})
end
test('shared sales summaries keep variants unmatched invoices and unknown costs distinct',function()
    reset();local key=T.key(101);local other=T.key(101);other.itemSuffix=2
    sale(key,4,100);sale(key,5,200);sale(key,5,nil);sale(other,50,300);sale(nil,1000,nil)
    A.AddLedger({kind='Expiration',key=key,profit=-10});A.AddLedger({kind='Cancellation',key=key,cash=-5})
    local metrics=P:SalesMetrics(key,7);eq(metrics.sold,14);eq(metrics.sales,3);eq(metrics.perDay,2);eq(metrics.batch,14);eq(metrics.expires,1);eq(metrics.cancels,1)
    eq(P:SalesMetrics(other,7).sold,50);eq(P:SalesMetrics(T.key(999),7).sold,0)
    local selected;for _,r in ipairs(A.PerformanceRows(7))do if r.groupKey==A.Key(key)then selected=r end end
    eq(selected.profit,285);eq(selected.unknown,2);eq(selected.quantity,14)
    metrics.sold=999;eq(P:SalesMetrics(key,7).sold,14);eq(#T.calls(),0)
end)
test('sales cache invalidates immediately for added records corrected costs and ledger replacement',function()
    reset();local entry=sale(T.key(101),1,nil);local first=A.SalesSummary(30)
    eq(A.SalesSummary(30),first);eq(first.rows[1].unknown,1)
    A.SetLedgerCost(entry,40);local updated=A.SalesSummary(30);check(updated~=first);eq(updated.rows[1].profit,60);eq(updated.rows[1].unknown,0)
    sale(T.key(101),2,80);updated=A.SalesSummary(30);eq(updated.rows[1].quantity,3)
    A.features.ledger={};eq(#A.PerformanceRows(30),0);eq(P:SalesMetrics(T.key(101),30).sold,0)
end)
test('consumed cost lots update held-stock age without waiting for another transaction',function()
    reset();local key=T.key(101)
    A.AddLedger({kind='Purchase',key=key,quantity=1,remaining=1,unitCost=100,at=time()-40*86400})
    A.AddLedger({kind='Purchase',key=key,quantity=2,remaining=2,unitCost=200,at=time()-10*86400})
    eq(P:SalesMetrics(key,7).age,40);local summary=A.SalesSummary(7)
    eq(A.CostLots(key,1,false),100);eq(A.SalesSummary(7),summary)
    eq(A.TakeRecordedCost(key,1),100);eq(P:SalesMetrics(key,7).age,10);check(A.SalesSummary(7)~=summary)
    eq(A.TakeRecordedCost(key,2),400);eq(P:SalesMetrics(key,7).oldest,nil)
end)
test('sales ranges expire exactly at their boundaries and retain at most two session summaries',function()
    reset();sale(T.key(101),1,20,time()-7*86400)
    eq(P:SalesMetrics(T.key(101),7).sold,1);T.advance(1);eq(P:SalesMetrics(T.key(101),7).sold,0)
    eq(P:SalesMetrics(T.key(101),30).sold,1)
    for _,days in ipairs({1,7,30,90,1})do A.SalesSummary(days)end
    local count=0;for _ in pairs(A.salesSummaryCache.ranges)do count=count+1 end;eq(count,2);eq(#A.salesSummaryCache.order,2)
    check(not A.db.salesSummaryCache and not A.features.salesSummaryCache)
    T.advance(91*86400);eq(#A.PerformanceRows(90),0)
end)
test('sales summaries isolate characters and refresh after normal retention pruning',function()
    reset();sale(T.key(101),2,100);local first=A.SalesSummary(30)
    M.scope=primary..'-alt';A.InitFeatures();sale(T.key(101),9,500);eq(P:SalesMetrics(T.key(101),30).sold,9)
    M.scope=primary;A.InitFeatures();eq(P:SalesMetrics(T.key(101),30).sold,2)
    A.PruneFeatureHistory(time()+1);eq(#A.PerformanceRows(30),0);check(A.SalesSummary(30)~=first)
end)
test('large ledgers aggregate once for repeated per-item metrics and report refreshes',function()
    reset();local state=A.FeatureState()
    for i=1,20000 do state.ledger[i]={at=time(),kind='Sale',key=T.key(100+i%200),name='Sample',quantity=1,proceeds=100,profit=20,fee=0}end
    local original=A.RealizedResult;local visits=0;A.RealizedResult=function(e)visits=visits+1;return original(e)end
    local report=A.SalesSummary(30);eq(visits,20000);eq(#report.rows,200)
    for i=1,200 do eq(P:SalesMetrics(T.key(100+i%200),30).sold,100);eq(A.PerformanceRows(30),report.rows)end
    eq(visits,20000);A.RealizedResult=original;eq(#T.calls(),0)
end)
local function shopping()
    reset();T.setupItem(101,2,4,10);A.OpenSuite('Shopping')
    local row={key=T.key(101),name='Sample vest',price=1000,quantity=1,savedEstimate=true}
    M.rows,M.view={row},'savedCatalogue';M.savedBrowse=nil;A.SelectItemRow(row)
    T.scan.listings(101,{T.itemOffer(11,1000,1)},false,true)
    return A.suite,row
end
local function openShopping(f)A.RefreshSuite();f.rows[1].scripts.OnClick(f.rows[1])end
local function searchResult()T.tick();T.event('ITEM_SEARCH_RESULTS_UPDATED',T.key(101))end
test('shopping checks saved items then buys the selected live auction directly',function()
    local f=shopping();check(not f.buy:IsShown());eq(#T.calls(),0)
    openShopping(f);check(M.job);check(not M.pending);searchResult()
    eq(M.view,'offers');eq(f.selected,nil);eq(f.buy:GetText(),'Buy now');check(not f.buy.enabled);eq(calls('buyItem'),0)
    A.SelectItemRow(M.rows[1]);check(f.buy.enabled);f.buy.scripts.OnClick();searchResult()
    eq(M.pending.state,'waiting');eq(M.pending.total,1000);eq(calls('buyItem'),1);check(not f.review:IsShown())
    M:Confirm();eq(calls('buyItem'),1)
end)
test('empty live listings provide a targeted refresh without repeating a market scan',function()
    local f=shopping();T.scan.listings(101,{},false,true);openShopping(f);searchResult()
    eq(#M.rows,0);eq(f.buy:GetText(),'Buy now');check(not f.buy.enabled);check(f.refreshList.enabled,'Refresh was disabled');check(f.empty:GetText():find('No available listings',1,true),f.empty:GetText())
    f.refreshList.scripts.OnClick();check(M.job and M.job.key.itemID==101);searchResult()
    check(not A.Scanner:Busy());eq(calls('buyItem'),0);eq(calls('startPurchase'),0);check(not M.pending)
end)

test('Shopping buy submits before altering its clicked button and keeps the whole-auction price',function()
    local f=shopping();openShopping(f);searchResult();A.SelectItemRow(M.rows[1])
    local old=C_AuctionHouse.PlaceBid;local sent=0
    C_AuctionHouse.PlaceBid=function(id,cost)
        check(f.buy.enabled);eq(f.buy:GetText(),'Buy now');check(not f.review:IsShown() and not f.reviewShade:IsShown())
        eq(cost,1000);sent=sent+1;return old(id,cost)
    end
    local ok,err=pcall(f.buy.scripts.OnClick);C_AuctionHouse.PlaceBid=old;check(ok,err)
    eq(sent,1);check(not f.buy.enabled);eq(M.pending.state,'waiting')
end)
test('stale Shopping offers use header refresh before a separate buy click',function()
    local f=shopping();openShopping(f);searchResult();A.SelectItemRow(M.rows[1]);T.advance(61);A.RefreshSuite()
    eq(f.buy:GetText(),'Buy now');check(not f.buy.enabled);f.buy.scripts.OnClick();check(not M:Busy());eq(calls('buyItem'),0)
    f.refreshList.scripts.OnClick();searchResult()
    check(f.buy.enabled);eq(f.selected.auctionID,11);eq(calls('buyItem'),0);check(not M.pending)
end)
test('commodity Shopping checks prices without requesting a purchase until a live offer is reviewed',function()
    reset();T.setupItem(10940,1,7,1);A.OpenSuite('Shopping');local f=A.suite
    local row={key=T.key(10940),name='Dust',quantity=20,price=100,savedEstimate=true};M.rows,M.view={row},'savedCatalogue';M.savedBrowse=nil;A.SelectItemRow(row)
    T.scan.listings(10940,{{unitPrice=100,quantity=20}},true,true)
    f.buyQty:SetText('2');f.maximum:SetText('0');openShopping(f);T.tick();T.event('COMMODITY_SEARCH_RESULTS_UPDATED',10940)
    eq(calls('startPurchase'),0);eq(M.view,'offers');check(not M.pending)
    A.SelectItemRow(M.rows[1]);f.buy.scripts.OnClick();eq(calls('startPurchase'),1)
    T.event('COMMODITY_PRICE_UPDATED',100,200);eq(M.pending.state,'waiting');eq(M.pending.total,200);eq(calls('confirmPurchase'),1)
    M:Confirm();eq(calls('confirmPurchase'),1)
end)
test('Shopping actions respect busy closed-AH and own-auction guards',function()
    local f=shopping();M.job={};A.RefreshSuite();check(not f.buy.enabled);f.buy.scripts.OnClick();eq(#T.calls(),0)
    M.job=nil;A.ahOpen=false;A.RefreshSuite();check(not f.buy.enabled);f.buy.scripts.OnClick();eq(#T.calls(),0)
    check(f.detail:GetText():find('Open the auction house',1,true));A.ahOpen=true
    M.rows={{key=T.key(101),name='Own vest',price=1000,quantity=1,total=1000,auctionID=11,serial=M.serial,seen=time(),own=true}}
    M.view='offers';A.SelectItemRow(M.rows[1]);check(not f.buy.enabled);f.buy.scripts.OnClick();eq(#T.calls(),0);check(not M.pending)
end)
test('Shopping empty-state guidance distinguishes lists from retained price searches',function()
    reset();A.OpenSuite('Shopping');M.rows,M.view={},'saved';A.RefreshSuite();check(A.suite.empty:GetText():find('shopping list is empty',1,true))
    M.view='savedCatalogue';M.savedBrowse=nil;A.RefreshSuite();check(A.suite.empty:GetText():find('No recorded items match',1,true))
    T.archivePrice(1000);M.rows={};A.RefreshSuite();check(A.suite.empty:GetText():find('retained scans and live checks',1,true));eq(#T.calls(),0)
end)
reset()
