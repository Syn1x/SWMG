local T=...
local A,M,P,S,F,test,eq,check=T.A,T.M,T.A.Profession,T.A.Scanner,T.scan,T.test,T.eq,T.check
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.Mailbox.job=nil
    A.suite,A.window,A.professionPanel,A.professionHost=nil,nil,nil,nil
    A.auctionButton,A.suiteHost,A.dockProxy,A.tabLibrary=nil,nil,nil,nil
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    P:Changed()
end
local function row(id,price,class)
    local r=T.setupItem(id,class==4 and 2 or 1,class,10)
    r.minPrice,r.totalQuantity=price,20;F.item(id).maxStack=class==4 and 1 or 20;return r
end
local function seed(extra)
    local rows={row(10940,1000,7),row(10938,4000,7),row(201,100,7)}
    for _,r in ipairs(extra or {row(101,500,4)})do rows[#rows+1]=r end
    F.start(rows,'summary');check(A.tabPreload,'Finished market scan must schedule warmup')
    return A.LatestMarketRecord()
end
local function indexes()
    local pending=A.tabPreload;A.tabPreload=nil
    for _=1,2000 do A.BackgroundTick()end
    A.tabPreload=pending
end
local function finish()
    for _=1,5000 do A.BackgroundTick();if not A.tabPreload then return end end
    error('Tab preload did not finish at stage '..A.tabPreload.stage)
end
local function recipes(n)
    A.BuiltinRecipes={Tailoring={}}
    for i=1,n do A.BuiltinRecipes.Tailoring[i]={s=i,i=101,n='Robe '..i,c=1,q=2,r={{201,2,'Cloth'}}}end
end

test('market completion preloads saved tabs without UI, queries, selection changes or history writes',function()
    reset();recipes(40);local source=seed();indexes()
    local snapshot,offers,prices,market,rows=A.snapshot,A.offers,A.prices,A.marketSnapshot,A.rows
    local selected={marker=true};A.selected=selected;local status=A.status
    local identity=A.StorageIdentity(source);local calls=#T.calls();local scans=#A.ScanLog()
    finish()
    eq(A.snapshot,snapshot);eq(A.offers,offers);eq(A.prices,prices);eq(A.marketSnapshot,market);eq(A.rows,rows)
    eq(A.selected,selected);eq(A.status,status);eq(A.suite,nil);eq(A.window,nil);eq(A.professionPanel,nil)
    check(A.craftCache);check(P.craftDECache);check(A.archiveIndex.overview);check(A.homeCache);check(A.vendorFlipCache)
    check(A.scanViewCache);check(A.dePreloadedPreview.valuation.done)
    eq(A.StorageIdentity(source),identity);eq(#A.ScanLog(),scans);eq(#T.calls(),calls)
end)

test('preloaded recipe history scan and DE caches are reused on first visit',function()
    reset();recipes(40);seed();finish()
    local craft,craftDE,history,scan,de=A.craftCache.rows,P.craftDECache.rows,A.archiveIndex.overview,A.scanViewCache.rows,A.dePreloadedPreview.valuation.rows
    eq(#craft,40);eq(#craftDE,25);eq(#de,1);eq(de[1].profit,1552)
    local rows,_,pending=A.CraftingRows('');eq(rows,craft);check(not pending);check(not A.craftCatalogueJob)
    rows,_,pending=P:CraftDERows('');eq(rows,craftDE);check(not pending);check(not P.craftDEJob)
    rows,pending=A.ArchivedHistoryRows();eq(rows,history);check(not pending)
    rows,pending=A.ScanViewRows('');eq(rows,scan);check(not pending)
    A.selected={marker=true}
    check(A.BuildDEPreview());eq(A.rows,de);check(not A.deJob);check(not A.dePreviewJob);check(not A.selected)
end)

test('preload starts only after a finished full market scan and never at login or stopped scan',function()
    reset();A.BackgroundTick();check(not A.tabPreload);check(not A.craftCatalogueJob)
    S:Start('summary');check(not A.tabPreload);S:Stop('test');check(not A.tabPreload)
    seed();finish();A.tabPreload=nil
    S.run={method='candidates',fullMarket=false,offers={},prices={},catalogue={},marketCount=0,checked=0,skipped=0,candidateExcluded=0,startedAt=time(),sourceComplete=true}
    S:Finish();check(not A.tabPreload)
end)

test('hidden preloading pauses in combat and during auction or mailbox work',function()
    reset();seed();indexes();local pending=A.tabPreload;local stage=pending.stage
    local combat=InCombatLockdown
    InCombatLockdown=function()return true end;A.TabPreloadWork(function()error('Combat must not consume budget')end);InCombatLockdown=combat
    M.pending={};A.TabPreloadWork(function()error('Transaction must pause warmup')end);M.pending=nil
    M.job={};A.TabPreloadWork(function()error('Live search must pause warmup')end);M.job=nil
    S.run={};A.TabPreloadWork(function()error('Scanner must pause warmup')end);S.run=nil
    A.Mailbox.job={};A.TabPreloadWork(function()error('Mail must pause warmup')end);A.Mailbox.job=nil
    eq(A.tabPreload,pending);eq(pending.stage,stage);finish();check(A.craftCache)
end)

test('preload respects exhausted shared budgets operation caps and half millisecond slices',function()
    reset();recipes(1000);seed();indexes();A.tabPreload.stage=3
    A.TabPreloadWork(function()return false end);check(not A.craftCatalogueJob)
    local step=P.DECatalogueStep;local steps=0
    P.DECatalogueStep=function(...)steps=steps+1;return step(...)end
    A.TabPreloadWork(function()return true end);check(steps>0 and steps<=128)
    local clock=A.Milliseconds;local ms=0;A.Milliseconds=function()ms=ms+.1;return ms end
    steps=0;A.TabPreloadWork(function()return true end);check(steps<=5)
    A.Milliseconds=clock;P.DECatalogueStep=step
end)

test('visible recipe work gets priority over preloading and uses the same job',function()
    reset();recipes(1000);seed();indexes();A.tabPreload.stage=3
    A.CraftingRows('',true);local job=A.craftCatalogueJob
    A.suite=T.widget();A.suite.tab='Crafting';A.suite:Show()
    local work=A.CraftCatalogueWork;local foreground,hidden=0,0
    A.CraftCatalogueWork=function(budget,preload)if preload then hidden=hidden+1 else foreground=foreground+1 end;return work(budget,preload)end
    A.BackgroundTick();A.CraftCatalogueWork=work
    eq(A.craftCatalogueJob,job);eq(foreground,1);eq(hidden,0);check(job.catalogue.cursor or job.catalogue.phase~='characters')
    A.suite=nil;finish()
end)

test('a newer market or character scope cancels obsolete preloads without publishing DE results',function()
    reset();seed();indexes();A.tabPreload.stage=2
    A.TabPreloadWork(A.WorkBudget(2,1));check(A.dePreviewWarm)
    local old=A.tabPreload;seed({row(101,900,4)});check(A.tabPreload~=old);check(not A.dePreviewWarm);finish()
    eq(A.dePreloadedPreview.valuation.rows[1].buyout,900)
    A.QueueTabPreload();local scope=M.scope;M.scope=scope..'-alt'
    A.TabPreloadWork(function()return true end);check(not A.tabPreload);check(not A.dePreloadedPreview)
    M.scope=scope;A.InitFeatures()
end)

test('preloaded DE values match foreground results with sorting filtering and quality context',function()
    reset();local extras={};for i=1,600 do extras[i]=row(20000+i,100+i,4)end
    seed(extras);A.sortField='roi';A.SaveQuality({maxAgeHours=1,fullScan=true,minDays=0,minSamples=0});finish()
    local warm=A.dePreloadedPreview.valuation;check(warm.done);eq(#warm.rows,600)
    A.BuildDEPreview(true)
    for _=1,3000 do A.BackgroundTick();if not A.dePreviewJob and not A.deJob then break end end
    eq(#A.rows,#warm.rows)
    for i,r in ipairs(A.rows)do eq(r.item.id,warm.rows[i].item.id);eq(r.profit,warm.rows[i].profit);eq(r.roi,warm.rows[i].roi)end
    local source=A.LatestMarketRecord();source.meta.complete=false;A.archiveRevision=A.archiveRevision+1
    A.dePreviewCache=nil;A.window=nil;A.QueueTabPreload();finish();eq(#A.dePreloadedPreview.valuation.rows,0)
end)

test('preload honors saved searches and late DE metadata updates without repeating market queries',function()
    reset();recipes(40);A.FeatureState().filters.crafting='Robe 12';A.FeatureState().filters.scan='101'
    local r=row(102,600,4);F.item(102).uncached=true
    seed({row(101,500,4),r});finish();eq(#A.craftCache.rows,1);eq(A.craftCache.rows[1].recipe.id,12)
    eq(#A.scanViewCache.rows,1);eq(A.scanViewCache.rows[1].key.itemID,101)
    local ready=A.dePreloadedPreview;eq(#ready.valuation.rows,1);check(ready.pending[102]);local calls=#T.calls()
    F.item(102).uncached=false;T.event('ITEM_DATA_LOAD_RESULT',102,true);check(ready.head<=ready.tail)
    A.OpenSuite('Disenchant')
    for _=1,300 do T.advance(.02);A.BackgroundTick()end
    eq(#A.rows,2);eq(#A.offers,2);eq(#T.calls(),calls);check(not A.dePreviewJob)
end)

test('incremental preload sorting matches DE ordering and yields before completion',function()
    reset()
    for _,field in ipairs({'profit','roi','buyout'})do
        local job={rows={}};local expected={}
        for i=1,1001 do local row={profit=i%31,roi=i%21,buyout=i%77,auctionID=i};job.rows[i]=row;expected[i]=row end
        A.SortRows(expected,field);check(not A.PreloadSort(job,A.WorkBudget(1,1),A.DERowOrder(field)))
        local ticks=0;while not A.PreloadSort(job,A.WorkBudget(16,1),A.DERowOrder(field))do ticks=ticks+1;check(ticks<1000)end
        eq(#job.rows,#expected);for i,row in ipairs(expected)do eq(job.rows[i],row)end
    end
end)

test('opening DE during preload takes over partially prepared metadata and valuation',function()
    reset();local extras={};for i=1,1500 do extras[i]=row(30000+i,500,4)end
    seed(extras);indexes();A.tabPreload.stage=2
    for _=1,1000 do
        A.TabPreloadWork(A.WorkBudget(5,1))
        if A.dePreviewWarm and A.dePreviewWarm.index>20 then break end
    end
    local warm=A.dePreviewWarm;check(warm and warm.index<warm.count);local index=warm.index
    A.BuildDEPreview();eq(A.dePreviewJob,warm);check(warm.index>=index);check(not A.dePreviewWarm)
    for _=1,2000 do A.BackgroundTick();if not A.deJob and not A.dePreviewJob then break end end
    eq(#A.rows,1500)
    -- A later pass can also hand over a half-completed profit calculation.
    A.dePreviewCache=nil;A.QueueTabPreload();A.tabPreload.stage=2
    for _=1,2000 do
        A.TabPreloadWork(A.WorkBudget(16,1))
        local v=A.dePreloadedPreview
        if v and v.valuation and v.valuation.index>20 then break end
    end
    local q=A.dePreloadedPreview.valuation;check(not q.done);index=q.index
    A.BuildDEPreview();eq(A.deJob,q);eq(q.index,index)
    for _=1,2000 do A.BackgroundTick();if not A.deJob then break end end
    eq(#A.rows,1500);check(not A.deJob)
end)

test('preload refreshes DE freshness when a minute changes while later tabs prepare',function()
    reset();seed();indexes()
    for _=1,300 do A.BackgroundTick();if A.tabPreload.stage==3 then break end end
    eq(A.tabPreload.stage,3);local view=A.dePreloadedPreview;check(view.valuation.done)
    local clock=time;local stamp=time();time=function()return stamp+61 end
    finish();eq(view.valuation.signature,A.DESignature(view.prices));check(view.valuation.done)
    A.BuildDEPreview();check(not A.deJob);time=clock
end)
