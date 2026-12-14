local T=...
local A,M,P,F,test,eq,check=T.A,T.M,T.A.Profession,T.scan,T.test,T.eq,T.check
local AH=C_AuctionHouse;local start,bid=AH.StartCommoditiesPurchase,AH.PlaceBid
local clicking=false
local function click(fn)
    clicking=true;local ok,why=pcall(fn);clicking=false;if not ok then error(why)end
end
AH.StartCommoditiesPurchase=function(...)check(clicking,'Capped purchases must start on a click');return start(...)end
AH.PlaceBid=function(...)check(clicking,'Capped item purchases must start on a click');return bid(...)end
local function settle()
    for _=1,1000 do
        T.tick();A.BackgroundTick();A.RefreshProfessions()
        local job=M.job
        if job and job.waiting then T.event(job.commodity and 'COMMODITY_SEARCH_RESULTS_UPDATED' or 'ITEM_SEARCH_RESULTS_UPDATED',job.commodity and job.key.itemID or job.key)end
        if not P.firstAidJob and not M:Busy()then return end
    end
    error('Capped material check did not settle')
end
local function reset(rows,commodity)
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.options.conservative=false
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    A.craftMaterialOrder,A.craftMaterialReceipts=nil,nil;P.craftRun=nil
    for _,id in ipairs({6451,4306})do T.setupItem(id,1,7,1)end
    if commodity==false then T.setupItem(4306,1,4,1)end
    F.item(6451).vendor=400
    A.BuiltinRecipes={['First Aid']={{s=7929,i=6451,n='Heavy Silk Bandage',c=1,req=180,r={{4306,2,'Silk Cloth'}}}}}
    local recipe=P:CatalogueRecipe(A.BuiltinRecipes['First Aid'][1],'First Aid');recipe.ownerVerified=true
    P:State().recipes['7929']=recipe;P:Changed();M:Remember(T.key(4306),'Silk Cloth',150,200)
    F.listings(4306,rows or {{unitPrice=150,quantity=20},{unitPrice=1000000,quantity=80}},commodity~=false,true)
    A.OpenProfessions('First Aid');settle();local v=A.professionPanel
    v.rows[1].scripts.OnClick(v.rows[1]);v.fields[1]:SetText('50');v.fields[2]:SetText('1s 50c');A.RefreshProfessions()
    return v,recipe
end
local function calls(name)local n=0;for _,c in ipairs(T.calls())do if c.name==name then n=n+1 end end;return n end
local function checkPrices(v)check(P:CheckFirstAidMaterials(v));settle();return A.craftMaterialOrder end
local function buy(v)click(v.actions[2].scripts.OnClick)end
local function quote(unit,total)T.event('COMMODITY_PRICE_UPDATED',unit,total)end
local function noPurchases()eq(calls('confirmPurchase'),0);eq(calls('buyItem'),0)end

test('First Aid dropdown view retains quantity and explicit unit-price controls',function()
    local v=reset();check(not v.tabs['First Aid']);check(not v.tools)
    check(v.fields[1]:IsShown() and v.fields[2]:IsShown());check(not v.actions[2].enabled)
    eq(T.plain(v.fieldLabels[2]:GetText()),'Max/unit');eq(calls('search'),0);noPurchases()
end)
test('First Aid displays confirmed cloth against the full order and the last checked upper tier',function()
    local v=reset({{unitPrice=150,quantity=20},{unitPrice=400,quantity=80}})
    checkPrices(v);local ui=v.firstAid
    local function counts(n,left)
        A.RefreshProfessions();local text=T.plain(ui.purchaseProgress:GetText())
        check(ui.purchaseProgress:IsShown());check(text:find('Bought '..n..' of 100 ',1,true),text)
        check(text:find(left..' remaining',1,true),text);check(text:find('4s 00c each | Your limit 1s 50c',1,true),text)
    end
    counts(0,100);buy(v);quote(150,3000);counts(0,100)
    T.event('COMMODITY_PURCHASE_SUCCEEDED');counts(20,80)
    ui.details.scripts.OnClick();check(not ui.purchaseProgress:IsShown())
    ui.details.scripts.OnClick();counts(20,80);eq(calls('startPurchase'),1)
end)
test('First Aid caps a hundred-cloth request at twenty cheap cloth and never quotes the expensive eighty',function()
    local v=reset();local plan=checkPrices(v);local e=plan.entries[1]
    eq(e.need,100);eq(e.quote.quantity,20);eq(e.cost,3000);eq(e.unitMaximum,150);check(e.quote.partial)
    eq(plan.prepared.quote.quantity,20);check(plan.status:find('Only 20 of 100',1,true));eq(v.actions[2]:GetText(),'Buy now (20)')
    eq(calls('startPurchase'),0);noPurchases();eq(calls('browse'),0);eq(calls('replicate'),0)
end)

test('First Aid material panel reuses previews and keeps prepared caps through detail toggles',function()
    local v=reset();local old=A.CraftMaterialPlan;local rebuilds=0
    A.CraftMaterialPlan=function(...)rebuilds=rebuilds+1;return old(...)end
    local ok,err=pcall(function()
        A.RefreshProfessions();local initial=rebuilds;local preview=v.firstAid.plan
        for _=1,30 do A.RefreshProfessions()end
        eq(rebuilds,initial);eq(v.firstAid.plan,preview);eq(v.firstAid.rows[1].buy:GetText(),'100')
        v.fields[1]:SetText('40');v.fields[1].scripts.OnTextChanged();eq(v.firstAid.rows[1].buy:GetText(),'80')
        local p=checkPrices(v);local quote=p.prepared;local requests=#T.calls()
        v.firstAid.details.scripts.OnClick();v.firstAid.details.scripts.OnClick()
        eq(A.craftMaterialOrder,p);eq(p.prepared,quote);eq(v.fields[1]:GetText(),'40');eq(P:ParseMoney(v.fields[2]:GetText()),150)
        check(v.actions[2].enabled);eq(#T.calls(),requests);noPurchases()
        v.firstAid.history.scripts.OnClick();check(A.suite.itemView:IsShown())
        A.suite.itemView.back.scripts.OnClick();check(A.FirstAidVisible());eq(A.craftMaterialOrder,p);eq(p.prepared,quote)
        eq(#T.calls(),requests);check(v.actions[2].enabled)
        v.fields[2]:SetText('100g');v.fields[2].scripts.OnTextChanged()
        check(not v.actions[2].enabled);check(v.firstAid.feedback:GetText():find('vendor profit',1,true));noPurchases()
    end)
    A.CraftMaterialPlan=old;check(ok,err)
end)
test('First Aid buys the whole safe commodity batch in one click and stops after the partial fill',function()
    local v=reset();local plan=checkPrices(v);buy(v)
    eq(calls('startPurchase'),1);eq(M.pending.quantity,20);eq(M.pending.limit,150);eq(M.pending.maxTotal,3000)
    quote(150,3000);eq(M.pending.state,'waiting');eq(calls('confirmPurchase'),1)
    T.event('COMMODITY_PURCHASE_SUCCEEDED');eq(plan.spent,3000);eq(plan.entries[1].need,80)
    check(not plan.auto and not plan.ready and not M.pending and not M:Busy());eq(calls('startPurchase'),1)
    check(plan.status:find('80 still needed',1,true));check(not A.suite.review:IsShown())
end)
test('First Aid accepts safe mixed price tiers and excludes owned stock from the final depth check',function()
    local v=reset({{unitPrice=100,quantity=15,numOwnerItems=5,containsOwnerItem=true},{unitPrice=150,quantity=10}})
    local plan=checkPrices(v);eq(plan.prepared.quote.quantity,20);eq(plan.prepared.total,2500)
    buy(v);quote(125,2500);eq(calls('confirmPurchase'),1);eq(M.pending.state,'waiting')
    T.event('COMMODITY_PURCHASE_SUCCEEDED');eq(plan.spent,2500);eq(plan.entries[1].need,80)
end)
test('First Aid price improvements never use leftover budget to extend the approved partial quantity',function()
    local v=reset();local plan=checkPrices(v);buy(v)
    F.listings(4306,{{unitPrice=100,quantity=20},{unitPrice=1000000,quantity=80}},true,true)
    quote(100,2000);eq(calls('confirmPurchase'),1);T.event('COMMODITY_PURCHASE_SUCCEEDED')
    eq(plan.spent,2000);eq(plan.entries[1].need,80);eq(plan.entries[1].approvedQuantity,0)
    check(not plan.auto and not plan.ready and not M:Busy());eq(calls('startPurchase'),1)
end)
test('First Aid cannot approve an expensive server quote even after a safe initial search',function()
    local v=reset();checkPrices(v);buy(v);quote(1000000,20000000)
    check(not M.pending);noPurchases();check(not A.craftMaterialOrder.auto)
    check(T.plain(M.status):find('Server quote 100g 00s 00c per unit exceeds your limit of 1s 50c',1,true))
    A.RefreshProfessions();check(not v.firstAid.purchaseProgress:GetText():find('Next tier',1,true))
end)
test('First Aid rejects an above-limit price tier hidden by a cheap average server quote',function()
    local v=reset();checkPrices(v);buy(v)
    F.listings(4306,{{unitPrice=100,quantity=10},{unitPrice=200,quantity=10}},true,true)
    quote(150,3000);check(not M.pending);noPurchases();check(M.status:find('price limit',1,true))
    A.RefreshProfessions();local text=T.plain(v.firstAid.purchaseProgress:GetText())
    check(text:find('2s 00c each | Your limit 1s 50c',1,true),text)
end)
test('First Aid rejects server totals that do not match the verified commodity price ladder',function()
    local v=reset();checkPrices(v);buy(v);quote(145,2900)
    check(not M.pending);noPurchases();check(M.status:find('differ',1,true))
end)
test('First Aid rejects incomplete live price ladders instead of trusting an average price',function()
    local v=reset();checkPrices(v);buy(v)
    F.listings(4306,{{unitPrice=150,quantity=20}},true,false)
    quote(150,3000);check(not M.pending);noPurchases()
end)
test('First Aid rejects zero negative invalid and unprofitable unit caps',function()
    local v=reset()
    for _,value in ipairs({'0c','-1c','junk','2s','100g'})do
        v.fields[2]:SetText(value);check(not P:CheckFirstAidMaterials(v));eq(calls('search'),0);noPurchases()
    end
    v.fields[2]:SetText('1s99c');check(P:FirstAidDraft(v));v.fields[1]:SetText('0');check(not P:CheckFirstAidMaterials(v))
end)
test('First Aid changing quantity or cap invalidates a prepared order and blocks its server confirmation',function()
    local v=reset();local plan=checkPrices(v);v.fields[1]:SetText('51');v.fields[1].scripts.OnTextChanged();A.RefreshProfessions()
    check(not plan.ready and not v.actions[2].enabled);buy(v);eq(calls('startPurchase'),0)
    checkPrices(v);buy(v);v.fields[2]:SetText('1s49c');quote(150,3000);check(not M.pending);noPurchases()
end)
test('First Aid tab changes invalidate pending material purchases',function()
    local v=reset();checkPrices(v);buy(v);v.page='Recipes';quote(150,3000)
    check(not M.pending);noPurchases()
end)
test('First Aid rechecks vendor profitability before confirming a material purchase',function()
    local v=reset();checkPrices(v);buy(v);F.item(6451).vendor=200;quote(150,3000)
    check(not M.pending);noPurchases()
end)
test('First Aid only quotes complete crafts and never exceeds the requested material quantity',function()
    local v=reset({{unitPrice=150,quantity=21},{unitPrice=1000000,quantity=80}});local plan=checkPrices(v)
    eq(plan.prepared.quote.quantity,20);eq(plan.prepared.total,3000)
    v.fields[1]:SetText('3');plan=checkPrices(v);eq(plan.prepared.quote.quantity,6);eq(plan.prepared.total,900)
end)
test('First Aid buys additional cloth despite bag stock and reserves its confirmed purchase',function()
    local v,recipe=reset();T.bag({itemID=4306,hyperlink='item:4306',stackCount=10});A.CaptureInventory(false)
    local plan=checkPrices(v);eq(plan.entries[1].need,100)
    buy(v);quote(150,3000);T.event('COMMODITY_PURCHASE_SUCCEEDED');eq(plan.entries[1].need,80)
    check(A.HasCraftMaterialReservation(recipe));eq(plan.entries[1].owned,30)
end)
test('First Aid handles whole-stack auctions without overshooting quantity or crossing the unit cap',function()
    local v=reset({{auctionID=901,quantity=20,buyoutAmount=3000,itemLink='item:4306'},
        {auctionID=902,quantity=80,buyoutAmount=80000000,itemLink='item:4306'}},false)
    local plan=checkPrices(v);eq(#plan.entries[1].quote.lots,1);eq(plan.prepared.row.auctionID,901)
    buy(v);eq(calls('buyItem'),1);eq(M.pending.row.auctionID,901);eq(M.pending.total,3000)
end)
test('First Aid can complete a two-cloth craft with two single auctions',function()
    local lots={{auctionID=901,quantity=1,buyoutAmount=80,itemLink='item:4306'},
        {auctionID=902,quantity=1,buyoutAmount=100,itemLink='item:4306'},
        {auctionID=903,quantity=1,buyoutAmount=1000000,itemLink='item:4306'}}
    local v=reset(lots,false);local plan=checkPrices(v)
    eq(plan.entries[1].quote.cost,180);eq(#plan.entries[1].quote.lots,2)
    buy(v);eq(M.pending.row.auctionID,901);T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',901)
    F.listings(4306,{lots[2],lots[3]},false,true);settle()
    eq(plan.prepared.row.auctionID,902);buy(v);T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',902)
    eq(plan.spent,180);eq(calls('buyItem'),2);check(not plan.auto)
end)
test('First Aid whole-stack continuation retains the cap and stops after the approved cheap lots',function()
    local lots={{auctionID=901,quantity=10,buyoutAmount=1500,itemLink='item:4306'},
        {auctionID=902,quantity=10,buyoutAmount=1500,itemLink='item:4306'},
        {auctionID=903,quantity=80,buyoutAmount=80000000,itemLink='item:4306'}}
    local v=reset(lots,false);local plan=checkPrices(v);buy(v);eq(M.pending.row.auctionID,901)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',901);F.listings(4306,{lots[2],lots[3]},false,true);settle()
    eq(plan.spent,1500);eq(plan.prepared.row.auctionID,902);eq(plan.entries[1].unitMaximum,150)
    buy(v);T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',902);eq(plan.spent,3000);eq(plan.entries[1].need,80)
    eq(calls('buyItem'),2);check(not plan.auto);check(not M:Busy())
end)
test('capped material quotes reject oversized indivisible stacks and preserve the ordinary crafting quote behavior',function()
    reset();local result=T.marketSearch(4306,false,{{auctionID=901,quantity=200,buyoutAmount=20000,itemLink='item:4306'}})
    local q=A.CraftMaterialQuote(result,100,150,2);eq(q,nil)
    q=A.CraftMaterialQuote(result,100);eq(q.quantity,200);eq(q.cost,20000)
end)
test('First Aid stops when all available material listings exceed the chosen cap',function()
    local v=reset({{unitPrice=151,quantity=100},{unitPrice=1000000,quantity=100}});local plan=checkPrices(v)
    check(not plan.ready);check(not plan.prepared);check(not v.actions[2].enabled);eq(calls('startPurchase'),0);noPurchases()
end)
test('First Aid defaults to twenty copper above saved cloth while preserving vendor profit',function()
    local v=reset();P:ConfigureView();eq(P:ParseMoney(v.fields[2]:GetText()),170)
    M:Remember(T.key(4306),'Silk Cloth',190,200);P:Changed();settle()
    for _,r in ipairs(v.data)do if r.recipe.id==7929 then v.selected=r end end
    P:ConfigureView();eq(P:ParseMoney(v.fields[2]:GetText()),199);noPurchases()
    v.selected.materials[1].price=nil;P:ConfigureView();eq(v.fields[2]:GetText(),'');check(not P:FirstAidDraft(v));noPurchases()
end)
test('First Aid remainder requires approval and keeps its vendor break-even guard',function()
    local v=reset();checkPrices(v);buy(v);quote(150,3000);T.event('COMMODITY_PURCHASE_SUCCEEDED')
    F.listings(4306,{{unitPrice=180,quantity=80},{unitPrice=1000000,quantity=80}},true,true)
    check(A.ReviewCraftRemainder());settle();local p=A.craftMaterialOrder
    check(p.priceReview and p.prepared);eq(p.entries[1].unitMaximum,180);eq(p.prepared.quote.quantity,80)
    eq(P:ParseMoney(v.fields[2]:GetText()),150);eq(calls('startPurchase'),1)
    eq(v.actions[2]:GetText(),'Buy now (80)');check(v.actions[2].enabled);check(not v.actions[3]:IsShown())
    buy(v);eq(P:ParseMoney(v.fields[2]:GetText()),150);eq(M.pending.quantity,80)
    quote(180,14400);T.event('COMMODITY_PURCHASE_SUCCEEDED');eq(p.spent,17400);eq(p.entries[1].need,0)
end)
test('First Aid shows Not enough gold when the checked cloth order exceeds the wallet',function()
    local v=reset();local original=GetMoney
    GetMoney=function()return 2999 end
    local p=checkPrices(v);A.RefreshProfessions()
    eq(p.goldRequired,3000);eq(v.actions[2]:GetText(),'Not enough gold');check(not v.actions[2].enabled)
    check(T.plain(v.firstAid.feedback:GetText()):find('Not enough gold',1,true))
    eq(calls('startPurchase'),0);noPurchases();GetMoney=original
end)
test('First Aid cannot approve an unprofitable remainder even through the higher-price review',function()
    local v=reset();checkPrices(v);buy(v);quote(150,3000);T.event('COMMODITY_PURCHASE_SUCCEEDED')
    F.listings(4306,{{unitPrice=200,quantity=80}},true,true)
    check(A.ReviewCraftRemainder());settle();local p=A.craftMaterialOrder
    check(not v.actions[2].enabled);eq(v.actions[2]:GetText(),'No quote')
    eq(v.actions[1]:GetText(),'Recheck market prices');check(T.plain(v.firstAid.feedback:GetText()):find('vendor-profit limit',1,true))
    check(not p.ready and not p.prepared);buy(v);eq(calls('startPurchase'),1)
    eq(P:ParseMoney(v.fields[2]:GetText()),150)
    F.listings(4306,{{unitPrice=180,quantity=80}},true,true)
    v.actions[1].scripts.OnClick();settle();eq(v.actions[2]:GetText(),'Buy now (80)');check(v.actions[2].enabled)
    eq(A.craftMaterialOrder.prepared.quote.quantity,80);eq(calls('startPurchase'),1)
end)
AH.StartCommoditiesPurchase,AH.PlaceBid=start,bid
T.reset();T.bag(nil)
