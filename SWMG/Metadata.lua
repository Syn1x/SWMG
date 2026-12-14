local _, A = ...
A.nameRequests, A.nameCache = {}, {}
function A.RequestItemData(id)
    if not id or not C_Item.RequestLoadItemDataByID then return end
    A.itemLoadRequests = A.itemLoadRequests or {}
    local now = GetTime()
    if now - (A.itemLoadRequests[id] or -100) < 5 then return end
    A.itemLoadRequests[id] = now
    C_Item.RequestLoadItemDataByID(id)
end
local function useful(name)
    if type(name) ~= "string" then return false end
    -- The client can save an item hyperlink before its visible label loads.
    -- Neither that empty link nor its formatting is a usable cached name.
    name = name:match("|h%[(.-)%]|h") or name
    if name:find("|c", 1, true) or name:find("|r", 1, true) then
        name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    end
    name = name:match("^%s*(.-)%s*$")
    return name ~= "" and not name:match("^%[%s*%]$") and not name:match("^[Ii]tem %d+$")
        and not name:match("^Loading item")
end
local function nameStore()
    if not A.db then return end
    local interface,locale=select(4,GetBuildInfo()),GetLocale and GetLocale() or "enUS"
    local store=A.db.itemNames
    if not store or store.interface~=interface or store.locale~=locale then
        store={interface=interface,locale=locale,items={}};A.db.itemNames=store
    end
    return store.items
end
function A.PruneItemNames(cutoff)
    local store=A.db.itemNames
    if store then for key,entry in pairs(store.items or {})do
        if type(entry.at)~="number" or entry.at<cutoff then store.items[key]=nil end
    end end
end
local function remember(key, name, persist)
    if key and A.nameCache[key] ~= name then
        A.nameCache[key] = name
        A.itemNameRevision = (A.itemNameRevision or 0) + 1
    end
    if key and persist then
        local store=nameStore()
        if store then store[key]={name=name,at=time()} end
    end
    return name
end
-- Read archive labels without populating the live name cache.
function A.SavedItemName(link,fallback)
    local name=link and link:match("|h%[(.-)%]|h")
    if useful(name)then return name end
    if useful(fallback)then return fallback end
end
function A.RememberResolvedName(key,name)
    if key and useful(name) then return remember(A.Key(key),name,true) end
end
-- Saved labels and hyperlinks need no client API calls. Filtering a whole
-- market must not request metadata for every auction in one frame.
function A.CachedItemName(key, link, fallback)
    local cacheKey = key and A.Key(key)
    local name = link and link:match("|h%[(.-)%]|h")
    if useful(name) then return remember(cacheKey, name) end
    if cacheKey and useful(A.nameCache[cacheKey]) then return A.nameCache[cacheKey] end
    if useful(fallback) then return remember(cacheKey, fallback) end
    -- Reuse exact saved labels on every page, even when the AH metadata cache
    -- is cold. Never borrow a different suffix's name or walk scans on hover.
    local h=cacheKey and A.archiveIndex and A.archiveIndex.rows[cacheKey]
    if h and useful(h.name) then return remember(cacheKey,h.name) end
    local store=nameStore();local saved=cacheKey and store and store[cacheKey]
    if saved and saved.at>=time()-(A.HISTORY_SECONDS or 7776000) and useful(saved.name) then
        return remember(cacheKey,saved.name)
    end
end
function A.QueueItemName(row)
    local q = A.itemNameQueue
    if not q or q.source ~= A.marketSnapshot then
        q = {source = A.marketSnapshot, rows = {}, head = 1, tail = 0, seen = {}, waiting = {}}
        A.itemNameQueue = q
    end
    if q.seen[row] then return end
    q.seen[row] = true; q.tail = q.tail + 1; q.rows[q.tail] = row
end
function A.FrameVisible(frame)
    if not frame then return false end
    if frame.IsVisible then
        local visible = frame:IsVisible()
        if visible ~= nil then return visible end
    end
    return frame:IsShown()
end
function A.WarmItemNames()
    local q = A.itemNameQueue
    if not q or q.source ~= A.marketSnapshot or not A.FrameVisible(A.suite) then return end
    -- Four missing rows per update, regardless of snapshot size. Async results
    -- are put back on this queue, never resolved from the event callback.
    for _ = 1, 4 do
        local row = q.rows[q.head]
        if not row then break end
        q.rows[q.head], q.head = nil, q.head + 1
        local name = A.ResolveName(row.key, row.link, row.name)
        if name then row.name = name; A.metadataRefreshPending = true
        else
            local id = row.key.itemID
            q.waiting[id] = q.waiting[id] or {}; q.waiting[id][#q.waiting[id] + 1] = row
        end
    end
    if q.head > q.tail then q.rows, q.head, q.tail = {}, 1, 0 end
end
function A.ResolveName(key, link, fallback)
    local id = key and key.itemID
    local cacheKey = key and A.Key(key)
    local name = A.CachedItemName(key, link, fallback)
    if name then return name end
    local info = key and C_AuctionHouse.GetItemKeyInfo(key)
    local sample = link
    if not sample and key and C_AuctionHouse.GetItemKeySampleLink then sample = C_AuctionHouse.GetItemKeySampleLink(key) end
    name = sample and sample:match("|h%[(.-)%]|h")
    if not useful(name) and sample then name = C_Item.GetItemInfo(sample) end
    if not useful(name) and info then name = info.itemName or info.name end
    if not useful(name) and id then name = C_Item.GetItemInfo(id) end
    if not useful(name) and useful(fallback) then name = fallback end
    if useful(name) then
        return remember(cacheKey, name, true)
    end
    if id and C_Item.RequestLoadItemDataByID and GetTime() - (A.nameRequests[id] or -100) >= 5 then
        A.nameRequests[id] = GetTime()
        A.RequestItemData(id)
    end
    return nil
end
local rarityHex = {[0]="ff9d9d9d", [1]="ffffffff", [2]="ff1eff00", [3]="ff0070dd",
    [4]="ffa335ee", [5]="ffff8000", [6]="ffe6cc80", [7]="ff00ccff", [8]="ff00ccff"}
function A.ItemQualityHex(quality)
    local color=ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    local code=color and color.hex
    return type(code)=="string" and (code:match("^|c(%x%x%x%x%x%x%x%x)") or code:match("^%x%x%x%x%x%x%x%x$")) or rarityHex[quality]
end
local function itemReference(row)
    local item, recipe = row.item, row.recipe
    local key = row.key or item and item.key or recipe and recipe.key
    local link = row.link or item and item.link or recipe and recipe.link
    -- Generic row.id may be a ledger transaction or recipe, not an item ID.
    local id = key and key.itemID or item and item.id or row.itemID
    if (type(id)~="number" or id<=0) and type(link)=="string" then
        id=tonumber(link:match("item:(%d+)")); key=nil
    end
    if type(id)~="number" or id<=0 then return nil, link end
    return key or {itemID=id}, link, id
end
-- Presentation only: keep names, search fields, links and saved records free
-- of added colour codes. Called for visible labels, never the market index.
function A.ColorItemText(row, text)
    if not row or not text then return text or "" end
    local key, link, id = itemReference(row)
    if not id then return text end -- services, characters and empty group rows
    local hex = type(link)=="string" and link:find("|Hitem:",1,true)
        and link:match("^|c(%x%x%x%x%x%x%x%x)")
    if not hex then
        local quality = row.item and row.item.quality or row.quality
        if quality==nil and C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo then
            local info=C_AuctionHouse.GetItemKeyInfo(key); quality=info and info.quality
        end
        if quality==nil and C_Item and C_Item.GetItemInfo then
            quality=select(3,C_Item.GetItemInfo(link or id))
        end
        if quality==nil then A.RequestItemData(id); return text end
        hex=A.ItemQualityHex(quality)
    end
    if not hex then return text end
    return "|c"..hex..text:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","").."|r"
end
function A.ItemLabel(row, displayName)
    if not row then return "" end
    local key, link, id = itemReference(row)
    local fallback=row.name or row.item and row.item.name
    if not useful(displayName) then displayName = nil end
    if not id then return displayName or useful(fallback) and fallback or "Loading item name..." end
    local name = displayName or A.ResolveName(key, link, fallback)
    if name and not displayName then row.name = name end
    -- Preserve real linked names (including suffixes), but never let |h[]|h
    -- override the resolved recipe/item name. Keep the source link intact.
    local linkedName = type(link)=="string" and link:match("|h%[(.-)%]|h")
    local text=displayName or useful(linkedName) and link or name
    return text and A.ColorItemText(row,text) or "Loading item name..."
end
local QUESTION_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
function A.CreateItemIcon(parent, size)
    local icon = parent:CreateTexture(nil, "ARTWORK")
    icon:SetSize(size, size); icon:SetPoint("LEFT", parent, "LEFT", 4, 0)
    icon:SetTexCoord(.08, .92, .08, .92)
    icon:SetTexture(QUESTION_ICON)
    return icon
end
function A.SetItemIcon(texture, row)
    if not row then texture:SetTexture(nil); texture:Hide(); return end
    local item, key = row.item, row.key
    local id = key and key.itemID or row.id or row.itemID or (item and item.id)
    local icon = item and item.icon
    if not icon and key and id and id > 0 then
        local info = C_AuctionHouse.GetItemKeyInfo(key)
        icon = info and info.iconFileID
    end
    if not icon and id and id > 0 then
        local ref = row.link or (item and item.link) or id
        if C_Item.GetItemIconByID then icon = C_Item.GetItemIconByID(ref) end
        if not icon then icon = select(10, C_Item.GetItemInfo(ref)) end
        -- Share the name-loader throttle; rendering never starts an AH query.
        if not icon and C_Item.RequestLoadItemDataByID and GetTime() - (A.nameRequests[id] or -100) >= 5 then
            A.nameRequests[id] = GetTime()
            A.RequestItemData(id)
        end
    end
    -- Always replace the texture when a row is reused after paging/filtering.
    texture:SetTexture(icon or QUESTION_ICON); texture:Show()
end
function A.ItemDataLoaded(id, success)
    if success and A.GoldSession then A.GoldSession:ItemDataReady(id) end
    if A.SavedBrowseItemDataLoaded then A.SavedBrowseItemDataLoaded(id,success) end
    if A.DEPreviewItemDataLoaded then A.DEPreviewItemDataLoaded(id,success) end
    if A.itemDataSignalDB~=A.db then A.itemDataSignalDB,A.itemDataSignals=A.db,{} end
    local signals=A.itemDataSignals
    local requested=A.itemLoadRequests and A.itemLoadRequests[id]
    local previous=signals[id]
    local changed=not previous or previous.success~=success or previous.requested~=requested
    if changed then
        signals[id]={success=success,requested=requested}
        A.itemDataRevision = (A.itemDataRevision or 0) + 1
    end
    if success then A.nameRequests[id] = nil else A.nameRequests[id] = GetTime() end
    local q = A.itemNameQueue
    if success and q and q.source == A.marketSnapshot and q.waiting[id] then
        local rows = q.waiting[id]; q.waiting[id] = nil
        for _, row in ipairs(rows) do q.seen[row] = nil; A.QueueItemName(row) end
        changed=true
    end
    if changed then A.metadataRefreshPending = true end
end
function A.FlushMetadataRefresh()
    if not A.metadataRefreshPending or GetTime() < (A.nextMetadataRefresh or 0) then return end
    A.metadataRefreshPending = nil
    A.nextMetadataRefresh = GetTime() + .25
    -- Never redraw synchronously from GET_ITEM_INFO_RECEIVED: rendering may
    -- itself ask for metadata. Hidden tabs also have no work to do here.
    if A.FrameVisible(A.suite) then A.RefreshSuite() end
    if A.FrameVisible(A.window) and (not A.FrameVisible(A.suite) or A.suite.tab ~= "Disenchant") then A.Refresh() end
    if A.FrameVisible(A.professionHost) then A.RefreshProfessions() end
end

-- UI amounts are integers in copper; the gold/silver/copper controls never
-- convert through floating-point gold when editing the minimum profit.
function A.CoinsToCopper(gold, silver, copper)
    local values = {tonumber(gold), tonumber(silver), tonumber(copper)}
    for i = 1, 3 do
        local n = values[i]
        if not n or n ~= n or n < 0 or n ~= math.floor(n) then return nil end
    end
    if values[1] > 1e8 or values[2] > 99 or values[3] > 99 then return nil end
    return values[1] * 10000 + values[2] * 100 + values[3]
end
function A.CopperToCoins(value)
    value = math.floor(value)
    return math.floor(value / 10000), math.floor(value / 100) % 100, value % 100
end
