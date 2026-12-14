local _, A = ...
local Mage = {}
A.MageTrades = Mage

function Mage.IsMage()
    return UnitClass and select(2, UnitClass("player")) == "MAGE"
end

local defaultPortalCost = 2000
local day = 86400

function Mage.PortalCost()
    return A.FeatureState().magePortalCost or defaultPortalCost
end

function Mage.Profit(entry)
    if entry.kind ~= "Service" or not entry.cash then return end
    if entry.mageService == "Water" then return entry.cash end
    if entry.mageService == "Portal" then return entry.cash - (entry.cost or defaultPortalCost) end
end

function Mage.AddIncome(totals, entry)
    local kind = entry.mageService
    if entry.kind ~= "Service" or (kind ~= "Water" and kind ~= "Portal") then return false end
    totals[kind] = totals[kind] + (entry.cash or 0)
    return true
end

function Mage.NewTrend(now)
    return {from=now-30*day,rows={}}
end

function Mage.AddToTrend(trend, entry)
    if entry.at <= trend.from then return end
    local value = Mage.Profit(entry)
    if value == nil then return end
    local rows = trend.rows
    if #rows > 0 and rows[#rows].at > entry.at then trend.unsorted = true end
    rows[#rows+1] = {at=entry.at, value=value}
end

local function earlier(a,b) return a.at < b.at end

-- Build cumulative sums once in the Home worker. Only backfilled receipts
-- need sorting. The UI reads fixed-size windows without walking the ledger.
function Mage.FinishTrend(trend, budget)
    if trend.unsorted then
        if not A.PreloadSort(trend,budget,earlier) then return false end
        trend.unsorted = nil
    end
    local rows = trend.rows
    for i=trend.index or 1,#rows do
        if not budget() then trend.index=i; return false end
        rows[i].sum = rows[i].value + (i>1 and rows[i-1].sum or 0)
    end
    trend.ready = true
    return true
end

local function lastAt(rows, stamp)
    local low, high = 1, #rows
    while low <= high do
        local mid = math.floor((low+high)/2)
        if rows[mid].at <= stamp then low=mid+1 else high=mid-1 end
    end
    return high
end

function Mage.TrendAt(trend, now)
    if not trend or not trend.ready then return end
    local report = trend.report
    if report and now >= report.at and now < report.expires then return report end
    report = {at=now,expires=math.huge,bars={},week=0,month=0,high=0,low=0}
    local previous
    for i=0,30 do
        local offset=(30-i)*day
        local index=lastAt(trend.rows,now-offset)
        local total=index>0 and trend.rows[index].sum or 0
        local upcoming=trend.rows[index+1]
        if upcoming then report.expires=math.min(report.expires,upcoming.at+offset) end
        if i>0 then
            local net=total-previous
            report.bars[i]=net
            report.low,report.high=math.min(report.low,net),math.max(report.high,net)
            report.month=report.month+net
            if i>23 then report.week=report.week+net end
        end
        previous=total
    end
    trend.report=report
    return report
end

local waterIDs = {[5350]=true, [2288]=true, [2136]=true, [3772]=true, [8077]=true, [8078]=true, [8079]=true,
    [30703]=true, [22018]=true}

local function readable(value)
    return not (issecretvalue and issecretvalue(value))
end

local portalCities = {
    [10059]="Stormwind", [11416]="Ironforge", [11417]="Orgrimmar",
    [11418]="Undercity", [11419]="Darnassus", [11420]="Thunder Bluff",
}
function Mage.PortalSpellID(city)
    for spell,destination in pairs(portalCities) do
        if destination==city then return spell end
    end
end
local matchSeconds, closeGrace = 120, 10

local function partyCustomer()
    if not IsInRaid or IsInRaid() or not GetNumGroupMembers or GetNumGroupMembers() ~= 2 then return end
    local guid = UnitGUID("party1")
    if readable(guid) and type(guid) == "string" and guid:match("^Player%-") then return guid end
end

local function tradeCustomer()
    local guid = UnitGUID("npc")
    if readable(guid) and type(guid) == "string" and guid:match("^Player%-") then return guid end
    if UnitIsUnit then
        local same = UnitIsUnit("npc","party1")
        if readable(same) and same then return partyCustomer() end
    end
end

local function selected(trade)
    if trade.choice ~= nil then return trade.choice end
    return trade.waterOnly and "Water" or nil
end

local function paint()
    if not Mage.panel or not Mage.trade then return end
    local choice = selected(Mage.trade)
    for kind, button in pairs(Mage.buttons) do button.check:SetShown(choice == kind) end
end

local function showControls()
    if not TradeFrame or not Mage.trade or Mage.trade.closed then return end
    if not Mage.panel then
        local panel = CreateFrame("Frame", nil, TradeFrame)
        panel:SetPoint("TOP", TradeFrame, "BOTTOM", 0, 0)
        panel:SetSize(252, 28)
        local background = panel:CreateTexture(nil, "BACKGROUND")
        background:SetAllPoints(panel); background:SetColorTexture(.07, .07, .07, .96)
        local title = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        A.TextRole(title, "heading"); title:SetPoint("LEFT", 8, 0); title:SetText("SWMG income")
        Mage.panel, Mage.buttons = panel, {}
        for i, kind in ipairs({"Water", "Portal"}) do
            local button = A.CreateActionButton(panel)
            button:SetSize(72, 22); button:SetPoint("LEFT", 94 + (i-1)*77, 0); button:SetText(kind)
            local check = button:CreateTexture(nil, "OVERLAY")
            check:SetSize(15, 15); check:SetPoint("LEFT", 2, 0); check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
            Mage.buttons[kind], button.check = button, check
            button:SetScript("OnClick", function()
                local trade = Mage.trade
                if not trade or trade.closed then return end
                if selected(trade) == kind then trade.choice = false else trade.choice = kind end
                paint()
            end)
            local help = kind == "Portal" and "Gold-only trades with your sole party member can match a portal cast within two minutes. Select Portal to tag this payment manually."
                or "Assign this trade's gold to Water."
            A.HelpTip(button, kind == "Water" and "Water sale" or "Portal tip",help.." Click again to leave it untracked.")
        end
    end
    Mage.panel:Show()
    paint()
end

local function carriedCount(id)
    local getCount = C_Item and C_Item.GetItemCount or GetItemCount
    if not getCount then return end
    local count = getCount(id)
    if readable(count) and type(count) == "number" then return count end
end

-- Empty slots on different clients can return nil, an empty name, or a zero
-- texture. A positive stack count or a real name/link still identifies an item.
local function occupied(name, link, texture, quantity)
    if readable(name) and type(name) == "string" and name ~= "" or
        readable(link) and type(link) == "string" and link ~= "" or
        readable(texture) and texture and texture ~= 0 and texture ~= "" or
        readable(quantity) and type(quantity) == "number" and quantity > 0 then return true end
    if readable(name) and readable(link) and readable(texture) and readable(quantity) then return false end
end

local function waterID(name, link)
    local id = readable(link) and type(link) == "string" and tonumber(link:match("item:(%d+)"))
    if not id and readable(name) and type(name) == "string" and name ~= "" then
        local resolve = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
        if resolve then id = resolve(name) end
    end
    if readable(id) and waterIDs[id] then return id end
end

local function readOffer(trade)
    trade.guid = trade.guid or tradeCustomer()
    local received = GetTargetTradeMoney and GetTargetTradeMoney()
    local given = GetPlayerTradeMoney and GetPlayerTradeMoney()
    trade.cash = nil
    if readable(received) and readable(given) and type(received) == "number" and type(given) == "number" then
        trade.cash = received - given
    end
    local count, mixed, waterItems = 0, false, nil
    trade.goldOnly = false
    if GetTradePlayerItemInfo and GetTradePlayerItemLink and GetTradeTargetItemInfo and GetTradeTargetItemLink then
        for i = 1, 7 do
            local name, texture, quantity = GetTradePlayerItemInfo(i)
            local link, incoming = GetTradePlayerItemLink(i), GetTradeTargetItemLink(i)
            local otherName, otherTexture, otherQuantity = GetTradeTargetItemInfo(i)
            local outgoing = occupied(name,link,texture,quantity)
            if outgoing == nil then
                mixed = true
            elseif outgoing then
                local id = i <= 6 and waterID(name,link)
                if id then trade.sawWater = true end
                if id and readable(quantity) and type(quantity) == "number" and quantity > 0 then
                    count = count + quantity
                    waterItems = waterItems or {}
                    waterItems[id] = (waterItems[id] or 0) + quantity
                else
                    mixed = true
                end
            end
            if occupied(otherName,incoming,otherTexture,otherQuantity) ~= false then mixed = true end
        end
        trade.goldOnly = count == 0 and not mixed
    end
    trade.water, trade.waterOnly = count, count > 0 and not mixed
    -- Empty teardown events carry no new terms. Real edits supersede the
    -- mutually accepted offer, including a change to a free or mixed trade.
    if not trade.goldOnly or trade.cash and trade.cash ~= 0 then
        trade.finalWater, trade.acceptedGoldOnly = nil, nil
    end
    trade.waterOffer = nil
    if trade.waterOnly then
        -- A client with an unavailable outgoing money field can still prove
        -- the payment if the actual wallet gain matches the incoming offer.
        local expected = trade.cash
        if expected == nil and readable(received) and type(received) == "number" then expected = received end
        local noVisibleGoldGiven = not readable(given) or given == nil or given == 0
        if expected == nil or expected > 0 or expected == 0 and noVisibleGoldGiven then
            trade.waterOffer = {items=waterItems, count=count, cash=expected and expected > 0 and expected or nil}
        end
        trade.settlement = trade.waterOffer
    elseif not trade.goldOnly then
        trade.settlement = nil
    elseif trade.settlement and trade.cash and trade.cash > 0 then
        -- The money event can arrive after the item slots have disappeared.
        -- These terms are only usable with matching wallet and bag changes.
        trade.settlement.cash = trade.cash
    end
    paint()
end

local function waterStatus(trade, message)
    if trade.scope == A.Market.scope and (trade.sawWater or trade.choice == "Water") then
        A.FeatureState().lastWaterTrade = date("%H:%M",trade.at or time()).."  "..message
    end
end

local function recordPayment(trade, kind, cast)
    local cash = trade.cash
    local name = kind == "Water" and "Conjured water" or "Portal tip"
    if cast then name = "Portal: "..portalCities[cast.spell] end
    if trade.customer then name = name.." - "..trade.customer end
    local quantity = kind == "Portal" and 1 or (trade.water > 0 and trade.water or nil)
    local cost = cast and cast.cost or (kind == "Portal" and Mage.PortalCost() or 0)
    A.AddLedger({kind="Service", mageService=kind, name=name, at=trade.at, quantity=quantity, proceeds=cash, cash=cash,
        cost=cost, profit=cash-cost, portalSpellID=cast and cast.spell, source=cast and "Matched portal cast and trade" or "Completed player trade"})
    if kind == "Water" then
        waterStatus(trade, "Recorded "..(quantity and quantity.." water" or "water payment").." for "..A.PlainMoney(cash)..".")
    end
    A.uiRevision = (A.uiRevision or 0) + 1
end

-- A payment and a cast can arrive in either order. Keep used casts for the
-- short matching window so a repeated success event cannot claim another tip.
local function matchPortal(customer, observation)
    local window = Mage.portalWindow
    if not window or window.db ~= A.db or window.scope ~= A.Market.scope then
        window = {db=A.db, scope=A.Market.scope, recent={}}
        Mage.portalWindow = window
    end
    local now, recent = GetTime(), window.recent
    local when = observation.when or now
    observation.when, observation.customer = when, customer
    observation.side = observation.spell and "cast" or "payment"
    for i=#recent,1,-1 do
        local other = recent[i]
        if now-other.when > matchSeconds+closeGrace then
            table.remove(recent,i)
        elseif observation.castID and other.castID == observation.castID then
            return
        end
    end
    local match, ambiguous
    for _,other in ipairs(recent) do
        if not other.used and other.customer == customer and other.side ~= observation.side and math.abs(when-other.when)<=matchSeconds then
            if match then ambiguous = true end
            match = other
            other.used = true
        end
    end
    recent[#recent+1] = observation
    if not match then return end
    observation.used = true
    if ambiguous then return end
    local cast = observation.spell and observation or match
    local payment = observation.trade and observation or match
    if not payment.recorded then recordPayment(payment.trade,"Portal",cast) end
end

local function finish(trade)
    if not trade.cash or trade.cash <= 0 or trade.scope ~= A.Market.scope then return end
    local kind = selected(trade)
    trade.at = trade.at or time()
    if kind then recordPayment(trade,kind) end
    -- Explicitly cleared tags opt out. A tagged Portal still reserves one
    -- matching cast even when the player included an item in the trade.
    if kind ~= "Portal" and (trade.choice ~= nil or not trade.goldOnly) then return end
    if not trade.closed then trade.party = partyCustomer() end
    if trade.guid and trade.guid == trade.party then
        matchPortal(trade.guid,{trade=trade,recorded=kind=="Portal",when=trade.closed})
    end
end

local function forget(trade)
    if Mage.trade ~= trade then return end
    Mage.trade = nil
    if Mage.panel then Mage.panel:Hide() end
end

-- A closed window alone can also mean a cancellation. When a completion
-- message is missing, verify the payment and each accepted stack in the bags.
local function settleWater(trade)
    local offer = trade.settlement
    if trade.choice == false then return false, "Tracking cleared in the trade window." end
    if trade.choice == "Portal" then return false, "Tagged as a portal." end
    if not offer then return false, "No water-only offer could be identified." end
    if not trade.closed or GetTime()-trade.closed > closeGrace then return false, trade.waterReason end
    local balance = A.WalletBalance()
    if not balance or not trade.startMoney then return false, "Wallet balance unavailable." end
    local gained = balance-trade.startMoney
    if gained <= 0 then return false, "No incoming gold observed." end
    if offer.cash and gained ~= offer.cash then return false, "Wallet change differs from the offered gold." end
    if not offer.cash and not trade.confirmed then return false, "No payment amount or trade completion received." end
    for id, count in pairs(offer.items) do
        local before, after = trade.startCounts[id], carriedCount(id)
        if not before or not after then return false, "Carried water count unavailable." end
        if before-after ~= count then return false, "Bag change did not match the offered "..offer.count.." water." end
    end
    trade.cash, trade.water, trade.waterOnly, trade.goldOnly = gained, offer.count, true, false
    forget(trade)
    finish(trade)
    return true
end

local function checkWater(trade, final)
    local settled, reason = settleWater(trade)
    if settled then return true end
    trade.waterReason = reason or trade.waterReason
    if final then
        waterStatus(trade,trade.waterReason or "Trade could not be verified.")
        forget(trade)
        -- Water may actually have been removed from the offer before the
        -- customer completed an ordinary gold-only trade.
        if trade.confirmed and trade.acceptedGoldOnly and trade.choice == nil and trade.settlement then
            for id in pairs(trade.settlement.items) do
                if not trade.startCounts[id] or carriedCount(id) ~= trade.startCounts[id] then return end
            end
            finish(trade)
        end
    end
end

local function closeTrade(trade)
    if trade.closed then checkWater(trade); return end
    trade.closed, trade.at, trade.party = GetTime(), time(), partyCustomer()
    if Mage.panel then Mage.panel:Hide() end
    if checkWater(trade) then return end
    if C_Timer and C_Timer.After then C_Timer.After(closeGrace, function()
        if Mage.trade == trade then checkWater(trade,true) end
    end) end
end

local function messageMatches(code, message, text, id)
    return (readable(code) and (code == text or (id ~= nil and code == id)))
        or (readable(message) and message == text)
end

local function accepted(flag)
    return readable(flag) and (flag == 1 or flag == true)
end

local function onEvent(_, event, code, message, spell)
    if A.persistenceBlocked or not A.db or not A.Market.scope then return end
    local trade = Mage.trade
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        if not readable(code) or code ~= "player" or not readable(spell) or not portalCities[spell]
            or not readable(message) or type(message) ~= "string" or message == "" then return end
        local customer = partyCustomer()
        if customer then matchPortal(customer,{spell=spell,castID=message,cost=Mage.PortalCost()}) end
    elseif event == "TRADE_SHOW" then
        if trade and trade.closed then checkWater(trade,true) end
        local name, realm = UnitName("npc")
        if not readable(name) then name = nil end
        if name and readable(realm) and realm and realm ~= "" then name = name.."-"..realm end
        trade = {scope=A.Market.scope, customer=name, startMoney=A.WalletBalance(), startCounts={}}
        for id in pairs(waterIDs) do trade.startCounts[id] = carriedCount(id) end
        Mage.trade = trade
        readOffer(trade)
        showControls()
        -- The default trade UI can finish loading after TRADE_SHOW.
        if not Mage.panel and C_Timer and C_Timer.After then C_Timer.After(0, showControls) end
    elseif not trade then
        return
    elseif event == "UI_INFO_MESSAGE" or event == "UI_ERROR_MESSAGE" or event == "CHAT_MSG_SYSTEM" then
        if event == "CHAT_MSG_SYSTEM" then message = nil end
        if messageMatches(code,message,ERR_TRADE_CANCELLED or "Trade cancelled.",LE_GAME_ERR_TRADE_CANCELLED) then
            waterStatus(trade,"Trade cancelled.")
            forget(trade)
        elseif messageMatches(code,message,ERR_TRADE_COMPLETE or "Trade complete.",LE_GAME_ERR_TRADE_COMPLETE) then
            if trade.closed and GetTime()-trade.closed > closeGrace then checkWater(trade,true); return end
            trade.confirmed = true
            if trade.finalWater and trade.finalWater.cash then
                trade.cash, trade.water = trade.finalWater.cash, trade.finalWater.count
                trade.waterOnly, trade.goldOnly = true, false
            end
            local needsVerification = not trade.cash or trade.cash <= 0 or not trade.waterOnly
            if trade.settlement and needsVerification and (trade.choice == nil or trade.choice == "Water") then
                closeTrade(trade)
            else
                if not selected(trade) or not trade.cash or trade.cash <= 0 then
                    waterStatus(trade,trade.choice == false and "Tracking cleared in the trade window." or "No paid water offer at completion.")
                end
                forget(trade)
                finish(trade)
            end
        end
    elseif event == "TRADE_CLOSED" then
        closeTrade(trade)
    elseif event == "PLAYER_MONEY" or event == "BAG_UPDATE_DELAYED" then
        if trade.closed then checkWater(trade) end
    elseif event == "TRADE_ACCEPT_UPDATE" and not trade.closed then
        local player, target = accepted(code), accepted(message)
        if trade.locked and player and target then return end
        readOffer(trade)
        -- Both checkmarks can precede the last money update. Only freeze
        -- readable paid terms; keep listening while the payment is pending.
        trade.locked = player and target and trade.cash and trade.cash > 0
        if trade.locked and trade.waterOffer then trade.finalWater = trade.waterOffer end
        if trade.locked and trade.goldOnly then trade.acceptedGoldOnly = true end
    elseif not trade.closed and not trade.locked then
        readOffer(trade)
    end
end

function Mage:Login()
    if self.events or not self.IsMage() then return end
    self.events = CreateFrame("Frame")
    self.events:SetScript("OnEvent", onEvent)
    if not self.events.RegisterUnitEvent or not pcall(self.events.RegisterUnitEvent,self.events,"UNIT_SPELLCAST_SUCCEEDED","player") then
        self.events:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
    end
    for _, event in ipairs({"TRADE_SHOW", "TRADE_UPDATE", "TRADE_PLAYER_ITEM_CHANGED", "TRADE_TARGET_ITEM_CHANGED", "TRADE_MONEY_CHANGED",
        "PLAYER_TRADE_MONEY", "TRADE_ACCEPT_UPDATE", "TRADE_CLOSED", "UI_INFO_MESSAGE", "UI_ERROR_MESSAGE", "CHAT_MSG_SYSTEM",
        "PLAYER_MONEY", "BAG_UPDATE_DELAYED"}) do
        self.events:RegisterEvent(event)
    end
end
