local T = ...
local A,P,M,test,eq,check = T.A,T.A.Profession,T.M,T.test,T.eq,T.check
local function reset()
    OneForAll=nil;T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history}
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    P.craftRun,P.importJob,P.metadata,P.status,P.catalogue=nil,nil,nil,nil,nil
    A.options.conservative=false;A.options.includeAlts=false
    if A.professionPanel then A.professionPanel.craftDEMode=nil end
    T.setupItem(101,2,4,10);T.setupItem(102,2,2,10);T.scan.item(102).slot='INVTYPE_WEAPON'
    for id,amount in pairs({[201]=100,[10940]=1000,[10938]=4000}) do
        T.setupItem(id,1,7,1);M:Remember(T.key(id),'Material '..id,amount,200)
    end
    return P:State()
end
local function raw(id,item)
    return {s=id,i=item or 101,n='Catalogue vest '..id,q=2,req=25,r={{201,2,'Cloth'}}}
end
local function imported(id,known)
    return {id=id,itemID=101,key=T.key(101),link='item:101',name='Imported vest '..id,profession='Tailoring',
        ownerVerified=known,output=1,minimumOutput=1,reagents={{id=201,quantity=2}},at=time()}
end
local function alt(name,otherMarket)
    local scope=M.scope:match('^(.*)/[^/]+$')..'/'..name
    if otherMarket then scope='Different/Horde/'..name end
    local s={characterName=name,interface=select(4,GetBuildInfo()),recipes={},recipeBook={}}
    A.db.features[scope]=s;return s
end
local function finish()
    for _=1,3000 do A.BackgroundTick();if not P.craftDEJob then return P.craftDECache end end
    error('Expanded catalogue did not settle')
end
local function view()
    A.OpenProfessions('Craft -> DE');finish();return A.professionPanel
end
local function refresh() A.RefreshProfessions();return finish() end

test('unlearned catalogue covers every profession using saved prices without importing or querying auctions',function()
    local state=reset();A.BuiltinRecipes={Tailoring={raw(11)},Blacksmithing={raw(12,102)},Engineering={raw(13)},Leatherworking={raw(14)}}
    local v=view();eq(#v.data,4);check(P.craftDECache.summary.fullCatalogue);eq(P.craftDECatalogue.sourceCount,4)
    for _,q in ipairs(v.data)do eq(q.cost,200);check(q.deProfit>0);check(not P:OwnDECraft(q));check(not q.recipe.ownerVerified)end
    eq(next(state.recipes),nil);eq(next(state.recipeBook),nil);eq(#T.calls(),0)
    check(not A.BuiltinRecipes.Tailoring[1].reagents,'Bundled data was modified')
end)
test('catalogue combines spell and enchant IDs with current and alt ownership without duplicate results',function()
    local state=reset();local current=imported('|Henchant:11|h[Vest]|h',true)
    state.recipes[tostring(current.id)]=current;state.recipeBook[tostring(current.id)]=current
    local other=alt('Needle');other.recipes['11']=imported(11,true)
    A.BuiltinRecipes={Tailoring={raw(11),raw(12)}}
    local v=view();eq(#v.data,2);local q,selected
    for i,row in ipairs(v.data)do if row.recipe==current then q,selected=row,v.rows[i] end end
    check(q);eq(P:OwnDECraft(q),current)
    check(P:DECrafterText(q):find('Needle',1,true));check(P:DECrafterText(q):find('You know',1,true))
    selected.scripts.OnClick(selected);v.fields[1]:SetText('3');v.actions[4].scripts.OnClick()
    eq(state.craftQueue[1].recipeID,current.id);eq(state.craftQueue[1].count,3);eq(#T.calls(),0)
end)
test('alt recipes are searchable with inventory alts disabled and exclude other markets and clients',function()
    reset();local other=alt('Needle');other.recipes['11']=imported(11,true)
    alt('Foreign',true).recipes['12']=imported(12,true)
    local wrong=alt('OtherClient');wrong.interface=1;wrong.recipes['13']=imported(13,true)
    local v=view();eq(#v.data,1);eq(P:DECrafterText(v.data[1]),'Known by alt: Needle')
    v.rows[1].scripts.OnClick(v.rows[1]);check(not v.actions[4]:IsShown());check(not v.fields[1]:IsShown())
    check(not P:ActionReady(v,4));check(not P:QueueDECraft(v.data[1].recipe,1));eq(#P:State().craftQueue,0)
    v.modeButton.scripts.OnClick();T.choose('This character');finish();eq(v.modeButton:GetText(),'This character');eq(#v.data,0)
    v.modeButton.scripts.OnClick();T.choose('Known alts');finish();eq(v.modeButton:GetText(),'Known alts');eq(#v.data,1)
    v.modeButton.scripts.OnClick();T.choose('All recipes');finish();eq(v.modeButton:GetText(),'All recipes');eq(#v.data,1)
end)
test('all-recipe search matches recipe names professions output IDs and canonical spell IDs',function()
    reset();A.BuiltinRecipes={Tailoring={raw(11)},Engineering={raw(12,102)}}
    local v=view();local index=P.craftDECatalogue
    for _,case in ipairs({{'catalogue vest 11',11},{'tailoring',11},{'102',12},{'12',12}})do
        v.queryText=case[1];refresh();eq(#v.data,1);eq(v.data[1].recipe.id,case[2]);eq(P.craftDECatalogue,index)
    end
    v.queryText='absent';refresh();eq(#v.data,0);eq(#T.calls(),0)
end)
test('legacy output-only imports merge only when the catalogue identifies one identical recipe',function()
    local state=reset();local r=imported('item:101',true);state.recipes[r.id]=r
    A.BuiltinRecipes={Tailoring={raw(11)}}
    local v=view();eq(#v.data,1);eq(P:OwnDECraft(v.data[1]),r)
    A.BuiltinRecipes={Tailoring={raw(11),raw(12)}};refresh()
    eq(#v.data,3);local owned=0;for _,q in ipairs(v.data)do if P:OwnDECraft(q)then owned=owned+1 end end;eq(owned,1)
end)
test('catalogue never prices absent malformed ambiguous or incomplete ingredient data as free',function()
    reset();local rows={raw(11),raw(12),raw(13),raw(14),raw(15)}
    rows[2].r={};rows[3].r={{201,0}};rows[4].r={{202,2}};rows[5].c=0
    A.BuiltinRecipes={Tailoring=rows}
    eq(#view().data,1);eq(P.craftDECache.summary.missing,4)
    M:Remember(T.key(10938),'Essence',nil,0);refresh();eq(#A.professionPanel.data,0);eq(#T.calls(),0)
end)
test('non-DE outputs are skipped cheaply but catalogue level never substitutes for actual item level',function()
    reset();local r=raw(11);r.lv=99
    local white=raw(12,99901);white.q=1
    A.BuiltinRecipes={Tailoring={r,white}}
    local v=view();eq(#v.data,1);eq(v.data[1].item.level,10);eq(v.data[1].deNet,2052)
    eq(P.craftDECatalogue.sourceCount,2);eq(#P.craftDECatalogue.entries,1)
    local old=A.ItemYields[99901];A.ItemYields[99901]={{id=10940,expected=2}}
    T.setupItem(99901,1,4,10);P:Changed();refresh();eq(#v.data,2);A.ItemYields[99901]=old
end)
test('catalogue uses complete imported ingredients while keeping planning separate from current ownership',function()
    local state=reset();local r=imported(11,true);r.reagents[1].quantity=3;state.recipes['11']=r
    A.BuiltinRecipes={Tailoring={raw(11)}}
    local v=view();eq(v.data[1].cost,300);eq(P:OwnDECraft(v.data[1]),r)
    r.incomplete=true;P:Changed();refresh();eq(v.data[1].cost,200)
    check(not P:QueueDECraft(P:OwnDECraft(v.data[1]),1));eq(#state.craftQueue,0)
end)
test('catalogue details include ingredient quantities alt or request status faction skill and BoP restrictions',function()
    reset();local r=raw(11);r.side='A';r.ri=999;r.rn='Pattern: Vest'
    A.BuiltinRecipes={Tailoring={r}}
    local v=view();v.rows[1].scripts.OnClick(v.rows[1]);v.selected.item.bindType=1
    v.detailsExpanded=true;local detail=T.plain(P:Detail(v.selected,v));v.detailsExpanded=false
    for _,text in ipairs({'Request a crafter','Skill 25','2 x Cloth','Recipe faction: Alliance','Pattern: Vest',
        'crafter must be able to disenchant','fees / tips are not included'})do check(detail:find(text,1,true),text)end
    check(T.plain(v.rows[1].name:GetText()):find('Request: ',1,true));check(not v.actions[4]:IsShown())
end)
test('catalogue source loss falls back to imported books and reports limited coverage',function()
    local state=reset();state.recipeBook['12']=imported(12,false)
    A.BuiltinRecipes={Tailoring={raw(11)}};eq(#view().data,2)
    A.BuiltinRecipes=nil;refresh();eq(#A.professionPanel.data,1);check(not P.craftDECache.summary.fullCatalogue)
    check(A.professionPanel.status:GetText():find('Imports only',1,true))
end)
test('catalogue detects a source populated later without requiring a reload',function()
    reset();A.BuiltinRecipes={};eq(#view().data,0);check(not P.craftDECache.summary.fullCatalogue)
    A.BuiltinRecipes.Tailoring={raw(11)};refresh();eq(#A.professionPanel.data,1)
    table.insert(A.BuiltinRecipes.Tailoring,raw(12));refresh();eq(#A.professionPanel.data,2)
end)
test('catalogue multi-output recipes scale costs and DE value without inventing a minimum batch output',function()
    reset();local r=raw(11);r.c=3;A.BuiltinRecipes={Tailoring={r}}
    local q=view().data[1];eq(q.cost,200);eq(q.quantity,3);eq(q.deNet,6156)
    local batch,why=P:CraftDEBatch(q,true);check(not batch);eq(why,'output')
end)
test('metadata arriving during analysis does not cancel the catalogue or restart the active pass',function()
    reset();local list={};for i=1,500 do list[i]=raw(i,99901)end
    A.BuiltinRecipes={Tailoring=list};A.OpenProfessions('Craft -> DE')
    for _=1,1000 do
        A.BackgroundTick();local job=P.craftDEJob
        if job and job.catalogue.phase=='ready' and job.cursor>2 then break end
    end
    local job=P.craftDEJob;check(job and job.summary.loading>0)
    T.setupItem(99901,2,4,10);A.itemDataRevision=(A.itemDataRevision or 0)+1;A.RefreshProfessions();eq(P.craftDEJob,job)
    finish();eq(#A.professionPanel.data,25);eq(P.craftDECache.summary.priced,500);eq(P.craftDECache.summary.loading,0)
    local cache=P.craftDECache;for _=1,20 do A.RefreshProfessions();A.BackgroundTick()end;eq(P.craftDECache,cache)
    eq(#T.calls(),0)
end)
test('large catalogue gathering and quoting are budgeted visible-only and absent from saved recipe data',function()
    local state=reset();local list={};for i=1,1500 do list[i]=raw(i)end
    A.BuiltinRecipes={Tailoring=list};A.OpenProfessions('Craft -> DE')
    A.CraftDEWork(function()return true end);local job=P.craftDEJob
    check(job.catalogue.sourceCount<=128);check(job.catalogue.phase~='ready')
    local before=job.catalogue.sourceCount;P:SelectPage('Recipes');for _=1,20 do A.BackgroundTick()end;eq(job.catalogue.sourceCount,before)
    P:SelectPage('Craft -> DE');finish();eq(#A.professionPanel.data,25);eq(P.craftDECache.summary.priced,1500)
    eq(next(state.recipes),nil);eq(next(state.recipeBook),nil);eq(#T.calls(),0)
end)
test('packed recipe decoding preserves optional fields reagent counts and quoted names',function()
    reset()
    local fields={'11','101','Tailor\'s "Vest"','','2','25','202','Pattern: Vest','A','201','3','Fine, woven cloth'}
    local r=P:DecodeDERecipe(table.concat(fields,'\t'))
    eq(r.s,11);eq(r.i,101);eq(r.n,fields[3]);eq(r.c,nil);eq(r.q,2);eq(r.req,25);eq(r.ri,202);eq(r.rn,fields[8]);eq(r.side,'A')
    eq(#r.r,1);eq(r.r[1][1],201);eq(r.r[1][2],3);eq(r.r[1][3],fields[12])
    check(not P:DecodeDERecipe('11\t101'));check(not P:DecodeDERecipe(table.concat(fields,'\t')..'\tbroken'))
    fields[4]='unknown';check(not P:DecodeDERecipe(table.concat(fields,'\t')))
end)
test('bundled dataset loads as packed rows without starting analysis or touching saved state',function()
    reset();local namespace={};assert(loadfile('SWMG/BuiltinRecipes.lua'))('SWMG',namespace)
    check(namespace.BuiltinRecipes and namespace.BuiltinRecipeVersion);check(not namespace.db);check(not P.craftDEJob)
    local count,professions=0,0
    for _,rows in pairs(namespace.BuiltinRecipes)do
        professions=professions+1;for _,row in ipairs(rows)do check(type(row)=='string');count=count+1 end
    end
    eq(count,2176);eq(professions,8);eq(#T.calls(),0)
end)
test('built-in catalogue produces real recipe plans with OneForAll disabled or inaccessible',function()
    local state=reset();A.BuiltinRecipes=T.builtinRecipes
    OneForAll=setmetatable({},{__index=function()error('Read external addon')end})
    T.setupItem(4343,2,4,10)
    for id,value in pairs({[2996]=100,[2320]=10})do T.setupItem(id,1,7,1);M:Remember(T.key(id),'Material '..id,value,200)end
    A.OpenProfessions('Craft -> DE');local v=A.professionPanel;v.queryText='3914';A.RefreshProfessions();finish()
    eq(#v.data,1);eq(v.data[1].name,'Brown Linen Pants');eq(v.data[1].cost,210);eq(v.data[1].deNet,2052);eq(v.data[1].deProfit,1842)
    eq(P.craftDECatalogue.sourceCount,2176);eq(#P.craftDECatalogue.entries,1313);check(not P:OwnDECraft(v.data[1]))
    eq(next(state.recipes),nil);eq(next(state.recipeBook),nil);eq(#T.calls(),0)
    OneForAll=nil;local cached=P.craftDECache;A.RefreshProfessions();eq(P.craftDECache,cached)
    check(v.status:GetText():find('Built-in catalogue',1,true))
end)
test('craft DE applies recipe access before choosing the top 25 including unlearned losses',function()
    local state=reset();local list={}
    for i=1,40 do local r=raw(i);r.r={{201,30+i,'Cloth'}};list[i]=r end
    A.BuiltinRecipes={Tailoring=list};local own=imported(99,true);own.reagents={{id=201,quantity=100}}
    state.recipes['99']=own
    local v=view();eq(#v.data,25);eq(P.craftDECache.summary.priced,41)
    check(v.data[1].deProfit<0);check(not P:OwnDECraft(v.data[1]))
    v.craftDEMode='This character';refresh();eq(#v.data,1);eq(v.data[1].recipe,own);check(v.data[1].deProfit<0)
    eq(#T.calls(),0)
end)
reset()
