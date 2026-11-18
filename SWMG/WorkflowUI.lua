local _, A = ...
local M = A.Market
local function label(p, text, x, y, w, h)
    local f = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    A.AnchorTableControl(f,p,x,y); f:SetSize(w, h or 24); f:SetJustifyH("LEFT"); f:SetJustifyV("TOP"); f:SetText(text)
    return A.Style(f, "Font")
end
local function button(p, text, x, y, w, fn)
    local f = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    A.AnchorTableControl(f,p,x,y); f:SetSize(w, 25); f:SetText(text); f:SetScript("OnClick", fn)
    return A.Style(f, "Button")
end
local function input(p, text, x, y, w)
    local f = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
    A.AnchorTableControl(f,p,x,y); f:SetSize(w, 25); f:SetAutoFocus(false); f:SetText(text)
    f:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return A.Style(f, "EditBox")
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
        return rows,{"Item sold","Qty","Unit sale","Net proceeds","Recorded"},pending and "Preparing auction sales..."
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
        pane.summary:SetText(row.quantity.." sold | Unit sale: "..money(row.price).."\nSale total: "..money(row.gross)
            .." | Net proceeds: "..money(row.proceeds))
        pane.stats:SetText("AH fee: "..money(e.fee,"cost").." | Deposit returned: "..money(e.refund)
            .."\nCost basis: "..money(e.cost,"cost").." | Realized profit: "..money(row.profit,"profit"))
        pane.context:SetText(A.CharacterLabel(row.accountScope).."\nRecorded "..date("%m/%d/%Y %H:%M",row.seen)
            .."\nImported from settled auction mail; the sale may have occurred earlier.")
    elseif row.workflow == "performance" then
        pane.summary:SetText(row.sales .. " settled sales | " .. row.quantity .. " units sold\nNet proceeds: " .. money(row.price) .. " | Known profit: " .. money(row.profit,"profit"))
        pane.stats:SetText("Actual fees: " .. money(row.fee,"cost") .. " | Lost deposits: " .. money(row.lost,"cost")
            .. "\n" .. row.expired .. " expired | " .. row.cancelled .. " cancelled")
        pane.context:SetText(row.unknown .. " outcomes have unknown acquisition cost or deposit.\nKnown profit excludes outcomes with missing costs.")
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
        local units, proceeds, profit, unknown = 0, 0, 0, 0
        for _, r in ipairs(f.data) do units, proceeds, profit, unknown = units + r.quantity, proceeds + r.price, profit + r.profit, unknown + r.unknown end
        f.performanceSummary:SetText((f.performanceDays or 30) .. " days | " .. units .. " units sold | Net proceeds " .. money(proceeds)
            .. "\nKnown realized profit " .. money(profit,"profit") .. " | " .. A.WarningText(unknown .. " outcomes with incomplete costs",unknown)
            .. "\nEnter missing sale costs in Ledger.")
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
    button(p, "Reset timings", 580, -80, 155, function() A.timings, A.allocationSample, A.profileUntil, A.profileStatus = nil, nil, nil, nil; A.RefreshSuite() end)
    f.diagnosticsText = label(p, "", 25, -130, 1020, 470)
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
function A.BuildProfitLossUI(f)
    local p = f.panels.ProfitLoss
    local v = {cards = {}, days = A.FeatureState().pnlDays or 30, mode = "profit", lines = {}, dots = {}}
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
        card.value = label(card, "", 11, -34, 222, 25); card.value:SetFontObject("GameFontNormalLarge"); card.value:SetWordWrap(false)
        card.note = label(card, "", 11, -63, 222, 17)
        v.cards[i] = card
    end
    v.status = label(p, "", 25, -201, 1030, 32)
    v.trading = label(p, "", 25, -242, 510, 59)
    v.charges = label(p, "", 555, -242, 500, 59)
    v.chartTitle = label(p, "", 25, -315, 775, 23)
    v.toggle = button(p, "Profit / loss", 825, -310, 230, function()
        A.ChoiceMenu(p,v.toggle,{{text="Profit / loss",value="profit"},{text="Cash flow",value="cash"}},v.mode,function(value)
            v.mode=value;A.SaveViewChoice("pnlMode",value);A.RefreshProfitLossUI()
        end,"ForeverProfitChoices")
    end)
    A.MarkDropdown(v.toggle);v.toggle.faMenuAlignRight=true
    local plot = CreateFrame("Frame", nil, p); plot:SetPoint("TOPLEFT", 105, -355); plot:SetSize(940, 155)
    v.plot, v.width, v.height, v.axis = plot, 940, 155, {}
    for i = 0, 2 do
        local grid = plot:CreateTexture(nil, "BACKGROUND"); grid:SetColorTexture(1, 1, 1, .1)
        grid:SetPoint("BOTTOMLEFT", 0, i * 155 / 2); grid:SetSize(940, 1)
        v.axis[i + 1] = label(p, "", 20, -501 + i * 155 / 2, 77, 20)
        v.axis[i + 1]:SetJustifyH("RIGHT")
    end
    v.zero = plot:CreateTexture(nil, "ARTWORK"); v.zero:SetColorTexture(1, 1, 1, .28); v.zero:SetSize(940, 1)
    v.empty = label(plot, "", 100, -48, 740, 55)
    v.start = label(p, "", 105, -521, 280, 20)
    v.finish = label(p, "", 765, -521, 280, 20); v.finish:SetJustifyH("RIGHT")
    v.coverage = label(p, "", 25, -553, 1030, 40)
    button(p, A.ActionText.recalculate, 350, -610, 150, function() A.profitLossCache, A.accountCache = nil, nil; A.RefreshProfitLossUI() end)
    label(p, "Saved records only; no scan needed. Import settled sales at your mailbox.", 525, -606, 530, 44)
end
function A.RefreshProfitLossUI()
    local v = A.suite and A.suite.profitLoss; if not v then return end
    v.range:SetText(A.RangeLabel(v.days))
    local account = v.accountSelection and A.AccountReport(v.days,v.accountSelection)
    local result = v.accountSelection and account and account.totals or not v.accountSelection and A.ProfitLoss(v.days)
    v.scope:SetText(A.AccountScopeText(v.accountSelection))
    if not result then
        v.result=nil
        for _,c in ipairs(v.cards)do c.value:SetText("Preparing...");c.note:SetText("")end
        for _,line in ipairs(v.lines)do line:Hide()end;for _,dot in ipairs(v.dots)do dot:Hide()end
        for _,field in ipairs({v.status,v.trading,v.charges,v.chartTitle,v.start,v.finish,v.coverage})do field:SetText("")end
        for _,axis in ipairs(v.axis)do axis:SetText("")end
        v.zero:Hide();v.empty:SetText("Preparing account activity in small background steps...");return
    end
    v.zero:Show()
    if v.result == result and v.lastMode == v.mode then return end
    v.result, v.lastMode = result, v.mode
    local values = {result.profit, result.gains, -result.losses, result.cash}
    local notes = {result.unknown > 0 and "Subtotal; incomplete costs" or "Recorded outcomes only",
        result.wins .. " positive outcomes", result.lossesCount .. " negative outcomes", "Includes purchases and deposits"}
    for i, card in ipairs(v.cards) do
        card.value:SetText(i ~= 4 and result.valued == 0 and A.WarningText("No valued outcomes") or signed(values[i]))
        pnlColor(card.value, values[i]); card.note:SetText(notes[i])
    end
    v.status:SetText(result.outcomes == 0 and "No settled outcomes in this range yet. Purchases and unsold DE materials do not establish realized profit."
        or result.unknown > 0 and (result.unknown .. " outcomes have missing costs or deposits. P/L is a known subtotal; enter missing sale costs in Ledger.")
        or (result.sales .. " settled sales | " .. result.units .. " units sold | " .. result.even .. " break-even outcomes. P/L includes known fees and lost deposits."))
    v.status:SetTextColor(A.ValueRGB(result.unknown > 0 and "warning" or "muted"))
    v.trading:SetText("Sales after fees: " .. money(result.saleNet) .. " | Purchased: " .. money(result.purchases,"cost")
        .. "\nKnown cost of sold items: " .. money(result.soldCost,"cost")
        .. "\nUnsold purchases are excluded from realized P/L")
    v.charges:SetText("AH sale fees: " .. money(result.saleFees,"cost") .. " | Cancel fees: " .. money(result.cancelFees,"cost")
        .. "\nDeposits paid: " .. money(result.deposits,"cost") .. " | Refunded: " .. money(result.refunds)
        .. "\nKnown deposits lost: " .. money(result.lostDeposits,"cost") .. " | Fees already included; do not subtract again")
    local cashMode = v.mode == "cash"
    v.chartTitle:SetText((cashMode and "Cumulative recorded cash change" or "Cumulative known realized P/L")
        .. (result.step == 3600 and " | 1-hour intervals" or " | 24-hour intervals"))
    v.toggle:SetText(cashMode and "Cash flow" or "Profit / loss")
    v.start:SetText(date("%m/%d %H:%M", result.from)); v.finish:SetText(date("%m/%d %H:%M", result.to))
    v.coverage:SetText(A.AccountScopeText(v.accountSelection)..": SWMG trades and imported mailbox outcomes only. "
        .. (result.oldest and ("Oldest retained entry: " .. date("%m/%d/%Y", result.oldest) .. ".") or "No retained activity yet.")
        .. " | 90-day retention.")
    for _, line in ipairs(v.lines) do line:Hide() end
    for _, dot in ipairs(v.dots) do dot:Hide() end
    local low, high = 0, 0
    local function amount(b) return cashMode and b.cumulativeCash or b.cumulative end
    for _, b in ipairs(result.buckets) do low, high = math.min(low, amount(b)), math.max(high, amount(b)) end
    local pad = math.max(1, (high - low) * .08); low, high = low - pad, high + pad
    local function y(value) return (value - low) / (high - low) * v.height end
    v.zero:ClearAllPoints(); v.zero:SetPoint("BOTTOMLEFT", 0, y(0))
    for i, axis in ipairs(v.axis) do axis:SetText(A.MoneyText(low + (high - low) * (i - 1) / 2,"profit")) end
    local haveData = cashMode and result.cashEvents > 0 or not cashMode and result.valued > 0
    v.empty:SetText(haveData and "" or (cashMode and "No recorded cash activity in this range." or "No outcomes with known profit or loss in this range.\nImport settled mail and fill missing sale costs in Ledger."))
    if not haveData then return end
    local previousX, previousY = 0, y(0)
    for i, bucket in ipairs(result.buckets) do
        local x, value = i / #result.buckets * v.width, amount(bucket)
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
