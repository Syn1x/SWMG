local _, A = ...
local M = A.Market
local function label(parent, text, x, y, w, h)
    local f = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    A.AnchorTableControl(f,parent,x,y); f:SetSize(w, h or 22); f:SetJustifyH("LEFT"); f:SetJustifyV("TOP"); f:SetText(text)
    return A.Style(f, "Font")
end
local function button(parent, text, x, y, w, fn)
    local f = A.CreateActionButton(parent)
    A.AnchorTableControl(f,parent,x,y); f:SetSize(w, 25); f:SetText(text); f:SetScript("OnClick", fn)
    return f
end
local function input(parent, text, x, y, w)
    local f = A.CreateTextField(parent)
    A.AnchorTableControl(f,parent,x,y); f:SetSize(w, 25); f:SetAutoFocus(false); f:SetMaxLetters(80); f:SetText(text)
    f:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    f:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return f
end
local function coins(field)
    if field.fields and field.GetCopper then return field:GetCopper()end
    local n = tonumber(field:GetText())
    return n and n == n and n >= 0 and n < 1e8 and math.floor(n * 10000 + .5) or nil
end
local function money(value) return value and A.Money(value) or "--" end
function A.CraftSaleText(quote, crafts)
    local net = A.ValueText((quote.capped and "Safe net: " or "Net sale: ") .. A.UnitAskText(quote.proceeds and quote.proceeds / (crafts or 1)), "value", quote.proceeds)
    if quote.saleFee == nil then return net end
    return net .. " | " .. A.ValueText("AH cut (" .. quote.cutRate .. "%): " .. A.UnitAskText(quote.saleFee / (crafts or 1)), "cost", quote.saleFee)
end
local function craftBatchText(batch,reason)
    if not batch or batch.profit==nil then
        if batch then
            reason=batch.unknownLots and "Whole-stack prices unavailable. Check material prices."
                or string.format("Saved stock covers %d of %d crafts.",batch.available,batch.crafts)
        end
        return A.WarningText("Profit / craft unavailable"),reason or "Batch estimate unavailable."
    end
    local outcome=batch.profit<0 and "Loss" or "Profit"
    local amount=math.abs(batch.profit)
    local roi=batch.cost>0 and batch.profit/batch.cost*100
    local materials=A.ValueText("Avg. materials / craft: "..A.UnitAskText(batch.cost/batch.crafts),"cost",batch.cost)
    if batch.output>batch.crafts then
        materials=materials.." | "..A.ProfitText(outcome.." / item: "..A.UnitAskText(amount/batch.output),batch.profit)
    end
    local header=materials.."\n"..A.CraftSaleText(batch,batch.crafts).."\n"
        ..A.ProfitText(outcome.." / craft: "..A.UnitAskText(amount/batch.crafts),batch.profit)
        .." | "..A.ProfitText("ROI: "..(roi and string.format("%.1f%%",roi) or "--"),roi)
    local total=batch.output..(batch.output==1 and " item" or " items").." | "
        ..A.ProfitText("Est. "..outcome.." "..money(amount),batch.profit).." | AH cut "..A.MoneyText(batch.saleFee,"cost")
        .."\nMaterials "..A.MoneyText(batch.cost,"cost")
    if batch.starting then total=total.." | Starting price only. Check the buyout."
    elseif batch.historyPending then total=total.." | Safe price pending history"
    elseif batch.historical then total=total.." | Includes historical prices. Check live prices."
    elseif batch.profitable then total=total.." | "..batch.profitable.." / "..batch.crafts.." crafts profitable at saved tiers"
    elseif batch.estimate then total=total.." | Estimated from saved unit prices."
    elseif batch.whole then total=total.." | Includes whole stacks." end
    return header,total
end

local function showCraftBatch(f,recipe)
    local v=f.craftMaterials
    local target=tonumber(f.craftCount:GetText())
    local revision=A.AnalyticsRevision()
    local safe=A.Option("craftSafePrices")
    if v.batchSafe~=safe or v.batchRecipe~=recipe or v.batchTarget~=target or v.batchPriceRevision~=revision or v.batchDepth~=A.depthRevision
        or v.batchCut~=A.db.settings.cut or v.batchItemRevision~=A.itemDataRevision then
        v.batchRecipe,v.batchTarget,v.batchPriceRevision,v.batchDepth,v.batchCut=recipe,target,revision,A.depthRevision,A.db.settings.cut
        v.batchItemRevision,v.batchSafe=A.itemDataRevision,safe
        v.batchHeader,v.batchFooter=craftBatchText(A.CraftBatchMargin(recipe,target))
    end
    A.UpdateText(f.itemPane.summary,v.batchHeader)
    A.UpdateText(v.batchSummary,v.batchFooter)
end
local function axis(value)
    if value >= 10000 then return string.format("%.2fg", value / 10000) end
    if value >= 100 then return string.format("%.1fs", value / 100) end
    return math.floor(value + .5) .. "c"
end
function A.SameRow(a, b)
    if not a or not b or A.Key(a.key) ~= A.Key(b.key) then return false end
    if a.gearIndex or b.gearIndex then return a==b end
    if a.savedTier or b.savedTier or a.priceLevel or b.priceLevel then
        return a.savedTier==b.savedTier and a.priceLevel==b.priceLevel and a.price==b.price
    end
    if a.vendorOffer or b.vendorOffer then return a.vendorOffer==b.vendorOffer end
    if a.groupKey or b.groupKey then return a.groupKey == b.groupKey end
    if a.entry or b.entry then return a.entry and b.entry and a.entry.id == b.entry.id and a.accountScope == b.accountScope end
    if a.recipe or b.recipe then return a.recipe and b.recipe and a.recipe.id == b.recipe.id end
    if a.sellGroup or b.sellGroup then return a.sellGroup==b.sellGroup end
    if a.bag or b.bag then return a.bag == b.bag and a.slot == b.slot end
    if a.auctionID or b.auctionID then
        if a.auctionID~=b.auctionID or (a.sold==true)~=(b.sold==true) then return false end
        return not a.sold or a.quantity==b.quantity and a.total==b.total
            and (not a.buyer or not b.buyer or a.buyer==b.buyer)
            and (a.soldOccurrence or 1)==(b.soldOccurrence or 1)
    end
    if a.commodity or b.commodity then return a.price == b.price end
    return a.rule == b.rule
end
local function miniChart(parent, x, y, width, height)
    local plot = CreateFrame("Frame", nil, parent)
    plot:SetPoint("TOPLEFT", x, y); plot:SetSize(width, height); plot.width, plot.height, plot.lines = width, height, {}
    plot.low = label(parent, "", x - 51, y - height + 10, 48, 20)
    plot.high = label(parent, "", x - 51, y + 5, 48, 20)
    for i = 0, 2 do
        local grid = plot:CreateTexture(nil, "BACKGROUND"); grid:SetColorTexture(1, 1, 1, .10)
        grid:SetSize(width, 1); grid:SetPoint("BOTTOMLEFT", 0, i * height / 2)
    end
    plot.dot = plot:CreateTexture(nil, "OVERLAY"); plot.dot:SetColorTexture(A.ValueRGB("value")); plot.dot:SetSize(4, 4)
    plot.message = label(plot, "Select an item", 4, -height / 2 + 8, width - 8, 35)
    A.TextRole(plot.low,"muted");A.TextRole(plot.high,"muted");A.TextRole(plot.message,"muted")
    return plot
end
function A.DrawMiniHistory(plot, key)
    local resolving
    if key then key,resolving=A.ChartHistoryKey(key) end
    local signature = key and (A.Key(key) .. ":" .. A.PriceRevision() .. ":" .. math.floor(time() / 60)) or "none"
    local refs, latest
    if key and A.archiveIndex and not A.archiveIndex.ready then refs, latest = A.ItemHistoryProgress(A.Key(key)) end
    if plot.signature == signature and plot.historyRefs == refs and plot.historyLatest == latest then return end
    plot.signature, plot.historyRefs, plot.historyLatest = signature, refs, latest
    if plot.basis then plot.basis:SetText("") end
    for _, line in ipairs(plot.lines) do line:Hide() end
    plot.dot:Hide(); plot.low:SetText(""); plot.high:SetText("")
    if not key or key.itemID == 0 then plot.message:SetText(""); return end
    local observations, pending, basis = A.ChartHistory(key, 30 * 86400, nil, true)
    local points=A.ChartPrices(observations,86400)
    local lo, hi
    for _, p in ipairs(points) do if p.price and p.price > 0 then lo = math.min(lo or p.price, p.price); hi = math.max(hi or p.price, p.price) end end
    if not lo then plot.message:SetText((pending or resolving) and "Checking saved prices..." or "No prices in the last 30 days"); return end
    if not plot.basis then
        plot.basis=label(plot,"",4,-plot.height+3,plot.width-8,16)
        A.TextRole(plot.basis,"muted")
    end
    plot.basis:SetText(basis=="starting" and "Starting asks" or "Unit asks")
    plot.message:SetText(""); plot.low:SetText(A.ValueText(axis(lo),"value",lo)); plot.high:SetText(A.ValueText(axis(hi),"value",hi))
    local first, last = points[1].at, points[#points].at
    local span, range = math.max(1, last - first), math.max(1, hi - lo)
    local previous, used = nil, 0
    for _, point in ipairs(points) do
        if point.price and point.price > 0 then
            local x = (point.at - first) / span * plot.width
            local y = hi == lo and plot.height / 2 or (point.price - lo) / range * (plot.height - 8) + 4
            if previous and not point.gap then
                used = used + 1
                local line = plot.lines[used] or plot:CreateLine(nil, "ARTWORK")
                plot.lines[used] = line; line:SetTexture("Interface\\Buttons\\WHITE8X8"); line:SetThickness(1.5)
                line:SetVertexColor(A.ValueRGB(point.complete == false and "warning" or "value"))
                line:SetStartPoint("BOTTOMLEFT", plot, previous.x, previous.y); line:SetEndPoint("BOTTOMLEFT", plot, x, y); line:Show()
            end
            plot.dot:ClearAllPoints(); plot.dot:SetPoint("CENTER", plot, "BOTTOMLEFT", x, y); plot.dot:Show()
            previous = not point.gap and {x = x, y = y} or nil
        else previous = nil end
    end
end
local function updateItemComparison(pane, row)
    local compare = row.key.itemID > 0 and A.CompareItem(row)
    if compare and not compare.loading then
        pane.summary:SetText("AH net / item: " .. A.MoneyText(compare.ah) .. (compare.de and ("\nDE net: "..A.MoneyText(compare.de)) or "") .. "\nVendor: " .. A.MoneyText(compare.vendor))
        local stats = compare.stats
        pane.stats:SetText("7d median: " .. A.MoneyText(stats.median7) .. " | 30d: " .. A.MoneyText(stats.median30)
            .. "\n" .. stats.days .. " observed days | " .. A.PriceAge(stats.at) .. (stats.spike and " | Unusual price" or ""))
        local samples = A.LearningStats(compare.item).count
        pane.context:SetText("Tracked stock: "..A.InventoryCount(row.key,A.Option("includeAlts")).." in bags / bank"
            ..(compare.de and ("\n"..(compare.source or "DE estimate").." | "..samples.." recorded DEs\nMaterial prices: "..A.PriceAge(compare.materialAt)) or "")
            .."\nEstimates exclude lost deposits.")
    else pane.summary:SetText(A.WarningText("Item prices unavailable")); pane.stats:SetText(""); pane.context:SetText("") end
end
function A.RefreshItemPane(row)
    local f = A.suite
    if not f or not f.itemPane or f.tab=="RecentTrades" then return end
    if f.tab=="Crafting" and (f.craftRangeOpen or f.craftRecipeSettings and f.craftRecipeSettings:IsShown()) then return end
    local pane = f.itemPane
    -- Opening Shopping listings clears the buy selection until the player picks
    -- an offer. The browsed item's detail panel can already show its prices.
    row=row or (f.tab=="Shopping" and M.view=="offers" and M.result or nil)
    local shoppingKey=f.tab=="Shopping" and row and row.key and row.key.itemID>0 and A.Key(row.key)
    if f.shoppingActivityKey~=shoppingKey then f.shoppingActivityKey=nil end
    local overview=shoppingKey and not f.shoppingActivityKey
    if overview then
        pane.itemPrices.row=row
        pane.itemPrices:Hide();pane.title:SetWidth(369)
    else
        A.UpdateItemPriceControl(pane.itemPrices,row,369)
        if pane.shoppingCard then pane.shoppingCard:Hide();pane.summary:Show() end
    end
    A.SetItemIcon(pane.icon,row)
    if A.RefreshLearningPane(row,pane) then return end
    local crafting=f.tab=="Crafting"
    local compact=crafting or f.tab=="Selling"
    pane.plot:SetShown(not compact);pane.plot.low:SetShown(not compact);pane.plot.high:SetShown(not compact)
    pane.stats:SetShown(not compact);pane.context:SetShown(not compact)
    pane.history:SetShown(row~=nil)
    pane.history:SetEnabled(row ~= nil and row.key.itemID > 0 and not M.pending)
    if not row then
        if crafting then A.UpdateText(f.craftMaterials.batchSummary,"") end
        local prompts={Shopping="Select a saved item to check listings, or a live offer to review a purchase.",
            Selling="Select a bag item to set its price and review a posting.",["My Auctions"]="Select one of your auctions to inspect competitors or review cancellation.",
            Crafting="Select a recipe to compare profit and plan its materials.",Scan="Select an item for saved prices and listed-stock history."}
        pane.title:SetText("Item details");pane.summary:SetText(prompts[f.tab] or "Select an item for details.")
        pane.plot:Hide();pane.plot.low:Hide();pane.plot.high:Hide();pane.stats:Hide();pane.context:Hide()
        pane.stats:SetText(""); pane.context:SetText(""); A.RefreshMarketPane(nil,pane); return
    end
    pane.title:SetText(f.tab == "Ledger" and A.LedgerLabel(row) or A.ItemLabel(row))
    if overview then A.RefreshMarketPane(row,pane);return end
    -- Recipe summaries below already contain all displayed valuation fields.
    if not row.recipe then updateItemComparison(pane, row) end
    if f.tab == "Selling" and M.sellResult and A.Key(M.sellResult.key) == A.Key(row.key) then
        local lines = {"Competing listings (unit price x available):"}
        for _, listing in ipairs(M.sellResult.rows) do
            if (listing.available or 0) > 0 then
                lines[#lines + 1] = A.MoneyText(listing.price) .. "  x " .. listing.available
                if #lines == 5 then break end
            end
        end
        if #lines == 1 then lines[2] = "No competing buyout found." end
        pane.context:SetText(table.concat(lines, "\n"))
    elseif row.recipe then
        if crafting then
            showCraftBatch(f,row.recipe)
        else
            pane.summary:SetText(A.ValueText("Materials: " .. money(row.cost), "cost", row.cost) .. "\n"
                .. A.CraftSaleText(row)
                .. "\n" .. A.ProfitText((row.profit and row.profit < 0 and "Loss / craft: " or "Profit / craft: ") .. money(row.profit and math.abs(row.profit)), row.profit) .. " | "
                .. A.ProfitText("ROI: " .. (row.roi and string.format("%.1f%%", row.roi) or "--"), row.roi))
        end
        local access = row.craftAccess
        local catalogue = access and access.catalogue
        pane.stats:SetText(A.Profession:DECrafterText(row) .. "\n" .. (row.recipe.profession or "Imported recipe")
            .. (catalogue and catalogue.req and " | Skill " .. catalogue.req or "")
            .. (catalogue and catalogue.side and (" | " .. (catalogue.side == "A" and "Alliance" or "Horde")) or "")
            .. "\nRequired level: "..(row.requiredLevel or "unknown"))
        pane.context:SetText("Avg output: " .. row.quantity .. " | Stock covers " .. row.stockCrafts .. " crafts"
            .. "\nPrices: " .. A.PriceAge(row.priceAt) .. " | " .. row.status
            .. "\nCrafter fees and lost deposits excluded."
            .. "\nHover the recipe for ingredients and requirements.")
    elseif row.rule then
        pane.context:SetText("Saved search: " .. row.rule .. "\nOwned: " .. row.stock .. " | Wanted: " .. row.quantity
            .. "\nMaximum unit price: " .. A.MoneyText(row.maximum,"cost") .. "\n" .. row.status)
    elseif row.entry then
        local e = row.entry
        pane.context:SetText((e.source or "") .. "\nCost basis: " .. A.MoneyText(e.cost,"cost") .. " | Fee: " .. A.MoneyText(e.fee,"cost")
            .. "\nDeposit lost: " .. A.MoneyText(e.lostDeposit,"cost") .. " | Returned: " .. A.MoneyText(e.refund)
            .. "\nKnown realized P/L: " .. A.MoneyText(row.profit,"profit"))
    end
    if f.tab=="My Auctions" then pane.summary:SetText(A.UndercutDetails(row)) end
    A.WorkflowDetails(row, pane)
    local marketShown=A.RefreshMarketPane(row,pane)
    if row.workflow=="vendorBargain" or row.vendorBargain and row.vendor then
        local stack=row.vendorBargain and not row.commodity
        local cost=stack and row.total or row.price
        local vendor=row.vendor*(stack and row.quantity or 1)
        local profit=vendor-cost
        pane.summary:SetText((row.vendorBargain and (stack and "Stack cost: " or "Unit ask: ") or "Saved ask: ")..A.MoneyText(cost,"cost").." | Vendor: "..A.MoneyText(vendor)
            .."\n"..A.ProfitText((stack and "Profit / stack: " or "Est. profit / item: ")..money(profit),profit).." (no AH sale fee)")
        if pane.insights then pane.insights.batch:SetText(row.vendorBargain and "Live buyout; review the cost before buying. Collect from mail, then sell to a vendor."
            or (row.starting and "Starting ask; verify buyouts. " or "Saved buyout; verify availability. ")
                .."Stock is total observed supply, not quantity at this price.") end
    end
    if not compact and not marketShown then A.DrawMiniHistory(pane.plot, row.key) end
end
function A.BuildDEMini(parent)
    local pane = CreateFrame("Frame", nil, parent); parent.itemPane = pane
    pane:SetPoint("TOPLEFT", 780, -210); pane:SetSize(235, 360)
    pane.icon=A.CreateItemIcon(pane,20);pane.icon:ClearAllPoints();pane.icon:SetPoint("TOPLEFT",0,0)
    pane.title = label(pane, "Item details", 26, 0, 209, 24);pane.title:SetWordWrap(false)
    pane.itemPrices=A.BuildItemPriceControl(pane,nil,235);pane.itemPrices:SetPoint("TOPLEFT",0,-88)
    pane.summary=label(pane,"Select a deal to compare cost and DE value.",0,-30,235,57)
    pane.plot = miniChart(pane, 51, -27, 179, 92)
    pane.plot.message:ClearAllPoints();pane.plot.message:SetPoint("TOPLEFT",4,-18);pane.plot.message:SetHeight(64)
    pane.stats = label(pane, "Select a deal", 0, -124, 235, 20)
    pane.history = button(pane, A.ActionText.history, 120, -154, 115, function() if A.selected then A.ShowPriceHistory(A.selected, true) end end)
    pane.details=button(pane,"DE materials",0,-154,110,function()
        local showing=parent.deDetailsExpanded and not parent.breakdown.showBatch
        parent.deDetailsExpanded=not showing;parent.breakdown.showBatch=false
        if A.selected then A.ShowDetails(A.selected)end
        A.Refresh()
    end)
    parent.reviewBuy:ClearAllPoints();parent.reviewBuy:SetPoint("TOPLEFT",pane,"TOPLEFT",0,-120);parent.reviewBuy:SetWidth(125)
    parent.openListings:ClearAllPoints();parent.openListings:SetPoint("TOPLEFT",pane,"TOPLEFT",135,-120);parent.openListings:SetWidth(100)
    parent.status:ClearAllPoints();parent.status:SetPoint("TOPLEFT",pane,"TOPLEFT",0,-190);parent.status:SetSize(235,110)
    pane.history:SetEnabled(false)
    A.RefreshDEMini()
end
function A.RefreshDEMini(row)
    local pane = A.window and A.window.itemPane; if not pane then return end
    A.UpdateItemPriceControl(pane.itemPrices,row)
    pane.history:SetEnabled(row ~= nil);pane.history:SetShown(row~=nil)
    A.SetItemIcon(pane.icon,row)
    pane.title:SetText(row and A.ItemLabel(row) or "Item details")
    pane.plot:Hide();pane.plot.low:Hide();pane.plot.high:Hide();pane.stats:Hide()
    local materialsShown=A.window.deDetailsExpanded and not A.window.breakdown.showBatch
    pane.details:SetEnabled(row~=nil);pane.details:SetText(row and materialsShown and "Hide materials" or "DE materials")
    pane.summary:SetText(row and ((row.savedEstimate and "Saved ask: " or "Cost: ")..A.MoneyText(row.buyout,"cost")
        .."\nNet DE: "..A.MoneyText(row.net,"value").."\n"..A.ProfitText("Profit: "..money(row.profit)..(row.roi and string.format(" (%.1f%%)",row.roi) or ""),row.profit)
        .."\nQuantity: "..(row.quantity or "--")) or "Select a deal to compare cost and DE value.")
end
function A.FeatureTabData(tab)
    local f, state = A.suite, A.FeatureState()
    if tab == "Deals" then
        if A.DealMode()=="Vendor bargains" then
            local rows,summary,pending=A.VendorBargainRows()
            return rows,{"Item","Stock","Saved ask","Vendor / item","Profit / item"},pending and "Comparing saved prices with vendor values locally..."
                or summary.loading>0 and "Some vendor values are loading. Recalculate after item data arrives."
                or "No saved asks below known vendor values. Use Update market when needed."
        end
        local rows,pending = A.FindDeals()
        return rows, {"Deal / item", "Need", "Unit ask", "Discount", A.ActionText.search}, pending and "Checking saved prices for matching deals..." or "Create a saved search below. Deals need at least three observed days and a unit quote under 24 hours old."
    elseif tab == "Crafting" then
        local rows, summary, preparing = A.CraftingRows(state.filters.crafting); f.craftStats, f.craftPreparing = summary, preparing
        local discovery=A.RecipeDiscovery()
        local empty = discovery and A.Profession:DiscoveryEmpty(summary,preparing) or A.CraftingEmptyText(summary,preparing)
        if A.CraftNeedsImport(summary,preparing) then empty=A.CraftImportHelp() end
        if M.sequence and M.sequence.crafting then empty="Refreshing recipe prices...\nResults update when the price checks finish." end
        if A.FavorRecipeView() then return rows,{"Recipe to learn","Skill","Favor cost","Mat. cost","Est. profit"},empty end
        return rows, {discovery and "Recipe to learn" or "Recipe / crafter", "Yield", "Mat. cost", "Est. profit", discovery and "Recipe cost" or "Return"}, empty
    elseif tab == "Ledger" then
        local rows,pending,cash,mage=A.AccountingLedgerRows()
        f.ledgerCash,f.ledgerMage=cash,mage
        local empty=pending and "Loading recorded transactions..." or "No transactions match these filters."
        return rows, {"Transaction", "Qty", "Cash change", "Profit / loss", "Recorded"}, empty
    end
end
function A.RefreshFeatureControls(busy)
    local f = A.suite; if not f.itemPane then return end
    local open=f.tab=="Crafting" and f.craftRangeOpen==true
    f.itemPane:SetShown(f.tab~="RecentTrades" and not open)
    if f.craftRangeEditor then
        f.craftRangeEditor:SetShown(open);f.craftRangeTitle:SetShown(open)
        f.craftRangeEditor.apply:SetEnabled(not M.pending)
        f.craftRangeEditor.myLevel:SetEnabled(not M.pending and A.Profession.Whole(A.Profession.Call(UnitLevel,"player"),1,1000))
        A.UpdateRecipeSkillMode(f.craftRangeEditor)
    end
    A.RefreshWorkflowControls(busy)
    if f.tab~="Crafting" and f.bagCrafts and f.bagCrafts.layout then A.RefreshBagCrafting(f) end
    if f.tab=="Deals" then
        local vendor=A.DealMode()=="Vendor bargains"
        f.dealMode:SetText(A.DealMode());f.dealRules:SetShown(not vendor);f.savedSearch:SetShown(not vendor)
        f.dealSummary:SetShown(vendor);f.dealRefresh:SetEnabled(not busy);f.dealListings:SetEnabled(not busy and A.ahOpen and f.selected~=nil)
        if vendor then
            local rows,summary,pending=A.VendorBargainRows()
            f.dealSummary:SetText((pending and "Comparing saved prices... " or "")..#rows.." possible bargains | "..summary.scanned.." items checked"
                ..(summary.loading>0 and (" | "..summary.loading.." vendor values loading") or "")
                .."\nSaved prices only. View listings before buying; collect purchases from mail and sell to any vendor.")
        end
    end
    local selected = f.selected ~= nil
    if f.tab=="Selling" then
    f.sellOrder:SetShown(not f.sellMarketView)
    A.UpdateText(f.sellFeedback,M.status or "")
    f.saveProfile:SetEnabled(not busy and selected and f.tab == "Selling")
    end
    if f.tab=="Crafting" then
    local discovery=A.RecipeDiscovery()
    local summaryWidth=discovery and 880 or 620
    if f.craftSummary:GetWidth()~=summaryWidth then f.craftSummary:SetWidth(summaryWidth) end
    A.RefreshCraftMaterialControls(f,busy)
    A.RefreshBagCrafting(f)
    f.craftImport:SetEnabled(not busy and not A.Profession.importJob)
    f.craftOptions:SetEnabled(not M.pending)
    A.RefreshCraftingNavigation()
    f.craftShop:SetEnabled(not busy and selected and f.selected.recipe ~= nil)
    f.craftShop:Hide()
    f.craftPriceCheck:SetEnabled(not busy and A.ahOpen and selected and f.selected.recipe ~= nil)
    f.craftPriceAll:SetEnabled(not busy and A.ahOpen and not A.Profession.importJob)
    local needsImport=A.CraftNeedsImport(f.craftStats,f.craftPreparing)
    f.craftPriceAll:Hide();f.craftPriceCheck:Hide();f.craftImport:SetShown(discovery or needsImport)
    local importShown=discovery or needsImport or false
    if f.craftQuery.importShown~=importShown then
        f.craftQuery.importShown=importShown
        f.craftQuery:ClearAllPoints();f.craftQuery:SetPoint("TOPLEFT",importShown and 165 or 20,-127)
        f.craftQuery:SetWidth(importShown and 190 or 335)
    end
    f.craftAccess:SetText(discovery and "Unlearned" or A.FeatureState().filters.craftAccess or "All recipes")
    f.craftAccess:SetEnabled(not busy and not discovery)
    f.craftShowAll:SetShown(needsImport or A.CraftResultFiltersHideRows(f.craftStats,f.craftPreparing))
    f.craftShowAll:SetText(needsImport and "Show all recipes" or "Clear result filters");f.craftShowAll:SetEnabled(not busy)
    f.craftFind:SetEnabled(not busy)
    f.craftApply:SetEnabled(not busy);f.craftProfession:SetEnabled(not busy)
    A.RefreshLearningControls(f,busy)
    if discovery then return end
        local state = A.FeatureState()
        local ranges=A.Profession:RecipeFilters("Crafting")
        local rangeText=A.Profession:CraftDEFilterText(ranges)
        f.craftOptions:SetText(state.filters.craftFavoritesOnly and "Options: Favorites" or rangeText~="" and "Options *" or "Options")
        f.craftMode:SetText(state.filters.craftProfitOnly and "Profitable" or "All margins")
        f.craftProfession:SetText(state.filters.craftProfession or "All professions")
        local summary = f.craftStats
        A.UpdateText(f.craftSummary,(f.craftPreparing and "Reading saved recipes..." or (summary and (summary.shown.." shown / "..summary.recipes.." recipes loaded") or ""))
            ..(rangeText~="" and (" | "..rangeText) or ""))

    end
    if f.tab == "Ledger" then
        local sale=selected and f.selected.entry and f.selected.entry.kind=="Sale" or false
        local editable=sale and A.CanSetLedgerCost(f.selected.entry)
        f.ledgerCostLabel:SetText(sale and not editable and "Sale proceeds unavailable" or "Total cost basis")
        f.ledgerCostLabel:SetShown(sale);f.ledgerCost:SetShown(editable);f.ledgerSaveCost:SetShown(editable)
        f.ledgerSaveCost:SetEnabled(editable and not busy)
        local purchases=A.FeatureState().filters.ledgerType=="purchase"
        local total=purchases and "Spent  " or "Cash change  "
        if f.ledgerMage then
            f.ledgerSummary:SetText("Water  "..A.MoneyText(f.ledgerMage.Water).."   |   Portals  "..A.MoneyText(f.ledgerMage.Portal)
                .."   |   Total income  "..A.MoneyText(f.ledgerCash,"positive"))
        elseif f.ledgerCash then
            total=total..A.MoneyText(purchases and -f.ledgerCash or f.ledgerCash,purchases and "cost" or "profit")
            f.ledgerSummary:SetText(#f.data..(#f.data==1 and " transaction  |  " or " transactions  |  ")..total)
        else
            f.ledgerSummary:SetText("")
        end
    end
end
function A.LoadSavedSearch(f,name)
    local rule=A.FeatureState().rules[name];if not rule then return false end
    f.ruleName:SetText(rule.name);f.ruleQuery:SetText(rule.query);f.rulePercent:SetText(rule.percent)
    f.ruleMax:SetText(string.format("%.4f",rule.maximum/10000));f.ruleTarget:SetText(rule.target);return true
end
function A.RestoreViewChoices(f,tab)
    local state=A.FeatureState();f.choiceStates=f.choiceStates or {}
    if f.choiceStates[tab]==state then return end
    f.choiceStates[tab]=state
    if tab=="Crafting" then f.craftQuery:SetText(state.filters.crafting or "")
    elseif tab=="Ledger" then f.ledgerQuery:SetText(state.filters.ledger or "")
    elseif tab=="Workbench" then
        f.workbenchMode=A.ViewChoice("workbenchMode","bags")
        f.workbenchModeButton:SetText(f.workbenchMode=="results" and "Recorded results" or "Bag gear")
    elseif tab=="Shopping" then
        f.listName:SetText(M.listName);f.restock:SetText(state.restock and "Quantity: restock target" or "Quantity: buy amount")
    elseif tab=="Selling" then
        f.durationIndex=A.DefaultPostDuration();f.duration:SetText("Duration: "..({2,8,24})[f.durationIndex].."h")
    elseif tab=="Deals" then
        local name=A.ViewChoice("savedSearch")
        if not name or not A.LoadSavedSearch(f,name) then
            f.ruleName:SetText("Discounts");f.ruleQuery:SetText("");f.rulePercent:SetText("70");f.ruleMax:SetText("0");f.ruleTarget:SetText("0")
        end
    elseif tab=="Profiles" then
        local name=A.ViewChoice("savedProfile");f.profilesUI.name:SetText(name and A.db.profileLibrary and A.db.profileLibrary[name] and name or "")
    elseif tab=="ProfitLoss" then
        local scope=A.ViewChoice("pnlScope","character")
        f.profitLoss.accountSelection=scope~="character" and scope or nil;f.profitLoss.mode=A.ViewChoice("pnlMode","profit")
        f.profitLoss.days=state.pnlDays or 30
    elseif tab=="Accounts" then
        local scope=A.ViewChoice("accountScope","all")
        f.accountsUI.selection=scope=="character" and M.scope or scope;f.accountsUI.offset,f.accountsUI.selected=0,nil
    elseif tab=="AccountTransfers" then
        local t=f.accountTransfers;local function character(name)
            local scope=A.ViewChoice(name)
            if scope and A.db.features[scope] and A.SameMarketScope(scope) then return scope end
        end
        t.from,t.to=character("transferFrom") or M.scope,character("transferTo");A.transferPreview=nil
    end
end
function A.ToggleCraftingRanges()
    local f=A.suite;if not f or f.tab~="Crafting" or M.pending then return end
    f.craftRangeOpen=not f.craftRangeOpen
    if f.craftRangeOpen then
        A.LoadRecipeRangeEditor(f.craftRangeEditor,A.Profession:RecipeFilters("Crafting"))
    end
    A.RefreshSuite()
end
function A.ShowCraftMaterialProgress(progress,status,plan,batchSummary)
    local text=A.CraftMaterialProgressText(plan)
    -- Use spare ingredient rows for the quote. With a long recipe, the quote
    -- fits below the action buttons while progress stays right above Buy.
    local anchor,point,offset=progress,"TOPLEFT",0
    if text then
        if #plan.entries<=3 then offset=53
        elseif batchSummary then anchor,point,offset=batchSummary,"BOTTOMLEFT",-5
        else offset=-125 end
    end
    if progress.statusOffset~=offset then
        progress.statusOffset=offset
        progress:SetShown(text~=nil)
        status:ClearAllPoints()
        status:SetPoint("TOPLEFT",anchor,point,0,offset)
    end
    if text then A.UpdateText(progress,text) end
end
-- A saved estimate has no confirmed quantities at each price. Both the
-- list and the tooltip use the same checked quote, including whole-stack extras.
local function checkedMaterialQuote(plan,e)
    if plan==A.craftMaterialOrder and plan.checked and not plan.checking and e.need>0
        and e.quote and e.quote.quantity>0 then return e.quote end
end
local function materialAverage(q)
    if not q then return end
    local average=q.cost/q.quantity
    return average,average%1~=0 and "~" or ""
end
local function materialCoins(cell,value,prefix)
    if not value then cell.lastCoins=nil;A.UpdateText(cell,"--");return end
    local coins=value>0 and value<1 and "<1c" or A.CraftMaterialMoneyText(math.floor(value+.5))
    local text=(prefix or "")..coins
    if cell.lastCoins==text and cell.coinSize==A.Option("fontSize") then return end
    cell.lastCoins,cell.coinSize=text,A.Option("fontSize")
    cell:SetText(A.ColorMoney(text))
    if cell:IsTruncated() then cell:SetText(A.ColorMoney((text:gsub(" ","")))) end
end
local TIERS_PER_PAGE=8
local function showMaterialLimit(v,row,page)
    local box,e,plan=row.limit,row.data,v.plan
    if not e or not plan then return end
    local reviewed=plan.priceReview or plan.reviewedPrices and plan.auto
    local manual=plan.limits.manual[e.key.itemID]
    local mode=reviewed and "Reviewed" or manual and "Manual" or "Automatic"
    local tip=GameTooltip
    tip:SetOwner(box,"ANCHOR_TOP");tip:ClearLines()
    tip:AddLine(A.ItemLabel(e))
    local limit=e.unitMaximum or A.Profession:ParseMoney(A.CraftMaterialLimitText(plan.recipe,e.key.itemID))
    tip:AddDoubleLine(mode.." max/unit",money(limit),.8,.85,.9,1,1,1)

    local q=checkedMaterialQuote(plan,e)
    local tiers=q and q.tiers
    local pages=tiers and math.ceil(#tiers/TIERS_PER_PAGE) or 0
    row.limitQuote,row.limitPage=e.quote,math.max(1,math.min(pages,page or 1))
    box:EnableMouseWheel(pages>1)
    if plan.checking then
        tip:AddLine("Checking ingredient prices...",.8,.84,.9)
    elseif e.need==0 then
        tip:AddLine("No more needed for this batch.",.55,.86,.76)
    elseif pages>0 then
        tip:AddDoubleLine("Quantity x unit price","Subtotal",.84,.78,.61,.84,.78,.61)
        local first=(row.limitPage-1)*TIERS_PER_PAGE+1
        for i=first,math.min(#tiers,first+TIERS_PER_PAGE-1) do
            local tier=tiers[i]
            local approx=tier.price%1~=0 and "~" or ""
            tip:AddDoubleLine(tier.quantity.." x "..approx..A.UnitAskText(tier.price),A.Money(tier.cost),1,1,1,1,1,1)
        end
        if pages>1 then tip:AddLine("Scroll for more prices  "..row.limitPage.." / "..pages,.72,.79,.85) end
        if q.extra>0 then tip:AddLine("Includes "..q.extra.." extra from whole stacks.",1,.78,.4) end
        if plan.requestedCrafts and plan.crafts<plan.requestedCrafts then
            tip:AddLine(plan.crafts.." of "..plan.requestedCrafts.." crafts within limits.",1,.78,.4)
        end
        if not plan.ready or plan.priceReview and not A.CraftReviewReady(plan)
            or not plan.approvedRemaining and time()-plan.checked>60 then
            tip:AddLine("Last check only. Recheck before buying.",1,.78,.4)
        end
    else
        tip:AddLine(e.reason or "Click Check prices to see the planned purchases.",.83,.86,.9,true)
    end
    if not reviewed then
        tip:AddLine(manual and "Clear this limit or type Auto to reset it."
            or "Auto uses the lowest live price plus 20c. Type an amount to set a fixed limit.",.72,.79,.85,true)
    end
    if pages>0 then
        local average,approx=materialAverage(q)
        tip:AddDoubleLine("Total for "..q.quantity,A.Money(q.cost),.55,.86,.76,1,1,1)
        tip:AddDoubleLine("Average per item",approx..A.UnitAskText(average),.55,.86,.76,1,1,1)
    end
    tip:Show()
end

function A.RefreshCraftMaterialControls(f,busy)
    local v=f.craftMaterials;if not v then return end
    if A.RecipeDiscovery() then v:Hide();return end
    v:SetShown(not f.craftRangeOpen and not f.craftMarketView)
    local recipe=f.selected and f.selected.recipe
    local target=tonumber(f.craftCount:GetText())
    local plan=A.craftMaterialOrder
    local priceRevision=A.AnalyticsRevision()
    if plan and (plan.firstAid or plan.writ) then plan=nil end
    if not A.CraftMaterialMatches(plan,recipe,target) then
        if not A.CraftMaterialMatches(v.preview,recipe,target) or v.inventoryRevision~=A.inventoryRevision
            or v.materialRevision~=A.craftMaterialRevision or v.limitRevision~=A.craftMaterialLimitRevision
            or v.priceRevision~=priceRevision then
            v.preview,v.reason=A.CraftMaterialPreview(recipe,target,true);v.offset=0;v.priceRevision=priceRevision
        end
        plan=v.preview
    elseif not busy and (v.inventoryRevision~=A.inventoryRevision or v.materialRevision~=A.craftMaterialRevision) then
        if A.RefreshCraftMaterialNeeds(plan) then
            A.StopCraftMaterialOrder();M.status="Materials changed. Check prices again before buying."
        end
    end
    if not busy or plan~=A.craftMaterialOrder then
        v.inventoryRevision,v.materialRevision=A.inventoryRevision,A.craftMaterialRevision
    end
    v.plan=plan
    v.limitRevision=A.craftMaterialLimitRevision
    local review=plan and plan==A.craftMaterialOrder and plan.priceReview
    local buyText,canBuy,goldWarning=A.MaterialBuyText(plan,false,busy)
    local marketLimits=review or plan and plan.reviewedPrices and plan.auto
    f.craftCount:SetEnabled(not busy and M.pending==nil)
    v.check:SetEnabled(not busy and A.ahOpen and recipe~=nil)
    v.check:SetText(review and "Recheck market prices" or A.ActionText.checkPrices)
    v.buy:SetEnabled(not busy and A.ahOpen and canBuy)
    v.buy:SetText(buyText)
    local canReview=plan==A.craftMaterialOrder and A.CanReviewCraftRemainder(plan)
    v.remainder:SetShown(canReview or false)
    v.remainder:SetEnabled(canReview or false)
    local count=plan and #plan.entries or 0
    v.offset=math.min(v.offset or 0,math.max(0,count-6))
    for i,row in ipairs(v.rows)do
        local e=plan and plan.entries[v.offset+i];row.data=e;row:SetShown(e~=nil)
        if e then
            row.name:SetText(A.ItemLabel(e));row.have:SetText(e.bags+e.incoming);row.buy:SetText(e.need)
            A.FitItemName(row.name,row.have,v.nameWidth)
            materialCoins(row.average,materialAverage(checkedMaterialQuote(plan,e)))
            materialCoins(row.cost,e.cost or e.estimate,e.cost==nil and "~" or "")
            A.SetItemIcon(row.icon,e)
            local text=marketLimits and (e.unitMaximum and A.CraftMaterialMoneyText(e.unitMaximum) or "--") or A.CraftMaterialLimitText(recipe,e.key.itemID)
            v.updatingLimits=true
            if row.limit.recipe~=recipe or row.limit.itemID~=e.key.itemID then
                row.limit:ClearFocus();row.limit:SetText(text)
            end
            row.limit.recipe,row.limit.itemID=recipe,e.key.itemID
            if marketLimits then row.limit:ClearFocus() end
            if row.limit:GetText()~=text and (marketLimits or not row.limit:HasFocus()) then row.limit:SetText(text) end
            v.updatingLimits=false;row.limit:SetEnabled(not busy and M.pending==nil and not marketLimits)
            if v.limitHover==row and GameTooltip:IsOwned(row.limit) then
                showMaterialLimit(v,row,row.limitQuote==e.quote and row.limitPage or 1)
            end
        end
    end
    local text=recipe and (v.reason or "~ = saved estimate. Check prices for live prices and stock.") or "Select a recipe to buy its materials."
    if plan then
        local cost,missing,extra=A.CraftMaterialTotals(plan)
        text=plan.crafts.." crafts -> at least "..plan.output.." items | Full batch"
            .."\n"..(plan.checking and "Checking ingredient prices..." or (missing>0 and A.WarningText(missing.." materials need prices / stock")
                or A.ValueText("Remaining: "..A.Money(cost),"cost",cost)))
            ..(extra>0 and " | "..extra.." extra in whole stacks" or "")
        if plan~=A.craftMaterialOrder then text=text.."\n~ = saved estimate. Check prices before buying." end
        if plan.spent>0 then text=text.."\nSpent "..A.Money(plan.spent).."; collect purchases from mail." end
        if plan==A.craftMaterialOrder and M.status then
            -- Keep quote failures, timeouts and the next purchase action next
            -- to the button instead of only in the distant page footer.
            text="Remaining: "..A.MoneyText(missing==0 and cost or nil,"cost").."\n"..M.status
        end
        if not plan.checking and plan.requestedCrafts and plan.crafts<plan.requestedCrafts then
            text=plan.crafts.." / "..plan.requestedCrafts.." crafts within limits\n"..text
        end
    end
    if plan then text=A.TradeProgressText("Crafting",text,plan) end
    for _,e in ipairs(plan and plan.entries or {})do
        local limit=A.CraftMaterialLimitText(recipe,e.key.itemID)
        local value=limit~="Auto" and A.Profession:ParseMoney(limit)
        if limit~="Auto" and (not value or value<=0) then
            text=A.WarningText("Enter a positive Max/unit for "..A.ItemLabel(e)..", such as 2s 50c, or Auto. Zero is not unlimited.")
            break
        end
    end
    if not busy and (goldWarning or review) then text=A.WarningText(goldWarning or A.CraftPriceReviewText(plan)) end
    local inline=f.inlineStatus
    if inline and inline.tab=="Crafting" and (inline.row==f.selected or recipe and inline.recipeID==recipe.id) and inline.text==M.status
        and plan~=A.craftMaterialOrder then text=inline.text end
    A.ShowCraftMaterialProgress(v.purchaseProgress,v.status,plan,v.batchSummary)
    v.status:SetText(text)
end
local function buildCraftMaterials(f,p)
    local v=CreateFrame("Frame",nil,p);f.craftMaterials=v
    v:SetPoint("TOPLEFT",655,-243);v:SetSize(395,264);v.rows={};v.offset=0
    label(v,"Items to make",0,0,108)
    f.craftCount=input(v,"1",110,0,60);f.craftMakeCount=f.craftCount
    f.craftCount:SetMaxLetters(6)
    f.craftCount:SetScript("OnTextChanged",function()
        v.preview=nil
        f.inlineStatus=nil
        local plan=A.craftMaterialOrder
        if plan and plan.auto and plan.target~=tonumber(f.craftCount:GetText()) then A.StopCraftMaterialOrder() end
        if A.suite and A.suite.tab=="Crafting" then A.RefreshSuite()end
    end)
    v.check=button(v,A.ActionText.checkPrices,180,0,210,function()
        if not f.selected then return end
        local target=tonumber(f.craftCount:GetText())
        local plan=A.craftMaterialOrder
        local review=A.CraftMaterialMatches(plan,f.selected.recipe,target) and plan.priceReview and not plan.firstAid and not plan.writ
        A.CheckCraftMaterials(f.selected.recipe,target,review and {marketPrices=true} or nil)
    end)
    -- Use the same boundaries for the headers and all six recycled rows.
    local columns={
        {"name","Material",0,106,"LEFT"},{"have","Have",109,36,"RIGHT"},
        {"buy","Buy",148,27,"RIGHT"},{"limit","Max/unit",180,69,"CENTER"},
        {"average","Avg/unit",254,63,"CENTER"},{"cost","Cost",322,68,"RIGHT"},
    }
    v.nameWidth=columns[1][4]-20
    v.headings={}
    for _,c in ipairs(columns) do
        local h=label(v,c[2],c[3],-33,c[4],18)
        A.SingleLineItemCell(h);h:SetJustifyH(c[5])
        v.headings[c[1]]=h
    end
    v.headings.average:SetTextColor(.53,.84,.77)
    local tint=v:CreateTexture(nil,"BACKGROUND")
    tint:SetPoint("TOPLEFT",v.headings.average,"TOPLEFT",-2,0)
    tint:SetPoint("BOTTOMRIGHT",v.headings.average,"BOTTOMRIGHT",2,0)
    tint:SetColorTexture(.46,.84,.75,.06)
    for i=1,6 do
        local row=CreateFrame("Frame",nil,v);row:SetPoint("TOPLEFT",0,-54-(i-1)*18);row:SetSize(390,18);row:EnableMouse(true)
        row.icon=row:CreateTexture(nil,"ARTWORK");row.icon:SetSize(15,15);row.icon:SetPoint("TOPLEFT",0,-1)
        for _,c in ipairs(columns) do
            local inset=c[1]=="name" and 20 or 0
            if c[1]=="limit" then
                row.limit=input(row,"Auto",c[3],0,c[4])
                row.limit:SetHeight(18);row.limit:SetMaxLetters(24);row.limit:SetTextInsets(2,2,0,0)
            else
                local cell=label(row,"",c[3]+inset,0,c[4]-inset,18)
                A.SingleLineItemCell(cell);cell:SetJustifyH(c[5])
                row[c[1]]=cell
            end
        end
        local stripe=row:CreateTexture(nil,"BACKGROUND")
        stripe:SetPoint("TOPLEFT",row.average,"TOPLEFT",-2,0)
        stripe:SetPoint("BOTTOMRIGHT",row.average,"BOTTOMRIGHT",2,0)
        stripe:SetColorTexture(.46,.84,.75,.06)
        row.limit:SetScript("OnTextChanged",function(self,userInput)
            -- SetText notifications may arrive after the render guard ends.
            -- Displaying a proposed remainder ceiling must not commit it as
            -- a manual limit edit and invalidate its own prepared purchase.
            if not userInput or v.updatingLimits or not row.data or not f.selected then return end
            A.SetCraftMaterialLimit(f.selected.recipe,row.data.key.itemID,self:GetText())
            v.preview=nil;A.RefreshSuite()
        end)
        row.limit:SetScript("OnEditFocusLost",function()if not v.updatingLimits then A.RefreshSuite()end end)
        row.limit:SetScript("OnEnter",function()
            v.limitHover=row
            showMaterialLimit(v,row,1)
        end)
        row.limit:SetScript("OnMouseWheel",function(_,delta)
            showMaterialLimit(v,row,(row.limitPage or 1)-delta)
        end)
        row.limit:EnableMouseWheel(false)
        local function leaveLimit()
            if v.limitHover~=row then return end
            v.limitHover,row.limitQuote=nil,nil
            row.limit:EnableMouseWheel(false)
            if GameTooltip:IsOwned(row.limit) then GameTooltip:Hide() end
        end
        row.limit:SetScript("OnLeave",leaveLimit)
        row:SetScript("OnHide",leaveLimit)
        row:SetScript("OnEnter",function(self)
            local e=self.data;if not e then return end
            GameTooltip:SetOwner(self,"ANCHOR_RIGHT");GameTooltip:ClearLines();GameTooltip:AddLine(A.ItemLabel(e))
            GameTooltip:AddLine("Required: "..e.required.." | Bags: "..e.bags.." | Purchased / incoming: "..e.incoming,1,1,1,true)
            local progress=A.CraftMaterialProgressText(v.plan,e)
            if progress then GameTooltip:AddLine(progress,1,1,1,true) end
            GameTooltip:AddLine("Have is informational. Only purchases in this batch reduce Buy.",.75,.8,.85,true)
            if (e.reserved or 0)>0 then GameTooltip:AddLine("Reserved for other recipes: "..e.reserved,1,.78,.4,true) end
            GameTooltip:AddLine("Live cost: "..A.MoneyText(e.cost,"cost"),1,1,1,true)
            local average,approx=materialAverage(checkedMaterialQuote(v.plan,e))
            if average then GameTooltip:AddDoubleLine("Average per item",approx..A.UnitAskText(average),.55,.86,.76,1,1,1) end
            GameTooltip:AddLine("Maximum per unit: "..A.CraftMaterialLimitText(f.selected and f.selected.recipe,e.key.itemID),.75,.8,.85,true)
            if v.plan and v.plan.priceReview and e.unitMaximum then
                GameTooltip:AddLine("Reviewed maximum per unit: "..A.Money(e.unitMaximum),1,.78,.4,true)
            end
            GameTooltip:AddLine(e.reason or "Only buyouts within the limit. Whole item stacks may include the quoted extras.",.75,.8,.85,true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave",function()GameTooltip:Hide()end)
        v.rows[i]=row
    end
    v:EnableMouseWheel(true);v:SetScript("OnMouseWheel",function(_,delta)v.offset=math.max(0,(v.offset or 0)-delta);A.RefreshSuite()end)
    v.purchaseProgress=label(v,"",0,-166,390,61);v.purchaseProgress:SetJustifyV("BOTTOM")
    v.status=label(v,"Select a recipe to buy its materials.",0,-166,390,61);A.TextRole(v.status,"muted")
    v.batchSummary=label(v,"",0,0,390,55)
    v.batchSummary:ClearAllPoints()
    v.batchSummary:SetPoint("TOPLEFT",f.itemPane.history,"BOTTOMLEFT",0,-6)
    v.buy=button(v,A.ActionText.buyNow,0,-232,185,A.BuyCraftMaterials)
    v.remainder=button(v,"Review remainder",195,-232,195,function()
        if not f.selected then return end
        local target=tonumber(f.craftCount:GetText())
        local plan=A.craftMaterialOrder
        if not A.CraftMaterialMatches(plan,f.selected.recipe,target) or plan.firstAid or plan.writ then return end
        A.ReviewCraftRemainder()
    end);v.remainder:Hide()
    A.HelpTip(v.remainder,"Review remaining materials","Check current prices for the remaining materials, including listings above your limits. Review the total, then click Buy now to purchase.")
    A.HelpTip(v.buy,"Buy recipe materials","Buys the next ingredient within its Max/unit, checked quantity and total. Expensive price tiers are excluded, including during final server confirmation. Buy next continues the checked batch; changed stock or prices pause it. Purchases are reserved for this recipe; confirmed crafts release the ingredients used automatically.")
    A.HelpTip(v.check,"Check ingredient prices","Each check sets Auto to the lowest live price plus 20c for each material. Manual limits stay fixed. Recheck market prices updates a one-time quote for the remaining materials. Click Buy now to accept that quote.")
end
local headerFields = {
    Scan = {"name", "quantity", "price", "coverage", "seen"},
    Materials = {"name", "quantity", "price", "cap", "hasPrice"},
    Shopping = {"name", "quantity", "shoppingBuyout", "maximum", "seen"},
    ShoppingCatalogue = {"name", "quantity", "shoppingBid", "shoppingBuyout", "seen"},
    ShoppingOffline = {"name", "quantity", "shoppingBid", "shoppingBuyout", "seen", "price"},
    ShoppingOffers = {"name", "quantity", "price", "total", "seen"},
    ShoppingGear = {"name", "quantity", "price", "seller", "gearStatus"},
    Selling = {"name", "quantity", "price", "seen", "priceSource"},
    ["My Auctions"] = {"name", "quantity", "price", "competitor", "check", "itemsAhead"},
    History = {"name", "quantity", "price", "low", "seen"},
    Deals = {"name", "quantity", "price", "discount", "rule"},
    VendorBargains = {"name", "supply", "price", "vendor", "profit"},
    Crafting = {"name", "quantity", "cost", "profit", "roi"},
    LearnRecipes = {"name", "quantity", "cost", "profit", "learnCost"},
    FavorRecipes = {"name", "favorSkill", "favorCost", "cost", "profit"},
    Ledger = {"name", "quantity", "price", "profit", "seen"},
    Workbench = {"name", "quantity", "price", "profit", "status"},
    Performance = {"name", "quantity", "price", "profit", "unknown"},
    VendorFlips = {"name", "quantity", "price", "profit", "status"},
    SaleHistory = {"name", "quantity", "price", "proceeds", "profit", "seen"},
}
local profitFirst = {field = "profit", descending = true}
local newestFirst = {field = "seen", descending = true}
local defaultOrders = {
    Performance = profitFirst, Crafting = profitFirst, LearnRecipes = profitFirst, FavorRecipes = profitFirst,
    VendorFlips = profitFirst, VendorBargains = profitFirst, Ledger = newestFirst, SaleHistory = newestFirst,
    History = newestFirst, Deals = {field = "discount", descending = true},
    Scan = {field = "name"}, ShoppingOffers = {field = "price"},
}
function A.TableHeaderSort(f)
    local view = f.tab
    if view == "Crafting" then
        if A.FavorRecipeView() then view = "FavorRecipes"
        elseif A.RecipeDiscovery() then view = "LearnRecipes" end
    elseif view == "Shopping" then
        if M.view == "offers" then
            local groups=M.result and M.result.priceGroups
            view=groups and groups.gear and "ShoppingGear" or "ShoppingOffers"
        elseif f.tableColumns and f.tableColumns==f.offlineColumns then view="ShoppingOffline"
        elseif M.view == "savedCatalogue" or M.view=="catalogue" then view = "ShoppingCatalogue" end
    elseif view == "Deals" and A.DealMode() == "Vendor bargains" then
        view = "VendorBargains"
    end
    local saved = A.FeatureState().sorts[view == "FavorRecipes" and view or f.tab]
    if f.tab=="Shopping" then return headerFields[view],A.ShoppingSortOrder(saved) end
    return headerFields[view], saved or defaultOrders[view]
end

function A.CreateChevron(button, direction)
    local arrow = CreateFrame("Frame", nil, button)
    arrow:SetSize(6, 4)
    arrow:EnableMouse(false)
    for side = -1, 1, 2 do
        local line = arrow:CreateLine(nil, "OVERLAY")
        line:SetColorTexture(.92, .92, .90)
        line:SetThickness(1.3)
        line:SetStartPoint("CENTER", arrow, 3 * side, -1.5 * direction)
        line:SetEndPoint("CENTER", arrow, 0, 1.5 * direction)
        line:Show()
    end
    return arrow
end

function A.UpdateSortHeading(button, font, title, width, rightAligned, field, order)
    button.sortField, button.sortOrder = field, order
    local sortable = type(field) == "string"
    if button:IsShown() ~= sortable then button:SetShown(sortable) end
    local direction = field and order and order.field == field and (order.descending and -1 or 1) or 0
    local fontSize = A.Option("fontSize")
    if button.sortFontSize == fontSize and button.sortTitle == title and button.sortWidth == width and button.sortRight == rightAligned
        and button.sortDirection == direction and button.sortable == sortable then return end
    button.sortFontSize = fontSize
    button.sortTitle, button.sortWidth, button.sortRight = title, width, rightAligned
    button.sortDirection, button.sortable = direction, sortable
    font:SetWidth(field and width - 8 or width)
    if not field then return end

    local x = width - 4
    if not rightAligned then
        x = math.min(x, math.ceil(font:GetStringWidth() or 0) + 4)
    end
    local up, down = button.sortUp, button.sortDown
    local alpha = direction == 0 and .55 or 1
    up:SetAlpha(alpha); down:SetAlpha(alpha)
    up:SetPoint("LEFT", button, "LEFT", x, direction == 0 and 3 or 0)
    down:SetPoint("LEFT", button, "LEFT", x, direction == 0 and -3 or 0)
    up:SetShown(direction >= 0); down:SetShown(direction <= 0)
end

function A.BuildEnhancedUI(f, columns)
    A.RegisterSuiteBuilder(f,"Table",function()
    local pane = CreateFrame("Frame", nil, f.tablePanel); f.itemPane = pane
    pane:SetPoint("TOPLEFT", 655, -164); pane:SetSize(405, 365)
    local divider = pane:CreateTexture(nil, "BACKGROUND"); divider:SetColorTexture(1, 1, 1, .12); divider:SetPoint("TOPLEFT", -8, 0); divider:SetSize(1, 365)
    pane.icon=A.CreateItemIcon(pane,20);pane.icon:ClearAllPoints();pane.icon:SetPoint("TOPLEFT",0,0)
    pane.title = A.TextRole(label(pane, "Item details", 26, 0, 369, 24),"title");pane.title:SetWordWrap(false)
    pane.itemPrices=A.BuildItemPriceControl(pane,pane.title,155)
    pane.summary = label(pane, "", 0, -24, 395, 54)
    pane.plot = miniChart(pane, 52, -89, 335, 100)
    pane.stats = label(pane, "", 0, -202, 395, 45)
    pane.context = label(pane, "", 0, -251, 395, 83)
    A.TextRole(pane.stats,"muted");A.TextRole(pane.context,"muted")
    pane.history = button(pane, A.ActionText.history, 0, -337, 165, function() if pane.itemPrices.row then A.ShowPriceHistory(pane.itemPrices.row) end end)
    pane.marketToggle=button(pane,"Market details",185,-337,165,function()
        if M.pending then return end
        if f.tab=="Shopping" then
            local row=pane.itemPrices.row
            if not row then return end
            local key=A.Key(row.key)
            if f.shoppingActivityKey==key then f.shoppingActivityKey=nil else f.shoppingActivityKey=key end
        elseif f.tab=="Selling" then f.sellMarketView=not f.sellMarketView
        else f.craftMarketView=not f.craftMarketView end
        A.RefreshSuite()
    end);pane.marketToggle:Hide()
    f.headerButtons={}
    for i, col in ipairs(columns) do
        local index = i
        local heading = CreateFrame("Button", nil, f.tablePanel); f.headerButtons[i]=heading; heading:SetPoint("TOPLEFT", 24 + col[1], -164); heading:SetSize(col[2], 31)
        if index==6 then
            A.HelpTip(heading,function() return f.tab=="Shopping" and "Saved ask" or f.tab=="My Auctions" and "Items ahead" or "Recorded" end,function()
                if f.tab=="Shopping" then
                    return "Starting asks come from scans and can reflect a bid or a whole stack. Unit asks come from detailed checks. Visit the auction house to confirm current buyouts."
                end
                if f.tab=="My Auctions" then
                    return "Estimated competing units at or below your unit price, assuming you posted first at that price. Your own stock is excluded. Hover a row for cheaper and same-price counts. Check undercuts updates the estimate. Counts older than two minutes are dimmed."
                end
                return "Local date and time SWMG recorded the transaction."
            end)
        end
        heading.sortUp, heading.sortDown = A.CreateChevron(heading, 1), A.CreateChevron(heading, -1)
        heading:SetScript("OnClick", function()
            if heading.sortField then A.ToggleTableSort(f.tab, heading.sortField, heading.sortOrder) end
        end)
    end
    end)
    A.RegisterSuiteBuilder(f,"Selling",function()
    local p = f.sellAdvanced
    label(p, "Minimum unit price", 27, -585, 220)
    f.sellFloor = A.CreateCoinInput(p, 27, -607, 0)
    f.saveProfile = button(p, "Save item settings", 265, -607, 150, function()
        local price = f.sellPrice:GetCopper()
        if price and price > 0 and A.SaveSellProfile(f.selected, tonumber(f.sellQty:GetText()), price, f.sellFloor:GetCopper(), f.durationIndex) then M:Status("Price, minimum and duration saved.")
        else M:Status("Select an item and enter a valid quantity, price and minimum.") end
    end)
    end)
    A.RegisterSuiteBuilder(f,"Shopping",function()
    local p = f.panels.Shopping
    f.listCaption:SetWidth(290)
    f.restock = button(p, "Quantity: buy amount", 840, -610, 205, function()
        A.ChoiceMenu(p,f.restock,{{text="Buy amount",value=false},{text="Restock target",value=true}},A.FeatureState().restock==true,function(value)
            A.FeatureState().restock=value;f.restock:SetText(value and "Quantity: restock target" or "Quantity: buy amount")
        end,"ForeverShoppingChoices")
    end)
    A.MarkDropdown(f.restock,true);f.restock.faMenuAlignRight=true
    f.restock:SetText(A.FeatureState().restock and "Quantity: restock target" or "Quantity: buy amount")
    end)
    A.RegisterSuiteBuilder(f,"Deals",function()
    local p = f.panels.Deals
    f.dealMode=button(p,"Vendor bargains",20,-127,180,function()
        A.ChoiceMenu(p,f.dealMode,{{text="Vendor bargains",value="Vendor bargains"},{text="Saved searches",value="Saved searches"},{text="Vendor -> AH",value="Vendor -> AH"}},A.DealMode(),function(value)
            if value=="Vendor -> AH" then A.OpenSuite("VendorFlips");return end
            A.SaveViewChoice("dealMode",value);A.FeatureState().sorts.Deals=nil;M.status=nil;f.selected,f.offset=nil,0;A.RefreshSuite()
        end,"ForeverDealModeMenu")
    end);A.MarkDropdown(f.dealMode)
    f.dealRefresh=button(p, A.ActionText.recalculate, 215, -127, 155, function()
        A.vendorBargainCache,A.vendorBargainJob,A.dealCache,A.dealJob=nil,nil,nil,nil
        M.status=nil;f.selected,f.offset=nil,0;A.RefreshSuite()
    end)
    f.dealListings=button(p, A.ActionText.listings, 385, -127, 175, function()
        local row = f.selected
        if row and row.workflow=="vendorBargain" then A.OpenVendorBargain(row)
        elseif row then A.VisitShopping(); f.buyQty:SetText(tostring(row.quantity)); f.maximum:SetText(string.format("%.4f", row.maximum / 10000)); M:OpenListings(row) end
    end)
    f.savedSearch=button(p, "Choose search", 755, -127, 180, function()
        local names,choices={},{};for name in pairs(A.FeatureState().rules)do names[#names+1]=name end;table.sort(names)
        for _,name in ipairs(names)do choices[#choices+1]={text=name,value=name,reselect=true}end
        A.ChoiceMenu(p,f.savedSearch,choices,f.ruleName:GetText(),function(name)
            if A.LoadSavedSearch(f,name) then A.SaveViewChoice("savedSearch",name)end
        end,"ForeverDealSearchMenu",nil,"No saved searches")
    end)
    A.MarkDropdown(f.savedSearch)
    f.dealSummary=A.TextRole(label(p,"",20,-541,1025,70),"muted")
    f.dealRules=CreateFrame("Frame",nil,p);f.dealRules:SetAllPoints(p);p=f.dealRules
    label(p, "Name", 20, -535, 120); f.ruleName = input(p, "Discounts", 25, -557, 115)
    label(p, "Item name / ID", 155, -535, 195); f.ruleQuery = input(p, "", 160, -557, 180)
    label(p, "% of median", 355, -535, 100); f.rulePercent = input(p, "70", 360, -557, 80)
    label(p, "Max / unit", 455, -535, 120); f.ruleMax = A.CreateGoldCoinInput(p,460,-557,0)
    label(p, "Restock target", 675, -535, 110); f.ruleTarget = input(p, "0", 680, -557, 90)
    button(p, "Save search", 790, -557, 120, function()
        if A.SaveDealRule(f.ruleName:GetText(), f.ruleQuery:GetText(), tonumber(f.rulePercent:GetText()), coins(f.ruleMax), tonumber(f.ruleTarget:GetText())) then M:Status("Saved search updated."); A.RefreshSuite()
        else M:Status("Use a name, a percentage from 1-100 and non-negative price/whole restock target.") end
    end)
    button(p, "Delete search", 925, -557, 120, function() A.FeatureState().rules[f.ruleName:GetText()] = nil; A.dealCache = nil; f.selected = nil; A.RefreshSuite() end)
    label(p, "Max 0 = no ceiling | Target 0 = all matches", 27, -603, 1000, 48)
    end)
    A.RegisterSuiteBuilder(f,"Crafting",function()
    local p = f.panels.Crafting
    f.craftRangeTitle=A.TextRole(label(p,"Level / skill filters",700,-152,345,26),"title");f.craftRangeTitle:Hide()
    f.craftRangeEditor=A.BuildRecipeRangeEditor(p,"Crafting",function()
        f.craftRangeOpen,f.selected,f.offset=false,nil,0;A.RefreshSuite()
    end,function()f.craftRangeOpen=false;A.RefreshSuite()end)
    f.craftImport=button(p, A.ActionText.importProfession, 20, -127, 135, function() A.ImportRecipes(); f.selected = nil; M:Status(A.craftingStatus); A.RefreshSuite() end);f.craftImport:Hide()
    f.craftShowAll=button(p,"Show all recipes",35,-355,170,function()
        if A.CraftNeedsImport(f.craftStats,f.craftPreparing) then A.ShowAllCraftRecipes() else A.ClearCraftResultFilters() end
    end);f.craftShowAll:Hide()
    A.HelpTip(f.craftShowAll,"Recover recipe results","If your recipes are loaded but hidden, clear the recipe search and show All margins. Your profession, recipe access, skill/level limits and saved prices stay selected. No market scan is started. If nothing has been imported, Show all recipes uses the built-in catalogue.")
    f.craftQuery = input(p, A.FeatureState().filters.crafting or "", 20, -127, 335)
    A.SearchHint(f.craftQuery,"Recipe name / ID (Enter)")
    local function filterCrafts() A.FeatureState().filters.crafting = f.craftQuery:GetText(); f.selected, f.offset = nil, 0; A.RefreshSuite() end
    f.craftQuery:SetScript("OnEnterPressed", function(self) self:ClearFocus(); filterCrafts() end)
    f.craftAccess=button(p,"All recipes",365,-127,145,function()
        local filters=A.FeatureState().filters;local choices={}
        for _,mode in ipairs({"All recipes","This character","Known alts"})do
            choices[#choices+1]={text=mode,value=mode,reselect=mode=="All recipes" and (filters.craftProfession~=nil or type(filters.craftRange)=="table" and filters.craftRange.mySkills==true)}
        end
        A.ChoiceMenu(p,f.craftAccess,choices,filters.craftAccess or "All recipes",A.SetCraftRecipeAccess,"ForeverCraftChoices",function()return not A.RecipeDiscovery() and not M:Busy() and not A.Scanner:Busy()end)
    end)
    A.MarkDropdown(f.craftAccess)
    A.HelpTip(f.craftAccess,"Recipe access","All recipes includes professions you do not have. This character shows imported learned recipes; Known alts uses your saved alt books. Learn recipes and Merchant's Favor show unlearned recipes.")
    f.craftMode = button(p, "All margins", 520, -127, 156, function()
        A.ChoiceMenu(p,f.craftMode,{{text="All margins",value=false},{text="Profitable",value=true},{text="Learn recipes",value="learn"},{text="Merchant's Favor",value="favor"}},
            A.FavorRecipeView() and "favor" or A.RecipeDiscovery() and "learn" or A.FeatureState().filters.craftProfitOnly==true,A.SetCraftResultMode,"ForeverCraftChoices")
    end)
    A.MarkDropdown(f.craftMode)
    A.HelpTip(f.craftMode,"Crafting results","All margins includes losses and unknown prices. Profitable applies your minimum profit. Learn recipes shows unlearned recipe items within your selected skill range, with crafting profit and recipe purchase prices. Choose Profitable only in Options to narrow the list. Merchant's Favor shows unlearned Favor recipes with vendor locations and unlock costs.")
    f.craftProfession = button(p, "All professions", 680, -127, 195, function()
        local state=A.FeatureState();local favor=A.FavorRecipeView()
        local vendorFirstAid=not favor and not A.RecipeDiscovery()
        local current=favor and state.filters.craftFavorProfession or not favor and state.filters.craftProfession
        local caption=A.RecipeDiscovery() and not favor and "Choose profession" or "All professions"
        local choices=A.Profession:RecipeProfessionChoices(current,f.craftStats and f.craftStats.professions,vendorFirstAid,caption,favor)
        A.ChoiceMenu(p,f.craftProfession,choices,current,function(value)
            if vendorFirstAid and value=="First Aid" then A.OpenProfessions("First Aid");return end
            if favor then state.filters.craftFavorProfession=value else state.filters.craftProfession=value end
            M.status=nil;f.selected,f.offset=nil,0;A.RefreshSuite()
        end,"ForeverCraftChoices")
    end)
    A.MarkDropdown(f.craftProfession)
    buildCraftMaterials(f,p)
    A.BuildBagCrafting(f,p)
    f.craftShop = button(p, "Save shopping list", 230, -557, 210, function()
        if f.selected then local crafts,why=A.CraftsForItems(f.selected.recipe,tonumber(f.craftCount:GetText()))
            if crafts then A.ShopRecipe(f.selected.recipe,crafts)else M:Status(why)end
        end
    end)
    f.craftCount:SetScript("OnEnterPressed", function(self) self:ClearFocus(); A.RefreshSuite() end)
    A.HelpTip(f.craftCount,"Items to make","Enter the number of finished items you want. The batch uses the minimum output per craft and rounds up to whole crafts. The list uses the cheapest unit price for each material. The batch includes higher price tiers when needed and averages costs, AH fees and profit per craft. Both use your selected pricing mode. Have includes bags and mail. Buying requests the full batch, less any purchases already made for it.")
    f.craftAdvanced=CreateFrame("Frame",nil,p);f.craftAdvanced:SetSize(620,48);f.craftAdvanced:Hide()
    label(f.craftAdvanced, "Minimum profit / craft", 0, 0, 240)
    local g, s, c = A.CopperToCoins(tonumber(A.FeatureState().filters.craftMinimum) or 0)
    f.craftProfitInputs = {}
    for i, coin in ipairs({{"g", g}, {"s", s}, {"c", c}}) do
        local x = 5 + (i - 1) * 79
        f.craftProfitInputs[i] = input(f.craftAdvanced, tostring(coin[2]), x, -22, 53)
        f.craftProfitInputs[i]:SetMaxLetters(i == 1 and 9 or 2)
        A.CoinStyle(label(f.craftAdvanced,coin[1],x+56,-26,20),coin[1])
        A.CoinStyle(f.craftProfitInputs[i],coin[1],"EditBox")
    end
    f.craftApply = button(f.craftAdvanced, "Apply minimum", 260, -22, 155, function()
        local boxes = f.craftProfitInputs
        local value, reason = A.CoinsToCopper(boxes[1]:GetText(), boxes[2]:GetText(), boxes[3]:GetText())
        if not value then M:Status(reason or "Enter valid gold, silver and copper amounts."); return end
        local filters = A.FeatureState().filters
        filters.craftMinimum, filters.craftProfitOnly = value, true
        M.status = nil; f.selected, f.offset = nil, 0; A.RefreshSuite()
    end)
    f.craftPriceCheck = button(p, A.ActionText.checkPrices, 825, -557, 220, function() if f.selected then A.RefreshCraftPrices(f.selected.recipe) end end)
    f.craftPriceAll = button(p, "Refresh list", 20, -127, 135, A.RefreshCurrentList);f.craftPriceAll:Hide()
    A.HelpTip(f.craftPriceAll,"Refresh this list","Refresh outputs and materials for every recipe matching this view, including offscreen rows. Set All margins to include losses. Prices are saved for every page; buying still verifies exact prices. Use Update market at the top for a full market scan.")
    f.craftFind = button(p, "Find craft profits", 650, -64, 155, A.FindCraftProfits);f.craftFind:Hide()
    f.craftSummary = A.TextRole(label(p, "", 20, -611, 880, 42),"muted")
    f.craftOptions=button(p,"Options",885,-127,160,function()
        local busy=M:Busy() or A.Scanner:Busy() or M.pending
        if A.RecipeDiscovery() then
            local entries={
                {text=A.ActionText.importProfession,disabled=busy or A.Profession.importJob~=nil,action=function() A.ImportRecipes();f.selected=nil;M:Status(A.craftingStatus);A.RefreshSuite() end},
                {text=A.ActionText.checkPrices,disabled=busy or not A.ahOpen or not f.selected or f.selected.recipe.service,action=function()if f.selected then A.RefreshCraftPrices(f.selected.recipe)end end},
            }
            if not A.FavorRecipeView() then
                local filters=A.FeatureState().filters
                entries[#entries+1]={text=filters.craftLearnProfitOnly and "Show all margins" or "Profitable only",disabled=busy,action=function()
                    filters.craftLearnProfitOnly=not filters.craftLearnProfitOnly
                    f.selected,f.offset,M.status=nil,0,nil;A.RefreshSuite()
                end}
            end
            A.ToggleActionMenu(p,f.craftOptions,entries,"ForeverCraftOptionsMenu");return
        end
        local entries={
            {text="Recipe settings",disabled=busy or not f.selected,action=A.OpenRecipeSettings},
            {text=A.SelectedRecipeFavorite() and "Remove favorite" or "Favorite recipe",disabled=busy or not f.selected,action=A.ToggleRecipeFavorite},
            {text=A.FeatureState().filters.craftFavoritesOnly and "Show all recipes" or "Only favorites",disabled=busy,action=function()
                local filters=A.FeatureState().filters;filters.craftFavoritesOnly=not filters.craftFavoritesOnly
                f.selected,f.offset=nil,0;A.RefreshSuite()
            end},
            {text="Save shopping list",disabled=busy or not f.selected,action=f.craftShop:GetScript("OnClick")},
            {text=A.ActionText.checkPrices,disabled=busy or not A.ahOpen or not f.selected,action=f.craftPriceCheck:GetScript("OnClick")},
            {text=A.ActionText.importProfession,disabled=busy or A.Profession.importJob~=nil,action=function() A.ImportRecipes();f.selected=nil;M:Status(A.craftingStatus);A.RefreshSuite() end},
            {text="Level / skill",action=A.ToggleCraftingRanges},
            {text=f.craftAdvanced:IsShown() and "Hide minimum profit" or "Minimum profit",action=function() f.craftAdvanced:SetShown(not f.craftAdvanced:IsShown());A.RefreshSuite() end},
            {text="Find craft profits",disabled=busy,action=A.FindCraftProfits},
            {text="Verify candidates",disabled=busy or not A.ahOpen,action=function() A.RefreshCraftPrices() end},
        }
        if f.selected and A.HasCraftMaterialReservation(f.selected.recipe) then
            entries[#entries+1]={text="Release recipe materials",disabled=busy or A.Profession.craftRun~=nil,
                action=function()if f.selected then A.ReleaseCraftMaterials(f.selected.recipe)end end}
        end
        A.ToggleActionMenu(p,f.craftOptions,entries,"ForeverCraftOptionsMenu")
    end)
    A.HelpTip(f.craftOptions,"Crafting options","All recipes opens every profession in the bundled catalogue and clears the profession and personal-skill restrictions. Choose a profession from the dropdown to narrow the list, or This character for learned recipes. Manual level/skill limits, search and profit filters still apply. All margins includes losses and unknown prices. Live candidate checks are optional.")
    f.craftOptions.faMenuAlignRight=true
    end)
    A.RegisterSuiteBuilder(f,"Ledger",function()
    local p = f.panels.Ledger
    f.ledgerQuery = input(p, A.FeatureState().filters.ledger or "", 20, -127, 365)
    A.SearchHint(f.ledgerQuery,"Item or transaction")
    local function filterLedger()
        A.FeatureState().filters.ledger=f.ledgerQuery:GetText()
        f.selected,f.restoreSelection,f.restorePlace,f.offset=nil,nil,nil,0
        A.RefreshSuite()
    end
    f.ledgerQuery:SetScript("OnEnterPressed", function(self) self:ClearFocus(); filterLedger() end)
    button(p, "Filter entries", 395, -127, 140, filterLedger)
    f.ledgerCostLabel=label(p, "Total cost basis", 20, -535, 220); f.ledgerCost = A.CreateGoldCoinInput(p,25,-557,nil)
    f.ledgerSaveCost = button(p, "Set cost basis", 265, -557, 145, function()
        if f.selected and A.SetLedgerCost(f.selected.entry, coins(f.ledgerCost)) then A.RefreshSuite() else M:Status("Select a sale and enter its total acquisition cost.") end
    end)
    f.ledgerSummary = label(p, "", 430, -535, 615, 105)
    end)
    A.RegisterSuiteBuilder(f,"Settings",function() A.BuildSettingsUI(f) end)
end
local function scanOptionsBusy()
    return A.Scanner:Busy() or M:Busy() or M.pending or A.cancelUndercutBatch or A.loadJob
end
local function syncFontSize(f)
    local size = A.Option("fontSize")
    local low, high = unpack(A.OptionBounds.fontSize)
    local editing = f.fontSize:HasFocus() == true
    if not editing and f.fontSize:GetText() ~= tostring(size) then
        f.fontSize:SetText(tostring(size))
    end
    f.fontDown:SetEnabled(size > low or editing)
    f.fontUp:SetEnabled(size < high or editing)
end
local function buildFontSize(f)
    local panel = f.panels.Settings
    local low, high = unpack(A.OptionBounds.fontSize)
    A.TextRole(label(panel, "Font size ("..low.."-"..high..")", 555, -540, 241, 22), "heading")
    local field = input(panel, tostring(A.Option("fontSize")), 597, -565, 96)
    f.fontSize = field
    field:SetNumeric(true)
    field:SetMaxLetters(3)
    local function commit(step)
        local value = tonumber(field:GetText())
        if not value or value ~= math.floor(value) then value = A.Option("fontSize") end
        value = math.max(low, math.min(high, value + (step or 0)))
        if value ~= A.Option("fontSize") then
            A.options.fontSize = value
            A.ApplyFontSize()
        end
        if field:GetText() ~= tostring(value) then field:SetText(tostring(value)) end
        syncFontSize(f)
    end
    local function arrow(x, step)
        local b = button(panel, "", x, -565, 34, function()
            commit(step)
            field:ClearFocus()
        end)
        local icon = A.CreateChevron(b, step)
        icon:SetPoint("CENTER")
        icon:SetScale(1.5)
        b:HookScript("OnDisable", function() icon:SetAlpha(.35) end)
        b:HookScript("OnEnable", function() icon:SetAlpha(1) end)
        return b
    end
    f.fontDown = arrow(555, -1)
    f.fontUp = arrow(701, 1)
    field:SetScript("OnEditFocusGained", function(self)
        self:HighlightText()
        syncFontSize(f)
    end)
    field:SetScript("OnEditFocusLost", function() commit() end)
    field:SetScript("OnEnterPressed", function(self) commit(); self:ClearFocus() end)
    field:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(A.Option("fontSize")))
        self:ClearFocus()
    end)
    A.HelpTip(field, "Font size", "Enter a whole number or use the arrows. Press Escape to cancel. The default size is 13.")
    syncFontSize(f)
end
local function buildFarmTransparency(f)
    local panel = f.panels.Settings
    local title = "Farm window transparency"
    local caption = A.TextRole(label(panel, "", 804, -540, 241, 22), "heading")
    local slider = CreateFrame("Slider", nil, panel)
    A.AnchorTableControl(slider, panel, 804, -568)
    slider:SetSize(241, 18)
    slider:SetOrientation("HORIZONTAL")
    slider:SetMinMaxValues(unpack(A.OptionBounds.farmTransparency))
    slider:SetValueStep(1)
    slider:SetObeyStepOnDrag(true)
    local track = slider:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT"); track:SetPoint("RIGHT"); track:SetHeight(4)
    track:SetColorTexture(.35,.35,.35,1)
    slider:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    local thumb = slider:GetThumbTexture()
    thumb:SetSize(9,16); thumb:SetVertexColor(.83,.78,.66,1)
    local function showValue(value)
        A.UpdateText(caption, title.."  "..value.."%")
    end
    slider:SetValue(A.Option("farmTransparency"))
    showValue(A.Option("farmTransparency"))
    slider:SetScript("OnValueChanged", function(_, value)
        value = math.floor(value + .5)
        showValue(value)
        if A.options.farmTransparency == value then return end
        A.options.farmTransparency = value
        A.GoldSession:ApplyTransparency()
    end)
    f.farmTransparency, f.farmTransparencyLabel = slider, caption
    A.HelpTip(slider, title, "Adjust the background of the /swf tracker and its drop history. 0% is opaque and 100% is transparent.")
end
function A.BuildSettingsUI(f)
    local p = f.panels.Settings
    A.TextRole(label(p, "Preferences", 25, -70, 1000, 28),"title")
    A.TextRole(label(p, "Market scans",25,-105,163,22),"heading")
    A.TextRole(label(p, "Items, pricing and loot",25,-142,490,20),"heading")
    A.TextRole(label(p, "Alerts and appearance",555,-142,490,20),"heading")
    f.optionButtons, f.optionFields = {}, {}
    local mage=A.MageTrades.IsMage()
    local mageAlertPositions=mage and {
        alerts={555,-166,241}, alertSound={804,-166,241},
        saleAlerts={555,-201,241}, glow={555,-236,490},
    }
    local function toggle(key, title, x, y, width)
        if mageAlertPositions and mageAlertPositions[key] then x,y,width=unpack(mageAlertPositions[key]) end
        f.optionButtons[key] = button(p, title, x, y, width or 490, function()
            A.options[key] = not A.Option(key)
            if key == "lootRolls" then A.LootRolls:Configure() end
            if key ~= "tooltips" and key ~= "lootRolls" then A.priceStatsCache = {} end
            A.RefreshSettings()
            if key == "useLearned" or key == "conservative" then A.deValuationDirty = true end
            if key == "glow" then
                if A.MageRequests.current then A.MageRequests:RefreshGlow() end
                A.GoldSession:Refresh(); A.RefreshSuite()
            end
        end)
        f.optionButtons[key].optionTitle = title
    end
    toggle("tooltips", "Item tooltip values", 25, -166, 241)
    toggle("lootRolls", "Dungeon loot", 274, -166, 241)
    toggle("learnDE", "Record disenchant results", 25, -209)
    toggle("useLearned", "Use observed DE yields", 25, -252)
    toggle("conservative", "Cap spikes in DE and item estimates", 25, -295)
    toggle("includeAlts", "Count remembered alt inventory", 25, -338)
    toggle("alerts", "Saved-search deal alerts", 555, -166)
    toggle("saleAlerts", "Auction sale chat alerts", 555, -209)
    toggle("alertSound", "Deal alert sound", 555, -252)
    toggle("glow", "Rainbow accents", 555, -295)
    A.HelpTip(f.optionButtons.tooltips, "Item tooltip values",
        "Show saved auction prices, stack values and disenchant estimates when you hover over items.")
    A.HelpTip(f.optionButtons.lootRolls, "Dungeon loot",
        "Show group choices, rolls and winners in SW Loot. Turning this off closes the tracker. WoW's loot prompts still work.")
    A.HelpTip(f.optionButtons.saleAlerts, "Auction sale chat alerts",
        "Prints a chat message with your local receipt time (HH:MM:SS) when the server confirms a sale while you are online, even away from the auction house. Shows xN when a new sold-auction record confirms the quantity; otherwise shows quantity unavailable. Mail collection does not repeat alerts. Sale amounts and profit come from settled mail.")
    f.saleChatWindow = button(p, "", mage and 804 or 555, mage and -201 or -338, mage and 241 or 490, function()
        local entries,current={},A.ViewChoice("saleChatWindow",0)
        for _,choice in ipairs(A.SaleChatChoices()) do
            local id=choice.value
            entries[#entries+1]={text=choice.text,selected=id==current,action=function()
                A.SaveViewChoice("saleChatWindow",id);A.RefreshSettings()
            end}
        end
        entries[#entries+1]={text="Sale sound: "..(A.Option("saleSound") and "ON" or "OFF"),action=function()
            A.options.saleSound=not A.Option("saleSound")
            f.settingsStatus:SetText(A.options.saleSound and "Auction sale sound enabled." or "Auction sale sound muted.")
        end}
        entries[#entries+1]={text="Send test message",action=function()
            f.settingsStatus:SetText(A.TestSaleChat())
        end}
        A.ToggleActionMenu(p,f.saleChatWindow,entries,"ForeverSaleChatChoices")
    end)
    A.MarkDropdown(f.saleChatWindow, true)
    if mage then
        A.TextRole(label(p,"Mage services",555,-275,241,20),"heading")
        f.mageAutoWater=A.MageRequests:CreateAutoInviteCheck(p,"Water")
        f.mageAutoPortal=A.MageRequests:CreateAutoInviteCheck(p,"Portal")
        A.AnchorTableControl(f.mageAutoWater,p,555,-340)
        A.AnchorTableControl(f.mageAutoPortal,p,804,-340)
        f.mageKeepInvite=button(p,"",804,-271,241,function()
            A.MageRequests:SetKeepInvite(not A.ViewChoice("mageKeepInvite",false));A.RefreshSettings()
        end)
        A.HelpTip(f.mageKeepInvite,"Keep request open","Unanswered requests close after 20 seconds. After an invite, wait for the customer to join. Keep the group controls until you leave, the group disbands, or you dismiss the popup.")
        f.mageRequests=button(p,"",555,-306,180,function()
            A.SaveViewChoice("mageRequests",not A.ViewChoice("mageRequests",true))
            A.MageRequests:Configure();A.RefreshSettings()
        end)
        A.HelpTip(f.mageRequests,"Mage request alerts","Show the sender and message for English portal and conjured refreshment requests in channels, Say, Yell, Guild, and incoming whispers. Unanswered requests expire 20 seconds after the chat message. Saved for this Mage.")
        f.magePortalOrigin=button(p,"",739,-306,184,function()
            A.ChoiceMenu(p,f.magePortalOrigin,A.MageRequests.originChoices,A.ViewChoice("magePortalOrigin","Any city"),function(city)
                A.MageRequests:SetOrigin(city);A.RefreshSettings()
            end,"SWMGMagePortalOriginMenu")
        end)
        A.MarkDropdown(f.magePortalOrigin)
        A.HelpTip(f.magePortalOrigin,"Ports from","Choose the city where customers meet you. Any city accepts all pickups. A named portal destination must be one of your faction's three capitals. Requests without a stated departure show Pickup unconfirmed.")
        f.magePreview=button(p,"Test popup",931,-306,114,function()
            local preview=A.MageRequests:ShowPreview()
            f.settingsStatus:SetText(preview and "Click Invite to preview the group buttons. Drag the popup to save its position."
                or "A live Mage request is open. You can drag it now, or try the preview after responding.")
        end)
    end
    A.HelpTip(f.saleChatWindow, function() return "Sale alerts: " .. select(2, A.SaleChatWindow()) end,
        "Choose an existing chat window for sale alerts. Sale sound toggles the coin sound independently of deal sounds. Send test message verifies chat and the enabled sale sound without waiting for a sale. Saved per character. If that tab is closed, alerts use the default chat window. Other SWMG messages keep their usual destination.")
    f.brokerHistory = button(p,"",192,-103,323,function()
        local enabled=not A.ViewChoice("brokerHistory",false)
        A.SaveViewChoice("brokerHistory",enabled)
        f.settingsStatus:SetText(enabled and A.BrokerHistoryStatus() or "Showing SWMG scan history.")
        A.RefreshSettings()
    end)
    A.HelpTip(f.brokerHistory,"BBB Companion price history",function()
        return "Add up to 14 days of Companion market values to your SWMG price charts.\n"..A.BrokerHistoryStatus()
    end)
    f.scanMode = button(p, A.Scanner:ModeLabel(A.scanMode), 555, -103, 490, function()
        local current=A.scanMode;if current=="summary" then current=nil end
        local entries={}
        local busy=scanOptionsBusy()
        for _,choice in ipairs({{text=A.Scanner:ModeLabel()},{text=A.Scanner:ModeLabel("bulk"),value="bulk"},
            {text=A.Scanner:ModeLabel("detailed"),value="detailed"}})do
            local value=choice.value
            entries[#entries+1]={text=choice.text,selected=current==value,disabled=busy,action=function()
                if scanOptionsBusy() then return end
                A.scanMode=value;A.SaveViewChoice("scanMode",value);A.RefreshSuite()
            end}
        end
        entries[#entries+1]={text="Load complete scan",disabled=busy,action=function()
            if scanOptionsBusy() then return end
            if A.LoadScan() then
                f.settingsStatus:SetText("Last complete saved scan selected. Browse saved prices in Shopping or snapshots in Settings > Scan options > Market history.")
            else
                f.settingsStatus:SetText("No compatible complete scan saved for this character, or a task is busy.")
            end
            A.RefreshSuite()
        end}
        entries[#entries+1]={text="Market history / Scan log",disabled=busy,action=function()
            if not scanOptionsBusy() then A.OpenSuite("History") end
        end}
        A.ToggleActionMenu(p,f.scanMode,entries,"ForeverScanChoices")
    end)
    A.MarkDropdown(f.scanMode)
    A.HelpTip(f.scanMode,"Scan options",function() return A.Scanner:ModeDescription(A.scanMode).."\nApplies to Update market on every page. Changing the mode does not start a scan. Load complete scan restores the last complete saved snapshot locally; it does not query the AH or change pages." end)
    local fields = {{"uiScale", "UI scale (%)", 100,"70-100%. Resize the pop-out window for more space."},
        {"glowSpeed", "Glow speed (%)", 100,"25-300%. Controls the rainbow wave speed on tabs, progress bars, Mage requests, SW Farm and SW Loot."},
        {"glowBrightness", "Glow brightness (%)", 100,"10-100%. Controls rainbow brightness on tabs, progress bars, Mage requests, SW Farm and SW Loot."},
        {"minDESamples", "Minimum DE samples", 1,"5-1000 recorded results before observed yields are used."},
        {"budget", "Buying budget", .0001,"Session limit in gold, silver and copper. 0 means unlimited; reset session spending to start again."}}
    for i, option in ipairs(fields) do
        local x = 25 + (i - 1) * 198
        A.TextRole(label(p, option[2], x, -380, 200, 43),"heading")
        local field = option[1]=="budget" and A.CreateGoldCoinInput(p,x+5,-425,A.Option("budget"))
            or input(p, tostring(A.Option(option[1]) * option[3]), x + 5, -425, 170)
        field.title=option[2];A.HelpTip(field,option[2],option[4])
        field.key, field.factor = option[1], option[3]; f.optionFields[#f.optionFields + 1] = field
    end
    button(p, "Apply settings", 25, -478, 170, function()
        f.fontSize:ClearFocus()
        local values, bounds = {}, A.OptionBounds
        for _, field in ipairs(f.optionFields) do
            local n = tonumber(field:GetText()); n = n and n / field.factor
            if not n or n ~= n or n < bounds[field.key][1] or n > bounds[field.key][2] then f.settingsStatus:SetText("Check "..field.title..". Hover the field for its allowed range."); return end
            values[field.key] = field.key == "budget" and math.floor(n + .5) or field.key == "minDESamples" and math.floor(n) or n
        end
        for key, value in pairs(values) do A.options[key] = value end
        A.RelayoutWindows(); A.priceStatsCache = {}; A.deValuationDirty = true
        f.settingsStatus:SetText("Settings saved. DE data uses the last 90 days; learned yields are estimates, not guarantees.")
    end)
    button(p, "Reset session spending", 215, -478, 220, function() A.budgetSpent = 0; A.RefreshSettings() end)
    f.settingsBudget = label(p, "", 465, -483, 580, 35)
    f.settingsStatus = A.TextRole(label(p, "Hover a field for its allowed range. DE yields are estimates.\nVisit banks and alts to update remembered inventory.", 25, -540, 495, 72),"muted")
    buildFontSize(f)
    buildFarmTransparency(f)
end
function A.RefreshSettings()
    local f = A.suite; if not f or not f.optionButtons then return end
    syncFontSize(f)
    if f.farmTransparency:GetValue() ~= A.Option("farmTransparency") then
        f.farmTransparency:SetValue(A.Option("farmTransparency"))
    end
    for key, btn in pairs(f.optionButtons) do btn:SetText((A.Option(key) and "ON  " or "OFF  ") .. btn.optionTitle) end
    if f.scanMode then
        f.scanMode:SetText(A.Scanner:ModeLabel(A.scanMode));f.scanMode:SetEnabled(not scanOptionsBusy())
    end
    f.brokerHistory:SetText("BBB price history: "..(A.ViewChoice("brokerHistory",false) and "On" or "Off"))
    if f.saleChatWindow then f.saleChatWindow:SetText("Sale alerts: " .. select(2, A.SaleChatWindow())) end
    if f.mageRequests then f.mageRequests:SetText("Mage request alerts: "..(A.ViewChoice("mageRequests",true) and "On" or "Off")) end
    if f.mageKeepInvite then f.mageKeepInvite:SetText("Keep request open: "..(A.ViewChoice("mageKeepInvite",false) and "On" or "Off")) end
    if f.mageAutoWater then
        f.mageAutoWater:SetChecked(A.ViewChoice("mageAutoWater",false))
        f.mageAutoPortal:SetChecked(A.ViewChoice("mageAutoPortal",false))
    end
    if f.magePortalOrigin then f.magePortalOrigin:SetText("Ports from: "..A.ViewChoice("magePortalOrigin","Any city")) end
    f.settingsBudget:SetText("Spent this session: " .. A.MoneyText(A.budgetSpent or 0,"cost") .. " | Budget: " .. (A.Option("budget") == 0 and "Unlimited" or A.MoneyText(A.Option("budget"),"cost")))
end
