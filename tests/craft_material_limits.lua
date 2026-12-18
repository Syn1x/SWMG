-- Integration coverage for generic recipe limits is kept separate from First Aid.
local T=...
local A,M,F,test,eq,check=T.A,T.M,T.scan,T.test,T.eq,T.check
local originalBags=A.BagSnapshot
local AH=C_AuctionHouse;local start,bid=AH.StartCommoditiesPurchase,AH.PlaceBid
local clicking=false
local function click(fn)
    clicking=true;local ok,why=pcall(fn);clicking=false;if not ok then error(why)end
end
AH.StartCommoditiesPurchase=function(...)check(clicking,'Recipe purchases require a click');return start(...)end
AH.PlaceBid=function(...)check(clicking,'Recipe item purchases require a click');return bid(...)end
local stock
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.options.conservative=false
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    A.craftMaterialOrder,A.craftMaterialReceipts=nil,nil;A.Profession.craftRun=nil
    stock={};A.BagSnapshot=function()return {counts=stock,items={},at=time()}end
    for _,id in ipairs({101,201,202})do T.setupItem(id,1,7,1)end
    M:Remember(T.key(101),'Potion',1000,200)
    F.listings(201,{{unitPrice=200,quantity=20},{unitPrice=1000000,quantity=80}},true,true)
    F.listings(202,{{unitPrice=50,quantity=100}},true,true)
    local r={id=11,key=T.key(101),itemID=101,link='item:101',name='Potion',profession='Alchemy',output=1,minimumOutput=1,
        ownerVerified=true,reagents={{id=201,quantity=1,name='Herb'},{id=202,quantity=1,name='Vial'}}}
    A.FeatureState().recipes['11']=r;A.Profession:Changed();A.OpenSuite('Crafting')
    for _=1,1000 do A.BackgroundTick();if not A.craftCatalogueJob then break end end
    A.SelectItemRow(A.suite.data[1]);A.suite.craftCount:SetText('100')
    return r
end
local function settle()
    for _=1,1000 do
        T.tick();A.BackgroundTick()
        local j=M.job
        if j and j.waiting then T.event(j.commodity and 'COMMODITY_SEARCH_RESULTS_UPDATED' or 'ITEM_SEARCH_RESULTS_UPDATED',j.commodity and j.key.itemID or j.key)end
        if M.pending or not M:Busy()then return end
    end
    error('Recipe material limit check did not settle')
end
local function checked(r,n)
    n=n or 100;A.suite.craftCount:SetText(tostring(n));check(A.CheckCraftMaterials(r,n));settle();return A.craftMaterialOrder
end
local function calls(name)local n=0;for _,c in ipairs(T.calls())do if c.name==name then n=n+1 end end;return n end
local function noPurchase()eq(calls('confirmPurchase'),0);eq(calls('buyItem'),0)end
local function buy()click(A.suite.craftMaterials.buy.scripts.OnClick)end

local function panelProgress()
    A.RefreshCraftMaterialControls(A.suite,M:Busy())
    return T.plain(A.suite.craftMaterials.purchaseProgress:GetText())
end

test('material progress keeps the original target, shows the next eligible tier, and counts only receipts',function()
    local r=reset();r.reagents={{id=201,quantity=1,name='Silk Cloth'}}
    A.SetCraftMaterialLimit(r,201,'2s 20c')
    F.listings(201,{{unitPrice=200,quantity=13},{unitPrice=250,quantity=4,numOwnerItems=4},
        {unitPrice=400,quantity=12}},true,true)
    local p=checked(r,25);eq(p.crafts,13);eq(p.entries[1].nextAboveLimit,400)
    local function counts(bought,left)
        local text=panelProgress()
        check(text:find('Bought '..bought..' of 25 ',1,true),text)
        check(text:find(left..' remaining',1,true),text)
        check(text:find('4s 00c each | Your limit 2s 20c',1,true),text)
    end
    counts(0,25);buy();T.event('COMMODITY_PRICE_UPDATED',200,2600);counts(0,25)
    T.event('COMMODITY_PURCHASE_SUCCEEDED');counts(13,12)
    T.event('COMMODITY_PURCHASE_SUCCEEDED');counts(13,12)
    F.listings(201,{{unitPrice=400,quantity=12}},true,true)
    p=checked(r,25);counts(13,12)
    check(not p.prepared);eq(calls('startPurchase'),1)
    F.listings(201,{{unitPrice=200,quantity=12},{unitPrice=500,quantity=15}},true,true)
    p=checked(r,25);check(not panelProgress():find('Next tier',1,true))
    buy();T.event('COMMODITY_PRICE_UPDATED',200,2400);T.event('COMMODITY_PURCHASE_SUCCEEDED')
    check(panelProgress():find('0 remaining',1,true))
    p=checked(r,25);check(panelProgress():find('Bought 0 of 25 ',1,true))
end)

test('a balanced multi-material order identifies the limiting ingredient and distinguishes missing stock',function()
    local r=reset()
    F.listings(201,{{unitPrice=200,quantity=25},{unitPrice=900,quantity=10}},true,true)
    F.listings(202,{{unitPrice=50,quantity=0},{unitPrice=400,quantity=25}},true,true)
    A.SetCraftMaterialLimit(r,202,'70c')
    local p=checked(r,25);check(not p.ready);local text=panelProgress()
    local vial=T.plain(A.ItemLabel(p.entries[2]))
    check(text:find('Bought 0 of 25 '..vial..' | 25 remaining',1,true),text)
    check(text:find('4s 00c each | Your limit 0s 70c',1,true),text)
    check(not p.entries[1].nextAboveLimit)
    F.listings(202,{},true,true)
    p=checked(r,25);check(not p.ready);check(not panelProgress():find('Next tier',1,true))
    A.suite.craftCount:SetText('2');panelProgress();check(not A.suite.craftMaterials.purchaseProgress:IsShown())
    noPurchase()
end)

test('recipe Auto limits exclude expensive tiers and balance every material to complete crafts',function()
    local r=reset();local p=checked(r)
    eq(p.target,100);eq(p.requestedCrafts,100);eq(p.crafts,20);eq(p.output,20)
    eq(p.entries[1].unitMaximum,220);eq(p.entries[2].unitMaximum,70)
    eq(p.entries[1].required,20);eq(p.entries[2].need,20);eq(p.entries[2].cost,1000)
    eq(A.CraftMaterialTotals(p),5000);eq(p.prepared.quote.quantity,20)
    check(p.status:find('20 / 100 crafts',1,true));eq(calls('startPurchase'),0);noPurchase()
    for _,e in ipairs(p.entries)do check(not e.safeResult)end
end)

test('Check prices recalculates Auto for Black Lotus after a price drop and a batch size change',function()
    local r=reset()
    F.listings(201,{{unitPrice=200097,quantity=100}},true,true)
    local ui=A.suite.craftMaterials
    A.suite.craftCount:SetText('36');ui.check.scripts.OnClick();settle()
    eq(ui.rows[1].limit:GetText(),'20g 1s 17c')
    F.listings(201,{{unitPrice=125099,quantity=49},{unitPrice=125599,quantity=60}},true,true)
    for _,n in ipairs({20,15})do
        A.suite.craftCount:SetText(tostring(n));ui.check.scripts.OnClick();settle()
        local e=A.craftMaterialOrder.entries[1]
        eq(e.unitMaximum,125119);eq(e.cost,125099*n)
        eq(ui.rows[1].limit:GetText(),'12g 51s 19c')
    end
    eq(calls('startPurchase'),0);noPurchase()
end)

test('manual limits stay fixed even when typed to match Auto and clear back to live pricing',function()
    local r=reset();checked(r,10)
    local box=A.suite.craftMaterials.rows[1].limit
    eq(box:GetText(),'2s 20c');box.scripts.OnTextChanged(box,true)
    F.listings(201,{{unitPrice=300,quantity=100}},true,true)
    F.listings(202,{{unitPrice=44,quantity=100}},true,true)
    local p=checked(r,15)
    eq(p.entries[1].unitMaximum,220);eq(p.entries[2].unitMaximum,64);check(not p.ready)
    box:SetText('');box.scripts.OnTextChanged(box,true)
    eq(A.CraftMaterialLimitText(r,201),'Auto')
    p=checked(r,15);eq(p.entries[1].unitMaximum,320);eq(p.entries[1].cost,4500)
    A.SetCraftMaterialLimit(r,201,'1s');A.SetCraftMaterialLimit(r,201,'Auto')
    p=checked(r,15);eq(p.entries[1].unitMaximum,320);noPurchase()
end)

test('Auto ignores own stock and clears stale prices when no units are buyable',function()
    local r=reset();checked(r,5)
    local owned={unitPrice=10,quantity=50,containsOwnerItem=true,numOwnerItems=50}
    F.listings(201,{owned,{unitPrice=175,quantity=5}},true,true)
    local p=checked(r,5);eq(p.entries[1].unitMaximum,195);eq(p.entries[1].cost,875)
    F.listings(201,{owned},true,true)
    p=checked(r,5);eq(p.entries[1].unitMaximum,nil);eq(A.CraftMaterialLimitText(r,201),'Auto')
    check(not p.ready);eq(calls('startPurchase'),0);noPurchase()
end)

test('recipe Auto chooses a cheaper live ask than its saved estimate',function()
    local r=reset();M:Remember(T.key(201),'Herb',300,100)
    local p=checked(r);eq(p.entries[1].unitMaximum,220);eq(p.crafts,20);noPurchase()
end)

test('recipe price limits are independently editable in gold silver and copper',function()
    local r=reset();A.SetCraftMaterialLimit(r,201,'1g 2s 3c');A.SetCraftMaterialLimit(r,202,'75c')
    local p=checked(r);eq(p.entries[1].unitMaximum,10203);eq(p.entries[2].unitMaximum,75)
    eq(p.crafts,20);eq(p.prepared.total,4000);noPurchase()
end)

test('recipe zero negative malformed and fractional limits never become unlimited',function()
    for _,text in ipairs({'0','0c','-1s','2.5s','nonsense','1s 2','1000000000001c'})do
        local r=reset();A.SetCraftMaterialLimit(r,201,text)
        check(not A.CheckCraftMaterials(r,100));eq(calls('search'),0);noPurchase()
        check(M.status:find('positive Max/unit',1,true))
        A.RefreshCraftMaterialControls(A.suite,false);check(A.suite.craftMaterials.status:GetText():find('positive Max/unit',1,true))
    end
end)

test('recipe capped batches ignore owned stock and reserve nothing until purchased',function()
    local r=reset();stock[A.Key(T.key(201))]=5;stock[A.Key(T.key(202))]=100
    local p=checked(r);eq(p.crafts,20);eq(p.entries[1].need,20);eq(p.entries[2].need,20)
    local order=A.FeatureState().craftShopping.orders[p.reservationKey]
    check(not order);eq(p.entries[1].bags,5);eq(p.entries[2].bags,100);noPurchase()
end)

test('owned materials cannot hide a lack of buyable stock within the requested price limit',function()
    local r=reset();stock[A.Key(T.key(201))]=5;A.SetCraftMaterialLimit(r,201,'1c')
    local p=checked(r);check(not p.ready and not p.prepared);eq(p.entries[1].need,100);noPurchase()
end)

test('recipe batch sizing respects reagent ratios and minimum output',function()
    local r=reset();r.minimumOutput=3;r.output=3;r.reagents[1].quantity=3;r.reagents[2].quantity=2
    stock[A.Key(T.key(201))]=2
    local p=checked(r);eq(p.requestedCrafts,34);eq(p.crafts,6);eq(p.output,18)
    eq(p.entries[1].need,18);eq(p.entries[2].need,12);noPurchase()
end)

test('recipe failed searches cannot be treated as verified zero stock for a smaller batch',function()
    local r=reset();stock[A.Key(T.key(201))]=5
    local search=M.Search;M.Search=function(self,key,callback,internal)
        if key.itemID==201 then callback(nil,'Test query failed');return end
        return search(self,key,callback,internal)
    end
    local ok,why=pcall(function()local p=checked(r);check(not p.ready and not p.prepared);check(p.status:find('query failed',1,true));noPurchase()end)
    M.Search=search;check(ok,why)
end)

test('recipe caps buy a balanced partial batch and do not spend leftover approval on more stock',function()
    local r=reset();local p=checked(r);buy();eq(M.pending.quantity,20)
    F.listings(201,{{unitPrice=100,quantity=100}},true,true)
    T.event('COMMODITY_PRICE_UPDATED',100,2000);eq(calls('confirmPurchase'),1)
    T.event('COMMODITY_PURCHASE_SUCCEEDED');settle()
    eq(p.entries[1].need,0);eq(p.entries[1].approvedQuantity,0);eq(p.prepared.entry.key.itemID,202);eq(p.prepared.quote.quantity,20)
    buy();T.event('COMMODITY_PRICE_UPDATED',50,1000);T.event('COMMODITY_PURCHASE_SUCCEEDED')
    eq(p.spent,3000);check(not p.auto);eq(calls('startPurchase'),2)
    check(p.status:find('20 of 100 crafts covered',1,true));eq(p.entries[2].incoming,20)
end)

test('recipe caps reject a high price tier hidden by the average final quote',function()
    local r=reset();local p=checked(r);buy()
    F.listings(201,{{unitPrice=100,quantity=10},{unitPrice=300,quantity=10}},true,true)
    T.event('COMMODITY_PRICE_UPDATED',200,4000)
    check(not M.pending and not p.auto);eq(p.spent,0);noPurchase();check(M.status:find('price limit',1,true))
end)

test('recipe caps pause a later ingredient when its eligible stock shrinks',function()
    local r=reset();local p=checked(r);buy()
    T.event('COMMODITY_PRICE_UPDATED',200,4000)
    F.listings(202,{{unitPrice=50,quantity=10},{unitPrice=1000000,quantity=100}},true,true)
    T.event('COMMODITY_PURCHASE_SUCCEEDED');settle()
    eq(p.spent,4000);check(not p.auto and not p.prepared);eq(calls('startPurchase'),1)
    eq(p.entries[2].need,20);buy();eq(calls('startPurchase'),1)
    local text=panelProgress();check(text:find(T.plain(A.ItemLabel(p.entries[2])),1,true),text)
end)

test('recipe limit edits revoke the prepared purchase without starting another search',function()
    local r=reset();local p=checked(r);local searches=calls('search')
    local row=A.suite.craftMaterials.rows[1];row.limit:SetText('1s');row.limit.scripts.OnTextChanged(row.limit,true)
    check(not p.ready and not p.auto and not p.prepared);eq(calls('search'),searches)
    check(A.suite.craftMaterials.status:GetText():find('Material limit changed',1,true))
    buy();eq(calls('startPurchase'),0);noPurchase()
end)

test('recipe limit edits also reject an outstanding server quote',function()
    local r=reset();local p=checked(r);buy();A.SetCraftMaterialLimit(r,201,'1s')
    T.event('COMMODITY_PRICE_UPDATED',200,4000);check(not M.pending and not p.auto);eq(p.spent,0);noPurchase()
end)

test('recipe edited Auto drafts are not overwritten by delayed search results',function()
    local r=reset();check(A.CheckCraftMaterials(r,100));A.SetCraftMaterialLimit(r,201,'99c');settle()
    eq(A.CraftMaterialLimitText(r,201),'99c');check(not A.craftMaterialOrder.ready);noPurchase()
end)

test('recipe limit drafts stay separate across recipes and reset at market scope changes',function()
    local r=reset();A.SetCraftMaterialLimit(r,201,'9c')
    local other={id=12,key=r.key,reagents=r.reagents,output=1,minimumOutput=1}
    eq(A.CraftMaterialLimitText(other,201),'Auto');A.SetCraftMaterialLimit(other,201,'8c')
    eq(A.CraftMaterialLimitText(r,201),'9c');local scope=M.scope;M.scope=M.scope..'/other'
    eq(A.CraftMaterialLimitText(r,201),'Auto');M.scope=scope;noPurchase()
end)

test('recipe cap drafts are bounded and warm panel refreshes do not query the auction house',function()
    local r=reset();local p=checked(r);local searches=calls('search')
    for _=1,50 do A.RefreshCraftMaterialControls(A.suite,false)end
    eq(A.craftMaterialOrder,p);eq(calls('search'),searches)
    for i=1,150 do local other={id=i,key=r.key,reagents=r.reagents};A.SetCraftMaterialLimit(other,201,'1c')end
    eq(#A.craftMaterialLimits.order,100);noPurchase()
end)

test('recipe caps permit explicitly quoted indivisible stack extras without lifting the unit limit',function()
    local r=reset();r.reagents={{id=201,quantity=1}};T.setupItem(201,1,4,1)
    F.listings(201,{{auctionID=21,buyoutAmount=400,quantity=2,itemLink='item:201'},
        {auctionID=22,buyoutAmount=600,quantity=3,itemLink='item:201'},
        {auctionID=23,buyoutAmount=1000000,quantity=1,itemLink='item:201'}},false,true)
    local p=checked(r,4);eq(p.crafts,4);eq(p.entries[1].quote.quantity,5);eq(p.entries[1].quote.extra,1)
    buy();eq(calls('buyItem'),1);T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',21)
    F.listings(201,{{auctionID=22,buyoutAmount=600,quantity=3,itemLink='item:201'}},false,true);settle()
    buy();eq(calls('buyItem'),2);T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',22)
    eq(p.spent,1000);eq(p.entries[1].incoming,5);check(not p.auto)
    check(panelProgress():find('4 needed | 1 extra',1,true))
end)

test('recipe incomplete final commodity depth cannot approve a purchase',function()
    local r=reset();local p=checked(r);buy()
    F.listings(201,{{unitPrice=200,quantity=20}},true,false)
    T.event('COMMODITY_PRICE_UPDATED',200,4000);noPurchase();check(not M.pending and not p.auto)
end)

local function finishLimitedBatch(r)
    local p=checked(r)
    for _=1,2 do
        local q=p.prepared.quote;buy();T.event('COMMODITY_PRICE_UPDATED',q.highest,q.cost)
        T.event('COMMODITY_PURCHASE_SUCCEEDED');settle()
    end
    check(not p.auto);eq(p.crafts,20)
    F.listings(201,{{unitPrice=300,quantity=80}},true,true)
    F.listings(202,{{unitPrice=50,quantity=80}},true,true)
    return p
end
local function review()
    check(A.ReviewCraftRemainder());settle();return A.craftMaterialOrder
end
local function readyToBuy()
    local ui=A.suite.craftMaterials
    eq(ui.buy:GetText(),'Buy now');check(ui.buy.enabled);check(not ui.remainder:IsShown())
end

test('default recipe tolerance accepts exactly twenty copper above the live lowest price',function()
    local r=reset();M:Remember(T.key(201),'Herb',100,100)
    F.listings(201,{{unitPrice=100,quantity=5},{unitPrice=120,quantity=5},{unitPrice=121,quantity=90}},true,true)
    local p=checked(r);eq(p.entries[1].unitMaximum,120);eq(p.crafts,10);eq(p.entries[1].cost,1100)
    eq(p.entries[2].need,10);eq(calls('startPurchase'),0);noPurchase()
end)

test('Auto follows a higher live ask only when Check prices runs again',function()
    local r=reset();M:Remember(T.key(201),'Herb',100,100)
    F.listings(201,{{unitPrice=121,quantity=100}},true,true)
    local p=checked(r);eq(p.entries[1].unitMaximum,141);eq(p.entries[1].cost,12100)
    F.listings(201,{{unitPrice=180,quantity=100}},true,true)
    A.RefreshSuite();eq(p.entries[1].unitMaximum,141);eq(A.CraftMaterialLimitText(r,201),'1s 41c')
    p=checked(r);eq(p.entries[1].unitMaximum,200);eq(p.entries[1].cost,18000);noPurchase()
end)

test('explicit recipe ceilings do not receive an extra automatic twenty copper allowance',function()
    local r=reset();A.SetCraftMaterialLimit(r,201,'2s')
    F.listings(201,{{unitPrice=201,quantity=100}},true,true)
    local p=checked(r);eq(p.entries[1].unitMaximum,200);check(not p.ready);noPurchase()
end)
test('fractional stack prices never round the automatic tolerance above twenty copper',function()
    local r=reset();r.reagents={{id=201,quantity=1}};T.setupItem(201,1,4,1)
    F.listings(201,{{auctionID=25,buyoutAmount=201,quantity=2,itemLink='item:201'},
        {auctionID=26,buyoutAmount=121,quantity=1,itemLink='item:201'}},false,true)
    local p=checked(r,3);eq(p.entries[1].unitMaximum,120);eq(p.crafts,2);noPurchase()
end)

test('remainder review quotes unbought materials without raising limits reserving more or buying',function()
    local r=reset();local old=finishLimitedBatch(r);local buys=calls('startPurchase')
    check(A.CanReviewCraftRemainder(old));A.RefreshSuite();check(A.suite.craftMaterials.remainder:IsShown())
    local p=review();check(p.priceReview and p.ready and p.prepared)
    eq(p.entries[1].need,80);eq(p.entries[1].unitMaximum,300);eq(A.CraftMaterialTotals(p),28000)
    eq(A.CraftMaterialLimitText(r,201),'2s 20c');eq(calls('startPurchase'),buys)
    eq(A.FeatureState().craftShopping.orders[p.reservationKey].amounts[A.Key(T.key(201))],20)
    readyToBuy();check(not A.suite.craftMaterials.rows[1].limit.enabled)
    local text=T.plain(A.suite.craftMaterials.status:GetText())
    check(text:find(A.PlainMoney(28000),1,true));check(text:find(A.PlainMoney(220),1,true))
    check(text:find('Buy now',1,true))
end)

test('checking the remaining batch refreshes only Auto and preserves confirmed purchases',function()
    local r=reset();local old=finishLimitedBatch(r);local starts=calls('startPurchase')
    local p=checked(r)
    eq(p.spent,old.spent);eq(p.entries[1].purchased,20);eq(p.entries[1].need,80)
    eq(p.entries[1].unitMaximum,320);eq(A.CraftMaterialTotals(p),28000)
    eq(calls('startPurchase'),starts)
end)

test('leaving a reviewed recipe alone keeps its manual limits and purchased quantity',function()
    local r=reset();A.SetCraftMaterialLimit(r,201,'2s 20c')
    local old=finishLimitedBatch(r);local starts=calls('startPurchase')
    review();readyToBuy();T.advance(31);A.RefreshSuite()
    eq(calls('startPurchase'),starts);check(not A.suite.craftMaterials.buy.enabled)
    local p=checked(r);eq(A.CraftMaterialTotals(p),0);eq(p.spent,old.spent);eq(p.entries[1].purchased,20)
    eq(p.entries[1].unitMaximum,220);eq(A.CraftMaterialLimitText(r,201),'2s 20c')
    check(A.CanReviewCraftRemainder(p));buy();eq(calls('startPurchase'),starts)
end)

test('approving a remainder buys only its reviewed quantity and locks its higher limits',function()
    local r=reset();finishLimitedBatch(r);local p=review();local starts=calls('startPurchase')
    readyToBuy();buy();eq(calls('startPurchase'),starts+1);eq(M.pending.quantity,80);check(not p.priceReview)
    eq(A.CraftMaterialLimitText(r,201),'2s 20c');eq(p.entries[1].unitMaximum,300);eq(p.approvedRemaining,28000)
    T.event('COMMODITY_PRICE_UPDATED',300,24000);T.event('COMMODITY_PURCHASE_SUCCEEDED');settle()
    eq(p.entries[1].incoming,100);eq(p.prepared.quote.quantity,80)
    buy();T.event('COMMODITY_PRICE_UPDATED',50,4000);T.event('COMMODITY_PURCHASE_SUCCEEDED')
    eq(p.spent,33000);check(not p.auto);check(not A.CanReviewCraftRemainder(p))
end)

test('a price increase after remainder approval still rejects the server purchase',function()
    local r=reset();finishLimitedBatch(r);local p=review();readyToBuy();buy();local confirmations=calls('confirmPurchase')
    F.listings(201,{{unitPrice=301,quantity=80}},true,true)
    T.event('COMMODITY_PRICE_UPDATED',301,24080)
    eq(calls('confirmPurchase'),confirmations);check(not M.pending and not p.auto);eq(p.spent,5000)
end)

test('target and recipe limit changes invalidate an unapproved remainder',function()
    for _,change in ipairs({function(r)A.suite.craftCount:SetText('200')end,
        function(r)A.SetCraftMaterialLimit(r,201,'1s')end})do
        local r=reset();finishLimitedBatch(r);local p=review();local starts=calls('startPurchase')
        readyToBuy();change(r);buy();eq(calls('startPurchase'),starts);check(p.priceReview)
        check(A.CraftMaterialLimitText(r,201)~='3s')
    end
end)

test('stale remainder quotes cannot approve or silently raise saved limits',function()
    local r=reset();finishLimitedBatch(r);local p=review();readyToBuy();local starts=calls('startPurchase');T.advance(61)
    buy();eq(calls('startPurchase'),starts);eq(A.CraftMaterialLimitText(r,201),'2s 20c');check(not p.ready)
end)

test('remainder proposals exceeding available gold cannot enable a purchase',function()
    local r=reset();finishLimitedBatch(r);F.listings(201,{{unitPrice=1000000,quantity=80}},true,true)
    local starts=calls('startPurchase');local p=review();check(not p.ready and not p.prepared)
    local ui=A.suite.craftMaterials
    eq(ui.buy:GetText(),'Not enough gold');check(not ui.buy.enabled)
    local reason=T.plain(ui.status:GetText())
    check(reason:find(A.PlainMoney(80004000),1,true),reason);check(reason:find(A.PlainMoney(GetMoney()),1,true),reason)
    buy();eq(calls('startPurchase'),starts);eq(A.CraftMaterialLimitText(r,201),'2s 20c')
    check(not A.suite.craftMaterials.buy.enabled);check(not A.suite.craftMaterials.remainder:IsShown())
end)

test('material funding uses the whole remaining order and recovers safely at the exact balance',function()
    local r=reset();local original=GetMoney;local gold=1249
    GetMoney=function()return gold end
    local ui=A.suite.craftMaterials
    A.SetCraftMaterialLimit(r,201,'1c');checked(r,5);local p=review()
    eq(p.goldRequired,1250);eq(ui.buy:GetText(),'Not enough gold');check(not ui.buy.enabled)
    gold=1250;T.event('PLAYER_MONEY');A.eventFrame.scripts.OnUpdate(A.eventFrame,1)
    eq(ui.buy:GetText(),'Recheck prices');check(not ui.buy.enabled)
    ui.check.scripts.OnClick();settle();readyToBuy()
    gold=1249;T.event('PLAYER_MONEY');A.eventFrame.scripts.OnUpdate(A.eventFrame,1)
    eq(ui.buy:GetText(),'Not enough gold');check(not ui.buy.enabled)
    gold=1250;T.event('PLAYER_MONEY');A.eventFrame.scripts.OnUpdate(A.eventFrame,1)
    readyToBuy();eq(calls('startPurchase'),0);noPurchase()
    GetMoney=original
end)

test('an empty cheap tier can be explicitly reviewed without any automatic higher-price purchase',function()
    local r=reset();A.SetCraftMaterialLimit(r,201,'1c');F.listings(201,{{unitPrice=300,quantity=100}},true,true)
    local old=checked(r);check(not old.ready)
    local p=review();check(p.priceReview and p.ready);eq(p.entries[1].need,100)
    eq(A.CraftMaterialLimitText(r,201),'1c');eq(calls('startPurchase'),0);noPurchase()
end)


test('crafting buys a fresh above-limit quote directly from Review remainder',function()
    local r=reset();local ui=A.suite.craftMaterials
    A.SetCraftMaterialLimit(r,201,'1c');A.suite.craftCount:SetText('5');A.RefreshSuite()
    check(not ui.remainder:IsShown());ui.remainder.scripts.OnClick();eq(calls('search'),0)
    ui.check.scripts.OnClick();settle();check(not ui.buy.enabled)
    local searches=calls('search')
    eq(ui.remainder:GetText(),'Review remainder');check(ui.remainder:IsShown() and ui.remainder.enabled)
    F.listings(201,{{unitPrice=205,quantity=5}},true,true)
    ui.remainder.scripts.OnClick();settle();readyToBuy()
    eq(calls('search'),searches+2);eq(calls('startPurchase'),0)
    eq(A.CraftMaterialTotals(A.craftMaterialOrder),1275)
    check(T.plain(ui.status:GetText()):find(A.PlainMoney(1275),1,true))
    buy();eq(M.pending.quantity,5);eq(calls('startPurchase'),1);eq(calls('search'),searches+2)
    eq(A.CraftMaterialLimitText(r,201),'1c');eq(A.craftMaterialOrder.approvedRemaining,1275)
    eq(A.craftMaterialOrder.entries[1].unitMaximum,205)
end)

test('an above-limit second ingredient is flagged and an expired review must be rechecked',function()
    local r=reset();A.SetCraftMaterialLimit(r,202,'30c');checked(r,5)
    local p=review();readyToBuy();check(T.plain(A.CraftPriceReviewText(p)):find('Vial',1,true))
    T.advance(31);A.RefreshSuite();local ui=A.suite.craftMaterials;check(not ui.buy.enabled)
    check(T.plain(ui.status:GetText()):find('Quote expired',1,true))
    buy();eq(calls('startPurchase'),0)
    ui.check.scripts.OnClick();settle();readyToBuy();eq(calls('startPurchase'),0)
end)

test('a reviewed remainder back within its original limits is immediately buyable',function()
    local r=reset();finishLimitedBatch(r)
    F.listings(201,{{unitPrice=220,quantity=80}},true,true)
    local ui=A.suite.craftMaterials
    eq(ui.remainder:GetText(),'Review remainder');ui.remainder.scripts.OnClick();settle()
    readyToBuy()
    local starts=calls('startPurchase');buy();eq(calls('startPurchase'),starts+1);eq(M.pending.quantity,80)
end)

test('missing ingredient explains a blocked market quote and recheck recovers without returning to limits',function()
    local r=reset();local ui=A.suite.craftMaterials
    A.SetCraftMaterialLimit(r,201,'1c');F.listings(202,{},true,true)
    A.suite.craftCount:SetText('3');ui.check.scripts.OnClick();settle()
    ui.remainder.scripts.OnClick();settle()
    check(not ui.buy.enabled);eq(ui.buy:GetText(),'No quote')
    check(T.plain(ui.status:GetText()):find('Vial',1,true));eq(ui.check:GetText(),'Recheck market prices')
    F.listings(202,{{unitPrice=50,quantity=3}},true,true);ui.check.scripts.OnClick();settle()
    readyToBuy();eq(A.CraftMaterialTotals(A.craftMaterialOrder),750)
    T.advance(61);A.RefreshSuite();check(not ui.buy.enabled);eq(ui.buy:GetText(),'Quote expired')
    ui.check.scripts.OnClick();settle();readyToBuy();eq(calls('startPurchase'),0)
    eq(A.CraftMaterialLimitText(r,201),'1c')
end)

test('cold ingredient metadata finishes loading within the same market price check',function()
    local r=reset();A.SetCraftMaterialLimit(r,201,'1c');checked(r,5)
    local info=AH.GetItemKeyInfo;local readyAt=GetTime()+2
    AH.GetItemKeyInfo=function(k)if k.itemID==202 and GetTime()<readyAt then return nil end;return info(k)end
    local ui=A.suite.craftMaterials
    ui.remainder.scripts.OnClick();eq(M.job.kind,'searchMetadata');settle();AH.GetItemKeyInfo=info
    readyToBuy();eq(calls('startPurchase'),0)
end)

test('a profitable recipe remains actionable when its freshly quoted materials remove it from results',function()
    local r=reset();A.SetCraftMaterialLimit(r,201,'1c')
    M:Remember(T.key(201),'Herb',2,50);M:Remember(T.key(202),'Vial',3,50)
    A.FeatureState().filters.craftProfitOnly=true;A.RefreshSuite()
    A.SelectItemRow(A.suite.data[1]);A.suite.craftCount:SetText('5')
    F.listings(201,{{unitPrice=2000,quantity=50}},true,true)
    local ui=A.suite.craftMaterials;ui.check.scripts.OnClick();settle()
    A.RefreshSuite();eq(#A.suite.data,0);check(A.suite.selected);check(ui.remainder.enabled)
    ui.remainder.scripts.OnClick();settle();readyToBuy()
    eq(A.CraftMaterialTotals(A.craftMaterialOrder),10250);eq(calls('startPurchase'),0)
    buy();eq(M.pending.quantity,5);eq(calls('startPurchase'),1);check(not A.craftMaterialOrder.priceReview)
end)

test('delayed programmatic price-field notifications keep a remainder proposal actionable',function()
    local r=reset();finishLimitedBatch(r);local starts,confirmed=calls('startPurchase'),calls('confirmPurchase');local p=review()
    local revision=p.limits.revision
    local fields=A.suite.craftMaterials.rows
    -- WoW may deliver OnTextChanged after SetText's render guard has ended.
    for _,row in ipairs(fields)do if row.data then row.limit.scripts.OnTextChanged(row.limit,false)end end
    eq(p.limits.revision,revision);check(p.ready and p.prepared and p.priceReview)
    eq(A.suite.craftMaterials.plan,p);check(A.suite.craftMaterials.buy.enabled)
    eq(A.suite.craftMaterials.buy:GetText(),'Buy now')
    eq(A.CraftMaterialLimitText(r,201),'2s 20c');eq(calls('startPurchase'),starts);eq(calls('confirmPurchase'),confirmed)
    readyToBuy();buy();check(M.pending);eq(M.pending.quantity,80)
end)

test('programmatic repaint after a price check does not revoke its live totals',function()
    local r=reset();local p=checked(r);local searches=calls('search')
    for _,row in ipairs(A.suite.craftMaterials.rows)do if row.data then row.limit.scripts.OnTextChanged(row.limit,false)end end
    A.RefreshSuite();eq(A.suite.craftMaterials.plan,p);check(p.ready and p.prepared)
    check(A.suite.craftMaterials.buy.enabled);eq(calls('search'),searches);noPurchase()
end)

local function withLimitTip(index,fn)
    local original,tip=GameTooltip,T.widget()
    tip.SetOwner=function(self,owner)self.owner=owner end
    tip.IsOwned=function(self,owner)return self.owner==owner end
    tip.ClearLines=function(self)self.lines={}end
    tip.AddLine=function(self,left)self.lines[#self.lines+1]=T.plain(left)end
    tip.AddDoubleLine=function(self,left,right)self:AddLine(left.." | "..right)end
    local box=A.suite.craftMaterials.rows[index].limit
    GameTooltip=tip;box.scripts.OnEnter(box)
    local function text()return table.concat(tip.lines,"\n")end
    check(tip:IsShown());fn(box,text)
    box.scripts.OnLeave(box);GameTooltip=original
    check(not tip:IsShown());check(not box.wheelEnabled)
end

test('Max/unit shows only planned units, combines equal prices and includes a partial final tier',function()
    local r=reset()
    F.listings(201,{{unitPrice=100,quantity=3,numOwnerItems=1,containsOwnerItem=true},
        {unitPrice=100,quantity=3},{unitPrice=120,quantity=30},{unitPrice=121,quantity=90}},true,true)
    local plan=checked(r,12);local searches=calls('search')
    eq(plan.entries[1].cost,1340)
    eq(T.plain(A.suite.craftMaterials.rows[1].average:GetText()),'~1s 12c')
    withLimitTip(1,function(_,text)
        check(text():find('Automatic max/unit | 1s 20c',1,true),text())
        check(text():find('5 x 1s 00c | 5s 00c',1,true))
        check(text():find('7 x 1s 20c | 8s 40c',1,true))
        check(not text():find('1s 21c',1,true))
        check(text():find('Total for 12 | '..A.PlainMoney(plan.entries[1].cost),1,true))
        check(text():match('Average per item | ~1s 12c$'),text())
    end)
    eq(calls('search'),searches);eq(calls('startPurchase'),0);noPurchase()
end)

test('Max/unit ends with the weighted unit average across the entire order',function()
    local r=reset()
    A.SetCraftMaterialLimit(r,201,'13g')
    F.listings(201,{{unitPrice=125000,quantity=10},{unitPrice=126000,quantity=5},
        {unitPrice=128000,quantity=30},{unitPrice=135000,quantity=50}},true,true)
    local p=checked(r,20)
    eq(p.entries[1].cost,2520000)
    local row=A.suite.craftMaterials.rows[1]
    eq(row.limit:GetText(),'13g')
    eq(row.average:GetText(),A.ColorMoney('12g 60s'))
    eq(row.cost:GetText(),A.ColorMoney('252g'))
    withLimitTip(1,function(_,text)
        check(text():match('Total for 20 | 252g 00s 00c\nAverage per item | 12g 60s 00c$'),text())
    end)
    noPurchase()
end)

test('Max/unit reflects a balanced partial batch and invalidates on manual edits',function()
    local r=reset();local plan=checked(r)
    eq(plan.crafts,20)
    withLimitTip(2,function(box,text)
        check(text():find('20 x '..A.PlainMoney(50)..' | '..A.PlainMoney(1000),1,true),text())
        check(text():find('20 of 100 crafts',1,true))
        box:SetText('1g');box.scripts.OnTextChanged(box,true)
        check(text():find('Manual max/unit',1,true));check(text():find('Check prices',1,true))
        eq(A.suite.craftMaterials.rows[2].average:GetText(),'--')
        check(not text():find('Average per item',1,true))
        check(not text():find('Total for',1,true))
    end)
    noPurchase()
end)

test('Max/unit shows reviewed stock only for unbought units and removes purchased rows',function()
    local r=reset();finishLimitedBatch(r);local p=review()
    eq(T.plain(A.suite.craftMaterials.rows[1].average:GetText()),'3s')
    withLimitTip(1,function(_,text)
        check(text():find('Reviewed max/unit | 3s 00c',1,true))
        check(text():find('80 x 3s 00c | 2g 40s 00c',1,true))
        check(text():match('Average per item | 3s 00c$'))
        check(not text():find('Total for 100',1,true))
    end)
    buy();T.event('COMMODITY_PRICE_UPDATED',300,24000);T.event('COMMODITY_PURCHASE_SUCCEEDED');settle()
    eq(p.entries[1].need,0)
    withLimitTip(1,function(_,text)
        eq(A.suite.craftMaterials.rows[1].average:GetText(),'--')
        check(text():find('No more needed',1,true));check(not text():find('Total for',1,true))
        check(not text():find('Average per item',1,true))
    end)
end)

test('Avg/unit follows the checked batch and never shows a stale or saved average',function()
    local r=reset()
    local ui=A.suite.craftMaterials
    local label=ui.rows[1].average
    eq(label:GetText(),'--')
    F.listings(201,{{unitPrice=100,quantity=5},{unitPrice=120,quantity=20}},true,true)
    checked(r,10)
    eq(T.plain(label:GetText()),'1s 10c')
    local searches=calls('search')
    A.suite.craftCount:SetText('5');A.RefreshSuite()
    eq(label:GetText(),'--');eq(calls('search'),searches)
    ui.check.scripts.OnClick();settle()
    eq(T.plain(label:GetText()),'1s')
    F.listings(201,{},true,true)
    ui.check.scripts.OnClick();settle()
    eq(label:GetText(),'--');eq(calls('startPurchase'),0);noPurchase()
end)

test('Avg/unit uses the balanced quantity when a different material limits the batch',function()
    local r=reset()
    F.listings(201,{{unitPrice=100,quantity=4},{unitPrice=120,quantity=20}},true,true)
    F.listings(202,{{unitPrice=30,quantity=5}},true,true)
    local plan=checked(r,20);eq(plan.crafts,5)
    local rows=A.suite.craftMaterials.rows
    eq(rows[1].buy:GetText(),'5');eq(T.plain(rows[1].average:GetText()),'1s 4c')
    eq(T.plain(rows[2].average:GetText()),'30c');noPurchase()
end)

test('Max/unit scrolls all planned levels without scrolling the panel or triggering a new search',function()
    local r=reset();local rows={}
    for i=1,17 do rows[i]={unitPrice=100+i,quantity=1} end
    F.listings(201,rows,true,true)
    local p=checked(r,17);local searches=calls('search')
    local ui=A.suite.craftMaterials;local offset=ui.offset
    withLimitTip(1,function(box,text)
        check(box.wheelEnabled);check(text():find('1 / 3',1,true))
        check(text():match('Average per item | 1s 09c$'))
        box.scripts.OnMouseWheel(box,-1);check(text():find('2 / 3',1,true))
        box.scripts.OnMouseWheel(box,-1);check(text():find('1 x 1s 17c',1,true))
        check(text():find('Total for 17 | '..A.PlainMoney(p.entries[1].cost),1,true))
        check(text():match('Average per item | 1s 09c$'))
        box.scripts.OnMouseWheel(box,1);check(text():find('2 / 3',1,true))
    end)
    eq(ui.offset,offset);eq(calls('search'),searches);eq(calls('startPurchase'),0);noPurchase()
end)

test('Max/unit includes indivisible stack extras with exact subtotals and grouped individual auctions',function()
    local r=reset();r.reagents={{id=201,quantity=1}};T.setupItem(201,1,4,1)
    F.listings(201,{{auctionID=21,buyoutAmount=401,quantity=2,itemLink='item:201'},
        {auctionID=22,buyoutAmount=630,quantity=3,itemLink='item:201'}},false,true)
    local p=checked(r,4)
    eq(T.plain(A.suite.craftMaterials.rows[1].average:GetText()),'~2s 6c')
    withLimitTip(1,function(_,text)
        check(text():find('2 x ~2s 01c | 4s 01c',1,true),text())
        check(text():find('Total for 5 | 10s 31c',1,true));check(text():find('1 extra',1,true))
        check(text():match('Average per item | ~2s 06c$'))
    end)
    local q=A.CraftMaterialQuote({commodity=false,rows={
        {auctionID=30,price=100,total=100,quantity=1,available=1,listedQuantity=6},
        {auctionID=31,price=110,total=110,quantity=1,available=1,listedQuantity=5}}},9,120)
    eq(#q.tiers,2);eq(q.tiers[1].quantity,6);eq(q.tiers[2].quantity,3)
    eq(q.tiers[1].cost+q.tiers[2].cost,q.cost);eq(q.cost,930);noPurchase()
end)

AH.StartCommoditiesPurchase,AH.PlaceBid=start,bid
A.BagSnapshot=originalBags
