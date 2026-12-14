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
    A.OpenSuite('Home');local f=A.suite
    f.moreTabs.scripts.OnClick();T.choose('Accounting')
    if f.tab~='SaleHistory' then f.panels[f.tab].accounting.mode.scripts.OnClick();T.choose('Sales') end
    drain();return f
end

test('Accounting opens sale receipts and preserves the market history and scan log route',function()
    reset();sale(200);local scans=A.db.scanArchive;local history=A.db.history
    local f=open();eq(f.tab,'SaleHistory');eq(#f.data,1);check(not f.status:IsShown())
    check(f.panels.SaleHistory.accounting.mode:IsShown());check(f.panels.SaleHistory.accounting.scope)
    A.OpenSuite('Settings');f.scanMode.scripts.OnClick();T.choose('Market history / Scan log');drain()
    eq(f.tab,'History');A.ShowScanLog();eq(f.itemView.mode,'log')
    A.HideItemHistory(true);f.moreTabs.scripts.OnClick();T.choose('Accounting');eq(f.tab,'SaleHistory')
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

test('current character history follows a stable player GUID across realm labels',function()
    reset()
    local current='1/New Realm/Alliance/Player-123-00000001'
    local previous='1/Old Realm/Alliance/Player-123-00000001'
    local function record(scope,proceeds)
        M.scope=scope;A.InitFeatures();A.Profession:State()
        return sale(proceeds)
    end
    local old=record(previous,100)
    record('1/Old Realm/Alliance/Player-123-00000002',200) -- same name, another character
    record('2/Old Realm/Alliance/Player-123-00000001',300)
    record('1/Old Realm/Horde/Player-123-00000001',400)
    record('1/Old Realm/Alliance/?',500)
    local foreign='1/Other Client/Alliance/Player-123-00000001'
    record(foreign,600);A.FeatureState().interface=0
    local recent=record(current,700)
    eq(recent.id,old.id)
    local f=open();eq(#f.data,2)
    local ids={};for _,row in ipairs(f.data)do ids[row.accountScope]=row.entry end
    eq(ids[current],recent);eq(ids[previous],old)
    eq(f.panels.SaleHistory.salesChart.week.buckets[7].proceeds,800)
    eq(#A.AccountCharacters('market'),1);eq(#A.AccountCharacters('all'),6)
    A.OpenSuite('ProfitLoss');drain();eq(f.profitLoss.result.saleNet,800)
    eq(#T.calls(),0);M.scope=primary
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

local function knownSale(proceeds,cost,at)
    local e=sale(proceeds,at);check(A.SetLedgerCost(e,cost));return e
end
test('individual sales sort total realized profit in both directions with uncosted sales last',function()
    reset()
    local gain=knownSale(950,400,time()-40)
    local loss=knownSale(100,300,time()-30)
    local even=knownSale(100,100,time()-20)
    local missing=sale(10000,time()-10)
    local f=open()
    eq(f.data[1].entry,missing)
    eq(T.plain(f.headers[5]:GetText()),'Profit');eq(f.headers[6]:GetText(),'Recorded')
    check(f.headers[6]:IsShown());check(f.rows[1].cells[6]:IsShown())
    eq(T.plain(f.rows[1].cells[5]:GetText()),'Unknown')
    local sort=f.headerButtons[5].scripts.OnClick
    sort()
    eq(f.data[1].entry,gain);eq(f.data[2].entry,even);eq(f.data[3].entry,loss);eq(f.data[4].entry,missing)
    eq(f.rows[1].cells[5]:GetText(),A.MoneyText(550,'profit'))
    eq(f.rows[2].cells[5]:GetText(),A.MoneyText(0,'profit'))
    eq(f.rows[3].cells[5]:GetText(),A.MoneyText(-200,'profit'))
    eq(f.rows[1].cells[6]:GetText(),date('%m/%d %H:%M',gain.at))
    sort()
    eq(f.data[1].entry,loss);eq(f.data[3].entry,gain);eq(f.data[4].entry,missing)
    check(A.SetLedgerCost(missing,11000));drain()
    eq(f.data[1].entry,missing);eq(f.rows[1].cells[5]:GetText(),A.MoneyText(-1000,'profit'))
    eq(#T.calls(),0)
end)
local function chart(f)return f.panels.SaleHistory.salesChart end
local function weekAt(week,i)return math.min(week.to,week.buckets[i].at)end

test('seven-day profit bars total net proceeds minus known item costs without refund or fee duplication',function()
    reset();local week=A.NewSaleProfitWeek(time())
    knownSale(950,400,weekAt(week,7));knownSale(100,300,weekAt(week,6));knownSale(100,100,weekAt(week,5))
    sale(10000,weekAt(week,7))
    for _,kind in ipairs({'Purchase','Posting','Cancellation','Expiration','Service','Vendor sale','Transfer in'})do
        A.AddLedger({kind=kind,at=time(),profit=99999,cash=99999,quantity=1})
    end
    local f=open();local v=chart(f);local w=v.week
    eq(#v.bars,7);eq(w.profit,350);eq(w.valued,3);eq(w.unknown,1);eq(w.sales,4)
    eq(w.buckets[7].profit,550);eq(w.buckets[6].profit,-200);eq(w.buckets[5].profit,0)
    eq(v.bars[7].role,'positive');eq(v.bars[6].role,'negative');eq(v.bars[5].role,'muted')
    check(v.bars[7].height>v.bars[6].height);check(v.bars[6].base<v.bars[7].base)
    check(v.bars[7].value:GetText():find('*',1,true));check(v.note:GetText():find('unknown costs',1,true))
    eq(#T.calls(),0)
end)

test('weekly chart includes all seven calendar dates regardless of the history list date range',function()
    reset();local week=A.NewSaleProfitWeek(time())
    knownSale(100,10,weekAt(week,1));knownSale(200,20,weekAt(week,7))
    knownSale(999,0,week.buckets[1].at-86400);knownSale(999,0,time()+60)
    A.SetAccountingFilters('character',1);local f=open();eq(#f.data,1);eq(chart(f).week.profit,270)
    eq(chart(f).week.buckets[1].sales,1);eq(chart(f).week.buckets[7].sales,1)
    A.SetAccountingFilters(nil,90);drain();eq(#f.data,3);eq(chart(f).week.profit,270)
    eq(#T.calls(),0)
end)

test('daily profit chart follows character scope and updates when costs or sales change',function()
    reset();local own=knownSale(100,20)
    local alt=primary:gsub('[^/]+$','Player-ProfitChartOther')
    M.scope=alt;A.InitFeatures();A.Profession:State();knownSale(300,100)
    M.scope=primary;A.InitFeatures();local f=open();eq(chart(f).week.profit,80)
    A.SetAccountingFilters('all',30);drain();eq(chart(f).week.profit,280)
    check(A.SetLedgerCost(own,150));drain();eq(chart(f).week.profit,150)
    knownSale(100,0);drain();eq(chart(f).week.profit,250)
    A.SetAccountingFilters('character',30);drain();eq(chart(f).week.profit,50)
    eq(#T.calls(),0)
end)

test('empty and unknown-cost days are never presented as invented profits',function()
    reset();local f=open();local v=chart(f)
    eq(v.week.sales,0);check(v.note:GetText():find('No recorded sales',1,true))
    for _,bar in ipairs(v.bars)do check(not bar.fill:IsShown());eq(T.plain(bar.value:GetText()),'--')end
    sale(10000);drain();eq(v.week.valued,0);eq(v.week.unknown,1);eq(v.bars[7].role,'value')
    eq(T.plain(v.bars[7].value:GetText()),'1.0g');check(v.bars[7].fill:IsShown())
    eq(v.title:GetText(),'Net proceeds by day | Last 7 days')
    eq(T.plain(v.total:GetText()),'Net proceeds: '..A.PlainMoney(10000))
    check(v.note:GetText():find('Profit is unknown',1,true));eq(v.week.profit,0)
    knownSale(300,100);drain();eq(v.title:GetText(),'Profit by day | Last 7 days')
    eq(v.week.profit,200);eq(v.week.unknown,1);eq(#T.calls(),0)
end)

test('daily chart reuses budgeted account aggregation and does no ledger rescan on redraw',function()
    reset();for i=1,1000 do knownSale(i,0)end
    check(not A.AccountReport(30,primary));A.AccountWork(A.WorkBudget(5,100))
    eq(A.accountJob.index,6);eq(A.accountJob.result.saleProfitWeek.sales,5)
    local f=open();local w=chart(f).week;eq(w.sales,1000)
    local original=A.AccumulateSaleProfitWeek;local visits=0
    A.AccumulateSaleProfitWeek=function(...)visits=visits+1;return original(...)end
    local ok,err=pcall(function()for _=1,30 do A.RefreshSuite();eq(chart(f).week,w)end end)
    A.AccumulateSaleProfitWeek=original;check(ok,err);eq(visits,0);eq(#T.calls(),0)
end)

test('history chart leaves room for rows and sorting controls across resizing and page changes',function()
    reset();for i=1,60 do knownSale(i,0)end
    local f=open();A.SetCanvasHeight(f,660);A.RefreshSuite();local small=f.visibleRows
    eq(f.tableTopInset,124);eq(f.rows[1].point[3],-323);eq(f.headers[1].point[3],-297)
    eq(f.headerButtons[1].point[3],-288);eq(f.tableHeader.point[3],-288)
    check(323+(small-1)*28+28<A.SuiteTableFooter(f))
    local chosen=f.data[2];A.SelectItemRow(chosen)
    A.SetCanvasHeight(f,1000);A.RefreshSuite();check(f.visibleRows>small);eq(f.selected.entry,chosen.entry)
    check(323+(f.visibleRows-1)*28+28<A.SuiteTableFooter(f))
    A.OpenSuite('Shopping');eq(f.tableTopInset,0);eq(f.rows[1].point[3],-199);eq(f.headerButtons[1].point[3],-164)
    A.OpenSuite('SaleHistory');drain();eq(f.tableTopInset,124);eq(f.selected.entry,chosen.entry)
    A.SetCanvasHeight(f,660);eq(#T.calls(),0)
end)

test('profit chart refreshes at midnight without deleting or adding any sale records',function()
    reset();knownSale(100,10);local f=open();local w=chart(f).week;local ledger=A.FeatureState().ledger
    T.advance(86400);drain();check(chart(f).week~=w)
    eq(chart(f).week.buckets[6].profit,90);eq(chart(f).week.buckets[7].sales,0)
    local kept=A.FeatureState().ledger;eq(#kept,1);eq(kept[1].id,ledger[1].id);eq(kept[1].at,ledger[1].at)
    eq(kept[1].profit,ledger[1].profit);eq(#T.calls(),0)
end)

test('calendar buckets stay distinct around both daylight saving transitions',function()
    local original=date
    for _,shift in ipairs({3600,-3600})do
        local transition=1700000000
        date=function(format,stamp)return os.date('!'..format,stamp+(stamp>=transition and shift or 0))end
        local ok,err=pcall(function()
            for hour=0,47 do
                local now=transition+hour*3600;local w=A.NewSaleProfitWeek(now);local seen={}
                for _,b in ipairs(w.buckets)do check(not seen[b.key]);seen[b.key]=true end
                eq(w.buckets[7].key,date('%Y-%m-%d',now))
                A.AccumulateSaleProfitWeek(w,{kind='Sale',at=now,profit=23,proceeds=30,quantity=1})
                eq(w.buckets[7].profit,23)
            end
        end)
        date=original;check(ok,err)
    end
end)

test('daily bar hover shows exact profit and explains incomplete costs',function()
    reset();knownSale(10950,4321);sale(500);local f=open();local bar=chart(f).bars[7]
    local line,double=GameTooltip.AddLine,GameTooltip.AddDoubleLine;local lines,values={},{}
    GameTooltip.AddLine=function(_,text)lines[#lines+1]=T.plain(text)end
    GameTooltip.AddDoubleLine=function(_,name,value)values[name]=T.plain(value)end
    local ok,err=pcall(function()bar.scripts.OnEnter(bar)end)
    GameTooltip.AddLine,GameTooltip.AddDoubleLine=line,double;check(ok,err)
    eq(values['Known sale profit'],A.PlainMoney(6629));eq(values['Net proceeds'],A.PlainMoney(11450))
    check(table.concat(lines,' '):find('1 sale has an unknown item cost.',1,true));bar.scripts.OnLeave()
    eq(#T.calls(),0)
end)

M.scope=primary;A.CloseActionMenu()

test('History tab shows the newest 50 purchases and sales as individual rows without auction queries',function()
    reset();A.ahOpen=false;A.WindowState('auction').detached=true
    local stamp=time()
    for i=1,60 do
        sale(1000+i,stamp-61+i)
        A.AddLedger({kind='Posting',at=stamp,cash=-10})
    end
    local paid=A.AddLedger({kind='Purchase',key=T.key(101),name='Potion',quantity=5,cash=-750,at=stamp})
    local settled=sale(900,stamp)
    sale(10,stamp-5000)
    A.AddLedger({kind='Cancellation',cash=-1});A.AddLedger({kind='Craft output',quantity=10})
    A.SaveViewChoice('accountingDays',1);A.FeatureState().filters.ledgerType='listing'
    A.FeatureState().sorts.RecentTrades={field='price',descending=false}
    A.OpenSuite('Settings');local f=A.suite;local priorJob=A.accountJob;f.tabs.RecentTrades.scripts.OnClick()
    eq(f.tab,'RecentTrades');eq(#f.data,50);eq(f.data[1].entry,settled);eq(f.data[2].entry,paid)
    eq(f.data[1].price,455);eq(f.data[1].total,900);eq(f.data[2].price,150);eq(f.data[2].total,750)
    eq(T.plain(f.rows[1].cells[5]:GetText()),'Sold');eq(T.plain(f.rows[2].cells[5]:GetText()),'Bought')
    eq(T.plain(f.rows[1].cells[4]:GetText()),T.plain(A.Money(900)))
    eq(f.data[50].total,1013);check(not f.itemPane:IsShown());check(f.headers[6]:IsShown())
    for i=1,6 do check(not f.headerButtons[i]:IsShown()) end
    eq(f.tableColumns,f.tradeColumns);check(f.tableColumns[6][1]>800);check(not f.tradeFilter and not f.tradeTotals)
    eq(A.accountJob,priorJob,'History started an unrelated accounting report')
    local list=f.data;A.RefreshSuite();eq(f.data,list)
    f.tablePanel.scripts.OnMouseWheel(f.tablePanel,-50);eq(f.rows[f.visibleRows].data,f.data[50])
    check(f.refreshList.enabled);check(A.RefreshCurrentList());eq(f.offset,0)
    local new=A.AddLedger({kind='Sale',name='Mystery',quantity=3,at=stamp})
    A.RefreshSuite();eq(f.data[1].entry,new);eq(f.data[1].total,nil);eq(#f.data,50)
    f.rows[1].scripts.OnClick(f.rows[1]);check(not f.itemView or not f.itemView:IsShown())
    f.rows[2].scripts.OnClick(f.rows[2]);eq(f.selected,nil);check(not f.itemPane:IsShown())
    check(not f.itemView or not f.itemView:IsShown())
    eq(f.tab,'RecentTrades');A.OpenSuite('Shopping');check(f.itemPane:IsShown());check(not f.headers[6]:IsShown())
    eq(#T.calls(),0)
end)

test('History merges the same character across realm labels and separates repeated item receipts',function()
    reset()
    local scope='1/New Realm/Alliance/Player-123-00AB'
    local function change(value) M.scope=value;A.InitFeatures();A.Profession:State() end
    change('1/Old Realm/Alliance/Player-123-00AB');local old=sale(300)
    change('1/New Realm/Alliance/Player-123-00FF');sale(999)
    change(scope);sale(100,time()-91*86400)
    local purchase=A.AddLedger({kind='Purchase',name='Potion',quantity=4,unitCost=25})
    local rows=A.RecentTradeRows();eq(#rows,2)
    local got={};for _,row in ipairs(rows) do got[row.entry]=row.total end
    eq(got[old],300);eq(got[purchase],100)
    A.FeatureState().ledger={};rows=A.RecentTradeRows();eq(#rows,1);eq(rows[1].entry,old)
    change(primary)
end)

test('History shares one 50-transaction limit across purchases and sales when new or backdated receipts arrive',function()
    reset();local stamp=time()
    local trades={}
    for i=1,52 do
        local at=stamp-60+i
        if i%2==1 then trades[i]=sale(100+i,at)
        else trades[i]=A.AddLedger({kind='Purchase',key=T.key(101),name='Potion',quantity=5,cash=-i,at=at}) end
    end
    local rows=A.RecentTradeRows();eq(#rows,50);eq(A.RecentTradeRows(),rows)
    for i,row in ipairs(rows) do eq(row.entry,trades[53-i]) end
    sale(50,stamp-500)
    local latest=sale(800,stamp);local tie=sale(600,stamp)
    rows=A.RecentTradeRows();eq(#rows,50);eq(rows[1].entry,tie);eq(rows[2].entry,latest);eq(rows[50].entry,trades[5])
end)

test('History keeps missing amounts distinct from zero on individual receipts',function()
    reset();local stamp=time()
    local unknown=A.AddLedger({kind='Sale',key=T.key(101),quantity=2,at=stamp})
    local zero=sale(0,stamp);local paid=A.AddLedger({kind='Purchase',key=T.key(101),quantity=3,unitCost=7,at=stamp})
    A.OpenSuite('RecentTrades');local rows=A.suite.data
    eq(#rows,3);eq(rows[1].entry,paid);eq(rows[1].total,21);eq(rows[1].price,7)
    eq(rows[2].entry,zero);eq(rows[2].total,0)
    eq(rows[3].entry,unknown);eq(rows[3].total,nil);eq(rows[3].price,nil)
end)
