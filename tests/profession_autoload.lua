local T=...
local A,M,P,test,eq,check=T.A,T.M,T.A.Profession,T.test,T.eq,T.check
local function fixture(run)
    local globals={'C_TradeSkillUI','C_SpellBook','GetProfessions','GetProfessionInfo','GetNumSkillLines','GetSkillLineInfo',
        'GetTradeSkillLine','GetNumTradeSkills','IsTradeSkillLinked','IsTradeSkillGuild','IsSpellKnown','IsPlayerSpell','InCombatLockdown'}
    local old={};for _,k in ipairs(globals)do old[k]=_G[k]end
    T.reset();T.bag(nil);A.ahOpen=false;P.importJob,P.recipeSync,P.recipeWindowOpen,P.catalogue,P.metadata=nil,nil,nil,nil,nil
    A.options.conservative=false;A.options.includeAlts=false
    GetProfessions=function()return nil end;GetProfessionInfo=function()return nil end
    GetNumSkillLines,GetSkillLineInfo,GetNumTradeSkills,IsTradeSkillLinked,IsTradeSkillGuild,IsSpellKnown,IsPlayerSpell=nil,nil,nil,nil,nil,nil,nil
    GetTradeSkillLine=function()return 'UNKNOWN' end
    local f={known={},reads=0,bookOpens=0,native=true,ranks={[171]={professionName='Alchemy',professionID=171,skillLevel=225}}}
    A.BuiltinRecipes={Alchemy={{s=11,i=101,n='Potion',c=1,q=1,req=25,r={{201,2,'Herb'}}},
        {s=12,i=102,n='Other potion',c=1,q=1,req=50,r={{201,3,'Herb'}}}}}
    C_TradeSkillUI={
        GetAllProfessionTradeSkillLines=function()return {171}end,
        GetProfessionInfoBySkillLineID=function(id)return f.ranks[id]end,
        GetRecipeInfo=function(id)f.reads=f.reads+1;if f.native then return {name='Potion '..id,learned=f.known[id]==true}end end,
        GetRecipeSchematic=function(id)if not f.noSchematic then return {outputItemID=id==11 and 101 or 102,quantityMin=1,quantityMax=1,
            reagentSlotSchematics={{quantityRequired=4,reagents={{itemID=201}}}}}end end,
        GetProfessionInfoByRecipeID=function()return {professionName='Alchemy',professionID=171}end,
        GetBaseProfessionInfo=function()return nil end,GetAllRecipeIDs=function()return {}end,
        IsDataSourceChanging=function()return f.changing end,IsTradeSkillLinked=function()return f.linked end,
        OpenTradeSkill=function()f.bookOpens=f.bookOpens+1;error('Must not open a profession')end,
    }
    C_SpellBook={IsSpellKnown=function(id)return f.spells and f.spells[id]==true end}
    for _,id in ipairs({101,102,201})do T.setupItem(id,1,7,10);M:Remember(T.key(id),'Item '..id,id==201 and 10 or 1000,100)end
    local state=P:State();state.filters.craftAccess='This character';state.filters.craftProfitOnly=false;state.filters.craftProfession='Alchemy'
    local ok,why=xpcall(function()run(f,state)end,debug.traceback)
    for _,k in ipairs(globals)do _G[k]=old[k]end
    P.knownRecipeSync,P.metadata,P.catalogue,P.importJob,P.recipeSync=nil,nil,nil,nil,nil
    check(ok,why)
end
local function finish()
    for _=1,500 do
        T.advance(.1);P:Tick()
        if not P.knownRecipeSync and not P.metadata then return end
    end
    error('Known recipe background work did not finish')
end
local function view()
    check(A.SetSuiteDetached(true));A.OpenSuite('Crafting')
    for _=1,1500 do A.BackgroundTick();if not A.craftCatalogueJob then break end end
    A.RefreshSuite();return A.suite
end
test('login detects profession ranks and imports positive learned recipes with the book closed',function()
    fixture(function(f,s)
        f.known[11]=true;T.event('PLAYER_LOGIN');check(P.knownRecipeSync);eq(s.professionInfo.Alchemy.rank,225)
        finish();check(P:KnownRecipe(11));check(not P:KnownRecipe(12));eq(s.recipes['11'].reagents[1].quantity,4)
        eq(#view().data,1);eq(f.bookOpens,0);eq(#T.calls(),0);check(not P.recipeWindowOpen)
    end)
end)
test('closed-window spell knowledge uses built-in ingredients only for positively known recipes',function()
    fixture(function(f,s)
        f.native=false;f.spells={[11]=true};T.event('PLAYER_LOGIN');finish()
        check(P:KnownRecipe(11));eq(s.recipes['11'].reagents[1].quantity,2);check(not P:KnownRecipe(12));eq(#T.calls(),0)
    end)
end)
test('legacy known-spell APIs can recover learned recipes without a modern recipe window',function()
    for _,name in ipairs({'IsPlayerSpell','IsSpellKnown'})do fixture(function(f,s)
        f.native=false;C_SpellBook={};_G[name]=function(id)return id==12 end
        T.event('PLAYER_LOGIN');finish();check(P:KnownRecipe(12));check(not P:KnownRecipe(11));eq(#T.calls(),0)
    end)end
end)
test('secondary-only legacy slots cannot hide or revoke previously imported Alchemy',function()
    fixture(function(f,s)
        s.professionInfo.Alchemy={name='Alchemy',id=171,rank=291,at=time()}
        local r={id=11,itemID=101,key=T.key(101),name='Saved potion',profession='Alchemy',professionID=171,
            ownerVerified=true,learned=true,output=1,reagents={{id=201,quantity=2}}}
        s.recipes['11']=r;s.recipeBook['11']={id=11,profession='Alchemy',ownerVerified=true,learned=true}
        C_TradeSkillUI={};C_SpellBook={}
        GetProfessions=function()return 1 end
        GetProfessionInfo=function()return 'First Aid',nil,206,300,nil,nil,129 end
        T.event('PLAYER_LOGIN');finish()
        check(s.recipes['11'].ownerVerified);check(s.recipeBook['11'].ownerVerified)
        eq(s.professionInfo.Alchemy.rank,291);eq(s.professionInfo['First Aid'].rank,206)
        eq(#view().data,1);eq(P:RecipeSkillRanks(true).names.Alchemy,291);eq(#T.calls(),0)
    end)
end)
test('login does not turn unrelated weapon skills into saved professions or dropdown choices',function()
    fixture(function(f,s)
        GetNumSkillLines=function()return 1 end;GetSkillLineInfo=function()return 'Swords',false,false,150 end
        A.RefreshCraftingSkills();check(not s.professionInfo.Swords);eq(s.professionInfo.Alchemy.rank,225)
    end)
end)
test('background recipe discovery never promotes unlearned recipes based on profession skill alone',function()
    fixture(function(f,s)
        T.event('PLAYER_LOGIN');finish();check(not next(s.recipes));eq(s.professionInfo.Alchemy.rank,225)
        check(A.CraftNeedsImport({learned=0},false));eq(f.bookOpens,0);eq(#T.calls(),0)
    end)
end)
test('one delayed pass recovers recipe knowledge which arrives after the first login slice',function()
    fixture(function(f,s)
        P:QueueKnownRecipes();T.advance(1);P:KnownRecipesTick();eq(P.knownRecipeSync.pass,2)
        f.known[12]=true;finish();check(P:KnownRecipe(12));check(not P.knownRecipeSync)
        local reads=f.reads;for _=1,100 do T.advance(.1);P:Tick()end;eq(f.reads,reads)
    end)
end)
test('foreign and changing profession data never imports another characters recipes',function()
    for _,kind in ipairs({'linked','changing'})do fixture(function(f,s)
        f.known[11]=true;f[kind]=true;P:QueueKnownRecipes();finish()
        check(not P:KnownRecipe(11));eq(f.reads,0);eq(f.bookOpens,0)
        f[kind]=false;T.event('SPELLS_CHANGED');finish();check(P:KnownRecipe(11))
    end)end
end)
test('saved recipe data fills an unavailable client schematic and does not depend on catalogue coverage',function()
    fixture(function(f,s)
        f.known[88]=true;f.noSchematic=true
        s.recipes['88']={id=88,itemID=101,key=T.key(101),name='Private recipe',profession='Alchemy',ownerVerified=false,
            output=1,reagents={{id=201,quantity=9}}}
        P:QueueKnownRecipes();finish();check(P:KnownRecipe(88));eq(s.recipes['88'].reagents[1].quantity,9)
    end)
end)
test('incomplete saved entries do not block a complete built-in recipe fallback',function()
    fixture(function(f,s)
        f.known[11]=true;f.noSchematic=true
        s.recipeBook['11']={id=11,itemID=101,name='Loading',profession='Alchemy',incomplete=true}
        P:QueueKnownRecipes();finish();check(P:KnownRecipe(11));eq(s.recipes['11'].reagents[1].quantity,2)
    end)
end)
test('recipe background work is bounded and repeated spell events do not restart its cursor',function()
    fixture(function(f,s)
        A.BuiltinRecipes={Alchemy={}}
        for i=1,1000 do A.BuiltinRecipes.Alchemy[i]={s=1000+i,i=101,n='Potion',c=1,r={{201,2}}}end
        P:QueueKnownRecipes();T.advance(1);local before=f.reads;P:KnownRecipesTick()
        check(f.reads-before<=48);local job=P.knownRecipeSync;local cursor=job.cursor
        for _=1,100 do T.event('SPELLS_CHANGED')end
        eq(P.knownRecipeSync,job);eq(job.cursor,cursor)
        finish();check(f.reads<=2000);eq(#T.calls(),0);eq(f.bookOpens,0)
    end)
end)
test('a background recipe job cannot write into a different character after the scope changes',function()
    fixture(function(f,s)
        f.known[11]=true;P:QueueKnownRecipes()
        local old=M.scope;M.scope=old..'-different';T.advance(1);P:KnownRecipesTick()
        check(not P.knownRecipeSync);check(not s.recipes['11']);M.scope=old
    end)
end)
test('real explicit profession unlearning still clears stored ownership after closed-book restoration',function()
    fixture(function(f,s)
        f.known[11]=true;T.event('PLAYER_LOGIN');finish();check(P:KnownRecipe(11))
        f.known[11]=false;f.ranks[171].skillLevel=0;T.event('SKILL_LINES_CHANGED')
        check(not P:KnownRecipe(11));check(not s.recipeBook['11'].ownerVerified);eq(s.professionInfo.Alchemy.rank,0)
        T.event('SPELLS_CHANGED');finish();check(not P:KnownRecipe(11))
    end)
end)
test('already learned imports stay immediately available and repeated login checks do not rebuild unchanged recipes',function()
    fixture(function(f,s)
        f.known[11]=true;T.event('PLAYER_LOGIN');finish()
        local recipe=s.recipes['11'];local revision=A.recipeRevision
        P:QueueKnownRecipes();finish();eq(s.recipes['11'],recipe);eq(A.recipeRevision,revision)
        eq(#view().data,1);eq(#T.calls(),0)
    end)
end)
test('the empty crafting view shows background discovery before offering manual initial import',function()
    fixture(function()
        P:QueueKnownRecipes();check(not A.CraftNeedsImport({learned=0},false))
        check(A.CraftingEmptyText({learned=0},false):find('background',1,true))
        finish();check(A.CraftNeedsImport({learned=0},false))
    end)
end)
