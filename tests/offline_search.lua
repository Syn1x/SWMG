local T=...
local A,M,F,test,eq,check=T.A,T.M,T.scan,T.test,T.eq,T.check
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.db.historyInterfaces={[M.scope]=16001}
    A.ahOpen=false;if A.suite then A.suite:Hide()end
end
local function drain()
    for _=1,2000 do A.BackgroundTick()end
end
local function search(query)
    M:BrowseSaved(query);drain();check(not M.savedBrowse,'Saved search did not finish')
end
local function indexed()
    local result={};for _,r in ipairs(M.rows)do result[A.Key(r.key)]=r end;return result
end
local function unknowns(count)
    A.ahOpen=true
    local rows={}
    for i=1,count do local r=T.setupItem(101,2,4,10);r.itemKey.itemSuffix=i;r.minPrice=100+i;r.totalQuantity=1;rows[#rows+1]=r end
    local r=T.setupItem(102,1,7,1);r.minPrice=500;r.totalQuantity=20;rows[#rows+1]=r
    F.start(rows,'summary');drain();A.ahOpen=false
    F.item(101).uncached=true;F.item(102).name='Moon Herb'
    local record=A.LatestMarketRecord();record.market[#record.market].name='Moon Herb'
    A.nameCache={};return record
end

test('offline Shopping opens catalogue-only history in place and preserves detailed price levels',function()
    reset();A.ahOpen=true;A.OpenSuite('Shopping');A.ahOpen=false
    local k=T.key(101);k.itemLevel=31
    T.archivePrice(nil,{key=k,checked=false,browsePrice=3788,method='summary',quantity=66})
    search('vest')
    local rows=M.rows;local row=rows[1];eq(#rows,1)
    A.RefreshSuite()
    local f=A.suite
    eq(T.plain(f.headers[6]:GetText()),'Saved ask');eq(f.headerButtons[6].sortField,'price')
    check(f.headerButtons[6]:IsShown() and f.rows[1].cells[6]:IsShown())
    eq(T.plain(f.rows[1].cells[6]:GetText()),T.plain(A.UnitAskText(3788)))
    eq(T.plain(f.rows[1].cells[5]:GetText()),'Starting ask')
    eq(row.shoppingBuyout,nil)
    f.headerButtons[6].scripts.OnClick();eq(A.ShoppingSortOrder(A.FeatureState().sorts.Shopping).field,'price')
    A.SaveViewChoice('historyBasis','unit')
    A.SelectItemRow(row,true)
    local v=A.suite.itemView
    check(v:IsShown());eq(v.basis,'starting');eq(v.points[1].price,3788)
    eq(A.ViewChoice('historyBasis'),'unit')
    v.back.scripts.OnClick();eq(M.view,'savedCatalogue');eq(M.rows,rows);eq(A.suite.selected,row)
    A.RememberDepth({key=k,commodity=true,seen=time(),rows={{price=3800,quantity=5,available=5}}})
    A.SelectItemRow(row,true);eq(M.view,'offers');eq(M.result.rows[1].quantity,5);check(not v:IsShown())
    check(not f.headerButtons[6]:IsShown() and not f.rows[1].cells[6]:IsShown())
    eq(#T.calls(),0);A.SaveViewChoice('historyBasis',nil)
end)

test('offline search includes retained older variants without implying current stock or replacing current estimates',function()
    reset();local oldAt=time()-45*86400
    T.archivePrice(500,{at=oldAt});T.archivePrice(900,{key=T.key(102)})
    local source=A.LatestMarketRecord();local before=A.StorageIdentity(source);search('vest')
    eq(#M.rows,2);local rows=indexed();local older=rows[A.Key(T.key(101))];local current=rows[A.Key(T.key(102))]
    eq(older.price,500);eq(older.seen,oldAt);check(older.historical);eq(older.quantity,nil)
    eq(current.price,900);check(not current.historical);eq(current.quantity,2)
    local reference=A.MarketEstimate(T.key(101));eq(reference.price,500);check(reference.historical);eq(reference.quantity,nil)
    eq(A.StorageIdentity(source),before);eq(#T.calls(),0)
    A.ahOpen=true;A.OpenSuite('Shopping');A.ahOpen=false;drain();A.RefreshSuite()
    for _,r in ipairs(A.suite.rows)do if r.data and r.data.historical then eq(r.cells[2]:GetText(),'0');eq(r.cells[5]:GetText(),'None listed')end end
end)

test('offline search preserves a saved exact name when a newer scan only has a placeholder',function()
    reset();T.archivePrice(500,{at=time()-60});T.archivePrice(700)
    local record=A.LatestMarketRecord();record.market[1].name='Item 101';A.nameCache={}
    local before=A.StorageIdentity(record);search('vest')
    eq(#M.rows,1);eq(M.rows[1].name,'Test Vest');eq(M.rows[1].price,700)
    eq(A.StorageIdentity(record),before);eq(#T.calls(),0)
end)

test('offline search finds live-check history without a full market scan and respects the latest sold-out observation',function()
    reset();M:Remember(T.key(101),'Moon Potion',700,10);search('moon')
    eq(#M.rows,1);eq(M.rows[1].price,700);check(M.rows[1].historical);check(not A.LatestMarketRecord())
    T.advance(1);M:Remember(T.key(101),'Moon Potion',nil,0);search('101')
    eq(#M.rows,1);eq(M.rows[1].price,nil);eq(M.rows[1].seen,time());eq(#T.calls(),0)
end)

test('offline search excludes expired and incompatible history',function()
    reset();T.archivePrice(500,{at=time()-91*86400})
    T.archivePrice(700,{key=T.key(102)});A.LatestMarketRecord().interface=99999
    M:Remember(T.key(103),'Moon Herb',200,1)
    local foreign='1/OtherRealm/Alliance/Player-Other'
    A.db.history[foreign]={[A.Key(T.key(104))]={key=T.key(104),name='Moon Herb',points={{at=time(),price=999,quantity=10}}}}
    A.db.historyInterfaces[foreign]=16001
    search('');eq(#M.rows,1);eq(M.rows[1].key.itemID,103);eq(#T.calls(),0)
end)

test('offline name loading merges asynchronous matches once per variant with one request per item ID',function()
    reset();local record=unknowns(30);local before=A.StorageIdentity(record);local calls=#T.calls()
    local original=C_Item.RequestLoadItemDataByID;local loads=0
    C_Item.RequestLoadItemDataByID=function(id)eq(id,101);loads=loads+1 end
    M:BrowseSaved('moon');drain();check(M.savedBrowse);eq(#M.rows,1);eq(loads,1)
    local job=M.savedBrowse;F.item(101).uncached=false;F.item(101).name='Moon Vest'
    A.ItemDataLoaded(101,true);A.ItemDataLoaded(101,true);drain()
    check(not M.savedBrowse);eq(#M.rows,31);eq(loads,1);eq(job.source,record)
    local seen={};for _,r in ipairs(M.rows)do check(not seen[A.Key(r.key)]);seen[A.Key(r.key)]=true;check(r.name:find('Moon',1,true))end
    eq(A.StorageIdentity(record),before);eq(#T.calls(),calls)
    C_Item.RequestLoadItemDataByID=original
end)

test('offline ID search exposes unnamed matches immediately and updates their names without restarting',function()
    reset();unknowns(3);local calls=#T.calls();M:BrowseSaved('item:101');drain()
    check(M.savedBrowse);eq(#M.rows,3);local rows=M.rows
    F.item(101).uncached=false;F.item(101).name='Silver Vest';A.ItemDataLoaded(101,true);drain()
    check(not M.savedBrowse);eq(M.rows,rows);eq(#M.rows,3);eq(M.rows[1].name,'Silver Vest');eq(#T.calls(),calls)
end)

test('offline missing-name requests time out once and finish without endless preparation',function()
    reset();unknowns(1);F.item(102).uncached=true;A.LatestMarketRecord().market[2].name='Item 102'
    local original=C_Item.RequestLoadItemDataByID;local loads=0
    C_Item.RequestLoadItemDataByID=function()loads=loads+1 end
    M:BrowseSaved('absent');drain();T.advance(.2);drain();eq(loads,2)
    A.ItemDataLoaded(101,false);drain();check(M.savedBrowse)
    T.advance(16);drain();check(not M.savedBrowse);eq(#M.rows,0)
    check(M.status:find('2 item names unavailable',1,true));eq(loads,2)
    local status=M.status;drain();eq(M.status,status);eq(loads,2)
    C_Item.RequestLoadItemDataByID=original
end)

test('leaving Shopping cancels missing-name work and returning reuses names without auction requests',function()
    reset();unknowns(1);local calls=#T.calls();A.ahOpen=true;A.OpenSuite('Shopping');A.ahOpen=false
    A.FeatureState().filters.shopping='moon';M:BrowseSaved('moon');drain();check(M.savedBrowse)
    A.SelectSuiteTab('Home');check(not M.savedBrowse);F.item(101).uncached=false;F.item(101).name='Moon Vest'
    A.ItemDataLoaded(101,true);drain();check(not M.savedBrowse)
    A.SelectSuiteTab('Shopping');drain();eq(#M.rows,2);check(not M.savedBrowse)
    local rows=M.rows;A.SelectSuiteTab('Home');A.SelectSuiteTab('Shopping');drain();eq(M.rows,rows);eq(#T.calls(),calls)
end)

test('large offline searches obey work budgets and known-name searches never request metadata',function()
    reset();for id=1,2500 do local key=T.key(20000+id);M.history[A.Key(key)]={key=key,name='Moon Herb '..id,points={{at=time(),price=id,quantity=5}}}end
    drain();local original=C_Item.GetItemInfo;local reads=0;C_Item.GetItemInfo=function(...)reads=reads+1;return original(...)end
    M:BrowseSaved('moon');A.SavedBrowseWork(A.WorkBudget(10,100));check(M.savedBrowse);check(#M.rows<=10)
    drain();check(not M.savedBrowse);eq(#M.rows,2500);eq(reads,0);eq(#T.calls(),0)
    C_Item.GetItemInfo=original
end)
test('offline metadata discovery limits cold requests and handles synchronous failure callbacks',function()
    reset();for id=201,220 do
        local key=T.key(id);T.setupItem(id,1,7,1);F.item(id).uncached=true
        M.history[A.Key(key)]={key=key,name='Item '..id,points={{at=time(),price=id,quantity=1}}}
    end
    drain();local original=C_Item.RequestLoadItemDataByID;local loads=0
    C_Item.RequestLoadItemDataByID=function(id)loads=loads+1;A.ItemDataLoaded(id,false)end
    M:BrowseSaved('missing');drain();eq(loads,4);check(M.savedBrowse)
    T.advance(.11);drain();eq(loads,8)
    for _=1,3 do T.advance(.11);drain()end
    check(not M.savedBrowse);eq(loads,20);check(M.status:find('20 item names unavailable',1,true));eq(#T.calls(),0)
    C_Item.RequestLoadItemDataByID=original
end)
test('closing the search window cancels pending name discovery and invalidates unfinished cached results',function()
    reset();unknowns(1);A.ahOpen=true;A.OpenSuite('Shopping');A.ahOpen=false
    M:BrowseSaved('moon');drain();check(M.savedBrowse)
    A.suite:Hide();A.suite.scripts.OnHide();check(not M.savedBrowse);eq(M.savedBrowseRevision,nil)
    T.advance(20);drain();check(not M.savedBrowse)
end)
test('Shopping opens a sold-out variant with all its observations before indexing the rest of the market',function()
    reset()
    local key,other=T.key(101),T.key(101);key.itemSuffix,other.itemSuffix=7,8
    local stamp=time()-3600
    T.archivePrice(510,{key=key,at=stamp})
    local old=A.LatestMarketRecord()
    old.market[1].name='Quiet Vest of Snow'
    old.market[2]={key=other,name='Quiet Vest of Flame',price=817,quantity=2,checked=true,seen=stamp}
    for i=3,1600 do old.market[i]={key=T.key(20000+i),name='Other '..i,price=100,quantity=1,checked=true,seen=stamp} end
    T.archivePrice(530,{key=key,at=stamp+60});A.LatestMarketRecord().market[1].name='Quiet Vest of Snow'
    T.archivePrice(900,{key=T.key(102)})
    A.archiveIndex=nil
    while A.HistoryPending() do A.HistoryWork(A.WorkBudget(500,100)) end
    check(old.itemLocator);eq(A.SavedHistoryNames()[A.Key(key)],'Quiet Vest of Snow')
    local expected=A.StorageIdentity(A.PriceHistory(key,A.HISTORY_SECONDS,'unit',true))
    A.db=A.DecodeSavedData(A.EncodeSavedData(A.db));M.history=A.db.history[M.scope]
    A.archiveIndex,A.sharedArchive,A.savedMarketIndex=nil,nil,nil
    A.ahOpen=true;A.OpenSuite('Shopping');A.ahOpen=false
    A.HistoryPending()
    while not A.archiveIndex.liveDone do A.HistoryWork(A.WorkBudget(1,100)) end
    local start=A.archiveIndex.done
    local original,reads=A.ArchiveRow,0
    A.ArchiveRow=function(...)reads=reads+1;return original(...)end
    M:BrowseSaved('quiet vest of snow')
    for _=1,1000 do if not M.savedBrowse then break end;A.SavedBrowseWork(A.WorkBudget(32,100)) end
    check(not M.savedBrowse);eq(#M.rows,1)
    local row=M.rows[1];check(row.noneListed and row.historical);eq(row.price,530)
    local results=M.rows
    A.SelectItemRow(row,true)
    local view=A.suite.itemView
    check(view:IsShown() and not view.chartPending);eq(A.StorageIdentity(view.points),expected)
    eq(A.PriceStats(key).price,530);eq(A.MarketEstimate(key).price,530)
    check(A.HistoryPending());eq(A.archiveIndex.done,start);check(reads<25)
    A.HideItemHistory();eq(M.rows,results);eq(A.suite.selected,row)
    local alt,pending=A.PriceHistory(other,A.HISTORY_SECONDS,'unit',true)
    check(not pending);eq(#alt,1);eq(alt[1].price,817);eq(#T.calls(),0)
    A.ArchiveRow=original
end)
test('Shopping distinguishes partial coverage, an explicit empty check, and returning stock',function()
    reset();local key=T.key(101)
    T.archivePrice(100,{at=time()-60});T.archivePrice(200,{key=T.key(102),complete=false})
    search('101');eq(#M.rows,1);check(M.rows[1].historical and not M.rows[1].noneListed)
    T.advance(1);M:Remember(key,'Test Vest',nil,0);search('101')
    check(M.rows[1].noneListed);eq(M.rows[1].price,nil)
    T.advance(1);M:Remember(key,'Test Vest',310,11);search('101')
    check(not M.rows[1].noneListed and not M.rows[1].historical)
    eq(M.rows[1].price,310);eq(M.rows[1].quantity,11);eq(#T.calls(),0)
end)
test('Shopping returns a known item that has never had a saved price',function()
    reset();T.archivePrice(480);T.setupItem(5500,1,7,1);F.item(5500).name='Fresh Cloth'
    search('5500');eq(#M.rows,1);local row=M.rows[1]
    eq(row.name,'Fresh Cloth');check(row.noneListed);eq(row.price,nil)
    local points,pending=A.PriceHistory(row.key);eq(#points,0);check(not pending);eq(#T.calls(),0)
end)
test('first-upgrade search surfaces an unlisted legacy match as soon as its row is indexed',function()
    reset();T.archivePrice(620,{at=time()-120});local old=A.LatestMarketRecord()
    old.market[1].name='Coldweave Cloth'
    for i=2,700 do old.market[i]={key=T.key(30000+i),name='Other',price=10,quantity=2,checked=true,seen=time()-120} end
    T.archivePrice(400,{key=T.key(102)})
    A.archiveIndex=nil;A.db.historySearchNames=nil
    M:BrowseSaved('coldweave')
    A.HistoryPending()
    while not A.archiveIndex.liveDone do A.HistoryWork(A.WorkBudget(1,100)) end
    for _=1,12 do A.SavedBrowseWork(A.WorkBudget(50,100)) end
    eq(#M.rows,0);check(M.savedBrowseDeferred)
    A.HistoryWork(A.WorkBudget(5,100))
    eq(#M.rows,1);eq(M.rows[1].price,620);check(M.rows[1].noneListed)
    local points,pending=A.PriceHistory(M.rows[1].key)
    eq(#points,1);eq(points[1].price,620);check(pending and A.HistoryPending());eq(#T.calls(),0)
end)
local function profitLookupFixture(buildLocator)
    reset();A.options.conservative=false
    for _,id in ipairs({101,201,10940,10938}) do T.setupItem(id,id==101 and 2 or 1,id==101 and 4 or 7,10) end
    local at=time()-7200
    local function quote(id,level,price)
        local key=T.key(id);key.itemLevel=level
        return {key=key,name='Saved '..id,checked=true,price=price,quantity=5,seen=at}
    end
    T.archivePrice(100,{at=at});local old=A.LatestMarketRecord()
    old.market={quote(201,12,100),quote(10940,5,1000),quote(10938,8,4000),quote(301,4,100),quote(301,5,10000)}
    old.prices,old.offers={},{}
    for i=6,1600 do old.market[i]=quote(50000+i,0,45) end
    if buildLocator then
        local builder
        for _,row in ipairs(old.market) do builder=A.AppendHistoryLocator(builder,row.key) end
        A.PublishHistoryLocator(old,builder)
    end
    T.archivePrice(900,{key=T.key(101),at=time()-10})
    local latest=A.LatestMarketRecord();latest.prices={}
    A.snapshot,A.prices=nil,{}
    A.archiveIndex,A.savedMarketIndex=nil,nil
    A.HistoryPending()
    while not A.archiveIndex.liveDone do A.HistoryWork(A.WorkBudget(1,100)) end
    A.SavedMarketWork(A.WorkBudget(10,100))
    local recipe={id=800,spellID=800,itemID=101,key=T.key(101),name='Test Vest',link='item:101',output=1,
        ownerVerified=true,profession='Tailoring',reagents={{id=201,quantity=2}}}
    return recipe,old,latest
end
local function finishQuotes()
    for _=1,20000 do
        local s=A.archiveIndex.quotes
        if not s or s.first>s.last and not s.dirty then return end
        A.HistoryQuoteWork(A.WorkBudget(100,100))
    end
    error('Targeted price lookup did not finish')
end
test('Crafting and both DE views share historical ingredient and outcome prices before full history indexing',function()
    local recipe=profitLookupFixture(true)
    local reads,original=0,A.ArchiveRow
    A.ArchiveRow=function(...) reads=reads+1;return original(...) end
    A.Profession:CraftDEQuote(recipe,1);A.CraftQuote(recipe,1);A.MaterialQuotes()
    finishQuotes()
    local craft=A.CraftQuote(recipe,1);local de=A.Profession:CraftDEQuote(recipe,1)
    eq(craft.profit,655);eq(craft.cost,200);check(craft.historical and not craft.loadingPrices)
    check(de and de.deProfit>0 and de.historical);eq(de.cost,200)
    local prices=A.MaterialQuotes();eq(prices[10940].price,1000);eq(prices[10938].price,4000)
    local item=A.ReadItem('item:101',101)
    local deal=A.Evaluate({item=item,key=recipe.key,quantity=1,buyout=900},prices,A.db.settings,{})
    check(deal and deal.profit>0);eq(deal.gross,de.grossDE)
    eq(A.MarketEstimate(A.BasicKey(201)).key.itemLevel,12);eq(A.MarketEstimate(A.BasicKey(201)).quantity,nil)
    local n=reads
    for i=1,10 do A.CraftQuote(recipe,1);A.Profession:CraftDEQuote(recipe,1) end
    eq(reads,n);check(reads<100);eq(A.archiveIndex.done,0);check(A.HistoryPending());eq(#T.calls(),0)
    A.ArchiveRow=original
    local early=de.deProfit
    while A.HistoryPending() do A.HistoryWork(A.WorkBudget(800,100)) end
    eq(A.CraftQuote(recipe,1).profit,655);eq(A.Profession:CraftDEQuote(recipe,1).deProfit,early)
end)
test('legacy lookups yield, reject ambiguous variants, and share sold-out and scan-only precedence',function()
    local recipe,old=profitLookupFixture(false)
    local base=A.BasicKey(301)
    A.MarketEstimate(base);A.CraftQuote(recipe,1)
    A.HistoryQuoteWork(A.WorkBudget(8,100));check(not old.itemLocator)
    finishQuotes();check(old.itemLocator and old.itemLocator.byBase);check(A.HistoryPending())
    local unknown=A.MarketEstimate(base);check(unknown.ambiguous);eq(unknown.price,nil)
    local q=A.MarketEstimate(A.BasicKey(201));eq(q.price,100);eq(q.at,time()-7200)
    M:Remember(q.key,'Saved reagent',nil,0)
    check(not A.CraftQuote(recipe,1).profit);eq(A.MarketEstimate(q.key,true).price,100)
    M:Remember(q.key,'Saved reagent',120,2);eq(A.CraftQuote(recipe,1).profit,615)
    eq(A.archiveIndex.done,0);eq(#T.calls(),0)
end)
test('DE preview publishes saved material profits while the full history worker stays paused',function()
    local recipe,old,latest=profitLookupFixture(true)
    latest.meta.method='summary';latest.offers={}
    T.scan.item(101).maxStack=1
    check(A.BuildDEPreview(true))
    for _=1,5000 do
        if A.dePreviewJob then A.DEPreviewWork(A.WorkBudget(100,100)) end
        if A.archiveIndex.quotes then A.HistoryQuoteWork(A.WorkBudget(200,100)) end
        local view=A.dePreviewCache
        if view then A.RefreshDEMaterialPrices(view) end
        if A.deJob then A.DEWork(A.WorkBudget(100,100)) end
        if A.prices[10940] and A.prices[10938] and not A.deJob then A.Rebuild();break end
    end
    eq(#A.rows,1);check(A.rows[1].profit>0)
    eq(A.prices[10938].price,4000);check(A.prices[10938].savedFallback)
    eq(A.archiveIndex.done,0);check(A.HistoryPending());eq(#T.calls(),0)
end)
test('legacy packed exact locators serve base recipe keys without decoding unrelated rows',function()
    local recipe,old=profitLookupFixture(false)
    local parts,blocks={},{}
    for i,row in ipairs(old.market) do
        local k=row.key
        local n=(k.itemID*8191+k.itemLevel*313+k.itemSuffix*131+k.battlePetSpeciesID*17)%262144
        parts[#parts+1]=string.char(35+math.floor(n/4096),35+math.floor(n/64)%64,35+n%64)
        if #parts==1024 or i==#old.market then blocks[#blocks+1]=table.concat(parts);parts={} end
    end
    old.itemLocator={count=#old.market,blocks=blocks}
    A.QueueStorage(old)
    for i=1,25000 do
        A.StorageWork(A.WorkBudget(128,100))
        if old.packed and old.packed.schema==3 then break end
    end
    check(old.packed and old.packed.schema==3)
    local original,reads=A.ArchiveRow,0
    A.ArchiveRow=function(...) reads=reads+1;return original(...) end
    A.CraftQuote(recipe,1);finishQuotes()
    eq(A.CraftQuote(recipe,1).profit,655);check(reads<20);eq(A.archiveIndex.done,0)
    A.ArchiveRow=original
    -- A new scan must override what was previously a historical-only reagent.
    T.archivePrice(150,{key=T.key(201)});eq(A.MarketEstimate(A.BasicKey(201)).price,150);eq(#T.calls(),0)
end)
test('the visible Crafting list publishes historical profits without changing tabs or requesting a scan',function()
    local recipe=profitLookupFixture(true)
    A.Profession:State().recipes[tostring(recipe.id)]=recipe;A.Profession:Changed()
    local f=A.FeatureState().filters
    f.craftAccess,f.craftProfitOnly,f.craftProfession='This character',true,nil
    local original=A.HistoryWork
    A.HistoryWork=function()end
    A.ahOpen=true;A.OpenSuite('Crafting');A.ahOpen=false
    local profit
    for i=1,180 do
        T.advance(.1);A.eventFrame.scripts.OnUpdate(A.eventFrame,.1)
        if A.suite.data[1] then profit=A.suite.data[1].profit;if profit then break end end
    end
    A.HistoryWork=original
    eq(profit,655);eq(A.archiveIndex.done,0);check(A.HistoryPending());eq(#T.calls(),0)
end)
test('Selling fills a late historical ask and preserves a typed or cleared posting price',function()
    for _,edit in ipairs({'automatic','manual','cleared','profile'}) do
        local _,old=profitLookupFixture(true)
        A.ahOpen=true;A.OpenSuite('Selling')
        local row={key=old.market[1].key,link='item:201',name='Saved reagent',bag=0,slot=1,sellGroup='reagent',commodity=true,quantity=6}
        if edit=='profile' then check(A.SaveSellProfile(row,1,125,0,1)) end
        M.bags={row};A.SelectItemRow(row)
        local f=A.suite
        if edit=='manual' or edit=='cleared' then
            local box=f.sellPrice.fields[3]
            box:SetText('39');box.scripts.OnTextChanged(box,true)
            if edit=='cleared' then box:SetText('');box.scripts.OnTextChanged(box,true) end
        end
        finishQuotes();A.RefreshSuite()
        eq(row.price,100);eq(row.seen,time()-7200)
        eq(f.sellPrice:GetCopper(),({automatic=100,manual=39,cleared=0,profile=125})[edit],edit)
        eq(A.archiveIndex.done,0);check(A.HistoryPending());eq(#T.calls(),0)
    end
end)
test('saved deals request only matching baselines and alert once before market-wide history finishes',function()
    local _,old,latest=profitLookupFixture(true)
    -- Three observed days for the one eligible rule, plus unrelated market rows.
    local k=T.key(101)
    M.history[A.Key(k)]={key=k,name='Test Vest',points={{at=time()-3*86400,price=3000,quantity=2,basis='unit'},
        {at=time()-2*86400,price=3000,quantity=2,basis='unit'}}}
    for i=1,15 do latest.market[#latest.market+1]=old.market[i] end
    A.savedMarketIndex,A.archiveIndex=nil,nil;A.CurrentPricesPending()
    while not A.archiveIndex.liveDone do A.HistoryWork(A.WorkBudget(1,100)) end
    A.SaveDealRule('Discount','101',50,0,1);A.snapshot={complete=true}
    local rows,pending=A.FindDeals()
    eq(#rows,0);check(pending)
    local q=A.archiveIndex.quotes;eq(q.last,1);eq(q.requests[q.first].token,A.Key(k))
    finishQuotes()
    rows,pending=A.FindDeals();eq(#rows,1);check(not pending);eq(rows[1].price,900);eq(rows[1].maximum,1500)
    local print,alerts=A.Print,0;A.Print=function() alerts=alerts+1 end
    A.CheckDealAlerts();A.CheckDealAlerts();A.Print=print;eq(alerts,1)
    eq(A.archiveIndex.done,0);check(A.HistoryPending());eq(#T.calls(),0)
end)
test('Writ and Crate pages price the turn-in from older saved items while the archive worker is paused',function()
    profitLookupFixture(true)
    local writs,crates,level,quests=A.Writs,A.Crates,UnitLevel,C_QuestLog
    UnitLevel=function()return 60 end;C_QuestLog={IsQuestFlaggedCompleted=function()return false end,IsOnQuest=function()return false end}
    A.Writs={{id=101,quest=901,itemID=201,name='Archived writ',quantity=2,rep=75,minLevel=1,profession='Alchemy',tier='Journeyman'}}
    A.Crates={{id=101,name='Archived crate',minLevel=1,quality=1,tier='Apprentice',favor=10,fills={{id=201,name='Fill',quantity=2}}}}
    local standard=A.HistoryWork;A.HistoryWork=function() end
    A.ahOpen=true
    for _,page in ipairs({'Writs','Crates'}) do
        A.OpenProfessions(page)
        local row
        for i=1,160 do
            T.advance(.1);A.eventFrame.scripts.OnUpdate(A.eventFrame,.1)
            for _,r in ipairs(A.professionPanel.data or {}) do if r.writ and r.total then row=r end end
            if row then break end
        end
        check(row,page);eq(row.total,1100);eq(row.perRep,1100/(page=='Writs' and 75 or 10))
        eq((row.buyPart or row.fill).key.itemLevel,12)
    end
    A.HistoryWork=standard;A.Writs,A.Crates,UnitLevel,C_QuestLog=writs,crates,level,quests
    eq(A.archiveIndex.done,0);check(A.HistoryPending());eq(#T.calls(),0)
end)
test('explicit list refresh resolves an older variant and skips ambiguous IDs before indexing finishes',function()
    profitLookupFixture(true);A.ahOpen=true
    local context=A.ListRefreshContext
    A.ListRefreshContext=function()return {label='Crafting',rows={{recipe={itemID=201,reagents={{id=301},{id=99123}}}}}} end
    local ok=A.RefreshCurrentList();A.ListRefreshContext=context;check(ok)
    local s=M.sequence
    for _=1,30 do
        A.ListRefreshTick(s);finishQuotes()
        if s.phase=='queries' then break end
    end
    eq(s.phase,'queries');eq(s.total,2);eq(s.skipped,1)
    local resolved=T.key(201);resolved.itemLevel=12
    check(s.keys[A.Key(resolved)]);check(s.keys[A.Key(T.key(99123))]);check(not s.keys[A.Key(T.key(301))])
    M:Stop('Test complete')
    eq(A.archiveIndex.done,0);check(A.HistoryPending())
end)
test('market history shows current asks and live-only items first, then complete ranges and older items',function()
    local _,old=profitLookupFixture(true);local k=T.key(333)
    M:Remember(k,'Live-only item',400,3)
    while not A.archiveIndex.liveDone do A.HistoryWork(A.WorkBudget(1,100)) end
    local rows=A.ArchivedHistoryRows();while A.historyOverviewJob do A.HistoryOverviewWork(A.WorkBudget(256,100),true) end
    rows=A.ArchivedHistoryRows();eq(#rows,2);local found={}
    for _,r in ipairs(rows) do found[r.key.itemID]=r end
    eq(found[101].price,900);eq(found[101].low,nil);eq(found[333].price,400)
    eq(A.archiveIndex.done,0);check(A.HistoryPending())
    while A.HistoryPending() do A.HistoryWork(A.WorkBudget(800,100)) end
    rows=A.ArchivedHistoryRows();while A.historyOverviewJob do A.HistoryOverviewWork(A.WorkBudget(800,100),true) end
    rows=A.ArchivedHistoryRows();eq(#rows,#old.market+2);eq(#T.calls(),0)
end)
reset()
