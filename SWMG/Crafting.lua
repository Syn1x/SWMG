local _, A = ...
local function call(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, a, b, c, d, e, f, g = pcall(fn, ...)
    if ok then return a, b, c, d, e, f, g end
end
local function foreignProfession()
    local api = C_TradeSkillUI or {}
    return call(IsTradeSkillLinked) or call(IsTradeSkillGuild) or call(api.IsTradeSkillLinked)
        or call(api.IsTradeSkillGuild) or call(api.IsTradeSkillGuildMember) or call(api.IsNPCCrafting)
end
local function professionName(name)
    return type(name)=="string" and name~="" and name~="UNKNOWN" and name or nil
end
function A.CraftProfessionIdentity(info)
    if type(info)~="table" then return end
    if professionName(info.parentProfessionName) then return info.parentProfessionName,info.parentProfessionID end
    return professionName(info.professionName),info.professionID
end
local function currentProfession()
    local api=C_TradeSkillUI or {}
    local info=call(api.GetBaseProfessionInfo)
    -- Forever uses the modern profession data. A leftover legacy stub can
    -- return UNKNOWN even while the modern Alchemy window is fully populated.
    local name,id=A.CraftProfessionIdentity(info)
    if name then return name,id,info end
    return professionName(call(GetTradeSkillLine))
end
A.CurrentCraftingProfession=currentProfession
function A.CanReadOwnRecipes()
    return not foreignProfession() and not call(C_TradeSkillUI and C_TradeSkillUI.IsDataSourceChanging)
end
local function ownProfessions()
    local names, ids, ranks, rankIDs, readable = {}, {}, {}, {}, false
    local absentNames,absentIDs,liveRanks,details,complete={},{},{},{},false
    local function remember(name,id,rank)
        name=professionName(name)
        if name and type(rank)=="number" and rank>=0 and rank<1e8 then
            readable=true
            if rank>0 then
                names[name],ranks[name],liveRanks[name]=true,rank,rank
                details[name]={name=name,id=id or details[name] and details[name].id,rank=rank}
                if id then ids[id],rankIDs[id]=true,rank end
            else absentNames[name]=true;if id then absentIDs[id]=true end end
            return true
        end
    end
    if GetProfessions and GetProfessionInfo then
        local ok, a, b, c, d, e, f = pcall(GetProfessions)
        if ok then
            local slots,resolved=0,0
            for _, index in pairs({a, b, c, d, e, f}) do
                slots=slots+1
                local name, _, rank, _, _, _, id = call(GetProfessionInfo, index)
                if remember(name,id,rank) then resolved=resolved+1 end
            end
            -- Empty legacy stubs and unresolved slots are common before the
            -- profession window opens. Neither proves a profession was lost.
            complete=slots>0 and resolved==slots
        end
    end
    local count = call(GetNumSkillLines)
    if count and count > 0 and GetSkillLineInfo then
        for index = 1, count do
            local name, header, _, rank = call(GetSkillLineInfo, index)
            if not header then remember(name,nil,rank) end
        end
    end
    local api=C_TradeSkillUI or {}
    -- Read learned skill ranks even when the deprecated profession-slot
    -- functions are empty. These are local client reads, not AH queries.
    local changing=foreignProfession() or call(api.IsDataSourceChanging)
    local lines=not changing and call(api.GetAllProfessionTradeSkillLines)
    if type(lines)=="table" and type(api.GetProfessionInfoBySkillLineID)=="function" then
        for _,id in ipairs(lines) do
            local info=call(api.GetProfessionInfoBySkillLineID,id)
            if type(info)=="table" and type(info.skillLevel)=="number" then
                remember(info.professionName,info.professionID or id,info.skillLevel)
                remember(info.parentProfessionName,info.parentProfessionID,info.skillLevel)
            end
        end
    end
    if not changing then
        local name,id,info=currentProfession()
        if info and type(info.skillLevel)=="number" and info.skillLevel>0 then
            remember(name,id,info.skillLevel)
            remember(info.parentProfessionName,info.parentProfessionID,info.skillLevel)
        end
    end
    -- Imported character skills are a durable fallback for closed-book and
    -- partial client reads, including the "Use my skill" recipe filters.
    -- Never borrow another character's skills or override a live negative.
    local state=A.FeatureState and A.FeatureState()
    for name,info in pairs(state and state.professionInfo or {}) do
        local rank,id=info.rank,info.id
        if type(rank)=="number" and rank>0 and rank<1e8
            and not absentNames[name] and not absentIDs[id] then
            local known=ranks[name] or rankIDs[id] or rank
            names[name],ranks[name],readable=true,known,true
            if id then ids[id],rankIDs[id]=true,known end
        end
    end
    return readable and {names=names,ids=ids,ranks=ranks,rankIDs=rankIDs,
        absentNames=absentNames,absentIDs=absentIDs,liveRanks=liveRanks,details=details,complete=complete} or nil
end
local function activeRecipe(recipe, professions)
    if recipe.ownerVerified ~= true then return false end
    if not professions or (not recipe.profession and not recipe.professionID) then return true end
    if professions.names[recipe.profession] or professions.ids[recipe.professionID] then return true end
    if professions.absentNames and professions.absentNames[recipe.profession]
        or professions.absentIDs and professions.absentIDs[recipe.professionID] then return false end
    -- An open profession only describes itself; other imported professions
    -- remain known while their client data is unavailable.
    return not professions.complete
end
A.OwnCraftingProfessions, A.ActiveCraftRecipe = ownProfessions, activeRecipe
function A.MarkRecipeUnlearned(state,id)
    for _,field in ipairs({"recipes","recipeBook"}) do
        local recipe=state[field] and state[field][tostring(id)]
        if recipe then recipe.ownerVerified,recipe.learned=false,false end
    end
end
local function recipeToken(recipe)
    if not recipe or not recipe.key then return end
    local id = tonumber(recipe.spellID) or tonumber(recipe.id) or tostring(recipe.id):match("enchant:(%d+)") or recipe.id
    local reagents = {}
    for _,r in ipairs(recipe.reagents or {}) do reagents[#reagents+1]=tostring(r.id).."="..tostring(r.quantity) end
    table.sort(reagents)
    return table.concat({tostring(id),A.Key(recipe.key),tostring(recipe.output),table.concat(reagents,",")},"/")
end
function A.RefreshCraftingSkills()
    if foreignProfession() or call(C_TradeSkillUI and C_TradeSkillUI.IsDataSourceChanging) then return end
    local professions = ownProfessions()
    if professions then
        local state=A.FeatureState()
        state.professionInfo=state.professionInfo or {}
        for name,detail in pairs(professions.details or {})do
            if detail.id or name=="Enchanting" or A.BuiltinRecipes and A.BuiltinRecipes[name] then
                local info=state.professionInfo[name]
                if not info then
                    state.professionInfo[name]={name=name,id=detail.id,rank=detail.rank,at=time()}
                else
                    if info.rank~=detail.rank or detail.id and info.id~=detail.id then info.at=time() end
                    info.rank,info.id=detail.rank,detail.id or info.id
                end
            end
        end
        for _,field in ipairs({"recipes","recipeBook"}) do for _,recipe in pairs(state[field] or {}) do
            if recipe.ownerVerified and not activeRecipe(recipe, professions) then recipe.ownerVerified,recipe.learned=false,false end
        end end
        for name,info in pairs(state.professionInfo or {}) do
            local rank=professions.liveRanks[name]
            if not professions.names[name] and not professions.ids[info.id]
                and (professions.complete or professions.absentNames[name] or professions.absentIDs[info.id]) then rank=0 end
            if rank and info.rank~=rank then info.rank,info.at=rank,time() end
        end
    end
    A.craftCache = nil; A.recipeRevision = (A.recipeRevision or 0) + 1
end
local function validQuantity(n) return type(n) == "number" and n == n and n > 0 and n < 1e8 end
function A.ReadClientRecipe(id, info)
    local api = C_TradeSkillUI or {}
    -- Full imports already validate their source once per batch. Targeted
    -- closed-window reads must perform that check before reading client data.
    if not info and (foreignProfession() or call(api.IsDataSourceChanging)) then return end
    info = info or call(api.GetRecipeInfo, id)
    if type(info) ~= "table" or info.learned ~= true then return end
    local schematic = call(api.GetRecipeSchematic, id, false)
    if type(schematic) ~= "table" then return end
    local link = call(api.GetRecipeItemLink, id)
    local recipe = {id = id, name = info.name, itemID = A.ItemID(link) or schematic.outputItemID, link = link,
        output = ((schematic.quantityMin or 1) + (schematic.quantityMax or schematic.quantityMin or 1)) / 2,
        minimumOutput = schematic.quantityMin or 1, reagents = {}, clientInfo = info}
    for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
        if (slot.quantityRequired or 0) > 0 then
            if #(slot.reagents or {}) ~= 1 or not slot.reagents[1].itemID then recipe.incomplete = true
            else recipe.reagents[#recipe.reagents + 1] = {id = slot.reagents[1].itemID, quantity = slot.quantityRequired} end
        end
    end
    return recipe
end
local function recipeSnapshot(api)
    -- Modern clients can retain legacy rows from a different profession.
    -- Use the modern source consistently, including while its data loads.
    if api.GetRecipeSchematic and (api.GetAllRecipeIDs or api.GetFilteredRecipeIDs) then
        local ids=call(api.GetAllRecipeIDs)
        if type(ids)~="table" or #ids==0 then ids=call(api.GetFilteredRecipeIDs) end
        return type(ids)=="table" and ids or {},0
    end
    local count = call(GetNumTradeSkills) or 0
    if count > 0 and GetTradeSkillInfo and GetTradeSkillItemLink then return nil, count end
    return {},0
end
local function recipeSignature(name, id, info, ids)
    if ids then return tostring(id or name) .. ":" .. tostring(info and info.sourceCounter or "") .. ":" .. table.concat(ids, ",") end
end
function A.CancelRecipeImportSync(closed)
    local p = A.Profession
    p.recipeSync, p.importJob, p.catalogue, p.metadata = nil, nil, nil, nil
    if closed then p.recipeWindowOpen = nil end
end
function A.QueueRecipeImport(event)
    local p = A.Profession
    if event == "TRADE_SKILL_SHOW" then
        if not p.recipeWindowOpen then p.recipeSync = nil end
        p.recipeWindowOpen = true
    end
    if not p.recipeWindowOpen then return end
    if foreignProfession() then A.CancelRecipeImportSync(false); return end
    local name = currentProfession()
    local source = p.importJob or p.catalogue
    if source and name and source.profession ~= name then A.CancelRecipeImportSync(false) end
    local s = p.recipeSync
    if not s or s.state ~= A.FeatureState() or s.scope ~= A.Market.scope then
        s = {state = A.FeatureState(), scope = A.Market.scope, deadline = GetTime() + 15, force = true}
        p.recipeSync = s
    end
    if event == "NEW_RECIPE_LEARNED" then s.force = true; s.deadline = GetTime() + 15 end
    -- Events arriving during a large import request one follow-up check;
    -- they must not restart the first twenty recipes indefinitely.
    if p.importJob then s.checkAgain = true
    else s.due = s.due or GetTime() + .2 end
end
local function retryImport(s)
    s.due = GetTime() < s.deadline and GetTime() + .4 or nil
    A.craftingStatus = s.due and "Waiting for your profession's recipe data..."
        or "Recipe data is not ready. Reopen your profession to retry."
end
function A.AutoRecipeImportTick()
    local p, api = A.Profession, C_TradeSkillUI or {}
    local s = p.recipeSync
    if not s or not s.due or GetTime() < s.due then return end
    s.due = nil
    if not p.recipeWindowOpen or s.state ~= A.FeatureState() or s.scope ~= A.Market.scope or foreignProfession() then
        A.CancelRecipeImportSync(false); return
    end
    local name, id, info = currentProfession()
    if not name or call(api.IsDataSourceChanging) then retryImport(s); return end
    local ids, count = recipeSnapshot(api)
    if count == 0 and (#ids == 0 or not api.GetRecipeSchematic) then retryImport(s); return end
    local signature = recipeSignature(name, id, info, ids)
    if signature and signature == s.signature and not s.force then
        A.craftingStatus = s.status or "Known recipes are up to date."; return
    end
    A.ImportRecipes(s, ids, count)
end
function A.ImportRecipes(sync, preparedIDs, preparedCount)
    local state, imported, skipped = A.FeatureState(), 0, 0
    if A.Profession then A.Profession.importJob = nil end
    if foreignProfession() then A.craftingStatus = "Open your own profession; linked, guild and NPC recipes are not imported."; return 0 end
    local api=C_TradeSkillUI or {}
    if call(api.IsDataSourceChanging) then A.craftingStatus="Waiting for your profession's recipe data. Import again when it finishes loading.";return 0 end
    local profession,professionID,professionInfo=currentProfession()
    local ids, count = preparedIDs, preparedCount
    if count == nil then ids, count = recipeSnapshot(api) end
    sync = sync or A.Profession and A.Profession.recipeSync
    if sync then sync.due, sync.checkAgain, sync.force = nil, nil, nil end
    local signature = recipeSignature(profession, professionID, professionInfo, ids)
    local unresolved = count == 0 and #ids == 0
    if A.Profession then A.Profession.metadata, A.Profession.catalogue = nil, nil end
    local function save(recipe)
        if recipe.itemID then
            if #recipe.reagents == 0 or not validQuantity(recipe.output) then recipe.incomplete = true end
            recipe.key, recipe.ambiguous = A.KeyForLink(recipe.link or recipe.itemID)
            recipe.profession, recipe.professionID, recipe.ownerVerified = profession, professionID, true
            recipe.at = time(); state.recipes[tostring(recipe.id)] = recipe; imported = imported + 1
            if A.Profession then A.Profession:Observe(recipe, recipe.clientInfo, recipe.legacyIndex); recipe.clientInfo = nil end
        else
            skipped = skipped + 1
            if A.Profession then
                recipe.profession, recipe.professionID, recipe.ownerVerified, recipe.at = profession, professionID, true, time()
                recipe.service = true; recipe.key = A.BasicKey(0)
                A.Profession:Observe(recipe, recipe.clientInfo, recipe.legacyIndex); recipe.clientInfo = nil
            end
        end
    end
    local function finish()
        A.craftingStatus = imported > 0 and (imported .. " learned item recipes imported" .. (profession and (" from " .. profession) or "") .. "; " .. skipped .. " service / non-item recipes catalogued.")
            or skipped > 0 and (skipped .. " service recipes catalogued in Professions > Services.")
            or "Open your own crafting profession and expand its recipe categories, then import again."
        A.recipeRevision = (A.recipeRevision or 0) + 1; A.craftCache = nil
        if A.Profession then A.Profession:ImportFinished() end
        if sync and A.Profession.recipeSync == sync then
            sync.signature = not unresolved and signature or nil
            if not unresolved then sync.status = A.craftingStatus end
            if unresolved then retryImport(sync)
            elseif sync.checkAgain or sync.force then sync.due = GetTime() + .2 end
            sync.checkAgain = nil
        end
    end
    if count > 0 and GetTradeSkillInfo and GetTradeSkillItemLink then
        for index = 1, count do
            local name, kind = GetTradeSkillInfo(index)
            if name and kind and kind ~= "header" and kind ~= "subheader" and kind ~= "unlearned" and kind ~= "unavailable" then
                local link = GetTradeSkillItemLink(index)
                local recipeLink = GetTradeSkillRecipeLink and GetTradeSkillRecipeLink(index)
                local low, high = 1, 1
                if GetTradeSkillNumMade then low, high = GetTradeSkillNumMade(index) end
                local recipe = {id = recipeLink or link or name, name = name, itemID = A.ItemID(link), link = link,
                    output = ((low or 1) + (high or low or 1)) / 2, minimumOutput = low or 1, reagents = {}, legacyIndex = index,
                    difficulty = ({optimal = 0, medium = 1, easy = 2, trivial = 3})[kind]}
                for slot = 1, call(GetTradeSkillNumReagents, index) or 0 do
                    local reagentName, _, quantity = GetTradeSkillReagentInfo(index, slot)
                    local reagentLink = GetTradeSkillReagentItemLink(index, slot)
                    local id = A.ItemID(reagentLink)
                    if not id or not validQuantity(quantity) then recipe.incomplete = true
                    else recipe.reagents[#recipe.reagents + 1] = {id = id, name = reagentName, quantity = quantity} end
                end
                if recipe.id then save(recipe) end
            elseif kind == "unlearned" then
                local id = call(GetTradeSkillRecipeLink, index) or call(GetTradeSkillItemLink, index) or name
                if id then A.MarkRecipeUnlearned(state,id) end
            end
        end
    elseif api.GetRecipeSchematic and (api.GetAllRecipeIDs or api.GetFilteredRecipeIDs) then
        -- Some client builds expose the full-list function before its data is
        -- ready. Fall back to the open profession's visible recipe IDs.
        local function visit(id)
            local info = call(api.GetRecipeInfo, id)
            if info and info.learned == true then
                local recipe = A.ReadClientRecipe(id, info)
                -- An uncached schematic is not a service recipe. Leave any
                -- previously imported data intact and retry after loading.
                if not recipe then unresolved = true; return end
                save(recipe)
            elseif info and info.learned == false then
                A.MarkRecipeUnlearned(state,id)
            else
                unresolved = true
            end
        end
        for i = 1, math.min(20, #ids) do visit(ids[i]) end
        if #ids > 20 and A.Profession then
            local job = {index = 21, ids = ids, profession = profession, state = state}
            job.tick = function()
                local name = currentProfession()
                local changedState = A.FeatureState() ~= state or sync and sync.scope ~= A.Market.scope
                if foreignProfession() or call(api.IsDataSourceChanging) or changedState or name ~= profession then
                    A.CancelRecipeImportSync(false)
                    if not changedState and A.Profession.recipeWindowOpen then A.QueueRecipeImport("TRADE_SKILL_DATA_SOURCE_CHANGED") end
                    A.craftingStatus = "Profession changed; waiting for recipe data."; return
                end
                for _ = 1, 20 do
                    local id = ids[job.index]
                    if not id then A.Profession.importJob = nil; finish(); return end
                    visit(id); job.index = job.index + 1
                end
                A.recipeRevision = (A.recipeRevision or 0) + 1; A.craftCache = nil
                A.craftingStatus = "Importing recipes: " .. math.min(#ids, job.index - 1) .. " / " .. #ids
            end
            A.Profession.importJob = job
            A.craftingStatus = "Importing recipes: 20 / " .. #ids
            return imported
        end
    end
    finish()
    return imported
end
function A.CraftQuote(recipe, crafts, materialsOnly, preparedItem)
    crafts = crafts or 1
    if not recipe or not validQuantity(crafts) or crafts ~= math.floor(crafts) or crafts > 10000 then return end
    local check, plan
    if not materialsOnly and A.CraftCandidateContext then check,plan=A.CraftCandidateContext(recipe) end
    local outputKey = plan and plan.outputKey or recipe.key
    local outputUnclear = recipe.ambiguous or plan and plan.outputAmbiguous
    -- Excluded candidates were never checked live. Compare them using the
    -- source scan, so an older observed price cannot revive a ruled-out profit.
    local scanOnly = A.craftUseScanOnly and not plan or plan and plan.excluded
    local output = materialsOnly and {} or A.MarketEstimate(outputKey, scanOnly)
    outputKey=output.key or outputKey;outputUnclear=outputUnclear or output.ambiguous
    local quote = {recipe = recipe, key = outputKey, name = recipe.name, link = recipe.link, quantity = (validQuantity(recipe.output) and recipe.output or 0) * crafts,
        cost = 0, missing = {}, materials = {}, stale = false, partial = false, seen = recipe.at, incomplete = recipe.incomplete,
        crafts = crafts, stockCrafts = math.huge, priceAt = nil, scanOnly = scanOnly or nil}
    local combined, order = {}, {}
    for _, reagent in ipairs(recipe.reagents or {}) do
        if not reagent.id or not validQuantity(reagent.quantity) then quote.incomplete = true
        else
            if not combined[reagent.id] then combined[reagent.id] = {id = reagent.id, name = reagent.name, quantity = 0}; order[#order + 1] = reagent.id end
            combined[reagent.id].quantity = combined[reagent.id].quantity + reagent.quantity
        end
    end
    if #order == 0 or not validQuantity(recipe.output) then quote.incomplete = true end
    for _, id in ipairs(order) do
        local reagent = combined[id]
        local key, ambiguous = A.BasicKey(reagent.id), false
        if plan and plan.reagentKeys[reagent.id] then key,ambiguous=plan.reagentKeys[reagent.id],plan.ambiguousReagents[reagent.id] end
        local stats = A.MarketEstimate(key, not materialsOnly and scanOnly)
        key=stats.key or key;ambiguous=ambiguous or stats.ambiguous
        local price = not ambiguous and stats.price
        local required = reagent.quantity * crafts
        local owned = A.InventoryCount(key, A.Option("includeAlts"))
        quote.stockCrafts = math.min(quote.stockCrafts, math.floor(owned / reagent.quantity))
        if owned < required then quote.missing[#quote.missing + 1] = {key = key, name = reagent.name or A.ResolveName(key), quantity = required - owned, maximum = price and math.ceil(price) or 0} end
        quote.materials[#quote.materials + 1] = {key = key, name = reagent.name, quantity = required, price = price, cost = price and price * required, owned = owned,
            priceAt=stats.at,complete=stats.complete,savedEstimate=stats.savedEstimate,starting=stats.starting}
        quote.savedEstimate=quote.savedEstimate or stats.savedEstimate
        quote.historical=quote.historical or stats.historical
        quote.starting=quote.starting or stats.mayBeBid
        quote.loadingPrices=quote.loadingPrices or stats.pending
        if not price then quote.incomplete = true
        else quote.cost = quote.cost + price * required; quote.stale = quote.stale or stats.stale end
        quote.partial = quote.partial or stats.partial
        if stats.at then quote.priceAt = math.min(quote.priceAt or stats.at, stats.at) end
    end
    if quote.stockCrafts == math.huge then quote.stockCrafts = 0 end
    -- Craft-to-DE consumes the output rather than selling it. Its ingredient
    -- costs must not depend on an output ask or an AH-resale shortlist.
    if materialsOnly then
        if quote.incomplete then quote.cost = nil end
        return quote
    end
    quote.outputQuote=output
    quote.savedEstimate=quote.savedEstimate or output.savedEstimate
    quote.historical=quote.historical or output.historical
    quote.starting=quote.starting or output.mayBeBid
    quote.loadingPrices=quote.loadingPrices or output.pending
    quote.stale = quote.stale or output.stale
    quote.partial = quote.partial or output.partial
    if output.at then quote.priceAt = math.min(quote.priceAt or output.at, output.at) end
    local item = preparedItem or A.ReadItem(recipe.link, recipe.itemID)
    quote.requiredLevel=item and item.requiredLevel
    quote.loading, quote.bound = not item, item and item.bindType == 1
    -- Only the estimated sale price changes. Keep the original observation
    -- intact for the tooltip, material purchases and other market views.
    quote.price = not outputUnclear and output.price or nil
    if quote.price and A.Option("craftSafePrices") then
        quote.price,quote.historyPending=A.HistoryCappedPrice(recipe.itemID,quote.price,true)
        quote.capped=quote.price<output.price
    end
    if quote.price and not quote.incomplete and not quote.loading and not quote.bound then
        local gross = quote.price * quote.quantity
        quote.cutRate = A.db.settings.cut
        quote.proceeds = math.floor(gross * (100 - quote.cutRate) / 100)
        quote.saleFee = math.floor(gross) - quote.proceeds
        quote.profit = quote.proceeds - quote.cost
        quote.roi = quote.cost > 0 and quote.profit / quote.cost * 100 or nil
    end
    quote.status = quote.loadingPrices and "Preparing saved market" or quote.incomplete and "Missing prices / recipe data" or quote.loading and "Loading output item"
        or quote.bound and "Binds on pickup" or outputUnclear and "Output variant unclear" or not quote.price and "Output not priced"
        or quote.historyPending and "Safe price pending history" or quote.historical and "Historical estimate; check live prices" or quote.stale and "Stale estimates" or quote.partial and "Partial scan prices"
        or quote.starting and "Saved starting ask; may be a bid" or quote.savedEstimate and "Saved market estimate" or "Estimate before lost deposits"
    if plan then
        if plan.excluded then quote.status=quote.status .. " | Not checked live"
        else
            for _,key in ipairs(plan.keys) do
                if check.results[A.Key(key)]~="ok" then
                    quote.profit,quote.roi=nil,nil;quote.incomplete=true
                    quote.status=A.Market.sequence==check and "Checking recipe prices" or "Price check incomplete; refresh recipe prices"
                    break
                end
            end
        end
    end
    if quote.incomplete then quote.cost = nil end
    return quote
end
-- Depth books are replaced on every successful item check. Reuse their
-- cumulative quantities when the player edits the requested batch size.
local batchBooks=setmetatable({}, {__mode="k"})
local function batchBook(book,needed)
    local whole=not book.commodity and not book.individualListings
    if whole and not book.lots then return end
    local index=batchBooks[book] or {whole=whole,units=0,total=0}
    local levels=whole and book.lots or book.levels
    while index.units<needed and #index<#levels do
        local level=levels[#index+1]
        index.units=index.units+level.quantity
        index.total=index.total+(whole and level.total or level.quantity*level.price)
        index[#index+1]={units=index.units,total=index.total,price=level.price}
    end
    batchBooks[book]=index
    return index
end
local function materialCost(material,crafts)
    local units=crafts*material.perCraft
    if units==0 then return 0 end
    local index=material.depth
    if not index then return material.price*units end
    local lo,hi=1,#index
    while lo<hi do
        local mid=math.floor((lo+hi)/2)
        if index[mid].units<units then lo=mid+1 else hi=mid end
    end
    local level=index[lo]
    return index.whole and level.total or level.total-(level.units-units)*level.price
end
function A.CraftBatchMargin(recipe,target)
    local crafts,yield=A.CraftsForItems(recipe,target)
    if not crafts then return nil,yield end
    local quote=A.CraftQuote(recipe,crafts)
    if not quote or quote.profit==nil then return nil,quote and quote.status end
    local batch={crafts=crafts,output=crafts*yield,available=crafts,cutRate=quote.cutRate,
        starting=quote.outputQuote and quote.outputQuote.mayBeBid,historical=quote.historical,
        capped=quote.capped,historyPending=quote.historyPending}
    for _,m in ipairs(quote.materials) do
        m.perCraft=m.quantity/crafts
        local book=A.Market:ShoppingDepth(m.key)
        if book and book.at>=(m.priceAt or 0) then
            m.depth=batchBook(book,m.quantity)
            if not m.depth then batch.unknownLots=true;return batch end
            batch.available=math.min(batch.available,math.floor(m.depth.units/m.perCraft))
            batch.whole=batch.whole or m.depth.whole
        else batch.estimate=true end
    end
    local function cost(n)
        local sum=0
        for _,m in ipairs(quote.materials) do sum=sum+materialCost(m,n) end
        return sum
    end
    local gross=quote.price*yield
    local net=gross*(100-quote.cutRate)/100
    if batch.available==crafts then
        batch.cost=math.ceil(cost(crafts))
        batch.proceeds=math.floor(gross*crafts*(100-quote.cutRate)/100)
        batch.profit=batch.proceeds-batch.cost
        batch.saleFee=math.floor(gross*crafts)-batch.proceeds
    end
    -- Divisible, ordered tiers have non-decreasing marginal material cost.
    -- Whole lots can fund several subsequent crafts, so have no such cutoff.
    if not batch.estimate and not batch.whole then
        local lo,hi=0,batch.available
        while lo<hi do
            local mid=math.ceil((lo+hi)/2)
            if math.floor(net)>cost(mid)-cost(mid-1) then lo=mid else hi=mid-1 end
        end
        batch.profitable=lo
    end
    return batch
end
function A.RefreshCraftPrices(recipe)
    local M = A.Market
    if not M:Ready() then return end
    A.craftUseScanOnly=nil
    if not recipe then A.craftSelectedReport=nil;return A.StartCraftCandidates() end
    -- A deliberate selected-recipe check can override a previous shortlist.
    local old=A.craftCandidateReport
    if old and old.plans then
        old.plans[recipe]=nil
        if old.planTokens then old.planTokens[recipeToken(recipe)]=nil end
        A.craftRefreshRevision=(A.craftRefreshRevision or 0)+1
    end
    local entries, added = {}, {}
    local outputKey,ambiguous,marketIndex=A.SavedMarketKey(recipe.key)
    if marketIndex and not marketIndex.ready then M:Status("Preparing saved market locally. Try the selected price check when it finishes.");return end
    local plan={outputKey=outputKey,outputAmbiguous=ambiguous,keys=entries,reagentKeys={},ambiguousReagents={}}
    local function add(key)
        if key and not added[A.Key(key)] then entries[#entries + 1] = key; added[A.Key(key)] = true end
    end
    local function addRecipe(r)
        add(outputKey)
        for _, reagent in ipairs(r.reagents) do if reagent.id then
            local key,unclear=A.SavedMarketKey(A.BasicKey(reagent.id));ambiguous=ambiguous or unclear
            plan.reagentKeys[reagent.id],plan.ambiguousReagents[reagent.id]=key,unclear;add(key)
        end end
    end
    addRecipe(recipe)
    if ambiguous then M:Status("Recipe or material variant is unclear. Import the exact recipe or update market before checking prices.");return end
    if #entries == 0 then M:Status("Open your own crafting profession to import its learned recipes first."); return end
    local state=A.FeatureState()
    local sequence={entries=entries,failures=0,crafting=true,plans={[recipe]=plan},planTokens={[recipeToken(recipe)]=plan},results={},state=state,scope=M.scope,
        source=A.LatestMarketRecord(),recipeRevision=A.recipeRevision or 0,minimum=tonumber(state.filters.craftMinimum) or 0,
        profession=state.filters.craftProfession,cut=A.db.settings.cut,access=state.filters.craftAccess,query=state.filters.crafting,
        catalogueRevision=A.Profession:DECatalogueRevision()}
    for _,key in ipairs(entries) do sequence.results[A.Key(key)]="pending" end
    A.craftSelectedReport=sequence;A.craftCache=nil;A.craftRefreshRevision=(A.craftRefreshRevision or 0)+1
    M:StartSequence(sequence, function(key, sequence)
        M:Search(key, function(result)
            if M.sequence ~= sequence then return end
            if not result then sequence.failures = sequence.failures + 1 end
            sequence.results[A.Key(key)]=result and "ok" or "failed"
            A.craftCache=nil;A.craftRefreshRevision=(A.craftRefreshRevision or 0)+1
            M:AdvanceSequence(sequence)
        end, true)
    end, function(sequence)
        A.craftCache = nil
        M:Status("Recipe price check finished; " .. sequence.failures .. " unavailable queries. Costs use the latest saved unit quotes.")
    end)
end

function A.RefreshLearnedCraftPrices()
    if not A.Market:Ready() then return end
    if A.Profession.importJob then A.Market:Status("Wait for the profession import to finish, then refresh recipes.");return end
    -- Refresh the shared catalogue in pages, not one throttled search for
    -- every output and reagent. Exact listing checks remain an explicit
    -- selected-recipe action; catalogue asks retain their estimate flags.
    A.Scanner:Start("summary")
    if not A.Scanner:Busy() then A.Market:Status(A.status);return end
    A.craftUseScanOnly,A.craftSelectedReport,A.craftCandidateReport=nil,nil,nil
    A.craftCache=nil;A.craftRefreshRevision=(A.craftRefreshRevision or 0)+1
    A.Market.status=nil
    if A.suite then A.RefreshSuite() end
    return true
end

local function craftChanged()
    A.craftCache=nil;A.craftRefreshRevision=(A.craftRefreshRevision or 0)+1
end
local function candidateContextValid(s)
    if not s then return false end
    local state=A.FeatureState()
    local _,rangeKey
    if s.craftCandidates then _,rangeKey=A.Profession:RecipeFilters("Crafting") end
    return s and s.state==state and s.scope==A.Market.scope and s.recipeRevision==(A.recipeRevision or 0)
        and (s.minimum==(tonumber(state.filters.craftMinimum) or 0) and s.profession==state.filters.craftProfession
            and (s~=A.Market.sequence or s.access==state.filters.craftAccess and s.query==state.filters.crafting)
            and (not s.craftCandidates or s.rangeKey==rangeKey))
        and (not s.craftCandidates or s.phase=="queries" or s.catalogueRevision==A.Profession:DECatalogueRevision())
        and s.cut==A.db.settings.cut and A.LatestMarketRecord()==s.source
end
function A.CraftCandidateContext(recipe)
    local function plan(s)
        return s.plans[recipe] or s.planTokens and s.planTokens[recipeToken(recipe)]
    end
    local selected=A.craftSelectedReport
    if candidateContextValid(selected) and plan(selected) then return selected,plan(selected) end
    local s=A.craftCandidateReport
    if candidateContextValid(s) then return s,plan(s) end
end

local function candidateKey(s,key)
    if not key then return nil,true end
    local found=s.byItem[key.itemID..":"..(key.itemSuffix or 0)]
    if (key.itemLevel or 0)==0 and found==false then return A.Market.CopyKey(key),true end
    if s.byKey[A.Key(key)] then return A.Market.CopyKey(key),false end
    -- Only an unspecified item level can be resolved from a unique market key.
    if (key.itemLevel or 0)==0 and (key.battlePetSpeciesID or 0)==0 and found and found~=false then
        return A.Market.CopyKey(found),false
    end
    return A.Market.CopyKey(key),found==false
end
local function candidateQuote(s,key)
    if not key then return end
    local k=A.Key(key);local cached=s.quotes[k]
    if cached~=nil then return cached or nil end
    local row=s.byKey[k];local quote
    local function price(n)return type(n)=="number" and n==n and n>0 and n<1e14 end
    if row and row.quantity~=0 then
        if row.checked then
            if price(row.price) then quote={value=row.price,unit=true} end
        elseif price(row.browsePrice) then
            local info=C_AuctionHouse.GetItemKeyInfo(key)
            if row.commodity or info and info.isCommodity then quote={value=row.browsePrice,unit=true}
            else
                local maxStack=select(8,C_Item.GetItemInfo(row.link or key.itemID))
                -- A non-commodity starting price can be a bid or stack total.
                -- Dividing by the largest stack gives only an ingredient cost
                -- lower bound; it must never become assumed sale proceeds.
                if validQuantity(maxStack) then quote={value=row.browsePrice/maxStack,unit=false} end
            end
        end
    end
    s.quotes[k]=quote or false;return quote
end
local function screenRecipe(s,r,entry)
    s.learned=s.learned+1
    local item=A.ReadItem(r.link,r.itemID)
    if r.incomplete or r.disabled or r.service or not r.key or not validQuantity(r.output) or #(r.reagents or {})==0 or item and item.bindType==1 then
        s.unsupported=s.unsupported+1;return
    end
    local outputKey,ambiguous=candidateKey(s,r.key)
    local plan={outputKey=outputKey,outputAmbiguous=ambiguous or r.ambiguous,keys={outputKey},reagentKeys={},ambiguousReagents={}}
    local output=candidateQuote(s,outputKey)
    local uncertain=not item or r.ambiguous or ambiguous or not output or not output.unit
    local cost=0
    for _,reagent in ipairs(r.reagents) do
        if not reagent.id or not validQuantity(reagent.quantity) then s.unsupported=s.unsupported+1;return end
        local key,unclear=candidateKey(s,A.BasicKey(reagent.id))
        plan.reagentKeys[reagent.id],plan.ambiguousReagents[reagent.id]=key,unclear
        plan.keys[#plan.keys+1]=key
        local quote=candidateQuote(s,key)
        if unclear or not quote then uncertain=true else cost=cost+quote.value*reagent.quantity end
    end
    local profit=not uncertain and math.floor(output.value*r.output*(1-s.cut/100))-cost or nil
    -- An all-profession catalogue contains thousands of unpriced possibilities.
    -- Only saved positive estimates from outside this character are verified;
    -- the selected-price action remains available for deliberate exceptions.
    if entry and not entry.currentRecipe and uncertain then s.unpriced=s.unpriced+1;return end
    if profit and (profit<=0 or profit<s.minimum) then
        plan.excluded=true;s.excluded=s.excluded+1
    else
        s.candidates=s.candidates+1
        if uncertain then s.uncertain=s.uncertain+1 end
        for _,key in ipairs(plan.keys) do
            local k=A.Key(key)
            if not s.added[k] then
                s.added[k]=true;s.entries[#s.entries+1]=key;s.results[k]="pending"
                if not C_AuctionHouse.GetItemKeyInfo(key) then A.RequestItemData(key.itemID) end
            end
        end
    end
    s.plans[r]=plan
    s.planTokens[recipeToken(r)]=plan
end
function A.StartCraftCandidates()
    local M=A.Market
    local source=A.LatestMarketRecord()
    if not source then M:Status("Scan market once, then refresh crafting candidates from the saved catalogue.");return end
    local state=A.FeatureState()
    local catalogue=A.Profession:CraftCatalogue()
    local ranges,rangeKey=A.Profession:RecipeFilters("Crafting")
    M.sequence={crafting=true,craftCandidates=true,phase="index",source=source,sourceIndex=1,
        sourceCount=source and A.ArchiveCount(source,"market") or 0,sourceAt=source and (source.meta.completedAt or source.meta.startedAt),
        state=state,scope=M.scope,recipeRevision=A.recipeRevision or 0,profession=state.filters.craftProfession,
        minimum=tonumber(state.filters.craftMinimum) or 0,cut=A.db.settings.cut,access=state.filters.craftAccess,query=state.filters.crafting,
        catalogue=catalogue,catalogueRevision=catalogue.revision,recipeIndex=1,ranges=ranges,rangeKey=rangeKey,
        entries={},added={},byKey={},byItem={},quotes={},plans={},planTokens={},results={},failures=0,
        learned=0,candidates=0,uncertain=0,excluded=0,unsupported=0,unpriced=0,index=0}
    M:Status("Finding crafting candidates in the latest saved market. No new market scan is started.")
end
local function checkCraftKey(key,sequence)
    local M=A.Market
    if not C_AuctionHouse.GetItemKeyInfo(key) and GetTime()<sequence.metadataUntil then
        sequence.keyWait=key;A.RequestItemData(key.itemID);return
    end
    M:Search(key,function(result)
        if M.sequence~=sequence then return end
        sequence.results[A.Key(key)]=result and "ok" or "failed"
        if not result then sequence.failures=sequence.failures+1 end
        craftChanged();M:AdvanceSequence(sequence)
    end,true)
end
function A.CraftCandidateTick(s)
    local M=A.Market
    if M.sequence~=s then return end
    if not candidateContextValid(s) then M:Stop("Crafting setup or source market changed. Refresh candidates again.");return end
    if s.phase=="queries" then
        if s.keyWait then
            if C_AuctionHouse.GetItemKeyInfo(s.keyWait) or GetTime()>=s.metadataUntil then
                local key=s.keyWait;s.keyWait=nil;checkCraftKey(key,s)
            else A.RequestItemData(s.keyWait.itemID) end
        end
        return
    end
    local budget=A.WorkBudget(150,2)
    while budget() do
        if s.phase=="index" then
            local row=A.ArchiveRow(s.source,"market",s.sourceIndex)
            if row then
                s.byKey[A.Key(row.key)]=row
                local k=row.key.itemID..":"..(row.key.itemSuffix or 0);local old=s.byItem[k]
                if old==nil then s.byItem[k]=row.key elseif old~=false and A.Key(old)~=A.Key(row.key) then s.byItem[k]=false end
                s.sourceIndex=s.sourceIndex+1
            else s.phase="catalogue" end
        elseif s.phase=="catalogue" then
            if s.catalogue.phase=="ready" or A.Profession:DECatalogueStep(s.catalogue) then s.phase="recipes" end
        else
            local entry=s.catalogue.entries[s.recipeIndex];s.recipeIndex=s.recipeIndex+1
            if not entry then
                s.phase="queries";s.metadataUntil=GetTime()+20;A.craftCandidateReport=s;craftChanged()
                -- The report owns just the plans/provenance after preparation.
                s.byKey,s.byItem,s.quotes,s.added=nil,nil,nil,nil
                M:StartSequence(s,checkCraftKey,function(sequence)
                    craftChanged()
                    if sequence.learned==0 then
                        M:Status("No recipes match the profession, access, search and level/skill filters.");return
                    end
                    M:Status(string.format("Crafting check: %d candidates (%d uncertain), %d ruled out, %d unsupported, %d unpriced catalogue recipes skipped; %d item checks, %d unavailable. Source: %s%s.",
                        sequence.candidates,sequence.uncertain,sequence.excluded,sequence.unsupported,sequence.unpriced,#sequence.entries,sequence.failures,
                        sequence.source.meta.complete and "" or "partial / ",A.PriceAge(sequence.sourceAt)))
                end)
                return
            end
            local r=entry.recipe;local query=(s.query or ""):lower()
            if A.Profession:CraftAccessMatches(entry,s.access) and (not s.profession or s.profession==(r.profession or "Imported recipes"))
                and (query=="" or (r.name or ""):lower():find(query,1,true) or (r.profession or ""):lower():find(query,1,true)
                    or tostring(r.itemID)==query or tostring(r.id)==query or tostring(entry.spellID)==query)
                and A.Profession:RecipeMatchesRange(entry,s.ranges) then screenRecipe(s,r,entry) end
        end
    end
end
function A.CraftCandidateProgress()
    local s=A.Market.sequence
    if not s or not s.craftCandidates then return end
    if s.phase=="index" then return math.min(1,(s.sourceIndex-1)/math.max(1,s.sourceCount)),"Reading saved market for crafting...",false end
    if s.phase=="catalogue" then return 0,"Reading built-in and imported recipes locally...",true end
    if s.phase=="recipes" then return 0,string.format("Screening recipes: %d | %d candidates",s.learned,s.candidates),true end
    if s.keyWait then return 0,"Loading crafting item details: "..math.max(0,math.ceil(s.metadataUntil-GetTime())).."s remaining",true end
    local completed=math.min(#s.entries,math.max(0,s.index-1))
    return completed/math.max(1,#s.entries),string.format("Crafting candidate prices: %d / %d | %d unavailable",completed,#s.entries,s.failures),false
end
function A.ShopRecipe(recipe, crafts)
    if not recipe or not crafts or crafts < 1 or crafts > 10000 or crafts ~= math.floor(crafts) then return false end
    local quote = A.CraftQuote(recipe, crafts)
    if recipe.incomplete then A.Market:Status("Recipe data is incomplete; reopen the profession and import again."); return false end
    A.db.lists["Crafting reagents"] = quote.missing
    A.homeWatchRevision=(A.homeWatchRevision or 0)+1
    A.Market.listName = "Crafting reagents"
    A.OpenSuite("Shopping")
    A.suite.listName:SetText("Crafting reagents")
    A.Market.rows, A.Market.view = quote.missing, "saved"
    A.Market:Status(#quote.missing .. " missing reagents added. Check list prices before buying; owned reagents still count toward crafting cost.")
    return true
end
