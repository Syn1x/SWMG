local _, A = ...
local P = A.Profession

-- The bundled snapshot is independent of other addons. Packed records are
-- decoded by bounded page/preload workers. Login checks decode only recipes
-- positively confirmed as learned by this character.
function P:DERecipeSource()
    return type(A.BuiltinRecipes) == "table" and A.BuiltinRecipes or nil
end
-- Profession navigation must not depend on filtered/profitable rows or wait
-- for their worker. Only read the small profession indexes here; never decode
-- recipes or trigger price analysis just to open a dropdown.
function P:RecipeProfessionChoices(current,discovered,includeFirstAid,caption,favor)
    local names,sorted={},{}
    local function add(name)
        if type(name)=="string" and #name>0 and #name<=80 then names[name]=true end
    end
    local source=favor and A.FavorVendors or self:DERecipeSource()
    for name,list in pairs(source or {})do
        if type(list)=="table" and next(list) then add(name)end
    end
    for _,name in ipairs(discovered or {})do add(name)end
    if not favor then
        local state=A.FeatureState()
        for name in pairs(state.professionInfo or {})do add(name)end
        add(state.filters.craftProfession)
        -- Enchanting also opens DE tools, even with no imported/catalogued recipes.
        add("Enchanting")
    end
    add(current);if includeFirstAid then add("First Aid")end
    for name in pairs(names)do sorted[#sorted+1]=name end;table.sort(sorted)
    local choices={{text=caption or "All professions"}}
    for _,name in ipairs(sorted)do choices[#choices+1]={text=name,value=name}end
    return choices
end
function P:DecodeDERecipe(raw)
    if type(raw) == "table" then return raw end
    if type(raw) ~= "string" then return end
    local fields = {}
    for field in (raw .. "\t"):gmatch("(.-)\t") do fields[#fields+1] = field end
    if #fields < 9 or (#fields - 9) % 3 ~= 0 then return end
    local r = {r={}}
    for i, key in ipairs({"s", "i", "n", "c", "q", "req", "ri", "rn", "side"}) do
        local value = fields[i]
        if value ~= "" then
            if i ~= 3 and i ~= 8 and i ~= 9 then value = tonumber(value); if not value then return end end
            r[key] = value
        end
    end
    for i = 10, #fields, 3 do
        local id, count = tonumber(fields[i]), tonumber(fields[i+1])
        if not id or not count then return end
        r.r[#r.r+1] = {id, count, fields[i+2] ~= "" and fields[i+2] or nil}
    end
    return r
end
local crafted, material, recipeItem = 1, 2, 3
A.AlchemySaleLabels = {[crafted]="Crafted", [material]="Material", [recipeItem]="Recipe"}

local function recordSaleRole(items, id, role)
    if type(id) == "number" and id > 0 and (not items[id] or role < items[id]) then
        items[id] = role
    end
end

-- Only the Alchemy selling sort asks for this index. Cache the fixed catalogue
-- separately so importing a recipe or refreshing bags never decodes it again.
local alchemyCatalogue, alchemySales
function P:SellingAlchemyRoles()
    local source = self:DERecipeSource()
    local recipes = source and source.Alchemy
    if not alchemyCatalogue or alchemyCatalogue.recipes ~= recipes or alchemyCatalogue.favor ~= A.FavorRecipes then
        local items = {}
        for _, raw in pairs(recipes or {}) do
            local r = self:DecodeDERecipe(raw)
            if r then
                recordSaleRole(items, r.i, crafted)
                recordSaleRole(items, r.ri, recipeItem)
                for _, reagent in ipairs(r.r or {}) do recordSaleRole(items, reagent[1], material) end
            end
        end
        for _, offer in pairs(A.FavorRecipes or {}) do
            if offer[4] == "Alchemy" then recordSaleRole(items, offer[1], recipeItem) end
        end
        alchemyCatalogue = {recipes=recipes, favor=A.FavorRecipes, items=items}
        alchemySales = nil
    end
    local learned = A.FeatureState().recipes
    if not alchemySales or alchemySales.learned ~= learned or alchemySales.revision ~= A.recipeRevision then
        local items = setmetatable({}, {__index=alchemyCatalogue.items})
        for _, r in pairs(learned or {}) do
            if type(r) == "table" and (r.profession == "Alchemy" or r.professionID == 171) then
                if not r.service then recordSaleRole(items, r.itemID, crafted) end
                for _, reagent in ipairs(r.reagents or {}) do recordSaleRole(items, reagent.id, material) end
            end
        end
        alchemySales = {learned=learned, revision=A.recipeRevision, items=items}
    end
    return alchemySales.items
end

function P:DECatalogueRevision()
    local source, parts = self:DERecipeSource(), {}
    for profession, recipes in pairs(source or {}) do
        parts[#parts+1] = tostring(profession) .. ":" .. tostring(recipes) .. ":" .. (type(recipes) == "table" and #recipes or 0)
    end
    table.sort(parts)
    return table.concat({tostring(source), tostring(A.db.features), self.revision,
        A.recipeRevision or 0, A.Market.scope or "", table.concat(parts, ",")}, "/")
end
local function spell(recipe)
    return tonumber(recipe.spellID) or tonumber(recipe.id) or tonumber(tostring(recipe.id):match("enchant:(%d+)"))
end
local function complete(r)
    if r.incomplete or r.ambiguous or r.disabled or r.service or not r.key or not r.itemID
        or type(r.output) ~= "number" or not (r.output > 0 and r.output <= 10000)
        or type(r.reagents) ~= "table" or #r.reagents == 0 then return false end
    for _, reagent in ipairs(r.reagents) do
        if not P.Whole(reagent.id, 1, 10000000) or not P.Whole(reagent.quantity, 1) then return false end
    end
    return true
end
local function product(r)
    return (r.profession or ""):lower() .. ":" .. tostring(r.itemID or 0)
end
local function merge(target, source)
    if source.priority > target.priority then target.recipe, target.priority = source.recipe, source.priority end
    target.currentRecipe = target.currentRecipe or source.currentRecipe
    for name in pairs(source.alts) do target.alts[name] = true end
end
local function add(index, r, state, kind, raw)
    if type(r) ~= "table" or not r.id then return end
    local id = spell(r)
    local token = id and "spell:" .. id or "legacy:" .. product(r) .. ":" .. tostring(r.id)
    local entry = index.byID[token]
    if not entry then
        entry = {recipe=r, priority=0, alts={}, spellID=id}
        index.byID[token] = entry; index.entries[#index.entries+1] = entry
        if id then
            local key = product(r); local existing = index.products[key]
            index.products[key] = existing == nil and entry or existing == entry and entry or false
        end
    end
    local current = state == index.state
    local known = kind == "recipes" and r.ownerVerified == true
    local own = current and known and A.ActiveCraftRecipe(r, index.professions)
    local priority = (complete(r) and 100 or 0) + (own and 50 or current and 30 or known and 40 or state and 20 or 10)
    if priority > entry.priority then entry.recipe, entry.priority = r, priority end
    if own then entry.currentRecipe = r end
    if known and not current then entry.alts[state.characterName or "Saved alt"] = true end
    if raw then entry.catalogue = raw end
end
local function normalize(raw, profession, allItems)
    if type(raw) ~= "table" or not P.Whole(raw.s, 1, 10000000) then return end
    local service=allItems and not raw.i and A.FavorRecipes[raw.s] and P.Whole(raw.ri,1,10000000)
    if not service and not P.Whole(raw.i,1,10000000) then return end
    -- White/grey outputs cannot be disenchanted. For everything else the real
    -- item class and item level must still come from the client, not raw.lv.
    if not allItems and type(raw.q) == "number" and raw.q < 2 and not A.ItemYields[raw.i] then return end
    local output = raw.c or 1
    local r = {id=raw.s, spellID=raw.s, itemID=raw.i or raw.ri, key=A.BasicKey(raw.i or raw.ri), name=raw.n,
        profession=profession, output=output, minimumOutput=output == 1 and 1 or nil,
        ownerVerified=false, reagents={}, catalogueSource="Bundled catalogue"}
    for _, reagent in ipairs(type(raw.r) == "table" and raw.r or {}) do
        if type(reagent) == "table" then
            r.reagents[#r.reagents+1] = {id=reagent[1], quantity=reagent[2], name=reagent[3]}
        else r.incomplete = true end
    end
    r.incomplete = r.incomplete or not complete(r)
    r.service=service or nil
    return r
end
function P:NewDECatalogue(allItems)
    local state = self:State()
    return {revision=self:DECatalogueRevision(), state=state, source=self:DERecipeSource(),
        professions=A.OwnCraftingProfessions(), entries={}, byID={}, products={},
        phase="characters", character=state, kind="recipes", sourceCount=0, allItems=allItems}
end
function P:CatalogueRecipe(raw,profession)
    return normalize(raw,profession,true)
end
local function sameIngredients(a, b)
    if not complete(a) or not complete(b) or a.output ~= b.output then return false end
    local quantities = {}
    for _, r in ipairs(a.reagents) do quantities[r.id] = (quantities[r.id] or 0) + r.quantity end
    for _, r in ipairs(b.reagents) do quantities[r.id] = (quantities[r.id] or 0) - r.quantity end
    for _, n in pairs(quantities) do if n ~= 0 then return false end end
    return true
end
function P:DECatalogueStep(index)
    -- One entry or source transition per call; the caller enforces the frame
    -- budget even when no profitable recipes or valid characters are found.
    if index.phase == "characters" then
        local s = index.character
        if s then
            local id, r = next(s[index.kind] or {}, index.cursor)
            index.cursor = id
            if id then add(index, r, s, index.kind); return end
            if index.kind == "recipes" then index.kind = "recipeBook"; return end
            index.character, index.kind = nil, "recipes"
        end
        local scope, other = next(A.db.features or {}, index.scopeCursor)
        index.scopeCursor = scope
        if not scope then index.phase = "catalogue"; return end
        if other ~= index.state and type(other) == "table" and self:SameMarket(scope, other) then index.character = other end
    elseif index.phase == "catalogue" then
        local list = index.profession and index.source[index.profession]
        if type(list) == "table" then
            local id, raw = next(list, index.cursor); index.cursor = id
            if id then
                index.sourceCount = index.sourceCount + 1
                raw = self:DecodeDERecipe(raw)
                add(index, normalize(raw, index.profession, index.allItems), nil, nil, raw)
                return
            end
        end
        index.profession = next(index.source or {}, index.profession)
        if not index.profession then index.phase, index.position = "aliases", 1 end
    elseif index.phase == "aliases" then
        local entry = index.entries[index.position]; index.position = index.position + 1
        if not entry then index.phase, index.position = "ready", nil; return true end
        if not entry.spellID then
            local target = index.products[product(entry.recipe)]
            if target and sameIngredients(entry.recipe, target.recipe) then merge(target, entry); entry.alias = true end
        end
    else return true end
end
function P:DECrafterText(row)
    local entry = row and row.craftAccess
    if not entry then return "Import this character's profession to verify who can craft it." end
    local names = {}; for name in pairs(entry.alts) do names[#names+1] = name end; table.sort(names)
    local text = entry.currentRecipe and "You know this recipe" or #names > 0 and "Known by alt: " .. table.concat(names, ", ")
        or "Request a crafter / learn on an alt"
    if entry.currentRecipe and #names > 0 then text = text .. " | Alts: " .. table.concat(names, ", ") end
    return text
end
function P:OwnDECraft(row)
    local r = row and (row.craftAccess and row.craftAccess.currentRecipe or not row.craftAccess and row.recipe)
    r = r and self:KnownRecipe(r.id)
    return r and A.ActiveCraftRecipe(r, A.OwnCraftingProfessions()) and r or nil
end
function P:CraftAccessTag(row)
    local access = row and row.craftAccess
    if not access then return "" end
    return A.ValueText(access.currentRecipe and "You: " or next(access.alts) and "Alt: " or "Request: ",
        access.currentRecipe and "positive" or next(access.alts) and "value" or "warning", true)
end
function P:CraftAccessMatches(entry, mode)
    return not entry.alias and (mode ~= "This character" or entry.currentRecipe)
        and (mode ~= "Known alts" or next(entry.alts))
end
function P:CraftCatalogue()
    local index = self.craftCatalogue
    if not index or index.revision ~= self:DECatalogueRevision() then
        index = self:NewDECatalogue(true); self.craftCatalogue = index
    end
    return index
end

-- Posting can be the first use of professions after login. Resolve just this
-- output using the catalogue's normal precedence for imported and bundled data.
local function saleRecipes(p, itemID)
    local catalogue = p:CraftCatalogue()
    catalogue.saleRecipes = catalogue.saleRecipes or {}
    local saved = catalogue.saleRecipes[itemID]
    if saved then return saved end
    local entries = catalogue.entries
    if catalogue.phase ~= "ready" then
        local matches = {state = catalogue.state, professions = catalogue.professions, entries = {}, byID = {}, products = {}}
        for scope, state in pairs(A.db.features or {}) do
            if type(state) == "table" and (state == matches.state or p:SameMarket(scope, state)) then
                for _, kind in ipairs({"recipes", "recipeBook"}) do
                    for _, r in pairs(state[kind] or {}) do
                        if type(r) == "table" and r.itemID == itemID then add(matches, r, state, kind) end
                    end
                end
            end
        end
        local prefix = "^%d+\t" .. itemID .. "\t"
        for profession, list in pairs(catalogue.source or {}) do
            for _, raw in pairs(list) do
                if type(raw) == "string" and raw:match(prefix) or type(raw) == "table" and raw.i == itemID then
                    add(matches, normalize(p:DecodeDERecipe(raw), profession, true))
                end
            end
        end
        entries = matches.entries
    end
    local recipes = {}
    for _, entry in ipairs(entries) do
        local r = entry.recipe
        if not entry.alias and r.itemID == itemID and complete(r) then recipes[#recipes+1] = r end
    end
    catalogue.saleRecipes[itemID] = recipes
    return recipes
end

function P:SaleCraftUnitCost(key)
    local cheapest, loading
    for _, recipe in ipairs(saleRecipes(self, key.itemID)) do
        local output = recipe.key
        if ((output.itemSuffix or 0) == 0 or output.itemSuffix == key.itemSuffix)
            and ((output.itemLevel or 0) == 0 or output.itemLevel == key.itemLevel)
            and (output.battlePetSpeciesID or 0) == (key.battlePetSpeciesID or 0) then
            local quote = A.CraftQuote(recipe, 1, true)
            if quote and quote.loadingPrices then loading = true
            elseif quote and quote.cost and quote.quantity > 0 then
                local cost = quote.cost / quote.quantity
                if not cheapest or cost < cheapest then cheapest = cost end
            end
        end
    end
    return cheapest, loading
end

function P:LearnRecipe(id)
    -- This event confirms this character learned this exact spell. Merely
    -- viewing a catalogue, linked profession or recipe item never calls here.
    if not P.Whole(id, 1, 10000000) then return end
    local state, job = self:State(), self.learnedRecipeJob
    if not job or job.state ~= state or job.scope ~= A.Market.scope then
        job = {state=state, scope=A.Market.scope, rows={}, seen={}, cursor=1, remaining=0,
            source=self:DERecipeSource(), matches={}}
        self.learnedRecipeJob = job
    end
    if job.seen[id] then return end
    job.seen[id] = true; job.remaining = job.remaining + 1
    -- New events may arrive after the lookup passed their IDs. Restart once
    -- for the burst, keeping already found matches.
    job.sourceProfession,job.sourceCursor,job.searched = nil,nil,nil
    job.rows[#job.rows+1] = {id=id, due=GetTime()+.2, deadline=GetTime()+15}
end
local function learnSavedRecipe(job, request, recipe)
    recipe.ownerVerified, recipe.learned, recipe.at = true, true, time()
    recipe.key, recipe.ambiguous = A.KeyForLink(recipe.link or recipe.itemID or 0)
    if recipe.itemID then
        recipe.incomplete = recipe.incomplete or not complete(recipe)
        job.state.recipes[tostring(request.id)] = recipe
    else recipe.service = true end
    P:Observe(recipe, recipe.clientInfo, recipe.legacyIndex); recipe.clientInfo = nil
    A.recipeRevision = (A.recipeRevision or 0) + 1; A.craftCache = nil; P:Changed()
    A.craftingStatus = "Learned recipe added: " .. (recipe.name or tostring(request.id))
end
local function findLearnedRecipe(job, request)
    -- One bounded lookup serves the whole learning burst. Retain only matching
    -- packed rows, without building or saving a complete catalogue index.
    local found = job.matches[request.id]
    if found then return normalize(P:DecodeDERecipe(found.raw), found.profession, true) end
    if job.searched then return end
    local budget = A.WorkBudget(128, 1)
    while budget() do
        local list = job.sourceProfession and job.source[job.sourceProfession]
        if type(list) == "table" then
            local cursor, raw = next(list, job.sourceCursor); job.sourceCursor = cursor
            if cursor then
                local id = type(raw) == "table" and raw.s or type(raw) == "string" and tonumber(raw:match("^(%d+)\t"))
                if id and job.seen[id] then
                    job.matches[id] = {raw=raw,profession=job.sourceProfession}
                    if id == request.id then return normalize(P:DecodeDERecipe(raw), job.sourceProfession, true) end
                end
            else list = nil end
        end
        if not list then
            job.sourceProfession = next(job.source or {}, job.sourceProfession)
            job.sourceCursor = nil
            if not job.sourceProfession then job.searched = true; return end
        end
    end
end
function P:LearnedRecipeTick()
    local job = self.learnedRecipeJob
    if not job then return end
    if job.state ~= self:State() or job.scope ~= A.Market.scope then self.learnedRecipeJob = nil; return end
    -- Let an already running full import supply current client data first.
    -- If the window closes early, the targeted job survives and finishes here.
    if self.importJob or self.recipeWindowOpen and self.recipeSync and self.recipeSync.due then return end
    if job.cursor > #job.rows then job.cursor = 1 end
    local request = job.rows[job.cursor]; job.cursor = job.cursor + 1
    if not request or request.done or GetTime() < request.due then return end
    local stored = job.state.recipes[tostring(request.id)] or job.state.recipeBook[tostring(request.id)]
    if stored and stored.ownerVerified and (complete(stored) or stored.service) then request.done = true
    else
        local recipe, api = nil, C_TradeSkillUI or {}
        if GetTime() >= (request.probeAt or 0) then
            request.probeAt = GetTime() + .5
            -- Never label a newly learned Cooking recipe with the last open
            -- Alchemy window's identity. Ask about the exact recipe instead.
            local profession = P.Call(api.GetProfessionInfoByRecipeID, request.id)
            local name,id=A.CraftProfessionIdentity(profession)
            if name then
                recipe = A.ReadClientRecipe(request.id)
                if recipe then recipe.profession,recipe.professionID = name,id end
            end
        end
        if not recipe and stored and (complete(stored) or stored.service) and stored.profession then
            recipe = {}; for k,v in pairs(stored) do recipe[k] = v end
        end
        if not recipe then recipe = findLearnedRecipe(job, request) end
        if recipe then learnSavedRecipe(job, request, recipe); request.done = true
        elseif GetTime() >= request.deadline then
            request.done = true
            A.craftingStatus = "New recipe learned. Open its profession to load the missing recipe details."
        end
    end
    if request.done then
        job.remaining = job.remaining - 1
        if job.remaining == 0 then self.learnedRecipeJob = nil end
    end
end
