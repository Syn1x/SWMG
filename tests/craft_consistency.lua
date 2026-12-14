local T=...
local A,M,P,F,test,eq,check,choose=T.A,T.M,T.A.Profession,T.scan,T.test,T.eq,T.check,T.choose
local primary=M.scope
local function reset()
    M.scope=primary;A.CloseActionMenu();T.reset();T.bag(nil);A.Mailbox.job=nil
    M.history={};A.db.history={[M.scope]=M.history};A.options.conservative=false
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    P.craftRun,P.importJob,P.metadata,P.status=nil,nil,nil,nil;A.BuiltinRecipes={}
    for _,r in ipairs({{201,100},{10940,1000},{10938,4000}})do
        T.setupItem(r[1],1,7,1);M:Remember(T.key(r[1]),'Material',r[2],200)
    end
    P:Changed()
end
local function recipe(n,profession,skill,level,cost)
    local id=64000+n;T.setupItem(id,2,4,10);F.item(id).requiredLevel=level or 20;F.item(id).maxStack=1
    M:Remember(T.key(id),'Craft '..n,1000,100)
    A.BuiltinRecipes[profession]=A.BuiltinRecipes[profession] or {}
    table.insert(A.BuiltinRecipes[profession],{s=n,i=id,n='Craft '..n,c=1,q=2,req=skill,r={{201,cost or 2}}})
end
local function finish(page)
    for _=1,4000 do
        A.BackgroundTick()
        if page=='Crafting' and not A.craftCatalogueJob then return A.craftCache end
        if page~='Crafting' and not P.craftDEJob then return P.craftDECache end
    end
    error('Crafting view did not finish')
end
local function view(page)
    if page=='Crafting' then A.OpenSuite('Crafting')else A.OpenProfessions('Craft -> DE')end
    return finish(page)
end
local function refresh(page)
    if page=='Crafting' then A.RefreshSuite()else A.RefreshProfessions()end
    return finish(page)
end
local function limits(page,values)
    values=values or {};for _,key in ipairs({'levelMin','levelMax','skillMin','skillMax'})do values[key]=values[key] or 0 end
    check(P:SetRecipeFilters(values,page))
end
local function contains(text,part)check(text:find(part,1,true),'Missing '..part..' in '..text)end

test('craft DE profession dropdown filters before top 25 and quotes only matching recipes',function()
    reset();for i=1,30 do recipe(i,'Blacksmithing',100,20,1)end
    recipe(31,'Tailoring',50,20);recipe(32,'Tailoring',50,20);view()
    local v=A.professionPanel;local cache=P.craftDECache;v.professionFilter.scripts.OnClick();eq(P.craftDECache,cache)
    local quote=P.CraftDEQuote;local quotes=0;P.CraftDEQuote=function(self,...)quotes=quotes+1;return quote(self,...)end
    choose('Tailoring');local filtered=finish();P.CraftDEQuote=quote
    eq(#filtered.rows,2);eq(quotes,2);eq(P:CraftDEProfession(),'Tailoring');eq(v.professionFilter:GetText(),'Tailoring')
    eq(filtered.rows[1].recipe.profession,'Tailoring');eq(#filtered.summary.professions,2)
    v.professionFilter.scripts.OnClick();choose('All professions');eq(#finish().rows,25);eq(#T.calls(),0)
end)

test('craft DE profession composes with saved access search and level skill caps',function()
    reset();recipe(1,'Tailoring',50,20);recipe(2,'Tailoring',150,20);recipe(3,'Tailoring',50,40);recipe(4,'Blacksmithing',50,20)
    limits('Craft -> DE',{levelMax=32,skillMax=100});check(P:SetCraftDEProfession('Tailoring'))
    view();eq(#P.craftDECache.rows,1);local v=A.professionPanel
    v.query:SetText('Craft 1');v.searchButton.scripts.OnClick();finish();eq(A.FeatureState().filters.craftDEQuery,'Craft 1')
    v.modeButton.scripts.OnClick();choose('Known alts');eq(#finish().rows,0)
    A.OpenProfessions('Recipes');A.OpenProfessions('Craft -> DE');finish()
    eq(v.craftDEMode,'Known alts');eq(v.query:GetText(),'Craft 1');eq(P:CraftDEProfession(),'Tailoring');eq(P:CraftDEFilters().levelMax,32)
    v.modeButton.scripts.OnClick();choose('All recipes');eq(#finish().rows,1);eq(#T.calls(),0)
end)

test('changing craft DE profession cancels obsolete work without showing previous rows',function()
    reset();for i=1,300 do recipe(i,i%2==0 and 'Tailoring' or 'Blacksmithing',50,20)end
    view();P:SetCraftDEProfession('Tailoring');local rows,_,pending=P:CraftDERows();check(pending);eq(#rows,0)
    local old=P.craftDEJob;A.CraftDEWork(A.WorkBudget(1,1),true)
    P:SetCraftDEProfession('Blacksmithing');rows,_,pending=P:CraftDERows();check(pending);eq(#rows,0);check(P.craftDEJob~=old)
    for _,r in ipairs(finish().rows)do eq(r.recipe.profession,'Blacksmithing')end
    local saved=P:CraftDEProfession();M.pending={};check(not P:SetCraftDEProfession('Tailoring'));eq(P:CraftDEProfession(),saved);M.pending=nil
    check(not P:SetCraftDEProfession({}));eq(#T.calls(),0)
end)

test('on-demand craft DE honors saved profession query and access after market preloading',function()
    reset();recipe(1,'Tailoring',50);recipe(2,'Blacksmithing',50);P:SetCraftDEProfession('Tailoring')
    A.FeatureState().filters.craftDEQuery='Craft 1';A.SaveViewChoice('craftDEAccess','All recipes');A.OpenSuite('Scan')
    F.start({{itemKey=T.key(201),minPrice=100,totalQuantity=100},{itemKey=T.key(10940),minPrice=1000,totalQuantity=100},
        {itemKey=T.key(10938),minPrice=4000,totalQuantity=100}},'summary')
    for _=1,4000 do A.BackgroundTick();if not A.tabPreload and not A.HistoryPending()then break end end
    check(not P.craftDECache);view()
    local cache=P.craftDECache;check(cache);eq(#cache.rows,1);eq(cache.rows[1].recipe.id,1)
    view();eq(P.craftDECache,cache)
    eq(A.professionPanel.query:GetText(),'Craft 1');eq(#T.calls(),1)
end)

test('both empty crafting views explain skill and level exclusions for the selected profession',function()
    for _,page in ipairs({'Crafting','Craft -> DE'})do
        reset();recipe(1,'Tailoring',150,40);for i=2,35 do recipe(i,'Blacksmithing',1,1)end
        if page=='Crafting' then A.FeatureState().filters.craftProfession='Tailoring'else P:SetCraftDEProfession('Tailoring')end
        GetProfessions=function()return 1 end;GetProfessionInfo=function()return 'Tailoring',nil,100,300,nil,nil,197 end
        limits(page,{mySkills=true});local cache=view(page);eq(#cache.rows,0)
        local text=P:RecipeEmptyText(cache.summary,false);contains(text,'above your skill');check(not text:find('other professions',1,true))
        limits(page,{levelMax=32});cache=refresh(page);contains(P:RecipeEmptyText(cache.summary,false),'outside level limits')
        if page=='Crafting' then contains(A.suite.empty:GetText(),'outside level limits')else contains(A.professionPanel.empty:GetText(),'outside level limits')end
        eq(#T.calls(),0)
    end
end)

test('empty crafting views distinguish missing prices unknown requirements and unavailable profession skills',function()
    for _,page in ipairs({'Crafting','Craft -> DE'})do
        reset();recipe(1,'Tailoring',nil,20);limits(page,{skillMax=100});local cache=view(page)
        contains(P:RecipeEmptyText(cache.summary,false),'unknown requirements')
        limits(page,{mySkills=true});cache=refresh(page);contains(P:RecipeEmptyText(cache.summary,false),'profession skill unavailable')
        limits(page);M.history={};A.db.history={[M.scope]=M.history};A.historyRevision=(A.historyRevision or 0)+1;P:Changed()
        cache=refresh(page);eq(#cache.rows,page=='Crafting' and 1 or 0);if page=='Crafting' then check(cache.rows[1].profit==nil)end;contains(P:RecipeEmptyText(cache.summary,false),'missing saved prices');eq(#T.calls(),0)
    end
end)

test('empty result explanations identify access search and minimum-profit filters',function()
    reset();recipe(1,'Tailoring',50,20,30);A.FeatureState().filters.craftProfitOnly=true
    local cache=view('Crafting');eq(#cache.rows,0);contains(A.suite.empty:GetText(),'below minimum profit');contains(A.suite.empty:GetText(),'All margins')
    A.FeatureState().filters.crafting='no-match';cache=refresh('Crafting');contains(A.suite.empty:GetText(),'outside search')
    A.SaveViewChoice('craftDEAccess','This character');view();contains(A.professionPanel.empty:GetText(),'outside recipe access')
    eq(#T.calls(),0)
end)

test('dropdown preferences survive feature reload and stay isolated between characters',function()
    reset();A.db.lists={Default={},Cloth={}};A.SaveViewChoice('savedList','Cloth');A.SaveViewChoice('scanMode','bulk')
    A.SaveViewChoice('craftDEAccess','Known alts');A.SaveViewChoice('recipeMode','Favorites');A.SaveViewChoice('historyPartial',false)
    A.SaveViewChoice('duration',3);P:SetCraftDEProfession('Tailoring');A.features=nil;A.InitFeatures()
    eq(A.scanMode,'bulk');eq(M.listName,'Cloth');eq(A.ViewChoice('historyPartial',true),false);eq(A.SellProfile(T.key(101)).duration,3)
    A.OpenProfessions('Recipes');eq(A.professionPanel.mode,'Favorites');A.OpenProfessions('Craft -> DE');eq(A.professionPanel.craftDEMode,'Known alts')
    local original=A.FeatureState();local other=primary:gsub('[^/]+$','Player-PreferenceAlt');M.scope=other;A.InitFeatures()
    eq(A.scanMode,nil);eq(M.listName,'Default');eq(A.ViewChoice('historyPartial',true),true);eq(P:CraftDEProfession(),nil)
    A.OpenProfessions('Craft -> DE');eq(A.professionPanel.craftDEMode,'All recipes');P:SetCraftDEProfession('Blacksmithing')
    M.scope=primary;A.InitFeatures();A.OpenProfessions('Craft -> DE');eq(P:CraftDEProfession(),'Tailoring');eq(A.FeatureState(),original);eq(#T.calls(),0)
end)

test('view preference validation handles false defaults missing records and corrupt saved choices',function()
    reset();eq(A.ViewChoice('historyPartial',true),true);check(A.SaveViewChoice('historyPartial',false));eq(A.ViewChoice('historyPartial',true),false)
    check(not A.SaveViewChoice('duration',4));check(not A.SaveViewChoice('scanMode','targeted'));check(not A.SaveViewChoice('arbitrary','data'))
    A.FeatureState().filters.views={historyPartial='false',duration=0/0,savedList='Deleted',craftDEAccess='bad',pnlScope='absent'}
    eq(A.ViewChoice('historyPartial',true),true);eq(A.ViewChoice('duration',2),2);eq(A.ViewChoice('craftDEAccess','All recipes'),'All recipes')
    eq(A.ViewChoice('pnlScope','character'),'character');A.InitFeatures();eq(M.listName,'Default')
    A.FeatureState().filters.views='bad';eq(A.ViewChoice('historyPartial',true),true);check(A.SaveViewChoice('duration',1));eq(A.ViewChoice('duration'),1)
end)

test('chart dropdown choices persist when opening another item and keep automatic basis as the default',function()
    reset();T.archivePrice(1000);A.OpenSuite('History');A.ShowPriceHistory({key=T.key(101),name='Item'})
    local v=A.suite.itemView;v.basisButton.scripts.OnClick();choose('Catalogue starting');v.partialButton.scripts.OnClick();choose('Complete scans only')
    v.back.scripts.OnClick();A.ShowPriceHistory({key=T.key(201),name='Material'})
    -- This material has only a detailed price. Show it without overwriting
    -- the user's choice for the next item that has catalogue prices.
    eq(v.basis,'unit');eq(v.points[1].price,100);eq(v.includePartial,false);check(not v.autoBasis)
    eq(A.ViewChoice('historyBasis'),'starting')
    T.archivePrice(900,{key=T.key(201),checked=false,browsePrice=903,method='summary'})
    A.ShowPriceHistory({key=T.key(201),name='Material'});eq(v.basis,'starting');eq(v.points[1].price,903)
    A.SaveViewChoice('historyBasis',nil);A.ShowPriceHistory({key=T.key(101),name='Item'});eq(v.basis,'unit')
end)

test('view restoration reloads saved selectors without applying profiles or sending transactions',function()
    reset();A.db.profileLibrary={Saved={}};A.db.lists={Default={},Cloth={}}
    check(A.SaveDealRule('Cloth','linen',70,1000,2))
    for key,value in pairs({savedProfile='Saved',savedSearch='Cloth',workbenchMode='results',pnlMode='cash',pnlScope='market',accountScope='character',duration=3})do A.SaveViewChoice(key,value)end
    A.OpenSuite('Profiles');eq(A.suite.profilesUI.name:GetText(),'Saved');check(not A.profilePreview)
    A.OpenSuite('Deals');eq(A.suite.ruleQuery:GetText(),'linen');A.OpenSuite('Workbench');eq(A.suite.workbenchMode,'results')
    A.OpenSuite('ProfitLoss');eq(A.suite.profitLoss.mode,'cash');eq(A.suite.profitLoss.accountSelection,'market')
    A.OpenSuite('Accounts');eq(A.suite.accountsUI.selection,'market');A.OpenSuite('Selling');eq(A.suite.durationIndex,3)
    A.FeatureState().profiles[A.Key(T.key(101))]={floor=0,duration=1};eq(A.SellProfile(T.key(101)).duration,1)
    A.OpenAccountChart('all',7);eq(A.suite.profitLoss.accountSelection,'all');eq(A.suite.profitLoss.days,7);eq(A.ViewChoice('pnlScope'),'market')
    check(not M.pending);eq(#T.calls(),0)
end)
M.scope=primary;A.CloseActionMenu();GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
