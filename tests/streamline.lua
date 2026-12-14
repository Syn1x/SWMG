local T=...
local A,M,P,test,eq,check=T.A,T.M,T.A.Profession,T.test,T.eq,T.check
local function cold()
    T.reset();T.bag(nil);A.CloseActionMenu()
    if A.suite then A.suite:Hide() end
    A.suite,A.suiteHost,A.auctionButton,A.auctionTabHost,A.auctionFloat,A.dockProxy,A.window,A.priceWindow,A.tabLibrary,A.sectionGlow=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil
    A.professionPanel,A.professionHost=nil,nil
    A.suiteDetached=false;A.WindowState('auction').detached=false
    M.listName='Default';M.history={};A.db.history={[M.scope]=M.history};A.Mailbox.job=nil
    A.backgroundState,A.deBatchPending,A.uiRevision=nil,nil,0
    P.catalogue,P.metadata,P.importJob,P.resale,P.craftRun=nil,nil,nil,nil,nil
    P.nextReminder=GetTime()+30
end
local function settle()
    for _=1,200 do A.BackgroundTick() end
    A.eventFrame.scripts.OnUpdate(A.eventFrame,1)
    A.eventFrame.scripts.OnUpdate(A.eventFrame,1)
end
local function heartbeat(seconds)
    T.advance(seconds or 1);A.eventFrame.scripts.OnUpdate(A.eventFrame,seconds or 1)
end

test('cold Home defers trading settings DE and charts and built pages are reused',function()
    cold();A.OpenSuite('Home');local f=A.suite;local home=f.home
    check(home);check(not f.itemPane and not f.itemView and not A.window)
    check(not f.sellPrice and not f.optionFields and not f.profitLoss and not f.accountsUI)
    A.OpenSuite('Scan');check(f.scanSearch and f.itemPane);check(not f.sellPrice and not f.itemView)
    local rows=f.rows;A.OpenSuite('Selling');local price=f.sellPrice;check(price and f.sellFloor and f.sellProtect and f.sellGroupLink)
    A.OpenSuite('Home');eq(f.home,home);A.OpenSuite('Selling');eq(f.sellPrice,price);eq(f.rows,rows)
    check(not f.optionFields and not f.accountExport);eq(#T.calls(),0)
end)
test('every page can be the first destination including standalone professions',function()
    for _,page in ipairs({'Home','Scan','Shopping','Selling','My Auctions','Disenchant','Materials','History','Deals','Crafting','Ledger','Settings',
        'Workbench','Performance','ProfitLoss','Diagnostics','Profiles','Quality','Accounts','AccountExport','AccountTransfers','VendorFlips','Professions'}) do
        cold();A.OpenSuite(page);eq(A.suite.tab,page=='Professions' and 'Crafting' or page);settle();eq(#T.calls(),0)
    end
    cold();A.ahOpen=false;A.OpenProfessions('Recipes');check(A.professionHost:IsShown());check(not A.suite)
    A.ahOpen=true;A.OpenProfessions('Cooldowns');eq(A.professionPanel:GetParent(),A.suite.panels.Profession);eq(#T.calls(),0)
end)
test('first chart and account export routes construct their destination before accessing it',function()
    cold();A.OpenSuite('Scan');check(not A.suite.itemView)
    A.ShowPriceHistory({key=T.key(101),name='Vest'});check(A.suite.itemView:IsShown());check(not A.window)
    local chart=A.suite.itemView;A.HideItemHistory();A.ShowScanLog();eq(A.suite.itemView,chart);check(chart:IsShown())
    cold();A.OpenSuite('Home');A.suite.home.cards[1].scripts.OnClick();eq(A.suite.tab,'ProfitLoss');check(A.suite.profitLoss)
    cold();A.OpenSuite('Accounts');settle();A.RefreshSuite();check(A.suite.accountsUI.report);check(not A.suite.accountExport)
    A.suite.accountsUI.export.scripts.OnClick();eq(A.suite.tab,'AccountExport');check(A.suite.accountExport.report)
    cold();A.OpenSuite('Accounts');A.OpenAccountChart('market',7);eq(A.suite.tab,'ProfitLoss');eq(A.suite.profitLoss.days,7);eq(A.suite.profitLoss.accountSelection,'market')
    eq(#T.calls(),0)
end)
test('idle Scan and a closed UI do not dispatch data workers or repaint unchanged pages',function()
    cold();T.advance((65-time()%60)%60);A.OpenSuite('Scan');settle()
    local workers={'LoadWork','SavedMarketWork','SavedBrowseWork','ScanViewWork','DEPreviewWork','HistoryWork','DEWork','DEBatchWork',
        'VendorCaptureWork','VendorFlipWork','CraftDEWork','DealWork','HomeWork','AccountWork','StorageWork'}
    local originals,count={},0
    for _,name in ipairs(workers)do
        local original=A[name];originals[name]=original
        A[name]=function(...)count=count+1;return original(...)end
    end
    local refresh,redraws=A.RefreshSuite,0
    A.RefreshSuite=function(...)redraws=redraws+1;return refresh(...)end
    for _=1,600 do heartbeat(1/60)end
    eq(count,0);eq(redraws,0)
    A.suite:Hide();for _=1,600 do heartbeat(1/60)end;eq(count,0);eq(redraws,0)
    A.RefreshSuite=refresh;for name,fn in pairs(originals)do A[name]=fn end
    eq(#T.calls(),0)
end)
test('idle rendering wakes on prices metadata inventory and operation status then settles',function()
    cold();T.advance((65-time()%60)%60);A.OpenSuite('Scan');settle()
    local refresh,count=A.RefreshSuite,0;A.RefreshSuite=function(...)count=count+1;return refresh(...)end
    for _,change in ipairs({function()A.historyRevision=A.historyRevision+1 end,
        function()A.itemNameRevision=(A.itemNameRevision or 0)+1 end,
        function()T.event('BAG_UPDATE_DELAYED')end,function()M.status='Updated live quote' end}) do
        local before=count;change();heartbeat();check(count>before,'Changed state did not redraw')
        settle();before=count;heartbeat();eq(count,before,'Settled state kept repainting')
    end
    A.RefreshSuite=refresh;eq(#T.calls(),0)
end)
test('dormant background indexes wake when a newer saved scan appears',function()
    cold();A.OpenSuite('Scan');settle();local requests=#T.calls()
    local record={id=1,interface=16001,meta={startedAt=time(),completedAt=time(),complete=true,fullMarket=true,status='Complete'},market={},offers={},prices={}}
    for i=1,1800 do record.market[i]={key=T.key(20000+i),name='Saved item '..i,price=100+i,quantity=1,checked=true,seen=time()}end
    A.db.scanArchive[M.scope]={scans={record},nextID=2,migrated=true,schema=1};A.archiveRevision=A.archiveRevision+1
    A.BackgroundTick();check(A.savedMarketIndex and not A.savedMarketIndex.ready)
    for _=1,200 do A.BackgroundTick()end
    check(A.savedMarketIndex.ready);check(A.archiveIndex.ready);eq(A.MarketEstimate(T.key(20001)).price,101);eq(#T.calls(),requests)
end)
test('sleeping UI preserves pending transaction timeout and profession cooldown updates',function()
    cold();A.OpenSuite('Shopping');settle()
    M.pending={kind='buyItem',state='waiting',at=GetTime()-46};heartbeat(.2)
    check(not M.pending);check(M.status:find('timed out',1,true));eq(#T.calls(),0)
    A.OpenProfessions('Cooldowns');settle();local refresh,count=A.RefreshProfessions,0
    A.RefreshProfessions=function(...)count=count+1;return refresh(...)end
    heartbeat();check(count>0);A.RefreshProfessions=refresh
end)
test('unchanged displayed prices avoid text writes while updated prices render immediately',function()
    cold();T.archivePrice(1000);A.OpenSuite('Scan');settle();A.RefreshSuite()
    local f=A.suite;check(f.rows[1].data);local label=f.rows[1].cells[3]
    local set,count=label.SetText,0;label.SetText=function(self,text)count=count+1;return set(self,text)end
    for _=1,5 do A.RefreshSuite()end;eq(count,0)
    f.rows[1].data.price=2000;A.RefreshSuite();eq(count,1);check(T.plain(label:GetText()):find('20s',1,true))
    label.SetText=set;eq(#T.calls(),0)
end)
test('fresh empty market opens Scan without preparing forever or issuing queries',function()
    cold();A.OpenSuite('Scan');settle();eq(#A.suite.data,0);check(not A.scanViewJob)
    check(A.suite.empty:GetText():find('Update market',1,true));eq(#T.calls(),0)
end)

test('mage Home shows rolling profits before market prices load and opens this mage’s history',function()
    cold()
    local originalClass,originalPending=UnitClass,A.CurrentPricesPending
    UnitClass=function()return 'Mage','MAGE' end
    local now=time()
    A.AddLedger({kind='Service',mageService='Water',name='Water',quantity=40,cash=4200,at=now-100})
    A.AddLedger({kind='Service',mageService='Portal',name='Tip',quantity=1,cash=15000})
    A.AddLedger({kind='Service',mageService='Water',cash=700,at=now-2*86400})
    A.AddLedger({kind='Service',mageService='Portal',cash=500,at=now-12*86400})
    A.AddLedger({kind='Sale',name='Other sale',cash=3000})
    A.AddLedger({kind='Service',name='Enchant',cash=2000})
    A.CurrentPricesPending=function()return true end
    A.OpenSuite('Home')
    local card=A.suite.home.mageCard
    check(card);eq(#card.bars,30);eq(card.values[1]:GetText(),'…')
    A.HomeWork(A.WorkBudget(30,100));eq(A.homeJob.phase,'recipes')
    A.RefreshHome()
    eq(T.plain(card.values[1]:GetText()),A.PlainMoney(17200))
    eq(T.plain(card.values[2]:GetText()),A.PlainMoney(17900))
    eq(T.plain(card.values[3]:GetText()),A.PlainMoney(16400))
    eq(card.report.bars[18],-1500);check(card.bars[18].fill:IsShown())
    eq(card.bars[18].fill.point[1],'TOP');eq(card.bars[30].fill.point[1],'BOTTOM')
    A.CurrentPricesPending=originalPending
    settle()
    A.AddLedger({kind='Service',mageService='Water',name='Water tip',cash=500})
    A.RefreshHome();settle();A.RefreshHome()
    eq(T.plain(card.values[1]:GetText()),A.PlainMoney(17700))
    card.rune.scripts.OnClick();card.editor.cost:SetCopper(1800);card.editor.save.scripts.OnClick()
    eq(A.MageTrades.PortalCost(),1800);check(not card.editor:IsShown())
    A.RefreshHome();eq(T.plain(card.values[1]:GetText()),A.PlainMoney(17700))
    A.OpenSuite('Ledger');A.SetAccountingFilters('all',7);A.suite.ledgerQuery:SetText('does not exist')
    A.FeatureState().filters.ledger='does not exist'
    A.OpenSuite('Home');card.scripts.OnClick()
    eq(A.suite.tab,'Ledger');eq(A.suite.ledgerQuery:GetText(),'')
    eq(A.FeatureState().filters.ledgerType,'mage')
    local scope,days=A.AccountingFilters();eq(scope,'character');eq(days,7)
    settle();local rows,pending,cash=A.AccountingLedgerRows()
    check(not pending);eq(#rows,4);eq(cash,20400)
    A.OpenSuite('Home');local oldRevision=A.ledgerRevision
    T.advance(86400);A.RefreshHome();settle();A.RefreshHome()
    eq(A.ledgerRevision,oldRevision);eq(T.plain(card.values[1]:GetText()),A.PlainMoney(0));eq(#T.calls(),0)
    UnitClass=function()return 'Warrior','WARRIOR' end
    cold();A.OpenSuite('Home');settle()
    eq(A.suite.home.mageCard,nil);eq(#A.suite.home.cards,3);eq(A.HomeData().mageTrend,nil)
    UnitClass=originalClass
end)
