local T=...
local A,M,P,test,eq,check,near=T.A,T.M,T.A.Profession,T.test,T.eq,T.check,T.near
local function raw(id,at,rows)
    return {id=id,interface=16001,meta={status="Complete",complete=true,fullMarket=true,startedAt=at,completedAt=at},market=rows,offers={},prices={}}
end
local function quote(id,price,at)
    return {key=T.key(id),name="Recent "..id,checked=true,price=price,quantity=200,seen=at}
end
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.Mailbox.job=nil
    M.savedBrowseDeferred=nil;A.taskErrors,A.taskFailures=nil,nil
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    for _,id in ipairs({101,201,10940,10938,4306,6450})do T.setupItem(id,id==101 and 2 or 1,id==101 and 4 or 7,10)end
    T.scan.item(6450).vendor=200
    local at=time()-10;local old={}
    for i=1,4000 do old[i]=quote(50000+i,30,at-86400)end
    local newest={quote(101,1000,at),quote(201,100,at),quote(10940,1000,at),quote(10938,4000,at),quote(4306,150,at)}
    A.db.scanArchive[M.scope]={schema=1,migrated=true,nextID=3,scans={raw(1,at-86400,old),raw(2,at,newest)}}
    A.archiveIndex,A.savedMarketIndex=nil,nil;A.archiveRevision=A.archiveRevision+1;A.lastHistoryPrune=time()
    A.retentionNeeded,A.retentionJob=nil,nil
    local r={id=900,spellID=900,itemID=101,key=T.key(101),link='item:101',name='Recent craft',output=1,ownerVerified=true,
        profession='Tailoring',reagents={{id=201,quantity=2}}}
    P:State().recipes['900']=r;P:Changed()
    A.features.filters.craftAccess,A.features.filters.craftProfitOnly,A.features.filters.craftProfession='This character',false,nil
    return r,newest
end
local function ready()
    check(A.HistoryPending())
    while A.LivePricesPending()do A.HistoryWork(A.WorkBudget(1,100))end
    while not A.SavedMarketIndex().ready do A.SavedMarketWork(A.WorkBudget(100,100))end
    check(not A.CurrentPricesPending());check(A.HistoryPending());eq(A.archiveIndex.done,0)
end
local function finish()
    while A.HistoryPending()do A.HistoryWork(A.WorkBudget(1000,100))end
end

test('latest market and live checks unlock current prices without reading older scan rows',function()
    reset();M:Remember(T.key(201),'Recent reagent',125,20)
    ready();local history=A.archiveIndex;local count=history.done
    eq(A.MarketEstimate(T.key(101)).price,1000);eq(A.MarketEstimate(T.key(201)).price,125)
    check(A.MarketEstimate(T.key(101)).historyPending)
    eq(A.LastAuctionPrice(T.key(201)).unit.price,125);eq(history.done,count)
    eq(#T.calls(),0)
end)
test('early current quotes preserve sold-out observations timestamps and ambiguous variants',function()
    local _,newest=reset();local variant=quote(101,9999,time()-10);variant.key.itemLevel=20;newest[#newest+1]=variant
    M:Remember(T.key(201),'Sold out',nil,0)
    ready();local q=A.MarketEstimate(T.key(201));eq(q.price,nil);eq(q.quantity,0);eq(q.at,time());check(not q.pending)
    check(A.MarketEstimate(T.key(101)).ambiguous)
    eq(A.MarketEstimate(variant.key).price,9999)
    check(not A.MarketEstimate(T.key(50001)).price);check(A.MarketEstimate(T.key(50001)).pending)
    finish();eq(A.MarketEstimate(T.key(201)).price,nil);check(A.MarketEstimate(T.key(101)).ambiguous)
end)
test('current live variants resolve even without a full market snapshot',function()
    reset();for _,r in ipairs(A.db.scanArchive[M.scope].scans)do r.meta.fullMarket=false end
    local k=T.key(901);k.itemLevel=12;M:Remember(k,'Live item',456,3)
    while A.LivePricesPending()do A.HistoryWork(A.WorkBudget(1,100))end
    check(not A.CurrentPricesPending());check(A.HistoryPending())
    local q=A.MarketEstimate(A.BasicKey(901));eq(q.key.itemLevel,12);eq(q.price,456);check(not q.ambiguous)
    local other=T.key(901);other.itemLevel=13;M:Remember(other,'Other variant',999,1)
    check(A.MarketEstimate(A.BasicKey(901)).ambiguous);eq(A.MarketEstimate(k).price,456)
end)
test('crafting uses the current margin immediately while craft-to-DE waits for historical checks',function()
    local r=reset();ready()
    local q=A.CraftQuote(r);eq(q.cost,200);eq(q.profit,750);check(not q.loadingPrices);check(not q.historyPending)
    check(not q.status:find('history checks loading',1,true));check(not A.ConservativePrice(101,1000))
    local de=P:CraftDEQuote(r,1);check(de and de.deProfit);check(de.historyPending)
    A.OpenSuite('Crafting')
    for _=1,100 do A.CraftCatalogueWork(A.WorkBudget(200,100),true);if not A.craftCatalogueJob then break end end
    check(not A.craftCatalogueJob);eq(#A.craftCache.rows,1);eq(A.craftCache.rows[1].profit,750)
    check(A.HistoryPending());eq(A.archiveIndex.done,0);eq(#T.calls(),0)
    finish();local settled=A.CraftQuote(r);eq(settled.profit,750);check(not settled.historyPending)
end)
test('a new scan updates both sides of the current margin even with a cached historical cap',function()
    local recipe=reset()
    A.options.conservative=true
    local archive=A.db.scanArchive[M.scope]
    for i=1,3 do
        local at=time()-(2+i)*86400
        table.insert(archive.scans,1,raw(2+i,at,{quote(101,200,at)}))
    end
    ready();finish()
    eq(A.ConservativePrice(101,1000),250)
    eq(A.CraftQuote(recipe).price,1000)
    local output=quote(101,nil,time());output.checked=false;output.browsePrice=1350
    archive.scans[#archive.scans+1]=raw(6,time(),{output,quote(201,75,time())})
    A.archiveRevision=A.archiveRevision+1;A.archiveIndex,A.savedMarketIndex=nil,nil
    ready()
    local cold=A.CraftQuote(recipe)
    check(not cold.historyPending);eq(cold.outputQuote.price,1350);eq(cold.price,1350)
    eq(cold.cost,150);eq(cold.profit,1132);eq(#T.calls(),0)
    A.options.craftSafePrices=true
    local safe=A.CraftQuote(recipe)
    check(safe.historyPending and safe.capped);eq(safe.price,250);eq(safe.cost,150);eq(safe.profit,87)
    A.options.craftSafePrices=false
    check(not A.ConservativePrice(101,1350))
    eq(A.ConservativePrice(101,200,true),200)
    local lines={}
    A.AppendCraftCatalogueTooltip({AddLine=function(_,line)lines[#lines+1]=T.plain(line)end},cold)
    check(table.concat(lines,'\n'):find('Sale price per item before fees  '..T.plain(A.Money(1350)),1,true))
    finish();local settled=A.CraftQuote(recipe);eq(settled.price,1350);eq(settled.profit,1132)
end)
test('Flask of Supreme Power uses the observed sale price for list and tiered batch margins',function()
    local r,newest=reset()
    -- Reproduce the observed totals with one ingredient spanning two tiers.
    newest[1].price=384975
    newest[2].price=167980
    newest[#newest+1]=quote(202,3,time()-10)
    r.reagents[2]={id=202,quantity=1}
    local scans=A.db.scanArchive[M.scope].scans
    for i=1,3 do
        local at=time()-(2+i)*86400
        table.insert(scans,1,raw(2+i,at,{quote(101,284668,at)}))
    end
    A.features.depth[A.Key(T.key(201))]={commodity=true,at=time(),levels={{price=167980,quantity=1},{price=170530,quantity=1}}}
    ready();finish()
    A.options.conservative=true
    eq(A.ConservativePrice(101,384975),355835)
    for _,cap in ipairs({true,false}) do
        A.options.conservative=cap
        local q=A.CraftQuote(r)
        eq(q.price,384975);eq(q.cutRate,5);eq(q.cost,335963);eq(q.profit,29763)
        local batch=A.CraftBatchMargin(r,1)
        eq(batch.cost,338513);eq(batch.saleFee,19249);eq(batch.proceeds,365726);eq(batch.profit,27213)
        A.options.craftSafePrices=true
        local safe=A.CraftQuote(r)
        eq(safe.price,355835);eq(safe.outputQuote.price,384975);eq(safe.cost,q.cost);eq(safe.profit,2080)
        local safeBatch=A.CraftBatchMargin(r,1)
        check(safe.capped and safeBatch.capped)
        eq(safeBatch.cost,batch.cost);eq(safeBatch.saleFee,17792);eq(safeBatch.proceeds,338043);eq(safeBatch.profit,-470)
        eq(A.ConservativePrice(101,384975),cap and 355835 or 384975)
        A.options.craftSafePrices=false
    end
    A.options.conservative=true
    M:Remember(T.key(101),'Newer sale price',350000,10)
    eq(A.CraftQuote(r).profit,-3463);eq(A.CraftBatchMargin(r,1).profit,-6013)
    eq(#T.calls(),0)
end)
test('Crafting pricing button saves the mode and refreshes the selected batch, filters and tooltip locally',function()
    local recipe=reset();local scans=A.db.scanArchive[M.scope].scans
    for i=1,3 do
        local at=time()-(2+i)*86400
        table.insert(scans,1,raw(2+i,at,{quote(101,100,at)}))
    end
    ready();finish()
    local function settle()
        for _=1,100 do
            if not A.craftCatalogueJob then break end
            A.CraftCatalogueWork(A.WorkBudget(200,100),true)
        end
        A.RefreshSuite();check(not A.craftCatalogueJob)
    end
    A.options.conservative=false
    A.OpenSuite('Crafting');settle()
    local f=A.suite;local button=f.craftNavigation.pricing
    eq(button:GetText(),'Prices: Current');eq(A.Option('craftSafePrices'),false)
    local function homeCrafts()
        A.HomeData()
        for _=1,20 do if not A.homeJob then break end;A.HomeWork(A.WorkBudget(200,100)) end
        return A.HomeData().crafts
    end
    eq(homeCrafts(),1)
    A.SelectItemRow(f.data[1]);f.craftCount:SetText('3');A.RefreshSuite()
    eq(f.selected.profit,750)
    check(T.plain(f.craftMaterials.batchSummary:GetText()):find('Est. Profit '..A.PlainMoney(2250),1,true))
    button.scripts.OnClick();settle()
    eq(button:GetText(),'Prices: Safe');eq(f.craftCount:GetText(),'3')
    eq(f.selected.recipe.id,recipe.id);eq(f.selected.profit,-82);eq(f.data[1].profit,-82)
    eq(homeCrafts(),0)
    check(T.plain(f.craftMaterials.batchSummary:GetText()):find('Est. Loss '..A.PlainMoney(244),1,true))
    local lines={}
    A.AppendCraftCatalogueTooltip({AddLine=function(_,line)lines[#lines+1]=T.plain(line)end},f.selected)
    local tip=table.concat(lines,'\n')
    check(tip:find('Latest AH price per item  '..T.plain(A.Money(1000)),1,true))
    check(tip:find('Safe price before fees  '..T.plain(A.Money(125)),1,true))
    eq(A.MarketEstimate(T.key(101)).price,1000);eq(A.Option('conservative'),false)
    A.InitFeatures();eq(A.Option('craftSafePrices'),true)
    A.features.filters.craftProfitOnly=true;A.RefreshSuite();settle();eq(#f.data,0)
    button.scripts.OnClick();settle();eq(#f.data,1);eq(f.data[1].profit,750)
    eq(button:GetText(),'Prices: Current');eq(A.db.options.craftSafePrices,false)
    f.craftCount:SetText('1');eq(#T.calls(),0)
end)
test('Crafting pricing preference survives older profiles and restores through profile undo',function()
    reset();A.db.lists={Default={}};M.listName='Default'
    local profile=A.CaptureProfile()
    eq(profile.options.craftSafePrices,false)
    profile.options.craftSafePrices=nil
    A.options.craftSafePrices=true
    check(A.StageProfile(profile,'Older settings'));check(A.ApplyProfile())
    eq(A.Option('craftSafePrices'),true)
    profile.options.craftSafePrices='false';check(not A.ValidateProfile(profile))
    profile.options.craftSafePrices=false
    check(A.StageProfile(profile,'Current prices'));check(A.ApplyProfile())
    eq(A.Option('craftSafePrices'),false)
    check(A.UndoProfile());eq(A.Option('craftSafePrices'),true)
end)
test('Safe pricing never raises an ask or applies a cap without three observed days',function()
    local r=reset();ready();finish();A.options.craftSafePrices=true
    local q=A.CraftQuote(r)
    check(not q.capped);eq(q.price,1000);eq(q.profit,750)
    local scans=A.db.scanArchive[M.scope].scans
    for i=1,3 do
        local at=time()-(2+i)*86400
        table.insert(scans,1,raw(2+i,at,{quote(101,2000,at)}))
    end
    A.archiveRevision=A.archiveRevision+1;A.archiveIndex,A.savedMarketIndex=nil,nil
    ready();finish();q=A.CraftQuote(r)
    check(A.PriceStats(T.key(101)).days>=3);check(not q.capped);eq(q.price,1000);eq(q.profit,750)
    eq(#T.calls(),0)
end)
test('history-dependent filters remain strict while current-price estimates are available',function()
    local r=reset();ready();A.SaveQuality({maxAgeHours=0,fullScan=false,minDays=1,minSamples=0})
    local q=A.CraftQuote(r);eq(q.profit,750);check(not A.QualityCraft(q))
    local points,pending=A.PriceHistory(T.key(101));eq(#points,1);eq(points[1].price,1000);check(pending)
    check(A.PriceStats(T.key(101)).pending)
    finish();check(A.QualityCraft(A.CraftQuote(r)));eq(#A.PriceHistory(T.key(101)),1)
end)
test('First Aid and Merchant Favor valuations use current prices while history is cold',function()
    reset();ready()
    local r={id=901,itemID=6450,key=T.key(6450),link='item:6450',name='Bandage',output=1,profession='First Aid',reagents={{id=4306,quantity=1}}}
    local q=P:FirstAidQuote(r);eq(q.cost,150);eq(q.profit,50)
    local c={id=101,name='Crate',minLevel=1,favor=10,fills={{id=201,name='Fill',quantity=2}}}
    local crate=P:CrateQuote(c,{level=60,owned=false,stock={}});eq(crate.total,1200);eq(crate.perRep,120)
    check(A.HistoryPending());eq(A.archiveIndex.done,0)
end)
test('DE references and valuation use current materials without sweeping old offers',function()
    reset();ready();local references=A.DEReferenceWork(A.WorkBudget(10,100))
    check(references and references.ready and references.recent);eq(references.prices[10940].price,1000)
    local row=A.Evaluate({item=A.ReadItem('item:101',101),key=T.key(101),quantity=1,buyout=100},references.prices,A.db.settings,{})
    check(row and row.profit>0 and row.historyPending);check(A.HistoryPending());eq(A.archiveIndex.done,0)
end)
test('offline search publishes recent results then extends them in place as history completes',function()
    reset();ready();A.ahOpen=false;M:BrowseSaved('')
    for _=1,100 do A.SavedBrowseWork(A.WorkBudget(100,100));if not M.savedBrowse then break end end
    check(not M.savedBrowse);eq(#M.rows,5);check(M.savedBrowseDeferred);check(A.HistoryPending())
    local rows,selected=M.rows,M.rows[1]
    finish()
    for _=1,200 do A.SavedBrowseWork(A.WorkBudget(100,100));if not M.savedBrowse and not M.savedBrowseDeferred then break end end
    check(not M.savedBrowse and not M.savedBrowseDeferred);eq(M.rows,rows);eq(M.rows[1],selected);eq(#M.rows,4005)
    local seen={};for _,r in ipairs(M.rows)do check(not seen[A.Key(r.key)]);seen[A.Key(r.key)]=true end
    eq(#T.calls(),0)
end)
test('starting a new offline search cannot append the previous deferred history results',function()
    reset();ready();M:BrowseSaved('101')
    for _=1,100 do A.SavedBrowseWork(A.WorkBudget(100,100));if not M.savedBrowse then break end end
    eq(#M.rows,1);check(M.savedBrowseDeferred)
    M:BrowseSaved('201');check(not M.savedBrowseDeferred);finish()
    for _=1,200 do A.SavedBrowseWork(A.WorkBudget(100,100));if not M.savedBrowse then break end end
    eq(#M.rows,1);eq(M.rows[1].key.itemID,201)
end)
test('history completion leaves the current margin in the profitable crafting list',function()
    local r=reset();local archive=A.db.scanArchive[M.scope]
    A.features.filters.craftProfitOnly=true
    for i=1,3 do table.insert(archive.scans,i,raw(10+i,time()-i*86400,{quote(101,100,time()-i*86400)}))end
    ready();A.OpenSuite('Crafting')
    for _=1,100 do A.CraftCatalogueWork(A.WorkBudget(200,100),true);if not A.craftCatalogueJob then break end end
    eq(A.craftCache.rows[1].profit,750)
    finish();A.RefreshSuite()
    for _=1,100 do A.CraftCatalogueWork(A.WorkBudget(200,100),true);if not A.craftCatalogueJob then break end end
    eq(A.craftCache.rows[1].profit,750);check(not A.craftCache.rows[1].historyPending)
    eq(#T.calls(),0)
end)
test('recent search enrichment survives intervening live-price updates without duplicate rows',function()
    reset();ready();M:BrowseSaved('')
    for _=1,100 do A.SavedBrowseWork(A.WorkBudget(100,100));if not M.savedBrowse then break end end
    eq(#M.rows,5);local old=M.rows
    M:Remember(T.key(201),'Recent reagent',321,25)
    A.RefreshSavedBrowsePrices()
    for _=1,100 do if not M.savedPriceJob then break end;A.SavedBrowsePriceWork(A.WorkBudget(100,100))end
    check(M.rows~=old);eq(M.savedBrowseDeferred.rows,M.rows)
    finish();A.RefreshSavedBrowsePrices();check(not M.savedPriceJob)
    for _=1,200 do A.SavedBrowseWork(A.WorkBudget(100,100));if not M.savedBrowse and not M.savedBrowseDeferred then break end end
    eq(#M.rows,4005)
    local seen={};for _,r in ipairs(M.rows)do
        check(not seen[A.Key(r.key)]);seen[A.Key(r.key)]=true
        if r.key.itemID==201 then eq(r.price,321)end
    end
end)
test('recipe refresh resolves recent live-only variants while older history is pending',function()
    reset();local k=T.key(901);k.itemLevel=12;M:Remember(k,'Live recipe material',321,25);ready()
    local old=A.ListRefreshContext
    A.ListRefreshContext=function()return {label='Crafting',rows={{recipe={itemID=901,reagents={{id=201}}}}}}end
    check(A.RefreshCurrentList());A.ListRefreshContext=old
    for _=1,10 do A.ListRefreshTick(M.sequence);if M.sequence.phase=='queries' then break end end
    eq(M.sequence.phase,'queries');check(M.sequence.keys[A.Key(k)]);check(not M.sequence.keys[A.Key(T.key(901))])
    check(A.HistoryPending());M:Stop('Test')
end)
test('profession and vendor list workers finish before old history instead of only pricing individual rows',function()
    reset()
    local writs,crates,level,quests=A.Writs,A.Crates,UnitLevel,C_QuestLog
    UnitLevel=function()return 60 end
    C_QuestLog={IsQuestFlaggedCompleted=function()return false end,IsOnQuest=function()return false end}
    A.BuiltinRecipes={['First Aid']={{s=7928,i=6450,n='Silk Bandage',c=1,q=1,req=150,r={{4306,1,'Silk Cloth'}}}}}
    A.Writs={{id=101,quest=901,itemID=201,name='Recent writ',quantity=2,rep=75,minLevel=1,profession='Alchemy',tier='Journeyman'}}
    A.Crates={{id=101,name='Recent crate',minLevel=1,quality=1,tier='Apprentice',favor=10,fills={{id=201,name='Fill',quantity=2}}}}
    ready()
    for _,page in ipairs({'First Aid','Craft -> DE','Writs','Crates'})do
        A.OpenProfessions(page)
        local worker=page=='First Aid' and A.FirstAidWork or page=='Craft -> DE' and A.CraftDEWork or page=='Writs' and A.WritWork or A.CrateWork
        local job=page=='First Aid' and 'firstAidJob' or page=='Craft -> DE' and 'craftDEJob' or page=='Writs' and 'writJob' or 'crateJob'
        for _=1,200 do worker(A.WorkBudget(200,100));A.RefreshProfessions();if not P[job] then break end end
        check(not P[job],page..' is still waiting');check(#A.professionPanel.data>0,page..' has no current-price rows')
        check(A.HistoryPending());eq(A.archiveIndex.done,0)
    end
    A.OpenSuite('Home');for _=1,100 do A.HomeWork(A.WorkBudget(200,100));if not A.homeJob then break end end
    check(A.homeCache and not A.homeJob)
    T.scan.item(101).vendor=2000;A.OpenSuite('Deals')
    for _=1,100 do A.VendorBargainWork(A.WorkBudget(200,100));if not A.vendorBargainJob then break end end
    check(A.vendorBargainCache and not A.vendorBargainJob);check(A.HistoryPending());eq(A.archiveIndex.done,0);eq(#T.calls(),0)
    A.Writs,A.Crates,UnitLevel,C_QuestLog=writs,crates,level,quests
end)
test('cold item charts show the exact catalogue variant and fill in history before indexing finishes',function()
    local _,newest=reset()
    local key=T.key(101); key.itemLevel=59; key.itemSuffix=14309
    local other=T.key(101); other.itemLevel=59; other.itemSuffix=14335
    local function ask(k,price,at)
        return {key=k,name="Pauldrons",browsePrice=price,quantity=1,seen=at}
    end
    local at=time()-10
    newest[1]=ask(key,60000,at);newest[2]=ask(other,69500,at)
    local older=A.db.scanArchive[M.scope].scans[1]
    older.market[1]=ask(key,52000,at-86400)
    older.market[2]=ask(other,14000,at-86400)
    ready(); A.OpenSuite('Selling'); A.SaveViewChoice('historyBasis',nil)
    A.ShowPriceHistory(newest[1])
    local v=A.suite.itemView
    eq(v.basis,'starting');eq(#v.points,1);eq(v.points[1].price,60000);eq(v.empty:GetText(),'')
    eq(A.archiveIndex.done,0);check(v.chartPending);check(not A.ItemChartChanged(v))
    A.HistoryWork(A.WorkBudget(2,100));check(A.ItemChartChanged(v));A.RefreshSuite()
    eq(#v.points,2);eq(v.points[1].price,52000);eq(v.points[2].price,60000)
    check(not A.ItemChartChanged(v))
    local reader=A.ArchiveRow
    A.ArchiveRow=function()error('Chart reread an unchanged scan row')end
    local ok,err=pcall(A.RenderHistoryChart);A.ArchiveRow=reader;check(ok,err)
    finish();A.RefreshSuite();check(not v.chartPending);eq(#v.points,2)
    A.ShowPriceHistory(newest[2]);eq(#v.points,2);eq(v.points[1].price,14000);eq(v.points[2].price,69500)
    A.HideItemHistory();eq(v.chartRows,nil);eq(#T.calls(),0)
end)
test('cold charts show live checks before either index finishes and respect the selected price basis',function()
    reset()
    local k=T.key(901); k.itemSuffix=77
    M:Remember(k,'Live variant',2345,3)
    A.OpenSuite('Selling');A.SaveViewChoice('historyBasis','starting')
    A.ShowPriceHistory({key=k})
    local v=A.suite.itemView
    check(v.chartPending);eq(v.basis,'starting');eq(#v.points,0)
    check(v.empty:GetText():find("Choose Unit asks",1,true))
    A.SaveViewChoice('historyBasis',nil);A.ShowPriceHistory({key=k})
    eq(v.basis,'unit');eq(#v.points,1);eq(v.points[1].price,2345)
    eq(A.archiveIndex.done,0);eq(#T.calls(),0)
    A.HideItemHistory()
end)
test('permanent DE accounting does not record provisional historical valuations or fail on price caps',function()
    reset();ready();A.db.priceCaps[10940]=500
    local item=A.ReadItem('item:101',101);item.key=T.key(101)
    A.RecordDEConversion(item,{[10940]=2})
    local ledger=A.features.ledger;local entry=ledger[#ledger]
    eq(entry.kind,'Disenchant');eq(entry.expectedNet,nil);eq(entry.actualNet,nil);eq(entry.outputs[10940],2)
    check(A.HistoryPending())
end)
T.reset();M.savedBrowseDeferred=nil
