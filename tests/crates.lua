local T=...
local A,M,P,F,test,eq,check=T.A,T.M,T.A.Profession,T.scan,T.test,T.eq,T.check
local catalogue,levelAPI,quests=A.Crates,UnitLevel,C_QuestLog
local level=60
local function settle()
    for _=1,1500 do
        T.tick();A.BackgroundTick();A.RefreshProfessions();local j=M.job
        if j and j.waiting then T.event(j.commodity and 'COMMODITY_SEARCH_RESULTS_UPDATED' or 'ITEM_SEARCH_RESULTS_UPDATED',j.commodity and j.key.itemID or j.key)end
        if not P.crateJob and not M:Busy()then return end
    end
    error('Crate calculation or purchase did not settle')
end
local function reset(all)
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.options.conservative=false
    A.craftMaterialOrder,A.craftMaterialReceipts=nil,nil;P.craftRun=nil
    level=60;UnitLevel=function()return level end;C_QuestLog={IsOnQuest=function()return true end,IsQuestFlaggedCompleted=function()return true end}
    A.Crates=all and catalogue or {
        {id=501,name='Test Herbs',minLevel=10,quality=1,tier='Apprentice',favor=5,fills={{id=101,name='Peacebloom',quantity=20},{id=201,name='Earthroot',quantity=10}}},
        {id=502,name='Test Ore',minLevel=10,quality=2,tier='Journeyman',favor=20,fills={{id=102,name='Tin',quantity=10}}},
        {id=503,name='Test Artisan',minLevel=35,quality=1,tier='Artisan',fills={{id=101,name='Peacebloom',quantity=1}}},
    }
    for _,id in ipairs({501,502,503,101,102,201})do T.setupItem(id,1,id>=501 and 4 or 7,1);F.item(id).maxStack=id>=501 and 1 or 200 end
    for _,id in ipairs({501,502,503})do M:Remember(T.key(id),'Crate',100,20)end
    M:Remember(T.key(101),'Peacebloom',10,100);M:Remember(T.key(201),'Earthroot',15,100);M:Remember(T.key(102),'Tin',100,100)
    F.listings(501,{{auctionID=901,buyoutAmount=100,quantity=1,itemLink='item:501'}},false,true)
    F.listings(201,{{unitPrice=15,quantity=100}},true,true)
    A.OpenProfessions('Crates');settle();local v=A.professionPanel;v.writDetailsExpanded=false
    return v
end
local function select(v,id)
    for _,row in ipairs(v.data)do if row.crate.id==id then v.selected=row;v.crateFillID=nil;A.RefreshProfessions();return row end end
    error('Crate not found')
end
local function calls(name)local n=0;for _,c in ipairs(T.calls())do if c.name==name then n=n+1 end end;return n end

test('crate catalogue has 30 unique crates and explicitly unknown Artisan rewards',function()
    local seen,known,options={},0,0
    eq(#catalogue,30)
    for _,c in ipairs(catalogue)do
        check(not seen[c.id]);seen[c.id]=true;check(c.minLevel>0 and #c.fills>0)
        if c.favor then known=known+1;check(c.favor>0)else eq(c.tier,'Artisan')end
        for _,f in ipairs(c.fills)do check(f.id>0 and f.quantity>0 and f.name~='');options=options+1 end
    end
    eq(known,22);eq(options,96)
end)
test('unchanged bags and passing a minute reuse the crate list until prices expire',function()
    reset();A.SaveQuality({fullScan=false,maxAgeHours=1,minDays=0,minSamples=0})
    A.RefreshProfessions();settle();local cache=P.crateCache
    local rev=A.inventoryRevision
    A.CaptureInventory(false,true);eq(A.inventoryRevision,rev)
    T.advance(61);local rows,_,pending=P:CrateRows('')
    eq(rows,cache.rows);check(not pending);check(cache.refreshAt)
    T.advance(cache.refreshAt-time()+1);rows,_,pending=P:CrateRows('')
    check(pending)
end)
test('crate rankings use one cheapest bundle plus one crate per base favor',function()
    local v=reset();local row=v.data[1]
    eq(row.crate.id,501);eq(row.fill.id,201);eq(row.crateCost,100);eq(row.fillCost,150);eq(row.total,250);eq(row.perRep,50)
    eq(v.data[2].crate.id,502);eq(v.data[2].perRep,55);eq(v.data[3].crate.id,503);eq(v.data[3].perRep,nil)
    eq(T.plain(v.amountHeading:GetText()),'Crate cost');eq(T.plain(v.statusHeading:GetText()),'Fill cost')
    eq(T.plain(v.profitHeading:GetText()),'Favor');eq(T.plain(v.batchHeading:GetText()),'Cost / favor')
    eq(v.tabs.Writs:GetText(),"Merchant's Favor");check(v.commerceTabs.Crates:IsShown());check(not v.commerceTabs.Crates.enabled)
    check(not v.writDestination:IsShown() and not v.writAverage:IsShown());eq(#T.calls(),0)
    local cache=P.crateCache;for _=1,100 do A.RefreshProfessions();A.BackgroundTick()end;eq(P.crateCache,cache);eq(#T.calls(),0)
end)
test('crate sorting filters and scrolling keep all tiers available without profession imports',function()
    local v=reset();P:CrateSettings().sort='Total';A.RefreshProfessions();settle();eq(v.data[1].crate.id,503)
    P:CrateSettings().tier='Apprentice';A.RefreshProfessions();settle();eq(#v.data,1)
    P:CrateSettings().tier=nil;v.queryText='earthroot';A.RefreshProfessions();settle();eq(#v.data,1)
    v=reset(true);eq(#v.data,30);check(v.writScroll:IsShown());P:ScrollWrits(v,15);eq(v.offset,15);check(v.rows[15].data==v.data[30])
    check(not v.previousPage:IsShown() and not v.nextPage:IsShown())
end)
test('crate missing prices and insufficient stock stay unknown and never rank as free',function()
    local v=reset();A.Crates[1].fills={{id=999,name='Unpriced',quantity=20}};P.crateCache=nil;A.RefreshProfessions();settle()
    local row=select(v,501);eq(row.total,nil);eq(row.perRep,nil);eq(v.data[1].crate.id,502)
    M:Remember(T.key(999),'Unpriced',1,2);A.RefreshProfessions();settle();row=select(v,501);eq(row.total,nil)
end)
test('crate owned credit excludes reserved items and is optional',function()
    local v=reset();local inv={interface=16001,bags={at=time(),counts={['501:0:0:0']=1,['201:0:0:0']=10}}}
    -- Use canonical keys so stock does not merge item variants incorrectly.
    inv.bags.counts={[A.Key(T.key(501))]=1,[A.Key(T.key(201))]=10};A.db.inventory={[M.scope]=inv}
    P:CrateSettings().owned=true;A.inventoryRevision=A.inventoryRevision+1;A.RefreshProfessions();settle()
    eq(select(v,501).total,0)
    P:State().craftShopping={orders={other={amounts={[A.Key(T.key(201))]=5}}}};A.craftMaterialRevision=(A.craftMaterialRevision or 0)+1
    A.RefreshProfessions();settle();eq(select(v,501).total,75)
    P:CrateSettings().owned=false;A.RefreshProfessions();settle();eq(select(v,501).total,250)
end)
test('crate purchase quotes live prices for one crate and the chosen bundle only',function()
    local v=reset();select(v,501);local recipe=P:WritPurchaseRecipe(v.selected)
    check(recipe and recipe.id=='crate:501:201');eq(recipe.reagents[1].quantity,1);eq(recipe.reagents[2].quantity,10)
    F.listings(501,{{auctionID=901,buyoutAmount=7000,quantity=1,itemLink='item:501'}},false,true)
    F.listings(201,{{unitPrice=1000,quantity=10}},true,true)
    v.writBuy.check.scripts.OnClick();settle();local p=A.craftMaterialOrder
    check(p.crate and p.ready,'Not ready: '..tostring(p.status)..' / '..tostring(M.status));eq(A.CraftMaterialTotals(p),17000);eq(p.entries[1].unitMaximum,7000);eq(p.entries[2].unitMaximum,1000)
    eq(v.crateFillID,201);eq(v.writBuy.buy:GetText(),'Buy now');eq(calls('buyItem'),0);eq(calls('startPurchase'),0)
    for _,c in ipairs(T.calls())do if c.name=='search'then check(c.args[1].itemID==501 or c.args[1].itemID==201)end end
    check(not v.writBuy.remainder:IsShown())
end)
test('crate purchases advance to filling items and never submit the next purchase without its click',function()
    local v=reset();select(v,501);v.writBuy.check.scripts.OnClick();settle();local p=A.craftMaterialOrder
    v.writBuy.buy.scripts.OnClick();eq(calls('buyItem'),1);T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',901);settle()
    eq(p.spent,100);eq(p.prepared.entry.key.itemID,201);eq(p.prepared.quote.quantity,10)
    eq(v.writBuy.buy:GetText(),'Buy next');check(v.writBuy.buy.enabled);eq(calls('startPurchase'),0)
    v.writBuy.buy.scripts.OnClick();eq(calls('startPurchase'),1);T.event('COMMODITY_PRICE_UPDATED',15,150);T.event('COMMODITY_PURCHASE_SUCCEEDED');settle()
    eq(p.spent,250);eq(p.entries[1].need,0);eq(p.entries[2].need,0);check(not v.writBuy.buy.enabled)
end)
test('crate live refresh keeps list selection scroll and chosen filling bundle fixed',function()
    local v=reset();select(v,501);local first,second=v.data[1].crate.id,v.data[2].crate.id
    F.listings(201,{{unitPrice=1000,quantity=100}},true,true)
    v.writBuy.check.scripts.OnClick();settle()
    eq(v.selected.crate.id,501);eq(v.data[1].crate.id,first);eq(v.data[2].crate.id,second)
    eq(v.crateFillID,201);eq(P:CrateSelectedFill(v.selected).id,201);check(A.WritOrderCurrent(A.craftMaterialOrder))
    v.crateFillID=101;A.RefreshProfessions();check(not A.WritOrderCurrent(A.craftMaterialOrder));check(not v.writBuy.buy.enabled)
end)
test('crate unknown favor and level restrictions are explicit without daily writ restrictions',function()
    local v=reset();local row=select(v,503);local text=P:CrateDetail(row)
    check(text:find('Favor reward unknown',1,true));check(P:WritPurchaseRecipe(row))
    level=10;A.RefreshProfessions();settle();row=select(v,503);local r,why=P:WritPurchaseRecipe(row)
    eq(r,nil);check(why:find('level 35',1,true));check(not v.writBuy.check.enabled)
    select(v,501);check(P:WritPurchaseRecipe(v.selected));check(v.writBuy.check.enabled)
    A.OpenProfessions('Writs');settle();eq(T.plain(v.statusHeading:GetText()),'Rep');check(not v.crateFill:IsShown())
end)
local function forged(v)
    v.cratePurpose.scripts.OnClick();T.choose('Forged reputation');settle();return v
end
test('forged crates count one empty crate and value 15 Favor for 50 base reputation',function()
    local v=forged(reset());local row=select(v,501)
    check(row.forged);eq(row.rep,50);eq(row.favorSpent,15);eq(row.crateCost,100)
    eq(row.favorSource.crate.id,501);eq(row.favorSource.perFavor,50);eq(row.receiptValue,750)
    eq(row.total,850);eq(row.perRep,17);eq(row.cashPerRep,2)
    eq(T.plain(v.statusHeading:GetText()),'Favor value*');eq(T.plain(v.profitHeading:GetText()),'Rep')
    check(not v.crateFill:IsShown());check(v.crateConversion:IsShown());eq(#T.calls(),0)
    eq(select(v,503).rep,50);eq(select(v,503).perRep,17);eq(P.crateCache.summary.unknownReward,0)
end)
test('forged Favor valuation ignores visible filters bag credit and unknown reward routes',function()
    local v=forged(reset());P:CrateSettings().tier='Artisan';v.queryText='Artisan';A.RefreshProfessions();settle()
    eq(#v.data,1);eq(v.data[1].crate.id,503);eq(v.data[1].favorSource.crate.id,501)
    eq(v.data[1].receiptValue,750)
    P:CrateSettings().owned=true;A.db.inventory={[M.scope]={interface=16001,bags={at=time(),counts={[A.Key(T.key(503))]=1,[A.Key(T.key(501))]=1,[A.Key(T.key(201))]=100}}}}
    A.inventoryRevision=A.inventoryRevision+1;A.RefreshProfessions();settle()
    eq(v.data[1].crateCost,0);eq(v.data[1].receiptValue,750);eq(v.data[1].perRep,15);eq(#T.calls(),0)
end)
test('forged Favor valuation excludes level locked and incomplete filling routes',function()
    local v=reset();A.Crates[2].favor=30;M:Remember(T.key(102),'Tin',1,100);A.Crates[2].minLevel=70
    forged(v);eq(select(v,501).favorSource.crate.id,501)
    A.Crates[2].minLevel=10;P.crateCache=nil;A.RefreshProfessions();settle();eq(select(v,501).favorSource.crate.id,502)
    M:Remember(T.key(102),'Tin',nil,0);A.RefreshProfessions();settle();eq(select(v,501).favorSource.crate.id,501)
    eq(#T.calls(),0)
end)
test('forged missing Favor valuation keeps known empty crate prices but unknown combined costs',function()
    local v=reset();for _,c in ipairs(A.Crates)do c.favor=nil end;forged(v)
    for _,row in ipairs(v.data)do eq(row.crateCost,100);eq(row.rep,50);eq(row.receiptValue,nil);eq(row.perRep,nil)end
    select(v,501);check(T.plain(v.writBuy.prices.limits:GetText()):find('Est. cost / rep: --',1,true))
    check(P:CrateDetail(v.selected):find('15 Favor is still required',1,true));eq(#T.calls(),0)
end)
test('forged purchase checks and buys only one empty crate without filling items or a currency purchase',function()
    local v=forged(reset());select(v,501);local recipe=P:WritPurchaseRecipe(v.selected)
    eq(recipe.id,'forged:501');eq(#recipe.reagents,1);eq(recipe.reagents[1].id,501);eq(recipe.reagents[1].quantity,1)
    v.writBuy.check.scripts.OnClick();settle();local p=A.craftMaterialOrder
    check(p.ready and p.forged);eq(#p.entries,1);eq(A.CraftMaterialTotals(p),100);eq(v.writBuy.buy:GetText(),'Buy now')
    eq(v.writBuy.prices.rows[2].name:GetText(),'Forged receipt');eq(T.plain(v.writBuy.prices.rows[2].total:GetText()),'15 Favor')
    for _,c in ipairs(T.calls())do if c.name=='search'then eq(c.args[1].itemID,501)end end
    eq(calls('buyItem'),0);eq(calls('startPurchase'),0)
    v.writBuy.buy.scripts.OnClick();eq(calls('buyItem'),1);T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',901);settle()
    eq(p.spent,100);eq(p.entries[1].need,0);check(not p.prepared and not v.writBuy.buy.enabled)
    eq(calls('startPurchase'),0);check(p.status:find('15 Favor',1,true))
    check(T.plain(v.writBuy.prices.limits:GetText()):find(A.PlainMoney(17),1,true))
end)
test('forged purpose changes invalidate filled crate quotes and cannot run during a transaction',function()
    local v=reset();select(v,501);v.writBuy.check.scripts.OnClick();settle();local filled=A.craftMaterialOrder
    forged(v);select(v,501);check(not A.WritOrderCurrent(filled));check(not v.writBuy.buy.enabled)
    v.cratePurpose.scripts.OnClick();M.pending={kind='test'};T.choose("Earn Merchant's Favor");check(P:ForgedCrateMode())
    M.pending=nil;v.cratePurpose.scripts.OnClick();T.choose("Earn Merchant's Favor");settle()
    check(not P:ForgedCrateMode());select(v,501);eq(#P:WritPurchaseRecipe(v.selected).reagents,2)
end)
test('forged valuation explains whole filling crates when 15 Favor is only part of their reward',function()
    local v=reset();A.Crates[2].favor=30;M:Remember(T.key(102),'Tin',10,100);forged(v);local row=select(v,501)
    eq(row.favorSource.crate.id,502);eq(row.favorSource.total,200)
    eq(row.receiptValue,100);eq(row.total,200);eq(row.perRep,4)
    local text=P:CrateDetail(row)
    check(text:find('needs 1 filled crate(s)',1,true));check(text:find('15 Favor left over',1,true));check(text:find('separate empty crate',1,true))
    check(text:find('No filling items',1,true));check(text:find('Requires Friendly',1,true))
end)
test('forged rows stay cached on warm tab switches and pinned during live empty crate checks',function()
    local v=reset()
    -- This tests warm reuse, not the intentional minute-based price expiry.
    -- Align the clock so earlier tests cannot move this loop across a minute.
    T.advance(60-time()%60);v=forged(v)
    local rows=v.data;local quote=P.CrateQuote;local n=0
    P.CrateQuote=function(...)n=n+1;return quote(...)end
    for _=1,20 do A.OpenProfessions('Writs');A.OpenProfessions('Crates');settle()end
    eq(v.data,rows);eq(n,0);eq(#T.calls(),0);P.CrateQuote=quote
    select(v,501);local first=v.data[1].crate.id
    F.listings(501,{{auctionID=901,buyoutAmount=7000,quantity=1,itemLink='item:501'}},false,true)
    v.writBuy.check.scripts.OnClick();settle();eq(v.selected.crate.id,501);eq(v.data[1].crate.id,first)
    eq(A.CraftMaterialTotals(A.craftMaterialOrder),7000);check(A.WritOrderCurrent(A.craftMaterialOrder))
end)
local function batchRows(price)
    return {{auctionID=901,buyoutAmount=price or 100,quantity=1,itemLink='item:501'},
        {auctionID=902,buyoutAmount=price or 100,quantity=1,itemLink='item:501'},
        {auctionID=903,buyoutAmount=10000,quantity=1,itemLink='item:501'}}
end
local function batchSetup(rows,commodity)
    local v=forged(reset());select(v,501)
    if commodity then F.item(501).maxStack=200;F.info(501,{quality=1,isCommodity=true,isEquipment=false}) end
    F.listings(501,rows or batchRows(),commodity==true,true)
    v.writBuy.check.scripts.OnClick();settle()
    return v,A.craftMaterialOrder
end
test('forged crate buying ignores owned stock and incoming mail and never leaves craft reservations',function()
    local v=forged(reset());select(v,501)
    T.bag({itemID=501,hyperlink='item:501',stackCount=5});A.inventoryRevision=A.inventoryRevision+1
    v.writBuy.check.scripts.OnClick();settle();local p=A.craftMaterialOrder
    eq(p.entries[1].need,1);check(p.entries[1].owned>=5);check(v.writBuy.buy.enabled)
    v.writBuy.buy.scripts.OnClick();T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',901);settle()
    eq(p.entries[1].need,0);eq(p.entries[1].purchased,1);check(not A.HasCraftMaterialReservation(p.recipe))
    -- A delayed server row can still expose the ID we just bought. Only a new ID can be submitted.
    v.writBuy.check.scripts.OnClick();settle();check(not v.writBuy.buy.enabled);eq(calls('buyItem'),1)
    F.listings(501,{{auctionID=902,buyoutAmount=100,quantity=1,itemLink='item:501'}},false,true)
    v.writBuy.check.scripts.OnClick();settle();local nextPlan=A.craftMaterialOrder
    eq(nextPlan.entries[1].need,1);eq(nextPlan.spent,0);check(v.writBuy.buy.enabled)
    v.writBuy.buy.scripts.OnClick();eq(calls('buyItem'),2)
end)
test('forged crate tier counts only the lowest available buyouts and excludes own duplicates and invalid rows',function()
    local grouped=A.ForgedCrateTier({commodity=false,rows={{price=75,quantity=1,listedQuantity=9,total=75,available=1,auctionID=310}}})
    eq(grouped.quantity,9);eq(grouped.cost,675)
    local rows={
        {price=100,quantity=1,total=100,available=1,auctionID=1},
        {price=100,quantity=2,total=200,available=2,auctionID=2},
        {price=100,quantity=2,total=200,available=2,auctionID=2},
        {price=200,quantity=1,total=200,available=1,auctionID=3},
        {price=1,quantity=1,total=1,available=1,auctionID=4,own=true},
        {price=1,quantity=1,total=1,available=0,auctionID=5},
        {price=0,quantity=1,total=0,available=1,auctionID=6},
        {price=1,quantity=1,total=100,available=1,auctionID=7}}
    local tier=A.ForgedCrateTier({rows=rows});eq(tier.price,100);eq(tier.quantity,3);eq(tier.cost,300);eq(#tier.result.rows,2)
    eq(A.ForgedCrateTier({rows={}}),nil)
end)
test('forged batch button displays available quantity and total',function()
    local v=forged(reset());v.selected=nil;A.RefreshProfessions()
    check(v.writBuy.buyAll:IsShown());check(not v.writBuy.buyAll.enabled)
    local p;v,p=batchSetup();local tier=p.entries[1].forgedTier
    eq(tier.quantity,2);eq(tier.cost,200);eq(v.writBuy.buyAll:GetText(),'Buy all (2)');check(v.writBuy.buyAll.enabled)
    check(T.plain(v.writBuy.prices.rows[1].have:GetText()):find('2 at '..A.PlainMoney(100),1,true))
    check(T.plain(v.writBuy.prices.rows[1].have:GetText()):find('All: '..A.PlainMoney(200),1,true))
    eq(calls('buyItem'),0)
    v,p=batchSetup({{auctionID=901,buyoutAmount=100,quantity=1,itemLink='item:501'},
        {auctionID=902,buyoutAmount=10000,quantity=1,itemLink='item:501'}})
    check(v.writBuy.buyAll:IsShown());eq(v.writBuy.buyAll:GetText(),'Buy all (1)');check(v.writBuy.buyAll.enabled)
    v.writBuy.buyAll.scripts.OnClick();eq(calls('buyItem'),1);eq(p.target,1);eq(p.forgedCeiling,100)
    check(v.writBuy.buyAll:IsShown());check(not v.writBuy.buyAll.enabled)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',901);settle()
    eq(p.spent,100);eq(p.entries[1].purchased,1);eq(p.entries[1].need,0);eq(calls('buyItem'),1)
    check(v.writBuy.buyAll:IsShown());check(not v.writBuy.buyAll.enabled)
    v=reset();check(not v.writBuy.buyAll:IsShown())
end)
test('forged batches buy each item auction on a fresh click and stop before the higher price',function()
    local v,p=batchSetup();local selected=v.selected;local first=v.data[1].crate.id
    v.writBuy.buyAll.scripts.OnClick();eq(calls('buyItem'),1);eq(p.target,2);eq(p.forgedCeiling,100)
    F.listings(501,{{auctionID=902,buyoutAmount=100,quantity=1,itemLink='item:501'},
        {auctionID=903,buyoutAmount=10000,quantity=1,itemLink='item:501'}},false,true)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',901);settle()
    eq(calls('buyItem'),1);eq(p.entries[1].need,1);eq(p.entries[1].purchased,1);check(A.WritOrderCurrent(p))
    eq(v.writBuy.buy:GetText(),'Buy next');check(v.writBuy.buy.enabled);check(v.writBuy.buyAll:IsShown());check(not v.writBuy.buyAll.enabled)
    eq(v.writBuy.prices.rows[2].quantity:GetText(),'2');eq(T.plain(v.writBuy.prices.rows[2].total:GetText()),'30 Favor')
    check(T.plain(v.writBuy.prices.limits:GetText()):find('100 base rep',1,true));check(T.plain(v.writBuy.prices.limits:GetText()):find(A.PlainMoney(17),1,true))
    eq(v.selected.crate.id,selected.crate.id);eq(v.data[1].crate.id,first)
    v.writBuy.buy.scripts.OnClick();eq(calls('buyItem'),2);T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',902);settle()
    eq(p.spent,200);eq(p.entries[1].need,0);eq(p.entries[1].purchased,2);check(not v.writBuy.buy.enabled)
    check(p.status:find('30 Favor',1,true));eq(calls('startPurchase'),0);check(not A.HasCraftMaterialReservation(p.recipe))
end)
test('forged batches accept whole stacks at the checked price while single crate purchases stay limited',function()
    local v,p=batchSetup({{auctionID=901,buyoutAmount=300,quantity=3,itemLink='item:501'}})
    check(not v.writBuy.buy.enabled);check(v.writBuy.buyAll.enabled);eq(p.entries[1].forgedTier.quantity,3)
    v.writBuy.buyAll.scripts.OnClick();eq(calls('buyItem'),1);eq(p.target,3)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',901);settle();eq(p.entries[1].purchased,3);eq(p.spent,300)
    check(not A.HasCraftMaterialReservation(p.recipe))
end)
test('forged commodity batch submits the entire lowest price tier and excludes owned stock',function()
    local v,p=batchSetup({{unitPrice=100,quantity=6,numOwnerItems=2,containsOwnerItem=true},{unitPrice=10000,quantity=80}},true)
    eq(p.entries[1].forgedTier.quantity,4);eq(p.entries[1].forgedTier.cost,400)
    v.writBuy.buyAll.scripts.OnClick();eq(calls('startPurchase'),1);eq(M.pending.quantity,4)
    T.event('COMMODITY_PRICE_UPDATED',100,400);T.event('COMMODITY_PURCHASE_SUCCEEDED');settle()
    eq(p.spent,400);eq(p.entries[1].need,0);eq(calls('buyItem'),0)
end)
test('forged batch stops if remaining cheap crates disappear instead of following the market upward',function()
    local v,p=batchSetup();v.writBuy.buyAll.scripts.OnClick();eq(calls('buyItem'),1)
    F.listings(501,{{auctionID=903,buyoutAmount=10000,quantity=1,itemLink='item:501'}},false,true)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',901);settle()
    check(not p.ready and not p.prepared);eq(p.spent,100);eq(p.entries[1].need,1)
    v.writBuy.buy.scripts.OnClick();eq(calls('buyItem'),1);eq(p.forgedCeiling,100)
end)
test('forged batch rejects stale search data and insufficient budget before placing any orders',function()
    local v,p=batchSetup();T.advance(31);v.writBuy.buyAll.scripts.OnClick();eq(calls('buyItem'),0);check(not p.forgedBatch)
    v,p=batchSetup();M.serial=M.serial+1;v.writBuy.buyAll.scripts.OnClick();eq(calls('buyItem'),0);check(not p.forgedBatch)
    v,p=batchSetup();local budget=A.BudgetAllows;A.BudgetAllows=function(cost)return cost<200 end
    v.writBuy.buyAll.scripts.OnClick();A.BudgetAllows=budget;eq(calls('buyItem'),0);check(not p.forgedBatch)
end)
test('forged batch cannot purchase a new selection or silently restart an already approved batch',function()
    local v,p=batchSetup();select(v,502);v.writBuy.buyAll.scripts.OnClick();eq(calls('buyItem'),0)
    v,p=batchSetup();v.writBuy.buyAll.scripts.OnClick();local target=p.target
    v.writBuy.buyAll.scripts.OnClick();eq(calls('buyItem'),1);eq(p.target,target)
end)
test('forged exact price guard rejects fractional higher prices even below the rounded material ceiling',function()
    local v,p=batchSetup({{auctionID=901,buyoutAmount=101,quantity=2,itemLink='item:501'}})
    v.writBuy.buyAll.scripts.OnClick();eq(calls('buyItem'),1);eq(p.forgedCeiling,50.5)
    local valid=A.ValidateCraftPurchase({craftOrder={plan=p,entry=p.entries[1]},quantity=1,total=51,unit=51,
        row={quantity=1,total=51,price=51}})
    check(not valid)
end)
test('forged live commodity depth rejects a higher tier hidden by a lower average quote',function()
    local v,p=batchSetup({{unitPrice=100,quantity=4}},true);v.writBuy.buyAll.scripts.OnClick()
    F.listings(501,{{unitPrice=1,quantity=3},{unitPrice=200,quantity=1}},true,true)
    T.event('COMMODITY_PRICE_UPDATED',51,203);eq(calls('confirmPurchase'),0);check(not M.pending);eq(p.spent,0)
end)
local function sets(v,n)
    v.writBuy.sets:SetText(tostring(n));v.writBuy.sets.scripts.OnTextChanged()
end
local function favorSetup(n,rows,commodity)
    local v=reset();select(v,501);sets(v,n)
    if commodity then F.info(501,{quality=1,isCommodity=true,isEquipment=false})end
    F.listings(501,rows or {{auctionID=901,buyoutAmount=n*100,quantity=n,itemLink='item:501'}},commodity==true,true)
    v.writBuy.check.scripts.OnClick();settle()
    return v,A.craftMaterialOrder
end
test('favor set quantity scales crate filling and Favor previews without rescanning the catalogue',function()
    local v=reset();select(v,501);local cache=P.crateCache;local callsBefore=#T.calls()
    check(v.writBuy.sets:IsShown());eq(v.writBuy.sets:GetText(),'1');sets(v,5)
    local p=v.writBuy.plan;eq(p.target,5);eq(p.entries[1].required,5);eq(p.entries[2].required,50)
    eq(T.plain(v.writBuy.prices.total:GetText()),'Total to buy: '..A.PlainMoney(1250))
    check(T.plain(v.writBuy.prices.limits:GetText()):find('5 set(s) | 25 base Favor',1,true))
    for _=1,30 do A.RefreshProfessions();A.BackgroundTick()end
    eq(P.crateCache,cache);eq(#T.calls(),callsBefore);check(not v.writBuy.buy.enabled)
end)
test('favor multi-set commodity orders buy crates then the full matching filling quantity',function()
    local v,p=favorSetup(3,{{unitPrice=100,quantity=10}},true)
    check(p.ready and p.crateBatch and not p.forged);eq(A.CraftMaterialTotals(p),750);eq(p.prepared.quote.quantity,3)
    eq(v.writBuy.buy:GetText(),'Buy now');v.writBuy.buy.scripts.OnClick();eq(M.pending.quantity,3)
    T.event('COMMODITY_PRICE_UPDATED',100,300);T.event('COMMODITY_PURCHASE_SUCCEEDED');settle()
    eq(p.entries[1].need,0);eq(p.entries[2].need,30);eq(p.prepared.entry.key.itemID,201);eq(p.prepared.quote.quantity,30)
    eq(calls('startPurchase'),1);eq(v.writBuy.buy:GetText(),'Buy next')
    v.writBuy.buy.scripts.OnClick();eq(M.pending.quantity,30)
    T.event('COMMODITY_PRICE_UPDATED',15,450);T.event('COMMODITY_PURCHASE_SUCCEEDED');settle()
    eq(p.spent,750);eq(p.entries[2].need,0);eq(calls('startPurchase'),2);check(not v.writBuy.buy.enabled)
    check(p.status:find('3 crate sets purchased',1,true));check(T.plain(v.writBuy.prices.limits:GetText()):find('15 base Favor',1,true))
    check(T.plain(v.writBuy.prices.limits:GetText()):find('Buy cost / Favor: '..A.PlainMoney(50),1,true))
end)
test('favor sets advance across individual crate auctions before buying the matching bundle',function()
    local v,p=favorSetup(2,batchRows());check(p.ready);eq(p.entries[1].required,2);eq(p.entries[2].required,20)
    v.writBuy.buy.scripts.OnClick();eq(calls('buyItem'),1)
    F.listings(501,{{auctionID=902,buyoutAmount=100,quantity=1,itemLink='item:501'}},false,true)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',901);settle()
    eq(calls('buyItem'),1);eq(p.entries[1].need,1);check(v.writBuy.buy.enabled);check(A.WritOrderCurrent(p))
    v.writBuy.buy.scripts.OnClick();eq(calls('buyItem'),2);T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',902);settle()
    eq(calls('startPurchase'),0);eq(p.prepared.quote.quantity,20);eq(v.writBuy.buy:GetText(),'Buy next')
    v.writBuy.buy.scripts.OnClick();T.event('COMMODITY_PRICE_UPDATED',15,300);T.event('COMMODITY_PURCHASE_SUCCEEDED');settle()
    eq(p.spent,500);eq(p.entries[2].need,0);eq(calls('startPurchase'),1)
end)
test('favor sets can buy an exact whole crate stack without adding extra crates',function()
    local v,p=favorSetup(3);check(p.ready);eq(p.prepared.row.quantity,3);eq(p.entries[1].quote.extra,0)
    v.writBuy.buy.scripts.OnClick();eq(calls('buyItem'),1);T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',901);settle()
    eq(p.entries[1].need,0);eq(p.entries[2].need,30);eq(p.prepared.entry.key.itemID,201)
end)
test('favor sets skip oversized crate stacks and quote exact requested stock',function()
    local v,p=favorSetup(2,{{auctionID=900,buyoutAmount=30,quantity=3,itemLink='item:501'},
        {auctionID=901,buyoutAmount=200,quantity=2,itemLink='item:501'}})
    check(p.ready);eq(p.prepared.row.auctionID,901);eq(p.entries[1].quote.quantity,2);eq(A.CraftMaterialTotals(p),500)
    local ok=A.ValidateCraftPurchase({craftOrder={plan=p,entry=p.entries[1]},quantity=3,total=30,unit=10,
        row={quantity=3,total=30,price=10}});check(not ok)
end)
test('favor set shortage prevents any purchase when crates or fillings cannot cover the requested sets',function()
    local v,p=favorSetup(3,{{auctionID=901,buyoutAmount=200,quantity=2,itemLink='item:501'}})
    check(not p.ready);check(not v.writBuy.buy.enabled);eq(calls('buyItem'),0);check(p.status:find('3 sets',1,true))
    v=reset();select(v,501);sets(v,3)
    F.listings(501,{{auctionID=901,buyoutAmount=300,quantity=3,itemLink='item:501'}},false,true)
    F.listings(201,{{unitPrice=15,quantity=20}},true,true)
    v.writBuy.check.scripts.OnClick();settle();p=A.craftMaterialOrder
    check(not p.ready and not p.prepared);eq(calls('buyItem'),0);eq(calls('startPurchase'),0)
    v.writBuy.buy.scripts.OnClick();eq(calls('buyItem'),0)
end)
test('changing favor sets invalidates checked purchases immediately and keeps the ranked list stationary',function()
    local v,p=favorSetup(3);local cache=P.crateCache;local rows=v.data;local n=#T.calls();check(v.writBuy.buy.enabled)
    sets(v,5);check(not A.WritOrderCurrent(p));check(not p.prepared and not v.writBuy.buy.enabled)
    eq(v.writBuy.plan.target,5);eq(P.crateCache,cache);eq(v.data,rows);eq(v.selected.crate.id,501);eq(#T.calls(),n)
    v.writBuy.buy.scripts.OnClick();eq(calls('buyItem'),0)
end)
test('invalid favor set counts never send auction queries or reuse a previous quote',function()
    local v=reset();select(v,501);local n=#T.calls()
    for _,value in ipairs({'','0','-1','1.5','10001','hello'})do
        sets(v,value);eq(P:CrateSetCount(v),nil);check(not v.writBuy.check.enabled and not v.writBuy.buy.enabled)
        check(not P:CheckCratePurchase(v));eq(#T.calls(),n);eq(v.writBuy.plan,nil)
    end
    sets(v,2);eq(P:CrateSetCount(v),2);check(v.writBuy.check.enabled)
end)
test('favor set editing is locked while a purchase is pending',function()
    local v,p=favorSetup(3);v.writBuy.buy.scripts.OnClick();check(M.pending);A.RefreshProfessions()
    check(not v.writBuy.sets.enabled);sets(v,7);eq(v.writBuy.sets:GetText(),'3');eq(P:CrateSetCount(v),3)
    check(A.WritOrderCurrent(p));eq(calls('buyItem'),1)
end)
test('favor set budget check covers both crates and fillings before buying any crate',function()
    local v,p=favorSetup(3);local budget=A.BudgetAllows;A.BudgetAllows=function(cost)return cost<750 end
    v.writBuy.buy.scripts.OnClick();A.BudgetAllows=budget;eq(calls('buyItem'),0);eq(calls('startPurchase'),0);eq(p.spent,0)
end)
test('favor set fill price increases pause the order instead of exceeding its checked limit',function()
    local v,p=favorSetup(3);v.writBuy.buy.scripts.OnClick()
    F.listings(201,{{unitPrice=10000,quantity=30}},true,true)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',901);settle()
    eq(p.spent,300);eq(p.entries[2].unitMaximum,15);eq(p.entries[2].need,30);check(not p.ready and not p.prepared)
    v.writBuy.buy.scripts.OnClick();eq(calls('startPurchase'),0);eq(calls('buyItem'),1)
end)
test('favor set material credit excludes other recipe reservations and scales only missing stock',function()
    local v=reset();select(v,501);local bags=A.BagSnapshot
    A.BagSnapshot=function()return {counts={[A.Key(T.key(501))]=1,[A.Key(T.key(201))]=25},items={},at=time()}end
    P:State().craftShopping={items={},orders={other={at=time(),amounts={[A.Key(T.key(201))]=5}}}};A.craftMaterialReceipts=nil
    A.inventoryRevision=A.inventoryRevision+1;sets(v,3)
    F.listings(501,{{auctionID=901,buyoutAmount=200,quantity=2,itemLink='item:501'}},false,true)
    v.writBuy.check.scripts.OnClick();settle();local p=A.craftMaterialOrder
    eq(p.entries[1].need,2);eq(p.entries[2].need,10);eq(p.entries[2].reserved,5);eq(A.CraftMaterialTotals(p),350)
    check(p.ready);A.BagSnapshot=bags
end)
test('favor set controls stay out of writs and forged mode and retain quantity on return',function()
    local v=reset();select(v,501);sets(v,3);forged(v);check(not v.writBuy.sets:IsShown())
    select(v,501);v.writBuy.check.scripts.OnClick();settle();eq(A.craftMaterialOrder.target,1)
    A.OpenProfessions('Writs');settle();check(not v.writBuy.sets:IsShown())
    A.OpenProfessions('Crates');settle();v.cratePurpose.scripts.OnClick();T.choose("Earn Merchant's Favor");settle()
    select(v,501);check(v.writBuy.sets:IsShown());eq(v.writBuy.sets:GetText(),'3');eq(v.writBuy.plan.target,3)
end)
A.Crates,UnitLevel,C_QuestLog=catalogue,levelAPI,quests
T.reset()
