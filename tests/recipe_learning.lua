local T=...
local A,M,P,test,eq,check=T.A,T.M,T.A.Profession,T.test,T.eq,T.check
local function setup()
    T.reset();A.ahOpen=false;P.nextReminder=time()+1000
    GetNumTradeSkills,GetTradeSkillInfo,GetTradeSkillItemLink,GetNumSkillLines=nil,nil,nil,nil
    GetTradeSkillLine,GetProfessions,GetProfessionInfo,IsTradeSkillLinked,IsTradeSkillGuild=nil,nil,nil,nil,nil
    C_TradeSkillUI={GetBaseProfessionInfo=function()return {professionName='Cooking',professionID=185}end,
        GetAllRecipeIDs=function()error('Learning must not scan a whole profession')end,
        GetFilteredRecipeIDs=function()error('Learning must not scan a whole profession')end}
    A.BuiltinRecipes={Alchemy={{s=11,i=101,n='Potion',c=1,q=1,r={{201,2}}},{s=12,i=102,n='Second potion',c=1,q=1,r={{201,2}}}},
        Cooking={{s=13,i=103,n='Food',c=1,q=1,r={{201,3}}}}}
    for _,id in ipairs({101,102,103,104,201})do T.setupItem(id,1,7,10)end
    local s=P:State();s.filters.craftAccess='This character';s.filters.craftProfitOnly=false
    return s
end
local function tick(n)
    for _=1,n or 1 do T.advance(.25);P:Tick()end
end
local function native()
    C_TradeSkillUI.GetProfessionInfoByRecipeID=function()return {professionName='Alchemy',professionID=171}end
    C_TradeSkillUI.GetRecipeInfo=function(id)return {name='Native '..id,learned=true}end
    C_TradeSkillUI.GetRecipeSchematic=function()return {outputItemID=104,quantityMin=2,quantityMax=2,
        reagentSlotSchematics={{quantityRequired=3,reagents={{itemID=201}}}}}end
end

test('trainer learning while closed reads only the new recipe with its exact profession identity',function()
    local s=setup();native();T.event('NEW_RECIPE_LEARNED',99);check(not s.recipes['99']);tick()
    local r=s.recipes['99'];check(r and r.ownerVerified);eq(r.profession,'Alchemy');eq(r.professionID,171)
    eq(r.itemID,104);eq(r.output,2);eq(r.reagents[1].quantity,3);check(not P.learnedRecipeJob)
    check(not P.recipeWindowOpen and not P.importJob and not P.catalogue);eq(#T.calls(),0)
end)

test('new recipe learning uses its parent profession without adopting the last open profession',function()
    local s=setup();native()
    C_TradeSkillUI.GetProfessionInfoByRecipeID=function()return {professionName='',professionID=2485,
        parentProfessionName='Alchemy',parentProfessionID=171}end
    T.event('NEW_RECIPE_LEARNED',99);tick()
    local r=s.recipes['99'];check(r and r.ownerVerified);eq(r.profession,'Alchemy');eq(r.professionID,171)
    check(not P.learnedRecipeJob and not P.importJob);eq(#T.calls(),0)
end)

test('recipe-book learning while closed promotes the exact bundled recipe and preserves saved profit data',function()
    local s=setup();M:Remember(T.key(101),'Potion',1000,20);M:Remember(T.key(201),'Herb',100,50)
    A.options.conservative=false;T.bag(nil);T.event('NEW_RECIPE_LEARNED',11);tick(3)
    local r=s.recipes['11'];check(r and r.ownerVerified);eq(r.profession,'Alchemy');check(not s.recipes['12'])
    local quote=A.CraftQuote(r);eq(quote.cost,200);eq(quote.profit,750)
    A.OpenSuite('Crafting');for _=1,2000 do A.BackgroundTick();if not A.craftCatalogueJob then break end end;A.RefreshSuite()
    eq(#A.suite.data,1);eq(A.suite.data[1].recipe.id,11);check(A.suite.data[1].craftAccess.currentRecipe)
    check(not P.learnedRecipeJob);eq(#T.calls(),0)
end)

test('learning reuses the current character imported recipe data and preserves its favorite and source',function()
    local s=setup();A.BuiltinRecipes=nil
    local r={id=99,name='Previously catalogued',itemID=104,key=T.key(104),profession='Alchemy',output=1,
        ownerVerified=false,favorite=true,source='Trainer',reagents={{id=201,quantity=2}}}
    s.recipeBook['99']=r;T.event('NEW_RECIPE_LEARNED',99);tick()
    check(s.recipes['99'].ownerVerified);check(s.recipeBook['99'].favorite);eq(s.recipes['99'].source,'Trainer')
    check(not r.ownerVerified);check(not P.learnedRecipeJob);eq(#T.calls(),0)
end)

test('trainer event bursts coalesce duplicates and update several professions without importing others',function()
    local s=setup();for _=1,10 do T.event('NEW_RECIPE_LEARNED',11);T.event('NEW_RECIPE_LEARNED',13)end
    eq(#P.learnedRecipeJob.rows,2);tick(5);check(s.recipes['11'].ownerVerified and s.recipes['13'].ownerVerified)
    eq(s.recipes['13'].profession,'Cooking');check(not s.recipes['12']);check(not P.learnedRecipeJob);eq(#T.calls(),0)
end)

test('a missing recipe does not block other newly learned recipes and the retry stops when data stays absent',function()
    local s=setup();local probes=0
    C_TradeSkillUI.GetProfessionInfoByRecipeID=function()probes=probes+1 end
    T.event('NEW_RECIPE_LEARNED',99);T.event('NEW_RECIPE_LEARNED',11);tick(4);check(s.recipes['11'].ownerVerified)
    check(not s.recipes['99']);tick(65);check(not P.learnedRecipeJob)
    local final=probes;tick(100);eq(probes,final);check(A.craftingStatus:find('missing recipe details',1,true));eq(#T.calls(),0)
end)

test('new-recipe metadata arriving late is imported automatically without opening its profession',function()
    local s=setup();A.BuiltinRecipes=nil;T.event('NEW_RECIPE_LEARNED',99);tick(3);check(not s.recipes['99'])
    native();tick(3);check(s.recipes['99'].ownerVerified);check(not P.learnedRecipeJob);eq(#T.calls(),0)
end)

test('packed catalogue lookup is bounded and only decodes the exact newly learned recipe',function()
    local s=setup();local list={}
    for id=1,2000 do list[id]=table.concat({id,101,'Potion '..id,'1','1','','','','',201,2,'Herb'},'\t')end
    A.BuiltinRecipes={Alchemy=list};local decode=P.DecodeDERecipe;local decoded=0
    P.DecodeDERecipe=function(self,raw)decoded=decoded+1;return decode(self,raw)end
    T.event('NEW_RECIPE_LEARNED',2000);tick();check(not s.recipes['2000']);check(P.learnedRecipeJob);eq(decoded,0)
    tick(40);P.DecodeDERecipe=decode;eq(decoded,1);check(s.recipes['2000'].ownerVerified);check(not P.learnedRecipeJob);eq(#T.calls(),0)
end)

test('closing a profession before its import finishes retains the new-recipe update',function()
    local s=setup();local ids={};for id=1,65 do ids[id]=id end
    C_TradeSkillUI.GetAllRecipeIDs=function()return ids end;native()
    C_TradeSkillUI.GetBaseProfessionInfo=function()return {professionName='Alchemy',professionID=171}end
    T.event('TRADE_SKILL_SHOW');tick();check(P.importJob);check(not s.recipes['65'])
    T.event('NEW_RECIPE_LEARNED',65);T.event('TRADE_SKILL_CLOSE');tick(3)
    check(s.recipes['65'].ownerVerified);check(not P.importJob and not P.learnedRecipeJob);eq(#T.calls(),0)
end)

test('a large learning burst shares its catalogue lookup and retains only requested matches',function()
    local s=setup();local list={}
    for id=1,2000 do list[id]={s=id,i=101,n='Recipe '..id,c=1,q=1,r={{201,2}}}end
    A.BuiltinRecipes={Alchemy=list}
    for id=1900,1947 do T.event('NEW_RECIPE_LEARNED',id)end
    local job=P.learnedRecipeJob
    for _=1,140 do T.advance(.1);P:Tick();if not P.learnedRecipeJob then break end end
    check(not P.learnedRecipeJob);local n=0;for _ in pairs(s.recipes)do n=n+1 end;eq(n,48)
    n=0;for _ in pairs(job.matches)do n=n+1 end;eq(n,48);check(not s.recipes['1899']);eq(#T.calls(),0)
end)

test('a recipe learned after the lookup passed its ID is still discovered',function()
    local s=setup();local list={}
    for id=1,500 do list[id]={s=id,i=101,n='Recipe '..id,c=1,q=1,r={{201,2}}}end
    A.BuiltinRecipes={Alchemy=list};T.event('NEW_RECIPE_LEARNED',500);tick()
    T.event('NEW_RECIPE_LEARNED',1);tick(15);check(s.recipes['1'].ownerVerified and s.recipes['500'].ownerVerified)
    check(not P.learnedRecipeJob);eq(#T.calls(),0)
end)

test('learning never promotes a base or neighboring recipe solely from the learned event payload',function()
    local s=setup();T.event('NEW_RECIPE_LEARNED',11,2,12);tick(3)
    check(s.recipes['11'].ownerVerified);check(not s.recipes['12']);eq(#T.calls(),0)
end)

test('ordinary catalogue events and invalid learned IDs do not change ownership',function()
    local s=setup();for _,id in ipairs({0,-1,1.5,'11',10000001})do T.event('NEW_RECIPE_LEARNED',id)end
    T.event('TRADE_SKILL_LIST_UPDATE');T.event('TRADE_SKILL_UPDATE');tick(4)
    check(not next(s.recipes));check(not P.learnedRecipeJob);eq(#T.calls(),0)
end)

test('a personal learned event can use bundled data without reading a linked profession schematic',function()
    local s=setup();native();C_TradeSkillUI.IsTradeSkillLinked=function()return true end
    C_TradeSkillUI.GetRecipeSchematic=function()error('Must not read foreign ingredients')end
    T.event('NEW_RECIPE_LEARNED',11);tick(3);eq(s.recipes['11'].itemID,101);eq(s.recipes['11'].reagents[1].quantity,2)
    check(s.recipes['11'].ownerVerified);eq(#T.calls(),0)
end)

test('targeted service recipes enter the known service book without becoming saleable item recipes',function()
    local s=setup();native();C_TradeSkillUI.GetRecipeSchematic=function()return {reagentSlotSchematics={{quantityRequired=2,reagents={{itemID=201}}}}}end
    T.event('NEW_RECIPE_LEARNED',99);tick();check(not s.recipes['99']);check(s.recipeBook['99'].service and s.recipeBook['99'].ownerVerified)
    check(not P.learnedRecipeJob);eq(#T.calls(),0)
end)

test('targeted learned-recipe work cancels on a character scope change',function()
    local s=setup();T.event('NEW_RECIPE_LEARNED',11);local scope=M.scope;M.scope=scope..'/Other'
    tick();M.scope=scope;check(not P.learnedRecipeJob);check(not next(s.recipes));eq(#T.calls(),0)
end)

test('the main update loop finishes closed-window learning and then stops polling',function()
    local s=setup();A.suite:Hide();A.professionHost:Hide();T.event('NEW_RECIPE_LEARNED',11)
    for _=1,25 do T.advance(.1);A.eventFrame.scripts.OnUpdate(A.eventFrame,.1)end
    check(s.recipes['11'].ownerVerified);check(not P.learnedRecipeJob and not P.metadata)
    local revision=A.recipeRevision;local pRevision=P.revision
    for _=1,100 do T.advance(.1);A.eventFrame.scripts.OnUpdate(A.eventFrame,.1)end
    eq(A.recipeRevision,revision);eq(P.revision,pRevision);check(not A.suite:IsShown());eq(#T.calls(),0)
end)

T.reset();C_TradeSkillUI=nil;GetTradeSkillLine=nil
