local _, A = ...
local M = A.Market
local PAGE = 8
local cancelChoices = {
    {text="Undercut + tied", value="both", run=A.CancelNextTiedUndercut},
    {text="Undercut only", value="undercut", run=A.CancelNextUndercut},
    {text="Tied only", value="tied", run=A.CancelNextTied},
    {text="Selected auction", value="selected", run=A.CancelAuctionNow},
}
local function currentCancelChoice()
    local batch, pending = A.cancelUndercutBatch, M.pending
    local mode = batch and (batch.mode or "undercut") or pending and pending.kind=="cancel" and not pending.cancelBatch and "selected"
        or A.ViewChoice("cancelMode","both")
    for _, choice in ipairs(cancelChoices) do
        if choice.value==mode then return choice end
    end
    return cancelChoices[1]
end
local function canChooseCancelType()
    return not A.cancelUndercutBatch and not M.pending
end
local pageHelp = {
    ["Enchant value"]="Search the bundled enchantments by name or spell ID. Material cost uses the latest saved unit prices for one application, including materials you already own. At the auction house, Refresh list checks the materials for the enchantments matching your search.",
    Sniper="Refresh / Buy authorizes the displayed quantity for up to 30 seconds. Each commodity purchase uses a server quote that proves every unit fits your cap. Sniper may split the order into smaller purchases and checks this item again after each confirmed fill. Leave two verifies two competing units in addition to the purchase. Your own listing can sell before WoW updates it. Commodities fill cheapest first, so reserving units can block higher prices. Refresh list only looks up prices. Individual auctions require one click per lot. Post 1 lists one copy at your posting price.\n\nEstimated resale profit assumes you resell this session’s confirmed buys of the selected item at the going price from the last listing check. It subtracts your purchase cost and the configured AH cut. Your own stock is excluded. Thin offers at least 30% below the price supported by the lower tenth of competing stock are skipped. Refresh list updates the estimate. Reset session clears the Sniper purchase list, spending and resale estimate for this character. Accounting and History keep the original receipts.",
    Home="Your saved market, profession opportunities and recorded profit at a glance. Update market scans the whole AH; the adjacent Refresh list button checks the current filtered items and materials. Opening a page uses saved data.",
    Scan="Search filters the loaded catalogue by name or item ID. Refresh list checks matching items and re-sorts them; Update market scans the entire AH. View listings checks the selected item. Click a column heading to sort.\n\nUnit asks and catalogue starting asks are different: starting asks can be bids. View listings before buying. Scan modes and Load complete scan are in Settings (gear button). Search current saved prices in Shopping; this view also displays snapshots opened from Market history in Settings.",
    Shopping="Search searches your latest market and 90-day price history, including away from the auction house. Missing names load gradually; a link or item ID also works. History rows show an older observation, not current stock. Click an item to see units listed at each price. At the AH these update live. Use the arrow after Status to see sellers and quantities at that price. Hover a seller for details. Away from it you see the last detailed check. Click a price shared by multiple item auctions to choose an exact stack. Back restores your search or saved list, including its scroll position. Select a live listing, enter a quantity and maximum, then Buy now.\n\nSave to list creates or updates an item target. Use list opens or creates a named list. A maximum of 0 uses the ask. Buy now purchases the selected quantity or whole auction without a confirmation popup.",
    Selling="The top row totals your active listings and estimates what you would receive after the configured AH fee. Bid-only auctions use their reported bid. Last listed is the last saved view. A known subtotal means some prices are unverified. Check undercuts on Auctions to verify stack prices.\n\nChoose Sort > Alchemy first for crafted items, ingredients, and recipe items, with other bag items below. Use Sort to group by item type or by your saved selling groups. Items within a group are alphabetical. Matching bag stacks share one row with the total available quantity; different gear variants remain separate. Selecting a bag item fills its available quantity; bag changes update it until you type a manual quantity. Earlier postings do not limit a new selection. Set quantity and unit price in gold, silver and copper. Check price gap checks this item and keeps your entered price. Post now becomes available after the check. Click a row, then Shift-click another to select both and everything between them, including offscreen rows. Alt-click a row to put its item name in the main auction house Buy search box. Press Enter to search. Ctrl-click toggles individual items and Ctrl+Shift-click adds a range. Duration defaults to 2 hours and applies to all selected items. Changing it mid-batch applies to the remaining posts. Check selected prices previews the batch and leaves your manual unit price alone.\n\nClick Check & undercut for a fresh AH lookup of the selected item. SWMG subtracts Undercut / item from the lowest competing buyout. Click Undercut & post within two seconds of the reply to list it. If the check expires or you change the order, click again for a new price. A successful posting selects the next item. Repeat the live check for each posting. The default undercut is 10 copper. Set it to 0 to match. SWMG remembers your setting per character.\n\nPrice floors, protected items and selling-group limits still apply. SWMG warns when the lowest competing price and your proposed price are both at least 30% below the next price. The lowest price must have just one unit or fewer units than all higher prices combined. Choose Back to edit or Post anyway to keep your price. If the server requires an extra posting click, the same button becomes Complete posting.\n\nAdvanced contains price floor, saved settings, and price suggestions. Equipment posts one item at a time.",
    ["My Auctions"]="Use the dropdown left of ETA to switch between faction (AH) and neutral (NH) prices. Sold rows show the buyer when the auction house supplies a character name. Hover or select a sale for details. History shows buyer names from settled mail. Gold on the way estimates this character's sold auctions awaiting mail after your configured AH fee. Total adds the after-fee listing value and gold on the way. Hover over ETA and scroll to see upcoming sales by delivery time. Each 5, 15 and 30 minute estimate includes earlier payouts. Sales without timers appear last and count only toward the overall estimate. Refunded deposits are extra. A known subtotal includes only amounts with verified prices. Last est. uses the last AH snapshot. Refresh list above loads your listings. Check undercuts compares unit prices for the same variant: red Undercut, amber Tied lowest, or green Lowest / No rivals. Select an auction to see your price, the lowest rival and the difference. Unverified prices stay unresolved.\n\nAfter Check undercuts, choose a cancellation type and click Cancel. Undercut + tied is the default. Undercut only matches lower rival prices. Items ahead estimates every competing unit at or below your price, assuming you posted first at that price. Hover a row to see cheaper and same-price counts. Ties with zero estimated units ahead are skipped. Older estimates stay visible; cancellation requires a check from the last two minutes. Batches skip protected and sold listings. Click Cancel next for each remaining auction or Stop to end the batch. To cancel one active listing directly, choose Selected auction and click its row. Each cancellation forfeits the original deposit. Collect returns from your mailbox.",
    Disenchant="Select a result and click Check prices to load its live price here. Buy now purchases that checked auction without a popup. An exact auction stays exact; saved possibilities use the cheapest available auction with the selected quantity. Use View listings to compare offers in Shopping.\n\nRecalculate uses saved prices. Refresh DE gear collects weapon/armor prices in pages and reuses saved materials. Options > Verify candidates runs slower, detailed gear and material searches. Options also contains advanced filters, Use latest scan and Bag workbench. Starting asks may be bids.\n\nMinimum profit accepts gold, silver and copper. Fee and buffer reduce the estimated DE value; the live buyout must still meet your profit, return and cost filters.",
    Materials="A price cap lowers a known material price used in valuation; it cannot fill a missing price. Set 0 to remove a cap. Prices are asking prices, not guaranteed proceeds.",
    SaleHistory="Your settled auction sales, newest first. The seven-day bar chart shows known sale profit by local recorded date, including today. Green shows profit and red shows a loss. Sales with unknown costs are flagged. If the entire week has unknown costs, the chart shows net proceeds after AH fees. It follows the character filter, while the list keeps its selected date range. Use the character and date filters to view up to 90 days of records. Unit sale is the gross price per item; net proceeds subtract the AH fee and exclude returned deposits. Select a sale for its costs and realized profit. Unknown costs stay unknown.\n\nSales are imported when auction mail is read. Confirmed sales use the observed sale day when available. Otherwise they use the day SWMG read the invoice. Only units with recorded costs contribute to profit. New records update automatically; Refresh list reloads local records without an AH query. Market price history and Scan log are under Settings > Scan options > Market history, and charts remain in item details.",
    RecentTrades="Your character's last 50 auction purchases and sales, newest first. Each row is one transaction. Paid / received is the amount spent or the sale proceeds after auction fees, excluding returned deposits. Sales appear when their auction mail is recorded. For reports and filters, open More > Accounting.",
    History="Select an item for its chart. Unit asks and catalogue starting asks are kept separate. The scan log preserves complete, partial and interrupted scans for 90 days. WoW saves to disk on reload or logout.",
    Deals="Vendor bargains compares saved auction asks with the item's vendor sell value. Profit per item = vendor value minus purchase price; there is no AH selling fee. Starting asks may be bids, and stock is total observed supply. View listings filters current buyouts below vendor value; Buy now purchases the selected live offer without a popup. Collect purchases from mail, then sell to a vendor.\n\nThe dropdown also offers Saved searches, which compare asks with observed median prices. Vendor -> AH covers buying from NPCs for auction resale.",
    Crafting="Compare every matching craft using saved market prices. All margins includes losses and unknown prices; scroll the list or use the page arrows. Profitable applies your optional minimum. Options > This character shows your learned recipes; All recipes includes the built-in catalogue and imported alts. Level / skill, search and profession filters still apply.\n\nRefresh list checks outputs and ingredients for recipes matching the current filters, including offscreen rows. Choose All margins to include losses. The adjacent Update market button refreshes the whole AH. Outputs and ingredients refresh together in bulk. For non-commodities, a bulk starting price can be a bid or a stack price. Missing items keep their dated saved prices. The list estimates cost at the lowest unit prices. Check prices on a recipe to see the cost for your requested quantity at the available price levels. Opening a profession or learning a recipe updates your known recipes automatically. Options > Import profession can retry. Live checks are optional.\n\nEstimates include the configured AH fee, but exclude crafter fees, lost deposits and sale-speed assumptions. Tools, skill and cooldown requirements still apply.",
    Ledger="Records purchases, sales, fees and costs. Enter a sale's total cost basis to calculate realized profit. Missing costs stay unknown. Cost basis uses recorded purchases in FIFO order. Profit / Loss and Sales report summarize the recorded outcomes.\n\nUnsold purchases and DE materials do not establish realized profit. Recorded cash includes settled mail and is not a live wallet balance. Chart times reflect when activity was recorded; mail may be imported after the sale. Records expire after 90 days.",
    Workbench="Disenchant from your bags; recognized results are logged automatically. Protect blocks SWMG posting for the exact variant. It does not block the game's disenchant/vendor actions or other addons.\n\nCost uses recorded purchases in FIFO order. Transfers or unrecorded purchases may need reconciliation. Collected materials are estimated values, not realized profit until sold.",
    Settings="Settings control tooltip values, observed DE yields, price safeguards and appearance. Bank and alt inventory are remembered snapshots. Market scan mode and Load complete scan are here; Update market stays on the current page. Profiles, data quality and diagnostics are available below.",
    Profession="Search the current profession page, then select a row to see details and available actions. Money fields accept amounts such as 1g 20s 5c.\n\nOpen professions to refresh learned recipes and cooldowns. Yellow and green skill-up percentages are planning assumptions. Saved market prices are estimates; live checks are explicit.",
}
function A.SuiteHelp(tab)
    if tab=="VendorFlips" then return "Vendor -> AH compares prices from vendors visited by this character with saved AH asks. Visit vendors to add offers or refresh stock and your discounted purchase cost. Recalculate sends no auction queries. Check prices updates just the selected item.\n\nPack size is the quantity included in one vendor purchase; profit includes the configured AH fee and price buffer, before lost deposits. These are asking-price opportunities, not confirmed demand. Soulbound, quest and token purchases are excluded. Vendor stock/access can change. Observations expire after 90 days." end
    return pageHelp[tab] or pageHelp[A.WorkflowParents[tab]] or "Select a row for details and available actions. Prices come from saved data until you request a live check."
end
local function compact(y) return y <= -540 and y + 112 or y end
local function label(parent, text, x, y, width, height)
    local f = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    A.AnchorTableControl(f,parent,x,compact(y)); f:SetSize(width, height or 24)
    f:SetJustifyH("LEFT"); f:SetJustifyV("TOP"); f:SetText(text)
    return A.Style(f, "Font")
end
local function button(parent, text, x, y, width, fn)
    local f = A.CreateActionButton(parent)
    A.AnchorTableControl(f,parent,x,compact(y)); f:SetSize(width, 25); f:SetText(text); f:SetScript("OnClick", fn)
    return f
end
local function input(parent, x, y, width, text)
    local f = A.CreateTextField(parent)
    A.AnchorTableControl(f,parent,x,compact(y)); f:SetSize(width, 25); f:SetAutoFocus(false); f:SetMaxLetters(100)
    f:SetText(text or ""); f:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    f:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return f
end
function A.CreateCoinInput(parent, x, y, value)
    local frame = CreateFrame("Frame", nil, parent)
    A.AnchorTableControl(frame,parent,x,y); frame:SetSize(220, 25)
    frame.fields = {}
    for i, coin in ipairs({{"g", 0, 70}, {"s", 91, 43}, {"c", 155, 43}}) do
        local box = input(frame, coin[2], 0, coin[3], "")
        box:SetMaxLetters(i == 1 and 9 or 2)
        local unit = label(frame, coin[1], coin[2] + coin[3] + 4, -5, 16)
        A.CoinStyle(unit,coin[1]);A.CoinStyle(box,coin[1],"EditBox")
        frame.fields[i] = box
        box:SetScript("OnTextChanged", function() if frame.changed and not frame.settingCoins then frame.changed() end end)
        box:SetScript("OnTabPressed", function() frame.fields[i % 3 + 1]:SetFocus() end)
    end
    function frame:GetCopper()
        local text = {}
        for i, box in ipairs(self.fields) do text[i] = box:GetText() == "" and "0" or box:GetText() end
        return A.CoinsToCopper(text[1], text[2], text[3])
    end
    function frame:Signature()
        return self.fields[1]:GetText() .. "/" .. self.fields[2]:GetText() .. "/" .. self.fields[3]:GetText()
    end
    function frame:SetCopper(amount)
        local values = amount and {A.CopperToCoins(math.max(0, math.floor(amount + .5)))} or {"", "", ""}
        local previous=self:Signature();self.settingCoins=true
        for i, box in ipairs(self.fields) do box:SetText(tostring(values[i])) end
        self.settingCoins=nil
        if self.changed and self:Signature()~=previous then self.changed()end
    end
    frame:SetCopper(value)
    return frame
end
function A.CreateGoldCoinInput(parent,x,y,value)
    local f=A.CreateCoinInput(parent,x,y,value)
    function f:GetText()
        local n=self:GetCopper();return n and string.format("%.4f",n/10000) or ""
    end
    function f:SetText(text)
        local n=tonumber(text)
        if n and n==n and n>=0 and n<1e8 then self:SetCopper(math.floor(n*10000+.5))
        else self:SetCopper(nil);self.fields[1]:SetText(text or "")end
    end
    return f
end
local function copper(field)
    if field.fields and field.GetCopper then return field:GetCopper()end
    local gold = tonumber(field:GetText())
    if not gold or gold ~= gold or gold < 0 or gold > 1e8 then return nil end
    return math.floor(gold * 10000 + .5)
end
local function money(v) return v and A.Money(v) or "--" end
local priceRoles = {Shopping="cost", Deals="cost", Crafting="cost", Ledger="profit", VendorFlips="cost", Workbench="cost"}
local extraRoles = {Materials="cost", Shopping="cost", ["My Auctions"]="value", Crafting="profit", Ledger="profit", VendorFlips="profit", Workbench="profit", Performance="profit", History="value", SaleHistory="value"}
local function gold(v) return v and string.format("%.4f", v / 10000) or "" end
local function age(stamp)
    if not stamp then return "Not checked" end
    local minutes = math.floor(math.max(0, time() - stamp) / 60)
    return minutes < 60 and (minutes .. "m ago") or (math.floor(minutes / 60) .. "h ago")
end
local function savedListingDetails(result)
    if not result.seen then return A.ahOpen and "Use Refresh list to check current listings for this item."
        or "Detailed prices are recorded when you check this item at the auction house." end
    if result.sourceCharacter then
        local units = result.buyableOnly and "Recorded quantities exclude that character's listings." or "Recorded quantities include all sellers."
        return "Checked by "..result.sourceCharacter.." "..age(result.seen)..". "..units
    end
    local units = result.buyableOnly and "Quantities exclude your own listings." or "Quantities include your own listings."
    return "Saved listing check: "..age(result.seen)..". "..units
end
local sellingSorts = {
    {text="Item type", value="itemType"}, {text="Alchemy first", value="alchemy", reverse="Recipes first"},
    {text="Selling group", value="postingGroup"},
    {text="Name A-Z", value="name", reverse="Name Z-A"},
    {text="Largest quantity", value="quantity", descending=true, reverse="Smallest quantity"},
    {text="Highest unit price", value="price", descending=true, reverse="Lowest unit price"},
    {text="Bag order", value="bag", reverse="Reverse bag order"},
}
local function currentSellingSort()
    local order = A.FeatureState().sorts.Selling
    if not order then return "bag", "Bag order" end
    for _, choice in ipairs(sellingSorts) do
        if order.field == choice.value then
            if (order.descending or false) == (choice.descending or false) then return choice.value, choice.text end
            return nil, choice.reverse or (choice.text .. " Z-A")
        end
    end
    local other = {seen="Price age", priceSource="Price source", commodity="Sale format"}
    return nil, other[order.field] or "Column"
end
local function selectRow(row,openListings)
    if M:Busy() or M.pending or A.Scanner:Busy() then return end
    local f = A.suite
    if f.tab=="Crafting" and A.craftMaterialOrder and A.craftMaterialOrder.auto
        and not A.CraftMaterialMatches(A.craftMaterialOrder,row.recipe,tonumber(f.craftMakeCount:GetText())) then
        A.StopCraftMaterialOrder()
    end
    if A.CloseRecipeSettings then A.CloseRecipeSettings()end
    if f.tab=="Selling" and f.selected~=row then A.SaveSellSelectionDraft() end
    if f.tab=="Shopping" and M.result and f.selected~=row then
        M.result.shoppingOrder,M.result.shoppingMessage=nil,nil
        if openListings and row.gearIndex then
            f.buyQty:SetText("1")
        elseif M.view=="offers" and not row.commodity and not row.listedQuantity and row.auctionID and row.quantity>1 then
            f.buyQty:SetText(tostring(row.quantity))
        end
    end
    f.selected = row
    f.inlineStatus=nil
    f.craftRangeOpen=nil
    if f.tab == "Selling" then
        M.sellResult, f.undercutCheck = nil, nil
        if A.ApplySellProfile then A.ApplySellProfile(row);A.ApplySellSelection(row)
        else f.sellQty:SetText(tostring(row.quantity)); f.sellPrice:SetCopper(nil) end
    elseif f.tab == "Shopping" and openListings and M.view=="offers" and row.price then
        -- A whole-stack buyout can average a fraction of a copper per item.
        -- Use the lowest whole-copper cap that covers the selected listing.
        f.maximum:SetCopper(math.ceil(row.price))
    elseif f.tab == "Shopping" and row.maximum then
        f.buyQty:SetText(tostring(row.quantity)); f.maximum:SetText(gold(row.maximum))
    elseif f.tab == "Materials" then
        f.capID:SetText(tostring(row.key.itemID)); f.capGold:SetText(gold(row.cap or 0))
    elseif f.tab == "Ledger" and f.ledgerCost then
        f.ledgerCost:SetText(row.entry and row.entry.cost and gold(row.entry.cost) or "")
    end
    if openListings and f.tab=="Shopping" and not InCombatLockdown() then
        if M.view=="savedCatalogue" then
            local depth=not A.ahOpen and M:ShoppingDepth(row.key)
            local levels=depth and (depth.levels[1] or depth.ownLevels and depth.ownLevels[1])
            if row.noneListed or not A.ahOpen and not levels then A.ShowPriceHistory(row);return end
        end
        if M.view~="offers" then M:OpenListings(row);return end
        if row.stacks and M.result and not M.result.savedOnly then
            M.result.stackPrice,M.result.levelOffset=row.price,f.offset
            f.selected,f.offset=nil,0;A.RefreshSuite();return
        end
    end
    A.RefreshSuite()
    if A.RefreshItemPane then A.RefreshItemPane(row) end
end
A.SelectItemRow = selectRow
local function selectTab(tab)
    if tab=="SellQueue" then tab="Selling" elseif tab=="Repost" then tab="My Auctions" end
    A.CloseActionMenu()
    if tab=="Professions" then A.OpenProfessions();return end
    local f = A.suite
    -- A tab switch cannot silently abandon a sent transaction.
    if M.pending and f.tab~=tab and M.pending.sniperOrder then
        if M.pending.state~="waiting" then M:Stop("Unsubmitted purchase stopped.") end
    end
    if M.pending then
        M:Status(M.pending.state=="waiting" and "Waiting for the server result before changing tabs."
            or M.pending.state=="quote" and "Waiting for a price quote. Use Stop to cancel before changing tabs."
            or "Complete the pending action or use Stop before changing tabs.");return
    end
    f.undercutCheck=nil
    A.PrepareSuiteMemory()
    if tab~="Shopping" and M.result then M.result.shoppingOrder=nil end
    if A.cancelUndercutBatch then M:Stop("Cancellation batch stopped after changing tabs.") end
    if f.tab=="Crafting" and A.craftMaterialOrder and A.craftMaterialOrder.auto then M:Stop("Recipe material order paused.") end
    if A.CloseRecipeSettings then A.CloseRecipeSettings()end
    if A.HideItemHistory then A.HideItemHistory(true) end
    if tab~="Shopping" and M.savedBrowse then M.savedBrowse=nil;M.savedBrowseRevision=nil end
    if tab=="Shopping" and not A.shoppingVisit then M.shoppingOrigin=nil end
    if f.tab~=tab then A.RememberSuitePlace();f.tab=tab;A.RestoreSuitePlace(tab)end
    f.inlineStatus=nil
    f.craftRangeOpen=nil
    A.EnsureSuitePage(tab)
    A.RestoreViewChoices(f,tab)
    A.SyncAccountingView(tab)
    for name, panel in pairs(f.panels) do panel:SetShown(name == tab) end
    if A.window then A.window:SetShown(tab == "Disenchant") end
    if tab == "Disenchant" then
        A.enchantingPage="Disenchant";A.deValuationDirty=nil;A.UseLatestDEScan()
        A.restoreDEPlace=f.pendingDEPlace;f.pendingDEPlace=nil
    elseif tab == "Scan" then A.UseLatestMarketScan() end
    if tab == "Quality" then A.SyncQualityUI() end
    f.tablePanel:SetShown(tab ~= "Disenchant" and tab ~= "Settings" and tab ~= "Diagnostics" and tab ~= "ProfitLoss" and tab ~= "GoldOverview" and tab ~= "Profession")
    if tab == "Selling" and A.ahOpen and not M:Busy() and not A.Scanner:Busy() then M:ReadBags() end
    if tab == "History" then f.historyRows,f.historyPreparing = M:HistoryRows() end
    if (tab == "Crafting" or tab=="VendorFlips") and not M:Busy() and not A.Scanner:Busy() then M.status = nil end
    if tab == "Shopping" and (not M.view or not A.ahOpen and (M.view=="offers" and not (M.result and M.result.savedOnly and M.result.rows==M.rows) or M.view=="catalogue")
        or M.view=="savedCatalogue" and (M.savedBrowseSource~=A.LatestMarketRecord() or M.savedBrowseRevision~=A.historyRevision))
        and not M:Busy() and not A.Scanner:Busy() then M:BrowseSaved(A.FeatureState().filters.shopping) end
    A.RefreshSuite()
end
A.SelectSuiteTab = selectTab
function A.OpenSuite(tab)
    if tab=="Professions" then A.OpenProfessions();return end
    -- Opening the launcher starts on Home. Refocusing an open window or
    -- returning to an outstanding trade keeps its current controls available.
    local refocus = not tab and (A.FrameVisible(A.suite) or M.pending)
    if not A.ActivateSuite() then return end
    if refocus and A.suite.tab then A.RefreshSuite(); return end
    selectTab(tab or "Home")
end
function A.ShowReview(text)
    -- Compatibility entry point: transaction feedback stays on the page.
    A.CloseActionMenu();A.HideReview();M:Status(text)
end
function A.ReviewNotice(text)
    M:Status(text)
end
function A.ShowPriceGapWarning(post)
    local f = A.suite
    if not f or not A.FrameVisible(f) then
        M:ClearTrade()
        M:Status("Large gap between competing prices. Open Selling to review this post.")
        return
    end
    A.CloseActionMenu()
    local review = f.review
    review.post = post
    review.item:SetText(post.quantity .. " x " .. A.ItemLabel(post.row))
    review.price:SetText(A.MoneyText(post.price))
    local low, following = post.reviewedDepth.levels[1], post.reviewedDepth.levels[2]
    review.lowest:SetText(A.MoneyText(low.price))
    review.nextPrice:SetText(A.MoneyText(following.price))
    review.gap:SetText(string.format("%d at the lowest price, %d at the next. The lowest is %.0f%% cheaper.",
        low.quantity, following.quantity, 100 * (1 - low.price / following.price)))
    -- A popped-out suite can be raised or reparented between warnings.
    local level = math.max(200, f:GetFrameLevel() + 100)
    f.reviewShade:SetFrameLevel(level)
    review:SetFrameLevel(level + 1)
    review.confirm:SetFrameLevel(level + 2)
    review.cancel:SetFrameLevel(level + 2)
    f.reviewShade:Show()
    review:Show()
end
function A.HideReview()
    if A.suite then A.suite.review.post=nil;A.suite.review:Hide();A.suite.reviewShade:Hide() end
end
function A.ShowCraftPurchaseState(p,failure)
    local plan=p.craftOrder and p.craftOrder.plan
    if not plan then return end
    local entry=p.craftOrder.entry
    local label=entry and (tostring(p.quantity or p.row and p.row.quantity or entry.need).." x "..A.ItemLabel(entry)) or "materials"
    plan.status=failure or (p.state=="quote" and "Requesting a live quote for "..label.."."
        or "Buying "..label..". Waiting for server confirmation...")
    M:Status(plan.status)
end
function A.SetSellPrice(price)
    if A.suite then
        local row = A.suite.selected
        if row and A.SellProfile then price = math.max(price or 0, A.SellProfile(row.key).floor or 0) end
        A.suite.sellPrice:SetCopper(price)
    end
end
function A.RefreshSellingDraft()
    local f = A.suite
    if not f or not f.sellNote then return end
    if f.tab=="Selling" then
        A.UpdateText(f.listedValue,A.ListedAuctionsText())
        if not M.pending then A.SyncSellQuantity(f.selected) end
    end
    local price = A.UndercutPrice(f.selected)
    local continuation=M.pending and M.pending.kind=="post" and M.pending.state=="serverReview"
    local needsDepth = f.tab=="Selling" and f.selected and not A.FreshSellingDepth(f.selected)
    f.post:SetText(continuation and "Complete posting" or needsDepth and "Check price gap" or "Post now")
    local offer=price and f.undercutCheck.result
    f.undercutPost:SetText(continuation and "Complete posting" or offer and offer.matchOwn and "Match & post"
        or price and "Undercut & post" or "Check & undercut")
    f.checkSellPrices:SetText(#A.SellSelection().entries>0 and "Check selected prices" or A.ActionText.checkPrices)
    -- The manual draft can still be yesterday's price. While an undercut is
    -- ready, the preview and its fee must describe that exact posting.
    local unit, quantity = price or f.sellPrice:GetCopper(), tonumber(f.sellQty:GetText())
    local text = "Click to sell. Shift-click for a range, Ctrl-click to toggle, or Alt-click to search the AH."
    if f.selected then
        text = "Set a unit price or check this item's competing listings."
        if unit and unit > 0 and quantity and quantity >= 1 and quantity <= 100000 and quantity == math.floor(quantity) then
            text = "Total: " .. A.MoneyText(unit * quantity) .. "  |  After fee if sold: "
                .. A.MoneyText(A.NetProceeds(unit*quantity,A.db.settings.cut))
        end
        if price then
            local label=offer.unknownSplit and "Owners unclear: " or offer.matchOwn and "Only yours: "
                or offer.tiedLowest and "Tied lowest: " or "Lowest rival: "
            text = label .. A.MoneyText(offer.minimum) .. (offer.matchOwn and "  |  Match: " or "  |  Undercut: ")
                .. A.MoneyText(price) .. "\n" .. text
        elseif f.undercutCheck and M:Busy() then text = text .. "\nChecking live listings..."
        elseif M.sellResult and M.sellResult.matchOwn and A.Key(M.sellResult.key)==A.Key(f.selected.key) then
            text = text .. "\nYour listing is lowest at " .. A.MoneyText(M.sellResult.minimum) .. " each."
        elseif M.sellResult and M.sellResult.competitor and A.Key(M.sellResult.key)==A.Key(f.selected.key) then
            text = text .. "\nLast competitor price: " .. A.MoneyText(M.sellResult.competitor) .. " each."
        else text = text .. "\nCheck & undercut gets a live price." end
    end
    if continuation then text="The server needs another click. Complete posting uses the same quantity and price." end
    local count=#A.SellSelection().entries
    if count>0 then text=tostring(count).." selected\n"..text end
    f.sellNote:SetText(text)
end
local undercutRoles={Undercut="negative",["Tied lowest"]="warning",Lowest="positive",["No rivals"]="positive",
    ["Query failed"]="warning",["Auction changed"]="warning",["Price unclear"]="warning",Checking="value"}
function A.UndercutText(row)
    if row.sold and row.buyer then return A.ValueText("Sold to "..row.buyer,"positive",true) end
    local status=row.check or "Not checked"
    return A.ValueText(status,undercutRoles[status] or "muted",true)
end
function A.ItemsAheadText(row)
    local count=M:ItemsAhead(row)
    if count==nil then
        local state=row.check
        local label=(state=="Checking" or state=="Waiting") and "Checking" or
            (state=="Query failed" or state=="Auction changed") and "Recheck" or state=="Bid only" and "--" or "Check first"
        return A.ValueText(label,"muted",true)
    end
    local role=time()-row.checked>120 and "muted" or count==0 and "positive" or "warning"
    return A.ValueText("~"..count,role,true)
end
function A.UndercutDetails(row)
    if row.sold then return "Sold\nBuyer: "..(row.buyer or "Unavailable").."\nQuantity: "..tostring(row.quantity or "--") end
    local text=A.UndercutText(row)
    if row.price and row.competitor and (row.check=="Undercut" or row.check=="Lowest") then
        local delta=math.abs(row.price-row.competitor)
        local difference=delta<1 and A.ColorMoney(string.format("%.2fc",delta)) or A.Money(delta)
        text=A.ValueText(row.check=="Undercut" and ("Undercut by "..difference.." / item") or ("Lowest by "..difference.." / item"),undercutRoles[row.check],true)
    elseif row.check=="Tied lowest" then text=A.WarningText("Tied lowest - another seller matches your price")
    elseif row.check=="No rivals" then text=A.ValueText("No competing buyouts found","positive",true)
    elseif row.check=="Price unclear" then text=A.WarningText("Unit price unverified. Items ahead uses an estimated price tier.")
    elseif row.check=="Query failed" then text=A.WarningText("Check failed - try Check undercuts again") end
    return text.."\nYou / item: "..A.MoneyText(row.price).." | Rival: "..A.MoneyText(row.competitor)
        .."\nItems ahead: "..A.ItemsAheadText(row).." | Checked: "..age(row.checked)
end
function A.ShoppingOfferStale(row)
    return row and (row.savedTier or row.serial~=M.serial or not row.seen or time()-row.seen<0 or time()-row.seen>60)
end
function A.AfterTrade(kind, trade)
    if trade and (kind=="item" or kind=="commodity") then A.UpdatePurchaseLists(trade) end
    if trade and trade.craftOrder then A.CraftMaterialTradeCompleted(trade);if A.suite then A.RefreshSuite() end;return end
    if kind=="post" and trade then
        M:UpdatePostedBags(trade)
        if trade.sellSelection then A.FinishSelectedPost(trade) end
        if trade.source=="Sniper" then A.SniperPostCompleted(trade) end
    end
    if A.suite then A.RefreshSuite() end
end
-- Register lightweight page factories; controls are created once on first use.
function A.RegisterSuiteBuilder(f, page, build)
    f.pageBuilders = f.pageBuilders or {}
    local builders = f.pageBuilders[page] or {}; f.pageBuilders[page] = builders
    builders[#builders + 1] = build
end
local customPages = {Home=true,Sniper=true,["Enchant value"]=true,Disenchant=true,Settings=true,Diagnostics=true,ProfitLoss=true,GoldOverview=true,Profession=true,
    Profiles=true,Quality=true,Accounts=true,AccountExport=true,AccountTransfers=true}
function A.IsSuiteTablePage(page) return page~=nil and not customPages[page] end
function A.EnsureSuitePage(page)
    local f=A.suite; if not f then return end
    f.builtPages=f.builtPages or {}
    if f.builtPages[page] then return end
    if page~="Table" and not customPages[page] then A.EnsureSuitePage("Table") end
    for _,build in ipairs(f.pageBuilders[page] or {}) do build() end
    f.builtPages[page]=true
end
local tableFooters={RecentTrades=614,SaleHistory=614,History=614,VendorFlips=614,Scan=580,Materials=495,Deals=495,
    Workbench=495,Performance=495,["My Auctions"]=576}
function A.SuiteTableFooter(f)
    local extra=A.IsSuiteTablePage(f.tab) and A.CanvasExtraHeight(f) or 0
    if f.tab=="Crafting" then
        -- Discovery views have their own bottom controls. Reserve that space
        -- before choosing the row count, including before controls are created.
        if A.RecipeDiscovery() then return 660+extra-(A.FavorRecipeView() and 116 or 151) end
        -- Ordinary crafting only needs extra room for an open profit editor.
        return 660+extra-(f.craftAdvanced and f.craftAdvanced:IsShown() and 151 or 81)
    end
    local footer=tableFooters[f.tab]
    if f.tab=="Selling" then footer=f.sellAdvancedOpen and 495 or 614 end
    return (footer or 436)+extra
end
local function sellerToggle(f,row,visible,expanded)
    local toggle=row.sellerToggle
    if not visible then
        if toggle then toggle:Hide() end
        return
    end
    if not toggle then
        toggle=A.CreateActionButton(row)
        row.sellerToggle=toggle
        toggle:SetSize(20,20);toggle:SetPoint("RIGHT",row,"RIGHT",-5,0)
        toggle.down=A.CreateChevron(toggle,-1);toggle.down:SetPoint("CENTER")
        toggle.up=A.CreateChevron(toggle,1);toggle.up:SetPoint("CENTER")
        toggle:SetScript("OnClick",function()
            GameTooltip:Hide()
            A.ToggleShoppingSellers(f,row.data)
        end)
        A.HelpTip(toggle,function()return toggle.up:IsShown() and "Hide sellers" or "Show sellers" end,
            "See quantities at this price. Click the price row to buy.")
    end
    toggle.up:SetShown(expanded);toggle.down:SetShown(not expanded)
    toggle:Show()
end

local function sellerTooltip(row,detail)
    GameTooltip:SetOwner(row,"ANCHOR_RIGHT");GameTooltip:ClearLines()
    GameTooltip:AddLine(detail.name,.56,.87,.83,true)
    GameTooltip:AddLine(detail.quantity.." at "..A.UnitAskText(detail.price).." each",1,1,1,true)
    if detail.shared then
        GameTooltip:AddLine("WoW reports a combined quantity for these sellers. Individual amounts are unavailable.",1,.83,.52,true)
    elseif detail.name=="Seller unavailable" then
        GameTooltip:AddLine("WoW did not provide the seller name for these units.",1,.83,.52,true)
    end
    if #detail.parts>1 then
        local n=math.min(20,#detail.parts)
        GameTooltip:AddLine("Reported quantities  "..table.concat(detail.parts," + ",1,n)
            ..(n<#detail.parts and ("  (+"..(#detail.parts-n).." more)") or ""),.82,.85,.88,true)
    end
    GameTooltip:Show()
end

local function showSeller(row,detail,columns)
    A.SelectReadableRow(row,false)
    local cells=row.cells
    local color=detail.name=="You" and "|cffffd67c" or "|cff8cdad1"
    A.UpdateText(cells[1],color..detail.name.."|r")
    A.UpdateText(cells[2],detail.quantity)
    A.UpdateText(cells[3],A.UnitAskText(detail.price))
    A.UpdateText(cells[4],A.MoneyText(detail.quantity*detail.price))
    A.UpdateText(cells[5],detail.shared and "Shared" or detail.name=="Seller unavailable" and "Unknown"
        or #detail.parts>1 and (#detail.parts.." listings") or "Seller")
    A.FitItemName(cells[1],cells[2],columns[1][2]-26)
    row:Show()
end

function A.SuiteTableInset(f)
    if f.tab=="RecentTrades" then return -92 end
    return f.tab=="SaleHistory" and 124 or 0
end
local function showSavedAsk()
    return M.view=="savedCatalogue" and not A.ahOpen and M.rows and #M.rows>0
end
function A.SuitePageSize(f,columns)
    if not A.IsSuiteTablePage(f.tab) then return PAGE,28 end
    columns=columns or f.tableColumns or f.columns
    local space=A.SuiteTableFooter(f)-(columns==f.gearColumns and 207 or 209)-A.SuiteTableInset(f)
    return A.ItemListSize(28,space)
end
function A.LayoutSuiteTable(f)
    local inset=A.SuiteTableInset(f)
    local trades=f.tab=="RecentTrades"
    local columns=trades and f.tradeColumns or f.tab=="My Auctions" and f.auctionColumns
        or f.tab=="Shopping" and M.view=="offers" and M.result and M.result.priceGroups and M.result.priceGroups.gear and f.gearColumns
        or f.tab=="Shopping" and M.view=="offers" and f.offerColumns
        or f.tab=="Shopping" and showSavedAsk() and f.offlineColumns
        or f.tab=="History" and f.historyColumns
        or (f.tab=="Performance" or f.tab=="Workbench") and f.performanceColumns
        or f.tab=="SaleHistory" and f.saleColumns or f.columns
    local count,step=A.SuitePageSize(f,columns)
    f:EnsureRows(count);f.visibleRows=count
    if f.tableStep~=step or f.tableTopInset~=inset or f.tableTopRowCount~=#f.rows or f.tableColumns~=columns then
        f.tableStep=step
        f.tableTopInset,f.tableTopRowCount,f.tableColumns=inset,#f.rows,columns
        local width=trades and 1040 or 620
        f.tableHeader:SetWidth(width)
        f.tableHeader:ClearAllPoints();f.tableHeader:SetPoint("TOPLEFT",20,-164-inset)
        for i,col in ipairs(columns)do
            local shown=i<=5 or trades or f.tab=="My Auctions" or f.tab=="SaleHistory" or columns==f.offlineColumns
            f.headers[i]:ClearAllPoints();f.headers[i]:SetPoint("TOPLEFT",24+col[1],-173-inset)
            f.headers[i]:SetShown(shown)
            local heading=f.headerButtons and f.headerButtons[i]
            if heading then
                heading:ClearAllPoints();heading:SetPoint("TOPLEFT",24+col[1],-164-inset)
                heading:SetWidth(col[2]);heading:SetShown(shown)
            end
            for _,row in ipairs(f.rows)do
                local cellInset=i==1 and 26 or 0
                row.cells[i]:ClearAllPoints();row.cells[i]:SetPoint("TOPLEFT",4+col[1]+cellInset,-1)
                row.cells[i]:SetSize(col[2]-cellInset,step-2);row.cells[i]:SetShown(shown)
            end
        end
        for i,row in ipairs(f.rows)do
            row:SetSize(width,step);row:ClearAllPoints();row:SetPoint("TOPLEFT",20,-199-inset-(i-1)*step)
        end
        f.empty:ClearAllPoints();f.empty:SetPoint("TOPLEFT",35,-248-inset)
    end
    local extra=A.IsSuiteTablePage(f.tab) and A.CanvasExtraHeight(f) or 0
    local footer=A.SuiteTableFooter(f)
    if f.tableLayoutExtra~=extra or f.tableFooterY~=footer then
        f.tableLayoutExtra,f.tableFooterY=extra,footer
        for _,control in ipairs(f.tableFooterControls or {})do
            control.widget:ClearAllPoints()
            control.widget:SetPoint("TOPLEFT",control.x,control.y-extra)
        end
        for _,cell in ipairs({{f.previousPage,20,0},{f.nextPage,62,0},{f.count,115,-7},{f.detail,24,-39}})do
            cell[1]:ClearAllPoints();cell[1]:SetPoint("TOPLEFT",cell[2],cell[3]-footer)
        end
    end
    if f.craftSummary and f.craftLayoutExtra~=extra then
        f.craftLayoutExtra=extra
        f.craftSummary:ClearAllPoints();f.craftSummary:SetPoint("TOPLEFT",20,-611-extra)
        f.craftAdvanced:ClearAllPoints();f.craftAdvanced:SetPoint("TOPLEFT",f.panels.Crafting,"TOPLEFT",20,-543-extra)
    end
    return count
end
function A.BuildSuite()
    if A.suite then return end
    local f = CreateFrame("Frame", "ForeverAuctionWindow", A.suiteHost or UIParent)
    A.suite = f
    f:SetSize(1080, 660); f.faCanvasHeight=660; f:EnableMouse(true)
    f.tabs, f.panels = {}, {}
    local tabX = 18
    local sections = {
        {"Home", 50}, {"Shopping", 78}, {"Selling", 66}, {"My Auctions", 74},
        {"Crafting", 100}, {"RecentTrades", 62},
        {"Disenchant", 92}, {"Materials", 78}, {"History", 66}, {"Deals", 55},
        {"Ledger", 58}, {"Sniper", 64}, {"Enchant value", 76}, {"Settings", 76},
    }
    f.secondaryTabs={Deals=true,Ledger=true,Sniper=true,["Enchant value"]=true}
    f.nestedTabs={Disenchant=true,Materials=true,Settings=true,History=true}
    for _, section in ipairs(sections) do
        local name, width = section[1], section[2]
        local tabName = name
        -- Keep the existing internal key for saved routes and craft callbacks.
        -- Its top-level button now opens the complete professions workspace.
        local title=name=="Crafting" and "Professions" or name=="My Auctions" and "Auctions" or name=="RecentTrades" and "History" or name
        f.tabs[name] = A.CreateSectionTab(f, title, tabX, function()
            if tabName=="Crafting" then A.OpenProfessions() else selectTab(tabName) end
        end, width)
        if f.secondaryTabs[name] or f.nestedTabs[name] then f.tabs[name]:Hide() else f.tabs[name]:Show();tabX = tabX + width end
        f.panels[name] = CreateFrame("Frame", nil, f)
        if name~="Crafting" and A.IsSuiteTablePage(name) then f.panels[name].faTableOwner=f end
        if name=="My Auctions" or name=="Scan" then f.panels[name].faFooterShift=57 end
        f.panels[name]:SetAllPoints(f)
        f.panels[name]:Hide()
    end
    f.moreTabs = A.CreateSectionTab(f,"More",tabX,function()
        local active=A.WorkflowParents[f.tab] or f.tab
        local items={
            {text="Deals",selected=active=="Deals",action=function() selectTab(A.LastDealsPage()) end},
            {text="Enchant value",selected=active=="Enchant value",action=function() selectTab("Enchant value") end},
            {text="Accounting",selected=active=="Ledger",action=function() selectTab(A.LastAccountingPage()) end},
            {text="Sniper",selected=active=="Sniper",action=function() selectTab("Sniper") end},
        }
        A.ToggleActionMenu(f,f.moreTabs,items,"ForeverAuctionMoreMenu")
    end,76)
    f.moreTabs:Show()
    for name in pairs(A.WorkflowParents) do
        f.panels[name] = CreateFrame("Frame", nil, f)
        if name~="Crafting" and A.IsSuiteTablePage(name) then f.panels[name].faTableOwner=f end
        if name=="My Auctions" or name=="Scan" then f.panels[name].faFooterShift=57 end
        f.panels[name]:SetAllPoints(f); f.panels[name]:Hide()
    end
    f.stop = button(f, "Stop", 580, -14, 60, function()
        if M.pending and M.pending.state == "waiting" and not A.cancelUndercutBatch and not M.pending.shoppingOrder and not M.pending.sniperOrder then M:Status("A request was already sent. Wait for the server result."); return end
        M:Stop("Stopped by you"); A.Scanner:Stop("Stopped by you")
    end)
    f.help = button(f, "?", 614, -14, 28, function() end)
    A.HelpTip(f.help,function()
        local section=A.WorkflowParents[f.tab] or f.tab or "Auction house"
        return (section=="Crafting" and "Professions" or section=="RecentTrades" and "History" or section).." help"
    end,function()
        local help=A.SuiteHelp(f.tab)
        if f.tab=="RecentTrades" then return help end
        return help.."\n\nUse the top tabs to change sections. Click an item for details, or a column heading to sort."
    end)
    f.floatToggle = button(f, "Pop out", 722, -14, 76, function() A.SetSuiteDetached(not A.suiteDetached) end)
    f.settingsButton=button(f,"",650,-14,28,function() selectTab("Settings") end)
    f.settingsButton.icon=f.settingsButton:CreateTexture(nil,"OVERLAY")
    f.settingsButton.icon:SetTexture("Interface\\Buttons\\UI-OptionsButton")
    -- Remove the native gold tint so the gear follows the suite's muted palette.
    f.settingsButton.icon:SetDesaturated(true)
    f.settingsButton.icon:SetPoint("CENTER");f.settingsButton.icon:SetSize(16,16)
    A.HelpTip(f.settingsButton,"Settings","Open addon preferences, sale alerts and market scan options.")
    A.LayoutSuiteActions()
    f.updateMarket = A.CreateActionButton(f)
    f.updateMarket:SetPoint("TOPRIGHT",-22,-14);f.updateMarket:SetSize(120,25);f.updateMarket:SetText("Update market")
    local updateLevel=f:GetFrameLevel();f.updateMarket:SetFrameLevel((type(updateLevel)=="number" and updateLevel or 0)+20)
    f.updateMarket:SetScript("OnClick",A.UpdateEntireMarket)
    A.HelpTip(f.updateMarket,"Update market","Refresh the entire auction market while staying on this page. Progress appears in the shared bar above. Choose the scan mode in Settings (gear button). Available at the auction house when no other auction task is running.")
    f.refreshList=A.CreateActionButton(f)
    f.refreshList:SetPoint("TOPRIGHT",-150,-14);f.refreshList:SetSize(120,25);f.refreshList:SetText("Refresh list")
    f.refreshList:SetFrameLevel((type(updateLevel)=="number" and updateLevel or 0)+20)
    -- Keep scan controls together at every canvas scale, with room for dock controls.
    f.stop:ClearAllPoints();f.stop:SetPoint("RIGHT",f.refreshList,"LEFT",-8,0)
    f.stop:SetFrameLevel((type(updateLevel)=="number" and updateLevel or 0)+20)
    f.floatToggle:ClearAllPoints();f.floatToggle:SetPoint("RIGHT",f.stop,"LEFT",-12,0)
    f.refreshList:SetScript("OnClick",A.RefreshCurrentList)
    A.HelpTip(f.refreshList,"Refresh list",function()
        local context,reason=A.ListRefreshContext()
        if context and context.kind=="recentTrades" then return context.description end
        if context and context.kind=="accounting" then return context.description.." Reapply the selected sort and return to the top. Available away from the auction house." end
        return (context and context.description or "Refresh filtered items and their related materials, including offscreen rows.")
            .." When finished, reapply this page's selected sort and return to the top. Prices are shared across pages. Requires an open auction house."
            ..(not context and ("\n\n"..reason) or "")
    end)
    -- Native Buy / Sell / Auctions remain in the AH's own bottom row.
    local divider = f:CreateTexture(nil, "ARTWORK")
    divider:SetColorTexture(1, 1, 1, .1); divider:SetSize(1040, 1); divider:SetPoint("TOPLEFT", 20, -46)
    f.status = label(f, "Open the auction house to get started.", 23, -64, 1030, 37)
    A.TextRole(f.status,"muted")
    f.progress = A.CreateProgress(f, 20, -46, 1040)
    f.progress:SetFrameLevel((type(updateLevel)=="number" and updateLevel or 0)+20)
    f.tablePanel = CreateFrame("Frame", nil, f); f.tablePanel:SetAllPoints(f)
    f.columns = {{0, 206}, {212, 52}, {270, 105}, {386, 112}, {514, 96}, {616, 1}}
    f.offerColumns={{0,146},{152,112},f.columns[3],f.columns[4],{504,82},f.columns[6]}
    f.offlineColumns={{0,165},{170,43},{219,79},{304,96},{406,95},{507,103}}
    f.gearColumns={{0,212},{218,36},{260,115},{385,117},{510,100},f.columns[6]}
    f.historyColumns={{0,186},{192,44},{243,93},{343,168},{518,92},f.columns[6]}
    f.performanceColumns={{0,176},{182,45},{234,109},{350,109},{466,144},f.columns[6]}
    f.tradeColumns={{0,310},{322,52},{391,138},{547,152},{730,94},{842,184}}
    f.auctionColumns={{0,164},{168,39},{210,87},{303,87},{396,110},{512,98}}
    f.saleColumns={{0,158},{162,38},{203,87},{295,108},{405,104},{515,95}}
    A.RegisterSuiteBuilder(f,"Table",function()
    local head = f.tablePanel:CreateTexture(nil, "BACKGROUND");f.tableHeader=head
    head:SetColorTexture(1, 1, 1, .035); head:SetSize(620, 32); head:SetPoint("TOPLEFT", 20, -164)
    f.headers, f.rows = {}, {}
    local columns = f.columns
    for j, c in ipairs(columns) do
        f.headers[j] = label(f.tablePanel, "", 24 + c[1], -173, c[2])
        A.TextRole(f.headers[j],"heading");f.headers[j]:SetWordWrap(false)
        if j==2 or j==3 then f.headers[j]:SetJustifyH("RIGHT") end
    end
    function f:EnsureRows(count)
    local added = #self.rows < count
    for i = #self.rows + 1, count do
        local r = CreateFrame("Button", nil, f.tablePanel)
        r:SetPoint("TOPLEFT", 20, -199 - (i - 1) * 28); r:SetSize(620, 28)
        r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        A.ReadableRow(r,i)
        r.icon = A.CreateItemIcon(r, 20)
        r.cells = {}
        for j, c in ipairs(columns) do
            local inset = j == 1 and 26 or 0
            r.cells[j] = label(r, "", 4 + c[1] + inset, -1, c[2] - inset, 26)
            A.SingleLineItemCell(r.cells[j])
            if j>1 then A.TextRole(r.cells[j],j==5 and "muted" or "number") end
            if j==2 or j==3 then r.cells[j]:SetJustifyH("RIGHT") end
        end
        r:SetScript("OnClick", function(self)
            if not self.data then return end
            if f.tab=="Selling" then
                local ctrl=IsControlKeyDown and IsControlKeyDown()
                local shift=IsShiftKeyDown()
                if not ctrl and not shift and IsAltKeyDown and IsAltKeyDown() then
                    A.FillAuctionSearch(self.data);return
                end
                A.SellingRowClick(self.data,ctrl,shift)
                return
            end
            if IsShiftKeyDown() and self.data.link and ChatEdit_InsertLink then
                ChatEdit_InsertLink(self.data.link)
                if f.tab=="Shopping" then return end
            end
            if f.tab=="RecentTrades" then return end
            selectRow(self.data,true)
        end)
        r:SetScript("OnEnter", function(self)
            if self.sellerDetail then sellerTooltip(self,self.sellerDetail);return end
            local row=self.data
            if not row then return end
            local sale=row.entry and row.entry.kind=="Sale"
            if not row.key or not row.key.itemID or row.key.itemID==0 then
                if sale or self.cells[1]:IsTruncated() then
                    GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
                    GameTooltip:SetText(row.name or (sale and "Auction sale") or self.cells[1]:GetText())
                    if sale then GameTooltip:AddLine("Buyer: "..(row.entry.buyer or "Unavailable")) end
                    GameTooltip:Show()
                end
                return
            end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            local recipeID=f.tab=="Crafting" and row.learnItemID
            if recipeID then GameTooltip:SetHyperlink("item:"..recipeID)
            elseif self.data.link then GameTooltip:SetHyperlink(self.data.link)
            else GameTooltip:SetItemByID(self.data.key.itemID) end
            if A.AppendValueTooltip and recipeID then
                local key,ambiguous=A.KeyForLink(recipeID,true)
                A.AppendValueTooltip(GameTooltip,{key=key,link="item:"..recipeID,ambiguous=ambiguous})
            elseif A.AppendValueTooltip then
                -- Market totals and shopping targets are not individual stacks.
                A.AppendValueTooltip(GameTooltip, {key = row.key, link = row.link, item = row.item, ambiguous = row.ambiguous,
                    quantity = row.sellGroup and row.quantity or row.bag ~= nil and row.stackQuantity or (row.auctionID ~= nil and not row.commodity and row.quantity or nil)})
            end
            if A.AppendWorkflowTooltip then A.AppendWorkflowTooltip(GameTooltip, self.data) end
            if row.gearIndex then
                GameTooltip:AddLine("Seller: "..row.seller,.87,.87,.87,true)
                if row.gearOffer then
                    GameTooltip:AddLine("WoW grouped these copies. You can buy at this price but cannot choose the seller.",1,.8,.4,true)
                end
            end
            if f.tab=="My Auctions" and row.sold then
                GameTooltip:AddLine("Buyer: "..(row.buyer or "Unavailable"))
            elseif sale then
                GameTooltip:AddLine("Buyer: "..(row.entry.buyer or "Unavailable"))
            elseif f.tab == "My Auctions" then
                local count=M:ItemsAhead(self.data)
                GameTooltip:AddLine("Items ahead: "..A.ItemsAheadText(self.data))
                if count then GameTooltip:AddLine((self.data.aheadCheaper or 0).." cheaper + "..(self.data.aheadTied or 0).." at your price",.75,.75,.75) end
                GameTooltip:AddLine("Estimate from the last check. All competing units at your price count as ahead.",.65,.65,.65,true)
            end
            if f.tab == "Crafting" then A.AppendCraftCatalogueTooltip(GameTooltip, self.data) end
            A.AddItemOverflow(GameTooltip,self.cells,f.headers)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        f.rows[i] = r
    end
    if added then self.tableAlignTab=nil end
    end
    f:EnsureRows(PAGE)
    f.empty = label(f.tablePanel, "", 35, -248, 590, 170)
    f.previousPage = button(f.tablePanel, "<", 20, -548, 36, function() f.offset = math.max(0, (f.offset or 0) - A.SuitePageSize(f)); A.RefreshSuite() end)
    f.nextPage = button(f.tablePanel, ">", 62, -548, 36, function() f.offset = math.min(math.max(0, (f.displayCount or #f.data) - A.SuitePageSize(f)), (f.offset or 0) + A.SuitePageSize(f)); A.RefreshSuite() end)
    f.count = A.TextRole(label(f.tablePanel, "", 115, -555, 510),"muted")
    f.detail = A.TextRole(label(f.tablePanel, "Select a row for details.", 24, -587, 610, 54),"muted")
    f.tablePanel:EnableMouseWheel(true)
    f.tablePanel:SetScript("OnMouseWheel", function(_, delta)
        f.offset = math.max(0, math.min(math.max(0, (f.displayCount or #f.data) - A.SuitePageSize(f)), (f.offset or 0) - delta * 3)); A.RefreshSuite()
    end)

    end)
    A.RegisterSuiteBuilder(f,"Scan",function()
    local p = f.panels.Scan
    f.scanQuery = A.FeatureState().filters.scan or ""
    f.scanSearch = input(p, 27, -127, 275, f.scanQuery)
    A.SearchHint(f.scanSearch,"Item name or ID")
    A.HelpTip(f.scanSearch,"Search saved market","Enter part of an item name or an exact item ID, then press Enter. This filters saved data locally.")
    local function filterScan() f.scanQuery = f.scanSearch:GetText(); A.FeatureState().filters.scan = f.scanQuery; f.offset, f.selected = 0, nil; A.RefreshSuite() end
    f.scanSearch:SetScript("OnEnterPressed", function(self) self:ClearFocus(); filterScan() end)
    button(p, A.ActionText.search, 318, -127, 150, filterScan)
    button(p, A.ActionText.listings, 20, -669, 180, function()
        local row = f.selected
        if row then A.VisitShopping(); M:OpenListings(row) end
    end)

    end)
    A.RegisterSuiteBuilder(f,"Materials",function()
    local p = f.panels.Materials
    button(p,"Back to Enchanting",20,-127,180,function()A.OpenProfessions("Enchanting")end)
    A.TextRole(label(p, "Saved DE material prices / valuation caps", 215, -134, 700),"muted")
    f.capID = input(p, 27, -669, 120, "")
    f.capGold = A.CreateGoldCoinInput(p,170,compact(-669),0)
    label(p, "Material item ID", 27, -647, 130); label(p, "Valuation cap", 170, -647, 220)
    button(p, "Set cap", 410, -669, 110, function()
        if A.Scanner:Busy() then return end
        local id, cap = tonumber(f.capID:GetText()), copper(f.capGold)
        if id and id == math.floor(id) and id > 0 and cap then
            A.db.priceCaps[id] = cap > 0 and cap or nil; A.RequestDERebuild(); A.RefreshSuite()
        end
    end)
    A.HelpTip(f.capGold,"Valuation cap","0 removes the cap. A cap lowers a known material price; it cannot fill a missing price.")
    A.priceWindow = p
    end)
    A.RegisterSuiteBuilder(f,"Shopping",function()
    local p = f.panels.Shopping
    f.search = input(p, 27, -127, 270, A.FeatureState().filters.shopping or "")
    A.SearchHint(f.search,"Item name, link or ID")
    A.HelpTip(f.search,"Search saved market","Bid and Buyout show the lowest recorded amounts for each item. They can come from different auctions. Buyout is the listed auction price, or the price of one unit for commodities. Use Refresh list at the auction house to check the current prices.")
    local function search() f.selected, f.offset = nil, 0; A.FeatureState().filters.shopping = f.search:GetText(); M:BrowseSaved(f.search:GetText()) end
    f.search:SetScript("OnEnterPressed", function(self) self:ClearFocus(); search() end)
    f.findSaved=button(p, A.ActionText.search, 310, -127, 92, search)
    f.shoppingSavedList=button(p, "Saved list", 412, -127, 115, function()
        if M:Busy() or M.pending then return end
        M.view, M.rows = "saved", A.db.lists[M.listName]; f.selected, f.offset = nil, 0; A.RefreshSuite()
    end)
    f.shoppingRefreshSaved=button(p, "Refresh saved list", 537, -127, 145, function() f.selected, f.offset = nil, 0; M:ScanList() end)
    f.shoppingBack=button(p, "Back", 27, -127, 90, function() M:BackToShopping() end)
    A.HelpTip(f.shoppingBack,"Back to results","Return to your search or saved list with its filters, sort and scroll position. A pending listing lookup can be stopped; a submitted purchase must finish first.")
    f.shoppingItem=label(p,"",132,-132,510)
    f.shoppingItem:SetWordWrap(false)
    label(p, "Buy quantity", 27, -647, 110)
    f.buyQty = input(p, 27, -669, 90, "1")
    f.buyQty:HookScript("OnTextChanged",function(_,userInput)
        if userInput and M.view=="offers" then
            if M.result then M.result.shoppingOrder,M.result.shoppingMessage=nil,nil end
            A.RefreshSuite()
        end
    end)
    label(p, "Max / unit (0 = selected price)", 142, -647, 220)
    f.maximum = A.CreateGoldCoinInput(p,142,compact(-669),0)
    f.buy = button(p, A.ActionText.buyNow, 380, -669, 155, function()
        if not M:Ready() then return end
        if M.view~="offers" then M:Status("Click an item to see its listings.");return end
        if M.result and M.result.savedOnly or f.selected and f.selected.stacks then M:Status("Select a live listing before buying.");return end
        if A.ShoppingOfferStale(f.selected) then M:Status("Use Refresh list above to update these listings before buying.");return end
        local maximum = copper(f.maximum)
        if not maximum then M:Status("Enter valid gold, silver and copper amounts."); return end
        if f.selected and not f.selected.commodity and maximum > 0 and f.selected.price > maximum then M:Status("This auction exceeds your maximum unit price."); return end
        M:BuyShoppingSelection(f.selected,tonumber(f.buyQty:GetText()),maximum)
    end)
    A.HelpTip(f.buy,"Buy selected listing","Enter the quantity you want. Commodities use a quantity order. For individual auctions, each click buys one. Buy next selects the next available auction at or below your starting price and tracks how many remain.")
    button(p, "Save to list", 545, -669, 160, function()
        M:AddWatch(f.selected, f.buyQty:GetText(), copper(f.maximum))
    end)
    button(p, "Remove from list", 715, -669, 160, function()
        if M:Busy() or not f.selected then return end
        local list = A.db.lists[M.listName]
        for i = #list, 1, -1 do if A.Key(list[i].key) == A.Key(f.selected.key) then table.remove(list, i) end end
        A.homeWatchRevision=(A.homeWatchRevision or 0)+1
        f.selected = nil; M:Status("Removed from " .. M.listName .. ".")
    end)
    f.listName = input(p, 27, -722, 220, "Default")
    button(p, "Use list", 260, -722, 140, function()
        if M:Busy() then return end
        M:SaveList(f.listName:GetText()); M.rows, M.view = A.db.lists[M.listName], "saved"; f.selected, f.offset = nil, 0; A.RefreshSuite()
    end)
    f.savedLists=button(p, "Lists", 410, -722, 105, function()
        local names,choices={},{};for name in pairs(A.db.lists)do names[#names+1]=name end;table.sort(names)
        for _,name in ipairs(names)do choices[#choices+1]={text=name,value=name}end
        A.ChoiceMenu(p,f.savedLists,choices,M.listName,function(name)
            if not A.db.lists[name] then return end
            M.listName=name;A.SaveViewChoice("savedList",name);f.listName:SetText(name);M.rows,M.view=A.db.lists[name],"saved"
            f.selected,f.offset=nil,0;A.RefreshSuite()
        end,"ForeverShoppingChoices",function()return not M:Busy()end,"No saved lists")
    end)
    A.MarkDropdown(f.savedLists,true)
    f.listCaption = label(p, "", 535, -728, 510)

    end)
    A.RegisterSuiteBuilder(f,"Selling",function()
    local p = f.panels.Selling
    f.sellAdvanced = CreateFrame("Frame", nil, p)
    f.sellAdvanced:SetAllPoints(p); f.sellAdvanced.faTableOwner=f; f.sellAdvanced:Hide()
    f.sellOrder=CreateFrame("Frame",nil,p);f.sellOrder:SetPoint("TOPLEFT",655,-244);f.sellOrder:SetSize(395,250)
    local order=f.sellOrder
    f.refreshBags = button(p, "Refresh bags", 20, -127, 130, function()
        if M:Busy() or M.pending or A.Scanner:Busy() or not A.ahOpen then return end
        f.selected, f.offset = nil, 0; M.sellResult = nil; M:ReadBags()
    end);f.refreshBags:Hide()
    f.checkSellPrices = button(p, A.ActionText.checkPrices, 20, -127, 155, A.CheckSellingSelection)
    f.sellSort = button(p, "", 185, -127, 185, function()
        local current = currentSellingSort()
        A.ChoiceMenu(p, f.sellSort, sellingSorts, current, function(field)
            local sorts = A.FeatureState().sorts
            if field == "bag" then sorts.Selling = nil
            else sorts.Selling = {field=field, descending=field == "quantity" or field == "price"} end
            f.offset = 0
            A.RefreshSuite()
        end, "SWMGSellingSort", function() return f.tab == "Selling" and not M.pending and not M:Busy() and not A.Scanner:Busy() end)
    end)
    A.MarkDropdown(f.sellSort)
    f.listedValue=label(p,"",385,-133,490,22)
    f.listedValue:SetWordWrap(false)
    A.HelpTip(f.sellSort, "Sort bag items", "Alchemy first groups potions, elixirs, flasks, and draughts at the top. Other crafts, materials, tools, and recipes follow. Item type groups similar items. Selling group uses your assigned groups.")
    local function suggest(amount)
        A.CheckSellUndercut(true, amount)
    end
    button(f.sellAdvanced, "Match lowest", 27, -745, 125, function() suggest(0) end)
    f.suggestUndercut = button(f.sellAdvanced, "Use undercut", 165, -745, 125, function() suggest() end)
    f.sellAdvancedToggle = button(p, "Advanced", 890, -127, 150, function()
        f.sellAdvancedOpen = not f.sellAdvancedOpen
        f.sellAdvanced:SetShown(f.sellAdvancedOpen)
        f.sellAdvancedToggle:SetText(f.sellAdvancedOpen and "Hide advanced" or "Advanced")
        f.sellNote:SetShown(not f.sellAdvancedOpen)
        A.RefreshSuite()
    end);f.sellAdvancedToggle:Hide()
    f.sellOptions=button(p,"Options",890,-127,150,function()
        local busy=M:Busy() or M.pending or A.Scanner:Busy()
        A.ToggleActionMenu(p,f.sellOptions,{
            {text="Refresh bags",disabled=busy or not A.ahOpen,action=f.refreshBags:GetScript("OnClick")},
            {text="Clear selection",disabled=busy or #A.SellSelection().entries==0,action=A.ClearSellSelection},
            {text=f.sellAdvancedOpen and "Hide advanced settings" or "Advanced settings",disabled=busy,action=f.sellAdvancedToggle:GetScript("OnClick")},
        },"ForeverSellingOptionsMenu")
    end)
    f.sellOptions.faMenuAlignRight=true
    label(order, "Undercut / item", 165, -68, 200,20)
    f.sellUndercut = A.CreateCoinInput(order, 165, -91, A.SellingUndercut())
    for _, field in ipairs(f.sellUndercut.fields) do
        A.HelpTip(field, "Undercut per item", "Subtract this amount from the live lowest competing unit price. Default: 10 copper. Set 0 to match the lowest whole-copper price. Saved for this character; your manual unit price stays unchanged until you choose an undercut action.")
    end
    label(order, "Quantity", 0, 0, 145,20); f.sellQty = input(order, 0, -24, 60, "1")
    f.sellOneOnly=A.CreateCheckbox(order,"One only",92)
    f.sellOneOnly:SetPoint("TOPLEFT",68,-26)
    f.sellOneOnly:SetScript("OnClick",function(self)
        A.SetSellOneOnly(not not self:GetChecked())
        A.RefreshSuite()
    end)
    A.HelpTip(f.sellOneOnly,"One only","List one copy of each selected item. Untick to fill the maximum available quantity. Saved for this character.")
    label(order, "Manual unit price", 165, 0, 220,20); f.sellPrice = A.CreateCoinInput(order, 165, -24, nil)
    f.durationIndex = A.DefaultPostDuration()
    f.duration = button(order, "Duration: "..({2,8,24})[f.durationIndex].."h", 0, -91, 145, function()
        A.ChoiceMenu(p,f.duration,{{text="2 hours",value=1},{text="8 hours",value=2},{text="24 hours",value=3}},f.durationIndex,function(value)
            local selection=A.SellSelection()
            if #selection.entries>0 then selection.duration=value end
            f.durationIndex=value;A.SaveViewChoice("duration",value);f.duration:SetText("Duration: "..({2,8,24})[value].."h")
        end,"ForeverSellingChoices",function()return not M:Busy()end)
    end)
    A.MarkDropdown(f.duration,true)
    A.HelpTip(f.duration,"Auction duration","Defaults to 2 hours. Your choice is saved for this character and applies to the rest of a selected batch. Use Save item settings under Advanced settings to set an item-specific duration.")
    f.post = button(order, "Post now", 0, -132, 190, A.PostSelectedItem)
    f.undercutPost = button(order, "Check & undercut", 200, -132, 195, A.UndercutAndPost)
    A.HelpTip(f.undercutPost,"Live undercut","Undercut the lowest competing price, including ties. Match your price when only you are lowest. Click again within two seconds of the reply to post.")
    f.sellNote = A.TextRole(label(order, "", 0, -163, 395, 55), "muted")
    f.sellFeedback=label(order,"",0,-220,395,38)
    f.sellPrice.changed=function()
        f.waitingSellPrice=nil
        A.RefreshSellingDraft()
        if f.tab=="Selling" and f.itemPane and f.itemPane.insights then A.RefreshMarketPane(f.selected,f.itemPane)end
    end
    f.sellQty:SetScript("OnTextChanged", function(_,userInput)
        if userInput then f.sellAutoQuantity=nil end
        A.RefreshSellingDraft()
    end)
    A.HelpTip(f.sellQty,"Quantity","One only locks this field at 1. Otherwise it follows your available stock until you type a smaller amount. Equipment posts one item at a time.")
    f.sellUndercut.changed=function()
        A.SaveSellingUndercut(f.sellUndercut:GetCopper())
        A.RefreshSellingDraft()
    end

    end)
    A.RegisterSuiteBuilder(f,"My Auctions",function()
    local p = f.panels["My Auctions"]
    local left,y,height,gap=23,-101,22,8
    local etaX,houseWidth=1001,60
    local houseX=etaX-gap-houseWidth
    f.auctionTotals=label(p,"",left,y,houseX-gap-left,height)
    A.SingleLineItemCell(f.auctionTotals)
    f.auctionETA=button(p,"ETA",etaX,y,54)
    f.auctionETA:SetHeight(height)
    A.AttachAuctionETA(f.auctionETA)
    f.house=button(p,"AH",houseX,y,houseWidth,function()
        A.ToggleActionMenu(p,f.house,{
            {text="Faction AH",selected=not M.neutralScope,action=function() A.SelectAuctionHouse(false) end},
            {text="Neutral AH",selected=M.neutralScope~=nil,action=function() A.SelectAuctionHouse(true) end},
        },"SWMGAuctionHouse")
    end)
    f.house:SetHeight(height)
    f.house.faMenuAlignRight=true
    A.MarkDropdown(f.house)
    A.HelpTip(f.house,function() return M.neutralScope and "NH - Neutral auction house" or "AH - Faction auction house" end,
        function()
            local help=A.ahOpen and "Check the house before scanning. Override detection for this visit only. Trades always use the auctioneer you opened."
                or "Choose which saved market to browse. The next auctioneer visit detects the house again."
            return help.."\n\nOn Selling, gold coins show faction listings and silver coins show neutral listings. ~ marks a saved count. Item tooltips always use faction prices."
        end)
    button(p, "Check undercuts", 20, -127, 155, function() f.selected, f.offset = nil, 0; M:LoadOwned(true) end)
    f.cancelType=button(p,"",185,-127,175,function()
        A.ChoiceMenu(p,f.cancelType,cancelChoices,currentCancelChoice().value,function(mode)
            A.SaveViewChoice("cancelMode",mode)
            A.RefreshSuite()
        end,"SWMGAuctionCancelType",canChooseCancelType)
    end)
    A.MarkDropdown(f.cancelType)
    A.HelpTip(f.cancelType,"Cancellation type","Choose which checked listings to cancel, or choose Selected auction for one listing.")
    f.cancel=button(p,"Cancel",370,-127,145,function()
        currentCancelChoice().run(f.selected)
    end)
    A.HelpTip(f.cancel,"Cancel auctions","Each click cancels one auction using the displayed cancellation type. Stop ends a batch. Cancelling forfeits the original deposit.")

    end)
    A.RegisterSuiteBuilder(f,"History",function()
    local p = f.panels.History
    button(p, "Refresh history", 20, -127, 150, function() f.historyRows = M:HistoryRows(); f.selected, f.offset = nil, 0; A.RefreshSuite() end)
    button(p, A.ActionText.listings, 180, -127, 140, function()
        local row = f.selected
        if row then A.VisitShopping(); M:OpenListings(row) end
    end)
    button(p, "Scan log", 345, -127, 120, function() A.ShowScanLog() end)
    label(p, "90-day price history", 485, -134, 555)

    end)
    local shade = CreateFrame("Frame", nil, f)
    f.reviewShade=shade;shade:SetAllPoints(f)
    shade:EnableMouse(true);shade:EnableMouseWheel(true);shade:SetScript("OnMouseWheel",function()end)
    shade.dim=shade:CreateTexture(nil,"BACKGROUND");shade.dim:SetAllPoints(shade);shade.dim:SetColorTexture(0,0,0,.62)
    local review = CreateFrame("Frame", nil, shade)
    f.review = review
    review:SetSize(440, 232); review:SetPoint("CENTER", shade, "CENTER"); review:EnableMouse(true)
    review:SetIgnoreParentAlpha(true)
    -- Paint the entire card ourselves so a skin's backdrop opacity cannot expose the rows behind it.
    local border = review:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints(review); border:SetColorTexture(.25, .31, .32, 1)
    review.surface = review:CreateTexture(nil, "BORDER")
    review.surface:SetPoint("TOPLEFT", review, "TOPLEFT", 1, -1)
    review.surface:SetPoint("BOTTOMRIGHT", review, "BOTTOMRIGHT", -1, 1)
    A.RefreshSurface()
    A.TextRole(label(review, "Large gap in auction prices", 20, -16, 400), "title")
    review.item = label(review, "", 20, -42, 400, 34)
    review.item:SetWordWrap(true)
    local function priceRow(caption, y, role)
        A.TextRole(label(review, caption, 20, y, 224, 20), role)
        local value = label(review, "", 250, y, 170, 20)
        value.faTextAlign = "RIGHT"
        value:SetWordWrap(false)
        return A.TextRole(value, "number")
    end
    review.price = priceRow("Listing price per item", -80, "muted")
    review.lowest = priceRow("Lowest competing unit price", -104, "muted")
    review.nextPrice = priceRow("Next competing unit price", -130, "heading")
    review.gap = A.TextRole(label(review, "", 20, -155, 400, 34), "warning")
    review.gap:SetWordWrap(true)
    review.confirm = button(review, "Post anyway", 190, -193, 132, function() M:Confirm(review.post) end)
    review.cancel = button(review, "Back", 330, -193, 90, function() M:ClearTrade(); M:Status("Transaction review cancelled.") end)
    review:Hide();shade:Hide()
    A.RegisterSuiteBuilder(f,"Disenchant",function()
    A.BuildUI()
    if A.window.progress~=f.progress then A.window.progress:Hide();A.window.progress=f.progress end
    A.window:SetParent(f); A.window:ClearAllPoints(); A.window:SetPoint("TOPLEFT", 20, -50); A.window:SetScale(1)
    A.window:SetMovable(false)
    A.window:Hide()
    end)
    if A.BuildEnhancedUI then A.BuildEnhancedUI(f, f.columns) end
    A.BuildWorkflowUI(f)
    A.BuildProfessionLinks(f)
    A.BuildHomeUI(f)
    A.RegisterSuiteBuilder(f,"Sniper",function() A.BuildSniper(f,label,button,input) end)
    A.RegisterSuiteBuilder(f,"Enchant value",function() A.BuildEnchantValue(f,label,button,input) end)
    A.BuildAccountUI(f)
    A.RegisterSuiteBuilder(f,"GoldOverview",function() A.BuildGoldOverview(f) end)
    f:SetScript("OnHide", function()
        f.undercutCheck=nil
        A.CloseActionMenu()
        if A.movingSuite then return end
        if M.result then M.result.shoppingOrder=nil end
        if M.pending and M.pending.state ~= "waiting" then M:ClearTrade() end
        if not M.pending then A.HideReview() end
        if not A.activatingSuite then
            if M.savedBrowse then M.savedBrowse=nil;M.savedBrowseRevision=nil end
            A.StopUndercutCancellation()
            A.StopCraftMaterialOrder()
            A.Scanner:Stop("AH tab changed")
            if M:Busy() then M:Stop("AH tab changed") end
        end
    end)
    f:Hide()
end
local function renderSuite(f)
    local busy = M:Busy() or A.Scanner:Busy() or M.pending ~= nil or A.cancelUndercutBatch~=nil
    f.settingsButton:SetEnabled(not M.pending)
    f.settingsButton.icon:SetAlpha(M.pending and .35 or 1)
    f.updateMarket:Show();f.updateMarket:SetEnabled(not busy and A.ahOpen)
    A.UpdateListRefreshButton()
    A.UpdateProgress(f.progress)
    -- The modal blocks page interaction. Keep its state live without
    -- redrawing hidden lists/charts or triggering skin callbacks beneath it.
    if M.pending and f.review:IsShown() and f.reviewShade:IsShown() then
        A.UpdateText(f.status,M.status or "Review the transaction before continuing.")
        return
    end
    A.EnsureSuitePage(f.tab)
    local active=A.WorkflowParents[f.tab] or f.tab
    if active=="Disenchant" then active="Crafting" end
    for name, b in pairs(f.tabs) do A.SelectSectionTab(b, name==active and not f.secondaryTabs[name] and not f.nestedTabs[name], not M.pending) end
    f.settingsButton.icon:SetVertexColor(active=="Settings" and .58 or .82,active=="Settings" and .78 or .84,active=="Settings" and .72 or .85)
    A.SelectSectionTab(f.moreTabs,f.secondaryTabs[active]==true,not M.pending)
    f.moreTabs:SetText(f.secondaryTabs[active] and (active=="Ledger" and "Accounting" or active=="Enchant value" and "Enchant +" or active.." +") or "More")
    if M.pending then A.CloseActionMenu() end
    local materialOrder=A.craftMaterialOrder~=nil and A.craftMaterialOrder.auto==true
    local shoppingOrder=f.tab=="Shopping" and M.view=="offers" and M.result and M.result.shoppingOrder
    local canStop=busy or materialOrder or (not not shoppingOrder) or A.cancelUndercutBatch~=nil
    f.stop:SetEnabled(canStop)
    f.stop:SetShown(canStop)
    f.floatToggle:SetText(A.suiteDetached and "Dock" or "Pop out")
    f.floatToggle:SetShown(not A.suiteDetached)
    f.floatToggle:SetEnabled(not M.pending and (not A.suiteDetached or A.ahOpen))
    f.status:SetWidth((f.tab=="Crafting" or f.tab == "Selling" or f.tab == "Ledger" or f.tab == "My Auctions") and 770 or 1030)
    if f.sellGroupLink then f.sellGroupLink:SetEnabled(not busy) end
    A.RefreshAccountingNavigation()
    if f.tab=="Enchant value" then
        f.tablePanel:Hide();f.status:Hide();A.RefreshEnchantValue(f);return
    end
    if f.tab=="Sniper" then
        f.tablePanel:Hide();f.status:Hide()
        A.RefreshSniperControls(f.sniper,busy,f.inlineStatus and f.inlineStatus.tab=="Sniper" and f.inlineStatus.text);return
    end
    if A.AccountPages[f.tab] then
        f.status:Hide(); f.tablePanel:Hide()
        A.RefreshAccountPage(f.tab); return
    end
    if f.tab == "Home" or f.tab == "Profiles" or f.tab == "Quality" then
        f.status:Hide(); f.tablePanel:Hide()
        A.RefreshDashboardPage(f.tab); return
    end
    if f.tab == "Profession" and not (f.itemView and f.itemView:IsShown()) then
        f.status:Hide(); f.tablePanel:Hide()
        A.RefreshProfessions(); return
    end
    if f.tab == "GoldOverview" then
        f.status:Hide(); f.tablePanel:Hide()
        A.RefreshGoldOverview(); return
    end
    if f.tab == "ProfitLoss" then
        f.status:Hide(); f.tablePanel:Hide()
        A.RefreshProfitLossUI(); return
    end
    if f.tab == "Diagnostics" then
        f.status:Hide(); f.tablePanel:Hide()
        local text=f.diagnosticsText
        text:SetText(A.DiagnosticsText())
        local height=math.max(470,(text:GetStringHeight() or 0)+24)
        text:SetHeight(height);f.diagnosticsBody:SetHeight(height)
        return
    end
    if f.tab == "Settings" then
        f.status:Hide(); f.tablePanel:Hide()
        if A.RefreshSettings then A.RefreshSettings() end
        return
    end
    if f.itemView and f.itemView:IsShown() then
        f.itemView.openListings:SetEnabled(not busy)
        f.itemView.loadScan:SetEnabled(not busy and f.itemView.logSelected ~= nil)
        if f.itemView.mode == "item" then
            f.itemView.title:SetText("Price history: " .. A.ItemLabel(f.itemView.item))
            A.RefreshItemPriceCaption(f.itemView)
        end
        local view=f.itemView
        local brokerChanged=view.mode=="item" and view.brokerHistory~=A.BrokerDailyHistory(view.item.key,view.seconds and view.seconds/86400 or 90)
        if brokerChanged or A.ItemChartChanged(view) or view.revision ~= (A.archiveRevision or 0) + (A.historyRevision or 0) then
            if f.itemView.mode == "item" then A.RenderHistoryChart() else A.RenderScanLog() end
        end
        return
    end
    local inline=f.inlineStatus
    f.status:SetShown(f.tab~="RecentTrades" and not A.AccountingPages[f.tab] and f.tab ~= "Disenchant" and f.tab ~= "Crafting" and f.tab~="Selling"
        and (f.tab~="Scan" or inline and inline.tab=="Scan" and not A.Scanner:Busy()))
    A.UpdateText(f.status,A.TradeProgressText(f.tab,f.tab == "Scan" and (inline and inline.tab=="Scan" and inline.text or A.status or "Saved market prices") or M.status or ""))
    if f.tab == "Disenchant" then A.RefreshProfessionNavigation(f.deNavigation,"Disenchant"); A.Refresh(); return end
    local data, headers, empty, scanPending, shoppingCatalogue, shoppingGear
    if f.tab == "Scan" then
        data,scanPending=A.ScanViewRows(f.scanQuery)
        headers = {"Item", "Qty", "Unit ask", "Price type", "Seen"}
        empty = A.Scanner:Busy() and "Scanning the market..."
            or A.loadJob and "Loading saved market data..."
            or scanPending and "Preparing saved results..."
            or #(A.marketSnapshot or {})>0 and "No saved items match this search.\n\nClear or change the search to see more saved results."
            or A.snapshot and "This saved scan has no market listings.\n\nClick Update market to collect current listings."
            or "Click Update market to get started.\n\nSearch your saved results here, or open Disenchant to find possible profits."
    elseif f.tab == "Materials" then
        data, headers = {}, {"Material", "Qty", "Unit ask", "Price cap", "Status"}
        local ids = {}; for id in pairs(A.MaterialSet()) do ids[#ids + 1] = id end; table.sort(ids)
        for _, id in ipairs(ids) do
            local price = A.MarketEstimate(A.BasicKey(id))
            data[#data + 1] = {key = {itemID = id}, name = A.Materials[id], quantity = price and price.quantity or 0,
                price = price and price.price, cap = A.db.priceCaps[id]}
        end
        empty = "No materials configured."
    elseif f.tab == "Shopping" then
        A.RefreshSavedBrowsePrices()
        data = M.view=="offers" and M:ShoppingListingRows() or M.view=="saved" and A.SavedListRows() or M.rows
        shoppingCatalogue=M.view=="savedCatalogue" or M.view=="catalogue"
        if shoppingCatalogue then
            headers = {"Item", "Qty", "Bid", "Buyout", "Status"}
            if showSavedAsk() then headers[6]="Saved ask" end
        else
            headers = {"Item", "Qty", M.view=="offers" and "Per unit" or "Buyout / unit", M.view=="offers" and "Total" or "Max / unit", "Status"}
        end
        local result=M.view=="offers" and M.result
        shoppingGear=result and result.priceGroups and result.priceGroups.gear
        if shoppingGear then
            headers={"Item","Qty","Buyout","Seller","Status"}
        elseif result then
            headers[2]=result.sourceCharacter and "Recorded units" or result.buyableOnly and "Buyable units" or result.stackPrice and "Stack qty" or "Listed units"
            headers[4]=result.stackPrice and "Stack total" or "Listing"
            if result.individualListings then headers[2],headers[3],headers[4]="Qty","Each","All at price" end
        end
        empty=M.view=="savedCatalogue" and M.savedBrowse and "Finding items in saved prices..."
            or M:Busy() and "Checking listings... Results appear when the server responds."
            or result and result.lookupError and ("Listing check failed. "..result.lookupError)
            or result and result.savedOnly and (result.seen and (result.sourceCharacter and "No units in the saved listing check." or result.buyableOnly and "No buyable units in the last listing check." or "No buyouts in the last listing check.")
                or A.ahOpen and "No saved price levels for this item.\nUse Refresh list to check current listings."
                or "No saved price levels for this item.\nOpen it at the auction house to record quantities at each price.")
            or M.view=="offers" and "No available listings returned for this item.\nRefresh list checks it again, or Back returns to your search."
            or M.view=="saved" and "This shopping list is empty.\nSearch, select an item and choose Save to list."
            or "No recorded items match this search.\nTry an item name, link or ID. Prices come from your retained scans and live checks."
        f.listCaption:SetText("Active list: " .. M.listName .. " | " .. #A.db.lists[M.listName] .. " items")
    elseif f.tab == "Selling" then
        for _,row in ipairs(M.bags) do A.UpdateSavedSellPrice(row) end
        local order = A.FeatureState().sorts.Selling
        f.sellGrouping = order and A.SellingGroupHeaders[order.field] and order.field
        local _, caption = currentSellingSort()
        A.UpdateText(f.sellSort, "Sort: " .. caption)
        f.sellSort:SetEnabled(not busy)
        data, headers = M.bags, {"Bag item", "Qty", "Unit ask", "Price age", A.SellingGroupHeaders[f.sellGrouping] or "Source"}
        empty = A.ahOpen and "No auctionable bag items found.\nCollected or returned items appear automatically when your bags update."
            or "Open the auction house to sell items.\nYour bag items will appear here; select one to set its price."
    elseif f.tab == "My Auctions" then
        f.house:SetEnabled(not busy)
        A.UpdateText(f.house,M.neutralScope and "|cffffc66bNH|r" or "|cff8bd6ffAH|r")
        A.RefreshAuctionTotals(f)
        data, headers = M.owned, {"Your auction", "Qty", "Your unit", "Rival / unit", "Result", "Items ahead"}
        empty = "Use Refresh list above to load your listings, or Check undercuts to compare competitors."
    elseif f.tab=="RecentTrades" then
        data,headers=A.RecentTradeRows(),{"Item","Qty","Unit price","Paid / received","Trade","Recorded"}
        empty="No purchases or sales recorded for this character. Sales appear when you read auction mail."
    elseif f.tab == "Deals" or f.tab == "Crafting" or f.tab == "Ledger" then
        data, headers, empty = A.FeatureTabData(f.tab)
    elseif A.WorkflowParents[f.tab] then
        data, headers, empty = A.WorkflowData(f.tab)
    else
        if not f.historyRows or f.historyPreparing or f.historyDataRevision ~= A.historyRevision then
            f.historyRows,f.historyPreparing = M:HistoryRows(); f.historyDataRevision = A.historyRevision
        end
        data, headers = f.historyRows, {"Item", "Qty", "Last ask", "Price range", "Seen"}
        empty = (f.historyPreparing or A.HistoryPending()) and "Preparing saved price history..." or "Scan history and live price observations appear here. Click an item for its chart, or open Scan log."
    end
    f.data = (f.tab=="Scan" or f.tab=="RecentTrades") and data or A.SortTableRows and A.SortTableRows(f.tab, data or {}) or data or {}
    A.RestoreListSelection(f,f.data,scanPending or f.tab=="Crafting" and f.craftPreparing
        or f.tab=="History" and f.historyPreparing or (f.tab=="Ledger" or f.tab=="Performance" or f.tab=="SaleHistory") and A.accountJob~=nil)
    A.UpdateListRefreshButton()
    if (f.tab == "Crafting" or f.tab=="VendorFlips") and f.selected then
        local selected
        for _, row in ipairs(f.data) do if A.SameRow(f.selected, row) then selected = row; break end end
        -- Live ingredient prices can remove the active recipe from Profitable
        -- or temporarily empty the catalogue. Keep its purchase panel usable.
        local plan=A.craftMaterialOrder
        if not selected and f.tab=="Crafting" and plan and plan.buyFullBatch and not plan.firstAid
            and (plan.checking or plan.auto or plan.priceReview or A.CanReviewCraftRemainder(plan))
            and A.CraftMaterialMatches(plan,f.selected.recipe,tonumber(f.craftMakeCount:GetText())) then
            selected=f.selected
        end
        f.selected = selected
    end
    local PAGE = A.LayoutSuiteTable(f)
    local displayRows,showSellers,openTier=A.ShoppingDisplayRows(f)
    local count=#displayRows
    f.displayCount=count
    f.offset = math.max(0, math.min(f.offset or 0, math.max(0, count - PAGE)))
    f.previousPage:SetShown(count > PAGE); f.nextPage:SetShown(count > PAGE)
    f.previousPage:SetEnabled(f.offset > 0); f.nextPage:SetEnabled(f.offset + PAGE < count)
    local sortFields, sortOrder = A.TableHeaderSort(f)
    local alignView=shoppingGear and "ShoppingGear" or f.tableColumns==f.offlineColumns and "ShoppingOffline" or f.tab
    for i, text in ipairs(headers) do
        local role = i == 3 and (priceRoles[f.tab] or "value") or i == 4 and extraRoles[f.tab]
            or f.tab == "Crafting" and i == 5 and (A.RecipeDiscovery() and "cost" or "profit")
            or f.tab == "SaleHistory" and i == 5 and "profit"
        if role then text = A.ValueText(text, role == "profit" and "positive" or role, true) end
        A.UpdateText(f.headers[i],text)
        local fourthNumeric=f.tab=="RecentTrades" or f.tab=="Crafting" or f.tab=="VendorFlips" or f.tab=="Shopping" or f.tab=="Materials" or f.tab=="Deals" or f.tab=="Ledger" or f.tab=="My Auctions" or f.tab=="History" or f.tab=="SaleHistory"
        local numeric=i==2 or i==3 or i==4 and fourthNumeric and not shoppingGear or i==5 and (f.tab=="Crafting" or f.tab=="VendorFlips" or f.tab=="SaleHistory") or i==6
        local field = sortFields and sortFields[i]
        if f.tab == "Selling" and i == 5 and f.sellGrouping then field = f.sellGrouping end
        A.UpdateSortHeading(f.headerButtons[i], f.headers[i], text, f.tableColumns[i][2], numeric, field, sortOrder)
        if f.tableAlignTab~=alignView then
            f.headers[i]:SetJustifyH(numeric and "RIGHT" or "LEFT")
            for _,r in ipairs(f.rows)do r.cells[i]:SetJustifyH(numeric and "RIGHT" or "LEFT")end
        end
    end
    f.tableAlignTab=alignView
    for i, display in ipairs(f.rows) do
        local r = i <= PAGE and displayRows[f.offset + i] or nil
        display.sellerDetail=r and r.sellerDetail and r or nil
        if display.sellerDetail then r=nil end
        display.data=r
        sellerToggle(f,display,showSellers and r,r==openTier)
        A.SetItemIcon(display.icon, r)
        if display.sellerDetail then
            showSeller(display,display.sellerDetail,f.tableColumns)
        elseif r then
            if f.tab == "Materials" and f.selected and A.Key(f.selected.key) == A.Key(r.key) then f.selected = r end
            local name = f.tab == "Ledger" and A.LedgerLabel(r) or A.ItemLabel(r)
            if f.tab=="Selling" then name=A.SellingHouseLabel(r,name)
            elseif f.tab=="My Auctions" then
                name=(M.neutralScope and "|cffffc66bNH|r " or "|cff8bd6ffAH|r ")..name
            end
            if f.tab == "Crafting" then
                if not A.RecipeDiscovery() then name = A.Profession:CraftAccessTag(r) .. name end
                name = A.CraftAuctionLabel(r,name)
            end
            if A.SameRow and A.SameRow(f.selected, r) then f.selected = r end
            A.SelectReadableRow(display,f.selected==r)
            if f.tab=="Selling" and A.SellSelectionEntry(r) then display.faSelection:Show() end
            local extra, status = "", ""
            if f.tab == "Scan" then extra, status = r.checked and (r.bulk and "Bulk unit ask" or "Live unit ask") or "Starting ask", age(r.seen)
            elseif f.tab == "Materials" then extra, status = r.cap and money(r.cap) or "No cap", r.price and "Priced" or "Missing price"
            elseif f.tab == "Shopping" then
                if shoppingGear then
                    extra,status=r.seller,r.gearStatus
                elseif M.view == "offers" then
                    extra=r.savedTier and "Saved level" or r.stacks and (#r.stacks.." auctions") or r.commodity and "Price level" or money(r.total)
                    if M.result and M.result.individualListings then extra=money(A.ShoppingLevelTotal(r)) end
                    status=r.savedTier and (r.available==0 and "Own stock" or age(r.seen)) or r.stacks and "Pick stack"
                        or (r.available==0 or r.own and not r.commodity) and "Own stock" or age(r.seen)
                elseif shoppingCatalogue then
                    extra=A.UnitAskText(r.shoppingBuyout)
                    status=r.historical and r.noneListed and "None listed"
                        or M.view=="savedCatalogue" and not A.ahOpen and r.price and (r.starting and "Starting ask" or "Unit ask")
                        or r.shoppingBuyout and age(r.buyoutAt)
                        or r.shoppingBid and "Bid only" or r.noneListed and "No buyout" or r.historical and "History" or r.checked and "No buyout" or "Unchecked"
                else extra = r.maximum and (r.maximum == 0 and "No ceiling" or money(r.maximum)) or "--"
                    status = r.failed and "Unavailable" or r.deal and "Within budget" or r.shoppingBuyout and r.maximum and "Above budget" or r.starting and "Unchecked" or age(r.seen) end
            elseif f.tab == "Selling" then
                extra = r.seen and age(r.seen) or "--"
                status = f.sellGrouping and r.sellGroupLabel or (r.savedEstimate and "Saved ask" or "Live ask")
            elseif f.tab == "My Auctions" then extra, status = money(r.competitor), r.check
            elseif f.tab == "Deals" then
                if r.workflow=="vendorBargain" then extra,status=money(r.vendor),money(r.profit)
                else extra,status=string.format("%.1f%% below", r.discount),r.rule end
            elseif f.tab == "Crafting" then extra, status = money(r.profit), r.roi and string.format("%.1f%%", r.roi) or r.status
            elseif f.tab == "Ledger" then extra, status = money(r.profit), date("%m/%d %H:%M", r.seen)
            elseif f.tab=="RecentTrades" then
                local sale=r.entry.kind=="Sale"
                extra=A.MoneyText(r.total,sale and "positive" or "cost")
                status=A.ValueText(sale and "Sold" or "Bought",sale and "positive" or "cost",true)
            elseif f.tab=="SaleHistory" then extra,status=A.MoneyText(r.proceeds),A.MoneyText(r.profit,"profit","Unknown")
            elseif r.workflow=="performance" then
                extra = money(r.profit)
                local coverage = r.unknown>0 and (r.unknown.." missing") or "Known"
                status = r.accountScope and (A.CharacterLabel(r.accountScope).." | "..coverage) or coverage
            elseif r.workflow then extra, status = money(r.profit), r.status
            else
                extra, status = money(r.low) .. " - " .. money(r.high), age(r.seen)
            end
            local isAsk = f.tab=="Shopping" or f.tab=="Selling" or f.tab=="Materials" or f.tab=="Scan"
            local values = {name, r.quantity or 0, isAsk and A.UnitAskText(r.price) or money(r.price), extra, status}
            if f.tab=="Shopping" and M.view=="offers" and r.listedQuantity then values[2]=r.listedQuantity end
            if f.tab=="RecentTrades" then
                values[2]=r.quantity or "--";values[6]=date("%m/%d %H:%M",r.seen)
            end
            if f.tab=="Shopping" and M.view=="savedCatalogue" and r.historical then values[2]=r.noneListed and "0" or "--" end
            if f.tab=="VendorFlips" and r.price%1~=0 then values[3]="~"..money(r.price) end
            if f.tab == "Crafting" then
                values[3] = A.ValueText(money(r.cost), "cost", r.cost)
                values[4] = A.ProfitText(extra, r.profit)
                values[5] = A.RecipeDiscovery() and ((r.learnStarting and "From " or "")..A.MoneyText(r.learnCost,"cost","Unknown")) or A.ProfitText(status, r.roi)
                if A.FavorRecipeView() then
                    values[2]=A.ValueText(r.favorSkill,r.favorReady and "positive" or "warning",true)
                    values[3]=A.ValueText(r.favorCost.." Favor","cost",true)
                    values[4]=A.ValueText(money(r.cost),"cost",r.cost)
                    values[5]=r.profit and A.ProfitText(money(r.profit),r.profit) or A.WarningText("--")
                end
            end
            if f.tab == "Scan" and not r.checked then values[3] = r.browsePrice and ("From " .. money(r.browsePrice)) or "--" end
            if f.tab=="History" and r.starting and r.price then values[3]="From "..money(r.price) end
            if f.tab ~= "Crafting" then
                local price = r.price
                if f.tab=="Shopping" and M.view~="offers" then
                    price=r[sortFields[3]]
                    values[3]=A.UnitAskText(price)
                end
                if f.tab == "Scan" and not r.checked then price = r.browsePrice end
                local role = priceRoles[f.tab] or "value"
                values[3] = role == "profit" and A.ProfitText(values[3],price) or A.ValueText(values[3],role,price)
                if f.tab=="SaleHistory" then values[6]=date("%m/%d %H:%M",r.seen)
                elseif f.tab == "Ledger" or r.workflow then
                    values[4] = A.ProfitText(extra,r.profit)
                    if r.workflow == "performance" and (r.unknown or 0) > 0
                        or (r.workflow == "bags" or r.workflow == "deResult") and r.price == nil then
                        values[5] = A.WarningText(status)
                    end
                elseif f.tab == "History" then
                    values[4] = r.rangePending and "Loading range..." or r.low==r.high and A.MoneyText(r.low)
                        or A.MoneyText(r.low).." - "..A.MoneyText(r.high)
                elseif f.tab == "Materials" then
                    values[4] = A.ValueText(extra,r.cap and "cost" or "muted",true)
                    values[5] = A.ValueText(status,r.price and "value" or "warning",true)
                elseif f.tab == "My Auctions" then
                    values[4] = A.ValueText(extra,"value",r.competitor)
                    values[5] = A.UndercutText(r)
                    values[6] = r.sold and "--" or A.ItemsAheadText(r)
                elseif f.tab == "Shopping" then
                    if shoppingGear then values[4]=A.ValueText(extra,"value",true)
                    elseif M.view == "offers" then values[4] = A.ValueText(extra,(r.savedTier or r.stacks or r.commodity) and "muted" or "cost",r.price)
                    elseif shoppingCatalogue then
                        values[4]=A.ValueText(extra,"cost",r.shoppingBuyout)
                        if f.tableColumns==f.offlineColumns then values[6]=A.ValueText(A.UnitAskText(r.price),"value",r.price) end
                    else values[4] = A.ValueText(extra,r.maximum == 0 and "muted" or "cost",r.maximum) end
                    if r.failed or not r.price then values[5] = A.WarningText(status) end
                end
            end
            if f.tab=="Deals" and r.workflow=="vendorBargain" then
                values[2]=r.supply;values[3]=A.MoneyText(r.price,"cost")
                if r.starting then values[3]="From "..values[3] end
                values[4]=A.MoneyText(r.vendor);values[5]=A.ProfitText(money(r.profit),r.profit)
            end
            for j, value in ipairs(values) do A.UpdateText(display.cells[j],value) end
            A.FitItemName(display.cells[1],display.cells[2],f.tableColumns[1][2]-26)
            display:Show()
        else display:Hide() end
    end
    A.UpdateText(f.empty,#f.data == 0 and empty or "")
    A.UpdateText(f.count,string.format("%d-%d of %d%s%s", count > 0 and f.offset + 1 or 0, math.min(count, f.offset + PAGE), count,
        openTier and " rows including sellers" or "",
        busy and "  |  Working..." or scanPending and "  |  Preparing..." or ""))
    local r = f.selected
    local detail = ""
    if r and f.tab == "My Auctions" then detail = "Auction " .. r.auctionID .. " | Checked: " .. age(r.checked)
    elseif f.tab == "Shopping" then
        local result=M.view=="offers" and M.result
        detail=result and result.savedOnly and savedListingDetails(result)
            or not A.ahOpen and "Click an item for saved price levels or scan history. Open the auction house to buy."
            or M.view~="offers" and "Click an item to see its current listings."
            or A.ShoppingOfferStale(r) and "Use Refresh list above to update these listings before buying."
            or shoppingGear and "Select a piece of gear to buy it at the displayed buyout."
            or result and result.stackPrice and "Select the exact stack you want to buy. Back returns to all unit prices."
            or result and result.individualListings and "Choose a unit price and enter how many individual auctions to buy."
            or "Quantities are grouped by unit price. Select a listing to buy, or open a price with multiple stacks."
        if result and result.shoppingMessage then detail=result.shoppingMessage
        elseif shoppingGear and r and not A.ShoppingOfferStale(r) then
            if r.gearOffer then
                detail=r.gearOffer.listedQuantity.." copies at "..A.Money(r.price).." each. WoW chooses the seller for this group."
            else
                detail="Seller: "..r.seller.."  |  Buyout: "..A.Money(r.price)
            end
            if r.own then detail=detail.."  Own stock."
            elseif not (r.gearOffer or r).auctionID then detail=detail.."  No auction ID. Refresh listings." end
        elseif r and r.listedQuantity and not shoppingGear then
            local requested=tonumber(f.buyQty:GetText())
            detail=r.listedQuantity.." listed at "..A.Money(r.price).." each. Each click buys one."
            if requested and requested>=1 and requested<=100000 and requested==math.floor(requested) then
                detail=detail.."\n"..requested.." at this price: "..A.Money(requested*r.price)
            end
        elseif r and r.total and not shoppingGear then detail=detail.."\nWhole auction: "..r.quantity.." items | "..A.MoneyText(r.total,"cost")end
    elseif r and f.tab == "Ledger" then detail = r.status or "" end
    A.UpdateText(f.detail,detail)
    if f.buy then
        local offers=M.view=="offers"
        f.buy:SetShown(offers and A.ahOpen);f.buy:SetText(shoppingOrder and shoppingOrder.remaining>0 and ("Buy next ("..shoppingOrder.remaining.." left)") or shoppingGear and r and r.gearOffer and "Buy at price" or A.ActionText.buyNow)
        f.buy:SetEnabled(f.tab=="Shopping" and offers and not busy and A.ahOpen and not InCombatLockdown()
            and r~=nil and not (M.result and M.result.savedOnly) and not r.savedTier and not r.stacks
            and (not shoppingGear or (r.gearOffer or r).auctionID~=nil)
            and (not r.own or r.commodity and (r.available or 0)>0) and r.price~=nil and not A.ShoppingOfferStale(r))
        f.shoppingBack:SetShown(offers);f.shoppingBack:SetEnabled(M:CanBackToShopping())
        f.shoppingItem:SetShown(offers)
        local result=offers and M.result
        f.shoppingItem:SetText(result and (A.ItemLabel(result)..(shoppingGear and ("  |  "..#f.data.." listed") or result.stackPrice and ("  |  Stacks at "..A.UnitAskText(result.stackPrice)) or result.savedOnly and result.seen and "  |  Saved price levels" or "  |  Price levels")) or "")
        for _,control in ipairs({f.search,f.findSaved,f.shoppingSavedList,f.shoppingRefreshSaved})do control:SetShown(not offers)end
    end
    local continuingPost=M.pending and M.pending.kind=="post" and M.pending.state=="serverReview" and A.ahOpen and not InCombatLockdown()
    if f.post then f.post:SetEnabled(f.tab=="Selling" and r~=nil and (not busy or continuingPost)) end
    if f.checkSellPrices then f.checkSellPrices:SetEnabled(not busy and r ~= nil and f.tab == "Selling") end
    if f.undercutPost then f.undercutPost:SetEnabled(f.tab=="Selling" and r~=nil and (not busy or continuingPost)) end
    if f.sellUndercut then
        for _, field in ipairs(f.sellUndercut.fields) do field:SetEnabled(not busy) end
    end
    if f.tab == "Selling" then
        local one=A.SellOneOnly()
        f.sellOneOnly:SetChecked(one)
        f.sellOneOnly:SetEnabled(not busy)
        f.sellQty:SetEnabled(not one)
        A.RefreshSellingDraft()
    end
    if f.tab=="My Auctions" then
        local choice=currentCancelChoice()
        local batch,pending=A.cancelUndercutBatch,M.pending
        A.UpdateText(f.cancelType,choice.text)
        f.cancelType:SetEnabled(canChooseCancelType())
        local ready=A.ahOpen and not InCombatLockdown() and not M:Busy() and not A.Scanner:Busy()
        if choice.value=="selected" then
            ready=ready and r and not r.sold and not r.cancelled and
                (not pending or pending.kind=="cancel" and pending.state=="review" and A.SameRow(pending.row,r))
        else
            ready=ready and #M.owned>0 and (not pending or pending.kind=="cancelUndercuts" and pending.state=="review")
        end
        A.UpdateText(f.cancel,batch and batch.approved and ("Cancel next ("..(#batch.entries-batch.confirmed)..")") or "Cancel")
        f.cancel:SetEnabled(ready and true or false)
    end
    if A.RefreshItemPane then A.RefreshItemPane(r) end
    if A.RefreshFeatureControls then A.RefreshFeatureControls(busy) end
    if A.RefreshRecipeSettings then A.RefreshRecipeSettings()end
end

function A.RefreshSuite()
    if A.DeferUIRefresh("Suite") then return end
    local f=A.suite
    if not f or not f.tab then return end
    local tab,start=f.tab,A.Milliseconds()
    renderSuite(f)
    A.RecordTiming("Tab / "..tab,start)
end

-- Item history occupies the AH body, keeping the existing top navigation.
-- The selected trading row stays intact when returning to its results.
local function historyLabel(parent, text, x, y, width, height)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", x, y); fs:SetSize(width, height or 20)
    fs:SetJustifyH("LEFT"); fs:SetJustifyV("TOP"); fs:SetText(text)
    A.Style(fs, "Font"); return fs
end
local function historyButton(parent, text, x, y, width, fn)
    local b = A.CreateActionButton(parent)
    b:SetPoint("TOPLEFT", x, y); b:SetSize(width, 25); b:SetText(text); b:SetScript("OnClick", fn)
    return b
end
local function showHistoryBody(mode)
    local f, v = A.suite, A.suite.itemView
    for _, panel in pairs(f.panels) do panel:Hide() end
    f.tablePanel:Hide(); if A.window then A.window:Hide() end; f.status:Hide(); A.UpdateProgress(f.progress)
    if v.urlField then v.urlField:Hide() end
    v.mode = mode; v.pricePanel:SetShown(mode == "item"); v.logPanel:SetShown(mode == "log")
    v:Show();A.UpdateListRefreshButton()
end
function A.HideItemHistory(noRefresh)
    local f = A.suite
    if not f or not f.itemView or not f.itemView:IsShown() then return end
    f.itemView:Hide()
    f.itemView.chartRows, f.itemView.chartIndex, f.itemView.chartLatest = nil, nil, nil
    for name, panel in pairs(f.panels) do panel:SetShown(name == f.tab) end
    if A.window then A.window:SetShown(f.tab == "Disenchant") end; f.tablePanel:SetShown(f.tab ~= "Disenchant" and f.tab ~= "Settings" and f.tab ~= "Diagnostics" and f.tab ~= "ProfitLoss" and f.tab ~= "GoldOverview" and f.tab ~= "Profession")
    if not noRefresh then A.RefreshSuite() end
end
local function priced(p) return type(p.price) == "number" and p.price > 0 and p.price < math.huge end
local function pointTooltip(self)
    local p = self.data
    if not p then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:ClearLines()
    if p.interval then
        local hourly=p.interval==3600
        GameTooltip:AddLine(hourly and date("%Y-%m-%d %H:%M",p.at) or date("!%Y-%m-%d UTC",p.at),1,1,1)
        GameTooltip:AddLine((hourly and "Hourly average: " or "Daily average: ")..A.MoneyText(p.price,"value"),1,1,1)
        GameTooltip:AddLine(p.samples..(p.samples==1 and " priced observation" or " priced observations"),1,1,1)
        if p.gap then GameTooltip:AddLine("Also observed with no priced offer.",1,.8,.3) end
    else
        GameTooltip:AddLine(date("%Y-%m-%d %H:%M:%S", p.at), 1, 1, 1)
        GameTooltip:AddLine(A.ValueText((p.basis == "starting" and "Catalogue starting price: " or "Unit ask: ") .. (priced(p) and A.Money(p.price) or "No priced offer"),"value",priced(p) and p.price or nil), 1,1,1)
        GameTooltip:AddLine("Supply: " .. tostring(p.quantity or "unknown"), 1, 1, 1)
        GameTooltip:AddLine(p.source or "Observation", 1, 1, 1)
        if p.scanID then GameTooltip:AddLine("Scan #" .. p.scanID .. " | " .. (p.status or "Unknown") .. " | " .. (p.method or "legacy"), 1, .8, .3) end
    end
    GameTooltip:Show()
end
function A.ItemChartChanged(view)
    if not view or view.mode ~= "item" or not view.chartPending or not view:IsShown() then return false end
    local refs, latest, records = A.ItemHistoryProgress(view.chartToken)
    return view.chartIndex ~= A.archiveIndex or view.chartRefs ~= refs or view.chartLatest ~= latest
        or view.chartKeyPending and view.chartMarketRevision~=A.marketEstimateRevision
        or view.chartRecords~=records or A.archiveIndex and A.archiveIndex.ready
end
function A.RenderHistoryChart()
    local v = A.suite.itemView
    if not v.item then return end
    local key,keyPending=A.ChartHistoryKey(v.item.key)
    local token = A.Key(key)
    if v.chartIndex ~= A.archiveIndex or v.chartToken ~= token or not v.chartRows then v.chartRows = {} end
    local points,pending
    if v.manualBasis then
        points,pending=A.PriceHistory(key,v.seconds,v.basis,v.includePartial,v.chartRows)
    else
        points,pending,v.basis=A.ChartHistory(key,v.seconds,v.preferredBasis,v.includePartial,v.chartRows)
    end
    pending=pending or keyPending or false
    v.chartKeyPending,v.chartMarketRevision=keyPending,A.marketEstimateRevision
    v.autoBasis=pending and not v.preferredBasis and not v.manualBasis
    v.chartToken, v.chartPending, v.chartIndex = token, pending, A.archiveIndex
    v.chartRefs, v.chartLatest, v.chartRecords = A.ItemHistoryProgress(token)
    local hourly=v.seconds==86400
    local interval=hourly and 3600 or 86400
    local drawn=A.ChartPrices(points,interval)
    local now=time()
    local broker=A.BrokerDailyHistory(v.item.key,v.seconds and v.seconds/86400 or 90)
    if hourly and broker and broker.last<now-86400 then broker=nil end
    v.points,v.brokerHistory = points,broker
    v.title:SetText("Price history: " .. A.ItemLabel(v.item))
    A.RefreshItemPriceCaption(v)
    v.basisButton:SetText(v.basis == "starting" and "Catalogue starting" or "Unit asks")
    v.partialButton:SetText(v.includePartial and "Partial scans: shown" or "Partial scans: hidden")
    v.range:SetText(A.RangeLabel(v.seconds and v.seconds/86400 or 90))
    for _, line in ipairs(v.lines) do line:Hide() end
    for _, dot in ipairs(v.dots) do dot:Hide() end
    local lo, hi, latest, n = nil, nil, nil, 0
    for _, p in ipairs(points) do
        if priced(p) then lo = math.min(lo or p.price, p.price); hi = math.max(hi or p.price, p.price); latest = p; n = n + 1 end
    end
    local stats=string.format("%d SWMG observations | Latest %s | Low %s | High %s | %s", #points,
        A.MoneyText(latest and latest.price), A.MoneyText(lo), A.MoneyText(hi),
        v.basis == "starting" and "Starting prices; stack sizes not normalized" or "Per-item unit prices")
    if broker and n==0 then stats="BBB daily market value  |  Latest "..A.MoneyText(broker.points[#broker.points].price).."  |  Low "..A.MoneyText(broker.low).."  |  High "..A.MoneyText(broker.high) end
    if pending then
        stats = (#points == 0 and not broker) and "Looking for saved observations for this item..."
            or (stats .. "  |  Loading older observations")
    end
    v.stats:SetText(stats)
    local empty = ""
    if not broker and n == 0 then
        empty = pending and "Preparing this item's price history..." or "No priced observations in this view."
        if v.manualBasis or v.preferredBasis then
            local other = v.basis == "unit" and "starting" or "unit"
            local alternatives = A.PriceHistory(key, v.seconds, other, v.includePartial, v.chartRows)
            for _, p in ipairs(alternatives) do
                if priced(p) then
                    local hint = other == "starting" and "Choose Catalogue starting to see saved starting prices."
                        or "Choose Unit asks to see saved per-item prices."
                    empty = pending and hint or (empty .. "\n" .. hint)
                    break
                end
            end
        end
    end
    v.legend:SetText((hourly and "Hourly averages" or "Daily averages (UTC)").."  |  Amber includes partial scans"
        ..(broker and ("  |  "..A.BrokerChartLabel.." market value") or "").."  |  Hover for sample counts.")
    lo,hi=nil,nil
    for _,p in ipairs(drawn) do
        if p.price then lo=math.min(lo or p.price,p.price);hi=math.max(hi or p.price,p.price) end
    end
    if hourly and n>0 and not lo and not broker then empty="Only daily averages are available. See the observations below." end
    v.empty:SetText(empty)
    local tMin=hourly and now-86400 or drawn[1] and drawn[1].at
    local tMax=hourly and now or drawn[#drawn] and drawn[#drawn].at
    lo,hi,tMin,tMax=A.BrokerChartBounds(broker,lo,hi,tMin,tMax)
    if not broker then A.DrawBrokerHistory(v.plot,nil) end
    if lo then
        local pad = math.max(1, (hi - lo) * .08, hi == lo and hi * .05 or 0)
        local yMin, yMax = math.max(0, lo - pad), hi + pad
        if tMin == tMax then tMin, tMax = tMin - 1, tMax + 1 end
        if broker then A.DrawBrokerHistory(v.plot,broker,tMin,tMax,yMin,yMax,916,220,0) end
        for i, fs in ipairs(v.yLabels) do fs:SetText(A.MoneyText(yMin + (yMax - yMin) * (i - 1) / 4)) end
        local stamp=hourly and "%m/%d %H:%M" or "!%m/%d"
        v.xLabels[1]:SetText(date(stamp,tMin));v.xLabels[2]:SetText(date(stamp,(tMin+tMax)/2));v.xLabels[3]:SetText(date(stamp,tMax))
        local previous, lineCount, dotCount = nil, 0, 0
        for _, p in ipairs(drawn) do
            if priced(p) then
                local x, y = (math.max(tMin,p.at) - tMin) / (tMax - tMin) * 916, (p.price - yMin) / (yMax - yMin) * 220
                local red, green, blue = A.ValueRGB(p.complete == false and "warning" or "value")
                if previous and not p.gap and type(v.plot.CreateLine) == "function" then
                    lineCount = lineCount + 1
                    local line = v.lines[lineCount] or v.plot:CreateLine(nil, "ARTWORK")
                    v.lines[lineCount] = line
                    line:SetThickness(2); line:SetTexture("Interface\\Buttons\\WHITE8X8"); line:SetVertexColor(red, green, blue, .7)
                    line:SetStartPoint("BOTTOMLEFT", v.plot, previous.x, previous.y); line:SetEndPoint("BOTTOMLEFT", v.plot, x, y); line:Show()
                end
                dotCount = dotCount + 1
                local dot = v.dots[dotCount]
                if not dot then
                    dot = CreateFrame("Button", nil, v.plot); dot:SetSize(8, 8)
                    dot.fill = dot:CreateTexture(nil, "OVERLAY"); dot.fill:SetAllPoints(dot)
                    dot:SetScript("OnEnter", pointTooltip); dot:SetScript("OnLeave", function() GameTooltip:Hide() end)
                    v.dots[dotCount] = dot
                end
                dot:ClearAllPoints(); dot:SetPoint("CENTER", v.plot, "BOTTOMLEFT", x, y)
                dot.data = p; dot.fill:SetColorTexture(red, green, blue, 1); dot:Show()
                previous = not p.gap and {x = x, y = y} or nil
            else previous = nil end
        end
    else
        for _, fs in ipairs(v.yLabels) do fs:SetText("") end
        for _, fs in ipairs(v.xLabels) do fs:SetText("") end
    end
    A.LayoutHistoryRows()
    v.offset = math.max(0, math.min(v.offset or 0, math.max(0, #points - v.observationPageSize)))
    for i, display in ipairs(v.observations) do
        local p = i<=v.observationPageSize and points[#points - v.offset - i + 1] or nil; display.data = p
        if p then
            local values = {date("%m/%d/%Y %H:%M:%S", p.at), A.MoneyText(priced(p) and p.price or nil,"value","No priced offer"),
                tostring(p.quantity or "--"), p.source or "Observation", p.scanID and ("#" .. p.scanID .. " " .. (p.status or "")) or "Live / legacy"}
            for j, text in ipairs(values) do A.UpdateText(display.cells[j],text) end
            display:Show()
        else display:Hide() end
    end
    v.count:SetText(pending and #points == 0 and "" or string.format("Newest first | %d-%d / %d SWMG observations", #points > 0 and v.offset + 1 or 0, math.min(#points, v.offset + v.observationPageSize), #points))
    v.prev:SetEnabled(v.offset > 0); v.next:SetEnabled(v.offset + v.observationPageSize < #points)
    v.revision = (A.archiveRevision or 0) + (A.historyRevision or 0)
end
function A.ShowPriceHistory(row, de)
    if not row or not row.key or not A.suite then return end
    A.BuildHistoryUI(A.suite)
    local v = A.suite.itemView
    v.back:SetText(A.suite.tab == "Selling" and "Back to Selling" or "Back to results")
    v.item = {key = M.CopyKey(row.key), name = row.name or (row.item and row.item.name), link = row.link or (row.item and row.item.link) or (row.recipe and row.recipe.link)}
    local preferred=A.ViewChoice("historyBasis")
    v.offset,v.basis=0,preferred or "unit";v.includePartial=A.ViewChoice("historyPartial",true)
    v.preferredBasis,v.manualBasis=preferred,nil
    v.de:SetShown(de == true); showHistoryBody("item"); A.RenderHistoryChart()
end
function A.LayoutHistoryRows()
    local v=A.suite and A.suite.itemView;if not v or not v.EnsureObservations then return false end
    local extra=A.CanvasExtraHeight(A.suite)
    local observations=math.min(80,5+math.floor(extra/21))
    local logs=math.min(80,12+math.floor(extra/30))
    local changed=v.mode=="log" and v.logPageSize~=logs or v.mode~="log" and v.observationPageSize~=observations
    v.observationPageSize,v.logPageSize=observations,logs
    if v.mode=="log" then v:EnsureLogRows(logs)else v:EnsureObservations(observations)end
    if v.layoutExtra~=extra then
        v.layoutExtra=extra;v:SetHeight(580+extra)
        for _,cell in ipairs({{v.prev,4,-550},{v.next,42,-550},{v.count,90,-554},
            {v.logDetail,4,-466},{v.logCount,4,-520},{v.logPrev,4,-550},{v.logNext,42,-550},{v.loadScan,820,-550}})do
            cell[1]:ClearAllPoints();cell[1]:SetPoint("TOPLEFT",cell[2],cell[3]-extra)
        end
    end
    return changed
end
function A.RenderScanLog()
    local v = A.suite.itemView;A.LayoutHistoryRows()
    v.logData = A.ScanLog(); v.logOffset = math.max(0, math.min(v.logOffset or 0, math.max(0, #v.logData - v.logPageSize)))
    for i, display in ipairs(v.logRows) do
        local record = i<=v.logPageSize and v.logData[v.logOffset + i] or nil; display.data = record
        if record then
            local meta = record.meta
            local values = {(v.logSelected == A.ScanIdentity(record) and "> #" or "#") .. record.id .. " " .. A.CharacterLabel(record.ownerScope or M.scope) .. " " .. date("%m/%d %H:%M", meta.startedAt), meta.status or "Partial",
                meta.method or "legacy", tostring(meta.marketCount or A.ArchiveCount(record, "market")), tostring(meta.checked or 0), tostring(meta.skipped or 0)}
            for j, text in ipairs(values) do A.UpdateText(display.cells[j],text) end
            display:Show()
        else display:Hide() end
    end
    v.logCount:SetText(string.format("%d saved scans | %d-%d | Retained for 90 days. WoW writes to disk on logout / reload.", #v.logData,
        #v.logData > 0 and v.logOffset + 1 or 0, math.min(#v.logData, v.logOffset + v.logPageSize)))
    v.loadScan:SetEnabled(v.logSelected ~= nil and not A.Scanner:Busy() and not M:Busy() and not M.pending)
    v.logPrev:SetEnabled(v.logOffset > 0); v.logNext:SetEnabled(v.logOffset + v.logPageSize < #v.logData)
    v.revision = (A.archiveRevision or 0) + (A.historyRevision or 0)
end
function A.ShowScanLog()
    A.BuildHistoryUI(A.suite)
    local v = A.suite.itemView
    v.back:SetText("Back to results")
    v.title:SetText("Scan log"); v.caption:SetText("Complete, partial and interrupted scans are archived separately. Select one to inspect or reload it.")
    v.de:Hide(); v.logOffset, v.logSelected = 0, nil; v.logDetail:SetText("Select a saved scan. Reloading a snapshot does not change or delete its archive.")
    showHistoryBody("log"); A.RenderScanLog()
end
function A.BuildHistoryUI(f)
    if f.itemView then return end
    local v = CreateFrame("Frame", nil, f); f.itemView = v
    v:SetPoint("TOPLEFT", 20, -70); v:SetSize(1040, 580)
    v.title = historyLabel(v, "", 4, 0, 700, 25)
    v.caption = historyLabel(v, "", 4, -30, 1020)
    v.back = historyButton(v, "Back to results", 875, -1, 150, function() A.HideItemHistory() end)
    v.de = historyButton(v, "DE breakdown", 715, -1, 150, function() A.HideItemHistory() end)
    v.pricePanel = CreateFrame("Frame", nil, v); v.pricePanel:SetAllPoints(v)
    v.logPanel = CreateFrame("Frame", nil, v); v.logPanel:SetAllPoints(v)
    local p = v.pricePanel
    v.includePartial, v.lines, v.dots = true, {}, {}
    v.facts=historyLabel(p,"",4,-46,1020,18)
    v.range=historyButton(p,"90 days",4,-65,103,function()
        A.ChoiceMenu(v,v.range,A.RangeChoices(true),v.seconds and v.seconds/86400 or 90,function(days)
            v.seconds=days~=90 and days*86400 or nil;v.offset=0;A.RenderHistoryChart()
        end,"ForeverHistoryChoices")
    end);A.MarkDropdown(v.range)
    v.brokerMarket=historyButton(p,"Open BBB Market",115,-65,145,function()
        local row=v.item
        local command=_G.SlashCmdList and _G.SlashCmdList.ACECONSOLE_BBB
        if row and type(command)=="function" and _G.SLASH_ACECONSOLE_BBB1=="/bbb" then
            local name=A.ResolveName(row.key,row.link,row.name)
            if name then command("market "..name) end
        end
    end)
    v.basisButton = historyButton(p, "Unit asks", 270, -65, 165, function()
        A.ChoiceMenu(v,v.basisButton,{{text="Automatic",value="auto"},{text="Unit asks",value="unit"},{text="Catalogue starting",value="starting"}},v.preferredBasis or "auto",function(value)
            v.manualBasis=value~="auto"
            v.preferredBasis=v.manualBasis and value or nil
            v.basis=v.preferredBasis or "unit"
            A.SaveViewChoice("historyBasis",v.preferredBasis);v.offset=0;A.RenderHistoryChart()
        end,"ForeverHistoryChoices")
    end)
    A.MarkDropdown(v.basisButton)
    v.partialButton = historyButton(p, "Partial scans: shown", 445, -65, 190, function()
        A.ChoiceMenu(v,v.partialButton,{{text="Include partial scans",value=true},{text="Complete scans only",value=false}},v.includePartial==true,function(value)
            v.includePartial=value;A.SaveViewChoice("historyPartial",value);v.offset=0;A.RenderHistoryChart()
        end,"ForeverHistoryChoices")
    end)
    A.MarkDropdown(v.partialButton)
    v.brokerLink=historyButton(p,"BBB item link",645,-65,163,function()
        A.CopyBrokerItemLink(v,v.caption,v.item)
    end)
    A.HelpTip(v.brokerLink,"Booty Bay Broker item page","Click, then press Ctrl+C to copy the WoW Forever link. The website has the full report and a ruleset selector.")
    v.openListings = historyButton(p, A.ActionText.listings, 820, -65, 205, function()
        if not v.item then return end
        local item = v.item; A.VisitShopping(); M:OpenListings(item)
    end)
    v.stats = historyLabel(p, "", 4, -98, 1020)
    v.plot = CreateFrame("Frame", nil, p); v.plot:SetPoint("TOPLEFT", 92, -130); v.plot:SetSize(916, 220)
    v.yLabels, v.xLabels = {}, {}
    for i = 1, 5 do
        local y = (i - 1) * 55
        local line = v.plot:CreateTexture(nil, "BACKGROUND"); line:SetColorTexture(1, 1, 1, .12)
        line:SetSize(916, 1); line:SetPoint("BOTTOMLEFT", 0, y)
        local fs = historyLabel(p, "", 0, -342 + y, 82); fs:SetJustifyH("RIGHT"); v.yLabels[i] = fs
    end
    for i = 1, 3 do v.xLabels[i] = historyLabel(p, "", 92 + (i - 1) * 365, -359, 185) end
    v.empty = historyLabel(v.plot, "", 70, -75, 780, 75)
    v.legend = historyLabel(p, "", 4, -388, 1020, 24)
    v.observations = {}
    local cols = {{"Observed", 0, 220}, {"Price", 225, 170}, {"Supply", 400, 80}, {"Source", 485, 265}, {"Scan", 755, 265}}
    for _, c in ipairs(cols) do historyLabel(p, c[1], 4 + c[2], -414, c[3]) end
    local observationParent=p
    function v:EnsureObservations(count)
    for i = #self.observations+1, count do
        local row = CreateFrame("Button", nil, observationParent); row:SetPoint("TOPLEFT", 4, -436 - (i - 1) * 21); row:SetSize(1020, 20); row.cells = {}
        for j, c in ipairs(cols) do row.cells[j] = historyLabel(row, "", c[2], -1, c[3], 19) end
        row:SetScript("OnEnter", pointTooltip); row:SetScript("OnLeave", function() GameTooltip:Hide() end); v.observations[i] = row
    end
    end
    v:EnsureObservations(5)
    v.prev = historyButton(p, "<", 4, -550, 32, function() v.offset = math.max(0, v.offset - v.observationPageSize); A.RenderHistoryChart() end)
    v.next = historyButton(p, ">", 42, -550, 32, function() v.offset = v.offset + v.observationPageSize; A.RenderHistoryChart() end)
    v.count = historyLabel(p, "", 90, -554, 935)
    p = v.logPanel; v.logRows = {}
    local logCols = {{"Scan / started", 0, 310}, {"Status", 315, 145}, {"Mode", 465, 145}, {"Variants", 615, 125}, {"Checked", 745, 125}, {"Skipped", 875, 140}}
    for _, c in ipairs(logCols) do historyLabel(p, c[1], 4 + c[2], -65, c[3]) end
    local logParent=p
    function v:EnsureLogRows(count)
    for i = #self.logRows+1, count do
        local row = CreateFrame("Button", nil, logParent); row:SetPoint("TOPLEFT", 4, -92 - (i - 1) * 30); row:SetSize(1020, 28); row.cells = {}
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        for j, c in ipairs(logCols) do row.cells[j] = historyLabel(row, "", c[2], -4, c[3]) end
        row:SetScript("OnClick", function(self)
            local record = self.data; if not record then return end
            v.logSelected = A.ScanIdentity(record)
            v.logDetail:SetText(string.format("Scan #%d | %s | %d DE listings retained | %s\nReloading restores its recorded prices and offers; it does not refresh live availability.",
                record.id, record.meta.status or "Partial", A.ArchiveCount(record, "offers"), record.meta.reason or "No interruption recorded"))
            A.RenderScanLog()
        end)
        v.logRows[i] = row
    end
    end
    v:EnsureLogRows(12)
    v.logDetail = historyLabel(p, "", 4, -466, 1015, 48)
    v.logCount = historyLabel(p, "", 4, -520, 1020)
    v.logPrev = historyButton(p, "<", 4, -550, 32, function() v.logOffset = math.max(0, v.logOffset - v.logPageSize); A.RenderScanLog() end)
    v.logNext = historyButton(p, ">", 42, -550, 32, function() v.logOffset = v.logOffset + v.logPageSize; A.RenderScanLog() end)
    v.loadScan = historyButton(p, "Load selected scan", 820, -550, 205, function()
        if v.logSelected and A.LoadArchivedScan(v.logSelected) then A.HideItemHistory(true); A.OpenSuite("Scan")
        else v.logDetail:SetText("Cannot load this scan while a task is running, or if it belongs to a different client interface.") end
    end)
    v:Hide()
end
