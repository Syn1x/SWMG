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
local function sold(i,n)
    local p=A.features.posts[i]
    A.ObserveSoldPortion(p,'sold'..i,{quantity=n},p.price*n,time())
end
T.clockTest('combined payout after midnight uses observed listing costs once and leaves unsold stock intact',function()
    reset();T.advance(A.LocalMidnight(time(),1)-time()-1800)
    buy(101,2,300,'Flask');post(2,91);buy(101,2,420,'Flask');post(2,92)
    buy(101,5,1750,'Flask');post(5,93);buy(101,3,300,'Flask')
    sold(1,2);sold(2,1);local when=time()
    A.RememberSaleTime({name='Flask',itemID=101,quantity=2,auctionID=91,stamp=when})
    T.advance(3600)
    local e=settle(3)
    eq(e.cost,510);eq(e.profit,915);eq(e.cash,1435);eq(e.at,when);eq(e.recordedAt,time())
    eq(A.features.posts[1].status,'Sold');eq(A.features.posts[2].remaining,1);eq(A.features.posts[3].remaining,5)
    eq(#A.features.saleMoments,0);eq(A.RecordedCost(T.key(101),3),300)
    eq(settle(1).cost,210);eq(A.features.posts[2].remaining,0)
end)
test('exact simultaneous listings cover a combined invoice without a prior owned scan',function()
    reset();buy(101,3,450,'Flask');post(2,91);post(1,92)
    local e=settle(3);eq(e.cost,450);eq(e.profit,975)
    eq(A.features.posts[1].remaining,0);eq(A.features.posts[2].remaining,0)
end)
T.clockTest('two prior-day auction notices date a combined payout before the next morning owned scan',function()
    reset();T.advance(A.LocalMidnight(time(),1)-time()-600)
    buy(101,2,300,'Flask');post(1,91);post(1,92)
    local when=time()
    for id=91,92 do A.RememberSaleTime({name='Flask',itemID=101,quantity=1,auctionID=id,stamp=when}) end
    T.advance(3600);sold(1,1);sold(2,1)
    local e=settle(2);eq(e.at,when);eq(e.saleClock,'Sale notification');eq(e.profit,650)
end)
test('unresolved splits never take inventory from a different order or combine auction houses',function()
    reset();buy(101,6,600,'Flask');post(1,91);post(1,92)
    A.features.posts[1].neutral=true;sold(1,1);sold(2,1)
    local e=settle(2);eq(e.cost,nil);eq(e.profit,nil);eq(A.RecordedCost(T.key(101),4),400)
    eq(A.features.posts[1].remaining,1);eq(A.features.posts[2].remaining,1)
    e=settle(3);eq(e.profit,nil);eq(A.RecordedCost(T.key(101),4),400)
end)
test('a one copper difference never beats an exact unit price',function()
    reset();buy(101,1,100,'Flask');post(1,91,499);buy(101,1,200,'Flask');post(1,92)
    eq(settle(1).cost,200);eq(A.features.posts[1].remaining,1)
end)
test('a pending return the size of a merged payout does not mask simultaneous new listings',function()
    reset();buy(101,3,300,'Flask');post(3,90)
    A.MarkPostedRemoval({auctionID=90,quantity=3})
    buy(101,3,660,'Flask');post(1,91);post(2,92)
    eq(settle(3).cost,660)
    A.ReleaseReturnedItem(A.features,T.key(101),3,true)
    eq(A.RecordedCost(T.key(101),3),300)
end)
test('a confirmed auction ID wins over a pending return for both single and grouped alternatives',function()
    for _,n in ipairs({1,2}) do
        reset();buy(101,n,n*110,'Flask');post(n,90)
        A.MarkPostedRemoval({auctionID=90,quantity=n})
        buy(101,n,n*260,'Flask')
        for i=1,n do post(1,90+i) end
        A.RememberSaleTime({name='Flask',itemID=101,quantity=n,auctionID=90,stamp=time()})
        eq(settle(n).cost,n*110)
        eq(A.features.posts[2].remaining,1)
    end
end)
test('pending removal cannot take the costs of a different same-price sale',function()
    reset();buy(101,1,110,'Flask');post(1,90)
    A.MarkPostedRemoval({auctionID=90,quantity=1})
    buy(101,1,260,'Flask');post(1,91);eq(settle(1).cost,260)
    A.ReleaseReturnedItem(A.features,T.key(101),1,true)
    eq(A.RecordedCost(T.key(101),1),110)
end)
test('cold cancellation links resolve one verified item level but never guess between two levels',function()
    reset()
    local function listed(level,id)
        local key=T.key(101);key.itemLevel=level
        A.AddLedger({kind='Craft output',key=key,quantity=1,remaining=1,unitCost=100})
        A.RecordTrade({kind='post',row={key=key,name='Flask'},quantity=1,price=500,deposit=10,duration=1},id)
        A.MarkPostedRemoval({auctionID=id,quantity=1})
        return key
    end
    local k=listed(60,1)
    A.ReleaseReturnedItem(A.features,A.BasicKey(101),1,true)
    eq(A.TakeRecordedCost(k,1),100)
    listed(60,2);listed(55,3)
    A.ReleaseReturnedItem(A.features,A.BasicKey(101),1,true)
    eq(A.RecordedCost(k,1),nil);eq(A.costChecks.returns,1)
end)
test('matching cancellation returns release one set of held costs per receipt before repost',function()
    reset();buy(101,1,110,'Flask');post(1,90);A.features.posts[1].pendingReturn=1
    buy(101,2,400,'Flask');post(1,91);post(1,92)
    for id=91,92 do A.MarkPostedRemoval({auctionID=id,quantity=1}) end
    for i=1,2 do
        A.ReleaseReturnedItem(A.features,T.key(101),1,true)
        eq(A.RecordedCost(T.key(101),i),i*200);eq(A.RecordedCost(T.key(101),i+1),nil)
    end
    eq(A.features.posts[1].remaining,1)
    post(2,94);eq(settle(2).cost,400);eq(A.RecordedCost(T.key(101),1),nil)
end)
test('a combined return does not release an observed sold portion',function()
    reset();buy(101,4,400,'Flask');post(2,91);post(2,92)
    sold(1,1);A.MarkPostedRemoval({auctionID=91,quantity=1});A.MarkPostedRemoval({auctionID=92,quantity=2})
    A.ReleaseReturnedItem(A.features,T.key(101),3,true)
    eq(A.RecordedCost(T.key(101),3),300);eq(settle(1).cost,100)
    eq(A.RecordedCost(T.key(101),3),300)
end)
local function orphan()
    local state=A.features
    state.splitInvoicesChecked=nil
    buy(101,3,450,'Flask');post(1,91);post(2,92);sold(1,1);sold(2,2)
    return A.AddLedger({kind='Sale',key=T.key(101),name='Flask',recordedAt=time(),quantity=3,proceeds=1425,
        cash=1435,refund=10,fee=75,knownQuantity=0,knownCost=0,source='Settled invoice; cost basis unknown'})
end
test('receipt repair reuses exact observed lots only once and keeps the original payment',function()
    reset();local e=orphan();local state=A.features;local count=#state.ledger
    eq(A.ReconcileSaleReceipts(state),1);eq(e.knownQuantity,3);eq(e.cost,450);eq(e.profit,975)
    eq(e.proceeds,1425);eq(e.cash,1435);eq(e.fee,75);eq(e.refund,10);eq(#state.ledger,count)
    eq(A.ReconcileSaleReceipts(state),0);eq(A.RecordedCost(T.key(101),1),nil)
    eq(A.ProfitLoss(7).profit,975);local _,m=home();eq(m.today,975);eq(m.pricedSales,1)
end)
test('historical repair skips manual and partial costs, future evidence, and ambiguous invoices',function()
    for _,variant in ipairs({'manual','partial','future','ambiguous','no observation'}) do
        reset();local e=orphan();local state=A.features
        if variant=='manual' then check(A.SetLedgerCost(e,100))
        elseif variant=='partial' then e.knownQuantity,e.knownCost=1,100
        elseif variant=='future' then e.recordedAt=time()-1
        elseif variant=='ambiguous' then local other={};for k,v in pairs(e)do other[k]=v end;A.AddLedger(other)
        else state.posts[1].soldParts=nil end
        eq(A.ReconcileSaleReceipts(state),0);eq(state.posts[1].remaining,1);eq(state.posts[2].remaining,2)
        if variant=='manual' then eq(e.cost,100) else eq(e.cost,nil) end
    end
end)
test('Home distinguishes partial profit from a full day including a partially costed stack',function()
    reset();buy(101,1,100,'Flask');settle(2)
    A.AddLedger({kind='Sale',quantity=1,name='Potion',proceeds=200,cash=200,profit=-20})
    local v,m=home();eq(m.today,355);eq(m.excludedNet,475);eq(m.sales,2);eq(m.pricedSales,1)
    check(v.cards[1].title:GetText():find('partial'));check(T.plain(v.cards[1].note:GetText()):find('1/2',1,true))
end)
T.reset()
