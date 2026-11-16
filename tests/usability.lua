local T=...
local A,M,P,test,eq,check=T.A,T.M,T.A.Profession,T.test,T.eq,T.check
local function reset()
    A.CloseActionMenu();T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history}
    A.db.lists={Default={}};M.listName='Default'
    if A.window then A.window.advancedFilters=nil end
    if A.professionPanel then A.professionPanel.detailsExpanded=false end
end
local function option(text)
    for _,b in ipairs(A.actionMenu and A.actionMenu.rows or {})do if b:IsShown()and b:GetText()==text then return b end end
    error('Missing option: '..text)
end
test('search hints never become search values and retain existing field handlers',function()
    reset();local field=T.widget();local changes=0;field:SetText('')
    field:SetScript('OnTextChanged',function()changes=changes+1 end);A.SearchHint(field,'Item name or ID')
    eq(field:GetText(),'');check(field.searchHint:IsShown())
    field.scripts.OnEditFocusGained();check(not field.searchHint:IsShown());field.scripts.OnEditFocusLost();check(field.searchHint:IsShown())
    field:SetText('Linen');field.scripts.OnTextChanged();eq(changes,1);check(not field.searchHint:IsShown())
    field:SetText('');field.scripts.OnTextChanged();eq(changes,2);check(field.searchHint:IsShown());eq(#T.calls(),0)
end)
test('programmatic coin input changes notify once with the complete price and ignore unchanged values',function()
    reset();local field=A.CreateCoinInput(T.widget(),0,0,nil);local seen={}
    for _,box in ipairs(field.fields)do local set=box.SetText
        box.SetText=function(self,text)set(self,text);self.scripts.OnTextChanged(self)end
    end
    field.changed=function()seen[#seen+1]=field:GetCopper()end
    field:SetCopper(12345);eq(#seen,1);eq(seen[1],12345)
    field:SetCopper(12345);eq(#seen,1);field:SetCopper(99);eq(#seen,2);eq(seen[2],99)
    field.fields[2]:SetText('2');eq(#seen,3);eq(seen[3],299);eq(#T.calls(),0)
end)
test('editing the selling price updates both the draft total and saved competition immediately',function()
    reset();T.setupItem(101,2,4,10);T.archivePrice(100,{quantity=100})
    T.bag({itemID=101,hyperlink='item:101'});A.OpenSuite('Selling');local f=A.suite
    A.SelectItemRow(M.bags[1]);f.sellQty:SetText('1');f.sellMarketView=true;A.RefreshSuite()
    A.RememberDepth({key=T.key(101),seen=time(),commodity=true,rows={{price=100,available=5},{price=200,available=8}}})
    f.sellPrice:SetCopper(100)
    for _=1,1000 do A.BackgroundTick();A.RefreshSuite();if not A.HistoryPending() and not A.insightJob then break end end
    check(f.itemPane.insights.competition:GetText():find('5 competing',1,true))
    f.sellPrice:SetCopper(200);check(f.itemPane.insights.competition:GetText():find('13 competing',1,true))
    check(T.plain(f.sellNote:GetText()):find('Total: '..A.PlainMoney(200),1,true))
    f.sellPrice.fields[2]:SetText('0');f.sellPrice.fields[3]:SetText('99');f.sellPrice.fields[3].scripts.OnTextChanged()
    check(f.itemPane.insights.competition:GetText():find('0 competing',1,true))
    check(T.plain(f.sellNote:GetText()):find('Total: '..A.PlainMoney(99),1,true));eq(#T.calls(),0);check(not M.pending)
end)
test('DE advanced controls preserve edited values when collapsed without starting a scan',function()
    reset();A.OpenSuite('Disenchant');local f=A.window
    check(f.inputs[1]:IsShown());check(not f.inputs[2]:IsShown());check(f.filterSummary:IsShown())
    f.options.scripts.OnClick();T.choose('Advanced filters');check(f.inputs[2]:IsShown());check(f.inputLabels[4]:IsShown());check(not f.filterSummary:IsShown())
    f.inputs[2]:SetText('17');f.inputs[4]:SetText('2.5')
    f.options.scripts.OnClick();T.choose('Hide advanced filters');A.Refresh();eq(f.inputs[2]:GetText(),'17');eq(f.inputs[4]:GetText(),'2.5')
    A.ApplySettings();eq(A.db.settings.haircut,17);eq(A.db.settings.maxBuyout,25000)
    A.Refresh();eq(f.options:GetText(),'Options *');check(f.filterSummary:GetText():find('17%% buffer'));eq(#T.calls(),0)
end)
test('DE menu blocks live candidate refresh when closed or a task begins after opening',function()
    reset();A.OpenSuite('Disenchant');local f=A.window;A.ahOpen=false
    f.options.scripts.OnClick();check(not option('Verify candidates').enabled);T.choose('Advanced filters');eq(#T.calls(),0)
    A.ahOpen=true;f.options.scripts.OnClick();local live=option('Verify candidates');M.job={};live.scripts.OnClick(live)
    check(not A.Scanner:Busy());eq(#T.calls(),0);M.job=nil
    f.options.scripts.OnClick();T.choose('Bag workbench');eq(A.suite.tab,'Workbench');eq(#T.calls(),0)
end)
test('empty item panels hide unused charts and restore selected history without queries',function()
    reset();A.OpenSuite('Shopping');local pane=A.suite.itemPane
    A.RefreshItemPane(nil);check(not pane.plot:IsShown());check(not pane.history:IsShown());check(not pane.marketToggle:IsShown())
    T.setupItem(101,1,7,1);T.archivePrice(1000);A.SelectItemRow({key=T.key(101),name='Linen',price=1000})
    check(pane.history:IsShown());check(pane.insights:IsShown())
    A.RefreshItemPane(nil);check(not pane.insights:IsShown());check(not pane.history:IsShown());eq(#T.calls(),0)
    A.OpenSuite('Disenchant');A.RefreshDEMini(nil);local mini=A.window.itemPane
    check(not mini.plot:IsShown());check(not mini.history:IsShown())
    A.RefreshDEMini({key=T.key(101)});check(not mini.plot:IsShown());check(mini.history:IsShown());eq(#T.calls(),0)
end)
test('report ranges and selling queue filters use explicit choices without auction requests',function()
    reset();A.OpenSuite('ProfitLoss');local pnl=A.suite.profitLoss
    pnl.range.scripts.OnClick();T.choose('90 days');eq(pnl.days,90);eq(pnl.range:GetText(),'90 days');eq(A.FeatureState().pnlDays,90)
    A.OpenSuite('Accounts');local accounts=A.suite.accountsUI
    accounts.range.scripts.OnClick();T.choose('7 days');eq(accounts.days,7);eq(accounts.range:GetText(),'7 days')
    A.OpenSuite('Performance');A.suite.performanceRange.scripts.OnClick();T.choose('24 hours');eq(A.suite.performanceDays,1);eq(A.suite.performanceRange:GetText(),'24 hours')
    A.OpenSuite('SellQueue');local q=A.suite.savedQueue;q.filter='All';q.selected={id=999}
    q.filterButton.scripts.OnClick();eq(q.filter,'All');T.choose('Needs price');eq(q.filter,'Needs price');eq(q.selected,nil);eq(q.offset,0)
    eq(q.filterButton:GetText(),'Needs price');eq(#T.calls(),0);check(not M.pending)
end)
test('scan recovery stays local and delayed scan-mode menu actions respect busy work',function()
    reset();A.OpenSuite('Settings');local f=A.suite
    f.scanMode.scripts.OnClick();local choice=option('Scan: Exhaustive');M.job={};choice.scripts.OnClick(choice);check(not A.scanMode)
    M.job=nil;f.scanMode.scripts.OnClick();T.choose('Load complete scan');check(f.settingsStatus:GetText():find('No compatible complete scan',1,true));eq(#T.calls(),0)
end)
reset()


test('search hints stay centered inside both narrow and wide fields without a stale fixed width',function()
    reset();local field=T.widget();local anchors={};local hint=T.widget()
    hint.SetPoint=function(self,point,...)anchors[point]={...}end
    hint.SetWidth=function(self,width)self.fixedWidth=width end
    hint.SetSize=function(self,width,height)self.fixedWidth=width end
    field.CreateFontString=function()return hint end
    A.SearchHint(field,'Recipe name / ID (Enter)')
    check(anchors.LEFT and anchors.RIGHT,'Search hint can spill into the neighboring dropdown after narrowing')
    local function x(anchor,width)
        local point=anchors[anchor]
        if #point==2 then return (anchor=='RIGHT' and width or 0)+point[1]end
        eq(point[1],field);return (point[2]=='RIGHT' and width or 0)+point[3]
    end
    for _,width in ipairs({335,190,210,345})do
        local left,right=x('LEFT',width),x('RIGHT',width)
        check(left>0 and right<width and right>left)
        eq(left,width-right);eq((left+right)/2,width/2);check(not hint.fixedWidth)
    end
    eq(field:GetText(),'');eq(#T.calls(),0)
end)


test('currency colors preserve visible amounts and exact editable coin values',function()
    reset()
    for _,amount in ipairs({0,1,99,100,12345,-12345,.49,.5,99999999})do
        eq(T.plain(A.Money(amount)),A.PlainMoney(amount))
    end
    eq(A.Money(12345),'|cffe2bd681g|r |cffc2c7d023s|r |cffc58c6345c|r')
    eq(T.plain(A.ColorMoney('<0.001c')),'<0.001c')
    local field=A.CreateCoinInput(T.widget(),0,0,12345)
    for i,unit in ipairs({'g','s','c'})do
        local box=field.fields[i];local rgb
        box.SetTextColor=function(self,...)rgb={...}end
        A.Style(box,'EditBox')
        local expected={A.CoinRGB(unit)}
        for channel=1,4 do eq(rgb[channel],expected[channel])end
        check(not box:GetText():find('|',1,true));eq(box.faCoinUnit,unit)
    end
    eq(field:GetCopper(),12345);eq(P:ParseMoney(A.PlainMoney(12345)),12345)
    field.fields[3]:SetText('46');eq(field:GetCopper(),12346);eq(#T.calls(),0)
end)

test('coin colors retain profit loss and missing-price cues around amounts',function()
    reset()
    local loss=A.ProfitText('Loss: '..A.Money(-12345)..' per craft',-12345)
    eq(T.plain(loss),'Loss: -1g 23s 45c per craft')
    check(loss:find('|cffef8585Loss: -|cffe2bd681g|r',1,true))
    check(loss:find('|r|cffef8585 per craft|r',1,true))
    for _,unit in ipairs({'g','s','c'})do check(loss:find('|cff'..A.CoinColors[unit],1,true))end
    local gain=A.ProfitText('Profit: '..A.Money(12345)..' after fees',12345)
    check(gain:find('|cff71d9a1Profit: ',1,true));check(gain:find('|r|cff71d9a1 after fees|r',1,true))
    eq(A.MoneyText(nil),'|cffe5b56f--|r');eq(A.MoneyText(nil,'profit','Unknown'),'|cffe5b56fUnknown|r')
    eq(A.ValueText('Server busy for 10s','warning',true),'|cffe5b56fServer busy for 10s|r')
end)
