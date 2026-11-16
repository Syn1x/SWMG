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
    local fields=f.sellPrice.fields
    fields[1]:SetText('12');fields[2]:SetText('34');fields[3]:SetText('56')
    eq(f.sellPrice:GetCopper(),123456)
    f.post.scripts.OnClick();eq(M.pending.price,123456);eq(M.pending.state,'review');eq(calls('postItem'),0)
    M:ClearTrade()
    for _,invalid in ipairs({'-1','1.5','abc','100'})do
        fields[2]:SetText(invalid);f.post.scripts.OnClick();check(not M.pending);check(not f.sellPrice:GetCopper())
    end
    f.sellPrice:SetCopper(99);eq(fields[1]:GetText(),'0');eq(fields[2]:GetText(),'0');eq(fields[3]:GetText(),'99')
    fields[1]:SetText('');fields[2]:SetText('');eq(f.sellPrice:GetCopper(),99)
    f.sellPrice:SetCopper(nil);f.post.scripts.OnClick();check(not M.pending)
end)
test('undercut posts selected gear at ten copper below fresh competitors only once',function()
    local f,row=selling();quote(row,12345);f.durationIndex=3
    f.undercutPost.scripts.OnClick()
    eq(M.pending.price,12335);eq(M.pending.quantity,1);eq(M.pending.duration,3);eq(M.pending.state,'waiting')
    eq(f.sellPrice:GetCopper(),12335);eq(calls('postItem'),1)
    local sent=last('postItem');eq(sent.args[4],12335);eq(sent.args[5],12335)
    f.undercutPost.scripts.OnClick();eq(calls('postItem'),1)
    eq(#A.features.ledger,0)
    T.event('AUCTION_HOUSE_AUCTION_CREATED',901);eq(#A.features.ledger,1);check(not M.pending)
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
test('undercut preserves server confirmation and below-vendor warning reviews',function()
    local f,row=selling();quote(row,3000)
    local original=C_AuctionHouse.PostItem
    C_AuctionHouse.PostItem=function(...)original(...);return true end
    f.undercutPost.scripts.OnClick();eq(M.pending.state,'serverReview');eq(calls('postItem'),1)
    M:Confirm();eq(calls('confirmPostItem'),1);C_AuctionHouse.PostItem=original
    f,row=selling();quote(row,3000)
    local getInfo=C_Item.GetItemInfo
    C_Item.GetItemInfo=function(...)local data={getInfo(...)};data[11]=5000;return unpack(data,1,17)end
    f.undercutPost.scripts.OnClick();eq(M.pending.state,'review');eq(calls('postItem'),0)
    check(M.status:find('below vendor',1,true));C_Item.GetItemInfo=getInfo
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
    local f,row=selling();f.sellPrice:SetCopper(1000);f.post.scripts.OnClick()
    T.bag(nil);T.event('BAG_UPDATE_DELAYED');M:RefreshDirtyBags()
    eq(#M.bags,1);eq(M.pending.row,row);check(M.bagsDirty)
    M:ClearTrade();M:RefreshDirtyBags();eq(#M.bags,0);check(not f.selected)
    A.OpenSuite('Scan');M.bagsDirty=true
    local reads,original=0,M.ReadBags;M.ReadBags=function(self,...)reads=reads+1;return original(self,...)end
    M:RefreshDirtyBags();eq(reads,0);M.ReadBags=original
    A.OpenSuite('Selling');check(not M.bagsDirty);eq(calls('postItem'),0)
end)

local function withSellStock(initial, fn)
    local original=C_AuctionHouse.GetAvailablePostCount;local count=initial
    C_AuctionHouse.GetAvailablePostCount=function()return count end
    local ok,why=xpcall(function()
        local f,row=selling(true)
        -- T.reset retains the built UI; initialize fresh session navigation.
        A.RestoreSuitePlace('Selling');A.SelectItemRow(row)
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
