local T=...
local A,M,P,test,eq,check=T.A,T.M,T.A.Profession,T.test,T.eq,T.check
local function reset()
    A.CloseActionMenu();T.reset();T.bag(nil);A.Mailbox.job=nil
    A.suiteDetached=false;A.WindowState('auction').detached=false
end
local function choose(text)
    local menu=A.actionMenu;check(menu and menu:IsShown(),'Menu did not open')
    for _,row in ipairs(menu.rows) do
        if row:IsShown() and row:GetText()==text then check(row.enabled,'Menu entry disabled: '..text);row.scripts.OnClick(row);return end
    end
    error('Missing menu destination: '..text)
end
test('essential AH tabs retain every secondary destination through More without queries',function()
    reset();A.OpenSuite('Home');local f=A.suite;local count=0
    for name,tab in pairs(f.tabs)do if tab:IsShown()then count=count+1;check(not f.secondaryTabs[name])end end
    eq(count,5);check(not f.tabs.Scan);check(f.moreTabs:IsShown());check(not f.tabs.Disenchant:IsShown())
    check(not f.tabs.History:IsShown());f.moreTabs.scripts.OnClick()
    local visible=0
    for _,row in ipairs(A.actionMenu.rows) do if row:IsShown() then visible=visible+1 end end
    eq(visible,2);A.CloseActionMenu()
    for _,name in ipairs({'Deals','Ledger'})do
        A.OpenSuite('Home');check(not f.tabs[name]:IsShown());f.moreTabs.scripts.OnClick();choose(name=='Ledger' and 'Accounting' or name)
        eq(f.tab,name=='Ledger' and 'GoldOverview' or name);check(not A.actionMenu);eq(f.moreTabs:GetText(),name=='Ledger' and 'Accounting' or name..' +')
    end
    eq(#T.calls(),0)
end)
test('two profession tabs retain nested enchanting and First Aid through the crafting dropdown',function()
    reset();A.OpenProfessions('Recipes');local v=A.professionPanel;local count=0
    for _,tab in pairs(v.tabs)do if tab:IsShown()then count=count+1 end end;eq(count,2);check(not v.tabs.Enchanting);check(not v.tabs.Recipes);check(not v.tools)
    for _,page in ipairs({'First Aid','Queue','Materials'})do check(not v.tabs[page])end
    v.tabs.Crafting.scripts.OnClick()
    A.suite.craftProfession.scripts.OnClick();choose('Enchanting')
    A.suite.craftNavigation.enchantingTabs.Disenchant.scripts.OnClick();eq(A.suite.tab,'Disenchant')
    A.suite.deNavigation.enchantingTabs['Craft -> DE'].scripts.OnClick();eq(v.page,'Craft -> DE')
    for _,page in ipairs({'Writs'})do v.tabs[page].scripts.OnClick();eq(v.page,page)end
    v.tabs.Crafting.scripts.OnClick();eq(A.suite.tab,'Crafting');local f=A.suite
    local filters=A.FeatureState().filters;filters.craftProfession='Alchemy';A.SetCraftResultMode(false)
    f.craftProfession.scripts.OnClick();local firstAid=0
    for _,row in ipairs(A.actionMenu.rows)do if row:IsShown()and row:GetText()=='First Aid'then firstAid=firstAid+1 end end
    eq(firstAid,1);choose('First Aid');eq(v.page,'First Aid');eq(f.tab,'Profession')
    check(v.modeButton:IsShown());eq(filters.craftProfession,'Alchemy')
    v.tabs.Crafting.scripts.OnClick();eq(f.tab,'Crafting');eq(filters.craftProfession,'Alchemy');eq(#T.calls(),0)
end)
test('profession action rows keep essentials and optional queue actions remain reachable',function()
    reset();A.OpenProfessions('Queue');local v=A.professionPanel
    check(v.actions[1]:IsShown());check(v.actions[2]:IsShown());check(v.actions[4]:IsShown())
    check(not v.actions[3]:IsShown());check(not v.actions[5]:IsShown())
    local original=P.PrepareDependencies;local prepared=0
    P.PrepareDependencies=function()prepared=prepared+1;return 2 end
    v.options.scripts.OnClick();choose('Queue intermediates');eq(prepared,1);check(not A.actionMenu)
    P.PrepareDependencies=original;eq(#T.calls(),0)
end)
test('navigation menus dismiss on outside click Escape hide and owner hide and reuse frames',function()
    reset();A.OpenSuite('Home');local f=A.suite
    f.moreTabs.scripts.OnClick();local menu=A.actionMenu;local n=#UISpecialFrames
    menu.dismiss.scripts.OnClick();check(not menu:IsShown());check(not A.actionMenu)
    f.moreTabs.scripts.OnClick();eq(A.actionMenu,menu);eq(#UISpecialFrames,n)
    local registered=false;for _,name in ipairs(UISpecialFrames)do if name=='ForeverAuctionMoreMenu'then registered=true end end;check(registered)
    menu:Hide();check(not A.actionMenu)
    f.moreTabs.scripts.OnClick();f:Hide();check(not menu:IsShown());check(not A.actionMenu)
    A.OpenSuite('Home');f.moreTabs.scripts.OnClick();A.OpenSuite('Scan');check(not menu:IsShown());eq(#T.calls(),0)
end)
test('menus and direct profession navigation cannot abandon a transaction review',function()
    reset();A.OpenProfessions('Queue');local v=A.professionPanel
    v.options.scripts.OnClick();local menu=A.actionMenu;local entry=menu.rows[2]
    M.pending={state='review'};entry.scripts.OnClick(entry)
    check(M.pending);eq(v.page,'Queue');check(not A.actionMenu)
    v.options.scripts.OnClick();A.suite.moreTabs.scripts.OnClick();P:SelectPage('Materials')
    check(not A.actionMenu);eq(v.page,'Queue');eq(A.suite.tab,'Profession');eq(#T.calls(),0);M.pending=nil
end)
test('floating and standalone views close menus and keep a single dock control',function()
    reset();A.OpenSuite('Home');A.suite.moreTabs.scripts.OnClick();check(A.SetSuiteDetached(true));check(not A.actionMenu)
    check(not A.suite.floatToggle:IsShown());check(A.auctionFloat.dock)
    check(A.SetSuiteDetached(false));check(A.suite.floatToggle:IsShown())
    A.ahOpen=false;A.OpenProfessions('Recipes');local v=A.professionPanel
    v.modeButton.scripts.OnClick();choose('Learned');eq(v.mode,'Learned')
    v.modeButton.scripts.OnClick();A.professionHost:Hide();check(not A.actionMenu)
    A.ahOpen=true;eq(#T.calls(),0)
end)
A.CloseActionMenu()
