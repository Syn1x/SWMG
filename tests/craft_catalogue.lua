local T=...
local A,M,P,F,test,eq,check=T.A,T.M,T.A.Profession,T.scan,T.test,T.eq,T.check
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history}
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    P.craftRun,P.importJob,P.metadata,P.status,P.catalogue=nil,nil,nil,nil,nil
    A.options.conservative=false;A.options.includeAlts=false
    for _,id in ipairs({101,102,201})do T.setupItem(id,1,7,10);F.item(id).maxStack=20 end
    M:Remember(T.key(101),'Potion',1000,100);M:Remember(T.key(102),'Cloth bolt',500,100);M:Remember(T.key(201),'Herb',100,100)
    return P:State()
end
local function raw(id,output)
    return {s=id,i=output or 101,n='Potion '..id,c=1,q=1,req=25,r={{201,2,'Herb'}}}
end
local function finish()
    for _=1,5000 do A.BackgroundTick();if not A.craftCatalogueJob then return A.craftCache end end
    error('Crafting catalogue never settled')
end
local function view(query)
    A.FeatureState().filters.crafting=query;A.OpenSuite('Crafting');finish();return A.suite
end
local function refresh() A.RefreshSuite();finish() end
local function own(id)
    local r={id=id,name='Known potion',itemID=101,key=T.key(101),link='item:101',profession='Alchemy',ownerVerified=true,
        output=1,reagents={{id=201,quantity=2}}}
    P:State().recipes[tostring(id)]=r;P:Changed();return r
end
test('regular crafting includes unlearned white-quality consumables and reagents without changing DE eligibility',function()
    local state=reset();A.BuiltinRecipes={Alchemy={raw(11)},Tailoring={raw(12,102)}}
    local v=view();eq(#v.data,2);eq(v.data[1].profit,750);eq(v.data[2].profit,275)
    eq(v.craftStats.learned,0);eq(v.craftStats.recipes,2);eq(#v.craftStats.professions,2)
    eq(T.plain(v.headers[1]:GetText()),'Recipe / crafter');check(T.plain(v.rows[1].cells[1]:GetText()):find('Request: ',1,true))
    A.OpenProfessions('Craft -> DE');for _=1,1000 do A.BackgroundTick();if not P.craftDEJob then break end end
    eq(#A.professionPanel.data,0);eq(#P.craftDECatalogue.entries,0)
    eq(next(state.recipes),nil);eq(next(state.recipeBook),nil);eq(#T.calls(),0)
end)
test('regular crafting merges known alts and current recipes and never queues an unlearned catalogue entry',function()
    local state=reset();local known=own('|Henchant:11|h[Potion]|h')
    local scope=M.scope:match('^(.*)/[^/]+$')..'/Needle'
    A.db.features[scope]={interface=16001,characterName='Needle',recipes={['12']={id=12,itemID=101,key=T.key(101),name='Alt potion',
        profession='Alchemy',ownerVerified=true,output=1,reagents={{id=201,quantity=3}}}}}
    A.BuiltinRecipes={Alchemy={raw(11),raw(12),raw(13)}}
    local v=view();eq(#v.data,3)
    for _,row in ipairs(v.data)do if row.craftAccess.spellID==13 then
        A.SelectItemRow(row);check(not v.craftQueueAdd:IsShown());v.craftQueueAdd.scripts.OnClick();eq(#state.craftQueue,0)
        check(v.itemPane.stats:GetText():find('Request a crafter',1,true));check(v.craftShop.enabled)
    end end
    for _,row in ipairs(v.data)do if row.craftAccess.currentRecipe then A.SelectItemRow(row);v.craftCount:SetText('2');v.craftQueueAdd.scripts.OnClick()end end
    eq(#state.craftQueue,1);eq(state.craftQueue[1].recipeID,known.id)
    state.filters.craftAccess='Known alts';refresh();eq(#v.data,1);check(P:DECrafterText(v.data[1]):find('Needle',1,true))
    state.filters.craftAccess='This character';refresh();eq(#v.data,1);eq(v.data[1].recipe,known);eq(#T.calls(),0)
end)
test('catalogue crafting searches all professions recipe IDs and output IDs and retains minimum-profit controls',function()
    reset();A.BuiltinRecipes={Alchemy={raw(11)},Tailoring={raw(12,102)}}
    local v=view();local index=P.craftCatalogue
    for _,case in ipairs({{'tailoring',12},{'potion 11',11},{'102',12},{'11',11}})do
        A.FeatureState().filters.crafting=case[1];refresh();eq(#v.data,1);eq(v.data[1].recipe.id,case[2]);eq(P.craftCatalogue,index)
    end
    local filters=A.FeatureState().filters;filters.crafting=nil;filters.craftProfitOnly=true;filters.craftMinimum=751;refresh();eq(#v.data,0)
    filters.craftProfitOnly=false;refresh();eq(#v.data,2);eq(v.craftMode:GetText(),'All margins')
    filters.craftProfession='Tailoring';refresh();eq(#v.data,1);eq(v.data[1].recipe.id,12);eq(#T.calls(),0)
end)
test('catalogue crafting keeps BoP missing output and incomplete materials out of profitable results',function()
    reset();local missing=raw(11,103);local bound=raw(12,104);local invalid=raw(13);invalid.r={}
    local noMaterial=raw(14);noMaterial.r={{999,2,'Unknown'}}
    T.setupItem(104,2,4,10);F.item(104).bindType=1;M:Remember(T.key(104),'Bound',9999,10)
    A.BuiltinRecipes={Alchemy={missing,bound,invalid,noMaterial}}
    local v=view();eq(#v.data,4);eq(v.craftStats.unpriced,4);for _,r in ipairs(v.data)do check(r.profit==nil)end
    A.FeatureState().filters.craftProfitOnly=true;refresh();eq(#v.data,0)
    for _,row in ipairs(v.data)do check(not row.profit)end;eq(#T.calls(),0)
end)
test('craft catalogue preparation and evaluation yield pause off-page and do not restart at minute boundaries',function()
    reset();local recipes={};for i=1,800 do recipes[i]=raw(i)end;A.BuiltinRecipes={Alchemy=recipes}
    A.OpenSuite('Crafting');local job=A.craftCatalogueJob;check(job);check(job.catalogue.sourceCount<=36)
    local before=job.catalogue.sourceCount;A.CraftCatalogueWork(function()return true end);check(job.catalogue.sourceCount-before<=128)
    A.OpenSuite('Scan');local cursor=job.catalogue.sourceCount;for _=1,20 do A.BackgroundTick()end;eq(job.catalogue.sourceCount,cursor)
    A.OpenSuite('Crafting');T.advance(61);A.RefreshSuite();eq(A.craftCatalogueJob,job);finish();eq(#A.suite.data,800);eq(A.craftCache.summary.priced,800)
    A.ToggleTableSort('Crafting','name');local sorts=A.timings['Table sort'].count;local cache=A.craftCache
    for _=1,20 do A.RefreshSuite();A.BackgroundTick()end;eq(A.craftCache,cache);eq(A.timings['Table sort'].count,sorts)
    eq(#T.calls(),0)
end)
test('arriving item metadata finishes regular catalogue results without cancelling active analysis',function()
    reset();local recipes={};for i=1,500 do recipes[i]=raw(i,103)end;A.BuiltinRecipes={Alchemy=recipes}
    M:Remember(T.key(103),'Late item',1000,100);A.OpenSuite('Crafting')
    for _=1,1000 do A.BackgroundTick();if A.craftCatalogueJob and A.craftCatalogueJob.summary.loading>0 then break end end
    local job=A.craftCatalogueJob;check(job)
    T.setupItem(103,1,7,10);T.event('ITEM_DATA_LOAD_RESULT',103,true);A.RefreshSuite();eq(A.craftCatalogueJob,job)
    finish();eq(#A.suite.data,500);eq(A.craftCache.summary.priced,500);eq(A.craftCache.summary.loading,0);eq(#T.calls(),0)
end)
test('actual bundled consumable recipes calculate saved-price profit with no OneForAll dependency',function()
    reset();A.BuiltinRecipes=T.builtinRecipes;OneForAll=nil
    local chosen
    for _,packed in ipairs(A.BuiltinRecipes.Alchemy)do local r=P:DecodeDERecipe(packed);if r.i and r.q==1 and #r.r>0 then chosen=r;break end end
    check(chosen);T.setupItem(chosen.i,1,7,10);M:Remember(T.key(chosen.i),chosen.n,10000,100)
    local cost=0;for _,reagent in ipairs(chosen.r)do T.setupItem(reagent[1],1,7,1);M:Remember(T.key(reagent[1]),reagent[3],10,100);cost=cost+reagent[2]*10 end
    local v=view(tostring(chosen.s));eq(#v.data,1);eq(v.data[1].cost,cost);eq(v.data[1].profit,math.floor(10000*(chosen.c or 1)*.95)-cost)
    eq(P.craftCatalogue.sourceCount,2176);check(#P.craftCatalogue.entries>1313);eq(#T.calls(),0)
    eq(next(P:State().recipes),nil);eq(next(P:State().recipeBook),nil)
end)
test('optional candidate checks cover profitable unlearned crafts but skip unpriced catalogue expansion',function()
    reset();local list={raw(11),raw(12,102)};for i=13,300 do list[#list+1]=raw(i,1000+i)end
    A.BuiltinRecipes={Alchemy=list}
    local function market(id,price)local row=T.setupItem(id,1,7,10);row.minPrice,row.totalQuantity=price,100;F.item(id).maxStack=20;return row end
    F.start({market(101,1000),market(102,100),market(201,100)},'summary');for _=1,2000 do A.BackgroundTick()end
    view();local before=#T.calls();A.RefreshCraftPrices()
    for _=1,2000 do A.BackgroundTick();T.tick();if M.sequence and M.sequence.phase=='queries' then break end end
    local sequence=M.sequence;check(sequence);eq(sequence.candidates,1);eq(sequence.excluded,1);eq(sequence.unpriced,288);eq(#sequence.entries,2)
    -- Source notes/name metadata may finish importing during live checks. They
    -- must not cancel an already prepared search or discard its price failures.
    P:Changed();T.tick();eq(M.sequence,sequence)
    for _=1,100 do T.tick();local job=M.job
        if job and job.waiting then F.listings(job.key.itemID,{{unitPrice=job.key.itemID==101 and 1000 or 100,quantity=100}},true,true);T.event('COMMODITY_SEARCH_RESULTS_UPDATED',job.key.itemID)end
        if not M:Busy()then break end
    end
    check(not M:Busy());refresh();eq(#A.suite.data,290);eq(A.suite.data[1].profit,750);eq(A.suite.data[2].profit,-105)
    local searches=0;for i=before+1,#T.calls()do local c=T.calls()[i];check(c.name~='browse' and c.name~='replicate' and c.name~='buyItem');if c.name=='search'then searches=searches+1 end end
    eq(searches,2);eq(#P:State().craftQueue,0)
    A.RefreshCraftPrices()
    for _=1,1000 do A.BackgroundTick();T.tick();if M.sequence and M.sequence.phase=='queries' then break end end
    P:Changed()
    for _=1,100 do T.tick();local job=M.job
        if job and job.waiting then
            if job.key.itemID==201 then M:Fail('Material check unavailable')
            else F.listings(job.key.itemID,{{unitPrice=1000,quantity=100}},true,true);T.event('COMMODITY_SEARCH_RESULTS_UPDATED',job.key.itemID)end
        end
        if not M:Busy()then break end
    end
    check(not M:Busy());refresh();eq(#A.suite.data,290);eq(A.suite.data[1].recipe.id,12);for i=2,#A.suite.data do check(A.suite.data[i].profit==nil)end
    local failed
    for _,entry in ipairs(P.craftCatalogue.entries)do if entry.spellID==11 then failed=A.CraftQuote(entry.recipe)end end
    check(failed and not failed.profit);check(failed.status:find('incomplete',1,true))
end)
test('regular crafting ranks every matching recipe including break-even and loss and searches the whole catalogue',function()
    local state=reset();local list={}
    for i=50,1,-1 do local r=raw(i);r.r={{201,i,'Herb'}};list[#list+1]=r end
    A.BuiltinRecipes={Alchemy=list};M:Remember(T.key(201),'Herb',50,100)
    state.filters.craftAll=false;state.filters.craftMinimum=99999 -- old saved defaults must not hide comparisons
    local v=view();eq(v.craftMode:GetText(),'All margins');eq(#v.data,50);eq(v.craftStats.priced,50)
    for i,row in ipairs(v.data)do eq(row.recipe.id,i);eq(row.profit,950-i*50)end
    eq(v.data[19].profit,0);check(v.data[25].profit<0)
    check(T.plain(v.craftSummary:GetText()):find('50 shown / 50 recipes loaded',1,true))
    state.filters.crafting='potion 40';refresh();eq(#v.data,1);eq(v.data[1].recipe.id,40);eq(v.data[1].profit,-1050)
    eq(#T.calls(),0)
end)

test('all-loss regular crafting displays red losses and labels selected and batch loss amounts',function()
    reset();local list={};for i=45,1,-1 do local r=raw(i);r.r={{201,20+i,'Herb'}};list[#list+1]=r end
    A.BuiltinRecipes={Alchemy=list};local v=view();eq(#v.data,45);eq(v.craftStats.profitable,0)
    for i,row in ipairs(v.data)do eq(row.recipe.id,i);eq(row.profit,950-(20+i)*100)end
    A.SelectItemRow(v.data[1]);check(T.plain(v.itemPane.summary:GetText()):find('Loss / craft: '..A.PlainMoney(1150),1,true))
    v.craftCount:SetText('2');A.RefreshSuite()
    check(T.plain(v.craftMaterials.status:GetText()):find('Loss '..A.PlainMoney(2300),1,true))
    v.craftMode.scripts.OnClick();T.choose('Profitable');finish();eq(#v.data,0);eq(v.craftMode:GetText(),'Profitable')
    v.craftMode.scripts.OnClick();T.choose('All margins');finish();eq(#v.data,45);eq(v.craftMode:GetText(),'All margins');eq(#T.calls(),0)
end)

test('regular crafting applies profession and access filters across the complete list',function()
    local state=reset();local list={};for i=1,40 do list[i]=raw(i)end
    local other=raw(90,102);other.r={{201,20,'Herb'}};A.BuiltinRecipes={Alchemy=list,Tailoring={other}}
    local known=own(99);known.reagents={{id=201,quantity=30}}
    local v=view();eq(#v.data,42);eq(v.craftStats.priced,42)
    state.filters.craftProfession='Tailoring';refresh();eq(#v.data,1);eq(v.data[1].recipe.id,90);check(v.data[1].profit<0)
    state.filters.craftProfession=nil;state.filters.craftAccess='This character';refresh()
    eq(#v.data,1);eq(v.data[1].recipe,known);check(P:OwnDECraft(v.data[1]));check(v.data[1].profit<0);eq(#T.calls(),0)
end)

test('All recipes opens untrained professions from a personal Alchemy view and keeps profit filtering optional',function()
    local s=reset();local known=own(11)
    GetProfessions=function()return 1,2 end
    GetProfessionInfo=function(index)return index==1 and 'Alchemy' or 'Enchanting',nil,225,300,nil,nil,index==1 and 171 or 333 end
    A.BuiltinRecipes={Alchemy={raw(11)},Tailoring={raw(12,102),raw(13,102),raw(14,103)}}
    A.BuiltinRecipes.Tailoring[2].r={{201,20,'Cloth'}}
    s.filters.craftAccess='This character';s.filters.craftProfession='Alchemy';s.filters.craftProfitOnly=true
    s.filters.craftRange={levelMin=0,levelMax=0,skillMin=0,skillMax=0,mySkills=true}
    local v=view();eq(#v.data,1);eq(v.data[1].recipe,known)
    v.craftAccess.scripts.OnClick();T.choose('All recipes');finish()
    eq(s.filters.craftAccess,'All recipes');eq(s.filters.craftProfession,nil);check(not s.filters.craftRange.mySkills)
    check(s.filters.craftProfitOnly);eq(#v.data,2);eq(v.craftProfession:GetText(),'All professions')
    v.craftProfession.scripts.OnClick();T.choose('Tailoring');finish()
    eq(#v.data,1);eq(v.data[1].recipe.id,12);eq(v.data[1].profit,275)
    check(not v.data[1].craftAccess.currentRecipe);check(not P:OwnDECraft(v.data[1]))
    v.craftMode.scripts.OnClick();T.choose('All margins');finish();eq(#v.data,3)
    eq(v.data[2].profit,-1525);eq(v.data[3].profit,nil)
    -- All recipes can already be selected in a saved view that still has a
    -- profession filter. Allow reselecting it to broaden that view as well.
    v.craftAccess.scripts.OnClick();T.choose('All recipes');finish();eq(#v.data,4);eq(s.filters.craftProfession,nil)
    v.craftProfession.scripts.OnClick();T.choose('Tailoring');finish()
    v.craftAccess.scripts.OnClick();T.choose('This character');finish();eq(#v.data,0)
    M.pending={};check(not A.SetCraftRecipeAccess('All recipes'));eq(s.filters.craftAccess,'This character');eq(s.filters.craftProfession,'Tailoring');M.pending=nil
    eq(#T.calls(),0);GetProfessions,GetProfessionInfo=nil,nil
end)

test('All recipes profession choices are complete during bounded catalogue loading and warm views reuse results',function()
    local s=reset();local list={};for i=1,800 do list[i]=raw(i)end
    A.BuiltinRecipes={Alchemy=list,Tailoring={raw(900,102)},['First Aid']={raw(901,102)}}
    s.filters.craftAccess='All recipes';A.OpenSuite('Crafting');check(A.craftCatalogueJob)
    local f=A.suite;f.craftProfession.scripts.OnClick();local seen={}
    for _,b in ipairs(A.actionMenu.rows)do if b:IsShown()then seen[b:GetText()]=(seen[b:GetText()]or 0)+1 end end
    eq(seen.Alchemy,1);eq(seen.Tailoring,1);eq(seen['First Aid'],1)
    T.choose('Tailoring');finish();eq(#f.data,1);eq(f.data[1].recipe.id,900)
    local cache,index=A.craftCache,P.craftCatalogue
    for _=1,30 do A.OpenSuite('Scan');A.OpenSuite('Crafting');A.BackgroundTick()end
    eq(A.craftCache,cache);eq(P.craftCatalogue,index);eq(#T.calls(),0)
end)

test('regular crafting retains every quote with stable tie order and cached completed rows',function()
    reset();local list,expected={},{};for i=1,80 do list[i]=raw(i);expected[i]=tostring(i)end
    table.sort(expected);A.BuiltinRecipes={Alchemy=list};A.OpenSuite('Crafting')
    for _=1,1000 do
        local job=A.craftCatalogueJob;if not job then break end
        check(#job.rows<=80);A.CraftCatalogueWork(function()return true end)
    end
    finish();local cache=A.craftCache;eq(#cache.rows,80);eq(cache.summary.priced,80)
    for i,row in ipairs(cache.rows)do eq(tostring(row.recipe.id),expected[i])end
    for _=1,20 do A.RefreshSuite();A.BackgroundTick()end;eq(A.craftCache,cache)
    M:Remember(T.key(201),'Herb',200,100);A.RefreshSuite();eq(A.suite.data,cache.rows);finish()
    for i,row in ipairs(A.craftCache.rows)do eq(tostring(row.recipe.id),expected[i]);eq(row.profit,550)end
    eq(#T.calls(),0)
end)
test('crafting worker uses available frame time but stops at one millisecond or the shared budget',function()
    reset();local list={};for i=1,800 do list[i]=raw(i)end;A.BuiltinRecipes={Alchemy=list}
    A.OpenSuite('Crafting');local frames=0
    while A.craftCatalogueJob.catalogue.phase~='ready' do
        A.CraftCatalogueWork(function()return true end);frames=frames+1;check(frames<20)
    end
    local oldClock,oldQuote=debugprofilestop,A.CraftQuote
    local clock,count=0,0;debugprofilestop=function()return clock end
    A.CraftQuote=function(...)count=count+1;clock=clock+.3;return oldQuote(...)end
    A.CraftCatalogueWork(function()return true end);eq(count,4)
    count=0;A.CraftCatalogueWork(A.WorkBudget(2,10));eq(count,2)
    A.CraftQuote,debugprofilestop=oldQuote,oldClock
    finish();eq(A.craftCache.summary.priced,800);eq(#A.suite.data,800);eq(#T.calls(),0)
end)

test('craft DE worker respects the same time budget while keeping the scheduler responsive',function()
    reset();T.setupItem(101,2,4,10);local list={};for i=1,800 do local r=raw(i);r.q=2;list[i]=r end
    A.BuiltinRecipes={Tailoring=list};A.OpenProfessions('Craft -> DE')
    while P.craftDEJob.catalogue.phase~='ready' do A.CraftDEWork(function()return true end)end
    local oldClock,oldQuote=debugprofilestop,P.CraftDEQuote
    local clock,count=0,0;debugprofilestop=function()return clock end
    P.CraftDEQuote=function(...)count=count+1;clock=clock+.3;return oldQuote(...)end
    A.CraftDEWork(function()return true end);eq(count,4)
    count=0;A.CraftDEWork(A.WorkBudget(2,10));eq(count,2)
    P.CraftDEQuote,debugprofilestop=oldQuote,oldClock;eq(#T.calls(),0)
end)

test('profession updates retain completed crafting rows until the replacement is ready',function()
    reset();local list={};for i=1,800 do list[i]=raw(i)end;A.BuiltinRecipes={Alchemy=list}
    local v=view();local cached=A.craftCache;eq(#v.data,800)
    P:Changed();eq(A.craftCache,cached);A.OpenSuite('Scan');A.OpenSuite('Crafting')
    check(A.craftCatalogueJob);eq(v.data,cached.rows);finish()
    check(A.craftCache~=cached);eq(A.craftCache.summary.priced,800)
    for _,row in ipairs(v.data)do eq(row.profit,750)end;eq(#T.calls(),0)
end)
test('complete crafting list scrolls through losses without revaluing or creating row frames',function()
    reset();local list={};for i=1,80 do local r=raw(i);r.r={{201,i}};list[i]=r end;A.BuiltinRecipes={Alchemy=list}
    local v=view();local cache=A.craftCache;eq(#v.data,80)
    local rows=#v.rows;local quote=A.CraftQuote;local calls=0;A.CraftQuote=function(...)calls=calls+1;return quote(...)end
    v.tablePanel.scripts.OnMouseWheel(v.tablePanel,-100)
    eq(v.offset,80-rows);eq(v.rows[rows].data.recipe.id,80);check(v.rows[rows].data.profit<0);eq(#v.rows,rows);eq(A.craftCache,cache);eq(calls,0)
    v.previousPage.scripts.OnClick();check(v.offset<80-rows);v.nextPage.scripts.OnClick();eq(v.offset,80-rows)
    v.tablePanel.scripts.OnMouseWheel(v.tablePanel,100);eq(v.offset,0);eq(v.rows[1].data.recipe.id,1)
    A.CraftQuote=quote;eq(#T.calls(),0)
end)

test('full recipe sorting yields and unknown prices remain below real losses',function()
    reset();local list={};for i=1,300 do local r=raw(i,i%3==0 and 999 or 101);r.r={{201,30+i}};list[i]=r end;A.BuiltinRecipes={Alchemy=list}
    A.OpenSuite('Crafting');for _=1,1000 do if A.craftCatalogueJob.sorting then break end;A.CraftCatalogueWork(function()return true end)end
    local job=A.craftCatalogueJob;check(job and job.sorting)
    local passes=0;while A.craftCatalogueJob do passes=passes+1;A.CraftCatalogueWork(A.WorkBudget(2,1));check(passes<2000)end
    check(passes>1);A.RefreshSuite();eq(#A.suite.data,300)
    for i,r in ipairs(A.suite.data)do if i<=200 then check(r.profit<0)else check(r.profit==nil)end end
    eq(#T.calls(),0)
end)
reset()

test('completed craft results survive minute changes and expire when quality age actually changes',function()
    reset();A.BuiltinRecipes={Alchemy={raw(11)}}
    A.SaveQuality({maxAgeHours=1,fullScan=false,minDays=0,minSamples=0})
    view();local cache=A.craftCache;eq(#cache.rows,1)
    T.advance(120);A.RefreshSuite();finish();eq(A.craftCache,cache);eq(#T.calls(),0)
    T.advance(3481);A.RefreshSuite();finish();check(A.craftCache~=cache);eq(#A.craftCache.rows,0)
end)
