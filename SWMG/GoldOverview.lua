local _, A = ...
A.WorkflowParents.GoldOverview = "Ledger"

-- Keep the first and most recent observation in each 15-minute slot. Money
-- events never trigger a ledger rebuild or an auction request.
function A.WalletBalance()
    if not GetMoney then return end
    local balance = GetMoney()
    if (issecretvalue and issecretvalue(balance)) or type(balance) ~= "number"
        or balance < 0 or balance >= 1e15 or balance ~= math.floor(balance) then return end
    return balance
end
function A.RecordWallet()
    local state = A.FeatureState()
    if not state or not A.MarketGroup(A.Market.scope) then return end
    local balance = A.WalletBalance()
    if not balance then return end
    local stamp = time()
    local history = state.walletHistory or {}
    local last = history[#history]
    if last and stamp < last.at then return end
    local slot = math.floor(stamp / 900)
    if last and math.floor(last.at / 900) == slot then
        if last.gold == balance then return end
        local first = history[#history - 1]
        if last.at == stamp or first and math.floor(first.at / 900) == slot then
            last.at, last.gold = stamp, balance
        else
            history[#history + 1] = {at=stamp, gold=balance}
        end
    else
        history[#history + 1] = {at=stamp, gold=balance}
    end
    state.walletHistory = history
    A.walletRevision = (A.walletRevision or 0) + 1
    if A.suite and A.suite.tab == "GoldOverview" then A.uiRevision = (A.uiRevision or 0) + 1 end
end

local function lastSample(history, stamp)
    local low, high = 1, #history
    while low <= high do
        local mid = math.floor((low + high) / 2)
        if history[mid].at <= stamp then low = mid + 1 else high = mid - 1 end
    end
    return high
end

function A.WalletChart(report, now)
    local from, cutoff = now - report.days * 86400, now - A.HISTORY_SECONDS
    local owners, streams = {}, {}
    local result = {from=from, to=now, points={}, tracked=0, characters=0}
    local start = from
    for _, character in ipairs(report.characters) do
        local id = character.identity or character.scope
        local owner = owners[id]
        if not owner then
            owner = {gold=0}; owners[id] = owner
            result.characters = result.characters + 1
        end
        local history = character.state.walletHistory
        if history and #history > 0 then
            local first = history[lastSample(history, cutoff - 1) + 1]
            if first and first.at <= now then
                if not owner.first then result.tracked = result.tracked + 1 end
                owner.first = math.min(owner.first or first.at, first.at)
                streams[#streams + 1] = {history=history, owner=owner}
            end
        end
    end
    if result.tracked == 0 then return result end
    for _, owner in pairs(owners) do start = math.max(start, owner.first or start) end
    result.from, result.to = A.LocalMidnight(start), A.LocalMidnight(now)

    -- Seed the combined balance before the range. Only real observations
    -- within the range count towards a day's average.
    local balance, at = 0, math.huge
    for _, stream in ipairs(streams) do
        local index = lastSample(stream.history, start - 1)
        local prior, owner = stream.history[index], stream.owner
        if prior and prior.at >= cutoff and prior.at >= (owner.at or 0) then
            balance = balance + prior.gold - owner.gold
            owner.at, owner.gold = prior.at, prior.gold
        end
        stream.index = index + 1
        local sample = stream.history[stream.index]
        if sample then at = math.min(at, sample.at) end
    end

    -- Merge the chronological histories. Aliases and characters updated in
    -- the same second contribute one observation of the combined balance.
    local point, nextDay
    while at <= now do
        local nextAt = math.huge
        for _, stream in ipairs(streams) do
            local sample = stream.history[stream.index]
            while sample and sample.at == at do
                balance = balance + sample.gold - stream.owner.gold
                stream.owner.gold = sample.gold
                stream.index = stream.index + 1
                sample = stream.history[stream.index]
            end
            if sample then nextAt = math.min(nextAt, sample.at) end
        end
        if not nextDay or at >= nextDay then
            point = {at=A.LocalMidnight(at), amount=0, samples=0}
            result.points[#result.points + 1] = point
            nextDay = A.LocalMidnight(at, 1)
        end
        point.amount = point.amount + balance
        point.samples = point.samples + 1
        at = nextAt
    end
    result.balance = balance
    for _, daily in ipairs(result.points) do
        daily.amount = math.floor(daily.amount / daily.samples + .5)
        result.low = math.min(result.low or daily.amount, daily.amount)
        result.high = math.max(result.high or daily.amount, daily.amount)
    end
    return result
end

local activityKind = {Sale="sold", Purchase="bought", Cancellation="cancelled", Expiration="expired"}
function A.AccumulateGoldActivity(report, scope, entry)
    local field = activityKind[entry.kind]
    if not field then return end
    if not report.activityByDay then
        report.activityByDay, report.goldActivity, report.itemTradeTotals = {}, {}, {}
        report.bestItem, report.biggestTrade = {}, {}
    end
    local day = date("%Y-%m-%d", entry.at)
    local key = scope .. "/" .. day
    local row = report.activityByDay[key]
    if not row then
        row = {scope=scope, day=day, at=entry.at, sold=0, bought=0, cancelled=0, expired=0, sales=0, spent=0}
        report.activityByDay[key] = row
        report.goldActivity[#report.goldActivity + 1] = row
    end
    row.at = math.max(row.at, entry.at)
    row[field] = row[field] + (entry.quantity or 0)
    if field ~= "sold" and field ~= "bought" then return end
    local amount
    if field == "sold" then amount = entry.proceeds; row.sales = row.sales + (amount or 0)
    else amount = entry.cash and math.max(0, -entry.cash); row.spent = row.spent + (amount or 0) end
    if not amount then return end
    local name = entry.name or (entry.key and ("Item " .. entry.key.itemID)) or "Unknown item"
    local id = field .. "/" .. (entry.key and A.Key(entry.key) or name)
    local total = report.itemTradeTotals[id]
    if not total then total = {name=name, amount=0}; report.itemTradeTotals[id] = total end
    total.amount = total.amount + amount
    local best = report.bestItem[field]
    if not best or total.amount > best.amount or total.amount == best.amount and name < best.name then
        report.bestItem[field] = total
    end
    local biggest = report.biggestTrade[field]
    if not biggest or amount > biggest.amount or amount == biggest.amount and name < biggest.name then
        report.biggestTrade[field] = {name=name, amount=amount}
    end
end

local function label(parent, x, y, width, role)
    local font = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    font:SetPoint("TOPLEFT", x, -y); font:SetSize(width, 19)
    font:SetJustifyH("LEFT"); font:SetJustifyV("MIDDLE"); font:SetWordWrap(false)
    A.Style(font, "Font")
    if role then A.TextRole(font, role) end
    return font
end

local function button(parent, text, x, y, width, click)
    local b = A.CreateActionButton(parent)
    b:SetPoint("TOPLEFT", x, -y); b:SetSize(width, 23)
    b:SetText(text); b:SetScript("OnClick", click)
    return b
end

local function background(parent, alpha)
    local fill = parent:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints(parent); fill:SetColorTexture(1, 1, 1, alpha)
end

local function feedRow(v, i)
    local row = CreateFrame("Frame", nil, v.feed)
    row:SetPoint("TOPLEFT", 0, -(i-1)*76); row:SetSize(263, 73)
    background(row, i%2 == 1 and .045 or .021)
    row.title = label(row, 7, 2, 249, "heading")
    row.sales = label(row, 7, 19, 249)
    row.spent = label(row, 7, 36, 249)
    row.other = label(row, 7, 53, 249, "muted")
    return row
end

function A.LayoutGoldActivity(v)
    local count = math.min(80, 6 + math.floor(A.CanvasExtraHeight(A.suite)/76))
    v.feed:SetHeight(count*76)
    local rows = v.report and v.report.goldActivity or {}
    v.offset = math.max(0, math.min(v.offset, #rows-count))
    for i = 1, math.max(count, #v.feedRows) do
        local frame = v.feedRows[i]
        if not frame and i<=count then frame=feedRow(v,i); v.feedRows[i]=frame end
        local row = i<=count and rows[v.offset+i]
        frame:SetShown(row and true or false)
        if row then
            frame.title:SetText(date("%b %d", row.at) .. "  |  " .. A.CharacterLabel(row.scope))
            frame.sales:SetText(row.sold .. " sold  " .. A.MoneyText(row.sales, "positive"))
            frame.spent:SetText(row.bought .. " purchased  " .. A.MoneyText(row.spent, "cost"))
            frame.other:SetText(row.cancelled .. " cancelled  |  " .. row.expired .. " expired")
        end
    end
    v.feedEmpty:SetShown(#rows==0)
    v.feedEmpty:SetText(v.report and "No auction activity in this range." or "Loading recorded activity...")
    v.up:SetEnabled(v.offset>0); v.down:SetEnabled(v.offset+count<#rows)
end

local function section(p, title, y)
    local box=CreateFrame("Frame",nil,p);box:SetPoint("TOPLEFT",305,-y);box:SetSize(752,81)
    background(box,.035)
    label(box,10,2,724,"heading"):SetText(title)
    local fields={label(box,10,24,365),label(box,382,24,360),label(box,10,48,365),label(box,382,48,360)}
    box:EnableMouse(true)
    A.HelpTip(box,title,function()
        local lines={}
        for _,field in ipairs(fields) do lines[#lines+1]=field:GetText() or "" end
        return table.concat(lines,"\n")
    end)
    return fields
end

local function pointTip(self)
    if not self.data then return end
    GameTooltip:SetOwner(self,"ANCHOR_TOP"); GameTooltip:ClearLines()
    GameTooltip:AddLine(date(self.data.samples and "%b %d" or "%b %d %H:%M",self.data.at))
    GameTooltip:AddDoubleLine(self.legend,A.Money(self.data.amount))
    GameTooltip:Show()
end

local function drawChart(v, points, low, high, start, finish)
    for _,point in ipairs(v.marks) do point:Hide(); point.line:Hide() end
    if #points==0 then
        for _,axis in ipairs(v.axis) do axis:SetText("") end
        v.from:SetText("");v.to:SetText("")
        return
    end
    local padding=math.max(1,(high-low)*.08)
    low,high=math.max(0,low-padding),high+padding
    for i,axis in ipairs(v.axis) do axis:SetText(A.MoneyText(low+(high-low)*(i-1)/2)) end
    local spending=v.mode=="Spending"
    local dateFormat=spending and "%b %d %H:%M" or "%b %d"
    v.from:SetText(date(dateFormat,start));v.to:SetText(finish~=start and date(dateFormat,finish) or "")
    local previousX,previousY
    for i,p in ipairs(points) do
        local mark=v.marks[i]
        if not mark then
            mark=CreateFrame("Button",nil,v.plot);v.marks[i]=mark
            mark.fill=mark:CreateTexture(nil,"ARTWORK");mark.fill:SetAllPoints(mark)
            mark.line=v.plot:CreateLine(nil,"ARTWORK");mark.line:SetTexture("Interface\\Buttons\\WHITE8X8");mark.line:SetThickness(2)
            mark:SetScript("OnEnter",pointTip);mark:SetScript("OnLeave",function()GameTooltip:Hide()end)
        end
        local x=finish>start and (p.at-start)/(finish-start)*v.width or v.width/2
        local y=(p.amount-low)/(high-low)*v.height
        mark:ClearAllPoints()
        if spending then
            local width=v.width/#points
            mark:SetPoint("BOTTOM",v.plot,"BOTTOMLEFT",x,0)
            mark:SetSize(math.max(2,width*.7),math.max(1,y));mark.fill:SetColorTexture(.84,.65,.40,.85)
        else
            mark:SetPoint("CENTER",v.plot,"BOTTOMLEFT",x,y);mark:SetSize(5,5)
            mark.fill:SetColorTexture(.47,.83,.73,.9)
            if previousX then
                mark.line:SetStartPoint("BOTTOMLEFT",v.plot,previousX,previousY)
                mark.line:SetEndPoint("BOTTOMLEFT",v.plot,x,y)
                mark.line:SetVertexColor(.47,.83,.73,.9);mark.line:Show()
            end
        end
        mark.data,mark.legend=p,spending and "Recorded purchases" or "Average player gold"
        mark:Show();previousX,previousY=x,y
    end
end

function A.BuildGoldOverview(f)
    local p=f.panels.GoldOverview
    local v={mode="Player gold",offset=0,feedRows={},axis={},marks={},width=629,height=143}
    f.goldOverview=v
    label(p,20,110,175,"heading"):SetText("Gold activity")
    v.feed=CreateFrame("Frame",nil,p);v.feed:SetPoint("TOPLEFT",20,-140);v.feed:SetWidth(263);v.feed:EnableMouseWheel(true)
    local function scroll(amount) v.offset=v.offset+amount;A.LayoutGoldActivity(v) end
    v.feed:SetScript("OnMouseWheel",function(_,delta)scroll(-delta)end)
    v.up=button(p,"^",221,107,27,function()scroll(-1)end)
    v.down=button(p,"v",252,107,27,function()scroll(1)end)
    v.feedEmpty=label(v.feed,6,4,251,"muted")
    v.head=label(p,305,110,510,"title")
    v.modeButton=button(p,v.mode,858,107,199,function()
        A.ChoiceMenu(p,v.modeButton,{{text="Player gold",value="Player gold"},{text="Spending",value="Spending"}},v.mode,
            function(mode)v.mode=mode;A.RefreshGoldOverview()end,"SWMGGoldChartMenu")
    end);A.MarkDropdown(v.modeButton)
    v.plot=CreateFrame("Frame",nil,p);v.plot:SetPoint("TOPLEFT",421,-151);v.plot:SetSize(v.width,v.height)
    for i=1,3 do
        local y=(i-1)*v.height/2
        local grid=v.plot:CreateTexture(nil,"BACKGROUND");grid:SetSize(v.width,1);grid:SetPoint("BOTTOMLEFT",0,y);grid:SetColorTexture(1,1,1,.12)
        v.axis[i]=label(p,299,294-y-9,116,"muted");v.axis[i]:SetJustifyH("RIGHT")
    end
    v.empty=label(v.plot,25,58,v.width-50,"muted");v.empty:SetJustifyH("CENTER")
    v.from=label(p,421,300,270,"muted")
    v.to=label(p,791,300,259,"muted");v.to:SetJustifyH("RIGHT")
    v.chartNote=label(p,305,332,751)
    v.sales=section(p,"Sales",362);v.expenses=section(p,"Expenses",450);v.profit=section(p,"Profit",538)
    v.note=label(p,305,626,752,"muted")
end

local function topText(title,record)
    return title .. "  " .. (record and (A.MoneyText(record.amount) .. "  " .. record.name) or "--")
end

function A.RefreshGoldOverview()
    local v=A.suite.goldOverview
    local scope,days=A.AccountingFilters()
    if scope~=v.scope or days~=v.days or v.owner~=A.db then
        v.report,v.offset,v.scope,v.days,v.owner=nil,0,scope,days,A.db
    end
    local report=A.AccountingReport()
    v.modeButton:SetText(v.mode)
    if not report then
        v.note:SetText("Updating recorded activity...")
        if v.report then return end
        for _,group in ipairs({v.sales,v.expenses,v.profit}) do for _,field in ipairs(group) do field:SetText("") end end
        v.head:SetText(v.mode);v.empty:SetText("Preparing...");v.chartNote:SetText("")
        drawChart(v,{},0,0,0,1);A.LayoutGoldActivity(v)
        return
    end
    local revision=A.walletRevision or 0
    if v.report==report and v.shownMode==v.mode and v.walletRevision==revision then
        v.note:SetText(v.coverage)
        return
    end
    local newReport=v.report~=report
    v.report,v.walletRevision,v.shownMode=report,revision,v.mode
    local t=report.totals
    if newReport then
        A.LayoutGoldActivity(v)
        local best,big=report.bestItem or {},report.biggestTrade or {}
        v.sales[1]:SetText("Total after AH fees  "..A.MoneyText(t.saleNet,"positive"))
        v.sales[2]:SetText("Average per day  "..A.MoneyText(t.saleNet/days,"positive"))
        v.sales[3]:SetText(topText("Top item",best.sold));v.sales[4]:SetText(topText("Largest sale",big.sold))
        v.expenses[1]:SetText("Total purchases  "..A.MoneyText(t.purchases,"cost"))
        v.expenses[2]:SetText("Average per day  "..A.MoneyText(t.purchases/days,"cost"))
        v.expenses[3]:SetText(topText("Top item",best.bought));v.expenses[4]:SetText(topText("Largest purchase",big.bought))
        local tradeNet=t.saleNet-t.purchases
        v.profit[1]:SetText("Sales less purchases  "..A.MoneyText(tradeNet,"profit"))
        v.profit[2]:SetText("Average per day  "..A.MoneyText(tradeNet/days,"profit"))
        v.profit[3]:SetText("Known realized P/L  "..A.MoneyText(t.valued>0 and t.profit or nil,"profit","Unknown"))
        v.profit[4]:SetText(t.unknown.." outcomes with incomplete costs")
        v.coverage="Recorded trades and settled auction mail. See Profit details for fees and deposits."
    end
    v.note:SetText(v.coverage)
    if v.mode=="Spending" then
        local points,high={},0
        for _,b in ipairs(t.buckets) do
            points[#points+1]={at=(b.from+b.to)/2,amount=b.purchases}
            high=math.max(high,b.purchases)
        end
        v.head:SetText("Gold spent  "..A.MoneyText(t.purchases,"cost"))
        v.empty:SetText(t.purchases==0 and "No recorded purchases in this range." or "")
        v.chartNote:SetText(days==1 and "Purchases per hour" or "Purchases per 24 hours")
        drawChart(v,t.purchases>0 and points or {},0,high,t.from,t.to)
    else
        local wallet=A.WalletChart(report,time())
        v.head:SetText("Player gold  "..A.MoneyText(wallet.balance,"value","No balance yet"))
        v.empty:SetText(wallet.tracked==0 and "Log in on a character to start recording its gold."
            or #wallet.points==0 and "No balances recorded in this range." or "")
        v.chartNote:SetText("Daily averages   |   High  "..A.MoneyText(wallet.high).."   |   Low  "..A.MoneyText(wallet.low)
            .."   |   Wallets recorded  "..wallet.tracked.."/"..wallet.characters)
        drawChart(v,wallet.points,wallet.low,wallet.high,wallet.from,wallet.to)
    end
end
