local T=...
local A,M,S,F,test,eq,check,near=T.A,T.M,T.A.Scanner,T.scan,T.test,T.eq,T.check,T.near
local function reset()T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.Mailbox.job=nil end
local function drain()for _=1,2000 do A.BackgroundTick() end end
local function row(id,price,class,stack,suffix)
    local r=T.setupItem(id,class==4 and 2 or 1,class,10)
    r.minPrice,r.totalQuantity=price,400
    r.itemKey.itemSuffix=suffix or 0;F.item(id).maxStack=stack or 1
    return r
end
local function seed(extra)
    local rows={row(10940,1000,7),row(10938,4000,7)}
    for _,r in ipairs(extra or {row(101,1000,4),row(102,5000,4)})do rows[#rows+1]=r end
    F.start(rows,'summary')
    -- These fixtures exercise cold foreground loading and late metadata.
    -- Automatic warmup has its own integration tests in preload.lua.
    A.tabPreload=nil;drain();return A.LatestMarketRecord()
end

test('DE preview uses saved catalogue unit prices with zero AH queries and preserves archive history',function()
    reset();local source=seed();local hash=A.StorageIdentity(source);local requests=#T.calls();local pointer=A.db.scans[M.scope]
    check(A.BuildDEPreview());drain();eq(#T.calls(),requests);check(not S:Busy());check(not M:Busy())
    eq(#A.rows,1);eq(A.rows[1].profit,1052);eq(A.rows[1].quantity,1);eq(A.rows[1].buyout,1000)
    check(A.rows[1].savedEstimate and A.rows[1].snapshotOnly and A.rows[1].ownershipUnknown);check(not A.rows[1].auctionID)
    eq(A.prices[10940].price,1000);check(A.snapshot.preview);eq(A.snapshot.sourceAt,source.meta.completedAt)
    A.SaveScan();eq(#A.ScanLog(),1);eq(A.db.scans[M.scope],pointer);eq(A.StorageIdentity(source),hash)
end)

test('DE tab and Recalculate are offline while Verify candidates remains an explicit live action',function()
    reset();seed();local requests=#T.calls();A.OpenSuite('Disenchant');drain()
    eq(#A.rows,1);eq(#T.calls(),requests);eq(A.window.scan:GetText(),'Recalculate')
    A.window.scan.scripts.OnClick();drain();eq(#T.calls(),requests);check(not S:Busy())
    A.window.options.scripts.OnClick(); T.choose('Verify candidates');check(S:Busy());eq(S.run.method,'candidates');S:Stop('test')
end)

test('DE local estimates apply exact copper thresholds fees buffer ROI and max cost',function()
    reset();seed();A.BuildDEPreview();drain();eq(A.rows[1].profit,1052)
    A.db.settings.minProfit=1053;A.Rebuild();drain();eq(#A.rows,0)
    A.db.settings.minProfit=1052;A.Rebuild();drain();eq(#A.rows,1)
    A.db.settings.minROI=106;A.Rebuild();drain();eq(#A.rows,0)
    A.db.settings.minROI=0;A.db.settings.maxBuyout=999;A.Rebuild();drain();eq(#A.rows,0)
    A.db.settings.maxBuyout=0;A.db.settings.minProfit=0;A.db.priceCaps[10940]=500;A.Rebuild();drain();eq(A.rows[1].profit,539)
end)

test('empty checked material results remain unknown while missing starting asks can reuse older unit quotes',function()
    reset();M:Remember(T.key(10940),'Dust',1000,20);M:Remember(T.key(10938),'Essence',4000,20)
    T.advance(1);local source=seed();source.market[2].browsePrice=nil;source.market[1].checked=true;source.market[1].price=nil
    A.db.priceCaps[10940]=999999;A.BuildDEPreview();drain();eq(#A.rows,0);eq(A.unpriced,2)
    check(not A.prices[10940]);eq(A.prices[10938].price,4000);check(A.prices[10938].savedFallback)
    T.advance(1);seed();F.info(10940,{isCommodity=false,quality=1})
    A.BuildDEPreview(true);drain();eq(A.prices[10940].price,1000);check(not A.prices[10940].savedFallback)
    eq(#A.rows,1);eq(A.rows[1].profit,1052)
end)

test('unknown stack minimums are skipped and verified unit prices use one item rather than total market supply',function()
    reset();local source=seed({row(101,100,4,20),row(102,200,4,20)})
    source.market[4].checked=true;source.market[4].price=200
    A.BuildDEPreview();drain();eq(#A.rows,1);eq(A.rows[1].item.id,102);eq(A.rows[1].quantity,1);eq(A.rows[1].profit,1852)
    eq(A.snapshot.previewSkipped,1)
end)

test('preview preserves exact suffix and level variants without mutating source metadata',function()
    reset();local one,two=row(101,500,4,1,7),row(101,1500,4,1,9);one.itemKey.itemLevel=11;two.itemKey.itemLevel=12
    local source=seed({one,two});local before=A.StorageIdentity(source);A.BuildDEPreview();drain()
    eq(#A.rows,2);eq(A.rows[1].key.itemSuffix,7);eq(A.rows[2].key.itemSuffix,9)
    eq(A.rows[1].item.level,11);eq(A.rows[2].item.level,12);eq(A.StorageIdentity(source),before)
end)

test('partial sources and original observation ages stay explicit and respect quality filters',function()
    reset();local source=seed();source.meta.complete=false;source.meta.status='Partial';A.archiveRevision=A.archiveRevision+1
    local at=source.market[1].seen;T.advance(7200);A.BuildDEPreview();drain();check(not A.snapshot.complete)
    eq(A.rows[1].seenAt,at);eq(A.prices[10940].at,at);A.Refresh();check(A.window.age:GetText():find('PARTIAL',1,true))
    A.SaveQuality({maxAgeHours=0,fullScan=true,minDays=0,minSamples=0});A.Rebuild();drain();eq(#A.rows,0)
    source.meta.complete=true;source.meta.status='Complete';A.BuildDEPreview(true);drain();eq(#A.rows,1)
    A.SaveQuality({maxAgeHours=1,fullScan=false,minDays=0,minSamples=0});A.Rebuild();drain();eq(#A.rows,0)
end)

test('preview is reusable while changing filters and market navigation restores the catalogue',function()
    reset();local source=seed();A.OpenSuite('Disenchant');drain();local offers=A.offers;local requests=#T.calls()
    A.OpenSuite('Home');A.OpenSuite('Disenchant');drain();eq(A.offers,offers);eq(#T.calls(),requests)
    A.OpenSuite('Scan');drain();check(not A.snapshot.preview);eq(#A.marketSnapshot,4);eq(A.snapshot.archiveID,source.id)
    A.OpenSuite('Disenchant');drain();eq(A.offers,offers);check(A.snapshot.preview)
end)

test('cold metadata does not gate known possibilities and arriving item data updates the local preview',function()
    reset();seed({row(101,500,4),row(102,600,4)});F.item(102).uncached=true
    A.OpenSuite('Disenchant');drain();eq(#A.rows,1);eq(A.snapshot.previewSkipped,1);check(not A.dePreviewJob)
    local requests=#T.calls();F.item(102).uncached=false;T.event('ITEM_DATA_LOAD_RESULT',102,true);T.advance(1);drain()
    eq(#A.rows,2);eq(A.snapshot.previewSkipped,0);eq(#T.calls(),requests)
end)

test('DE preview works with AH closed and no saved market leaves the current data intact',function()
    reset();local old=A.offers;check(not A.BuildDEPreview());eq(A.offers,old);eq(#T.calls(),0)
    seed();A.ahOpen=false;local requests=#T.calls();check(A.BuildDEPreview());drain();eq(#A.rows,1);eq(#T.calls(),requests)
    A.Refresh();check(not A.window.gearRefresh.enabled);check(A.window.scan.enabled);A.window.options.scripts.OnClick();for _,b in ipairs(A.actionMenu.rows)do if b:IsShown()and b:GetText()=='Verify candidates'then check(not b.enabled)end end;A.CloseActionMenu()
end)

test('unrelated metadata events and known ambiguous stacks never retrigger catalogue work',function()
    reset();seed({row(101,100,4,20),row(102,600,4)});A.OpenSuite('Disenchant');drain()
    local offers=A.offers;eq(A.snapshot.previewSkipped,1);T.event('ITEM_DATA_LOAD_RESULT',101,true)
    T.event('ITEM_DATA_LOAD_RESULT',99999,true);T.advance(1);drain();eq(A.offers,offers);check(not A.dePreviewJob)
end)

test('large local previews are bounded and navigation cancels without overwriting the chosen archive',function()
    reset();local rows={};for i=1,4000 do rows[i]=row(20000+i,1000,4)end
    local source=seed(rows);A.BuildDEPreview();check(A.dePreviewJob);check(A.dePreviewJob.index<=101)
    check(not S:Busy());local requests=#T.calls();A.UseLatestMarketScan(true);drain()
    check(not A.dePreviewJob);check(not A.snapshot.preview);eq(#A.marketSnapshot,4002);eq(#T.calls(),requests)
    eq(A.LatestMarketRecord(),source)
end)

test('new markets and character changes invalidate local preview work without writing scan history',function()
    reset();seed();A.BuildDEPreview();drain();local old=A.rows
    T.advance(1);seed({row(101,9999,4)});A.UseLatestDEScan();drain();check(A.snapshot.preview);eq(#A.rows,0);check(A.rows~=old);eq(#A.ScanLog(),2)
    local rows={};for i=1,300 do rows[i]=row(30000+i,100,4)end;seed(rows);A.BuildDEPreview()
    local scope=M.scope;M.scope='another-character';A.BackgroundTick();check(not A.dePreviewJob);M.scope=scope
end)

test('saved estimates label their price basis and selected listing checks target only one item',function()
    reset();seed();A.OpenSuite('Disenchant');drain();A.Refresh();eq(T.plain(A.window.columns[4]:GetText()),'Saved ask')
    check(A.window.count:GetText():find('possibilities',1,true));A.ShowDetails(A.rows[1])
    check(A.window.breakdown.note:GetText():find('may be a bid',1,true));check(A.window.breakdown.summary:GetText():find('Saved ask',1,true))
    local requests=#T.calls();A.window.openListings.scripts.OnClick();T.tick()
    eq(#T.calls(),requests+1);eq(T.calls()[#T.calls()].name,'search');eq(T.calls()[#T.calls()].args[1].itemID,101)
end)

test('metadata notifications cannot restart a large DE preview or clear completed possibilities',function()
    reset();local rows={};for i=1,1500 do rows[i]=row(40000+i,500,4)end
    seed(rows);F.item(40001).uncached=true;A.OpenSuite('Disenchant');drain()
    local snapshot,offers,requests=A.snapshot,A.offers,#T.calls();eq(#A.rows,1499)
    for _=1,8 do
        -- Some clients announce success before the item is readable, or emit
        -- both metadata events. Neither should rebuild the whole catalogue.
        T.event('ITEM_DATA_LOAD_RESULT',40001,true);T.event('GET_ITEM_INFO_RECEIVED',40001,true)
        T.advance(.6);A.BackgroundTick()
        eq(A.snapshot,snapshot,'Metadata must not replace the preview')
        eq(A.offers,offers);eq(#A.rows,1499,'Keep completed possibilities visible')
        check(not A.dePreviewJob);drain()
    end
    F.item(40001).uncached=false;T.event('ITEM_DATA_LOAD_RESULT',40001,true);T.advance(.6);A.BackgroundTick()
    check(#A.rows>=1499,'Keep the old rows visible until replacement valuation finishes');drain()
    eq(#A.rows,1500);eq(A.snapshot,snapshot);eq(A.snapshot.previewSkipped,0);eq(#T.calls(),requests)
end)

test('synchronous item metadata during the first DE pass merges suffix variants exactly once',function()
    reset();local source=seed({row(101,500,4),row(102,600,4,1,7),row(102,700,4,1,9)})
    local identity=A.StorageIdentity(source);F.item(102).uncached=true;local request=C_Item.RequestLoadItemDataByID
    C_Item.RequestLoadItemDataByID=function(id)
        if id==102 then F.item(id).uncached=false;T.event('ITEM_DATA_LOAD_RESULT',id,true)end
    end
    A.OpenSuite('Disenchant');C_Item.RequestLoadItemDataByID=request;drain()
    eq(#A.rows,3);eq(#A.offers,3);eq(A.snapshot.previewSkipped,0);check(not A.dePreviewCache.pending[102])
    local variants={};for _,r in ipairs(A.rows)do variants[A.Key(r.key)]=true end
    check(variants['102:0:7:0'] and variants['102:0:9:0']);eq(A.StorageIdentity(source),identity)
    eq(#A.ScanLog(),1);eq(#T.calls(),1)
end)

test('DE metadata retries are bounded coalesced and restricted to missing rows',function()
    reset();local rows={row(102,500,4,1,7),row(102,600,4,1,9)}
    for i=1,1000 do rows[#rows+1]=row(50000+i,500,4)end
    local source=seed(rows);F.item(102).uncached=true;A.OpenSuite('Disenchant');drain();eq(#A.rows,1000)
    local identity=A.StorageIdentity(source);local requests=#T.calls();local read=A.ReadItem;local reads=0
    A.ReadItem=function(link,id,...)reads=reads+1;eq(id,102,'Known catalogue rows must not be revisited');return read(link,id,...)end
    F.item(102).uncached=false
    for _=1,500 do T.event('ITEM_DATA_LOAD_RESULT',102,true);T.event('GET_ITEM_INFO_RECEIVED',102,true);T.event('ITEM_DATA_LOAD_RESULT',99999,true)end
    for _=1,8 do
        local before=reads;A.DEPreviewWork(A.WorkBudget(1,2));check(reads-before<=1);check(#A.rows>=1000)
    end
    A.ReadItem=read;drain();eq(reads,2);eq(#A.rows,1002);eq(A.snapshot.previewSkipped,0)
    local offers=A.offers;T.event('ITEM_DATA_LOAD_RESULT',102,true);T.advance(1);drain();eq(A.offers,offers);eq(#A.offers,1002)
    eq(A.StorageIdentity(source),identity);eq(#T.calls(),requests)
end)

test('saved material catalogue prices need no client classification and retain their dates after metadata events',function()
    reset();local source=seed({row(101,1000,4)});local identity=A.StorageIdentity(source);local at=source.market[2].seen
    F.info(10938,nil);F.item(10938).uncached=true;A.OpenSuite('Disenchant');drain()
    local snapshot=A.snapshot;local requests=#T.calls();eq(#A.rows,1);eq(A.prices[10938].price,4000);eq(A.unpriced,0)
    F.info(10938,{isCommodity=true,quality=1});F.item(10938).uncached=false
    T.advance(60);T.event('ITEM_DATA_LOAD_RESULT',10938,true);drain()
    eq(#A.rows,1);eq(A.rows[1].profit,1052);eq(A.prices[10938].at,at);eq(A.snapshot,snapshot)
    eq(A.snapshot.previewSkipped,0);eq(A.StorageIdentity(source),identity);eq(#T.calls(),requests)
end)

test('background DE revaluation keeps a completed empty state instead of flashing preparing',function()
    reset();local rows={};for i=1,1200 do rows[i]=row(60000+i,500,4) end
    seed(rows);A.OpenSuite('Disenchant');drain()
    A.prices[10940]=nil;A.Rebuild();drain();eq(#A.rows,0);eq(A.unpriced,1200)
    A.Refresh();local empty=A.window.empty:GetText();local requests=#T.calls()
    check(A.window.progress:IsShown());eq(A.window.progress.text:GetText(),'Market updated')
    A.prices[10938].price=3000;A.Rebuild(nil,true);check(A.deJob);A.Refresh()
    eq(A.window.empty:GetText(),empty,'A completed empty result must not flash a loading message')
    check(A.window.progress:IsShown());eq(A.window.progress.text:GetText(),'Market updated','Silent revaluation must keep the completion message steady')
    drain();eq(A.window.empty:GetText(),empty);eq(#T.calls(),requests)
end)

test('background DE updates retain selection until a matching replacement is ready',function()
    reset();local rows={};for i=1,1200 do rows[i]=row(62000+i,500,4) end
    seed(rows);A.OpenSuite('Disenchant');drain();A.window.deDetailsExpanded=true;A.ShowDetails(A.rows[1])
    local selected=A.selected;local oldRows=A.rows
    A.prices[10938].price=3000;A.Rebuild(nil,true)
    eq(A.rows,oldRows);eq(A.selected,selected,'Background refresh must not clear selected details')
    drain();check(A.selected);eq(A.Key(A.selected.key),A.Key(selected.key))
    check(A.window.breakdown:IsShown());check(A.selected~=selected);check(A.selected.profit~=selected.profit)
    A.db.settings.minProfit=100000;A.Rebuild(nil,true);drain()
    eq(#A.rows,0);check(not A.selected);check(not A.window.breakdown:IsShown())
end)

test('minute and dirty DE maintenance retain results without auction requests',function()
    reset();local rows={};for i=1,1200 do rows[i]=row(64000+i,500,4) end
    local source=seed(rows);A.OpenSuite('Disenchant');drain()
    local identity=A.StorageIdentity(source);local requests=#T.calls()
    for _,cause in ipairs({'minute','dirty'})do
        local displayed=A.rows;A.ShowDetails(displayed[1]);local selected=A.selected
        if cause=='minute' then T.advance(60) else A.deValuationDirty=true;A.prices[10938].price=3000 end
        A.eventFrame.scripts.OnUpdate(A.eventFrame,1)
        check(A.deJob and A.deJob.keepRows,cause..' refresh: job='..tostring(A.deJob)..', keep='..tostring(A.deJob and A.deJob.keepRows)..', rows='..#A.rows);eq(A.rows,displayed);eq(A.selected,selected)
        check(A.window.progress:IsShown());eq(A.window.progress.text:GetText(),'Market updated');drain();check(not A.deJob)
        eq(#A.rows,1200);check(A.selected);eq(#T.calls(),requests)
    end
    eq(A.StorageIdentity(source),identity)
end)

test('selection changes during background DE work keep the newly selected exact row',function()
    reset();local rows={};for i=1,1200 do rows[i]=row(66000+i,500,4,1,i%2) end
    seed(rows);A.OpenSuite('Disenchant');drain();A.window.deDetailsExpanded=true;A.ShowDetails(A.rows[1])
    A.prices[10938].price=3000;A.Rebuild(nil,true);check(A.deJob)
    local chosen=A.rows[1000];A.ShowDetails(chosen);drain()
    check(A.selected~=chosen);eq(A.Key(A.selected.key),A.Key(chosen.key))
    eq(A.selected.quantity,chosen.quantity);eq(A.selected.auctionID,chosen.auctionID)
    check(A.selected.profit~=chosen.profit)
end)

test('explicit DE preparation still displays progress and replaces obsolete results',function()
    reset();local rows={};for i=1,1200 do rows[i]=row(68000+i,500,4) end
    seed(rows);A.OpenSuite('Disenchant');drain();A.window.deDetailsExpanded=true;A.ShowDetails(A.rows[1])
    local requests=#T.calls();A.BuildDEPreview(true);A.Refresh()
    check(A.DEPreparing());check(A.window.progress:IsShown());check(not A.selected);eq(#A.rows,0)
    check(A.window.empty:GetText():find('Preparing saved data',1,true))
    drain();A.Refresh();eq(#A.rows,1200);check(A.window.progress:IsShown());eq(A.window.progress.text:GetText(),'Market updated');eq(#T.calls(),requests)
end)

local function archivedGear()
    local old=seed({row(101,1000,4)})
    old.offers={{item=T.armor(101),key=T.key(101),quantity=1,buyout=1000}}
    old.prices={[10940]={price=1000},[10938]={price=4000}}
    old.meta.fullMarket=true
    return old
end
test('DE recovers exact archived gear and verified material prices against the newest catalogue',function()
    reset();local old=archivedGear();local at=old.meta.completedAt
    T.advance(3600);local source=seed({row(101,500,4)})
    source.market[1].browsePrice,source.market[2].browsePrice=nil,nil
    F.item(101).uncached=true;F.info(10940,nil);F.info(10938,nil)
    local oldHash,newHash=A.StorageIdentity(old),A.StorageIdentity(source);local requests=#T.calls()
    A.OpenSuite('Disenchant');drain()
    eq(#A.rows,1);eq(A.rows[1].buyout,500);eq(A.rows[1].profit,1552)
    eq(A.prices[10940].at,at);check(A.prices[10940].savedFallback)
    eq(A.snapshot.sourceAt,source.meta.completedAt);eq(A.StorageIdentity(old),oldHash);eq(A.StorageIdentity(source),newHash)
    eq(#T.calls(),requests);check(A.status:find('earlier material quotes reused',1,true))
end)
test('DE retains resolved metadata across runtime reloads with exact variant and expiry boundaries',function()
    reset();seed({row(101,500,4,1,7)});A.OpenSuite('Disenchant');drain();eq(#A.rows,1)
    local store=A.db.deItemCache;local hash=A.StorageIdentity(store)
    F.item(101).uncached=true;A.deReferences,A.dePreviewCache=nil,nil;A.BuildDEPreview(true);drain()
    eq(#A.rows,1);eq(A.rows[1].key.itemSuffix,7);eq(A.StorageIdentity(store),hash)
    A.PruneDEItems(time()+1);A.dePreviewCache=nil;A.BuildDEPreview(true);drain();eq(#A.rows,0)
end)
test('DE compaction can resume from a mixed save and leaves all retained market history intact',function()
    reset()
    local old=T.archivePrice(700,{at=time()-89*86400})
    local latest=T.archivePrice(800)
    local scans=A.db.scanArchive;local history=A.StorageIdentity(scans)
    local a=A.BasicKey(101);local b=A.BasicKey(101);b.itemSuffix=7
    local ka,kb=A.Key(a),A.Key(b)
    local function legacy(name,link)
        return {item={id=101,name=name,link=link,quality=2,classID=4,level=23,extraField=42},at=time()-88*86400}
    end
    local store={interface=select(4,GetBuildInfo()),items={[ka]=legacy('Vest','item:101'),[kb]=legacy('Vest of Spirit','item:101:7')}}
    A.db.deItemCache=store
    A.CompactDECacheWork(A.WorkBudget(1,4));check(not store.format)
    eq(A.SavedDEItem(a).name,'Vest');eq(A.SavedDEItem(b).link,'item:101:7')
    A.db.deItemCache=A.DecodeSavedData(A.EncodeSavedData({deItemCache=store})).deItemCache
    A.deCompactJob=nil;A.CompactDECacheWork(A.WorkBudget(10,4))
    eq(A.db.deItemCache.format,2)
    local item=A.SavedDEItem(b);item.name='Other';eq(A.SavedDEItem(b).name,'Vest of Spirit')
    eq(A.SavedDEItem(a).extraField,42);eq(A.db.deItemCache.items[ka][1],time()-88*86400)
    eq(A.StorageIdentity(A.db.scanArchive),history);check(old~=latest)
    A.PruneDEItems(time()-87*86400);eq(A.SavedDEItem(b),nil)
end)
test('historical material recovery preserves age and complete-scan quality restrictions',function()
    reset();local old=archivedGear();old.meta.complete=false;old.meta.status='Partial'
    T.advance(7200);local source=seed({row(101,500,4)});source.market[1].browsePrice,source.market[2].browsePrice=nil,nil
    F.info(10940,nil);F.info(10938,nil)
    A.OpenSuite('Disenchant');drain();eq(#A.rows,1);check(A.prices[10940].complete==false)
    A.SaveQuality({maxAgeHours=1,fullScan=false,minDays=0,minSamples=0});A.Rebuild();drain();eq(#A.rows,0)
    A.SaveQuality({maxAgeHours=0,fullScan=true,minDays=0,minSamples=0});A.Rebuild();drain();eq(#A.rows,0)
    A.SaveQuality({maxAgeHours=0,fullScan=false,minDays=0,minSamples=0});A.Rebuild();drain();eq(#A.rows,1)
end)
test('saved DE metadata does not cross suffixes or incompatible client archives',function()
    reset();local old=archivedGear();old.offers[1].key.itemSuffix=7
    T.advance(1);seed({row(101,500,4,1,9)});F.item(101).uncached=true
    A.OpenSuite('Disenchant');drain();eq(#A.rows,0)
    old.offers[1].key.itemSuffix=9;old.interface=99999;A.archiveRevision=A.archiveRevision+1
    A.BuildDEPreview(true);drain();eq(#A.rows,0)
end)
test('DE retries missing item metadata locally when the client omits completion events',function()
    reset();seed({row(101,500,4)});F.item(101).uncached=true
    A.OpenSuite('Disenchant');drain();eq(#A.rows,0);local requests=#T.calls()
    F.item(101).uncached=false;T.advance(6);drain();eq(#A.rows,1);eq(A.snapshot.previewSkipped,0)
    eq(#T.calls(),requests)
end)
test('missing metadata retries stop after three passes without restarting DE preparation',function()
    reset();seed({row(101,500,4)});F.item(101).uncached=true
    A.OpenSuite('Disenchant');drain();local view=A.dePreviewCache;local requests=#T.calls()
    for _=1,12 do T.advance(6);drain();eq(A.dePreviewCache,view);check(not A.dePreviewJob);check(not A.DEPreparing()) end
    eq(view.attempts[101],3);eq(#A.rows,0);eq(#T.calls(),requests)
end)
test('fresh non-commodity shard prices replace older material quotes in both directions',function()
    for _,prices in ipairs({{50100,4500},{4500,50100}})do
        reset();local old=seed();old.prices[11139]={price=prices[1]}
        T.advance(1);local gear=row(101,14600,4);gear.itemKey.itemLevel=39
        local shard=row(11139,prices[2],7,20)
        F.item(101).quality=3;F.item(101).level=39
        F.info(11139,{isCommodity=false,quality=3})
        local source=seed({gear,shard});source.prices[11139]={price=prices[1],at=time()-3600}
        local requests=#T.calls()
        A.OpenSuite('Disenchant');drain()
        eq(A.prices[11139].price,prices[2]);eq(A.prices[11139].at,source.market[4].seen)
        check(not A.prices[11139].savedFallback)
        local result=A.Evaluate(A.offers[1],A.prices,A.db.settings,A.db.priceCaps)
        eq(result.net,math.floor(prices[2]*.95*.9));eq(result.profit,result.net-14600)
        eq(#A.rows,prices[2]==4500 and 0 or 1);eq(#T.calls(),requests)
    end
end)
test('open DE estimates adopt newer selected material checks including price increases and empty results',function()
    reset();seed({row(101,500,4)});A.OpenSuite('Disenchant');drain();local snapshot=A.snapshot
    local requests=#T.calls()
    for _,price in ipairs({6000,2500})do
        T.advance(1);M:Remember(T.key(10938),'Essence',price,25);drain()
        eq(A.prices[10938].price,price);eq(A.prices[10938].at,time());eq(A.snapshot,snapshot)
        eq(#A.rows,1);eq(A.rows[1].net,math.floor((1200+.3*price)*.95*.9))
        check(not A.prices[10938].savedFallback)
    end
    T.advance(1);M:Remember(T.key(10938),'Essence',nil,0);drain()
    check(not A.prices[10938]);eq(#A.rows,0);eq(A.unpriced,1);eq(#T.calls(),requests)
end)
test('zero-quantity catalogue materials never revive an older fallback quote',function()
    reset();local old=archivedGear();T.advance(1);local source=seed({row(101,500,4)})
    source.market[1].quantity=0
    A.OpenSuite('Disenchant');drain();check(not A.prices[10940]);eq(#A.rows,0);eq(A.unpriced,1)
end)
