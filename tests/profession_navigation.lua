local T=...
local A,M,P,test,eq,check=T.A,T.M,T.A.Profession,T.test,T.eq,T.check
local function reset()
    T.reset();T.bag(nil);A.Mailbox.job=nil
    A.suiteDetached=false;A.WindowState('auction').detached=false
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
    v.tabs['Craft -> DE'].scripts.OnClick();eq(v.page,'Craft -> DE')
    A.suite.tabs.Disenchant.scripts.OnClick();eq(A.suite.tab,'Disenchant');check(A.window:IsShown())
    A.suite.tabs.Crafting.scripts.OnClick();eq(A.suite.tab,'Profession');eq(v.page,'Craft -> DE')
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
