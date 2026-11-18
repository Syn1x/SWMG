local T=...
local A,M,P,F=T.A,T.M,T.A.Profession,T.scan
local test,eq,check=T.test,T.eq,T.check
local AH=C_AuctionHouse
local original=AH.SearchForItemKeys
local requests
local function reset(grouped)
    T.reset();T.bag(nil);A.Mailbox.job=nil;A.CloseActionMenu()
    M.history={};A.db.history={[M.scope]=M.history};P.importJob=nil
    A.OpenSuite('Home');requests={}
    AH.SearchForItemKeys=function(keys)
        local copy={};for _,k in ipairs(keys) do copy[#copy+1]=M.CopyKey(k) end
        requests[#requests+1]=copy
    end
    if grouped==false then AH.SearchForItemKeys=nil end
end
local function item(id,commodity,price)
    local r=T.setupItem(id,commodity and 1 or 2,commodity and 7 or 4,10)
    F.item(id).maxStack=commodity and 200 or 1
    r.minPrice,r.totalQuantity=price or 100,20
    return r
end
local function drain() for _=1,100 do A.BackgroundTick() end end
local function seed(rows)
    F.start(rows,'summary');drain();return A.LatestMarketRecord()
end
local function begin(rows,label)
    local context=A.ListRefreshContext
    A.ListRefreshContext=function()return {rows=rows,label=label or 'Test',count=#rows} end
    local ok=A.RefreshCurrentList();A.ListRefreshContext=context;check(ok);return M.sequence
end
local function run(answer)
    for i=1,2000 do
        A.BackgroundTick();T.tick()
        local j=M.job
        if j and j.waiting then
            if j.kind=='listBrowse' then
                local rows=answer and answer(requests[#requests],#requests) or nil
                if not rows then rows={};for _,k in ipairs(requests[#requests]) do
                    rows[#rows+1]={itemKey=k,minPrice=k.itemID+100,totalQuantity=12}
                end end
                F.browse(rows,true);T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
            elseif j.kind=='search' then
                F.listings(j.key.itemID,j.commodity and {{unitPrice=321,quantity=8}}
                    or {{auctionID=1,quantity=1,buyoutAmount=654,itemLink='item:'..j.key.itemID}},j.commodity,true)
                T.event(j.commodity and 'COMMODITY_SEARCH_RESULTS_UPDATED' or 'ITEM_SEARCH_RESULTS_UPDATED',j.commodity and j.key.itemID or j.key)
            end
        end
        if not M:Busy() then drain();return end
    end
    error('List refresh did not finish')
end
local function ids()
    local set={};for _,group in ipairs(requests) do for _,k in ipairs(group) do set[k.itemID]=true end end
    return set
end

test('list refresh batches every filtered row including offscreen items and never starts a full market scan',function()
    reset();local rows={};for id=1,125 do item(id,true);rows[#rows+1]={key=T.key(id)} end
    local calls=#T.calls();begin(rows);check(not A.Scanner:Busy());run()
    eq(#requests,3);eq(#requests[1],50);eq(#requests[2],50);eq(#requests[3],25)
    eq(#T.calls(),calls);eq(A.suite.tab,'Home');eq(A.MarketEstimate(T.key(125)).price,225)
    check(A.listRefreshStatus.text:find('125 prices updated',1,true))
end)
test('list refresh scopes recipe outputs reagents DE materials and learning scrolls without hidden recipes',function()
    reset();for id=101,110 do item(id,true) end
    local r={itemID=101,reagents={{id=102},{id=103},{id=102}}}
    begin({{recipe=r,learnItemID=104,breakdown={{id=105}}},{recipe={itemID=106,reagents={{id=103}}}}},'Crafting');run()
    local set=ids();for id=101,106 do check(set[id],id) end;check(not set[107]);eq(#requests,1);eq(#requests[1],6)
end)
test('writ and crate list refresh includes the displayed turn-in and favor source dependencies',function()
    reset();for id=1,10 do item(id,true) end
    begin({{writ={id=1,itemID=2},recipeOptions={{itemID=2,reagents={{id=3}}}}},
        {crate={id=4,fills={{id=5},{id=6}}},favorSource={crate={id=7,fills={{id=8},{id=9}}}}}},'Crates');run()
    local set=ids();for id=1,9 do check(set[id],id) end;check(not set[10]);eq(#requests[1],9)
end)
test('grouped list refresh retries missing keys only and preserves old prices after three empty responses',function()
    reset();item(1,true);item(2,true);M:Remember(T.key(2),'Kept',777,5);T.advance(1)
    begin({{key=T.key(1)},{key=T.key(2)}});run(function(keys,n)
        if n==1 then return {{itemKey=T.key(1),minPrice=111,totalQuantity=8},{itemKey=T.key(2),minPrice=0,totalQuantity=0}} end
        return {}
    end)
    eq(#requests,3);eq(#requests[2],1);eq(requests[2][1].itemID,2);eq(M.history[A.Key(T.key(2))].price,777)
    eq(#M.history[A.Key(T.key(2))].points,1);check(A.listRefreshStatus.text:find('1 unavailable; saved prices kept',1,true))
end)
test('Forever zero-quantity first response recovers on a bounded grouped retry',function()
    reset();item(1,true);begin({{key=T.key(1)}})
    run(function(keys,n)return {{itemKey=keys[1],minPrice=n==1 and 0 or 555,totalQuantity=n==1 and 0 or 20}} end)
    eq(#requests,2);eq(A.MarketEstimate(T.key(1)).price,555);eq(#M.history[A.Key(T.key(1))].points,1)
end)
test('grouped refresh rejects unsolicited variants duplicate results and invalid prices',function()
    reset();item(1,false);item(2,true);local key=T.key(1);key.itemSuffix=99
    begin({{key=key}});run(function()return {
        {itemKey=T.key(1),minPrice=1,totalQuantity=8},{itemKey=T.key(2),minPrice=1,totalQuantity=8},
        {itemKey=key,minPrice=250,totalQuantity=8},{itemKey=key,minPrice=999,totalQuantity=8}} end)
    check(not M.history[A.Key(T.key(1))]);check(not M.history[A.Key(T.key(2))]);eq(M.history[A.Key(key)].price,250)
    eq(#M.history[A.Key(key)].points,1);eq(requests[1][1].itemSuffix,99)
end)
test('list refresh resolves recipe item variants but skips ambiguous basic keys',function()
    reset();local one=item(1,false);one.itemKey.itemLevel=10
    local two=item(2,false);two.itemKey.itemLevel=10
    local other=item(2,false);other.itemKey.itemLevel=20
    seed({one,two,other});begin({{recipe={itemID=1,reagents={{id=2}}}}});run()
    eq(#requests[1],1);eq(requests[1][1].itemLevel,10);check(A.listRefreshStatus.text:find('1 ambiguous',1,true))
end)
test('soft refresh saves price history without replacing or modifying the full-market archive',function()
    reset();local source=seed({item(1,true,100),item(2,false,200)})
    local identity=A.StorageIdentity(source);local pointer=A.db.scans[M.scope];T.advance(1)
    begin({{key=T.key(1)},{key=T.key(2)}});run()
    eq(A.LatestMarketRecord(),source);eq(A.db.scans[M.scope],pointer);eq(A.StorageIdentity(source),identity)
    eq(A.MarketEstimate(T.key(1)).price,101);eq(A.MarketEstimate(T.key(2)).price,102)
    check(A.MarketEstimate(T.key(2)).starting);check(A.MarketEstimate(T.key(2)).mayBeBid)
    check(not A.MarketEstimate(T.key(2)).checked);eq(A.MarketEstimate(T.key(2),true).price,200)
    local unit=A.PriceHistory(T.key(2),nil,'unit');eq(#unit,0)
    local starting=A.PriceHistory(T.key(2),nil,'starting');eq(starting[#starting].price,102)
    local commodity=A.PriceHistory(T.key(1),nil,'unit');eq(commodity[#commodity].price,101)
    eq(A.HistorySummary(T.key(2)).last.basis,'starting')
end)
test('new full scans and later exact buyouts supersede soft quotes including same-second updates',function()
    reset();seed({item(1,false,100)});begin({{key=T.key(1)}});run()
    M:Remember(T.key(1),'Exact',333,1);drain();eq(A.MarketEstimate(T.key(1)).price,333)
    check(not A.MarketEstimate(T.key(1)).starting)
    seed({item(1,false,444)});eq(A.MarketEstimate(T.key(1)).price,444)
end)
test('refreshed Scan rows use newer shared quotes without rewriting explicit historical snapshots',function()
    reset();local source=seed({item(1,false,900)});local row=A.ArchiveRow(source,'market',1)
    T.advance(1);begin({{key=T.key(1)}});run()
    local current=A.RefreshedMarketRow(row,source,false);eq(current.browsePrice,101);check(not current.checked)
    eq(row.browsePrice,900);eq(A.RefreshedMarketRow(row,source,true),row)
    A.OpenSuite('Scan');drain();A.RefreshSuite();eq(A.suite.data[1].browsePrice,101)
end)
test('soft refresh uses throttled exact search when the client has no grouped API',function()
    reset(false);item(1,true);item(2,false);begin({{key=T.key(1)},{key=T.key(2)}});run()
    eq(#requests,0);eq(A.MarketEstimate(T.key(1)).price,321);eq(A.MarketEstimate(T.key(2)).price,654)
    local queries=0;for _,c in ipairs(T.calls()) do if c.name=='search' then queries=queries+1 end;check(c.name~='browse') end
    eq(queries,2)
end)
test('soft refresh respects the shared throttle and Stop leaves no queued query or purchase',function()
    reset();item(1,true);F.ready(false);begin({{key=T.key(1)}})
    for _=1,6 do A.BackgroundTick();T.tick() end;eq(#requests,0)
    F.ready(true);T.tick();eq(#requests,1);M:Stop('Stopped');check(not M:Busy())
    F.browse({{itemKey=T.key(1),minPrice=999,totalQuantity=5}},true);T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
    check(not M.history[A.Key(T.key(1))]);check(not M.pending)
end)
test('soft refresh server timeout and AH closure stop safely without a full scan fallback',function()
    reset();item(1,true);begin({{key=T.key(1)}})
    for _=1,5 do A.BackgroundTick();T.tick() end;T.tick(46);check(not M:Busy());eq(#requests,1)
    check(A.listRefreshStatus.text:find('timed out',1,true));check(not A.Scanner:Busy())
    begin({{key=T.key(1)}});A.ahOpen=false;T.tick();check(not M:Busy());check(not M.pending)
end)
test('list refresh paginates grouped browse results before recording the complete quote',function()
    reset();item(1,true);begin({{key=T.key(1)}})
    for _=1,5 do A.BackgroundTick();T.tick() end
    F.browse({{itemKey=T.key(1),minPrice=50,totalQuantity=5}},false);T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
    check(not M.history[A.Key(T.key(1))]);T.tick()
    F.browse({{itemKey=T.key(1),minPrice=40,totalQuantity=10}},true);T.event('AUCTION_HOUSE_BROWSE_RESULTS_ADDED')
    check(not M:Busy());eq(M.history[A.Key(T.key(1))].price,40)
end)
test('separate global refresh buttons keep list refresh scoped and disable stale page data',function()
    reset();item(1,true);seed({item(1,true)});A.OpenSuite('Scan');drain();A.RefreshSuite()
    check(A.suite.refreshList:IsShown() and A.suite.updateMarket:IsShown());check(A.suite.refreshList.enabled)
    A.suite.refreshList.scripts.OnClick();check(M.sequence.listRefresh);check(not A.Scanner:Busy())
    check(not A.actionMenu);run();eq(A.suite.tab,'Scan')
    A.OpenSuite('Home');A.suite.data={{key=T.key(1)}};check(not A.ListRefreshContext());check(not A.suite.refreshList.enabled)
    A.OpenSuite('Settings');check(not A.ListRefreshContext())
    A.suite.tab='Scan';A.suite.data={};check(not A.ListRefreshContext())
end)
test('list refresh captures all matching rows once and is independent of later page changes',function()
    reset();item(1,true);item(2,true);item(3,true)
    A.suite.tab='Shopping';M.view='savedCatalogue';A.suite.data={{key=T.key(1)},{key=T.key(2)}}
    check(A.RefreshCurrentList());A.OpenSuite('Home');A.suite.data={{key=T.key(3)}};run()
    local set=ids();check(set[1] and set[2]);check(not set[3]);eq(A.suite.tab,'Home')
end)
test('list refresh preparation is bounded for large lists and rejects busy or offline requests',function()
    reset();item(1,true);local rows={};for i=1,5000 do rows[i]={key=T.key(1)} end
    local s=begin(rows);A.ListRefreshTick(s);check(s.row<5001);eq(#requests,0)
    check(not A.RefreshCurrentList());M:Stop('test');A.ahOpen=false;check(not A.RefreshCurrentList());eq(#requests,0)
end)
test('list refresh progress stays in the shared bar on other pages and completes without a market scan',function()
    reset();item(1,true);begin({{key=T.key(1)}},'Crafting');A.UpdateProgress(A.suite.progress)
    check(A.suite.progress.text:GetText():find('Crafting: preparing',1,true));run()
    A.OpenSuite('Home');A.UpdateProgress(A.suite.progress);check(A.suite.progress.text:GetText():find('List updated',1,true))
end)
test('DE list soft refresh updates gear and output material estimates without rescanning hidden gear',function()
    reset();seed({item(101,false,1000),item(102,false,9000),item(10940,true,1000),item(10938,true,4000)})
    A.tabPreload=nil;A.OpenSuite('Disenchant');drain();A.RefreshSuite();eq(#A.rows,1)
    check(A.RefreshCurrentList());run(function(keys)
        local rows={};for _,k in ipairs(keys) do rows[#rows+1]={itemKey=k,minPrice=k.itemID==101 and 500 or k.itemID==10940 and 2000 or 4000,totalQuantity=50} end
        return rows
    end)
    drain();A.RefreshSuite();local set=ids();check(set[101] and set[10940] and set[10938]);check(not set[102])
    eq(A.rows[1].buyout,500);eq(A.prices[10940].price,2000);check(A.rows[1].profit>1052);check(A.rows[1].snapshotOnly)
    check(not M.pending);eq(A.suite.tab,'Disenchant')
end)
test('crafting and craft to DE share the same refreshed material prices without further requests',function()
    reset();seed({item(101,false,1000),item(201,true,100),item(10940,true,1000),item(10938,true,4000)})
    local recipe={id=1,itemID=101,key=T.key(101),name='Test vest',output=1,profession='Tailoring',reagents={{id=201,quantity=2}}}
    A.craftUseScanOnly=true;begin({{recipe=recipe,breakdown={{id=10940},{id=10938}}}},'Craft -> DE')
    run(function(keys)local rows={};for _,k in ipairs(keys) do rows[#rows+1]={itemKey=k,minPrice=k.itemID==201 and 50 or k.itemID==101 and 2000 or 3000,totalQuantity=30} end;return rows end)
    local count=#requests;local quote=A.CraftQuote(recipe);eq(quote.cost,100);eq(quote.profit,1800)
    eq(A.MarketEstimate(T.key(10940)).price,3000);eq(#requests,count);check(not A.craftUseScanOnly)
end)
test('Shopping and Selling show refreshed prices without retaining old live labels or changing sell draft',function()
    reset();item(1,true);item(2,true)
    A.suite.tab='Shopping';M.view='savedCatalogue';local row={key=T.key(1),price=900,quantity=1,historical=true}
    M.rows={row};A.suite.data=M.rows;check(A.RefreshCurrentList());run()
    eq(row.price,101);eq(row.quantity,12);check(not row.historical);check(row.checked)
    T.bag({itemID=2,hyperlink='item:2',stackCount=1});A.OpenSuite('Selling')
    local bag=M.bags[1];A.SelectItemRow(bag);bag.price,bag.livePriceAt=888,time()
    A.SetSellPrice(1234);local signature=A.suite.sellPrice:Signature()
    check(A.RefreshCurrentList());run();eq(bag.price,102);check(not bag.livePriceAt);eq(bag.quantity,1)
    eq(A.suite.sellPrice:Signature(),signature);check(not M.pending)
end)
test('profession context uses its current filtered rows and blocks preparing or hidden page data',function()
    reset();A.OpenProfessions('Craft -> DE');local v=A.professionPanel
    local rows={{recipe={itemID=1}}};v.data=rows;v.listPreparing=false
    local c=A.ListRefreshContext();eq(c.rows,rows);eq(c.label,'Craft -> DE')
    v.listPreparing=true;check(not A.ListRefreshContext());v.listPreparing=false
    v.page='Cooldowns';check(not A.ListRefreshContext())
end)
test('soft price history persists across index rebuild and remains subject to ninety day retention',function()
    reset();item(1,false);begin({{key=T.key(1)}});run()
    local history=M.history;A.archiveIndex=nil;A.savedMarketIndex=nil;A.sharedArchive=nil;drain()
    eq(M.history,history);eq(A.MarketEstimate(T.key(1)).price,101);eq(A.HistorySummary(T.key(1)).last.basis,'starting')
    T.advance(A.HISTORY_SECONDS+1);A.lastHistoryPrune=nil;A.PrunePriceHistory();drain()
    check(not A.MarketEstimate(T.key(1)).price)
end)
local function settleProfession()
    for _=1,2000 do
        A.BackgroundTick();A.RefreshProfessions()
        if A.professionPanel.page=='Writs' and not P.writJob or A.professionPanel.page=='Crates' and not P.crateJob then return end
    end
    error('Profession list did not settle')
end
test('completed writ list refresh reapplies total rep and destination-cost sorting after a pinned purchase order',function()
    local savedWrits,level,quests=A.Writs,UnitLevel,C_QuestLog
    for _,sort in ipairs({'Total','Rep','DestinationCost'})do
        reset();UnitLevel=function()return 60 end
        C_QuestLog={IsQuestFlaggedCompleted=function()return false end,IsOnQuest=function()return false end}
        A.Writs={
            {id=501,quest=901,itemID=101,name='First writ',quantity=1,rep=75,minLevel=10,profession='Alchemy',tier='Journeyman',npc='First vendor',zone='Alpha',x=10,y=10},
            {id=502,quest=902,itemID=102,name='Second writ',quantity=1,rep=125,minLevel=10,profession='Alchemy',tier='Expert',npc='Second vendor',zone='Beta',x=20,y=20}}
        for _,id in ipairs({501,502,101,102})do item(id,true);M:Remember(T.key(id),'Test '..id,id==501 and 100 or id==502 and 1000 or 10,100)end
        P:WritSettings().sort=sort;A.OpenProfessions('Writs');settleProfession()
        local v=A.professionPanel;eq(v.data[1].writ.id,501);P:HoldWritOrder(v);check(P.writOrder)
        A.RefreshSuite();check(A.suite.refreshList.enabled);A.suite.refreshList.scripts.OnClick()
        run(function(keys)local rows={};for _,key in ipairs(keys)do rows[#rows+1]={itemKey=key,minPrice=key.itemID==501 and 2000 or key.itemID==502 and 100 or 10,totalQuantity=100}end;return rows end)
        settleProfession();eq(v.data[1].writ.id,502,sort);eq(P:WritSettings().sort,sort);check(not P.writOrder);eq(v.offset,0)
        if sort=='DestinationCost' then eq(P.writCache.summary.groups[1].rows[1].writ.id,502)end
    end
    A.Writs,UnitLevel,C_QuestLog=savedWrits,level,quests
end)
test('completed crate list refresh releases pinned order and reapplies selected cost-per-favor or total sort',function()
    local savedCrates,level=A.Crates,UnitLevel
    for _,sort in ipairs({'Favor','Total'})do
        reset();UnitLevel=function()return 60 end
        A.Crates={{id=501,name='First crate',minLevel=10,tier='Apprentice',favor=5,fills={{id=101,quantity=1,name='First fill'}}},
            {id=502,name='Second crate',minLevel=10,tier='Journeyman',favor=10,fills={{id=102,quantity=1,name='Second fill'}}}}
        for _,id in ipairs({501,502,101,102})do item(id,true);M:Remember(T.key(id),'Test '..id,id==501 and 100 or id==502 and 1000 or 10,100)end
        P:CrateSettings().sort=sort;A.OpenProfessions('Crates');settleProfession()
        local v=A.professionPanel;eq(v.data[1].crate.id,501)
        P.crateOrder={viewKey=P.crateCache.viewKey,state=P:State(),scope=M.scope,source=A.Crates,ids={[501]=1,[502]=2}}
        check(A.RefreshCurrentList());run(function(keys)local rows={};for _,key in ipairs(keys)do rows[#rows+1]={itemKey=key,minPrice=key.itemID==501 and 2000 or key.itemID==502 and 100 or 10,totalQuantity=100}end;return rows end)
        settleProfession();eq(v.data[1].crate.id,502,sort);eq(P:CrateSettings().sort,sort);check(not P.crateOrder);eq(v.offset,0)
    end
    A.Crates,UnitLevel=savedCrates,level
end)
test('list refresh re-sorts fresh table prices in the chosen direction and returns to the first row',function()
    for _,descending in ipairs({false,true})do
        reset();local rows={};for id=1,12 do rows[#rows+1]=item(id,true,100+id)end;seed(rows)
        local order={field='price',descending=descending};A.FeatureState().sorts.Shopping=order
        A.OpenSuite('Shopping');drain();A.RefreshSuite();eq(#A.suite.data,12);A.suite.offset=4
        check(A.RefreshCurrentList());run(function(keys)local results={};for _,key in ipairs(keys)do results[#results+1]={itemKey=key,minPrice=2000-key.itemID*100,totalQuantity=20}end;return results end)
        A.RefreshSuite();eq(A.suite.data[1].key.itemID,descending and 1 or 12);eq(A.suite.offset,0)
        eq(A.FeatureState().sorts.Shopping,order);eq(order.descending,descending)
    end
end)
test('a stopped list refresh or a switch to another page does not reset the current scroll position',function()
    reset();local rows={};for id=1,12 do rows[#rows+1]=item(id,true)end;seed(rows)
    A.OpenSuite('Shopping');drain();A.RefreshSuite();A.suite.offset=4
    check(A.RefreshCurrentList());M:Stop('Stopped');eq(A.suite.offset,4)
    check(A.RefreshCurrentList());A.OpenSuite('Home');A.suite.offset=37;run();eq(A.suite.tab,'Home');eq(A.suite.offset,37)
end)
test('both header buttons disable for busy and offline states while empty pages retain full-market access',function()
    reset();seed({item(1,true)});A.OpenSuite('Scan');drain();A.RefreshSuite()
    local f=A.suite;check(f.refreshList.enabled and f.updateMarket.enabled)
    f.refreshList.scripts.OnClick();check(not f.refreshList.enabled and not f.updateMarket.enabled)
    M:Stop('Test');A.ahOpen=false;A.RefreshSuite();check(not f.refreshList.enabled and not f.updateMarket.enabled)
    A.ahOpen=true;A.OpenSuite('Home');check(not f.refreshList.enabled and f.updateMarket.enabled)
    local calls=#T.calls();f.refreshList.scripts.OnClick();check(not M:Busy() and not A.Scanner:Busy());eq(#T.calls(),calls)
end)

test('an unavailable soft refresh preserves a valid catalogue while retaining saved prices and history',function()
    reset();local source=seed({item(1,true,125)})
    local cache=A.SavedMarketIndex();check(cache.ready);eq(A.MarketEstimate(T.key(1)).price,125)
    local before=A.StorageIdentity(source);local revision=A.marketEstimateRevision
    begin({{key=T.key(1)}});run(function()return {}end)
    eq(A.SavedMarketIndex(),cache);check(A.marketEstimateRevision>revision)
    eq(A.MarketEstimate(T.key(1)).price,125);eq(A.StorageIdentity(source),before)
    check(not M.history[A.Key(T.key(1))]);eq(#requests,3)
    check(not A.Scanner:Busy() and not M.pending)
end)

test('soft refresh reuses lookup and immediately shares new prices without editing the archive',function()
    reset();local source=seed({item(1,true,125),item(2,true,250)})
    local cache=A.SavedMarketIndex();local before=A.StorageIdentity(source)
    begin({{key=T.key(1)}});run()
    eq(A.SavedMarketIndex(),cache);eq(A.MarketEstimate(T.key(1)).price,101)
    eq(A.MarketEstimate(T.key(2)).price,250);eq(A.StorageIdentity(source),before);eq(#requests,1)
end)
test('invalid catalogue structure scope or replacement scan still causes a bounded rebuild',function()
    reset();seed({item(1,true,125)});local cache=A.SavedMarketIndex();cache.byItem=nil
    A.ResetMarketPriceCache(true);check(A.SavedMarketIndex()~=cache);drain();cache=A.SavedMarketIndex()
    cache.scope='other';A.ResetMarketPriceCache(true);check(A.SavedMarketIndex()~=cache);drain();cache=A.SavedMarketIndex()
    seed({item(2,true,250)});check(A.SavedMarketIndex()~=cache);eq(A.MarketEstimate(T.key(2)).price,250)
    cache=A.SavedMarketIndex();A.ResetMarketPriceCache();check(A.SavedMarketIndex()~=cache)
end)

test('busy auction server exposes the actual wait and releases list refresh within thirty seconds',function()
    reset();item(1,true);M:Remember(T.key(1),'Saved',125,20);local before=A.StorageIdentity(M.history)
    F.ready(false);begin({{key=T.key(1)}},'Crafting')
    for _=1,6 do A.BackgroundTick();T.tick()end
    eq(#requests,0);check(M:Busy());check(A.listRefreshStatus.text:find('Auction server busy',1,true))
    A.UpdateProgress(A.suite.progress);check(A.suite.progress.text:GetText():find('Auction server busy',1,true))
    local since=M.job.action.notReadyAt;check(since)
    T.advance(since+30-GetTime());M:Tick()
    check(not M:Busy());check(not M.pending);eq(#requests,0);eq(A.StorageIdentity(M.history),before)
    check(A.listRefreshStatus.text:find('Close and reopen the AH',1,true))
    check(not A.deJob and not A.Scanner:Busy())
    F.ready(true);begin({{key=T.key(1)}},'Crafting');run();eq(#requests,1);eq(A.MarketEstimate(T.key(1)).price,101)
end)

test('a transient throttle resumes the same grouped recipe request without duplicates',function()
    reset();item(1,true);item(2,true);F.ready(false)
    begin({{recipe={itemID=1,reagents={{id=2}}}}},'Crafting')
    for _=1,10 do A.BackgroundTick();T.tick()end
    eq(#requests,0);local job=M.job;check(job.action.notReadyAt)
    F.ready(true);T.tick();eq(M.job,job);eq(#requests,1);check(job.waiting)
    T.tick(2);check(A.listRefreshStatus.text:find('Waiting for server response',1,true))
    run();eq(#requests,1);eq(#requests[1],2);check(not M:Busy());check(not A.deJob)
end)

test('Stop abandons a throttled recipe refresh and never sends it after server recovery',function()
    reset();item(1,true);F.ready(false);begin({{key=T.key(1)}},'Crafting')
    for _=1,6 do A.BackgroundTick();T.tick()end
    check(M.job.action.notReadyAt);M:Stop('Stopped by you');F.ready(true)
    T.tick(100);eq(#requests,0);check(not M:Busy());check(not M.pending)
end)

-- Hold the large history index cold without running its background worker.
local function coldHistory()
    local r={id=901,interface=16001,meta={status='Complete',complete=true,fullMarket=true,startedAt=time(),completedAt=time()},market={},offers={},prices={}}
    for i=1,4000 do r.market[i]={key=T.key(20000+i),name='Saved',price=100,checked=true,quantity=10,seen=time()}end
    A.db.scanArchive[M.scope]={schema=1,migrated=true,nextID=902,scans={r}}
    A.archiveIndex,A.savedMarketIndex=nil,nil;A.archiveRevision=A.archiveRevision+1
    A.lastHistoryPrune=time();check(A.HistoryPending());A.SavedMarketIndex();return r
end
test('exact list refresh starts while both saved indexes are still loading',function()
    for _,label in ipairs({'Selling','Shopping','Disenchant','Deals'})do
        reset();item(1,true);coldHistory()
        local s=begin({{key=T.key(1)}},label)
        for _=1,5 do T.tick()end
        eq(s.phase,'queries',label);eq(#requests,1,label)
        check(A.HistoryPending());check(not A.savedMarketIndex.ready)
        M:Stop('Test')
    end
end)
test('recipe refresh uses ready market variants without waiting for unrelated old history',function()
    reset();local source=coldHistory()
    source.market[1].key.itemLevel=17
    while not A.SavedMarketIndex().ready do A.SavedMarketWork(A.WorkBudget(1000,100))end
    local s=begin({{recipe={itemID=20001,reagents={{id=20002}}}}},'Crafting')
    for _=1,5 do T.tick()end
    eq(s.phase,'queries');eq(#requests,1);eq(#requests[1],2);eq(requests[1][1].itemLevel,17)
    check(A.HistoryPending());M:Stop('Test')
end)
test('recipe key preparation keeps waiting while history makes progress beyond thirty seconds',function()
    reset();coldHistory()
    while not A.SavedMarketIndex().ready do A.SavedMarketWork(A.WorkBudget(1000,100))end
    local s=begin({{recipe={itemID=1,reagents={{id=2}}}}},'Crafting')
    for _=1,8 do A.HistoryWork(A.WorkBudget(10,100));T.tick(5)end
    eq(M.sequence,s);eq(#requests,0);check(A.HistoryPending())
    check(A.listRefreshStatus.text:find('Older history:',1,true))
    while A.HistoryPending()do A.HistoryWork(A.WorkBudget(1000,100))end
    run();eq(#requests,1);eq(#requests[1],2)
end)
test('a stalled saved-key lookup times out safely and releases refresh controls',function()
    reset();coldHistory()
    while not A.SavedMarketIndex().ready do A.SavedMarketWork(A.WorkBudget(1000,100))end
    begin({{recipe={itemID=1}}},'Crafting')
    T.tick();T.tick(31)
    check(not M:Busy());eq(#requests,0)
    check(A.listRefreshStatus.text:find('Saved item details are still loading',1,true))
end)
test('an early exact refresh preserves in-progress catalogue indexing and its saved archive',function()
    reset();item(1,true);local source=coldHistory();local before=A.StorageIdentity(source)
    A.SavedMarketWork(A.WorkBudget(100,100));local cache=A.savedMarketIndex;local index=cache.index
    local s=begin({{key=T.key(1)}},'Selling')
    for _=1,5 do T.tick()end
    check(M.job and M.job.waiting);eq(s.phase,'queries')
    F.browse({{itemKey=T.key(1),minPrice=321,totalQuantity=12}},true);T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
    for _=1,5 do T.tick()end
    check(not M:Busy());eq(A.savedMarketIndex,cache);eq(cache.index,index)
    eq(A.StorageIdentity(source),before);eq(M.history[A.Key(T.key(1))].price,321)
end)
AH.SearchForItemKeys=original
