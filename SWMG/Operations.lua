local _, A = ...
local M = A.Market
function A.DefaultPostDuration()
    return A.ViewChoice("duration",1) -- The auction API uses index 1 for two hours.
end
function A.SellProfile(key)
    return A.FeatureState().profiles[A.Key(key)] or (A.Profession and A.Profession:GroupProfile(key)) or {floor = 0, duration = A.DefaultPostDuration()}
end
function A.SaveSellProfile(row, quantity, price, floor, duration, fromPost)
    if not row or not row.key or not quantity or quantity < 1 or quantity > 100000 or quantity ~= math.floor(quantity)
        or not floor or floor ~= floor or floor < 0 or floor > 1e12 or not duration or duration ~= math.floor(duration) or duration < 1 or duration > 3
        or (price and (price ~= price or price <= 0 or price > 1e12)) then return false end
    local profiles, key = A.FeatureState().profiles, A.Key(row.key)
    -- Posting remembers the last price and floor. Only Save item settings
    -- makes a duration override, which also survives a different batch duration.
    local previous = profiles[key]
    local fixed = not fromPost or (previous and previous.fixedDuration)
    if fromPost and fixed then duration = previous.duration end
    profiles[key] = {quantity = quantity, price = price, floor = floor, duration = duration, fixedDuration = fixed}
    return true
end
function A.SellOneOnly()
    return A.ViewChoice("sellOneOnly",false)
end
local function defaultQuantity(row)
    return row and row.commodity and not A.SellOneOnly() and row.quantity or 1
end
-- Automatic quantities track bag changes. One only also overrides manual drafts.
function A.SetSellQuantity(quantity, automatic)
    if A.SellOneOnly() then quantity,automatic=1,true end
    local f=A.suite;local row=f.selected;local text=tostring(quantity)
    f.sellAutoQuantity=automatic and row and {key=A.Key(row.key),group=row.sellGroup,bag=row.bag,slot=row.slot,text=text} or nil
    f.sellQty:SetText(text)
end
function A.SetSellOneOnly(enabled)
    local f=A.suite
    if not f or f.tab~="Selling" or M.pending or M:Busy() or A.Scanner:Busy() then return end
    if not A.SaveViewChoice("sellOneOnly",enabled) then return end
    -- Retain prices and floors, but discard quantities from the previous mode.
    for _,entry in ipairs(A.SellSelection().entries) do
        if entry.draft then entry.draft.quantity=nil end
    end
    f.undercutCheck=nil
    f.sellQty:ClearFocus()
    A.SetSellQuantity(defaultQuantity(f.selected),true)
end
function A.SyncSellQuantity(row, clamp)
    local f=A.suite;if not row or not f or not f.sellQty then return end
    local auto=f.sellAutoQuantity;local text=f.sellQty:GetText()
    local quantity=defaultQuantity(row)
    local same=auto and (auto.group and auto.group==row.sellGroup
        or not auto.group and not row.sellGroup and auto.bag==row.bag and auto.slot==row.slot)
    if A.SellOneOnly() or same and auto.key==A.Key(row.key) and auto.text==text then
        if text~=tostring(quantity) then A.SetSellQuantity(quantity,true) end
    else
        f.sellAutoQuantity=nil
        if clamp and tonumber(text) and tonumber(text)>quantity then A.SetSellQuantity(quantity,false) end
    end
end
function A.UpdateSavedSellPrice(row)
    local f=A.suite
    local quote=A.MarketEstimate(row.key)
    if not row.livePriceAt or not quote.pending and quote.at and quote.at>row.livePriceAt then
        row.price,row.seen,row.savedEstimate,row.livePriceAt=quote.price,quote.at,true,nil
    end
    if A.SameRow(f.waitingSellPrice,row) and (row.livePriceAt or not quote.pending) then
        f.waitingSellPrice=nil
        if row.price and A.SameRow(f.selected,row) then f.sellPrice:SetCopper(row.price) end
    end
end
function A.ApplySellProfile(row)
    local f, profile = A.suite, A.SellProfile(row.key)
    A.SetSellQuantity(defaultQuantity(row),true)
    f.waitingSellPrice=nil
    f.sellPrice:SetCopper(profile.price)
    if f.sellFloor then f.sellFloor:SetCopper(profile.floor or 0) end
    local batch = A.SellSelectionEntry(row) and A.SellSelection()
    -- Older profiles stored the last posting duration even for routine posts.
    -- Don't let that history override the character's duration on selection.
    local duration = batch and batch.duration or profile.fixedDuration and profile.duration
    if not duration then
        local group = A.Profession and A.Profession:GroupFor(row.key)
        duration = group and group.duration or A.DefaultPostDuration()
    end
    f.durationIndex = duration
    f.duration:SetText("Duration: " .. ({2, 8, 24})[f.durationIndex] .. "h")
    -- Selecting a bag item never sends a price query, including old profiles
    -- with autoCompetitors enabled. Check competitors is an explicit action.
    if not profile.price then f.waitingSellPrice=row end
    A.UpdateSavedSellPrice(row)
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
    local rules = A.FeatureState().rules
    if not next(rules) then A.dealJob = nil; return {},false end
    if A.CurrentPricesPending() then return {},true end
    local market,pending=A.SavedMarketRows();if pending then return {},true end
    local revision = A.AnalyticsRevision()
    local cache=A.dealCache
    if cache and cache.revision==revision and cache.market==market then return cache.rows,cache.pendingPrices end
    if not A.dealJob or A.dealJob.revision ~= revision or A.dealJob.market ~= market then
        A.dealJob = {revision = revision, market = market, rows = {}, rules = rules, index = 1}
    end
    if not defer then A.DealWork(A.WorkBudget(32, 2)) end
    cache=A.dealCache
    if cache and cache.revision==revision and cache.market==market then return cache.rows,cache.pendingPrices end
    return {},true
end
local function checkDealRules(job,row)
    local label=A.CachedItemName(row.key,row.link,row.name) or ""
    local id,search=tostring(row.key.itemID),label:lower()
    local quote,price,at,stock,stats
    for name,rule in pairs(job.rules) do
        if rule.query=="" or rule.query==id or search:find(rule.query,1,true) then
            if not quote then
                quote=A.MarketEstimate(row.key)
                price=not A.savedMarketIndex and row.checked and row.price or quote.price
                at=quote.at or row.seen
                if quote.pending then job.pendingPrices=true;return end
                if not price or price<=0 or not at or time()-at>86400 then return end
            end
            if rule.maximum==0 or price<=rule.maximum then
                stock=stock or A.InventoryCount(row.key,A.Option("includeAlts"))
                local wanted=rule.target>0 and math.max(0,rule.target-stock) or 1
                if wanted>0 then
                    stats=stats or A.PriceStats(row.key)
                    if stats.pending then
                        A.RequestItemHistory(row.key,false);job.pendingPrices=true;return
                    end
                    if stats.days<3 or not stats.median30 or not A.QualityPrice(row.key,at,quote.complete) then return end
                    local limit=stats.median30*rule.percent/100
                    if rule.maximum>0 then limit=math.min(limit,rule.maximum) end
                    if price<=limit then
                        job.rows[#job.rows+1]={key=row.key,name=label,link=row.link,quantity=wanted,stock=stock,
                            price=price,maximum=math.floor(limit),seen=at,savedEstimate=true,
                            discount=(1-price/stats.median30)*100,rule=name,supply=row.quantity,
                            status=A.BudgetAllows(price*wanted) and "Saved estimate; verify listings" or "Over remaining budget"}
                    end
                end
            end
        end
    end
end
function A.DealWork(budget)
    local job = A.dealJob; if not job then return end
    if job.market ~= A.SavedMarketRows() or job.revision ~= A.AnalyticsRevision() or job.rules ~= A.FeatureState().rules then A.dealJob = nil; return end
    while job.index<=#job.market and budget() do
        checkDealRules(job,job.market[job.index])
        job.index=job.index+1;A.backgroundWorked=true
    end
    if job.index>#job.market then
        table.sort(job.rows,function(a,b) return a.discount>b.discount end)
        A.dealCache={revision=job.revision,market=job.market,rows=job.rows,pendingPrices=job.pendingPrices==true}
        A.dealJob=nil
    end
end
function A.CheckDealAlerts()
    if not A.Option("alerts") or not A.snapshot or not A.snapshot.complete then return end
    local deals,pending=A.FindDeals()
    if pending then A.pendingDealAlerts=true;return end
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
function A.TableSortValue(row, field, tab)
    if field=="total" and tab=="Shopping" and M.view=="offers" and M.result and M.result.individualListings then
        return A.ShoppingLevelTotal(row)
    end
    if field=="quantity" and row.listedQuantity then return row.listedQuantity end
    if field == "name" then return (row.name or ""):lower() end
    if field == "hasPrice" then return row.price and 1 or 0 end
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
            local role = A.Profession:SellingAlchemyRole(alchemy, row.key.itemID)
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

local buyoutFirst={field="shoppingBuyout",descending=false}
local buyoutLast={field="shoppingBuyout",descending=true}
local unitFirst={field="price",descending=false}
function A.ShoppingSortOrder(order)
    local field=order and order.field
    if M.view=="offers" and M.result and M.result.priceGroups and M.result.priceGroups.gear then
        if field=="price" or field=="seller" or field=="gearStatus" or field=="name" or field=="quantity" then return order end
        return unitFirst
    end
    if field=="name" or field=="quantity" or field=="seen" then return order end
    if M.view=="offers" then
        if field=="total" or field=="price" then return order end
        return unitFirst
    end
    if field=="shoppingBuyout" then return order end
    if M.view=="savedCatalogue" and not A.ahOpen and field=="price" then return order end
    local catalogue=M.view=="savedCatalogue" or M.view=="catalogue"
    if catalogue and field=="shoppingBid" or not catalogue and field=="maximum" then return order end
    -- Migrate the old catalogue price sort without changing its direction.
    return field=="price" and order.descending and buyoutLast or buyoutFirst
end

function A.SortTableRows(tab, rows)
    if tab=="Shopping" and #rows<2 then return rows end
    if tab=="Crafting" and A.FavorRecipeView() then tab="FavorRecipes" end
    local order = A.FeatureState().sorts[tab]
    if tab=="Shopping" then order=A.ShoppingSortOrder(order) end
    if not order then return tab=="My Auctions" and activeAuctionsFirst(rows) or rows end
    local grouped = tab == "Selling" and A.SellingGroupHeaders[order.field]
    local alchemy = grouped and order.field == "alchemy" and A.Profession:SellingAlchemyRoles() or nil
    local revision
    if grouped then
        revision = table.concat({A.itemNameRevision or 0, order.field == "postingGroup" and A.Profession.revision or A.itemDataRevision or 0}, ":")
    else
        revision = table.concat({A.PriceRevision(), A.itemNameRevision or 0}, ":")
    end
    A.sortedTables = A.sortedTables or {}
    local cache = A.sortedTables[tab]
    -- Completed price-level views are replaced on refresh. Keep editable
    -- shopping lists and the underlying individual stack rows uncached.
    local offers=tab=="Shopping" and M.view=="offers" and M.result
    local reusable = grouped or tab == "Ledger" or tab == "SaleHistory" or tab == "Scan" or tab == "History" or tab=="VendorFlips" or tab=="Crafting" or tab=="FavorRecipes" or tab=="Performance" or tab == "Shopping" and A.Market.view=="savedCatalogue"
        or offers and (offers.savedOnly or offers.priceGroups and rows==offers.priceGroups.tiers)
        or tab=="Deals" and A.DealMode()=="Vendor bargains"
    if reusable and cache and cache.source == rows and cache.count == #rows and cache.field == order.field
        and cache.descending == order.descending and cache.revision == revision and cache.alchemy == alchemy then return cache.rows end
    local started = A.Milliseconds()
    local sorted = {}; for i, row in ipairs(rows) do sorted[i] = row end
    local values, keys, names = {}, {}, nil
    if grouped then values, names = sellingGroupValues(sorted, order.field, alchemy)
    else
        for _,row in ipairs(sorted) do values[row]=A.TableSortValue(row,order.field,tab) end
    end
    table.sort(sorted, function(a, b)
        local av, bv = values[a], values[b]
        if av == bv then
            if a.gearIndex and b.gearIndex then
                if a.price~=b.price then return a.price<b.price end
                return a.gearIndex<b.gearIndex
            end
            if names and names[a] ~= names[b] then return names[a] < names[b] end
            if tab == "Selling" then
                if a.bag ~= b.bag then return (a.bag or 0) < (b.bag or 0) end
                return (a.slot or 0) < (b.slot or 0)
            end
            if av == nil and tab~="Shopping" then return false end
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
function A.ToggleTableSort(tab, field, displayedOrder)
    if tab == "Selling" and (M.pending or M:Busy() or A.Scanner:Busy()) then return end
    if tab=="Crafting" and A.FavorRecipeView() then tab="FavorRecipes" end
    local sorts = A.FeatureState().sorts
    local old = tab=="Shopping" and displayedOrder or sorts[tab] or displayedOrder
    local descending = tab=="SaleHistory" and field=="profit"
    if old and old.field==field then descending=not old.descending end
    sorts[tab] = {field = field, descending = descending}
    if A.suite then A.suite.offset = 0; A.RefreshSuite() end
end
