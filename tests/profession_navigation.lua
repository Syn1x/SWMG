local T=...
local A,M,P,test,eq,check=T.A,T.M,T.A.Profession,T.test,T.eq,T.check
local function reset()
    T.reset();T.bag(nil);A.Mailbox.job=nil
    A.suiteDetached=false;A.WindowState('auction').detached=false;A.enchantingPage=nil
end
test('professions parent and nested crafting preserve filters and navigate without auction queries',function()
    reset();A.OpenSuite('Home')
    local filters=A.FeatureState().filters
    filters.craftMinimum=123;filters.craftProfession='Tailoring';filters.craftAll=true
    A.suite.tabs.Crafting.scripts.OnClick();eq(A.suite.tab,'Profession')
    local v=A.professionPanel;check(v:GetParent()==A.suite.panels.Profession);check(not A.suite.tablePanel:IsShown())
    v.tabs.Crafting.scripts.OnClick();eq(A.suite.tab,'Crafting');check(A.suite.tablePanel:IsShown())
    eq(A.FeatureState().filters,filters);eq(filters.craftMinimum,123);eq(filters.craftProfession,'Tailoring');check(filters.craftAll)
    A.suite.tabs.Crafting.scripts.OnClick();eq(A.suite.tab,'Profession')
    v.tabs.Enchanting.scripts.OnClick();eq(A.suite.tab,'Disenchant');check(A.window:IsShown())
    A.suite.deNavigation.enchantingTabs['Craft -> DE'].scripts.OnClick();eq(v.page,'Craft -> DE')
    v.enchantingTabs.Disenchant.scripts.OnClick();eq(A.suite.tab,'Disenchant');check(A.window:IsShown())
    A.suite.deNavigation.enchantingTabs['Craft -> DE'].scripts.OnClick();eq(A.suite.tab,'Profession');eq(v.page,'Craft -> DE')
    check(not A.window:IsShown());eq(#T.calls(),0)
end)
test('profession navigation and compatibility routes cannot abandon a transaction review',function()
    reset();A.OpenProfessions('Queue');local page=A.professionPanel.page
    M.pending={state='review'}
    A.suite.tabs.Crafting.scripts.OnClick();A.OpenSuite('Professions');A.SelectSuiteTab('Professions')
    A.professionPanel.tabs.Crafting.scripts.OnClick();A.OpenProfessions('Crafting')
    eq(A.suite.tab,'Profession');eq(A.professionPanel.page,page);check(M.pending);eq(#T.calls(),0)
    M.pending=nil
end)
test('profession parent and crafting remain usable in a popped-out suite after AH closure',function()
    reset();A.OpenSuite('Home');check(A.SetSuiteDetached(true));A.ahOpen=false
    A.OpenSuite('Professions');eq(A.suite.tab,'Profession')
    eq(A.professionPanel:GetParent(),A.suite.panels.Profession)
    A.professionPanel.tabs.Crafting.scripts.OnClick();eq(A.suite.tab,'Crafting');check(A.suiteDetached)
    A.SelectSuiteTab('Professions');eq(A.suite.tab,'Profession');eq(#T.calls(),0)
    A.ahOpen=true;check(A.SetSuiteDetached(false))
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
    filters.craftProfession='Alchemy';filters.craftDEProfession='Tailoring'
    f.craftNavigation.tabs.Enchanting.scripts.OnClick()
    eq(f.tab,'Disenchant');check(not f.tabs.Disenchant:IsShown())
    local nav=f.deNavigation
    check(not nav.tabs.Enchanting.enabled);check(not nav.enchantingTabs.Disenchant.enabled)
    check(nav.enchantingTabs['Craft -> DE']:IsShown());check(nav.enchantingTabs['Craft -> DE'].enabled)
    nav.enchantingTabs['Craft -> DE'].scripts.OnClick()
    local v=A.professionPanel
    eq(f.tab,'Profession');eq(v.page,'Craft -> DE');check(not v.tabs.Enchanting.enabled)
    check(not v.enchantingTabs['Craft -> DE'].enabled);check(v.enchantingTabs.Disenchant.enabled)
    eq(filters.craftProfession,'Alchemy');eq(filters.craftDEProfession,'Tailoring')
    v.tabs.Recipes.scripts.OnClick();check(not v.enchantingTabs.Disenchant:IsShown())
    v.tabs.Enchanting.scripts.OnClick();eq(v.page,'Craft -> DE')
    v.enchantingTabs.Disenchant.scripts.OnClick();eq(f.tab,'Disenchant')
    A.OpenProfessions();eq(f.tab,'Disenchant')
    nav.tabs.Writs.scripts.OnClick();eq(v.page,'Writs');check(v.commerceTabs.Writs:IsShown())
    check(not v.enchantingTabs.Disenchant:IsShown());eq(#T.calls(),0)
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
    local v=A.professionPanel;local rows,preparing=v.data,v.listPreparing;v.data={{key=T.key(101)}};v.listPreparing=false
    eq(A.ListRefreshContext().label,'Craft -> DE');v.data,v.listPreparing=rows,preparing
    A.professionPanel.enchantingTabs.Disenchant.scripts.OnClick()
    eq(A.suite.tab,'Disenchant');eq(A.window.progress,A.suite.progress)
    check(not A.suite.updateMarket.enabled);eq(#T.calls(),0)
    A.ahOpen=true;check(A.SetSuiteDetached(false))
end)
