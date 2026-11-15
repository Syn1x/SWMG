local T=...
local A,M,P,F,test,eq,check=T.A,T.M,T.A.Profession,T.scan,T.test,T.eq,T.check
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.options.conservative=false
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    P.craftRun,P.importJob,P.metadata,P.status=nil,nil,nil,nil
    if A.professionPanel then A.professionPanel.craftDEMode=nil;A.professionPanel.craftDEFiltersOpen=nil end
    A.BuiltinRecipes={Tailoring={}}
    for _,r in ipairs({{201,100},{10940,1000},{10938,4000}})do
        T.setupItem(r[1],1,7,1);M:Remember(T.key(r[1]),'Material',r[2],200)
    end
    P:Changed()
end
local function recipe(n,level,skill,cost)
    local id=60000+n;T.setupItem(id,2,4,10);F.item(id).requiredLevel=level;F.item(id).maxStack=1
    A.BuiltinRecipes.Tailoring[#A.BuiltinRecipes.Tailoring+1]={s=n,i=id,n='Robe '..n,c=1,q=2,req=skill,r={{201,cost or 2}}}
end
local function set(low,high,skillLow,skillHigh)
    check(P:SetCraftDEFilters({levelMin=low or 0,levelMax=high or 0,skillMin=skillLow or 0,skillMax=skillHigh or 0}))
end
local function finish()
    for _=1,3000 do A.BackgroundTick();if not P.craftDEJob then return P.craftDECache end end
    error('Filtered recipe work failed to settle')
end
local function view()
    A.OpenProfessions('Craft -> DE');finish();return A.professionPanel
end
local function update()A.RefreshProfessions();return finish()end

test('craft DE filters the full catalogue before ranking top 25 and skips excluded quote work',function()
    reset();for i=1,30 do recipe(i,50,300,1)end
    for i=31,33 do recipe(i,32,150,3)end
    view();eq(#P.craftDECache.rows,25)
    for _,row in ipairs(P.craftDECache.rows)do check(row.recipe.id<=30)end
    local quote=P.CraftDEQuote;local called=0
    P.CraftDEQuote=function(self,...)called=called+1;return quote(self,...)end
    set(0,32,0,150);local cache=update();P.CraftDEQuote=quote
    eq(#cache.rows,3);eq(cache.summary.rangeFiltered,30);eq(called,3)
    for _,row in ipairs(cache.rows)do check(row.recipe.id>=31);eq(row.item.requiredLevel,32)end
    eq(#T.calls(),0)
end)

test('level and skill bounds are inclusive with unrestricted zeros and real required-level values',function()
    reset();recipe(1,0,0);recipe(2,20,75);recipe(3,32,150);recipe(4,33,151)
    set(20,32,75,150);view();eq(#P.craftDECache.rows,2)
    for _,r in ipairs(P.craftDECache.rows)do check(r.item.requiredLevel==20 or r.item.requiredLevel==32);eq(r.item.level,10)end
    set(0,32);eq(#update().rows,3)
    set(33,0);eq(#update().rows,1);eq(P.craftDECache.rows[1].recipe.id,4)
    set();eq(#update().rows,4)
end)

test('active skill limits exclude unknown recipe requirements instead of inventing a skill',function()
    reset();recipe(1,20,75);recipe(2,20,nil);recipe(3,20,150)
    set(0,0,1,100);view();eq(#P.craftDECache.rows,1)
    eq(P.craftDECache.summary.requirementsMissing,1);eq(P.craftDECache.summary.rangeFiltered,1)
    check(A.professionPanel.status:GetText():find('unknown requirements',1,true))
    set();eq(#update().rows,3);eq(P:CraftDESkill(P.craftDECache.rows[2].craftAccess),nil)
end)

test('missing required-level metadata is hidden and arriving client data updates the cached filter',function()
    reset();recipe(1,32,100);recipe(2,32,100);F.item(60002).unknownLevel=true
    set(0,32);view();eq(#P.craftDECache.rows,1);eq(P.craftDECache.summary.loading,1)
    local old=P.craftDECache;F.item(60002).unknownLevel=false
    T.event('ITEM_DATA_LOAD_RESULT',60002,true);update();check(P.craftDECache~=old);eq(#P.craftDECache.rows,2)
    eq(P.craftDECache.summary.requirementsMissing,0);eq(#T.calls(),0)
end)

test('invalid craft DE ranges leave the saved filter and completed results intact',function()
    reset();recipe(1,20,75);set(0,32,0,150);view()
    local saved=A.FeatureState().filters.craftDERange;local cache=P.craftDECache
    for _,values in ipairs({{levelMin=33,levelMax=32,skillMin=0,skillMax=0},
        {levelMin=0,levelMax=0,skillMin=151,skillMax=150},
        {levelMin=-1,levelMax=32,skillMin=0,skillMax=0},
        {levelMin=0,levelMax=32.5,skillMin=0,skillMax=0},
        {levelMin=0,levelMax=32,skillMin=0,skillMax=1001},
        {levelMin=0,skillMin=0,skillMax=0}})do
        check(not P:SetCraftDEFilters(values));eq(A.FeatureState().filters.craftDERange,saved);eq(P.craftDECache,cache)
    end
    M.pending={};check(not P:SetCraftDEFilters({levelMin=0,levelMax=0,skillMin=0,skillMax=0}));M.pending=nil
end)

test('range changes cannot display an old unfiltered top 25 or publish obsolete background work',function()
    reset();for i=1,400 do recipe(i,i%2==0 and 32 or 50,100)end
    view();local original=P.craftDECache
    set(0,32);local rows,_,pending=P:CraftDERows('');check(pending);eq(#rows,0)
    local job=P.craftDEJob;A.CraftDEWork(A.WorkBudget(1,1),true);check(P.craftDEJob==job)
    set(40,60);rows,_,pending=P:CraftDERows('');eq(#rows,0);check(pending);check(P.craftDEJob~=job)
    finish();check(P.craftDECache~=original)
    for _,r in ipairs(P.craftDECache.rows)do eq(r.item.requiredLevel,50)end
    eq(#T.calls(),0)
end)

test('Craft DE range panel applies my level saves filters and keeps edits during background redraws',function()
    reset();recipe(1,32,150);recipe(2,50,300)
    local old=UnitLevel;UnitLevel=function(unit)eq(unit,'player');return 32 end
    local v=view();v.levelFilters.scripts.OnClick();local box=v.craftDEFilters
    check(box:IsShown());check(not v.detailScroll:IsShown())
    box.myLevel.scripts.OnClick();eq(box.fields.levelMin:GetText(),'0');eq(box.fields.levelMax:GetText(),'32')
    box.fields.skillMax:SetText('150');A.RefreshProfessions();eq(box.fields.skillMax:GetText(),'150')
    box.apply.scripts.OnClick();finish();check(not box:IsShown());check(v.detailScroll:IsShown());eq(#v.data,1)
    eq(v.levelFilters:GetText(),'Level / skill *');eq(P:CraftDEFilters().levelMax,32)
    A.OpenProfessions('Recipes');check(not v.levelFilters:IsShown());A.OpenProfessions('Craft -> DE');finish();eq(#v.data,1)
    v.levelFilters.scripts.OnClick();eq(box.fields.skillMax:GetText(),'150')
    box.fields.levelMax:SetText('abc');box.apply.scripts.OnClick();check(box:IsShown());check(box.error:GetText()~='');eq(P:CraftDEFilters().levelMax,32)
    box.cancel.scripts.OnClick();check(not box:IsShown())
    v.levelFilters.scripts.OnClick();box.clear.scripts.OnClick();box.fields.levelMax:SetText('');box.apply.scripts.OnClick();finish();eq(#v.data,2)
    eq(v.levelFilters:GetText(),'Level / skill');eq(#T.calls(),0);UnitLevel=old
end)

test('hidden Craft DE preloading respects persisted limits and search without requiring open controls',function()
    reset();recipe(1,32,100);recipe(2,50,200);set(0,32,0,150)
    local source={T.setupItem(10940,1,7,1),T.setupItem(10938,1,7,1),T.setupItem(201,1,7,1)}
    for _,r in ipairs(source)do r.minPrice=100;r.totalQuantity=100 end
    F.start(source,'summary')
    A.OpenSuite('Scan')
    for _=1,4000 do A.BackgroundTick();if not A.tabPreload then break end end
    check(not A.tabPreload);check(P.craftDECache);eq(#P.craftDECache.rows,1);eq(P.craftDECache.rows[1].recipe.id,1)
    local cached=P.craftDECache;view();eq(P.craftDECache,cached);eq(#T.calls(),1)
end)
