local T=...
local A,M,P,F,test,eq,check=T.A,T.M,T.A.Profession,T.scan,T.test,T.eq,T.check
local function reset()
    A.CloseActionMenu();T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history}
    P.importJob,P.metadata,P.catalogue,P.craftRun,P.status=nil,nil,nil,nil,nil
    GetProfessions=function()return nil end;GetProfessionInfo=function()return nil end
    GetNumSkillLines,GetSkillLineInfo,GetNumTradeSkills,GetTradeSkillInfo,GetTradeSkillItemLink=nil,nil,nil,nil,nil
    GetTradeSkillLine=function()return 'UNKNOWN',0,0 end
    IsTradeSkillLinked,IsTradeSkillGuild=nil,nil
    A.options.conservative=false;A.Mailbox.job=nil
    for _,id in ipairs({101,102,201})do T.setupItem(id,1,7,10);F.item(id).maxStack=20 end
    M:Remember(T.key(101),'Known profitable potion',1000,50);M:Remember(T.key(102),'Known losing potion',50,50);M:Remember(T.key(201),'Herb',100,50)
    C_TradeSkillUI={
        GetBaseProfessionInfo=function()return {professionName='Alchemy',professionID=171,skillLevel=225,maxSkillLevel=300}end,
        GetFilteredRecipeIDs=function()return {11,12,13}end,
        GetRecipeInfo=function(id)return {name='Potion '..id,learned=id~=13}end,
        GetRecipeSchematic=function(id)return {outputItemID=id==12 and 102 or 101,quantityMin=1,quantityMax=1,
            reagentSlotSchematics={{quantityRequired=2,reagents={{itemID=201}}}}}end,
    }
    local state=P:State();state.filters.craftAccess='This character';state.filters.craftProfession='Alchemy'
    state.filters.craftProfitOnly=true
    return state
end
local function view()
    A.OpenSuite('Crafting')
    for _=1,5000 do A.BackgroundTick();if not A.craftCatalogueJob then break end end
    A.RefreshSuite();check(not A.craftCatalogueJob);return A.suite
end
local function skillLines(rank)
    C_TradeSkillUI.GetAllProfessionTradeSkillLines=function()return {171,185}end
    C_TradeSkillUI.GetProfessionInfoBySkillLineID=function(id)return {professionName=id==171 and 'Alchemy' or 'Cooking',
        professionID=id,skillLevel=id==171 and rank or 0,maxSkillLevel=300}end
end

test('Forever imports remain under Alchemy when the legacy profession name is UNKNOWN',function()
    local s=reset();eq(A.ImportRecipes(),2);eq(s.recipes['11'].profession,'Alchemy');eq(s.recipes['11'].professionID,171)
    local f=view();eq(#f.data,1);eq(f.data[1].recipe.id,11);eq(f.data[1].profit,750)
    check(f.data[1].craftAccess.currentRecipe==s.recipes['11']);check(not s.recipes['13'])
    check(A.craftingStatus:find('2 learned item recipes imported',1,true));eq(#T.calls(),0)
end)

test('parent profession identity imports Alchemy under its own filter and saves the correct skill',function()
    for _,child in ipairs({'','Classic Alchemy'})do
        local s=reset()
        C_TradeSkillUI.GetBaseProfessionInfo=function()return {professionName=child,professionID=2485,
            parentProfessionName='Alchemy',parentProfessionID=171,skillLevel=225,maxSkillLevel=300}end
        eq(A.ImportRecipes(),2);eq(s.recipes['11'].profession,'Alchemy');eq(s.recipes['11'].professionID,171)
        check(s.professionInfo.Alchemy);eq(s.professionInfo.Alchemy.rank,225);check(not s.professionInfo[''])
        eq(#view().data,1);eq(#T.calls(),0)
    end
end)

test('modern recipe data takes priority over stale legacy profession entries',function()
    local s=reset();local legacyReads=0
    GetNumTradeSkills=function()return 1 end
    GetTradeSkillInfo=function()legacyReads=legacyReads+1;return 'Linen Bandage','optimal' end
    GetTradeSkillItemLink=function()return 'item:1251' end
    eq(A.ImportRecipes(),2);eq(legacyReads,0);check(s.recipes['11'] and s.recipes['12'])
    check(not s.recipes['item:1251']);eq(#view().data,1);eq(#T.calls(),0)
end)

test('an unrelated imported profession cannot hide the selected profession import prompt',function()
    local s=reset()
    C_TradeSkillUI.GetBaseProfessionInfo=function()return {professionName='First Aid',professionID=129,skillLevel=75}end
    eq(A.ImportRecipes(),2);local f=view();eq(#f.data,0)
    check(f.empty:GetText():find('No learned Alchemy recipes',1,true))
    check(f.empty:GetText():find('Open your Alchemy window',1,true));check(f.craftImport:IsShown())
    eq(f.craftStats.learned,0);eq(s.filters.craftAccess,'This character');eq(#T.calls(),0)
end)

test('profit-filtered crafting reports imported recipes separately from visible results',function()
    local s=reset();A.ImportRecipes();s.filters.craftMinimum=10000
    local f=view();eq(#f.data,0);eq(f.craftStats.recipes,2)
    check(f.craftSummary:GetText():find('0 shown / 2 recipes',1,true));check(not f.craftImport:IsShown())
    check(f.empty:GetText():find('below minimum profit',1,true));eq(#T.calls(),0)
end)

test('modern profession ranks preserve imported recipes when legacy profession slots are empty',function()
    local s=reset();GetTradeSkillLine=function()return 'Alchemy',225,300 end;skillLines(225)
    eq(A.ImportRecipes(),2);T.event('SKILL_LINES_CHANGED');check(s.recipes['11'].ownerVerified)
    local ranks=P:RecipeSkillRanks(true);eq(ranks.names.Alchemy,225);eq(ranks.ids[171],225);check(not ranks.names.Cooking)
    C_TradeSkillUI.GetBaseProfessionInfo=function()return nil end
    T.event('SKILL_LINES_CHANGED');check(s.recipes['11'].ownerVerified);eq(#view().data,1);eq(#T.calls(),0)
end)

test('the open own profession verifies learned recipes without legacy or skill-line enumeration',function()
    local s=reset();A.ImportRecipes();T.event('SKILL_LINES_CHANGED')
    check(s.recipes['11'].ownerVerified);eq(#view().data,1);eq(#T.calls(),0)
end)

test('recipe import falls back to visible IDs when the full-list API is empty unavailable or malformed',function()
    for _,kind in ipairs({'empty','nil','error','invalid'})do
        local s=reset();C_TradeSkillUI.GetAllRecipeIDs=function()
            if kind=='empty' then return {} elseif kind=='nil' then return nil elseif kind=='error' then error('Unavailable API')else return false end
        end
        eq(A.ImportRecipes(),2);check(s.recipes['11'].ownerVerified);eq(#view().data,1)
    end
    eq(#T.calls(),0)
end)

test('transient or foreign profession data cannot revoke learned recipes or import another character',function()
    local s=reset();A.ImportRecipes();local known=s.recipes['11']
    C_TradeSkillUI.GetBaseProfessionInfo=function()return nil end
    C_TradeSkillUI.IsDataSourceChanging=function()return true end
    T.event('SKILL_LINES_CHANGED');check(known.ownerVerified);eq(A.ImportRecipes(),0);eq(s.recipes['11'],known)
    C_TradeSkillUI.IsDataSourceChanging=nil;C_TradeSkillUI.IsTradeSkillLinked=function()return true end
    T.event('SKILL_LINES_CHANGED');check(known.ownerVerified);eq(A.ImportRecipes(),0);eq(s.recipes['11'],known)
    eq(#T.calls(),0)
end)

test('explicitly unlearned modern professions still invalidate stale recipe ownership',function()
    local s=reset();A.ImportRecipes();skillLines(0);C_TradeSkillUI.GetBaseProfessionInfo=function()return nil end
    T.event('SKILL_LINES_CHANGED');check(not s.recipes['11'].ownerVerified);eq(#view().data,0);eq(#T.calls(),0)
end)

test('empty This character view offers import without changing its access or profitability filters',function()
    local s=reset();A.BuiltinRecipes={Alchemy={{s=11,i=101,n='Potion',q=1,r={{201,2}}}}}
    local f=view();eq(#f.data,0);eq(f.craftAccess:GetText(),'This character')
    check(f.craftImport:IsShown());check(not f.craftPriceAll:IsShown());check(f.craftShowAll:IsShown())
    check(f.empty:GetText():find('Open your Alchemy window',1,true));eq(s.filters.craftAccess,'This character')
    f.craftImport.scripts.OnClick();view();eq(#f.data,1);eq(f.data[1].recipe.id,11)
    check(not f.craftShowAll:IsShown());check(not f.craftPriceAll:IsShown());check(f.refreshList:IsShown());check(s.filters.craftProfitOnly)
    eq(s.filters.craftAccess,'This character');eq(#T.calls(),0)
end)

test('show all recipe recovery clears profession while preserving search manual skill and profit choices',function()
    local s=reset();A.BuiltinRecipes={Alchemy={{s=11,i=101,n='Potion',q=1,req=25,r={{201,2}}}}}
    s.filters.crafting='Potion';s.filters.craftRange={levelMin=0,levelMax=0,skillMin=1,skillMax=225}
    local ranges=s.filters.craftRange;local f=view();check(f.craftShowAll:IsShown())
    f.craftShowAll.scripts.OnClick();view();eq(s.filters.craftAccess,'All recipes');eq(#f.data,1)
    eq(s.filters.craftProfession,nil);eq(s.filters.craftRange,ranges);eq(s.filters.crafting,'Potion');check(s.filters.craftProfitOnly)
    check(not f.data[1].craftAccess.currentRecipe);check(not M.pending)
    M.pending={};s.filters.craftAccess='This character';check(not A.ShowAllCraftRecipes());eq(s.filters.craftAccess,'This character');M.pending=nil
    eq(#T.calls(),0)
end)

test('large modern imports with UNKNOWN legacy names finish in bounded batches and stay character-owned',function()
    local s=reset();local ids={};for i=101,165 do ids[#ids+1]=i end
    C_TradeSkillUI.GetFilteredRecipeIDs=function()return ids end
    local read=C_TradeSkillUI.GetRecipeInfo;local calls=0
    C_TradeSkillUI.GetRecipeInfo=function(id)calls=calls+1;return read(id)end
    eq(A.ImportRecipes(),20);eq(calls,20);check(P.importJob)
    P:Tick();eq(calls,40);P:Tick();eq(calls,60);P:Tick();eq(calls,65);check(not P.importJob)
    local n=0;for _,r in pairs(s.recipes)do eq(r.profession,'Alchemy');check(r.ownerVerified);n=n+1 end
    eq(n,65);eq(#view().data,65);eq(#T.calls(),0)
end)
