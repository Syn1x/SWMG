local T=...
local A,M,P,test,eq,check=T.A,T.M,T.A.Profession,T.test,T.eq,T.check
local function reset()
    A.CloseActionMenu();T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history}
    P.revision=(P.revision or 0)+1;P.recipeViewCache=nil;P.catalogue,P.importJob,P.metadata,P.craftRun=nil,nil,nil,nil
    if A.professionPanel then A.professionPanel.advancedPages=nil;A.professionPanel.detailsExpanded=false end
    A.suiteDetached=false;A.WindowState('auction').detached=false
    A.ahOpen=true;A.features=nil;A.InitFeatures()
end
local function recipe(id)
    T.setupItem(101,2,4,10);T.setupItem(10940,1,7,1)
    M:Remember(T.key(101),'Vest',1000,100);M:Remember(T.key(10940),'Dust',100,100)
    local r={id=id,itemID=101,key=T.key(101),link='item:101',name='Recipe '..id,profession='Tailoring',
        ownerVerified=true,at=time(),output=1,minimumOutput=1,reagents={{id=10940,quantity=2}}}
    P:State().recipes[tostring(id)]=r;P:Observe(r);P:Changed();return r
end
local function choose(text)
    local menu=A.actionMenu;check(menu and menu:IsShown())
    for _,b in ipairs(menu.rows)do if b:IsShown()and b:GetText()==text then
        check(b.enabled,'Disabled menu item '..text);b.scripts.OnClick(b);return
    end end
    error('Missing option '..text)
end

test('Crafting has consistent profession navigation and directly accessible material controls without live queries',function()
    reset();recipe(1);A.OpenSuite('Crafting');local f=A.suite
    check(f.craftNavigation);check(not f.craftFind:IsShown());check(not f.craftPriceAll:IsShown());check(not f.craftImport:IsShown())
    A.SelectItemRow(f.data[1]);f.craftCount:SetText('3');f.craftCount.scripts.OnTextChanged(f.craftCount,true);A.RefreshSuite();f.craftOptions.scripts.OnClick();for _,b in ipairs(A.actionMenu.rows)do if b:IsShown()then check(b:GetText()~='Add to queue')end end;A.CloseActionMenu()
    check(not f.craftQueueAdd and not f.craftShop:IsShown() and not f.craftPriceCheck:IsShown())
    eq(f.tab,'Crafting');eq(f.craftMaterials.plan.crafts,3)
    for _,page in ipairs({'Craft -> DE','Writs'})do
        A.OpenSuite('Crafting')
        if page=='Craft -> DE' then
            f.craftProfession.scripts.OnClick();choose('Enchanting')
            f.craftNavigation.enchantingTabs[page].scripts.OnClick()
        else f.craftNavigation.tabs[page].scripts.OnClick() end
        eq(A.professionPanel.page,page)
    end
    check(not f.craftNavigation.tools);check(not f.craftNavigation.tabs.Queue);check(not f.craftNavigation.tabs.Materials)
    A.FeatureState().filters.craftProfession=nil;A.OpenSuite('Crafting');A.SelectItemRow(f.data[1]);M.pending={state='review'};f.craftOptions.scripts.OnClick()
    check(not A.actionMenu);M.pending=nil;eq(#T.calls(),0)
end)

test('recipe settings are progressive and unsaved values survive toggles and background refreshes',function()
    reset();recipe(2);A.OpenProfessions('Recipes');local v=A.professionPanel
    check(v.importRecipes:IsShown());check(not v.fields[1]:IsShown());check(not v.actions[1].enabled)
    v.rows[1].scripts.OnClick(v.rows[1]);check(not v.fields[1]:IsShown());check(not v.fields[2]:IsShown())
    v.options.scripts.OnClick();choose('Recipe settings');check(v.fields[1]:IsShown());check(v.fields[4]:IsShown())
    v.fields[1]:SetText('Trainer in town');v.fields[2]:SetText('12');v.fields[3]:SetText('2s 5c');v.fields[4]:SetText('7')
    v.options.scripts.OnClick();choose('Hide recipe settings');check(not v.fields[2]:IsShown())
    for _=1,10 do A.RefreshProfessions()end
    v.options.scripts.OnClick();choose('Recipe settings');eq(v.fields[1]:GetText(),'Trainer in town');eq(v.fields[2]:GetText(),'12')
    check(v.actions[3]:IsShown());v.actions[3].scripts.OnClick();eq(P:State().recipeNotes['2'],'Trainer in town')
    local rule=P:State().craftRestock['2'];eq(rule.target,12);eq(rule.minimum,205);eq(rule.cap,7)
    v.fields[1]:SetText('Unsaved change');v.fields[4]:SetText('-1');v.actions[3].scripts.OnClick()
    eq(P:State().recipeNotes['2'],'Trainer in town');eq(P:State().craftRestock['2'],rule)
    eq(#T.calls(),0)
end)

test('profession scrolling retains the selected recipe and does not jump when settings expand',function()
    reset();for id=1,28 do recipe(id)end;A.OpenProfessions('Recipes');local v=A.professionPanel
    eq(v.visibleRows,15);P:ScrollList(v,13);eq(v.offset,13)
    v.rows[15].scripts.OnClick(v.rows[15]);local selected=v.selected;eq(v.visibleRows,15)
    v.options.scripts.OnClick();choose('Recipe settings');eq(v.visibleRows,12)
    eq(v.offset,13);eq(v.selected.recipe.id,selected.recipe.id)
    check(not v.previousPage:IsShown());check(not v.nextPage:IsShown());check(v.writScroll:IsShown())
    P:ScrollList(v,0);eq(v.selected.recipe.id,selected.recipe.id);eq(v.offset,0)
    check(v.fields[1]:IsShown());eq(#T.calls(),0)
end)


test('retired queue links open their direct pages and ignore older saved entries',function()
    reset()
    local s=P:State()
    s.sellingQueue={{id=1}};s.repostQueue={{auctionID=1}};s.craftQueue={{recipeID=1,count=5}}
    A.OpenSuite('SellQueue');eq(A.suite.tab,'Selling');check(not A.suite.panels.SellQueue)
    A.OpenSuite('Repost');eq(A.suite.tab,'My Auctions');check(not A.suite.panels.Repost)
    for _,page in ipairs({'Queue','Materials','Transfers'})do A.OpenProfessions(page);eq(A.suite.tab,'Crafting')end
    A.OpenSuite('Home');eq(#A.suite.home.cards,3);A.suite.home.tasks[2].scripts.OnClick();eq(A.suite.tab,'Selling')
    eq(#T.calls(),0);check(not M.pending)
end)

test('pages without filtering hide search controls and row actions stay unavailable without a selection',function()
    reset();A.OpenProfessions('Recipes');local v=A.professionPanel
    for _,page in ipairs({'Cooldowns','Restock','Leveling','Gathering'})do
        A.OpenProfessions(page);check(not v.query:IsShown());check(not v.searchButton:IsShown())
    end
    for _,page in ipairs({'Recipes','Craft -> DE','Sales','Groups','Services'})do
        A.OpenProfessions(page);check(v.query:IsShown());check(v.searchButton:IsShown())
    end
    A.OpenProfessions('Recipes');check(not v.actions[1].enabled);v.actions[1].scripts.OnClick();eq(P:State().craftQueue,nil)
    v.options.scripts.OnClick();local favorite
    for _,b in ipairs(A.actionMenu.rows)do if b:IsShown()and b:GetText()=='Favorite'then favorite=b end end
    check(favorite and not favorite.enabled);favorite.scripts.OnClick(favorite);eq(P:State().craftQueue,nil)
    A.OpenProfessions('Services');check(v.actions[2]:IsShown());check(not v.actions[1]:IsShown());check(not v.actions[2].enabled)
    eq(#T.calls(),0)
end)

test('selling group stock limits retain entered values through collapsed editing',function()
    reset();A.OpenProfessions('Groups');local v=A.professionPanel
    check(v.fields[4]:IsShown());check(not v.fields[5]:IsShown());eq(v.visibleRows,12)
    v.options.scripts.OnClick();choose('Stock limits');eq(v.visibleRows,10);check(v.fields[8]:IsShown())
    v.fields[1]:SetText('Small stacks');v.fields[5]:SetText('33');v.fields[6]:SetText('4')
    v.options.scripts.OnClick();choose('Hide stock limits');v.fields[1].scripts.OnEnterPressed(v.fields[1])
    eq(v.fields[5]:GetText(),'33');v.actions[1].scripts.OnClick();local group=P:State().sellGroups['Small stacks']
    check(group);eq(group.cap,33);eq(group.keep,4);eq(#T.calls(),0)
end)

test('Crafting options preserve gold silver copper filters and menu transaction guards',function()
    reset();recipe(1);A.OpenSuite('Crafting');local f=A.suite;f.craftAdvanced:Hide()
    f.craftOptions.scripts.OnClick();choose('Minimum profit');check(f.craftAdvanced:IsShown())
    local boxes=f.craftProfitInputs;boxes[1]:SetText('0');boxes[2]:SetText('2');boxes[3]:SetText('5');f.craftApply.scripts.OnClick()
    eq(A.FeatureState().filters.craftMinimum,205)
    f.craftOptions.scripts.OnClick();choose('Hide minimum profit');check(not f.craftAdvanced:IsShown())
    f.craftOptions.scripts.OnClick();local menu=A.actionMenu;M.pending={state='review'}
    menu.rows[1].scripts.OnClick(menu.rows[1]);check(not f.craftAdvanced:IsShown());check(not A.actionMenu)
    M.pending=nil;eq(#T.calls(),0)
end)
reset()
