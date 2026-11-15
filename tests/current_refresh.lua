local T=...
local A,M,AH,test,eq,check=T.A,T.M,C_AuctionHouse,T.test,T.eq,T.check
local function calls(name)local n=0;for _,c in ipairs(T.calls())do if c.name==name then n=n+1 end end;return n end
local function live(commodity,empty)
    T.reset();T.bag(nil);A.OpenSuite('Shopping')
    local id=commodity and 10940 or 101
    local rows={}
    if not empty then
        if commodity then rows={{unitPrice=100,quantity=20},{unitPrice=200,quantity=40}}
        else for i=1,17 do rows[i]=T.itemOffer(100+i,i*100,1)end end
    end
    local result=T.marketSearch(id,commodity,rows)
    M.rows,M.result,M.view=result.rows,result,'offers';A.RefreshSuite()
    if result.rows[1]then A.SelectItemRow(result.rows[1])end
    return A.suite,result,id
end
local function settle(id,commodity)
    T.tick();T.event(commodity and 'COMMODITY_SEARCH_RESULTS_UPDATED' or 'ITEM_SEARCH_RESULTS_UPDATED',commodity and id or T.key(id))
end

test('header refresh checks live Shopping buyouts and reapplies sort without changing quantity or price ceiling',function()
    local f,r,id=live(false)
    local order={field='price',descending=true};A.FeatureState().sorts.Shopping=order
    A.SelectItemRow(r.rows[5]);f.buyQty:SetText('7');f.maximum:SetText('0.0200');f.offset=3;A.RefreshSuite()
    check(f.refreshList.enabled);f.refreshList.scripts.OnClick()
    check(M:Busy() and not M.sequence);check(not f.refreshList.enabled);eq(M.rows,r.rows)
    local fresh={};for i=1,17 do fresh[i]=T.itemOffer(100+i,2000-i*100,1)end
    T.scan.listings(id,fresh,false,true);settle(id,false)
    eq(calls('search'),2);eq(calls('browse'),0);eq(calls('buyItem'),0);eq(calls('startPurchase'),0)
    eq(f.selected.auctionID,105);eq(f.buyQty:GetText(),'7');eq(f.maximum:GetText(),'0.0200')
    eq(f.data[1].price,1900);eq(f.offset,0);eq(A.FeatureState().sorts.Shopping,order)
    check(f.refreshList.enabled);check(A.listRefreshStatus.text:find('List updated',1,true))
end)

test('empty live Shopping results remain refreshable and refill commodity stock',function()
    local f,r,id=live(true,true)
    check(f.refreshList.enabled);check(A.RefreshCurrentList());eq(M.result,r)
    T.scan.listings(id,{{unitPrice=150,quantity=9}},true,true);settle(id,true)
    eq(#M.rows,1);eq(M.rows[1].available,9);eq(f.selected,M.rows[1]);eq(calls('search'),2)
    T.scan.listings(id,{},true,true);check(A.RefreshCurrentList());settle(id,true)
    eq(#M.rows,0);check(not f.selected);check(f.refreshList.enabled);eq(M.result.key.itemID,id)
end)

test('live refresh retains the exact item variant instead of grouped starting prices',function()
    local f,r,id=live(false)
    r.key.itemSuffix=91;r.key.itemLevel=20
    check(A.RefreshCurrentList());T.tick()
    local call=T.calls()[#T.calls()];eq(call.name,'search');eq(call.args[1].itemSuffix,91);eq(call.args[1].itemLevel,20)
    T.event('ITEM_SEARCH_RESULTS_UPDATED',r.key);check(not M:Busy());eq(M.result.key.itemSuffix,91)
    eq(calls('browse'),0);eq(calls('buyItem'),0)
end)

test('failed and stopped current-view refreshes keep old rows and end their progress without retries',function()
    for _,stop in ipairs({true,false})do
        local f,r,id=live(false);check(A.RefreshCurrentList());T.tick()
        if stop then M:Stop('Stopped')else T.tick(46)end
        check(not M:Busy());eq(M.rows,r.rows);eq(M.result,r)
        check(A.listRefreshStatus.text:find(stop and 'Stopped' or 'timed out',1,true))
        local count=#T.calls();T.tick(100);eq(#T.calls(),count)
        T.event('ITEM_SEARCH_RESULTS_UPDATED',T.key(id));eq(M.rows,r.rows);check(f.refreshList.enabled)
    end
end)

test('finishing a live refresh after leaving Shopping cannot replace the new page or reset its scroll',function()
    local f,r,id=live(false);check(A.RefreshCurrentList())
    A.OpenSuite('Home');f.offset=37;settle(id,false)
    eq(f.tab,'Home');eq(f.offset,37);eq(M.result,r);check(not f.selected)
    eq(calls('buyItem'),0);eq(calls('browse'),0)
end)

test('item history refresh checks the displayed item and updates its unit-price chart without touching hidden lists',function()
    local f,r,id=live(false);local row=r.rows[1]
    A.ShowPriceHistory(row);local view=f.itemView;local item=view.item
    check(view:IsShown());check(f.refreshList.enabled);eq(A.ListRefreshContext().kind,'item')
    check(A.RefreshCurrentList())
    T.scan.listings(id,{T.itemOffer(999,875,1)},false,true);settle(id,false)
    check(view:IsShown());eq(view.item,item);eq(M.result,r);eq(M.rows,r.rows)
    eq(A.MarketEstimate(row.key).price,875);eq(view.points[#view.points].price,875)
    eq(calls('search'),2);eq(calls('browse'),0);eq(calls('buyItem'),0)
end)

test('header refresh reloads empty owned auctions and preserves an existing selected auction when it survives',function()
    local names={'GetNumOwnedAuctions','GetOwnedAuctionInfo','HasFullOwnedAuctionResults'}
    local old={};for _,name in ipairs(names)do old[name]=AH[name]end
    T.reset();T.setupItem(101,2,4,10);A.OpenSuite('My Auctions')
    local rows,full={},true
    AH.GetNumOwnedAuctions=function()return #rows end
    AH.GetOwnedAuctionInfo=function(i)return rows[i]end
    AH.HasFullOwnedAuctionResults=function()return full end
    local ok,why=xpcall(function()
        A.RefreshSuite();check(A.suite.refreshList.enabled);check(A.RefreshCurrentList())
        rows={{auctionID=12,itemKey=T.key(101),quantity=1,buyoutAmount=3000,status=0,itemLink='item:101'},
            {auctionID=13,itemKey=T.key(101),quantity=1,buyoutAmount=2000,status=1,itemLink='item:101'}}
        T.tick();T.event('OWNED_AUCTIONS_UPDATED');eq(#M.owned,2);eq(A.suite.data[1].auctionID,12)
        A.SelectItemRow(M.owned[1]);local previous=M.owned
        check(A.RefreshCurrentList());eq(M.owned,previous)
        rows[1].buyoutAmount=3500;T.tick();full=false;T.event('OWNED_AUCTIONS_UPDATED')
        eq(M.owned,previous);check(M:Busy());full=true;T.event('OWNED_AUCTIONS_UPDATED')
        eq(A.suite.selected.auctionID,12);eq(A.suite.selected.total,3500);eq(calls('owned'),2)
        eq(calls('browse'),0);check(not M.pending);eq(A.suite.offset,0)
    end,debug.traceback)
    for _,name in ipairs(names)do AH[name]=old[name]end;check(ok,why)
end)

test('Selling header refresh discovers newly received bags even when the displayed list is empty',function()
    T.reset();T.bag(nil);A.OpenSuite('Selling');A.RefreshSuite();check(A.suite.refreshList.enabled)
    T.setupItem(10940,1,7,1);T.bag({itemID=10940,hyperlink='item:10940',stackCount=20})
    A.suite.sellPrice:SetCopper(12345);A.suite.sellQty:SetText('7')
    check(A.RefreshCurrentList());eq(#M.bags,1);eq(A.suite.sellPrice:GetCopper(),12345)
    local old=AH.SearchForItemKeys
    -- Stop before queries: discovering bags itself must not buy, post, or reset drafts.
    M:Stop('Test');eq(A.suite.sellQty:GetText(),'7');eq(calls('postCommodity'),0);eq(calls('buyItem'),0)
    T.bag(nil);check(A.RefreshCurrentList());eq(#M.bags,0);check(not M:Busy())
    eq(A.listRefreshStatus.text,'Selling: List updated');AH.SearchForItemKeys=old
end)

test('all refresh routes disable during transactions offline and combat without bypassing safety checks',function()
    local f,r,id=live(false);local old=InCombatLockdown
    InCombatLockdown=function()return true end
    A.UpdateListRefreshButton();check(not f.refreshList.enabled);check(not A.RefreshCurrentList())
    InCombatLockdown=old;A.ahOpen=false;A.UpdateListRefreshButton()
    check(not f.refreshList.enabled);check(not A.RefreshCurrentList())
    A.ahOpen=true;M.pending={kind='item',state='waiting',at=GetTime()}
    A.UpdateListRefreshButton();check(not f.refreshList.enabled);check(not A.RefreshCurrentList());M.pending=nil
    eq(calls('search'),1);eq(calls('buyItem'),0)
end)
