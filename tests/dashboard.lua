local T=...
local A,M,P,test,eq,check=T.A,T.M,T.A.Profession,T.test,T.eq,T.check
local key=T.key
local function reset()
    T.reset();M.history={};A.db.history={[M.scope]=M.history};A.db.lists={Default={}};M.listName='Default'
    A.linkKeyIndex,A.craftCache,A.homeCache,A.homeJob,A.priceStatsCache=nil,nil,nil,nil,{}
    A.Mailbox.job,P.craftRun=nil,nil;P.revision=0;A.recipeRevision=0;P:State()
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    T.bag(nil)
end
local function drain()
    for _=1,20000 do
        A.BackgroundTick()
        if not A.homeJob and not A.loadJob and not A.deJob and not A.historyJob and not A.HistoryPending() then return end
    end
    error('Background jobs did not finish')
end
local function recipe(id)
    T.setupItem(101,2,4,10);T.setupItem(10940,1,7,1)
    M:Remember(key(101),'Vest',1000,50);M:Remember(key(10940),'Dust',100,50)
    local r={id=id or 1,key=key(101),itemID=101,link='item:101',name='Test craft',output=1,minimumOutput=1,ownerVerified=true,profession='Alchemy',reagents={{id=10940,quantity=2}}}
    A.features.recipes[tostring(r.id)]=r;return r
end
local function filter(age,complete,days,samples)
    check(A.SaveQuality({maxAgeHours=age or 0,fullScan=complete or false,minDays=days or 0,minSamples=samples or 0}))
end
test('home work yields and publishes one complete model without queries',function()
    reset();for i=1,2000 do A.AddLedger({kind='Sale',profit=10,quantity=1,cash=20,at=time()})end
    check(not A.HomeData());A.HomeWork(A.WorkBudget(10,2));check(A.homeJob);eq(A.homeJob.index,11);check(not A.homeCache)
    drain();local model=A.HomeData();eq(model.today,20000);eq(model.sales,2000);eq(#T.calls(),0)
    eq(A.HomeData(),model)
end)
test('home distinguishes realized outcomes from purchases estimates and unknown costs',function()
    reset();local d=date('*t',time());local midnight=time()-d.hour*3600-d.min*60-d.sec
    A.AddLedger({kind='Sale',profit=500,cash=1000,at=time()});A.AddLedger({kind='Sale',cash=800,at=time()})
    A.AddLedger({kind='Purchase',cash=-9000,at=time()});A.AddLedger({kind='Expiration',profit=-40,at=time()})
    A.AddLedger({kind='Sale',profit=700,at=midnight-1});A.AddLedger({kind='Sale',profit=900,at=time()+10})
    A.HomeData();drain();local m=A.HomeData();eq(m.today,460);eq(m.unknown,1);eq(m.sales,2);eq(m.buckets[6].profit,700)
    A.AddLedger({kind='Sale',profit=-50,at=time()});check(not A.HomeData());drain();eq(A.HomeData().today,410)
end)
test('home counts only owned profitable crafts and restock rules with known costs',function()
    reset();local r=recipe();P:SaveRestock(r.id,4,10,20)
    local foreign=recipe(2);foreign.ownerVerified=false
    A.HomeData();drain();local m=A.HomeData();eq(m.learned,1);eq(m.crafts,1);eq(m.restock,1);eq(m.opportunities[1].profit,750)
    filter(0,true);A.HomeData();drain();eq(A.HomeData().crafts,0);eq(#T.calls(),0)
end)
test('home scope and mid-job revision changes never publish an old model',function()
    reset();A.AddLedger({kind='Sale',profit=100});A.HomeData();local first=A.homeJob
    A.AddLedger({kind='Sale',profit=200});A.HomeWork(A.WorkBudget(100,2));check(not A.homeJob);check(not A.homeCache)
    A.HomeData();drain();eq(A.HomeData().today,300)
    local scope=M.scope;M.scope=scope..'-alt';A.InitFeatures();P:State();A.HomeData();drain();eq(A.HomeData().today,0);M.scope=scope;A.InitFeatures()
end)
test('Home compares complete scans for restocks, watch targets and newly profitable favorites offline',function()
    reset();local r=recipe();r.favorite=true
    A.db.lists.Default={{name='Herb',key=key(10940),maximum=200},{name='Gem',key=key(103),maximum=0},
        {name='Gear',key=key(105),maximum=200},{name='Variants',key=key(106),maximum=200}}
    local function market(dust,gem,complete)
        local function row(id,p) return {key=key(id),price=p,checked=true,quantity=9} end
        A.snapshot={startedAt=time(),completedAt=time(),complete=complete,fullMarket=true,method='bulk'}
        A.marketSnapshot={row(101,1000),row(10940,dust),{key=key(105),checked=false,browsePrice=dust,quantity=4,commodity=false}}
        A.marketSnapshot[2].key.itemLevel=12
        local variant=row(106,dust);variant.key.itemLevel=15;table.insert(A.marketSnapshot,variant)
        if not gem then local second=row(106,dust);second.key.itemLevel=16;table.insert(A.marketSnapshot,second) end
        if gem then table.insert(A.marketSnapshot,row(103,250)) end
        A.SaveScan()
    end
    market(500,false,true);check(A.HomeScanChanges().message:find('two full',1,true))
    T.advance(10);market(100,true,true);T.advance(10);market(500,false,false)
    local job=A.HomeScanChanges()
    A.HomeScanWork(A.WorkBudget(1,4));check(not job.ready)
    for _=1,500 do if job.ready then break end;A.HomeScanWork(A.WorkBudget(5,4)) end
    check(job.ready);eq(#job.rows,3)
    local found={};for _,change in ipairs(job.rows) do found[change.name]=change.detail end
    eq(found.Gem,'Back in stock | Default');eq(found.Herb,'Reached target price | Default')
    eq(found[r.name],'Became profitable to craft');eq(found.Gear,nil)
    M:Remember(key(10940),'Dust',5000,1);eq(A.HomeScanChanges(),job)
    A.OpenSuite('Home');A.RefreshHome();eq(A.suite.home.section:GetText(),'Since last scan')
    A.suite.home.toggle.scripts.OnClick();eq(A.suite.home.section:GetText(),'Worth a closer look')
    eq(#T.calls(),0)
end)
test('Home pages through watched changes and resolves an unlearned favorite from the bundled recipes',function()
    reset()
    A.BuiltinRecipes={Alchemy={{s=98765,i=101,n='Alt potion',r={{10940,1}}}}}
    P:State().recipeFavorites={['98765']=true}
    local function save(price,restock)
        A.snapshot={startedAt=time(),completedAt=time(),complete=true,fullMarket=true,method='bulk'}
        A.marketSnapshot={}
        local function append(id,n)
            A.marketSnapshot[#A.marketSnapshot+1]={key=key(id),checked=true,quantity=2,price=n}
        end
        append(101,100);append(10940,price)
        for id=501,520 do append(id,50) end
        if restock then for id=701,704 do append(id,70) end end
        A.SaveScan()
        local r=A.LatestMarketRecord();local builder
        for _,row in ipairs(A.marketSnapshot)do builder=A.AppendHistoryLocator(builder,row.key)end
        A.PublishHistoryLocator(r,builder)
    end
    for id=701,704 do table.insert(A.db.lists.Default,{name='Item '..id,key=key(id),maximum=0}) end
    save(100,false);T.advance(1);save(10,true)
    A.OpenSuite('Home');local job=A.HomeScanChanges()
    for _=1,100 do if job.ready then break end;A.BackgroundTick() end
    A.RefreshHome();check(job.ready);eq(#job.rows,5)
    local v=A.suite.home;check(v.next:IsShown());v.next.scripts.OnClick()
    eq(v.opportunities[2].data.name,'Alt potion');check(not v.opportunities[3]:IsShown());eq(#T.calls(),0)
    P.craftCatalogue=nil
end)
test('DE top opportunities are prepared with the bounded analysis and obey filters',function()
    reset();T.archivePrice(1000);A.offers={}
    for i=1,400 do A.offers[i]={key=key(101),item=T.armor(101),quantity=1,buyout=500+i,auctionID=i}end
    A.Rebuild(true);drain();eq(#A.deTop,3);eq(A.deTop[1].buyout,501);eq(A.HomeOpportunities({opportunities={}})[1].row,A.deTop[1])
    filter(0,false,0,1);A.Rebuild(true);drain();eq(#A.rows,0);eq(#A.deTop,0);eq(A.deQualityHidden,400)
end)
test('quality defaults preserve results and reject invalid filter ranges atomically',function()
    reset();T.archivePrice(1000);A.Rebuild(true);drain();eq(#A.rows,1);check(not A.QualityActive())
    check(not A.SaveQuality({maxAgeHours=-1,fullScan=false,minDays=0,minSamples=0}));eq(A.QualitySettings().maxAgeHours,0)
    check(not A.SaveQuality({maxAgeHours=0,fullScan=false,minDays=3.5,minSamples=0}))
end)
test('quality freshness checks DE purchase and every material with unknown age excluded',function()
    reset();T.archivePrice(1000,{at=time()-7201});A.Rebuild(true);drain();local row=A.rows[1]
    filter(1);check(not A.QualityDE(row));A.snapshot.completedAt=time();row.seenAt=time()-7201;check(not A.QualityDE(row))
    row.seenAt=time();check(A.QualityDE(row));A.snapshot.completedAt=nil;A.snapshot.startedAt=nil;check(not A.QualityDE(row))
end)
test('quality history days count complete market days not repeat scans partial scans or live queries',function()
    reset();T.archivePrice(1000,{at=time()-2*86400});T.archivePrice(1100,{at=time()-2*86400+1});T.archivePrice(900,{at=time()-86400,complete=false})
    M:Remember(key(101),'Vest',1200,10);eq(A.PriceStats(key(101)).scanDays,1)
    filter(0,false,2);check(not A.QualityPrice(key(101),time(),true))
    T.archivePrice(1300);check(A.QualityPrice(key(101),time(),true))
end)
test('quality DE sample threshold uses exact variants and expires observed results after ninety days',function()
    reset();T.archivePrice(1000);A.Rebuild(true);drain();local row=A.rows[1];row.item.key=row.key
    filter(0,false,0,2);A.RecordDisenchant(row.item,{[10940]=2});check(not A.QualityDE(row))
    A.RecordDisenchant(row.item,{[10940]=1});check(A.QualityDE(row))
    local changed={};for k,v in pairs(row.item)do changed[k]=v end;changed.key=key(101);changed.key.itemSuffix=4
    local original=row.item;row.item=changed;check(not A.QualityDE(row));row.item=original
    T.advance(91*86400);check(not A.QualityDE(row))
end)
test('craft quality checks reagent age and complete provenance independently of output',function()
    reset();local r=recipe();filter(1);check(A.QualityCraft(A.CraftQuote(r)))
    T.advance(7201);M:Remember(key(101),'Vest',1000,10);check(not A.QualityCraft(A.CraftQuote(r)))
    M:Remember(key(10940),'Dust',100,10);check(A.QualityCraft(A.CraftQuote(r)))
    filter(0,true);check(not A.QualityCraft(A.CraftQuote(r)))
    T.advance(1);T.archivePrice(1000);T.archivePrice(100,{key=key(10940)});check(A.QualityCraft(A.CraftQuote(r)))
end)
test('profiles roundtrip settings exact variants groups legacy recipes and booleans',function()
    reset();local r=recipe('|cffffd000|Htrade:1|h[Recipe]|h|r');P:SaveRestock(r.id,4,20,10)
    local k=key(101);k.itemSuffix=-7;A.db.lists['Favorites']={{key=k,name='Vest',quantity=2,maximum=600,restock=true}}
    check(P:SaveGroup('Armor',{minimum=100,normal=500,maximum=1000,cap=5,keep=1,expirations=4,duration=2},k))
    check(A.SaveDealRule('Deals','vest',65,800,4));A.db.priceCaps[10940]=80;A.options.glow=false
    local code,why=A.ExportProfile();check(code,why);check(code:match('^FA1:'));local decoded,detail=A.DecodeProfile(code);check(decoded,detail)
    eq(A.ExportProfile(decoded),code);eq(decoded.lists.Favorites[1].key.itemSuffix,-7);eq(decoded.options.glow,false);eq(decoded.craftRestock[r.id].target,4)
end)
test('profile import rejects executable strings corruption extra fields and hostile lengths without mutations',function()
    reset();local original=A.db.settings;local code=A.ExportProfile();check(code)
    for _,bad in ipairs({'return os.execute("anything")',code:sub(1,-2),code..'00','FA1:'..string.rep('00',140000),'FA1:74393939393939393939393a'})do
        check(not A.DecodeProfile(bad));eq(A.db.settings,original)
    end
    local p=A.CaptureProfile();p.ledger={};check(not A.ValidateProfile(p));p.ledger=nil;p.options.uiScale=99;check(not A.ValidateProfile(p))
    p=A.CaptureProfile();p.lists.Default={{key=key(0),quantity=1,maximum=1}};check(not A.ValidateProfile(p))
end)
test('profile preview is inert apply preserves histories ledger recipes and undo restores settings',function()
    reset();recipe();A.AddLedger({kind='Purchase',quantity=1,cash=-100,key=key(101)})
    T.archivePrice(1000);local ledger,scans,recipes=A.features.ledger,A.db.scanArchive,A.features.recipes
    local p=A.CaptureProfile();p.settings.minProfit=1234;p.options.glow=false;p.lists={Imported={{key=key(10940),name='Dust',quantity=4,maximum=100}}}
    check(A.StageProfile(p,'Example'));eq(A.db.settings.minProfit,0);check(A.ApplyProfile());eq(A.db.settings.minProfit,1234);eq(A.options.glow,false)
    eq(A.features.ledger,ledger);eq(A.db.scanArchive,scans);eq(A.features.recipes,recipes);eq(M.listName,'Default')
    check(A.db.lists.Imported);check(A.UndoProfile());eq(A.db.settings.minProfit,0);check(not A.db.lists.Imported)
    eq(#T.calls(),0)
end)
test('profile apply refuses active transactions and preview from another character',function()
    reset();local p=A.CaptureProfile();p.settings.minProfit=400;A.StageProfile(p,'Other')
    M.pending={state='review'};check(not A.ApplyProfile());eq(A.db.settings.minProfit,0);M.pending=nil
    local scope=M.scope;M.scope=scope..'-alt';A.InitFeatures();check(not A.ApplyProfile());M.scope=scope;A.InitFeatures()
    A.Mailbox.job={};check(not A.ApplyProfile());A.Mailbox.job=nil;P.craftRun={};check(not A.ApplyProfile());P.craftRun=nil
    check(A.ApplyProfile())
end)
test('named profiles are account shared deep copies with a finite saved setup limit',function()
    reset();check(A.SaveNamedProfile('Crafter'));A.db.settings.minProfit=444;eq(A.db.profileLibrary.Crafter.data.settings.minProfit,0)
    local scope=M.scope;M.scope=scope..'-alt';A.InitFeatures();check(A.db.profileLibrary.Crafter);M.scope=scope;A.InitFeatures()
    for i=1,24 do check(A.SaveNamedProfile('Profile '..i))end;check(not A.SaveNamedProfile('Overflow'));check(A.SaveNamedProfile('Crafter'))
end)
test('dashboard and configuration views hide underlying tables and navigate without market requests',function()
    reset();T.archivePrice(1000);A.OpenSuite('Home');drain();A.RefreshSuite()
    eq(A.suite.tab,'Home');check(not A.suite.tablePanel:IsShown());eq(A.suite.home.cards[2].value:GetText(),'1')
    A.suite.home.cards[1].scripts.OnClick();eq(A.suite.tab,'ProfitLoss')
    for _,tab in ipairs({'Home','Profiles','Quality'})do A.OpenSuite(tab);A.RefreshSuite();check(not A.suite.tablePanel:IsShown());check(A.suite.panels[tab]:IsShown())end
    A.OpenSuite('Scan');check(A.suite.tablePanel:IsShown());eq(#T.calls(),0)
end)
test('home chart empty state and navigation handle no saved scans or learned recipes',function()
    reset();A.OpenSuite('Home');drain();A.RefreshSuite();local v=A.suite.home
    eq(v.cards[2].value:GetText(),'0');eq(v.cards[3].value:GetText(),'0');check(v.chartEmpty:IsShown());check(v.empty:IsShown())
    check(v.footer:GetText():find('No saved market scan',1,true));eq(#T.calls(),0)
end)
test('home keeps completed cards visible while metadata refreshes its model',function()
    reset();A.AddLedger({kind='Sale',profit=500,cash=1000,at=time()});A.OpenSuite('Home');drain();A.RefreshSuite()
    local v=A.suite.home;local text=v.cards[1].value:GetText();local model=v.model
    A.ItemDataLoaded(712345,true);A.RefreshSuite()
    check(A.homeJob);eq(v.cards[1].value:GetText(),text);eq(v.model,model)
    drain();A.RefreshSuite();check(v.model~=model);eq(v.cards[1].value:GetText(),text);eq(#T.calls(),0)
end)
test('home uses local calendar boundaries across daylight-saving changes',function()
    reset();local oldTime=time;local stamp=os.time({year=2026,month=11,day=6,hour=12,min=0,sec=0})
    time=function(t)return t and os.time(t) or stamp end
    A.HomeData();drain();local model=A.HomeData()
    for i,b in ipairs(model.buckets)do eq(b.at,os.time({year=2026,month=11,day=i-1,hour=0,min=0,sec=0}))end
    time=oldTime
end)
test('complete-scan quality excludes focused DE scans',function()
    reset();T.archivePrice(1000);A.Rebuild(true);drain();local row=A.rows[1]
    filter(0,true);check(A.QualityDE(row));A.snapshot.fullMarket=false;check(not A.QualityDE(row))
end)
