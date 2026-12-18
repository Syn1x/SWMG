local T = ...
local A, M, P, test, eq, check, near, key = T.A, T.M, T.A.Profession, T.test, T.eq, T.check, T.near, T.key
local originalContainer, originalKey = C_Container, C_AuctionHouse.GetItemKeyFromItem
local function reset()
    T.reset(); M.history = {}; A.db.history = {[M.scope] = M.history}; A.linkKeyIndex, A.craftCache = nil, nil
    for k, v in pairs(P) do if type(v) ~= 'function' then P[k] = nil end end; P.revision = 0
    A.professionPanel, A.professionHost = nil, nil; A.bankOpen = false
    if A.suite then A.suite:Hide() end
    C_TradeSkillUI, GetNumTradeSkills, GetTradeSkillInfo, GetTradeSkillLine = nil, nil, nil, nil
    GetTradeSkillCooldown, IsTradeSkillLinked, IsTradeSkillGuild = nil, nil, nil
    GetProfessions, GetProfessionInfo, GetNumSkillLines, GetSkillLineInfo = nil, nil, nil, nil
    C_Container = originalContainer; C_AuctionHouse.GetItemKeyFromItem = originalKey
    GetCursorInfo, GetSendMailCOD, GetSendMailMoney, GetSendMailItem = nil, nil, nil, nil
    C_Item.IsBound, GatherMate2 = nil, nil
    T.bag(nil); P:State()
end
local function price(id, n) T.setupItem(id, id == 101 and 2 or 1, id == 101 and 4 or 7, 10); M:Remember(key(id), 'Item ' .. id, n, 200) end
local function recipe(id, output, mats, yield)
    local r = {id = id, spellID = id, itemID = output, key = key(output), link = 'item:' .. output, name = 'Recipe ' .. id,
        output = yield or 1, minimumOutput = yield or 1, profession = 'Alchemy', ownerVerified = true, at = time(), reagents = mats or {{id = 10940, quantity = 2}}, difficulty = 0, skillUps = 1}
    A.features.recipes[tostring(id)] = r; P:Observe(r); P:Changed(); return r
end
local function stock(place, id, n) P:SaveStock(place, {[A.Key(key(id))] = n}) end
local function setup()
    price(101, 1000); price(10940, 100); price(10938, 200); price(10939, 600); price(200, 250); price(300, 1000)
end
test('profession import records learned, unlearned and service recipes with incremental metadata', function()
    reset(); setup()
    C_TradeSkillUI = {
        GetBaseProfessionInfo = function() return {professionName = 'Alchemy', professionID = 171, skillLevel = 20, maxSkillLevel = 75} end,
        GetAllRecipeIDs = function() return {1, 2, 3} end,
        GetRecipeInfo = function(id) return {name = 'Recipe ' .. id, learned = id ~= 2, relativeDifficulty = 1, numSkillUps = 2, canSkillUp = true} end,
        GetRecipeSchematic = function(id) return {outputItemID = id ~= 3 and 101 or nil, quantityMin = 1, quantityMax = 1,
            reagentSlotSchematics = {{quantityRequired = 2, reagents = {{itemID = 10940}}}}} end,
        GetRecipeItemLink = function(id) return id ~= 3 and 'item:101' end,
        GetRecipeSourceText = function() return 'Trainer' end,
        GetRecipeRequirements = function() return {{name = 'Alchemy 20', met = true}} end,
        GetRecipeCooldown = function(id) if id == 1 then return 600, false, 0, 1 end end,
    }
    eq(A.ImportRecipes(), 1); eq(#P:RecipeRows('', 'Missing'), 0)
    P:MetadataTick(); eq(#P:RecipeRows('', 'All'), 3); eq(#P:RecipeRows('', 'Learned'), 2); eq(#P:RecipeRows('', 'Missing'), 1)
    local r = P:KnownRecipe(1); eq(r.difficulty, 1); eq(r.skillUps, 2); eq(r.source, 'Trainer'); eq(r.requirements[1], 'Alchemy 20')
    eq(P:State().cooldowns['1'].readyAt, time() + 600); eq(P:State().professionInfo.Alchemy.rank, 20)
    r.favorite = true; eq(#P:RecipeRows('', 'Favorites'), 1)
    P:State().recipeNotes['1'] = 'City trainer'; A.ImportRecipes(); P:MetadataTick(); check(P:KnownRecipe(1).favorite)
    eq(P:State().recipeNotes['1'], 'City trainer'); eq(#T.calls(), 0)
end)
test('unlearned catalogue work yields after twenty recipes and new imports replace pending work', function()
    reset(); setup(); local calls, ids = 0, {}; for i = 1, 500 do ids[i] = i end
    C_TradeSkillUI = {GetAllRecipeIDs = function() return ids end, GetRecipeInfo = function(id) calls = calls + 1; return {name = 'Missing ' .. id, learned = false} end,
        GetRecipeSchematic = function() return {outputItemID = 101, reagentSlotSchematics = {}} end}
    P:ImportFinished(); P:MetadataTick(); eq(calls, 20); eq(#P:RecipeRows('', 'Missing'), 20); check(P.catalogue)
    ids = {999}; P:ImportFinished(); P:MetadataTick(); eq(calls, 21); check(not P.catalogue)
end)
test('craft outcomes use whole batch fees and buffer without valuing missing reagents as free', function()
    reset(); setup(); local r = recipe(1, 101); A.ItemYields[101] = {{id = 10938, expected = 2, chance = 1}}
    A.prices[10938] = {price = 200, quantity = 20}
    local q = P:Returns(r, 3); eq(q.cost, 600); eq(q.proceeds, 2850); eq(q.profit, 2250)
    eq(q.deNet, 1026); eq(q.deProfit, 426); eq(q.vendorNet, 150); eq(q.vendorProfit, -450); eq(q.best, 'Auction')
    r.reagents = {{id = 999999, quantity = 1}}; q = P:Returns(r, 1); check(q.cost == nil and q.deProfit == nil and q.profit == nil)
    A.ItemYields[101] = nil
end)
test('cooldown API failures do not mark a known cooldown ready and reminders can be muted', function()
    reset(); setup(); local r = recipe(1, 101); P:State().cooldowns['1'] = {id = 1, name = 'Transmute', readyAt = time() + 100, at = time()}
    C_TradeSkillUI = {GetRecipeCooldown = function() error('not loaded') end}; P:MetadataTick(); eq(P:State().cooldowns['1'].readyAt, time() + 100)
    local cd = P:State().cooldowns['1']; T.advance(101); P:State().silentCooldowns = true; P:Tick(); check(not cd.notified)
    P:State().silentCooldowns = false; P.nextReminder = nil; P:Tick(); eq(cd.notified, cd.readyAt)
end)
test('Forever zero charge placeholders never crowd real transmutes out of Home or Cooldowns', function()
    reset();local s=P:State()
    local saved={}
    local timers={[17187]=3600,[17560]=3600}
    local names={[17187]='Transmute: Arcanite',[17560]='Transmute: Fire to Earth',[1249630]='Cerulean Dye',
        [1249633]='Sulfuric Acid',[1251734]='Major Spellblasting Potion'}
    for id,name in pairs(names) do
        local r=recipe(id,id);r.name=name
        saved[tostring(id)]={id=id,name=name,at=time(),readyAt=time()+(timers[id] or 0),charges=0,maxCharges=0}
    end
    s.cooldowns=saved
    local rows=P:CooldownRows()
    eq(#rows,2);eq(rows[1].name,names[17187]);eq(rows[2].name,names[17560])
    C_TradeSkillUI={GetRecipeCooldown=function(id)return timers[id] or 0,false,0,0 end}
    P:MetadataTick();eq(#P:CooldownRows(),2);eq(s.cooldowns['1249630'],nil)
    A.OpenSuite('Home');A.RefreshSuite();check(T.plain(A.suite.home.cooldowns[1].text:GetText()):find(names[17187],1,true))
    A.suite.home.cooldowns[1].scripts.OnClick();eq(#A.professionPanel.data,2)
    timers[17187]=0;P:QueueMetadata(s.recipes['17187']);P:MetadataTick()
    rows=P:CooldownRows();eq(rows[1].name,names[17560]);eq(rows[2].seconds,0)
    P:QueueMetadata(s.recipes['17187']);P:MetadataTick();eq(#P:CooldownRows(),2)
end)
test('a moved legacy row cannot lend its cooldown to another recipe',function()
    reset()
    local oldLink=GetTradeSkillRecipeLink
    local id='enchant:17187'
    local r=recipe(id,12360)
    P:Observe(r,nil,7)
    GetTradeSkillLine=function()return 'Alchemy' end
    GetTradeSkillRecipeLink=function()return 'enchant:1249630' end
    local indexed=0
    GetTradeSkillCooldown=function(index)eq(index,7);indexed=indexed+1;return 120 end
    local spell
    C_TradeSkillUI={GetRecipeCooldown=function(recipeID)spell=recipeID;return 3600,false,0,0 end}
    P:MetadataTick();eq(indexed,0);eq(spell,17187);eq(P:State().cooldowns[id].readyAt,time()+3600)
    GetTradeSkillRecipeLink=function()return id end
    C_TradeSkillUI=nil;P:QueueMetadata(r);P:MetadataTick()
    eq(indexed,1);eq(P:State().cooldowns[id].readyAt,time()+120)
    GetTradeSkillRecipeLink=oldLink
end)

test('ready recipes require a real base cooldown, daily reset or positive charge capacity', function()
    reset()
    local old=GetSpellBaseCooldown
    GetSpellBaseCooldown=function(id)return id==17187 and 169200000 or 0,1500 end
    for _,id in ipairs({17187,2,3,4,5})do recipe(id,id) end
    C_TradeSkillUI={GetRecipeCooldown=function(id)
        if id==2 then return nil,true,0,0 end
        if id==3 then return 0,false,2,2 end
        if id==4 then return 0,0,0,0 end
        if id==5 then return nil end
        return 0,false,0,0
    end}
    P:MetadataTick();GetSpellBaseCooldown=old
    local s=P:State();eq(#P:CooldownRows(),3);check(s.cooldowns['17187']);check(s.cooldowns['2'])
    eq(s.cooldowns['3'].charges,2);eq(s.cooldowns['4'],nil);eq(s.cooldowns['5'],nil)
    s.cooldowns['17187'].readyAt=time()+3600
    C_TradeSkillUI.GetRecipeCooldown=function()return nil end
    P:QueueMetadata(s.recipes['17187']);P:MetadataTick();eq(s.cooldowns['17187'].readyAt,time()+3600)
end)
test('leveling projection ranks expected cost and exposes assumptions instead of inventing future skill gains', function()
    reset(); setup(); local a = recipe(1, 101); local b = recipe(2, 300, {{id = 10940, quantity = 1}}); b.difficulty = 1
    P:State().professionInfo.Alchemy = {rank = 20, maximum = 75}
    local plan = P:LevelPlan('Alchemy', 30, .25, .1); eq(plan.rows[1].recipe.id, 1); eq(plan.rows[1].crafts, 10); eq(plan.rows[1].cost, 2000)
    eq(plan.rows[2].crafts, 40); check(plan.note:find('assumptions', 1, true)); check(not P:LevelPlan('Alchemy', 76, .5, .25))
    check(not P:LevelPlan('Alchemy', 30, 0, .25)); a.difficulty = 3; b.canSkillUp = false; eq(#P:LevelPlan('Alchemy', 30, .5, .25).rows, 0)
end)
test('resale analysis is bounded and vendors are compared with the actual observed purchase ask', function()
    reset(); setup(); for i = 1, 5000 do A.marketSnapshot[i] = {key = key(101), checked = true, price = 25, seen = time(), quantity = 1} end
    local rows, busy = P:ResaleRows('', 0); eq(#rows, 0); check(busy); P:ResaleTick(); eq(P.resale.index, 21); eq(#rows, 20)
    eq(rows[1].vendorProfit, 25); eq(rows[1].method, 'Vendor'); eq(#T.calls(), 0)
    P:ResaleRows('no match', 0); P:ResaleTick(); eq(#P.resale.rows, 0)
end)
test('stock totals include mail and auctions only in the correct market and retention window', function()
    reset(); setup(); local r = recipe(1, 101); stock('bags', 101, 2); stock('bank', 101, 3); stock('mail', 101, 4); stock('auctions', 101, 5); P:State().craftQueue={{recipeID=1,count=6}}
    local alt = M.scope:gsub('[^/]+$', 'Alt'); A.db.inventory[alt] = {interface = 16001, bags = {at = time(), counts = {[A.Key(key(101))] = 7}}}
    eq(P:Stock(key(101), false, false).total, 14); eq(P:Stock(key(101), true).total, 21)
    A.db.inventory[alt].bags.at = time() - A.HISTORY_SECONDS - 1; eq(P:Stock(key(101), true).total, 14)
    A.db.inventory[alt].bags.at = time(); A.db.inventory[alt].interface = 999; eq(P:Stock(key(101), true, true).alts, 0)
end)
test('material sourcing prices the complete depth and reserves lower priced units across requirements', function()
    reset(); setup(); A.features.depth[A.Key(key(10940))] = {at = time(), commodity = true, levels = {{price = 10, quantity = 2}, {price = 100, quantity = 8}}}
    local a, used = P:Source(key(10940), 2); local b = P:Source(key(10940), 3, {}, used)
    eq(a.cost, 20); eq(b.cost, 300); check(not a.estimated)
    local c = P:Source(key(10940), 11); check(not c.cost); eq(c.reason, 'Insufficient observed supply')
end)
test('vendor sourcing rounds purchases to bundles and rejects finite stock shortages', function()
    reset(); setup(); P:State().vendorQuotes[10940] = {price = 25, bundle = 5, available = 10, at = time(), vendor = 'Supplier'}
    local q, used = P:Source(key(10940), 6); eq(q.method, 'Vendor'); eq(q.cost, 50); eq(q.leaves[1].quantity, 10)
    local next = P:Source(key(10940), 1, {}, used); eq(next.method, 'Auction')
    P:State().vendorQuotes[10940].extended = true; eq(P:Source(key(10940), 6).method, 'Auction')
end)
test('material plans detect recursive recipe cycles and enforce a finite planning budget', function()
    reset(); setup(); recipe(1, 200, {{id = 300, quantity = 1}}); recipe(2, 300, {{id = 200, quantity = 1}})
    local q = P:Source(key(200), 2); eq(q.cost, 500)
    local budget = {left = 0}; q = P:Source(key(200), 2, {}, {}, 0, budget); check(not q.cost); check(q.reason:find('planning limit', 1, true))
end)
test('restocking counts existing auctions and actual bag stock', function()
    reset(); setup(); recipe(1, 101); stock('bags', 101, 2); stock('auctions', 101, 3)
    check(P:SaveRestock(1, 10, 100, 20)); eq(P:RestockRows()[1].quantity, 5); check(P:RestockRows()[1].ready)
    stock("auctions",101,8);eq(P:RestockRows()[1].quantity,0)
    P:SaveRestock(1, 20, 1000, 20); check(not P:RestockRows()[1].ready)
end)
test('selling group rules enforce range stock cap keep stock expiry limit and unique membership', function()
    reset(); setup(); local g = {minimum = 100, normal = 200, maximum = 300, cap = 10, keep = 2, expirations = 2, duration = 2}
    check(P:SaveGroup('Ore', g, key(10940))); eq(A.SellProfile(key(10940)).price, 200)
    T.bag({itemID = 10940, hyperlink = 'item:10940', stackCount = 8}); stock('bags', 10940, 8); stock('auctions', 10940, 3)
    check(P:ValidateGroup({key = key(10940)}, 4, 200)); check(not P:ValidateGroup({key = key(10940)}, 4, 99)); check(not P:ValidateGroup({key = key(10940)}, 7, 200))
    stock('auctions', 10940, 8); check(not P:ValidateGroup({key = key(10940)}, 4, 200))
    stock('auctions', 10940, 0); A.AddLedger({kind = 'Expiration', key = key(10940)}); A.AddLedger({kind = 'Expiration', key = key(10940)})
    check(not P:ValidateGroup({key = key(10940)}, 1, 200))
    local h = {minimum = 100, normal = 200, maximum = 300, cap = 10, keep = 0, expirations = 0, duration = 1}
    check(P:SaveGroup('New', h, key(10940))); check(not next(g.items)); eq(select(2, P:GroupFor(key(10940))), 'New')
    T.advance(61); check(not P:ValidateGroup({key = key(10940)}, 1, 200))
end)
local function craftFixture(cost)
    setup(); local r = recipe(1, 101); A.ahOpen = false
    local counts = {[10940] = 2}
    C_Container = {GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end,
        GetContainerItemInfo = function(bag, slot) local id = slot == 1 and 10940 or 101
            if bag == 0 and (counts[id] or 0) > 0 then return {itemID = id, hyperlink = 'item:' .. id, stackCount = counts[id]} end end}
    C_AuctionHouse.GetItemKeyFromItem = nil
    local casts = 0
    C_TradeSkillUI = {GetBaseProfessionInfo = function() return {professionName = 'Alchemy'} end,
        GetRecipeInfo = function() return {learned = true} end, CraftRecipe = function(id, n) eq(id, 1); eq(n, 1); casts = casts + 1; T.event('TRADE_SKILL_CRAFT_BEGIN', 1) end}
    if cost then A.AddLedger({kind = 'Purchase', key = key(10940), quantity = 2, remaining = 2, unitCost = cost, cash = -cost * 2}) end
    return r, counts, function() return casts end
end
test('a requested craft without a start event still needs a matching receipt and exact bag deltas',function()
    reset();local r,counts=craftFixture(30)
    check(P:RequestCraftBatch(r,1,function() end,1))
    counts[10940],counts[101]=0,1
    T.event('BAG_UPDATE_DELAYED');P:TransactionTick()
    T.event('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=101,quantity=1,bonusCraft=true})
    eq(#A.features.ledger,1);check(not P.craftRun)
    T.event('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=101,quantity=1});P:TransactionTick()
    eq(#A.features.ledger,2);eq(A.RecordedCost(r.key,1),60);eq(A.RecordedCost(key(10940),1),nil)
    P.requestedBatch=nil;P.lastCraft=nil
end)
test('result-only repeated casts retain costs across delayed bag events and ignore replays',function()
    reset();local r,counts=craftFixture(30);counts[10940]=6
    A.AddLedger({kind='Purchase',key=key(10940),quantity=4,remaining=4,unitCost=45})
    check(P:RequestCraftBatch(r,3,function() T.event('TRADE_SKILL_CRAFT_BEGIN',1) end,1))
    for i=1,3 do
        local receipt={itemID=101,quantity=1}
        if i==2 then counts[10940],counts[101]=2,2;T.event('BAG_UPDATE_DELAYED') end
        T.event('TRADE_SKILL_ITEM_CRAFTED_RESULT',receipt)
        counts[10940],counts[101]=6-2*i,i;T.event('BAG_UPDATE_DELAYED');P:TransactionTick()
        T.event('TRADE_SKILL_ITEM_CRAFTED_RESULT',receipt);P:TransactionTick()
        eq(#A.features.ledger,2+i);check(not P.craftRun)
    end
    T.event('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=101,quantity=1})
    eq(A.RecordedCost(key(101),3),240);check(not P.craftRun);eq(A.costChecks.complete,3)
    P.requestedBatch=nil;P.lastCraft=nil
end)
test('confirmed craft takes its delivered recipe order before older unrelated stock',function()
    reset();local r,counts=craftFixture(900)
    local mat=A.Key(key(10940));local token=r.id..'/'..A.Key(r.key)
    local plan={reservationKey=token}
    A.RecordTrade({kind='commodity',key=key(10940),name='Dust',quantity=2,total=160,craftOrder={plan=plan}})
    A.features.craftShopping={items={[mat]={bags=0,incoming=2}},orders={[token]={amounts={[mat]=2},at=time()}}}
    eq(A.CraftReceiptOrder(r),nil)
    A.SyncCraftMaterialInventory({[mat]=2});eq(A.CraftReceiptOrder(r).amounts[mat],2)
    T.event('TRADE_SKILL_CRAFT_BEGIN',1);T.event('UNIT_SPELLCAST_SUCCEEDED','player','cast1',1)
    counts[10940],counts[101]=0,1;T.event('BAG_UPDATE_DELAYED');P:TransactionTick()
    eq(A.features.ledger[3].unitCost,160);eq(A.features.ledger[2].remaining,0);eq(A.features.ledger[1].remaining,2)
    eq(A.CraftReceiptOrder(r),nil)
end)
T.clockTest('delayed or coalesced bags keep verified costs for every repeated flask cast',function()
    reset();local r,counts=craftFixture(30)
    counts[10940]=6
    A.AddLedger({kind='Purchase',key=key(10940),quantity=2,remaining=2,unitCost=45})
    for i=1,3 do
        T.event('TRADE_SKILL_CRAFT_BEGIN',1)
        T.event('UNIT_SPELLCAST_START','player','cast'..i,1)
        T.event('UNIT_SPELLCAST_SUCCEEDED','player','cast'..i,1)
        T.event('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=101,quantity=1})
        T.advance(20)
    end
    counts[10940],counts[101]=0,3
    T.event('BAG_UPDATE_DELAYED');P:TransactionTick();P:TransactionTick()
    eq(#A.features.ledger,5);eq(A.features.ledger[3].unitCost,60);eq(A.features.ledger[4].unitCost,90)
    eq(A.features.ledger[5].unitCost,nil);check(not P.craftRun)
    local sale=A.RecordSale({key=r.key,name=r.name,quantity=3,gross=600,fee=30,deposit=7})
    eq(sale.knownQuantity,2);eq(sale.knownCost,150);eq(A.RealizedResult(sale),230)
end)
test('next craft start before the previous bag update retains both casts',function()
    reset();local r,counts=craftFixture(30);counts[10940]=4
    A.AddLedger({kind='Purchase',key=key(10940),quantity=2,remaining=2,unitCost=45})
    T.event('TRADE_SKILL_CRAFT_BEGIN',1);T.event('UNIT_SPELLCAST_SUCCEEDED','player','A',1)
    T.event('TRADE_SKILL_CRAFT_BEGIN',1);counts[10940],counts[101]=2,1
    T.event('BAG_UPDATE_DELAYED');P:TransactionTick()
    eq(A.features.ledger[3].unitCost,60)
    T.event('UNIT_SPELLCAST_SUCCEEDED','player','B',1);counts[10940],counts[101]=0,2
    T.event('BAG_UPDATE_DELAYED');P:TransactionTick()
    eq(A.features.ledger[4].unitCost,90);check(not P.craftRun)
end)
test('one start can be followed by several player cast successes with individual bag updates',function()
    reset();local r,counts=craftFixture(30);counts[10940]=6
    A.AddLedger({kind='Purchase',key=key(10940),quantity=4,remaining=4,unitCost=45})
    T.event('TRADE_SKILL_CRAFT_BEGIN',1)
    for i=1,3 do
        T.event('UNIT_SPELLCAST_SUCCEEDED','player','repeat'..i,1)
        counts[10940],counts[101]=counts[10940]-2,i
        T.event('BAG_UPDATE_DELAYED');P:TransactionTick()
        T.event('UNIT_SPELLCAST_SUCCEEDED','player','repeat'..i,1)
        eq(#A.features.ledger,2+i);check(not P.craftRun)
    end
    eq(A.RecordedCost(key(101),3),240)
end)
test('bag movement and unrelated spells never count as consumption',function()
    reset();local _,counts=craftFixture(nil)
    local oldSpell,oldInfo=C_Item.GetItemSpell,C_Item.GetItemInfoInstant
    C_Item.GetItemSpell=function(id) if id==101 then return 'Flask',770 end end
    C_Item.GetItemInfoInstant=function(id)return id,nil,nil,nil,nil,0 end
    A.AddLedger({kind='Purchase',key=key(101),quantity=1,remaining=1,unitCost=135})
    counts[101]=1;T.event('BAG_UPDATE_DELAYED')
    T.event('UNIT_SPELLCAST_SUCCEEDED','party1','other',770)
    counts[101]=0;T.event('BAG_UPDATE_DELAYED')
    T.event('UNIT_SPELLCAST_SUCCEEDED','player','different',991)
    C_Item.GetItemSpell,C_Item.GetItemInfoInstant=oldSpell,oldInfo
    eq(A.RecordedCost(key(101),1),135);eq(#A.features.ledger,1)
end)
test('a crafted flask used in a raid retires its cost without reporting a sale or loss',function()
    for _,bagFirst in ipairs({true,false}) do
        reset();local r,counts=craftFixture(30)
        local oldSpell,oldInfo=C_Item.GetItemSpell,C_Item.GetItemInfoInstant
        C_Item.GetItemSpell=function(id) if id==101 then return 'Flask',770 end end
        C_Item.GetItemInfoInstant=function(id)return id,nil,nil,nil,nil,0 end
        T.event('TRADE_SKILL_CRAFT_BEGIN',1);counts[10940],counts[101]=0,1
        T.event('BAG_UPDATE_DELAYED');T.event('UNIT_SPELLCAST_SUCCEEDED','player','craft',1);P:TransactionTick()
        local function drink() T.event('UNIT_SPELLCAST_SUCCEEDED','player','drink',770) end
        local function bag() counts[101]=0;T.event('BAG_UPDATE_DELAYED') end
        if bagFirst then bag();drink() else drink();bag() end
        drink();bag()
        C_Item.GetItemSpell,C_Item.GetItemInfoInstant=oldSpell,oldInfo
        eq(#A.features.ledger,3);eq(A.features.ledger[3].kind,'Personal use')
        eq(A.LedgerTotals().sales,0);eq(A.LedgerTotals().profit,0);eq(A.LedgerTotals().unknown,0)
        A.AddLedger({kind='Purchase',key=key(101),quantity=1,remaining=1,unitCost=99})
        eq(A.RecordedCost(key(101),1),99)
    end
end)
test('craft receipts only reread changed bags and a corrected yield reuses the last snapshot',function()
    reset();local _,counts=craftFixture(30)
    C_TradeSkillUI.CraftRecipe(1,1)
    T.event('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=101,quantity=3})
    T.event('BAG_UPDATE_DELAYED')
    local reads,snapshot=0,A.BagSnapshot
    A.BagSnapshot=function(...) reads=reads+1;return snapshot(...) end
    local ok,err=pcall(function()
        for i=1,100 do P:TransactionTick() end
        eq(reads,1);eq(#A.features.ledger,1)
        counts[10940],counts[101]=0,2
        P:Event('BAG_UPDATE_DELAYED');P:TransactionTick();eq(reads,2);eq(#A.features.ledger,1)
        P:Event('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=101,quantity=2});P:TransactionTick()
        eq(reads,2);eq(#A.features.ledger,2);eq(A.features.ledger[2].cost,60);eq(A.features.ledger[2].quantity,2)
    end)
    A.BagSnapshot=snapshot;check(ok,err)
end)
test('confirmed crafting transfers actual FIFO reagent cost to output once', function()
    reset(); local r, counts, casts = craftFixture(30)
    C_TradeSkillUI.CraftRecipe(1,1); eq(casts(), 1); eq(#A.features.ledger, 1)
    counts[10940], counts[101] = 0, 1; T.event('BAG_UPDATE_DELAYED'); P:TransactionTick(); eq(#A.features.ledger, 1)
    T.event('TRADE_SKILL_ITEM_CRAFTED_RESULT', {itemID = 101, quantity = 1}); P:TransactionTick()
    eq(#A.features.ledger, 2); eq(A.features.ledger[1].remaining, 0); eq(A.features.ledger[2].unitCost, 60)
    T.event('TRADE_SKILL_ITEM_CRAFTED_RESULT', {itemID = 101, quantity = 1}); P:TransactionTick(); eq(#A.features.ledger, 2)
    eq(A.RecordedCost(key(101), 1), 60); eq(A.TakeRecordedCost(key(101), 1), 60)
end)
test('craft output with unknown input basis remains an unknown FIFO lot instead of borrowing later purchase costs', function()
    reset(); local r, counts = craftFixture(nil); C_TradeSkillUI.CraftRecipe(1,1); counts[10940], counts[101] = 0, 1
    T.event('BAG_UPDATE_DELAYED'); T.event('TRADE_SKILL_ITEM_CRAFTED_RESULT', {itemID = 101, quantity = 1}); P:TransactionTick()
    eq(#A.features.ledger, 1); check(A.features.ledger[1].unitCost == nil)
    A.AddLedger({kind = 'Purchase', key = key(101), quantity = 1, remaining = 1, unitCost = 40, cash = -40})
    check(A.RecordedCost(key(101), 1) == nil); check(A.TakeRecordedCost(key(101), 1) == nil); eq(A.TakeRecordedCost(key(101), 1), 40)
end)
test('unmatched bag changes or timed-out crafts never consume costs', function()
    reset(); local r, counts = craftFixture(30); C_TradeSkillUI.CraftRecipe(1,1); counts[10940], counts[101] = 1, 1
    T.event('BAG_UPDATE_DELAYED'); T.event('TRADE_SKILL_ITEM_CRAFTED_RESULT', {itemID = 101, quantity = 1}); P:TransactionTick()
    eq(#A.features.ledger, 1); T.advance(46); P:TransactionTick(); check(not P.craftRun); eq(A.features.ledger[1].remaining, 2)
end)
test('service quotes distinguish supplied mats and recorded actual expenses in profit loss', function()
    reset(); setup(); local r = recipe(1, 101)
    local q = P:ServiceQuote(r, true, 500, 100); eq(q.cost, 0); eq(q.profit, 600)
    q = P:ServiceQuote(r, false, 500, 100); eq(q.cost, 200); eq(q.profit, 400)
    check(not P:RecordService(r, false, 500, 100, nil)); check(P:RecordService(r, false, 500, 100, 150))
    local pnl = A.ProfitLoss(30); eq(pnl.profit, 450); eq(pnl.cash, 600); eq(A.features.ledger[1].source, 'Manually recorded completed service')
end)
test('gathering sessions preserve observed values, exclude paused loot and only calculate rates after a minute', function()
    reset(); setup(); check(P:GatherStart()); P:GatherResult(10940, 2); local rows, meta = P:GatherRows(); eq(rows[1].value, 200); check(not meta.rate)
    T.advance(60); P:GatherPause(); P:GatherResult(10940, 5); T.advance(120); rows, meta = P:GatherRows(); eq(rows[1].quantity, 2); eq(meta.elapsed, 60); eq(meta.rate, 12000)
    P:GatherPause(); P:GatherResult(999999, 1); T.advance(60); P:GatherStop(); rows, meta = P:GatherRows(); eq(meta.unknown, 1); eq(meta.elapsed, 120); eq(#P:State().gatherSessions, 1)
end)
test('profession tooltips add detail only with Shift once per item', function()
    reset(); setup(); recipe(1, 101); local tooltip = T.widget(); local lines = 0
    tooltip.AddDoubleLine = function() lines = lines + 1 end; P:AppendTooltip(tooltip, {key = key(101)}); eq(lines, 0)
    IsShiftKeyDown = function() return true end; P:AppendTooltip(tooltip, {key = key(101)}); eq(lines, 2)
    P:AppendTooltip(tooltip, {key = key(101)}); eq(lines, 2)
    IsShiftKeyDown = function() return false end
end)
test('90 day pruning removes profession observations and sessions but preserves recipe notes and rules', function()
    reset(); setup(); recipe(1, 101); P:SaveRestock(1, 5, 0, 20); local s = P:State()
    s.recipeNotes['1'] = 'Trainer'; s.vendorQuotes[10940] = {at = time() - A.HISTORY_SECONDS - 1}
    s.serviceLog = {{at = time()}, {at = time() - A.HISTORY_SECONDS - 1}}; s.gatherSessions = {{at = time() - A.HISTORY_SECONDS - 1}}
    stock('mail', 101, 2); A.db.inventory[M.scope].mail.at = time() - A.HISTORY_SECONDS - 1
    A.PruneFeatureHistory(time() - A.HISTORY_SECONDS); eq(#s.serviceLog, 1); eq(#s.gatherSessions, 0); check(not s.vendorQuotes[10940])
    eq(s.recipeNotes['1'], 'Trainer'); check(s.craftRestock['1']); check(not A.db.inventory[M.scope])
end)
test('profession workspace opens embedded and standalone with every subpage and no auction transactions', function()
    reset(); setup(); recipe(1, 101); P:State().professionInfo.Alchemy = {rank = 20, maximum = 75}; P.currentProfession = 'Alchemy'; P:SaveRestock(1, 10, 0, 20)
    A.OpenProfessions('Recipes'); eq(A.suite.tab, 'Profession'); check(not A.suite.tablePanel:IsShown()); local v = A.professionPanel
    eq(v:GetParent(), A.suite.panels.Profession); check(#v.data > 0)
    for _, page in ipairs({'Recipes', 'Restock', 'Cooldowns', 'Leveling', 'Sales', 'Groups', 'Services', 'Gathering'}) do
        P:SelectPage(page); A.RefreshProfessions(); if v.rows[1].data then v.rows[1].scripts.OnClick(v.rows[1]); A.RefreshProfessions() end
    end
    A.ahOpen = false; A.OpenProfessions('Recipes'); eq(v:GetParent(), A.professionHost.body); check(A.professionHost:IsShown())
    A.ahOpen = true; A.OpenProfessions('Cooldowns'); eq(A.professionPanel, v); eq(v:GetParent(), A.suite.panels.Profession); check(not A.professionHost:IsShown())
    eq(#T.calls(), 0)
end)
test('profession UI money inputs accept gold silver and copper without silently interpreting an unlabelled number as gold', function()
    reset(); eq(P:ParseMoney('1g 20s 5c'), 12005); eq(P:ParseMoney('75s'), 7500); eq(P:ParseMoney('12c'), 12); eq(P:ParseMoney('0'), 0)
    check(not P:ParseMoney('-1g')); check(not P:ParseMoney('1g;bad')); check(not P:ParseMoney('20')); check(not P:ParseMoney('1.5g'))
end)
test('material sourcing uses grouped individual stock across price levels without reusing previously assigned units',function()
    reset();setup();local k=key(200)
    A.RememberDepth({key=k,seen=time(),individualListings=true,commodity=false,rows={
        {quantity=1,listedQuantity=4,available=1,total=100,price=100,auctionID=1},
        {quantity=1,listedQuantity=3,available=1,total=120,price=120,auctionID=2}}})
    local first,used=P:Source(k,3);eq(first.cost,300)
    local nextPart,usedAgain=P:Source(k,3,{},used);eq(nextPart.cost,340)
    check(not P:Source(k,2,{},usedAgain).cost)
end)

test('noncommodity material sources charge complete auction stacks and do not reuse a purchased lot', function()
    reset(); setup()
    A.RememberDepth({key = key(200), seen = time(), commodity = false, rows = {
        {available = 5, price = 20, total = 100, auctionID = 10}, {available = 2, price = 60, total = 120, auctionID = 11}}})
    local a, usage = P:Source(key(200), 1); eq(a.cost, 100); eq(a.leaves[1].quantity, 5); check(a.leaves[1].wholeStacks)
    local b, usage2 = P:Source(key(200), 1, {}, usage); eq(b.cost, 120); eq(b.leaves[1].quantity, 2)
    check(not P:Source(key(200), 1, {}, usage2).cost)
    A.features.depth[A.Key(key(200))].lots = nil; check(not P:Source(key(200), 1).cost)
end)
test('vendor capture ignores token prices and preserves the exact item identity', function()
    reset(); setup()
    GetMerchantNumItems = function() return 2 end
    GetMerchantItemInfo = function(i) return 'Material', 1, 10, 5, -1, true, i == 2 end
    GetMerchantItemLink = function(i) return i == 1 and 'item:10940' or 'item:10938' end
    P:CaptureVendor(); eq(P:State().vendorQuotes[10940].price, 10); check(not P:State().vendorQuotes[10938])
    local variant = key(10940); variant.itemSuffix = 99
    check(P:Source(variant, 5).method ~= 'Vendor')
    GetMerchantNumItems, GetMerchantItemInfo, GetMerchantItemLink = nil, nil, nil
end)
test('bank and mail stock snapshots exclude paid mail and expired auctions', function()
    reset(); setup(); A.mailOpen = true
    GetInboxNumItems = function() return 2 end
    GetInboxHeaderInfo = function(i) return nil, nil, 'Auction House', 'Items', 0, i == 2 and 50 or 0, 30, 1 end
    GetInboxItem = function(i, j) if j == 1 then return 'Item', 10940, 1, 3 end end
    GetInboxItemLink = function() return 'item:10940' end
    P:CaptureMail(); eq(P:Stock(key(10940), false).mail, 3)
    local oldN, oldInfo = C_AuctionHouse.GetNumOwnedAuctions, C_AuctionHouse.GetOwnedAuctionInfo
    C_AuctionHouse.GetNumOwnedAuctions = function() return 2 end
    C_AuctionHouse.GetOwnedAuctionInfo = function(i) return {auctionID = i, itemKey = key(10940), quantity = 4, status = i - 1} end
    P:CaptureAuctions(); eq(P:Stock(key(10940), false).auctions, 4)
    C_AuctionHouse.GetNumOwnedAuctions, C_AuctionHouse.GetOwnedAuctionInfo = oldN, oldInfo
end)
test('gathering only counts a cleared loot slot after a recognized gathering cast and handles a long fishing cast', function()
    reset(); setup(); P:GatherStart()
    C_Spell = {GetSpellName = function(id) return id == 7620 and 'Fishing' or id == 2575 and 'Mining' or 'Spell ' .. id end}
    GetNumLootItems = function() return 1 end; GetLootSlotLink = function() return 'item:10940' end; GetLootSlotInfo = function() return 1, 'Item', 2 end
    T.event('LOOT_OPENED'); T.event('LOOT_SLOT_CLEARED', 1); eq(#P:GatherRows(), 0)
    T.event('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast', 7620); T.advance(25)
    T.event('LOOT_OPENED'); T.event('LOOT_SLOT_CLEARED', 1); T.event('LOOT_SLOT_CLEARED', 1); eq(P:GatherRows()[1].quantity, 2)
    T.event('LOOT_CLOSED'); T.event('BAG_UPDATE_DELAYED'); eq(P:GatherRows()[1].quantity, 2)
    C_Spell, GetNumLootItems, GetLootSlotLink, GetLootSlotInfo = nil, nil, nil, nil
end)
test('profession controls create persistent rules and preserve the selected item after refresh', function()
    reset(); setup(); recipe(1, 101); A.OpenProfessions('Recipes'); local v = A.professionPanel
    v.rows[1].scripts.OnClick(v.rows[1]); check(v.selected.recipe)
    v.fields[2]:SetText('10'); v.fields[3]:SetText('25s'); v.fields[4]:SetText('8'); v.actions[3].scripts.OnClick(); eq(P:State().craftRestock['1'].minimum, 2500)
    v.actions[1].scripts.OnClick(); check(v.selected.recipe.favorite); A.RefreshProfessions(); check(v.selected)
    A.OpenProfessions('Groups', {key = key(10940), name = 'Dust'}); v.rows[1].scripts.OnClick(v.rows[1]); v.fields[1]:SetText('Materials')
    v.actions[1].scripts.OnClick(); eq(select(2, P:GroupFor(key(10940))), 'Materials')
end)
test('returning from a profession item chart restores only the profession content panel', function()
    reset(); setup(); A.OpenProfessions('Sales'); local row = {key = key(101), name = 'Armor'}
    A.ShowPriceHistory(row); check(A.suite.itemView:IsShown()); A.RefreshSuite(); A.HideItemHistory()
    check(A.suite.panels.Profession:IsShown()); check(not A.suite.tablePanel:IsShown()); eq(A.suite.tab, 'Profession')
end)
test('large learned-recipe imports yield after twenty IDs and stop when the profession changes', function()
    reset(); setup(); local ids, inspected, profession = {}, 0, 'Alchemy'; for i = 1, 2000 do ids[i] = i end
    C_TradeSkillUI = {GetBaseProfessionInfo = function() return {professionName = profession, professionID = 171, skillLevel = 20, maxSkillLevel = 75} end,
        GetAllRecipeIDs = function() return ids end,
        GetRecipeInfo = function(id) inspected = inspected + 1; return {name = 'Recipe ' .. id, learned = true, relativeDifficulty = 0} end,
        GetRecipeSchematic = function() return {outputItemID = 101, quantityMin = 1, quantityMax = 1,
            reagentSlotSchematics = {{quantityRequired = 2, reagents = {{itemID = 10940}}}}} end}
    eq(A.ImportRecipes(), 20); eq(inspected, 20); check(P.importJob)
    P:Tick(); eq(inspected, 40); profession = 'Cooking'; P:Tick(); eq(inspected, 40); check(not P.importJob)
    profession = 'Alchemy'; A.ImportRecipes(); T.event('TRADE_SKILL_CLOSE'); check(not P.importJob and not P.catalogue and not P.metadata)
    eq(#T.calls(), 0)
end)
test('metadata refresh events coalesce queued recipes and compact their backing list', function()
    reset(); setup(); P.currentProfession = 'Alchemy'; for i = 1, 100 do recipe(i, 101) end
    for round = 1, 100 do T.event('TRADE_SKILL_DETAILS_UPDATE'); P:MetadataTick() end
    check(not P.metadata or #P.metadata.rows <= 200)
end)
test('populated cooldown leveling service gathering and resale views render their details and actions', function()
    reset(); setup(); local r = recipe(1, 101); P.currentProfession = 'Alchemy'
    P:State().professionInfo.Alchemy = {rank = 20, maximum = 75}
    P:State().cooldowns['1'] = {id = 1, name = r.name, profession = r.profession, readyAt = time() + 60, at = time()}
    A.OpenProfessions('Cooldowns'); local v = A.professionPanel; v.rows[1].scripts.OnClick(v.rows[1]); check(v.detail:GetText():find('remaining', 1, true))
    P:SelectPage('Leveling'); v.actions[1].scripts.OnClick(); eq(#v.data, 0)
    P:State().cooldowns['1'].readyAt = time(); v.actions[1].scripts.OnClick(); check(#v.data > 0); v.rows[1].scripts.OnClick(v.rows[1]); check(v.detail:GetText():find('chance', 1, true))
    local service = {id = 2, name = 'Enchant', profession = 'Enchanting', service = true, ownerVerified = true, key = key(0), reagents = {{id = 10940, quantity = 2}}}
    P:Observe(service); P:SelectPage('Services'); v.rows[1].scripts.OnClick(v.rows[1]); v.fields[1]:SetText('3s'); v.fields[2]:SetText('2c'); v.actions[2].scripts.OnClick()
    eq(A.features.ledger[#A.features.ledger].profit, 302); check(v.detail:GetText():find('Service + tip', 1, true))
    P:GatherStart(); P:GatherResult(10940, 2); P:SelectPage('Gathering'); v.rows[1].scripts.OnClick(v.rows[1]); check(v.detail:GetText():find('Quantity: 2', 1, true))
    A.AddLedger({kind = 'Sale', key = key(101), quantity = 2, proceeds = 1000, cost = 200, profit = 800})
    P:SelectPage('Sales'); v.personalSales = true; A.RefreshProfessions(); v.rows[1].scripts.OnClick(v.rows[1]); check(v.detail:GetText():find('Recorded sales', 1, true)); eq(#T.calls(), 0)
end)
reset()
