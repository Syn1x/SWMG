local T=...
local A,M,P,test,eq,check,near=T.A,T.M,T.A.Profession,T.test,T.eq,T.check,T.near
local primary=M.scope;local alt=primary:gsub('[^/]+$','Player-Alt')
local function reset()
    M.scope=primary;T.reset();T.bag(nil);M.history={};A.db.history={[primary]=M.history};A.db.historyInterfaces={[primary]=16001}
    P:State();A.features.characterName='Main';A.Mailbox.job,P.craftRun=nil,nil;A.profitLossCache=nil
end
local function switch(scope,name)
    M.scope=scope;A.InitFeatures();P:State();A.features.characterName=name
    A.db.history[scope]=A.db.history[scope]or {};M.history=A.db.history[scope];A.db.historyInterfaces[scope]=16001
end
local function drain()
    for i=1,30000 do A.BackgroundTick();if not A.accountJob and not A.HistoryPending() and not A.loadJob and not A.deJob then return i end end
    error('Account/history work did not finish')
end
local function report(days,selection)
    A.AccountReport(days or 30,selection or 'all');drain();return assert(A.AccountReport(days or 30,selection or 'all'))
end
local function record(kind,profit,cash)
    return A.AddLedger({kind=kind,profit=profit,cash=cash,quantity=1,key=T.key(101),name='Vest'})
end
test('compatible alts share live prices but other markets and rulesets stay separate',function()
    reset();M:Remember(T.key(101),'Vest',1000,2);switch(alt,'Alt');M:Remember(T.key(102),'Boots',2000,1)
    local scopes={'2/TestRealm/Alliance/Player-X','1/OtherRealm/Alliance/Player-X','1/TestRealm/Horde/Player-X',primary:gsub('[^/]+$','Player-Old')}
    for i,scope in ipairs(scopes)do switch(scope,'Other');M:Remember(T.key(101),'Vest',99999,1);if i==4 then A.db.historyInterfaces[scope]=999 end end
    switch(primary,'Main');drain();eq(A.HistorySummary(T.key(101)).unit.price,1000);eq(A.HistorySummary(T.key(102)).unit.price,2000)
    eq(A.HistorySummary(T.key(102)).unit.ownerScope,alt);eq(#A.PriceHistory(T.key(101)),1)
    M:Remember(T.key(102),'Boots',2100,1);eq(A.HistorySummary(T.key(102)).unit.price,2100)
end)
test('shared scan IDs retain character provenance and restoring does not duplicate an archive',function()
    reset();T.archivePrice(1000);local own=A.InitScanArchive().scans[1]
    switch(alt,'Alt');T.advance(5);T.archivePrice(2000);local foreign=A.InitScanArchive().scans[1]
    switch(primary,'Main');drain();local log=A.ScanLog();eq(#log,2);eq(log[1],foreign);eq(log[2],own)
    eq(A.ScanIdentity(own),1);check(A.ScanIdentity(foreign)~=1)
    check(A.UseLatestDEScan());drain();eq(A.snapshot.ownerScope,alt);eq(A.marketSnapshot[1].price,2000)
    A.SaveScan();eq(#A.InitScanArchive().scans,1);eq(#A.db.scanArchive[alt].scans,1)
    check(A.LoadArchivedScan(A.ScanIdentity(own)));drain();eq(A.snapshot.ownerScope,primary);eq(A.marketSnapshot[1].price,1000)
    eq(own.market[1].price,1000);eq(foreign.market[1].price,2000)
end)
test('shared data honors ninety day retention and ignores unknown foreign live rulesets',function()
    reset();switch(alt,'Alt');M:Remember(T.key(101),'Vest',1000,1);A.db.historyInterfaces[alt]=nil;A.features.interface=nil
    switch(primary,'Main');drain();check(not A.HistorySummary(T.key(101)).unit)
    A.db.historyInterfaces[alt]=16001;drain();eq(A.HistorySummary(T.key(101)).unit.price,1000)
    T.advance(91*86400);A.PrunePriceHistory(true);drain();check(not A.HistorySummary(T.key(101)).unit)
end)
test('large alt live history indexes within the common background budget',function()
    reset();switch(alt,'Alt');for i=1,10000 do local k=T.key(10000+i);M.history[A.Key(k)]={key=k,name='Test',points={{at=time(),price=1,quantity=1}}}end
    switch(primary,'Main');A.HistoryWork(A.WorkBudget(5,100));check(not A.archiveIndex.ready);check(A.archiveIndex.liveSource<=2)
    drain();eq(A.HistorySummary(T.key(20000)).unit.price,1)
    local cache=A.archiveIndex;M:Remember(T.key(101),'Vest',500,1);eq(A.HistorySummary(T.key(101)).unit.price,500);eq(A.archiveIndex,cache)
end)
test('account totals sum character ledgers without colliding entry IDs or invented costs',function()
    reset();local first=record('Sale',200,400);record('Purchase',nil,-100)
    switch(alt,'Alt');local second=record('Sale',-50,150);record('Sale',nil,900);eq(first.id,second.id)
    switch(primary,'Main');local r=report();eq(#r.characters,2);eq(#r.transactions,4);eq(r.totals.profit,150);eq(r.totals.cash,1350);eq(r.totals.unknown,1)
    eq(r.totals.buckets[30].cumulative,150);eq(report(30,primary).totals.profit,200)
    switch('1/OtherRealm/Alliance/Player-Z','Far');record('Sale',700,700);switch(primary,'Main')
    eq(report().totals.profit,850);eq(report(30,'market').totals.profit,150)
end)
test('account reports yield and invalidate on corrections time and character selection',function()
    reset();for i=1,2000 do record('Sale',10,20)end
    check(not A.AccountReport(30,'all'));A.AccountWork(A.WorkBudget(7,100));eq(A.accountJob.index,8);check(not A.accountCache)
    drain();local r=A.AccountReport(30,'all');eq(r.totals.profit,20000);eq(A.AccountReport(30,'all'),r)
    record('Cancellation',-10,-10);check(not A.AccountReport(30,'all'));drain();eq(A.AccountReport(30,'all').totals.profit,19990)
    T.advance(91*86400);eq(report(90).totals.profit,0);eq(#report(90).transactions,0)
end)
test('completed transfers carry FIFO cost and balance combined cash without creating profit',function()
    reset();A.RecordTrade({kind='commodity',key=T.key(101),name='Vest',quantity=3,total=300})
    local lot=A.features.ledger[1];switch(alt,'Alt');switch(primary,'Main')
    check(A.PreviewTransfer(primary,alt,T.key(101),2,500));eq(lot.remaining,3);check(A.ConfirmTransfer());eq(lot.remaining,1);check(not A.ConfirmTransfer())
    local r=report();eq(r.totals.profit,0);eq(r.totals.cash,-300)
    eq(report(30,primary).totals.cash,-800);eq(report(30,alt).totals.cash,500)
    switch(alt,'Alt');eq(A.CostLots(T.key(101),2,false),200)
    A.RecordTrade({kind='post',row={key=T.key(101),name='Vest'},quantity=2,price=500,deposit=10},999)
    local sale=A.RecordSale({name='Vest',quantity=2,gross=1000,fee=50,deposit=10});eq(sale.cost,200);eq(sale.profit,750)
    switch(primary,'Main');eq(report().totals.profit,750);eq(A.CostLots(T.key(101),1,false),100)
end)
test('transfer previews reject incompatible characters stale costs duplicates and invalid amounts',function()
    reset();A.RecordTrade({kind='commodity',key=T.key(101),name='Vest',quantity=2,total=200})
    switch(alt,'Alt');switch(primary,'Main');check(not A.PreviewTransfer(primary,primary,nil,0,100))
    check(not A.PreviewTransfer(primary,alt,nil,0,-1));check(not A.PreviewTransfer(primary,alt,T.key(101),1.5,0))
    check(A.PreviewTransfer(primary,alt,T.key(101),1,0));A.features.ledger[1].remaining=0;check(not A.ConfirmTransfer())
    check(A.PreviewTransfer(primary,alt,nil,0,100));T.advance(121);check(not A.ConfirmTransfer())
    A.db.features[alt].interface=999;check(not A.PreviewTransfer(primary,alt,nil,0,100))
end)
test('unrecorded transferred items remain unknown and mixed cost lots are retained',function()
    reset();A.RecordTrade({kind='commodity',key=T.key(101),name='Vest',quantity=1,total=100});switch(alt,'Alt');switch(primary,'Main')
    check(A.PreviewTransfer(primary,alt,T.key(101),3,0));check(A.ConfirmTransfer());switch(alt,'Alt')
    local total,partial,known=A.CostLots(T.key(101),3,false);eq(total,nil);eq(partial,100);eq(known,1)
    eq(report().totals.profit,0)
end)
test('CSV pages preserve all transactions escape formula text and freeze the exported snapshot',function()
    reset();A.features.characterName='=DANGER';local first=record('Sale',100,200);first.name='A,"B"'
    for _=1,1000 do record('Sale',nil,25)end
    local r=report();local text,page,total=A.AccountCSV(r,1);eq(page,1);eq(total,3)
    check(text:find("'=DANGER",1,true));check(text:find('"A,""B"""',1,true));eq(select(2,text:gsub('\r\n','')),500)
    eq(select(2,A.AccountCSV(r,2):gsub('\r\n','')),500);eq(select(2,A.AccountCSV(r,3):gsub('\r\n','')),1)
    first.profit=99999;eq(r.transactions[1].entry.profit,100);eq(A.AccountCSV(r,99),A.AccountCSV(r,3))
end)
local function auction()
    T.setupItem(101,2,4,10)
    return {auctionID=15,key=T.key(101),name='Vest',quantity=1,total=1000,undercut=true,checked=time()}
end
local function native(row)
    return {auctionID=row.auctionID,itemKey=row.key,quantity=row.quantity,buyoutAmount=row.total,status=0}
end
local function withOwned(row,fn)
    local count,info,cancel=C_AuctionHouse.GetNumOwnedAuctions,C_AuctionHouse.GetOwnedAuctionInfo,C_AuctionHouse.CanCancelAuction
    C_AuctionHouse.GetNumOwnedAuctions=function()return row and 1 or 0 end;C_AuctionHouse.GetOwnedAuctionInfo=function()return row end
    C_AuctionHouse.CanCancelAuction=function(id)return row and row.auctionID==id and row.status==0 end
    local ok,err=pcall(fn);C_AuctionHouse.GetNumOwnedAuctions,C_AuctionHouse.GetOwnedAuctionInfo,C_AuctionHouse.CanCancelAuction=count,info,cancel;assert(ok,err)
end
local function withSearch(result,fn)
    local old=M.Search;M.Search=function(_,key,callback)if result then result.key=key;result.rows=result.rows or {}end;callback(result)end;local ok,err=pcall(fn);M.Search=old;assert(ok,err)
end
test('repost queue deduplicates checked undercuts and stays character scoped',function()
    reset();M.owned={auction()};eq(A.QueueUndercuts(),1);eq(A.QueueUndercuts(),0);eq(#A.RepostQueue(),1)
    switch(alt,'Alt');eq(#A.RepostQueue(),0);switch(primary,'Main');eq(#A.RepostQueue(),1)
    A.features.protected[A.Key(T.key(101))]=true;M.owned[1].auctionID=16;eq(A.QueueUndercuts(),0)
end)
test('repost cancellations recheck competitors and exact owned auction without automatically sending',function()
    reset();local r=auction();M.owned={r};A.QueueUndercuts();local e=A.RepostQueue()[1];local live=native(r)
    withOwned(live,function()
        withSearch({competitor=1100},function()check(A.ReviewRepostCancel(e.id));eq(e.stage,'No longer undercut');check(not M.pending)end)
        live.quantity=2;withSearch({competitor=900},function()A.ReviewRepostCancel(e.id);eq(e.stage,'Auction changed');check(not M.pending)end)
        live.quantity=1;withSearch({competitor=900},function()A.ReviewRepostCancel(e.id);check(M.pending,M.status);eq(M.pending.repostID,e.id);eq(e.stage,'Review cancellation')end)
        eq(#T.calls(),0);M:Confirm();eq(e.stage,'Cancel sent');check(e.sentAt)
        M:TradeEvent('AUCTION_CANCELED',99);eq(e.stage,'Cancel sent');M:TradeEvent('AUCTION_CANCELED',15);eq(e.stage,'Collect return');check(not e.sentAt)
    end)
end)
test('cancellation confirmation refuses quantity price and variant changes after review',function()
    reset();local r=auction();local live=native(r)
    withOwned(live,function()
        for _,field in ipairs({'quantity','buyoutAmount','itemKey'})do
            M:PrepareCancel(r);check(M.pending);local saved=live[field];live[field]=field=='itemKey'and T.key(102)or saved+1
            M:Confirm();check(not M.pending);eq(#T.calls(),0);live[field]=saved
        end
    end)
end)
test('commodity undercuts use the native owned auction when market buckets have no auction ID',function()
    reset();local row=auction();row.key=T.key(10940);row.quantity=10;row.total=1000
    local result=T.marketSearch(10940,true,{{unitPrice=90,quantity=5,numOwnerItems=0},{unitPrice=100,quantity=10,numOwnerItems=10}})
    check(not result.byID[row.auctionID]);M.owned={row};row.undercut=nil
    withOwned(native(row),function()withSearch(result,function()M:CheckUndercuts();T.tick();T.tick()end)end)
    eq(row.price,100);eq(row.competitor,90);check(row.undercut);eq(A.QueueUndercuts(),1)
end)
test('returned items require collection or explicit matching bag selection before reposting',function()
    reset();local r=auction();M.owned={r};A.QueueUndercuts();local e=A.RepostQueue()[1];e.stage='Collect return'
    check(not A.UseRepostBags(e.id));eq(e.stage,'Collect return');T.bag({itemID=101,hyperlink='item:101',stackCount=1})
    check(A.UseRepostBags(e.id));eq(e.stage,'Ready to repost');eq(e.collected,1)
    local foreign={itemID=101,itemLevel=0,itemSuffix=44,battlePetSpeciesID=0};local k=A.KeyForLink
    A.KeyForLink=function()return foreign end;A.RepostReturnCollected('item:101',1);eq(e.collected,1);A.KeyForLink=k
    withSearch({competitor=1200},function()check(A.SelectRepost(e.id))end)
    local row=A.suite.selected;local ok=A.ValidateRepostPost(row,2);check(not ok)
    M:PreparePost(row,1,1200,2);eq(M.pending.repostID,e.id)
    for _,call in ipairs(T.calls())do check(call.name~='postItem'and call.name~='postCommodity')end
    M:Confirm();eq(e.stage,'Post sent');M:TradeEvent('AUCTION_HOUSE_AUCTION_CREATED',888);eq(e.stage,'Complete');eq(e.remaining,0)
end)
test('unknown sent reposts stay blocked until explicitly reconciled and partial posts preserve remaining count',function()
    reset();M.owned={auction()};A.QueueUndercuts();local e=A.RepostQueue()[1];e.remaining,e.collected,e.stage=3,3,'Ready to repost'
    A.RepostSent({kind='post',repostID=e.id,quantity=1});check(not A.SelectRepost(e.id));eq(e.stage,'Post sent')
    check(A.ReconcileRepost(e.id,true));eq(e.remaining,2);eq(e.collected,2);eq(e.stage,'Ready to repost');check(not A.ReconcileRepost(e.id,true))
    A.RepostSent({kind='cancel',repostID=e.id});check(A.ReconcileRepost(e.id,false));eq(e.stage,'Review cancellation')
end)
test('ambiguous return links and transfer fields cannot choose a different variant silently',function()
    reset();M.owned={auction()};A.QueueUndercuts();local e=A.RepostQueue()[1];e.stage='Collect return'
    local old=A.KeyForLink;A.KeyForLink=function()return T.key(101),true end
    local ok,err=pcall(function()
        A.RepostReturnCollected('item:101',1);eq(e.collected,0)
        A.OpenSuite('AccountTransfers');local v=A.suite.accountTransfers;v.item:SetText('101');v.quantity:SetText('1');v.money:SetText('0')
        v.preview.scripts.OnClick();check(not A.transferPreview);check(v.status:GetText():find('ambiguous',1,true))
    end)
    A.KeyForLink=old;assert(ok,err)
end)
test('account and repost pages render without auction requests and hide the normal item table',function()
    reset();record('Sale',100,150);switch(alt,'Alt');record('Sale',200,250);switch(primary,'Main')
    A.SaveViewChoice('accountingScope','all');local initial=#T.calls()
    for _,tab in ipairs({'Accounts','AccountTransfers','AccountExport','Repost'})do A.OpenSuite(tab);drain();A.RefreshSuite();eq(A.suite.tab,tab);check(not A.suite.tablePanel:IsShown())end
    A.OpenSuite('Accounts');drain();A.RefreshSuite();eq(A.suite.accountsUI.report.totals.profit,300)
    A.suite.accountsUI.export.scripts.OnClick();eq(A.suite.tab,'AccountExport');check(A.suite.accountExport.code:GetText():find('character,market',1,true))
    A.OpenAccountChart('all',7);drain();A.RefreshSuite();eq(A.suite.profitLoss.result.profit,300);eq(#T.calls(),initial)
    A.suite.profitLoss.scope.scripts.OnClick();T.choose('Current market');drain();A.RefreshSuite();eq(A.suite.profitLoss.accountSelection,'market')
end)
M.scope=primary

test("account report final sorting yields and discards obsolete mid-sort results", function()
    reset()
    for i=1,160 do record('Sale',i,2*i) end
    A.AccountReport(30,'all')
    for i=1,500 do
        A.AccountWork(A.WorkBudget(1,100))
        if A.accountJob and A.accountJob.sortIndex then break end
    end
    check(A.accountJob and A.accountJob.sortIndex)
    A.AccountWork(A.WorkBudget(1,100))
    check(not A.accountCache)
    record('Sale',100,200)
    drain()
    local result=report()
    eq(#result.transactions,161)
    for i=2,#result.saleHistoryRows do
        check(result.saleHistoryRows[i-1].entry.id > result.saleHistoryRows[i].entry.id)
    end
end)
reset()

test('gold overview groups recorded quantities and money and keeps top items separate from the largest receipt',function()
    reset()
    local function add(kind,name,id,amount,quantity)
        A.AddLedger({kind=kind,name=name,key=T.key(id),quantity=quantity,
            cash=kind=='Sale' and amount+200 or -amount,proceeds=kind=='Sale' and amount or nil})
    end
    add('Sale','Dust',101,500,4);add('Sale','Dust',101,300,2);add('Sale','Silk',102,600,1)
    add('Purchase','Cloth',103,400,10);add('Purchase','Cloth',103,500,5);add('Purchase','Vial',104,700,1)
    A.AddLedger({kind='Cancellation',quantity=3,cash=-9});A.AddLedger({kind='Posting',quantity=5,cash=-100,deposit=100})
    switch(alt,'Alt');add('Purchase','Vial',104,50,2);switch(primary,'Main')
    local r=report(7,'all')
    eq(#r.goldActivity,2);eq(r.bestItem.bought.name,'Cloth');eq(r.bestItem.bought.amount,900)
    eq(r.biggestTrade.bought.name,'Vial');eq(r.biggestTrade.bought.amount,700)
    eq(r.bestItem.sold.amount,800);eq(r.biggestTrade.sold.amount,600)
    eq(r.totals.saleNet,1400);eq(r.totals.purchases,1650);eq(r.totals.buckets[7].purchases,1650)
    for _,row in ipairs(r.goldActivity) do
        if row.scope==primary then eq(row.bought,16);eq(row.sold,7);eq(row.cancelled,3);eq(row.spent,1600) end
    end
    local before=#T.calls()
    A.OpenSuite('GoldOverview');A.SetAccountingFilters('character',7);drain();A.RefreshSuite()
    local v=A.suite.goldOverview
    check(not A.suite.tablePanel:IsShown());eq(v.report.totals.purchases,1600);eq(#v.report.goldActivity,1)
    check(T.plain(v.expenses[1]:GetText()):find(A.PlainMoney(1600),1,true))
    check(T.plain(v.profit[1]:GetText()):find(A.PlainMoney(-200),1,true))
    check(T.plain(v.profit[2]:GetText()):find(A.PlainMoney(-200/7),1,true))
    check(T.plain(v.profit[3]:GetText()):find('Unknown',1,true) or v.report.totals.valued>0)
    v.modeButton.scripts.OnClick();T.choose('Spending');eq(v.marks[7].data.amount,1600)
    A.suite.panels.GoldOverview.accounting.scope.scripts.OnClick();T.choose('Alt');drain();A.RefreshSuite()
    eq(v.report.totals.purchases,50);eq(v.marks[7].data.amount,50);eq(#T.calls(),before)
    A.suite.panels.GoldOverview.accounting.mode.scripts.OnClick();T.choose('Profit details');eq(A.suite.tab,'ProfitLoss')
end)

test('player gold starts with observations, bounds same-slot saves, and never counts realm aliases twice',function()
    reset()
    local oldMoney=GetMoney
    local ok,err=pcall(function()
        local amount=0;GetMoney=function()return amount end
        local start=time()
        local r=report(7,primary);eq(A.WalletChart(r,start).balance,nil)
        A.RecordWallet();eq(A.features.walletHistory[1].gold,0)
        T.advance(901);start=time();amount=200;A.RecordWallet()
        for i=1,15 do T.advance(1);amount=300+i;A.RecordWallet() end
        check(#A.features.walletHistory<=5)
        local before=A.walletRevision;A.RecordWallet();eq(A.walletRevision,before)
        switch(alt,'Alt');T.advance(1);amount=1000;A.RecordWallet()
        r=report(7,'all');local wallet=A.WalletChart(r,time());eq(wallet.balance,1315);eq(wallet.tracked,2)
        eq(wallet.points[1].at,time())
        local oldRealm='1/OldRealm/Alliance/Player-123-AB'
        local newRealm='1/NewRealm/Alliance/Player-123-AB'
        switch(oldRealm,'Changed');amount=600;A.RecordWallet()
        T.advance(5);switch(newRealm,'Changed');amount=750;A.RecordWallet()
        r=report(1,newRealm);wallet=A.WalletChart(r,time());eq(wallet.tracked,1);eq(wallet.characters,1);eq(wallet.balance,750)
        T.advance(91*86400);A.PruneFeatureHistory(time()-A.HISTORY_SECONDS);eq(#A.features.walletHistory,0)
        eq(A.WalletChart(report(90,newRealm),time()).balance,nil)
    end)
    GetMoney=oldMoney;switch(primary,'Main');assert(ok,err)
end)
