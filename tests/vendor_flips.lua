local T=...
local A,M,P,test,eq,check=T.A,T.M,T.A.Profession,T.test,T.eq,T.check
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.Mailbox.job=nil
    A.vendorCapture,A.vendorFlipJob,A.vendorFlipCache=nil,nil,nil;A.vendorRevision=0
end
local function drain()for _=1,3000 do A.BackgroundTick()end end
local function item(id,price)
    T.setupItem(id,1,7,1);T.scan.item(id).maxStack=200
    if price then M:Remember(T.key(id),'Item '..id,price,100)end
end
local function quote(id,price,bundle,stock)
    return {id=id,key=T.key(id),link='item:'..id,name='Item '..id,price=price or 100,bundle=bundle or 5,
        available=stock or -1,at=time(),vendor='Test supplier',vendorID='test',zone='Test zone'}
end
local function merchant(rows,name,modern)
    local saved={};local names={'GetMerchantNumItems','GetMerchantItemInfo','GetMerchantItemLink','UnitName','UnitGUID','GetZoneText','GetSubZoneText','C_Map','C_MerchantFrame'}
    for _,n in ipairs(names)do saved[n]=_G[n]end
    GetMerchantNumItems=function()return #rows end
    GetMerchantItemLink=function(i)return rows[i].link or 'item:'..rows[i].id end
    GetMerchantItemInfo=function(i)local q=rows[i];return 'Item '..q.id,1,q.price,q.bundle,q.available,false,q.extended end
    UnitName=function(unit)if unit=='npc'then return name or 'Supplier' end;return saved.UnitName and saved.UnitName(unit) or 'Tester' end
    UnitGUID=function(unit)if unit=='npc'then return 'Creature-0-1-2-3-'..(name=='Second' and '888' or '999')..'-00000' end end
    GetZoneText=function()return 'Stormwind' end;GetSubZoneText=function()return 'Trade District' end
    C_Map={GetBestMapForUnit=function()return 1 end,GetPlayerMapPosition=function()return {GetXY=function()return .5,.6 end}end}
    C_MerchantFrame=modern and {GetItemInfo=function(i)local q=rows[i];return {name='Item '..q.id,price=q.price,
        stackCount=q.bundle,numAvailable=q.available,hasExtendedCost=q.extended,isPurchasable=q.purchasable}end} or nil
    return function()A.CancelVendorCapture();for _,n in ipairs(names)do _G[n]=saved[n]end end
end
local function rows()
    A.OpenSuite('VendorFlips');drain();A.RefreshSuite();return A.suite.data
end
test('vendor resale uses bundle purchase cost and saved AH prices after fee and buffer',function()
    reset();item(201,100);local q=quote(201);local r=A.VendorFlipQuote(q,'a')
    eq(r.quantity,5);eq(r.cost,100);eq(r.price,20);eq(r.net,427);eq(r.profit,327);eq(r.status,'Unlimited')
    eq(#T.calls(),0);A.db.settings.cut=10;A.db.settings.haircut=20
    eq(A.VendorFlipQuote(q,'a').profit,260)
end)
test('vendor capture records exact prices pack counts limited stock and observed location',function()
    reset();item(201,100);local restore=merchant({quote(201,100,5,3)})
    P:CaptureVendor();drain();local list=rows();eq(#list,1)
    local q=list[1].vendorQuote;eq(q.vendor,'Supplier');eq(q.price,100);eq(q.bundle,5);eq(q.available,3)
    check(A.VendorLocation(q):find('Stormwind / Trade District (near 50.0, 60.0)',1,true))
    eq(list[1].status,'Limited: 3');eq(P:State().vendorQuotes[201],q);eq(#T.calls(),0);restore()
end)
test('modern merchant data preserves restricted and sold-out offers without claiming live supply',function()
    reset();item(201,100);item(202,100)
    local a,b=quote(201,100,5,0),quote(202);b.purchasable=false
    local restore=merchant({a,b},nil,true);P:CaptureVendor();drain();local list=rows();eq(#list,2)
    local status={};for _,r in ipairs(list)do status[r.key.itemID]=r.status end
    eq(status[201],'Sold out');eq(status[202],'Restricted');restore()
end)
test('token purchases free unknown prices soulbound quest and account-bound goods do not become flips',function()
    reset();for id=201,206 do item(id,100)end
    local token,free=quote(201),quote(202);token.extended=true;free.price=0
    local restore=merchant({token,free});P:CaptureVendor();drain();eq(#rows(),0);restore()
    for _,binding in ipairs({1,4,7,8})do T.scan.item(203).bindType=binding;check(not A.VendorFlipQuote(quote(203),'a'))end
    T.scan.item(204).class=12;check(not A.VendorFlipQuote(quote(204),'a'))
    T.scan.item(205).maxStack=1;check(A.VendorFlipQuote(quote(205),'a')) -- unusable BoE gear can still be bought for resale
end)
test('missing and stale market data never become free or profitable prices',function()
    reset();item(201);local q=quote(201);check(not A.VendorFlipQuote(q,'a'))
    M:Remember(T.key(201),'Item',20,100);check(not A.VendorFlipQuote(q,'a'))
    M:Remember(T.key(201),'Item',100,100);check(A.VendorFlipQuote(q,'a'))
    q.at=time()-A.HISTORY_SECONDS-1;check(not A.VendorFlipQuote(q,'a'))
    q.at=time();T.advance(A.HISTORY_SECONDS+1);q.at=time();check(not A.VendorFlipQuote(q,'a'))
end)
test('legacy visited vendor quotes migrate without new timestamps or auction queries',function()
    reset();item(201,100);local q=quote(201);q.at=time()-3600;P:State().vendorQuotes[201]=q
    local list=rows();eq(#list,1);eq(list[1].vendorQuote.at,q.at);eq(#T.calls(),0)
    local same=P:State().vendorStock;A.OpenSuite('Scan');A.OpenSuite('VendorFlips');eq(P:State().vendorStock,same)
end)
test('multiple vendors for the same item retain distinct row selections',function()
    reset();item(201,100);local restore=merchant({quote(201)},'First');P:CaptureVendor();drain();restore()
    restore=merchant({quote(201,120)},'Second');P:CaptureVendor();drain();local list=rows();eq(#list,2)
    check(not A.SameRow(list[1],list[2]));eq(list[1].cost,100);eq(list[2].cost,120);restore()
end)
test('revisiting a vendor refreshes discounts removes token conversions and absent offers',function()
    reset();item(201,100);item(202,100)
    local stock={quote(201),quote(202)};local restore=merchant(stock);P:CaptureVendor();drain();eq(#rows(),2)
    stock[1].price=50;stock[2]=nil;T.advance(60);P:CaptureVendor();drain()
    local list=rows();eq(#list,1);eq(list[1].cost,50);eq(list[1].vendorQuote.at,time())
    stock[1].extended=true;P:CaptureVendor();drain();eq(#rows(),0);check(not P:State().vendorQuotes[201]);restore()
end)
test('merchant processing is bounded and closure stops reading without losing captured observations',function()
    reset();local stock={};for id=201,300 do item(id,100);stock[#stock+1]=quote(id)end
    local restore=merchant(stock);P:CaptureVendor();check(A.vendorCapture);check(A.vendorCapture.index<=21)
    A.Profession:Event('MERCHANT_CLOSED');check(not A.vendorCapture)
    local n=0;for _ in pairs(P:State().vendorStock)do n=n+1 end;check(n>0 and n<=20)
    drain();local later=0;for _ in pairs(P:State().vendorStock)do later=later+1 end;eq(later,n);restore()
end)
test('vendor resale calculation pauses offscreen and reuses completed sorted rows',function()
    reset();item(201,100);local state=P:State();state.vendorStockVersion=1;state.vendorStock={}
    for i=1,500 do state.vendorStock[tostring(i)]=quote(201)end
    A.OpenSuite('VendorFlips');A.VendorFlipWork(A.WorkBudget(4,100));local job=A.vendorFlipJob;eq(job.summary.known,4)
    A.OpenSuite('Scan');drain();eq(job.summary.known,4)
    local list=rows();eq(#list,500);local cache=A.vendorFlipCache
    for _=1,50 do A.RefreshSuite()end;eq(A.vendorFlipCache,cache);eq(A.suite.data,list);eq(#T.calls(),0)
    A.ToggleTableSort('VendorFlips','profit');local sorted=A.suite.data
    A.RefreshSuite();eq(A.suite.data,sorted)
end)
test('vendor name and item filters run locally and changed prices remove unprofitable offers',function()
    reset();item(201,100);P:State().vendorQuotes[201]=quote(201);eq(#rows(),1)
    A.suite.vendorQuery:SetText('supplier');A.suite.vendorQuery.scripts.OnEnterPressed(A.suite.vendorQuery);drain();A.RefreshSuite();eq(#A.suite.data,1)
    A.suite.vendorQuery:SetText('202');A.suite.vendorQuery.scripts.OnEnterPressed(A.suite.vendorQuery);drain();A.RefreshSuite();eq(#A.suite.data,0)
    A.suite.vendorQuery:SetText('');A.suite.vendorQuery.scripts.OnEnterPressed(A.suite.vendorQuery);drain();A.RefreshSuite()
    A.SelectItemRow(A.suite.data[1]);M:Remember(T.key(201),'Item',10,100);A.RefreshSuite();drain();A.RefreshSuite()
    eq(#A.suite.data,0);check(not A.suite.selected);eq(#T.calls(),0)
end)
test('selected vendor AH checks query just that item and never buy post or scan everything',function()
    reset();item(201,100);local q=quote(201);P:State().vendorQuotes[201]=q;local r=rows()[1]
    local original=M.Search;local called
    M.Search=function(self,key,callback)called=key;M:Remember(key,'Item',10,100);callback({rows={}})end
    check(A.CheckVendorAH(r));eq(called.itemID,201);drain();A.RefreshSuite();eq(#A.suite.data,0)
    check(not M.pending and not A.Scanner:Busy());M.Search=original;eq(#T.calls(),0)
    A.ahOpen=false;check(not A.CheckVendorAH(r))
end)
test('vendor page is reachable from Deals with rarity names icons history and useful details',function()
    reset();item(201,100);P:State().vendorQuotes[201]=quote(201)
    A.OpenSuite('Deals');A.suite.vendorFlipsButton.scripts.OnClick();drain();A.RefreshSuite()
    eq(A.suite.tab,'VendorFlips');eq(#A.suite.data,1);eq(T.plain(A.suite.headers[4]:GetText()),'Profit / pack')
    A.suite.rows[1].scripts.OnClick(A.suite.rows[1]);check(A.suite.vendorPriceCheck.enabled)
    check(A.suite.itemPane.stats:GetText():find('Test supplier',1,true))
    check(A.suite.itemPane.summary:GetText():find('Est. pack profit',1,true))
    A.suite.rows[1].scripts.OnEnter(A.suite.rows[1]);eq(#T.calls(),0)
end)
test('vendor stock expires after ninety days while rules and recipes remain saved',function()
    reset();item(201,100);P:State().vendorQuotes[201]=quote(201);rows()
    local s=P:State();for _,q in pairs(s.vendorStock)do q.at=time()-A.HISTORY_SECONDS-1 end
    s.vendorQuotes[201].at=time()-A.HISTORY_SECONDS-1;s.recipeNotes.keep='Preserved';s.rules.keep={name='Keep'}
    A.PruneFeatureHistory(time()-A.HISTORY_SECONDS);check(not next(s.vendorStock));check(not next(s.vendorQuotes))
    eq(s.recipeNotes.keep,'Preserved');check(s.rules.keep)
end)
