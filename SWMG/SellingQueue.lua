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
function A.SelectQueuedSale(id, duration)
    if not M:Ready() then return false end
    A.OpenSuite("Selling")
    if not A.suite or A.suite.tab ~= "Selling" then return false end
    local chosen
    for _, row in ipairs(A.SellingQueueRows()) do
        if row.entry.id == id and not row.entry.postedAt and not row.entry.sentAt and row.bagRow
            and not A.IsProtected(row.key) and row.bagRow.quantity >= row.quantity then chosen = row; break end
    end
    if not chosen then M:Status("Refresh bags and resolve the queue status before selecting this entry."); return false end
    A.sellSelection=nil
    if duration then A.SellSelection().duration=duration end
    A.sellQueueCurrent, A.sellQueueID = chosen.bagRow, id
    A.SelectItemRow(chosen.bagRow)
    A.SetSellQuantity(chosen.quantity,false)
    return true
end
function A.AdvanceSellQueue(duration)
    if not M:Ready() then return end
    M:ReadBags()
    for _, row in ipairs(A.SellingQueueRows()) do
        if row.status == "Ready" or row.status == "Needs price" or row.status == "Refresh price" or row.status == "Below minimum" then
            return A.SelectQueuedSale(row.entry.id, duration)
        end
    end
    A.sellQueueCurrent, A.sellQueueID = nil, nil
    M:Status("No selectable queued items. Open Saved queue to review unavailable or completed entries.")
end
function A.NextSellItem()
    return A.AdvanceSellQueue()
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

-- Ephemeral Ctrl/Shift-click selection. Price checks may run in sequence; posts never do.
local function selectionID(row)
    return row and (row.sellGroup or (A.Key(row.key)..":"..tostring(row.link or "")))
end
function A.SellSelection()
    local state=A.FeatureState();local s=A.sellSelection
    if not s or s.state~=state then s={state=state,entries={},marked={},quotes={}};A.sellSelection=s end
    return s
end
function A.SellSelectionEntry(row)
    return row and A.SellSelection().marked[selectionID(row)]
end
function A.ClearSellSelection()
    if M.pending or M:Busy() then return end
    A.sellSelection=nil
    if A.suite then A.RefreshSuite() end
end
function A.SaveSellSelectionDraft()
    local f=A.suite;local e=f and f.tab=="Selling" and A.SellSelectionEntry(f.selected)
    if not e then return end
    e.draft={quantity=not f.sellAutoQuantity and f.sellQty:GetText() or nil,
        price=f.sellPrice:GetCopper(),floor=f.sellFloor:GetCopper()}
end
function A.SellSelectionQuote(row)
    if not A.SellSelectionEntry(row) then return end
    local q=A.SellSelection().quotes[A.Key(row.key)]
    local live=M.sellResult
    if live and live.serial==M.serial and A.Key(live.key)==A.Key(row.key) and (not q or (live.seen or 0)>=(q.seen or 0)) then q=live end
    if q and q.seen and time()>=q.seen and time()-q.seen<=30 then return q end
end
function A.ApplySellSelection(row)
    local f=A.suite;local e=A.SellSelectionEntry(row)
    if not e then return end
    if e.draft then
        if e.draft.quantity then A.SetSellQuantity(math.min(tonumber(e.draft.quantity) or 1,row.commodity and row.quantity or 1),false) end
        f.sellPrice:SetCopper(e.draft.price);f.sellFloor:SetCopper(e.draft.floor)
    end
    M.sellResult=A.SellSelectionQuote(row)
end
function A.SellingRowClick(row,additive,range)
    local f=A.suite
    if not row or not f or f.tab~="Selling" or M.pending or M:Busy() or A.Scanner:Busy() then return end
    A.SaveSellSelectionDraft()
    local id=selectionID(row)
    if not additive and not range then
        A.sellSelection=nil;A.SellSelection().anchor=id;A.SelectItemRow(row);return
    end
    local s=A.SellSelection();local previous=s.marked
    if #s.entries==0 then s.duration=f.durationIndex end
    local rows=f.data or M.bags
    local function add(r)
        local token=selectionID(r)
        if s.marked[token] then return end
        local e=previous[token] or {id=token,key=M.CopyKey(r.key)}
        s.entries[#s.entries+1]=e;s.marked[token]=e
    end
    if range then
        -- Resolve stable item identities in the current sorted list, including
        -- offscreen rows. A removed anchor starts a new range at this click.
        local anchor=s.anchor or selectionID(f.selected)
        local first,last
        for i,r in ipairs(rows)do
            local token=selectionID(r)
            if token==anchor then first=i end
            if token==id then last=i end
        end
        if not last then return end
        if not first then first=last;anchor=id end
        s.anchor=anchor
        if not additive then s.entries,s.marked={},{} end
        for i=math.min(first,last),math.max(first,last)do add(rows[i])end
    else
        if #s.entries==0 and f.selected and f.selected~=row then add(f.selected) end
        if s.marked[id] then
            s.marked[id]=nil
            for i,e in ipairs(s.entries)do if e.id==id then table.remove(s.entries,i);break end end
        else add(row) end
        s.anchor=id
    end
    if not A.SellSelectionEntry(f.selected) then
        for _,r in ipairs(rows)do
            if s.marked[selectionID(r)] then A.SelectItemRow(r);return end
        end
        f.selected=nil;M.sellResult=nil
    end
    A.RefreshSuite()
end
local function selectedBags()
    local rows,seen={},{};local s=A.SellSelection()
    for _,r in ipairs(A.suite and A.suite.data or M.bags)do
        if s.marked[selectionID(r)] then rows[#rows+1]=r;seen[selectionID(r)]=true end
    end
    for _,r in ipairs(M.bags)do if s.marked[selectionID(r)] and not seen[selectionID(r)] then rows[#rows+1]=r end end
    return rows
end
function A.CheckSellingSelection()
    if not M:Ready() then return end
    local s=A.SellSelection()
    if #s.entries==0 then return M:SellSearch(A.suite.selected) end
    A.SaveSellSelectionDraft()
    local rows=selectedBags()
    if #rows==0 then M:Status("Selected items are no longer available in your bags. Clear the selection or choose other items.");return end
    local ordered,seen={},{}
    for _,row in ipairs(rows)do local e=s.marked[selectionID(row)];ordered[#ordered+1]=e;seen[e.id]=true end
    for _,e in ipairs(s.entries)do if not seen[e.id] then ordered[#ordered+1]=e end end
    s.entries=ordered
    A.SelectItemRow(rows[1]);s.quotes={};M.sellResult=nil
    local seq={entries={},seen={},sellSelectionCheck=s}
    for _,row in ipairs(rows)do
        local k=A.Key(row.key)
        if not seq.seen[k] then seq.entries[#seq.entries+1]=M.CopyKey(row.key);seq.seen[k]=true end
    end
    M:StartSequence(seq,function(key,job)
        M:Search(key,function(result,reason)
            if M.sequence~=job or A.SellSelection()~=s then return end
            if not result then job.failed=(job.failed or 0)+1 else s.quotes[A.Key(key)]=result end
            M:AdvanceSequence(job)
        end,true,true)
    end,function(job)
        if A.SellSelection()~=s then return end
        local f=A.suite
        if f and f.tab=="Selling" and f.selected then
            M.sellResult=A.SellSelectionQuote(f.selected)
            local price=A.UndercutPrice(f.selected)
            if price then f.sellPrice:SetCopper(price) end
        end
        M:Status("Checked "..#job.entries.." selected item prices"..((job.failed or 0)>0 and ("; "..job.failed.." unavailable") or "")..". Click Undercut & post for each item.")
    end)
end
function A.CaptureSelectedPost(p)
    local e=p and A.SellSelectionEntry(p.row)
    if not e then return end
    p.sellSelection,p.sellSelectionEntry=A.SellSelection(),e
    p.selectionTarget=e.remaining or (p.row.commodity and p.quantity or p.row.quantity)
end
function A.FinishSelectedPost(p)
    local s,e=p.sellSelection,p.sellSelectionEntry
    if not s or A.SellSelection()~=s or s.marked[e.id]~=e then return end
    e.remaining=math.max(0,p.selectionTarget-p.quantity)
    if e.remaining==0 then
        s.marked[e.id]=nil
        for i,entry in ipairs(s.entries)do if entry==e then table.remove(s.entries,i);break end end
    end
    local f=A.suite;if not f or f.tab~="Selling" or not A.ahOpen then return end
    local nextRow,available=nil,{}
    for _,row in ipairs(M.bags)do available[selectionID(row)]=row end
    -- Keep equipment copies together, then follow the checked list order.
    if e.remaining>0 then nextRow=available[e.id] end
    if not nextRow then for _,entry in ipairs(s.entries)do
        nextRow=available[entry.id];if nextRow then break end
    end end
    if nextRow then
        A.SelectItemRow(nextRow)
        for i,row in ipairs(f.data or {})do if A.SameRow(row,nextRow) then
            local visible=f.visibleRows or #f.rows
            if i<=(f.offset or 0) or i>(f.offset or 0)+visible then f.offset=math.floor((i-1)/visible)*visible end
            break
        end end
        local price,reason=A.UndercutPrice(nextRow)
        if price then f.sellPrice:SetCopper(price)
        elseif reason=="refresh" then
            -- The batch click authorizes checking the next item, never posting it.
            M:SellSearch(nextRow,function(result)
                if A.SellSelection()~=s then return end
                if result then s.quotes[A.Key(nextRow.key)]=result end
            end)
        end
    else
        f.selected=nil;M.sellResult=nil
        M:Status(#s.entries==0 and "Selected items posted." or "Remaining selected items are unavailable in your bags.")
    end
end
