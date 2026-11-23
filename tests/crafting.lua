local T = ...
local A, M, test, eq, check, near = T.A, T.M, T.test, T.eq, T.check, T.near
local key = T.key
local function plain(text) return (text:gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')) end
local function reset()
    T.reset(); M.history = {}; A.db.history = {[M.scope] = M.history}; A.craftCache = nil; A.linkKeyIndex = nil
    A.recipeRevision = 0; T.bag(nil)
    C_TradeSkillUI, GetNumTradeSkills, GetTradeSkillInfo, GetTradeSkillLine = nil, nil, nil, nil
    GetTradeSkillItemLink, GetTradeSkillRecipeLink, GetTradeSkillNumMade = nil, nil, nil
    GetTradeSkillNumReagents, GetTradeSkillReagentInfo, GetTradeSkillReagentItemLink = nil, nil, nil
    GetProfessions, GetProfessionInfo, GetNumSkillLines, GetSkillLineInfo, IsTradeSkillLinked, IsTradeSkillGuild = nil, nil, nil, nil, nil, nil
end
local function price(id, value, qty) M:Remember(key(id), 'Item ' .. id, value, qty or 20) end
local function recipe(id, output, profession)
    return {id = id, key = key(output), itemID = output, link = 'item:' .. output, name = 'Recipe ' .. id,
        output = 1, ownerVerified = true, profession = profession or 'Alchemy', at = time(), reagents = {{id = 10940, quantity = 2}}}
end
local function setup()
    T.setupItem(101, 2, 4, 10); T.setupItem(102, 2, 4, 10); T.setupItem(103, 2, 4, 10)
    price(10940, 100); price(101, 1000); price(102, 100); price(103, 500)
end
test('crafting defaults to priced known and unlearned recipes including losses and sorts profit without queries', function()
    reset(); setup()
    A.features.recipes = {a = recipe(1, 101), b = recipe(2, 102), c = recipe(3, 103)}
    A.features.recipes.old = recipe(4, 101); A.features.recipes.old.ownerVerified = nil
    local rows, summary = A.CraftingRows('')
    eq(#rows, 4); eq(rows[4].profit,-105); eq(rows[1].recipe.id, 1); eq(rows[1].profit, 750); eq(rows[3].profit, 275)
    eq(summary.learned, 3); eq(summary.profitable, 3); eq(summary.unpriced, 0); eq(#T.calls(), 0)
    A.features.filters.craftProfitOnly = true; A.features.filters.craftMinimum = 276; eq(#A.CraftingRows(''), 2)
    A.features.filters.craftProfitOnly = false; rows = A.CraftingRows(''); eq(#rows, 4); check(rows[4].profit < 0)
end)
test('profession and item filters respect the current character professions including sparse slots', function()
    reset(); setup()
    A.features.filters.craftAccess = 'This character'
    A.features.recipes = {a = recipe(1, 101), b = recipe(2, 103, 'Cooking'), c = recipe(3, 101, 'Blacksmithing')}
    GetProfessions = function() return 1, nil, 3 end
    GetProfessionInfo = function(i) return i == 1 and 'Alchemy' or 'Cooking', 0, 75, 150, 0, 0, i == 1 and 171 or 185 end
    local rows, summary = A.CraftingRows(''); eq(#rows, 2); eq(summary.learned, 2); eq(#summary.professions, 2)
    A.features.filters.craftProfession = 'Cooking'; rows = A.CraftingRows('103'); eq(#rows, 1); eq(rows[1].recipe.id, 2)
    eq(#A.CraftingRows('no match'), 0)
    GetProfessions = function() return 1 end; T.event('SKILL_LINES_CHANGED'); eq(#A.CraftingRows(''), 0)
    check(not A.features.recipes.b.ownerVerified)
    GetProfessions = function() return 1, nil, 3 end; T.event('SKILL_LINES_CHANGED'); eq(#A.CraftingRows(''), 0)
end)
test('own legacy profession import skips headings and unlearned entries and stores profession identity', function()
    reset(); GetTradeSkillLine = function() return 'Alchemy', 75, 150 end
    GetNumTradeSkills = function() return 3 end
    GetTradeSkillInfo = function(i) return 'Recipe ' .. i, i == 1 and 'header' or i == 2 and 'optimal' or 'unlearned' end
    GetTradeSkillItemLink = function(i) return 'item:' .. (100 + i) end
    GetTradeSkillNumMade = function() return 2, 4 end
    GetTradeSkillNumReagents = function() return 1 end
    GetTradeSkillReagentInfo = function() return 'Dust', 0, 2 end
    GetTradeSkillReagentItemLink = function() return 'item:10940' end
    T.event('TRADE_SKILL_SHOW'); T.advance(.25); A.Profession:Tick(); local r = A.features.recipes['item:102']
    check(r.ownerVerified); eq(r.profession, 'Alchemy'); eq(r.output, 3); check(not A.features.recipes['item:103'])
    local revision = A.recipeRevision
    IsTradeSkillLinked = function() return true end; eq(A.ImportRecipes(), 0); eq(A.recipeRevision, revision)
    eq(A.features.recipes['item:102'], r)
end)
test('modern import works with empty legacy lists and excludes foreign or unlearned recipes', function()
    reset(); GetNumTradeSkills = function() return 0 end; GetTradeSkillInfo = function() error('Wrong API selected') end
    A.features.recipes['2'] = recipe(2, 102)
    C_TradeSkillUI = {
        GetBaseProfessionInfo = function() return {professionName = 'Alchemy', professionID = 171} end,
        GetAllRecipeIDs = function() return {1, 2, 3} end,
        GetRecipeInfo = function(id) if id == 3 then return {name = 'Loading'} end; return {name = 'Recipe ' .. id, learned = id == 1} end,
        GetRecipeSchematic = function() return {outputItemID = 101, quantityMin = 1, reagentSlotSchematics = {{quantityRequired = 2, reagents = {{itemID = 10940}}}}} end,
    }
    eq(A.ImportRecipes(), 1); eq(A.features.recipes['1'].professionID, 171); check(not A.features.recipes['2'].ownerVerified)
    check(not A.features.recipes['3']); C_TradeSkillUI.IsTradeSkillGuild = function() return true end; eq(A.ImportRecipes(), 0)
end)
test('craft quotes keep missing untradeable and ambiguous outputs out of profitable results', function()
    reset(); setup(); local r = recipe(1, 101)
    local getInfo = C_Item.GetItemInfo
    C_Item.GetItemInfo = function(ref)
        local values = {getInfo(ref)}; if ref == 'item:101' or ref == 101 then values[14] = 1 end; return unpack(values)
    end
    local q = A.CraftQuote(r); check(q.bound); check(not q.profit); eq(q.status, 'Binds on pickup')
    eq(q.saleFee, nil); check(not plain(A.CraftSaleText(q)):find('AH cut', 1, true))
    C_Item.GetItemInfo = getInfo
    r.ambiguous = true; q = A.CraftQuote(r); check(not q.profit); eq(q.status, 'Output variant unclear')
    r.ambiguous = nil; r.reagents = {{id = 9999, quantity = 1}}; q = A.CraftQuote(r); check(not q.cost and not q.profit)
    local loading = recipe(2, 9998); price(9998, 5000); q = A.CraftQuote(loading); check(q.loading); check(not q.profit)
end)
test('duplicate reagent slots combine costs and required shopping quantities without treating owned materials as free', function()
    reset(); setup(); local r = recipe(1, 101)
    r.reagents[2] = {id = 10940, quantity = 2}
    A.db.inventory[M.scope] = {interface = 16001, bags = {at = time(), counts = {[A.Key(key(10940))] = 3}}}
    local q = A.CraftQuote(r); eq(q.cost, 400); eq(q.stockCrafts, 0); eq(#q.missing, 1); eq(q.missing[1].quantity, 1)
    eq(#q.materials, 1); eq(q.materials[1].quantity, 4); eq(q.profit, 550)
    check(A.ShopRecipe(r, 2)); eq(#A.db.lists['Crafting reagents'], 1); eq(A.db.lists['Crafting reagents'][1].quantity, 5)
end)
test('craft batch returns scale reagent costs and yield and round fee proceeds once', function()
    reset(); setup(); local r = recipe(1, 101); r.output = 1.5; price(101, 101)
    local q = A.CraftQuote(r, 3); eq(q.quantity, 4.5); eq(q.cost, 600); eq(q.proceeds, math.floor(101 * 4.5 * .95))
    eq(q.saleFee, 23); eq(q.cutRate, 5)
    near(q.roi, (q.proceeds - 600) / 600 * 100)
    A.db.settings.cut = 0; q = A.CraftQuote(r, 3); eq(q.saleFee, 0); eq(q.proceeds, 454)
    A.db.settings.cut = 15; q = A.CraftQuote(r, 3); eq(q.saleFee, 68); eq(q.proceeds, 386)
    check(plain(A.CraftSaleText(q)):find("AH cut (15%): " .. A.PlainMoney(68), 1, true))
    check(not A.CraftQuote(r, 0)); check(not A.CraftQuote(r, 1.5)); check(not A.CraftQuote(r, 10001))
    r.output = 0; check(not A.CraftQuote(r).profit)
end)
test('stale and partial crafting prices remain explicitly labeled and cache follows new observations', function()
    reset(); setup(); local r = recipe(1, 101); A.features.recipes['1'] = r
    local before = A.CraftingRows(''); eq(before[1].profit, 750)
    T.advance(2 * 86400); local stale = A.CraftingRows(''); eq(stale[1].status, 'Stale estimates')
    price(10940, 100); price(101, 2000); local updated = A.CraftingRows(''); eq(updated[1].profit, 1700)
    T.advance(1); T.archivePrice(1500, {key = key(101), complete = false}); A.features.filters.craftAll=true;updated = A.CraftingRows('')
    check(updated[1].partial); eq(updated[1].status, 'Partial scan prices')
end)
test('targeted crafting update deduplicates recipes and reagents and never buys or crafts', function()
    reset()
    T.marketSearch(101, false, {T.itemOffer(11, 1000, 1)})
    T.marketSearch(10940, true, {{unitPrice = 100, quantity = 20}})
    A.features.recipes = {a = recipe(1, 101), b = recipe(2, 101)}
    T.archivePrice(1000)
    A.RefreshCraftPrices();T.tick();check(M.sequence.crafting);eq(#M.sequence.entries,2)
    T.tick(); T.event('ITEM_SEARCH_RESULTS_UPDATED', key(101)); T.tick(); T.event('COMMODITY_SEARCH_RESULTS_UPDATED', 10940)
    check(not M:Busy()); check(not M.pending); eq(#A.features.ledger, 0)
    eq(A.CraftingRows('')[1].profit, 750)
    for _, c in ipairs(T.calls()) do check(c.name ~= 'buyItem' and c.name ~= 'confirmPurchase') end
    A.RefreshCraftPrices(); M:Stop('Stopped'); T.event('ITEM_SEARCH_RESULTS_UPDATED', key(101)); check(not M:Busy())
end)
test('large uncached crafting price updates yield between bounded batches without recursive stack growth', function()
    reset()
    for id = 20000, 21000 do A.features.recipes[tostring(id)] = recipe(id, id) end
    T.archivePrice(1000)
    A.RefreshCraftPrices();check(M:Busy());eq(M.sequence.phase,'index')
    for _=1,100 do if M.sequence.phase=='queries' then break end;T.tick(.1)end
    eq(M.sequence.index,1);check(M.sequence.keyWait);T.tick(21);check(M.sequence.index<=40)
    for _ = 1, 51 do T.tick(.1) end
    check(not M:Busy()); check(not M.pending); eq(#T.calls(), 0)
    check(M.status:find('1002 unavailable', 1, true))
end)
test('crafting controls apply coin minimums and preserve batch and shopping controls beside the chart', function()
    reset(); setup(); A.features.recipes['1'] = recipe(1, 101)
    A.OpenSuite('Crafting'); local f = A.suite; eq(#f.data, 1); eq(plain(f.headers[3]:GetText()), 'Mat. cost')
    A.SelectItemRow(f.data[1]); check(f.craftShop.enabled); check(f.craftPriceCheck.enabled)
    local sale = 'Net sale: ' .. A.PlainMoney(950) .. ' | AH cut (5%): ' .. A.PlainMoney(50)
    check(plain(f.itemPane.summary:GetText()):find(sale, 1, true)); check(not f.itemView:IsShown())
    f.craftCount:SetText('2'); f.craftCount.scripts.OnEnterPressed(f.craftCount)
    check(f.craftMaterials.status:GetText():find('2 crafts', 1, true))
    local boxes = f.craftProfitInputs; boxes[1]:SetText('0'); boxes[2]:SetText('7'); boxes[3]:SetText('51'); f.craftApply.scripts.OnClick()
    eq(A.features.filters.craftMinimum, 751); eq(#f.data, 0)
    boxes[3]:SetText('100'); f.craftApply.scripts.OnClick(); eq(A.features.filters.craftMinimum, 751)
    f.craftMode.scripts.OnClick(); T.choose('All margins'); eq(#f.data, 1); check(not A.features.filters.craftProfitOnly)
    A.features.filters.craftMinimum = 0; f.craftMode.scripts.OnClick(); T.choose('Profitable'); A.SelectItemRow(f.data[1])
    price(101, 50); A.RefreshSuite(); eq(#f.data, 0); check(not f.selected); check(not f.craftShop.enabled)
    eq(#T.calls(), 0)
end)
test('compact crafting caches batch estimates and refreshes them for quantities and changed prices',function()
    reset();setup();A.features.recipes['1']=recipe(1,101)
    A.OpenSuite('Crafting');local f=A.suite;f.craftCount:SetText('1');A.SelectItemRow(f.data[1]);A.RefreshSuite()
    local quote=A.CraftQuote;local quotes=0
    A.CraftQuote=function(...)quotes=quotes+1;return quote(...)end
    local ok,err=pcall(function()
        for _=1,30 do A.RefreshSuite()end
        eq(quotes,0);check(not f.itemPane.insights:IsShown())
        f.craftCount:SetText('2');A.RefreshSuite();eq(quotes,1)
        check(plain(f.craftMaterials.status:GetText()):find('Profit '..A.PlainMoney(1500)..' | AH cut '..A.PlainMoney(100),1,true))
        price(10940,200);A.RefreshSuite();check(quotes>1)
        check(plain(f.craftMaterials.status:GetText()):find('Profit '..A.PlainMoney(1100),1,true))
        M:Status('Invalid material quantity');eq(f.craftMaterials.status:GetText(),'Invalid material quantity')
        A.SelectItemRow(f.data[1]);check(f.craftMaterials.status:GetText()~='Invalid material quantity')
        eq(#T.calls(),0)
    end)
    A.CraftQuote=quote;check(ok,err)
end)

test('crafted profit cache is character-scoped and item metadata can finish loading later', function()
    reset(); price(10940, 100); price(101, 1000); A.features.recipes['1'] = recipe(1, 101)
    local rows, summary = A.CraftingRows(''); eq(#rows, 1);check(rows[1].profit==nil); eq(summary.unpriced, 1)
    T.setupItem(101, 2, 4, 10); T.event('ITEM_DATA_LOAD_RESULT', 101, true); eq(#A.CraftingRows(''), 1)
    local scope = M.scope; M.scope = '1/TestRealm/Alliance/Player-Crafter2'; A.InitFeatures()
    local altRows=A.CraftingRows('');eq(#altRows,1);check(not A.Profession:OwnDECraft(altRows[1]))
    M.scope = scope; A.InitFeatures(); eq(#A.CraftingRows(''), 1)
end)
reset()
