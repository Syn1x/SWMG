local T=...
local A,M,P,F=T.A,T.M,T.A.Profession,T.scan
local test,eq,check=T.test,T.eq,T.check
local function copy(t)
    if type(t)~='table' then return t end
    local c={};for k,v in pairs(t) do c[k]=copy(v) end;return c
end
local function setup()
    T.reset();T.bag(nil);M:Init();A.InitFeatures();A.CloseActionMenu()
    M.history={};A.db.history={[M.scope]=M.history};A.ahOpen=false;A.BuiltinRecipes={};A.options.conservative=false
    P.importJob,P.metadata,P.catalogue,P.recipeSync,P.recipeWindowOpen=nil,nil,nil,nil,nil
    GetProfessions=function()return nil end;GetProfessionInfo=function()return nil end
    GetNumSkillLines,GetSkillLineInfo,GetNumTradeSkills,GetTradeSkillInfo,GetTradeSkillItemLink=nil,nil,nil,nil,nil
    GetTradeSkillLine=function()return 'UNKNOWN',0,0 end
    IsTradeSkillLinked,IsTradeSkillGuild=nil,nil
    C_TradeSkillUI={
        GetBaseProfessionInfo=function()return {professionName='Alchemy',professionID=171,skillLevel=278,maxSkillLevel=300}end,
        GetAllRecipeIDs=function()return {11,12}end,
        GetRecipeInfo=function(id)return {name='Saved potion '..id,learned=true}end,
        GetRecipeSchematic=function(id)return {outputItemID=id==11 and 101 or 102,quantityMin=1,quantityMax=1,
            reagentSlotSchematics={{quantityRequired=2,reagents={{itemID=201}}}}}end,
    }
    for _,id in ipairs({101,102,201})do T.setupItem(id,1,7,10);F.item(id).maxStack=20 end
    M:Remember(T.key(101),'Potion',1000,50);M:Remember(T.key(102),'Potion 2',50,50);M:Remember(T.key(201),'Herb',100,50)
    eq(A.ImportRecipes(),2)
    local s=P:State();s.filters.craftAccess='This character';s.filters.craftProfession='Alchemy';s.filters.craftProfitOnly=false
    -- SavedVariables reconstructs aliases as independent tables on reload.
    A.db.features[M.scope]=copy(s);A.features=nil;P.importJob,P.metadata,P.catalogue=nil,nil,nil
    return A.FeatureState()
end
local function closed()
    C_TradeSkillUI={GetBaseProfessionInfo=function()return nil end,GetAllProfessionTradeSkillLines=function()return {}end,
        GetProfessionInfoBySkillLineID=function()return nil end}
    P.recipeWindowOpen=nil
end
local function view()
    if not A.ahOpen then check(A.SetSuiteDetached(true)) end
    A.OpenSuite('Crafting')
    for _=1,5000 do
        A.BackgroundTick();A.RefreshSuite()
        if not A.craftCatalogueJob and not A.suite.craftPreparing then break end
    end
    check(not A.craftCatalogueJob and not A.suite.craftPreparing);return A.suite
end

test('imported character recipes survive reload login with empty profession APIs and a closed book',function()
    local s=setup();closed();T.event('PLAYER_LOGIN')
    check(s.recipes['11'].ownerVerified);check(s.recipeBook['11'].ownerVerified)
    eq(#view().data,2);eq(A.suite.craftAccess:GetText(),'This character');eq(#T.calls(),0)
    check(not P.importJob and not P.recipeSync);eq(P:RecipeSkillRanks(true).names.Alchemy,278)
end)
test('empty and partially loaded profession sources never revoke persisted learned recipes',function()
    for _,mode in ipairs({'nil','throws','index loading','skill lines','modern loading'})do
        local s=setup();closed()
        if mode=='throws' then GetProfessions=function()error('Not ready')end
        elseif mode=='index loading' then GetProfessions=function()return 1 end
        elseif mode=='skill lines' then GetNumSkillLines=function()return 2 end;GetSkillLineInfo=function(i)if i==1 then return 'Swords',false,false,100 end end
        elseif mode=='modern loading' then C_TradeSkillUI.GetAllProfessionTradeSkillLines=function()return {171,333}end end
        T.event('SKILL_LINES_CHANGED');check(s.recipes['11'].ownerVerified,mode);eq(#view().data,2,mode)
    end
end)
test('opening another profession does not hide or unlearn previously imported Alchemy',function()
    local s=setup();closed()
    C_TradeSkillUI.GetBaseProfessionInfo=function()return {professionName='Enchanting',professionID=333,skillLevel=150}end
    T.event('SKILL_LINES_CHANGED');check(s.recipes['11'].ownerVerified);eq(#view().data,2)
    local skills=P:RecipeSkillRanks(true);eq(skills.names.Alchemy,278);eq(skills.names.Enchanting,150)
end)
test('new live profession ranks override saved ranks while missing sources retain the last imported rank',function()
    setup();closed();eq(P:RecipeSkillRanks(true).names.Alchemy,278)
    C_TradeSkillUI.GetAllProfessionTradeSkillLines=function()return {171}end
    C_TradeSkillUI.GetProfessionInfoBySkillLineID=function()return {professionName='Alchemy',professionID=171,skillLevel=280}end
    T.event('SKILL_LINES_CHANGED');eq(P:RecipeSkillRanks(true).names.Alchemy,280)
end)
test('explicitly unlearned profession invalidates both saved recipe copies and service recipes',function()
    local s=setup();closed()
    s.recipeBook.service={id='service',profession='Alchemy',professionID=171,ownerVerified=true,learned=true,service=true}
    C_TradeSkillUI.GetAllProfessionTradeSkillLines=function()return {171}end
    C_TradeSkillUI.GetProfessionInfoBySkillLineID=function()return {professionName='Alchemy',professionID=171,skillLevel=0}end
    T.event('SKILL_LINES_CHANGED');check(not s.recipes['11'].ownerVerified);check(not s.recipeBook['11'].ownerVerified)
    check(not s.recipeBook.service.ownerVerified);check(not s.recipeBook['11'].learned);eq(#view().data,0)
    check(not P:RecipeSkillRanks(true).names.Alchemy)
    closed();T.event('SKILL_LINES_CHANGED');check(not s.recipes['11'].ownerVerified);eq(#view().data,0)
end)
test('saved profession fallback stays within the current character scope',function()
    setup();closed();local scope=M.scope
    M.scope=scope..'-alt';A.features=nil;A.InitFeatures();P:State()
    A.FeatureState().filters.craftAccess='This character'
    check(not P:KnownRecipe(11));check(not P:RecipeSkillRanks(true).names.Alchemy);eq(#view().data,0)
    M.scope=scope;A.features=nil;A.InitFeatures();check(P:KnownRecipe(11));eq(P:RecipeSkillRanks(true).names.Alchemy,278)
end)
test('foreign and changing modern data cannot override saved ownership or skill ranks',function()
    local s=setup();closed()
    C_TradeSkillUI.GetAllProfessionTradeSkillLines=function()return {171}end
    C_TradeSkillUI.GetProfessionInfoBySkillLineID=function()return {professionName='Alchemy',professionID=171,skillLevel=0}end
    C_TradeSkillUI.IsDataSourceChanging=function()return true end
    T.event('SKILL_LINES_CHANGED');check(s.recipes['11'].ownerVerified);eq(#view().data,2)
    C_TradeSkillUI.IsDataSourceChanging=nil;C_TradeSkillUI.IsTradeSkillLinked=function()return true end
    T.event('SKILL_LINES_CHANGED');check(s.recipes['11'].ownerVerified);eq(P:RecipeSkillRanks(true).names.Alchemy,278)
end)

test('an explicitly unlearned recipe cannot return from the separately saved recipe book',function()
    local s=setup()
    C_TradeSkillUI.GetRecipeInfo=function(id)return {name='Saved potion '..id,learned=id~=11}end
    eq(A.ImportRecipes(),1);check(not s.recipes['11'].ownerVerified);check(not s.recipeBook['11'].ownerVerified)
    P.catalogue,P.metadata=nil,nil;closed();T.event('SKILL_LINES_CHANGED')
    eq(#view().data,1);eq(A.suite.data[1].recipe.id,12);check(not P:KnownRecipe(11));eq(#T.calls(),0)
end)
