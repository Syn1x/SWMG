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
    for _,r in ipairs(A.suite.rows)do if r.data and r.data.historical then eq(r.cells[2]:GetText(),'--');check(r.cells[5]:GetText():find('History / ',1,true))end end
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
reset()
