local T=...
local A,M,P,test,eq,check,choose=T.A,T.M,T.A.Profession,T.test,T.eq,T.check,T.choose
local function reset()
    A.CloseActionMenu();T.reset();T.bag(nil);A.Mailbox.job=nil;P.craftRun,P.importJob=nil,nil
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    M.history={};A.db.history={[M.scope]=M.history};A.db.lists={Default={}};M.listName='Default'
    A.options.conservative=false
end
local function drain()for _=1,2000 do A.BackgroundTick()end;A.RefreshSuite()end
local function option(text)
    check(A.actionMenu,'No menu open')
    for _,r in ipairs(A.actionMenu.rows)do if r:IsShown()and r:GetText()==text then return r end end
    error('Missing option '..text)
end
local function recipes()
    T.setupItem(201,1,7,1);M:Remember(T.key(201),'Cloth',100,100)
    A.BuiltinRecipes={}
    for i,name in ipairs({'Alchemy','Tailoring'})do
        local id=63000+i;T.setupItem(id,2,4,10);T.scan.item(id).requiredLevel=20;M:Remember(T.key(id),'Craft',1000,100)
        A.BuiltinRecipes[name]={{s=i,i=id,n=name..' craft',q=2,req=50,r={{201,2}}}}
    end
    P:Changed();A.OpenSuite('Crafting');drain()
end

test('craft dropdowns leave results unchanged until selection and retain level skill limits',function()
    reset();recipes();local f=A.suite;check(P:SetRecipeFilters({levelMin=0,levelMax=32,skillMin=0,skillMax=100},'Crafting'))
    A.RefreshSuite();drain();local saved=A.FeatureState().filters.craftRange;local cache=A.craftCache
    f.craftMode.scripts.OnClick();eq(A.craftCache,cache);check(not A.FeatureState().filters.craftProfitOnly)
    check(option('All margins').entry.selected);check(not option('All margins').enabled);choose('Profitable');drain()
    eq(A.FeatureState().filters.craftProfitOnly,true);check(f.craftMode.faDropdown)
    f.craftProfession.scripts.OnClick();eq(#f.data,2);choose('Tailoring');drain();eq(#f.data,1);eq(f.data[1].recipe.profession,'Tailoring')
    f.craftProfession.scripts.OnClick();choose('Alchemy');drain();eq(f.data[1].recipe.profession,'Alchemy')
    f.craftProfession.scripts.OnClick();choose('All professions');drain();eq(#f.data,2)
    eq(A.FeatureState().filters.craftRange,saved);eq(#T.calls(),0)
end)

test('recipe and craft DE dropdowns jump directly to any access mode without changing search',function()
    reset();A.OpenProfessions('Recipes');local v=A.professionPanel;v.mode='All';v.queryText='needle'
    v.modeButton.scripts.OnClick();eq(v.mode,'All');choose('Favorites');eq(v.mode,'Favorites');eq(v.queryText,'needle')
    v.modeButton.scripts.OnClick();choose('Missing');eq(v.mode,'Missing')
    A.OpenProfessions('Craft -> DE');v.craftDEMode='All recipes';v.queryText='robe'
    v.modeButton.scripts.OnClick();choose('Known alts');eq(v.craftDEMode,'Known alts');eq(v.queryText,'robe')
    v.modeButton.scripts.OnClick();choose('All recipes');eq(v.craftDEMode,'All recipes');eq(#T.calls(),0)
end)

test('scan and posting dropdowns change settings only and preserve busy transaction guards',function()
    reset();A.OpenSuite('Settings');local f=A.suite
    f.scanMode.scripts.OnClick();check(not A.scanMode);choose('Scan: Exhaustive');eq(A.scanMode,'detailed');check(not A.Scanner:Busy())
    f.scanMode.scripts.OnClick();choose('Scan: Market');check(not A.scanMode);check(not f.scanMode.faMenuAbove)
    A.OpenSuite('Selling');eq(f.durationIndex,1);eq(f.duration:GetText(),'Duration: 2h')
    f.duration.scripts.OnClick();check(option('2 hours').entry.selected)
    choose('24 hours');eq(f.durationIndex,3);eq(f.duration:GetText(),'Duration: 24h');check(f.duration.faMenuAbove)
    f.duration.scripts.OnClick();local row=option('2 hours');M.pending={};row.scripts.OnClick(row);eq(f.durationIndex,3);check(not A.actionMenu);M.pending=nil
    f.duration.scripts.OnClick();row=option('2 hours');M.job={};row.scripts.OnClick(row);eq(f.durationIndex,3);M.job=nil
    eq(#T.calls(),0)
end)

test('long dropdowns page every saved choice open at the selection and reuse bounded rows',function()
    reset();A.OpenSuite('Profiles');local v=A.suite.profilesUI;A.db.profileLibrary={}
    for i=1,25 do A.db.profileLibrary[string.format('Profile %02d',i)]={}end
    v.name:SetText('');v.names.scripts.OnClick();local menu=A.actionMenu;local registered=#UISpecialFrames
    eq(#menu.rows,12);choose('More choices');choose('More choices');choose('Profile 25');eq(v.name:GetText(),'Profile 25')
    v.names.scripts.OnClick();eq(A.actionMenu,menu);check(option('Profile 25').entry.selected);check(not option('More choices').enabled)
    choose('Previous choices');choose('Profile 11');eq(v.name:GetText(),'Profile 11');eq(#menu.rows,12);eq(#UISpecialFrames,registered)
    v.names.scripts.OnClick();menu.dismiss.scripts.OnClick();check(not A.actionMenu);eq(v.name:GetText(),'Profile 11')
    A.db.profileLibrary={};v.names.scripts.OnClick();check(not option('No saved profiles').enabled);A.CloseActionMenu();eq(#T.calls(),0)
end)

test('saved search dropdown can reload a same-name rule without overwriting it or querying the AH',function()
    reset();A.OpenSuite('Deals');local f=A.suite
    check(A.SaveDealRule('Discounts','cloth',70,12345,8));check(A.SaveDealRule('Weapons','sword',60,50000,2))
    f.ruleName:SetText('Discounts');f.ruleQuery:SetText('unsaved edit');local saved=A.FeatureState().rules.Discounts
    f.savedSearch.scripts.OnClick();eq(f.ruleQuery:GetText(),'unsaved edit');check(option('Discounts').entry.selected)
    choose('Discounts');eq(f.ruleQuery:GetText(),'cloth');eq(f.ruleMax:GetText(),'1.2345');eq(f.ruleTarget:GetText(),'8')
    f.savedSearch.scripts.OnClick();choose('Weapons');eq(f.ruleQuery:GetText(),'sword');eq(f.ruleTarget:GetText(),'2')
    eq(A.FeatureState().rules.Discounts,saved);eq(saved.query,'cloth');eq(#T.calls(),0)
end)

test('shopping dropdown selects existing lists and quantity semantics without creating or querying',function()
    reset();A.db.lists.Armor={{key=T.key(101),name='Vest',quantity=2,maximum=500}}
    A.db.lists.Materials={};A.OpenSuite('Shopping');local f=A.suite
    f.savedLists.scripts.OnClick();eq(M.listName,'Default');choose('Armor');eq(M.listName,'Armor');eq(f.listName:GetText(),'Armor');eq(M.view,'saved')
    f.savedLists.scripts.OnClick();choose('Materials');eq(M.listName,'Materials');eq(#M.rows,0)
    A.FeatureState().restock=false;f.restock.scripts.OnClick();choose('Restock target');eq(A.FeatureState().restock,true)
    f.restock.scripts.OnClick();choose('Buy amount');eq(A.FeatureState().restock,false);eq(#T.calls(),0)
end)

test('workbench DE sorting and report measures show and select the current mode',function()
    reset();A.OpenSuite('Workbench');local f=A.suite;f.workbenchMode='bags'
    f.workbenchModeButton.scripts.OnClick();choose('Recorded results');eq(f.workbenchMode,'results');eq(f.workbenchModeButton:GetText(),'Recorded results')
    f.workbenchModeButton.scripts.OnClick();choose('Bag gear');eq(f.workbenchMode,'bags')
    A.OpenSuite('Disenchant');A.sortField='profit';A.window.sort.scripts.OnClick();eq(A.sortField,'profit');choose('Return (%)');eq(A.sortField,'roi');eq(A.FeatureState().filters.deSort,'roi')
    A.OpenSuite('ProfitLoss');local v=f.profitLoss;v.mode='profit';v.accountSelection=nil
    v.scope.scripts.OnClick();choose('All recorded characters');eq(v.accountSelection,'all')
    v.scope.scripts.OnClick();choose('Current character');eq(v.accountSelection,nil)
    v.toggle.scripts.OnClick();choose('Cash flow');eq(v.mode,'cash');eq(v.toggle:GetText(),'Cash flow');eq(#T.calls(),0)
end)

test('account scope and transfer dropdowns select the named character and clear stale previews',function()
    reset();local primary=M.scope;local alt=primary:gsub('[^/]+$','Player-DropdownAlt')
    A.FeatureState().characterName='Main';A.db.features[alt]={interface=16001,characterName='Alt',ledger={}}
    A.OpenSuite('Accounts');local v=A.suite.accountsUI;v.selection='all'
    v.scope.scripts.OnClick();choose('Current character');eq(v.selection,primary)
    v.scope.scripts.OnClick();check(option('Current character').entry.selected);choose('Current market');eq(v.selection,'market')
    A.OpenSuite('AccountTransfers');local t=A.suite.accountTransfers;t.to=nil;A.transferPreview={}
    t.toButton.scripts.OnClick();eq(t.to,nil);choose(A.CharacterLabel(alt));eq(t.to,alt);eq(A.transferPreview,nil)
    t.fromButton.scripts.OnClick();choose(A.CharacterLabel(alt));eq(t.from,alt);check(not t.confirm.enabled);eq(#T.calls(),0)
end)

test('material source and sales view menu actions offer explicit choices instead of toggling',function()
    reset();A.OpenProfessions('Materials');local v=A.professionPanel;P:State().sourceMode='Best'
    v.options.scripts.OnClick();choose('Material sources');eq(P:State().sourceMode,'Best');choose('Buy materials');eq(P:State().sourceMode,'Buy')
    A.OpenProfessions('Sales');v.personalSales=false;v.actions[2].scripts.OnClick();eq(v.personalSales,false)
    choose('Personal sales');eq(v.personalSales,true);v.actions[2].scripts.OnClick();choose('Opportunities');eq(v.personalSales,false);eq(#T.calls(),0)
end)

test('dropdowns dismiss without applying and reject selections after character or state changes',function()
    reset();A.OpenSuite('Crafting');local f=A.suite;A.FeatureState().filters.craftProfitOnly=false
    f.craftMode.scripts.OnClick();local menu=A.actionMenu;local row=option('Profitable')
    f.craftMode.scripts.OnClick();check(not A.actionMenu);check(not A.FeatureState().filters.craftProfitOnly)
    f.craftMode.scripts.OnClick();menu:Hide();check(not A.actionMenu)
    f.craftMode.scripts.OnClick();row=option('Profitable');local scope=M.scope;M.scope=scope..'/changed'
    row.scripts.OnClick(row);M.scope=scope;check(not A.FeatureState().filters.craftProfitOnly)
    f.craftMode.scripts.OnClick();row=option('Profitable');T.reset();row.scripts.OnClick(row);check(not A.FeatureState().filters.craftProfitOnly)
    f.craftMode.scripts.OnClick();A.OpenSuite('Scan');check(not A.actionMenu);eq(#T.calls(),0)
end)
A.CloseActionMenu()
