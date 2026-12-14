local T=...
local A,M,P,S,F,test,eq,check=T.A,T.M,T.A.Profession,T.A.Scanner,T.scan,T.test,T.eq,T.check
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.Mailbox.job=nil
    A.suite,A.window,A.professionPanel,A.professionHost=nil,nil,nil,nil
    A.deValuationDirty=nil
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

test('market completion warms ordinary pages without DE work queries or snapshot changes',function()
    reset();recipes(40);local source=seed();indexes()
    local snapshot,offers,prices,market,rows=A.snapshot,A.offers,A.prices,A.marketSnapshot,A.rows
    local selected={marker=true};A.selected=selected;local status=A.status
    local identity=A.StorageIdentity(source);local calls=#T.calls();local scans=#A.ScanLog()
    finish()
    eq(A.snapshot,snapshot);eq(A.offers,offers);eq(A.prices,prices);eq(A.marketSnapshot,market);eq(A.rows,rows)
    eq(A.selected,selected);eq(A.status,status);eq(A.suite,nil);eq(A.window,nil);eq(A.professionPanel,nil)
    check(A.craftCache);check(not A.archiveIndex.overview and not A.historyOverviewJob);check(A.homeCache);check(A.vendorFlipCache);check(A.scanViewCache)
    check(not P.craftDEJob and not P.craftDECache and not A.deJob and not A.dePreviewJob and not A.dePreloadedPreview and not A.dePreviewWarm)
    eq(A.StorageIdentity(source),identity);eq(#A.ScanLog(),scans);eq(#T.calls(),calls)
end)

test('ordinary warmed caches are reused while DE first visit calculates from saved prices',function()
    reset();recipes(40);seed();finish()
    local craft,scan=A.craftCache.rows,A.scanViewCache.rows
    eq(#craft,40)
    local rows,_,pending=A.CraftingRows('');eq(rows,craft);check(not pending);check(not A.craftCatalogueJob)
    eq(#A.RecentTradeRows(),0);check(not A.historyOverviewJob and not A.archiveIndex.overview)
    rows,pending=A.ScanViewRows('');eq(rows,scan);check(not pending)
    local calls=#T.calls();A.OpenSuite('Disenchant')
    for _=1,1000 do A.BackgroundTick();if not A.deJob and not A.dePreviewJob then break end end
    eq(#A.rows,1);eq(A.rows[1].profit,1552);eq(#T.calls(),calls)
end)

test('preload starts only after a finished full market scan and never at login or stopped scan',function()
    reset();A.BackgroundTick();check(not A.tabPreload);check(not A.craftCatalogueJob)
    S:Start('summary');check(not A.tabPreload);S:Stop('test');check(not A.tabPreload);check(not A.deJob)
    seed();finish();A.tabPreload=nil
    S.run={method='candidates',fullMarket=false,offers={},prices={},catalogue={},marketCount=0,checked=0,skipped=0,candidateExcluded=0,startedAt=time(),sourceComplete=true}
    S:Finish();check(not A.tabPreload);check(not A.deJob)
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
    reset();recipes(1000);seed();indexes();A.tabPreload.stage=2
    A.TabPreloadWork(function()return false end);check(not A.craftCatalogueJob)
    local step=P.DECatalogueStep;local steps=0
    P.DECatalogueStep=function(...)steps=steps+1;return step(...)end
    A.TabPreloadWork(function()return true end);check(steps>0 and steps<=128)
    local clock=A.Milliseconds;local ms=0;A.Milliseconds=function()ms=ms+.1;return ms end
    steps=0;A.TabPreloadWork(function()return true end);check(steps<=5)
    A.Milliseconds=clock;P.DECatalogueStep=step
end)

test('visible recipe work gets priority over preloading and uses the same job',function()
    reset();recipes(1000);seed();indexes();A.tabPreload.stage=2
    A.CraftingRows('',true);local job=A.craftCatalogueJob
    A.suite=T.widget();A.suite.tab='Crafting';A.suite:Show()
    local work=A.CraftCatalogueWork;local foreground,hidden=0,0
    A.CraftCatalogueWork=function(budget,preload)if preload then hidden=hidden+1 else foreground=foreground+1 end;return work(budget,preload)end
    A.BackgroundTick();A.CraftCatalogueWork=work
    eq(A.craftCatalogueJob,job);eq(foreground,1);eq(hidden,0);check(job.catalogue.cursor or job.catalogue.phase~='characters')
    A.suite=nil;finish()
end)

test('a newer market or character scope cancels obsolete preloads',function()
    reset();recipes(1000);seed();indexes();A.tabPreload.stage=2
    A.TabPreloadWork(A.WorkBudget(2,1));check(A.craftCatalogueJob)
    local old=A.tabPreload;seed({row(101,900,4)});check(A.tabPreload~=old);finish()
    check(not A.dePreloadedPreview)
    A.QueueTabPreload();local scope=M.scope;M.scope=scope..'-alt'
    A.TabPreloadWork(function()return true end);check(not A.tabPreload)
    M.scope=scope;A.InitFeatures()
end)

test('preload honors saved searches without warming DE metadata',function()
    reset();recipes(40);A.FeatureState().filters.crafting='Robe 12';A.FeatureState().filters.scan='101'
    local r=row(102,600,4);F.item(102).uncached=true
    seed({row(101,500,4),r});finish();eq(#A.craftCache.rows,1);eq(A.craftCache.rows[1].recipe.id,12)
    eq(#A.scanViewCache.rows,1);eq(A.scanViewCache.rows[1].key.itemID,101)
    check(not A.dePreviewWarm and not A.dePreloadedPreview)
    local calls=#T.calls();A.OpenSuite('Disenchant')
    for _=1,300 do T.advance(.02);A.BackgroundTick()end
    eq(#A.rows,1)
    F.item(102).uncached=false;T.event('ITEM_DATA_LOAD_RESULT',102,true)
    for _=1,300 do T.advance(.02);A.BackgroundTick()end
    eq(#A.rows,2);eq(#A.offers,2);eq(#T.calls(),calls)
end)

test('restoring market data with the panel closed defers DE and Home never starts it',function()
    reset();seed();finish();local calls=#T.calls();local source=A.LatestMarketRecord();local identity=A.StorageIdentity(source)
    A.snapshot,A.offers,A.prices,A.marketSnapshot,A.rows=nil,{},{},{},{}
    check(A.UseLatestMarketScan())
    for _=1,100 do A.BackgroundTick()end
    check(not A.deJob and not A.dePreviewJob);check(A.deValuationDirty)
    A.OpenSuite('Home')
    for _=1,3 do T.advance(61);A.eventFrame.scripts.OnUpdate(nil,1) end
    check(not A.deJob and not A.dePreviewJob);check(not A.suite.progress.text:GetText():find('DE profits',1,true))
    eq(A.StorageIdentity(source),identity);eq(#T.calls(),calls)
end)

test('leaving DE pauses its job while Crafting completes and returning resumes saved analysis',function()
    reset();recipes(200);local extras={};for i=1,1800 do extras[i]=row(30000+i,500,4)end
    seed(extras);A.tabPreload=nil;indexes();A.OpenSuite('Disenchant')
    local job=A.dePreviewJob;check(job and job.visibleOnly);local cursor=job.index
    A.OpenSuite('Crafting');A.FeatureState().filters.craftProfitOnly=false
    for _=1,500 do A.BackgroundTick()end
    eq(A.dePreviewJob,job);eq(job.index,cursor);check(A.craftCache and #A.craftCache.rows==200)
    check(not A.suite.progress.text:GetText():find('DE profits',1,true))
    local calls=#T.calls();A.OpenSuite('Disenchant')
    for _=1,2000 do A.BackgroundTick();if not A.deJob and not A.dePreviewJob then break end end
    check(not A.deJob and not A.dePreviewJob);eq(#A.rows,1800);eq(#T.calls(),calls)
end)

test('hidden DE profit calculation cannot consume Crafting budget or claim its progress bar',function()
    reset();recipes(200);seed();finish();A.OpenSuite('Disenchant')
    for _=1,100 do A.BackgroundTick()end
    local offer=A.offers[1];A.offers={};for i=1,3000 do A.offers[i]=offer end
    A.Rebuild(true);local job=A.deJob;check(job and job.visibleOnly);local index=job.index
    A.OpenSuite('Crafting');A.craftCache=nil;A.CraftingRows('',true)
    for _=1,500 do A.BackgroundTick()end
    eq(A.deJob,job);eq(job.index,index);check(A.craftCache and #A.craftCache.rows==200)
    A.UpdateProgress(A.suite.progress);check(not A.suite.progress.text:GetText():find('DE profits',1,true))
    A.window:Show();A.suite.tab='Disenchant'
    for _=1,500 do A.BackgroundTick()end
    check(not A.deJob);eq(#A.rows,3000)
end)

test('leaving DE during archive restoration does not start a hidden valuation when loading finishes',function()
    reset();T.archivePrice(1000);local source=A.LatestMarketRecord();local offer=source.offers[1]
    for i=2,2000 do source.offers[i]=offer end
    A.snapshot,A.offers,A.prices,A.marketSnapshot,A.rows=nil,{},{},{},{}
    A.OpenSuite('Disenchant');check(A.loadJob and A.loadJob.visibleOnly)
    A.OpenSuite('Crafting')
    for _=1,1000 do A.BackgroundTick();if not A.loadJob then break end end
    check(not A.loadJob);check(not A.deJob);check(A.deValuationDirty)
    A.OpenSuite('Disenchant')
    for _=1,1000 do A.BackgroundTick();if not A.deJob then break end end
    check(not A.deJob);eq(#A.rows,2000)
end)

test('Home does not show outdated DE profits after a shared price change',function()
    reset();seed();finish();A.OpenSuite('Disenchant')
    for _=1,300 do A.BackgroundTick()end
    check(#A.rows>0);A.OpenSuite('Home');check(#A.HomeOpportunities({})>0)
    A.RequestDERebuild(nil,true);check(not A.deJob);eq(#A.HomeOpportunities({}),0)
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

reset()
