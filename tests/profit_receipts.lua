local T=...
local A,M,test,eq,check=T.A,T.M,T.test,T.eq,T.check
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history}
    A.homeCache,A.homeJob,A.profitLossCache=nil,nil,nil;A.Mailbox.job=nil
    A.Profession.craftRun=nil;A.Profession:State()
end
local function home()
    A.OpenSuite('Home')
    for _=1,20000 do A.BackgroundTick();if not A.homeJob and not A.HistoryPending() then break end end
    A.RefreshSuite();return A.suite.home,A.HomeData()
end
local function buy(id,qty,total,name)
    A.RecordTrade({kind='commodity',key=T.key(id),name=name or 'Item '..id,quantity=qty,total=total})
end

test('home labels missing sale costs instead of plotting unknown profit as zero',function()
    reset();A.AddLedger({kind='Sale',name='Potion',quantity=3,proceeds=1000,cash=1100})
    local v,m=home();eq(m.netSales,1000);eq(m.valued,0)
    eq(T.plain(v.cards[1].value:GetText()),'Costs missing');check(v.chartEmpty:IsShown())
    check(v.chartEmpty:GetText():find('Accounting > Transactions',1,true));check(T.plain(v.chartEmpty:GetText()):find('10s',1,true))
    eq(v.low:GetText(),'');eq(v.high:GetText(),'')
    for _,dot in ipairs(v.points)do check(not dot:IsShown())end
    eq(A.ProfitLoss(7).profit,0);eq(#T.calls(),0)
end)

test('home preserves known zero profit and shows gaps for days with only unknown costs',function()
    reset();local now=time()
    A.AddLedger({kind='Sale',profit=0,proceeds=500,cash=500,at=now,quantity=1})
    A.AddLedger({kind='Sale',proceeds=900,cash=900,at=now-86400,quantity=1})
    local v,m=home();eq(m.valued,1);eq(m.todayValued,1)
    check(not v.chartEmpty:IsShown());eq(T.plain(v.cards[1].value:GetText()),T.plain(A.PlainMoney(0)))
    check(v.points[7]:IsShown());check(not v.points[6]:IsShown());check(not v.lines[6] or not v.lines[6]:IsShown())
    eq(#T.calls(),0)
end)

test('correcting a historical sale cost refreshes home without changing recorded revenue',function()
    reset();local e=A.AddLedger({kind='Sale',name='Potion',quantity=1,proceeds=1000,cash=1100})
    local v=home();check(v.chartEmpty:IsShown());check(A.SetLedgerCost(e,400));v=home()
    check(not v.chartEmpty:IsShown());eq(A.HomeData().today,600);eq(A.HomeData().netSales,1000);eq(e.cash,1100)
end)

test('sale invoices can use unique recorded item costs when the posting receipt is absent',function()
    reset();buy(101,3,600,'Potion')
    local e=A.RecordSale({name='Potion',quantity=2,gross=1200,fee=60,deposit=20})
    eq(e.cost,400);eq(e.profit,740);eq(A.Key(e.key),A.Key(T.key(101)))
    eq(A.features.ledger[1].remaining,1);eq(e.cash,1160);eq(#T.calls(),0)
end)

test('sale cost fallback rejects ambiguous names and does not reuse consumed or future costs',function()
    reset();buy(101,1,200,'Vest');buy(102,1,300,'Vest')
    local e=A.RecordSale({name='Vest',quantity=1,gross=1000,fee=50,deposit=0})
    eq(e.cost,nil);eq(e.key,nil);eq(A.features.ledger[1].remaining,1);eq(A.features.ledger[2].remaining,1)
    reset();buy(101,1,200,'Potion')
    e=A.RecordSale({name='Potion',quantity=1,gross=1000,fee=50,deposit=0});eq(e.cost,200)
    e=A.RecordSale({name='Potion',quantity=1,gross=1000,fee=50,deposit=0});eq(e.cost,nil)
    reset();buy(101,1,200,'Potion');A.features.ledger[1].at=time()+1
    e=A.RecordSale({name='Potion',quantity=1,gross=1000,fee=50,deposit=0});eq(e.cost,nil)
end)

test('Forever localized bid confirmation records the submitted buyout once',function()
    reset();local old=ERR_AUCTION_BID_PLACED;ERR_AUCTION_BID_PLACED='Bid accepted by the auction house.'
    local r=T.marketSearch(101,false,{T.itemOffer(901,1000,2)})
    M:Buy(r.rows[1],2,0);check(M.pending and M.pending.state=='waiting')
    T.event('CHAT_MSG_SYSTEM',ERR_AUCTION_BID_PLACED)
    check(not M.pending);eq(#A.features.ledger,1);eq(A.features.ledger[1].unitCost,500)
    eq(A.budgetSpent,1000);T.event('ITEM_PURCHASED',101);T.event('CHAT_MSG_SYSTEM',ERR_AUCTION_BID_PLACED)
    eq(#A.features.ledger,1);ERR_AUCTION_BID_PLACED=old
end)

test('generic bid messages never confirm reviews commodities or unrelated actions',function()
    reset();local old=ERR_AUCTION_BID_PLACED;ERR_AUCTION_BID_PLACED='Bid accepted.'
    for _,p in ipairs({{kind='item',state='review',action='PlaceBid',call={action='PlaceBid'}},
        {kind='commodity',state='waiting',action='ConfirmCommoditiesPurchase',call={action='ConfirmCommoditiesPurchase'}},
        {kind='item',state='waiting',action='PlaceBid'},
        {kind='item',state='waiting',action='Other',call={action='Other'}}})do
        M.pending=p;T.event('CHAT_MSG_SYSTEM',ERR_AUCTION_BID_PLACED);eq(M.pending,p)
    end
    M.pending=nil;eq(#A.features.ledger,0);ERR_AUCTION_BID_PLACED=old
end)

test('trade success reaches accounting before unrelated profession observers can fail',function()
    reset();local r=T.marketSearch(10940,true,{{unitPrice=100,quantity=20}})
    M:Buy(r.rows[1],5,100);T.event('COMMODITY_PRICE_UPDATED',100,500)
    check(M.pending and M.pending.state=='waiting')
    local observer=A.Profession.Event
    A.Profession.Event=function(self,event,...)if event=='COMMODITY_PURCHASE_SUCCEEDED' then error('observer failed')end;return observer(self,event,...)end
    local ok=pcall(T.event,'COMMODITY_PURCHASE_SUCCEEDED');A.Profession.Event=observer
    check(not ok);eq(#A.features.ledger,1);eq(A.features.ledger[1].cash,-500);check(not M.pending)
    T.event('COMMODITY_PURCHASE_SUCCEEDED');eq(#A.features.ledger,1)
end)

test('known part of a sale uses actual net proceeds in every profit report, with one manual override',function()
    reset();buy(101,2,600,'Flask')
    local e=A.RecordSale({key=T.key(101),name='Flask',quantity=3,gross=1500,fee=75,deposit=200})
    local profit,complete=A.RealizedResult(e)
    eq(profit,350);eq(complete,false);eq(A.LedgerTotals().profit,350)
    local _,m=home();eq(m.today,350);eq(m.unknown,1);eq(m.sales,1)
    local report=A.ProfitLoss(7);eq(report.profit,350);eq(report.soldCost,600);eq(report.saleNet,1425)
    local week=A.NewSaleProfitWeek(time());A.AccumulateSaleProfitWeek(week,e)
    eq(week.profit,350);eq(week.unknown,1)
    check(A.SetLedgerCost(e,900));eq(A.RealizedResult(e),525);eq(A.LedgerTotals().profit,525)
    eq(A.RealizedResult({kind='Sale',quantity=3,knownQuantity=2,knownCost=600,proceeds=1426,fee=75}),nil)
end)

local function post(q,id,price)
    A.RecordTrade({kind='post',row={key=T.key(101),name='Flask'},quantity=q,price=price or 500,deposit=10,duration=1},id)
end
local function settle(q)
    return A.RecordSale({name='Flask',quantity=q,gross=q*500,deposit=10,fee=q*25})
end
T.clockTest('a sold item collected after midnight stays on the sale day even with alerts off',function()
    reset();A.options.saleAlerts=false
    local midnight=A.LocalMidnight(time(),1)
    T.advance(midnight-time()-600);buy(101,1,100,'Flask');post(1,400)
    local enum=Enum;Enum={AuctionHouseNotification={AuctionSold=4}}
    T.advance(60);local sold=time()
    A.AuctionSaleAlert('AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION',4,'Flask',400)
    A.AuctionSaleAlert('AUCTION_HOUSE_SHOW_NOTIFICATION',4,'Flask')
    Enum=enum;eq(#A.features.saleMoments,1);eq(A.LedgerTotals().sales,0)
    T.advance(9*3600);buy(101,1,190,'Flask')
    local e=settle(1);eq(e.at,sold);eq(e.recordedAt,time());eq(e.profit,375);eq(#A.features.saleMoments,0)
    local _,m=home();eq(m.today,0);eq(m.sales,0);eq(m.buckets[6].profit,375)
    local report=A.NewProfitReport(7,time(),true);A.AccumulateProfit(report,e)
    eq(report.daily[#report.daily-1].profit,375);eq(report.daily[#report.daily].profit,0)
    eq(A.RecordedCost(T.key(101),1),190)
end)
T.clockTest('offline listings spanning midnight never invent a sale day or borrow a later purchase',function()
    reset();T.advance(A.LocalMidnight(time(),1)-time()-2400)
    post(1,55);T.advance(7200);buy(101,1,190,'Flask')
    local e=settle(1);eq(e.at,time());eq(e.cost,nil);eq(A.RecordedCost(T.key(101),1),190)
    reset();T.advance(A.LocalMidnight(time(),1)-time()-10800)
    buy(101,1,200,'Flask');post(1,44);local day=date('%Y-%m-%d',time())
    T.advance(18000);e=settle(1);eq(date('%Y-%m-%d',e.at),day);eq(e.profit,275)
end)
T.clockTest('sold portions seen in owned listings stay on their first observed day',function()
    reset();buy(101,2,200,'Flask');post(2,88)
    local when=time();local row={quantity=1}
    A.ObserveSoldPortion(A.features.posts[1],'part1',row,500,when)
    T.advance(86400);A.ObserveSoldPortion(A.features.posts[1],'part1',row,500,time())
    eq(settle(1).at,when);eq(settle(1).at,when+7200)
end)
test('cancelled remainder releases only unsold units while a partial payout is pending',function()
    reset();buy(101,1,100,'Flask');buy(101,2,400,'Flask');post(3,15)
    eq(A.RecordedCost(T.key(101),1),nil)
    A.RecordTrade({kind='cancel',row={key=T.key(101),auctionID=15,quantity=2},cost=0})
    eq(A.RecordedCost(T.key(101),2),400);eq(settle(1).cost,100);eq(A.RecordedCost(T.key(101),2),400)
end)
test('old active flags cannot take costs from a new posting with the same price',function()
    reset()
    local state=A.FeatureState()
    state.posts[1]={status='Active',name='Flask',key=T.key(101),remaining=1,price=500,deposit=10,at=time()-5*86400,auctionID=66}
    buy(101,1,160,'Flask');post(1,67);buy(101,1,320,'Flask')
    local e=settle(1);eq(e.cost,160);eq(state.posts[1].remaining,1);eq(A.RecordedCost(T.key(101),1),320)
end)
test('sale receipts follow auction IDs when the same item has two posted costs',function()
    reset();buy(101,1,100,'Flask');post(1,92);buy(101,1,220,'Flask');post(1,93)
    A.RememberSaleTime({name='Flask',itemID=101,quantity=1,auctionID=93,stamp=time()})
    eq(settle(1).cost,220);eq(settle(1).cost,100);eq(A.RecordedCost(T.key(101),1),nil)
end)
T.reset()
