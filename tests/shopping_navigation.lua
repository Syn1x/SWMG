local T=...
local A,M,AH,test,eq,check=T.A,T.M,C_AuctionHouse,T.test,T.eq,T.check
local function calls(name)local n=0;for _,c in ipairs(T.calls())do if c.name==name then n=n+1 end end;return n end
local function view(commodity,itemClass)
    T.reset();T.bag(nil);M.history={};A.db.history[M.scope]=M.history;M.listName='Default'
    local id=commodity and 10940 or 101;T.setupItem(id,commodity and 1 or 2,commodity and 7 or itemClass or 4,10)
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

local function scrollOffer(auctionID,price,stock,own)
    local row=T.itemOffer(auctionID,price,stock,own)
    row.totalNumberOfOwners=1
    row.owners={own and 'player' or 'seller'}
    return row
end

local function gearOffer(auctionID,price,seller)
    local offer=T.itemOffer(auctionID,price,1,seller=='player')
    offer.owners={seller};offer.totalNumberOfOwners=1
    return offer
end

test('six weapons at mixed and matching buyouts show all sellers and buy only the selected auction',function()
    local f,id=view(false,2)
    T.scan.item(id).name='Sageblade'
    T.scan.listings(id,{gearOffer(51,30000,'Aly'),gearOffer(52,20000,'Bob'),
        gearOffer(53,25000,'Cal'),gearOffer(54,20000,'Deb'),gearOffer(55,25000,'Ed'),
        gearOffer(56,30000,'Flo'),gearOffer(52,20000,'Bob')},false,true)
    click(f);settle(id,false)
    eq(#f.data,6);eq(M.result.listingUnits,6)
    eq(T.plain(f.headers[3]:GetText()),'Buyout');eq(T.plain(f.headers[4]:GetText()),'Seller')
    local target
    for i,row in ipairs(f.data) do
        check(not row.stacks);eq(row.quantity,1)
        eq(T.plain(f.rows[i].cells[4]:GetText()),row.seller)
        eq(T.plain(f.rows[i].cells[3]:GetText()),A.PlainMoney(row.price))
        if i>1 then check(f.data[i-1].price<=row.price) end
        if row.seller=='Deb' then target=i end
    end
    f.buyQty:SetText('6');click(f,target)
    eq(f.selected.auctionID,54);eq(f.buyQty:GetText(),'1');eq(f.maximum:GetCopper(),20000)
    eq(calls('search'),1);eq(calls('buyItem'),0)
    f.headerButtons[4].scripts.OnClick()
    eq(f.data[1].seller,'Aly');eq(f.selected.auctionID,54)
    f.buy.scripts.OnClick();eq(M.pending.row.auctionID,54);eq(M.pending.total,20000);eq(calls('buyItem'),1)
end)

test('same-price equipment from one server group displays six copies and uses only the live offer',function()
    local f,id=view(false)
    local group=gearOffer(91,15000,'Aly')
    group.quantity=6;group.totalNumberOfOwners=6
    group.owners={'Aly','Bob','Cal','Deb','Ed','Flo'}
    T.scan.listings(id,{group},false,true)
    click(f);settle(id,false)
    eq(#M.rows,1);eq(#f.data,6);eq(M.rows[1].listedQuantity,6)
    for i,row in ipairs(f.data) do
        eq(row.seller,group.owners[i]);eq(row.gearOffer,M.rows[1]);eq(row.auctionID,nil)
        eq(row.gearStatus,'Grouped');eq(row.price,15000)
        eq(T.plain(f.rows[i].cells[2]:GetText()),'1')
    end
    click(f,5);check(f.buy.enabled);eq(f.buy:GetText(),'Buy at price');check(f.detail:GetText():find('WoW chooses the seller',1,true))
    check(not A.SameRow(f.data[1],f.data[5]));eq(M.result.stackPrice,nil)
    f.buy.scripts.OnClick();eq(calls('buyItem'),1);eq(M.pending.row.auctionID,91);eq(M.pending.total,15000)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',91)
    T.scan.listings(id,{gearOffer(92,15000,'Aly')},false,true);settle(id,false)
    eq(#f.data,1);eq(f.data[1].auctionID,92);eq(calls('buyItem'),1)
    check(M:BackToShopping());eq(M.view,'catalogue')
end)

test('gear refresh drops vanished selections and does not assign an unavailable seller or auction ID',function()
    local f,id=view(false,2)
    local group=gearOffer(0,19000,'Ben');group.quantity=2;group.totalNumberOfOwners=2
    T.scan.listings(id,{gearOffer(94,15000,'player'),gearOffer(95,15000,'Eve'),group},false,true)
    click(f);settle(id,false)
    eq(#f.data,4);eq(f.data[1].seller,'You');click(f,1);check(not f.buy.enabled)
    eq(f.data[4].seller,'Unknown');click(f,4);check(not f.buy.enabled)
    click(f,2);local stale=f.selected;check(f.buy.enabled)
    T.scan.listings(id,{gearOffer(96,15000,'Cal')},false,true)
    f.refreshList.scripts.OnClick();settle(id,false)
    eq(#f.data,1);eq(f.selected,nil);check(not f.buy.enabled)
    M:BuyShoppingSelection(stale,1,15000)
    eq(calls('buyItem'),0);check(not M.pending)
end)

test('clicking a Shopping listing fills Max / unit from Each and leaves the cap editable',function()
    local f,id=view(false,0)
    T.scan.listings(id,{scrollOffer(901,13900,6),scrollOffer(902,13999,36)},false,true)
    click(f);settle(id,false);f.buyQty:SetText('1');click(f)
    eq(f.maximum:Signature(),'1/39/0');eq(f.buyQty:GetText(),'1')
    f.maximum:SetCopper(12000);A.RefreshSuite();eq(f.maximum:GetCopper(),12000)
    click(f,2);eq(f.maximum:Signature(),'1/39/99')
    f.maximum:SetCopper(13000);click(f,2);eq(f.maximum:GetCopper(),13999)
    eq(calls('search'),1);eq(calls('buyItem'),0)
end)

test('clicking a combined commodity tier uses the unit price regardless of buy quantity',function()
    local f,id=view(true)
    T.scan.listings(id,{{unitPrice=125,quantity=7},{unitPrice=125,quantity=5}},true,true)
    click(f);settle(id,true);f.buyQty:SetText('4');click(f)
    eq(f.selected.quantity,12);eq(f.maximum:GetCopper(),125);eq(f.buyQty:GetText(),'4')
    eq(calls('startPurchase'),0)
end)

test('All at price sorts the displayed totals and reuses the sorted price levels until a fresh result arrives',function()
    local f,id=view(false,0)
    T.scan.listings(id,{scrollOffer(901,599,30),scrollOffer(902,650,2)},false,true)
    click(f);settle(id,false);A.ToggleTableSort('Shopping','total')
    eq(f.data[1].auctionID,902);eq(T.plain(f.rows[1].cells[4]:GetText()),T.plain(A.Money(1300)))
    local sorted=f.data;A.RefreshSuite();eq(f.data,sorted)
    A.ToggleTableSort('Shopping','total',A.FeatureState().sorts.Shopping);eq(f.data[1].auctionID,901)
    T.scan.listings(id,{scrollOffer(901,599,1),scrollOffer(902,650,2)},false,true)
    f.refreshList.scripts.OnClick();settle(id,false);eq(f.data[1].auctionID,902)
    check(M:BackToShopping());A.ahOpen=false;click(f);A.RefreshSuite()
    A.FeatureState().sorts.Shopping={field='total',descending=false};A.RefreshSuite()
    check(M.result.savedOnly);eq(f.data[1].price,599);eq(f.data[1].quantity,1)
    A.ahOpen=true
end)

test('a missing commodity row fails the live lookup without reading an item auction or erasing the prior quote',function()
    local f,id=view(true);local key=T.key(id)
    M:Remember(key,'Dust',120,10)
    local oldItem,oldCommodity=AH.GetItemSearchResultInfo,AH.GetCommoditySearchResultInfo
    local wrong=0
    AH.GetCommoditySearchResultInfo=function()return nil end
    AH.GetItemSearchResultInfo=function()wrong=wrong+1;return {quantity=20,unitPrice=1} end
    local ok,err=pcall(function()click(f);settle(id,true)end)
    AH.GetItemSearchResultInfo,AH.GetCommoditySearchResultInfo=oldItem,oldCommodity
    check(ok,err);eq(wrong,0);check(not M:Busy());eq(M.history[A.Key(key)].price,120)
end)

test('live searches retry a premature empty response once and only a populated empty result clears the saved price',function()
    local old=AH.HasSearchResults
    local ok,err=pcall(function()
        for _,loaded in ipairs({false,true}) do
            local f,id=view(false);local key=T.key(id)
            M:Remember(key,'Scroll',599,30)
            T.scan.listings(id,{},false,true);AH.HasSearchResults=function()return false end
            click(f);settle(id,false);eq(M.history[A.Key(key)].price,599);eq(calls('search'),1)
            T.tick(.5);eq(calls('search'),1);T.tick(2);eq(calls('search'),2)
            AH.HasSearchResults=function()return loaded end
            T.event('ITEM_SEARCH_RESULTS_UPDATED',key)
            check(not M:Busy());eq(calls('search'),2)
            if loaded then eq(M.history[A.Key(key)].quantity,0);eq(M.history[A.Key(key)].price,nil)
            else eq(M.history[A.Key(key)].price,599) end
        end
    end)
    AH.HasSearchResults=old;check(ok,err)
end)

test('Shopping distinguishes scroll supply from buyout and counts only confirmed individuals toward the requested quantity',function()
    local f,id=view(false,0)
    T.scan.listings(id,{scrollOffer(901,599,30),scrollOffer(902,650,2)},false,true)
    click(f);settle(id,false)
    eq(f.data[1].quantity,1);eq(f.data[1].listedQuantity,30)
    eq(T.plain(f.headers[3]:GetText()),'Each');eq(T.plain(f.headers[4]:GetText()),'All at price')
    eq(T.plain(f.rows[1].cells[3]:GetText()),T.plain(A.Money(599)))
    eq(T.plain(f.rows[1].cells[4]:GetText()),T.plain(A.Money(17970)))
    local saved=M:SavedListingResult({key=T.key(id)})
    check(saved.individualListings);eq(saved.rows[1].quantity,30);eq(saved.rows[1].price,599)
    click(f);f.buyQty:SetText('3');f.maximum:SetText('0');f.buy.scripts.OnClick()
    eq(M.pending.row.auctionID,901);eq(M.pending.total,599);eq(calls('buyItem'),1)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',999)
    eq(M.pending.shoppingOrder.remaining,3);eq(#A.FeatureState().ledger,0)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',901)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',901)
    eq(f.buyQty:GetText(),'2')
    T.scan.listings(id,{scrollOffer(901,599,30),scrollOffer(903,599,29)},false,true)
    settle(id,false)
    eq(f.selected.auctionID,903);eq(f.buy:GetText(),'Buy next (2 left)');eq(calls('buyItem'),1)
    f.buy.scripts.OnClick();T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',903)
    T.scan.listings(id,{scrollOffer(904,580,2)},false,true);settle(id,false)
    eq(f.selected.auctionID,904);eq(f.buyQty:GetText(),'1');eq(calls('buyItem'),2)
    f.buy.scripts.OnClick();T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',904)
    T.scan.listings(id,{scrollOffer(905,580,1)},false,true);settle(id,false)
    eq(calls('buyItem'),3);eq(f.selected,nil);check(not f.buy.enabled)
    eq(M.result.shoppingMessage,'Bought 3 of 3.')
    local cost=0
    for _,entry in ipairs(A.FeatureState().ledger) do eq(entry.quantity,1);cost=cost-entry.cash end
    eq(cost,599+599+580)
end)

test('individual order skips own stock, respects the first price and cannot buy a larger stack or a dearer auction',function()
    local f,id=view(false,0)
    T.scan.listings(id,{scrollOffer(201,400,3,true),scrollOffer(202,400,4)},false,true)
    click(f);settle(id,false);click(f)
    eq(f.selected.listedQuantity,7);eq(f.selected.nextAuction.auctionID,202)
    f.buyQty:SetText('5');f.maximum:SetText('0.0399');f.buy.scripts.OnClick()
    eq(calls('buyItem'),0)
    f.maximum:SetText('0');f.buy.scripts.OnClick();eq(M.pending.row.auctionID,202)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',202)
    T.scan.listings(id,{scrollOffer(201,400,3,true),scrollOffer(202,400,4),
        T.itemOffer(203,700,2),scrollOffer(204,401,1)},false,true);settle(id,false)
    eq(calls('buyItem'),1);check(not f.selected and not f.buy.enabled)
    check(M.result.shoppingMessage:find('Bought 1 of 5.',1,true))
end)

test('stopping an individual order in flight still records its one receipt and disables continuation',function()
    local f,id=view(false,0);T.scan.listings(id,{scrollOffer(211,400,7)},false,true)
    click(f);settle(id,false);click(f);f.buyQty:SetText('5');f.maximum:SetText('0');f.buy.scripts.OnClick()
    f.stop.scripts.OnClick();check(M.pending);T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',211)
    T.scan.listings(id,{scrollOffer(212,400,6)},false,true);settle(id,false)
    eq(M.result.shoppingMessage,'Stopped. Bought 1 of 5.');eq(M.result.shoppingOrder,nil)
    eq(f.selected,nil);check(not f.buy.enabled);eq(#A.FeatureState().ledger,1);eq(calls('buyItem'),1)
end)

test('mixed auction formats retain exact stack selection when individually grouped rows share the same price',function()
    local f,id=view(false,0)
    T.scan.listings(id,{scrollOffer(211,400,7),scrollOffer(212,400,3),T.itemOffer(213,1200,3)},false,true)
    click(f);settle(id,false);check(not M.result.individualListings)
    eq(#f.data,1);eq(#f.data[1].stacks,3);click(f)
    local index;for i,row in ipairs(f.data) do if row.auctionID==213 then index=i end end
    click(f,index);eq(f.buyQty:GetText(),'3');eq(f.selected.total,1200);eq(calls('buyItem'),0)
end)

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

test('offline clicks open the saved item page and combat and modified clicks issue no queries',function()
    local f,id=view(false);A.ahOpen=false;click(f)
    eq(M.result.key.itemID,id);eq(M.view,'offers');check(M.result.savedOnly);eq(f.selected,nil)
    check(f.shoppingBack:IsShown());check(not f.buy:IsShown());eq(#T.calls(),0)
    check(M:BackToShopping());eq(M.view,'catalogue');eq(f.selected.key.itemID,id)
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

test('offline tiers include own stock, retain old buyable-only books and never infer units from catalogue totals',function()
    local f,id=view(true);local k=T.key(id);A.ahOpen=false
    A.RememberDepth({key=k,commodity=true,seen=time(),rows={
        {price=100,quantity=7,available=5,own=true},{price=100,quantity=3,available=3},
        {price=150,quantity=4,available=0,own=true}}})
    click(f);eq(M.view,'offers');eq(#f.data,2);eq(f.data[1].price,100);eq(f.data[1].quantity,10)
    eq(f.data[1].available,8);eq(f.data[2].quantity,4);eq(f.data[2].available,0)
    eq(T.plain(f.headers[2]:GetText()),'Listed units');click(f,1);eq(f.selected.price,100)
    local cached=f.selected;A.ahOpen=true;M:Buy(cached,1,0);check(not M.pending);eq(#T.calls(),0)
    A.ahOpen=false;check(M:BackToShopping())
    A.FeatureState().depth[A.Key(k)].ownLevels=nil
    click(f);eq(#f.data,1);eq(f.data[1].quantity,8);eq(T.plain(f.headers[2]:GetText()),'Buyable units')
    check(M:BackToShopping());A.FeatureState().depth[A.Key(k)]=nil
    click(f);eq(#f.data,0);check(f.empty:GetText():find('No saved price levels',1,true));check(not f.buy.enabled)
    check(f.itemPane.shoppingCard:IsShown());eq(#T.calls(),0);A.ahOpen=true
end)

test('offline Shopping shows the newest compatible character snapshot with unknown current ownership',function()
    local f,id=view(true);local k=T.key(id);local token=A.Key(k);A.ahOpen=false
    local alt=M.scope:gsub('[^/]+$','Player-Alt')
    local function book(stamp,price)
        return {at=stamp,commodity=true,levels={{price=price,quantity=8}},ownLevels={{price=price,quantity=2}}}
    end
    local stamp=time()-5
    A.FeatureState().depth[token]=book(stamp-1,75)
    local other={interface=select(4,GetBuildInfo()),characterName='Alt',depth={[token]=book(stamp,50)}}
    A.db.features[alt]=other
    A.db.features['2/Other/Horde/Player-X']={interface=other.interface,depth={[token]=book(time(),1)}}
    click(f);eq(M.result.sourceCharacter,'Alt');eq(M.result.seen,stamp);eq(f.data[1].price,50)
    eq(f.data[1].quantity,10);eq(f.data[1].available,nil);check(not f.buy.enabled)
    eq(T.plain(f.headers[2]:GetText()),'Recorded units');eq(#T.calls(),0)
    A.FeatureState().depth[token].at=stamp
    eq(M:SavedListingResult({key=k}).sourceCharacter,nil)
    other.depth[token]=book(stamp+1,80);other.interface=999
    eq(M:SavedListingResult({key=k}).rows[1].price,75)
    other.interface=select(4,GetBuildInfo());other.depth[token].at=time()+1
    eq(M:SavedListingResult({key=k}).rows[1].price,75)
    A.ahOpen=true
end)

test('equal unit-price stacks open a read-only tier first and Back restores each level',function()
    local f,id=view(false)
    T.scan.listings(id,{T.itemOffer(901,600,3),T.itemOffer(902,200,1),T.itemOffer(903,300,1)},false,true)
    click(f);settle(id,false);eq(#M.rows,3);eq(#f.data,2)
    local group=f.data[1];eq(group.quantity,4);eq(group.price,200);eq(#group.stacks,2)
    M:Buy(group,1,0);check(not M.pending);eq(calls('buyItem'),0)
    click(f,1);eq(#f.data,2);eq(f.selected,nil);check(not f.buy.enabled);eq(M.result.stackPrice,200)
    click(f,2);check(f.selected.auctionID==901 or f.selected.auctionID==902)
    eq(f.selected.total,f.selected.quantity*200);check(f.buy.enabled)
    check(M:BackToShopping());eq(M.result.stackPrice,nil);eq(#f.data,2);eq(f.selected,nil)
    check(M:BackToShopping());eq(M.view,'catalogue');eq(calls('search'),1);eq(calls('buyItem'),0)
end)

test('unit asks show whole coins while exact unit prices still select the correct stack',function()
    local f,id=view(false)
    T.scan.listings(id,{T.itemOffer(901,1000,3),T.itemOffer(902,2000,6),T.itemOffer(903,1667,5)},false,true)
    click(f);settle(id,false);eq(#f.data,2)
    eq(f.data[1].price,1000/3);eq(f.data[2].price,1667/5)
    for i=1,2 do eq(T.plain(f.rows[i].cells[3]:GetText()),'3s 33c') end
    click(f,1);eq(M.result.stackPrice,1000/3)
    eq(f.maximum:GetCopper(),334)
    check(T.plain(f.shoppingItem:GetText()):find('Stacks at 3s 33c',1,true))
    click(f,1);eq(f.selected.total,f.selected.auctionID==901 and 1000 or 2000)
    eq(f.maximum:GetCopper(),334)
    eq(T.plain(A.UnitAskText(9999.5)),'1g 00s 00c')
    eq(T.plain(A.UnitAskText(1/3)),'<1c');eq(A.UnitAskText(nil),'--')
end)

test('cached tiers are replaced by the finished live response and cannot be bought while waiting',function()
    local f,id=view(true)
    A.RememberDepth({key=T.key(id),commodity=true,seen=time()-300,rows={{price=50,quantity=7,available=7}}})
    click(f);check(M.result.savedOnly);eq(f.data[1].quantity,7);check(not f.buy.enabled)
    check(not f.rows[1].sellerToggle or not f.rows[1].sellerToggle:IsShown())
    settle(id,true);check(not M.result.savedOnly);eq(#f.data,2);eq(f.data[1].price,100);eq(f.data[2].quantity,10)
    eq(f.selected,nil);eq(calls('search'),1);eq(calls('startPurchase'),0)
end)

test('duplicate commodity rows combine listed and buyable quantities and preserve explicit purchase',function()
    local f,id=view(true)
    T.scan.listings(id,{{unitPrice=120,quantity=3},{unitPrice=100,quantity=4,numOwnerItems=2,containsOwnerItem=true},
        {unitPrice=100,quantity=6}},true,true)
    click(f);settle(id,true);eq(#f.data,2)
    local level=f.data[1];eq(level.price,100);eq(level.quantity,10);eq(level.available,8)
    click(f,1);check(f.buy.enabled);eq(calls('startPurchase'),0);eq(calls('search'),1)
    f.buyQty:SetText('3');f.buy.scripts.OnClick()
    eq(calls('startPurchase'),1);eq(M.pending.quantity,3);eq(M.pending.limit,100)
end)

test('expired price levels and other variants never stand in for the selected item',function()
    local f,id=view(false);local key=T.key(id);local variant=T.key(id);variant.itemSuffix=9
    A.RememberDepth({key=key,seen=time()-A.HISTORY_SECONDS-1,rows={{price=80,quantity=2,available=2}}})
    A.RememberDepth({key=variant,seen=time(),rows={{price=90,quantity=3,available=3}}})
    A.ahOpen=false;click(f);eq(#f.data,0);check(not M.result.seen)
    check(M:BackToShopping());A.RememberDepth({key=key,seen=time(),rows={}})
    click(f);eq(#f.data,0);eq(M.result.seen,time());check(f.empty:GetText():find('No buyouts in the last listing check',1,true))
    check(M:BackToShopping());eq(#T.calls(),0);A.ahOpen=true
end)

local function expand(f,index)
    local toggle=f.rows[index].sellerToggle
    check(toggle and toggle:IsShown(),'seller toggle missing')
    toggle.scripts.OnClick(toggle)
end

test('seller drilldown groups one price, isolates own units and leaves a commodity buy unchanged',function()
    local f,id=view(true)
    T.scan.listings(id,{
        {unitPrice=135,quantity=20,owners={'Aly'}},
        {unitPrice=100,quantity=3,owners={'Aly'},auctionID=202},
        {unitPrice=100,quantity=3,owners={'Aly'},auctionID=202},
        {unitPrice=100,quantity=7,owners={'Aly'}},
        {unitPrice=100,quantity=6,owners={'player','Ben'},numOwnerItems=2,totalNumberOfOwners=2,containsOwnerItem=true}
    },true,true)
    click(f);settle(id,true)
    local tier=f.data[1]
    eq(#M.rows,4);eq(tier.quantity,16);eq(tier.available,14)
    click(f);f.buyQty:SetText('5')
    expand(f,1)
    eq(#f.data,2);eq(f.displayCount,5);check(f.rows[1].sellerToggle.up:IsShown())
    eq(f.rows[2].data,nil);eq(T.plain(f.rows[2].cells[1]:GetText()),'Aly')
    eq(f.rows[2].cells[2]:GetText(),'10');eq(f.rows[2].cells[5]:GetText(),'2 listings')
    eq(T.plain(f.rows[2].cells[4]:GetText()),A.PlainMoney(1000))
    local saved,tip,lines=GameTooltip,T.widget(),{}
    tip.AddLine=function(_,text)lines[#lines+1]=text end
    GameTooltip=tip
    f.rows[2].scripts.OnEnter(f.rows[2]);f.rows[2].scripts.OnLeave(f.rows[2]);GameTooltip=saved
    eq(lines[1],'Aly');check(lines[3]:find('3 + 7',1,true) or lines[3]:find('7 + 3',1,true))
    eq(f.rows[3].sellerDetail.name,'Ben');eq(f.rows[3].sellerDetail.quantity,4)
    eq(f.rows[4].sellerDetail.name,'You');eq(f.rows[4].sellerDetail.quantity,2)
    eq(f.rows[5].data.price,135)
    click(f,2);eq(f.selected,tier);eq(f.maximum:GetCopper(),100);eq(f.buyQty:GetText(),'5')
    expand(f,5);eq(f.displayCount,3);eq(f.rows[3].sellerDetail.quantity,20)
    expand(f,2);eq(f.displayCount,2);eq(f.rows[3].sellerDetail,nil)
    eq(f.selected,tier);eq(calls('search'),1);eq(calls('startPurchase'),0)
    expand(f,1);f.buy.scripts.OnClick()
    eq(calls('startPurchase'),1);eq(M.pending.quantity,5);eq(M.pending.limit,100)
end)

test('shared seller totals never invent a split, and refreshing discards the old names',function()
    local f,id=view(true)
    T.scan.listings(id,{{unitPrice=100,quantity=40,owners={'Cal','Ben'},totalNumberOfOwners=3},
        {unitPrice=100,quantity=6},{unitPrice=100,quantity=2,owners={'Deb','Eve'},totalNumberOfOwners=2}},true,true)
    click(f);settle(id,true);expand(f,1)
    eq(f.selected,nil);check(not f.buy.enabled)
    eq(f.rows[2].sellerDetail.name,'Ben, Cal +1 more');eq(f.rows[2].sellerDetail.quantity,40)
    eq(f.rows[2].cells[5]:GetText(),'Shared');eq(f.rows[3].sellerDetail.name,'Seller unavailable')
    eq(f.rows[4].sellerDetail.name,'Deb');eq(f.rows[5].sellerDetail.name,'Eve')
    local fresh=M:ReadListingBook(T.key(id),true,'Test item',1,nil,{{unitPrice=100,quantity=7,owners={'New'}}})
    check(A.ReplaceShoppingListings(M.result,fresh,true));A.RefreshSuite()
    eq(f.displayCount,1);eq(f.rows[2].sellerDetail,nil)
    expand(f,1);eq(f.rows[2].sellerDetail.name,'New')
    check(M:BackToShopping());check(not f.rows[1].sellerToggle:IsShown());eq(f.rows[2].sellerDetail,nil)
end)

test('long seller groups scroll and sort with the price, not with unrelated lots',function()
    local f,id=view(true)
    local records={{unitPrice=500,quantity=1,owners={'Other'}}}
    for i=1,40 do records[#records+1]={unitPrice=100,quantity=i,owners={'Seller'..i}} end
    T.scan.listings(id,records,true,true);click(f);settle(id,true);expand(f,1)
    eq(f.displayCount,42);eq(f.rows[2].sellerDetail.quantity,40)
    f.tablePanel.scripts.OnMouseWheel(f.tablePanel,-100)
    eq(f.offset,42-A.SuitePageSize(f));eq(f.rows[A.SuitePageSize(f)].data.price,500)
    f.tablePanel.scripts.OnMouseWheel(f.tablePanel,100)
    f.headerButtons[3].scripts.OnClick()
    eq(f.rows[1].data.price,500);eq(f.rows[2].data.price,100);eq(f.rows[3].sellerDetail.quantity,40)
    expand(f,2);eq(f.displayCount,2);check(not f.nextPage:IsShown())
end)

test('seller rows use listed units for pooled items and preserve exact-stack selection',function()
    local f,id=view(false,0)
    T.scan.listings(id,{scrollOffer(45,100,6),scrollOffer(46,100,7)},false,true)
    click(f);settle(id,false);expand(f,1)
    eq(f.rows[2].sellerDetail.quantity,13);eq(f.rows[2].sellerDetail.name,'seller')
    f,id=view(false)
    local lot=T.itemOffer(781,600,3);lot.owners={'Ben'}
    T.scan.listings(id,{lot,T.itemOffer(782,200,1)},false,true)
    click(f);settle(id,false);expand(f,1);eq(f.rows[2].sellerDetail.quantity,3)
    click(f);eq(M.result.stackPrice,200);eq(f.displayCount,2);check(not f.rows[1].sellerToggle:IsShown())
    click(f,2);check(f.selected.auctionID==781 or f.selected.auctionID==782)
    check(M:BackToShopping());eq(f.rows[2].sellerDetail.name,'Ben')
end)
