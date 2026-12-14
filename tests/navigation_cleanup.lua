local T=...
local A,M,P,test,eq,check=T.A,T.M,T.A.Profession,T.test,T.eq,T.check
local primary=M.scope
local function reset()
    M.scope=primary;T.reset();T.bag(nil);A.Mailbox.job=nil
    M.history={};A.db.history={[M.scope]=M.history};A.craftCache=nil
    P.catalogue,P.importJob,P.metadata=nil,nil,nil;P.recipeViewCache=nil
    A.suiteDetached=false;A.WindowState('auction').detached=false
    A.ahOpen=true;A.enchantingPage=nil
end
local function drain()
    for _=1,1000 do A.BackgroundTick()end
    A.RefreshSuite()
end
local function recipe(id)
    T.setupItem(101,2,4,10);T.setupItem(201,1,7,1)
    M:Remember(T.key(101),'Test vest',1000,50);M:Remember(T.key(201),'Cloth',100,500)
    local r={id=id,itemID=101,key=T.key(101),link='item:101',name='Vest '..id,profession='Tailoring',
        output=1,minimumOutput=1,ownerVerified=true,at=time(),reagents={{id=201,quantity=2}}}
    P:State().recipes[tostring(id)]=r;P:Observe(r);P:Changed();return r
end
local function craft()
    recipe(1);recipe(2);local s=A.FeatureState();s.filters.craftAccess='This character';s.filters.craftProfitOnly=false
    A.OpenSuite('Crafting');drain();eq(#A.suite.data,2);A.SelectItemRow(A.suite.data[1]);return A.suite
end
local function enterShopping(row)
    A.VisitShopping();M:OpenListings(row);check(M:CanBackToShopping())
    eq(#T.calls(),1);eq(T.calls()[1].name,'search')
end

test('contextual Back returns to Crafting with its selected recipe and quantity',function()
    reset();local f=craft();local row=f.selected;f.craftCount:SetText('7')
    enterShopping(row);eq(f.tab,'Shopping');check(M.shoppingOrigin)
    check(M:BackToShopping());drain();eq(f.tab,'Crafting');eq(f.selected.recipe.id,row.recipe.id)
    eq(f.craftCount:GetText(),'7');eq(#T.calls(),1);check(not M.pending);check(not M.shoppingOrigin)
end)
test('direct Shopping navigation discards an old context without sending trades',function()
    reset();local f=craft();local row=f.selected
    enterShopping(row);M:Stop('test');A.OpenSuite('Home');A.OpenSuite('Shopping')
    check(not M.shoppingOrigin);check(M:BackToShopping());eq(f.tab,'Shopping');eq(#T.calls(),1)
end)
test('page restoration rebinds current auction rows and drops removed auctions',function()
    reset();A.OpenSuite('My Auctions');local f=A.suite
    local old={auctionID=71,key=T.key(101),name='Vest',quantity=1,price=100,unitPrice=100,status=0}
    M.owned={old};A.RefreshSuite();A.SelectItemRow(old);A.OpenSuite('Home')
    local current={auctionID=71,key=T.key(101),name='Vest',quantity=1,price=120,unitPrice=120,status=0}
    M.owned={current};A.OpenSuite('My Auctions');eq(f.selected,current)
    A.OpenSuite('Home');M.owned={};A.OpenSuite('My Auctions');eq(f.selected,nil);eq(#T.calls(),0)
end)
test('deferred main selection restoration waits for new rows and preserves scroll',function()
    reset();A.OpenSuite('Home');local f=A.suite;local old={key=T.key(101),name='old'}
    f.restorePlace={offset=20};f.restoreSelection=old;f.selected=old
    A.RestoreListSelection(f,{},true);eq(f.selected,nil);check(f.restorePlace)
    local new={key=T.key(101),name='new',price=999}
    A.RestoreListSelection(f,{new},false);eq(f.offset,20);eq(f.selected,new);check(not f.restorePlace)
end)
test('profession pages retain independent query scroll selection and draft fields',function()
    reset();for i=1,100 do recipe(i)end
    A.OpenProfessions('Recipes');local v=A.professionPanel
    P:ScrollList(v,8);eq(v.offset,8,'initial scroll');v.rows[2].scripts.OnClick(v.rows[2]);local id=v.selected.recipe.id
    v.fields[1]:SetText('9');v.queryText='101'
    A.OpenProfessions('Groups');eq(A.pageMemory.profession.Recipes.offset,8,'stored scroll');v.fields[1]:SetText('A different draft')
    A.OpenProfessions('Recipes');eq(v.offset,8);eq(v.selected.recipe.id,id);eq(v.fields[1]:GetText(),'9');eq(v.query:GetText(),'101')
    A.OpenProfessions('Groups');eq(v.fields[1]:GetText(),'A different draft');eq(#T.calls(),0)
end)
test('DE Back restores selection after local prices have been recalculated',function()
    reset();T.setupItem(101,2,4,10);T.archivePrice(1000);A.OpenSuite('Disenchant');drain()
    check(A.rows[1]);A.ShowDetails(A.rows[1]);local old=A.selected
    enterShopping(old);M:Stop('test');T.advance(61)
    check(M:BackToShopping());drain();eq(A.suite.tab,'Disenchant')
    check(A.selected,'DE selection was cleared');check(A.selected~=old,'DE selection reused stale row');eq(A.selected,A.rows[1]);eq(#T.calls(),1)
end)
test('favorites filter on Crafting retains the selected favorite without a Recipes tab',function()
    reset();local f=craft();local id=f.selected.recipe.id
    check(not f.craftNavigation.tabs.Recipes)
    A.ToggleRecipeFavorite();drain();check(P:State().recipes[tostring(id)].favorite)
    f.craftOptions.scripts.OnClick();T.choose('Only favorites');drain()
    eq(#f.data,1);eq(f.data[1].recipe.id,id);eq(f.craftOptions:GetText(),'Options: Favorites')
    A.SelectItemRow(f.data[1]);A.ToggleRecipeFavorite();drain();eq(#f.data,0)
    f.craftOptions.scripts.OnClick();T.choose('Show all recipes');drain();eq(#f.data,2);eq(#T.calls(),0)
end)
test('Crafting recipe settings save notes and whole coin restock rules locally',function()
    reset();local f=craft();local id=tostring(f.selected.recipe.id);A.OpenRecipeSettings();local v=f.craftRecipeSettings
    check(v:IsShown());check(not f.craftMaterials:IsShown());v.note:SetText('Trainer in town')
    v.target:SetText('12');v.minimum:SetCopper(205);v.cap:SetText('7');v.save.scripts.OnClick()
    local s=P:State();eq(s.recipeNotes[id],'Trainer in town');eq(s.craftRestock[id].target,12)
    eq(s.craftRestock[id].minimum,205);eq(s.craftRestock[id].cap,7);check(not v:IsShown());eq(#T.calls(),0)
end)
test('invalid restock drafts and pending trades cannot overwrite recipe settings',function()
    reset();local f=craft();local id=tostring(f.selected.recipe.id);A.OpenRecipeSettings();local v=f.craftRecipeSettings
    v.note:SetText('Unsaved');v.target:SetText('-1');v.save.scripts.OnClick();check(v:IsShown());check(not P:State().recipeNotes[id])
    v.target:SetText('2');v.minimum.fields[3]:SetText('100');v.save.scripts.OnClick();check(not P:State().craftRestock[id])
    v.minimum:SetCopper(1);M.pending={state='waiting'};v.save.scripts.OnClick();check(not P:State().recipeNotes[id])
    M.pending=nil;A.OpenSuite('Shopping');check(not v:IsShown());eq(#T.calls(),0)
end)
test('background repaint preserves recipe-setting drafts and avoids moving search controls again',function()
    reset();local f=craft();A.OpenRecipeSettings();local v=f.craftRecipeSettings;v.note:SetText('Draft')
    local old=f.craftQuery.ClearAllPoints;local layouts=0;f.craftQuery.ClearAllPoints=function(...)layouts=layouts+1;return old(...)end
    for _=1,25 do A.RefreshSuite()end
    eq(v.note:GetText(),'Draft');eq(layouts,0);f.craftQuery.ClearAllPoints=old;eq(#T.calls(),0)
end)
test('coin entry preserves exact amounts and rejects fractional negative and overflowing components',function()
    reset();A.OpenSuite('Shopping');local v=A.suite.maximum
    v:SetText('1.2345');eq(v.fields[1]:GetText(),'1');eq(v.fields[2]:GetText(),'23');eq(v.fields[3]:GetText(),'45');eq(v:GetCopper(),12345)
    for _,bad in ipairs({'-1','1.5','100','nan'})do v.fields[3]:SetText(bad);check(not v:GetCopper())end
    v:SetCopper(0);eq(v:GetCopper(),0)
    A.OpenSuite('Deals');A.suite.ruleMax:SetText('0.0001');eq(A.suite.ruleMax:GetCopper(),1)
    A.OpenSuite('Materials');A.suite.capGold:SetText('1.2345');eq(A.suite.capGold:GetCopper(),12345)
    A.OpenSuite('Ledger');A.suite.ledgerCost:SetText('0.0101');eq(A.suite.ledgerCost:GetCopper(),101);eq(#T.calls(),0)
end)
local function record(n,at)
    return A.AddLedger({kind='Sale',key=T.key(101),name='Vest',quantity=1,proceeds=n,cash=n,profit=n-10,cost=10,at=at or time()})
end
test('Accounting date and character filters follow every report view',function()
    reset();record(100);record(200,time()-8*86400)
    A.OpenSuite('Ledger');A.SetAccountingFilters('character',7);drain();eq(#A.suite.data,1)
    A.OpenSuite('Performance');drain();eq(A.suite.data[1].price,100)
    A.OpenSuite('ProfitLoss');eq(A.suite.profitLoss.days,7);eq(A.suite.profitLoss.accountSelection,nil)
    A.OpenSuite('Accounts');drain();eq(A.suite.accountsUI.days,7);eq(A.suite.accountsUI.selection,M.scope)
    A.SetAccountingFilters('all',30);drain();A.OpenSuite('Ledger');drain();eq(#A.suite.data,2)
    A.OpenSuite('Performance');drain();eq(A.suite.data[1].price,300);eq(#T.calls(),0)
end)
test('Accounting purchase filters show the matching spend and reuse sorted results offline',function()
    reset();A.ahOpen=false;A.WindowState('auction').detached=true
    A.AddLedger({kind='Sale',name='Purchase of cloth',quantity=1,proceeds=50,cash=50})
    A.AddLedger({kind='Purchase',name='Silk Cloth',quantity=5,cash=-120})
    A.AddLedger({kind='Purchase',name='Empty Vial',quantity=1,cash=-15})
    A.OpenSuite('Ledger');drain();local f=A.suite
    local nav=f.panels.Ledger.accounting
    nav.type.scripts.OnClick();T.choose('Purchases');eq(#f.data,2)
    check(f.ledgerSummary:GetText():find('Spent',1,true));eq(f.ledgerCash,-135);check(not f.ledgerCost:IsShown())
    f.ledgerQuery:SetText('Cloth');f.ledgerQuery.scripts.OnEnterPressed(f.ledgerQuery)
    eq(#f.data,1);eq(f.data[1].name,'Purchase: Silk Cloth');eq(f.ledgerCash,-120)
    A.ToggleTableSort('Ledger','price');local rows=f.data;A.RefreshSuite();eq(rows,f.data)
    nav.type.scripts.OnClick();T.choose('All transactions');eq(#f.data,2);eq(f.ledgerCash,-70)
    check(A.RefreshCurrentList());drain();eq(#f.data,2);eq(#T.calls(),0)
end)

test('Sales by item marks sortable headings and follows the displayed order on click and return',function()
    reset();record(100)
    A.AddLedger({kind='Sale',key=T.key(102),name='Silk',quantity=4,proceeds=240,cash=240,cost=40,profit=200})
    A.OpenSuite('Performance');drain()
    local f=A.suite
    local function arrows(i,up,down)
        local button=f.headerButtons[i]
        check(button:IsShown());eq(button.sortUp:IsShown(),up);eq(button.sortDown:IsShown(),down)
    end
    for i=1,5 do arrows(i,i~=4,true) end
    eq(f.data[1].name,'Silk')
    f.headerButtons[4].scripts.OnClick();arrows(4,true,false);eq(f.data[1].name,'Vest')
    f.headerButtons[2].scripts.OnClick();arrows(2,true,false);arrows(4,true,true)
    f.headerButtons[2].scripts.OnClick();arrows(2,false,true);eq(f.data[1].quantity,4)
    A.OpenSuite('RecentTrades')
    for i=1,6 do check(not f.headerButtons[i]:IsShown()) end
    A.OpenSuite('Performance');drain();arrows(2,false,true);eq(f.data[1].quantity,4)
    check(not f.headerButtons[6]:IsShown())
end)

test('Default ascending headers reverse immediately and Shopping has distinct buyout and ask sorts',function()
    reset();A.OpenSuite('Scan');drain()
    local f=A.suite
    local name=f.headerButtons[1]
    check(name.sortUp:IsShown());check(not name.sortDown:IsShown())
    name.scripts.OnClick();check(A.FeatureState().sorts.Scan.descending);check(name.sortDown:IsShown())
    A.OpenSuite('Shopping')
    M.view='savedCatalogue';A.RefreshSuite();eq(f.headerButtons[3].sortField,'shoppingBid')
    eq(T.plain(f.headers[3]:GetText()),'Bid');eq(T.plain(f.headers[4]:GetText()),'Buyout')
    local buyout=f.headerButtons[4];eq(buyout.sortField,'shoppingBuyout')
    check(buyout.sortUp:IsShown());check(not buyout.sortDown:IsShown())
    buyout.scripts.OnClick();check(buyout.sortDown:IsShown())
    M.view='saved';A.RefreshSuite();check(f.headerButtons[4]:IsShown());eq(f.headerButtons[4].sortField,'maximum')
end)

test('Sales switches between receipts and totals with the same filters',function()
    reset();record(100);record(200);record(300,time()-8*86400)
    A.OpenSuite('SaleHistory');A.SetAccountingFilters('all',7);drain();local f=A.suite
    eq(#f.data,2);eq(f.moreTabs:GetText(),'Accounting')
    f.panels.SaleHistory.accounting.salesView.scripts.OnClick();T.choose('By item');drain()
    eq(f.tab,'Performance');eq(#f.data,1);eq(f.data[1].price,300)
    f.panels.Performance.accounting.salesView.scripts.OnClick();T.choose('Individual sales');drain()
    eq(#f.data,2);eq(f.panels.SaleHistory.accounting.range:GetText(),'7 days')
    check(f.panels.SaleHistory.salesChart.week)
    A.OpenSuite('Home');f.moreTabs.scripts.OnClick();T.choose('Accounting');eq(f.tab,'SaleHistory');eq(#T.calls(),0)
end)

test('Accounting keeps same-ID alt transactions distinct and edits the original cost basis',function()
    reset();local own=record(100);local alt=primary:gsub('[^/]+$','Player-Other')
    M.scope=alt;A.InitFeatures();P:State();local other=record(200);eq(own.id,other.id)
    M.scope=primary;A.InitFeatures();P:State();A.OpenSuite('Ledger');A.SetAccountingFilters('all',30);drain()
    local selected;for _,r in ipairs(A.suite.data)do if r.accountScope==alt then selected=r end end
    check(selected);eq(selected.entry,other);A.SelectItemRow(selected)
    A.suite.ledgerCost:SetCopper(55);A.suite.ledgerSaveCost.scripts.OnClick();drain()
    eq(other.cost,55);eq(other.profit,145);eq(own.cost,10)
    A.OpenSuite('Performance');drain();eq(#A.suite.data,2);eq(A.AccountingReport().totals.profit,235)
    eq(#T.calls(),0)
end)
test('Accounting large reports retain bounded work and reuse completed rows',function()
    reset();for i=1,1000 do record(i)end
    check(not A.AccountReport(30,primary));A.AccountWork(A.WorkBudget(5,100))
    eq(A.accountJob.index,6);eq(#A.accountJob.result.ledgerRows,5)
    drain();local r=A.AccountReport(30,primary);check(r);eq(#r.ledgerRows,1000);eq(#r.salesRows,1)
    eq(A.AccountReport(30,primary),r);eq(#T.calls(),0)
end)
M.scope=primary;A.CloseActionMenu()

test('profession scroll surfaces follow each page geometry and avoid repeated reanchors',function()
    reset();A.OpenProfessions('Craft -> DE');local v=A.professionPanel
    eq(v.writScroll.point[2],678);eq(v.writScroll.point[3],-173)
    local old=v.writScroll.ClearAllPoints;local moved=0;v.writScroll.ClearAllPoints=function(...)moved=moved+1;return old(...)end
    for _=1,10 do A.RefreshProfessions()end;eq(moved,0)
    A.OpenProfessions('First Aid');eq(v.writScroll.point[2],636);eq(v.writScroll.point[3],-199);eq(v.query.point[2],20)
    A.OpenProfessions('Writs');eq(v.writScroll.point[2],678);eq(v.writScroll.point[3],-173)
    A.OpenProfessions('Craft -> DE');eq(v.writScroll.point[2],678);eq(v.writScroll.point[3],-173)
    v.writScroll.ClearAllPoints=old;eq(#T.calls(),0)
end)
test('Accounting and Deals reopen the last view through More',function()
    reset();A.OpenSuite('Performance');A.OpenSuite('Home')
    A.suite.moreTabs.scripts.OnClick();T.choose('Accounting');eq(A.suite.tab,'Performance')
    A.OpenSuite('VendorFlips');A.OpenSuite('Home')
    A.suite.moreTabs.scripts.OnClick();T.choose('Deals');eq(A.suite.tab,'VendorFlips')
    eq(#T.calls(),0)
end)

test('shared Accounting filters inherit valid prior P/L preferences until explicitly changed',function()
    reset();A.FeatureState().pnlDays=7;A.SaveViewChoice('pnlScope','market')
    local scope,days=A.AccountingFilters();eq(scope,'market');eq(days,7)
    A.SaveViewChoice('accountingScope','character');A.SaveViewChoice('accountingDays',90)
    scope,days=A.AccountingFilters();eq(scope,'character');eq(days,90)
    eq(#T.calls(),0)
end)
