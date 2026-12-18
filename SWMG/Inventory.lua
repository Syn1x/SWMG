local _, A = ...
function A.LastCarriedBag()
    local indices = Enum and Enum.BagIndex
    return math.max(NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4, indices and indices.ReagentBag or 0)
end
function A.BagSnapshot(bank, countsOnly)
    local snapshot = {counts = {}, items = {}, at = time()}
    if not C_Container or not C_Container.GetContainerNumSlots then return snapshot end
    local bags = {}
    if bank then
        bags[1] = BANK_CONTAINER or -1
        local indices = Enum and Enum.BagIndex
        if indices and indices.Reagentbank and indices.Reagentbank ~= bags[1] then bags[#bags + 1] = indices.Reagentbank end
        local first = indices and indices.BankBag_1 or A.LastCarriedBag() + 1
        for bag = first, first + (NUM_BANKBAGSLOTS or 7) - 1 do bags[#bags + 1] = bag end
    else for bag = 0, A.LastCarriedBag() do bags[#bags + 1] = bag end end
    for _, bag in ipairs(bags) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then
                local key
                if ItemLocation and C_AuctionHouse.GetItemKeyFromItem then
                    local ok, actual = pcall(C_AuctionHouse.GetItemKeyFromItem, ItemLocation:CreateFromBagAndSlot(bag, slot))
                    if ok and actual then key = actual end
                end
                key = key or A.KeyForLink(info.hyperlink or info.itemID)
                local k = A.Key(key)
                snapshot.counts[k] = (snapshot.counts[k] or 0) + (info.stackCount or 1)
                if not countsOnly and not snapshot.items[k] then
                    local item = A.ReadItem(info.hyperlink, info.itemID)
                    if item then item.key = A.Market.CopyKey(key) end
                    snapshot.items[k] = item
                end
            end
        end
    end
    return snapshot
end
local function sameCounts(a,b)
    for key,n in pairs(a) do if b[key]~=n then return false end end
    for key in pairs(b) do if a[key]==nil then return false end end
    return true
end
function A.SaveInventoryCounts(place, counts, at)
    A.db.inventory = A.db.inventory or {}
    local scope = A.Market.scope
    local saved = A.db.inventory[scope] or {interface = select(4, GetBuildInfo())}
    A.db.inventory[scope] = saved
    local previous=saved[place]
    local changed=not previous or saved.interface~=select(4,GetBuildInfo()) or not previous.at
        or previous.at<at-A.HISTORY_SECONDS or not sameCounts(previous.counts or {},counts)
    saved.interface=select(4,GetBuildInfo())
    if changed then
        saved[place]={counts=counts,at=at}
        A.inventoryRevision=(A.inventoryRevision or 0)+1
    else previous.at=at end
end
-- A bag decrease alone could be a post, bank deposit, trade or destruction.
-- Pair exactly one lost consumable with its own successful use spell. The
-- spell and bag event can arrive in either order. Keep neither across login.
local useState
local function useEvents()
    local now=GetTime()
    if not useState or useState.db~=A.db or useState.scope~=A.Market.scope then
        useState={db=A.db,scope=A.Market.scope,casts={},drops={}}
    end
    for _,events in ipairs({useState.casts,useState.drops}) do
        for spell,e in pairs(events) do
            if now<e.at or now-e.at>2 then events[spell]=nil end
        end
    end
    return useState,now
end
local function personalUse(events,spell)
    local cast,drop=events.casts[spell],events.drops[spell]
    if not cast or cast.used or not drop or drop.ambiguous then return end
    cast.used,events.drops[spell]=true,nil
    local _,_,_,taken=A.CostLots(drop.key,1,true)
    if taken==1 then
        A.AddLedger({kind="Personal use",key=drop.key,name=drop.name,quantity=1,cash=0,
            source="Used a consumable. Excluded from realized profit."})
    end
end
function A.ObserveUseSpell(guid,spell)
    if not spell or not (C_Item and C_Item.GetItemSpell or GetItemSpell) then return end
    local events,now=useEvents()
    local old=events.casts[spell]
    if old and old.guid==guid then return end
    events.casts[spell]={guid=guid,at=now}
    personalUse(events,spell)
end
local function consumedItems(before,after)
    local api=C_Item or {}
    local getSpell=api.GetItemSpell or GetItemSpell
    if not before or not getSpell then return end
    local events,now=useEvents()
    for token,n in pairs(before) do
        if n-(after[token] or 0)==1 then
            local id,level,suffix,pet=token:match("^(%d+):(%d+):(%-?%d+):(%d+)$")
            id=tonumber(id)
            local class=id and api.GetItemInfoInstant and select(6,api.GetItemInfoInstant(id))
            if id and (not class or class==0) then
                local ok,_,spell=pcall(getSpell,id)
                if ok and type(spell)=="number" and spell>0 then
                    local key={itemID=id,itemLevel=tonumber(level),itemSuffix=tonumber(suffix),battlePetSpeciesID=tonumber(pet)}
                    local name=api.GetItemInfo and api.GetItemInfo(id)
                    events.drops[spell]={key=key,name=name,at=now,ambiguous=events.drops[spell]~=nil}
                end
            end
        end
    end
    for spell in pairs(events.drops) do personalUse(events,spell) end
end
function A.CaptureInventory(bank, countsOnly, bagEvent)
    if not A.db or not A.Market.scope then return end
    local snapshot = A.BagSnapshot(bank, countsOnly)
    if bagEvent and not bank then
        local saved=A.db.inventory and A.db.inventory[A.Market.scope]
        consumedItems(saved and saved.bags and saved.bags.counts,snapshot.counts)
    end
    A.SaveInventoryCounts(bank and "bank" or "bags",snapshot.counts,snapshot.at)
    if not bank and A.SyncCraftMaterialInventory then A.SyncCraftMaterialInventory(snapshot.counts) end
    return snapshot
end
function A.InventoryCount(key, alts)
    local current, total, oldest = A.Market.scope, 0, nil
    local market = current and current:match("^(.*)/[^/]+$")
    for scope, saved in pairs(A.db.inventory or {}) do
        if saved.interface == select(4, GetBuildInfo()) and (scope == current or (alts and scope:match("^(.*)/[^/]+$") == market)) then
            for _, place in ipairs({"bags", "bank"}) do
                local snapshot = saved[place]
                if snapshot and snapshot.at >= time() - 90 * 86400 then
                    total = total + (snapshot.counts[A.Key(key)] or 0)
                    oldest = math.min(oldest or snapshot.at, snapshot.at)
                end
            end
        end
    end
    return total, oldest
end

local function learningKey(item)
    return A.Key(item.key or A.KeyForLink(item.link or item.id)) .. ":" .. tostring(item.quality) .. ":" .. tostring(item.level)
end
function A.LearningEvents(item)
    local state=A.FeatureState()
    local saved=state and state.learning[learningKey(item)]
    return saved and saved.events or {}
end
function A.LearningStats(item)
    local state = A.FeatureState()
    if not state then return {count = 0, outputs = {}} end
    local saved = state.learning[learningKey(item)]
    local result = {count = 0, outputs = {}}
    for _, event in ipairs(saved and saved.events or {}) do
        if event.at >= time() - 90 * 86400 then
            result.count = result.count + 1
            for id, quantity in pairs(event.outputs) do
                local output = result.outputs[id] or {id = id, total = 0, hits = 0}
                output.total, output.hits = output.total + quantity, output.hits + 1
                result.outputs[id] = output
            end
        end
    end
    return result
end
function A.RecordDisenchant(item, outputs)
    local state = A.FeatureState()
    if not state or not item or not next(outputs) then return false end
    for id, quantity in pairs(outputs) do
        if type(id) ~= "number" or type(quantity) ~= "number" or quantity < 1 or quantity ~= math.floor(quantity) then return false end
    end
    local k = learningKey(item)
    if A.RecordDEConversion then A.RecordDEConversion(item, outputs) end
    state.learning[k] = state.learning[k] or {name = item.name, itemID = item.id, key = item.key, events = {}}
    table.insert(state.learning[k].events, {at = time(), outputs = outputs})
    A.learningRevision = (A.learningRevision or 0) + 1
    A.deValuationDirty = true
    A.Print("Recorded DE result for " .. (item.name or item.id) .. ". " .. A.LearningStats(item).count .. " observed samples.")
    return true
end
function A.GetYields(item)
    if A.ItemYields[item.id] or A.ExcludedItems[item.id] or not A.Option("useLearned") then return A.GetBaseYields(item) end
    local samples = A.LearningStats(item)
    if samples.count >= A.Option("minDESamples") then
        local outputs = {}
        for id, value in pairs(samples.outputs) do outputs[#outputs + 1] = {id = id, expected = value.total / samples.count, chance = value.hits / samples.count} end
        table.sort(outputs, function(a, b) return a.id < b.id end)
        return outputs, "Observed Forever (n=" .. samples.count .. ")"
    end
    return A.GetBaseYields(item)
end
function A.TryFinishLearning()
    local run = A.learningRun
    if not run then return end
    if GetTime() - run.started > 20 then A.learningRun = nil; return end
    if not run.success or not run.closed or not run.outputs or not next(run.outputs) then return end
    for slot in pairs(run.slots) do if not run.cleared[slot] then A.learningRun = nil; return end end
    if run.checkedBags then return end
    local after, selected, removed = A.BagSnapshot(false, true), nil, 0
    run.checkedBags=true
    for k, count in pairs(run.before.counts) do
        local difference = count - (after.counts[k] or 0)
        if difference > 0 then
            removed = removed + difference
            selected = run.before.items[k]
        end
    end
    if removed == 0 then return end -- Bag update can follow LOOT_CLOSED.
    for id, quantity in pairs(run.outputs) do
        local k = A.Key(A.KeyForLink(id))
        if (after.counts[k] or 0) - (run.before.counts[k] or 0) < quantity then return end
    end
    A.learningRun = nil
    if removed ~= 1 or not selected or (selected.classID ~= 2 and selected.classID ~= 4) or (selected.quality or 0) < 2 then return end
    A.RecordDisenchant(selected, run.outputs)
end
function A.LearningEvent(event, unit, cast, spell)
    if event == "UNIT_SPELLCAST_START" and unit == "player" and spell == 13262 and A.Option("learnDE") then
        A.learningRun = {started = GetTime(), cast = cast, before = A.BagSnapshot(), cleared = {}, slots = {}}
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" and unit == "player" and spell == 13262 then
        if A.learningRun and A.learningRun.cast == cast then A.learningRun.success = true end
    elseif (event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED") and unit == "player" then
        if A.learningRun and A.learningRun.cast == cast then A.learningRun = nil end
    elseif event == "BAG_UPDATE_DELAYED" and A.learningRun then
        A.learningRun.checkedBags=nil
    elseif (event == "LOOT_READY" or event == "LOOT_OPENED") and A.learningRun and not A.learningRun.outputs then
        local run, outputs = A.learningRun, {}
        if not GetNumLootItems or not GetLootSlotLink then return end
        for slot = 1, GetNumLootItems() do
            local id = A.ItemID(GetLootSlotLink(slot))
            local quantity = select(3, GetLootSlotInfo(slot))
            if id and quantity and quantity > 0 then
                if not A.MaterialSet()[id] then A.learningRun = nil; return end
                outputs[id] = (outputs[id] or 0) + quantity; run.slots[slot] = true
            end
        end
        if next(outputs) then run.outputs = outputs end
    elseif event == "LOOT_SLOT_CLEARED" and A.learningRun then A.learningRun.cleared[unit] = true
    elseif event == "LOOT_CLOSED" and A.learningRun then A.learningRun.closed = true end
    A.TryFinishLearning()
end
