local T=...
local A,M,P,F,test,eq,check=T.A,T.M,T.A.Profession,T.scan,T.test,T.eq,T.check
local builtin,writs,crates,level,quests=A.BuiltinRecipes,A.Writs,A.Crates,UnitLevel,C_QuestLog
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history}
    A.options.conservative=false;A.Mailbox.job=nil
    A.BuiltinRecipes={};P.craftRun,P.importJob,P.metadata=nil,nil,nil
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    M.savedPriceJob,M.savedBrowsePriceRevision=nil,nil
    A.tabPreload=nil
end
local function item(id,price,gear)
    local row=T.setupItem(id,gear and 2 or 1,gear and 4 or 7,gear and 10 or 1)
    row.minPrice,row.totalQuantity=price,200
    return row
end
local function drain()
    for _=1,400 do
        A.BackgroundTick()
        if A.FrameVisible(A.suite) then A.RefreshSuite()end
        if A.FrameVisible(A.professionPanel) then A.RefreshProfessions()end
    end
end
local function seed()
    F.start({item(101,1000,true),item(201,100),item(10940,1000),item(10938,4000)},'summary')
    A.tabPreload=nil;drain()
end
local function craft()
    local r={id=1,spellID=1,key=T.key(101),itemID=101,name='Test Vest',profession='Tailoring',
        output=1,minimumOutput=1,ownerVerified=true,reagents={{id=201,quantity=2}}}
    P:State().recipes['1']=r;P:Changed();return r
end

test('Craft to DE warm results and selected breakdown follow prices checked elsewhere without any AH query',function()
    reset();seed();craft();A.OpenProfessions('Craft -> DE');drain()
    local v=A.professionPanel;eq(#v.data,1);local old=v.data[1];eq(old.cost,200)
    v.selected=old;A.RefreshProfessions();local calls=#T.calls()
    M:Remember(T.key(201),'Cloth',50,200)
    M:Remember(T.key(10940),'Dust',2000,200);M:Remember(T.key(10938),'Essence',8000,200)
    drain();eq(v.data[1].cost,100);eq(v.data[1].deNet,4104);eq(v.selected,v.data[1])
    check(v.selected~=old);eq(v.selected.breakdown[1].unitPrice or v.selected.breakdown[1].price,2000)
    local warm=P.craftDECache
    A.OpenSuite('Home');A.OpenProfessions('Craft -> DE');drain()
    eq(P.craftDECache,warm);eq(#T.calls(),calls)
end)

test('Scan refreshes warm saved asks after another page records prices and leaves the archive untouched',function()
    reset();seed();A.OpenSuite('Scan');drain()
    local source=A.LatestMarketRecord();local before=A.StorageIdentity(source);local calls=#T.calls()
    local old=A.suite.data
    M:Remember(T.key(201),'Cloth',55,90);drain()
    check(A.suite.data~=old)
    local found;for _,r in ipairs(A.suite.data)do if r.key.itemID==201 then found=r end end
    eq(found.price,55);eq(found.quantity,90);eq(A.StorageIdentity(source),before);eq(#T.calls(),calls)
    local cache=A.scanViewCache;for _=1,30 do A.RefreshSuite()end;eq(A.scanViewCache,cache)
end)

test('explicit archived Scan views retain original observations after live checks',function()
    reset();seed();local source=A.LatestMarketRecord();check(A.LoadArchivedScan(A.ScanIdentity(source)))
    A.OpenSuite('Scan');drain();local calls=#T.calls()
    M:Remember(T.key(201),'Cloth',55,90);drain()
    for _,r in ipairs(A.suite.data)do if r.key.itemID==201 then eq(r.browsePrice,100);eq(r.price,nil)end end
    eq(#T.calls(),calls);check(A.snapshot.explicitArchive)
end)

test('saved Shopping results and selected details reprice in place without a new search',function()
    reset();seed();A.OpenSuite('Shopping');M:BrowseSaved('201');drain();eq(#M.rows,1)
    A.suite.selected=M.rows[1];local old=A.suite.selected;local calls=#T.calls()
    M:Remember(T.key(201),'Cloth',45,70);drain()
    eq(#M.rows,1);eq(M.rows[1].price,45);eq(M.rows[1].quantity,70)
    eq(A.suite.selected,M.rows[1]);check(A.suite.selected~=old);check(not M.savedBrowse);eq(#T.calls(),calls)
    local rows=M.rows;for _=1,30 do A.RefreshSuite()end;eq(M.rows,rows);check(not M.savedPriceJob)
end)

test('large saved Shopping price refreshes yield and cannot replace a later live listing view',function()
    reset();item(201,100);M:Remember(T.key(201),'Cloth',100,100);drain()
    A.OpenSuite('Shopping');M.view='savedCatalogue';M.savedBrowse=nil;M.rows={}
    for i=1,5000 do M.rows[i]={key=T.key(201),name='Cloth',price=90}end
    local old=M.rows;local calls=#T.calls()
    A.RefreshSavedBrowsePrices();check(M.savedPriceJob);eq(M.rows,old)
    A.SavedBrowsePriceWork(A.WorkBudget(8,100));check(M.savedPriceJob.index<=9);eq(M.rows,old)
    M.view='offers';local live={{key=T.key(201),auctionID=99,price=222}};M.rows=live
    A.SavedBrowsePriceWork(A.WorkBudget(100,100));eq(M.rows,live);check(not M.savedPriceJob);eq(#T.calls(),calls)
end)

test('DE saved gear reprices after exact checks including same-second quotes without changing source offers',function()
    reset();seed();A.OpenSuite('Disenchant');drain();eq(#A.rows,1)
    local offer=A.offers[1];local old=offer.buyout;local calls=#T.calls()
    M:Remember(T.key(101),'Vest',500,2);A.eventFrame.scripts.OnUpdate(nil,1.01);drain()
    eq(A.rows[1].buyout,500);eq(offer.buyout,old);check(A.rows[1].snapshotOnly);check(not A.rows[1].auctionID)
    M:Remember(T.key(101),'Vest',nil,0);A.eventFrame.scripts.OnUpdate(nil,1.01);drain();eq(#A.rows,0);eq(offer.buyout,old)
    M:Remember(T.key(101),'Vest',600,1);A.eventFrame.scripts.OnUpdate(nil,1.01);drain();eq(A.rows[1].buyout,600);eq(#T.calls(),calls)
end)

test('DE batches price changes until the active market job finishes and stays idle afterward',function()
    reset();seed();A.OpenSuite('Disenchant');drain();A.deValuationDirty=nil;A.deRefreshMinute=math.floor(time()/60)
    local old=A.rows
    M:Begin('search',function()end,T.key(101),false)
    M:Remember(T.key(101),'Vest',700,2);A.eventFrame.scripts.OnUpdate(nil,1.01);eq(A.rows,old);check(A.deValuationDirty)
    M:Remember(T.key(101),'Vest',600,2);A.eventFrame.scripts.OnUpdate(nil,1.01);eq(A.rows,old)
    M:Complete({rows={}});A.eventFrame.scripts.OnUpdate(nil,1.01);drain();eq(A.rows[1].buyout,600)
    local fresh=A.rows;local calls=#T.calls()
    for _=1,20 do A.eventFrame.scripts.OnUpdate(nil,1.01)end
    eq(A.rows,fresh);eq(#T.calls(),calls)
end)

test('DE explicit archives and checked auction offers never acquire an unrelated newer asking price',function()
    reset();seed();A.OpenSuite('Disenchant');drain();local offer=A.offers[1];local original=offer.buyout
    M:Remember(T.key(101),'Vest',500,2)
    eq(A.RefreshedDEOffer(offer,{explicitArchive=true}),offer);eq(offer.buyout,original)
    local checked={key=T.key(101),auctionID=77,quantity=1,buyout=1234}
    eq(A.RefreshedDEOffer(checked,A.snapshot,A.LatestMarketRecord()),checked);eq(checked.buyout,1234)
end)

test('writ and crate warm lists and selected totals share updated saved prices',function()
    reset();UnitLevel=function()return 60 end;C_QuestLog={IsOnQuest=function()return false end,IsQuestFlaggedCompleted=function()return false end}
    A.Writs={{id=501,quest=901,itemID=201,name='Cloth',quantity=2,rep=75,minLevel=10,profession='Tailoring',tier='Journeyman'}}
    A.Crates={{id=502,name='Cloth Crate',quality=1,minLevel=10,tier='Apprentice',favor=5,fills={{id=201,name='Cloth',quantity=4}}}}
    for _,id in ipairs({201,501,502})do item(id,100);M:Remember(T.key(id),'Item '..id,100,100)end
    A.OpenProfessions('Writs');drain();eq(P.writCache.rows[1].total,300)
    A.OpenProfessions('Crates');drain();eq(P.crateCache.rows[1].total,500)
    local v=A.professionPanel;v.selected=v.data[1];A.RefreshProfessions();local calls=#T.calls()
    M:Remember(T.key(201),'Cloth',25,100);drain()
    eq(v.selected.total,200);eq(v.selected.perRep,40)
    A.OpenProfessions('Writs');drain();eq(v.data[1].total,150);eq(v.data[1].perRep,2);eq(#T.calls(),calls)
end)

test('tooltip price caches update on new observations and price revisions stay stable when nothing changes',function()
    reset();item(201,100);M:Remember(T.key(201),'Cloth',100,100);drain()
    eq(A.LastAuctionPrice(T.key(201)).unit.price,100)
    local before=A.PriceRevision();T.advance(60);eq(A.PriceRevision(),before)
    M:Remember(T.key(201),'Cloth',125,100);check(A.PriceRevision()~=before)
    eq(A.LastAuctionPrice(T.key(201)).unit.price,125);eq(#T.calls(),0)
end)


test('Home and saved Selling values follow recipe prices while a manually entered posting price stays unchanged',function()
    reset();seed();craft();A.OpenSuite('Home');drain()
    local old=A.HomeData();eq(old.opportunities[1].cost,200);eq(old.opportunities[1].profit,750)
    local calls=#T.calls();M:Remember(T.key(201),'Cloth',25,200);drain()
    local updated=A.HomeData();check(updated~=old);eq(updated.opportunities[1].cost,50);eq(updated.opportunities[1].profit,900)
    A.OpenSuite('Selling');M.bags={{key=T.key(201),name='Cloth',quantity=10}};A.suite.selected=M.bags[1]
    A.SetSellPrice(777);local draft=A.suite.sellPrice:Signature();A.RefreshSuite()
    eq(M.bags[1].price,25)
    M:Remember(T.key(201),'Cloth',30,200);A.RefreshSuite()
    eq(M.bags[1].price,30);eq(A.suite.sellPrice:Signature(),draft);eq(#T.calls(),calls)
end)

test('Scan retains visible rows during a bounded price update instead of flashing an empty list',function()
    reset();item(201,100);M:Remember(T.key(201),'Cloth',100,200);drain()
    A.marketSnapshot={}
    for i=1,3000 do A.marketSnapshot[i]={key=T.key(201),name='Cloth',price=100,quantity=1,checked=true,seen=time()}end
    A.OpenSuite('Scan');drain();local old=A.suite.data;eq(#old,3000)
    T.advance(1);M:Remember(T.key(201),'Cloth',75,200);A.RefreshSuite()
    eq(A.suite.data,old);check(A.scanViewJob and A.scanViewJob.background)
    local calls=#T.calls();drain();eq(#A.suite.data,3000);check(A.suite.data~=old)
    eq(A.suite.data[1].price,75);eq(#T.calls(),calls)
end)

A.BuiltinRecipes,A.Writs,A.Crates,UnitLevel,C_QuestLog=builtin,writs,crates,level,quests
T.reset()
