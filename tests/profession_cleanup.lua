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

test('Crafting has consistent profession navigation and a direct reviewed queue entry without live queries',function()
    reset();recipe(1);A.OpenSuite('Crafting');local f=A.suite
    check(f.craftNavigation);check(not f.craftFind:IsShown());check(f.craftPriceAll:IsShown());check(not f.craftImport:IsShown())
    A.SelectItemRow(f.data[1]);f.craftCount:SetText('3');f.craftOptions.scripts.OnClick();choose('Add to queue')
    check(not f.craftQueueAdd:IsShown() and not f.craftShop:IsShown() and not f.craftPriceCheck:IsShown())
    eq(f.craftMaterials.status:GetText(),M.status)
    eq(P:State().craftQueue[1].count,3);eq(f.tab,'Crafting')
    for _,page in ipairs({'Recipes','Craft -> DE','Writs'})do
        A.OpenSuite('Crafting')
        if page=='Craft -> DE' then
            A.enchantingPage=nil;f.craftNavigation.tabs.Enchanting.scripts.OnClick()
            f.deNavigation.enchantingTabs[page].scripts.OnClick()
        else f.craftNavigation.tabs[page].scripts.OnClick() end
        eq(A.professionPanel.page,page)
    end
    check(not f.craftNavigation.tools);check(not f.craftNavigation.tabs.Queue);check(not f.craftNavigation.tabs.Materials)
    A.OpenSuite('Crafting');A.SelectItemRow(f.data[1]);M.pending={state='review'};f.craftQueueAdd.scripts.OnClick()
    eq(P:State().craftQueue[1].count,3);M.pending=nil;eq(#T.calls(),0)
end)

test('recipe settings are progressive and unsaved values survive toggles and background refreshes',function()
    reset();recipe(2);A.OpenProfessions('Recipes');local v=A.professionPanel
    check(v.importRecipes:IsShown());check(not v.fields[1]:IsShown());check(not v.actions[1].enabled)
    v.rows[1].scripts.OnClick(v.rows[1]);check(v.fields[1]:IsShown());check(not v.fields[2]:IsShown())
    v.options.scripts.OnClick();choose('Recipe settings');check(v.fields[2]:IsShown());check(v.fields[5]:IsShown())
    v.fields[1]:SetText('4');v.fields[2]:SetText('Trainer in town');v.fields[3]:SetText('12');v.fields[4]:SetText('2s 5c');v.fields[5]:SetText('7')
    v.options.scripts.OnClick();choose('Hide recipe settings');check(not v.fields[2]:IsShown())
    for _=1,10 do A.RefreshProfessions()end
    v.options.scripts.OnClick();choose('Recipe settings');eq(v.fields[2]:GetText(),'Trainer in town');eq(v.fields[1]:GetText(),'4')
    check(v.actions[4]:IsShown());v.actions[4].scripts.OnClick();eq(P:State().recipeNotes['2'],'Trainer in town')
    local rule=P:State().craftRestock['2'];eq(rule.target,12);eq(rule.minimum,205);eq(rule.cap,7)
    v.fields[2]:SetText('Unsaved change');v.fields[5]:SetText('-1');v.actions[4].scripts.OnClick()
    eq(P:State().recipeNotes['2'],'Trainer in town');eq(P:State().craftRestock['2'],rule)
    eq(#T.calls(),0)
end)

test('adaptive profession pagination keeps selected recipes visible when settings expand',function()
    reset();for id=1,28 do recipe(id)end;A.OpenProfessions('Recipes');local v=A.professionPanel
    eq(v.visibleRows,15);v.nextPage.scripts.OnClick();eq(v.offset,13)
    v.rows[15].scripts.OnClick(v.rows[15]);local selected=v.selected;eq(v.visibleRows,12)
    v.options.scripts.OnClick();choose('Recipe settings');eq(v.visibleRows,10)
    local visible=false;for _,b in ipairs(v.rows)do if b:IsShown()and b.data.recipe.id==selected.recipe.id then visible=true end end;check(visible)
    eq(v.selected.recipe.id,selected.recipe.id);check(v.offset+v.visibleRows<=#v.data)
    v.previousPage.scripts.OnClick();check(not v.selected);eq(v.visibleRows,15);check(not v.fields[1]:IsShown());eq(#T.calls(),0)
end)

test('profession Options retains contextual queue and sourcing actions without a Tools button',function()
    reset();A.OpenProfessions('Queue');local v=A.professionPanel
    check(not v.tools)
    local original=P.PrepareDependencies;local calls=0
    P.PrepareDependencies=function()calls=calls+1;return 0 end
    v.options.scripts.OnClick();choose('Queue intermediates');eq(calls,1);P.PrepareDependencies=original
    A.OpenProfessions('Materials');local before=P:State().sourceMode
    v.options.scripts.OnClick()
    for _,b in ipairs(A.actionMenu.rows)do if b:IsShown()then check(b:GetText()~='Full breakdown')end end
    choose('Material sources');choose(before=='Buy' and 'Best source' or 'Buy materials');check(P:State().sourceMode~=before)
    eq(#T.calls(),0)
end)

test('pages without filtering hide search controls and row actions stay unavailable without a selection',function()
    reset();A.OpenProfessions('Recipes');local v=A.professionPanel
    for _,page in ipairs({'Queue','Materials','Cooldowns','Restock','Leveling','Transfers','Gathering'})do
        A.OpenProfessions(page);check(not v.query:IsShown());check(not v.searchButton:IsShown())
    end
    for _,page in ipairs({'Recipes','Craft -> DE','Sales','Groups','Services'})do
        A.OpenProfessions(page);check(v.query:IsShown());check(v.searchButton:IsShown())
    end
    A.OpenProfessions('Recipes');check(not v.actions[1].enabled);v.actions[1].scripts.OnClick();eq(#P:State().craftQueue,0)
    v.options.scripts.OnClick();local favorite
    for _,b in ipairs(A.actionMenu.rows)do if b:IsShown()and b:GetText()=='Favorite'then favorite=b end end
    check(favorite and not favorite.enabled);favorite.scripts.OnClick(favorite);eq(#P:State().craftQueue,0)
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
