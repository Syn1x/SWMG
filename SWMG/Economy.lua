local _, A = ...
local defaults = {tooltips = true, lootRolls = true, learnDE = true, useLearned = true, minDESamples = 30,
    alerts = true, saleAlerts = true, saleSound = true, alertSound = false, autoCompetitors = false, conservative = true, craftSafePrices = false,
    uiScale = 1, fontSize = 13, farmTransparency = 20, glow = true, glowSpeed = 1, glowBrightness = 1, budget = 0, includeAlts = false}
A.OptionDefaults = defaults
A.OptionBounds = {uiScale = {.7, 1}, fontSize = {9, 18}, farmTransparency = {0, 100},
    glowSpeed = {.25, 3}, glowBrightness = {.1, 1}, minDESamples = {5, 1000}, budget = {0, 1e12}}
function A.InitFeatures()
    A.db.options = A.db.options or {}
    if not A.db.farmTransparencyMigrated then
        if A.db.options.farmTransparency == 80 then A.db.options.farmTransparency = defaults.farmTransparency end
        A.db.farmTransparencyMigrated = true
    end
    for k, value in pairs(defaults) do
        if type(A.db.options[k]) ~= type(value) then A.db.options[k] = value end
    end
    A.options = A.db.options
    for k, bounds in pairs(A.OptionBounds) do
        local n = A.options[k]
        A.options[k] = n == n and math.max(bounds[1], math.min(bounds[2], n)) or defaults[k]
    end
    A.options.farmTransparency = math.floor(A.options.farmTransparency + .5)
    A.options.fontSize = math.floor(A.options.fontSize + .5)
    A.ApplyFontSize()
    A.db.features = A.db.features or {}
    local scope = A.Market.scope
    A.db.features[scope] = A.db.features[scope] or {}
    A.features = A.db.features[scope]
    for _, name in ipairs({"profiles", "rules", "ledger", "learning", "recipes", "filters", "sorts", "mailSeen", "posts", "protected", "depth"}) do
        A.features[name] = A.features[name] or {}
    end
    A.features.nextLedgerID = A.features.nextLedgerID or 1
    -- Retire the removed purchase basket from every saved character scope.
    for _, state in pairs(A.db.features) do
        state.basket, state.nextBasketID = nil, nil
        if state.sorts then state.sorts.Basket = nil end
    end
    A.deSearch = A.features.filters.de or ""
    A.sortField = A.features.filters.deSort or "profit"
    A.scanMode=A.ViewChoice("scanMode")
    local list=A.ViewChoice("savedList","Default")
    if A.db.lists then A.Market.listName=A.db.lists[list] and list or "Default" end
    A.priceStatsCache, A.lastAuctionCache = {}, {}
end
function A.Option(name)
    if A.options and A.options[name] ~= nil then return A.options[name] end
    return defaults[name]
end
function A.FeatureState()
    if not A.db or not A.Market.scope then return end
    if not A.features or not A.db.features or A.db.features[A.Market.scope] ~= A.features then A.InitFeatures() end
    return A.features
end
local function shortName(value)return type(value)=="string" and #value>0 and #value<=80 end
local function reportScope(value)
    return value=="character" or value=="all" or value=="market"
        or type(value)=="string" and A.db.features and A.db.features[value]~=nil
end
local viewChoices={
    mageRequests={[true]=true,[false]=true},
    mageKeepInvite={[true]=true,[false]=true},
    mageAutoWater={[true]=true,[false]=true},
    mageAutoPortal={[true]=true,[false]=true},
    magePortalOrigin=function(value) return A.MageRequests.ValidOrigin(value) end,
    saleChatWindow=function(value)return type(value)=="number" and value==value and value>=0 and value<=50 and value==math.floor(value)end,
    scanMode={summary=true,bulk=true,detailed=true},craftDEAccess={["All recipes"]=true,["This character"]=true,["Known alts"]=true},
    recipeMode={All=true,Learned=true,Missing=true,Favorites=true},workbenchMode={bags=true,results=true},
    salesView={[true]=true,[false]=true},historyBasis={unit=true,starting=true},historyPartial={[true]=true,[false]=true},
    pnlMode={profit=true,cash=true},pnlChartStyle={daily=true,cumulative=true},pnlScope=reportScope,accountScope=reportScope,
    cancelMode={both=true,undercut=true,tied=true,selected=true},
    sellOneOnly={[true]=true,[false]=true},
    accountingScope=reportScope,accountingDays={[1]=true,[7]=true,[30]=true,[90]=true},
    savedList=shortName,savedSearch=shortName,savedProfile=shortName,duration={[1]=true,[2]=true,[3]=true},
    dealMode={["Vendor bargains"]=true,["Saved searches"]=true},
    firstAidMode={["All recipes"]=true,["Learned only"]=true,Profitable=true},
    firstAidAccess={["All recipes"]=true,["This character"]=true},firstAidProfitOnly={[true]=true,[false]=true},
    transferFrom=reportScope,transferTo=reportScope,
    brokerHistory={[true]=true,[false]=true},
    marketDays={[7]=true,[30]=true,[90]=true},
    craftFromBags={[true]=true,[false]=true},
}
local function validViewChoice(name,value)
    local rule=viewChoices[name]
    return rule and (type(rule)=="function" and rule(value) or type(rule)=="table" and rule[value]==true)
end
function A.ViewChoice(name,fallback)
    local state=A.FeatureState();local choices=state and state.filters.views
    local value;if type(choices)=="table" then value=choices[name]end
    if validViewChoice(name,value) then return value end
    return fallback
end
function A.SaveViewChoice(name,value)
    if not viewChoices[name] or value~=nil and not validViewChoice(name,value) then return false end
    local filters=A.FeatureState().filters
    if type(filters.views)~="table" then filters.views={}end
    filters.views[name]=value;return true
end
function A.ItemID(link)
    if type(link) == "number" then return link end
    return tonumber(type(link) == "string" and link:match("item:(%d+)"))
end
function A.BasicKey(id) return {itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0} end
function A.BaseKeyForLink(link)
    local id = A.ItemID(link)
    if not id then return end
    local key = A.BasicKey(id)
    if type(link) == "string" then
        key.itemSuffix = tonumber(link:match("item:%d+:[^:|]*:[^:|]*:[^:|]*:[^:|]*:[^:|]*:([^:|]*)")) or 0
    end
    return key
end
function A.SnapshotItemKey(key)
    if not A.linkKeyIndex or A.linkKeySource ~= A.marketSnapshot then
        A.linkKeyIndex, A.linkKeySource = {}, A.marketSnapshot
        for _, row in ipairs(A.marketSnapshot or {}) do
            local k = row.key.itemID .. ":" .. (row.key.itemSuffix or 0)
            local previous = A.linkKeyIndex[k]
            if previous == nil then A.linkKeyIndex[k] = row.key
            elseif previous ~= false and A.Key(previous) ~= A.Key(row.key) then A.linkKeyIndex[k] = false end
        end
    end
    local found=A.linkKeyIndex[key.itemID..":"..(key.itemSuffix or 0)]
    return found or nil,found==false
end
function A.KeyForLink(link,includeHistory)
    local key=A.BaseKeyForLink(link)
    if not key then return end
    if includeHistory then
        local resolved,ambiguous,_,pending=A.SavedMarketKey(key,true)
        return A.Market.CopyKey(resolved),ambiguous or pending or false
    end
    local found,ambiguous=A.SnapshotItemKey(key)
    return found and A.Market.CopyKey(found) or key,ambiguous
end
-- Shared identity for every view derived from saved market prices. No clock:
-- long background jobs must finish even if a minute changes while they run.
local priceRevisionCache
function A.PriceRevision()
    local scope,archive,history,market=A.PriceScope() or "",A.archiveRevision or 0,A.historyRevision or 0,A.marketEstimateRevision or 0
    local c=priceRevisionCache
    if not c or c.db~=A.db or c.scope~=scope or c.archive~=archive or c.history~=history or c.market~=market then
        c={db=A.db,scope=scope,archive=archive,history=history,market=market,
            value=table.concat({tostring(A.db),scope,archive,history,market},":")}
        priceRevisionCache=c
    end
    return c.value
end
function A.AnalyticsRevision()
    return table.concat({A.PriceRevision(),
        A.inventoryRevision or 0, A.recipeRevision or 0, A.learningRevision or 0, A.budgetSpent or 0, A.qualityRevision or 0,
        tostring(A.Option("includeAlts")), tostring(A.Option("conservative")), A.Option("budget"), math.floor(time() / 60),A.craftRefreshRevision or 0}, ":")
end
local function median(values)
    if #values == 0 then return end
    table.sort(values)
    local middle = math.floor(#values / 2)
    return #values % 2 == 1 and values[middle + 1] or (values[middle] + values[middle + 1]) / 2
end
A.Median = median
local function priceStats(key)
    if not A.ItemStatsReady(key) then return {pending = true, observations = 0, days = 0, days7 = 0, stale = true, depth = "Preparing history"} end
    local revision = A.PriceRevision()
    local cacheKey = (A.Market.scope or "") .. "/" .. A.Key(key)
    A.priceStatsCache = A.priceStatsCache or {}
    local cached = A.priceStatsCache[cacheKey]
    if cached and cached.revision == revision and time()<(cached.expiresAt or math.huge) then
        cached.age=cached.at and math.max(0,time()-cached.at)
        return cached
    end
    local days7, days30, observations, scanDays = {}, {}, 0, {}
    local result = {revision = revision, observations = 0, days = 0, expiresAt=math.huge}
    A.VisitPriceStats(key,time()-30*86400,function(at,price,fullMarket,samples)
        local week,month=at+7*86400+1,at+30*86400+1
        if week>time() then result.expiresAt=math.min(result.expiresAt,week) end
        if month>time() then result.expiresAt=math.min(result.expiresAt,month) end
        if samples>0 and price and price>0 then
            -- Keep the same daily baseline and partial-scan policy while using
            -- inputs already prepared by the bounded history indexer.
            local day=math.floor(at/86400)
            if fullMarket then scanDays[day]=true end
            days30[day]=days30[day] or {};table.insert(days30[day],price)
            if at>=time()-7*86400 then days7[day]=days7[day] or {};table.insert(days7[day],price) end
            observations=observations+samples
        end
    end)
    local function dailyMedian(days)
        local values = {}; for _, entries in pairs(days) do values[#values + 1] = median(entries) end
        return median(values), #values
    end
    result.median7, result.days7 = dailyMedian(days7)
    result.median30, result.days = dailyMedian(days30)
    result.scanDays = 0; for _ in pairs(scanDays) do result.scanDays = result.scanDays + 1 end
    local latest=A.HistorySummary(key).latestUnit
    if latest and latest.at>=time()-30*86400 then
        result.price,result.at,result.quantity,result.partial=latest.price,latest.at,latest.quantity,latest.complete==false
        result.complete=latest.complete==true and latest.fullMarket==true
    end
    result.observations = observations
    result.age = result.at and math.max(0, time() - result.at)
    result.stale = not result.age or result.age > 86400
    if result.at and result.at+86401>time() then result.expiresAt=math.min(result.expiresAt,result.at+86401) end
    result.depth = result.days >= 7 and "Broad history" or result.days >= 3 and "Developing history" or "Sparse history"
    result.thin = result.quantity and result.quantity < 5
    result.spike = result.price and result.median30 and result.days >= 3 and (result.price > result.median30 * 1.75 or result.price < result.median30 * .4)
    A.CachePriceResult(A.priceStatsCache,cacheKey,result,4096)
    return result
end
function A.PriceStats(key)
    local result=priceStats(key)
    A.ObservePriceExpiry(result.at,result.expiresAt)
    return result
end
function A.LastAuctionPrice(key)
    if not A.ItemStatsReady(key) then
        local q=A.MarketEstimate(key)
        local p=q.price and {price=q.price,at=q.at,basis=q.starting and "starting" or "unit"}
        return {unit=not q.starting and p or nil,starting=q.starting and p or nil,pending=q.pending==true}
    end
    local revision = A.PriceRevision() .. ":" .. math.floor(time() / 60)
    local cacheKey = (A.Market.scope or "") .. "/" .. A.Key(key)
    A.lastAuctionCache = A.lastAuctionCache or {}
    local cached = A.lastAuctionCache[cacheKey]
    if cached and cached.revision == revision then return cached end
    local h = A.HistorySummary(key)
    local result = {revision = revision, unit = h.unit, starting = h.starting, latestUnit = h.latestUnit, pending = h.pending}
    A.CachePriceResult(A.lastAuctionCache,cacheKey,result,1024)
    return result
end
function A.TooltipQuantity(quantity)
    if issecretvalue and issecretvalue(quantity) then return end
    if type(quantity) == "number" and quantity > 0 and quantity < math.huge and quantity == math.floor(quantity) then return quantity end
end
function A.AuctionTooltipLines(row)
    if A.Market.neutralScope then return A.WithFactionPrices(A.AuctionTooltipLines,row) end
    if row.ambiguous then return {{"AH last price", "Exact variant not identified", "missing"}} end
    local history = A.LastAuctionPrice(row.key)
    if history.pending then return {{"AH last price", "Loading saved prices...", "muted"}} end
    local quote,unit = history.unit,true
    if history.starting and (not quote or history.starting.at>quote.at) then quote,unit=history.starting,false end
    if not quote then return {{"AH last price", "No recorded price", "missing"}} end
    local lines = {{unit and "AH last unit price" or "AH catalogue starting price",
        (unit and "" or "From ") .. A.Money(quote.price), "ah"}}
    local quantity = A.TooltipQuantity(row.quantity)
    -- Only multiply checked unit quotes; catalogue estimates keep their starting-price label.
    if unit and quantity and quantity > 1 then
        lines[#lines + 1] = {"AH last stack price (" .. quantity .. ")", A.Money(quote.price * quantity), "ah", "stack"}
    end
    lines[#lines + 1] = {"AH last seen", date("%m/%d %H:%M", quote.at) .. " (" .. A.PriceAge(quote.at) .. ")", "muted"}
    return lines
end
local historicalCaps
function A.ConservativePrice(id, price, recentEstimate)
    if not A.Option("conservative") or not price then return price end
    return A.HistoryCappedPrice(id, price, recentEstimate)
end
-- Crafting and DE share the same ceiling but have independent preferences.
function A.HistoryCappedPrice(id, price, recentEstimate)
    local key,ambiguous=A.SavedMarketKey(A.BasicKey(id))
    if ambiguous then return recentEstimate and price or nil,true end
    local stats=A.PriceStats(key)
    local scope=A.PriceScope()
    local archive=A.db.scanArchive and A.db.scanArchive[scope]
    if not historicalCaps or historicalCaps.archive~=archive or historicalCaps.scope~=scope
        or historicalCaps.history~=A.Market.history then
        historicalCaps={archive=archive,history=A.Market.history,scope=scope,items={}}
    end
    local caps,token=historicalCaps.items,A.Key(key)
    if stats.pending then
        if not recentEstimate then A.RequestItemHistory(key,false);return nil,true end
        -- A new scan can replace the history index before it rebuilds this
        -- item's median. Keep the last valid ceiling while showing the new ask.
        local cap=caps[token]
        if cap and time()<cap.expiresAt then
            A.ObservePriceExpiry(nil,cap.expiresAt)
            return math.min(price,cap.price),true
        end
        return price,true
    end
    if stats.days >= 3 and stats.median30 then
        local cap=caps[token] or {}
        cap.price,cap.expiresAt=stats.median30*1.25,stats.expiresAt or math.huge
        caps[token]=cap
        return math.min(price,cap.price)
    end
    caps[token]=nil
    return price
end
function A.PriceAge(at)
    if not at then return "not scanned" end
    local minutes = math.floor(math.max(0, time() - at) / 60)
    if minutes < 60 then return minutes .. "m old" end
    if minutes < 1440 then return math.floor(minutes / 60) .. "h old" end
    return math.floor(minutes / 1440) .. "d old"
end
-- Material valuations share quote precedence, observation dates and empty
-- checks. A verified scan can also supply a dated material-only fallback.
function A.SavedMaterialQuote(id,current,currentAt)
    local q=A.MarketEstimate(A.BasicKey(id))
    if q.ambiguous then return end
    local at=current and (current.at or currentAt)
    if q.at and (not at or q.at>=at) and not q.pending then
        if q.price then return {price=q.price,at=q.at,quantity=q.quantity,checked=q.checked~=false and not q.starting,
            starting=q.starting,complete=q.complete,savedFallback=q.historical} end
        if q.quantity==0 or q.checked then return end
    end
    if current and current.price and current.price>0 then
        return {price=current.price,at=at,quantity=current.quantity,checked=current.checked,starting=current.starting,
            complete=current.complete,savedFallback=current.savedFallback}
    end
end
function A.MaterialQuotes()
    local revision = table.concat({A.PriceRevision(), A.itemDataRevision or 0, math.floor(time() / 60)}, ":")
    local cached = A.materialQuoteCache
    if cached and cached.revision == revision and cached.prices == A.prices and cached.snapshot == A.snapshot then return cached.result, cached.oldest end
    local result, oldest = {}, nil
    for id in pairs(A.MaterialSet()) do
        local current=A.prices and A.prices[id]
        local at=A.snapshot and not A.snapshot.gearOnly and A.snapshot.completedAt
        result[id]=A.SavedMaterialQuote(id,current,at)
        local observed=result[id] and result[id].at
        if observed then oldest=math.min(oldest or observed,observed) end
    end
    if not A.CurrentPricesPending() then A.materialQuoteCache = {revision = revision, prices = A.prices, snapshot = A.snapshot, result = result, oldest = oldest} end
    return result, oldest
end
function A.CompareItem(row)
    local key = row.key or A.KeyForLink(row.link)
    if not key then return end
    local item = row.item or A.ReadItem(row.link, key.itemID)
    if not item then return {key = key, loading = true} end
    item.key = key
    local stats = A.MarketEstimate(key)
    local prices, materialAt = A.MaterialQuotes()
    local gross, source, breakdown = A.Value(item, prices, A.db.priceCaps)
    materialAt = nil
    for _, output in ipairs(breakdown or {}) do
        local at = prices[output.id] and prices[output.id].at
        if not at then materialAt = nil; break end
        materialAt = math.min(materialAt or at, at)
    end
    local cut, buffer = A.db.settings.cut, A.db.settings.haircut
    local quote = not row.ambiguous and item.bindType ~= 1 and stats.price or nil
    if quote and A.Option("conservative") and stats.days >= 3 then quote = math.min(quote, stats.median30 * 1.25) end
    local result = {key = key, item = item, stats = stats, vendor = item.vendor,
        ah = quote and A.NetProceeds(quote,cut), grossDE = gross,
        de = gross and A.NetProceeds(gross,cut,buffer), source = source, breakdown = breakdown, materialAt = materialAt}
    result.best, result.bestValue = "Vendor", result.vendor or 0
    for _, choice in ipairs({{"AH estimate", result.ah}, {"DE estimate", result.de}}) do
        if choice[2] and choice[2] > result.bestValue then result.best, result.bestValue = choice[1], choice[2] end
    end
    return result
end
function A.EstimateLines(row)
    if A.Market.neutralScope then return A.WithFactionPrices(A.EstimateLines,row) end
    local lines = A.AuctionTooltipLines(row)
    local output,kind=A.Profession:RecipeItemOutput(row.key.itemID)
    if output then
        -- A stack on the hovered scroll never changes the product's unit price.
        local key,ambiguous,_,pending=A.SavedMarketKey(A.BasicKey(output),true)
        local crafted=pending and {"","Loading saved prices...","muted"}
            or A.AuctionTooltipLines({key=key,ambiguous=ambiguous})[1]
        lines[1][1]=kind.." (AH)"
        crafted[1]="Crafted item (AH)"
        if #lines>1 then lines[#lines][1]=kind.." last seen" end
        if lines[2] and lines[2][4]=="stack" then lines[2][1]=kind.." stack ("..row.quantity..")" end
        table.insert(lines,2,crafted)
        return lines
    end
    if A.CurrentPricesPending() then return lines end
    local item = row.item or A.ReadItem(row.link, row.key.itemID)
    if item then item.key = row.key; if not A.GetYields(item) then return lines end end
    local value = A.CompareItem(row)
    if not value or value.loading then return lines end
    if value.de then
        lines[#lines + 1] = {"DE estimate / item", A.Money(value.de), "de"}
        local quantity = A.TooltipQuantity(row.quantity)
        if quantity and quantity > 1 then
            local total = A.NetProceeds(value.grossDE*quantity,A.db.settings.cut,A.db.settings.haircut)
            lines[#lines + 1] = {"DE estimate / stack (" .. quantity .. ")", A.Money(total), "de", "stack"}
        end
    elseif value.source == "unpriced" then
        lines[#lines + 1] = {"DE estimate", "Missing material prices", "missing"}
    end
    return lines
end
