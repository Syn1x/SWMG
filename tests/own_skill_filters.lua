local T=...
local A,M,P,F,test,eq,check=T.A,T.M,T.A.Profession,T.scan,T.test,T.eq,T.check
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.options.conservative=false
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    P.craftRun,P.importJob,P.metadata,P.status=nil,nil,nil,nil
    if A.suite then A.suite.craftRangeOpen=nil end
    if A.professionPanel then A.professionPanel.craftDEMode=nil;A.professionPanel.craftDEFiltersOpen=nil end
    A.BuiltinRecipes={}
    for _,r in ipairs({{201,100},{10940,1000},{10938,4000}})do
        T.setupItem(r[1],1,7,1);M:Remember(T.key(r[1]),'Material',r[2],200)
    end
    P:Changed()
end
local function skills(rows)
    GetProfessions=function()return unpack({1,2,3},1,#rows)end
    GetProfessionInfo=function(index)
        local r=rows[index];return r[1],nil,r[2],300,nil,nil,r[3]
    end
end
local function recipe(n,profession,skill,level,quality)
    local id=62000+n;quality=quality or 2;T.setupItem(id,quality,quality==2 and 4 or 7,10)
    F.item(id).requiredLevel=level or 20;F.item(id).maxStack=quality==2 and 1 or 20
    M:Remember(T.key(id),'Craft '..n,1000,100)
    A.BuiltinRecipes[profession]=A.BuiltinRecipes[profession] or {}
    table.insert(A.BuiltinRecipes[profession],{s=n,i=id,n='Craft '..n,c=1,q=quality,req=skill,r={{201,2}}})
end
local function set(page,on,level)
    check(P:SetRecipeFilters({levelMin=0,levelMax=level or 0,skillMin=0,skillMax=0,mySkills=on},page))
end
local function finish(page)
    for _=1,4000 do
        A.BackgroundTick()
        if page=='Crafting' and not A.craftCatalogueJob then return A.craftCache end
        if page~='Crafting' and not P.craftDEJob then return P.craftDECache end
    end
    error('Own-skill filtered work did not finish')
end
local function view(page)
    if page=='Crafting' then A.OpenSuite('Crafting')else A.OpenProfessions('Craft -> DE')end
    return finish(page)
end
local function refresh(page)
    if page=='Crafting' then A.RefreshSuite()else A.RefreshProfessions()end
    return finish(page)
end
local function editor(page)
    view(page)
    if page=='Crafting' then A.ToggleCraftingRanges();return A.suite.craftRangeEditor end
    P:ToggleCraftDEFilters(A.professionPanel);return A.professionPanel.craftDEFilters
end

test('my skills filters each profession independently before top 25 on both crafting pages',function()
    for _,page in ipairs({'Crafting','Craft -> DE'})do
        reset();skills({{'Tailoring',100,197},{'Blacksmithing',150,164}})
        for i=1,30 do recipe(i,'Tailoring',101)end
        recipe(31,'Tailoring',100);recipe(32,'Blacksmithing',150);recipe(33,'Blacksmithing',151)
        recipe(34,'Leatherworking',1);recipe(35,'Tailoring',nil);recipe(36,'Tailoring',50,33)
        set(page,true,32);local cache=view(page);eq(#cache.rows,2)
        local found={};for _,row in ipairs(cache.rows)do found[row.recipe.id]=true end
        check(found[31] and found[32]);eq(cache.summary.requirementsMissing,1)
        eq(cache.summary.rangeFiltered,33);eq(#T.calls(),0)
    end
end)

test('my skills includes non-gear crafts and composes with profession search and access',function()
    reset();skills({{'Alchemy',150,171},{'Cooking',75,185}})
    recipe(1,'Alchemy',150,20,1);recipe(2,'Alchemy',151,20,1);recipe(3,'Cooking',75,20,1)
    set('Crafting',true);eq(#view('Crafting').rows,2)
    local filters=A.FeatureState().filters;filters.craftProfession='Alchemy';eq(#refresh('Crafting').rows,1)
    filters.crafting='Craft 3';eq(#refresh('Crafting').rows,0)
    filters.crafting='';filters.craftAccess='This character';eq(#refresh('Crafting').rows,0)
    eq(#T.calls(),0)
end)

test('my skills uses live legacy ranks and retains the character snapshot when APIs become unavailable',function()
    reset();local rows={{'Professions',true,300},{'Tailoring',false,100},{'Blacksmithing',false,0}}
    GetNumSkillLines=function()return #rows end
    GetSkillLineInfo=function(index)local r=rows[index];return r[1],r[2],nil,r[3]end
    A.FeatureState().professionInfo={Blacksmithing={rank=300},Tailoring={rank=300}}
    T.event('SKILL_LINES_CHANGED')
    recipe(1,'Tailoring',100);recipe(2,'Tailoring',101);recipe(3,'Blacksmithing',1)
    set('Craft -> DE',true);eq(#view('Craft -> DE').rows,1);eq(P.craftDECache.rows[1].recipe.id,1)
    local ranks=P:RecipeSkillRanks();eq(ranks.names.Tailoring,100);eq(ranks.names.Professions,nil);eq(ranks.names.Blacksmithing,nil)
    GetNumSkillLines,GetSkillLineInfo=nil,nil;T.event('SKILL_LINES_CHANGED')
    local cache=refresh('Craft -> DE');eq(#cache.rows,1);eq(cache.rows[1].recipe.id,1)
    eq(P:RecipeSkillRanks().names.Tailoring,100);check(not P:RecipeSkillRanks().names.Blacksmithing)
    eq(#T.calls(),0)
end)

test('my skills follows gain loss and unlearning without publishing an obsolete filtered job',function()
    for _,page in ipairs({'Crafting','Craft -> DE'})do
        reset();local ranks={{'Tailoring',100,197}};skills(ranks)
        for i=1,100 do recipe(i,'Tailoring',i%2==0 and 100 or 150)end
        set(page,true);eq(#view(page).rows,page=='Crafting' and 50 or 25)
        ranks[1][2]=150;T.event('SKILL_LINES_CHANGED')
        if page=='Crafting' then A.CraftingRows('',true)else P:CraftDERows('')end
        local old=page=='Crafting' and A.craftCatalogueJob or P.craftDEJob;check(old)
        ranks[1][2]=99;T.event('SKILL_LINES_CHANGED');eq(#refresh(page).rows,0)
        ranks[1][2]=100;T.event('SKILL_LINES_CHANGED');local cache=refresh(page);eq(#cache.rows,page=='Crafting' and 50 or 25)
        for _,r in ipairs(cache.rows)do eq(r.recipe.id%2,0)end
        ranks[1][2]=0;T.event('SKILL_LINES_CHANGED');eq(#refresh(page).rows,0);eq(#T.calls(),0)
    end
end)

test('my skill snapshots are reused across recipes and refreshed for character or market changes',function()
    reset();local calls=0;GetProfessions=function()calls=calls+1;return 1 end
    GetProfessionInfo=function()return 'Tailoring',nil,100,300,nil,nil,197 end
    recipe(1,'Tailoring',100);P:RecipeFilters('Crafting');eq(calls,0)
    set('Crafting',true);local ranges=P:RecipeFilters('Crafting');local snapshot=ranges.skills
    local entry={recipe={itemID=62001,key=T.key(62001),profession='Tailoring'},catalogue={req=100}}
    for _=1,2000 do check(P:RecipeMatchesRange(entry,P:RecipeFilters('Crafting')))end
    eq(calls,1);entry.recipe.profession='Localized name';entry.recipe.professionID=197
    check(P:RecipeMatchesRange(entry,ranges))
    local scope=M.scope;M.scope=scope..'/changed';check(P:RecipeSkillRanks()~=snapshot);eq(calls,2);M.scope=scope
    T.reset();check(P:RecipeSkillRanks()~=snapshot);eq(calls,3)
end)

test('both skill shortcuts stage changes Apply per page and restore manual mode or clear',function()
    reset();skills({{'Tailoring',100,197}});recipe(1,'Tailoring',100);recipe(2,'Tailoring',101)
    for _,page in ipairs({'Crafting','Craft -> DE'})do
        local box=editor(page);eq(box.mySkill:GetText(),'Use my profession skill')
        box.mySkill.scripts.OnClick();check(box.mySkills);eq(box.fields.skillMax:GetText(),'Auto')
        eq(box.fields.skillMax.enabled,false);eq(box.fields.skillMin.enabled,false)
        check(not P:RecipeFilters(page).mySkills);box.cancel.scripts.OnClick()
        box=editor(page);check(not box.mySkills);box.mySkill.scripts.OnClick();box.apply.scripts.OnClick()
        local cache=finish(page);eq(#cache.rows,1);check(P:RecipeFilters(page).mySkills)
        local saved=A.FeatureState().filters[page=='Crafting' and 'craftRange' or 'craftDERange']
        eq(saved.skills,nil);eq(saved.skillMax,0);eq(saved.mySkills,true)
        box=editor(page);check(box.mySkills);box.mySkill.scripts.OnClick();eq(box.fields.skillMax.enabled,true)
        box.fields.skillMax:SetText('101');box.apply.scripts.OnClick();eq(#finish(page).rows,2);check(not P:RecipeFilters(page).mySkills)
        box=editor(page);box.mySkill.scripts.OnClick();box.clear.scripts.OnClick()
        check(not box.mySkills);eq(box.fields.skillMax:GetText(),'0');box.apply.scripts.OnClick();finish(page)
        set(page,true)
    end
    check(P:RecipeFilters('Crafting').mySkills);check(P:CraftDEFilters().mySkills);eq(#T.calls(),0)
end)

test('unavailable or empty profession APIs leave the skill shortcut unset and explain recovery',function()
    reset();recipe(1,'Tailoring',100)
    for _,page in ipairs({'Crafting','Craft -> DE'})do
        local box=editor(page);box.mySkill.scripts.OnClick();check(not box.mySkills)
        check(box.error:GetText():find('Open your profession or Skills panel',1,true));check(not P:RecipeFilters(page).mySkills)
        skills({});box.mySkill.scripts.OnClick();check(not box.mySkills)
        box.cancel.scripts.OnClick();GetProfessions,GetProfessionInfo=nil,nil
    end
    eq(#T.calls(),0)
end)

test('skill shortcuts and Apply respect pending transaction guards',function()
    reset();skills({{'Tailoring',100,197}});recipe(1,'Tailoring',100)
    for _,page in ipairs({'Crafting','Craft -> DE'})do
        local box=editor(page);M.pending={};box.mySkill.scripts.OnClick();check(not box.mySkills)
        box.apply.scripts.OnClick();check(not P:RecipeFilters(page).mySkills);check(box.error:GetText():find('transaction',1,true))
        M.pending=nil;box.cancel.scripts.OnClick()
    end
    eq(#T.calls(),0)
end)

local function scan()
    F.start({{itemKey=T.key(62001),minPrice=1000,totalQuantity=100},{itemKey=T.key(62002),minPrice=1000,totalQuantity=100},
        {itemKey=T.key(201),minPrice=100,totalQuantity=100},{itemKey=T.key(10940),minPrice=1000,totalQuantity=100},
        {itemKey=T.key(10938),minPrice=4000,totalQuantity=100}},'summary')
    for _=1,4000 do A.BackgroundTick();if not A.tabPreload and not A.HistoryPending() then return end end
    error('Own-skill preload did not finish')
end
test('preloaded crafting and on-demand craft DE respect per-profession caps without extra queries',function()
    reset();skills({{'Tailoring',100,197}});recipe(1,'Tailoring',100);recipe(2,'Tailoring',150)
    set('Crafting',true);set('Craft -> DE',true);A.OpenSuite('Scan');scan()
    local craft=A.craftCache;check(craft);check(not P.craftDECache)
    local de=view('Craft -> DE');eq(#craft.rows,1);eq(#de.rows,1)
    eq(view('Crafting'),craft);eq(view('Craft -> DE'),de);eq(#T.calls(),1)
end)

test('candidate verification honors my skills and stops when a rank changes',function()
    reset();local ranks={{'Alchemy',100,171}};skills(ranks);recipe(1,'Alchemy',100,20,1);recipe(2,'Alchemy',150,20,1)
    set('Crafting',true);A.OpenSuite('Scan');scan();A.RefreshCraftPrices()
    for _=1,1000 do if M.sequence and M.sequence.phase=='queries' then break end;A.BackgroundTick();T.tick()end
    local s=M.sequence;check(s and s.craftCandidates,'Candidate sequence absent: '..tostring(M.status));eq(s.candidates,1);eq(#s.entries,2)
    for _,key in ipairs(s.entries)do check(key.itemID~=62002)end
    local calls=#T.calls();ranks[1][2]=99;T.event('SKILL_LINES_CHANGED');T.tick();check(not M.sequence);eq(#T.calls(),calls)
end)
GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
