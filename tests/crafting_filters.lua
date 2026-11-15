local T=...
local A,M,P,F,test,eq,check=T.A,T.M,T.A.Profession,T.scan,T.test,T.eq,T.check
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.options.conservative=false
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    P.craftRun,P.importJob,P.metadata,P.status=nil,nil,nil,nil
    if A.suite then A.suite.craftRangeOpen=nil end
    A.BuiltinRecipes={Alchemy={}}
    T.setupItem(201,1,7,1);M:Remember(T.key(201),'Herb',100,200);P:Changed()
end
local function recipe(n,level,skill,cost,profession)
    local id=61000+n;T.setupItem(id,1,7,10);F.item(id).requiredLevel=level;F.item(id).maxStack=20
    M:Remember(T.key(id),'Potion '..n,1000,100)
    profession=profession or 'Alchemy';A.BuiltinRecipes[profession]=A.BuiltinRecipes[profession]or{}
    local r={s=n,i=id,n='Potion '..n,c=1,q=1,req=skill,r={{201,cost or 2}}}
    table.insert(A.BuiltinRecipes[profession],r);return r
end
local function set(low,high,skillLow,skillHigh)
    check(P:SetRecipeFilters({levelMin=low or 0,levelMax=high or 0,skillMin=skillLow or 0,skillMax=skillHigh or 0},'Crafting'))
end
local function finish()
    for _=1,4000 do A.BackgroundTick();if not A.craftCatalogueJob then return A.craftCache end end
    error('Filtered crafting did not settle')
end
local function view()A.OpenSuite('Crafting');finish();return A.suite end
local function update()A.RefreshSuite();return finish()end
local function menu(text)
    for _,button in ipairs(A.actionMenu.rows)do
        if button:IsShown() and button:GetText()==text then button.scripts.OnClick(button);return end
    end
    error('Missing menu entry '..text)
end

test('regular crafting applies level and skill ranges across the full list and before expensive quotes',function()
    reset();for i=1,30 do recipe(i,50,300,1)end;for i=31,33 do recipe(i,32,150,3)end
    view();eq(#A.craftCache.rows,33);for _,r in ipairs(A.craftCache.rows)do check(r.recipe.id<=33)end
    set(0,32,0,150);local quote=A.CraftQuote;local calls=0
    A.CraftQuote=function(...)calls=calls+1;return quote(...)end
    local cache=update();A.CraftQuote=quote
    eq(#cache.rows,3);eq(cache.summary.rangeFiltered,30);eq(calls,3)
    for _,r in ipairs(cache.rows)do check(r.recipe.id>=31);eq(r.requiredLevel,32);eq(r.profit,650)end
    eq(#T.calls(),0)
end)

test('regular crafting supports inclusive ranges no-requirement items and independent DE settings',function()
    reset();recipe(1,0,0);recipe(2,20,75);recipe(3,32,150);recipe(4,33,151)
    check(P:SetCraftDEFilters({levelMin=10,levelMax=60,skillMin=0,skillMax=300}))
    local de=A.FeatureState().filters.craftDERange
    set(20,32,75,150);view();eq(#A.craftCache.rows,2)
    set(0,32);eq(#update().rows,3);set(33,0);eq(#update().rows,1);set();eq(#update().rows,4)
    eq(A.FeatureState().filters.craftDERange,de);eq(de.levelMax,60);eq(de.skillMax,300)
    local before=A.FeatureState().filters.craftRange
    check(not P:SetRecipeFilters({levelMin=33,levelMax=32,skillMin=0,skillMax=0},'Crafting'))
    eq(A.FeatureState().filters.craftRange,before)
end)

test('crafting range filters compose with profession search access and profit-only controls',function()
    reset();recipe(1,20,75,2);recipe(2,20,75,20);recipe(3,20,75,2,'Cooking');recipe(4,50,300,1)
    set(0,32,0,150);local f=A.FeatureState().filters;f.craftProfession='Alchemy';view();eq(#A.craftCache.rows,2)
    f.crafting='Potion 2';eq(#update().rows,1);check(A.craftCache.rows[1].profit<0)
    f.craftProfitOnly=true;eq(#update().rows,0);f.crafting='';eq(#update().rows,1)
    f.craftAccess='This character';eq(#update().rows,0);eq(#T.calls(),0)
end)

test('crafting filters keep unknown requirements separate and respond to late item metadata',function()
    reset();recipe(1,20,75);recipe(2,20,nil);recipe(3,20,75);F.item(61003).unknownLevel=true
    set(0,32,0,150);view();eq(#A.craftCache.rows,1);eq(A.craftCache.summary.requirementsMissing,2);eq(A.craftCache.summary.loading,1)
    F.item(61003).unknownLevel=false;T.event('ITEM_DATA_LOAD_RESULT',61003,true);eq(#update().rows,2)
    set(0,32);eq(#update().rows,3);eq(#T.calls(),0)
end)

test('regular crafting replaces obsolete filtered jobs without briefly showing old high-level results',function()
    reset();for i=1,400 do recipe(i,i%2==0 and 32 or 50,100)end
    view();set(0,32);local rows,_,pending=A.CraftingRows('',true);check(pending);eq(#rows,0)
    local old=A.craftCatalogueJob;A.CraftCatalogueWork(A.WorkBudget(1,1),true)
    set(40,60);rows,_,pending=A.CraftingRows('',true);eq(#rows,0);check(pending);check(A.craftCatalogueJob~=old)
    finish();for _,r in ipairs(A.craftCache.rows)do eq(r.requiredLevel,50)end
end)

test('Crafting Options opens the shared editor and preserves unsaved edits and other tab details',function()
    reset();recipe(1,32,150);recipe(2,50,300)
    local unit=UnitLevel;UnitLevel=function()return 32 end
    local f=view();f.craftOptions.scripts.OnClick();menu('Level / skill');local box=f.craftRangeEditor
    check(box:IsShown());check(not f.itemPane:IsShown());box.myLevel.scripts.OnClick();box.fields.skillMax:SetText('150')
    A.RefreshSuite();eq(box.fields.levelMax:GetText(),'32');eq(box.fields.skillMax:GetText(),'150')
    box.apply.scripts.OnClick();finish();eq(#f.data,1);check(f.itemPane:IsShown());eq(f.craftOptions:GetText(),'Options *')
    check(f.craftSummary:GetText():find('Level 0-32',1,true));check(not box:IsShown())
    f.craftOptions.scripts.OnClick();menu('Level / skill');box.fields.levelMax:SetText('bad');box.apply.scripts.OnClick()
    check(box.error:GetText()~='');eq(P:RecipeFilters('Crafting').levelMax,32);box.cancel.scripts.OnClick()
    A.ToggleCraftingRanges();A.SelectItemRow(f.data[1]);check(not box:IsShown());check(f.itemPane:IsShown())
    A.ToggleCraftingRanges();A.OpenSuite('Shopping');check(not box:IsShown());check(f.itemPane:IsShown())
    view();A.ToggleCraftingRanges();eq(box.fields.levelMax:GetText(),'32');box.clear.scripts.OnClick();box.fields.levelMax:SetText('');box.apply.scripts.OnClick();finish()
    eq(#f.data,2);eq(f.craftOptions:GetText(),'Options');UnitLevel=unit;eq(#T.calls(),0)
end)

local function scan()
    F.start({{itemKey=T.key(61001),minPrice=1000,totalQuantity=100},{itemKey=T.key(61002),minPrice=1000,totalQuantity=100},
        {itemKey=T.key(201),minPrice=100,totalQuantity=100}},'summary')
    for _=1,3000 do A.BackgroundTick();if not A.tabPreload and not A.HistoryPending() then return end end
end
test('regular crafting preload uses saved ranges and first page access reuses the filtered cache',function()
    reset();recipe(1,32,150);recipe(2,50,300);set(0,32,0,150)
    A.OpenSuite('Scan');scan();check(not A.tabPreload);eq(#A.craftCache.rows,1)
    local cache=A.craftCache;view();eq(A.craftCache,cache);eq(cache.rows[1].recipe.id,1);eq(#T.calls(),1)
end)

test('Verify candidates honors crafting ranges and cancels obsolete work after a limit changes',function()
    reset();recipe(1,32,150);recipe(2,50,300);set(0,32,0,150);scan()
    A.RefreshCraftPrices()
    for _=1,1000 do
        if M.sequence and M.sequence.phase=='queries' then break end
        A.BackgroundTick();T.tick()
    end
    local s=M.sequence;check(s and s.craftCandidates);eq(s.candidates,1);eq(#s.entries,2)
    for _,key in ipairs(s.entries)do check(key.itemID~=61002)end
    local calls=#T.calls();set(40,60);T.tick();check(not M.sequence);eq(#T.calls(),calls)
end)
