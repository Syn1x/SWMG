local _, A = ...
function A.AddLedger(entry)
    local state = A.FeatureState(); if not state then return end
    entry.id, entry.at = state.nextLedgerID, entry.at or time()
    state.nextLedgerID = entry.id + 1
    state.ledger[#state.ledger + 1] = entry
    A.ledgerRevision = (A.ledgerRevision or 0) + 1
    return entry
end
-- Live sale notices are informational only. Settled mail remains the source
-- of truth for proceeds, quantities and realized profit.
local function chatWindowLimit()
    local constants = Constants and Constants.ChatFrameConstants
    local count = tonumber(NUM_CHAT_WINDOWS or constants and constants.MaxChatWindows) or 10
    return count == count and math.max(0, math.min(50, math.floor(count))) or 10
end
local function saleChatFrame(id)
    if type(id) ~= "number" or id ~= id or id < 1 or id > chatWindowLimit() or id ~= math.floor(id) then return end
    local frame = _G["ChatFrame" .. id]
    if not frame or type(frame.AddMessage) ~= "function" or frame.isTemporary or type(GetChatWindowInfo) ~= "function" then return end
    local name, _, _, _, _, _, shown, _, docked = GetChatWindowInfo(id)
    local function active(value) return value == true or type(value) == "number" and value > 0 end
    -- Docked tabs remain valid even when another tab is selected.
    if type(name) ~= "string" or name:match("^%s*$")
        or not (active(shown) or active(docked) or active(frame.isDocked)) then return end
    return frame, name .. " (" .. id .. ")"
end
function A.SaleChatChoices()
    local choices = {{value = 0, text = "Default chat"}}
    for id = 1, chatWindowLimit() do
        local frame, name = saleChatFrame(id)
        if frame then choices[#choices + 1] = {value = id, text = name} end
    end
    return choices
end
function A.SaleChatWindow()
    local id = A.ViewChoice("saleChatWindow", 0)
    if id ~= 0 then
        local frame, name = saleChatFrame(id)
        if frame then return frame, name end
        return DEFAULT_CHAT_FRAME, "Default chat (selected tab unavailable)"
    end
    return DEFAULT_CHAT_FRAME, "Default chat"
end

local function printSaleMessage(message,frame,at)
    -- Stamp receipt time once; hidden chat tabs retain that time when viewed later.
    local stamp="|cff9a9a9a["..date("%H:%M:%S",at or time()).."]|r "
    A.Print(stamp..message,frame)
end
local function playSaleSound()
    -- Native coin sound, also used for confirmed cancellations. Optional
    -- audio must not interrupt chat delivery or transaction observers.
    if A.Option("saleSound") and type(PlaySound)=="function" then pcall(PlaySound,891) end
end
function A.TestSaleChat()
    local frame,name=A.SaleChatWindow()
    local enabled=A.Option("saleAlerts")
    printSaleMessage("|cff5fe3a1Test:|r Sale alert chat delivery is working. Quantity example: x5."
        ..(enabled and "" or " Auction sale alerts are currently OFF."),frame)
    if enabled then playSaleSound() end
    return "Test sent to "..name..(enabled and "." or ". Auction sale alerts are OFF.")
end

local function whole(n)
    return type(n)=="number" and n==n and n>0 and n<=1000000 and n==math.floor(n)
end
local function itemName(item)
    if type(item)~="string" then return end
    local name=item:match("|h%[(.-)%]|h") or item
    return name:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):match("^%s*(.-)%s*$")
end
local function captureSaleQuantities(force)
    if not A.db or not A.Option("saleAlerts") then A.saleQuantityState=nil;return end
    local api,now=C_AuctionHouse,GetTime()
    if not api or type(api.GetNumOwnedAuctions)~="function" or type(api.GetOwnedAuctionInfo)~="function"
        or type(api.HasFullOwnedAuctionResults)~="function" or not api.HasFullOwnedAuctionResults() then return end
    local state=A.saleQuantityState
    if not state or state.db~=A.db or state.scope~=A.Market.scope then
        state={db=A.db,scope=A.Market.scope,recent={}};A.saleQuantityState=state
    end
    if not force and state.readAt==now then return end
    local count=api.GetNumOwnedAuctions()
    if type(count)~="number" or count<0 or count>10000 or count~=math.floor(count) then return end
    local rows={}
    for i=1,count do
        local r=api.GetOwnedAuctionInfo(i)
        if not r or not r.auctionID or not r.itemKey then return end
        if r.status==1 then
            if not whole(r.quantity) then return end
            local group=rows[r.auctionID] or {};rows[r.auctionID]=group
            local key=table.concat({A.Key(r.itemKey),r.quantity,r.buyoutAmount or 0,r.bidAmount or 0},"/")
            local part=group[key] or {quantity=r.quantity,itemID=r.itemKey.itemID,name=itemName(r.itemLink),count=0}
            group[key]=part;part.count=part.count+1
        end
    end
    for i=#state.recent,1,-1 do
        if now-state.recent[i].at>2 or now<state.recent[i].at then table.remove(state.recent,i) end
    end
    if state.rows then
        for id,group in pairs(rows) do
            local before=state.rows[id] or {};local removed=false
            for key,part in pairs(before) do
                if not group[key] or group[key].count<part.count then removed=true;break end
            end
            -- Removed/merged sold portions cannot identify an individual sale.
            -- Only new sold portions count; never use an active stack's quantity.
            if not removed then
                for key,part in pairs(group) do
                    local added=part.count-(before[key] and before[key].count or 0)
                    if added>0 then
                        state.recent[#state.recent+1]={auctionID=id,itemID=part.itemID,name=part.name,
                            quantity=part.quantity,remaining=added,at=now}
                        if #state.recent>64 then table.remove(state.recent,1) end
                    end
                end
            end
        end
    end
    state.rows,state.readAt=rows,now
end
function A.CaptureSaleQuantities(force)
    -- A missing or unavailable cache must never interrupt trade receipts/chat.
    -- This reads the native cache only; it does not query the auction house.
    pcall(captureSaleQuantities,force)
end
local function saleQuantity(receipt)
    A.CaptureSaleQuantities()
    local state=A.saleQuantityState
    if not state or state.db~=receipt.db or state.scope~=receipt.scope then return end
    local match,quantity
    for _,part in ipairs(state.recent) do
        local identity=receipt.auctionID and part.auctionID==receipt.auctionID
            or not receipt.auctionID and (receipt.itemID and part.itemID==receipt.itemID or not receipt.itemID and part.name==receipt.name)
        if identity and part.remaining>0 and GetTime()-part.at<=2 and GetTime()>=part.at then
            if quantity and quantity~=part.quantity then return end
            match,quantity=match or part,part.quantity
        end
    end
    if match then match.remaining=match.remaining-1;return quantity end
end
local function deliverSale(receipt)
    if receipt.printed or receipt.db~=A.db or receipt.scope~=A.Market.scope or not A.Option("saleAlerts") then return end
    receipt.printed=true
    local quantity=saleQuantity(receipt)
    local suffix=quantity and (" |cffb7c2cex"..quantity.."|r") or " |cff9a9a9a(quantity unavailable)|r"
    printSaleMessage("|cff5fe3a1Sold:|r "..receipt.item..suffix,A.SaleChatWindow(),receipt.stamp)
    playSaleSound()
end

local saleFormat, salePattern
local function saleFromSystem(message)
    local format = ERR_AUCTION_SOLD_S
    if type(format) ~= "string" or type(message) ~= "string" then return end
    if format ~= saleFormat then
        saleFormat, salePattern = format, nil
        local prefix, suffix = format:match("^(.-)%%s(.-)$")
        if not prefix then prefix, suffix = format:match("^(.-)%%1%$s(.-)$") end
        if prefix then
            local function escape(text)
                return (text:gsub("%%%%", "%%"):gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"))
            end
            salePattern = "^" .. escape(prefix) .. "(.+)" .. escape(suffix) .. "$"
        end
    end
    return salePattern and message:match(salePattern)
end
function A.AuctionSaleAlert(event, arg, item, auctionID)
    if event == "AUCTION_HOUSE_SHOW_NOTIFICATION" or event == "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION" then
        local notifications = Enum and Enum.AuctionHouseNotification
        if not notifications or not notifications.AuctionSold or arg ~= notifications.AuctionSold then return end
    elseif event == "CHAT_MSG_SYSTEM" then
        item = saleFromSystem(arg)
    else return end
    if type(item) ~= "string" or item:match("^%s*$") then return end
    local name = itemName(item)
    -- The third formatted-notice argument is an auction ID, not a quantity.
    if event~="AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION" or type(auctionID)~="number"
        or auctionID~=auctionID or auctionID<=0 or auctionID>=1e15 or auctionID~=math.floor(auctionID) then auctionID=nil end
    if name == "" then return end
    local market=A.Market
    local sequence=market.sequence
    local since=sequence and sequence.undercuts and sequence.started or time()-120
    local dirty=market.ownedDirty
    if dirty and dirty.db==A.db and dirty.scope==market.scope and dirty.saleSince then
        since=math.min(since,dirty.saleSince)
    end
    market.ownedDirty={db=A.db,scope=market.scope,saleSince=since}
    if not A.Option("saleAlerts") then A.saleAlertReceipts,A.saleQuantityState=nil,nil;return end
    local now, receipts = GetTime(), A.saleAlertReceipts or {}
    A.saleAlertReceipts = receipts
    for i = #receipts, 1, -1 do
        if now - receipts[i].at > 2 or now < receipts[i].at then table.remove(receipts, i) end
    end
    -- A sale can arrive through plain, formatted and system notices. Match
    -- each source once per receipt; another event from that same source is
    -- another sale, even when the item name and timestamp are identical.
    for _, receipt in ipairs(receipts) do
        if receipt.name == name and receipt.db==A.db and receipt.scope==A.Market.scope and not receipt.sources[event]
            and (not receipt.auctionID or not auctionID or receipt.auctionID==auctionID) then
            receipt.sources[event]=true;receipt.auctionID=receipt.auctionID or auctionID
            if A.ItemID(item) then receipt.item,receipt.itemID=item,A.ItemID(item) end
            return
        end
    end
    if #receipts >= 64 then table.remove(receipts, 1) end
    local receipt={name=name,item=item,itemID=A.ItemID(item),auctionID=auctionID,db=A.db,scope=A.Market.scope,
        sources={[event]=true},at=now,stamp=time()}
    receipts[#receipts + 1]=receipt
    -- Let companion notices supply the ID and native sold rows arrive first.
    -- One short timer per sale; no polling, AH requests or idle-frame work.
    if C_Timer and type(C_Timer.After)=="function" then
        C_Timer.After(.25,function()deliverSale(receipt)end)
    else deliverSale(receipt) end
end

function A.CostLots(key, quantity, consume)
    local state, remaining, cost, known, complete = A.FeatureState(), quantity, 0, 0, true
    local changed=false
    for _, entry in ipairs(state.ledger) do
        if (entry.kind == "Purchase" or entry.kind == "DE output" or entry.kind == "Craft output" or entry.kind == "Transfer in") and entry.key and A.Key(entry.key) == A.Key(key)
            and (entry.remaining or 0) > 0 and entry.at >= time() - A.HISTORY_SECONDS and entry.at <= time() then
            local take = math.min(remaining, entry.remaining)
            if entry.unitCost ~= nil then cost, known = cost + take * entry.unitCost, known + take else complete = false end
            remaining = remaining - take
            if consume then entry.remaining = entry.remaining - take;changed=changed or take>0 end
            if remaining == 0 then break end
        end
    end
    if changed then A.ledgerRevision=(A.ledgerRevision or 0)+1 end
    return remaining == 0 and complete and cost or nil, cost, known
end
function A.TakeRecordedCost(key, quantity) return A.CostLots(key, quantity, true) end
function A.RecordDEConversion(item, outputs)
    local key = item.key or A.KeyForLink(item.link or item.id)
    local cost = A.TakeRecordedCost(key, 1)
    local inputCost = cost
    -- Allocate a known input cost by each output's share of current market value.
    -- With incomplete prices, leave all output costs unknown instead of inventing them.
    local prices, weights, total = A.MaterialQuotes(), {}, 0
    local expected = A.Value(item, prices, A.db.priceCaps,true)
    local actual, recordedOutputs, outputPrices = 0, {}, {}
    for id, quantity in pairs(outputs) do
        recordedOutputs[id] = quantity
        if not prices[id] or not prices[id].price then cost = nil else
            weights[id] = prices[id].price * quantity; total = total + weights[id]
            local price = A.ConservativePrice(id, prices[id].price)
            if price and A.db.priceCaps[id] then price = math.min(price, A.db.priceCaps[id]) end
            outputPrices[id] = price
        end
    end
    for id, quantity in pairs(outputs) do
        if not outputPrices[id] then actual = nil; break end
        actual = actual + outputPrices[id] * quantity
    end
    local factor = (1 - A.db.settings.cut / 100) * (1 - A.db.settings.haircut / 100)
    if cost and total > 0 then
        for id, quantity in pairs(outputs) do
            A.AddLedger({kind = "DE output", key = A.KeyForLink(id), name = A.Materials[id] or tostring(id), quantity = quantity,
                remaining = quantity, unitCost = cost * weights[id] / total / quantity, cash = 0,
                source = "Input cost allocated by observed output market value"})
        end
    end
    A.AddLedger({kind = "Disenchant", key = key, name = item.name, link = item.link, quantity = 1, cash = 0, cost = inputCost,
        outputs = recordedOutputs, outputPrices = outputPrices, expectedNet = expected and math.floor(expected * factor),
        actualNet = actual and math.floor(actual * factor),
        source = cost and total > 0 and "Recorded input cost transferred to DE outputs"
            or inputCost and "Consumed item; output cost allocation unavailable" or "Consumed item; acquisition cost unknown"})
end
function A.BudgetAllows(amount)
    local budget = A.Option("budget")
    return budget == 0 or (A.budgetSpent or 0) + amount <= budget
end
function A.RecordTrade(p, auctionID)
    local state = A.FeatureState(); if not state then return end
    local row = p.row or {key = p.key, name = p.name, quantity = p.quantity}
    if p.kind == "item" or p.kind == "commodity" then
        local quantity = p.kind == "item" and row.quantity or p.quantity
        A.AddLedger({kind = "Purchase", key = A.Market.CopyKey(row.key), name = row.name, link = row.link,
            quantity = quantity, remaining = quantity, unitCost = p.total / quantity, cash = -p.total, source = "Server confirmed"})
        A.budgetSpent = (A.budgetSpent or 0) + p.total
    elseif p.kind == "post" then
        local entry = A.AddLedger({kind = "Posting", key = A.Market.CopyKey(row.key), name = row.name, link = row.link,
            quantity = p.quantity, cash = -p.deposit, deposit = p.deposit, auctionID = auctionID, source = "Server confirmed"})
        state.posts[#state.posts + 1] = {auctionID = auctionID, ledgerID = entry.id, key = entry.key, name = row.name,
            link = row.link, remaining = p.quantity, price = p.price, deposit = p.deposit, at = time(), status = "Active"}
        A.RecordPostedAuction(p,auctionID)
    elseif p.kind == "cancel" then
        local lost
        for _, post in ipairs(state.posts) do
            if post.auctionID == row.auctionID and post.status == "Active" then
                lost = post.remaining == row.quantity and post.deposit or nil
                post.status = "Cancelled"; break
            end
        end
        A.AddLedger({kind = "Cancellation", key = row.key, name = row.name, quantity = row.quantity,
            cash = -(p.cost or 0), lostDeposit = lost, profit = lost and -lost - (p.cost or 0),
            source = lost and "Confirmed; deposit forfeited" or "Confirmed; original deposit unknown"})
    end
end
function A.RecordSale(invoice)
    local state, candidates = A.FeatureState(), {}
    for _, post in ipairs(state.posts) do
        if post.status == "Active" and post.name == invoice.name and post.remaining >= invoice.quantity
            and math.abs(post.price * invoice.quantity - invoice.gross) <= 1 then candidates[#candidates + 1] = post end
    end
    local matched = candidates[1]
    for _, candidate in ipairs(candidates) do
        if matched and A.Key(candidate.key) ~= A.Key(matched.key) then matched = nil; break end
    end
    local cost, knownCost, knownQuantity
    if matched then
        invoice.key, invoice.link = matched.key, matched.link
        matched.remaining = matched.remaining - invoice.quantity
        matched.deposit = math.max(0, matched.deposit - invoice.deposit)
        if matched.remaining == 0 then matched.status = "Sold" end
    elseif #candidates==0 and not invoice.key then
        -- A settled sale can outlive its posting receipt. Resolve only a
        -- single recorded identity, never a market-price or name guess across
        -- variants. Exhausted lots still participate in ambiguity detection.
        local identity,link,ambiguous
        for _,entry in ipairs(state.ledger)do
            if entry.name==invoice.name and entry.key and entry.at<=time() and entry.at>=time()-A.HISTORY_SECONDS
                and (entry.kind=="Purchase" or entry.kind=="Craft output" or entry.kind=="DE output" or entry.kind=="Transfer in") then
                if identity and A.Key(identity)~=A.Key(entry.key) then ambiguous=true;break end
                identity,link=entry.key,entry.link
            end
        end
        if not ambiguous then invoice.key,invoice.link=identity,link end
    end
    if invoice.key then cost,knownCost,knownQuantity=A.TakeRecordedCost(invoice.key,invoice.quantity) end
    return A.AddLedger({kind = "Sale", key = invoice.key, name = invoice.name, link = invoice.link,
        quantity = invoice.quantity, cash = invoice.gross + invoice.deposit - invoice.fee,
        proceeds = invoice.gross - invoice.fee, fee = invoice.fee, refund = invoice.deposit,
        cost = cost, knownCost = knownCost, knownQuantity = knownQuantity,
        profit = cost and invoice.gross - invoice.fee - cost,
        source = cost and "Settled invoice; recorded FIFO cost" or "Settled invoice; cost basis unknown"})
end
function A.SetLedgerCost(entry, total)
    if not entry or entry.kind ~= "Sale" or type(total) ~= "number" or total ~= total or total < 0 or total >= 1e14 then return false end
    entry.cost, entry.profit, entry.source = total, entry.proceeds - total, "Settled invoice; your cost basis"
    A.ledgerRevision = (A.ledgerRevision or 0) + 1
    return true
end
local function subjectMatches(subject, format)
    if not subject or not format then return false end
    local escaped = format:gsub("%%s", "\001"):gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("\001", ".+")
    return subject:match("^" .. escaped .. "$") ~= nil
end
A.MailSubjectMatches = subjectMatches
local function mailNumber(value)
    return type(value) == "number" and value == value and value >= 0 and value < 1e14
end
function A.ScanMailbox()
    if not A.mailOpen or not GetInboxNumItems or not GetInboxInvoiceInfo or not GetInboxHeaderInfo then return false end
    local state, used, completeRead = A.FeatureState(), {}, true
    if not state then return false end
    local count, total = GetInboxNumItems()
    if not mailNumber(count) or count ~= math.floor(count) then return false end
    local bySignature = {}
    for i, seen in ipairs(state.mailSeen) do
        if seen.active and type(seen.signature) == "string" and mailNumber(seen.expires) then
            local matches = bySignature[seen.signature] or {}
            bySignature[seen.signature] = matches
            matches[#matches + 1] = i
        end
    end
    for index = 1, count do
        local _, _, sender, subject, _, _, days = GetInboxHeaderInfo(index)
        if not sender or not subject or not mailNumber(days) then
            -- A loading unrelated letter must not hide a ready sale. Preserve
            -- every fingerprint until the whole inbox is readable, however.
            completeRead = false
        else
            local kind, name, _, bid, _, deposit, fee, _, _, _, quantity = GetInboxInvoiceInfo(index)
            local expired = not kind and subjectMatches(subject, AUCTION_EXPIRED_MAIL_SUBJECT)
            local itemLink = expired and GetInboxItemLink and GetInboxItemLink(index, 1)
            if expired and itemLink then
                local itemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
                name = itemInfo and itemInfo(itemLink)
                quantity = GetInboxItem and select(4, GetInboxItem(index, 1))
            end
            local saleReady = kind == "seller" and type(name) == "string" and name ~= ""
                and mailNumber(bid) and mailNumber(fee) and mailNumber(deposit) and A.TooltipQuantity(quantity)
            local expiredReady = expired and itemLink and name and A.TooltipQuantity(quantity)
            if saleReady or expiredReady then
                local signature = table.concat({kind or "Expired", sender, subject, name, tostring(bid or 0),
                    tostring(deposit or 0), tostring(fee or 0), tostring(quantity)}, "\031")
                local expires = time() + days * 86400
                local existing
                for _, i in ipairs(bySignature[signature] or {}) do
                    local seen = state.mailSeen[i]
                    if not used[i] and math.abs(seen.expires - expires) < 120 then existing = i; break end
                end
                if not existing then
                    if saleReady then
                        A.RecordSale({name = name, quantity = quantity, gross = bid, deposit = deposit, fee = fee})
                    else
                        local key = A.KeyForLink(itemLink)
                        local matched
                        for _, post in ipairs(state.posts) do
                            if post.status == "Active" and A.Key(post.key) == A.Key(key) and post.remaining == quantity then
                                if matched then matched = nil; break end
                                matched = post
                            end
                        end
                        local lost = matched and matched.deposit
                        if matched then matched.status, matched.deposit = "Expired", 0 end
                        A.AddLedger({kind = "Expiration", key = key, name = name, quantity = quantity, cash = 0,
                            lostDeposit = lost, profit = lost and -lost, source = lost and "Returned auction; deposit lost" or "Returned auction; deposit unknown"})
                    end
                    -- Do not mark a receipt as imported before it reaches the ledger.
                    state.mailSeen[#state.mailSeen + 1] = {signature = signature, sender = sender, subject = subject, expires = expires, active = true, at = time()}
                    existing = #state.mailSeen
                end
                used[existing] = true
            else
                if kind == "seller" or expired or not kind and subjectMatches(subject, AUCTION_SOLD_MAIL_SUBJECT) then completeRead = false end
                for _, seen in ipairs(state.mailSeen) do
                    if seen.active and seen.sender == sender and seen.subject == subject then completeRead = false; break end
                end
            end
        end
    end
    -- Paging or unresolved invoices must not retire unseen receipts: reopening
    -- the same mail would otherwise create duplicate income.
    if completeRead and (not total or count == total) then
        for i, seen in ipairs(state.mailSeen) do if not used[i] then seen.active = false end end
    end
    return completeRead
end
-- A cancellation fee is known even if the original deposit was not recorded.
-- Unknown sale costs never turn the sale's entire proceeds into profit.
function A.RealizedResult(entry)
    if entry.kind ~= "Sale" and entry.kind ~= "Expiration" and entry.kind ~= "Cancellation" and entry.kind ~= "Service" then return end
    if entry.profit ~= nil then return entry.profit, true end
    local fee = entry.kind == "Cancellation" and math.max(0, -(entry.cash or 0)) or 0
    return fee > 0 and -fee or nil, false
end
function A.LedgerRows()
    local rows = {}; local state = A.FeatureState()
    for i = #state.ledger, 1, -1 do
        local entry = state.ledger[i]
        if entry.at >= time() - 90 * 86400 then
            rows[#rows + 1] = {key = entry.key or A.BasicKey(0), name = entry.kind .. ": " .. (entry.name or "Unknown item"),
                link = entry.link, quantity = entry.quantity, price = entry.cash, profit = A.RealizedResult(entry), seen = entry.at,
                entry = entry, status = entry.source}
        end
    end
    return rows
end
function A.LedgerLabel(row)
    local entry=row.entry or row
    return (entry.kind and entry.kind..": " or "")..A.ItemLabel(entry,entry.name)
end
function A.LedgerTotals()
    local result = {cash = 0, profit = 0, unknown = 0, sales = 0}
    for _, row in ipairs(A.LedgerRows()) do
        local entry = row.entry
        result.cash = result.cash + (entry.cash or 0)
        local profit, complete = A.RealizedResult(entry)
        if profit ~= nil then result.profit = result.profit + profit end
        if complete == false then result.unknown = result.unknown + 1 end
        if entry.kind == "Sale" then result.sales = result.sales + 1 end
    end
    return result
end
function A.NewProfitReport(days, stamp)
    local result = {days = days, from = stamp - days * 86400, to = stamp, buckets = {},
        gains = 0, losses = 0, profit = 0, cash = 0, purchases = 0, saleNet = 0, soldCost = 0,
        saleFees = 0, cancelFees = 0, deposits = 0, refunds = 0, lostDeposits = 0,
        sales = 0, units = 0, outcomes = 0, unknown = 0, valued = 0, cashEvents = 0,
        wins = 0, lossesCount = 0, even = 0, oldest = nil}
    result.step = days == 1 and 3600 or 86400
    local count = days == 1 and 24 or days
    for i = 1, count do
        result.buckets[i] = {from = result.from + (i - 1) * result.step, to = result.from + i * result.step,
            profit = 0, gains = 0, losses = 0, cash = 0, purchases = 0, unknown = 0, outcomes = 0, valued = 0}
    end
    return result
end
function A.AccumulateProfit(result, entry)
    local stamp, count = result.to, #result.buckets
        if entry.at >= stamp - A.HISTORY_SECONDS and entry.at <= stamp then
            result.oldest = math.min(result.oldest or entry.at, entry.at)
        end
        if entry.at >= result.from and entry.at <= stamp then
            local bucket = result.buckets[math.min(count, math.floor((entry.at - result.from) / result.step) + 1)]
            local kind = entry.kind
            local profit, complete = A.RealizedResult(entry)
            if complete ~= nil then
                result.outcomes, bucket.outcomes = result.outcomes + 1, bucket.outcomes + 1
                if not complete then result.unknown, bucket.unknown = result.unknown + 1, bucket.unknown + 1 end
                if profit ~= nil then
                    result.profit, bucket.profit = result.profit + profit, bucket.profit + profit
                    result.valued, bucket.valued = result.valued + 1, bucket.valued + 1
                    if profit > 0 then
                        result.gains, bucket.gains = result.gains + profit, bucket.gains + profit
                        result.wins = result.wins + 1
                    elseif profit < 0 then
                        result.losses, bucket.losses = result.losses - profit, bucket.losses - profit
                        result.lossesCount = result.lossesCount + 1
                    else result.even = result.even + 1 end
                end
            end
            if kind == "Sale" or kind == "Purchase" or kind == "Posting" or kind == "Cancellation" or kind == "Expiration" or kind == "Service" or kind == "Transfer in" or kind == "Transfer out" then
                local cash = entry.cash or 0
                result.cash, bucket.cash = result.cash + cash, bucket.cash + cash
                result.cashEvents = result.cashEvents + 1
            end
            if kind == "Sale" then
                result.sales, result.units = result.sales + 1, result.units + (entry.quantity or 0)
                result.saleNet, result.saleFees = result.saleNet + (entry.proceeds or 0), result.saleFees + (entry.fee or 0)
                result.refunds, result.soldCost = result.refunds + (entry.refund or 0), result.soldCost + (entry.cost or 0)
            elseif kind == "Purchase" then
                local spent = math.max(0, -(entry.cash or 0))
                result.purchases = result.purchases + spent
                bucket.purchases = bucket.purchases + spent
            elseif kind == "Posting" then result.deposits = result.deposits + (entry.deposit or math.max(0, -(entry.cash or 0)))
            elseif kind == "Cancellation" then result.cancelFees = result.cancelFees + math.max(0, -(entry.cash or 0)) end
            if kind == "Cancellation" or kind == "Expiration" then result.lostDeposits = result.lostDeposits + (entry.lostDeposit or 0) end
        end
end
function A.FinishProfitReport(result)
    local cumulative, cash = 0, 0
    for _, bucket in ipairs(result.buckets) do
        cumulative, cash = cumulative + bucket.profit, cash + bucket.cash
        bucket.cumulative, bucket.cumulativeCash = cumulative, cash
    end
    return result
end
function A.ProfitLoss(days)
    days = (days == 1 or days == 7 or days == 30 or days == 90) and days or 30
    local state, stamp = A.FeatureState(), time()
    local cache, revision, minute = A.profitLossCache, A.ledgerRevision or 0, math.floor(stamp / 60)
    if cache and cache.state == state and cache.ledger == state.ledger and cache.days == days
        and cache.revision == revision and cache.minute == minute then return cache.result end
    local result = A.NewProfitReport(days, stamp)
    for _, entry in ipairs(state.ledger) do A.AccumulateProfit(result, entry) end
    A.FinishProfitReport(result)
    A.profitLossCache = {state = state, ledger = state.ledger, days = days, revision = revision, minute = minute, result = result}
    return result
end
function A.PruneFeatureHistory(cutoff)
    for scope, saved in pairs(A.db.inventory or {}) do
        for _, place in ipairs({"bags", "bank", "mail", "auctions"}) do if saved[place] and saved[place].at < cutoff then saved[place] = nil end end
        if not saved.bags and not saved.bank and not saved.mail and not saved.auctions then A.db.inventory[scope] = nil end
    end
    for _, state in pairs(A.db.features or {}) do
        local queue = state.sellingQueue or {}
        for i = #queue, 1, -1 do if queue[i].postedAt and queue[i].postedAt < cutoff then table.remove(queue, i) end end
        local repost = state.repostQueue or {}
        for i = #repost, 1, -1 do if repost[i].completedAt and repost[i].completedAt < cutoff then table.remove(repost, i) end end
        for key, depth in pairs(state.depth or {}) do if depth.at < cutoff then state.depth[key] = nil end end
        for _, field in ipairs({"ledger", "mailSeen", "posts", "serviceLog", "gatherSessions", "walletHistory"}) do
            local kept = {}
            for _, entry in ipairs(state[field] or {}) do if (entry.at or 0) >= cutoff then kept[#kept + 1] = entry end end
            state[field] = kept
        end
        for _, field in ipairs({"vendorQuotes", "vendorStock", "cooldowns"}) do
            for key, entry in pairs(state[field] or {}) do if (entry.at or 0) < cutoff then state[field][key] = nil end end
        end
        for key, samples in pairs(state.learning or {}) do
            local kept = {}; for _, event in ipairs(samples.events) do if event.at >= cutoff then kept[#kept + 1] = event end end
            if #kept == 0 then state.learning[key] = nil else samples.events = kept end
        end
    end
end
