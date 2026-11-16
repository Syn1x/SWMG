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

test('recipe Auto limits exclude expensive tiers and balance every material to complete crafts',function()
    local r=reset();local p=checked(r)
    eq(p.target,100);eq(p.requestedCrafts,100);eq(p.crafts,20);eq(p.output,20)
    eq(p.entries[1].unitMaximum,220);eq(p.entries[2].unitMaximum,70)
    eq(p.entries[1].required,20);eq(p.entries[2].need,20);eq(p.entries[2].cost,1000)
    eq(A.CraftMaterialTotals(p),5000);eq(p.prepared.quote.quantity,20)
    check(p.status:find('20 / 100 crafts',1,true));eq(calls('startPurchase'),0);noPurchase()
    for _,e in ipairs(p.entries)do check(not e.safeResult)end
end)

test('recipe Auto locks the lower saved price and never follows an increased market automatically',function()
    local r=reset();M:Remember(T.key(201),'Herb',150,100)
    local p=checked(r);check(not p.ready);eq(p.entries[1].unitMaximum,170);noPurchase()
    eq(A.CraftMaterialLimitText(r,201),'1s 70c')
    M:Remember(T.key(201),'Herb',1000,100);p=checked(r);eq(p.entries[1].unitMaximum,170);check(not p.ready)
    A.SetCraftMaterialLimit(r,201,'Auto');p=checked(r);eq(p.entries[1].unitMaximum,220);eq(p.crafts,20)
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

test('recipe capped batches account for owned stock and reserve only the balanced amount',function()
    local r=reset();stock[A.Key(T.key(201))]=5;stock[A.Key(T.key(202))]=100
    local p=checked(r);eq(p.crafts,25);eq(p.entries[1].need,20);eq(p.entries[2].need,0)
    local order=A.FeatureState().craftShopping.orders[p.reservationKey]
    eq(order.amounts[A.Key(T.key(201))],5);eq(order.amounts[A.Key(T.key(202))],25);noPurchase()
end)

test('recipe valid empty under-limit stock can still cover crafts from owned materials',function()
    local r=reset();stock[A.Key(T.key(201))]=5;A.SetCraftMaterialLimit(r,201,'1c')
    local p=checked(r);eq(p.crafts,5);eq(p.entries[1].need,0);eq(p.entries[2].need,5)
    eq(p.prepared.entry.key.itemID,202);eq(p.prepared.quote.quantity,5);noPurchase()
end)

test('recipe batch sizing respects reagent ratios and minimum output',function()
    local r=reset();r.minimumOutput=3;r.output=3;r.reagents[1].quantity=3;r.reagents[2].quantity=2
    stock[A.Key(T.key(201))]=2
    local p=checked(r);eq(p.requestedCrafts,34);eq(p.crafts,7);eq(p.output,21)
    eq(p.entries[1].need,19);eq(p.entries[2].need,14);noPurchase()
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
    local p=checked(r,3);eq(p.crafts,3);eq(p.entries[1].quote.quantity,5);eq(p.entries[1].quote.extra,2)
    buy();eq(calls('buyItem'),1);T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',21)
    F.listings(201,{{auctionID=22,buyoutAmount=600,quantity=3,itemLink='item:201'}},false,true);settle()
    buy();eq(calls('buyItem'),2);T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',22)
    eq(p.spent,1000);eq(p.entries[1].incoming,5);check(not p.auto)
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

test('default recipe tolerance accepts exactly twenty copper above the projected lowest price',function()
    local r=reset();M:Remember(T.key(201),'Herb',100,100)
    F.listings(201,{{unitPrice=100,quantity=5},{unitPrice=120,quantity=5},{unitPrice=121,quantity=90}},true,true)
    local p=checked(r);eq(p.entries[1].unitMaximum,120);eq(p.crafts,10);eq(p.entries[1].cost,1100)
    eq(p.entries[2].need,10);eq(calls('startPurchase'),0);noPurchase()
end)

test('default recipe tolerance stays anchored when the live lowest price moves above the projection',function()
    local r=reset();M:Remember(T.key(201),'Herb',100,100)
    F.listings(201,{{unitPrice=121,quantity=100}},true,true)
    local p=checked(r);eq(p.entries[1].unitMaximum,120);check(not p.ready);noPurchase()
    p=checked(r);eq(p.entries[1].unitMaximum,120);check(not p.ready);noPurchase()
end)

test('explicit recipe ceilings do not receive an extra automatic twenty copper allowance',function()
    local r=reset();A.SetCraftMaterialLimit(r,201,'2s')
    F.listings(201,{{unitPrice=201,quantity=100}},true,true)
    local p=checked(r);eq(p.entries[1].unitMaximum,200);check(not p.ready);noPurchase()
end)
test('fractional projected unit prices cannot round the automatic tolerance above twenty copper',function()
    local r=reset();M:Remember(T.key(201),'Herb',100.5,100)
    F.listings(201,{{unitPrice=120,quantity=20},{unitPrice=121,quantity=80}},true,true)
    local p=checked(r);eq(p.entries[1].unitMaximum,120);eq(p.crafts,20);noPurchase()
end)

test('remainder review quotes unbought materials without raising limits reserving more or buying',function()
    local r=reset();local old=finishLimitedBatch(r);local buys=calls('startPurchase')
    check(A.CanReviewCraftRemainder(old));A.RefreshSuite();check(A.suite.craftMaterials.remainder:IsShown())
    local p=review();check(p.priceReview and p.ready and p.prepared)
    eq(p.entries[1].need,80);eq(p.entries[1].unitMaximum,300);eq(A.CraftMaterialTotals(p),28000)
    eq(A.CraftMaterialLimitText(r,201),'2s 20c');eq(calls('startPurchase'),buys)
    eq(A.FeatureState().craftShopping.orders[p.reservationKey].amounts[A.Key(T.key(201))],20)
    eq(A.suite.craftMaterials.buy:GetText(),'Approve & buy');check(not A.suite.craftMaterials.rows[1].limit.enabled)
    check(A.suite.craftMaterials.status:GetText():find('Approve & buy accepts this batch',1,true))
end)

test('declining higher recipe prices preserves the completed batch and original caps',function()
    local r=reset();local old=finishLimitedBatch(r);local buys=calls('startPurchase');review()
    A.DeclineCraftPriceReview();eq(A.craftMaterialOrder,old);eq(old.spent,5000)
    eq(A.CraftMaterialLimitText(r,201),'2s 20c');eq(calls('startPurchase'),buys)
    check(A.CanReviewCraftRemainder(old));buy();eq(calls('startPurchase'),buys)
end)

test('approving a remainder buys only its reviewed quantity and locks its higher limits',function()
    local r=reset();finishLimitedBatch(r);local p=review();local starts=calls('startPurchase')
    buy();eq(calls('startPurchase'),starts+1);eq(M.pending.quantity,80);check(not p.priceReview)
    eq(A.CraftMaterialLimitText(r,201),'3s');eq(p.approvedRemaining,28000)
    T.event('COMMODITY_PRICE_UPDATED',300,24000);T.event('COMMODITY_PURCHASE_SUCCEEDED');settle()
    eq(p.entries[1].incoming,100);eq(p.prepared.quote.quantity,80)
    buy();T.event('COMMODITY_PRICE_UPDATED',50,4000);T.event('COMMODITY_PURCHASE_SUCCEEDED')
    eq(p.spent,33000);check(not p.auto);check(not A.CanReviewCraftRemainder(p))
end)

test('a price increase after remainder approval still rejects the server purchase',function()
    local r=reset();finishLimitedBatch(r);local p=review();buy();local confirmations=calls('confirmPurchase')
    F.listings(201,{{unitPrice=301,quantity=80}},true,true)
    T.event('COMMODITY_PRICE_UPDATED',301,24080)
    eq(calls('confirmPurchase'),confirmations);check(not M.pending and not p.auto);eq(p.spent,5000)
end)

test('bags target and recipe limit changes invalidate an unapproved remainder',function()
    for _,change in ipairs({function(r)stock[A.Key(T.key(201))]=21 end,
        function(r)A.suite.craftCount:SetText('200')end,
        function(r)A.SetCraftMaterialLimit(r,201,'1s')end})do
        local r=reset();finishLimitedBatch(r);local p=review();local starts=calls('startPurchase')
        change(r);buy();eq(calls('startPurchase'),starts);check(p.priceReview)
        check(A.CraftMaterialLimitText(r,201)~='3s')
    end
end)

test('stale remainder quotes cannot approve or silently raise saved limits',function()
    local r=reset();finishLimitedBatch(r);local p=review();local starts=calls('startPurchase');T.advance(61)
    buy();eq(calls('startPurchase'),starts);eq(A.CraftMaterialLimitText(r,201),'2s 20c');check(not p.ready)
end)

test('remainder proposals exceeding available gold cannot enable a purchase',function()
    local r=reset();finishLimitedBatch(r);F.listings(201,{{unitPrice=1000000,quantity=80}},true,true)
    local starts=calls('startPurchase');local p=review();check(not p.ready and not p.prepared)
    buy();eq(calls('startPurchase'),starts);eq(A.CraftMaterialLimitText(r,201),'2s 20c')
    A.DeclineCraftPriceReview();check(A.CanReviewCraftRemainder(A.craftMaterialOrder))
end)

test('an empty cheap tier can be explicitly reviewed without any automatic higher-price purchase',function()
    local r=reset();A.SetCraftMaterialLimit(r,201,'1c');F.listings(201,{{unitPrice=300,quantity=100}},true,true)
    local old=checked(r);check(not old.ready)
    local p=review();check(p.priceReview and p.ready);eq(p.entries[1].need,100)
    eq(A.CraftMaterialLimitText(r,201),'1c');eq(calls('startPurchase'),0);noPurchase()
end)


test('delayed programmatic price-field notifications keep a remainder proposal actionable',function()
    local r=reset();finishLimitedBatch(r);local starts,confirmed=calls('startPurchase'),calls('confirmPurchase');local p=review()
    local revision=p.limits.revision
    local fields=A.suite.craftMaterials.rows
    -- WoW may deliver OnTextChanged after SetText's render guard has ended.
    for _,row in ipairs(fields)do if row.data then row.limit.scripts.OnTextChanged(row.limit,false)end end
    eq(p.limits.revision,revision);check(p.ready and p.prepared and p.priceReview)
    eq(A.suite.craftMaterials.plan,p);check(A.suite.craftMaterials.buy.enabled)
    eq(A.suite.craftMaterials.buy:GetText(),'Approve & buy')
    eq(A.CraftMaterialLimitText(r,201),'2s 20c');eq(calls('startPurchase'),starts);eq(calls('confirmPurchase'),confirmed)
    buy();check(M.pending);eq(M.pending.quantity,80)
end)

test('programmatic repaint after a price check does not revoke its live totals',function()
    local r=reset();local p=checked(r);local searches=calls('search')
    for _,row in ipairs(A.suite.craftMaterials.rows)do if row.data then row.limit.scripts.OnTextChanged(row.limit,false)end end
    A.RefreshSuite();eq(A.suite.craftMaterials.plan,p);check(p.ready and p.prepared)
    check(A.suite.craftMaterials.buy.enabled);eq(calls('search'),searches);noPurchase()
end)

AH.StartCommoditiesPurchase,AH.PlaceBid=start,bid
A.BagSnapshot=originalBags
