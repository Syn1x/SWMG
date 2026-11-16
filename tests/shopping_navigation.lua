local T=...
local A,M,AH,test,eq,check=T.A,T.M,C_AuctionHouse,T.test,T.eq,T.check
local function calls(name)local n=0;for _,c in ipairs(T.calls())do if c.name==name then n=n+1 end end;return n end
local function view(commodity)
    T.reset();T.bag(nil);M.history={};A.db.history[M.scope]=M.history;M.listName='Default'
    local id=commodity and 10940 or 101;T.setupItem(id,commodity and 1 or 2,commodity and 7 or 4,10)
    A.OpenSuite('Shopping')
    M.savedBrowse=nil;M.savedPriceJob=nil
    M.rows={{key=T.key(id),name='Test item',link='item:'..id,price=100,quantity=10}}
    M.view='catalogue';A.RefreshSuite()
    T.scan.listings(id,commodity and {{unitPrice=100,quantity=5},{unitPrice=120,quantity=10}}
        or {T.itemOffer(101,100,1),T.itemOffer(102,120,1)},commodity,true)
    return A.suite,id
end
local function click(f,index)local r=f.rows[index or 1];r.scripts.OnClick(r)end
local function settle(id,commodity)T.tick();T.event(commodity and 'COMMODITY_SEARCH_RESULTS_UPDATED' or 'ITEM_SEARCH_RESULTS_UPDATED',commodity and id or T.key(id))end

test('Shopping row navigation restores search sort scroll selection and entered values with Back',function()
    local f,id=view(false);local rows={}
    local total=math.max(24,A.SuitePageSize(f)+8)
    for i=1,total do
        local key=T.key(100+i);T.setupItem(key.itemID,2,4,10);M:Remember(key,'Item '..i,100+i,1)
        rows[i]={key=key,name='Item '..i,price=100+i,quantity=1,savedEstimate=true}
    end
    M.rows,M.view=rows,'savedCatalogue';M.savedBrowseSource=A.LatestMarketRecord()
    M.savedBrowseRevision=A.historyRevision;M.savedBrowsePriceRevision=A.PriceRevision()
    f.search:SetText('test query');A.FeatureState().filters.shopping='test query'
    A.FeatureState().sorts.Shopping={field='price',descending=true};f.offset=8
    f.buyQty:SetText('4');f.maximum:SetText('1.2345');A.RefreshSuite()
    local selected=f.rows[2].data;id=selected.key.itemID
    T.scan.listings(id,{T.itemOffer(999,777,1)},false,true)
    click(f,2);eq(M.view,'offers');eq(#M.rows,0);check(M:Busy());check(f.shoppingBack:IsShown())
    check(not f.search:IsShown());check(not f.shoppingSavedList:IsShown());check(f.buy:IsShown() and not f.buy.enabled)
    click(f,2);settle(id,false);eq(calls('search'),1);eq(calls('buyItem'),0);check(not M.pending)
    eq(#M.rows,1);eq(f.selected,nil);f.buyQty:SetText('9');f.maximum:SetText('9')
    A.FeatureState().sorts.Shopping={field='total',descending=false}
    f.shoppingBack.scripts.OnClick()
    eq(M.view,'savedCatalogue');eq(#M.rows,total);eq(f.offset,8);eq(f.selected.key.itemID,id)
    eq(f.search:GetText(),'test query');eq(A.FeatureState().filters.shopping,'test query')
    eq(A.FeatureState().sorts.Shopping.field,'price');check(A.FeatureState().sorts.Shopping.descending)
    eq(f.buyQty:GetText(),'4');eq(f.maximum:GetText(),'1.2345')
    check(f.search:IsShown());check(not f.shoppingBack:IsShown());check(not f.buy:IsShown());eq(calls('search'),1)
end)

test('commodity rows open price tiers while selecting a tier sends no purchase or second search',function()
    local f,id=view(true);click(f);settle(id,true)
    eq(#M.rows,2);eq(M.rows[1].price,100);eq(M.rows[1].available,5);eq(M.rows[2].price,120);eq(M.rows[2].available,10)
    click(f,2);eq(f.selected.price,120);check(f.buy.enabled);eq(calls('search'),1)
    eq(calls('startPurchase'),0);eq(calls('confirmPurchase'),0);check(not M.pending)
end)

test('saved watch list clicks carry purchase targets and Back restores the list without changing saved amounts',function()
    local f,id=view(true)
    local watch={key=T.key(id),name='Dust',quantity=12,maximum=150}
    A.db.lists.Default={watch};M.rows,M.view=A.db.lists.Default,'saved';A.RefreshSuite()
    click(f);eq(f.buyQty:GetText(),'12');eq(f.maximum:GetText(),'0.0150');settle(id,true)
    check(M:BackToShopping());eq(M.view,'saved');eq(M.listName,'Default')
    eq(A.db.lists.Default[1],watch);eq(watch.quantity,12);eq(watch.maximum,150)
    eq(f.buyQty:GetText(),'12');eq(f.maximum:GetText(),'0.0150');eq(calls('search'),1);eq(calls('startPurchase'),0)
end)

test('Back abandons an outstanding lookup and late results cannot reopen it',function()
    local f,id=view(false);local rows=M.rows;click(f);T.tick()
    check(f.shoppingBack.enabled);f.shoppingBack.scripts.OnClick()
    eq(M.rows,rows);eq(M.view,'catalogue');check(not M:Busy())
    T.event('ITEM_SEARCH_RESULTS_UPDATED',T.key(id));eq(M.rows,rows);eq(M.view,'catalogue')
    eq(calls('search'),1);eq(calls('buyItem'),0)
end)

test('empty failed and stopped item views retain Back and the header refresh action',function()
    for _,reason in ipairs({'empty','timeout','stop'})do
        local f,id=view(false);click(f)
        if reason=='empty' then T.scan.listings(id,{},false,true);settle(id,false)
        elseif reason=='timeout' then T.tick();T.tick(46)
        else M:Stop('Stopped')end
        eq(M.view,'offers');eq(#M.rows,0);check(not M:Busy())
        check(f.shoppingBack.enabled and f.refreshList.enabled);check(not f.buy.enabled)
        check(M:BackToShopping());eq(M.view,'catalogue');eq(#M.rows,1);eq(calls('buyItem'),0)
    end
end)

test('a listing response after a tab change cannot overwrite the new page',function()
    local f,id=view(false);click(f);A.OpenSuite('Home');f.offset=21;settle(id,false)
    eq(f.tab,'Home');eq(f.offset,21);eq(#M.rows,0);eq(calls('buyItem'),0);check(not M:Busy())
    A.OpenSuite('Shopping');check(f.shoppingBack.enabled);check(M:BackToShopping());eq(M.view,'catalogue')
end)

test('offline combat and modified clicks retain saved browsing without auction queries',function()
    local f,id=view(false);A.ahOpen=false;click(f);eq(f.selected.key.itemID,id);eq(M.view,'catalogue');eq(#T.calls(),0)
    local combat,shift,insert=InCombatLockdown,IsShiftKeyDown,ChatEdit_InsertLink
    local ok,why=xpcall(function()
        A.ahOpen=true;InCombatLockdown=function()return true end;click(f);eq(M.view,'catalogue');eq(#T.calls(),0)
        InCombatLockdown=combat;local link
        IsShiftKeyDown=function()return true end;ChatEdit_InsertLink=function(value)link=value end
        f.selected=nil;click(f);eq(link,'item:'..id);eq(f.selected,nil);eq(#T.calls(),0)
    end,debug.traceback)
    InCombatLockdown,IsShiftKeyDown,ChatEdit_InsertLink=combat,shift,insert;check(ok,why)
end)

test('Back never abandons a pending purchase or interrupts another page query',function()
    local f,id=view(false);click(f);settle(id,false);click(f)
    M.pending={kind='item',state='waiting',at=GetTime()};A.RefreshSuite()
    check(not f.shoppingBack.enabled);check(not M:BackToShopping());eq(M.view,'offers');check(M.pending)
    M.pending=nil;M.job={kind='owned',started=GetTime()};A.RefreshSuite()
    check(not f.shoppingBack.enabled);check(not M:BackToShopping());eq(M.job.kind,'owned')
    M.job=nil;check(M:BackToShopping());eq(calls('buyItem'),0)
end)

test('direct external listing views can go back to saved search without a market query',function()
    local f,id=view(false);click(f);settle(id,false);M.shoppingBack=nil
    f.search:SetText('test item');local n=#T.calls();check(M:BackToShopping())
    eq(M.view,'savedCatalogue');eq(M.savedBrowse.query,'test item');eq(#T.calls(),n)
end)

test('Back can stop a metadata wait and reopening the item resolves it once',function()
    local f,id=view(false);local old=AH.GetItemKeyInfo
    local loaded=false
    AH.GetItemKeyInfo=function(key)if not loaded then return nil end;return old(key)end
    local ok,why=xpcall(function()
        click(f);eq(M.job.kind,'searchMetadata');check(M:BackToShopping());check(not M:Busy());eq(#T.calls(),0)
        click(f);eq(M.job.kind,'searchMetadata');loaded=true;T.tick();T.tick();T.event('ITEM_SEARCH_RESULTS_UPDATED',T.key(id))
        eq(M.view,'offers');eq(#M.rows,2);eq(calls('search'),1);eq(calls('buyItem'),0)
    end,debug.traceback)
    AH.GetItemKeyInfo=old;check(ok,why)
end)
