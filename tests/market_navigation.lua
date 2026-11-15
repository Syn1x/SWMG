local T=...
local A,M,P,S,F,test,eq,check=T.A,T.M,T.A.Profession,T.A.Scanner,T.scan,T.test,T.eq,T.check
local function reset()
    A.CloseActionMenu();T.reset();T.bag(nil);A.Mailbox.job=nil;P.importJob,P.craftRun=nil,nil
    M.history={};A.db.history={[M.scope]=M.history}
end
local function drain()for _=1,2500 do A.BackgroundTick()end;A.RefreshSuite()end

test('full market updates start and finish on every active auction and profession page',function()
    for _,route in ipairs({'Home','Shopping','Selling','My Auctions','Crafting','Disenchant','Settings','Craft -> DE','Writs','First Aid'})do
        reset()
        if route=='Craft -> DE' or route=='Writs' or route=='First Aid' then A.OpenProfessions(route)else A.OpenSuite(route)end
        drain()
        local f=A.suite;local tab=f.tab
        local panel=tab=='Profession' and A.professionPanel.page
        if tab=='Crafting' then f.craftCount:SetText('7');f.craftQuery:SetText('my recipe draft')end
        if tab=='Selling' then f.sellPrice:SetCopper(12345);f.sellQty:SetText('3')end
        local row=T.setupItem(201,1,7,1);row.minPrice=250;row.totalQuantity=50;F.browse({row},true)
        check(A.UpdateEntireMarket());eq(f.tab,tab);check(f.progress:IsShown());check(not f.updateMarket.enabled)
        if panel then eq(A.professionPanel.page,panel)end
        T.tick();T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
        for _=1,20 do if not S:Busy()then break end;T.tick()end
        check(not S:Busy());drain();eq(f.tab,tab);check(f.progress:IsShown());check(f.updateMarket.enabled)
        if panel then eq(A.professionPanel.page,panel)end
        if tab=='Crafting' then eq(f.craftCount:GetText(),'7');eq(f.craftQuery:GetText(),'my recipe draft')end
        if tab=='Selling' then eq(f.sellPrice:GetCopper(),12345);eq(f.sellQty:GetText(),'3')end
        check(A.LatestMarketRecord());eq(A.LatestMarketRecord().meta.method,'summary')
        for _,call in ipairs(T.calls())do check(call.name~='search' and call.name~='bulk')end
    end
end)

test('Settings restores a complete snapshot locally without navigating or rewriting history',function()
    reset();local row=T.setupItem(201,1,7,1);row.minPrice=250;row.totalQuantity=50
    F.start({row},'summary');drain()
    local source=A.LatestMarketRecord();local identity=A.StorageIdentity(source);local pointer=A.db.scans[M.scope]
    A.OpenSuite('Settings');check(A.SetSuiteDetached(true));A.ahOpen=false;A.RefreshSuite();local f=A.suite;local requests=#T.calls()
    f.scanMode.scripts.OnClick();T.choose('Load complete scan')
    eq(f.tab,'Settings');check(f.settingsStatus:GetText():find('Last complete saved scan selected',1,true))
    drain();eq(f.tab,'Settings');eq(A.snapshot.archiveID,source.id);eq(#T.calls(),requests)
    eq(A.StorageIdentity(source),identity);eq(A.db.scans[M.scope],pointer)
    A.OpenSuite('Shopping');drain();eq(f.tab,'Shopping');check(#M.rows>0);eq(#T.calls(),requests)
    A.ahOpen=true;check(A.SetSuiteDetached(false))
end)

test('Home market browsing uses Shopping and snapshots remain reachable under History',function()
    reset();T.archivePrice(1000);A.OpenSuite('Home');drain();local f=A.suite
    check(not f.tabs.Scan);f.home.cards[2].scripts.OnClick();eq(f.tab,'Shopping')
    A.OpenSuite('History');A.ShowScanLog();local v=f.itemView
    check(#v.logData>0);v.logRows[1].scripts.OnClick(v.logRows[1]);v.loadScan.scripts.OnClick()
    eq(f.tab,'Scan');eq(A.WorkflowParents[f.tab],'History');eq(f.moreTabs:GetText(),'History +')
    check(not f.tabs.Scan);drain();check(A.snapshot.explicitArchive);eq(#T.calls(),0)
end)
reset()
