local _, A = ...
local S = {}
A.GoldSession = S

local HISTORY_LIMIT, VISIBLE_DROPS = 100, 6

local function newSession(visible, historyOpen)
    return {visible=visible, running=false, elapsed=0, kills=0, raw=0, quests=0, items=0, loot={}, drops={}, historyOpen=historyOpen}
end

function S:Elapsed()
    return self.data.elapsed + (self.since and math.max(0, GetTime() - self.since) or 0)
end

-- Match only personal loot awards. Client strings can put the quantity before
-- the item and can position their placeholders explicitly in other locales.
local function lootPattern(format, substring)
    local pattern, pos, first, firstArg = substring and "" or "^", 1
    local function literal(str) return (str:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")) end
    while true do
        local start, finish, index, kind = format:find("%%(%d*)%$?([sd])", pos)
        if not start then return pattern .. literal(format:sub(pos)) .. (substring and "" or "$"), first, firstArg end
        if not first then first, firstArg = kind, tonumber(index) or 1 end
        pattern = pattern .. literal(format:sub(pos, start-1)) .. (kind == "s" and "(.+)" or "(%d+)")
        pos = finish + 1
    end
end

local function personalCoinAmount(message)
    if not S.coinRules then
        S.coinRules = {}
        for _, format in ipairs({
            YOU_LOOT_MONEY_GUILD or "You loot %s. (%s deposited to guild bank)",
            LOOT_MONEY_SPLIT_GUILD or "Your share of the loot is %s. (%s deposited to guild bank)",
            YOU_LOOT_MONEY or "You loot %s.",
            LOOT_MONEY_SPLIT or "Your share of the loot is %s.",
        }) do
            local pattern, _, index = lootPattern(format)
            S.coinRules[#S.coinRules+1] = {pattern=pattern, firstArg=index}
        end
        S.denominations = {
            {pattern=lootPattern(GOLD_AMOUNT or "%d Gold", true), value=10000},
            {pattern=lootPattern(SILVER_AMOUNT or "%d Silver", true), value=100},
            {pattern=lootPattern(COPPER_AMOUNT or "%d Copper", true), value=1},
        }
    end
    for _, rule in ipairs(S.coinRules) do
        local first, second = message:match(rule.pattern)
        if first then
            local coins = rule.firstArg == 2 and second or first
            coins = coins:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            if LARGE_NUMBER_SEPERATOR and LARGE_NUMBER_SEPERATOR ~= "" then
                local separator = LARGE_NUMBER_SEPERATOR:gsub("(%W)", "%%%1")
                coins = coins:gsub("(%d)"..separator.."(%d)", "%1%2")
            end
            local total = 0
            for _, coin in ipairs(S.denominations) do
                total = total + (tonumber(coins:match(coin.pattern)) or 0) * coin.value
            end
            return total
        end
    end
    return 0
end

local function secret(value)
    return issecretvalue and issecretvalue(value)
end

local function mobGUID(guid)
    if secret(guid) or type(guid) ~= "string" then return nil end
    local kind = guid:match("^(%a+)%-")
    if kind then return kind == "Creature" or kind == "Vehicle" end
end

local function creditedMob(guid)
    local mob = mobGUID(guid)
    if mob ~= nil then return mob end
    if IsInInstance then
        -- Forever can hide a victim's GUID even when it grants group kill credit.
        local _, kind = IsInInstance()
        return kind == "party" or kind == "raid" or kind == "scenario"
    end
end

local function nonMobCoinSource()
    local moneyType = Enum and Enum.LootSlotType and Enum.LootSlotType.Money or LOOT_SLOT_MONEY or 2
    local blocked
    local count = GetNumLootItems()
    if secret(count) or type(count) ~= "number" then return end
    for slot = 1, count do
        local slotType = GetLootSlotType(slot)
        if not secret(slotType) and slotType == moneyType then
            local sources = {GetLootSourceInfo(slot)}
            for i = 1, #sources, 2 do
                local mob = mobGUID(sources[i])
                if mob == true then return false end
                if mob == false then blocked = true end
            end
        end
    end
    return blocked
end

local linkQualities = {}
for quality=0,8 do
    local rgb=A.ItemQualityHex(quality):sub(3):lower()
    linkQualities[rgb]=quality
end
local function qualityFromLink(link)
    if type(link) ~= "string" then return end
    local rank=link:match("^|cnIQ(%d+):|Hitem:")
    if rank then return tonumber(rank) end
    local rgb=link:match("^|c%x%x(%x%x%x%x%x%x)|Hitem:")
    return rgb and linkQualities[rgb:lower()]
end

-- Apply the whole quantity when late metadata identifies or corrects a group.
local function setGroupQuality(self,group,quality)
    if quality==nil or quality==group.quality then return end
    local counts=self.qualityCounts
    if counts[group.quality] then counts[group.quality]=counts[group.quality]-group.count end
    group.quality=quality
    if counts[quality] then counts[quality]=counts[quality]+group.count end
    return true
end

-- Keep one representative item link per group so its rarity and vendor price
-- can still be resolved after the individual awards leave the drawer.
local function addQuantity(self, key, count, link)
    local loot, token = self.data.loot, A.Key(key)
    local index = self.groupByKey[token]
    if not index then
        index = #loot + 1
        self.groupByKey[token] = index
        loot[index] = {key=key, count=0, link=link}
        self.nextGroup = self.nextGroup or index
    end
    local group=loot[index]
    if not group.link and link then group.link=link end
    if group.quality==nil and setGroupQuality(self,group,qualityFromLink(link)) then
        self.nextGroup=math.min(self.nextGroup or index,index)
    end
    group.count=group.count+count
    local quality=group.quality
    if self.qualityCounts[quality] then self.qualityCounts[quality]=self.qualityCounts[quality]+count end
    local unit = self.units[index]
    if unit then
        self.itemValue = self.itemValue + unit * count
        self.pricedCount = self.pricedCount + count
    end
    return index
end

local function loadQuantities(self, s)
    self.groupByKey, self.units, self.sources, self.waitingItems = {}, {}, {}, {}
    self.itemValue, self.pricedCount = 0, 0
    self.qualityCounts = {0,0,0,0}
    self.priceRevision, self.nextGroup = nil, nil
    if not s then return end
    if s.loot then
        for _, drop in ipairs(s.drops) do
            local group = s.loot[drop.group]
            if group then
                group.link=group.link or drop.link
                group.quality=group.quality or qualityFromLink(drop.link)
            end
        end
        for i,group in ipairs(s.loot) do
            self.groupByKey[A.Key(group.key)]=i
            group.quality=group.quality or qualityFromLink(group.link)
            local quality=group.quality
            if self.qualityCounts[quality] then self.qualityCounts[quality]=self.qualityCounts[quality]+group.count end
        end
        return
    end
    -- Old saves identify the last 100 awards and any still waiting on vendor
    -- metadata. Count their overlap once. Older anonymous units stay unpriced.
    s.loot = {}
    local inDrawer = {}
    for _, drop in ipairs(s.drops) do
        local key = A.BaseKeyForLink(drop.link or drop.itemID)
        if key then
            drop.group = addQuantity(self, key, drop.count, drop.link)
            if not drop.value and drop.link then
                inDrawer[drop.link] = (inDrawer[drop.link] or 0) + drop.count
            end
        end
        drop.value = nil
    end
    for _, links in pairs(s.pending or {}) do
        for link, count in pairs(links) do
            local extra = count - (inDrawer[link] or 0)
            local key = A.BaseKeyForLink(link)
            if key and extra > 0 then addQuantity(self, key, extra, link) end
        end
    end
    s.vendor, s.unpriced, s.pending = nil, nil, nil
end

function S:ItemDataReady(id)
    local index = self.waitingItems and self.waitingItems[id]
    if index then
        self.waitingItems[id] = nil
        self.nextGroup = math.min(index, self.nextGroup or index)
    end
end

local function lootUnitValue(key,link,knownQuality,marketPending,previousAH)
    local ref = link or key.itemID
    if not link and (key.itemSuffix or 0) ~= 0 then
        ref = string.format("item:%d:0:0:0:0:0:%d",key.itemID,key.itemSuffix)
    end
    local name, _, quality, _, _, _, _, _, _, _, sell = C_Item.GetItemInfo(ref)
    quality=quality or knownQuality
    if quality==nil and C_AuctionHouse.GetItemKeyInfo then
        local cached=C_AuctionHouse.GetItemKeyInfo(key)
        quality=cached and cached.quality
    end
    local missing=not name or quality==nil or sell==nil
    local pending=false
    -- A nonstandard link color can qualify for an AH estimate before its exact
    -- rarity is known. Keep its counter pending until the item data arrives.
    local coloredLink=quality==nil and type(link)=="string" and link:match("^|c%x%x(%x%x%x%x%x%x)|Hitem:")
    if quality and quality>0 or coloredLink and coloredLink:lower()~="9d9d9d" then
        local quote = not marketPending and A.MarketEstimate(key)
        if quote and not quote.pending then
            if not quote.ambiguous and quote.quantity ~= 0 and quote.price and quote.price > 0 then
                return quote.price, "AH", quality, missing, false
            end
        else
            pending=true
            if previousAH then return previousAH,"AH",quality,missing,pending end
        end
    end
    if name and type(sell) == "number" and sell > 0 then return sell,"Vendor",quality,missing,pending end
    return nil,nil,quality,missing,pending
end

-- Optional consumer API. Amounts are copper per item; the last result requests a retry.
function SWMG_GetLootUnitValue(link)
    if not A.db or not A.Market.scope then return nil,nil,true end
    if A.Market.neutralScope then return A.WithFactionPrices(SWMG_GetLootUnitValue,link) end
    local key=A.BaseKeyForLink(link)
    if not key then return end
    local unit,source,_,missing,pending=lootUnitValue(key,link,qualityFromLink(link),A.CurrentPricesPending())
    if missing then A.RequestItemData(key.itemID) end
    return unit,source,missing or pending
end

local function dropPrice(self, group, index, marketPending)
    local old=self.sources[index]=="AH" and self.units[index]
    local unit,source,quality,missing=lootUnitValue(group.key,group.link,group.quality,marketPending,old)
    setGroupQuality(self,group,quality)
    if missing then
        local first=self.waitingItems[group.key.itemID]
        self.waitingItems[group.key.itemID]=math.min(first or index,index)
        A.RequestItemData(group.key.itemID)
    end
    return unit,source
end

function S:UpdatePrices()
    if A.Market.neutralScope then return A.WithFactionPrices(self.UpdatePrices,self) end
    local loot = self.data.loot
    if #loot == 0 then return end
    local revision = A.PriceRevision()
    if self.priceRevision ~= revision then
        self.priceRevision, self.nextGroup = revision, 1
    end
    if not self.nextGroup then return end
    local marketPending = A.CurrentPricesPending()
    local budget = A.WorkBudget(32, 2)
    while self.nextGroup <= #loot and budget() do
        local index = self.nextGroup
        local group = loot[index]
        local unit, source = dropPrice(self, group, index, marketPending)
        local previous = self.units[index]
        self.sources[index] = source
        if unit ~= previous then
            self.itemValue = self.itemValue + ((unit or 0) - (previous or 0)) * group.count
            self.pricedCount = self.pricedCount + ((unit and 1 or 0) - (previous and 1 or 0)) * group.count
            self.units[index], self.dropsDirty = unit, true
        end
        self.nextGroup = index + 1
    end
    if self.nextGroup > #loot then self.nextGroup = nil end
end

function S:Loot(message)
    if type(message) ~= "string" then return end
    if not self.multi then
        self.multi, self.first = lootPattern(LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d.")
        self.single = lootPattern(LOOT_ITEM_SELF or "You receive loot: %s.")
    end
    local link, count = message:match(self.multi)
    if self.first == "d" then link, count = count, link end
    if not link then link, count = message:match(self.single), 1 end
    local key = A.BaseKeyForLink(link)
    count = tonumber(count)
    if not key or not count or count < 1 or count > 1000000 then return end
    local s = self.data
    s.items = s.items + count
    local group = addQuantity(self, key, count, link)
    local drops = s.drops
    if #drops == HISTORY_LIMIT then table.remove(drops, 1) end
    drops[#drops+1] = {itemID=key.itemID, link=link, count=count, group=group}
    if self.dropOffset > 0 then self.dropOffset = self.dropOffset + 1 end
    self.dropsDirty = true
end

local function observe(_, event, arg, success, money)
    local s = S.data
    if not s or not s.running then return end
    if event == "PARTY_KILL" then
        if creditedMob(success) then s.kills = s.kills + 1 end
    elseif event == "LOOT_OPENED" or event == "LOOT_READY" then
        S.ignoreCoinUntil = nil
        local blocked = nonMobCoinSource()
        if blocked ~= nil or event == "LOOT_READY" then S.nonMobLoot = blocked end
    elseif event == "LOOT_CLOSED" then
        -- Auto-loot can deliver the money line just after the loot window closes.
        if S.nonMobLoot then S.ignoreCoinUntil = GetTime() + 1 end
        S.nonMobLoot = nil
    elseif event == "CHAT_MSG_MONEY" then
        if secret(arg) or type(arg) ~= "string" or S.nonMobLoot then return end
        if S.ignoreCoinUntil and GetTime() <= S.ignoreCoinUntil then return end
        s.raw = s.raw + personalCoinAmount(arg)
    elseif event == "QUEST_TURNED_IN" then
        if not secret(money) and type(money) == "number" and money > 0 then s.quests = s.quests + money end
    elseif event == "CHAT_MSG_LOOT" and not secret(arg) then
        S:Loot(arg)
    end
end

function S:Listen()
    A.FarmPins:Sync()
    self.nonMobLoot, self.ignoreCoinUntil = nil, nil
    local s = self.data
    if self.events then self.events:UnregisterAllEvents() end
    if not s or not s.running then return end
    if not self.events then
        self.events = CreateFrame("Frame")
        self.events:SetScript("OnEvent", observe)
    end
    self.events:RegisterEvent("QUEST_TURNED_IN")
    self.events:RegisterEvent("CHAT_MSG_LOOT")
    self.events:RegisterEvent("CHAT_MSG_MONEY")
    self.events:RegisterEvent("PARTY_KILL")
    if GetNumLootItems and GetLootSlotType and GetLootSourceInfo then
        self.events:RegisterEvent("LOOT_READY")
        self.events:RegisterEvent("LOOT_OPENED")
        self.events:RegisterEvent("LOOT_CLOSED")
    end
end

function S:Start()
    local s = self.data
    if s.running then return end
    self.since, s.running, s.paused = GetTime(), true, false
    self:Listen(); self:Refresh()
end

function S:Checkpoint()
    if self.data and self.since then
        self.data.elapsed = self:Elapsed()
    end
    self.since = nil
end

local function suspend(self, paused)
    self:Checkpoint()
    self.data.running, self.data.paused = false, paused
    self:Listen(); self:Refresh()
end

local function sessionActive(s)
    return s.running or s.paused or false
end

function S:Stop()
    if sessionActive(self.data) then suspend(self, false) end
end

function S:StartStop()
    if sessionActive(self.data) then self:Stop() else self:Start() end
end

function S:Pause()
    if self.data.paused then self:Start()
    elseif self.data.running then suspend(self, true) end
end

function S:Clear()
    local state = A.FeatureState()
    self.since = nil
    self.dropOffset, self.dropsDirty = 0, true
    self.data = newSession(self.data.visible, self.data.historyOpen)
    state.goldSession = self.data
    loadQuantities(self, self.data)
    self:Listen(); self:Refresh()
end

local TRACKER_WIDTH, HISTORY_WIDTH = 180, 246

local function addBackground(frame)
    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetColorTexture(.065,.065,.07,1)
    bg:SetAlpha(1 - A.Option("farmTransparency")/100)
    frame.background = bg
end

function S:ApplyTransparency()
    local f = self.frame
    if not f then return end
    local opacity = 1 - A.Option("farmTransparency")/100
    f.background:SetAlpha(opacity)
    if f.dropsPanel then f.dropsPanel.background:SetAlpha(opacity) end
end
local function text(frame, role, x, y, right)
    local font = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    A.TextRole(font, role)
    font:SetPoint(right and "TOPRIGHT" or "TOPLEFT", frame, right and "TOPRIGHT" or "TOPLEFT", x, y)
    font:SetJustifyH(right and "RIGHT" or "LEFT")
    return font
end

local function positionDrops(f)
    local panel = f.dropsPanel
    if not panel or not panel:IsShown() then return end
    local above = (f:GetBottom() or math.huge) < panel.layoutHeight
    panel:ClearAllPoints()
    panel:SetPoint(above and "BOTTOMLEFT" or "TOPLEFT", f, above and "TOPLEFT" or "BOTTOMLEFT")
    panel:SetPoint(above and "BOTTOMRIGHT" or "TOPRIGHT", f, above and "TOPRIGHT" or "BOTTOMRIGHT")
end

local function dropTooltip(row)
    if row.drop then
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(row.drop.link)
        GameTooltip:Show()
    end
end

local function hideDropTooltip(row)
    if GameTooltip:IsOwned(row) then GameTooltip:Hide() end
end

local function scrollDrops(_, delta)
    local limit = math.max(0, #S.data.drops - VISIBLE_DROPS)
    local offset = math.max(0, math.min(limit, S.dropOffset - delta))
    if offset == S.dropOffset then return end
    S.dropOffset, S.dropsDirty = offset, true
    S:RefreshDrops()
end

local function createDropsPanel(f)
    local panel = CreateFrame("Frame", nil, f)
    f.dropsPanel = panel
    addBackground(panel)
    panel:EnableMouseWheel(true); panel:SetScript("OnMouseWheel", scrollDrops)
    text(panel,"heading",6,-4):SetText("Recent drops")
    text(panel,"muted",-82,-4,true):SetText("Qty")
    text(panel,"muted",-6,-4,true):SetText("Value")
    panel.hint = text(panel,"muted",6,-24)
    panel.rows = {}
    for i=1,VISIBLE_DROPS do
        local row = CreateFrame("Frame", nil, panel)
        row:SetHeight(18)
        local y = -20 - (i-1)*18
        row:SetPoint("TOPLEFT", panel, "TOPLEFT", 2, y)
        row:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -2, y)
        row.icon = A.CreateItemIcon(row, 15)
        row.label = text(row,"number",23,-2)
        row.label:SetPoint("RIGHT", row, "RIGHT", -106, 0)
        row.label:SetWordWrap(false); row.label:SetMaxLines(1)
        row.qty = text(row,"number",-80,-2,true)
        row.value = text(row,"number",-4,-2,true)
        row:EnableMouse(true); row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel",scrollDrops); row:SetScript("OnEnter",dropTooltip)
        row:SetScript("OnLeave",hideDropTooltip); row:SetScript("OnHide",hideDropTooltip)
        panel.rows[i] = row
    end
    return panel
end

function S:RefreshDrops()
    local f, s = self.frame, self.data
    if not s.historyOpen then
        if f.dropsPanel then f.dropsPanel:Hide() end
        return
    end
    local panel = f.dropsPanel or createDropsPanel(f)
    if panel:IsShown() and not self.dropsDirty and panel.layoutHeight and self.dropMetaRevision == A.itemDataRevision then return end
    self.dropMetaRevision = A.itemDataRevision
    local drops = s.drops
    local n = #drops
    self.dropOffset = math.min(self.dropOffset, math.max(0, n - VISIBLE_DROPS))
    for i,row in ipairs(panel.rows) do
        row.drop = drops[n-self.dropOffset-i+1]
        if row.drop then
            local d = row.drop
            local name = A.SavedItemName(d.link)
            A.UpdateText(row.label, name and A.ColorItemText(d, name) or A.ItemLabel(d))
            A.SetItemIcon(row.icon, d)
            A.UpdateText(row.qty, d.count)
            local unit = self.units[d.group]
            A.UpdateText(row.value, unit and A.Money(unit * d.count) or "--")
            row:Show()
            if GameTooltip:IsOwned(row) then dropTooltip(row) end
        else row:Hide() end
    end
    local shown = math.min(VISIBLE_DROPS, n)
    panel.hint:SetShown(n == 0 or n > shown)
    if n == 0 then panel.hint:SetText("No drops recorded yet")
    elseif n > shown then
        panel.hint:SetText(string.format("%d-%d of %d   •   Scroll for more", self.dropOffset+1, self.dropOffset+shown, n))
    end
    panel.hint:ClearAllPoints()
    panel.hint:SetPoint("TOPLEFT",panel,"TOPLEFT",6,-22-shown*18)
    panel.layoutHeight = 24 + shown*18 + ((n == 0 or n > shown) and 18 or 0)
    panel:SetHeight(panel.layoutHeight); panel:Show(); positionDrops(f)
    self.dropsDirty = false
end

local RUNNING = "Running"

local function paintRunning(frame, elapsed)
    if elapsed then
        frame.waveElapsed = frame.waveElapsed + elapsed
        if frame.waveElapsed < .05 then return end
        frame.waveElapsed = frame.waveElapsed % .05
    end
    A.UpdateWaveText(frame.sessionStatus, RUNNING, "", A.GlowPhase(), A.Option("glowBrightness"))
end

local function refreshSessionStatus(frame, session)
    if session.running and A.Option("glow") then
        if not frame:GetScript("OnUpdate") then
            frame.waveElapsed = 0
            paintRunning(frame)
            frame:SetScript("OnUpdate", paintRunning)
        end
    else
        if frame:GetScript("OnUpdate") then frame:SetScript("OnUpdate", nil) end
        A.UpdateText(frame.sessionStatus, session.running and RUNNING or session.paused and "Paused" or "Stopped")
    end
end

local trackerButtons = {{"StartStop","Start",34,"Stop"},{"Pause","P",20},{"Clear","CLR",28}}
local buttonGap = 4
local function layoutTracker(f)
    local extra = math.max(0, A.Option("fontSize") - A.OptionDefaults.fontSize)
    f:SetHeight(150 + #f.labels * extra)
    for i, name in ipairs(f.labels) do
        local y = -23 - (i-1)*(14 + extra)
        name:SetPoint("TOPLEFT",f,"TOPLEFT",6,y)
        f.values[i]:SetPoint("TOPRIGHT",f,"TOPRIGHT",-6,y)
        f.rowSpace[i] = 6 + (name:GetStringWidth() or 0) + 10
    end
    local pinPadding = extra * 2
    f.pinMenuButton:SetWidth(f.pinBaseWidth + pinPadding)
    f.controlsWidth = f.fixedControlsWidth + pinPadding
    for _, spec in ipairs(trackerButtons) do
        local name, caption, minimum, alternate = unpack(spec)
        local button = f[name]
        local label = button:GetFontString()
        local current = button:GetText()
        local labelWidth = 0
        if alternate then
            button:SetText(alternate)
            labelWidth = label:GetStringWidth() or 0
        end
        button:SetText(caption)
        labelWidth = math.max(labelWidth, label:GetStringWidth() or 0)
        local width = math.max(minimum, math.ceil(labelWidth) + 10)
        button:SetSize(width,20)
        if current and current ~= "" then button:SetText(current) end
        f.controlsWidth = f.controlsWidth + width + buttonGap
    end
end

function S:LayoutFonts()
    if not self.frame then return end
    layoutTracker(self.frame)
    self:Refresh()
end

function S:OpenFrame()
    if self.frame then self.frame:Show(); return end
    local f = CreateFrame("Frame", "SWMGGoldSessionFrame", UIParent)
    self.frame = f
    f:SetSize(TRACKER_WIDTH, 150)
    f.layoutWidth = TRACKER_WIDTH
    f:SetMovable(true); f:EnableMouse(true); f:SetClampedToScreen(true)
    f.faWindowID = "goldSession"
    local pos = A.WindowState(f.faWindowID)
    local w, h = A.WindowScreen()
    f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", (pos.x or .72)*w, (pos.y or .67)*h)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing(); A.SaveWindowGeometry(self); positionDrops(self)
    end)
    addBackground(f)
    text(f,"heading",6,-5):SetText("SW Farm")
    f.clock = text(f,"muted",-6,-5,true)
    f.sessionStatus = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    A.TextRole(f.sessionStatus, "muted")
    f.sessionStatus:SetPoint("RIGHT", f.clock, "LEFT", -5, 0)
    f:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
    local labels = {"Mobs killed","Items looted","Gold from quests","Raw gold","Item gold","Gold/hour","Gold total"}
    f.labels, f.values, f.rowSpace = {}, {}, {}
    for i, label in ipairs(labels) do
        local y = -23 - (i-1)*14
        local name = text(f,"muted",6,y)
        name:SetText(label)
        f.labels[i] = name
        f.values[i] = text(f,"value",-6,y,true)
    end
    local previous
    f.controlsWidth = 12 + 20 -- side insets and the history arrow
    for _, spec in ipairs(trackerButtons) do
        local name = spec[1]
        local button = A.CreateActionButton(f)
        local label = button:GetFontString()
        label:ClearAllPoints(); label:SetPoint("CENTER")
        if previous then button:SetPoint("LEFT",previous,"RIGHT",buttonGap,0)
        else button:SetPoint("BOTTOMLEFT",f,"BOTTOMLEFT",6,4) end
        button:SetScript("OnClick",function() S[name](S) end)
        f[name], previous = button, button
    end
    A.HelpTip(f.Pause, function() return S.data.paused and "Resume session" or "Pause session" end,
        "Toggle tracking and the timer for this session.")
    A.HelpTip(f.Clear, "Clear session", "Reset the timer, totals, and drop history.")
    local toggle = A.CreateActionButton(f)
    toggle:SetSize(20,20); toggle:SetPoint("BOTTOMRIGHT",f,"BOTTOMRIGHT",-6,4)
    toggle.down, toggle.up = A.CreateChevron(toggle,-1), A.CreateChevron(toggle,1)
    toggle.down:SetPoint("CENTER"); toggle.up:SetPoint("CENTER")
    toggle:SetScript("OnClick",function()
        S.data.historyOpen = not S.data.historyOpen
        S.dropOffset, S.dropsDirty = 0, true
        S:Refresh()
    end)
    A.HelpTip(toggle, "Recent drops", function()
        local counts=S.qualityCounts
        return string.format("Epic %d   Rare %d   Uncommon %d   Common %d\n%d items looted in total (%d unpriced).\nShow or hide the last 100 drops.",
            counts[4],counts[3],counts[2],counts[1],S.data.items,S.data.items-S.pricedCount)
    end)
    A.FarmPins:Attach(f,toggle)
    f.pinBaseWidth = f.pinMenuButton:GetWidth()
    f.fixedControlsWidth = f.controlsWidth
    layoutTracker(f)
    f.historyToggle = toggle
    f:Show()
end

local rarityCountFormat=string.format("|c%s%%d|r  |c%s%%d|r  |c%s%%d|r  |c%s%%d|r",
    A.ItemQualityHex(4),A.ItemQualityHex(3),A.ItemQualityHex(2),A.ItemQualityHex(1))

function S:Refresh()
    local s, f = self.data, self.frame
    if not s or not s.visible or not f or not f:IsShown() then return end
    local seconds = math.floor(self:Elapsed())
    local clock = string.format("%02d:%02d:%02d", math.floor(seconds/3600), math.floor(seconds/60)%60, seconds%60)
    A.UpdateText(f.clock, clock)
    refreshSessionStatus(f, s)
    self:UpdatePrices()
    local total = s.quests + s.raw + self.itemValue
    local counts=self.qualityCounts
    local values = {
        s.kills, string.format(rarityCountFormat,counts[4],counts[3],counts[2],counts[1]),
        A.Money(s.quests), A.Money(s.raw), A.Money(self.itemValue),
        seconds > 0 and A.Money(total*3600/seconds) or "--", A.Money(total),
    }
    local width = math.max(f.controlsWidth, s.historyOpen and HISTORY_WIDTH or TRACKER_WIDTH)
    for i, value in ipairs(values) do
        local field = f.values[i]
        A.UpdateText(field, value)
        width = math.max(width, f.rowSpace[i] + math.ceil(field:GetStringWidth() or 0))
    end
    width = math.ceil(width)
    if width ~= f.layoutWidth then f:SetWidth(width); f.layoutWidth = width end
    A.UpdateText(f.StartStop, sessionActive(s) and "Stop" or "Start")
    f.Pause:SetEnabled(sessionActive(s))
    f.Clear:SetEnabled(s.running or s.paused or seconds > 0 or s.items > 0 or s.kills > 0 or total > 0)
    f.historyToggle.up:SetShown(s.historyOpen or false)
    f.historyToggle.down:SetShown(not s.historyOpen)
    self:RefreshDrops()
end

function S:Tick()
    local s = self.data
    if s and s.visible and A.Market.neutralScope then return A.WithFactionPrices(self.Tick,self) end
    if s and s.visible and (s.running or self.nextGroup or (#s.loot > 0 and self.priceRevision ~= A.PriceRevision())
        or (s.historyOpen and self.dropMetaRevision ~= A.itemDataRevision)) then self:Refresh() end
end

function S:Login()
    self.data = A.FeatureState().goldSession
    self.dropOffset, self.dropsDirty = 0, true
    self.since = nil
    local s = self.data
    if s then
        -- Older sessions have wallet changes but no source for those coins.
        s.kills, s.raw = s.kills or 0, s.raw or 0
        s.drops = s.drops or {}
        if s.running then self.since = GetTime() end
    end
    loadQuantities(self, s)
    self:Listen()
    if s and s.visible then self:OpenFrame(); self:ApplyTransparency(); self:Refresh()
    elseif self.frame then self.frame:Hide() end
end

function S:Toggle()
    local state = A.FeatureState()
    if not state or not A.walletLoggedIn then A.Print("Waiting for your character to finish loading."); return end
    if not state.goldSession then
        state.goldSession = newSession(false)
        loadQuantities(self, state.goldSession)
    end
    self.data = state.goldSession
    self.data.visible = not self.data.visible
    if self.data.visible then self:OpenFrame(); self:Refresh()
    elseif self.frame then self.frame:Hide() end
end
