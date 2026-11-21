local T=...
local A,M,AH,test,eq,check=T.A,T.M,C_AuctionHouse,T.test,T.eq,T.check
local function calls(name)local n=0;for _,c in ipairs(T.calls())do if c.name==name then n=n+1 end end;return n end
local function shopping(commodity)
    T.reset();T.bag(nil);A.OpenSuite('Shopping')
    local id=commodity and 10940 or 101
    local rows=commodity and {{unitPrice=100,quantity=20},{unitPrice=150,quantity=40}}
        or {T.itemOffer(1,1000,1),T.itemOffer(2,1500,1),T.itemOffer(3,2000,1)}
    local r=T.marketSearch(id,commodity,rows)
    M.rows,M.result,M.view=r.rows,r,'offers';A.RefreshSuite();A.SelectItemRow(r.rows[1])
    A.suite.buyQty:SetText('5');A.suite.maximum:SetText('0.0200')
    return r,id,A.suite
end
local function buyItem(r)
    M:Buy(r.rows[1],1,0);T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',1)
end
local function settle(id,commodity)
    T.tick();T.event(commodity and 'COMMODITY_SEARCH_RESULTS_UPDATED' or 'ITEM_SEARCH_RESULTS_UPDATED',commodity and id or T.key(id))
end

test('item buying refreshes only its listings and retains quantity ceiling and surviving offers',function()
    local r,id,f=shopping(false);local requests=calls('search');buyItem(r)
    eq(#M.rows,2);eq(M.rows[1].auctionID,2);check(not M.pending and M:Busy())
    eq(f.buyQty:GetText(),'5');eq(f.maximum:GetText(),'0.0200')
    -- Even if the native cache still contains the bought ID, it cannot reappear.
    T.scan.listings(id,{T.itemOffer(1,1000,1),T.itemOffer(2,1700,1),T.itemOffer(4,2100,1)},false,true)
    settle(id,false);eq(calls('search'),requests+1);eq(#M.rows,2);eq(M.rows[1].auctionID,2)
    eq(M.rows[1].price,1700);eq(f.selected,M.rows[1]);eq(M.result.serial,M.serial)
    eq(f.buyQty:GetText(),'5');eq(f.maximum:GetText(),'0.0200')
    eq(calls('buyItem'),1);eq(calls('browse'),0);eq(#A.FeatureState().ledger,1)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',1);T.tick(1);eq(calls('search'),requests+1)
end)

test('commodity buying refreshes remaining depth without another purchase or changing the order fields',function()
    local r,id,f=shopping(true);local requests=calls('search')
    M:Buy(r.rows[1],5,100);T.event('COMMODITY_PRICE_UPDATED',100,500)
    T.scan.listings(id,{{unitPrice=100,quantity=15},{unitPrice=150,quantity=40}},true,true)
    T.event('COMMODITY_PURCHASE_SUCCEEDED');check(M:Busy());settle(id,true)
    eq(M.rows[1].available,15);eq(f.selected.price,100);eq(f.buyQty:GetText(),'5')
    eq(f.maximum:GetText(),'0.0200');eq(calls('search'),requests+1)
    eq(calls('startPurchase'),1);eq(calls('confirmPurchase'),1);eq(#A.FeatureState().ledger,1)
end)

test('automatic purchase refresh handles empty stock and failures without clearing its item context or retrying',function()
    for _,empty in ipairs({true,false})do
        local r,id,f=shopping(false);buyItem(r)
        if empty then T.scan.listings(id,{},false,true);settle(id,false)
            eq(#M.rows,0);check(not f.selected);check(M.result and M.result.key.itemID==id)
        else
            T.tick();T.tick(46);check(not M:Busy());eq(#M.rows,2)
            check(M.status:find('Purchase confirmed; listings could not refresh',1,true))
        end
        local count=#T.calls();T.tick(100);eq(#T.calls(),count);eq(calls('buyItem'),1)
    end
end)

test('a late purchase refresh cannot replace another page or selection',function()
    local r,id,f=shopping(false);buyItem(r)
    A.OpenSuite('Home');local tab=f.tab
    T.scan.listings(id,{T.itemOffer(3,2000,1)},false,true);settle(id,false)
    eq(f.tab,tab);check(not f.selected);eq(calls('buyItem'),1)
    check(not M.pending)
end)

test('purchase failures and receipts after the auction house closes never start an automatic search',function()
    local r,id=shopping(false);local before=calls('search')
    M:Buy(r.rows[1],1,0);T.event('UI_ERROR_MESSAGE',1,ERR_ITEM_NOT_FOUND)
    eq(calls('search'),before);eq(#M.rows,3);eq(#A.FeatureState().ledger,0)
    r,id=shopping(false);before=calls('search')
    M:Buy(r.rows[1],1,0);T.event('AUCTION_HOUSE_CLOSED');T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',1)
    T.tick(1);eq(calls('search'),before);check(not M:Busy());eq(calls('buyItem'),1)
end)

local function selling(fn)
    local old=AH.GetAvailablePostCount;local count=20
    AH.GetAvailablePostCount=function()return count end
    T.reset();T.setupItem(10940,1,7,1);T.bag({itemID=10940,hyperlink='item:10940',stackCount=20})
    A.OpenSuite('Selling');local f=A.suite;A.SelectItemRow(M.bags[1])
    A.RememberDepth({key=f.selected.key,seen=time(),commodity=true,rows={}})
    f.sellPrice:SetCopper(1000);f.sellFloor:SetCopper(0);f.sellQty:SetText('7')
    local ok,why=xpcall(function()fn(f,function(n)count=n end)end,debug.traceback)
    AH.GetAvailablePostCount=old;check(ok,why)
end
local function post(f,id)
    f.post.scripts.OnClick();check(M.pending and M.pending.state=='waiting')
    f.review.confirm.scripts.OnClick();T.event('AUCTION_HOUSE_AUCTION_CREATED',id or 901)
end

test('posting partial stacks updates quantity immediately and preserves the selected item and manual price',function()
    selling(function(f,count)
        local row=f.selected;post(f)
        eq(f.selected,row);eq(row.quantity,13);eq(M.bags[1],row)
        eq(f.sellPrice:GetCopper(),1000);eq(f.sellQty:GetText(),'7');check(M.bagsDirty)
        -- The initial native bag event can still precede its new count.
        T.event('BAG_UPDATE_DELAYED');M:RefreshDirtyBags();eq(row.quantity,13)
        count(13);T.event('BAG_UPDATE_DELAYED');M:RefreshDirtyBags()
        eq(row.quantity,13);check(not M.bagsDirty);check(not M.postedBagCaps)
        eq(calls('postCommodity'),1);eq(calls('search'),0)
    end)
end)

test('back-to-back postings before bags settle do not bring posted stock back or double subtract',function()
    selling(function(f,count)
        post(f,901);eq(f.selected.quantity,13)
        post(f,902);eq(f.selected.quantity,6);eq(f.sellQty:GetText(),'6')
        count(6);T.event('BAG_UPDATE_DELAYED');M:RefreshDirtyBags()
        eq(f.selected.quantity,6);check(not M.bagsDirty);eq(calls('postCommodity'),2)
        T.event('AUCTION_HOUSE_AUCTION_CREATED',902);eq(f.selected.quantity,6)
    end)
end)

test('selling trusts already-updated bags and stops bounded settling work without bag events',function()
    selling(function(f,count)
        f.post.scripts.OnClick();f.review.confirm.scripts.OnClick()
        count(13);T.event('AUCTION_HOUSE_AUCTION_CREATED',901)
        eq(f.selected.quantity,13);check(not M.bagsDirty)
    end)
    selling(function(f,count)
        post(f);local reads,original=0,M.ReadBags
        M.ReadBags=function(self,...)reads=reads+1;return original(self,...)end
        local ok,why=pcall(function()
            for _=1,100 do T.advance(.1);M:RefreshDirtyBags()end
            check(reads<=11);check(not M.bagsDirty and not M.postedBagCaps)
            local done=reads;for _=1,100 do T.advance(.1);M:RefreshDirtyBags()end;eq(reads,done)
        end)
        M.ReadBags=original;check(ok,why)
    end)
end)

test('new postings refresh owned auctions once when that page is visible without a full scan',function()
    selling(function(f,count)
        post(f);check(M.ownedDirty);eq(calls('owned'),0)
        M:RefreshDirtyOwned();eq(calls('owned'),1);check(not M:Busy());T.event('OWNED_AUCTIONS_UPDATED')
        M:RefreshDirtyOwned();eq(calls('owned'),1)
        A.OpenSuite('My Auctions');M:RefreshDirtyOwned();check(M:Busy());check(not M.ownedDirty)
        T.tick(1);eq(calls('owned'),2);T.event('OWNED_AUCTIONS_UPDATED')
        M:RefreshDirtyOwned();T.tick(1);eq(calls('owned'),2);eq(calls('browse'),0)
    end)
end)

test('confirmed item purchases hide exact DE auctions without modifying saved scans or explicit archives',function()
    local r,id=shopping(false)
    local offer={auctionID=1,key=T.key(id),quantity=1,item=T.armor(),buyout=1000}
    A.offers={offer};A.rows={{auctionID=1,key=T.key(id)},{auctionID=2,key=T.key(id)}}
    local snapshot={};A.snapshot=snapshot
    buyItem(r)
    eq(#A.rows,1);eq(#A.offers,1);eq(A.offers[1],offer)
    check(not A.RefreshedDEOffer(offer,snapshot));eq(A.RefreshedDEOffer(offer,{explicitArchive=true}),offer)
    local scope=M.scope;M.scope='Another character';eq(A.RefreshedDEOffer(offer,snapshot),offer);M.scope=scope
end)

test('a normal purchase cannot steal a crafting material orders next-item query',function()
    T.reset()
    local context={plan={}}
    local p={kind='commodity',key=T.key(10940),quantity=5,craftOrder=context}
    A.UpdatePurchaseLists(p)
    eq(#T.calls(),0);check(not M:Busy());check(not M.pending)
end)

test('posting completion after closing AH retains dirty lists without querying closed APIs',function()
    selling(function(f,count)
        f.post.scripts.OnClick();f.review.confirm.scripts.OnClick();T.event('AUCTION_HOUSE_CLOSED')
        local before=#T.calls();T.event('AUCTION_HOUSE_AUCTION_CREATED',901)
        check(M.ownedDirty and M.bagsDirty);eq(#T.calls(),before);check(not M.pending)
    end)
end)

test('later purchase refreshes cannot bring back an earlier confirmed item auction',function()
    local r,id,f=shopping(false);buyItem(r)
    T.scan.listings(id,{T.itemOffer(1,1000,1),T.itemOffer(2,1500,1),T.itemOffer(3,2000,1)},false,true)
    settle(id,false);eq(f.selected.auctionID,2)
    M:Buy(f.selected,1,0);T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',2)
    settle(id,false);eq(#M.rows,1);eq(M.rows[1].auctionID,3);eq(calls('buyItem'),2)
end)
