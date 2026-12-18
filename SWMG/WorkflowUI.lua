local _, A = ...
local M = A.Market
local function label(p, text, x, y, w, h)
    local f = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    A.AnchorTableControl(f,p,x,y); f:SetSize(w, h or 24); f:SetJustifyH("LEFT"); f:SetJustifyV("TOP"); f:SetText(text)
    return A.Style(f, "Font")
end
local function button(p, text, x, y, w, fn)
    local f = A.CreateActionButton(p)
    A.AnchorTableControl(f,p,x,y); f:SetSize(w, 25); f:SetText(text); f:SetScript("OnClick", fn)
    return f
end
local function input(p, text, x, y, w)
    local f = A.CreateTextField(p)
    A.AnchorTableControl(f,p,x,y); f:SetSize(w, 25); f:SetAutoFocus(false); f:SetText(text)
    f:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return f
end
local function money(n,role) return A.MoneyText(n,role,"Unknown") end
local function outputsText(outputs, maximum)
    local ids, lines = {}, {}
    for id in pairs(outputs or {}) do ids[#ids + 1] = id end; table.sort(ids)
    for i, id in ipairs(ids) do
        if maximum and i > maximum then lines[#lines + 1] = "...hover the row for all materials"; break end
        local depth = A.DepthQuote(A.KeyForLink(id), outputs[id])
        lines[#lines + 1] = A.ItemLabel({itemID=id,name=A.Materials[id]}) .. " x" .. string.format("%.2f", outputs[id])
            .. (depth and (" | " .. depth.available .. " competing units") or "")
    end
    return table.concat(lines, "\n")
end
local function expectedOutputs(row)
    local outputs = {}; for _, output in ipairs(row.breakdown or {}) do outputs[output.id] = output.expected * row.quantity end
    return outputs
end
function A.WorkflowData(tab)
    if tab == "VendorFlips" then
        local rows,summary,pending=A.VendorFlipRows(A.FeatureState().filters.vendorFlips)
        A.suite.vendorFlipSummary=summary
        return rows,{"Vendor item", "Pack", "Cost / item", "Profit / pack", "Last stock"},pending and "Comparing visited vendors with saved AH prices..."
            or summary.known==0 and "Visit a vendor to record its prices and stock. Existing vendor quotes are reused. Then return here to compare with your saved market."
            or "No profitable vendor offers match. "..summary.unpriced.." missing AH prices; "..summary.loading.." missing item details. Visit vendors and update saved market prices as needed."
    elseif tab == "Workbench" then
        local results = A.suite.workbenchMode == "results"
        return results and A.WorkbenchResults() or A.WorkbenchRows(), {"Bag item / result", "Qty", "Cost", "Est. profit", "Status"},
            results and "Recognized disenchant results appear here. Older entries may not contain output details."
                or "Bag gear appears here with known purchase costs and DE estimates. Keep / protect marks an exact item variant."
    elseif tab == "SaleHistory" then
        local rows,pending=A.SaleHistoryRows()
        return rows,{"Item sold","Qty","Unit sale","Net proceeds","Profit","Recorded"},pending and "Preparing auction sales..."
            or "No recorded auction sales in this range.\nOpen your mailbox to import settled sales, or choose a longer range."
    elseif tab == "Performance" then return A.AccountingSalesRows(), {"Item", "Sold", "Net proceeds", "Known profit", "Cost coverage"}, "No recorded auction outcomes in this range.\nCollect auction mail or choose a longer range; a market scan is not needed."
    end
end
function A.WorkflowDetails(row, pane)
    if row.workflow == "vendorFlip" then
        local q=row.vendorQuote
        pane.summary:SetText(row.quantity.." per pack | Buy cost: "..money(row.cost,"cost").."\nAH ask / item: "..money(row.ahPrice)
            .." | Est. pack profit: "..money(row.profit,"profit"))
        pane.stats:SetText((q.vendor or "Unknown vendor").." | "..row.status.."\n"..A.VendorLocation(q))
        pane.context:SetText("Vendor seen "..A.PriceAge(q.at).." | AH "..A.PriceAge(row.seen)
            .."\nFee "..row.cut.."% | Buffer "..row.haircut.."% | Before lost deposits"
            ..(row.starting and "\nSaved starting ask; may be a bid. Check prices." or "\nSaved asking prices do not establish buyer demand.")
            .."\nStock and access may have changed. Revisit before buying.")
    elseif row.workflow == "bags" then
        pane.summary:SetText("Bag quantity: " .. row.quantity .. " | Cost: " .. money(row.cost,"cost")
            .. "\nExpected DE net: " .. money(row.deNet) .. " | Profit: " .. money(row.profit,"profit"))
        pane.context:SetText(row.status .. " | " .. row.knownQuantity .. " units with recorded FIFO cost\n" .. outputsText(expectedOutputs(row), 2))
    elseif row.workflow == "deResult" then
        local e = row.entry
        pane.summary:SetText("Cost: " .. money(e.cost,"cost") .. " | Expected net: " .. money(e.expectedNet)
            .. "\nCollected materials valued at: " .. money(e.actualNet))
        pane.stats:SetText("Recorded " .. date("%m/%d %H:%M", e.at) .. "\nMaterials are not realized gold until sold.")
        pane.context:SetText(e.outputs and outputsText(e.outputs, 3) or "This older entry did not record its material breakdown.")
    elseif row.workflow == "saleHistory" then
        local e=row.entry
        pane.summary:SetText(row.quantity.." sold | Buyer: "..(e.buyer or "Unavailable").."\nUnit sale: "..money(row.price).."\nSale total: "..money(row.gross)
            .." | Net proceeds: "..money(row.proceeds))
        local partial=e.cost==nil and row.profit~=nil and (e.knownQuantity or 0)>0
        local basis=partial and e.knownCost or e.cost
        local costLabel=partial and ("Cost for "..e.knownQuantity.."/"..row.quantity..": ") or "Cost basis: "
        pane.stats:SetText("AH fee: "..money(e.fee,"cost").." | Deposit returned: "..money(e.refund)
            .."\n"..costLabel..money(basis,"cost").." | Realized profit: "..money(row.profit,"profit"))
        local timing=e.saleClock and (e.saleClock.." "..date(e.saleClock=="Listing day" and "%m/%d/%Y" or "%m/%d/%Y %H:%M",row.seen))
            or "Sale time unavailable. Using invoice date."
        pane.context:SetText(A.CharacterLabel(row.accountScope).."\nRecorded "..date("%m/%d/%Y %H:%M",e.recordedAt or row.seen)
            .."\n"..timing)
    elseif row.workflow == "performance" then
        pane.summary:SetText(row.sales .. " settled sales | " .. row.quantity .. " units sold\nNet proceeds: " .. money(row.price) .. " | Known profit: " .. money(row.profit,"profit"))
        pane.stats:SetText("Actual fees: " .. money(row.fee,"cost") .. " | Lost deposits: " .. money(row.lost,"cost")
            .. "\n" .. row.expired .. " expired | " .. row.cancelled .. " cancelled")
        pane.context:SetText(row.unknown .. " outcomes have unknown acquisition cost or deposit.\nOnly units with known costs contribute to sale profit.")
    end
    if A.suite.tab == "Materials" then
        local q = tonumber(A.suite.depthQuantity:GetText()) or 1
        local depth = A.DepthQuote(row.key, q)
        pane.context:SetText(depth and ("Ask depth for " .. q .. " units: " .. money(depth.cost,"cost")
            .. "\nAverage: " .. money(depth.average,"cost") .. " | Competing stock: " .. depth.available
            .. "\n" .. A.PriceAge(depth.at) .. (depth.missing > 0 and (" | Short by " .. depth.missing) or "")
            .. (depth.commodity and "\nAsks are not guaranteed resale demand." or "\nUnit-depth estimate; whole stacks may cost more.")) or "Choose a quantity and Check prices below.\nThe live check excludes your own stock.")
    end
end
function A.AppendWorkflowTooltip(tooltip, row)
    if row.workflow=="vendorFlip" then
        local q=row.vendorQuote
        tooltip:AddLine("Vendor -> AH | "..(q.vendor or "Unknown vendor"),.4,1,.7)
        tooltip:AddLine(A.VendorLocation(q),1,1,1,true)
        tooltip:AddLine(row.quantity.." per pack: cost "..money(row.cost,"cost").." | Est. profit "..money(row.profit,"profit"),1,1,1,true)
        tooltip:AddLine(row.status.." when visited "..A.PriceAge(q.at).."; stock may have changed.",.9,.75,.4,true)
    end
    local outputs = row.workflow == "deResult" and row.entry.outputs or row.breakdown and expectedOutputs(row)
    if outputs and next(outputs) then
        tooltip:AddLine(row.workflow == "deResult" and "Collected materials" or "Expected material output", .4, 1, .7)
        tooltip:AddLine(outputsText(outputs), 1, 1, 1, true)
        tooltip:AddLine("Competing asks are stock observations, not a measure of buyer demand.", .7, .7, .7, true)
    end
    if A.IsProtected(row.key) then tooltip:AddLine("Keep / protected in Shadow Wizard Money Gang", 1, .7, .2) end
end
function A.RefreshWorkflowControls(busy)
    local f, row = A.suite, A.suite.selected
    if f.tab=="Workbench" then
    f.workbenchProtect:SetEnabled(not busy and row ~= nil and row.workflow == "bags")
    f.workbenchProtect:SetText(row and A.IsProtected(row.key) and "Unprotect item" or "Keep / protect item")
    end
    if f.tab=="Selling" then
    f.sellProtect:SetEnabled(not busy and row ~= nil and f.tab == "Selling")
    f.sellProtect:SetText(row and A.IsProtected(row.key) and "Unprotect item" or "Keep / protect")
    end
    if f.tab=="VendorFlips" then
    f.vendorPriceCheck:SetEnabled(not busy and A.ahOpen and row~=nil and row.workflow=="vendorFlip")
    end
    if f.tab=="VendorFlips" and not busy and not M.status then
        local summary=f.vendorFlipSummary or {}
        f.status:SetText("Vendor -> AH | "..(summary.known or 0).." offers recorded | "..A.WarningText((summary.unpriced or 0).." missing AH prices",summary.unpriced or 0).." | "..(summary.loading or 0).." missing item details"
            .."\nSaved quotes; profit assumes the full pack sells.")
    end
    if f.tab == "Performance" then
        f.performanceRange:SetText(A.RangeLabel(f.performanceDays or 30))
        if f.performanceSummaryRows==f.data then return end
        f.performanceSummaryRows=f.data
        local units, proceeds, profit, unknown = 0, 0, 0, 0
        for _, r in ipairs(f.data) do units, proceeds, profit, unknown = units + r.quantity, proceeds + r.price, profit + r.profit, unknown + r.unknown end
        f.performanceSummary:SetText((f.performanceDays or 30) .. " days | " .. units .. " units sold | Net proceeds " .. money(proceeds)
            .. "\nKnown realized profit " .. money(profit,"profit") .. " | " .. A.WarningText(unknown .. " outcomes with incomplete costs",unknown)
            .. (unknown>0 and "\nSelect a sale in Transactions to enter its cost." or ""))
    end
end
function A.BuildWorkflowUI(f)
    A.RegisterSuiteBuilder(f,"Deals",function()
    local p = f.panels.Deals
    f.vendorFlipsButton=button(p,"Vendor -> AH",575,-127,165,function() A.OpenSuite("VendorFlips") end);f.vendorFlipsButton:Hide()
    end)
    A.RegisterSuiteBuilder(f,"VendorFlips",function()
    local p=f.panels.VendorFlips
    f.vendorMode=button(p,"Vendor -> AH",20,-127,180,function()
        A.ChoiceMenu(p,f.vendorMode,{{text="Vendor bargains",value="Vendor bargains"},{text="Saved searches",value="Saved searches"},{text="Vendor -> AH",value="Vendor -> AH"}},"Vendor -> AH",function(value)
            if value=="Vendor -> AH" then return end
            A.SaveViewChoice("dealMode",value);A.OpenSuite("Deals")
        end,"ForeverDealModeMenu")
    end);A.MarkDropdown(f.vendorMode)
    f.vendorQuery=input(p,A.FeatureState().filters.vendorFlips or "",215,-127,230)
    A.SearchHint(f.vendorQuery,"Vendor item name or ID")
    local function filterVendors()
        A.FeatureState().filters.vendorFlips=f.vendorQuery:GetText();f.selected,f.offset=nil,0;M.status=nil;A.RefreshSuite()
    end
    f.vendorQuery:SetScript("OnEnterPressed",function(self)self:ClearFocus();filterVendors()end)
    button(p,A.ActionText.search,455,-127,95,filterVendors)
    button(p,A.ActionText.recalculate,565,-127,150,function()
        A.vendorFlipCache,A.vendorFlipJob=nil,nil;f.selected,f.offset=nil,0;M.status=nil;A.RefreshSuite()
    end)
    f.vendorPriceCheck=button(p,A.ActionText.checkPrices,730,-127,170,function()A.CheckVendorAH(f.selected)end)
    end)
    A.RegisterSuiteBuilder(f,"Selling",function()
    local p = f.sellAdvanced
    f.sellProtect = button(p, "Keep / protect", 430, -607, 135, function()
        if f.selected then A.SetProtected(f.selected.key, not A.IsProtected(f.selected.key)); A.RefreshSuite() end
    end)
    end)
    A.RegisterSuiteBuilder(f,"Workbench",function()
    local p = f.panels.Workbench
    f.workbenchModeButton = button(p, "Bag gear", 180, -127, 190, function()
        A.ChoiceMenu(p,f.workbenchModeButton,{{text="Bag gear",value="bags"},{text="Recorded results",value="results"}},f.workbenchMode or "bags",function(value)
            f.workbenchMode=value;A.SaveViewChoice("workbenchMode",value);f.workbenchModeButton:SetText(value=="results" and "Recorded results" or "Bag gear")
            f.selected,f.offset=nil,0;A.RefreshSuite()
        end,"ForeverWorkbenchChoices")
    end)
    A.MarkDropdown(f.workbenchModeButton)
    f.workbenchQuery = input(p, A.FeatureState().filters.workbench or "", 395, -127, 220)
    A.SearchHint(f.workbenchQuery,"Filter bag items")
    local function filter() A.FeatureState().filters.workbench = f.workbenchQuery:GetText(); f.selected, f.offset = nil, 0; A.RefreshSuite() end
    f.workbenchQuery:SetScript("OnEnterPressed", function(self) self:ClearFocus(); filter() end)
    button(p, "Filter bags", 635, -127, 115, filter)
    button(p, "Refresh bags", 770, -127, 140, function() A.CaptureInventory(false, true); f.selected = nil; A.RefreshSuite() end)
    f.workbenchProtect = button(p, "Keep / protect item", 20, -557, 180, function()
        if f.selected then A.SetProtected(f.selected.key, not A.IsProtected(f.selected.key)); A.RefreshSuite() end
    end)
    label(p, "Protect skips SWMG posting; other game actions remain available.\nDisenchant from your bags. Results are logged automatically.", 225, -535, 820, 110)
    end)
    A.RegisterSuiteBuilder(f,"Materials",function()
    local p = f.panels.Materials
    label(p, "Depth quantity", 25, -587, 120); f.depthQuantity = input(p, "10", 30, -610, 100)
    button(p, A.ActionText.checkPrices, 150, -610, 170, function()
        if not f.selected then return end
        local q = tonumber(f.depthQuantity:GetText())
        if not q or q ~= math.floor(q) or q < 1 or q > 100000 then M:Status("Enter a whole depth quantity from 1 to 100000."); return end
        M:Search(f.selected.key, function(result, reason) M:Status(result and "Price depth updated. Select a material to inspect its quantity scenario." or reason) end)
    end)
    label(p, "Depth excludes your stock; whole stacks may cost more.", 340, -615, 705, 35)
    end)
    A.RegisterSuiteBuilder(f,"Performance",function()
    local p = f.panels.Performance
    f.performanceDays = 30
    f.performanceRange=button(p,"30 days",20,-127,160,function()
        A.ChoiceMenu(p,f.performanceRange,A.RangeChoices(true),f.performanceDays,function(days)
            f.performanceDays=days;A.SetAccountingFilters(nil,days)
        end,"ForeverSalesRange")
    end);A.MarkDropdown(f.performanceRange)
    f.performanceSummary = label(p, "", 25, -540, 1020, 105)
    end)
    A.RegisterSuiteBuilder(f,"Settings",function()
    button(f.panels.Settings, "Runtime checks", 25, -620, 180, function() A.OpenSuite("Diagnostics") end)
    end)
    A.RegisterSuiteBuilder(f,"Diagnostics",function()
    local p = f.panels.Diagnostics
    button(p, "Refresh checks", 210, -80, 155, function() A.RefreshSuite() end)
    button(p, "Sample 15 seconds", 385, -80, 175, function() A.StartPerformanceSample(); A.RefreshSuite() end)
    button(p, "Reset timings", 580, -80, 155, function() A.timings, A.allocationSample, A.profileUntil, A.profileStatus, A.detailUntil = nil, nil, nil, nil, nil; A.RefreshSuite() end)
    local scroll=CreateFrame("ScrollFrame",nil,p,"UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT",25,-130);scroll:SetPoint("BOTTOMRIGHT",-50,40)
    local body=CreateFrame("Frame",nil,scroll);body:SetSize(975,470);scroll:SetScrollChild(body)
    local text=body:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    text:SetPoint("TOPLEFT");text:SetWidth(975);text:SetJustifyH("LEFT");text:SetJustifyV("TOP")
    f.diagnosticsBody,f.diagnosticsText=body,A.Style(text,"Font")
    scroll:SetScript("OnSizeChanged",function(_,width)
        if width and width>0 then body:SetWidth(width);text:SetWidth(width) end
    end)
    end)
    A.RegisterSuiteBuilder(f,"ProfitLoss",function() A.BuildProfitLossUI(f) end)
end

local function signed(value) return A.ProfitText((value > 0 and "+" or "") .. A.Money(value),value) end
local function pnlColor(font, value)
    font:SetTextColor(A.ValueRGB(A.ProfitRole(value)))
end
local function profitPointTooltip(self)
    local b = self.data; if not b then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:ClearLines()
    GameTooltip:AddLine(date("%m/%d %H:%M", b.from) .. " to " .. date("%m/%d %H:%M", b.to), 1, 1, 1)
    GameTooltip:AddDoubleLine("Known P/L in interval", signed(b.profit), 1, 1, 1, .4, .9, .7)
    GameTooltip:AddDoubleLine("Profits / losses", money(b.gains,"profit") .. " / " .. A.ProfitText(A.Money(b.losses),-b.losses))
    GameTooltip:AddDoubleLine("Cumulative known P/L", signed(b.cumulative))
    GameTooltip:AddDoubleLine("Recorded cash change", signed(b.cash))
    GameTooltip:AddDoubleLine("Cumulative cash change", signed(b.cumulativeCash))
    GameTooltip:AddLine(b.outcomes .. " outcomes | " .. A.WarningText(b.unknown .. " with incomplete costs",b.unknown), 1, .8, .35)
    GameTooltip:Show()
end
local function dailyBarTooltip(bar)
    local b=bar.data
    if not b then return end
    GameTooltip:SetOwner(bar,"ANCHOR_RIGHT");GameTooltip:ClearLines()
    GameTooltip:AddLine(date("%A, %B %d",b.date),1,1,1)
    if bar.cash then
        GameTooltip:AddDoubleLine("Recorded cash change",signed(b.cash))
        GameTooltip:AddLine(b.cashEvents.." recorded cash transactions")
    else
        if b.valued>0 then
            GameTooltip:AddDoubleLine("Known realized P/L",signed(b.profit))
            GameTooltip:AddDoubleLine("Gains",signed(b.gains))
            GameTooltip:AddDoubleLine("Losses",signed(-b.losses))
        elseif b.unknown>0 then GameTooltip:AddLine(A.WarningText("Profit unknown"))
        else GameTooltip:AddLine("No settled outcomes") end
        if b.unknown>0 then GameTooltip:AddLine(A.WarningText(b.unknown.." outcomes with incomplete costs")) end
    end
    if b.partial then GameTooltip:AddLine("Selected hours: "..date("%H:%M",b.from).." to "..date("%H:%M",b.to)) end
    GameTooltip:Show()
end

local function dailyBars(v,buckets,field,y)
    local count=#buckets
    local width=v.width/count
    local zero=y(0)
    local labels=math.min(8,count)
    local nextLabel,labelIndex=1,1
    for i,b in ipairs(buckets) do
        local bar=v.bars[i]
        if not bar then
            bar=CreateFrame("Frame",nil,v.plot);v.bars[i]=bar
            bar:EnableMouse(true)
            bar.fill=bar:CreateTexture(nil,"ARTWORK")
            bar:SetScript("OnEnter",dailyBarTooltip);bar:SetScript("OnLeave",function() GameTooltip:Hide() end)
        end
        local cash=field=="cash"
        local value=b[field]
        local valued=cash and b.cashEvents>0 or not cash and b.valued>0
        local unknown=not cash and b.unknown>0
        local role=valued and A.ProfitRole(value) or unknown and "warning" or "muted"
        bar.data,bar.cash=b,cash
        bar:ClearAllPoints();bar:SetPoint("BOTTOMLEFT",v.plot,"BOTTOMLEFT",(i-1)*width,0);bar:SetSize(width,v.height)
        local top=y(value)
        bar.fill:ClearAllPoints();bar.fill:SetPoint("BOTTOM",bar,"BOTTOM",0,math.min(zero,top))
        bar.fill:SetSize(math.max(1,math.min(58,width*.75)),math.max(2,math.abs(top-zero)))
        bar.fill:SetColorTexture(A.ValueRGB(role));bar.fill:SetAlpha(.78);bar.fill:SetShown(valued)
        bar:Show()
        if i==nextLabel then
            local tick=v.dayLabels[labelIndex]
            if not tick then
                tick=v.plot:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
                tick:SetJustifyH("CENTER");tick:SetWordWrap(false);A.Style(tick,"Font");v.dayLabels[labelIndex]=tick
            end
            tick:ClearAllPoints();tick:SetPoint("TOP",bar,"BOTTOM",0,-6);tick:SetSize(66,18)
            tick:SetText(date("%b %d",b.date));tick:Show()
            nextLabel=labels>1 and math.floor(labelIndex*(count-1)/(labels-1)+.5)+1 or nil
            labelIndex=labelIndex+1
        end
        if count<=8 then
            if not bar.value then
                bar.value=bar:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
                bar.value:SetPoint("BOTTOM",bar,"TOP",0,2);bar.value:SetJustifyH("CENTER")
                bar.value:SetWordWrap(false);A.Style(bar.value,"Font")
            end
            bar.value:SetSize(width,17)
            bar.value:SetText(valued and (A.CompactChartMoney(value,role)..(unknown and "*" or ""))
                or unknown and A.WarningText("Unknown") or "--")
            bar.value:Show()
        elseif bar.value then bar.value:Hide() end
    end
end

local function clearProfitPlot(v)
    for _,line in ipairs(v.lines) do line:Hide() end
    for _,dot in ipairs(v.dots) do dot:Hide() end
    for _,bar in ipairs(v.bars) do bar:Hide();bar.data=nil end
    for _,label in ipairs(v.dayLabels) do label:Hide() end
end

local function drawProfitPlot(v,result,daily,cashMode)
    clearProfitPlot(v)
    local low, high = 0, 0
    local buckets=daily and result.daily or result.buckets
    local field=daily and (cashMode and "cash" or "profit") or (cashMode and "cumulativeCash" or "cumulative")
    for _,b in ipairs(buckets) do low,high=math.min(low,b[field]),math.max(high,b[field]) end
    local pad = math.max(1, (high - low) * .08); low, high = low - pad, high + pad
    local function y(value) return (value - low) / (high - low) * v.height end
    v.zero:ClearAllPoints(); v.zero:SetPoint("BOTTOMLEFT", 0, y(0))
    for i, axis in ipairs(v.axis) do axis:SetText(A.MoneyText(low + (high - low) * (i - 1) / 2,"profit")) end
    local haveData = cashMode and result.cashEvents > 0 or not cashMode and result.valued > 0
    v.empty:SetText(haveData and "" or (cashMode and "No recorded cash activity in this range." or "No outcomes with known profit or loss in this range.\nOpen your mailbox to import sales. Select a sale in Transactions to enter its cost."))
    if daily then
        dailyBars(v,buckets,field,y)
        return
    end
    if not haveData then return end
    local previousX, previousY = 0, y(0)
    for i, bucket in ipairs(result.buckets) do
        local x, value = i / #result.buckets * v.width, bucket[field]
        local red, green, blue = A.ValueRGB(A.ProfitRole(value))
        local line = v.lines[i] or v.plot:CreateLine(nil, "ARTWORK"); v.lines[i] = line
        line:SetTexture("Interface\\Buttons\\WHITE8X8"); line:SetThickness(2); line:SetVertexColor(red, green, blue, 1)
        line:SetStartPoint("BOTTOMLEFT", v.plot, previousX, previousY); line:SetEndPoint("BOTTOMLEFT", v.plot, x, y(value)); line:Show()
        local dot = v.dots[i]
        if not dot then
            dot = CreateFrame("Button", nil, v.plot); dot:SetSize(9, 9)
            dot.fill = dot:CreateTexture(nil, "OVERLAY"); dot.fill:SetAllPoints(dot)
            dot:SetScript("OnEnter", profitPointTooltip); dot:SetScript("OnLeave", function() GameTooltip:Hide() end)
            v.dots[i] = dot
        end
        dot.data = bucket; dot:ClearAllPoints(); dot:SetPoint("CENTER", v.plot, "BOTTOMLEFT", x, y(value))
        dot.fill:SetColorTexture(red, green, blue, 1); dot:Show()
        previousX, previousY = x, y(value)
    end
end

local function resizeProfitPlot(v)
    local height=155+A.CanvasExtraHeight(A.suite)
    if v.height==height then return false end
    v.height=height;v.plot:SetHeight(height)
    return true
end
function A.ResizeProfitChart(v)
    if resizeProfitPlot(v) and v.result then
        drawProfitPlot(v,v.result,v.lastStyle=="daily",v.lastMode=="cash")
    end
end

function A.BuildProfitLossUI(f)
    local p = f.panels.ProfitLoss
    local v = {cards = {}, days = A.FeatureState().pnlDays or 30, mode = "profit", lines = {}, dots = {}, bars = {}, dayLabels = {}}
    if v.days ~= 1 and v.days ~= 7 and v.days ~= 30 and v.days ~= 90 then v.days = 30 end
    f.profitLoss = v
    v.scope = button(p, "Current character", 205, -65, 290, function()
        A.ChoiceMenu(p,v.scope,A.AccountScopeChoices(v.accountSelection),v.accountSelection,function(value)
            v.accountSelection=value;A.SaveViewChoice("pnlScope",value or "character");A.SetAccountingFilters(value or "character")
        end,"ForeverProfitChoices")
    end)
    A.MarkDropdown(v.scope)
    v.range=button(p,A.RangeLabel(v.days),510,-65,160,function()
        A.ChoiceMenu(p,v.range,A.RangeChoices(true),v.days,function(days)
            v.days=days;A.FeatureState().pnlDays=days;A.SetAccountingFilters(nil,days)
        end,"ForeverProfitChoices")
    end);A.MarkDropdown(v.range)
    for i, title in ipairs({"Known realized P/L", "Profits", "Losses", "Recorded cash change"}) do
        local card = CreateFrame("Frame", nil, p); card:SetPoint("TOPLEFT", 25 + (i - 1) * 262, -108); card:SetSize(244, 83)
        local background = card:CreateTexture(nil, "BACKGROUND"); background:SetAllPoints(card); background:SetColorTexture(1, 1, 1, .045)
        label(card, title, 11, -9, 222, 20)
        card.value = label(card, "", 11, -34, 222, 25); card.value:SetWordWrap(false)
        card.note = label(card, "", 11, -61, 222, 20)
        v.cards[i] = card
    end
    v.status = label(p, "", 25, -201, 1030, 32)
    v.trading = label(p, "", 25, -242, 510, 59)
    v.charges = label(p, "", 555, -242, 500, 59)
    v.chartTitle = label(p, "", 25, -315, 595, 23)
    v.toggle = button(p, "Profit / loss", 645, -310, 195, function()
        A.ChoiceMenu(p,v.toggle,{{text="Profit / loss",value="profit"},{text="Cash flow",value="cash"}},v.mode,function(value)
            v.mode=value;A.SaveViewChoice("pnlMode",value);A.RefreshProfitLossUI()
        end,"ForeverProfitChoices")
    end)
    A.MarkDropdown(v.toggle);v.toggle.faMenuAlignRight=true
    v.chartStyle=button(p,"Cumulative",855,-310,200,function()
        local choices={{text="Cumulative",value="cumulative"},{text="Daily",value="daily"}}
        A.ChoiceMenu(p,v.chartStyle,choices,A.ViewChoice("pnlChartStyle","cumulative"),function(value)
            A.SaveViewChoice("pnlChartStyle",value);A.RefreshProfitLossUI()
        end,"ForeverProfitChoices")
    end)
    A.MarkDropdown(v.chartStyle);v.chartStyle.faMenuAlignRight=true
    A.HelpTip(v.chartStyle,"Chart view","Daily groups the selected range by local date. The first and last dates can be partial. Hover a bar for its exact amount. Cumulative shows the running total.")
    local plot = CreateFrame("Frame", nil, p); plot:SetPoint("TOPLEFT", 105, -355); plot:SetSize(940, 155)
    v.plot, v.width, v.height, v.axis = plot, 940, 155, {}
    for i = 0, 2 do
        local grid = plot:CreateTexture(nil, "BACKGROUND"); grid:SetColorTexture(1, 1, 1, .1)
        grid:SetPoint(i==0 and "BOTTOMLEFT" or i==1 and "LEFT" or "TOPLEFT",plot,0,0);grid:SetSize(940,1)
        local axis=label(p,"",0,0,95,38);v.axis[i+1]=axis
        axis:ClearAllPoints();axis:SetPoint("RIGHT",grid,"LEFT",-8,0)
        axis:SetJustifyH("RIGHT");axis:SetJustifyV("MIDDLE")
    end
    v.zero = plot:CreateTexture(nil, "ARTWORK"); v.zero:SetColorTexture(1, 1, 1, .28); v.zero:SetSize(940, 1)
    v.empty = label(plot, "", 100, -48, 740, 55)
    v.start = label(p, "", 105, -521, 280, 20)
    v.finish = label(p, "", 765, -521, 280, 20); v.finish:SetJustifyH("RIGHT")
    v.coverage = label(p, "", 25, -553, 1030, 40)
    local note=label(p,"Open your mailbox to import settled sales.",350,-606,640,44)
    v.empty:ClearAllPoints();v.empty:SetPoint("CENTER",plot,"CENTER",0,0);v.empty:SetJustifyH("CENTER")
    v.start:ClearAllPoints();v.start:SetPoint("TOPLEFT",plot,"BOTTOMLEFT",0,-11)
    v.finish:ClearAllPoints();v.finish:SetPoint("TOPRIGHT",plot,"BOTTOMRIGHT",0,-11)
    v.coverage:ClearAllPoints();v.coverage:SetPoint("TOPLEFT",plot,"BOTTOMLEFT",-80,-43)
    note:ClearAllPoints();note:SetPoint("TOPLEFT",plot,"BOTTOMLEFT",245,-96)
end
function A.RefreshProfitLossUI()
    local v = A.suite and A.suite.profitLoss; if not v then return end
    v.range:SetText(A.RangeLabel(v.days))
    local resized=resizeProfitPlot(v)
    local style=A.ViewChoice("pnlChartStyle","cumulative")
    local daily=style=="daily"
    local cashMode=v.mode=="cash"
    v.toggle:SetText(cashMode and "Cash flow" or "Profit / loss")
    v.chartStyle:SetText(daily and "Daily" or "Cumulative")
    local account=A.AccountingReport()
    local result=account and account.totals
    v.scope:SetText(A.AccountScopeText(v.accountSelection))
    if not result then
        v.result=nil
        for _,c in ipairs(v.cards)do c.value:SetText("Preparing...");c.note:SetText("")end
        clearProfitPlot(v)
        for _,field in ipairs({v.status,v.trading,v.charges,v.chartTitle,v.start,v.finish,v.coverage})do field:SetText("")end
        for _,axis in ipairs(v.axis)do axis:SetText("")end
        v.zero:Hide();v.empty:SetText("Preparing account activity in small background steps...");return
    end
    v.zero:Show()
    if v.result==result and v.lastMode==v.mode and v.lastStyle==style and not resized then return end
    v.result,v.lastMode,v.lastStyle=result,v.mode,style
    local values = {result.profit, result.gains, -result.losses, result.cash}
    local notes = {result.unknown > 0 and "Subtotal; incomplete costs" or "Recorded outcomes only",
        result.wins .. " positive outcomes", result.lossesCount .. " negative outcomes", "With purchases and deposits"}
    for i, card in ipairs(v.cards) do
        card.value:SetText(i ~= 4 and result.valued == 0 and A.WarningText("No valued outcomes") or signed(values[i]))
        pnlColor(card.value, values[i]); card.note:SetText(notes[i])
    end
    v.status:SetText(result.outcomes == 0 and "No settled outcomes in this range yet. Purchases and unsold DE materials do not establish realized profit."
        or result.unknown > 0 and (result.unknown .. " outcomes have missing costs or deposits. P/L is a known subtotal; enter missing sale costs in Transactions.")
        or (result.sales .. " settled sales | " .. result.units .. " units sold | " .. result.even .. " break-even outcomes. P/L includes known fees and lost deposits."))
    v.status:SetTextColor(A.ValueRGB(result.unknown > 0 and "warning" or "muted"))
    v.trading:SetText("Sales after fees: " .. money(result.saleNet) .. " | Purchased: " .. money(result.purchases,"cost")
        .. "\nKnown cost of sold items: " .. money(result.soldCost,"cost")
        .. "\nUnsold purchases are excluded from realized P/L")
    v.charges:SetText("AH sale fees: " .. money(result.saleFees,"cost") .. " | Cancel fees: " .. money(result.cancelFees,"cost")
        .. "\nDeposits paid: " .. money(result.deposits,"cost") .. " | Refunded: " .. money(result.refunds)
        .. "\nKnown deposits lost: " .. money(result.lostDeposits,"cost") .. " | Fees included")
    v.chartTitle:SetText((daily and "Daily " or "Cumulative ")..(cashMode and "recorded cash change" or "known realized P/L")
        ..(daily and " | Local dates" or result.step==3600 and " | 1-hour intervals" or " | 24-hour intervals"))
    v.start:SetText(daily and "" or date("%m/%d %H:%M",result.from))
    v.finish:SetText(daily and "" or date("%m/%d %H:%M",result.to))
    v.coverage:SetText(A.AccountScopeText(v.accountSelection)..": SWMG trades and imported mailbox outcomes only. "
        .. (result.oldest and ("Oldest retained entry: " .. date("%m/%d/%Y", result.oldest) .. ".") or "No retained activity yet.")
        .. " | 90-day retention.")
    drawProfitPlot(v,result,daily,cashMode)
end
