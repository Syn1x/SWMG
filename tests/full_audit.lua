local T=...
local A,M,F,test,eq,check=T.A,T.M,T.scan,T.test,T.eq,T.check
local function reset()
    T.reset();M.history={};A.db.history={[M.scope]=M.history};A.Mailbox.job=nil;T.bag(nil)
    C_TradeSkillUI=nil;GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
end
local function settle()
    for _=1,5000 do A.BackgroundTick()end
end
local function market()
    local row=T.setupItem(101,1,7,10);row.minPrice,row.totalQuantity=1000,50
    F.start({row},'summary');settle();return A.LatestMarketRecord()
end
local function commodity(waiting)
    local r=T.marketSearch(10940,true,{{unitPrice=100,quantity=20}})
    M:Buy(r.rows[1],5,100)
    if waiting then M:CommodityQuote(100,500);M:Confirm()end
    return M.pending
end
local function post()
    T.setupItem(101,2,4,10);T.bag({itemID=101,hyperlink='item:101'});M:ReadBags()
    M:PreparePost(M.bags[1],1,1000,1);M:Confirm();eq(M.pending.state,'waiting')
    return M.pending
end
test('unrelated UI errors cannot discard a sent purchase or its confirmed ledger entry',function()
    reset();local pending=commodity(true);local requests=#T.calls()
    for _,message in ipairs({'Spell is not ready yet','You are too far away','Invalid target'})do
        T.event('UI_ERROR_MESSAGE',999,message);eq(M.pending,pending)
    end
    T.event('COMMODITY_PURCHASE_SUCCEEDED');check(not M.pending);eq(A.budgetSpent,500);eq(#A.FeatureState().ledger,1)
    T.event('COMMODITY_PURCHASE_SUCCEEDED');eq(#A.FeatureState().ledger,1);eq(#T.calls(),requests)
end)
test('unrelated errors preserve unsent commodity quotes and item purchase confirmations',function()
    reset();local pending=commodity();T.event('UI_ERROR_MESSAGE',999,'Spell is not ready yet');eq(M.pending,pending)
    M:CommodityQuote(100,500);eq(M.pending.state,'waiting');M:ClearTrade()
    reset();local r=T.marketSearch(101,false,{T.itemOffer(900,1000,1)})
    M:Buy(r.rows[1],1,0);T.tick();T.event('ITEM_SEARCH_RESULTS_UPDATED',T.key(101));M:Confirm()
    pending=M.pending;T.event('UI_ERROR_MESSAGE',999,'Invalid target');eq(M.pending,pending)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',900);eq(A.budgetSpent,1000);eq(#A.FeatureState().ledger,1)
end)
test('unrelated errors do not discard pending postings or cancellations',function()
    reset();local pending=post();T.event('UI_ERROR_MESSAGE',999,'Spell is not ready yet');eq(M.pending,pending)
    T.event('AUCTION_HOUSE_AUCTION_CREATED',901);eq(#A.FeatureState().ledger,1);check(not M.pending)
    reset();M.pending={kind='cancel',state='waiting',row={key=T.key(101),quantity=1,auctionID=902},cost=10,at=GetTime()}
    pending=M.pending;T.event('UI_ERROR_MESSAGE',999,'Invalid target');eq(M.pending,pending)
    T.event('AUCTION_CANCELED',902);check(not M.pending);eq(#A.FeatureState().ledger,1)
end)
test('recognized localized auction UI errors still stop failed purchases immediately',function()
    reset();local previous=ERR_AUCTION_DATABASE_ERROR;ERR_AUCTION_DATABASE_ERROR='Erreur de vente'
    commodity(true);T.event('UI_ERROR_MESSAGE',1,ERR_AUCTION_DATABASE_ERROR);ERR_AUCTION_DATABASE_ERROR=previous
    check(not M.pending);eq(A.budgetSpent,0);eq(#A.FeatureState().ledger,0)
    check(M.status:find('Erreur de vente',1,true))
end)
test('native posting errors resolve promptly without recording an unconfirmed sale or deposit',function()
    reset();post();local requests=#T.calls();T.event('AUCTION_HOUSE_POST_ERROR')
    check(not M.pending);check(M.status:find('rejected this posting',1,true));eq(#A.FeatureState().ledger,0)
    T.tick(60);eq(#T.calls(),requests)
end)
test('posting errors during the API call retain their failure instead of reverting to waiting',function()
    reset();T.setupItem(101,2,4,10);T.bag({itemID=101,hyperlink='item:101'});M:ReadBags()
    local api=C_AuctionHouse.PostItem
    C_AuctionHouse.PostItem=function()T.event('AUCTION_HOUSE_POST_ERROR')end
    M:PreparePost(M.bags[1],1,1000,1);M:Confirm();C_AuctionHouse.PostItem=api
    check(not M.pending);check(M.status:find('rejected this posting',1,true));eq(#A.FeatureState().ledger,0)
end)
test('posting errors cannot cancel unrelated purchase requests and unknown AH errors remain readable',function()
    reset();local pending=commodity();T.event('AUCTION_HOUSE_POST_ERROR');eq(M.pending,pending)
    local util=AuctionHouseUtil;AuctionHouseUtil={GetErrorText=function()return ''end}
    T.event('AUCTION_HOUSE_SHOW_ERROR',991);AuctionHouseUtil=util
    check(not M.pending);check(M.status:find('991',1,true));eq(#A.FeatureState().ledger,0)
end)
test('saved Shopping uses newer unit quotes and stock without changing archived market rows',function()
    reset();local record=market();local hash=A.StorageIdentity(record);T.advance(2);M:Remember(T.key(101),'Potion',700,12)
    local requests=#T.calls();M:BrowseSaved('101');settle();eq(#M.rows,1);eq(M.rows[1].price,700);eq(M.rows[1].quantity,12)
    check(M.rows[1].checked and not M.rows[1].starting and M.rows[1].savedEstimate);check(not M.rows[1].auctionID)
    eq(A.StorageIdentity(record),hash);eq(#T.calls(),requests)
end)
test('sold-out live checks clear the saved Shopping ask instead of reviving old stock',function()
    reset();local record=market();local hash=A.StorageIdentity(record);T.advance(2);M:Remember(T.key(101),'Potion',nil,0)
    local requests=#T.calls();M:BrowseSaved('101');settle();eq(M.rows[1].price,nil);eq(M.rows[1].quantity,0)
    eq(A.StorageIdentity(record),hash);eq(#T.calls(),requests)
end)
test('Shopping tab returns refresh changed saved quotes but reuse unchanged results',function()
    reset();market();A.OpenSuite('Shopping');settle();eq(M.rows[1].price,1000)
    A.OpenSuite('Scan');T.advance(2);M:Remember(T.key(101),'Potion',600,8);local requests=#T.calls()
    A.OpenSuite('Shopping');settle();eq(M.rows[1].price,600);eq(M.rows[1].quantity,8)
    local rows=M.rows
    for _=1,30 do A.OpenSuite('Scan');A.OpenSuite('Shopping');check(not M.savedBrowse);eq(M.rows,rows)end
    eq(#T.calls(),requests)
end)
test('Shopping commodities have a buyout and never invent a bid from the catalogue',function()
    reset();market();A.OpenSuite('Shopping');settle();A.RefreshSuite()
    local function priceColumn(i) return T.plain(A.suite.rows[1].cells[i]:GetText()) end
    check(M.rows[1].starting);eq(priceColumn(3),'--');eq(priceColumn(4),T.plain(A.UnitAskText(1000)))
    T.advance(2);M:Remember(T.key(101),'Potion',700,5);M:BrowseSaved('101');settle();A.RefreshSuite()
    eq(priceColumn(3),'--');eq(priceColumn(4),T.plain(A.UnitAskText(700)))
end)
test('History uses the latest observation consistently while last-known tooltip prices remain available',function()
    reset();T.archivePrice(450,{key=T.key(10940),at=time()-10});M:Remember(T.key(10940),'Dust',nil,0)
    local requests=#T.calls();A.OpenSuite('History');settle();A.RefreshSuite();local row=A.suite.data[1]
    eq(row.price,nil);eq(row.quantity,0);eq(row.seen,time());eq(row.low,450);eq(row.high,450)
    eq(A.LastAuctionPrice(T.key(10940)).unit.price,450);eq(#A.PriceHistory(T.key(10940)),2);eq(#T.calls(),requests)
end)
test('History shows a catalogue-only ask with a From label and keeps unit and starting charts separate',function()
    reset();market();local requests=#T.calls();A.OpenSuite('History');settle();A.RefreshSuite()
    eq(A.suite.data[1].price,1000);check(A.suite.data[1].starting)
    check(T.plain(A.suite.rows[1].cells[3]:GetText()):find('From ',1,true))
    eq(#A.PriceHistory(T.key(101),nil,'unit'),0);eq(#A.PriceHistory(T.key(101),nil,'starting'),1);eq(#T.calls(),requests)
end)
T.reset()
