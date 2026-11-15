local _, A = ...
local M = A.Market
function A.SellingQueue()
    local state = A.FeatureState()
    state.sellingQueue = state.sellingQueue or {}
    state.nextSellID = state.nextSellID or 1
    if A.sellQueueState ~= state then A.sellQueueCurrent, A.sellQueueID = nil, nil; A.sellQueueState = state end
    A.sellQueue = state.sellingQueue
    return state.sellingQueue
end
function A.SellQueueEntry(id)
    for _, entry in ipairs(A.SellingQueue()) do if entry.id == id then return entry end end
end
function A.SellQueueCount()
    local n = 0; for _, entry in ipairs(A.SellingQueue()) do if not entry.postedAt then n = n + 1 end end
    return n
end
function A.QueueSellItem(row)
    if not row or not row.location or M.pending or A.IsProtected(row.key) then return false end
    local queue = A.SellingQueue()
    for _, e in ipairs(queue) do if not e.postedAt and A.Key(e.key) == A.Key(row.key) then return false end end
    if #queue >= 500 then M:Status("Selling queue is full. Remove completed entries first."); return false end
    local state, profile = A.FeatureState(), A.SellProfile(row.key)
    queue[#queue + 1] = {id = state.nextSellID, key = M.CopyKey(row.key), link = row.link, name = row.name,
        quantity = row.commodity and math.min(row.quantity, profile.quantity or row.quantity) or 1, at = time()}
    state.nextSellID = state.nextSellID + 1
    A.sellQueueRevision = (A.sellQueueRevision or 0) + 1
    return true
end
function A.SellingQueueRows(filter)
    local rows, summary = {}, {total = 0, ready = 0, missing = 0, posted = 0}
    local bagMap = {}
    for _, bag in ipairs(M.bags or {}) do
        local k = A.Key(bag.key); if not bagMap[k] then bagMap[k] = bag end
    end
    for _, e in ipairs(A.SellingQueue()) do
        local row, status = bagMap[A.Key(e.key)], nil
        local profile = A.SellProfile(e.key)
        local stats = A.MarketEstimate(e.key)
        local price = profile.price or stats.price
        if e.postedAt then status = "Already posted"; summary.posted = summary.posted + 1
        else
            summary.total = summary.total + 1
            if e.sentAt then status = "Check auctions"
            elseif A.IsProtected(e.key) then status = "Protected"
            elseif not A.ahOpen or A.sellBagsRevision ~= A.inventoryRevision then status = "Refresh bags"
            elseif not row then status = "Missing item"
            elseif row.quantity < e.quantity then status = "Not enough in bags"
            elseif not price then status = "Needs price"; summary.missing = summary.missing + 1
            elseif price < (profile.floor or 0) then status = "Below minimum"
            elseif not profile.price and (stats.stale or stats.partial) then status = "Refresh price"
            else status = "Ready"; summary.ready = summary.ready + 1 end
        end
        if not filter or filter == "All" or filter == status then
            rows[#rows + 1] = {key = e.key, link = e.link, name = e.name, quantity = e.quantity, price = price,
                status = status, entry = e, bagRow = row, profile = profile}
        end
    end
    return rows, summary
end
function A.SelectQueuedSale(id)
    if not M:Ready() then return false end
    A.OpenSuite("Selling")
    if not A.suite or A.suite.tab ~= "Selling" then return false end
    local chosen
    for _, row in ipairs(A.SellingQueueRows()) do
        if row.entry.id == id and not row.entry.postedAt and not row.entry.sentAt and row.bagRow
            and not A.IsProtected(row.key) and row.bagRow.quantity >= row.quantity then chosen = row; break end
    end
    if not chosen then M:Status("Refresh bags and resolve the queue status before selecting this entry."); return false end
    A.sellQueueCurrent, A.sellQueueID = chosen.bagRow, id
    A.SelectItemRow(chosen.bagRow)
    A.suite.sellQty:SetText(tostring(chosen.quantity))
    return true
end
function A.NextSellItem()
    if not M:Ready() then return end
    M:ReadBags()
    for _, row in ipairs(A.SellingQueueRows()) do
        if row.status == "Ready" or row.status == "Needs price" or row.status == "Refresh price" or row.status == "Below minimum" then
            return A.SelectQueuedSale(row.entry.id)
        end
    end
    A.sellQueueCurrent, A.sellQueueID = nil, nil
    M:Status("No selectable queued items. Open Saved queue to review unavailable or completed entries.")
end
function A.RemoveQueuedSale(id)
    if M.pending then return false end
    local queue = A.SellingQueue()
    for i, e in ipairs(queue) do if e.id == id then
        table.remove(queue, i)
        if A.sellQueueID == id then A.sellQueueCurrent, A.sellQueueID = nil, nil end
        A.sellQueueRevision = (A.sellQueueRevision or 0) + 1; return true
    end end
    return false
end
function A.FinishQueuedSale(trade)
    if trade.kind ~= "post" or not trade.queueID then return end
    local entry = A.SellQueueEntry(trade.queueID)
    if not entry or entry.postedAt or A.Key(entry.key) ~= A.Key(trade.row.key) then return end
    entry.quantity = math.max(0, entry.quantity - trade.quantity)
    entry.sentAt = nil
    if entry.quantity == 0 then entry.postedAt = time(); entry.quantity = trade.quantity end
    A.sellQueueCurrent, A.sellQueueID = nil, nil
    A.sellQueueRevision = (A.sellQueueRevision or 0) + 1
end
