local T=...
local A,M,P,F,test,eq,check=T.A,T.M,T.A.Profession,T.scan,T.test,T.eq,T.check
local primary=M.scope
local function reset()
    M.scope=primary;T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history}
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo,IsPlayerSpell,IsSpellKnown=nil,nil,nil,nil,nil,nil
    P.craftRun,P.importJob,P.metadata,P.status,P.catalogue=nil,nil,nil,nil,nil
    A.options.conservative=false;A.options.includeAlts=false
    for _,id in ipairs({101,102,201})do T.setupItem(id,1,7,10);F.item(id).maxStack=20 end
    M:Remember(T.key(101),'Potion',1000,100);M:Remember(T.key(102),'Better potion',2000,100);M:Remember(T.key(201),'Herb',100,100)
    return P:State()
end
local function raw(id,skill,output)
    T.setupItem(3000+id,1,9,1)
    return {s=id,i=output or 101,n='Potion '..id,c=1,q=1,req=skill or 225,ri=3000+id,rn='Recipe: Potion '..id,r={{201,2,'Herb'}}}
end
local function known(id)
    local r={id=id,itemID=101,key=T.key(101),link='item:101',name='Known potion',profession='Alchemy',ownerVerified=true,output=1,reagents={{id=201,quantity=2}}}
    P:State().recipes[tostring(id)]=r;P:Changed();return r
end
local function finish()
    for _=1,5000 do A.BackgroundTick();if not A.craftCatalogueJob then return A.craftCache end end
    error('Recipe discovery never settled')
end
local function view(profession,skill)
    local filters=A.FeatureState().filters;filters.craftProfession=profession
    if skill then check(P:SetDiscoverySkill(skill))end
    A.OpenSuite('Crafting');A.SetCraftResultMode('learn');finish();return A.suite
end
local function refresh()A.RefreshSuite();finish()end
local function calls(name)local n=0;for _,c in ipairs(T.calls())do if c.name==name then n=n+1 end end;return n end

test('Alchemy 225 discovers only profitable unlearned recipe items within skill and faction',function()
    local s=reset();local entries={}
    for id=11,18 do entries[#entries+1]=raw(id)end
    known(11);entries[3].req=226;entries[4].ri=nil;entries[5].req=nil;entries[6].side='H';entries[7].r={{201,20}};entries[8].r={{202,1}}
    A.BuiltinRecipes={Alchemy=entries,Tailoring={raw(19)}}
    local v=view('Alchemy',225);eq(#v.data,1);eq(v.data[1].recipe.id,12);eq(v.data[1].profit,750);eq(v.data[1].learnItemID,3012)
    local reasons=v.craftStats.reasons
    for _,key in ipairs({'known','learnSkill','source','learnSkillUnknown','faction','profit','prices','profession'})do check((reasons[key] or 0)>0,key)end
    eq(next(s.craftQueue),nil);eq(#T.calls(),0)
end)
test('recipe discovery shows purchase cost and correct whole-craft payback without folding it into repeat profit',function()
    reset();A.BuiltinRecipes={Alchemy={raw(12)}};M:Remember(T.key(3012),'Recipe',5000,1)
    local v=view('Alchemy',225);local row=v.data[1];eq(row.cost,200);eq(row.profit,750);eq(row.learnCost,5000);eq(row.learnPayback,7)
    A.SelectItemRow(row);check(T.plain(v.itemPane.learnDetails:GetText()):find('~7 profitable crafts',1,true))
    eq(T.plain(v.headers[5]:GetText()),'Recipe cost');check(T.plain(v.rows[1].cells[5]:GetText()):find('50s 00c',1,true))
    check(not v.craftMaterials:IsShown());check(not v.craftShop:IsShown());check(not v.craftPriceAll:IsShown());check(v.craftImport:IsShown());eq(#T.calls(),0)
end)
test('unknown and bid-only recipe asks never invent a zero cost or definite payback',function()
    reset();A.BuiltinRecipes={Alchemy={raw(12)}};local v=view('Alchemy',225);local row=v.data[1]
    eq(row.learnCost,nil);eq(row.learnPayback,nil);A.SelectItemRow(row);check(v.itemPane.learnDetails:GetText():find('Unknown',1,true))
    local original=A.MarketEstimate
    A.MarketEstimate=function(key,...)if key.itemID==3012 then return {price=2000,at=time(),starting=true}end;return original(key,...)end
    P:DiscoveryQuote(row);A.MarketEstimate=original;eq(row.learnCost,2000);eq(row.learnPayback,nil);check(row.learnStarting)
    A.RefreshSuite();check(v.itemPane.learnDetails:GetText():find('starting ask',1,true));eq(#T.calls(),0)
end)
test('learned canonical legacy spell IDs and client-known recipes are excluded while alts remain eligible',function()
    local s=reset();A.BuiltinRecipes={Alchemy={raw(11),raw(12),raw(13)}}
    known('|Henchant:11|h[Potion]|h')
    local alt=primary:match('^(.*)/[^/]+$')..'/Alt'
    A.db.features[alt]={interface=16001,characterName='Alt',recipes={['12']={id=12,itemID=101,key=T.key(101),name='Alt potion',profession='Alchemy',ownerVerified=true,output=1,reagents={{id=201,quantity=2}}}}}
    IsPlayerSpell=function(id)return id==13 end
    local v=view('Alchemy',225);eq(#v.data,1);eq(v.data[1].recipe.id,12);check(v.data[1].craftAccess.alts.Alt);check(not v.data[1].craftAccess.currentRecipe)
    A.SelectItemRow(v.data[1]);check(not v.craftQueueAdd:IsShown());eq(next(s.craftQueue),nil);eq(#T.calls(),0);IsPlayerSpell=nil
end)
test('profession skill is editable remembered per profession and Use my skill reads only that profession',function()
    reset();A.BuiltinRecipes={Alchemy={raw(11,200),raw(12,250)},Tailoring={raw(13,100)}}
    GetProfessions=function()return 1,2 end
    GetProfessionInfo=function(id)if id==1 then return 'Alchemy',nil,225,300,nil,nil,171 else return 'Tailoring',nil,75,150,nil,nil,197 end end
    A.RefreshCraftingSkills();local v=view('Alchemy');eq(P:DiscoverySkill(),225);eq(#v.data,1)
    v.learnControls.skill:SetText('250');v.learnControls.apply.scripts.OnClick();finish();eq(#v.data,2);eq(P:DiscoverySkill(),250)
    v.learnControls.mine.scripts.OnClick();finish();eq(P:DiscoverySkill(),225);eq(#v.data,1)
    v.craftProfession.scripts.OnClick();T.choose('Tailoring');finish();eq(P:DiscoverySkill(),75);eq(#v.data,0)
    check(P:SetDiscoverySkill(100));refresh();eq(#v.data,1)
    v.craftProfession.scripts.OnClick();T.choose('Alchemy');finish();eq(P:DiscoverySkill(),225);eq(#v.data,1)
    for _,rank in ipairs({0,-1,1.5,1001})do check(not P:SetDiscoverySkill(rank));eq(P:DiscoverySkill(),225)end
    eq(#T.calls(),0)
end)
test('discovery guides missing setup and missing imports without silently claiming verified ownership',function()
    reset();A.BuiltinRecipes={Alchemy={raw(11)}};local v=view(nil)
    check(v.empty:GetText():find('Choose a profession',1,true));check(not v.learnControls.apply.enabled)
    v.craftProfession.scripts.OnClick();T.choose('Alchemy');finish();check(v.empty:GetText():find('Enter your profession skill',1,true))
    check(P:SetDiscoverySkill(225));refresh();eq(#v.data,1);check(v.craftSummary:GetText():find('Import your own profession',1,true))
    P:State().professionInfo.Alchemy={rank=225,at=time()};A.RefreshSuite();check(v.craftSummary:GetText():find('Learned book imported',1,true));eq(#T.calls(),0)
end)
test('learning view does not inherit restrictive ordinary craft limits and restores them on exit',function()
    local s=reset();A.BuiltinRecipes={Alchemy={raw(11)}};s.filters.craftAccess='This character';s.filters.craftMinimum=100000
    s.filters.craftRange={levelMin=1,levelMax=1,skillMin=1,skillMax=1};s.filters.craftProfitOnly=false
    local range=s.filters.craftRange;local v=view('Alchemy',225);eq(#v.data,1);eq(s.filters.craftRange,range);eq(s.filters.craftAccess,'This character')
    v.craftMode.scripts.OnClick();T.choose('All margins');finish();check(not A.RecipeDiscovery());eq(#v.data,0)
    check(not v.learnControls:IsShown());check(not v.itemPane.learnDetails:IsShown());check(v.craftMaterials:IsShown());check(v.craftImport:IsShown());check(not v.craftPriceAll:IsShown());eq(#T.calls(),0)
end)
test('recipe AH action searches the recipe item not its output and never submits a purchase',function()
    reset();A.BuiltinRecipes={Alchemy={raw(12)}};local v=view('Alchemy',225);A.SelectItemRow(v.data[1])
    T.scan.listings(3012,{{auctionID=99,quantity=1,buyoutAmount=5000,itemLink='item:3012'}},false,true)
    v.learnControls.shop.scripts.OnClick();eq(v.tab,'Shopping');check(M.job and M.job.key.itemID==3012);check(not M.pending)
    T.tick();T.event('ITEM_SEARCH_RESULTS_UPDATED',T.key(3012));eq(#M.rows,1);eq(M.view,'offers');eq(v.selected,nil)
    eq(v.buyQty:GetText(),'1');eq(calls('buyItem'),0);eq(calls('startPurchase'),0);check(not M.pending)
end)
test('bound recipe items and closed AH cannot trigger recipe searches',function()
    reset();A.BuiltinRecipes={Alchemy={raw(12)}};local v=view('Alchemy',225);F.item(3012).bindType=1;A.SelectItemRow(v.data[1])
    check(not v.learnControls.shop.enabled);v.learnControls.shop.scripts.OnClick();eq(#T.calls(),0)
    F.item(3012).bindType=nil;A.ahOpen=false;A.RefreshSuite();check(not v.learnControls.shop.enabled);v.learnControls.shop.scripts.OnClick();eq(#T.calls(),0)
end)
test('new learned recipes and price changes refresh discovery while settled tab refreshes reuse rows',function()
    reset();A.BuiltinRecipes={Alchemy={raw(11),raw(12,225,102)}};local v=view('Alchemy',225);eq(v.data[1].recipe.id,12)
    local cache=A.craftCache;for _=1,20 do A.RefreshSuite()end;eq(A.craftCache,cache)
    known(12);refresh();eq(#v.data,1);eq(v.data[1].recipe.id,11)
    M:Remember(T.key(101),'Potion',100,100);refresh();eq(#v.data,0);eq(#T.calls(),0)
end)
test('discovery preferences and ownership stay character scoped',function()
    reset();A.BuiltinRecipes={Alchemy={raw(11,100),raw(12,225)}};local v=view('Alchemy',225);eq(#v.data,2)
    M.scope=primary..'-alt';A.InitFeatures();P:Changed();view('Alchemy',100);eq(#v.data,1);known(11);refresh();eq(#v.data,0)
    M.scope=primary;A.InitFeatures();P:Changed();A.OpenSuite('Crafting');finish();eq(P:DiscoverySkill(),225);eq(#v.data,2);eq(#T.calls(),0)
end)
test('large unlearned catalogue yields and all profitable recipes remain scrollable',function()
    reset();local list={};for i=1,450 do list[i]=raw(i,225)end;A.BuiltinRecipes={Alchemy=list}
    local filters=A.FeatureState().filters;filters.craftDiscover=true;filters.craftProfession='Alchemy';check(P:SetDiscoverySkill(225))
    A.OpenSuite('Crafting');check(A.craftCatalogueJob~=nil);finish();local f=A.suite
    eq(#f.data,450);check(f.nextPage:IsShown());f.nextPage.scripts.OnClick();check(f.offset>0);eq(#T.calls(),0)
end)

test('bundled transmutes including Arcanite appear above skill only when All skills is selected',function()
    reset();local recipes={};local expected=0
    for _,packed in ipairs(T.builtinRecipes.Alchemy)do
        local r=P:DecodeDERecipe(packed)
        if r.n:find('Transmute:',1,true)then
            recipes[#recipes+1]=packed;expected=expected+1
            T.setupItem(r.i,r.q or 1,7,10);T.setupItem(r.ri,1,9,1)
            M:Remember(T.key(r.i),r.n,1000,100)
            for _,reagent in ipairs(r.r)do
                T.setupItem(reagent[1],1,7,10);M:Remember(T.key(reagent[1]),reagent[3],100,100)
            end
        end
    end
    -- Essence transmutes share inputs and outputs: use a controlled positive
    -- quote to isolate catalogue/skill inclusion rather than market arbitrage.
    local original=A.CraftQuote
    A.CraftQuote=function(r,...)
        local row=original(r,...);row.cost,row.profit,row.proceeds,row.roi=100,500,600,500;return row
    end
    A.BuiltinRecipes={Alchemy=recipes};eq(expected,13)
    local v=view('Alchemy',273);eq(#v.data,2);check(v.craftSummary:GetText():find('11 above skill',1,true))
    v.learnControls.range.scripts.OnClick();T.choose('All skills');finish();eq(#v.data,13)
    local arcanite
    for _,row in ipairs(v.data)do if row.recipe.id==17187 then arcanite=row end end
    check(arcanite);eq(arcanite.learnItemID,12958);eq(arcanite.learnRequiredSkill,275);check(arcanite.learnAboveSkill)
    A.SelectItemRow(arcanite);check(v.itemPane.summary:GetText():find('Requires skill 275 (yours: 273)',1,true))
    v.learnControls.range.scripts.OnClick();T.choose('Within skill');finish();eq(#v.data,2)
    check(P:SetDiscoverySkill(275));refresh();eq(#v.data,12);eq(#T.calls(),0);A.CraftQuote=original
end)

test('Arcanite discovery prices both ingredients and applies the sale fee without charging for a reusable tool',function()
    reset();local arcanite
    for _,packed in ipairs(T.builtinRecipes.Alchemy)do local r=P:DecodeDERecipe(packed);if r.s==17187 then arcanite=r;break end end
    check(arcanite);A.BuiltinRecipes={Alchemy={arcanite}}
    for _,id in ipairs({12360,12359,12363,12958})do T.setupItem(id,2,7,55)end
    M:Remember(T.key(12360),'Arcanite Bar',40000,100);M:Remember(T.key(12359),'Thorium Bar',1000,100)
    M:Remember(T.key(12363),'Arcane Crystal',10000,100);M:Remember(T.key(12958),'Recipe: Transmute Arcanite',54000,1)
    local v=view('Alchemy',275);eq(#v.data,1);local row=v.data[1]
    eq(#row.materials,2);eq(row.quantity,1);eq(row.cost,11000);eq(row.proceeds,38000);eq(row.profit,27000);eq(row.learnPayback,2)
    eq(#T.calls(),0)
end)

test('All skills retains learned faction source price and profit exclusions',function()
    reset();local entries={raw(11,300),raw(12,300),raw(13,300),raw(14,300),raw(15,300),raw(16,300),raw(17,300)}
    known(11);entries[2].side='H';entries[3].ri=nil;entries[4].req=nil;entries[5].r={{201,20}};entries[6].r={{202,1}}
    A.BuiltinRecipes={Alchemy=entries};local v=view('Alchemy',225);eq(#v.data,0)
    check(P:SetDiscoveryAllSkills(true));finish();eq(#v.data,1);eq(v.data[1].recipe.id,17)
    for _,key in ipairs({'known','faction','source','learnSkillUnknown','profit','prices'})do check(v.craftStats.reasons[key]>0,key)end
    eq(#T.calls(),0)
end)

test('All skills can browse without a known rank but still requires a profession',function()
    reset();A.BuiltinRecipes={Alchemy={raw(11,275)}};local v=view('Alchemy');eq(#v.data,0)
    check(P:SetDiscoveryAllSkills(true));finish();eq(#v.data,1);check(v.data[1].learnAboveSkill)
    A.FeatureState().filters.craftProfession=nil;refresh();eq(#v.data,0);check(v.empty:GetText():find('Choose a profession',1,true))
    eq(#T.calls(),0)
end)

test('skill scope persists across recipe views and warm refreshes reuse the same cache',function()
    reset();A.BuiltinRecipes={Alchemy={raw(11,275)}};local v=view('Alchemy',225)
    check(P:SetDiscoveryAllSkills(true));finish();local cache=A.craftCache
    for _=1,30 do A.RefreshSuite();A.BackgroundTick()end
    eq(A.craftCache,cache);eq(#v.data,1)
    A.SetCraftResultMode(false);finish();A.SetCraftResultMode('learn');finish();eq(#v.data,1)
    eq(v.learnControls.range:GetText(),'All skills');eq(#T.calls(),0)
end)

test('skill scope is character scoped and cannot change during a transaction',function()
    reset();A.BuiltinRecipes={Alchemy={raw(11,275)}};view('Alchemy',225);check(P:SetDiscoveryAllSkills(true));finish()
    M.pending={};check(not P:SetDiscoveryAllSkills(false));check(A.FeatureState().filters.craftLearnAllSkills);M.pending=nil
    M.scope=primary..'-alt';A.InitFeatures();P:Changed();view('Alchemy',225);eq(#A.suite.data,0)
    check(not A.FeatureState().filters.craftLearnAllSkills)
    M.scope=primary;A.InitFeatures();P:Changed();A.OpenSuite('Crafting');finish();eq(#A.suite.data,1);eq(#T.calls(),0)
end)
reset()
