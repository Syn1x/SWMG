local T = ...
local A,M,test,check,eq = T.A,T.M,T.test,T.check,T.eq
local function selling(commodity)
    T.reset()
    local id = commodity and 10940 or 101
    T.setupItem(id,commodity and 1 or 2,commodity and 7 or 4,10)
    T.bag({itemID=id,hyperlink='item:'..id})
    A.OpenSuite('Selling')
    A.suite.sellUndercut:SetCopper(10)
    A.SelectItemRow(M.bags[1])
    return A.suite,M.bags[1],id
end
local function quote(row,lowest)
    M.sellResult={key=row.key,competitor=lowest,seen=time(),serial=M.serial,rows={}}
end
local function checkedEmpty(row)
    A.RememberDepth({key=row.key,seen=time(),commodity=row.commodity,rows={}})
end
local function calls(name)
    local n=0;for _,c in ipairs(T.calls())do if c.name==name then n=n+1 end end;return n
end
local function last(name)
    local all=T.calls();for i=#all,1,-1 do if all[i].name==name then return all[i] end end
end

test('one click undercut submits before opening a review or changing the price draft',function()
    for _,commodity in ipairs({false,true})do
        local f,row=selling(commodity);A.HideReview();quote(row,3000);f.sellPrice:SetCopper(1234)
        local action=commodity and 'PostCommodity' or 'PostItem';local old=C_AuctionHouse[action];local sent=0
        C_AuctionHouse[action]=function(...)
            check(not f.review:IsShown() and not f.reviewShade:IsShown(),'Review covered the clicked undercut button')
            eq(f.sellPrice:GetCopper(),1234,'Price draft changed before submission')
            sent=sent+1;return old(...)
        end
        local ok,err=pcall(f.undercutPost.scripts.OnClick);C_AuctionHouse[action]=old;check(ok,err)
        eq(sent,1);eq(M.pending.state,'waiting');eq(f.sellPrice:GetCopper(),2990)
        check(not f.review:IsShown());M:ClearTrade()
    end
end)
test('selling coin fields preserve exact copper and reject invalid denominations',function()
    local f = selling()
    checkedEmpty(f.selected)
    local fields=f.sellPrice.fields
    fields[1]:SetText('12');fields[2]:SetText('34');fields[3]:SetText('56')
    eq(f.sellPrice:GetCopper(),123456)
    f.post.scripts.OnClick();eq(M.pending.price,123456);eq(M.pending.state,'waiting');eq(calls('postItem'),1)
    M:ClearTrade()
    for _,invalid in ipairs({'-1','1.5','abc','100'})do
        fields[2]:SetText(invalid);f.post.scripts.OnClick();check(not M.pending);check(not f.sellPrice:GetCopper())
    end
    f.sellPrice:SetCopper(99);eq(fields[1]:GetText(),'0');eq(fields[2]:GetText(),'0');eq(fields[3]:GetText(),'99')
    fields[1]:SetText('');fields[2]:SetText('');eq(f.sellPrice:GetCopper(),99)
    f.sellPrice:SetCopper(nil);f.post.scripts.OnClick();check(not M.pending)
end)
test('undercut posts selected gear at ten copper below fresh competitors only once',function()
    local f,row=selling();quote(row,38898);f.durationIndex=3
    f.undercutPost.scripts.OnClick()
    eq(M.pending.price,38888);eq(M.pending.quantity,1);eq(M.pending.duration,3);eq(M.pending.state,'waiting')
    eq(f.sellPrice:GetCopper(),38888);eq(calls('postItem'),1)
    local sent=last('postItem');eq(sent.args[1],row.location);eq(sent.args[4],nil);eq(sent.args[5],38888)
    f.undercutPost.scripts.OnClick();eq(calls('postItem'),1)
    eq(#A.features.ledger,0)
    T.event('AUCTION_HOUSE_AUCTION_CREATED',901);eq(#A.features.ledger,1);check(not M.pending)
end)
test('manual gear posts use the exact entered buyout even at one copper',function()
    local f,row=selling(false);checkedEmpty(row)
    f.sellPrice:SetCopper(1);f.post.scripts.OnClick()
    local sent=last('postItem');eq(calls('postItem'),1);eq(sent.args[1],row.location)
    eq(sent.args[3],1);eq(sent.args[4],nil);eq(sent.args[5],1)
    eq(#A.features.ledger,0)
    T.event('AUCTION_HOUSE_AUCTION_CREATED',904);eq(#A.features.ledger,1);check(not M.pending)
end)

test('undercut posts the chosen commodity quantity with integer unit price',function()
    local f,row=selling(true);quote(row,1234);f.sellQty:SetText('7');f.durationIndex=1
    f.undercutPost.scripts.OnClick();eq(calls('postCommodity'),1);eq(calls('postItem'),0)
    local sent=last('postCommodity');eq(sent.args[2],1);eq(sent.args[3],7);eq(sent.args[4],1224)
    eq(M.pending.price,1224)
end)
test('undercut performs one targeted check and never posts from the search callback',function()
    local f,row,id=selling()
    T.scan.listings(id,{T.itemOffer(5,100,1,true),T.itemOffer(6,2500,1),T.itemOffer(7,3000,1)},false,true)
    f.undercutPost.scripts.OnClick();check(M:Busy());check(not M.pending)
    T.tick();T.event('ITEM_SEARCH_RESULTS_UPDATED',row.key)
    check(not M:Busy());check(not M.pending);eq(calls('postItem'),0);eq(M.sellResult.competitor,2500)
    eq(f.undercutPost:GetText(),'Undercut & post')
    f.undercutPost.scripts.OnClick();eq(M.pending.price,2490);eq(calls('postItem'),1)
end)
test('stale mismatched or invalidated competitor checks cannot send a posting',function()
    for _,kind in ipairs({'age','variant','serial','future'})do
        local f,row=selling();quote(row,3000)
        if kind=='age'then M.sellResult.seen=time()-31
        elseif kind=='variant'then M.sellResult.key=T.key(102)
        elseif kind=='serial'then M.serial=M.serial+1
        else M.sellResult.seen=time()+1 end
        f.undercutPost.scripts.OnClick();check(M:Busy());check(not M.pending);eq(calls('postItem'),0);M:Stop()
    end
end)
test('undercut respects edited floors and cannot create a zero price or invent a competitor',function()
    local f,row=selling();quote(row,2000)
    f.sellFloor:SetCopper(2000);f.undercutPost.scripts.OnClick();check(not M.pending);eq(calls('postItem'),0)
    f.sellFloor:SetCopper(0)
    for _,price in ipairs({1,0.5,1.9,10,10.9})do quote(row,price);f.undercutPost.scripts.OnClick();check(not M.pending) end
    quote(row,nil);f.undercutPost.scripts.OnClick();check(not M.pending);check(not M:Busy())
    quote(row,11);f.undercutPost.scripts.OnClick();eq(M.pending.price,1)
end)
test('undercut validates bag protection availability groups and auction house state',function()
    for _,kind in ipairs({'moved','locked','protected','quantity','group','closed','busy'})do
        local f,row=selling();quote(row,3000)
        local old=A.Profession.ValidateGroup
        if kind=='moved'then T.bag({itemID=102,hyperlink='item:102'})
        elseif kind=='locked'then T.bag({itemID=101,hyperlink='item:101',isLocked=true})
        elseif kind=='protected'then A.SetProtected(row.key,true)
        elseif kind=='quantity'then f.sellQty:SetText('2')
        elseif kind=='group'then A.Profession.ValidateGroup=function()return false,'Group limit'end
        elseif kind=='closed'then A.ahOpen=false
        else M.job={kind='search'} end
        f.undercutPost.scripts.OnClick();eq(calls('postItem'),0);check(not M.pending)
        A.Profession.ValidateGroup=old
    end
end)
test('undercut keeps required server clicks inline and posts below vendor without a popup',function()
    local f,row=selling();quote(row,3000)
    local original=C_AuctionHouse.PostItem
    C_AuctionHouse.PostItem=function(...)original(...);return true end
    f.undercutPost.scripts.OnClick();eq(M.pending.state,'serverReview');eq(calls('postItem'),1)
    eq(f.undercutPost:GetText(),'Complete posting');check(f.undercutPost.enabled);check(not f.review:IsShown())
    f.undercutPost.scripts.OnClick();eq(calls('confirmPostItem'),1);C_AuctionHouse.PostItem=original
    f,row=selling();quote(row,3000)
    local getInfo=C_Item.GetItemInfo
    C_Item.GetItemInfo=function(...)local data={getInfo(...)};data[11]=5000;return unpack(data,1,17)end
    f.undercutPost.scripts.OnClick();eq(M.pending.state,'waiting');eq(calls('postItem'),1)
    check(not f.review:IsShown());C_Item.GetItemInfo=getInfo
end)
test('competitor completion preserves edits to any denomination',function()
    local f,row,id=selling();f.sellPrice:SetCopper(12345)
    T.scan.listings(id,{T.itemOffer(9,3000,1)},false,true)
    M:SellSearch(row);T.tick();f.sellPrice.fields[3]:SetText('67')
    T.event('ITEM_SEARCH_RESULTS_UPDATED',row.key)
    eq(f.sellPrice:GetCopper(),12367);check(not M.pending)
end)
test('advanced selling settings toggle locally without losing price or floor drafts',function()
    local f=selling();f.sellAdvancedOpen=false;f.sellAdvanced:Hide()
    f.sellPrice:SetCopper(12345);f.sellFloor:SetCopper(678)
    local before=#T.calls();f.sellOptions.scripts.OnClick();T.choose('Advanced settings')
    check(f.sellAdvanced:IsShown());check(not f.sellNote:IsShown())
    f.sellOptions.scripts.OnClick();T.choose('Hide advanced settings');check(not f.sellAdvanced:IsShown());check(f.sellNote:IsShown())
    eq(f.sellPrice:GetCopper(),12345);eq(f.sellFloor:GetCopper(),678);eq(#T.calls(),before)
end)

test('selling saves the editable undercut without changing manual price or querying the market',function()
    local f,row=selling();quote(row,50000);f.sellPrice:SetCopper(12345)
    eq(A.SellingUndercut(),10);eq(f.sellUndercut:GetCopper(),10)
    local before=#T.calls()
    f.sellUndercut:SetCopper(10203)
    eq(A.SellingUndercut(),10203);eq(A.FeatureState().sellUndercut,10203)
    eq(f.sellUndercut.fields[1]:GetText(),'1');eq(f.sellUndercut.fields[2]:GetText(),'2');eq(f.sellUndercut.fields[3]:GetText(),'3')
    eq(A.UndercutPrice(row),39797);eq(f.sellPrice:GetCopper(),12345);eq(#T.calls(),before)
    A.InitFeatures();eq(A.SellingUndercut(),10203)
    A.OpenSuite('Shopping');A.OpenSuite('Selling');eq(f.sellUndercut:GetCopper(),10203)
    check(not M.pending);eq(#T.calls(),before)
    for _,invalid in ipairs({-1,1.5,'10',math.huge,1e12+1})do
        A.FeatureState().sellUndercut=invalid;eq(A.SellingUndercut(),10)
    end
    A.FeatureState().sellUndercut=0;eq(A.SellingUndercut(),0)
end)

test('selling market details preserve manual price quantity undercut and duration without transactions',function()
    local f=selling();f.sellMarketView=false;A.RefreshSuite()
    f.sellPrice:SetCopper(12345);f.sellQty:SetText('1');f.sellUndercut:SetCopper(17);f.durationIndex=3
    local requests=#T.calls();check(f.sellOrder:IsShown());check(not f.itemPane.insights or not f.itemPane.insights:IsShown())
    f.itemPane.marketToggle.scripts.OnClick();check(not f.sellOrder:IsShown());check(f.itemPane.insights:IsShown())
    f.itemPane.marketToggle.scripts.OnClick();check(f.sellOrder:IsShown());check(not f.itemPane.insights:IsShown())
    eq(f.sellPrice:GetCopper(),12345);eq(f.sellQty:GetText(),'1');eq(f.sellUndercut:GetCopper(),17);eq(f.durationIndex,3)
    check(not f.refreshBags:IsShown() and not f.savedQueueLink:IsShown() and not f.sellAdvancedToggle:IsShown())
    f.sellOptions.scripts.OnClick();T.choose('Saved queue');eq(f.tab,'SellQueue')
    eq(#T.calls(),requests);check(not M.pending)
end)

test('custom undercuts apply per unit round fractional asks down and support zero to match',function()
    for _,commodity in ipairs({false,true})do
        local f,row=selling(commodity);quote(row,50000.75);f.sellUndercut:SetCopper(10203)
        if commodity then f.sellQty:SetText('7')end
        f.undercutPost.scripts.OnClick();eq(M.pending.price,39797);eq(M.pending.quantity,commodity and 7 or 1)
        eq(M.pending.state,'waiting');eq(A.SellingUndercut(),10203)
        check(not A.SaveSellingUndercut(1));eq(A.SellingUndercut(),10203)
        M:ClearTrade()
        f.sellUndercut:SetCopper(0);quote(row,1000)
        f.undercutPost.scripts.OnClick();eq(M.pending.price,1000);eq(M.pending.state,'waiting');M:ClearTrade()
    end
end)

test('invalid undercut drafts block both posting and price checks without replacing saved values',function()
    for _,fresh in ipairs({false,true})do
        local f,row=selling();if fresh then quote(row,50000)end
        f.sellPrice:SetCopper(12345)
        for _,bad in ipairs({{2,'100'},{3,'-1'},{3,'1.5'},{1,'abc'},{1,'100000001'}})do
            f.sellUndercut:SetCopper(10)
            local field=f.sellUndercut.fields[bad[1]];field:SetText(bad[2]);field.scripts.OnTextChanged()
            local before=#T.calls();f.undercutPost.scripts.OnClick()
            check(not M.pending and not M:Busy());eq(#T.calls(),before);eq(A.SellingUndercut(),10)
            eq(f.sellPrice:GetCopper(),12345);check(M.status:find('Undercut needs',1,true))
        end
    end
end)

test('advanced undercut suggestion uses the chosen amount and refuses expired quotes',function()
    local f,row=selling();f.sellPrice:SetCopper(12345);f.sellUndercut:SetCopper(55);quote(row,20000.5)
    local before=#T.calls();f.suggestUndercut.scripts.OnClick()
    eq(f.sellPrice:GetCopper(),19945);check(not M.pending);eq(#T.calls(),before)
    M.sellResult.seen=time()-31;f.sellPrice:SetCopper(12345);f.suggestUndercut.scripts.OnClick()
    eq(f.sellPrice:GetCopper(),12345);eq(#T.calls(),before)
end)

test('selling removes posted gear when the bag event follows the server receipt',function()
    local f,row=selling();quote(row,3000)
    f.undercutPost.scripts.OnClick();T.event('AUCTION_HOUSE_AUCTION_CREATED',912)
    check(not M.pending);eq(#M.bags,0) -- The confirmed posting disappears even before native bags change.
    T.bag(nil);T.event('BAG_UPDATE_DELAYED')
    A.eventFrame.scripts.OnUpdate(nil,.2)
    eq(#M.bags,0);eq(#f.data,0);check(not f.selected and not M.bagsDirty)
    check(M.status:find('Posting confirmed',1,true))
    eq(calls('postItem'),1);eq(calls('search'),0)
end)

test('selling bag refresh coalesces events preserves drafts and updates partial stacks',function()
    local old=C_AuctionHouse.GetAvailablePostCount;local count=20
    C_AuctionHouse.GetAvailablePostCount=function()return count end
    local ok,err=pcall(function()
        local f,row=selling(true);f.sellPrice:SetCopper(12345);f.sellQty:SetText('7');quote(row,20000)
        local reads,original=0,M.ReadBags
        M.ReadBags=function(self,...)reads=reads+1;return original(self,...)end
        count=13
        for _=1,5 do T.event('BAG_UPDATE_DELAYED')end
        A.eventFrame.scripts.OnUpdate(nil,.2)
        eq(reads,1);eq(M.bags[1].quantity,13);eq(f.selected,row)
        eq(f.sellPrice:GetCopper(),12345);eq(f.sellQty:GetText(),'7');eq(M.sellResult.competitor,20000)
        A.eventFrame.scripts.OnUpdate(nil,.2);eq(reads,1);M.ReadBags=original
    end)
    C_AuctionHouse.GetAvailablePostCount=old;check(ok,err)
end)

test('selling bag refresh waits for transactions and stays idle on other pages',function()
    local f,row=selling();checkedEmpty(row);f.sellPrice:SetCopper(1000);f.post.scripts.OnClick()
    T.bag(nil);T.event('BAG_UPDATE_DELAYED');M:RefreshDirtyBags()
    eq(#M.bags,1);eq(M.pending.row,row);check(M.bagsDirty)
    M:ClearTrade();M:RefreshDirtyBags();eq(#M.bags,0);check(not f.selected)
    A.OpenSuite('Scan');M.bagsDirty=true
    local reads,original=0,M.ReadBags;M.ReadBags=function(self,...)reads=reads+1;return original(self,...)end
    M:RefreshDirtyBags();eq(reads,0);M.ReadBags=original
    A.OpenSuite('Selling');check(not M.bagsDirty);eq(calls('postItem'),1)
end)

local function withSellStock(initial, fn)
    local original=C_AuctionHouse.GetAvailablePostCount;local count=initial
    C_AuctionHouse.GetAvailablePostCount=function()return count end
    local ok,why=xpcall(function()
        local f,row=selling(true)
        -- T.reset retains the built UI; initialize fresh session navigation.
        A.RestoreSuitePlace('Selling');A.SelectItemRow(row);checkedEmpty(row)
        fn(f,row,function(n,refresh)
            count=n
            if refresh then T.event('BAG_UPDATE_DELAYED');M.bagRefreshAt=nil;M:RefreshDirtyBags()end
        end)
    end,debug.traceback)
    C_AuctionHouse.GetAvailablePostCount=original;check(ok,why)
end

test('selling selection fills five available items instead of a saved posting quantity of two',function()
    withSellStock(5,function(f,row)
        check(A.SaveSellProfile(row,2,19990,100,2))
        local requests=#T.calls();A.SelectItemRow(row)
        eq(f.sellQty:GetText(),'5');eq(f.sellPrice:GetCopper(),19990)
        eq(f.sellFloor:GetCopper(),100);eq(f.durationIndex,2)
        eq(A.SellProfile(row.key).quantity,2);eq(#T.calls(),requests)
        check(not M.pending);eq(calls('postCommodity'),0)
    end)
end)

test('automatic selling quantity follows bag changes and restored selections without price queries',function()
    withSellStock(2,function(f,row,count)
        f.sellPrice:SetCopper(23456);local requests=#T.calls()
        count(5,true);eq(f.selected.quantity,5);eq(f.sellQty:GetText(),'5')
        count(3,true);eq(f.sellQty:GetText(),'3')
        eq(f.sellPrice:GetCopper(),23456);eq(#T.calls(),requests)
        A.OpenSuite('Settings');count(8);A.OpenSuite('Selling')
        check(f.selected~=row);eq(f.selected.quantity,8);eq(f.sellQty:GetText(),'8')
        eq(f.sellPrice:GetCopper(),23456);eq(#T.calls(),requests)
        check(not M.pending);eq(calls('postCommodity'),0)
    end)
end)

test('manual selling quantities remain fixed even when they equal the previous available count',function()
    withSellStock(5,function(f,row,count)
        f.sellQty:SetText('5');f.sellQty.scripts.OnTextChanged(f.sellQty,true)
        count(9,true);eq(f.sellQty:GetText(),'5')
        count(2,true);eq(f.sellQty:GetText(),'2')
        count(6,true);eq(f.sellQty:GetText(),'2')
        f.sellQty:SetText('');f.sellQty.scripts.OnTextChanged(f.sellQty,true)
        count(7,true);eq(f.sellQty:GetText(),'')
        f.post.scripts.OnClick();check(not M.pending);eq(calls('postCommodity'),0)
        A.SelectItemRow(f.selected);eq(f.sellQty:GetText(),'7')
    end)
end)

test('a confirmed partial posting does not limit the next selection to the previous amount',function()
    withSellStock(5,function(f,row,count)
        f.sellQty:SetText('2');f.sellQty.scripts.OnTextChanged(f.sellQty,true)
        f.sellPrice:SetCopper(19990);f.sellFloor:SetCopper(0)
        f.post.scripts.OnClick();f.review.confirm.scripts.OnClick()
        eq(last('postCommodity').args[3],2)
        T.event('AUCTION_HOUSE_AUCTION_CREATED',925)
        eq(f.selected.quantity,3);eq(f.sellQty:GetText(),'2');eq(A.SellProfile(row.key).quantity,2)
        A.SelectItemRow(f.selected);eq(f.sellQty:GetText(),'3')
        count(3,true);eq(f.sellQty:GetText(),'3')
        count(5,true);eq(f.sellQty:GetText(),'5');eq(calls('postCommodity'),1)
    end)
end)

test('saved selling queue quantities stay fixed when stock grows after selection',function()
    withSellStock(5,function(f,row,count)
        check(A.SaveSellProfile(row,5,19990,0,2));check(A.QueueSellItem(row))
        local entry=A.SellingQueue()[1];check(A.SelectQueuedSale(entry.id))
        eq(f.sellQty:GetText(),'5');check(not f.sellAutoQuantity)
        count(9,true);eq(f.selected.quantity,9);eq(f.sellQty:GetText(),'5')
        eq(entry.quantity,5);eq(calls('postCommodity'),0)
    end)
end)

local function withSellingBags(bags,fn)
    local AH=C_AuctionHouse;local old={slots=C_Container.GetContainerNumSlots,info=C_Container.GetContainerItemInfo,
        count=AH.GetAvailablePostCount,key=AH.GetItemKeyFromItem,status=AH.GetItemCommodityStatus,exists=C_Item.DoesItemExist}
    T.reset();T.setupItem(10940,1,7,1);T.setupItem(101,2,4,10);T.setupItem(102,2,4,10)
    local function item(loc)return bags[loc.bag] and bags[loc.bag][loc.slot]end
    C_Container.GetContainerNumSlots=function(bag)return bags[bag] and 8 or 0 end
    C_Container.GetContainerItemInfo=function(bag,slot)return bags[bag] and bags[bag][slot]end
    AH.GetItemKeyFromItem=function(loc)local i=item(loc);return i and (i.key or T.key(i.itemID))end
    AH.GetItemCommodityStatus=function(loc)return item(loc).itemID==10940 and 2 or 1 end
    C_Item.DoesItemExist=function(loc)return item(loc)~=nil end
    AH.GetAvailablePostCount=function(loc)
        local i=item(loc);if not i or i.sellable==false or i.isLocked then return 0 end
        if i.itemID~=10940 then return 1 end
        local n=0;for _,slots in pairs(bags)do for _,e in pairs(slots)do
            if e.itemID==i.itemID and not e.isLocked and e.sellable~=false then n=n+e.stackCount end
        end end;return n
    end
    local ok,why=xpcall(function()
        A.OpenSuite('Selling');A.RestoreSuitePlace('Selling');A.RefreshSuite()
        fn(A.suite,function()
            T.event('BAG_UPDATE_DELAYED');M.bagRefreshAt=nil;M:RefreshDirtyBags()
        end)
    end,debug.traceback)
    C_Container.GetContainerNumSlots,C_Container.GetContainerItemInfo=old.slots,old.info
    AH.GetAvailablePostCount,AH.GetItemKeyFromItem,AH.GetItemCommodityStatus=old.count,old.key,old.status
    C_Item.DoesItemExist=old.exists;check(ok,why)
end
local function bagItem(id,count,link,key)
    return {itemID=id,stackCount=count or 1,hyperlink=link or 'item:'..id,key=key}
end

test('selling merges commodity stacks across bags without summing the repeated native total',function()
    local bags={[0]={[1]=bagItem(10940,20),[2]=bagItem(10940,2)},[1]={[1]=bagItem(10940,3)}}
    withSellingBags(bags,function(f)
        eq(#M.bags,1);eq(#f.data,1);eq(M.bags[1].quantity,25)
        A.SelectItemRow(M.bags[1]);eq(f.sellQty:GetText(),'25')
        local before=#T.calls();for _=1,5 do A.RefreshSuite()end;eq(#T.calls(),before)
        check(A.QueueSellItem(M.bags[1]));eq(A.SellingQueue()[1].quantity,25)
        eq(#A.SellingQueue(),1);eq(calls('search'),0);eq(calls('postCommodity'),0)
    end)
end)

test('selling groups identical gear but keeps suffixes and enchant variants separate',function()
    local suffix=T.key(101);suffix.itemSuffix=7
    local bags={[0]={[1]=bagItem(101),[2]=bagItem(101),[3]=bagItem(101,1,'item:101:2'),
        [4]=bagItem(101,1,'item:101',suffix),[5]=bagItem(102)},[1]={[1]=bagItem(102)}}
    bags[0][5].isLocked=true;bags[1][1].sellable=false
    withSellingBags(bags,function(f)
        eq(#M.bags,3);eq(M.bags[1].quantity,2);eq(M.bags[2].quantity,1);eq(M.bags[3].quantity,1)
        check(not A.SameRow(M.bags[1],M.bags[2]));check(not A.SameRow(M.bags[1],M.bags[3]))
        A.SelectItemRow(M.bags[1]);eq(f.sellQty:GetText(),'1')
        f.sellPrice:SetCopper(2000);f.sellFloor:SetCopper(0);f.sellQty:SetText('2')
        f.post.scripts.OnClick();check(not M.pending);eq(calls('postItem'),0)
    end)
end)

test('a grouped commodity posts its total once and disappears before native bags catch up',function()
    local bags={[0]={[1]=bagItem(10940,20),[2]=bagItem(10940,2)},[1]={[1]=bagItem(10940,3)}}
    withSellingBags(bags,function(f,refresh)
        A.SelectItemRow(M.bags[1]);checkedEmpty(f.selected);f.sellPrice:SetCopper(1000);f.sellFloor:SetCopper(0)
        f.post.scripts.OnClick();f.review.confirm.scripts.OnClick()
        eq(last('postCommodity').args[3],25);eq(calls('postCommodity'),1)
        T.event('AUCTION_HOUSE_AUCTION_CREATED',931)
        eq(#M.bags,0);check(not f.selected);refresh();eq(#M.bags,0)
        bags[0],bags[1]={},{};refresh();eq(#M.bags,0)
        eq(calls('postCommodity'),1);eq(calls('search'),0)
    end)
end)

test('partial posting follows the remaining stack without losing manual price or quantity',function()
    local bags={[0]={[1]=bagItem(10940,20),[2]=bagItem(10940,5)},[1]={}}
    withSellingBags(bags,function(f,refresh)
        local row=M.bags[1];A.SelectItemRow(row);checkedEmpty(row);f.sellPrice:SetCopper(23456);f.sellFloor:SetCopper(0)
        f.sellQty:SetText('20');f.sellQty.scripts.OnTextChanged(f.sellQty,true)
        f.post.scripts.OnClick();f.review.confirm.scripts.OnClick();T.event('AUCTION_HOUSE_AUCTION_CREATED',932)
        eq(row.quantity,5);eq(f.sellQty:GetText(),'5')
        bags[0][1]=nil;refresh()
        eq(f.selected,row);eq(row.slot,2);eq(row.quantity,5);eq(f.sellQty:GetText(),'5');eq(f.sellPrice:GetCopper(),23456)
        bags[1][1]=bagItem(10940,7);refresh();eq(row.quantity,12);eq(f.sellQty:GetText(),'5')
        A.SelectItemRow(row);eq(f.sellQty:GetText(),'12')
        bags[1][3]=bags[0][2];bags[0][2]=nil;refresh()
        eq(f.selected,row);eq(row.bag,1);eq(row.quantity,12);eq(f.sellQty:GetText(),'12')
        eq(calls('postCommodity'),1);eq(calls('search'),0)
    end)
end)

test('grouped gear advances through valid copies without reviving posted slots or posting automatically',function()
    local bags={[0]={[1]=bagItem(101),[2]=bagItem(101),[3]=bagItem(101)}}
    withSellingBags(bags,function(f,refresh)
        local row=M.bags[1];A.SelectItemRow(row);checkedEmpty(row);f.sellPrice:SetCopper(2000);f.sellFloor:SetCopper(0)
        for n=1,3 do
            eq(f.selected,row);eq(row.slot,n);eq(row.quantity,4-n);eq(f.sellQty:GetText(),'1')
            f.post.scripts.OnClick();f.review.confirm.scripts.OnClick()
            eq(last('postItem').args[1].slot,n);eq(calls('postItem'),n)
            T.event('AUCTION_HOUSE_AUCTION_CREATED',940+n);refresh()
            eq(calls('postItem'),n)
            if n<3 then eq(#M.bags,1);eq(row.quantity,3-n)else eq(#M.bags,0);check(not f.selected)end
        end
        bags[0]={};refresh();check(not M.postedBagCaps);eq(calls('search'),0)
    end)
end)

test('grouped selection and automatic quantity survive moving every stack while on another page',function()
    local bags={[0]={[1]=bagItem(10940,20),[2]=bagItem(10940,2)},[1]={}}
    withSellingBags(bags,function(f)
        A.SelectItemRow(M.bags[1]);f.sellPrice:SetCopper(12345)
        A.OpenSuite('Settings');bags[1][4]=bagItem(10940,27);bags[0]={}
        A.OpenSuite('Selling');check(f.selected);eq(f.selected.bag,1);eq(f.selected.slot,4)
        eq(f.selected.quantity,27);eq(f.sellQty:GetText(),'27');eq(f.sellPrice:GetCopper(),12345)
        eq(calls('search'),0);eq(calls('postCommodity'),0)
    end)
end)

test('a grouped posting still refuses a changed representative slot at confirmation',function()
    local bags={[0]={[1]=bagItem(10940,20),[2]=bagItem(10940,2)}}
    withSellingBags(bags,function(f)
        A.SelectItemRow(M.bags[1]);f.sellPrice:SetCopper(1000);f.sellFloor:SetCopper(0)
        A.RememberDepth({key=f.selected.key,seen=time(),commodity=true,
            rows={{price=1000,available=1},{price=5000,available=20}}})
        f.post.scripts.OnClick();eq(M.pending.state,"priceGapWarning");eq(M.pending.quantity,22)
        bags[0][1]=bagItem(101);f.review.confirm.scripts.OnClick()
        check(not M.pending);eq(calls('postCommodity'),0);eq(calls('postItem'),0)
    end)
end)


test('grouped equipment reposting retains one-copy posting while showing every available copy',function()
    local bags={[0]={[1]=bagItem(101),[2]=bagItem(101)}}
    withSellingBags(bags,function(f,refresh)
        local q=A.RepostQueue();q[1]={id=1,key=T.key(101),stage='Ready to repost',remaining=2,collected=2}
        check(A.SelectRepost(1));eq(f.selected.quantity,2);eq(f.sellQty:GetText(),'1')
        check(not f.sellAutoQuantity);bags[0][3]=bagItem(101);refresh()
        eq(f.selected.quantity,3);eq(f.sellQty:GetText(),'1')
        check(M:ValidatePost(f.selected,1,2000,2));eq(calls('postItem'),0)
    end)
end)

local function chooseRows(f)
    local rows={};for i,row in ipairs(f.data)do rows[i]=row end
    f.selected=nil
    for _,row in ipairs(rows)do A.SellingRowClick(row,true)end
    return rows
end
local function finishChecks()
    local guard=0
    while M:Busy() do
        guard=guard+1;check(guard<30,'Selected-price checks failed to finish')
        T.tick(1)
        local job=M.job
        if job and job.waiting then
            T.event(job.commodity and 'COMMODITY_SEARCH_RESULTS_UPDATED' or 'ITEM_SEARCH_RESULTS_UPDATED',job.commodity and job.key.itemID or job.key)
        end
    end
end
local function quotesFor(rows)
    for _,row in ipairs(rows)do
        T.scan.listings(row.itemID,row.commodity and {{unitPrice=5000,quantity=100}} or {T.itemOffer(row.itemID+1000,5000,1)},row.commodity,true)
    end
end

test('Ctrl-click Selling rows toggles highlights locally and plain click clears the selection',function()
    withSellingBags({[0]={[1]=bagItem(101),[2]=bagItem(102),[3]=bagItem(10940,20)}},function(f)
        f.selected=nil;local old=IsControlKeyDown;IsControlKeyDown=function()return true end
        f.rows[1].scripts.OnClick(f.rows[1]);f.rows[2].scripts.OnClick(f.rows[2]);IsControlKeyDown=old
        eq(#A.SellSelection().entries,2);check(f.rows[1].faSelection:IsShown());check(f.rows[2].faSelection:IsShown())
        check(A.SellSelectionEntry(f.selected));eq(calls('search'),0);eq(calls('postItem'),0)
        A.SellingRowClick(f.data[2],true);eq(#A.SellSelection().entries,1)
        A.SellingRowClick(f.data[3],false);eq(#A.SellSelection().entries,0);eq(f.selected,f.data[3])
        eq(calls('search'),0)
    end)
end)

test('selected checks cover unique market keys once and never submit a posting',function()
    local bags={[0]={[1]=bagItem(101),[2]=bagItem(101,1,'item:101:2'),[3]=bagItem(102),[4]=bagItem(10940,20)}}
    withSellingBags(bags,function(f)
        local rows=chooseRows(f);quotesFor(rows);f.checkSellPrices.scripts.OnClick();finishChecks()
        eq(#A.SellSelection().entries,4);eq(calls('search'),3);eq(calls('postItem'),0);eq(calls('postCommodity'),0)
        eq(f.selected,rows[1]);eq(f.sellPrice:GetCopper(),4990)
        for _,row in ipairs(rows)do eq(A.SellSelectionQuote(row).competitor,5000)end
        check(not M.pending);check(not f.review:IsShown())
    end)
end)

test('multi-selection posts in checked table order and advances only on successful receipts',function()
    withSellingBags({[0]={[1]=bagItem(10940,20),[2]=bagItem(102),[3]=bagItem(101)}},function(f)
        local rows=chooseRows(f);quotesFor(rows);f.checkSellPrices.scripts.OnClick();finishChecks()
        local original=C_AuctionHouse.PostItem
        for i,row in ipairs(rows)do
            eq(f.selected.itemID,row.itemID)
            local before=calls('postItem')+calls('postCommodity')
            f.undercutPost:Show()
            C_AuctionHouse.PostItem=function(...)
                check(f.undercutPost:IsShown() and f.undercutPost.enabled,'Clicked post control changed before submission')
                check(not f.review:IsShown());return original(...)
            end
            f.undercutPost.scripts.OnClick();C_AuctionHouse.PostItem=original
            eq(M.pending.price,4990);eq(M.pending.row.itemID,row.itemID);eq(#A.SellSelection().entries,#rows-i+1)
            eq(last(row.commodity and 'postCommodity' or 'postItem').args[2],1,'Default batch post must use 2h')
            f.undercutPost.scripts.OnClick();eq(calls('postItem')+calls('postCommodity'),before+1)
            T.event('AUCTION_HOUSE_AUCTION_CREATED',950+i)
            eq(#A.SellSelection().entries,#rows-i);eq(calls('postItem')+calls('postCommodity'),before+1)
        end
        check(not f.selected and not M.pending);eq(calls('search'),3)
    end)
end)

test('multi-selection failures retain the current item and cannot skip or submit the next',function()
    withSellingBags({[0]={[1]=bagItem(101),[2]=bagItem(102)}},function(f)
        local rows=chooseRows(f);quotesFor(rows);f.checkSellPrices.scripts.OnClick();finishChecks()
        f.undercutPost.scripts.OnClick();T.event('UI_ERROR_MESSAGE',1,ERR_AUCTION_DATABASE_ERROR)
        check(not M.pending);eq(#A.SellSelection().entries,2);eq(f.selected,rows[1]);eq(calls('postItem'),1)
        T.tick(1);eq(calls('postItem'),1)
        f.undercutPost.scripts.OnClick();eq(M.pending.row.itemID,rows[1].itemID);eq(calls('postItem'),2)
        M:ClearTrade()
    end)
end)

test('a selected commodity uses a manual quantity then moves on without selling the remainder',function()
    withSellingBags({[0]={[1]=bagItem(10940,20),[2]=bagItem(101)}},function(f)
        local rows=chooseRows(f);local cloth,gear
        for _,r in ipairs(rows)do if r.commodity then cloth=r else gear=r end end
        A.SelectItemRow(cloth);A.SetSellQuantity(5,false);f.sellPrice:SetCopper(1234);f.sellFloor:SetCopper(0)
        A.SelectItemRow(gear);A.SelectItemRow(cloth)
        eq(f.sellQty:GetText(),'5');eq(f.sellPrice:GetCopper(),1234);checkedEmpty(cloth)
        f.post.scripts.OnClick();eq(M.pending.quantity,5);T.event('AUCTION_HOUSE_AUCTION_CREATED',951)
        eq(f.selected.itemID,gear.itemID);eq(#A.SellSelection().entries,1)
        for _,r in ipairs(M.bags)do if r.commodity then eq(r.quantity,15);check(not A.SellSelectionEntry(r))end end
        eq(calls('postCommodity'),1);M:Stop()
    end)
end)

test('selected duplicate equipment stays on its next copy before advancing to the next item',function()
    local bags={[0]={[1]=bagItem(101),[2]=bagItem(101),[3]=bagItem(102)}}
    withSellingBags(bags,function(f)
        local rows=chooseRows(f);quotesFor(rows);f.checkSellPrices.scripts.OnClick();finishChecks()
        local first=f.selected;check(first.itemID==101);eq(first.quantity,2)
        f.undercutPost.scripts.OnClick();T.event('AUCTION_HOUSE_AUCTION_CREATED',951)
        eq(f.selected.itemID,101);eq(f.selected.slot,2);eq(#A.SellSelection().entries,2);eq(calls('postItem'),1)
        f.undercutPost.scripts.OnClick();T.event('AUCTION_HOUSE_AUCTION_CREATED',952)
        eq(f.selected.itemID,102);eq(#A.SellSelection().entries,1);eq(calls('postItem'),2)
        eq(calls('search'),2)
    end)
end)

test('expired selected prices check only the current item instead of restarting the entire selection',function()
    withSellingBags({[0]={[1]=bagItem(101),[2]=bagItem(102)}},function(f)
        local rows=chooseRows(f);quotesFor(rows);f.checkSellPrices.scripts.OnClick();finishChecks();T.tick(31)
        local before=calls('search');local current=f.selected
        f.undercutPost.scripts.OnClick();finishChecks()
        eq(calls('search'),before+1);eq(f.selected,current);eq(#A.SellSelection().entries,2);eq(calls('postItem'),0)
        f.undercutPost.scripts.OnClick();eq(calls('postItem'),1);M:ClearTrade()
    end)
end)

test('selected bag movement preserves selection identity and manual drafts',function()
    local bags={[0]={[1]=bagItem(101),[2]=bagItem(10940,20)},[1]={}}
    withSellingBags(bags,function(f,refresh)
        chooseRows(f);local current=f.selected
        f.sellPrice:SetCopper(4500);f.sellFloor:SetCopper(3000);A.SaveSellSelectionDraft()
        bags[1][5]=bags[0][current.slot];bags[0][current.slot]=nil;refresh()
        eq(#A.SellSelection().entries,2);check(A.SellSelectionEntry(f.selected));eq(f.selected.bag,1)
        eq(f.sellPrice:GetCopper(),4500);eq(f.sellFloor:GetCopper(),3000);eq(calls('search'),0)
    end)
end)

test('selected items remain protected by floors and Keep flags without opening confirmations',function()
    withSellingBags({[0]={[1]=bagItem(101),[2]=bagItem(102)}},function(f)
        local rows=chooseRows(f);quotesFor(rows);f.checkSellPrices.scripts.OnClick();finishChecks()
        local row=f.selected;f.sellFloor:SetCopper(5000);f.undercutPost.scripts.OnClick()
        eq(calls('postItem'),0);check(not M.pending);eq(f.selected,row)
        f.sellFloor:SetCopper(0);A.SetProtected(row.key,true);f.undercutPost.scripts.OnClick()
        eq(calls('postItem'),0);check(not M.pending);eq(#A.SellSelection().entries,2);check(not f.review:IsShown())
    end)
end)


local function rangeBags(count)
    local bags={}
    for i=1,count do
        local bag=math.floor((i-1)/8);bags[bag]=bags[bag] or {}
        bags[bag][(i-1)%8+1]=bagItem(101,1,'item:101:'..i)
    end
    return bags
end
local function clickSellingRow(f,index,shift,ctrl)
    local oldShift,oldCtrl,oldLink=IsShiftKeyDown,IsControlKeyDown,ChatEdit_InsertLink
    local links=0
    IsShiftKeyDown=function()return shift or false end
    IsControlKeyDown=function()return ctrl or false end
    ChatEdit_InsertLink=function()links=links+1 end
    local ok,why=pcall(function()
        local row=f.rows[index-(f.offset or 0)];check(row and row.data==f.data[index])
        row.scripts.OnClick(row)
    end)
    IsShiftKeyDown,IsControlKeyDown,ChatEdit_InsertLink=oldShift,oldCtrl,oldLink
    check(ok,why);eq(links,0,'Selling range selection inserted a chat link')
end
local function selectionRange(f,first,last)
    eq(#A.SellSelection().entries,last-first+1)
    for i,row in ipairs(f.data)do eq(A.SellSelectionEntry(row)~=nil,i>=first and i<=last)end
end

test('Shift-click selects inclusive Selling ranges in either direction and can shrink the range',function()
    withSellingBags(rangeBags(6),function(f)
        clickSellingRow(f,2);clickSellingRow(f,5,true);selectionRange(f,2,5)
        for i=2,5 do check(f.rows[i].faSelection:IsShown())end
        clickSellingRow(f,3,true);selectionRange(f,2,3)
        clickSellingRow(f,5);clickSellingRow(f,2,true);selectionRange(f,2,5)
        eq(calls('search'),0);eq(calls('postItem'),0);check(not M.pending)
    end)
end)

test('Shift-click without an anchor starts one and Ctrl-Shift adds ranges without duplicate entries',function()
    withSellingBags(rangeBags(6),function(f)
        f.selected=nil;clickSellingRow(f,2,true);selectionRange(f,2,2)
        clickSellingRow(f,5,false,true);eq(#A.SellSelection().entries,2)
        clickSellingRow(f,3,true,true);selectionRange(f,2,5)
        clickSellingRow(f,3,true,true);selectionRange(f,2,5)
        clickSellingRow(f,4,true);selectionRange(f,4,5)
        clickSellingRow(f,4,false,true);selectionRange(f,5,5)
        eq(calls('search'),0);eq(calls('postItem'),0)
    end)
end)

test('Selling ranges use the current sorted list across scrolled offscreen rows',function()
    withSellingBags(rangeBags(24),function(f)
        A.FeatureState().sorts.Selling={field='bag',descending=true};A.RefreshSuite()
        check(f.data[1].bag>f.data[24].bag);clickSellingRow(f,3)
        f.offset=#f.data-A.SuitePageSize(f);A.RefreshSuite()
        check(f.offset>3);clickSellingRow(f,23,true);selectionRange(f,3,23)
        eq(calls('search'),0);eq(calls('postItem'),0)
    end)
end)

test('Selling range anchors survive bag moves and reset to the clicked item when removed',function()
    local bags=rangeBags(6);bags[1]={}
    withSellingBags(bags,function(f,refresh)
        local anchor=f.data[2];clickSellingRow(f,2)
        bags[1][7]=bags[anchor.bag][anchor.slot];bags[anchor.bag][anchor.slot]=nil;refresh()
        local first,last
        for i,row in ipairs(f.data)do if row.sellGroup==anchor.sellGroup then first=i else last=i end end
        check(first and last);clickSellingRow(f,last,true)
        selectionRange(f,math.min(first,last),math.max(first,last))
        clickSellingRow(f,first);bags[1][7]=nil;refresh()
        clickSellingRow(f,2,true);selectionRange(f,2,2)
        eq(calls('search'),0);eq(calls('postItem'),0)
    end)
end)

test('Selling range selection stays unchanged during pending trades and market searches',function()
    withSellingBags(rangeBags(5),function(f)
        clickSellingRow(f,1);clickSellingRow(f,2,true);selectionRange(f,1,2)
        M.pending={kind='post',state='waiting'};clickSellingRow(f,5,true);selectionRange(f,1,2);M.pending=nil
        M.job={kind='search'};clickSellingRow(f,4,true);selectionRange(f,1,2);M.job=nil
        clickSellingRow(f,3,true);selectionRange(f,1,3)
        eq(calls('search'),0);eq(calls('postItem'),0)
    end)
end)

test('a Ctrl-selected batch posts every item at the chosen duration despite old profiles and drafts',function()
    withSellingBags({[0]={[1]=bagItem(101),[2]=bagItem(102),[3]=bagItem(10940,20)}},function(f)
        for _,row in ipairs(f.data) do check(A.SaveSellProfile(row,1,4990,0,2)) end
        f.duration.scripts.OnClick();T.choose('8 hours')
        local rows=chooseRows(f)
        -- Visit another item before choosing 2h so it also has an old draft.
        A.SelectItemRow(rows[2]);A.SelectItemRow(rows[1])
        quotesFor(rows);f.checkSellPrices.scripts.OnClick();finishChecks()
        f.duration.scripts.OnClick();T.choose('2 hours')
        for i,row in ipairs(rows) do
            eq(f.selected.itemID,row.itemID);eq(f.duration:GetText(),'Duration: 2h')
            f.undercutPost.scripts.OnClick()
            eq(last(row.commodity and 'postCommodity' or 'postItem').args[2],1)
            T.event('AUCTION_HOUSE_AUCTION_CREATED',1110+i)
        end
        eq(calls('postItem'),2);eq(calls('postCommodity'),1)
    end)
end)

test('a duration chosen in the saved queue carries forward only during that posting run',function()
    withSellingBags({[0]={[1]=bagItem(101),[2]=bagItem(102),[3]=bagItem(10940,20)}},function(f)
        local rows={f.data[1],f.data[2],f.data[3]}
        for _,row in ipairs(rows) do
            check(A.SaveSellProfile(row,1,4990,0,2));check(A.QueueSellItem(row));checkedEmpty(row)
        end
        check(A.SelectQueuedSale(A.SellingQueue()[1].id))
        f.duration.scripts.OnClick();T.choose('2 hours')
        for i=1,2 do
            eq(f.selected.itemID,rows[i].itemID);eq(f.durationIndex,1)
            f.post.scripts.OnClick()
            eq(last(rows[i].commodity and 'postCommodity' or 'postItem').args[2],1)
            T.event('AUCTION_HOUSE_AUCTION_CREATED',1130+i)
        end
        eq(f.selected.itemID,rows[3].itemID);eq(f.duration:GetText(),'Duration: 2h')
        check(A.SelectQueuedSale(A.SellingQueue()[3].id))
        eq(f.duration:GetText(),'Duration: 8h');check(not M.pending)
    end)
end)

test('a Shift-selected range carries the first duration through price checking and can change midway',function()
    withSellingBags({[0]={[1]=bagItem(101),[2]=bagItem(102),[3]=bagItem(10940,20)}},function(f)
        local rows={f.data[1],f.data[2],f.data[3]}
        for _,row in ipairs(rows) do check(A.SaveSellProfile(row,1,4990,0,2)) end
        -- Start at the last row. Check prices selects the first row in table order.
        clickSellingRow(f,3);f.duration.scripts.OnClick();T.choose('2 hours')
        clickSellingRow(f,1,true);quotesFor(rows);f.checkSellPrices.scripts.OnClick();finishChecks()
        for i,row in ipairs(rows) do
            eq(f.selected.itemID,row.itemID)
            if i==2 then f.duration.scripts.OnClick();T.choose('24 hours') end
            local expected=i==1 and 1 or 3
            eq(f.duration:GetText(),i==1 and 'Duration: 2h' or 'Duration: 24h')
            f.post.scripts.OnClick()
            eq(last(row.commodity and 'postCommodity' or 'postItem').args[2],expected)
            T.event('AUCTION_HOUSE_AUCTION_CREATED',1120+i)
        end
        eq(calls('postItem'),2);eq(calls('postCommodity'),1)
    end)
end)

test('Shift-selected items preserve drafts and use the same checked-price and posting progression',function()
    withSellingBags({[0]={[1]=bagItem(101),[2]=bagItem(102),[3]=bagItem(10940,20)}},function(f)
        clickSellingRow(f,1);clickSellingRow(f,3,true);selectionRange(f,1,3)
        local rows={f.data[1],f.data[2],f.data[3]};local selected=f.selected
        f.sellPrice:SetCopper(4500);f.sellFloor:SetCopper(3000);A.SaveSellSelectionDraft()
        clickSellingRow(f,2,true);selectionRange(f,1,2)
        eq(f.selected,selected);eq(f.sellPrice:GetCopper(),4500);eq(f.sellFloor:GetCopper(),3000)
        clickSellingRow(f,3,true);selectionRange(f,1,3)
        quotesFor(rows);f.checkSellPrices.scripts.OnClick();finishChecks()
        eq(calls('search'),3);eq(calls('postItem'),0);eq(calls('postCommodity'),0)
        for i,row in ipairs(rows)do
            eq(f.selected.itemID,row.itemID);f.undercutPost.scripts.OnClick()
            check(M.pending);eq(M.pending.row.itemID,row.itemID)
            T.event('AUCTION_HOUSE_AUCTION_CREATED',980+i)
            eq(#A.SellSelection().entries,3-i)
            eq(calls('postItem')+calls('postCommodity'),i)
        end
        check(not M.pending and not f.selected)
    end)
end)

local function checkSellingOffers(row, offers)
    T.scan.listings(row.itemID, offers, row.commodity, true)
    M:SellSearch(row)
    finishChecks()
end

test("manual price check preserves edits and warns for one rival unit at 1g under 5g stock",function()
    local f,row=selling(true)
    T.scan.listings(row.itemID,{
        {unitPrice=6000,quantity=5,numOwnerItems=5,containsOwnerItem=true},
        {unitPrice=10000,quantity=10,numOwnerItems=9,containsOwnerItem=true},
        {unitPrice=50000,quantity=40},
    },true,true)
    f.sellPrice:SetCopper(10000);f.sellQty:SetText("7")
    eq(f.post:GetText(),"Check price gap");f.post.scripts.OnClick()
    check(M:Busy());f.sellPrice:SetCopper(9990);finishChecks()
    eq(f.sellPrice:GetCopper(),9990);eq(f.sellQty:GetText(),"7");eq(calls("postCommodity"),0)
    eq(f.post:GetText(),"Post now");f.post.scripts.OnClick()
    eq(M.pending.state,"priceGapWarning");check(f.review:IsShown() and f.reviewShade:IsShown())
    eq(T.plain(f.review.price:GetText()),A.PlainMoney(9990))
    eq(T.plain(f.review.lowest:GetText()),A.PlainMoney(10000))
    eq(T.plain(f.review.nextPrice:GetText()),A.PlainMoney(50000))
    check(f.review.gap:GetText():find("1 at the lowest price, 40 at the next",1,true))
    check(f.review.gap:GetText():find("80%",1,true))
    M:Confirm();eq(calls("postCommodity"),0)
    f.review.cancel.scripts.OnClick();check(not M.pending and not f.review:IsShown())
    eq(f.sellPrice:GetCopper(),9990);eq(tonumber(f.sellQty:GetText()),7)
    f.sellPrice:SetCopper(49990);f.post.scripts.OnClick();eq(calls("postCommodity"),1)
    eq(calls("search"),1);eq(last("postCommodity").args[4],49990)
end)

test("gear undercut compares full stack unit asks and approves only the displayed posting once",function()
    local f,row=selling(false)
    checkSellingOffers(row,{T.itemOffer(41,120,1,true),T.itemOffer(42,10000,2),
        T.itemOffer(43,40000,2),T.itemOffer(44,20000,1)})
    f.undercutPost.scripts.OnClick()
    eq(M.pending.state,"priceGapWarning");eq(M.pending.price,4990)
    eq(T.plain(f.review.lowest:GetText()),A.PlainMoney(5000))
    eq(T.plain(f.review.nextPrice:GetText()),A.PlainMoney(20000))
    check(f.review.gap:GetText():find("2 at the lowest price, 3 at the next",1,true))
    eq(calls("postItem"),0)
    f.review.confirm.scripts.OnClick();f.review.confirm.scripts.OnClick()
    eq(calls("postItem"),1);eq(last("postItem").args[5],4990);check(not f.reviewShade:IsShown())
end)

test("price gap needs two distinct competing prices and a thin low tier",function()
    for _,v in ipairs({
        {700,1000,1,1,700,true}, {701,1000,1,9,701,false}, {100,1000,30,1,100,false},
        {100,1000,2,2,100,false}, {100,1000,2,3,701,false}, {100,1000,2,3,700,true},
        {100,1000,2,0,100,false}, {100,100,1,4,100,false},
    }) do
        local f,row=selling(true)
        local offers={{unitPrice=v[1],quantity=v[3]}}
        if v[4]>0 then offers[2]={unitPrice=v[2],quantity=v[4]} end
        checkSellingOffers(row,offers)
        f.sellPrice:SetCopper(v[5]);f.post.scripts.OnClick()
        eq(f.review:IsShown(),v[6]);eq(calls("postCommodity"),v[6] and 0 or 1)
        M:ClearTrade()
    end
end)

test("a first-time seller can check a gap with a blank manual price",function()
    local f,row=selling(false)
    T.scan.listings(row.itemID,{T.itemOffer(1,1000,1)},false,true)
    f.sellPrice:SetCopper(nil);f.post.scripts.OnClick();finishChecks()
    eq(calls("search"),1);eq(calls("postItem"),0);check((f.sellPrice:GetCopper() or 0)==0)
    f.post.scripts.OnClick();check(not M.pending)
    f.sellPrice:SetCopper(900);f.post.scripts.OnClick();eq(calls("postItem"),1)
end)

test("price-gap review uses each selected item's book and advances only after a receipt",function()
    withSellingBags({[0]={bagItem(101),bagItem(102)}},function(f)
        local rows=chooseRows(f);local first,second=rows[1],rows[2]
        T.scan.listings(first.itemID,{T.itemOffer(1,10000,1),T.itemOffer(2,50000,1)},false,true)
        T.scan.listings(second.itemID,{T.itemOffer(3,1100,1),T.itemOffer(4,1200,1)},false,true)
        f.checkSellPrices.scripts.OnClick();finishChecks()
        f.undercutPost.scripts.OnClick();eq(M.pending.state,"priceGapWarning")
        f.review.cancel.scripts.OnClick();eq(f.selected,first);eq(#A.SellSelection().entries,2)
        f.undercutPost.scripts.OnClick();f.review.confirm.scripts.OnClick();eq(calls("postItem"),1)
        T.event("AUCTION_HOUSE_AUCTION_CREATED",975);eq(f.selected.itemID,second.itemID)
        f.undercutPost.scripts.OnClick();eq(calls("postItem"),2);check(not f.review:IsShown());eq(calls("search"),2)
    end)
end)

test("a stale or wrong-variant book triggers a targeted manual check even if a saved price exists",function()
    for _,scenario in ipairs({"stale","future","variant"}) do
        local f,row=selling(false)
        local k=M.CopyKey(row.key);if scenario=="variant" then k.itemSuffix=7 end
        A.RememberDepth({key=k,seen=time()+(scenario=="stale" and -31 or scenario=="future" and 1 or 0),rows={}})
        M:Remember(row.key,"Gear",800,50)
        T.scan.listings(row.itemID,{},false,true)
        f.sellPrice:SetCopper(800);f.post.scripts.OnClick();check(M:Busy())
        finishChecks();eq(calls("postItem"),0);eq(f.sellPrice:GetCopper(),800)
        f.post.scripts.OnClick();eq(calls("postItem"),1);eq(calls("search"),1)
    end
end)

test("price-gap approval rechecks the book, bag, and floor and expires safely",function()
    for _,change in ipairs({"book","bag","floor","age"}) do
        local f,row=selling(false)
        checkSellingOffers(row,{T.itemOffer(1,1000,1),T.itemOffer(2,5000,1)})
        f.undercutPost.scripts.OnClick();eq(M.pending.state,"priceGapWarning")
        if change=="book" then
            A.RememberDepth({key=row.key,seen=time(),rows={{price=1000,available=1},{price=7000,available=3}}})
        elseif change=="bag" then T.bag(nil)
        elseif change=="floor" then A.SellProfile(row.key).floor=2000
        else T.advance(31) end
        f.review.confirm.scripts.OnClick();eq(calls("postItem"),0)
        if change=="book" then
            eq(T.plain(f.review.nextPrice:GetText()),A.PlainMoney(7000))
            f.review.confirm.scripts.OnClick();eq(calls("postItem"),1)
        else check(not M.pending and not f.review:IsShown()) end
    end
end)

test("a high crafting cost alone no longer opens a posting warning",function()
    local f,row,id=selling(true)
    A.BuiltinRecipes={Alchemy={{s=99003,i=id,c=1,r={{765,3,"Herb"}}}}}
    M:Remember(T.key(765),"Herb",1000,30)
    checkSellingOffers(row,{{unitPrice=100,quantity=10}})
    f.sellPrice:SetCopper(100);f.post.scripts.OnClick()
    eq(calls("postCommodity"),1);check(not f.review:IsShown())
end)

test("price-gap warning covers raised selling controls and keeps its skin color opaque",function()
    local f,row=selling(true)
    checkSellingOffers(row,{{unitPrice=250,quantity=1},{unitPrice=5000,quantity=20}})
    local level,skin=f:GetFrameLevel(),A.skin
    local face=f.review.surface
    local paint=face.SetColorTexture
    local ok,err=pcall(function()
        local color
        face.SetColorTexture=function(_,...)color={...}end
        A.skin={GetPanelColor=function()return .12,.15,.18,.2 end}
        A.RefreshSurface()
        eq(color[1],.12);eq(color[2],.15);eq(color[3],.18);eq(color[4],1)
        A.skin=skin
        for _,raised in ipairs({650,950})do
            f:SetFrameLevel(raised);f.sellPrice:SetCopper(250);f.post.scripts.OnClick()
            eq(f.review:GetFrameStrata(),f:GetFrameStrata())
            check(f.reviewShade:GetFrameLevel()>raised)
            check(f.review:GetFrameLevel()>f.reviewShade:GetFrameLevel())
            check(f.review.confirm:GetFrameLevel()>f.review:GetFrameLevel())
            check(f.review.cancel:GetFrameLevel()>f.review:GetFrameLevel())
            f.review.cancel.scripts.OnClick();eq(calls("postCommodity"),0)
        end
    end)
    face.SetColorTexture=paint;A.skin=skin;A.RefreshSurface();f:SetFrameLevel(level)
    check(ok,err)
end)

local function chooseSellingSort(f, name)
    f.sellSort.scripts.OnClick()
    for _, row in ipairs(A.actionMenu.rows) do
        if row:IsShown() and row.entry.text == name then row.scripts.OnClick(row); return end
    end
    error("Missing Selling sort: " .. name)
end

test("item-type sorting groups named bag items, preserves Shift ranges and reuses metadata",function()
    local bags={[0]={
        bagItem(101,1,"|Hitem:101|h[Zinc Flask]|h"),
        bagItem(10940,12,"|Hitem:10940|h[Herb]|h"),
        bagItem(102,1,"|Hitem:102|h[Amber Flask]|h"),
        bagItem(103,1,"|Hitem:103|h[Mystery]|h")}}
    withSellingBags(bags,function(f,refresh)
        local original=C_Item.GetItemInfoInstant
        local reads,ready=0,false
        C_Item.GetItemInfoInstant=function(id)
            reads=reads+1
            if id==103 and not ready then return end
            if id==10940 then return id,"Trade Goods","Herb" end
            return id,"Consumable","Flask"
        end
        local ok,err=pcall(function()
            eq(f.sellSort:GetText(),"Sort: Bag order")
            chooseSellingSort(f,"Item type");eq(f.headers[5]:GetText(),"Item type")
            eq(f.data[1].itemID,102);eq(f.data[2].itemID,101);eq(f.data[3].itemID,10940);eq(f.data[4].itemID,103)
            eq(f.rows[1].cells[5]:GetText(),"Flask");eq(f.rows[4].cells[5]:GetText(),"Unclassified")
            A.RefreshSuite();local count=reads
            for i=1,5 do A.RefreshSuite() end
            eq(reads,count)
            clickSellingRow(f,1);clickSellingRow(f,2,true);selectionRange(f,1,2)
            f.sellPrice:SetCopper(9876)
            chooseSellingSort(f,"Bag order");eq(f.data[1].itemID,101);eq(f.selected.itemID,102)
            eq(f.sellPrice:GetCopper(),9876);eq(#A.SellSelection().entries,2)
            chooseSellingSort(f,"Item type");ready=true;A.ItemDataLoaded(103,true);A.RefreshSuite()
            eq(f.data[2].itemID,103);eq(f.rows[2].cells[5]:GetText(),"Flask")
            A.OpenSuite("Home");A.OpenSuite("Selling");eq(f.sellSort:GetText(),"Sort: Item type")
            bags[0][1]=nil;refresh();eq(#f.data,3);eq(f.data[3].itemID,10940)
            eq(calls("search"),0);eq(calls("postItem")+calls("postCommodity"),0)
        end)
        C_Item.GetItemInfoInstant=original;check(ok,err)
    end)
end)

test("Selling sort shares header order, ranks priced items first and follows selling group changes",function()
    withSellingBags({[0]={bagItem(101),bagItem(10940,12),bagItem(102)}},function(f)
        local rule={minimum=0,normal=1,maximum=100000,cap=10,keep=0,expirations=0,duration=2}
        check(A.Profession:SaveGroup("Restocks",rule,T.key(102)))
        chooseSellingSort(f,"Selling group");eq(f.data[1].itemID,102);eq(f.rows[1].cells[5]:GetText(),"Restocks")
        eq(f.rows[2].cells[5]:GetText(),"Ungrouped")
        check(A.Profession:SaveGroup("Restocks",rule,T.key(101)));A.RefreshSuite();eq(f.data[3].itemID,10940)
        chooseSellingSort(f,"Largest quantity");eq(f.data[1].itemID,10940);eq(f.headers[5]:GetText(),"Source")
        f.headerButtons[2].scripts.OnClick();eq(f.data[3].itemID,10940);eq(f.sellSort:GetText(),"Sort: Smallest quantity")
        for _,row in ipairs(f.data) do
            row.livePriceAt=time();row.price=({[101]=25,[102]=50})[row.itemID]
        end
        chooseSellingSort(f,"Highest unit price");eq(f.data[1].itemID,102);eq(f.data[3].itemID,10940)
        M.pending={kind="post",state="waiting"};f.sellSort.scripts.OnClick();check(not A.actionMenu)
        f.headerButtons[1].scripts.OnClick();eq(A.FeatureState().sorts.Selling.field,"price");M.pending=nil
        eq(calls("search"),0);eq(calls("postItem")+calls("postCommodity"),0)
    end)
end)

test("Alchemy first groups actual Forever crafts, shared materials and recipes in a selectable range",function()
    local function item(id,name)return bagItem(id,1,"|Hitem:"..id.."|h["..name.."]|h")end
    local bags={[0]={item(101,"Unrelated gear"),item(3371,"Empty Vial"),item(2455,"Minor Mana Potion"),
        item(6370,"Blackmouth Oil"),item(765,"Silverleaf"),item(12958,"Recipe: Transmute Arcanite"),
        item(12360,"Arcanite Bar"),item(12363,"Arcane Crystal")}}
    withSellingBags(bags,function(f)
        A.BuiltinRecipes=T.builtinRecipes
        chooseSellingSort(f,"Alchemy first");eq(f.headers[5]:GetText(),"Alchemy");eq(#f.data,8)
        for i,id in ipairs({12360,6370,2455,12363,3371,765,12958,101}) do
            eq(f.data[i].itemID,id)
            eq(f.rows[i].cells[5]:GetText(),i<=3 and "Crafted" or i<=6 and "Material" or i==7 and "Recipe" or "Other")
        end
        clickSellingRow(f,1);clickSellingRow(f,3,true);selectionRange(f,1,3)
        f.headerButtons[5].scripts.OnClick();eq(f.data[1].itemID,12958);eq(f.data[8].itemID,101)
        chooseSellingSort(f,"Alchemy first");eq(#A.SellSelection().entries,3)
        A.OpenSuite("Home");A.OpenSuite("Selling");eq(f.sellSort:GetText(),"Sort: Alchemy first")
        eq(calls("search"),0);eq(calls("postItem")+calls("postCommodity"),0)
    end)
end)

test("Alchemy sorting includes new character recipes and reuses its packaged classification",function()
    withSellingBags({[0]={bagItem(101),bagItem(102),bagItem(10940,2)}},function(f,refresh)
        local p=A.Profession
        A.BuiltinRecipes={Alchemy={{s=9001,i=10940,r={{101,1}}}},Tailoring={{s=9002,i=102,r={{101,2}}}}}
        local old=p.DecodeDERecipe;local decoded=0
        p.DecodeDERecipe=function(self,raw)decoded=decoded+1;return old(self,raw)end
        local ok,err=pcall(function()
            A.RefreshSuite();eq(decoded,0)
            chooseSellingSort(f,"Alchemy first");eq(decoded,1)
            eq(f.data[1].itemID,10940);eq(f.data[2].itemID,101);eq(f.data[3].sellGroupLabel,"Other")
            local learned=A.FeatureState().recipes
            learned["9003"]={professionID=171,itemID=101,reagents={{id=102,quantity=1}}}
            A.recipeRevision=(A.recipeRevision or 0)+1;A.RefreshSuite()
            for _,row in ipairs(f.data) do eq(row.sellGroupLabel,row.itemID==102 and "Material" or "Crafted") end
            learned["9003"]=nil;A.recipeRevision=A.recipeRevision+1;A.RefreshSuite()
            eq(f.data[2].sellGroupLabel,"Material");eq(f.data[3].sellGroupLabel,"Other")
            refresh();A.RefreshSuite();eq(decoded,1);eq(calls("search"),0)
        end)
        p.DecodeDERecipe=old;check(ok,err)
    end)
end)
