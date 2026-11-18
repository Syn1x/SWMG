local _, A = ...
local P = A.Profession
function P:Craft(entry)
    if self.craftRun then return false, "Wait for the current craft and bag update." end
    local r = entry and self:KnownRecipe(entry.recipeID)
    if not r or r.disabled or r.incomplete or A.mailOpen or A.bankOpen or InCombatLockdown()
        or A.Market.pending or A.Market:Busy() or A.Scanner:Busy() then return false, "Finish the AH task, close bank and mail, and open the selected recipe's profession." end
    local info = P.Call((C_TradeSkillUI or {}).GetBaseProfessionInfo)
    local api = C_TradeSkillUI or {}
    if P.Call(IsTradeSkillLinked) or P.Call(IsTradeSkillGuild) or P.Call(api.IsTradeSkillLinked)
        or P.Call(api.IsTradeSkillGuild) or P.Call(api.IsTradeSkillGuildMember) or P.Call(api.IsNPCCrafting) then
        return false, "Open your own profession before crafting."
    end
    local name = info and info.professionName or P.Call(GetTradeSkillLine)
    if name ~= r.profession then return false, "Open " .. (r.profession or "the correct profession") .. " before crafting." end
    local cd = self:State().cooldowns[tostring(r.id)]
    if cd and cd.readyAt > time() then return false, "That recipe is on its observed cooldown." end
    local fn, id
    if r.legacyIndex and DoTradeSkill then
        local link = P.Call(GetTradeSkillRecipeLink, r.legacyIndex)
        if link ~= r.id then return false, "Recipe list changed; import the profession again." end
        fn, id = DoTradeSkill, r.legacyIndex
    else
        local ri = P.Call((C_TradeSkillUI or {}).GetRecipeInfo, r.spellID or r.id)
        if not ri or not ri.learned or ri.disabled then return false, "The client cannot craft this recipe now." end
        fn, id = (C_TradeSkillUI or {}).CraftRecipe, r.spellID or r.id
    end
    if type(fn) ~= "function" then return false, "Crafting is unavailable in this client." end
    local snapshot = A.BagSnapshot(false, true); local required = {}
    for _, mat in ipairs(r.reagents) do
        local k = A.Key(A.KeyForLink(mat.id)); required[k] = (required[k] or 0) + mat.quantity
    end
    for k, n in pairs(required) do if (snapshot.counts[k] or 0) < n then return false, "Move the required materials into your bags first." end end
    self.craftRun = {recipe = r, entry = entry, before = snapshot, required = required, started = GetTime(), initiated = true}
    self.craftRun.reservationWatch=A.TrackCraftReservation(r,snapshot)
    local ok, err = pcall(fn, id, 1)
    if not ok then self.craftRun = nil; return false, tostring(err) end
    return true, "One craft requested. The queue advances only after the result and bag changes agree."
end
function P:ObserveCraft(id)
    local r
    for _, candidate in pairs(self:State().recipes) do
        if candidate.ownerVerified and (candidate.spellID == id or candidate.id == id) then r = candidate; break end
    end
    if not r or r.incomplete then return end
    if self.craftRun then
        if self.craftRun.initiated and tostring(self.craftRun.recipe.id) == tostring(r.id) and not self.craftRun.began then self.craftRun.began = true; return end
        self:TransactionTick()
        if self.craftRun then
            self.craftRun = nil;A.TrackCraftReservation(r)
            self.status = "Overlapping crafts: costs were not assigned. Craft one at a time for verified costs."; return
        end
    end
    local required = {}
    for _, mat in ipairs(r.reagents) do local k = A.Key(A.KeyForLink(mat.id)); required[k] = (required[k] or 0) + mat.quantity end
    local snapshot=A.BagSnapshot(false, true)
    self.craftRun = {recipe = r, before = snapshot, required = required, started = GetTime(), began = true,
        reservationWatch=A.TrackCraftReservation(r,snapshot)}
end
function P:TransactionTick()
    local run = self.craftRun; if not run then return end
    if GetTime() - run.started > 45 then self.craftRun = nil; self.status = "Craft tracking timed out; no cost or queue change was inferred."; return end
    if not run.confirmed or not run.bagChanged then return end
    local after, r = A.BagSnapshot(false, true), run.recipe
    A.ReconcileCraftReservations(run,after.counts)
    local outputKey = A.Key(r.key)
    local quantity = (after.counts[outputKey] or 0) - (run.before.counts[outputKey] or 0)
    if quantity <= 0 or run.quantity and run.quantity ~= quantity then return end
    for k, n in pairs(run.required) do
        if (run.before.counts[k] or 0) - (after.counts[k] or 0) ~= n then return end
    end
    -- Reject unrelated movement while reconciling; otherwise costs can be
    -- transferred from ingredients used for a different action.
    for k, n in pairs(run.before.counts) do
        if k ~= outputKey and not run.required[k] and (after.counts[k] or 0) ~= n then return end
    end
    for k, n in pairs(after.counts) do
        if k ~= outputKey and not run.required[k] and (run.before.counts[k] or 0) ~= n then return end
    end
    self.craftRun = nil
    local cost, complete, inputs = 0, true, {}
    local combined = {}
    for _, mat in ipairs(r.reagents) do local key = A.KeyForLink(mat.id); local k = A.Key(key)
        combined[k] = combined[k] or {key = key, quantity = 0}; combined[k].quantity = combined[k].quantity + mat.quantity end
    for _, mat in pairs(combined) do
        local actual, known = A.TakeRecordedCost(mat.key, mat.quantity)
        if actual == nil then complete = false else cost = cost + actual end
        inputs[#inputs + 1] = {key = mat.key, quantity = mat.quantity, cost = actual, knownCost = known}
    end
    local entry = A.AddLedger({kind = "Craft output", key = A.Market.CopyKey(r.key), name = r.name, link = r.link,
        quantity = quantity, remaining = quantity, unitCost = complete and cost / quantity or nil, cost = complete and cost or nil,
        recipeID = r.id, inputs = inputs, cash = 0, source = complete and "Confirmed craft; recorded ingredient costs" or "Confirmed craft; some ingredient costs unknown"})
    if run.entry then
        run.entry.count = run.entry.count - 1
        if run.entry.count <= 0 then self:RemoveQueue(run.entry) end
    end
    self.status = "Created " .. quantity .. " x " .. A.ItemLabel(r) .. ". " .. entry.source .. "."
    self:QueueMetadata(r)
    self:Changed()
end
function P:ServiceQuote(recipe, supplied, fee, tip)
    if not recipe or not P.Whole(fee, 0, 1e12) or not P.Whole(tip, 0, 1e12) then return end
    local q = {recipe = recipe, supplied = supplied, fee = fee, tip = tip, charge = fee + tip, cost = 0, materials = {}}
    for _, mat in ipairs(recipe.reagents or {}) do
        local key = A.KeyForLink(mat.id); local price = A.MarketEstimate(key).price
        q.materials[#q.materials + 1] = {key = key, quantity = mat.quantity, price = price}
        if not supplied then if not price then q.unknown = true else q.cost = q.cost + price * mat.quantity end end
    end
    if not supplied and (#q.materials == 0 or recipe.incomplete) then q.unknown = true end
    if q.unknown then q.cost = nil end
    q.profit = q.cost and q.charge - q.cost
    return q
end
function P:RecordService(recipe, supplied, fee, tip, actualCost)
    local q = self:ServiceQuote(recipe, supplied, fee, tip)
    if not q or not recipe.ownerVerified or not (supplied or P.Whole(actualCost, 0, 1e12)) then return false, "Enter the actual total reagent cost, or mark customer-supplied materials." end
    local cost = supplied and 0 or actualCost
    local e = A.AddLedger({kind = "Service", key = recipe.key or A.BasicKey(0), name = recipe.name, quantity = 1,
        proceeds = q.charge, cash = q.charge, cost = cost, profit = q.charge - cost,
        fee = fee, tip = tip, recipeID = recipe.id, supplied = supplied, source = "Manually recorded completed service"})
    self:State().serviceLog[#self:State().serviceLog + 1] = {at = time(), ledgerID = e.id, name = recipe.name, proceeds = q.charge, profit = e.profit}
    self:Changed(); return true, "Completed service recorded from your figures."
end
function P:GatherStart()
    if self.gather then return false end
    self.gather = {at = time(), elapsed = 0, resumed = GetTime(), items = {}, total = 0, unknown = 0}
    return true
end
function P:GatherPause()
    local g = self.gather; if not g then return end
    if g.resumed then g.elapsed = g.elapsed + GetTime() - g.resumed; g.resumed = nil else g.resumed = GetTime() end
end
function P:GatherStop()
    local g = self.gather; if not g then return end
    if g.resumed then g.elapsed = g.elapsed + GetTime() - g.resumed; g.resumed = nil end
    g.finished = time(); self:State().gatherSessions[#self:State().gatherSessions + 1] = g
    self.gather, self.gatherLoot, self.gatherSpell = nil, nil, nil; self:Changed(); return g
end
function P:GatherResult(id, quantity, link)
    local g = self.gather; if not g or not g.resumed or not P.Whole(quantity, 1, 100000) then return end
    local key, ambiguous = A.KeyForLink(link or id); local k = A.Key(key)
    local row = g.items[k] or {key = key, name = A.ResolveName(key, link), link = link, quantity = 0, value = 0, unpriced = 0}
    g.items[k] = row; row.quantity = row.quantity + quantity
    local price = not ambiguous and A.MarketEstimate(key).price
    if price then row.value = row.value + price * quantity; g.total = g.total + price * quantity
    else row.unpriced = row.unpriced + quantity; g.unknown = g.unknown + quantity end
end
function P:GatherRows()
    local g = self.gather or self:State().gatherSessions[#self:State().gatherSessions]
    local rows = {}; if not g then return rows end
    for _, row in pairs(g.items) do rows[#rows + 1] = row end
    table.sort(rows, function(a, b) return a.value > b.value end)
    local elapsed = g.elapsed + (g.resumed and GetTime() - g.resumed or 0)
    return rows, {elapsed = elapsed, rate = elapsed >= 60 and g.total / elapsed * 3600 or nil, total = g.total, unknown = g.unknown,
        active = g == self.gather, paused = not g.resumed, at = g.at}
end
function P:GatherMap()
    if not GatherMate2 then return false, "GatherMate2 is optional and is not loaded. Session tracking still works." end
    if ToggleWorldMap then ToggleWorldMap(); return true, "Map opened with GatherMate2's existing node display." end
    return false, "Open your world map to use GatherMate2's nodes."
end
function P:TransferRows()
    local rows = {}
    for scope, s in pairs(A.db.features or {}) do
        if self:SameMarket(scope, s) then
            local needs, outputs = {}, {}
            for _, e in ipairs(s.craftQueue or {}) do
                local r = s.recipes and s.recipes[tostring(e.recipeID)]
                if r and r.ownerVerified and not r.incomplete then
                    local k = A.Key(r.key); outputs[k] = (outputs[k] or 0) + e.count * (r.minimumOutput or r.output)
                    for _, mat in ipairs(r.reagents) do
                        local key = A.KeyForLink(mat.id); k = A.Key(key)
                        needs[k] = needs[k] or {key = key, quantity = 0}; needs[k].quantity = needs[k].quantity + mat.quantity * e.count
                    end
                end
            end
            local inv = (A.db.inventory or {})[scope] or {}
            local function amount(place, k)
                local snapshot = inv[place]
                return snapshot and snapshot.at >= time() - A.HISTORY_SECONDS and (snapshot.counts[k] or 0) or 0
            end
            for k, mat in pairs(needs) do
                local stock = self:Stock(mat.key, true, false)
                local need = math.max(0, mat.quantity - amount("bags", k) - (outputs[k] or 0))
                if need > 0 then rows[#rows + 1] = {key = mat.key, name = A.ResolveName(mat.key), quantity = need,
                    bank = amount("bank", k), mail = amount("mail", k), alts = stock.alts, scope = scope,
                    recipient = s.characterName, current = scope == A.Market.scope,
                    status = "For " .. (s.characterName or "Unvisited character") .. "'s queue"} end
            end
        end
    end
    table.sort(rows, function(a, b) if a.current ~= b.current then return a.current end; return (a.recipient or "") .. a.name < (b.recipient or "") .. b.name end)
    return rows
end
function P:FindStack(key, bank)
    local first, last = bank and -1 or 0, bank and ((NUM_BAG_SLOTS or 4) + (NUM_BANKBAGSLOTS or 7)) or (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4)
    for bag = first, last do
        if not bank or bag == -1 or bag > (NUM_BAG_SLOTS or 4) then
            for slot = 1, C_Container.GetContainerNumSlots(bag) do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if info and not info.isLocked then
                    local actual, ambiguous = A.KeyForLink(info.hyperlink or info.itemID)
                    if ItemLocation and (C_AuctionHouse or {}).GetItemKeyFromItem then
                        actual = P.Call(C_AuctionHouse.GetItemKeyFromItem, ItemLocation:CreateFromBagAndSlot(bag, slot)) or actual
                    end
                    if not ambiguous and actual and A.Key(actual) == A.Key(key) then return bag, slot, info end
                end
            end
        end
    end
end
function P:RetrieveStack(row)
    if not row or row.current == false or not A.bankOpen or InCombatLockdown() or P.Call(GetCursorInfo) then return false, "Select your own queue and open your bank with an empty cursor to move one whole stack." end
    local bag, slot = self:FindStack(row.key, true)
    if bag == nil then return false, "No unlocked matching bank stack is available." end
    local ok, err = pcall(C_Container.UseContainerItem, bag, slot)
    return ok, ok and "Requested one bank stack. Refreshes when bags update." or tostring(err)
end
function P:PrepareMail(row, recipient)
    if not row or not A.mailOpen or not SendMailNameEditBox or InCombatLockdown() or P.Call(GetCursorInfo)
        or type(recipient) ~= "string" or not recipient:match("^[^%s]+$") or #recipient > 80 then return false, "Open Send Mail, enter the recipient, and clear your cursor." end
    if not SendMailFrame or not SendMailFrame:IsShown() or not GetSendMailItem then return false, "Select the mailbox's Send Mail tab first." end
    if P.Call(GetSendMailCOD) and GetSendMailCOD() > 0 or P.Call(GetSendMailMoney) and GetSendMailMoney() > 0 then return false, "Clear the draft's money / COD before preparing materials." end
    local free, attached = false, false
    for i = 1, ATTACHMENTS_MAX_SEND or 12 do if not P.Call(GetSendMailItem, i) then free = true else attached = true end end
    if not free then return false, "The draft already has the maximum number of attachments." end
    if attached and SendMailNameEditBox:GetText():lower() ~= recipient:lower() then return false, "This draft has attachments for another recipient. Review it before changing recipients." end
    local bag, slot, info = self:FindStack(row.key, false)
    if bag == nil or info.isBound then return false, "No unlocked, unbound matching stack is available in your bags." end
    if A.IsProtected(row.key) then return false, "This item is marked Keep / protected." end
    local location = ItemLocation:CreateFromBagAndSlot(bag, slot)
    if P.Call((C_Item or {}).IsBound, location) then return false, "Soulbound items cannot be mailed." end
    SendMailNameEditBox:SetText(recipient)
    local ok, err = pcall(C_Container.UseContainerItem, bag, slot)
    return ok, ok and "One whole stack attached. Check recipient, quantities and postage, then use the mailbox's Send button." or tostring(err)
end
function P:AppendTooltip(tooltip, row)
    if not IsShiftKeyDown or not IsShiftKeyDown() or tooltip.faProfessionAdded then return end
    tooltip.faProfessionAdded = true
    local recipes = self:OutputRecipes(row.key)
    if #recipes > 0 then
        local q = self:Returns(recipes[1], 1)
        tooltip:AddDoubleLine(A.ValueText("Craft cost","cost",q.cost), A.MoneyText(q.cost,"cost","Unknown"), 1, 1, 1, 1, 1, 1)
        tooltip:AddDoubleLine(A.ProfitText("Best craft use",q.best and q.bestProfit), A.ProfitText(q.best and (q.best .. " (" .. A.Money(q.bestProfit) .. ")") or "Unpriced",q.best and q.bestProfit), 1, 1, 1, 1, 1, 1)
    end
    local queued = 0
    -- A hover needs only required quantities, not a recursive sourcing plan.
    for _, entry in ipairs(self:State().craftQueue) do
        local recipe = self:KnownRecipe(entry.recipeID)
        for _, mat in ipairs(recipe and recipe.reagents or {}) do
            if mat.id == row.key.itemID then queued = queued + mat.quantity * entry.count end
        end
    end
    if queued > 0 then tooltip:AddDoubleLine("|cff8be9dfQueue requires|r", tostring(queued), 1, 1, 1, 1, 1, 1) end
end
function P:Event(event, arg, arg2, arg3)
    A.CraftReservationEvent(event,arg,arg2,arg3)
    if event == "TRADE_SKILL_CRAFT_BEGIN" then self:ObserveCraft(arg)
    elseif event == "TRADE_SKILL_ITEM_CRAFTED_RESULT" and self.craftRun and type(arg) == "table" then
        if not arg.isEnchant and arg.itemID == self.craftRun.recipe.itemID then
            self.craftRun.confirmed, self.craftRun.quantity = true, arg.quantity
        end
    elseif event == "TRADE_SKILL_DETAILS_UPDATE" then
        for _, r in pairs(self:State().recipes) do if r.ownerVerified and r.profession == self.currentProfession then self:QueueMetadata(r) end end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" and arg == "player" then
        if self.craftRun and self.craftRun.recipe.spellID == arg3 then self.craftRun.confirmed = true end
        if self.gather then
            local api = C_Spell or {}; local name = P.Call(api.GetSpellName or GetSpellInfo, arg3)
            for _, id in ipairs({2575, 2366, 7620, 8613}) do
                if name and name == P.Call(api.GetSpellName or GetSpellInfo, id) then self.gatherSpell = GetTime() + (id == 7620 and 45 or 15); break end
            end
        end
    elseif (event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED") and arg == "player" then
        if self.craftRun and self.craftRun.recipe.spellID == arg3 then self.craftRun = nil end
    elseif event == "BAG_UPDATE_DELAYED" then
        if self.craftRun then self.craftRun.bagChanged = true end
        self.plan = nil
    elseif event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then self:CaptureVendor()
    elseif event == "MERCHANT_CLOSED" and A.CancelVendorCapture then A.CancelVendorCapture()
    elseif event == "MAIL_INBOX_UPDATE" then self:CaptureMail()
    elseif event == "OWNED_AUCTIONS_UPDATED" then self:CaptureAuctions()
    elseif event == "LOOT_OPENED" and self.gather and self.gather.resumed and self.gatherSpell and GetTime() < self.gatherSpell then
        self.gatherLoot = {}
        for i = 1, GetNumLootItems() do
            local link = GetLootSlotLink(i); local _, _, n = GetLootSlotInfo(i); local id = A.ItemID(link)
            if id and n and n > 0 then self.gatherLoot[i] = {id = id, quantity = n, link = link} end
        end
    elseif event == "LOOT_SLOT_CLEARED" and self.gatherLoot then
        local r = self.gatherLoot[arg]
        if r then self:GatherResult(r.id, r.quantity, r.link); self.gatherLoot[arg] = nil end
    elseif event == "LOOT_CLOSED" then self.gatherLoot, self.gatherSpell = nil, nil
    elseif event == "TRADE_SKILL_DATA_SOURCE_CHANGING" or event == "TRADE_SKILL_CLOSE" then
        if self.importJob then A.craftingStatus = "Import paused; reopen your profession to finish." end
        A.CancelRecipeImportSync(event == "TRADE_SKILL_CLOSE")
    elseif event == "PLAYER_LOGOUT" then self:GatherStop()
    elseif event == "PLAYER_REGEN_DISABLED" then self.craftRun = nil end
end
