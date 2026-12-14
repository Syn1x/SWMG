local _, A = ...
local M = A.Market
-- Scan is an internal saved-snapshot viewer, reached through History, not a navigation tab.
A.WorkflowParents = {SaleHistory="Ledger",Materials="Disenchant",Scan = "History", Workbench = "Disenchant", Performance = "Ledger", ProfitLoss = "Ledger", Diagnostics = "Settings", Profession = "Crafting", VendorFlips = "Deals"}
local function net(gross) return gross and math.floor(gross * (1 - A.db.settings.cut / 100) * (1 - A.db.settings.haircut / 100)) end
function A.IsProtected(key) return key and A.FeatureState().protected[A.Key(key)] == true end
function A.SetProtected(key, value)
    if not key or not key.itemID or key.itemID <= 0 then return false end
    A.FeatureState().protected[A.Key(key)] = value and true or nil
    A.workflowRevision = (A.workflowRevision or 0) + 1
    return true
end
-- Read FIFO lots without consuming them while displaying bag inventory.
function A.RecordedCost(key, quantity)
    local cost, knownCost, knownQuantity = A.CostLots(key, quantity, false)
    return cost, knownQuantity, knownCost
end
function A.WorkbenchRows()
    local rows, prices = {}, A.MaterialQuotes()
    local signature = table.concat({A.inventoryRevision or 0, A.itemDataRevision or 0, math.floor(time() / 5)}, ":")
    local cache = A.workbenchSnapshot
    if not cache or cache.state ~= A.features or cache.signature ~= signature then
        cache = {state = A.features, signature = signature, snapshot = A.BagSnapshot()}; A.workbenchSnapshot = cache
    end
    local snapshot = cache.snapshot
    local query = (A.FeatureState().filters.workbench or ""):lower()
    for k, item in pairs(snapshot.items) do
        if (item.classID == 2 or item.classID == 4) and item.quality >= 2
            and (query == "" or item.name:lower():find(query, 1, true) or tostring(item.id) == query) then
            local quantity = snapshot.counts[k]
            local cost, known = A.RecordedCost(item.key, quantity)
            local gross, source, breakdown = A.Value(item, prices, A.db.priceCaps)
            local value, protected = net(gross and gross * quantity), A.IsProtected(item.key)
            local status = protected and "Keep / protected" or not gross and (source == "unpriced" and "Missing material prices" or "No DE model")
                or not cost and "Cost unknown" or "Ready to review"
            rows[#rows + 1] = {key = item.key, item = item, name = item.name, link = item.link, quantity = quantity,
                price = cost, cost = cost, knownQuantity = known, deNet = value, breakdown = breakdown, source = source,
                profit = value and cost and value - cost, protected = protected, workflow = "bags", status = status, seen = snapshot.at}
        end
    end
    table.sort(rows, function(a, b)
        if a.protected ~= b.protected then return not a.protected end
        return (a.profit or -math.huge) > (b.profit or -math.huge)
    end)
    return rows
end
function A.WorkbenchResults()
    local rows = {}
    for i = #A.FeatureState().ledger, 1, -1 do
        local e = A.features.ledger[i]
        if e.kind == "Disenchant" and e.at >= time() - A.HISTORY_SECONDS then
            rows[#rows + 1] = {key = e.key, name = e.name, link = e.link, quantity = 1, price = e.cost,
                profit = e.actualNet and e.cost and e.actualNet - e.cost, entry = e, workflow = "deResult", seen = e.at,
                status = e.actualNet and "Materials valued; unsold" or "Output values unknown"}
        end
    end
    return rows
end
function A.RememberDepth(result)
    local levels, lots, ownLevels = {}, {}, {}
    for _, row in ipairs(result.rows) do
        local listed=row.listedQuantity or row.quantity or 0
        local available=A.ListingSupply(row)
        local owned=listed-available
        if owned>0 then
            local last=ownLevels[#ownLevels]
            if last and last.price==row.price then last.quantity=last.quantity+owned
            else ownLevels[#ownLevels+1]={price=row.price,quantity=owned} end
        end
        if (row.available or 0) > 0 and not (row.own and not result.commodity) then
            if not result.commodity then lots[#lots + 1] = {quantity = row.available, price = row.price,
                total = row.total or row.price * row.available, auctionID = row.auctionID} end
            local last = levels[#levels]
            if last and last.price == row.price then last.quantity = last.quantity + available
            else levels[#levels + 1] = {price = row.price, quantity = available} end
        end
    end
    A.FeatureState().depth[A.Key(result.key)] = {at = result.seen, commodity = result.commodity, levels = levels,
        listingBid=result.listingBid,listingBuyout=result.listingBuyout,listingUnits=result.listingUnits,individualListings=result.individualListings,
        ownLevels = #ownLevels>0 and ownLevels or false, lots = not result.commodity and lots or nil}
    A.depthRevision = (A.depthRevision or 0) + 1
end
function A.DepthQuote(key, quantity)
    if type(quantity) ~= "number" or quantity ~= quantity or quantity <= 0 or quantity > 1e6 then return end
    local book = A.FeatureState().depth[A.Key(key)]
    if not book or book.at < time() - A.HISTORY_SECONDS then return end
    local left, total, available, highest = quantity, 0, 0, nil
    for _, level in ipairs(book.levels) do
        available = available + level.quantity
        local take = math.min(left, level.quantity)
        if take > 0 then total, left, highest = total + take * level.price, left - take, level.price end
    end
    return {cost = left == 0 and total or nil, quotedCost = total, filled = quantity - left, missing = left, highest = highest,
        average = left == 0 and total / quantity or nil, available = available, at = book.at, stale = time() - book.at > 86400,
        commodity = book.commodity, individualListings = book.individualListings, lowest = book.levels[1] and book.levels[1].price}
end
-- One retained summary per recent range serves both reports and per-item
-- profession metrics. It is session-only and invalidated by ledger edits.
function A.SalesSummary(days)
    days=tonumber(days) or 30;if days~=days then days=30 end;days=math.max(1,math.min(days,90))
    local state,stamp=A.FeatureState(),time()
    local ledger,revision,minute=state.ledger,A.ledgerRevision or 0,math.floor(stamp/60)
    local cache=A.salesSummaryCache
    if not cache or cache.state~=state or cache.ledger~=ledger or cache.revision~=revision or cache.minute~=minute or cache.count~=#ledger then
        cache={state=state,ledger=ledger,revision=revision,minute=minute,count=#ledger,ranges={},order={}};A.salesSummaryCache=cache
    end
    local saved=cache.ranges[days]
    if saved and (not saved.expires or stamp<saved.expires) then return saved end
    if saved then for i=#cache.order,1,-1 do if cache.order[i]==days then table.remove(cache.order,i)end end end
    local groups, rows, metrics = {}, {}, {}
    local cutoff = stamp - days * 86400
    local expires
    local function expire(at)expires=math.min(expires or at,at)end
    for _, e in ipairs(ledger) do
        local key=e.key and A.Key(e.key)
        local outcome=e.kind=="Sale" or e.kind=="Expiration" or e.kind=="Cancellation"
        local held=key and (e.remaining or 0)>0 and e.at>=stamp-A.HISTORY_SECONDS
        if held then expire(e.at+A.HISTORY_SECONDS+1)end
        if key and (held or outcome and e.at>=cutoff) then
            local m=metrics[key] or {sold=0,sales=0,expires=0,cancels=0};metrics[key]=m
            if held then m.oldest=math.min(m.oldest or e.at,e.at)end
            if e.at>=cutoff then
                if e.kind=="Sale" then m.sold=m.sold+(e.quantity or 0);m.sales=m.sales+1
                elseif e.kind=="Expiration" then m.expires=m.expires+1
                elseif e.kind=="Cancellation" then m.cancels=m.cancels+1 end
            end
        end
        if e.at >= cutoff and (e.kind == "Sale" or e.kind == "Expiration" or e.kind == "Cancellation") then
            expire(e.at+days*86400+1)
            local id = key or "name:" .. (e.name or "Unknown item")
            local r = groups[id]
            if not r then
                r = {key = e.key or A.BasicKey(0), name = e.name or "Unknown item", link = e.link, quantity = 0, price = 0,
                    profit = 0, fee = 0, lost = 0, unknown = 0, expired = 0, cancelled = 0, sales = 0, workflow = "performance", groupKey = id}
                groups[id] = r; rows[#rows + 1] = r
            end
            r.seen = math.max(r.seen or 0, e.at)
            if e.kind == "Sale" then
                r.quantity, r.price, r.fee, r.sales = r.quantity + e.quantity, r.price + e.proceeds, r.fee + (e.fee or 0), r.sales + 1
            else
                if e.kind == "Expiration" then r.expired = r.expired + 1 else r.cancelled = r.cancelled + 1 end
                r.lost = r.lost + (e.lostDeposit or 0)
                r.fee = r.fee - (e.cash or 0)
            end
            local profit, complete = A.RealizedResult(e)
            if profit ~= nil then r.profit = r.profit + profit end
            if complete == false then r.unknown = r.unknown + 1 end
        end
    end
    for _, r in ipairs(rows) do r.status = r.unknown > 0 and (r.unknown .. " unknown outcomes") or "Recorded costs known" end
    table.sort(rows, function(a, b) return a.profit>b.profit or a.profit==b.profit and a.groupKey<b.groupKey end)
    local result={rows=rows,metrics=metrics,days=days,expires=expires}
    cache.ranges[days]=result;cache.order[#cache.order+1]=days
    if #cache.order>2 then cache.ranges[table.remove(cache.order,1)]=nil end
    return result
end
function A.PerformanceRows(days)return A.SalesSummary(days).rows end
function A.DiagnosticsText()
    local missing = {}
    for _, name in ipairs({"SendBrowseQuery", "SendSearchQuery", "GetItemKeyInfo", "GetItemSearchResultInfo"}) do
        if type(C_AuctionHouse[name]) ~= "function" then missing[#missing + 1] = name end
    end
    local s, records = A.snapshot, A.ScanLog()
    local run=A.Scanner.run
    local _,scanStep=A.Scanner:Progress()
    return table.concat({"Shadow Wizard Money Gang runtime checks", "Client interface: " .. tostring(select(4, GetBuildInfo())),
        "Required query APIs: " .. (#missing == 0 and "Available" or table.concat(missing, ", ")),
        "Bulk API: " .. (A.Scanner:BulkAvailable() and "Available" or "Unavailable; targeted fallback"),
        "Tooltip hooks: " .. (A.tooltipInstalled and "Installed" or "Waiting for login / AH open"),
        "Retained scans: " .. #records,
        "Loaded scan: " .. (s and (tostring(s.archiveID or "session") .. (s.complete and " / complete / " or " / partial / ") .. A.PriceAge(s.completedAt or s.startedAt)) or "None"),
        "DE offers / priced materials: " .. #(A.offers or {}) .. " / " .. (function() local n = 0; for _ in pairs(A.prices or {}) do n = n + 1 end; return n end)(),
        "Query state: " .. (A.Scanner:Busy() and "Market scan running" or M:Busy() and "Live query running" or "Idle"),
        "Scan step: " .. tostring(scanStep),
        "Bulk fallback: " .. tostring(run and run.bulkFallbackReason or s and s.bulkFallbackReason or "None"),
        "Last scan issue: " .. tostring(run and run.lastSkip or s and (s.reason or s.lastSkip) or "None"),
        "Transaction: " .. (M.pending and (M.pending.kind .. " / " .. M.pending.state) or "None"),
        "Last confirmation display issue: " .. tostring(M.reviewError or "None"),
        "Last transaction call: " .. (M.lastTradeCall and (M.lastTradeCall.action.." / "..M.lastTradeCall.state.." / "..tostring(M.lastTradeCall.detail or "No event yet")) or "None"),
        "DE recorder: " .. (A.learningRun and "Matching cast and loot" or "Idle") ..
            (A.MageTrades.IsMage() and "\nLast water trade: "..(A.FeatureState().lastWaterTrade or "None observed") or ""),
        "", A.PerformanceText()}, "\n")
end
