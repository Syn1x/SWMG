local T=...
local A,M,P,test,eq,check=T.A,T.M,T.A.Profession,T.test,T.eq,T.check
local function setup(n)
    T.reset();A.ahOpen=false;P.nextReminder=time()+1000
    P.importJob,P.metadata,P.catalogue,P.craftRun=nil,nil,nil,nil
    GetNumTradeSkills,GetTradeSkillInfo,GetTradeSkillItemLink,GetNumSkillLines=nil,nil,nil,nil
    GetTradeSkillLine=function()return 'UNKNOWN' end
    IsTradeSkillLinked,IsTradeSkillGuild=nil,nil
    local f={ids={},reads=0,schematics=0,profession='Alchemy',id=171,ready=true}
    for id=1,n or 2 do f.ids[id]=id end
    C_TradeSkillUI={
        GetBaseProfessionInfo=function()return {professionName=f.profession,professionID=f.id,skillLevel=225,maxSkillLevel=300}end,
        GetFilteredRecipeIDs=function()return f.ready and f.ids or {} end,
        IsDataSourceChanging=function()return f.changing end,
        IsTradeSkillLinked=function()return f.foreign end,
        GetRecipeInfo=function(id)
            f.reads=f.reads+1
            if f.loading then return nil end
            return {name='Potion '..id,learned=id~=f.unlearned}
        end,
        GetRecipeSchematic=function(id)
            f.schematics=f.schematics+1
            if f.noSchematic then return nil end
            return {outputItemID=100+id,quantityMin=1,quantityMax=1,
                reagentSlotSchematics={{quantityRequired=2,reagents={{itemID=201}}}}}
        end,
    }
    return f,P:State()
end
local function tick(n)
    for _=1,n or 1 do T.advance(.25);P:Tick()end
end
local function count(s)local n=0;for _ in pairs(s.recipes)do n=n+1 end;return n end

test('opening a profession automatically imports learned recipes after data becomes ready without auction queries',function()
    local f,s=setup();f.ready=false
    T.event('TRADE_SKILL_SHOW');eq(f.reads,0);tick(2);eq(count(s),0);check(P.recipeSync.due)
    f.ready=true;tick(2);eq(count(s),2);check(not P.recipeSync.due)
    eq(s.recipes['1'].profession,'Alchemy');check(s.recipes['1'].ownerVerified);eq(#T.calls(),0)
end)

test('modern imports wait for current recipes instead of importing stale legacy rows',function()
    local f,s=setup();f.ready=false;local legacyReads=0
    GetNumTradeSkills=function()return 1 end
    GetTradeSkillInfo=function()legacyReads=legacyReads+1;return 'Linen Bandage','optimal' end
    GetTradeSkillItemLink=function()return 'item:1251' end
    T.event('TRADE_SKILL_SHOW');tick(2);eq(count(s),0);eq(legacyReads,0);check(P.recipeSync.due)
    f.ready=true;tick(2);eq(count(s),2);check(s.recipes['1'].ownerVerified);eq(legacyReads,0);eq(#T.calls(),0)
end)

test('profession event bursts coalesce and unchanged lists leave recipes and quote caches alone',function()
    local f,s=setup();T.event('TRADE_SKILL_SHOW')
    for _=1,30 do T.event('TRADE_SKILL_UPDATE');T.event('TRADE_SKILL_LIST_UPDATE');T.event('TRADE_SKILL_DATA_SOURCE_CHANGED')end
    tick();eq(count(s),2);eq(f.schematics,2);local revision=A.recipeRevision;local first=s.recipes['1']
    A.craftCache={};local cache=A.craftCache
    for _=1,30 do T.event('TRADE_SKILL_LIST_UPDATE');tick()end
    eq(f.schematics,2);eq(f.reads,2);eq(A.recipeRevision,revision);eq(s.recipes['1'],first);eq(A.craftCache,cache)
    check(not P.recipeSync.due);eq(#T.calls(),0)
end)

test('updates during automatic large imports cannot restart or starve bounded twenty-ID batches',function()
    local f,s=setup(65);T.event('TRADE_SKILL_SHOW');tick();eq(count(s),20)
    for _,expected in ipairs({40,60,65})do
        local job=P.importJob
        for _=1,10 do T.event('TRADE_SKILL_UPDATE');T.event('TRADE_SKILL_DATA_SOURCE_CHANGED');T.event('TRADE_SKILL_SHOW')end
        eq(P.importJob,job);tick();eq(count(s),expected)
    end
    tick(5);eq(f.schematics,65);eq(f.reads,65);check(not P.importJob and not P.recipeSync.due);eq(#T.calls(),0)
end)

test('newly learned recipes resync even when the recipe ID list has not changed',function()
    local f,s=setup();f.unlearned=2;T.event('TRADE_SKILL_SHOW');tick();eq(count(s),1)
    f.unlearned=nil;T.event('NEW_RECIPE_LEARNED',2);tick();eq(count(s),2);eq(f.schematics,3)
    T.event('TRADE_SKILL_LIST_UPDATE');tick();eq(f.schematics,3);eq(#T.calls(),0)
end)

test('learning during an import schedules one follow-up pass and changed lists preserve previous known recipes',function()
    local f,s=setup(25);f.unlearned=1;T.event('TRADE_SKILL_SHOW');tick();eq(count(s),19)
    f.unlearned=nil;T.event('NEW_RECIPE_LEARNED',1);tick(4);eq(count(s),25);check(s.recipes['1'].ownerVerified)
    eq(f.schematics,49);f.ids={26};T.event('TRADE_SKILL_LIST_UPDATE');tick();eq(count(s),26);eq(#T.calls(),0)
end)

test('uncached recipe info and schematics retry automatically without erasing a saved recipe',function()
    local f,s=setup();f.loading=true;T.event('TRADE_SKILL_SHOW');tick();eq(count(s),0);check(P.recipeSync.due)
    f.loading=false;tick(2);eq(count(s),2)
    local old=s.recipes['1'];f.noSchematic=true;T.event('NEW_RECIPE_LEARNED',1);tick();eq(s.recipes['1'],old)
    check(P.recipeSync.due);f.noSchematic=false;tick(2);eq(count(s),2);check(not P.recipeSync.due);eq(#T.calls(),0)
end)

test('automatic recipe waits stop after fifteen seconds and late data events can recover',function()
    local f,s=setup();f.ready=false;T.event('TRADE_SKILL_SHOW');tick(65);check(not P.recipeSync.due);eq(f.reads,0)
    local revision=A.recipeRevision;tick(50);eq(A.recipeRevision,revision)
    f.ready=true;T.event('TRADE_SKILL_LIST_UPDATE');tick();eq(count(s),2);check(not P.recipeSync.due);eq(#T.calls(),0)
end)

test('reopening a timed-out profession gives delayed data a fresh automatic retry window',function()
    local f,s=setup();f.ready=false;T.event('TRADE_SKILL_SHOW');tick(65)
    T.event('TRADE_SKILL_CLOSE');T.event('TRADE_SKILL_SHOW');tick();check(P.recipeSync.due)
    f.ready=true;tick(2);eq(count(s),2);eq(#T.calls(),0)
end)

test('unchanged recipes restore completed status after a temporary empty-data update',function()
    local f=setup();T.event('TRADE_SKILL_SHOW');tick();local status=A.craftingStatus
    f.ready=false;T.event('TRADE_SKILL_LIST_UPDATE');tick();check(A.craftingStatus:find('Waiting',1,true))
    f.ready=true;tick(2);eq(A.craftingStatus,status);eq(f.schematics,2);check(not P.recipeSync.due)
end)

test('closing a profession cancels queued and active automatic imports',function()
    local f,s=setup(65);T.event('TRADE_SKILL_SHOW');T.event('TRADE_SKILL_CLOSE');tick();eq(f.reads,0)
    T.event('TRADE_SKILL_SHOW');tick();eq(count(s),20);T.event('TRADE_SKILL_CLOSE');tick(20)
    eq(count(s),20);eq(f.schematics,20);check(not P.recipeSync and not P.importJob and not P.metadata)
    T.event('NEW_RECIPE_LEARNED',30);T.event('TRADE_SKILL_LIST_UPDATE');tick();eq(f.schematics,20);eq(#T.calls(),0)
end)

test('profession source changes cancel old batches and import the new own profession when ready',function()
    local f,s=setup(65);T.event('TRADE_SKILL_SHOW');tick();eq(count(s),20)
    f.changing=true;T.event('TRADE_SKILL_DATA_SOURCE_CHANGING');f.profession='Cooking';f.id=185;f.ids={91,92}
    T.event('TRADE_SKILL_DATA_SOURCE_CHANGED');tick();eq(count(s),20)
    f.changing=false;tick(2);eq(count(s),22);eq(s.recipes['91'].profession,'Cooking');eq(s.recipes['1'].profession,'Alchemy')
    check(not P.importJob);eq(#T.calls(),0)
end)

test('linked profession windows never automatically import another character recipes',function()
    local f,s=setup();f.foreign=true;T.event('TRADE_SKILL_SHOW');tick(5);eq(count(s),0);eq(f.reads,0)
    check(not P.recipeSync);f.foreign=false;T.event('TRADE_SKILL_DATA_SOURCE_CHANGED');tick();eq(count(s),2)
    eq(#T.calls(),0)
end)

test('a source change without a changing event stops the old recipe batch before metadata reads',function()
    local f,s=setup(65);T.event('TRADE_SKILL_SHOW');tick();eq(count(s),20)
    f.profession='Cooking';f.id=185;f.ids={91}
    T.event('TRADE_SKILL_DATA_SOURCE_CHANGED');check(not P.importJob and not P.metadata)
    tick();eq(count(s),21);eq(s.recipes['91'].profession,'Cooking');eq(f.schematics,21);eq(#T.calls(),0)
end)

test('manual import consumes the pending automatic import instead of running it twice',function()
    local f,s=setup();T.event('TRADE_SKILL_SHOW');eq(A.ImportRecipes(),2);tick(5)
    T.event('TRADE_SKILL_LIST_UPDATE');tick();eq(f.schematics,2);eq(count(s),2);eq(#T.calls(),0)
end)

test('automatic imports run through the main update loop without opening an auction window',function()
    local f,s=setup();A.suite:Hide();A.professionHost:Hide();T.event('TRADE_SKILL_SHOW')
    for _=1,10 do T.advance(.1);A.eventFrame.scripts.OnUpdate(A.eventFrame,.1)end
    eq(count(s),2);check(not A.ahOpen);check(not A.suite:IsShown());check(not A.professionHost:IsShown())
    local reads=f.reads;for _=1,100 do T.advance(.1);A.eventFrame.scripts.OnUpdate(A.eventFrame,.1)end
    eq(f.reads,reads);check(not P.recipeSync.due);eq(#T.calls(),0)
end)

test('a changed character state cancels a pending automatic import',function()
    local f=setup();T.event('TRADE_SKILL_SHOW');local before=M.scope
    M.scope=before..'/Changed';tick();eq(f.reads,0);check(not P.recipeSync);M.scope=before;eq(#T.calls(),0)
end)

test('a changed character state stops an active import without scheduling another character',function()
    local f=setup(65);T.event('TRADE_SKILL_SHOW');tick();eq(f.schematics,20);local before=M.scope
    M.scope=before..'/Changed';tick(3);eq(f.schematics,20);check(not P.recipeSync and not P.importJob)
    M.scope=before;eq(#T.calls(),0)
end)

T.reset();C_TradeSkillUI=nil;GetTradeSkillLine=nil
