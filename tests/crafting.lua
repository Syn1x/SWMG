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
test('batch margin crosses ingredient tiers, limits visible supply and uses minimum output',function()
    reset();setup()
    local r=recipe(1,101);r.minimumOutput=2;r.output=3
    local id=A.Key(key(10940))
    A.features.depth[id]={commodity=true,at=time(),levels={{price=50,quantity=6},{price=1100,quantity=4}}}
    local b=A.CraftBatchMargin(r,9)
    eq(b.crafts,5);eq(b.cost,4700);eq(b.saleFee,500);eq(b.profit,4800);eq(b.profitable,3)
    b=A.CraftBatchMargin(r,11);eq(b.available,5);eq(b.profit,nil);eq(b.profitable,3)
    A.features.depth[id]={at=time(),levels={{price=100,quantity=8}},lots={{price=100,quantity=8,total=800}}}
    b=A.CraftBatchMargin(r,2);eq(b.cost,800);eq(b.profit,1100);eq(b.profitable,nil);check(b.whole)
    A.features.depth[id].at=time()-1
    b=A.CraftBatchMargin(r,2);eq(b.cost,200);check(b.estimate);eq(b.profitable,nil);eq(#T.calls(),0)
end)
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
test('the selected craft uses the same reagent tiers, cut and ROI as the full batch',function()
    reset();setup()
    local r=recipe(1,101);r.reagents[1].quantity=1;A.features.recipes['1']=r
    price(101,12510);price(10940,10871)
    A.features.depth[A.Key(key(10940))]={commodity=true,at=time(),levels={
        {price=10871,quantity=1},{price=13013,quantity=13},{price=13022,quantity=1}}}
    A.OpenSuite('Crafting');local f=A.suite
    A.SelectItemRow(f.data[1])
    local function quantity(n)
        f.craftCount:SetText(n);f.craftCount.scripts.OnTextChanged(f.craftCount,true)
        return plain(f.itemPane.summary:GetText()),plain(f.craftMaterials.batchSummary:GetText())
    end
    local header,footer=quantity('1')
    check(header:find('Profit / craft: '..A.PlainMoney(1013),1,true))
    header,footer=quantity('15')
    check(header:find('Avg. materials / craft: '..A.PlainMoney(12871),1,true))
    check(header:find('Net sale: '..A.PlainMoney(11884)..' | AH cut (5%): '..A.PlainMoney(626),1,true))
    check(header:find('Loss / craft: '..A.PlainMoney(986)..' | ROI: -7.7%',1,true))
    check(footer:find('15 items | Est. Loss '..A.PlainMoney(14795)..' | AH cut '..A.PlainMoney(9383),1,true))
    check(footer:find('Materials '..A.PlainMoney(193062),1,true));eq(f.selected.profit,1013)
    header,footer=quantity('16');check(header:find('unavailable',1,true));check(footer:find('15 of 16',1,true))
    header,footer=quantity('');check(header:find('unavailable',1,true));check(footer:find('whole item quantity',1,true))
    header,footer=quantity('15')
    A.features.depth[A.Key(key(10940))]={commodity=true,at=time(),levels={{price=10000,quantity=15}}}
    A.depthRevision=(A.depthRevision or 0)+1;A.RefreshSuite()
    check(plain(f.itemPane.summary:GetText()):find('Profit / craft: '..A.PlainMoney(1884),1,true))
    check(plain(f.craftMaterials.batchSummary:GetText()):find('Est. Profit '..A.PlainMoney(28267),1,true));eq(#T.calls(),0)
end)

test('multi-output craft details divide by actual crafts and guaranteed items including extra output',function()
    reset();setup();local r=recipe(1,101);r.output=3;r.minimumOutput=2
    A.features.recipes['1']=r
    A.OpenSuite('Crafting');local f=A.suite;A.SelectItemRow(f.data[1])
    f.craftCount:SetText('3');A.RefreshSuite()
    local header,footer=plain(f.itemPane.summary:GetText()),plain(f.craftMaterials.batchSummary:GetText())
    check(header:find('Profit / craft: '..A.PlainMoney(1700),1,true))
    check(header:find('Profit / item: '..A.PlainMoney(850),1,true))
    check(footer:find('4 items | Est. Profit '..A.PlainMoney(3400),1,true));eq(#T.calls(),0)
    f.craftCount:SetText('1');A.RefreshSuite()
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
        check(plain(f.craftMaterials.batchSummary:GetText()):find('Profit '..A.PlainMoney(1500)..' | AH cut '..A.PlainMoney(100),1,true))
        price(10940,200);A.RefreshSuite();check(quotes>1)
        check(plain(f.craftMaterials.batchSummary:GetText()):find('Profit '..A.PlainMoney(1100),1,true))
        M:Status('Invalid material quantity');eq(f.craftMaterials.status:GetText(),'Invalid material quantity')
        A.SelectItemRow(f.data[1]);check(f.craftMaterials.status:GetText()~='Invalid material quantity')
        eq(#T.calls(),0)
    end)
    A.CraftQuote=quote;check(ok,err)
end)

test('craft batch totals stay below the history buttons and above long purchase quotes after resizing',function()
    reset();setup();A.features.recipes['1']=recipe(1,101);A.OpenSuite('Crafting')
    local f=A.suite
    A.SelectItemRow(f.data[1]);f.craftCount:SetText('15')
    local v,pane=f.craftMaterials,f.itemPane
    local function below(text,anchor)
        eq(text.point[1],'TOPLEFT');eq(text.point[2],anchor);eq(text.point[3],'BOTTOMLEFT')
        check(text.point[5]<0)
    end
    for _,height in ipairs({660,940,660})do
        A.SetCanvasHeight(f,height);A.RefreshSuite()
        check(v:IsShown());check(v.batchSummary:GetText():find('AH cut',1,true))
        below(v.batchSummary,pane.history)
        eq(pane.history.point[3],pane.marketToggle.point[3])
    end
    local plan={buyFullBatch=true,entries={}}
    for i=1,6 do plan.entries[i]={name='Ingredient',key=key(10940),checked=true,need=1,required=1} end
    A.craftMaterialOrder=plan
    A.ShowCraftMaterialProgress(v.purchaseProgress,v.status,plan,v.batchSummary)
    check(v.purchaseProgress:IsShown());below(v.status,v.batchSummary)
    A.craftMaterialOrder=nil
    A.RefreshSuite();check(not v.purchaseProgress:IsShown());eq(v.status.point[2],v.purchaseProgress)
    pane.marketToggle.scripts.OnClick();check(not v:IsShown())
    pane.marketToggle.scripts.OnClick();check(v:IsShown());below(v.batchSummary,pane.history)
end)

test('From bags lists learned crafts, combines reagent slots and prioritizes the selected recipe',function()
    reset();setup()
    local s=A.FeatureState()
    local potion,elixir,tailor,unknown=recipe(41,101),recipe(42,102),recipe(43,103,'Tailoring'),recipe(44,103)
    potion.name='Potion';potion.minimumOutput=2;potion.output=2
    potion.reagents={{id=10940,quantity=1},{id=10940,quantity=1},{id=201,quantity=1}}
    elixir.name='Elixir';unknown.ownerVerified=false
    s.recipes={['41']=potion,['42']=elixir,['43']=tailor,['44']=unknown}
    s.filters.craftProfession='Alchemy'
    A.SaveInventoryCounts('bags',{[A.Key(key(10940))]=10,['10940:1:0:0']=4,[A.Key(key(201))]=3},time())
    A.SaveInventoryCounts('bank',{[A.Key(key(201))]=900},time())
    A.OpenSuite('Crafting')
    local f=A.suite;local v=f.bagCrafts
    check(v.toggle:IsShown());check(not v.frame:IsShown())
    f.selected={recipe=potion,key=potion.key}
    A.SaveViewChoice('craftFromBags',true);A.RefreshBagCrafting(f)
    check(v.frame:IsShown());eq(#v.catalogue.rows,2)
    eq(v.lines[1].data.recipe,potion);eq(v.lines[1].data.count,3);eq(v.lines[2].data.count,7)
    local first=v.lines[1];local texture
    first.icon.SetTexture=function(_,id)texture=id end
    C_AuctionHouse.GetItemKeyInfo(potion.key).iconFileID=134712
    C_AuctionHouse.GetItemKeyInfo(elixir.key).iconFileID=134713
    A.RefreshBagCrafting(f)
    eq(texture,134712);eq(first.name:GetText(),"|c"..A.ItemQualityHex(2).."Potion|r")
    eq(first.count:GetText(),A.ValueText("×3","positive",3))
    eq(f.craftMaterials.batchSummary:GetParent(),v.content)
    A.SaveInventoryCounts('bags',{[A.Key(key(10940))]=4},time());A.RefreshBagCrafting(f)
    eq(#v.catalogue.rows,1);eq(v.lines[1].data.recipe,elixir);eq(v.lines[1].data.count,2)
    eq(texture,134713);eq(first.count:GetText(),A.ValueText("×2","positive",2));first.icon.SetTexture=nil
    s.filters.craftProfession=nil;A.RefreshBagCrafting(f);eq(#v.catalogue.rows,2)
    A.SaveViewChoice('craftFromBags',false);A.RefreshBagCrafting(f)
    eq(f.craftMaterials.batchSummary:GetParent(),f.craftMaterials);check(not v.frame:IsShown())
end)

test('From bags sends the chosen cast count only on a click and checks fresh quantities',function()
    reset();setup()
    local r=recipe(55,101);r.minimumOutput=3;r.output=3;r.professionID=171
    A.FeatureState().recipes['55']=r
    local counts={[A.Key(key(10940))]=30}
    local snapshot=A.BagSnapshot
    A.BagSnapshot=function()return {counts=counts,items={},at=time()}end
    A.SaveInventoryCounts('bags',counts,time());A.OpenSuite('Crafting')
    local f=A.suite;local v=f.bagCrafts
    local requested,opened,apiReady={},nil,false
    local previousBook=A.Profession.recipeWindowOpen;A.Profession.recipeWindowOpen=false
    C_TradeSkillUI={
        IsTradeSkillReady=function()return apiReady end,
        GetBaseProfessionInfo=function()if apiReady then return {professionName='Alchemy',professionID=171}end end,
        GetRecipeInfo=function(id)return {learned=id==55}end,
        OpenTradeSkill=function(id)opened=id end,
        CraftRecipe=function(id,n)eq(id,55);requested[#requested+1]=n end,
    }
    A.SaveViewChoice('craftFromBags',true);A.RefreshBagCrafting(f)
    local line=v.lines[1];eq(line.data.count,15);eq(#requested,0)
    line.all.scripts.OnClick();eq(opened,171);eq(#requested,0);apiReady=true
    line.qty:SetText('4');line.craft.scripts.OnClick();eq(requested[1],4)
    local bar=f.craftNavigation.craftBatchBar
    check(bar:IsShown());eq(bar.faProgressValue,0);eq(bar.text:GetText(),'0/4 · 4 left')
    T.event('UNIT_SPELLCAST_START','player','Cast-1',55)
    T.event('UNIT_SPELLCAST_SUCCEEDED','party1','not-mine',55)
    T.event('UNIT_SPELLCAST_SUCCEEDED','player','other-recipe',99);eq(bar.faProgressValue,0)
    T.event('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=101,quantity=3})
    T.event('UNIT_SPELLCAST_SUCCEEDED','player','Cast-1',55)
    T.event('UNIT_SPELLCAST_SUCCEEDED','player','Cast-1',55)
    eq(bar.faProgressValue,0);eq(bar.text:GetText(),'1/4 · 3 left')
    A.OpenProfessions('Writs');local commerce=A.professionPanel.craftBatchBar
    check(commerce:IsShown());eq(commerce.layout,'Commerce');eq(commerce.faProgressValue,0)
    A.OpenSuite('Selling');T.event('UNIT_SPELLCAST_SUCCEEDED','player','Cast-2',55)
    T.event('UNIT_SPELLCAST_SUCCEEDED','player','Cast-1',55)
    T.event('UNIT_SPELLCAST_FAILED','player','Cast-1',55)
    A.OpenSuite('Crafting');eq(bar.text:GetText(),'2/4 · 2 left');eq(#requested,1)
    T.event('UNIT_SPELLCAST_INTERRUPTED','player','Cast-2',99);eq(A.Profession.requestedBatch.status,nil)
    T.event('UNIT_SPELLCAST_START','player','Cast-3',55)
    T.event('UNIT_SPELLCAST_INTERRUPTED','player','Cast-3',55)
    eq(bar.text:GetText(),'Stopped · 2 left')
    T.advance(5);A.Profession:CraftBatchTick();check(not bar:IsShown())
    counts={[A.Key(key(10940))]=10}
    line.qty:SetText('6');line.craft.scripts.OnClick();eq(#requested,1)
    line.all.scripts.OnClick();eq(requested[2],5)
    C_TradeSkillUI.GetCraftableCount=function()return 2 end
    line.all.scripts.OnClick();eq(requested[3],2)
    C_TradeSkillUI.GetRecipeInfo=function()return {learned=false}end
    line.all.scripts.OnClick();eq(#requested,3)
    A.BagSnapshot=snapshot;C_TradeSkillUI=nil;A.Profession.recipeWindowOpen=previousBook
end)

test('From bags keeps the scrolled Craft button on the same potion through the Alchemy import',function()
    reset();setup()
    local state=A.FeatureState()
    state.filters.craftProfession='Alchemy'
    for id=11,19 do
        local r=recipe(id,101);r.professionID=171
        state.recipes[tostring(id)]=r
    end
    local counts={[A.Key(key(10940))]=30}
    local snapshot=A.BagSnapshot
    A.BagSnapshot=function()return {counts=counts,items={},at=time()}end
    A.SaveInventoryCounts('bags',counts,time());A.OpenSuite('Crafting')
    local f=A.suite;local v=f.bagCrafts
    local selected=state.recipes['19']
    f.selected={recipe=selected,key=selected.key}
    A.SaveViewChoice('craftFromBags',true);A.RefreshBagCrafting(f)
    v.scroll.scripts.OnMouseWheel(v.scroll,-6)
    local line=v.lines[2];local target=line.data.recipe.id
    local offset,header,height=v.offset,v.header,v.height
    check(offset>header);line.qty:SetText('3')
    local ready,opened,cast,amount
    C_TradeSkillUI={
        OpenTradeSkill=function(id)
            opened=id
            -- The profitability list can drop its selection during a rebuild.
            f.selected=nil;A.RefreshSuite()
        end,
        GetBaseProfessionInfo=function()if ready then return {professionName='Alchemy',professionID=171}end end,
        GetAllRecipeIDs=function()return {20,19,18,17,16,15,14,13,12,11}end,
        GetRecipeInfo=function(id)return {learned=true,name='Elixir '..(30-id)}end,
        GetRecipeSchematic=function(id)
            return {outputItemID=101,reagentSlotSchematics={{quantityRequired=id==target and 3 or 2,reagents={{itemID=10940}}}}}
        end,
        CraftRecipe=function(id,n)cast,amount=id,n end,
    }
    line.craft.scripts.OnClick();eq(opened,171);eq(cast,nil)
    eq(v.offset,offset);eq(v.header,header);eq(v.height,height);eq(line.data.recipe.id,target)
    ready=true;T.event('TRADE_SKILL_SHOW');T.advance(.25);A.AutoRecipeImportTick()
    A.RefreshSuite()
    eq(#v.catalogue.rows,10);eq(line.data.recipe,state.recipes[tostring(target)]);eq(line.data.count,10)
    eq(line.qty:GetText(),'3');eq(v.offset,offset);eq(v.header,header)
    f.selected={recipe=state.recipes['19'],key=selected.key};A.RefreshBagCrafting(f)
    eq(v.offset,offset);eq(line.data.recipe.id,target);eq(cast,nil)
    line.craft.scripts.OnClick();eq(cast,target);eq(amount,3)
    A.BagSnapshot=snapshot;C_TradeSkillUI=nil;A.CancelRecipeImportSync(true)
end)

test('From bags holds unavailable slots during a book refresh and rejects a recycled Craft all click',function()
    reset();setup()
    local state=A.FeatureState()
    local a,b=recipe(21,101),recipe(22,103)
    a.professionID,b.professionID=171,171
    state.recipes={['21']=a,['22']=b}
    local counts={[A.Key(key(10940))]=12}
    local snapshot=A.BagSnapshot
    A.BagSnapshot=function()return {counts=counts,items={},at=time()}end
    A.SaveInventoryCounts('bags',counts,time());A.OpenSuite('Crafting')
    local f=A.suite;local v=f.bagCrafts
    A.SaveViewChoice('craftFromBags',true);A.RefreshBagCrafting(f)
    local ready,cast,amount
    C_TradeSkillUI={
        OpenTradeSkill=function()end,
        IsTradeSkillReady=function()return ready end,
        GetBaseProfessionInfo=function()if ready then return {professionName='Alchemy',professionID=171}end end,
        GetRecipeInfo=function()return {learned=true}end,
        CraftRecipe=function(id,n)cast,amount=id,n end,
    }
    local first,second=v.lines[1],v.lines[2]
    first.all.scripts.OnClick();eq(cast,nil)
    ready=true;a.incomplete=true
    local new=recipe(23,101);new.name='A new potion';state.recipes['23']=new
    A.Profession:Changed();A.RefreshBagCrafting(f)
    eq(first.data.key,'21');check(not first.craft.enabled and not first.all.enabled)
    eq(second.data.recipe,b);eq(v.lines[3].data.recipe,new)
    first.all.scripts.OnClick();eq(cast,nil)
    a.incomplete=nil;a.reagents[1].quantity=4
    A.Profession:Changed();A.RefreshBagCrafting(f)
    eq(first.data.recipe,a);eq(first.data.count,3);check(first.all.enabled)
    first.all.scripts.OnClick();eq(cast,21);eq(amount,3)
    cast=nil;first.all.scripts.OnMouseDown(first.all)
    A.SaveInventoryCounts('bags',{[A.Key(key(10940))]=2},time());A.RefreshBagCrafting(f)
    eq(first.data.recipe,b);first.all.scripts.OnClick();eq(cast,nil)
    f.selected={recipe=new,key=new.key};A.RefreshBagCrafting(f)
    eq(first.data.recipe,new);eq(v.offset,0)
    A.BagSnapshot=snapshot;C_TradeSkillUI=nil
end)

test('From bags resolves a moved legacy row and blocks cooldowns and linked books',function()
    reset();setup()
    local r=recipe(123,101);r.id='enchant:123';r.legacyIndex=1
    A.FeatureState().recipes[r.id]=r
    local counts={[A.Key(key(10940))]=10}
    local snapshot=A.BagSnapshot;A.BagSnapshot=function()return {counts=counts,items={},at=time()}end
    A.SaveInventoryCounts('bags',counts,time());A.OpenSuite('Crafting')
    local f=A.suite;A.SaveViewChoice('craftFromBags',true);A.RefreshBagCrafting(f)
    local line=f.bagCrafts.lines[1];local index,amount
    local previousBook=A.Profession.recipeWindowOpen;A.Profession.recipeWindowOpen=true
    GetTradeSkillLine=function()return 'Alchemy' end
    GetNumTradeSkills=function()return 2 end
    GetTradeSkillInfo=function(i)return 'Recipe '..i,'easy',4 end
    GetTradeSkillRecipeLink=function(i)return i==2 and 'enchant:123' or 'enchant:456' end
    local originalDo,originalCooldown=DoTradeSkill,GetTradeSkillCooldown
    DoTradeSkill=function(i,n)index,amount=i,n end
    GetTradeSkillCooldown=function()return 20 end
    line.all.scripts.OnClick();eq(index,nil)
    GetTradeSkillCooldown=function()return nil end;IsTradeSkillLinked=function()return true end
    line.all.scripts.OnClick();eq(index,nil)
    IsTradeSkillLinked=nil;line.all.scripts.OnClick();eq(index,2);eq(amount,4)
    local bar=f.craftNavigation.craftBatchBar
    for i=1,4 do
        T.event('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=101,quantity=2,bonusCraft=true})
        T.event('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=102,quantity=1})
        local result={itemID=101,quantity=2}
        T.event('TRADE_SKILL_ITEM_CRAFTED_RESULT',result)
        T.event('TRADE_SKILL_ITEM_CRAFTED_RESULT',result)
        eq(bar.faProgressValue,i==4 and 1 or 0)
    end
    eq(bar.text:GetText(),'Complete · 4/4');T.advance(5);A.Profession:CraftBatchTick()
    check(not bar:IsShown())
    A.BagSnapshot=snapshot;A.Profession.recipeWindowOpen=previousBook;DoTradeSkill,GetTradeSkillCooldown=originalDo,originalCooldown
end)

test('craft bar follows each native cast across tabs and timing changes while counts follow receipts',function()
    reset();setup();A.OpenSuite('Crafting')
    local oldCast,oldLegacy,oldGlow=UnitCastingInfo,CastingInfo,A.options.glow
    local P=A.Profession;local r=recipe(55,101);r.output=3
    local startMS,endMS,spell,name,reads
    local function cast()
        reads=reads+1
        if startMS then return name,name,123,startMS,endMS,true,'cast',false,spell end
    end
    reads=0;UnitCastingInfo=function(unit)eq(unit,'player');return cast()end
    check(P:RequestCraftBatch(r,3,function()end,55))
    local bar=A.suite.craftNavigation.craftBatchBar
    local function tick(frame)frame.scripts.OnUpdate(frame,.06)end
    startMS=GetTime()*1000;endMS=startMS+2000;spell=55;name=r.name
    T.event('UNIT_SPELLCAST_START','player','cast-1',55)
    tick(bar);eq(bar.faProgressValue,0)
    T.advance(.5);tick(bar);near(bar.faProgressValue,.25);eq(bar.text:GetText(),'0/3 · 3 left')
    A.OpenProfessions('Writs');local writBar=A.professionPanel.craftBatchBar
    near(writBar.faProgressValue,.25)
    endMS=startMS+4000;tick(writBar);near(writBar.faProgressValue,.125)
    T.advance(3.5);tick(writBar);eq(writBar.faProgressValue,1);eq(writBar.text:GetText(),'0/3 · 3 left')
    startMS=nil
    T.event('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=101,quantity=3})
    T.event('UNIT_SPELLCAST_SUCCEEDED','player','cast-1',55)
    eq(writBar.faProgressValue,0);eq(writBar.text:GetText(),'1/3 · 2 left')
    A.options.glow=false
    startMS=GetTime()*1000;endMS=startMS+2000
    T.event('UNIT_SPELLCAST_START','player','cast-2',55)
    A.OpenSuite('Crafting');eq(bar.faProgressValue,0)
    T.advance(1);tick(bar);near(bar.faProgressValue,.5);eq(bar.text:GetText(),'1/3 · 2 left')
    spell=99;tick(bar);eq(bar.faProgressValue,0)
    UnitCastingInfo=nil;CastingInfo=cast;spell=nil;tick(bar);near(bar.faProgressValue,.5)
    name='Unrelated spell';tick(bar);eq(bar.faProgressValue,0)
    name=r.name;endMS=startMS;tick(bar);eq(bar.faProgressValue,0)
    endMS=startMS+2000
    T.event('UNIT_SPELLCAST_INTERRUPTED','player','cast-2',55)
    tick(bar);eq(bar.faProgressValue,0);eq(bar.text:GetText(),'Stopped · 2 left')
    bar:Hide();local before=reads;tick(bar);eq(reads,before)
    UnitCastingInfo,CastingInfo,A.options.glow=oldCast,oldLegacy,oldGlow
end)

test('craft batch handles immediate receipts, rejected requests and native repeat cancellation',function()
    reset();setup();A.OpenSuite('Crafting')
    local P=A.Profession;local r=recipe(55,101);local nav=A.suite.craftNavigation
    local function immediate()
        T.event('UNIT_SPELLCAST_SUCCEEDED','player','Cast-Sync',55)
    end
    check(P:RequestCraftBatch(r,3,immediate,55));local b=P.requestedBatch
    eq(b.done,1);local bar=nav.craftBatchBar
    check(not P:RequestCraftBatch(r,7,function()return false end,55));eq(P.requestedBatch,b)
    check(not P:RequestCraftBatch(r,9,function()error('rejected')end,55));eq(P.requestedBatch,b)
    T.event('UPDATE_TRADESKILL_CAST_STOPPED',false)
    T.event('UNIT_SPELLCAST_SUCCEEDED','player','Cast-Final',55)
    T.advance(3);P:CraftBatchTick();eq(bar.text:GetText(),'Stopped · 1 left')
    T.advance(5);P:CraftBatchTick();eq(P.requestedBatch,nil)
    A.FeatureState().filters.craftProfession='Enchanting';A.RefreshCraftingNavigation()
    check(P:RequestCraftBatch(r,1,function()end,55));eq(bar.layout,'Enchanting')
    check(not bar.name:IsShown());T.advance(46);P:CraftBatchTick();eq(bar.text:GetText(),'Unconfirmed · 1 left')
    T.advance(5);P:CraftBatchTick();check(not bar:IsShown())
end)

test('From bags scrolls through every craft and expands with the window',function()
    reset();setup()
    local s=A.FeatureState()
    for id=1,28 do s.recipes[tostring(id)]=recipe(id,101) end
    A.SaveInventoryCounts('bags',{[A.Key(key(10940))]=12},time())
    A.OpenSuite('Crafting');local f=A.suite;A.SaveViewChoice('craftFromBags',true);A.RefreshBagCrafting(f)
    local v=f.bagCrafts;eq(#v.catalogue.rows,28);check(#v.lines<28)
    v.scroll.scripts.OnMouseWheel(v.scroll,-100);check(not v.down.enabled);check(v.up.enabled)
    local last;for _,line in ipairs(v.lines)do if line:IsShown()then last=line.data end end
    eq(last,v.catalogue.rows[28])
    A.SetCanvasHeight(f,940);A.RefreshSuite();check(v.height>=390);A.SetCanvasHeight(f,660)
    A.SelectSuiteTab('Selling');check(not v.frame:IsShown());check(not v.toggle:IsShown())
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
