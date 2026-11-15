local T=...
local A,M,P,F,test,eq,check=T.A,T.M,T.A.Profession,T.scan,T.test,T.eq,T.check
local data,vendors=A.FavorRecipes,A.FavorVendors
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history}
    P.importJob,P.metadata,P.catalogue,P.craftRun=nil,nil,nil,nil
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo,GetTradeSkillLine,C_TradeSkillUI=nil,nil,nil,nil,nil,nil
    IsPlayerSpell,IsSpellKnown=nil,nil;A.options.conservative=false
    A.BuiltinRecipes={Alchemy={},Enchanting={},Tailoring={}};A.FavorRecipes={}
    for _,id in ipairs({101,102,103,201})do T.setupItem(id,1,7,10);F.item(id).maxStack=20 end
    M:Remember(T.key(101),'Potion',1000,30);M:Remember(T.key(102),'Losing potion',100,30);M:Remember(T.key(201),'Herb',100,30)
    return P:State()
end
local function recipe(id,output,profession,skill)
    profession=profession or 'Alchemy'
    local r={s=id,i=output,n='Favor recipe '..id,req=skill or 225,ri=3000+id,rn='Recipe: Favor '..id,c=1,q=1,r={{201,2,'Herb'}}}
    A.BuiltinRecipes[profession][#A.BuiltinRecipes[profession]+1]=r
    A.FavorRecipes[id]={r.ri,45,r.req,profession,'Neutral'}
    T.setupItem(r.ri,1,9,1)
    return r
end
local function finish()
    for _=1,10000 do A.BackgroundTick();if not A.craftCatalogueJob then A.RefreshSuite();return A.suite end end
    error('Favor catalogue did not settle')
end
local function view()A.OpenSuite('Crafting');A.SetCraftResultMode('favor');return finish()end
local function row(id)for _,r in ipairs(A.suite.data)do if r.recipe.id==id then return r end end end

test('Favor recipes include losses missing prices and high skill while ignoring ordinary profit access and level filters',function()
    local s=reset();recipe(11,101);recipe(12,102);recipe(13,103);recipe(14,101,'Tailoring',300)
    s.filters.craftProfitOnly=true;s.filters.craftMinimum=999999;s.filters.craftAccess='This character'
    s.filters.craftProfession='Alchemy';s.filters.craftRange={skillMax=1,levelMax=1,mySkills=true}
    local f=view();eq(#f.data,4);eq(row(11).profit,750);eq(row(12).profit,-105);eq(row(13).profit,nil)
    eq(row(14).favorSkill,300);check(not row(14).favorReady);eq(f.craftProfession:GetText(),'All professions')
    eq(row(11).cost,200);eq(row(11).favorCost,45);eq(#T.calls(),0)
end)

test('Favor hides only current character known recipes and retains recipes known by alts',function()
    local s=reset();for id=11,14 do recipe(id,101)end
    s.recipes['11']={id=11,itemID=101,key=T.key(101),name='Known',profession='Alchemy',ownerVerified=true,output=1,reagents={{id=201,quantity=2}}}
    IsPlayerSpell=function(id)return id==12 end
    local other={interface=16001,characterName='Other',recipes={['13']=s.recipes['11']},recipeBook={}}
    other.recipes['13']={id=13,itemID=101,key=T.key(101),name='Alt',profession='Alchemy',ownerVerified=true,output=1,reagents={{id=201,quantity=2}}}
    A.db.features[M.scope:gsub('[^/]+$','Other')]=other
    local f=view();eq(#f.data,2);check(row(13) and row(14));eq(f.craftStats.learned,2);eq(#T.calls(),0)
end)

test('Favor keeps enchanting services and bind-on-pickup crafts without fabricating sale profit',function()
    local s=reset();recipe(11,nil,'Enchanting');recipe(12,101);F.item(101).bindType=1
    local f=view();eq(#f.data,2);check(row(11).recipe.service);eq(row(11).cost,200);check(not row(11).profit)
    check(row(12).bound);check(not row(12).profit)
    A.SelectItemRow(row(11));check(f.itemPane.summary:GetText():find('Service:',1,true));check(not f.itemPane.history:IsShown())
    A.SelectItemRow(row(12));check(f.itemPane.summary:GetText():find('Not auctionable',1,true));eq(#T.calls(),0)
end)

test('known service recipes in the imported book are excluded from Favor without hiding unlearned services',function()
    local s=reset();recipe(11,nil,'Enchanting');recipe(12,nil,'Enchanting')
    s.recipeBook['11']={id=11,spellID=11,name='Known enchant',service=true,key=T.key(0),profession='Enchanting',ownerVerified=true,output=1,reagents={{id=201,quantity=2}}}
    eq(#view().data,1);check(row(12));eq(#T.calls(),0)
end)

test('Favor profession selection is independent and leaving the view restores ordinary crafting controls',function()
    local s=reset();recipe(11,101);recipe(12,101,'Tailoring')
    s.filters.craftProfession='Alchemy';s.filters.craftProfitOnly=true
    local f=view();f.craftProfession.scripts.OnClick();T.choose('Tailoring');finish()
    eq(#f.data,1);eq(row(12).favorProfession,'Tailoring');eq(s.filters.craftProfession,'Alchemy')
    f.craftMode.scripts.OnClick();T.choose('All margins');finish();check(not A.FavorRecipeView() and not A.RecipeDiscovery())
    eq(f.craftProfession:GetText(),'Alchemy');check(not f.favorControls:IsShown());check(f.craftMaterials:IsShown())
    A.SetCraftResultMode('favor');finish();eq(f.craftProfession:GetText(),'Tailoring');eq(#f.data,1);eq(#T.calls(),0)
end)

test('Favor details show faction vendor requirements costs and signed margins with no live queries',function()
    reset();recipe(11,102);local f=view();A.SelectItemRow(row(11))
    check(f.itemPane.summary:GetText():find('Loss / craft:',1,true));check(f.itemPane.summary:GetText():find("45 Merchant's Favor",1,true))
    local detail=f.itemPane.learnDetails:GetText();check(detail:find('Nina Surefire',1,true));check(detail:find('Three Corners',1,true))
    check(detail:find('Requires Alchemy 225',1,true));check(detail:find('Reputation: Neutral',1,true))
    local faction=UnitFactionGroup;UnitFactionGroup=function()return 'Horde' end
    A.RefreshItemPane(row(11));detail=f.itemPane.learnDetails:GetText();UnitFactionGroup=faction
    check(detail:find('Apothecary Durelle',1,true));check(detail:find('Crossroads',1,true));eq(#T.calls(),0)
end)

test('Favor lists page beyond twenty-five and warm tab refreshes reuse completed estimates',function()
    reset();for id=1,75 do recipe(id,101)end
    local f=view();eq(#f.data,75);check(f.nextPage:IsShown());f.nextPage.scripts.OnClick();check(f.offset>0)
    local cache=A.craftCache
    for _=1,20 do A.RefreshSuite();eq(A.craftCache,cache);check(not A.craftCatalogueJob)end
    eq(#T.calls(),0)
end)

test('Favor column sorts are cached and do not replace ordinary crafting sort preferences',function()
    local s=reset();recipe(11,101);recipe(12,102);A.FavorRecipes[11][2]=120
    s.sorts.Crafting={field='profit',descending=true};local original=s.sorts.Crafting
    local f=view();A.ToggleTableSort('Crafting','favorCost');eq(f.data[1].recipe.id,12)
    local sorted=f.data;for _=1,20 do A.RefreshSuite();eq(f.data,sorted)end
    eq(s.sorts.Crafting,original);A.ToggleTableSort('Crafting','favorCost');eq(f.data[1].recipe.id,11)
    A.SetCraftResultMode(false);finish();eq(s.sorts.Crafting,original);eq(#T.calls(),0)
end)

test('learning a Favor recipe invalidates its cached unlearned row and preserves the other entries',function()
    reset();recipe(11,101);recipe(12,102);view();T.event('NEW_RECIPE_LEARNED',11)
    for _=1,20 do T.advance(.25);P:Tick()end
    A.RefreshSuite();finish();eq(#A.suite.data,1);check(row(12));eq(#T.calls(),0)
end)

test('the bundled Favor catalogue resolves every vendor recipe including service outputs',function()
    reset();A.BuiltinRecipes=T.builtinRecipes;A.FavorRecipes=data
    local f=view();eq(#f.data,311);local seen={};local professions={}
    for _,r in ipairs(f.data)do
        check(not seen[r.learnItemID]);seen[r.learnItemID]=true
        check(r.favorCost>0 and r.favorSkill>0 and r.favorMeta[5]=='Neutral')
        check(A.FavorVendors[r.favorProfession].Alliance and A.FavorVendors[r.favorProfession].Horde)
        professions[r.favorProfession]=true
    end
    local n=0;for _ in pairs(professions)do n=n+1 end;eq(n,7);eq(#T.calls(),0)
end)

A.FavorRecipes,A.FavorVendors=data,vendors
T.reset();IsPlayerSpell,IsSpellKnown=nil,nil
