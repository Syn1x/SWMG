local _, A = ...
local M = A.Market
function A.DefaultPostDuration()
    return A.ViewChoice("duration",1) -- The auction API uses index 1 for two hours.
end
function A.SellProfile(key)
    return A.FeatureState().profiles[A.Key(key)] or (A.Profession and A.Profession:GroupProfile(key)) or {floor = 0, duration = A.DefaultPostDuration()}
end
function A.SaveSellProfile(row, quantity, price, floor, duration)
    if not row or not row.key or not quantity or quantity < 1 or quantity > 100000 or quantity ~= math.floor(quantity)
        or not floor or floor ~= floor or floor < 0 or floor > 1e12 or not duration or duration ~= math.floor(duration) or duration < 1 or duration > 3
        or (price and (price ~= price or price <= 0 or price > 1e12)) then return false end
    A.FeatureState().profiles[A.Key(row.key)] = {quantity = quantity, price = price, floor = floor, duration = duration}
    return true
end
-- Ordinary selection follows available stock. Explicit quantities (manual,
-- saved queue or repost) remain fixed until another item is selected.
function A.SetSellQuantity(quantity, automatic)
    local f=A.suite;local row=f.selected;local text=tostring(quantity)
    f.sellAutoQuantity=automatic and row and {key=A.Key(row.key),group=row.sellGroup,bag=row.bag,slot=row.slot,text=text} or nil
    f.sellQty:SetText(text)
end
function A.SyncSellQuantity(row, clamp)
    local f=A.suite;if not row or not f or not f.sellQty then return end
    local auto=f.sellAutoQuantity;local text=f.sellQty:GetText()
    local quantity=row.commodity and row.quantity or 1
    local same=auto and (auto.group and auto.group==row.sellGroup
        or not auto.group and not row.sellGroup and auto.bag==row.bag and auto.slot==row.slot)
    if same and auto.key==A.Key(row.key) and auto.text==text then
        if text~=tostring(quantity) then A.SetSellQuantity(quantity,true) end
    else
        f.sellAutoQuantity=nil
        if clamp and tonumber(text) and tonumber(text)>quantity then A.SetSellQuantity(quantity,false) end
    end
end
function A.ApplySellProfile(row)
    local f, profile = A.suite, A.SellProfile(row.key)
    A.SetSellQuantity(row.commodity and row.quantity or 1,true)
    f.sellPrice:SetCopper(profile.price)
    if f.sellFloor then f.sellFloor:SetCopper(profile.floor or 0) end
    local batch = (row == A.sellQueueCurrent or A.SellSelectionEntry(row)) and A.SellSelection()
    f.durationIndex = batch and batch.duration or profile.duration or A.DefaultPostDuration()
    f.duration:SetText("Duration: " .. ({2, 8, 24})[f.durationIndex] .. "h")
    -- Selecting a bag item never sends a price query, including old profiles
    -- with autoCompetitors enabled. Check competitors is an explicit action.
    local estimate=A.MarketEstimate(row.key)
    row.price,row.seen,row.savedEstimate,row.livePriceAt=estimate.price,estimate.at,true,nil
    if not profile.price and estimate.price then f.sellPrice:SetCopper(estimate.price) end
end
function A.SaveDealRule(name, query, percent, maximum, target)
    if not name or name == "" or #name > 50 or not percent or percent ~= percent or percent <= 0 or percent > 100
        or not maximum or maximum ~= maximum or maximum < 0 or maximum > 1e12 or not target or target < 0 or target > 100000 or target ~= math.floor(target) then return false end
    A.FeatureState().rules[name] = {name = name, query = (query or ""):lower(), percent = percent, maximum = maximum, target = target}
    A.dealCache = nil
    A.dealJob = nil
    return true
end
function A.FindDeals(defer)
    if A.HistoryPending() then return {} end
    local market,pending=A.SavedMarketRows();if pending then return {} end
    local revision = A.AnalyticsRevision()
    if A.dealCache and A.dealCache.revision == revision and A.dealCache.market == market then return A.dealCache.rows end
    local rules = A.FeatureState().rules
    if not next(rules) then A.dealJob = nil; return {} end
    if not A.dealJob or A.dealJob.revision ~= revision or A.dealJob.market ~= market then
        A.dealJob = {revision = revision, market = market, rows = {}, rules = rules, index = 1}
    end
    if not defer then A.DealWork(A.WorkBudget(32, 2)) end
    return A.dealCache and A.dealCache.revision == revision and A.dealCache.market == market and A.dealCache.rows or {}
end
function A.DealWork(budget)
    local job = A.dealJob; if not job then return end
    if job.market ~= A.SavedMarketRows() or job.revision ~= A.AnalyticsRevision() or job.rules ~= A.FeatureState().rules then A.dealJob = nil; return end
    if A.HistoryPending() then return end
    local rows, rules = job.rows, job.rules
    while job.index <= #(job.market or {}) and budget() do
        local row = job.market[job.index]; job.index = job.index + 1; A.backgroundWorked = true
        local quote=A.MarketEstimate(row.key)
        local price=not A.savedMarketIndex and row.checked and row.price or quote.price
        if price and price > 0 and A.QualityPrice(row.key,quote.at or row.seen,quote.complete) then
            local label = A.CachedItemName(row.key, row.link, row.name) or ""
            local stats = A.PriceStats(row.key)
            for name, rule in pairs(rules) do
                if rule.query == "" or rule.query == tostring(row.key.itemID) or label:lower():find(rule.query, 1, true) then
                    local stock = A.InventoryCount(row.key, A.Option("includeAlts"))
                    local wanted = rule.target > 0 and math.max(0, rule.target - stock) or 1
                    local limit = stats.median30 and stats.median30 * rule.percent / 100
                    if limit and rule.maximum > 0 then limit = math.min(limit, rule.maximum) end
                    if wanted > 0 and limit and stats.days >= 3 and time() - (quote.at or row.seen or 0) <= 86400 and price <= limit then
                        rows[#rows + 1] = {key = row.key, name = label, link = row.link, quantity = wanted, stock = stock,
                            price = price, maximum = math.floor(limit), seen = quote.at or row.seen,savedEstimate=true,
                            discount = (1 - price / stats.median30) * 100, rule = name, supply = row.quantity,
                            status = A.BudgetAllows(price * wanted) and "Saved estimate; verify listings" or "Over remaining budget"}
                    end
                end
            end
        end
    end
    if job.index > #(job.market or {}) then
        table.sort(rows, function(a, b) return a.discount > b.discount end)
        A.dealCache = {revision = job.revision, market = job.market, rows = rows}; A.dealJob = nil
    end
end
function A.CheckDealAlerts()
    if not A.Option("alerts") or not A.snapshot or not A.snapshot.complete then return end
    if A.HistoryPending() then A.pendingDealAlerts = true; return end
    local deals = A.FindDeals()
    if A.dealJob then A.pendingDealAlerts = true; return end
    A.alertedDeals = A.alertedDeals or {}
    local count = 0
    for _, row in ipairs(deals) do
        local k = row.rule .. "/" .. A.Key(row.key)
        local previous = A.alertedDeals[k]
        if not previous or previous.price ~= row.price or time() - previous.at >= 3600 then
            A.alertedDeals[k] = {price = row.price, at = time()}; count = count + 1
        end
    end
    if count > 0 then
        A.Print(count .. " saved-search deals found. Open the Deals tab to review them.")
        if A.Option("alertSound") and PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
    end
end
function A.TableSortValue(row, field)
    if field == "name" then return (row.name or ""):lower() end
    if field == "itemsAhead" then return M:ItemsAhead(row) end
    if field == "coverage" then return row.checked and (row.bulk and 2 or 1) or 0 end
    if field == "priceSource" then return row.savedEstimate and "saved" or "live" end
    if field == "bag" then return (row.bag or 0) * 100 + (row.slot or 0) end
    local value=row[field]
    if type(value)=="boolean" then return value and 1 or 0 end
    if type(value)=="string" then return value:lower() end
    return tonumber(value)
end
local function activeAuctionsFirst(rows)
    local lastRank,needsSort
    for _,row in ipairs(rows) do
        if row.sold then
            local rank=row.soldOrder or 0
            if lastRank and rank>lastRank then needsSort=true;break end
            lastRank=rank
        elseif lastRank then needsSort=true;break end
    end
    if not needsSort then return rows end
    -- Leave the source list and active column order intact for cancellation.
    local grouped,sold,position={},{},{}
    for index,row in ipairs(rows) do
        if row.sold then
            sold[#sold+1]=row
            position[row]=index
        else grouped[#grouped+1]=row end
    end
    table.sort(sold,function(a,b)
        local ar,br=a.soldOrder or 0,b.soldOrder or 0
        if ar~=br then return ar>br end
        return position[a]<position[b]
    end)
    for _,row in ipairs(sold) do grouped[#grouped+1]=row end
    return grouped
end
A.SellingGroupHeaders = {alchemy = "Alchemy", itemType = "Item type", postingGroup = "Selling group"}

local function sellingGroupValues(rows, field, alchemy)
    local values, names, assigned = {}, {}, {}
    if field == "postingGroup" then
        for name, group in pairs(A.Profession:State().sellGroups) do
            for key in pairs(group.items) do assigned[key] = name end
        end
    end
    for _, row in ipairs(rows) do
        names[row] = (A.CachedItemName(row.key, row.link, row.name) or row.name or ""):lower()
        if alchemy then
            local role = alchemy[row.key.itemID]
            row.sellGroupLabel = A.AlchemySaleLabels[role] or "Other"
            values[row] = role
        elseif field == "postingGroup" then
            local group = assigned[A.Key(row.key)]
            row.sellGroupLabel = group or "Ungrouped"
            values[row] = group and group:lower()
        else
            if not row.sellTypeKey and C_Item.GetItemInfoInstant then
                local _, class, subtype = C_Item.GetItemInfoInstant(row.key.itemID)
                if class and class ~= "" then
                    row.sellTypeLabel = subtype and subtype ~= "" and subtype or class
                    row.sellTypeKey = class:lower() .. "\t" .. row.sellTypeLabel:lower()
                end
            end
            row.sellGroupLabel = row.sellTypeLabel or "Unclassified"
            values[row] = row.sellTypeKey
        end
    end
    return values, names
end

function A.SortTableRows(tab, rows)
    if tab=="Crafting" and A.FavorRecipeView() then tab="FavorRecipes" end
    local order = A.FeatureState().sorts[tab]
    if not order then return tab=="My Auctions" and activeAuctionsFirst(rows) or rows end
    local grouped = tab == "Selling" and A.SellingGroupHeaders[order.field]
    local alchemy = grouped and order.field == "alchemy" and A.Profession:SellingAlchemyRoles() or nil
    local revision
    if alchemy then revision = A.itemNameRevision or 0
    elseif grouped then
        revision = table.concat({A.itemNameRevision or 0, order.field == "postingGroup" and A.Profession.revision or A.itemDataRevision or 0}, ":")
    else
        revision = table.concat({A.PriceRevision(), A.itemNameRevision or 0}, ":")
    end
    A.sortedTables = A.sortedTables or {}
    local cache = A.sortedTables[tab]
    -- Saved catalogue results are replaced when a search completes. Live
    -- offers and editable shopping lists still sort from their current values.
    local reusable = grouped or tab == "Ledger" or tab == "SaleHistory" or tab == "Scan" or tab == "History" or tab=="VendorFlips" or tab=="Crafting" or tab=="FavorRecipes" or tab=="Performance" or tab == "Shopping" and A.Market.view=="savedCatalogue"
        or tab=="Deals" and A.DealMode()=="Vendor bargains"
    if reusable and cache and cache.source == rows and cache.count == #rows and cache.field == order.field
        and cache.descending == order.descending and cache.revision == revision and cache.alchemy == alchemy then return cache.rows end
    local started = A.Milliseconds()
    local sorted = {}; for i, row in ipairs(rows) do sorted[i] = row end
    local values, keys, names = {}, {}, nil
    if grouped then values, names = sellingGroupValues(sorted, order.field, alchemy)
    else
        for _,row in ipairs(sorted) do values[row]=A.TableSortValue(row,order.field) end
    end
    table.sort(sorted, function(a, b)
        local av, bv = values[a], values[b]
        if av == bv then
            if names and names[a] ~= names[b] then return names[a] < names[b] end
            if tab == "Selling" then
                if a.bag ~= b.bag then return (a.bag or 0) < (b.bag or 0) end
                return (a.slot or 0) < (b.slot or 0)
            end
            if av == nil then return false end
            keys[a]=keys[a] or A.Key(a.key); keys[b]=keys[b] or A.Key(b.key)
            return keys[a] < keys[b]
        end
        if av == nil then return false end
        if bv == nil then return true end
        if order.descending then return av > bv end
        return av < bv
    end)
    if reusable then A.sortedTables[tab] = {source = rows, count = #rows, field = order.field, descending = order.descending, revision = revision, alchemy = alchemy, rows = sorted} end
    A.RecordTiming("Table sort", started)
    return tab=="My Auctions" and activeAuctionsFirst(sorted) or sorted
end
function A.ToggleTableSort(tab, field)
    if tab == "Selling" and (M.pending or M:Busy() or A.Scanner:Busy()) then return end
    if tab=="Crafting" and A.FavorRecipeView() then tab="FavorRecipes" end
    local sorts = A.FeatureState().sorts
    local old = sorts[tab]
    sorts[tab] = {field = field, descending = old and old.field == field and not old.descending or false}
    if A.suite then A.suite.offset = 0; A.RefreshSuite() end
end
