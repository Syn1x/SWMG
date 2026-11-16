local T=...
local A,M,test,eq,check=T.A,T.M,T.test,T.eq,T.check
local primary=M.scope
local function reset()
    M.scope=primary;A.CloseActionMenu();T.reset();T.bag(nil);A.Mailbox.job=nil
    A.suiteDetached=false;A.WindowState('auction').detached=false
end
local function drain()
    for _=1,300 do A.BackgroundTick()end
    A.RefreshSuite()
end
local function sale(n,at)
    return A.AddLedger({kind='Sale',key=T.key(101),name='Potion',quantity=2,proceeds=n,fee=10,refund=50,cash=n+50,at=at})
end
local function open()
    A.OpenSuite('Home');A.suite.moreTabs.scripts.OnClick();T.choose('History');drain();return A.suite
end

test('History opens auction sales and preserves the market history and scan log route',function()
    reset();sale(200);local scans=A.db.scanArchive;local history=A.db.history
    local f=open();eq(f.tab,'SaleHistory');eq(#f.data,1);check(not f.status:IsShown())
    check(not f.panels.SaleHistory.accounting.mode:IsShown());check(f.panels.SaleHistory.accounting.scope)
    A.OpenSuite('Settings');f.scanMode.scripts.OnClick();T.choose('Market history / Scan log');drain()
    eq(f.tab,'History');A.ShowScanLog();eq(f.itemView.mode,'log')
    A.HideItemHistory(true);f.moreTabs.scripts.OnClick();T.choose('History');eq(f.tab,'SaleHistory')
    eq(A.db.scanArchive,scans);eq(A.db.history,history);eq(#T.calls(),0)
end)

test('auction history shows separate settled sales with correct unit price and net proceeds',function()
    reset();local old=sale(700,time()-100)
    for _,kind in ipairs({'Purchase','Post','Cancellation','Expiration','Vendor sale','Service'})do
        A.AddLedger({kind=kind,key=T.key(101),name='Not a settled sale',quantity=2,cash=0,fee=0,at=time()})
    end
    local latest=A.RecordSale({name='Potion',key=T.key(101),quantity=5,gross=1000,deposit=70,fee=50})
    local sameTime=sale(300);local f=open();eq(#f.data,3)
    eq(f.data[1].entry,sameTime);eq(f.data[2].entry,latest);eq(f.data[3].entry,old)
    local row=f.data[2];eq(row.price,200);eq(row.gross,1000);eq(row.proceeds,950);eq(latest.cash,1020)
    eq(T.plain(f.rows[2].cells[3]:GetText()),A.PlainMoney(200))
    eq(T.plain(f.rows[2].cells[4]:GetText()),A.PlainMoney(950))
    A.SelectItemRow(row);local pane=f.itemPane
    check(T.plain(pane.summary:GetText()):find('Sale total: '..A.PlainMoney(1000),1,true))
    check(T.plain(pane.stats:GetText()):find('Realized profit: Unknown',1,true))
    check(pane.context:GetText():find('Recorded ',1,true));check(not row.profit)
    A.SetLedgerCost(latest,400);drain();eq(f.selected.entry,latest);eq(f.selected.profit,550)
    eq(#T.calls(),0)
end)

test('auction history filters by character and date without merging matching IDs from alts',function()
    reset();local own=sale(100);local older=sale(200,time()-40*86400)
    sale(300,time()-91*86400)
    local alt=primary:gsub('[^/]+$','Player-SaleOther')
    M.scope=alt;A.InitFeatures();A.Profession:State();local other=sale(500);eq(other.id,own.id)
    M.scope=primary;A.InitFeatures();local f=open();eq(#f.data,1);eq(f.data[1].entry,own)
    A.SetAccountingFilters('all',90);drain();eq(#f.data,3)
    local altRow;for _,r in ipairs(f.data)do if r.entry==other then altRow=r end end
    check(altRow);A.SelectItemRow(altRow);eq(f.selected.accountScope,alt)
    A.SetAccountingFilters('character',90);drain();eq(#f.data,2);eq(f.data[2].entry,older)
    check(not f.selected);eq(#T.calls(),0)
end)

test('auction sales arrive automatically and Refresh list remains local and respects sorting',function()
    reset();sale(100);A.ahOpen=false;A.WindowState('auction').detached=true;local f=open();eq(#f.data,1);check(f.refreshList.enabled)
    local added=sale(600);drain();eq(#f.data,2);eq(f.data[1].entry,added)
    A.ToggleTableSort('SaleHistory','proceeds');eq(f.data[1].proceeds,100)
    local cached=f.data;for _=1,10 do A.RefreshSuite();eq(f.data,cached)end
    check(A.RefreshCurrentList());drain();eq(f.data[1].proceeds,100)
    M.pending={stage='awaiting'};A.UpdateListRefreshButton();check(not f.refreshList.enabled);check(not A.RefreshCurrentList())
    M.pending=nil;eq(#T.calls(),0)
end)

test('auction history supports unresolved item names and empty history without inventing profit',function()
    reset();local f=open();eq(#f.data,0)
    local rows,headers,message=A.WorkflowData('SaleHistory');eq(#rows,0);check(message:find('mailbox',1,true))
    local receipt=A.RecordSale({name='Unknown rare potion',quantity=1,gross=500,deposit=20,fee=25})
    drain();eq(#f.data,1);eq(f.data[1].name,'Unknown rare potion');eq(f.data[1].key.itemID,0)
    A.SelectItemRow(f.data[1]);check(not f.itemPane.history.enabled)
    check(T.plain(f.itemPane.stats:GetText()):find('Cost basis: Unknown',1,true));eq(receipt.proceeds,475)
    eq(#T.calls(),0)
end)

test('auction history reuses a budgeted report and shows more sales when the window grows',function()
    reset();for i=1,1000 do sale(i)end
    check(not A.AccountReport(30,primary));A.AccountWork(A.WorkBudget(5,100))
    eq(A.accountJob.index,6);eq(#A.accountJob.result.saleHistoryRows,5)
    local f=open();eq(#f.data,1000);local cached=A.AccountingReport();eq(A.SaleHistoryRows(),cached.saleHistoryRows)
    A.SetCanvasHeight(f,660);local small=f.visibleRows;check(small>8);A.SelectItemRow(f.data[2]);local selected=f.selected
    A.SetCanvasHeight(f,1000);A.RefreshSuite();check(f.visibleRows>small)
    eq(f.selected,selected);eq(A.AccountingReport(),cached)
    A.OpenSuite('Home');A.OpenSuite('SaleHistory');drain();eq(f.selected,selected)
    A.SetCanvasHeight(f,660);eq(#T.calls(),0)
end)
M.scope=primary;A.CloseActionMenu()
