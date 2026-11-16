local _, A = ...
local M=A.Market
A.AccountingPages={Ledger="Transactions",ProfitLoss="Overview",Performance="Sales",Accounts="Characters"}
function A.AccountingFilters()
    local days=A.FeatureState().pnlDays
    days=(days==1 or days==7 or days==30 or days==90) and days or 30
    return A.ViewChoice("accountingScope",A.ViewChoice("pnlScope",A.ViewChoice("accountScope","character"))),
        A.ViewChoice("accountingDays",days)
end
function A.SyncAccountingView(tab)
    if not A.AccountingPages[tab] then return end
    local f=A.suite;local scope,days=A.AccountingFilters();local selection=scope~="character" and scope or nil
    if tab=="ProfitLoss" then f.profitLoss.accountSelection,f.profitLoss.days=selection,days
    elseif tab=="Accounts" then f.accountsUI.selection,f.accountsUI.days=selection or M.scope,days
    elseif tab=="Performance" then f.performanceDays=days end
end
function A.SetAccountingFilters(scope,days)
    if M.pending then return end
    if scope~=nil then A.SaveViewChoice("accountingScope",scope)end
    if days then A.SaveViewChoice("accountingDays",days)end
    local f=A.suite
    if f then
        f.selected,f.offset=nil,0;A.SyncAccountingView(f.tab);A.RefreshSuite()
    end
end
function A.AccountingReport()
    local scope,days=A.AccountingFilters()
    scope=scope=="character" and M.scope or scope
    local r=A.AccountReport(days,scope)
    if not r and A.accountJob then A.AccountWork(A.WorkBudget(100,1));r=A.AccountReport(days,scope)end
    return r
end
-- Accumulated by AccountWork under its existing frame budget; no second ledger pass.
function A.AddAccountingEntry(report,scope,e)
    if e.at<report.totals.from or e.at>report.totals.to then return end
    report.ledgerRows=report.ledgerRows or {};report.salesGroups=report.salesGroups or {};report.salesRows=report.salesRows or {}
    local profit,complete=A.RealizedResult(e)
    report.ledgerRows[#report.ledgerRows+1]={key=e.key or A.BasicKey(0),name=e.kind..": "..(e.name or "Unknown item"),
        quantity=e.quantity,price=e.cash,profit=profit,seen=e.at,entry=e,link=e.link,accountScope=scope,status=e.source}
    if e.kind=="Sale" then
        local gross=e.proceeds and e.proceeds+(e.fee or 0)
        report.saleHistoryRows=report.saleHistoryRows or {}
        report.saleHistoryRows[#report.saleHistoryRows+1]={key=e.key or A.BasicKey(0),name=e.name or "Unknown item",
            quantity=e.quantity,price=gross and e.quantity and e.quantity>0 and gross/e.quantity or nil,
            proceeds=e.proceeds,gross=gross,profit=profit,seen=e.at,entry=e,link=e.link,accountScope=scope,workflow="saleHistory"}
    end
    if e.kind~="Sale" and e.kind~="Expiration" and e.kind~="Cancellation" then return end
    local id=scope.."/"..(e.key and A.Key(e.key) or e.name or "?")
    local r=report.salesGroups[id]
    if not r then
        r={key=e.key or A.BasicKey(0),name=e.name or "Unknown item",link=e.link,accountScope=scope,groupKey=id,
            quantity=0,price=0,profit=0,fee=0,lost=0,unknown=0,expired=0,cancelled=0,sales=0,workflow="performance"}
        report.salesGroups[id]=r;report.salesRows[#report.salesRows+1]=r
    end
    r.seen=math.max(r.seen or 0,e.at)
    if e.kind=="Sale" then
        r.quantity=r.quantity+(e.quantity or 0);r.price=r.price+(e.proceeds or 0);r.fee=r.fee+(e.fee or 0);r.sales=r.sales+1
    else
        if e.kind=="Expiration" then r.expired=r.expired+1 else r.cancelled=r.cancelled+1 end
        r.lost=r.lost+(e.lostDeposit or 0);r.fee=r.fee-(e.cash or 0)
    end
    r.profit=r.profit+(profit or 0);if complete==false then r.unknown=r.unknown+1 end
    r.status=A.CharacterLabel(scope).." | "..(r.unknown>0 and r.unknown.." unknown costs" or "Recorded costs known")
end
function A.AccountingLedgerRows()
    local r=A.AccountingReport()
    if not r then return {},true end
    return r.ledgerRows or {},false
end
function A.SaleHistoryRows()
    local r=A.AccountingReport()
    return r and r.saleHistoryRows or {},not r
end
function A.AccountingSalesRows()
    local r=A.AccountingReport()
    return r and r.salesRows or {},not r
end
local function button(p,text,x,w,fn)
    local b=CreateFrame("Button",nil,p,"UIPanelButtonTemplate");b:SetPoint("TOPLEFT",x,-76);b:SetSize(w,25)
    b:SetText(text);b:SetScript("OnClick",fn);A.Style(b,"Button");A.MarkDropdown(b);return b
end
function A.RefreshAccountingNavigation()
    local f=A.suite;local sales=f.tab=="SaleHistory";local title=sales and "Auction sales" or A.AccountingPages[f.tab];if not title then return end
    local p=f.panels[f.tab];local v=p.accounting
    if not v then
        v={};p.accounting=v
        v.mode=button(p,title,20,175,function()
            A.ChoiceMenu(p,v.mode,{{text="Overview",value="ProfitLoss"},{text="Transactions",value="Ledger"},
                {text="Sales",value="Performance"},{text="Characters",value="Accounts"}},f.tab,
                function(tab)A.OpenSuite(tab)end,"ForeverAccountingMenu")
        end)
        v.scope=button(p,"",205,290,function()
            local scope=A.AccountingFilters();scope=scope~="character" and scope or nil
            A.ChoiceMenu(p,v.scope,A.AccountScopeChoices(scope),scope,function(value)A.SetAccountingFilters(value or "character")end,"ForeverAccountingMenu")
        end)
        v.range=button(p,"",510,160,function()
            local _,days=A.AccountingFilters()
            A.ChoiceMenu(p,v.range,A.RangeChoices(true),days,function(value)A.SetAccountingFilters(nil,value)end,"ForeverAccountingMenu")
        end)
    end
    local scope,days=A.AccountingFilters()
    v.mode:SetText(title);v.mode:SetShown(not sales)
    v.scope:SetText(A.AccountScopeText(scope~="character" and scope or nil));v.range:SetText(A.RangeLabel(days))
    for _,b in pairs(v)do b:SetEnabled(not M.pending)end
    if sales and not p.salesHint then
        v.scope:ClearAllPoints();v.scope:SetPoint("TOPLEFT",20,-76)
        v.range:ClearAllPoints();v.range:SetPoint("TOPLEFT",325,-76)
        local hint=p:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall");p.salesHint=hint
        hint:SetPoint("TOPLEFT",20,-119);hint:SetSize(620,36);hint:SetJustifyH("LEFT");hint:SetJustifyV("TOP")
        hint:SetText("Settled auction sales. Recorded when auction mail is read.\nNet proceeds exclude the AH fee and returned deposit.");A.Style(hint,"Font")
    end
    if f.tab=="ProfitLoss" then f.profitLoss.scope:Hide();f.profitLoss.range:Hide()
    elseif f.tab=="Accounts" then f.accountsUI.scope:Hide();f.accountsUI.range:Hide()
    elseif f.tab=="Performance" then f.performanceRange:Hide()end
end
