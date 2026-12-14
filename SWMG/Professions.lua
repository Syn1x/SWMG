local _, A = ...
local P = {revision = 0}
A.Profession = P
function P.Call(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, a, b, c, d, e, f = pcall(fn, ...)
    if ok then return a, b, c, d, e, f end
end
function P.Whole(n, low, high)
    return type(n) == "number" and n == n and n >= (low or 0) and n <= (high or 10000) and n == math.floor(n)
end
local function recipeSpellID(recipe)
    return tonumber(recipe.spellID) or tonumber(recipe.id) or tonumber(tostring(recipe.id):match("enchant:(%d+)"))
        or tonumber(tostring(recipe.id):match("spell:(%d+)"))
end
P.RecipeSpellID = recipeSpellID
local function positive(n)
    return type(n)=="number" and n>0 and n<math.huge
end
local function baseCooldown(recipe)
    local id=recipeSpellID(recipe)
    -- The first return is the spell's own cooldown. The second is the GCD.
    local ms=id and P.Call(GetSpellBaseCooldown,id)
    return not (issecretvalue and issecretvalue(ms)) and positive(ms)
end
local function provenCooldown(cd)
    return cd and (cd.hasCooldown==true or cd.readyAt>cd.at or positive(cd.maxCharges))
end
local checkedCooldowns=setmetatable({}, {__mode="k"})
local function cleanSavedCooldowns(s)
    if not s.cooldowns or checkedCooldowns[s.cooldowns] then return end
    for key,cd in pairs(s.cooldowns) do
        local recipe=s.recipes and s.recipes[key]
        if type(cd)=="table" and type(cd.at)=="number" and type(cd.readyAt)=="number"
            and (provenCooldown(cd) or recipe and recipe.ownerVerified and baseCooldown(recipe)) then
            cd.hasCooldown=true
        else
            s.cooldowns[key]=nil
        end
    end
    checkedCooldowns[s.cooldowns]=true
end
function P:State()
    local s = A.FeatureState()
    for _, field in ipairs({"recipeBook", "professionInfo", "cooldowns", "craftRestock", "sellGroups", "vendorQuotes", "recipeNotes", "serviceLog", "gatherSessions"}) do
        if type(s[field]) ~= "table" then s[field] = {} end
    end
    cleanSavedCooldowns(s)
    s.characterName = P.Call(UnitName, "player") or s.characterName or "Current character"
    s.interface = select(4, GetBuildInfo())
    return s
end
function P:Changed()
    self.revision = self.revision + 1; self.viewCache = nil
    -- Its revision invalidates the quote cache. Retain completed rows while
    -- the bounded worker prepares their replacement, avoiding blank tab returns.
end
function P:SameMarket(scope, state)
    return state.interface == select(4, GetBuildInfo()) and A.SameMarketScope(scope)
end
function P:KnownRecipe(id)
    local r = self:State().recipes[tostring(id)]
    return r and r.ownerVerified and r
end
function P:QueueMetadata(recipe)
    self.metadata = self.metadata or {head = 1, rows = {}, seen = {}}
    local q = self.metadata; q.seen = q.seen or {}
    if not q.seen[tostring(recipe.id)] then q.rows[#q.rows + 1] = recipe; q.seen[tostring(recipe.id)] = true end
end
function P:Observe(recipe, info, index)
    local s = self:State()
    recipe.spellID = recipeSpellID(recipe)
    recipe.legacyIndex = index
    recipe.difficulty = info and info.relativeDifficulty or recipe.difficulty
    recipe.skillUps = info and info.numSkillUps or 1
    recipe.canSkillUp = info and info.canSkillUp
    recipe.disabled = info and info.disabled or false
    recipe.disabledReason = info and info.disabledReason
    recipe.categoryID = info and info.categoryID
    recipe.learned = recipe.ownerVerified == true
    local old = s.recipeBook[tostring(recipe.id)]
    recipe.favorite = old and old.favorite or info and info.favorite or false
    recipe.source = old and old.source
    s.recipeBook[tostring(recipe.id)] = recipe
    self:QueueMetadata(recipe)
end
function P:ImportFinished()
    local s, api = self:State(), C_TradeSkillUI or {}
    local name,id,info=A.CurrentCraftingProfession()
    local _,rank,maximum=P.Call(GetTradeSkillLine)
    if info then rank,maximum=info.skillLevel,info.maxSkillLevel end
    if name then
        s.professionInfo[name] = {name = name, rank = rank, maximum = maximum, id = id, at = time()}
        self.currentProfession = name
    end
    -- Learned imports already supplied their full reagent data. The remaining
    -- client catalogue is inspected incrementally, without changing its filters.
    local ids = P.Call(api.GetAllRecipeIDs)
    if type(ids) == "table" then self.catalogue = {ids = ids, index = 1, profession = name, info = info} end
    self:Changed()
end
function P:ReadUnknown(id, profession)
    local api, s = C_TradeSkillUI or {}, self:State()
    local info = P.Call(api.GetRecipeInfo, id)
    if not info or info.learned == true then return end
    local recipe = {id = id, spellID = id, name = info.name, profession = profession, ownerVerified = false,
        itemID = A.ItemID(P.Call(api.GetRecipeItemLink, id)), link = P.Call(api.GetRecipeItemLink, id), at = time(), reagents = {}}
    local schematic = P.Call(api.GetRecipeSchematic, id, false)
    if schematic then
        recipe.itemID = recipe.itemID or schematic.outputItemID
        recipe.output = ((schematic.quantityMin or 1) + (schematic.quantityMax or schematic.quantityMin or 1)) / 2
        recipe.minimumOutput = schematic.quantityMin
        for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
            if (slot.quantityRequired or 0) > 0 then
                if #(slot.reagents or {}) == 1 then recipe.reagents[#recipe.reagents + 1] = {id = slot.reagents[1].itemID, quantity = slot.quantityRequired}
                else recipe.incomplete = true end
            end
        end
    end
    recipe.key = recipe.itemID and A.KeyForLink(recipe.link or recipe.itemID) or A.BasicKey(0)
    recipe.incomplete = recipe.incomplete or not schematic or #recipe.reagents == 0
    self:Observe(recipe, info)
end
local function observeCooldown(s,r,api)
    if not r.ownerVerified then return end
    local fn, arg=api.GetRecipeCooldown,r.spellID
    if r.legacyIndex and type(GetTradeSkillCooldown)=="function" then
        -- A legacy index can move when a profession is filtered or reopened.
        local index=r.legacyIndex
        local identity=P.Call(GetTradeSkillRecipeLink,index) or P.Call(GetTradeSkillItemLink,index) or P.Call(GetTradeSkillInfo,index)
        if identity==r.id and A.CurrentCraftingProfession()==r.profession then
            fn,arg=GetTradeSkillCooldown,index
        end
    end
    if type(fn)~="function" or not arg then return end
    local ok,seconds,daily,charges,maxCharges=pcall(fn,arg)
    if not ok or issecretvalue and (issecretvalue(seconds) or issecretvalue(daily) or issecretvalue(charges) or issecretvalue(maxCharges)) then return end
    if seconds~=nil and (type(seconds)~="number" or not (seconds>=0 and seconds<math.huge)) then return end
    local id,now=tostring(r.id),time()
    local previous=s.cooldowns[id]
    local resetsDaily=daily==true or daily==1
    if seconds==nil and not resetsDaily and not positive(maxCharges)
        and (maxCharges==nil or previous and previous.readyAt>now) then return end
    if not (positive(seconds) or resetsDaily or positive(maxCharges) or provenCooldown(previous) or baseCooldown(r)) then
        s.cooldowns[id]=nil
        return
    end
    s.cooldowns[id]={id=r.id,name=r.name,profession=r.profession,at=now,readyAt=now+(seconds or 0),
        charges=charges,maxCharges=maxCharges,hasCooldown=true}
end
function P:MetadataTick()
    local c, q = self.catalogue, self.metadata
    if c then
        for _ = 1, 20 do
            local id = c.ids[c.index]; if not id then self.catalogue = nil; break end
            c.index = c.index + 1; self:ReadUnknown(id, c.profession)
        end
    end
    q = self.metadata
    if not q then return end
    local api, s = C_TradeSkillUI or {}, self:State()
    local ownBook=A.CanReadOwnRecipes()
    for _ = 1, 20 do
        local r = q.rows[q.head]; if not r then self.metadata = nil; break end
        q.head = q.head + 1
        if q.seen then q.seen[tostring(r.id)] = nil end
        if r.spellID then
            r.source = P.Call(api.GetRecipeSourceText, r.spellID) or r.source
            local req = P.Call(api.GetRecipeRequirements, r.spellID)
            if type(req) == "table" then
                r.requirements = {}; for _, item in ipairs(req) do r.requirements[#r.requirements + 1] = item.name end
            end
        end
        if ownBook then observeCooldown(s,r,api) end
    end
    if self.metadata == q and q.head > 100 and q.head > #q.rows / 2 then
        local pending = {}; for i = q.head, #q.rows do pending[#pending + 1] = q.rows[i] end
        q.rows, q.head = pending, 1
    end
    self:Changed()
end
function P:RecipeRows(query, mode)
    local result, s = {}, self:State(); query = (query or ""):lower()
    local cache = self.recipeViewCache
    if cache and cache.state == s and cache.revision == self.revision and cache.recipes == A.recipeRevision and cache.query == query and cache.mode == mode then return cache.rows end
    for _, r in pairs(s.recipeBook) do
        local own = s.recipes[tostring(r.id)]
        local learned = own and own.ownerVerified == true or r.service and r.ownerVerified == true or false
        if (mode ~= "Learned" or learned) and (mode ~= "Missing" or not learned) and (mode ~= "Favorites" or r.favorite)
            and (query == "" or (r.name or ""):lower():find(query, 1, true) or tostring(r.itemID) == query or (r.profession or ""):lower():find(query, 1, true)) then
            result[#result + 1] = {key = r.key or A.BasicKey(r.itemID or 0), recipe = r, name = r.name, link = r.link,
                status = learned and "Learned" or "Unlearned", profession = r.profession, favorite = r.favorite}
        end
    end
    table.sort(result, function(a, b) if a.favorite ~= b.favorite then return a.favorite == true end; return (a.name or "") < (b.name or "") end)
    self.recipeViewCache = {state = s, revision = self.revision, recipes = A.recipeRevision, query = query, mode = mode, rows = result}
    return result
end
function P:Crafters(id)
    local names = {}
    for scope, s in pairs(A.db.features or {}) do
        local r = s.recipes and s.recipes[tostring(id)] or s.recipeBook and s.recipeBook[tostring(id)]
        if self:SameMarket(scope, s) and r and r.ownerVerified then names[#names + 1] = s.characterName or "Unvisited character" end
    end
    table.sort(names); return names
end
function P:Returns(recipe, count)
    if not recipe.itemID or not recipe.key then return {status = "Service / no tradeable output"} end
    local q = A.CraftQuote(recipe, count)
    if not q then return {} end
    local item = A.ReadItem(recipe.link, recipe.itemID)
    if not item or not q.cost then return q end
    item.key = recipe.key
    local gross, source, breakdown = A.Value(item, A.MaterialQuotes(), A.db.priceCaps)
    if not recipe.ambiguous and gross then
        q.deNet = math.floor(gross * q.quantity * (1 - A.db.settings.cut / 100) * (1 - A.db.settings.haircut / 100))
        q.deProfit, q.deSource, q.breakdown = q.deNet - q.cost, source, breakdown
    end
    q.vendorNet = (item.vendor or 0) * q.quantity
    q.vendorProfit = q.vendorNet - q.cost
    q.best, q.bestProfit = "Vendor", q.vendorProfit
    for _, choice in ipairs({{"Auction", q.profit}, {"Disenchant", q.deProfit}}) do
        if choice[2] and choice[2] > q.bestProfit then q.best, q.bestProfit = choice[1], choice[2] end
    end
    return q
end
function P:CooldownRows()
    local rows,now = {},time()
    for scope, s in pairs(A.db.features or {}) do
        if self:SameMarket(scope, s) then
            cleanSavedCooldowns(s)
            for _, cd in pairs(s.cooldowns or {}) do
                local recipe = s.recipes and s.recipes[tostring(cd.id)]
                if recipe and recipe.ownerVerified and cd.at >= now - A.HISTORY_SECONDS then
                    local ready = math.max(0, cd.readyAt - now)
                    rows[#rows + 1] = {name = recipe.name or cd.name or tostring(cd.id), recipe = recipe, key = recipe.key or A.BasicKey(0), seconds = ready,
                        character = s.characterName or "Alt", scope = scope, at = cd.at, charges = cd.charges,
                        status = ready == 0 and "Ready (last observed)" or math.ceil(ready / 60) .. "m remaining"}
                end
            end
        end
    end
    table.sort(rows, function(a,b)
        if (a.seconds>0)~=(b.seconds>0) then return a.seconds>0 end
        if a.seconds~=b.seconds then return a.seconds<b.seconds end
        if a.name~=b.name then return a.name<b.name end
        return a.scope<b.scope
    end)
    return rows
end
function P:LevelPlan(profession, target, yellow, green)
    local s = self:State(); local skill = s.professionInfo[profession]
    if not skill or not P.Whole(skill.rank, 0, 1000) or not P.Whole(target, skill.rank + 1, skill.maximum or 1000)
        or not yellow or yellow <= 0 or yellow > 1 or not green or green <= 0 or green > 1 then return nil, "Choose a profession, a higher target within its trained cap, and chances from 1-100%." end
    local candidates = {}
    for _, r in pairs(s.recipes) do
        if r.profession == profession and r.ownerVerified and not r.disabled and r.canSkillUp ~= false then
            local chance = r.difficulty == 0 and 1 or r.difficulty == 1 and yellow or r.difficulty == 2 and green
            local q = A.CraftQuote(r)
            local cd = s.cooldowns[tostring(r.id)]
            if chance and q and q.cost and not r.incomplete and not (cd and cd.readyAt > time()) then
                local ups = math.max(1, r.skillUps or 1)
                candidates[#candidates + 1] = {recipe = r, key = r.key, name = r.name, chance = chance,
                    costPerPoint = q.cost / chance / ups, skillUps = ups, unitCost = q.cost, proceeds = q.proceeds, vendor = self:Returns(r, 1).vendorNet}
            end
        end
    end
    table.sort(candidates, function(a, b) return a.costPerPoint < b.costPerPoint end)
    local result = {rows = candidates, from = skill.rank, target = target, profession = profession,
        note = "Projection at current recipe difficulty; yellow/green chances are your assumptions. Replan after skill-ups or training; future difficulty changes are not known."}
    for _, row in ipairs(candidates) do
        row.crafts = math.ceil((target - skill.rank) / row.skillUps / row.chance)
        row.cost = row.crafts * row.unitCost
        row.resale = row.proceeds and row.crafts * row.proceeds
        row.netCost = row.resale and row.cost - row.resale
    end
    return result
end
function P:SalesMetrics(key, days)
    local summary=A.SalesSummary(days)
    local m=key and summary.metrics[A.Key(key)] or {};m=m or {}
    local sold,sales=m.sold or 0,m.sales or 0
    return {sold=sold,perDay=sold/summary.days,sales=sales,expires=m.expires or 0,cancels=m.cancels or 0,
        oldest=m.oldest,age=m.oldest and math.floor((time()-m.oldest)/86400),
        batch=sales>=3 and math.max(1,math.floor(sold/summary.days*7)) or nil}
end
function P:ResaleRows(query, relistCost)
    query = (query or ""):lower(); relistCost = relistCost or 0
    if not P.Whole(relistCost, 0, 1e12) then return {} end
    local signature = A.AnalyticsRevision() .. ":" .. (A.ledgerRevision or 0) .. ":" .. query .. ":" .. relistCost
    local job = self.resale
    local market,pending=A.SavedMarketRows();if pending then return {} end
    if not job or job.source ~= market or job.signature ~= signature then
        job = {rows = {}, index = 1, source = market, signature = signature, query = query, relistCost = relistCost}
        self.resale = job
    end
    return job.rows, not job.done
end
function P:ResaleTick()
    local job = self.resale; if not job or job.done then return end
    if job.source~=A.SavedMarketRows() then self.resale=nil;return end
    local rows, query, relistCost = job.rows, job.query, job.relistCost
    for _ = 1, 20 do
        local row = job.source[job.index]
        if not row then job.done = true; table.sort(rows, function(a, b) return a.profit > b.profit end); return end
        job.index = job.index + 1
        local quote=A.MarketEstimate(row.key)
        local price=not A.savedMarketIndex and row.checked and row.price or quote.price
        if price and price > 0 and time() - (quote.at or row.seen or 0) < 86400 and A.QualityPrice(row.key,quote.at or row.seen,quote.complete) then
            local name = A.CachedItemName(row.key, row.link, row.name) or tostring(row.key.itemID)
            if query == "" or name:lower():find(query, 1, true) or tostring(row.key.itemID) == query then
                local stats = A.PriceStats(row.key)
                local item = A.ReadItem(row.link, row.key.itemID)
                local vendor = item and item.bindType ~= 1 and item.vendor or nil
                local resale = stats.days >= 3 and stats.median30 and math.floor(stats.median30 * (1 - A.db.settings.cut / 100)) - price - relistCost
                local vp = vendor and vendor - price
                if (resale and resale > 0) or (vp and vp > 0) then
                    rows[#rows + 1] = {key = row.key, link = row.link, name = name, price = price, quantity = row.quantity,savedEstimate=true,
                        profit = math.max(resale or -math.huge, vp or -math.huge), resale = resale, vendorProfit = vp,
                        method = vp and vp > (resale or -math.huge) and "Vendor" or "Resale", metrics = self:SalesMetrics(row.key, 30)}
                end
            end
        end
    end
end
function P:Tick()
    if self.importJob then self.importJob.tick()
    elseif self.recipeSync and self.recipeSync.due then A.AutoRecipeImportTick() end
    self:LearnedRecipeTick()
    self:KnownRecipesTick()
    self:MetadataTick()
    self:ResaleTick()
    if self.craftRun then self:TransactionTick() end
    if time() >= (self.nextReminder or 0) then
        self.nextReminder = time() + 30
        for id, cd in pairs(self:State().cooldowns) do
            if self:KnownRecipe(id) and not self:State().silentCooldowns and cd.readyAt <= time() and cd.readyAt > cd.at and cd.notified ~= cd.readyAt then
                A.Print((cd.name or "Profession cooldown") .. " is ready (from last observed cooldown).")
                cd.notified = cd.readyAt
            end
        end
    end
end
