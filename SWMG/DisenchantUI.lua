-- Disenchant results, material breakdowns and explicit live-buyout controls.
local _, A = ...
local ROWS, HEIGHT, DETAIL_ROWS = 5, 28, 3
local function compact(y) return y <= -560 and y + 196 or y end
local function label(parent, text, x, y, width, template)
    local f = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    f:SetPoint("TOPLEFT", x, compact(y))
    f:SetWidth(width)
    f:SetJustifyH("LEFT")
    f:SetText(text)
    return A.Style(f, "Font")
end
local function button(parent, text, x, y, width, callback)
    local b = A.CreateActionButton(parent)
    b:SetSize(width, 24)
    b:SetPoint("TOPLEFT", x, compact(y))
    b:SetText(text)
    b:SetScript("OnClick", callback)
    return b
end

function A.ClearSelection()
    local model=A.selected and A.selected.deBatchModel
    if model and (model.pending or model.oddsPending) then model.job=nil end
    A.selected = nil
    A.dePurchase = nil
    A.deBatchJob = nil
    if A.UpdateDEPurchaseControls then A.UpdateDEPurchaseControls() end
    if A.RefreshDEMini then A.RefreshDEMini() end
    if A.window then
        A.window.detail:SetText("Select a result to see materials, chances and the profit calculation.")
        if A.window.breakdown then A.window.breakdown:Hide() end
    end
end
function A.UpdateDEPurchaseControls()
    local f=A.window;if not f or not f.reviewBuy then return end
    local ready=A.selected~=nil and A.ahOpen and not InCombatLockdown()
        and not A.Scanner:Busy() and not A.Market:Busy() and not A.Market.pending
        and not A.loadJob and not A.dePreviewJob
    f.reviewBuy:SetEnabled(ready);f.openListings:SetEnabled(ready)
    f.reviewBuy:SetText(A.PreparedDEPurchase(A.selected) and A.ActionText.buyNow or A.ActionText.checkPrices)
end

local function amount(value)
    if not value then return "--" end
    if value > 0 and value < .001 then return "<0.001" end
    return string.format("%.3f", value):gsub("%.?0+$", "")
end
local function chanceText(chance)
    if not chance then return "Unknown" end
    if chance < .0001 then return "<0.01%" end
    return (string.format("%.2f", chance * 100):gsub("%.?0+$", "")) .. "%"
end
local function preciseMoney(copper)
    if not copper then return "--" end
    if copper<0 then return "-"..preciseMoney(-copper) end
    if copper > 0 and copper < .0005 then return A.ColorMoney("<0.001c") end
    copper = math.floor(copper * 1000 + .5) / 1000
    if copper == math.floor(copper) then return A.Money(copper) end
    local gold, silver, small = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    if gold > 0 then return A.ColorMoney(string.format("%dg %02ds %sc", gold, silver, amount(small))) end
    return A.ColorMoney(string.format("%ds %sc", silver, amount(small)))
end
local function materialName(id)
    return A.ItemLabel({itemID=id,name=A.Materials[id]})
end

function A.RefreshDEBatchUI(row, model)
    local panel=A.window and A.window.breakdown
    if not panel or not panel.showBatch or A.selected~=row then return end
    model=model or A.RequestDEBatch(row)
    local view=panel.batch
    if not model or not model.margin then
        view.average:SetText(A.WarningText("Batch estimate unavailable"))
        view.plan:SetText(model and model.reason or "Select a priced result")
        for _,card in ipairs(view.cards)do card:SetText("")end
        view.note:SetText("");return
    end
    view.average:SetText(A.ProfitText("Average profit / item: "..preciseMoney(model.margin),model.margin)
        .."  |  "..A.ValueText("Cost / item: "..preciseMoney(model.unitCost),"cost",model.unitCost).."  |  Includes drop chances, AH fee and price buffer")
    if model.pending or model.oddsPending then view.plan:SetText("Calculating batch profit chances locally...")
    elseif model.margin<=0 then view.plan:SetText("No profitable average at this price. Buying more cannot make the average positive.")
    else view.plan:SetText("Positive expected profit starts with one item; individual drops can still lose money.\nCompare the chance of finishing each batch above its total cost.") end
    for i,quantity in ipairs(A.DEBatchSizes)do
        local q=A.DEBatchQuote(model,quantity)
        local odds="Chance of profit: "..((model.pending or model.oddsPending) and "calculating..." or A.DEBatchChanceText(q))
        view.cards[i]:SetText(q and string.format("%d %s  |  Buy cost %s\nAverage profit: %s\n%s",
            q.quantity,q.quantity==1 and "item" or "items",A.MoneyText(q.cost,"cost"),A.MoneyText(q.profit,"profit"),
            A.ValueText(odds,(model.pending or model.oddsPending) and "muted" or "value",(model.pending or model.oddsPending) or q.chance)) or A.WarningText("Batch exceeds planning limit"))
    end
    view.note:SetText((model.samples and ("Observed model: "..model.samples.." DEs; rare outcomes may be missing. ")
        or model.source=="Classic estimate" and "Classic model; drop chances unverified on Forever. "
        or "Custom yields; drop distribution unknown. ")
        ..(model.oddsReason or model.reason or "Assumes independent DEs and all materials selling at these prices.")
        .." Whole stacks are rounded up. Stock at this price is not verified.")
end

local function buildBatchPanel(panel)
    local view=CreateFrame("Frame",nil,panel);panel.batch=view
    view:SetPoint("TOPLEFT",24,-436);view:SetSize(990,148)
    view.average=label(view,"",0,0,990);view.average:SetHeight(22);A.TextRole(view.average,"heading")
    view.plan=label(view,"",0,-26,990);view.plan:SetHeight(36);view.plan:SetJustifyV("TOP")
    view.cards={}
    for i=1,3 do
        local card=label(view,"",(i-1)*330,-67,315);card:SetHeight(48);card:SetJustifyV("TOP")
        view.cards[i]=card
    end
    view.note=label(view,"",0,-118,990);view.note:SetHeight(30);view.note:SetJustifyV("TOP");A.TextRole(view.note,"muted")
    view:Hide()
    panel.batchButton=button(panel,"Batch plan",650,-413,130,function()
        panel.showBatch=not panel.showBatch
        if A.selected then A.ShowDetails(A.selected,panel.offset) end
    end)
    A.HelpTip(panel.batchButton,"How many should I buy?",
        "Profit already weights each material by its drop chance and quantity. Compare modeled profit chances for 1, 5 and 10 items; these are choices, not minimum purchases. Details include numerical probability ranges. No purchases or auction searches are sent.")
end

function A.ShowDetails(row, offset)
    A.selected = row
    A.UpdateDEPurchaseControls()
    local f = A.window
    if not f then return end
    for _,display in ipairs(f.rows) do A.SelectReadableRow(display,display.data==row) end
    local panel = f.breakdown
    panel.offset = math.max(0, math.min(offset or 0, math.max(0, #row.breakdown - DETAIL_ROWS)))
    f.detail:SetText("DE breakdown: " .. A.ItemLabel(row) .. " | " .. row.quantity .. " item(s)");f.detail:SetShown(f.deDetailsExpanded==true)
    for i, display in ipairs(panel.rows) do
        local output = row.breakdown[panel.offset + i]
        display.data = output
        A.SetItemIcon(display.icon, output)
        if output then
            local values = {materialName(output.id), A.ValueText(chanceText(output.chance),"value",output.chance), amount(output.average),
                A.ValueText(A.UnitAskText(output.price) .. (output.capped and " (cap)" or ""),"value",output.price),
                amount(output.expected * row.quantity), A.ValueText(preciseMoney(output.value * row.quantity),"value",output.value)}
            for j, value in ipairs(values) do display.cells[j]:SetText(value) end
            display:Show()
        else display:Hide() end
    end
    local pages = #row.breakdown > DETAIL_ROWS
    panel.previous:SetShown(pages); panel.next:SetShown(pages); panel.page:SetShown(pages)
    panel.previous:SetEnabled(panel.offset > 0); panel.next:SetEnabled(panel.offset + DETAIL_ROWS < #row.breakdown)
    panel.page:SetText(string.format("%d-%d / %d", panel.offset + 1, math.min(panel.offset + DETAIL_ROWS, #row.breakdown), #row.breakdown))
    local rounding = row.rounding >= .0005 and ("  |  " .. A.ValueText("Rounding: -" .. preciseMoney(row.rounding),"cost",row.rounding)) or ""
    panel.summary:SetText(string.format("Gross %s  |  AH fee (%s%%): -%s  |  Buffer (%s%%): -%s%s\nNet %s  -  %s %s  =  %s  %s",
        A.ValueText(preciseMoney(row.gross),"value",row.gross), amount(row.cut), A.ValueText(preciseMoney(row.fee),"cost",row.fee),
        amount(row.haircut), A.ValueText(preciseMoney(row.buffer),"cost",row.buffer), rounding,
        A.MoneyText(row.net), row.savedEstimate and "Saved ask" or "Buyout", A.MoneyText(row.buyout,"cost"),
        A.ProfitText("Profit "..A.Money(row.profit),row.profit), A.ProfitText(string.format("(%.1f%%)",row.roi),row.roi)))
    panel.note:SetText((row.historyPending and "Latest prices; history checks loading. " or "")..(row.source == "Classic estimate" and "Classic estimate; chances unverified on Forever. " or row.source .. "; observed/custom probabilities are estimates. ")
        .. (row.savedEstimate and "Saved estimate for ONE item; the starting ask may be a bid. Verify buyout, ownership and availability with View listings."
            or "Expected qty/value cover the auction. Net rounds down to copper."))
    panel:SetShown(f.deDetailsExpanded==true)
    local batch=panel.showBatch==true and f.deDetailsExpanded==true
    panel.batchButton:SetText(batch and "Materials" or "Batch plan")
    panel.batch:SetShown(batch)
    panel.summary:SetShown(not batch);panel.note:SetShown(not batch)
    for _,heading in ipairs(panel.headings)do heading:SetShown(not batch)end
    for _,display in ipairs(panel.rows)do display:SetShown(not batch and display.data~=nil)end
    panel.previous:SetShown(pages and not batch);panel.next:SetShown(pages and not batch);panel.page:SetShown(pages and not batch)
    if batch then A.RefreshDEBatchUI(row) end
    if A.RefreshDEMini then A.RefreshDEMini(row) end
end

function A.ShowMaterials()
    A.OpenSuite("Materials")
end

function A.BuildUI()
    if A.window then return end
    local f = CreateFrame("Frame", "ForeverDisenchantWindow", A.suite or UIParent)
    A.window = f
    f:SetSize(1040, 608)
    f:EnableMouse(true)
    f.scan = button(f, A.ActionText.recalculate, 20, -66, 150, function() if A.ApplySettings() ~= false then A.BuildDEPreview(true) end end)
    A.HelpTip(f.scan,A.ActionText.recalculate,"Recalculate possibilities from saved market prices locally. No live auction queries. Check prices checks a selected item before clicking Buy now.")
    f.gearRefresh = button(f,"Refresh DE gear",185,-66,170,function() if A.ApplySettings()~=false then A.Scanner:Start("gear") end end)
    f.options=button(f,"Options",370,-66,165,function()
        local function idle()return not A.Scanner:Busy() and not A.Market:Busy() and not A.Market.pending and not A.loadJob and not A.dePreviewJob end
        A.ToggleActionMenu(f,f.options,{
            {text="Material prices / caps",action=function()A.OpenSuite("Materials")end},
            {text=f.advancedFilters and "Hide advanced filters" or "Advanced filters",action=function()f.advancedFilters=not f.advancedFilters;A.Refresh()end},
            {text="Use latest scan",disabled=not idle(),action=function()if idle()then A.UseLatestDEScan(true);A.Refresh()end end},
            {text="Verify candidates",disabled=not idle() or not A.ahOpen,action=function()if idle() and A.ahOpen and A.ApplySettings()~=false then A.Scanner:Start("candidates")end end},
            {text="Bag workbench",action=function()A.OpenSuite("Workbench")end},
        },"ForeverDEOptions")
    end)
    A.MarkDropdown(f.options)
    A.HelpTip(f.options,"Disenchant options","Advanced filters contain the price buffer, AH fee and maximum buyout. Use latest scan exits a historical snapshot locally. Verify candidates checks live prices for saved candidates. Bag workbench shows items you own.")
    f.gearRefresh:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP");GameTooltip:ClearLines();GameTooltip:AddLine("Refresh disenchantable gear",.3,.85,1)
        GameTooltip:AddLine("Starts a fresh market search across ALL weapon and armor categories, all subclasses and slots, for green/blue/purple gear. Includes newly listed gear, not just saved candidates. Loads every result page, then checks DE eligibility locally using saved material prices.",1,1,1,true)
        GameTooltip:AddLine("Starting-price estimates only. Select a possibility and use Check prices to check exact listings before buying.",1,.75,.25,true);GameTooltip:Show()
    end)
    f.gearRefresh:SetScript("OnLeave",function()GameTooltip:Hide()end)
    f.sort = button(f, "Sort: profit", 550, -100, 165, function()
        A.ChoiceMenu(f,f.sort,{{text="Profit",value="profit"},{text="Return (%)",value="roi"}},A.sortField or "profit",function(value)
            A.sortField=value;A.FeatureState().filters.deSort=value
            A.SortRows(A.rows,value);A.offset=0;A.Refresh()
        end,"ForeverDESortMenu")
    end)
    A.MarkDropdown(f.sort)
    f.filter = A.CreateTextField(f)
    f.filter:SetSize(310, 24); f.filter:SetPoint("TOPLEFT", 25, -100); f.filter:SetAutoFocus(false)
    A.deSearch = A.FeatureState().filters.de or A.deSearch or ""
    A.sortField = A.FeatureState().filters.deSort or A.sortField
    f.filter:SetText(A.deSearch)
    A.SearchHint(f.filter,"Gear name or ID")
    local function filter() f.filter:ClearFocus(); A.deSearch = f.filter:GetText(); A.FeatureState().filters.de = A.deSearch; A.ApplySettings() end
    f.filter:SetScript("OnEnterPressed", filter)
    f.filter:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    button(f, A.ActionText.search, 365, -100, 170, filter)
    A.TextRole(label(f, "Minimum profit", 24, -132, 190),"heading")
    f.profitInputs = {}
    local g, s, c = A.CopperToCoins(A.db.settings.minProfit)
    for i, coin in ipairs({{"g", g}, {"s", s}, {"c", c}}) do
        local box = A.CreateTextField(f)
        local x = 29 + (i - 1) * 63
        box:SetPoint("TOPLEFT", x, -152); box:SetSize(43, 24); box:SetAutoFocus(false); box:SetMaxLetters(i == 1 and 9 or 2)
        box:SetText(tostring(coin[2]))
        A.CoinStyle(label(f,coin[1],x+45,-157,16),coin[1]);A.CoinStyle(box,coin[1],"EditBox")
        box:SetScript("OnEnterPressed", function(self) self:ClearFocus(); A.ApplySettings() end)
        box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        f.profitInputs[i] = box
    end
    local definitions = {
        {"minROI", "Min return (%)", 1},
        {"haircut", "Price buffer (%)", 1}, {"cut", "AH sale fee (%)", 1},
        {"maxBuyout", "Max buyout (g; 0 = any)", 10000},
    }
    f.inputs,f.inputLabels = {},{}
    for i, def in ipairs(definitions) do
        local x = 222 + (i - 1) * 198
        f.inputLabels[i]=A.TextRole(label(f, def[2], x, -132, 195),"heading")
        local input = A.CreateTextField(f)
        input:SetSize(165, 24)
        input:SetPoint("TOPLEFT", x + 5, -152)
        input:SetAutoFocus(false)
        input:SetMaxLetters(12)
        input:SetText(tostring(A.db.settings[def[1]] / def[3]))
        input.key, input.factor = def[1], def[3]
        input:SetScript("OnEnterPressed", function(self) self:ClearFocus(); A.ApplySettings() end)
        input:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        f.inputs[#f.inputs + 1] = input
    end
    f.filterSummary=A.TextRole(label(f,"",420,-145,590),"muted");f.filterSummary:SetHeight(32)
    f.status = label(f, "", 20, -178, 995)
    A.TextRole(f.status,"muted");f.status:SetHeight(22)
    f.status:SetJustifyV("TOP")
    f.progress = A.suite and A.suite.progress or A.CreateProgress(f, 20, -188, 995)
    local columns = {{"Item", 24, 178}, {"iLvl", 205, 32}, {"Qty", 240, 30},
        {"Buyout", 273, 88}, {"Net DE", 365, 88}, {"Profit", 457, 88}, {"Return", 550, 78},
        {"Odds 1/5/10",638,118}}
    f.columns = {}
    for i,c in ipairs(columns) do
        local role = i == 4 and "cost" or i == 5 and "value" or (i == 6 or i == 7) and "positive"
        f.columns[i]=A.TextRole(label(f,role and A.ValueText(c[1],role,true) or c[1],c[2],-210,c[3],"GameFontNormalSmall"),"heading")
        f.columns[i]:SetWordWrap(false);if i>1 then f.columns[i]:SetJustifyH("RIGHT") end
    end
    f.batchHelp=CreateFrame("Frame",nil,f)
    f.batchHelp:SetPoint("TOPLEFT",638,-208);f.batchHelp:SetSize(118,20);f.batchHelp:EnableMouse(true)
    A.HelpTip(f.batchHelp,"Profit chance: 1 / 5 / 10 items",
        "Percent chance of positive total profit for batches of 1, 5 and 10 items, rounded down. Whole auction stacks round up. These are batch choices, not required purchases. Hover a row or open Batch plan for actual quantities and probability ranges. ... means calculating; -- means unknown drops; ? means odds unavailable or too imprecise. Classic drop chances are unverified on Forever.")
    f.rows = {}
    function f:EnsureRows(count)
    for i = #self.rows+1, count do
        local row = CreateFrame("Button", nil, f)
        row:SetSize(740, HEIGHT)
        row:SetPoint("TOPLEFT", 20, -228 - (i - 1) * HEIGHT)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        A.ReadableRow(row,i)
        row.icon = A.CreateItemIcon(row, 20)
        row.fields = {}
        for j, c in ipairs(columns) do
            local inset = j == 1 and 26 or 0
            local field = label(row, "", c[2] - 20 + inset, -1, c[3] - inset)
            field:SetHeight(HEIGHT-2)
            A.SingleLineItemCell(field)
            if j>1 then A.TextRole(field,"number");field:SetJustifyH("RIGHT") end
            row.fields[#row.fields + 1] = field
        end
        row:SetScript("OnEnter", function(self)
            if self.data then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetHyperlink(self.data.item.link)
                GameTooltip:AddLine(A.ProfitText("Estimated profit: " .. A.Money(self.data.profit),self.data.profit), 1,1,1)
                local model=self.data.deBatchModel
                GameTooltip:AddLine("Profit chance by batch (not a minimum buy):",.9,.8,.45)
                for _,n in ipairs(A.DEBatchSizes) do
                    local q=model and A.DEBatchQuote(model,n)
                    local count=q and q.quantity or n
                    GameTooltip:AddLine(count..(count==1 and " item: " or " items: ")..((not model or model.pending or model.oddsPending)
                        and "calculating..." or A.DEBatchChanceText(q)),.7,.9,.8,true)
                end
                if self.data.savedEstimate then GameTooltip:AddLine("Saved starting ask; may be a bid. Verify current listings before buying.", 1, .75, .25, true) end
                GameTooltip:AddLine(self.data.source .. "; verify disenchantability.", 1, .75, .25)
                A.AddItemOverflow(GameTooltip,self.fields,f.columns)
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:SetScript("OnClick", function(self)
            if not self.data then return end
            if IsShiftKeyDown() and ChatEdit_InsertLink then ChatEdit_InsertLink(self.data.item.link) end
            -- A deliberate item selection always reveals its outputs. Keep
            -- passive price/odds updates free to retain the user's open view.
            f.deDetailsExpanded=true;f.breakdown.showBatch=false
            A.ShowDetails(self.data)
            A.Refresh()
        end)
        f.rows[i] = row
    end
    end
    f:EnsureRows(ROWS)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        A.offset = math.max(0, math.min(math.max(0, #A.rows - A.DEPageSize()), (A.offset or 0) - delta * 3))
        A.Refresh()
    end)
    f.empty = label(f, "", 35, -270, 590)
    f.empty:SetHeight(90)
    f.empty:SetJustifyV("TOP")
    f.previousPage = button(f, "<", 20, -571, 35, function()
        A.offset = math.max(0, (A.offset or 0) - A.DEPageSize()); A.Refresh()
    end)
    f.nextPage = button(f, ">", 60, -571, 35, function()
        A.offset = math.min(math.max(0, #A.rows - A.DEPageSize()), (A.offset or 0) + A.DEPageSize()); A.Refresh()
    end)
    f.count = A.TextRole(label(f, "", 108, -578, 250),"muted")
    f.reviewBuy = button(f,A.ActionText.checkPrices,365,-571,140,function()
        local selected=A.selected
        if A.ApplySettings(A.PreparedDEPurchase(selected)~=nil)~=false then A.ReviewDEPurchase(selected) end
    end)
    A.HelpTip(f.reviewBuy,"Buy selected DE gear","Checks only this gear variant. Prepares the exact auction when known, otherwise the cheapest available auction with the selected quantity. Buy now purchases it without a popup; live cost must still meet your DE filters.")
    f.openListings = button(f, A.ActionText.listings, 515, -571, 110, function()
        if not A.selected then return end
        local row = A.selected
        A.VisitShopping()
        A.Market:OpenListings({key = row.key, name = row.item.name})
    end)
    A.HelpTip(f.openListings,A.ActionText.listings,"Opens Shopping to compare the selected gear's live listings and choose an auction yourself.")
    A.UpdateDEPurchaseControls()
    f.detail = label(f, "Select a result to see materials, chances and the profit calculation.", 24, -611, 610)
    f.detail:SetHeight(20); f.detail:SetWordWrap(false)
    f.detail:SetJustifyV("TOP")
    local divider = f:CreateTexture(nil, "ARTWORK");f.detailDivider=divider
    divider:SetColorTexture(1, 1, 1, .1); divider:SetSize(740, 1); divider:SetPoint("TOPLEFT", 20, -405)
    local panel = CreateFrame("Frame", nil, f)
    f.breakdown = panel; panel:SetSize(1040,608);panel:SetPoint("TOPLEFT",0,0)
    local columns = {{"Material", 24, 250}, {"Chance / item", 285, 100}, {"Avg/drop", 396, 105},
        {"Unit value", 514, 138}, {"Expected qty", 660, 140}, {"Expected value", 810, 190}}
    panel.headings={}
    for _, c in ipairs(columns) do
        local heading = label(panel, (c[2]==514 or c[2]==810) and A.ValueText(c[1],"value",true) or c[1], c[2], -436, c[3], "GameFontNormalSmall")
        panel.headings[#panel.headings+1]=heading
        heading:SetHeight(18); heading:SetWordWrap(false);A.TextRole(heading,"heading")
        if c[2]>24 then heading:SetJustifyH("RIGHT") end
    end
    panel.rows = {}
    for i = 1, DETAIL_ROWS do
        local display = CreateFrame("Button", nil, panel)
        display:SetPoint("TOPLEFT", 20, -456 - (i - 1) * 20); display:SetSize(990, 20)
        display:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        A.ReadableRow(display,i)
        display.icon = A.CreateItemIcon(display, 16)
        display.cells = {}
        for j, c in ipairs(columns) do
            local inset = j == 1 and 22 or 0
            local cell = label(display, "", c[2] - 20 + inset, -2, c[3] - inset)
            cell:SetHeight(18); cell:SetWordWrap(false); display.cells[j] = cell
            if j>1 then A.TextRole(cell,"number");cell:SetJustifyH("RIGHT") end
        end
        display:SetScript("OnEnter", function(self)
            local output = self.data
            if not output then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetItemByID(output.id)
            GameTooltip:AddLine("Chance per disenchant: " .. chanceText(output.chance), 1, .8, .3)
            GameTooltip:AddLine("Average quantity when this material drops: " .. amount(output.average), 1, 1, 1)
            GameTooltip:AddLine(A.ValueText("Scanned unit ask: " .. A.UnitAskText(output.marketPrice),"value",output.marketPrice), 1, 1, 1)
            if output.capped then GameTooltip:AddLine(A.ValueText("Valuation capped at " .. preciseMoney(output.price) .. " per unit","cost",output.price), 1,1,1) end
            GameTooltip:AddLine("Expected per disenchant: " .. amount(output.expected) .. " = " .. A.ValueText(preciseMoney(output.value),"value",output.value), 1, 1, 1)
            GameTooltip:AddLine("Expected values are probability-weighted averages, before fees and buffer.", .7, .7, .7, true)
            GameTooltip:AddLine("Amounts display to 0.001 copper; totals use unrounded values.", .7, .7, .7, true)
            if A.selected and A.selected.snapshotOnly then
                GameTooltip:AddLine("Bulk estimate: refresh live listings to confirm ownership and availability.", 1, .8, .3, true)
            end
            GameTooltip:Show()
        end)
        display:SetScript("OnLeave", function() GameTooltip:Hide() end)
        panel.rows[i] = display
    end
    panel.page = label(panel, "", 790, -417, 100)
    panel.previous = button(panel, "<", 900, -413, 34, function()
        if A.selected then A.ShowDetails(A.selected, panel.offset - DETAIL_ROWS) end
    end)
    panel.next = button(panel, ">", 941, -413, 34, function()
        if A.selected then A.ShowDetails(A.selected, panel.offset + DETAIL_ROWS) end
    end)
    panel.summary = label(panel, "", 24, -522, 990); panel.summary:SetHeight(36); panel.summary:SetJustifyV("TOP")
    -- These use direct coordinates so the existing footer compaction does not apply.
    panel.note = label(panel, "", 24, -1, 990)
    panel.note:ClearAllPoints(); panel.note:SetPoint("TOPLEFT", 24, -562); panel.note:SetHeight(20)
    f.age = A.TextRole(label(f, "", 24, -782, 850),"muted"); f.age:SetHeight(18);f.age:SetWordWrap(false)
    A.TextRole(panel.note,"muted")
    buildBatchPanel(panel)
    A.BuildDEMini(f)
    panel:Hide()
    f:SetScript("OnShow", function() A.Refresh() end)
    f:Hide()
end

function A.ApplySettings(deferUI)
    if not A.window or A.Scanner:Busy() then return false end
    local coins = A.window.profitInputs
    local minimum = A.CoinsToCopper(coins[1]:GetText(), coins[2]:GetText(), coins[3]:GetText())
    if not minimum then
        A.status = "Use whole amounts: gold >= 0, silver and copper 0-99."
        A.window.filterError=A.status
        A.Refresh(); return false
    end
    A.window.filterError=nil
    A.db.settings.minProfit = minimum
    for _, input in ipairs(A.window.inputs) do
        local value = tonumber(input:GetText())
        if value and value == value and value >= 0 and value < 1e10 then
            if input.key == "cut" or input.key == "haircut" then value = math.min(value, 99) end
            A.db.settings[input.key] = value * input.factor
        end
        if not deferUI then input:SetText(tostring(A.db.settings[input.key] / input.factor)) end
    end
    if not deferUI then A.Rebuild() end
    return true
end

function A.DEPageSize()
    local f=A.window
    local extra=A.CanvasExtraHeight(A.suite)
    local details=f and f.deDetailsExpanded and A.selected~=nil
    return A.ItemListSize(HEIGHT,ROWS*HEIGHT+extra+(details and 0 or 196))
end
function A.LayoutDEList()
    local f=A.window;if not f or not f.breakdown then return false end
    local extra=A.CanvasExtraHeight(A.suite);local count,step=A.DEPageSize()
    local changed=f.visibleRows~=count or f.listStep~=step
    f:EnsureRows(count);f.visibleRows=count
    if changed then
        f.listStep=step
        for i,row in ipairs(f.rows) do
            row:SetHeight(step);row:ClearAllPoints();row:SetPoint("TOPLEFT",20,-228-(i-1)*step)
            for _,field in ipairs(row.fields) do field:SetHeight(step-2) end
        end
    end
    local shift=count*step-ROWS*HEIGHT
    if f.listShift~=shift then
        f.listShift=shift
        for _,cell in ipairs({{f.previousPage,20,-375},{f.nextPage,60,-375},{f.count,108,-382},
            {f.detail,24,-415},{f.detailDivider,20,-405}})do
            cell[1]:ClearAllPoints();cell[1]:SetPoint("TOPLEFT",cell[2],cell[3]-shift)
        end
        f.breakdown:ClearAllPoints();f.breakdown:SetPoint("TOPLEFT",0,-shift)
    end
    if f.listExtra~=extra then f.listExtra=extra;f:SetHeight(608+extra)end
    f.detailDivider:SetShown(f.deDetailsExpanded==true and A.selected~=nil)
    return changed
end

function A.Refresh()
    if A.DeferUIRefresh("DE") then return end
    A.RestoreDEPlace()
    local f = A.window
    if not f then return end
    A.LayoutDEList();local ROWS=f.visibleRows
    local busy = A.Scanner:Busy()
    local preview = A.snapshot and A.snapshot.preview
    local loading = A.loadJob or A.dePreviewJob
    A.UpdateDEPurchaseControls()
    f.previousPage:SetShown(#A.rows > ROWS); f.nextPage:SetShown(#A.rows > ROWS)
    f.previousPage:SetEnabled((A.offset or 0) > 0); f.nextPage:SetEnabled((A.offset or 0) + ROWS < #A.rows)
    f.scan:SetEnabled(not busy and not loading and not (A.Market and (A.Market:Busy() or A.Market.pending)))
    f.gearRefresh:SetEnabled(A.ahOpen and not busy and not A.Market:Busy() and not A.Market.pending and not A.dePreviewJob)
    f.options:SetEnabled(not A.Market.pending)
    local settings=A.db.settings
    f.options:SetText(settings.maxBuyout>0 and "Options *" or "Options")
    f.filterSummary:SetShown(not f.advancedFilters)
    A.UpdateText(f.filterSummary,"Valuation: "..settings.haircut.."% buffer | "..settings.cut.."% AH fee"
        ..(settings.maxBuyout>0 and (" | Buyout cap: "..A.MoneyText(settings.maxBuyout,"cost")) or ""))
    f.columns[4]:SetText(A.ValueText(preview and "Saved ask" or "Buyout","cost",true))
    f.columns[6]:SetText(A.ValueText(preview and "Est. profit" or "Profit","positive",true))
    f.sort:SetText(A.sortField=="roi" and "Sort: return" or "Sort: profit")
    for i, input in ipairs(f.inputs) do
        input:SetEnabled(not busy);input:SetShown(i==1 or f.advancedFilters==true);f.inputLabels[i]:SetShown(i==1 or f.advancedFilters==true)
    end
    for _, input in ipairs(f.profitInputs) do input:SetEnabled(not busy) end
    A.UpdateProgress(f.progress)
    f.status:SetShown(not busy and not loading)
    if f.statusExpanded~=f.deDetailsExpanded then
        f.statusExpanded=f.deDetailsExpanded;f.status:ClearAllPoints()
        if f.deDetailsExpanded then f.status:SetPoint("TOPLEFT",20,-178);f.status:SetSize(995,30)
        else f.status:SetPoint("TOPLEFT",f.itemPane,"TOPLEFT",0,-190);f.status:SetSize(235,110) end
    end
    A.UpdateText(f.status,f.filterError or A.TradeProgressText("Disenchant",A.status or "Uses saved prices. Check prices to verify a live auction."))
    f.detail:SetShown(f.deDetailsExpanded==true and A.selected~=nil)
    f.age:Hide()
    A.offset = math.max(0, math.min(A.offset or 0, math.max(0, #A.rows - ROWS)))
    for i, display in ipairs(f.rows) do
        local row = i<=ROWS and A.rows[A.offset + i] or nil
        display.data = row
        A.SetItemIcon(display.icon, row)
        A.SelectReadableRow(display,row~=nil and row==A.selected)
        if row then
            local values = {A.ItemLabel(row), row.item.level, row.quantity,
                A.MoneyText(row.buyout,"cost"), A.MoneyText(row.net), A.MoneyText(row.profit,"profit"),
                A.ProfitText(string.format("%.1f%%", row.roi),row.roi),A.DEBatchCell(row,A.FrameVisible(f))}
            for j, value in ipairs(values) do A.UpdateText(display.fields[j],value) end
            A.FitItemName(display.fields[1],display.fields[2],152)
            display:Show()
        else display:Hide() end
    end
    if f.breakdown:IsShown() then
        for _, display in ipairs(f.breakdown.rows) do A.SetItemIcon(display.icon, display.data) end
    end
    A.UpdateText(f.empty,#A.rows == 0 and (A.DEPreparing() and "Preparing saved data locally... DE possibilities appear when analysis finishes."
        or busy and "Scanning... Results appear when the scan finishes."
        or (preview and "No priced possibilities meet these filters. Missing material prices, unknown stacks and unsupported yields are excluded.\nOptions > Verify candidates checks live prices. Recalculate uses saved data."
        or A.snapshot and "No opportunities meet these filters. Try a lower minimum profit or return.\nItems with missing material prices or unsupported yields are excluded."
        or "Scan the market, then select a deal to inspect its materials, chances and estimated profit.\n\nUse the filters above to set your minimum profit and return.")) or "")
    A.UpdateText(f.count,string.format("%d-%d of %d %s%s", #A.rows > 0 and A.offset + 1 or 0, math.min(#A.rows,A.offset+ROWS), #A.rows,preview and "possibilities" or "deals",
        (A.deQualityHidden or 0)>0 and (" | "..A.deQualityHidden.." filtered") or ""))
    A.RefreshDEAge()
end
function A.RefreshDEAge()
    local f=A.window; if not f then return end
    local preview=A.snapshot and A.snapshot.preview
    if preview then
        A.UpdateText(f.age,(A.snapshot.sourceComplete and "" or "PARTIAL / ")
            ..(A.snapshot.gearSummary and "Gear refreshed: " or "Saved market: ")..A.PriceAge(A.snapshot.sourceAt)
            ..(A.snapshot.gearSummary and " | Materials reused: "..A.PriceAge(A.snapshot.materialPricesAt) or "")
            .. " | One-item estimates; starting asks may be bids. Check prices to verify.")
    elseif A.snapshot and A.snapshot.gearOnly then
        A.UpdateText(f.age,(A.snapshot.complete and "Gear refreshed" or "PARTIAL gear refresh").." | Gear: "..A.PriceAge(A.snapshot.completedAt)
            .." | Materials reused: "..A.PriceAge(A.snapshot.materialPricesAt).." | Profit uses saved material values.")
    elseif A.snapshot then
        local age = math.max(0, time() - A.snapshot.startedAt)
        A.UpdateText(f.age,string.format("%s | scan started %dm %ds ago",
            A.snapshot.complete and (A.snapshot.restored and "Saved complete scan" or "Completed scan") or "PARTIAL SCAN", math.floor(age / 60), age % 60))
    else A.UpdateText(f.age,"Classic yield estimates; current ask prices; no guarantee of profit or sale speed.") end
end

function A.RefreshDEBatchCells()
    local f=A.window
    if not A.FrameVisible(f) then return end
    -- Publish only the visible cells. No full UI refresh, re-sort or scan.
    for _,display in ipairs(f.rows) do
        if display.data and display:IsShown() then display.fields[8]:SetText(A.DEBatchCell(display.data,false)) end
    end
end
