local T=...
local A,M,F,test,eq,check=T.A,T.M,T.scan,T.test,T.eq,T.check
local originalBags,originalMoney=A.BagSnapshot,GetMoney
local AH=C_AuctionHouse
local originalStart,originalBid=AH.StartCommoditiesPurchase,AH.PlaceBid
local clicking=false
local function click(fn,...)
    clicking=true;local ok,err=pcall(fn,...);clicking=false;if not ok then error(err)end
end
AH.StartCommoditiesPurchase=function(...)check(clicking,'Commodity starts require a purchase click');return originalStart(...)end
AH.PlaceBid=function(...)check(clicking,'Item purchases require a purchase click');return originalBid(...)end
local stock
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history}
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    A.options.conservative=false;A.craftMaterialOrder,A.craftMaterialReceipts=nil,nil
    A.Profession.craftRun=nil;A.craftReservationsDirty=nil
    stock={};A.BagSnapshot=function()
        local counts={};for key,n in pairs(stock)do counts[key]=n end
        return {counts=counts,items={},at=time()}
    end;GetMoney=originalMoney
    for _,id in ipairs({101,201,202,203})do T.setupItem(id,1,7,1)end
    M:Remember(T.key(101),'Mana Potion',1000,100)
    F.listings(201,{{unitPrice=100,quantity=3},{unitPrice=200,quantity=100}},true,true)
    F.listings(202,{{unitPrice=50,quantity=100}},true,true)
    F.listings(203,{{unitPrice=10,quantity=100}},true,true)
    local r={id=11,key=T.key(101),itemID=101,link='item:101',name='Mana Potion',profession='Alchemy',output=1,minimumOutput=1,
        ownerVerified=true,reagents={{id=201,quantity=2},{id=202,quantity=1}}}
    A.SetCraftMaterialLimit(r,201,'2s');A.SetCraftMaterialLimit(r,202,'50c');A.SetCraftMaterialLimit(r,203,'10c')
    A.FeatureState().recipes['11']=r;A.Profession:Changed();A.OpenSuite('Crafting')
    for _=1,1000 do A.BackgroundTick();if not A.craftCatalogueJob then break end end
    A.SelectItemRow(A.suite.data[1]);A.suite.craftCount:SetText('3');return r
end
local function settle()
    for _=1,500 do
        T.tick();A.BackgroundTick()
        if M.pending or not M:Busy()then return end
        local j=M.job
        if j and j.waiting then T.event(j.commodity and 'COMMODITY_SEARCH_RESULTS_UPDATED' or 'ITEM_SEARCH_RESULTS_UPDATED',j.commodity and j.key.itemID or j.key)end
    end
    error('Material checks did not settle')
end
local function checkPrices(r,n)
    A.SetCraftMaterialLimit(r,201,'2s');A.SetCraftMaterialLimit(r,202,'50c');A.SetCraftMaterialLimit(r,203,'10c')
    A.suite.craftCount:SetText(tostring(n or 3));check(A.CheckCraftMaterials(r,n or 3));settle();return A.craftMaterialOrder
end
local function calls(name)local n=0;for _,c in ipairs(T.calls())do if c.name==name then n=n+1 end end;return n end
local function noPurchases()eq(calls('confirmPurchase'),0);eq(calls('buyItem'),0)end
local function approveOrder()click(A.suite.craftMaterials.buy.scripts.OnClick)end
local function buyNext()click(A.suite.craftMaterials.buy.scripts.OnClick)end
test('grouped individual materials quote a full batch and buy only the freshly confirmed number of lots',function()
    local r=reset();r.reagents={{id=201,quantity=2}}
    F.info(201,{quality=1,isCommodity=false,isEquipment=false})
    local function scroll(id,price,n)
        return {auctionID=id,buyoutAmount=price,quantity=n,itemLink='item:201',totalNumberOfOwners=1}
    end
    F.listings(201,{scroll(61,100,2),scroll(62,150,4),scroll(63,5000,20)},false,true)
    local plan=checkPrices(r,3);local e=plan.entries[1]
    eq(e.cost,800);eq(plan.crafts,3);noPurchases()
    approveOrder();eq(M.pending.total,100);eq(M.pending.row.auctionID,61)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',61)
    F.listings(201,{scroll(61,100,2),scroll(64,100,1),scroll(62,150,4)},false,true)
    settle();eq(plan.spent,100);eq(plan.prepared.row.auctionID,64);eq(calls('buyItem'),1)
    buyNext();eq(M.pending.row.auctionID,64);eq(M.pending.total,100)
    F.listings(201,{scroll(63,5000,20)},false,true);T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',64);settle()
    eq(plan.spent,200);check(not plan.prepared);eq(calls('buyItem'),2)
end)
local function confirmCommodity()
    local p=M.pending;check(p and p.state=='quote');local q=p.craftOrder.entry.quote
    T.event('COMMODITY_PRICE_UPDATED',q.highest,q.cost);eq(p.state,'waiting');check(not A.suite.review:IsShown());check(not A.suite.reviewShade:IsShown())
    T.event('COMMODITY_PURCHASE_SUCCEEDED')
end

test('craft shopping converts output targets to whole crafts and combines duplicate ingredients',function()
    local r=reset();r.output=5;r.minimumOutput=4;r.reagents={{id=201,quantity=2},{id=201,quantity=1},{id=202,quantity=1}}
    stock[A.Key(T.key(201))]=4
    local p=A.CraftMaterialPlan(r,10);eq(p.crafts,3);eq(p.output,12);eq(#p.entries,2)
    eq(p.entries[1].required,9);eq(p.entries[1].owned,4);eq(p.entries[1].need,5);eq(p.entries[2].need,3)
    noPurchases();eq(calls('search'),0)
end)


test('craft material planning rejects bad quantities unknown yields and incomplete recipes',function()
    local r=reset()
    for _,n in ipairs({0,-1,.5,0/0,100001})do check(not A.CraftMaterialPlan(r,n))end
    r.minimumOutput=nil;r.output=2;check(not A.CraftMaterialPlan(r,3));r.output=1
    r.incomplete=true;check(not A.CraftMaterialPlan(r,3));r.incomplete=false
    r.reagents[1].quantity=100001;check(not A.CraftMaterialPlan(r,3));noPurchases()
end)


test('material checks quote full batches regardless of bags or alt bank stock without buying or full scans',function()
    local r=reset();stock[A.Key(T.key(201))]=2;A.options.includeAlts=true
    A.db.inventory[M.scope]={interface=16001,bank={counts={[A.Key(T.key(202))]=999},at=time()}}
    local p=checkPrices(r);eq(p.entries[1].need,6);eq(p.entries[1].cost,900);eq(p.entries[2].need,3);eq(p.entries[2].cost,150)
    eq(A.CraftMaterialTotals(p),1050);check(p.ready);eq(calls('search'),3);eq(calls('browse'),0);eq(calls('replicate'),0);eq(calls('startPurchase'),0);noPurchases()
end)


test('commodity quote includes competitor stock in mixed-owner buckets',function()
    reset();local result=T.marketSearch(201,true,{{unitPrice=10,quantity=6,numOwnerItems=2,containsOwnerItem=true},{unitPrice=20,quantity=10}})
    local q=A.CraftMaterialQuote(result,5);eq(q.cost,60);eq(q.highest,20);eq(q.quantity,5);noPurchases()
end)


test('buy materials starts the full first ingredient and later ingredients need Buy next clicks',function()
    local r=reset();stock[A.Key(T.key(201))]=2;local p=checkPrices(r)
    approveOrder();eq(M.pending.quantity,6);eq(M.pending.maxTotal,900);eq(p.approvedRemaining,1050);noPurchases()
    confirmCommodity();eq(p.spent,900);eq(p.entries[1].need,0);check(M:Busy());eq(calls('confirmPurchase'),1)
    settle();check(not M.pending);check(p.prepared);eq(p.approvedRemaining,150);eq(calls('startPurchase'),1)
    eq(A.suite.craftMaterials.buy:GetText(),'Buy next');buyNext()
    eq(M.pending.key.itemID,202);eq(M.pending.quantity,3);eq(calls('confirmPurchase'),1)
    confirmCommodity();eq(p.spent,1050);eq(p.entries[2].need,0);check(not M.pending);check(not M:Busy());check(not p.auto)
    eq(#A.FeatureState().ledger,2);eq(calls('confirmPurchase'),2);eq(A.suite.selected.recipe.id,11)
    T.event('COMMODITY_PURCHASE_SUCCEEDED');eq(p.spent,1050);eq(#A.FeatureState().ledger,2)
    local queries=calls('search');p=checkPrices(r);eq(A.CraftMaterialTotals(p),1050);eq(calls('search'),queries+3)
    stock[A.Key(T.key(201))]=8;stock[A.Key(T.key(202))]=3;p=checkPrices(r);eq(p.entries[1].incoming,0);eq(p.entries[1].need,6)
    stock[A.Key(T.key(201))]=0;stock[A.Key(T.key(202))]=0;p=checkPrices(r);eq(p.entries[1].need,6);eq(p.entries[2].need,3)
end)


test('live commodity weighted total cannot rise within the approved highest unit price',function()
    local r=reset();checkPrices(r);approveOrder();eq(M.pending.maxTotal,900)
    T.event('COMMODITY_PRICE_UPDATED',200,1000);check(not M.pending);check(not A.craftMaterialOrder.auto);noPurchases()
end)


test('missing one material blocks the whole order and stale quotes require another check',function()
    local r=reset();F.listings(202,{},true,true);local p=checkPrices(r);check(not p.ready);A.BuyCraftMaterials();check(not M.pending);noPurchases()
    F.listings(202,{{unitPrice=50,quantity=100}},true,true);p=checkPrices(r);T.advance(61);A.BuyCraftMaterials();check(not p.ready);eq(calls('startPurchase'),0)
end)


test('recipe buying respects the complete remaining budget and gold before spending',function()
    local r=reset();checkPrices(r);A.options.budget=1000;A.BuyCraftMaterials();check(not M.pending);eq(calls('startPurchase'),0)
    A.options.budget=0;GetMoney=function()return 1000 end;A.BuyCraftMaterials();check(not M.pending);eq(calls('startPurchase'),0);noPurchases();GetMoney=originalMoney
end)


test('cancellation failure timeout and Stop never advance or credit unconfirmed materials',function()
    local r=reset();local p=checkPrices(r);approveOrder();M:ClearTrade();check(not p.auto);eq(p.spent,0)
    p=checkPrices(r);approveOrder();T.event('COMMODITY_PURCHASE_FAILED');check(not p.auto);eq(p.spent,0)
    p=checkPrices(r);approveOrder();T.tick(46);check(not M.pending);eq(p.spent,0)
    p=checkPrices(r);approveOrder();M:Stop('Stopped');settle();check(not p.auto);check(not M.pending);eq(p.spent,0);noPurchases()
end)


test('bag changes preserve full-batch purchases while target and page changes revoke approvals',function()
    local r=reset();local p=checkPrices(r)
    stock[A.Key(T.key(201))]=6;approveOrder();check(M.pending);eq(M.pending.quantity,6);eq(calls('startPurchase'),1);M:ClearTrade();noPurchases()
    stock={};p=checkPrices(r);approveOrder();A.suite.craftCount:SetText('9')
    T.event('COMMODITY_PRICE_UPDATED',200,900);check(not M.pending);check(not p.approvedRemaining);noPurchases()
    A.suite.craftCount:SetText('3');p=checkPrices(r);A.SelectSuiteTab('Scan');settle();check(not M.pending);check(not p.auto);noPurchases()
end)


test('server-confirmed purchase after AH closure is credited without advancing the queue',function()
    local r=reset();local plan=checkPrices(r);approveOrder()
    T.event('COMMODITY_PRICE_UPDATED',200,900);T.event('AUCTION_HOUSE_CLOSED')
    local count=calls('search');T.event('COMMODITY_PURCHASE_SUCCEEDED');eq(plan.spent,900);eq(plan.entries[1].need,0)
    eq(calls('search'),count);check(not M.pending);check(not plan.auto);eq(#A.FeatureState().ledger,1)
end)


test('material panel reuses local previews and keeps full price history accessible',function()
    local r=reset();local v=A.suite.craftMaterials;A.RefreshSuite();check(v:IsShown());eq(v.plan.target,3);eq(v.plan.entries[1].need,6)
    local before=v.plan;local snapshots=0;local old=A.BagSnapshot;A.BagSnapshot=function(...)snapshots=snapshots+1;return old(...)end
    for _=1,20 do A.RefreshSuite()end;eq(v.plan,before);eq(snapshots,0);A.BagSnapshot=old
    check(not A.suite.itemPane.plot:IsShown());check(A.suite.itemPane.history.enabled);check(v.check.enabled);check(not v.buy.enabled)
    A.suite.itemPane.history.scripts.OnClick();check(A.suite.itemView:IsShown());A.suite.itemView.back.scripts.OnClick();check(v:IsShown())
    A.ToggleCraftingRanges();check(not v:IsShown());A.suite.craftRangeEditor.cancel.scripts.OnClick();check(v:IsShown());noPurchases()
end)


test('material scroll supports more than six ingredients and rounds output targets to whole crafts',function()
    local r=reset();r.reagents={};for i=201,208 do T.setupItem(i,1,7,1);r.reagents[#r.reagents+1]={id=i,quantity=1}end
    r.minimumOutput=4;r.output=5;A.Profession:Changed();A.suite.craftCount:SetText('10');A.RefreshSuite()
    local v=A.suite.craftMaterials;eq(v.plan.crafts,3);eq(#v.plan.entries,8)
    v.scripts.OnMouseWheel(v,-20);eq(v.offset,2);eq(v.rows[6].data.key.itemID,208)
    check(not A.suite.craftQueueAdd);noPurchases()
end)


test('a cheaper quote reduces actual spend and duplicate events cannot spend twice',function()
    local r=reset();local p=checkPrices(r);approveOrder()
    F.listings(201,{{unitPrice=100,quantity=3},{unitPrice=150,quantity=100}},true,true)
    T.event('COMMODITY_PRICE_UPDATED',150,750);eq(calls('confirmPurchase'),1)
    T.event('COMMODITY_PRICE_UPDATED',150,750);eq(calls('confirmPurchase'),1)
    T.event('COMMODITY_PURCHASE_SUCCEEDED');eq(p.spent,750);eq(p.approvedRemaining,300)
    T.event('COMMODITY_PURCHASE_SUCCEEDED');eq(p.spent,750);settle();eq(calls('startPurchase'),1)
    buyNext();buyNext();eq(calls('startPurchase'),2);confirmCommodity();eq(p.spent,900)
end)


test('a later ingredient price rise pauses without spending the remaining approval',function()
    local r=reset();local p=checkPrices(r);approveOrder();confirmCommodity()
    F.listings(202,{{unitPrice=60,quantity=100}},true,true);settle()
    eq(p.spent,900);eq(calls('startPurchase'),1);eq(calls('confirmPurchase'),1)
    check(not p.auto and not p.approvedRemaining and not p.prepared);check(M.status:find('at or below',1,true))
    buyNext();eq(calls('startPurchase'),1)
end)


test('stale prepared purchases refresh in the background and wait for another real click',function()
    local r=reset();local p=checkPrices(r);approveOrder();confirmCommodity();settle();check(p.prepared)
    T.advance(31);buyNext();eq(calls('startPurchase'),1);check(M:Busy());settle()
    eq(calls('startPurchase'),1);check(p.prepared);check(not A.suite.review:IsShown());buyNext();eq(calls('startPurchase'),2)
end)


test('Stop and leaving Crafting revoke the unspent approval while waiting for Buy next',function()
    local r=reset();local p=checkPrices(r);approveOrder();confirmCommodity();settle();check(p.prepared)
    check(A.suite.stop:IsShown());A.suite.stop.scripts.OnClick()
    check(not p.auto and not p.approvedRemaining and not p.prepared);eq(p.spent,900);eq(calls('startPurchase'),1)
    p=checkPrices(r);approveOrder();confirmCommodity();check(not p.auto)
    r=reset();p=checkPrices(r);approveOrder();confirmCommodity();settle()
    A.SelectSuiteTab('Scan');check(not p.auto and not p.approvedRemaining);eq(calls('startPurchase'),1)
end)


test('the approved total and ingredient ceiling are enforced on final quote confirmation',function()
    local r=reset();local p=checkPrices(r);approveOrder();p.approvedRemaining=899
    T.event('COMMODITY_PRICE_UPDATED',200,900);check(not M.pending);check(not p.auto);noPurchases()
    p=checkPrices(r);approveOrder();p.entries[1].remainingCap=899
    T.event('COMMODITY_PRICE_UPDATED',200,900);check(not M.pending);check(not p.auto);noPurchases()
end)


test('synchronous commodity quotes and success do not auto-start another material',function()
    local r=reset();local p=checkPrices(r)
    local start,confirm=AH.StartCommoditiesPurchase,AH.ConfirmCommoditiesPurchase
    AH.StartCommoditiesPurchase=function(...)
        start(...);T.event('COMMODITY_PRICE_UPDATED',200,900)
    end
    AH.ConfirmCommoditiesPurchase=function(...)
        confirm(...);T.event('COMMODITY_PURCHASE_SUCCEEDED')
    end
    local ok,err=pcall(function()
        approveOrder();eq(p.spent,900);eq(calls('startPurchase'),1);eq(calls('confirmPurchase'),1)
        settle();check(not M.pending);check(p.prepared);eq(calls('startPurchase'),1);eq(#A.FeatureState().ledger,1)
    end)
    AH.StartCommoditiesPurchase,AH.ConfirmCommoditiesPurchase=start,confirm
    if not ok then error(err)end
end)


test('a rejected quote confirmation stops and records no payment or incoming materials',function()
    local r=reset();local p=checkPrices(r);approveOrder()
    local confirm=AH.ConfirmCommoditiesPurchase
    AH.ConfirmCommoditiesPurchase=function()T.event('COMMODITY_PURCHASE_FAILED')end
    T.event('COMMODITY_PRICE_UPDATED',200,900);AH.ConfirmCommoditiesPurchase=confirm
    check(not M.pending and not p.auto and not p.approvedRemaining);eq(p.spent,0);eq(p.entries[1].incoming,0)
    eq(#A.FeatureState().ledger,0);eq(calls('startPurchase'),1);noPurchases()
end)


test('material quote timeouts explain the stalled order without recording a purchase',function()
    local r=reset();local p=checkPrices(r);approveOrder();T.tick(46)
    check(not M.pending and not p.auto);check(A.suite.craftMaterials.status:GetText():find('Action timed out',1,true))
    eq(p.spent,0);noPurchases()
end)


test('craft approval supplies the client unit price when starting a commodity purchase',function()
    local r=reset();local plan=checkPrices(r)
    local start=AH.StartCommoditiesPurchase
    AH.StartCommoditiesPurchase=function(id,quantity,unitPrice)
        check(type(unitPrice)=='number' and unitPrice>0,'Client purchase call missing unit price')
        eq(id,201);eq(quantity,6);eq(unitPrice,200)
        return start(id,quantity,unitPrice)
    end
    local ok,err=pcall(function()
        approveOrder();check(M.pending and M.pending.state=='quote',M.status)
        confirmCommodity();eq(plan.spent,900);eq(calls('confirmPurchase'),1)
    end)
    AH.StartCommoditiesPurchase=start;check(ok,err)
end)


test('craft buy stays visible until submission and never opens a purchase modal',function()
    for _,commodity in ipairs({true,false})do
        local r=reset();r.reagents={{id=201,quantity=1}};A.Profession:Changed()
        if not commodity then T.setupItem(201,1,4,1);F.listings(201,{{auctionID=21,buyoutAmount=300,quantity=3,itemLink='item:201'}},false,true)end
        local plan=checkPrices(r);local v=A.suite.craftMaterials
        local name=commodity and 'StartCommoditiesPurchase' or 'PlaceBid';local old=AH[name];local sent=0
        AH[name]=function(...)
            check(v.buy.enabled,'Clicked buy button disabled before submission')
            check(not A.suite.review:IsShown() and not A.suite.reviewShade:IsShown(),'Purchase opened a modal')
            sent=sent+1;return old(...)
        end
        local ok,err=pcall(approveOrder);AH[name]=old;check(ok,err)
        eq(sent,1);eq(M.pending.state,commodity and 'quote' or 'waiting');eq(plan.spent,0)
        check(not v.buy.enabled);check(not A.suite.review:IsShown());check(not A.suite.reviewShade:IsShown());M:ClearTrade()
    end
end)

test('checking materials prepares a capped order but never starts or auto-retries a purchase',function()
    local r=reset();local plan=checkPrices(r);check(plan.prepared);check(not plan.approvedRemaining);eq(calls('startPurchase'),0)
    for _=1,100 do T.tick(.1);A.RefreshSuite()end;eq(calls('startPurchase'),0)
    approveOrder();eq(calls('startPurchase'),1);eq(plan.approvedRemaining,1050)
    approveOrder();eq(calls('startPurchase'),1);confirmCommodity();settle()
    for _=1,100 do T.tick(.1);A.RefreshSuite()end;eq(calls('startPurchase'),1);buyNext();eq(calls('startPurchase'),2)
end)

test('whole-stack crafting buys the checked lot directly and preserves extras and exact receipts',function()
    local r=reset();r.reagents={{id=201,quantity=1}};A.Profession:Changed();T.setupItem(201,1,4,1)
    local lots={{auctionID=21,buyoutAmount=200,quantity=2,itemLink='item:201'},
        {auctionID=22,buyoutAmount=400,quantity=3,itemLink='item:201'}}
    F.listings(201,lots,false,true);local plan=checkPrices(r,4);eq(plan.entries[1].quote.extra,1)
    approveOrder();eq(M.pending.total,200);eq(calls('buyItem'),1)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',22);eq(plan.spent,0);check(M.pending)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',21);eq(plan.spent,200)
    F.listings(201,{lots[2]},false,true);settle();eq(calls('buyItem'),1);buyNext()
    eq(M.pending.total,400);T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',22);eq(plan.spent,600)
    eq(plan.entries[1].incoming,5);check(not plan.auto);check(not A.suite.review:IsShown())
end)

test('buying two materials selects the cheaper total even when a bulk stack has a lower unit price',function()
    local r=reset();r.reagents={{id=201,quantity=1}};T.setupItem(201,1,4,1)
    F.listings(201,{{auctionID=21,buyoutAmount=100,quantity=100,itemLink='item:201'},
        {auctionID=22,buyoutAmount=4,quantity=2,itemLink='item:201'}},false,true)
    local p=checkPrices(r,2);eq(p.entries[1].cost,4);eq(p.entries[1].quote.extra,0)
    approveOrder();eq(M.pending.row.auctionID,22);eq(M.pending.total,4)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',22);eq(p.spent,4);eq(p.entries[1].incoming,2)
end)

test('large mixed-stack checks keep comparing across frames and can be stopped without buying',function()
    local r=reset();r.reagents={{id=201,quantity=1}};T.setupItem(201,1,4,1)
    local lots={}
    for i=1,80 do
        local n=i<=40 and 3 or 7
        lots[i]={auctionID=200+i,quantity=n,buyoutAmount=n*(i<=40 and 1 or 2),itemLink='item:201'}
    end
    F.listings(201,lots,false,true);A.SetCraftMaterialLimit(r,201,'2s');A.suite.craftCount:SetText('119')
    local function start()
        check(A.CheckCraftMaterials(r,119))
        for _=1,100 do
            T.tick(.1);local j=M.job
            if j and j.waiting then T.event('ITEM_SEARCH_RESULTS_UPDATED',j.key) end
            if M.materialPricing then return end
        end
        error('Large mixed stack search did not yield: '..tostring(M.status))
    end
    start();check(M:Busy());M:Stop('Stop');check(not M.materialPricing and not M:Busy());noPurchases()
    start();local slices=0
    for _=1,500 do
        T.tick(.1);local j=M.job
        if j and j.waiting then T.event('ITEM_SEARCH_RESULTS_UPDATED',j.key) end
        if M.materialPricing then slices=slices+1;A.ResumeMaterialPricing() end
        if A.craftMaterialOrder.prepared then break end
    end
    check(slices>1);local plan=A.craftMaterialOrder;check(plan.prepared)
    eq(plan.entries[1].cost,120);eq(plan.entries[1].quote.quantity,120);noPurchases()
    M:Stop('Stop')
end)

test('changed whole auctions and vanished listings are rejected on the direct crafting click',function()
    for _,gone in ipairs({false,true})do
        local r=reset();r.reagents={{id=201,quantity=1}};T.setupItem(201,1,4,1)
        local lot={auctionID=21,buyoutAmount=200,quantity=3,itemLink='item:201'};F.listings(201,{lot},false,true)
        local plan=checkPrices(r);lot.buyoutAmount=300;if gone then F.listings(201,{},false,true)end
        approveOrder();check(not M.pending);eq(plan.spent,0);noPurchases();check(not A.suite.review:IsShown())
    end
end)

test('throttled crafting buttons remain retryable without a modal or automatic send',function()
    local r=reset();local plan=checkPrices(r);F.ready(false);approveOrder()
    check(not M.pending);check(plan.prepared);check(not plan.approvedRemaining);eq(calls('startPurchase'),0)
    check(M.status:find('Server busy',1,true));check(not A.suite.review:IsShown())
    F.ready(true);T.tick();eq(calls('startPurchase'),0);approveOrder();eq(calls('startPurchase'),1)
end)

test('throttle changing during a direct crafting click retains the prepared purchase',function()
    local r=reset();local plan=checkPrices(r);local old=AH.IsThrottledMessageSystemReady;local n=0
    AH.IsThrottledMessageSystemReady=function()n=n+1;return n==1 end
    local ok,err=pcall(approveOrder);AH.IsThrottledMessageSystemReady=old;check(ok,err)
    check(not M.pending);check(plan.prepared);eq(calls('startPurchase'),0)
    approveOrder();eq(calls('startPurchase'),1);check(not A.suite.review:IsShown())
end)

test('material purchase failures remain inline without blocking the page or recording spending',function()
    for _,fail in ipairs({function()T.event('COMMODITY_PRICE_UNAVAILABLE')end,
        function()T.event('COMMODITY_PRICE_UPDATED',300,1800)end,
        function()T.event('UI_ERROR_MESSAGE',1,ERR_AUCTION_DATABASE_ERROR)end,
        function()T.tick(46)end,
        function()T.event('ADDON_ACTION_BLOCKED','SWMG','StartCommoditiesPurchase()')end})do
        local r=reset();local plan=checkPrices(r);approveOrder();fail()
        check(not M.pending and not plan.auto and not plan.approvedRemaining)
        eq(plan.spent,0);eq(#A.FeatureState().ledger,0);noPurchases()
        check(not A.suite.review:IsShown() and not A.suite.reviewShade:IsShown())
        check(A.suite.craftMaterials.status:GetText():find(M.status,1,true))
        for _=1,100 do T.tick(.1)end;eq(calls('startPurchase'),1)
        A.OpenSuite('Shopping');check(not A.suite.review:IsShown())
    end
end)

test('synchronous crafting rejection and unavailable APIs keep inline errors and allow a fresh check',function()
    for _,missing in ipairs({false,true})do
        local r=reset();local plan=checkPrices(r);local old=AH.StartCommoditiesPurchase
        AH.StartCommoditiesPurchase=not missing and function()T.event('ADDON_ACTION_BLOCKED','SWMG','StartCommoditiesPurchase()')end or nil
        local ok,err=pcall(approveOrder);AH.StartCommoditiesPurchase=old;check(ok,err)
        check(not M.pending and not plan.auto);eq(plan.spent,0);check(not A.suite.review:IsShown());noPurchases()
        check(M.status:find(missing and 'does not provide' or 'WoW blocked',1,true))
        checkPrices(r);approveOrder();eq(calls('startPurchase'),1)
    end
end)

test('multiple-output crafting buys the entire missing quantity on each material click',function()
    local r=reset();r.output=2;r.minimumOutput=2;A.Profession:Changed()
    local plan=checkPrices(r,25);eq(plan.crafts,13);eq(plan.output,26)
    approveOrder();eq(M.pending.quantity,26);confirmCommodity();settle()
    buyNext();eq(M.pending.quantity,13);confirmCommodity();eq(plan.spent,5550);eq(calls('confirmPurchase'),2)
end)

test('Stop cancels an unsubmitted quote and late prices never revive its purchase',function()
    local r=reset();local plan=checkPrices(r);approveOrder();click(A.suite.stop.scripts.OnClick)
    check(not M.pending and not plan.auto and not plan.approvedRemaining)
    T.event('COMMODITY_PRICE_UPDATED',200,900);T.tick(1);noPurchases();eq(plan.spent,0)
end)

test('stale first material checks only refresh prices and require a new buy click',function()
    local r=reset();local plan=checkPrices(r);T.advance(31);approveOrder();check(M:Busy());eq(calls('startPurchase'),0)
    settle();check(plan.prepared);check(not M.pending);eq(calls('startPurchase'),0);approveOrder();eq(calls('startPurchase'),1)
end)

test('material names remain readable in inline purchase status and next-material feedback',function()
    local r=reset();r.name='';r.link='|cffffffff|Hitem:101|h[]|h|r';F.item(101).name='Mana Potion'
    F.item(201).name='Briarthorn';local plan=checkPrices(r);approveOrder()
    check(M.status:find('Briarthorn',1,true));check(not M.status:find('|h[]|h',1,true));confirmCommodity();settle()
    check(M.status:find('Buy next',1,true));eq(plan.spent,900)
end)

test('Shopping commodity click buys its requested quantity within the ceiling without a popup',function()
    reset();A.OpenSuite('Shopping');local result=T.marketSearch(201,true,{{unitPrice=125,quantity=10}})
    local start=AH.StartCommoditiesPurchase
    AH.StartCommoditiesPurchase=function(id,quantity,unitPrice)eq(unitPrice,125);return start(id,quantity,unitPrice)end
    local ok,err=pcall(function()
        click(function()M:Buy(result.rows[1],2,125)end);eq(calls('startPurchase'),1)
        T.event('COMMODITY_PRICE_UPDATED',125,250);eq(M.pending.state,'waiting');eq(calls('confirmPurchase'),1)
        check(not A.suite.review:IsShown() and not A.suite.reviewShade:IsShown())
    end)
    AH.StartCommoditiesPurchase=start;check(ok,err)
end)

test('combat and closed auction house cannot submit direct crafting purchases',function()
    local r=reset();checkPrices(r);local old=InCombatLockdown
    InCombatLockdown=function()return true end
    local ok,err=pcall(approveOrder);InCombatLockdown=old;check(ok,err);eq(calls('startPurchase'),0)
    A.ahOpen=false;approveOrder();eq(calls('startPurchase'),0);noPurchases();check(not A.suite.review:IsShown())
end)

test('longer material orders refresh expired next prices without losing their original spending cap',function()
    local r=reset();local plan=checkPrices(r);approveOrder();confirmCommodity();settle()
    eq(plan.approvedRemaining,150);T.advance(61);buyNext();check(M:Busy());settle()
    eq(calls('startPurchase'),1);eq(plan.approvedRemaining,150);buyNext();confirmCommodity()
    eq(plan.spent,1050);eq(calls('startPurchase'),2);check(not M.pending and not plan.auto)
end)

local function singleMaterialRecipes()
    local first=reset();first.reagents={{id=202,quantity=1}}
    T.setupItem(102,1,7,1)
    local second={id=12,key=T.key(102),itemID=102,name='Second Elixir',profession='Alchemy',output=1,minimumOutput=1,
        ownerVerified=true,reagents={{id=202,quantity=1}}}
    A.FeatureState().recipes['12']=second
    A.Profession:Changed();A.RefreshSuite()
    for _=1,1000 do A.BackgroundTick();if not A.craftCatalogueJob then break end end
    A.RefreshSuite()
    return first,second,A.Key(T.key(202))
end
local function chooseRecipe(recipe,n)
    A.SelectItemRow({recipe=recipe,key=recipe.key,name=recipe.name,status="Test recipe",quantity=1,stockCrafts=0})
    return checkPrices(recipe,n)
end

test('two recipes each buy five shared vials instead of reusing the first purchase',function()
    local first,second=singleMaterialRecipes()
    local p=chooseRecipe(first,5);approveOrder();eq(M.pending.quantity,5);confirmCommodity()
    eq(p.entries[1].need,0)
    p=chooseRecipe(second,5)
    check(A.CraftMaterialMatches(p,A.suite.selected and A.suite.selected.recipe,tonumber(A.suite.craftCount:GetText())), 'selected='..tostring(A.suite.selected and A.suite.selected.recipe and A.suite.selected.recipe.id)..' target='..A.suite.craftCount:GetText()..' status='..tostring(M.status))
    eq(p.entries[1].incoming,5);eq(p.entries[1].reserved,5);eq(p.entries[1].owned,0);eq(p.entries[1].need,5)
    approveOrder();check(M.pending,M.status);eq(M.pending.quantity,5);confirmCommodity();eq(p.entries[1].need,0)
    eq(calls('startPurchase'),2);eq(calls('confirmPurchase'),2)
    local searches=calls('search')
    eq(chooseRecipe(first,5).entries[1].need,5);eq(chooseRecipe(second,5).entries[1].need,5)
    eq(calls('search'),searches+4);eq(calls('startPurchase'),2)
end)

test('recipe reservations survive collection and reload without double counting incoming stock',function()
    local first,second,key=singleMaterialRecipes()
    chooseRecipe(first,5);approveOrder();confirmCommodity()
    stock[key]=5;A.CaptureInventory(false)
    A.craftMaterialReceipts,A.craftMaterialOrder=nil,nil;A.InitFeatures()
    local p=A.CraftMaterialPlan(first,5);eq(p.entries[1].incoming,0);eq(p.entries[1].owned,5);eq(p.entries[1].need,0)
    p=A.CraftMaterialPlan(second,5);eq(p.entries[1].bags,5);eq(p.entries[1].reserved,5);eq(p.entries[1].need,5)
    p=chooseRecipe(second,5);approveOrder();confirmCommodity();stock[key]=10;A.CaptureInventory(false)
    eq(A.CraftMaterialPlan(first,5).entries[1].need,0);eq(A.CraftMaterialPlan(second,5).entries[1].need,0)
    eq(calls('confirmPurchase'),2)
end)

test('checking full batches leaves existing stock unreserved and previews never reserve materials',function()
    local first,second,key=singleMaterialRecipes();stock[key]=10
    for _=1,10 do eq(A.CraftMaterialPlan(first,5).entries[1].owned,10);eq(A.CraftMaterialPlan(second,5).entries[1].owned,10)end
    check(not A.HasCraftMaterialReservation(first));noPurchases()
    chooseRecipe(first,5);local p=chooseRecipe(second,5)
    eq(p.entries[1].owned,10);eq(p.entries[1].need,5);eq(p.entries[1].reserved,0);noPurchases();eq(calls('search'),4)
    check(not A.HasCraftMaterialReservation(first));eq(A.CraftMaterialPlan(first,10).entries[1].need,0)
end)

-- Saved reservations from earlier sessions still need correct cleanup.
local function legacyReservation(recipe,n)
    local p=A.CraftMaterialPlan(recipe,n);local amounts={}
    for _,e in ipairs(p.entries)do amounts[A.Key(e.key)]=e.required end
    A.FeatureState().craftShopping.orders[p.reservationKey]={at=time(),amounts=amounts}
end

test('resizing or releasing a recipe makes its unused ingredients available without buying',function()
    local first,second,key=singleMaterialRecipes();stock[key]=10
    legacyReservation(first,10);eq(A.CraftMaterialPlan(second,5).entries[1].need,5)
    legacyReservation(first,5);eq(A.CraftMaterialPlan(second,5).entries[1].need,0)
    check(A.HasCraftMaterialReservation(first));check(A.ReleaseCraftMaterials(first));check(not A.HasCraftMaterialReservation(first))
    eq(A.CraftMaterialPlan(second,10).entries[1].need,0);eq(stock[key],10);eq(calls('search'),0);noPurchases()
end)

test('confirmed crafts consume their own reservation even when recipes are crafted out of order',function()
    local first,second,key=singleMaterialRecipes();stock[key]=10
    legacyReservation(first,5);legacyReservation(second,5)
    local before={};for k,n in pairs(stock)do before[k]=n end
    A.Profession.craftRun={recipe=second,before={counts=before},required={[key]=1},started=GetTime(),confirmed=true,quantity=1}
    stock[key]=9;stock[A.Key(second.key)]=1;T.event('BAG_UPDATE_DELAYED')
    A.Profession:TransactionTick();check(not A.Profession.craftRun)
    local a,b=A.CraftMaterialPlan(first,5),A.CraftMaterialPlan(second,5)
    eq(a.entries[1].owned,5);eq(a.entries[1].need,0);eq(b.entries[1].owned,4);eq(b.entries[1].need,1)
    eq(#A.FeatureState().ledger,1);noPurchases()
end)

test('whole stack surplus is shared but required recipe materials remain reserved',function()
    local first,second=singleMaterialRecipes()
    T.setupItem(202,2,4,1);F.listings(202,{T.itemOffer(851,400,8)},false,true)
    local p=chooseRecipe(first,5);approveOrder();check(M.pending and M.pending.kind=='item')
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',851);eq(p.entries[1].need,0)
    p=A.CraftMaterialPlan(second,5);eq(p.entries[1].incoming,8);eq(p.entries[1].reserved,5)
    eq(p.entries[1].owned,3);eq(p.entries[1].need,2);eq(calls('buyItem'),1)
end)

test('completed material reservations stay idle and release is blocked during a purchase',function()
    local first,second,key=singleMaterialRecipes();chooseRecipe(first,5);approveOrder()
    check(not A.ReleaseCraftMaterials(first));confirmCommodity();A.RefreshSuite()
    local snapshots,old=0,A.BagSnapshot;A.BagSnapshot=function(...)snapshots=snapshots+1;return old(...)end
    local before=#T.calls();for _=1,30 do A.RefreshSuite()end
    eq(snapshots,0);eq(#T.calls(),before);A.BagSnapshot=old
    local revision=A.craftMaterialRevision;A.SyncCraftMaterialInventory(stock);eq(A.craftMaterialRevision,revision)
    check(A.ReleaseCraftMaterials(first));eq(A.CraftMaterialPlan(second,5).entries[1].need,0)
    eq(calls('confirmPurchase'),1)
end)

test('untracked bag removals cannot leave more material reservations than actual stock',function()
    local first,second,key=singleMaterialRecipes();stock[key]=10
    legacyReservation(first,5);legacyReservation(second,5);stock[key]=7;A.CaptureInventory(false)
    local a,b=A.CraftMaterialPlan(first,5),A.CraftMaterialPlan(second,5)
    eq(a.entries[1].owned+b.entries[1].owned,7);eq(a.entries[1].need+b.entries[1].need,3)
    stock[key]=0;A.CaptureInventory(false)
    check(not A.HasCraftMaterialReservation(first));check(not A.HasCraftMaterialReservation(second))
    eq(A.CraftMaterialPlan(first,5).entries[1].need,5);eq(A.CraftMaterialPlan(second,5).entries[1].need,5);noPurchases()
end)

local function reservedCrafts()
    local first,second,key=singleMaterialRecipes();stock[key]=20
    legacyReservation(first,5);legacyReservation(second,5)
    first.spellID,second.spellID=first.id,second.id
    A.ahOpen=false;A.suite:Hide();A.Profession.craftRun=nil
    return first,second,key
end
local function craftReceipt(recipe,id)
    T.event('UNIT_SPELLCAST_SUCCEEDED','player','Cast-'..id,recipe.spellID)
    T.event('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=recipe.itemID,quantity=recipe.minimumOutput})
end

test('batch crafting releases only its recipe reservation after one coalesced bag update',function()
    local first,second,key=reservedCrafts()
    T.event('TRADE_SKILL_CRAFT_BEGIN',second.id)
    for i=1,5 do craftReceipt(second,i)end
    check(A.HasCraftMaterialReservation(second))
    stock[key]=15;stock[A.Key(second.key)]=5;T.event('BAG_UPDATE_DELAYED')
    check(not A.HasCraftMaterialReservation(second));check(A.HasCraftMaterialReservation(first))
    eq(A.CraftMaterialPlan(first,5).entries[1].reserved,0)
    eq(#A.FeatureState().ledger,0);noPurchases()
end)

test('repeated craft starts preserve pending reservation cleanup before bags catch up',function()
    local first,second,key=reservedCrafts()
    for i=1,5 do T.event('TRADE_SKILL_CRAFT_BEGIN',second.id);craftReceipt(second,i)end
    stock[key]=15;stock[A.Key(second.key)]=5;T.event('BAG_UPDATE_DELAYED')
    check(not A.HasCraftMaterialReservation(second));check(A.HasCraftMaterialReservation(first));noPurchases()
end)

test('normal consecutive crafts clear the full reservation while the auction window is closed',function()
    local first,second,key=reservedCrafts()
    for i=1,5 do
        T.event('TRADE_SKILL_CRAFT_BEGIN',second.id);craftReceipt(second,i)
        stock[key]=20-i;stock[A.Key(second.key)]=i
        T.event('BAG_UPDATE_DELAYED');A.Profession:TransactionTick()
        eq(A.CraftMaterialPlan(first,5).entries[1].reserved,5-i)
    end
    check(not A.HasCraftMaterialReservation(second));eq(#A.FeatureState().ledger,5);noPurchases()
end)

test('unrelated bag movement cannot block reservation cleanup or invent verified crafting costs',function()
    local first,second,key=reservedCrafts();local unrelated=A.Key(T.key(203));stock[unrelated]=7
    T.event('TRADE_SKILL_CRAFT_BEGIN',second.id);craftReceipt(second,1)
    stock[key]=19;stock[A.Key(second.key)]=1;stock[unrelated]=10;T.event('BAG_UPDATE_DELAYED')
    A.Profession:TransactionTick()
    eq(A.CraftMaterialPlan(first,5).entries[1].reserved,4)
    eq(#A.FeatureState().ledger,0);noPurchases()
end)

test('bag-first confirmations reconcile once and duplicate craft receipts cannot release more stock',function()
    local first,second,key=reservedCrafts();T.event('TRADE_SKILL_CRAFT_BEGIN',second.id)
    stock[key]=19;stock[A.Key(second.key)]=1;T.event('BAG_UPDATE_DELAYED')
    eq(A.CraftMaterialPlan(first,5).entries[1].reserved,5)
    craftReceipt(second,1);A.eventFrame.scripts.OnUpdate(nil,.2)
    eq(A.CraftMaterialPlan(first,5).entries[1].reserved,4)
    for _=1,3 do craftReceipt(second,1);T.event('BAG_UPDATE_DELAYED');A.eventFrame.scripts.OnUpdate(nil,.2)end
    eq(A.CraftMaterialPlan(first,5).entries[1].reserved,4);noPurchases()
end)

test('failed and unrelated casts retain unused reservations and confirmed partial batches release only used ingredients',function()
    local first,second,key=reservedCrafts();T.event('TRADE_SKILL_CRAFT_BEGIN',second.id)
    T.event('UNIT_SPELLCAST_SUCCEEDED','player','Unrelated',99999)
    T.event('UNIT_SPELLCAST_INTERRUPTED','player','Failed',second.spellID)
    T.event('BAG_UPDATE_DELAYED');eq(A.CraftMaterialPlan(first,5).entries[1].reserved,5)
    T.event('TRADE_SKILL_CRAFT_BEGIN',second.id)
    craftReceipt(second,1);craftReceipt(second,2)
    stock[key]=18;stock[A.Key(second.key)]=2;T.event('BAG_UPDATE_DELAYED')
    eq(A.CraftMaterialPlan(first,5).entries[1].reserved,3)
    T.advance(46);A.ReconcileCraftReservations();eq(A.CraftMaterialPlan(first,5).entries[1].reserved,3);noPurchases()
end)

test('reservation cleanup handles multiple ingredients and output yields without multiplying consumption twice',function()
    local first,second,key=reservedCrafts();A.ahOpen=true;A.suite:Show()
    local herb=A.Key(T.key(201));stock[herb]=20
    second.minimumOutput,second.output=2,2;second.reagents={{id=202,quantity=1},{id=201,quantity=2}}
    A.Profession:Changed();A.RefreshSuite();for _=1,1000 do A.BackgroundTick();if not A.craftCatalogueJob then break end end
    legacyReservation(second,6);A.ahOpen=false;T.event('TRADE_SKILL_CRAFT_BEGIN',second.id)
    for i=1,3 do craftReceipt(second,i)end
    stock[key]=17;stock[herb]=14;stock[A.Key(second.key)]=6;T.event('BAG_UPDATE_DELAYED')
    check(not A.HasCraftMaterialReservation(second));check(A.HasCraftMaterialReservation(first));noPurchases()
end)

test('recipes sharing an output attribute reservation cleanup to the most recently started recipe',function()
    local first,second,key=reservedCrafts();A.ahOpen=true;A.suite:Show();A.ReleaseCraftMaterials(second)
    second.itemID,second.key=first.itemID,first.key
    A.Profession:Changed();A.RefreshSuite();for _=1,1000 do A.BackgroundTick();if not A.craftCatalogueJob then break end end
    legacyReservation(second,5);A.ahOpen=false
    T.event('TRADE_SKILL_CRAFT_BEGIN',first.id);craftReceipt(first,1)
    stock[key]=19;stock[A.Key(first.key)]=1;T.event('BAG_UPDATE_DELAYED');A.Profession:TransactionTick()
    T.event('TRADE_SKILL_CRAFT_BEGIN',second.id)
    T.event('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=second.itemID,quantity=1})
    stock[key]=18;stock[A.Key(second.key)]=2;T.event('BAG_UPDATE_DELAYED');A.Profession:TransactionTick()
    eq(A.CraftMaterialPlan(first,5).entries[1].reserved,4);eq(A.CraftMaterialPlan(second,5).entries[1].reserved,4);noPurchases()
end)

test('reservation cleanup stops reading bags after completed crafting events settle',function()
    local first,second,key=reservedCrafts();T.event('TRADE_SKILL_CRAFT_BEGIN',second.id)
    for i=1,5 do craftReceipt(second,i)end
    stock[key]=15;stock[A.Key(second.key)]=5;T.event('BAG_UPDATE_DELAYED');A.Profession.craftRun=nil
    check(not A.craftReservationsDirty and not A.PendingCraftReservations())
    local snapshots,old=0,A.BagSnapshot;A.BagSnapshot=function(...)snapshots=snapshots+1;return old(...)end
    local requests=#T.calls()
    for _=1,100 do A.eventFrame.scripts.OnUpdate(nil,.1)end
    eq(snapshots,0);eq(#T.calls(),requests);A.BagSnapshot=old
end)


test('craft material previews update from saved prices without authorizing purchases',function()
    local r=reset();A.RefreshSuite();local ui=A.suite.craftMaterials;local count=#T.calls()
    M:Remember(T.key(201),'Herb',100,100);M:Remember(T.key(202),'Vial',50,100)
    A.RefreshCraftMaterialControls(A.suite,false)
    local plan=ui.plan
    eq(plan.entries[1].estimate,600);eq(plan.entries[2].estimate,150)
    eq(plan.entries[1].cost,nil);check(not plan.ready and not ui.buy.enabled)
    check(ui.rows[1].cost:GetText():find('~',1,true));eq(#T.calls(),count)
    M:Remember(T.key(201),'Herb',150,100);A.RefreshCraftMaterialControls(A.suite,false)
    check(ui.plan~=plan);eq(ui.plan.entries[1].estimate,900)
    local cached=ui.plan
    for _=1,20 do A.RefreshCraftMaterialControls(A.suite,false)end
    eq(ui.plan,cached);eq(#T.calls(),count)
end)

test('material previews retain explicit empty quotes and subtract owned quantities',function()
    local r=reset();stock[A.Key(T.key(201))]=4
    M:Remember(T.key(201),'Herb',100,100);M:Remember(T.key(202),'Vial',50,100)
    local p=A.CraftMaterialPreview(r,3);eq(p.entries[1].need,2);eq(p.entries[1].estimate,200)
    M:Remember(T.key(201),'Herb',nil,0)
    p=A.CraftMaterialPreview(r,3);eq(p.entries[1].estimate,nil)
    eq(p.entries[2].estimate,150);eq(p.entries[1].cost,nil);check(not p.ready);noPurchases()
end)

test('new saved estimates do not replace a live checked material order or its limits',function()
    local r=reset();local plan=checkPrices(r)
    local quote=plan.entries[1].quote;local cost=plan.entries[1].cost;local cap=plan.entries[1].unitMaximum
    M:Remember(T.key(201),'Herb',1000000,100)
    A.ResetMarketPriceCache();A.RefreshCraftMaterialControls(A.suite,false)
    eq(A.suite.craftMaterials.plan,plan);eq(plan.entries[1].quote,quote)
    eq(plan.entries[1].cost,cost);eq(plan.entries[1].unitMaximum,cap);eq(plan.entries[1].estimate,nil);noPurchases()
    A.craftMaterialOrder=nil;A.RefreshCraftMaterialControls(A.suite,false)
    eq(A.suite.craftMaterials.plan.entries[1].estimate,6000000);check(not A.suite.craftMaterials.buy.enabled)
end)

test('material progress counts server receipts and survives completion refreshes and tab changes',function()
    local r=reset();stock[A.Key(T.key(201))]=2;local plan=checkPrices(r)
    approveOrder();local g=plan.tradeProgress
    eq(g.total,2);eq(g.done,0);eq(g.unitTotal,9);eq(g.units,0);eq(g.state,'Waiting for quote')
    local pending=M.pending;local quote=pending.craftOrder.entry.quote
    T.event('COMMODITY_PRICE_UPDATED',quote.highest,quote.cost)
    eq(g.done,0);eq(g.state,'Waiting for server')
    T.event('COMMODITY_PURCHASE_SUCCEEDED');eq(g.done,1);eq(g.units,6);eq(g.spent,900)
    T.event('COMMODITY_PURCHASE_SUCCEEDED');eq(g.done,1);eq(g.spent,900)
    settle();eq(g.state,'Ready for next click')
    check(T.plain(A.suite.craftMaterials.status:GetText()):find('1/2 materials',1,true))
    buyNext();confirmCommodity();eq(g.done,2);eq(g.units,9);eq(g.spent,1050);eq(g.state,'Complete')
    local queries=calls('search');A.OpenSuite('Scan');A.OpenSuite('Crafting')
    local row;for _,candidate in ipairs(A.suite.data)do if candidate.recipe.id==11 then row=candidate end end
    A.SelectItemRow(row);A.suite.craftCount:SetText('3');A.RefreshSuite()
    check(T.plain(A.suite.craftMaterials.status:GetText()):find('Complete',1,true))
    check(T.plain(A.suite.craftMaterials.status:GetText()):find('2/2 materials',1,true))
    eq(calls('search'),queries);eq(calls('startPurchase'),2)
end)

test('material timeout and Stop retain counts without claiming an unconfirmed purchase',function()
    local r=reset();local plan=checkPrices(r);approveOrder();local g=plan.tradeProgress
    local quote=M.pending.craftOrder.entry.quote
    T.event('COMMODITY_PRICE_UPDATED',quote.highest,quote.cost)
    M:Stop('Stopped by you');eq(g.done,0);eq(g.state,'Waiting for server')
    T.event('COMMODITY_PURCHASE_SUCCEEDED');eq(g.done,1);eq(g.state,'Stopped');check(not plan.auto)
    eq(calls('startPurchase'),1);check(T.plain(A.suite.craftMaterials.status:GetText()):find('1/2 materials',1,true))
    r=reset();plan=checkPrices(r);approveOrder();g=plan.tradeProgress
    T.advance(46);M:Tick();eq(g.done,0);eq(g.spent,0);eq(g.state,'Not confirmed')
    check(A.suite.craftMaterials.status:GetText():find('Action timed out',1,true));check(not plan.auto)
end)


test('owned materials stay visible but never block buying a complete additional recipe batch',function()
    local r=reset();stock[A.Key(T.key(201))]=999;stock[A.Key(T.key(202))]=999
    A.inventoryRevision=A.inventoryRevision+1;A.RefreshSuite()
    local ui=A.suite.craftMaterials
    eq(ui.rows[1].have:GetText(),'999');eq(ui.rows[1].buy:GetText(),'6')
    eq(ui.rows[2].have:GetText(),'999');eq(ui.rows[2].buy:GetText(),'3')
    local p=checkPrices(r);check(p.ready and ui.buy.enabled);eq(A.CraftMaterialTotals(p),1050)
    check(not A.HasCraftMaterialReservation(r))
    approveOrder();eq(M.pending.quantity,6);confirmCommodity();settle()
    eq(p.entries[1].purchased,6);eq(p.entries[1].need,0);eq(p.entries[2].need,3)
    eq(ui.rows[1].have:GetText(),'1005');eq(ui.rows[1].buy:GetText(),'0')
    buyNext();confirmCommodity();check(not p.auto);eq(p.entries[2].need,0)
    local order=A.FeatureState().craftShopping.orders[p.reservationKey]
    eq(order.amounts[A.Key(T.key(201))],6);eq(order.amounts[A.Key(T.key(202))],3)
    p=checkPrices(r);eq(p.spent,0);eq(p.entries[1].need,6);eq(p.entries[2].need,3)
    eq(calls('confirmPurchase'),2)
end)

test('rechecking a partial recipe batch after a limit edit does not repurchase its confirmed first material',function()
    local r=reset();local p=checkPrices(r);approveOrder();confirmCommodity();settle()
    eq(p.entries[1].purchased,6);eq(p.entries[2].need,3);eq(p.spent,900)
    A.SetCraftMaterialLimit(r,202,'60c')
    local searches=calls('search');check(A.CheckCraftMaterials(r,3));settle()
    p=A.craftMaterialOrder;eq(p.entries[1].purchased,6);eq(p.entries[1].need,0)
    eq(p.entries[2].need,3);eq(p.spent,900);eq(A.CraftMaterialTotals(p),150)
    eq(calls('search'),searches+2);eq(p.prepared.entry.key.itemID,202)
    stock[A.Key(T.key(201))]=6;A.CaptureInventory(false);A.RefreshSuite()
    check(p.ready);eq(p.entries[1].incoming,0);eq(p.entries[1].need,0)
    buyNext();eq(M.pending.key.itemID,202);confirmCommodity();eq(p.spent,1050)
    local order=A.FeatureState().craftShopping.orders[p.reservationKey]
    eq(order.amounts[A.Key(T.key(201))],6);eq(order.amounts[A.Key(T.key(202))],3)
    eq(calls('confirmPurchase'),2)
end)

test('repeat completed batches reserve only new purchases and cleanup consumes both batches once',function()
    local first,_,key=singleMaterialRecipes()
    local p=chooseRecipe(first,5);approveOrder();confirmCommodity()
    p=chooseRecipe(first,5);eq(p.entries[1].need,5);approveOrder();confirmCommodity()
    local order=A.FeatureState().craftShopping.orders[p.reservationKey]
    eq(order.amounts[key],10);eq(p.entries[1].incoming,10)
    stock[key]=10;A.CaptureInventory(false);eq(p.entries[1].need,0)
    A.CraftMaterialsConsumed(first,{[key]=10},{[key]=0})
    check(not A.HasCraftMaterialReservation(first));eq(calls('confirmPurchase'),2)
end)

A.BagSnapshot,GetMoney=originalBags,originalMoney
AH.StartCommoditiesPurchase,AH.PlaceBid=originalStart,originalBid
