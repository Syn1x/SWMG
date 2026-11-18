local _, A = ...
local P, M = A.Profession, A.Market
function A.CraftDEVisible()
    local v = A.professionPanel
    if not v or v.page ~= "Craft -> DE" or not A.FrameVisible(v) then return false end
    if A.suite and v:GetParent() == A.suite.panels.Profession then
        return A.suite.tab == "Profession" and A.FrameVisible(A.suite)
    end
    if A.professionHost and v:GetParent() == A.professionHost.body then return A.FrameVisible(A.professionHost) end
    return true
end

local function revision()
    local caps = {}
    for id, value in pairs(A.db.priceCaps or {}) do caps[#caps + 1] = tostring(id) .. "=" .. tostring(value) end
    table.sort(caps)
    -- Time alone must not cancel a long-running recipe pass. Age-sensitive
    -- results expire after completion; real data changes still invalidate it.
    return table.concat({A.PriceRevision(), P.revision, P:DECatalogueRevision(), A.recipeRevision or 0, A.learningRevision or 0,
        A.qualityRevision or 0, A.inventoryRevision or 0, A.db.settings.cut, A.db.settings.haircut,
        tostring(A.Option("includeAlts")), tostring(A.Option("conservative")),
        tostring(A.Option("useLearned")), A.Option("minDESamples"), table.concat(caps, ",")}, "/")
end
local rangeFields={"levelMin","levelMax","skillMin","skillMax"}
function P:CraftDEProfession()
    local name=A.FeatureState().filters.craftDEProfession
    return type(name)=="string" and #name>0 and #name<=80 and name or nil
end
function P:CraftDESearch()
    local query=A.FeatureState().filters.craftDEQuery
    return type(query)=="string" and query or ""
end
function P:SetCraftDEProfession(name)
    if M.pending or name~=nil and (type(name)~="string" or #name==0 or #name>80) then return false end
    A.FeatureState().filters.craftDEProfession=name;self.craftDEJob,self.status=nil,nil;return true
end
function P:RecipeExcluded(summary,reason)
    summary.reasons=summary.reasons or {}
    reason=reason or "requirements";summary.reasons[reason]=(summary.reasons[reason] or 0)+1
end
local exclusionText={
    skill={"above your skill","Adjust Level / skill or choose another profession."},
    skillRange={"outside skill limits","Adjust the profession skill limits."},
    level={"outside level limits","Adjust the required-level limits."},
    untrained={"profession not trained","Choose another profession or turn off Use my profession skill."},
    skillsUnavailable={"profession skill unavailable","Open your profession or Skills panel, then retry."},
    requirements={"unknown requirements","Clear Level / skill limits to include recipes with unknown requirements."},
    metadata={"item details unavailable","Waiting for item details from the client."},
    prices={"missing saved prices","Review saved material prices; refresh prices when needed."},
    priceData={"price data unavailable","Saved prices or recipe data are incomplete."},
    quality={"excluded by data-quality rules","Check the data-quality settings."},
    profit={"below minimum profit","Choose All margins (Crafting) or Top 25 (Craft -> DE) to include losses, or lower minimum profit."},
    access={"outside recipe access","Try All recipes to include unlearned crafts."},
    profession={"other professions","Choose All professions to broaden the list."},
    search={"outside search","Clear or change the recipe search."},
    unsupported={"unsupported outputs","These outputs cannot be valued for this view."},
}
function P:RecipeEmptyText(summary,preparing,page)
    if preparing then return "Reading recipes and saved prices locally..." end
    local reasons={};local stage=0;local filterStages={access=1,profession=2,search=3}
    for reason,n in pairs(summary and summary.reasons or {})do
        if n>0 and exclusionText[reason] then stage=math.max(stage,filterStages[reason] or 4)end
    end
    for reason,n in pairs(summary and summary.reasons or {})do
        if n>0 and exclusionText[reason] and (filterStages[reason] or 4)==stage then reasons[#reasons+1]={key=reason,n=n}end
    end
    table.sort(reasons,function(a,b)if a.n~=b.n then return a.n>b.n end;return a.key<b.key end)
    if #reasons==0 then return "No recipes available for this view. Choose All recipes and All professions." end
    local parts={};for i=1,math.min(3,#reasons)do local r=reasons[i];parts[i]=r.n.." "..exclusionText[r.key][1]end
    local help=page=="Crafting" and reasons[1].key=="profit"
        and "Choose All margins to include losses, or lower minimum profit." or exclusionText[reasons[1].key][2]
    return "No crafts match this view.\n"..table.concat(parts," | ").."\n"..help
end
function P:RecipeSkillRanks(force)
    local state,scope,revision=A.FeatureState(),M.scope,A.recipeRevision or 0
    local cache=self.recipeSkillRanks
    if not force and cache and cache.state==state and cache.scope==scope and cache.revision==revision then return cache end
    local source=A.OwnCraftingProfessions()
    cache={state=state,scope=scope,revision=revision,names={},ids={},readable=source~=nil}
    local parts={source and "known" or "unknown"}
    for name,rank in pairs(source and source.ranks or {})do
        if P.Whole(rank,1,1000) then cache.names[name]=rank;parts[#parts+1]=name.."="..rank end
    end
    for id,rank in pairs(source and source.rankIDs or {})do
        if P.Whole(rank,1,1000) then cache.ids[id]=rank;parts[#parts+1]="#"..id.."="..rank end
    end
    table.sort(parts);cache.key=table.concat(parts,";");self.recipeSkillRanks=cache
    return cache
end
function P:RecipeFilters(page)
    local saved=A.FeatureState().filters[page=="Crafting" and "craftRange" or "craftDERange"] or {}
    if type(saved)~="table" then saved={} end
    local values,parts={},{}
    for _,key in ipairs(rangeFields)do
        local n=saved[key];values[key]=P.Whole(n,0,1000) and n or 0;parts[#parts+1]=values[key]
    end
    if saved.mySkills==true then
        values.mySkills,values.skills=true,self:RecipeSkillRanks()
        parts[#parts+1]="my/"..values.skills.key
    end
    return values,table.concat(parts,":")
end
function P:CraftDEFilters()return self:RecipeFilters("Craft -> DE")end
function P:SetRecipeFilters(values,page)
    if A.Market.pending then return false,"Finish the transaction review first." end
    if values.mySkills~=nil and type(values.mySkills)~="boolean" then return false,"Choose manual limits or your profession skills." end
    local saved={}
    for _,key in ipairs(rangeFields)do
        local n=values[key]
        if not P.Whole(n,0,1000) then return false,"Enter whole levels/skills from 0 to 1000; 0 means no limit." end
        saved[key]=n
    end
    if saved.levelMax>0 and saved.levelMin>saved.levelMax or saved.skillMax>0 and saved.skillMin>saved.skillMax then
        return false,"Minimum cannot be higher than maximum. Use 0 for no maximum."
    end
    if values.mySkills then saved.mySkills,saved.skillMin,saved.skillMax=true,0,0 end
    A.FeatureState().filters[page=="Crafting" and "craftRange" or "craftDERange"]=saved
    if page=="Crafting" then A.craftCatalogueJob=nil;M.status=nil
    else self.craftDEJob=nil;self.status=nil end
    return true
end
function P:SetCraftDEFilters(values)return self:SetRecipeFilters(values,"Craft -> DE")end
function P:CraftDESkill(entry)
    local n=entry and entry.catalogue and entry.catalogue.req
    return P.Whole(n,0,1000) and n or nil
end
function P:CraftDEFilterText(ranges)
    ranges=ranges or self:CraftDEFilters()
    local parts={}
    for _,spec in ipairs({{"Level","level"},{"Skill","skill"}})do
        local low,high=ranges[spec[2].."Min"],ranges[spec[2].."Max"]
        if low>0 or high>0 then parts[#parts+1]=spec[1].." "..low..(high>0 and "-"..high or "+") end
    end
    if ranges.mySkills then parts[#parts+1]="My profession skills" end
    return table.concat(parts," | ")
end
local function inRange(n,low,high)return n>=low and (high==0 or n<=high)end
function P:RecipeMatchesRange(entry,ranges)
    local r=entry.recipe
    if not r.itemID or not r.key or r.service or r.ambiguous or r.disabled then return true end
    if ranges.mySkills then
        local ranks=ranges.skills
        if not ranks or not ranks.readable then return false,"unknown",nil,"skillsUnavailable" end
        local rank=ranks.names[r.profession] or r.professionID and ranks.ids[r.professionID]
        if not rank then return false,"range",nil,"untrained" end
        local skill=self:CraftDESkill(entry)
        if skill==nil then return false,"unknown" end
        if skill>rank then return false,"range",nil,"skill" end
    elseif ranges.skillMin>0 or ranges.skillMax>0 then
        local skill=self:CraftDESkill(entry)
        if skill==nil then return false,"unknown" end
        if not inRange(skill,ranges.skillMin,ranges.skillMax) then return false,"range",nil,"skillRange" end
    end
    if ranges.levelMin>0 or ranges.levelMax>0 then
        local item=A.ReadItem(entry.recipe.link,entry.recipe.itemID)
        if not item or not P.Whole(item.requiredLevel,0,1000) then
            A.RequestItemData(entry.recipe.itemID);return false,"metadata",nil,"metadata"
        end
        if not inRange(item.requiredLevel,ranges.levelMin,ranges.levelMax) then return false,"range",nil,"level" end
        return true,nil,item
    end
    return true
end
P.CraftDEMatchesRange=P.RecipeMatchesRange
function P:CraftDEQuote(recipe, count, preparedItem)
    if not recipe or not recipe.itemID or not recipe.key or recipe.service or recipe.ambiguous or recipe.disabled then
        return nil, "Unsupported / ambiguous recipe"
    end
    local item = preparedItem or A.ReadItem(recipe.link, recipe.itemID)
    if not item then return nil, "Loading output item" end
    item.key = recipe.key
    local yields, why = A.GetYields(item)
    if not yields then return nil, "Unsupported DE output (" .. tostring(why) .. ")" end
    local q = A.CraftQuote(recipe, count, true)
    if not q then return nil, "Enter 1-10000 whole crafts" end
    if not q.cost or q.loadingPrices then return nil, "Missing ingredient prices / recipe data" end
    local prices = setmetatable({}, {__index = A.MaterialQuotes()})
    for _, output in ipairs(yields) do
        -- Learned outcomes can contain a Forever material absent from the
        -- baseline table. Resolve only that saved quote, without AH queries.
        if not prices[output.id] then
            local s = A.MarketEstimate(A.BasicKey(output.id))
            if s.price then prices[output.id] = {price = s.price, at = s.at, complete = s.complete, starting = s.starting, checked = s.checked, savedFallback=s.historical} end
        end
    end
    local gross, source, breakdown, historyPending = A.Value(item, prices, A.db.priceCaps)
    if not gross then return nil, source == "history-loading" and "Preparing saved price history" or "Missing DE material prices" end
    for _, material in ipairs(q.materials) do
        local ok, reason = A.QualityPrice(material.key, material.priceAt, material.complete)
        if not ok then return nil, reason end
    end
    local quality = A.QualitySettings()
    if quality.minSamples > 0 and A.LearningStats(item).count < quality.minSamples then return nil, "Not enough observed DE samples" end
    for _, output in ipairs(breakdown) do
        local price = prices[output.id]
        A.ObservePriceExpiry(price.at)
        local ok, reason = A.QualityPrice(A.BasicKey(output.id), price.at, price.complete)
        if not ok then return nil, reason end
        if price.at then q.priceAt = math.min(q.priceAt or price.at, price.at) end
        q.partial = q.partial or price.complete == false
        q.historical = q.historical or price.savedFallback
        q.starting = q.starting or price.starting == true
        q.stale = q.stale or price.at and time() - price.at > 86400
    end
    q.item, q.deSource, q.breakdown = item, source, breakdown
    q.minimumOutput = recipe.minimumOutput
    q.cut, q.haircut = A.db.settings.cut, A.db.settings.haircut
    q.grossDE = gross * q.quantity
    q.deNet = math.floor(q.grossDE * (1 - q.cut / 100) * (1 - q.haircut / 100))
    -- Ingredient stacks may have fractional-copper unit asks. Round the cost
    -- up, so a sub-copper difference never creates a false positive.
    q.cost = math.ceil(q.cost)
    q.deProfit = q.deNet - q.cost
    q.deROI = q.cost > 0 and q.deProfit / q.cost * 100 or nil
    q.historyPending=historyPending
    q.status = historyPending and "Latest prices; history checks loading" or q.historical and "Historical estimate; check live prices" or q.stale and "Older saved estimates" or q.partial and "Partial scan prices"
        or q.starting and "Saved starting asks; verify buyouts" or "Saved price estimate"
    return q
end
function P:CraftDEBatch(row, request)
    if not row then return nil, "unknown" end
    local adapter = row.craftBatchRow
    if not adapter and request and not row.craftBatchUnavailable then
        local minimum = row.minimumOutput
        -- Old single-output imports are unambiguous. An integer average above
        -- one alone cannot establish a minimum (for example 1-3 averages 2).
        if minimum == nil and row.quantity == 1 then minimum = 1 end
        if row.crafts ~= 1 or type(minimum) ~= "number" or minimum < 1 or minimum ~= math.floor(minimum)
            or minimum > row.quantity or type(row.grossDE) ~= "number" then
            row.craftBatchUnavailable = "Recipe minimum output is unknown; reimport the profession."
        else
            adapter = {quantity = minimum, batchUnit = minimum, buyout = row.cost, gross = row.grossDE / row.quantity * minimum,
                cut = row.cut, haircut = row.haircut, source = row.deSource, breakdown = row.breakdown,
                item = row.item, key = row.key}
            row.craftBatchRow = adapter
        end
    end
    if row.craftBatchUnavailable then return nil, "output", row.craftBatchUnavailable end
    if not adapter then return nil, "pending" end
    -- Each 1/5/10 batch counts recipe casts, including every output item.
    A.DEBatchCell(adapter, request)
    local model = adapter.deBatchModel
    if not model or model.pending or model.oddsPending or model.revision ~= (A.learningRevision or 0) then return nil, "pending" end
    if not model.available then return nil, "unknown", model.reason end
    if not model.craftBatches then
        model.craftBatches = {minimumOutput = adapter.quantity, variableOutput = adapter.quantity < row.quantity, model = model, quotes = {}}
        for _,count in ipairs(A.DEBatchSizes) do
            local q = A.DEBatchQuote(model,count * adapter.quantity)
            if q then q.crafts=count;model.craftBatches.quotes[#model.craftBatches.quotes+1]=q end
        end
    end
    return model.craftBatches
end
function P:CraftDEBatchCell(row, request)
    local batch, reason = self:CraftDEBatch(row, request)
    if batch then return A.DEBatchOddsCell(batch.model) end
    return reason == "pending" and "..." or "--"
end
function P:CraftDEBatchText(row)
    local batch, reason, why = self:CraftDEBatch(row, false)
    if batch then
        local lines={"Profit chance by batch (not a minimum craft count):"}
        for _,q in ipairs(batch.quotes) do
            lines[#lines+1]=q.crafts..(q.crafts==1 and " craft / " or " crafts / ")..q.quantity..(q.quantity==1 and " DE item: " or " DE items: ")..A.ValueText(A.DEBatchChanceText(q),"value",q.chance)
                .." | "..A.ValueText("Cost "..A.Money(q.cost),"cost",q.cost)
                .." | "..A.ProfitText("Expected profit "..A.Money(q.profit),q.profit)
        end
        if batch.variableOutput then lines[#lines+1]="Uses only the minimum "..batch.minimumOutput.." items per craft; extra outputs are not assumed." end
        lines[#lines+1]=batch.model.oddsReason or (row.deSource=="Classic estimate" and "Classic drop chances are unverified on Forever. Independent drops and material sales assumed."
            or "Based on observed drops; unseen outcomes may be missing. Independent drops and material sales assumed.")
        return table.concat(lines,"\n")
    end
    if reason == "pending" then return A.ValueText("Batch: calculating profit chances locally...","muted",true) end
    return A.ValueText("Batch unavailable: " .. (why or "A complete drop distribution is not known."),"warning",true)
end
local function betterQuote(a, b)
    if a.deProfit == b.deProfit then return tostring(a.recipe.id) < tostring(b.recipe.id) end
    return a.deProfit > b.deProfit
end
local function keepBest(rows, quote)
    -- Retain only the best 25 while evaluating the whole filtered catalogue.
    -- A loss remains useful for comparison; missing prices never become quotes.
    if #rows == 25 and not betterQuote(quote, rows[25]) then return end
    local index = #rows + 1
    while index > 1 and betterQuote(quote, rows[index - 1]) do index = index - 1 end
    table.insert(rows, index, quote)
    if #rows > 25 then table.remove(rows) end
end
function P:CraftDERows(query, mode)
    query = (query or self:CraftDESearch()):lower()
    mode = mode or A.ViewChoice("craftDEAccess","All recipes")
    local profession=self:CraftDEProfession()
    local state, rev = self:State(), revision()
    local ranges,rangeKey=self:CraftDEFilters()
    local cache, job = self.craftDECache, self.craftDEJob
    if cache and cache.state == state and cache.revision == rev and cache.query == query and cache.mode == mode and cache.profession==profession and cache.rangeKey==rangeKey
        and (cache.summary.loading == 0 or cache.itemRevision == (A.itemDataRevision or 0))
        and time() < cache.refreshAt then
        -- Reopening a page can briefly request its previous search before the
        -- saved filters are restored. Do not let that obsolete job replace a warm cache.
        self.craftDEJob=nil;return cache.rows,cache.summary,false
    end
    if not job or job.state ~= state or job.revision ~= rev or job.query ~= query or job.mode ~= mode or job.profession~=profession or job.rangeKey~=rangeKey then
        local catalogue = self.craftDECatalogue
        if not catalogue or catalogue.revision ~= self:DECatalogueRevision() then catalogue = self:NewDECatalogue() end
        job = {state = state, revision = rev, query = query, mode = mode, profession=profession,names={},ranges=ranges,rangeKey=rangeKey,rows = {}, waitingRows = {}, catalogue = catalogue, cursor = 1,
            itemRevision = A.itemDataRevision or 0,
            summary = {learned = 0, recipes = 0, priced = 0, profitable = 0, missing = 0, loading = 0, unsupported = 0, unprofitable = 0,
                rangeFiltered=0,requirementsMissing=0,professions={},reasons={},fullCatalogue = catalogue.source ~= nil}}
        self.craftDEJob = job
    end
    -- Keep completed rows visible during a revision refresh. Never restart a
    -- completed job merely because the page is redrawn or re-opened.
    if cache and cache.state == state and cache.query == query and cache.mode == mode and cache.profession==profession and cache.rangeKey==rangeKey then return cache.rows, cache.summary, true end
    return job.waitingRows, job.summary, true
end
function A.CraftDEWork(budget, preload)
    local v, job = A.professionPanel, P.craftDEJob
    if not job or not preload and not A.CraftDEVisible() then return end
    local _,rangeKey=P:CraftDEFilters()
    if job.state ~= A.FeatureState() or job.revision ~= revision() or job.rangeKey~=rangeKey or job.profession~=P:CraftDEProfession() then
        P.craftDEJob = nil; if A.CraftDEVisible() then A.RefreshProfessions() end; return
    end
    local _, pending = A.SavedMarketRows()
    if pending or A.CurrentPricesPending() then return end
    local slice = A.WorkBudget(128, 1)
    while slice() and budget() do
        A.backgroundWorked = true
        if job.catalogue.phase ~= "ready" then
            if P:DECatalogueStep(job.catalogue) then P.craftDECatalogue = job.catalogue end
        else
            local entry = job.catalogue.entries[job.cursor]
            if not entry then
                job.refreshAt = job.refreshAt or math.huge
                for name in pairs(job.names)do job.summary.professions[#job.summary.professions+1]=name end
                table.sort(job.summary.professions)
                job.summary.fullCatalogue = job.catalogue.sourceCount > 0
                P.craftDECache, P.craftDEJob = job, nil
                if A.CraftDEVisible() then A.RefreshProfessions() end
                return
            end
            job.cursor = job.cursor + 1
            local recipe = entry.recipe
            if not entry.alias then job.names[recipe.profession or "Imported recipes"]=true end
            if not entry.alias and (job.mode ~= "This character" or entry.currentRecipe)
                and (job.mode ~= "Known alts" or next(entry.alts)) then
                local s = job.summary; s.recipes = s.recipes + 1
                if entry.currentRecipe then s.learned = s.learned + 1 end
                if job.profession and job.profession~=(recipe.profession or "Imported recipes") then P:RecipeExcluded(s,"profession")
                elseif job.query == "" or tostring(recipe.itemID) == job.query or tostring(recipe.id) == job.query
                    or tostring(entry.spellID) == job.query
                    or (recipe.name or ""):lower():find(job.query, 1, true)
                    or (recipe.profession or ""):lower():find(job.query, 1, true) then
                    local matches,requirement,item,excluded=P:CraftDEMatchesRange(entry,job.ranges)
                    local q,reason
                    if matches then q,reason=A.WithPriceExpiry(job,P.CraftDEQuote,P,recipe,1,item) end
                    if not matches then
                        P:RecipeExcluded(s,excluded)
                        if requirement=="range" then s.rangeFiltered=s.rangeFiltered+1
                        else s.requirementsMissing=s.requirementsMissing+1 end
                        if requirement=="metadata" then s.loading=s.loading+1 end
                    elseif not q then
                        local key = reason and reason:find("Unsupported", 1, true) and "unsupported" or "missing"
                        s[key] = s[key] + 1
                        if reason == "Loading output item" then s.loading = s.loading + 1 end
                        P:RecipeExcluded(s,key=="unsupported" and "unsupported" or reason=="Loading output item" and "metadata"
                            or reason and reason:find("Missing",1,true) and "prices" or reason=="Preparing saved price history" and "priceData" or "quality")
                    else
                        q.craftAccess = entry
                        s.priced = s.priced + 1
                        if q.deProfit > 0 then s.profitable = s.profitable + 1
                        else s.unprofitable = s.unprofitable + 1 end
                        keepBest(job.rows, q)
                    end
                else P:RecipeExcluded(s,"search")end
            elseif not entry.alias then P:RecipeExcluded(job.summary,"access")
            end
        end
    end
end
function P:RefreshCraftDEPrices(recipe)
    if not recipe or not M:Ready() then return end
    local item = not recipe.ambiguous and A.ReadItem(recipe.link, recipe.itemID)
    if not item then self.status = "Import an exact output item and let its details load first."; A.RefreshProfessions(); return end
    item.key = recipe.key
    local yields = A.GetYields(item)
    if not yields then self.status = "This recipe has no supported DE output."; A.RefreshProfessions(); return end
    local keys, seen = {}, {}
    local function add(id)
        if not id then return false end
        local key, ambiguous, index = A.SavedMarketKey(A.BasicKey(id))
        if ambiguous or index and not index.ready then return false end
        local token = A.Key(key)
        if not seen[token] then keys[#keys + 1], seen[token] = key, true end
        return true
    end
    for _, reagent in ipairs(recipe.reagents or {}) do
        if not add(reagent.id) then self.status = "An ingredient variant is unclear or saved prices are still preparing."; A.RefreshProfessions(); return end
    end
    for _, output in ipairs(yields) do
        if not add(output.id) then self.status = "A DE material variant is unclear or saved prices are still preparing."; A.RefreshProfessions(); return end
    end
    if #keys == 0 then return end
    local sequence = {entries = keys, failures = 0}
    self.craftDECheck = sequence
    self.status = "Checking only this recipe's ingredients and DE materials..."
    M:StartSequence(sequence, function(key, run)
        M:Search(key, function(result)
            if M.sequence ~= run then return end
            if not result then run.failures = run.failures + 1 end
            M:AdvanceSequence(run)
        end, true)
    end, function(run)
        run.done = true
        P:Changed()
        P.status = "Selected prices checked; " .. run.failures .. " unavailable queries."
            .. (run.failures > 0 and " Failed queries may still use older saved prices." or " Recheck quantities before buying.")
        A.RefreshProfessions()
    end)
    A.RefreshProfessions()
end
function P:QueueDECraft(recipe, count)
    recipe = recipe and self:KnownRecipe(recipe.id)
    if not A.ActiveCraftRecipe(recipe or {}, A.OwnCraftingProfessions()) then return false, "Import a recipe learned by this character first." end
    local quote, reason = self:CraftDEQuote(recipe, count)
    if not quote then return false, reason end
    if quote.deProfit <= 0 then return false, "This recipe no longer has a positive saved DE profit." end
    return self:AddQueue(recipe.id, count)
end
