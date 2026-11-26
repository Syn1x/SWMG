local _, A = ...
local M=A.Market
A.AccountingPages={Ledger="Transactions",GoldOverview="Overview",ProfitLoss="Profit details",Performance="Sales",Accounts="Characters"}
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
    A.AccumulateGoldActivity(report,scope,e)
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
    A.RefreshSaleProfitChart(r)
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
            A.ChoiceMenu(p,v.mode,{{text="Overview",value="GoldOverview"},{text="Profit details",value="ProfitLoss"},{text="Transactions",value="Ledger"},
                {text="Sales",value="Performance"},{text="Characters",value="Accounts"}},f.tab,
                function(tab)A.OpenSuite(tab)end,"ForeverAccountingMenu")
        end)
        v.scope=button(p,"",205,290,function()
            local scope=A.AccountingFilters();scope=scope~="character" and scope or nil
            local choices=A.AccountScopeChoices(scope)
            if f.tab=="GoldOverview" then
                local seen={}
                local characters=A.AccountCharacters("all")
                for _,character in ipairs(characters) do
                    if character.scope==M.scope or character.scope==scope then seen[character.identity]=true end
                end
                for _,character in ipairs(characters) do
                    if not seen[character.identity] then
                        choices[#choices+1]={text=character.name,value=character.scope}
                        seen[character.identity]=true
                    end
                end
            end
            A.ChoiceMenu(p,v.scope,choices,scope,function(value)A.SetAccountingFilters(value or "character")end,"ForeverAccountingMenu")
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
    if sales and not p.salesChart then
        v.scope:ClearAllPoints();v.scope:SetPoint("TOPLEFT",20,-76)
        v.range:ClearAllPoints();v.range:SetPoint("TOPLEFT",325,-76)
        A.BuildSaleProfitChart(p)
    end
    if f.tab=="ProfitLoss" then f.profitLoss.scope:Hide();f.profitLoss.range:Hide()
    elseif f.tab=="Accounts" then f.accountsUI.scope:Hide();f.accountsUI.range:Hide()
    elseif f.tab=="Performance" then f.performanceRange:Hide()end
end

local function chartLabel(p,x,y,w,text)
    local label=p:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    label:SetPoint("TOPLEFT",x,y);label:SetSize(w,18);label:SetJustifyH("LEFT");label:SetWordWrap(false)
    label:SetText(text or "");A.Style(label,"Font");return label
end
local function dailyMoney(value,role)
    local n=math.abs(value);local sign=value<0 and "-" or ""
    local text=n>=10000 and string.format(n>=10000000 and "%.0fg" or "%.1fg",n/10000)
        or n>=100 and string.format("%.1fs",n/100) or string.format("%.0fc",n)
    return A.ValueText(sign..text,role,true)
end
function A.SaleProfitDayTooltip(bar)
    local b=bar.bucket;if not b then return end
    GameTooltip:SetOwner(bar,"ANCHOR_RIGHT");GameTooltip:ClearLines()
    GameTooltip:AddLine(date("%A, %B %d",b.at),1,1,1)
    GameTooltip:AddDoubleLine("Known sale profit",A.MoneyText(b.valued>0 and b.profit or b.sales==0 and 0 or nil,"profit","Unknown"))
    GameTooltip:AddDoubleLine("Net proceeds",A.MoneyText(b.proceeds))
    GameTooltip:AddLine(b.sales.." sales | "..b.units.." items | "..b.valued.." with recorded costs",.74,.77,.79)
    if b.unknown>0 then
        local missing=b.unknown==1 and "1 sale has an unknown item cost." or b.unknown.." sales have unknown item costs."
        GameTooltip:AddLine(A.WarningText(missing),1,1,1,true)
    end
    GameTooltip:AddLine("Sale profit after the AH fee and item cost. Returned deposits are excluded.",.74,.77,.79,true)
    GameTooltip:AddLine("Grouped by local recorded date, when sale mail was imported. Today is partial.",.74,.77,.79,true)
    GameTooltip:Show()
end
function A.BuildSaleProfitChart(p)
    local v=CreateFrame("Frame",nil,p);p.salesChart=v
    v:SetPoint("TOPLEFT",20,-112);v:SetSize(620,164)
    v.title=chartLabel(v,0,0,310,"Profit by day | Last 7 days");A.TextRole(v.title,"heading")
    v.total=chartLabel(v,310,0,310);v.total:SetJustifyH("RIGHT")
    local plot=CreateFrame("Frame",nil,v);plot:SetPoint("TOPLEFT",0,-46);plot:SetSize(620,76)
    v.plot=plot;v.zero=plot:CreateTexture(nil,"BACKGROUND");v.zero:SetSize(620,1);v.zero:SetColorTexture(1,1,1,.2)
    v.bars={}
    for i=1,7 do
        local bar=CreateFrame("Button",nil,plot);v.bars[i]=bar
        bar:SetPoint("BOTTOMLEFT",(i-1)*620/7,0);bar:SetSize(620/7,76)
        bar.fill=bar:CreateTexture(nil,"ARTWORK")
        bar.value=chartLabel(v,(i-1)*620/7,-24,620/7);bar.value:SetJustifyH("CENTER")
        bar.day=chartLabel(v,(i-1)*620/7,-126,620/7);bar.day:SetJustifyH("CENTER");A.TextRole(bar.day,"muted")
        bar:SetScript("OnEnter",A.SaleProfitDayTooltip);bar:SetScript("OnLeave",function()GameTooltip:Hide()end)
    end
    v.note=chartLabel(v,0,-147,620);A.TextRole(v.note,"muted")
end
function A.RefreshSaleProfitChart(report)
    local f=A.suite;if not f or f.tab~="SaleHistory" then return end
    local v=f.panels.SaleHistory.salesChart;if not v then return end
    local scope=A.AccountingFilters();scope=scope=="character" and M.scope or scope
    if not report then
        -- Retain this scope's last chart during a budgeted rebuild; a scope
        -- change must never temporarily display another character's profits.
        if v.scope~=scope or v.owner~=A.db then
            v.week=nil;v.title:SetText("Last 7 days");v.total:SetText("");v.zero:Hide()
            for _,bar in ipairs(v.bars)do bar.bucket=nil;bar.fill:Hide();bar.value:SetText("");bar.day:SetText("")end
        end
        v.preparing=true;v.note:SetText("Updating recorded sales...");return
    end
    local week=report.saleProfitWeek
    if v.week==week and not v.preparing then return end
    v.week,v.scope,v.owner,v.preparing=week,scope,A.db,nil
    local proceedsOnly = week.sales > 0 and week.valued == 0
    local field = proceedsOnly and "proceeds" or "profit"
    v.title:SetText(proceedsOnly and "Net proceeds by day | Last 7 days" or "Profit by day | Last 7 days")
    local low,high,total=0,0,0
    for _,b in ipairs(week.buckets)do
        low=math.min(low,b[field]);high=math.max(high,b[field]);total=total+b[field]
    end
    local span=math.max(1,high-low);local zero=-low/span*76
    v.zero:ClearAllPoints();v.zero:SetPoint("BOTTOMLEFT",0,zero);v.zero:Show()
    for i,b in ipairs(week.buckets)do
        local bar=v.bars[i];bar.bucket=b
        local plotted = proceedsOnly and b.sales>0 or b.valued>0
        bar.role = proceedsOnly and "value" or b.valued>0 and A.ProfitRole(b.profit) or b.unknown>0 and "warning" or "muted"
        local partial = not proceedsOnly and b.unknown>0 and "*" or ""
        bar.value:SetText(plotted and dailyMoney(b[field],bar.role)..partial or b.unknown>0 and A.WarningText("Unknown") or A.ValueText("--","muted",true))
        bar.day:SetText(i==7 and "Today" or date("%a %d",b.at))
        local y=(b[field]-low)/span*76
        bar.height=math.max(1,math.abs(y-zero));bar.base=math.min(zero,y)
        bar.fill:ClearAllPoints();bar.fill:SetPoint("BOTTOMLEFT",20,bar.base)
        bar.fill:SetSize(620/7-40,bar.height);bar.fill:SetColorTexture(A.ValueRGB(bar.role));bar.fill:SetAlpha(.72)
        bar.fill:SetShown(plotted)
    end
    v.total:SetText(proceedsOnly and "Net proceeds: "..A.MoneyText(total) or "Known total: "..A.MoneyText(total,"profit"))
    v.note:SetText(week.sales==0 and "No recorded sales in the last 7 days. Import sale mail to add them."
        or proceedsOnly and "Net proceeds after AH fees. Profit is unknown until item costs are recorded."
        or week.unknown>0 and (week.unknown.." sales with unknown costs excluded | Recorded dates; today is partial")
        or "After fees and item costs | Recorded dates; today is partial")
end
