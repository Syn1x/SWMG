local _, A = ...
function A.AddLedger(entry)
    local state = A.FeatureState(); if not state then return end
    entry.id, entry.at = state.nextLedgerID, entry.at or time()
    if entry.kind=="Purchase" and entry.origin=="Sniper" then entry.sniperSession=state.sniperSession end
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

-- Step once per chat line, so simultaneous sales get distinct colors.
local stampStep = 7
local function nextSaleColor()
    if not A.Option("glow") then return "|cffa8bde5" end
    local r, g, b = A.RainbowColor(stampStep / 12)
    stampStep = (stampStep + 1) % 12
    -- Keep the dark end of the wave legible against the chat background.
    local span = 80 + 47 * A.Option("glowBrightness")
    return string.format("|cff%02x%02x%02x", 128 + math.floor(span * r),
        128 + math.floor(span * g), 128 + math.floor(span * b))
end

local function printSaleMessage(message,frame,at)
    -- Stamp receipt time once; hidden chat tabs retain that time when viewed later.
    local stamp=nextSaleColor().."["..date("%H:%M:%S",at or time()).."]|r "
    frame:AddMessage(stamp..message)
end
local function chatIcon(icon)
    if type(icon)=="number" and icon>0 or type(icon)=="string" and icon~="" and not icon:find("|",1,true) then
        return "|T"..icon..":14:14:0:0:64:64:4:60:4:60|t "
    end
    return ""
end
local function saleItemText(item,id)
    if item:find("|T",1,true) then return item end
    -- Keep the original colored link intact. Plain system notices can also
    -- identify the item through a matching sold row or WoW's item cache.
    local getIcon=C_Item and C_Item.GetItemIconByID or GetItemIcon
    local instant=C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    local icon=id and getIcon and getIcon(id)
    if not icon and instant then icon=select(5,instant(id or item)) end
    if not icon and C_Item and C_Item.GetItemInfo then icon=select(10,C_Item.GetItemInfo(id or item)) end
    return chatIcon(icon)..item
end
local function quantityText(quantity)
    return quantity and (" |cffffd166x"..quantity.."|r") or " |cff9a9a9a(quantity unavailable)|r"
end
local function playSaleSound()
    -- Native coin sound, also used for confirmed cancellations. Optional
    -- audio must not interrupt chat delivery or transaction observers.
    if A.Option("saleSound") and type(PlaySound)=="function" then pcall(PlaySound,891) end
end
function A.TestSaleChat()
    local frame,name=A.SaleChatWindow()
    local enabled=A.Option("saleAlerts")
    printSaleMessage("|cff5fe3a1Test:|r "..chatIcon("Interface\\Icons\\INV_Potion_76").."Sale alert preview"..quantityText(5)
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
    if not A.db then A.saleQuantityState=nil;return end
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
    if match then match.remaining=match.remaining-1;return quantity,match.itemID end
end
local function deliverSale(receipt)
    if receipt.printed or receipt.db~=A.db or receipt.scope~=A.Market.scope then return end
    receipt.printed=true
    local quantity,itemID=saleQuantity(receipt)
    receipt.quantity,receipt.itemID=quantity,receipt.itemID or itemID
    A.RememberSaleTime(receipt)
    if not receipt.chat or not A.Option("saleAlerts") then return end
    local ok,item=pcall(saleItemText,receipt.item,receipt.itemID or itemID)
    printSaleMessage("|cff5fe3a1Sold:|r "..(ok and item or receipt.item)..quantityText(quantity),A.SaleChatWindow(),receipt.stamp)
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
    local chat=A.Option("saleAlerts")
    local now,receipts=GetTime(),A.saleNotices or {}
    A.saleNotices,A.saleAlertReceipts=receipts,chat and receipts or nil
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
            A.RememberSaleTime(receipt)
            return
        end
    end
    if #receipts >= 64 then table.remove(receipts, 1) end
    local receipt={name=name,item=item,itemID=A.ItemID(item),auctionID=auctionID,db=A.db,scope=A.Market.scope,
        sources={[event]=true},at=now,stamp=time()}
    receipt.chat=chat
    A.RememberSaleTime(receipt)
    receipts[#receipts + 1]=receipt
    -- Let companion notices supply the ID and native sold rows arrive first.
    -- One short timer per sale; no polling, AH requests or idle-frame work.
    if C_Timer and type(C_Timer.After)=="function" then
        C_Timer.After(.25,function()deliverSale(receipt)end)
    else deliverSale(receipt) end
end

-- Append-only between pruning and character merges. Keep references in
-- ledger order, including exhausted lots a cancellation may return. Balances
-- still live on the receipts, and this index never goes into SavedVariables.
local costIndex,emptyLots=nil,{}
-- Session counters only. No extra history and no per-frame ledger walk.
function A.CostCheck(kind,name,reason)
    local state=A.FeatureState()
    local d=A.costChecks
    if not d or d.state~=state then d={state=state};A.costChecks=d end
    d[kind]=(d[kind] or 0)+1
    if reason then d.last=(name or "Item").." - "..reason end
end
function A.CostEntries(state,key)
    local ledger=state.ledger
    local idx=costIndex
    if not idx or idx.ledger~=ledger or #ledger<idx.count or ledger[idx.count]~=idx.tail then
        idx={ledger=ledger,count=0,items={}}
        costIndex=idx
    end
    for i=idx.count+1,#ledger do
        local e=ledger[i]
        if e.key and e.key.itemID and (e.kind=="Purchase" or e.kind=="DE output" or e.kind=="Craft output" or e.kind=="Transfer in") then
            local id=e.key.itemID
            local lots=idx.items[id]
            if not lots then lots={};idx.items[id]=lots end
            lots[#lots+1]=e
        end
    end
    idx.count,idx.tail=#ledger,ledger[#ledger]
    return idx.items[key.itemID] or emptyLots
end
function A.CostLots(key, quantity, consume, through, held, order)
    local state, remaining, cost, known, complete = A.FeatureState(), quantity, 0, 0, true
    local changed=false
    local now,token=time(),A.Key(key)
    local cutoff=now-A.HISTORY_SECONDS
    through=math.min(through or now,now)
    local reserved=consume and order and order.amounts[token] or 0
    local function take(entry,limit)
        local n=math.min(remaining,entry.remaining,limit)
        if held then held[#held+1]={id=entry.id,unitCost=entry.unitCost,quantity=n} end
        if entry.unitCost~=nil then cost,known=cost+n*entry.unitCost,known+n else complete=false end
        remaining=remaining-n
        if consume then entry.remaining=entry.remaining-n;changed=true end
        return n
    end
    -- Defer ordinary stock only for an active, delivered recipe order.
    -- Keep FIFO within the order and for any other reagents in this craft.
    local deferred=reserved>0 and {} or nil
    for _,entry in ipairs(A.CostEntries(state,key)) do
        if (entry.remaining or 0)>0 and entry.at>=cutoff and entry.at<=through
            and A.Key(entry.key)==token then
            if deferred then
                if reserved>0 and entry.craftFor==order.key and entry.at>=(order.at or 0) then
                    reserved=reserved-take(entry,reserved)
                end
                if entry.remaining>0 then deferred[#deferred+1]=entry end
            else take(entry,remaining) end
            if remaining==0 then break end
        end
    end
    if deferred and remaining>0 then
        for _,entry in ipairs(deferred) do take(entry,remaining);if remaining==0 then break end end
    end
    if changed then A.ledgerRevision=(A.ledgerRevision or 0)+1 end
    return remaining == 0 and complete and cost or nil, cost, known, quantity-remaining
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
    local settings=A.db.settings
    if cost and total > 0 then
        for id, quantity in pairs(outputs) do
            A.AddLedger({kind = "DE output", key = A.KeyForLink(id), name = A.Materials[id] or tostring(id), quantity = quantity,
                remaining = quantity, unitCost = cost * weights[id] / total / quantity, cash = 0,
                source = "Input cost allocated by observed output market value"})
        end
    end
    A.AddLedger({kind = "Disenchant", key = key, name = item.name, link = item.link, quantity = 1, cash = 0, cost = inputCost,
        outputs = recordedOutputs, outputPrices = outputPrices, expectedNet = expected and A.NetProceeds(expected,settings.cut,settings.haircut),
        actualNet = actual and A.NetProceeds(actual,settings.cut,settings.haircut),
        source = cost and total > 0 and "Recorded input cost transferred to DE outputs"
            or inputCost and "Consumed item; output cost allocation unavailable" or "Consumed item; acquisition cost unknown"})
end
function A.BudgetAllows(amount)
    local budget = A.Option("budget")
    return budget == 0 or (A.budgetSpent or 0) + amount <= budget
end
function A.RecordTrade(p, auctionID)
    local state = A.FeatureState(); if not state then return end
    local row = p.row or {key = p.key, name = p.name, link = p.link, quantity = p.quantity}
    if p.kind == "item" or p.kind == "commodity" then
        local quantity = p.kind == "item" and row.quantity or p.quantity
        local plan=p.craftOrder and p.craftOrder.plan
        A.AddLedger({kind = "Purchase", key = A.Market.CopyKey(row.key), name = row.name, link = row.link,
            quantity = quantity, remaining = quantity, unitCost = p.total / quantity, cash = -p.total, source = "Server confirmed",
            craftFor=plan and not plan.writ and plan.reservationKey or nil,
            origin = p.sniperOrder and "Sniper" or nil})
        A.budgetSpent = (A.budgetSpent or 0) + p.total
    elseif p.kind == "post" then
        local entry = A.AddLedger({kind = "Posting", key = A.Market.CopyKey(row.key), name = row.name, link = row.link,
            quantity = p.quantity, cash = -p.deposit, deposit = p.deposit, auctionID = auctionID, source = "Server confirmed"})
        state.posts[#state.posts + 1] = {auctionID = auctionID, ledgerID = entry.id, key = entry.key, name = row.name,
            link = row.link, remaining = p.quantity, price = p.price, deposit = p.deposit, at = time(), status = "Active",
            neutral=A.Market.neutralScope~=nil}
        local post=state.posts[#state.posts]
        local hours=({2,8,24})[p.duration]
        if hours then post.endsAt=post.at+hours*3600 end
        A.HoldPostedCosts(post)
        A.RecordPostedAuction(p,auctionID)
    elseif p.kind == "cancel" then
        local lost
        for _, post in ipairs(state.posts) do
            if post.auctionID == row.auctionID and post.status == "Active" then
                lost = post.remaining == row.quantity and post.deposit or nil
                local returned=math.min(post.remaining,row.quantity)
                post.returned=returned
                post.remaining=post.remaining-returned
                A.ReturnPostedCosts(post,returned)
                if post.remaining==0 then post.status="Cancelled" else post.deposit=0 end
                break
            end
        end
        A.AddLedger({kind = "Cancellation", key = row.key, name = row.name, quantity = row.quantity,
            cash = -(p.cost or 0), lostDeposit = lost, profit = lost and -lost - (p.cost or 0),
            source = lost and "Confirmed; deposit forfeited" or "Confirmed; original deposit unknown"})
    end
end
function A.RecordSale(invoice)
    local state,candidates,now=A.FeatureState(),{},time()
    local posts,exact={},false
    for _, post in ipairs(state.posts) do
        if post.status == "Active" and post.name == invoice.name and post.remaining>0
            and (not invoice.key or A.Key(post.key)==A.Key(invoice.key))
            and (not post.at or post.at>=now-32*86400 and post.at<=now)
            and math.abs(post.price * invoice.quantity - invoice.gross) <= 1 then
            local same=post.price*invoice.quantity==invoice.gross
            if same and not exact then posts,candidates,exact={},{},true end
            if same or not exact then
                posts[#posts+1]=post
                if post.remaining>=invoice.quantity then candidates[#candidates+1]=post end
            end
        end
    end
    local eligible=A.SaleCandidates(state,invoice,candidates,now)
    local group=A.GroupedSale(state,invoice,posts,eligible,now)
    -- An auction disappearing can also mean it sold. Fall back to the
    -- original receipt candidates when no alternative listing exists.
    if #eligible>0 then candidates=eligible end
    local soldAt,chosen,clock
    if group then
        soldAt,clock=group.at,group.clock
    elseif #posts>0 and #candidates==0 then
        -- Unresolved split invoice. Don't consume a different sale notice.
        soldAt=now
        local identity=posts[1]
        for _,p in ipairs(posts) do
            if A.Key(p.key)~=A.Key(identity.key) then identity=nil;break end
        end
        if identity then invoice.key,invoice.link=identity.key,identity.link end
    else soldAt,chosen,clock=A.ResolveSaleTime(state,invoice,candidates) end
    local matched = not group and (chosen or candidates[1])
    for _, candidate in ipairs(candidates) do
        if not chosen and matched and A.Key(candidate.key) ~= A.Key(matched.key) then matched = nil; break end
    end
    local cost, knownCost, knownQuantity
    if group then
        invoice.key,invoice.link=group.key,group.link
        knownCost,knownQuantity=group.cost,group.known
        if knownQuantity==invoice.quantity then cost=knownCost end
    elseif matched then
        invoice.key, invoice.link = matched.key, matched.link
        matched.remaining = matched.remaining - invoice.quantity
        if matched.pendingReturn then matched.pendingReturn=math.min(matched.pendingReturn,matched.remaining) end
        matched.deposit = math.max(0, matched.deposit - invoice.deposit)
        if matched.remaining == 0 then matched.status = "Sold";matched.pendingReturn=nil end
    elseif #posts==0 and not invoice.key then
        -- A settled sale can outlive its posting receipt. Resolve only a
        -- single recorded identity, never a market-price or name guess across
        -- variants. Exhausted lots still participate in ambiguity detection.
        local identity,link,ambiguous
        for _,entry in ipairs(state.ledger)do
            if entry.name==invoice.name and entry.key and entry.at<=soldAt and entry.at>=now-A.HISTORY_SECONDS
                and (entry.kind=="Purchase" or entry.kind=="Craft output" or entry.kind=="DE output" or entry.kind=="Transfer in") then
                if identity and A.Key(identity)~=A.Key(entry.key) then ambiguous=true;break end
                identity,link=entry.key,entry.link
            end
        end
        if not ambiguous then invoice.key,invoice.link=identity,link end
    end
    if matched and matched.lots then
        knownCost,knownQuantity=A.SettlePostedCosts(matched,invoice.quantity)
        if knownQuantity==invoice.quantity then cost=knownCost end
    elseif not group and invoice.key and (matched or #posts==0) then
        cost,knownCost,knownQuantity=A.CostLots(invoice.key,invoice.quantity,true,soldAt)
    end
    if not cost then
        A.CostCheck("sales",invoice.name,(matched or group) and "listing has incomplete costs"
            or #posts>0 and "ambiguous sale receipt" or "no matching purchase or craft")
    end
    return A.AddLedger({kind = "Sale", key = invoice.key, name = invoice.name, link = invoice.link,
        at=soldAt,recordedAt=now,saleClock=clock,
        buyer = invoice.buyer,
        quantity = invoice.quantity, cash = invoice.gross + invoice.deposit - invoice.fee,
        proceeds = invoice.gross - invoice.fee, fee = invoice.fee, refund = invoice.deposit,
        cost = cost, knownCost = knownCost, knownQuantity = knownQuantity,
        profit = cost and invoice.gross - invoice.fee - cost,
        source=group and cost and "Settled invoice from multiple listings"
            or cost and "Settled invoice; recorded FIFO cost"
            or (knownQuantity or 0)>0 and ("Settled invoice. Costs recorded for "..knownQuantity.." of "..invoice.quantity.." units.")
            or "Settled invoice; cost basis unknown"})
end
function A.CanSetLedgerCost(entry)
    return entry and entry.kind=="Sale" and type(entry.proceeds)=="number"
        and entry.proceeds>=0 and entry.proceeds<math.huge
end
function A.SetLedgerCost(entry, total)
    if not A.CanSetLedgerCost(entry) or type(total) ~= "number" or total ~= total or total < 0 or total >= 1e14 then return false end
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
function A.SaleMailSignature(kind, sender, subject, name, bid, deposit, fee, quantity)
    if kind == "seller" and type(name) == "string" and name ~= "" and mailNumber(bid)
        and mailNumber(deposit) and mailNumber(fee) and A.TooltipQuantity(quantity) then
        return table.concat({kind, sender, subject, name, tostring(bid), tostring(deposit), tostring(fee), tostring(quantity)}, "\031")
    end
end
local function readMailboxReceipt(index,activeSubjects)
    local _,_,sender,subject,money,_,days=GetInboxHeaderInfo(index)
    if not sender or not subject or not mailNumber(days) then return nil,false end
    local kind,name,player,bid,_,deposit,fee,_,_,_,quantity,commerce=GetInboxInvoiceInfo(index)
    local sale=A.SaleMailSignature(kind,sender,subject,name,bid,deposit,fee,quantity)
    local expired=not kind and subjectMatches(subject,AUCTION_EXPIRED_MAIL_SUBJECT)
    local signature,link=sale
    local cancelled=not kind and subjectMatches(subject,AUCTION_REMOVED_MAIL_SUBJECT)
    if (expired or cancelled) and GetInboxItemLink then
        link=GetInboxItemLink(index,1)
        if link then
            local info=C_Item and C_Item.GetItemInfo or GetItemInfo
            name=info and info(link)
            quantity=GetInboxItem and select(4,GetInboxItem(index,1))
            if name and A.TooltipQuantity(quantity) then
                signature=table.concat({cancelled and "Cancelled" or "Expired",sender,subject,name,tostring(bid or 0),tostring(deposit or 0),tostring(fee or 0),tostring(quantity)},"\031")
            end
        end
    end
    if signature then
        return {index=index,signature=signature,sale=sale,cancelled=cancelled,name=name,gross=bid,deposit=deposit,fee=fee,quantity=quantity,
            buyer=sale and A.AuctionBuyerName(player,commerce) or nil,link=link,
            money=money,expires=time()+days*86400,sender=sender,subject=subject},true
    end
    if kind=="seller" or expired or cancelled or not kind and subjectMatches(subject,AUCTION_SOLD_MAIL_SUBJECT) then return nil,false end
    if activeSubjects[sender] and activeSubjects[sender][subject] then return nil,false end
    return nil,true
end
local function matchMailboxReceipt(letter,bucket,used,exact)
    local best,score
    for _,seen in ipairs(bucket) do
        if not used[seen] and (not seen.goldCollected or letter.money==0)
            and (letter.buyer==seen.buyer or not exact and (not letter.buyer or not seen.buyer)) then
            -- Days left can stay frozen until the next server refresh. Among
            -- outstanding copies use expiry to break ties, not as a mail ID.
            local distance=math.abs(seen.expires-letter.expires)
            if not letter.sale and distance>=120 then distance=nil end
            if distance and (not letter.sale or seen.expires+120>=time() or distance<120) then
                local rank=(letter.money==0 and not seen.goldCollected and 1e10 or 0)+distance
                if not score or rank<score then best,score=seen,rank end
            end
        end
    end
    return best
end
local function recordMailboxReceipt(state,letter)
    local entry
    if letter.sale then
        entry=A.RecordSale(letter)
    else
        local key=A.KeyForLink(letter.link)
        local lost=A.ReleaseReturnedItem(state,key,letter.quantity,letter.cancelled)
        if not letter.cancelled then
            A.AddLedger({kind="Expiration",key=key,name=letter.name,quantity=letter.quantity,cash=0,
                lostDeposit=lost,profit=lost and -lost,source=lost and "Returned auction; deposit lost" or "Returned auction; deposit unknown"})
        end
    end
    local seen={signature=letter.signature,sender=letter.sender,subject=letter.subject,expires=letter.expires,
        active=true,at=time(),buyer=letter.buyer,ledgerID=entry and entry.id or nil}
    state.mailSeen[#state.mailSeen+1]=seen
    return seen
end
function A.ScanMailbox(collectIndex)
    if not A.mailOpen or not GetInboxNumItems or not GetInboxInvoiceInfo or not GetInboxHeaderInfo then return false end
    local state=A.FeatureState()
    if not state then return false end
    local count,total=GetInboxNumItems()
    if not mailNumber(count) or count~=math.floor(count) then return false end
    local bySignature,used,letters,activeSubjects={},{},{},{}
    for _,seen in ipairs(state.mailSeen) do
        if seen.active then
            if seen.sender and seen.subject then
                local subjects=activeSubjects[seen.sender]
                if not subjects then subjects={};activeSubjects[seen.sender]=subjects end
                subjects[seen.subject]=true
            end
            if type(seen.signature)=="string" and mailNumber(seen.expires) then
                local bucket=bySignature[seen.signature] or {}
                bySignature[seen.signature]=bucket
                bucket[#bucket+1]=seen
            end
        end
    end
    local completeRead=true
    -- Reserve exact buyer matches first. An anonymous invoice at a lower
    -- inbox index must not take the receipt for a later named invoice.
    local copies,paid={},{}
    for index=1,count do
        local letter,ready=readMailboxReceipt(index,activeSubjects)
        if not ready then completeRead=false end
        if letter then
            letters[#letters+1]=letter
            local key=letter.signature
            copies[key]=(copies[key] or 0)+1
            if letter.sale and letter.money and letter.money>0 then paid[key]=(paid[key] or 0)+1 end
        end
    end
    local completeInbox=completeRead and (not total or count==total) and not A.Mailbox.awaitingInbox
    local pending=A.Mailbox.nativeCollection
    if pending and (pending.state~=state or GetTime()-pending.at>12) then
        A.Mailbox.nativeCollection=nil
    elseif pending and completeInbox and (paid[pending.key] or 0)<pending.copies then
        pending.receipt.goldCollected=true
        A.Mailbox.nativeCollection=nil
    end
    for _,letter in ipairs(letters) do
        local bucket=bySignature[letter.signature]
        if bucket then
            letter.seen=matchMailboxReceipt(letter,bucket,used,true)
            if letter.seen then used[letter.seen]=true end
        end
    end
    local selected,selectedExpiry,selectedPaid,ledgerByID
    for _,letter in ipairs(letters) do
        local bucket=bySignature[letter.signature]
        local seen=letter.seen or bucket and matchMailboxReceipt(letter,bucket,used,false)
        if not seen then
            seen=recordMailboxReceipt(state,letter)
        elseif letter.buyer and not seen.buyer and seen.ledgerID and completeRead and (not total or count==total)
            and #bucket==1 and copies[letter.signature]==1 then
            -- The client can load the buyer after the amount. Backfill only
            -- this receipt's linked sale when the invoice is unambiguous.
            if not ledgerByID then
                ledgerByID={}
                for _,entry in ipairs(state.ledger) do if entry.id then ledgerByID[entry.id]=entry end end
            end
            local entry=ledgerByID[seen.ledgerID]
            if entry and entry.kind=="Sale" and not entry.buyer then
                entry.buyer,seen.buyer=letter.buyer,letter.buyer
                A.ledgerRevision=(A.ledgerRevision or 0)+1
            end
        end
        used[seen]=true
        if letter.sale and letter.money==0 then seen.goldCollected=true end
        if letter.index==collectIndex and letter.sale then
            selected,selectedExpiry=seen,letter.expires
            if letter.money and letter.money>0 then selectedPaid=paid[letter.signature] end
        end
    end
    -- Partial inbox reads cannot retire receipts from an unread page.
    if completeInbox then
        for _,seen in ipairs(state.mailSeen) do if not used[seen] then seen.active=false end end
    end
    return completeRead,selected and selected.signature,selectedExpiry,selected,selectedPaid
end
-- A cancellation fee is known even if the original deposit was not recorded.
-- Unknown sale costs never turn the sale's entire proceeds into profit.
function A.RealizedResult(entry)
    if entry.kind ~= "Sale" and entry.kind ~= "Expiration" and entry.kind ~= "Cancellation" and entry.kind ~= "Service" then return end
    if entry.profit ~= nil then return entry.profit, true end
    -- A settled stack has a uniform unit price. Allocate its actual net
    -- proceeds (including the fee) only to units with a recorded cost.
    -- Keep false so the remaining cost is still flagged as incomplete.
    if entry.kind=="Sale" and type(entry.knownQuantity)=="number" and entry.knownQuantity>0
        and type(entry.quantity)=="number" and entry.knownQuantity<=entry.quantity
        and type(entry.proceeds)=="number" and type(entry.knownCost)=="number"
        and (entry.proceeds+(entry.fee or 0))%entry.quantity==0 then
        return entry.proceeds*(entry.knownQuantity/entry.quantity)-entry.knownCost,entry.knownQuantity==entry.quantity
    end
    if entry.mageService then
        local profit=A.MageTrades.Profit(entry)
        if profit~=nil then return profit,true end
    end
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
function A.LocalMidnight(stamp, daysAhead)
    local day = date("*t", stamp)
    day.hour, day.min, day.sec, day.isdst = 0, 0, 0, nil
    day.day = day.day + (daysAhead or 0)
    return time(day)
end

local function profitBucket(first,last)
    return {from=first,to=last,profit=0,gains=0,losses=0,cash=0,purchases=0,
        unknown=0,outcomes=0,valued=0,cashEvents=0}
end

function A.NewProfitReport(days, stamp, calendar)
    local result = {days = days, from = stamp - days * 86400, to = stamp, buckets = {},
        gains = 0, losses = 0, profit = 0, cash = 0, purchases = 0, saleNet = 0, soldCost = 0,
        saleFees = 0, cancelFees = 0, deposits = 0, refunds = 0, lostDeposits = 0,
        sales = 0, units = 0, outcomes = 0, unknown = 0, valued = 0, cashEvents = 0,
        wins = 0, lossesCount = 0, even = 0, oldest = nil}
    result.step = days == 1 and 3600 or 86400
    local count = days == 1 and 24 or days
    for i = 1, count do
        result.buckets[i] = profitBucket(result.from+(i-1)*result.step,result.from+i*result.step)
    end
    if calendar then
        result.daily,result.byDate={},{}
        local first=A.LocalMidnight(result.from)
        while first<=stamp do
            local following=A.LocalMidnight(first,1)
            local bucket=profitBucket(math.max(first,result.from),math.min(following,stamp))
            bucket.date=first
            bucket.partial=bucket.from>first or bucket.to<following
            result.daily[#result.daily+1]=bucket
            result.byDate[date("%Y-%m-%d",first)]=bucket
            first=following
        end
    end
    return result
end
local function addOutcome(bucket,profit,complete)
    bucket.outcomes=bucket.outcomes+1
    if not complete then bucket.unknown=bucket.unknown+1 end
    if profit~=nil then
        bucket.profit=bucket.profit+profit
        bucket.valued=bucket.valued+1
        if profit>0 then bucket.gains=bucket.gains+profit else bucket.losses=bucket.losses-profit end
    end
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
            local day=result.byDate and result.byDate[date("%Y-%m-%d",entry.at)]
            if complete ~= nil then
                addOutcome(result,profit,complete)
                addOutcome(bucket,profit,complete)
                if day then addOutcome(day,profit,complete) end
                if profit and profit>0 then result.wins=result.wins+1
                elseif profit and profit<0 then result.lossesCount=result.lossesCount+1
                elseif profit==0 then result.even=result.even+1 end
            end
            if kind == "Sale" or kind == "Purchase" or kind == "Posting" or kind == "Cancellation" or kind == "Expiration" or kind == "Service" or kind == "Transfer in" or kind == "Transfer out" then
                local cash = entry.cash or 0
                result.cash, bucket.cash = result.cash + cash, bucket.cash + cash
                result.cashEvents = result.cashEvents + 1
                if day then day.cash,day.cashEvents=day.cash+cash,day.cashEvents+1 end
            end
            if kind == "Sale" then
                result.sales, result.units = result.sales + 1, result.units + (entry.quantity or 0)
                result.saleNet, result.saleFees = result.saleNet + (entry.proceeds or 0), result.saleFees + (entry.fee or 0)
                result.refunds, result.soldCost = result.refunds + (entry.refund or 0), result.soldCost + (entry.cost or (profit~=nil and entry.knownCost) or 0)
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
    result.byDate=nil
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
-- Preserve list identity and cached views when nothing has expired. Entries
-- can arrive out of timestamp order (e.g. mail collected the next day).
local function retainedEntries(list,cutoff)
    if not list then return {} end
    local kept
    for i,entry in ipairs(list) do
        if (entry.at or 0)<cutoff then
            if not kept then
                kept={}
                for j=1,i-1 do kept[j]=list[j] end
            end
        elseif kept then kept[#kept+1]=entry end
    end
    return kept or list
end
function A.PruneFeatureHistory(cutoff)
    for scope, saved in pairs(A.db.inventory or {}) do
        for _, place in ipairs({"bags", "bank", "mail", "auctions", "neutralAuctions"}) do if saved[place] and saved[place].at < cutoff then saved[place] = nil end end
        if not saved.bags and not saved.bank and not saved.mail and not saved.auctions and not saved.neutralAuctions then A.db.inventory[scope] = nil end
    end
    for _, state in pairs(A.db.features or {}) do
        for _,field in ipairs({"depth","neutralDepth"}) do
            for key, depth in pairs(state[field] or {}) do if depth.at < cutoff then state[field][key] = nil end end
        end
        for _, field in ipairs({"ledger", "mailSeen", "posts", "saleMoments", "serviceLog", "gatherSessions", "walletHistory"}) do
            local old=state[field]
            state[field]=retainedEntries(old,cutoff)
            if field=="ledger" and old and old~=state[field] then
                if costIndex and costIndex.ledger==old then costIndex=nil end
                if A.profitLossCache and A.profitLossCache.ledger==old then A.profitLossCache=nil end
                A.ledgerRevision=(A.ledgerRevision or 0)+1
            end
        end
        for _, field in ipairs({"vendorQuotes", "vendorStock", "cooldowns"}) do
            for key, entry in pairs(state[field] or {}) do if (entry.at or 0) < cutoff then state[field][key] = nil end end
        end
        for key, samples in pairs(state.learning or {}) do
            local kept=retainedEntries(samples.events,cutoff)
            if #kept == 0 then state.learning[key] = nil else samples.events = kept end
        end
    end
end
