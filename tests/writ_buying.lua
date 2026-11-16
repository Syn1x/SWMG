local T=...
local A,M,P,F,test,eq,check=T.A,T.M,T.A.Profession,T.scan,T.test,T.eq,T.check
local catalogue,quests,levelAPI=A.Writs,C_QuestLog,UnitLevel
local active,done,level=false,false,32
local AH=C_AuctionHouse;local start,bid=AH.StartCommoditiesPurchase,AH.PlaceBid
local clicking=false
AH.StartCommoditiesPurchase=function(...)check(clicking,'Writ purchases require a click');return start(...)end
AH.PlaceBid=function(...)check(clicking,'Writ purchases require a click');return bid(...)end
local function click(fn)
    clicking=true;local ok,why=pcall(fn);clicking=false;if not ok then error(why)end
end
local function calls(name)local n=0;for _,c in ipairs(T.calls())do if c.name==name then n=n+1 end end;return n end
local function settle()
    for _=1,1500 do
        T.tick();A.BackgroundTick();A.RefreshProfessions();local j=M.job
        if j and j.waiting then T.event(j.commodity and 'COMMODITY_SEARCH_RESULTS_UPDATED' or 'ITEM_SEARCH_RESULTS_UPDATED',j.commodity and j.key.itemID or j.key)end
        if not P.writJob and not M:Busy()then return end
    end
    error('Writ purchase did not settle')
end
local function reset(rows)
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.options.conservative=false
    A.craftMaterialOrder,A.craftMaterialReceipts=nil,nil;P.craftRun=nil
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    active,done,level=false,false,32;UnitLevel=function()return level end
    C_QuestLog={IsOnQuest=function()return active end,IsQuestFlaggedCompleted=function()return done end}
    A.Writs={{id=501,quest=901,itemID=101,name='Elixir of Defense',quantity=5,rep=75,minLevel=10,profession='Alchemy',tier='Journeyman',npc='Tester',zone='Wetlands',x=50,y=38}}
    for _,id in ipairs({501,101,201})do T.setupItem(id,1,id==501 and 4 or 7,1);F.item(id).maxStack=id==501 and 1 or 200 end
    M:Remember(T.key(501),'Defense writ',100,20);M:Remember(T.key(101),'Elixir of Defense',200,100);M:Remember(T.key(201),'Herb',10,100)
    P:State().recipes['11']={id=11,itemID=101,key=T.key(101),name='Elixir of Defense',profession='Alchemy',ownerVerified=true,output=1,reagents={{id=201,quantity=1,name='Herb'}}}
    F.listings(501,{{auctionID=901,buyoutAmount=100,quantity=1,itemLink='item:501'}},false,true)
    F.listings(101,rows or {{unitPrice=200,quantity=5},{unitPrice=1000000,quantity=100}},true,true)
    P:Changed();A.OpenProfessions('Writs');settle();local v=A.professionPanel;v.writDetailsExpanded=false
    v.rows[1].scripts.OnClick(v.rows[1]);return v
end
local function checked(v)v.writBuy.check.scripts.OnClick();settle();return A.craftMaterialOrder end
local function buy(v)click(v.writBuy.buy.scripts.OnClick)end
local function boughtWrit(v)
    buy(v);eq(calls('buyItem'),1);T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',901);settle()
end

test('writ purchase panel separates finished-item prices from cheaper craft routes and stays local',function()
    local v=reset();local prices=v.writBuy.prices
    eq(prices.rows[1].quantity:GetText(),'1');eq(prices.rows[2].quantity:GetText(),'5')
    check(T.plain(prices.total:GetText()):find(A.PlainMoney(1100),1,true));eq(v.selected.total,150)
    check(not v.detailScroll:IsShown());v.writBuy.details.scripts.OnClick();check(v.detailScroll:IsShown());check(not prices:IsShown());v.writBuy.details.scripts.OnClick()
    check(v.writBuy:IsShown()and v.writBuy.check.enabled);check(not v.writBuy.buy.enabled)
    for i=1,3 do check(not v.actions[i]:IsShown())end
    local preview=v.writBuy.plan;for _=1,30 do A.RefreshProfessions()end;eq(v.writBuy.plan,preview);eq(#T.calls(),0)
    A.ahOpen=false;A.RefreshProfessions();check(not v.writBuy.check.enabled and not v.writBuy.buy.enabled)
    A.ahOpen=true
end)
test('writ checks quote fresh prices for only the writ and required finished items',function()
    local v=reset();local p=checked(v);eq(p.writ,501);eq(#p.entries,2)
    eq(p.entries[1].unitMaximum,100);eq(p.entries[2].unitMaximum,200);eq(A.CraftMaterialTotals(p),1100)
    check(not v.writBuy.remainder:IsShown());eq(v.writBuy.buy:GetText(),'Buy now')
    for _,c in ipairs(T.calls())do check(c.name~='replicate'and c.name~='browse');if c.name=='search'then check(c.args[1].itemID==501 or c.args[1].itemID==101)end end
    eq(calls('buyItem'),0);eq(calls('startPurchase'),0);check(v.writBuy.buy.enabled)
    local n=#T.calls();local quote=p.prepared
    v.writBuy.details.scripts.OnClick();v.writBuy.details.scripts.OnClick()
    eq(A.craftMaterialOrder,p);eq(p.prepared,quote);eq(#T.calls(),n);check(v.writBuy.buy.enabled)
end)
test('writ buying advances from its auction to the required commodity batch without leaving Writs',function()
    local v=reset();local p=checked(v);boughtWrit(v)
    local repCost='Buy cost / rep: '..A.PlainMoney(math.ceil(1100/75))
    check(T.plain(v.writBuy.prices.limits:GetText()):find(repCost,1,true),'Spent writ cost must remain in cost per rep')
    eq(p.spent,100);eq(p.prepared.entry.key.itemID,101);eq(p.prepared.quote.quantity,5)
    eq(v.page,'Writs');check(v.writBuy.buy.enabled);eq(v.writBuy.buy:GetText(),'Buy next');eq(calls('startPurchase'),0)
    buy(v);eq(calls('startPurchase'),1);T.event('COMMODITY_PRICE_UPDATED',200,1000)
    eq(calls('confirmPurchase'),1);T.event('COMMODITY_PURCHASE_SUCCEEDED');settle()
    eq(p.spent,1100);eq(p.entries[1].need,0);eq(p.entries[2].need,0);check(not v.writBuy.buy.enabled)
    check(T.plain(v.writBuy.prices.limits:GetText()):find(repCost,1,true),'Completed purchases must not display zero cost per rep')
    local searches=calls('search');checked(v);eq(calls('search'),searches);eq(calls('buyItem'),1);eq(calls('startPurchase'),1)
end)
test('writ buying blocks a seven-copy auction instead of buying six unwanted extras',function()
    local v=reset();F.listings(501,{{auctionID=901,buyoutAmount=700,quantity=7,itemLink='item:501'}},false,true)
    local p=checked(v);check(not p.ready and not p.prepared);eq(p.entries[1].quote,nil)
    eq(v.writBuy.prices.rows[1].quantity:GetText(),'1');check(T.plain(v.writBuy.prices.rows[1].have:GetText()):find('Stack only: 7',1,true))
    eq(T.plain(v.writBuy.prices.rows[1].unit:GetText()),A.PlainMoney(100));check(T.plain(v.writBuy.prices.rows[1].have:GetText()):find(A.PlainMoney(700),1,true))
    eq(T.plain(v.writBuy.prices.rows[1].total:GetText()),'--');check(not v.writBuy.buy.enabled)
    check(p.status:find('No single-copy writ',1,true));buy(v);eq(calls('buyItem'),0);eq(calls('startPurchase'),0)
    v.writBuy.remainder.scripts.OnClick();settle();check(not A.craftMaterialOrder.ready);buy(v)
    eq(calls('buyItem'),0);eq(calls('startPurchase'),0);eq(p.spent,0)
end)

test('writ buying skips cheaper stacks and selects one copy within the price limit',function()
    local v=reset();F.listings(501,{{auctionID=901,buyoutAmount=700,quantity=7,itemLink='item:501'},
        {auctionID=902,buyoutAmount=110,quantity=1,itemLink='item:501'},
        {auctionID=903,buyoutAmount=115,quantity=1,itemLink='item:501'}},false,true)
    local p=checked(v);eq(p.entries[1].quote.quantity,1);eq(p.entries[1].quote.extra,0);eq(p.prepared.row.auctionID,902)
    eq(v.writBuy.prices.rows[1].quantity:GetText(),'1');buy(v);eq(calls('buyItem'),1)
    for _,c in ipairs(T.calls())do if c.name=='buyItem'then eq(c.args[1],902);eq(c.args[2],110)end end
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',902);settle();eq(p.spent,110);eq(p.entries[1].owned,1);eq(p.entries[1].need,0)
    eq(p.prepared.entry.key.itemID,101);eq(p.prepared.quote.quantity,5)
end)

test('writ fresh prices select a more expensive single without unlocking larger stacks',function()
    local v=reset();F.listings(501,{{auctionID=901,buyoutAmount=700,quantity=7,itemLink='item:501'},
        {auctionID=902,buyoutAmount=200,quantity=1,itemLink='item:501'}},false,true)
    local p=checked(v);check(p.ready and not p.priceReview);eq(p.entries[1].unitMaximum,200);eq(p.prepared.row.auctionID,902);eq(p.prepared.row.quantity,1)
    eq(calls('buyItem'),0);buy(v);eq(calls('buyItem'),1)
    for _,c in ipairs(T.calls())do if c.name=='buyItem'then eq(c.args[1],902);eq(c.args[2],200)end end
end)

test('commodity writ purchases request only one copy even when the price tier contains seven',function()
    local v=reset();F.item(501).maxStack=200;F.info(501,{quality=3,isCommodity=true});F.listings(501,{{unitPrice=100,quantity=7}},true,true)
    local p=checked(v);eq(p.prepared.quote.quantity,1);eq(p.entries[1].quote.extra,0)
    buy(v);eq(calls('buyItem'),0);eq(calls('startPurchase'),1);eq(M.pending.quantity,1)
    for _,c in ipairs(T.calls())do if c.name=='startPurchase'then eq(c.args[1],501);eq(c.args[2],1)end end
    T.event('COMMODITY_PRICE_UPDATED',100,100);eq(calls('confirmPurchase'),1)
    T.event('COMMODITY_PURCHASE_SUCCEEDED');settle();eq(p.spent,100);eq(p.entries[1].owned,1);eq(p.prepared.quote.quantity,5)
end)

test('an expired writ quote cannot replace a missing single copy with a larger stack',function()
    local v=reset();local p=checked(v);T.advance(31)
    F.listings(501,{{auctionID=902,buyoutAmount=700,quantity=7,itemLink='item:501'}},false,true)
    buy(v);settle();check(not p.ready and not p.prepared,'Expired singleton quote remained ready');check((M.status or ''):find('single-copy',1,true),M.status)
    buy(v);eq(calls('buyItem'),0);eq(calls('startPurchase'),0);eq(p.spent,0)
end)

test('the final writ purchase guard rejects an oversized prepared order before submitting',function()
    local v=reset();local p=checked(v);local prepared=p.prepared
    prepared.row.quantity,prepared.row.total,prepared.total=7,700,700
    prepared.quote.quantity,prepared.quote.cost,prepared.entry.cost=7,700,700
    buy(v);check(not M.pending);eq(calls('buyItem'),0);eq(calls('startPurchase'),0);eq(p.spent,0)
    check((M.status or ''):find('one copy',1,true));check(not p.auto)
end)

test('owned writ copies cover the one required writ without purchasing another',function()
    local v=reset();T.bag({itemID=501,hyperlink='item:501',stackCount=7});A.inventoryRevision=(A.inventoryRevision or 0)+1
    local p=checked(v);eq(p.entries[1].required,1);eq(p.entries[1].need,0);eq(p.prepared.entry.key.itemID,101)
    for _,c in ipairs(T.calls())do if c.name=='search'then check(c.args[1].itemID~=501)end end
    eq(calls('buyItem'),0);eq(calls('startPurchase'),0)
end)

test('writ price checks ignore old limits and show the current complete turn-in total',function()
    local v=reset();F.listings(501,{{auctionID=902,buyoutAmount=7000,quantity=1,itemLink='item:501'}},false,true)
    A.SetCraftMaterialLimit(P:WritPurchaseRecipe(v.selected),501,'1c')
    local p=checked(v);local row=v.writBuy.prices.rows[1]
    check(p.ready and p.prepared and v.writBuy.buy.enabled);eq(p.entries[1].cost,7000)
    eq(p.entries[1].unitMaximum,7000);eq(T.plain(row.unit:GetText()),A.PlainMoney(7000));eq(T.plain(row.total:GetText()),A.PlainMoney(7000))
    check(row.have:GetText():find('Live',1,true));check(T.plain(v.writBuy.prices.total:GetText()):find(A.PlainMoney(8000),1,true))
    check(not v.writBuy.remainder:IsShown());check(not A.CanReviewCraftRemainder(p));check(not A.ReviewCraftRemainder())
    eq(p.prepared.row.quantity,1);eq(calls('buyItem'),0)
    buy(v);eq(calls('buyItem'),1)
    for _,c in ipairs(T.calls())do if c.name=='buyItem'then eq(c.args[1],902);eq(c.args[2],7000)end end
end)

test('writ live totals include all required turn-in items even when cheap stock is partial',function()
    local v=reset({{unitPrice=200,quantity=2},{unitPrice=250,quantity=3}});local p=checked(v)
    check(p.ready);eq(p.entries[2].unitMaximum,250);local row=v.writBuy.prices.rows[2]
    eq(row.quantity:GetText(),'5');eq(T.plain(row.total:GetText()),A.PlainMoney(1150));check(row.have:GetText():find('Live',1,true))
    check(T.plain(v.writBuy.prices.total:GetText()):find(A.PlainMoney(1250),1,true));eq(calls('buyItem'),0);eq(calls('startPurchase'),0)
end)

test('writ checks distinguish sold-out auctions from available live prices',function()
    local v=reset();F.listings(501,{},false,true);local p=checked(v)
    check(not p.ready);eq(p.entries[1].writPrices.quote,nil);eq(p.entries[1].writPrices.stack,nil)
    check(T.plain(v.writBuy.prices.rows[1].have:GetText()):find('No buyout',1,true));eq(T.plain(v.writBuy.prices.rows[1].unit:GetText()),'--')
    eq(T.plain(v.writBuy.prices.rows[1].total:GetText()),'--');eq(calls('buyItem'),0)
end)

test('writ metadata lookup failures show check failed instead of pretending stock is absent',function()
    local v=reset();local info=AH.GetItemKeyInfo
    AH.GetItemKeyInfo=function(k)if k.itemID==501 then return nil end;return info(k)end
    local p=checked(v);AH.GetItemKeyInfo=info
    check(not p.ready);check(T.plain(v.writBuy.prices.rows[1].have:GetText()):find('Check failed',1,true))
    check(v.writBuy.prices.status:GetText():find('Item details unavailable',1,true));eq(calls('buyItem'),0)
end)

test('writ checks wait for cold item details then prepare a single-copy auction',function()
    local v=reset();local info=AH.GetItemKeyInfo;local ready=GetTime()+1.5
    AH.GetItemKeyInfo=function(k)if k.itemID==501 and GetTime()<ready then return nil end;return info(k)end
    v.writBuy.check.scripts.OnClick();eq(M.job.kind,'searchMetadata');eq(calls('search'),0)
    settle();AH.GetItemKeyInfo=info;local p=A.craftMaterialOrder
    check(p.ready and v.writBuy.buy.enabled);eq(p.prepared.row.quantity,1);eq(calls('buyItem'),0)
    eq(T.plain(v.writBuy.prices.rows[1].total:GetText()),A.PlainMoney(100))
end)

test('cold writ metadata determines commodity buying before the price query is sent',function()
    local v=reset();F.info(501,{quality=3,isCommodity=true});F.listings(501,{{unitPrice=100,quantity=7}},true,true)
    local info=AH.GetItemKeyInfo;local ready=GetTime()+1.5
    AH.GetItemKeyInfo=function(k)if k.itemID==501 and GetTime()<ready then return nil end;return info(k)end
    v.writBuy.check.scripts.OnClick();eq(M.job.kind,'searchMetadata');settle();AH.GetItemKeyInfo=info
    local p=A.craftMaterialOrder;check(p.ready);check(p.prepared.quote.commodity);eq(p.prepared.quote.quantity,1)
    buy(v);eq(calls('startPurchase'),1);eq(calls('buyItem'),0);eq(M.pending.quantity,1)
end)

test('stopping a writ metadata wait prevents delayed queries and purchases',function()
    local v=reset();local info=AH.GetItemKeyInfo
    AH.GetItemKeyInfo=function(k)if k.itemID==501 then return nil end;return info(k)end
    v.writBuy.check.scripts.OnClick();eq(M.job.kind,'searchMetadata');M:Stop('Stopped')
    AH.GetItemKeyInfo=info;T.advance(6);settle();eq(calls('search'),0);eq(calls('buyItem'),0);check(not M:Busy())
end)

test('writ live price previews exclude owned auctions and accept fractional stack prices',function()
    local v=reset();F.listings(501,{{auctionID=901,buyoutAmount=1,quantity=1,containsOwnerItem=true,itemLink='item:501'},
        {auctionID=902,buyoutAmount=701,quantity=7,itemLink='item:501'}},false,true)
    local p=checked(v);check(not p.ready);eq(p.entries[1].writPrices.quote,nil);eq(p.entries[1].writPrices.stack.total,701)
    check(T.plain(v.writBuy.prices.rows[1].have:GetText()):find('Stack only: 7',1,true));eq(calls('buyItem'),0)
end)

test('rechecking writ prices replaces unavailable offers and reuses the display while idle',function()
    local v=reset();F.listings(501,{},false,true);checked(v)
    F.listings(501,{{auctionID=902,buyoutAmount=110,quantity=1,itemLink='item:501'}},false,true)
    local p=checked(v);check(p.ready);eq(p.prepared.row.auctionID,902);eq(T.plain(v.writBuy.prices.rows[1].total:GetText()),A.PlainMoney(110))
    local count=calls('search');local prices=p.entries[1].writPrices
    for _=1,100 do A.RefreshProfessions()end
    eq(p.entries[1].writPrices,prices);eq(calls('search'),count);eq(calls('buyItem'),0)
end)

test('expired writ checks show price changes and require checking the new total before buying',function()
    local v=reset();local p=checked(v);T.advance(31)
    F.listings(501,{{auctionID=902,buyoutAmount=300,quantity=1,itemLink='item:501'}},false,true)
    buy(v);settle();check(not p.ready and not p.prepared);eq(p.entries[1].quote,nil);eq(calls('buyItem'),0)
    eq(T.plain(v.writBuy.prices.rows[1].total:GetText()),A.PlainMoney(300));check(T.plain(v.writBuy.prices.rows[1].have:GetText()):find('Price changed',1,true))
    p=checked(v);check(p.ready);eq(p.prepared.total,300);eq(calls('buyItem'),0)
end)
test('writ buying skips an accepted writ and credits owned finished items',function()
    local v=reset();active=true;T.bag({itemID=101,hyperlink='item:101',stackCount=2});A.inventoryRevision=(A.inventoryRevision or 0)+1
    A.RefreshProfessions();local p=checked(v);eq(#p.entries,1);eq(p.entries[1].key.itemID,101);eq(p.entries[1].need,3)
    eq(p.prepared.quote.quantity,3);eq(calls('buyItem'),0)
end)
test('writ buying protects ingredients reserved for another recipe',function()
    local v=reset();active=true;T.bag({itemID=101,hyperlink='item:101',stackCount=5})
    P:State().craftShopping.orders.other={at=time(),amounts={[A.Key(T.key(101))]=5}}
    A.inventoryRevision=(A.inventoryRevision or 0)+1;local p=checked(v)
    eq(p.entries[1].owned,0);eq(p.entries[1].need,5);eq(p.prepared.quote.quantity,5)
end)
test('writ buying refuses an incomplete turn-in when total live stock is insufficient',function()
    local v=reset({{unitPrice=200,quantity=2}})
    local p=checked(v);check(not p.ready);check(not v.writBuy.buy.enabled);eq(calls('buyItem'),0)
    check(not v.writBuy.remainder:IsShown());check(v.writBuy.prices.rows[2].have:GetText():find('Short stock',1,true))
    eq(calls('buyItem'),0);eq(calls('startPurchase'),0)
end)
test('writ buying rejects a later commodity price increase after buying the writ',function()
    local v=reset();local p=checked(v);boughtWrit(v);buy(v)
    F.listings(101,{{unitPrice=1000000,quantity=5}},true,true);T.event('COMMODITY_PRICE_UPDATED',1000000,5000000)
    eq(calls('confirmPurchase'),0);check(not M.pending);eq(p.spent,100);check(not p.auto)
end)
test('writ purchases finish both entries at the checked live total without a remainder review',function()
    local v=reset({{unitPrice=200,quantity=2},{unitPrice=250,quantity=3},{unitPrice=1000000,quantity=100}})
    local p=checked(v);check(p.ready);check(not v.writBuy.remainder:IsShown())
    boughtWrit(v);check(not p.priceReview);eq(p.prepared.quote.quantity,5);eq(p.entries[2].unitMaximum,250)
    buy(v);T.event('COMMODITY_PRICE_UPDATED',230,1150);eq(calls('confirmPurchase'),1)
    T.event('COMMODITY_PURCHASE_SUCCEEDED');settle();eq(p.spent,1250);eq(p.entries[2].need,0);check(not p.auto)
end)
test('writ item reservations clear after collection and turn-in consumes the bag stock',function()
    local v=reset();active=true;local p=checked(v);buy(v)
    T.event('COMMODITY_PRICE_UPDATED',200,1000);T.event('COMMODITY_PURCHASE_SUCCEEDED');settle()
    check(A.HasCraftMaterialReservation(p.recipe))
    A.SyncCraftMaterialInventory({[A.Key(T.key(101))]=5});check(A.HasCraftMaterialReservation(p.recipe))
    A.SyncCraftMaterialInventory({});check(not A.HasCraftMaterialReservation(p.recipe))
end)
test('writ buying invalidates quotes on page selection and quest changes',function()
    for _,change in ipairs({'page','selection','quest'})do
        local v=reset();active=true;local p=checked(v);buy(v)
        if change=='page'then v.page='Recipes'elseif change=='selection'then v.selected=nil else active=false end
        T.event('COMMODITY_PRICE_UPDATED',200,1000);eq(calls('confirmPurchase'),0);check(not M.pending);check(not p.auto)
    end
end)
test('writ buying blocks completed locked and unaffordable turn-ins',function()
    local v=reset();done=true;check(not P:CheckWritPurchase(v));done=false;level=1;check(not P:CheckWritPurchase(v));eq(calls('search'),0)
    level=32;local money=GetMoney;GetMoney=function()return 10 end;checked(v);buy(v);eq(calls('buyItem'),0);eq(calls('startPurchase'),0);GetMoney=money
end)
test('writ selection survives a change between crafting and buying routes',function()
    local v=reset();check(v.selected.recipe);local id=v.selected.writ.id
    P:State().recipes={};P:Changed();A.RefreshProfessions();settle()
    check(v.selected and not v.selected.recipe);eq(v.selected.writ.id,id);check(v.writBuy.check.enabled)
end)

test('writ checks and both purchases keep all list positions selection and scroll unchanged',function()
    local v=reset();local base=A.Writs[1]
    for i=1,30 do
        local w={};for k,x in pairs(base)do w[k]=x end
        w.id,w.quest,w.name=600+i,1000+i,'Other writ '..i;A.Writs[#A.Writs+1]=w
        T.setupItem(w.id,3,4,1);F.item(w.id).maxStack=1;M:Remember(T.key(w.id),w.name,1000+i,20)
    end
    P:Changed();A.RefreshProfessions();settle();P:ScrollWrits(v,5);v.rows[8].scripts.OnClick(v.rows[8])
    local id=v.selected.writ.id;local ids={};for i,r in ipairs(v.data)do ids[i]=r.writ.id end
    F.listings(id,{{auctionID=1700,buyoutAmount=20000,quantity=1,itemLink='item:'..id}},false,true)
    local function stationary()
        eq(v.offset,5);eq(v.selected.writ.id,id)
        for i,r in ipairs(v.data)do eq(r.writ.id,ids[i])end
    end
    local p=checked(v);stationary();eq(p.prepared.total,20000);buy(v)
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',1700);settle();stationary();eq(v.writBuy.buy:GetText(),'Buy next')
    eq(p.prepared.entry.key.itemID,101);buy(v);T.event('COMMODITY_PRICE_UPDATED',200,1000)
    T.event('COMMODITY_PURCHASE_SUCCEEDED');settle();stationary();eq(p.spent,21000)
    eq(p.entries[1].need,0);eq(p.entries[2].need,0);check(not v.writBuy.buy.enabled)
end)

test('Forever buyout receipts advance writ purchases to turn-in items without a new price check',function()
    local v=reset();local p=checked(v);buy(v);local receipt=ERR_AUCTION_BID_PLACED
    ERR_AUCTION_BID_PLACED='Bid accepted';T.event('CHAT_MSG_SYSTEM','Bid accepted');ERR_AUCTION_BID_PLACED=receipt;settle()
    eq(p.entries[1].need,0);eq(p.prepared.entry.key.itemID,101);eq(v.writBuy.buy:GetText(),'Buy next')
    check(v.writBuy.buy.enabled);buy(v);T.event('COMMODITY_PRICE_UPDATED',200,1000)
    T.event('COMMODITY_PURCHASE_SUCCEEDED');settle();eq(p.entries[2].need,0);eq(calls('buyItem'),1);eq(calls('confirmPurchase'),1)
end)

AH.StartCommoditiesPurchase,AH.PlaceBid=start,bid
A.Writs,C_QuestLog,UnitLevel=catalogue,quests,levelAPI
