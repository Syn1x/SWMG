local T=...
local A,M,P,test,eq,check=T.A,T.M,T.A.Profession,T.test,T.eq,T.check
local function reset()
    T.reset();T.bag(nil);A.Mailbox.job=nil
    A.suiteDetached=false;A.WindowState('auction').detached=false;A.enchantingPage=nil
end
test('professions opens Crafting first then remembers the last profession view without queries',function()
    reset();A.OpenSuite('Home')
    local filters=A.FeatureState().filters;filters.craftMinimum=123;filters.craftProfession='Tailoring'
    A.suite.tabs.Crafting.scripts.OnClick();eq(A.suite.tab,'Crafting')
    local f=A.suite
    check(not f.craftNavigation.tabs.Enchanting);check(not f.craftNavigation.enchantingTabs.Disenchant:IsShown())
    f.craftProfession.scripts.OnClick();T.choose('Enchanting')
    f.craftNavigation.enchantingTabs.Disenchant.scripts.OnClick();eq(f.tab,'Disenchant')
    f.deNavigation.enchantingTabs['Craft -> DE'].scripts.OnClick()
    local v=A.professionPanel;eq(v.page,'Craft -> DE')
    A.OpenSuite('Home');f.tabs.Crafting.scripts.OnClick();eq(f.tab,'Profession');eq(v.page,'Craft -> DE')
    v.enchantingTabs.Disenchant.scripts.OnClick();eq(f.tab,'Disenchant')
    A.OpenSuite('Shopping');f.tabs.Crafting.scripts.OnClick();eq(f.tab,'Disenchant')
    eq(filters.craftMinimum,123);eq(filters.craftProfession,'Enchanting');eq(#T.calls(),0)
end)

test('profession navigation and compatibility routes cannot abandon a transaction review',function()
    reset();A.OpenProfessions('Cooldowns');local page=A.professionPanel.page
    M.pending={state='review'}
    A.suite.tabs.Crafting.scripts.OnClick();A.OpenSuite('Professions');A.SelectSuiteTab('Professions')
    A.professionPanel.tabs.Crafting.scripts.OnClick();A.OpenProfessions('Crafting')
    eq(A.suite.tab,'Profession');eq(A.professionPanel.page,page);check(M.pending);eq(#T.calls(),0)
    M.pending=nil
end)
test('profession parent and crafting remain usable in a popped-out suite after AH closure',function()
    reset();A.OpenSuite('Home');check(A.SetSuiteDetached(true));A.ahOpen=false
    A.OpenSuite('Professions');eq(A.suite.tab,'Crafting');check(A.suiteDetached)
    A.OpenProfessions('Writs');eq(A.professionPanel:GetParent(),A.suite.panels.Profession)
    A.OpenSuite('Home');A.SelectSuiteTab('Professions');eq(A.suite.tab,'Profession');eq(A.professionPanel.page,'Writs')
    eq(#T.calls(),0);A.ahOpen=true;check(A.SetSuiteDetached(false))
end)

test('standalone profession navigation keeps its view when the auction workspace is unavailable',function()
    reset();A.ahOpen=false;A.OpenProfessions('Gathering')
    local host,v=A.professionHost,A.professionPanel;check(host:IsShown())
    v.tabs.Crafting.scripts.OnClick();eq(v.page,'Gathering');check(host:IsShown())
    check(P.status:find('Open the auction house',1,true));check(not A.suiteDetached);eq(#T.calls(),0)
    A.ahOpen=true;A.OpenProfessions();eq(v:GetParent(),A.suite.panels.Profession)
    check(not P.craftNavigationMessage);check(not P.status)
end)

test('enchanting navigation groups both views and preserves profession filters',function()
    reset();A.OpenProfessions('Crafting')
    local f=A.suite;local filters=A.FeatureState().filters
    filters.craftProfession='Alchemy';filters.craftDEProfession='Tailoring';P:State().professionInfo.Alchemy={rank=225}
    f.craftProfession.scripts.OnClick();T.choose('Enchanting')
    f.craftNavigation.enchantingTabs.Disenchant.scripts.OnClick()
    eq(f.tab,'Disenchant');check(not f.tabs.Disenchant:IsShown())
    local nav=f.deNavigation
    check(not nav.tabs.Enchanting);check(nav.tabs.Crafting.enabled);check(not nav.enchantingTabs.Disenchant.enabled)
    check(nav.enchantingTabs['Craft -> DE']:IsShown());check(nav.enchantingTabs['Craft -> DE'].enabled)
    nav.enchantingTabs['Craft -> DE'].scripts.OnClick()
    local v=A.professionPanel
    eq(f.tab,'Profession');eq(v.page,'Craft -> DE');check(not v.tabs.Enchanting);check(v.tabs.Crafting.enabled)
    check(not v.enchantingTabs['Craft -> DE'].enabled);check(v.enchantingTabs.Disenchant.enabled)
    eq(filters.craftProfession,'Enchanting');eq(filters.craftDEProfession,'Tailoring')
    v.tabs.Writs.scripts.OnClick();check(not v.enchantingTabs.Disenchant:IsShown())
    v.tabs.Crafting.scripts.OnClick();eq(f.tab,'Crafting')
    check(f.craftNavigation.enchantingTabs['Craft -> DE']:IsShown())
    f.craftNavigation.enchantingTabs['Craft -> DE'].scripts.OnClick();eq(v.page,'Craft -> DE')
    v.enchantingTabs.Disenchant.scripts.OnClick();eq(f.tab,'Disenchant')
    A.OpenProfessions();eq(f.tab,'Disenchant')
    nav.tabs.Writs.scripts.OnClick();eq(v.page,'Writs');check(v.commerceTabs.Writs:IsShown())
    check(not v.enchantingTabs.Disenchant:IsShown())
    v.tabs.Crafting.scripts.OnClick()
    f.craftProfession.scripts.OnClick();T.choose('Alchemy')
    check(not f.craftNavigation.enchantingTabs.Disenchant:IsShown());check(not f.craftNavigation.enchantingTitle:IsShown())
    f.craftNavigation.enchantingTabs.Disenchant.scripts.OnClick();eq(f.tab,'Crafting')
    f.craftProfession.scripts.OnClick();T.choose('All professions')
    check(not f.craftNavigation.enchantingTabs['Craft -> DE']:IsShown())
    -- Favor uses its own displayed profession, not the regular craft filter.
    filters.craftProfession='Enchanting';filters.craftFavor=true;filters.craftFavorProfession='Alchemy'
    A.RefreshCraftingNavigation();check(not f.craftNavigation.enchantingTitle:IsShown())
    filters.craftFavorProfession='Enchanting';A.RefreshCraftingNavigation();check(f.craftNavigation.enchantingTitle:IsShown())
    filters.craftFavorProfession=nil;A.RefreshCraftingNavigation();check(not f.craftNavigation.enchantingTitle:IsShown())
    eq(#T.calls(),0)
end)

test('both enchanting navigation routes respect pending transactions',function()
    reset();A.OpenProfessions('Disenchant');local f=A.suite
    M.pending={state='waiting'};A.RefreshSuite()
    check(not f.deNavigation.enchantingTabs['Craft -> DE'].enabled)
    f.deNavigation.enchantingTabs['Craft -> DE'].scripts.OnClick()
    A.OpenProfessions('Enchanting');eq(f.tab,'Disenchant');check(M.pending)
    M.pending=nil;A.OpenProfessions('Craft -> DE')
    M.pending={state='quote'};A.RefreshProfessions()
    check(not A.professionPanel.enchantingTabs.Disenchant.enabled)
    A.professionPanel.enchantingTabs.Disenchant.scripts.OnClick()
    eq(f.tab,'Profession');eq(A.professionPanel.page,'Craft -> DE');check(M.pending)
    M.pending=nil;eq(#T.calls(),0)
end)

test('enchanting nested pages work offline and retain the shared refresh context',function()
    reset();A.OpenSuite('Home');check(A.SetSuiteDetached(true));A.ahOpen=false
    A.OpenProfessions('Enchanting');eq(A.suite.tab,'Disenchant');check(A.window:IsShown())
    local old=A.rows;A.rows={{key=T.key(101)}}
    eq(A.ListRefreshContext().label,'Disenchant');A.rows=old
    A.suite.deNavigation.enchantingTabs['Craft -> DE'].scripts.OnClick()
    eq(A.professionPanel.page,'Craft -> DE');check(A.suiteDetached)
    local v=A.professionPanel;local materials,preparing=v.refreshMaterials,v.listPreparing
    v.refreshMaterials,v.listPreparing={10940},false
    eq(A.ListRefreshContext().label,'Craft -> DE');v.refreshMaterials,v.listPreparing=materials,preparing
    A.professionPanel.enchantingTabs.Disenchant.scripts.OnClick()
    eq(A.suite.tab,'Disenchant');eq(A.window.progress,A.suite.progress)
    check(not A.suite.updateMarket.enabled);eq(#T.calls(),0)
    A.ahOpen=true;check(A.SetSuiteDetached(false))
end)
