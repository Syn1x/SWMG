local _, A = ...
local P = A.Profession

local function signature()
    return table.concat({P:DECatalogueRevision(), A.PriceRevision(), A.inventoryRevision or 0, A.qualityRevision or 0,
        A.craftRefreshRevision or 0, A.db.settings.cut, A.db.settings.haircut,
        tostring(A.Option("includeAlts")), tostring(A.craftUseScanOnly)}, "/")
end
local function viewKey(query)
    local f = A.FeatureState().filters
    local _,rangeKey=P:RecipeFilters("Crafting")
    return table.concat({query,tostring(A.Option("craftSafePrices")),tostring(f.craftFavoritesOnly==true), tostring(f.craftProfitOnly == true), f.craftMinimum or 0,
        (f.craftFavor and f.craftFavorProfession or not f.craftFavor and f.craftProfession) or "", f.craftAccess or "All recipes",rangeKey,tostring(f.craftDiscover==true),tostring(f.craftFavor==true),
        f.craftDiscover and P:DiscoverySkill() or 0,tostring(f.craftLearnAllSkills==true),tostring(f.craftLearnProfitOnly==true)}, "\t")
end
function A.CraftCatalogueVisible()
    return A.suite and A.suite.tab == "Crafting" and A.FrameVisible(A.suite)
end
function A.CraftNeedsImport(summary,preparing)
    return not preparing and not P.knownRecipeSync and not A.RecipeDiscovery() and A.FeatureState().filters.craftAccess=="This character"
        and summary~=nil and summary.learned==0
end
function A.CraftResultFiltersHideRows(summary,preparing)
    local reasons=summary and summary.reasons or {}
    return not preparing and not A.RecipeDiscovery() and summary and summary.recipes>0 and summary.shown==0
        and ((reasons.search or 0)>0 or (reasons.profit or 0)>0)
end
function A.ClearCraftResultFilters()
    local M=A.Market
    if M.pending or M:Busy() or A.Scanner:Busy() then return false end
    local filters=A.FeatureState().filters
    filters.crafting,filters.craftProfitOnly,filters.craftFavoritesOnly=nil,false,nil
    M.status=nil;A.craftCatalogueJob=nil
    local f=A.suite
    if f then
        f.selected,f.offset=nil,0
        if f.craftQuery then f.craftQuery:SetText("");f.craftQuery:ClearFocus() end
        A.RefreshSuite()
    end
    return true
end
function A.CraftingEmptyText(summary,preparing)
    if P.knownRecipeSync and summary and summary.learned==0 and A.FeatureState().filters.craftAccess=="This character" then
        return "Checking this character's learned recipes in the background..."
    end
    local text=P:RecipeEmptyText(summary,preparing,"Crafting")
    if preparing or not summary or summary.recipes==0 then return text end
    local filters=A.FeatureState().filters
    local query=(filters.crafting or ""):sub(1,40):gsub("|","||")
    local mode=filters.craftProfitOnly and "Profitable" or "All margins"
    return summary.recipes.." recipes loaded; none match this view.\n"
        ..(query~="" and ('Search: "'..query..'" | ') or "")..mode.."\n"..(text:match("\n(.*)") or text)
end
function A.SetCraftRecipeAccess(mode)
    if A.Market.pending or mode~="All recipes" and mode~="This character" and mode~="Known alts" then return false end
    local filters=A.FeatureState().filters
    filters.craftAccess=mode
    if mode=="All recipes" then
        filters.craftProfession=nil
        -- Personal skill limits would otherwise exclude every untrained
        -- profession even after choosing the complete recipe catalogue.
        if type(filters.craftRange)=="table" then filters.craftRange.mySkills=nil end
    end
    A.craftCatalogueJob=nil;A.Market.status=nil
    if A.suite then A.suite.selected,A.suite.offset=nil,0;A.RefreshSuite() end
    return true
end
function A.ShowAllCraftRecipes()
    return A.SetCraftRecipeAccess("All recipes")
end
function A.CraftImportHelp()
    local profession=A.FeatureState().filters.craftProfession
    return "No learned "..(profession and profession.." " or "").."recipes have been imported for this character.\nOpen your "..(profession or "crafting profession")
        .." window to import them automatically.\nSaved market prices are reused; no scan needed."
end
local function betterQuote(a, b)
    if a.profit == nil or b.profit == nil then
        if a.profit ~= b.profit then return a.profit ~= nil end
    end
    if a.profit == b.profit then return tostring(a.recipe.id) < tostring(b.recipe.id) end
    return a.profit > b.profit
end
local function work(job, budget)
    local slice = A.WorkBudget(128, 1)
    local function available() return slice() and budget() end
    while available() do
        A.backgroundWorked = true
        if job.sorting then
            if not A.PreloadSort(job,available,betterQuote) then return end
            for name in pairs(job.names) do job.summary.professions[#job.summary.professions+1] = name end
            table.sort(job.summary.professions)
            job.summary.shown, job.summary.fullCatalogue = #job.rows, job.catalogue.sourceCount > 0
            job.refreshAt = job.refreshAt or math.huge
            A.craftCache, A.craftCatalogueJob = job, nil
            return true
        elseif job.catalogue.phase ~= "ready" then
            P:DECatalogueStep(job.catalogue)
        else
            local entry = job.catalogue.entries[job.cursor]; job.cursor = job.cursor + 1
            if not entry then
                job.sorting = true
            elseif job.favor then
                P:AddFavorRecipe(job,entry)
            elseif P:CraftAccessMatches(entry, job.mode) and (not job.favorites or A.RecipeFavorite(entry)) then
                local r, s = entry.recipe, job.summary
                if not r.service and r.itemID and r.key then
                    s.recipes = s.recipes + 1
                    if entry.currentRecipe and (not job.profession or job.profession==r.profession) then s.learned = s.learned + 1 end
                    job.names[r.profession or "Imported recipes"] = true
                    if (not job.profession or job.profession == (r.profession or "Imported recipes"))
                        and (job.query == "" or (r.name or ""):lower():find(job.query, 1, true)
                            or (r.profession or ""):lower():find(job.query, 1, true)
                            or tostring(r.itemID) == job.query or tostring(r.id) == job.query or tostring(entry.spellID) == job.query
                            or job.learning and entry.catalogue and (tostring(entry.catalogue.ri)==job.query
                                or (entry.catalogue.rn or ""):lower():find(job.query,1,true))) then
                        local learningMatch,learningReason=true,nil
                        if job.learning then learningMatch,learningReason=P:DiscoveryMatches(entry,job.profession,job.skill,job.allSkills) end
                        local matches,requirement,item,excluded
                        if learningMatch then matches,requirement,item,excluded=P:RecipeMatchesRange(entry,job.ranges) end
                        local row=matches and A.CraftQuote(r,nil,nil,item)
                        if not learningMatch then P:RecipeExcluded(s,learningReason)
                        elseif not matches then
                            P:RecipeExcluded(s,excluded)
                            if requirement=="range" then s.rangeFiltered=s.rangeFiltered+1
                            else s.requirementsMissing=s.requirementsMissing+1 end
                            if requirement=="metadata" then s.loading=s.loading+1 end
                        elseif row then
                            row.craftAccess = entry
                            -- Prices determine whether a recipe appears in Profitable. Keep
                            -- the eligible catalogue entries so a refresh can discover new winners.
                            if job.summary.refreshEntries then
                                job.summary.refreshEntries[#job.summary.refreshEntries+1]=entry
                            end
                            if r.disabled or r.ambiguous then row.profit, row.roi = nil, nil; row.status = "Unavailable / ambiguous recipe" end
                            if row.profit and row.profit > 0 then s.profitable = s.profitable + 1 end
                            if not row.profit then
                                s.unpriced = s.unpriced + 1
                                P:RecipeExcluded(s,(r.disabled or r.ambiguous or row.bound) and "unsupported" or row.loading and "metadata"
                                    or row.loadingPrices and "priceData" or r.incomplete and "priceData" or "prices")
                            end
                            if row.loading or row.loadingPrices then s.loading = s.loading + 1 end
                            local show=not job.profitOnly
                            if row.profit then
                                local reason
                                if row.loadingPrices then reason="priceData"
                                elseif not A.QualityCraft(row) then reason="quality"
                                elseif job.profitOnly and (row.profit<=0 or row.profit<job.minimum) then reason="profit" end
                                if reason then
                                    P:RecipeExcluded(s,reason)
                                    show=job.learning and not job.profitOnly
                                    if show then row.profit,row.roi=nil,nil;s.unpriced=s.unpriced+1 end
                                else show=true;s.priced=s.priced+1 end
                            end
                            if show then
                                if job.learning then P:DiscoveryQuote(row) end
                                job.rows[#job.rows+1]=row
                            end
                        end
                    else P:RecipeExcluded(s,job.profession and job.profession~=(r.profession or "Imported recipes") and "profession" or "search")end
                end
            else P:RecipeExcluded(job.summary,"access")end
        end
    end
end
function A.CraftingRows(query, defer)
    query = (query or ""):lower()
    local state, rev, key = A.FeatureState(), signature(), viewKey(query)
    local cache, job = A.craftCache, A.craftCatalogueJob
    if cache and cache.state == state and cache.revision == rev and cache.viewKey == key and time() < cache.refreshAt
        and (cache.summary.loading == 0 or cache.itemRevision == (A.itemDataRevision or 0)) then
        A.craftCatalogueJob=nil;return cache.rows,cache.summary,false
    end
    if not job or job.state ~= state or job.revision ~= rev or job.viewKey ~= key then
        local f = state.filters;local favor=f.craftFavor==true;local learning=f.craftDiscover==true and not favor
        job = {state=state, revision=rev, viewKey=key, query=query,favorites=not learning and f.craftFavoritesOnly==true,
            ranges=learning and {levelMin=0,levelMax=0,skillMin=0,skillMax=0} or P:RecipeFilters("Crafting"),catalogue=P:CraftCatalogue(), rows={}, empty={}, names={}, cursor=1,
            learning=learning,favor=favor,skill=learning and P:DiscoverySkill() or 0,allSkills=f.craftLearnAllSkills==true,
            mode=(learning or favor) and "All recipes" or f.craftAccess,
            profession=favor and f.craftFavorProfession or not favor and f.craftProfession,
            profitOnly=learning and f.craftLearnProfitOnly==true or not f.craftDiscover and f.craftProfitOnly==true,
            minimum=learning and 0 or tonumber(f.craftMinimum) or 0,
            itemRevision=A.itemDataRevision or 0, summary={recipes=0, learned=0, profitable=0, unpriced=0, loading=0, shown=0, priced=0, rangeFiltered=0,requirementsMissing=0,professions={}}}
        if not favor then job.summary.refreshEntries={} end
        A.craftCatalogueJob = job
        -- Small imported books can finish immediately. Larger catalogues always
        -- yield; the same 1ms budget covers all three initial slices combined.
        if not defer and not (A.Market.sequence and A.Market.sequence.crafting) then
            local budget = A.WorkBudget(36, 1)
            for _=1,3 do if A.WithPriceExpiry(job,work,job,budget) then return job.rows,job.summary,false end end
        end
    end
    if cache and cache.state == state and cache.viewKey == key then return cache.rows,cache.summary,true end
    return job.empty,job.summary,true
end
function A.CraftCatalogueWork(budget, preload)
    local job = A.craftCatalogueJob
    if not job or not preload and not A.CraftCatalogueVisible() then return end
    if A.Market.sequence and A.Market.sequence.crafting then return end
    if job.state ~= A.FeatureState() or job.revision ~= signature() or job.viewKey ~= viewKey(job.query) then
        A.craftCatalogueJob = nil; if A.CraftCatalogueVisible() then A.RefreshSuite() end; return
    end
    if A.CurrentPricesPending() then return end
    if A.WithPriceExpiry(job,work,job,budget) and A.CraftCatalogueVisible() then A.RefreshSuite() end
end
function A.AppendCraftCatalogueTooltip(tooltip, row)
    if not row or not row.recipe then return end
    A.AppendCraftAuctionTooltip(tooltip,row)
    if row.outputQuote and row.price then
        if row.capped then
            tooltip:AddLine("Latest AH price per item  "..A.Money(row.outputQuote.price),1,.82,.35,true)
            tooltip:AddLine("Safe price before fees  "..A.Money(row.price),.7,.85,1,true)
        else
            tooltip:AddLine("Sale price per item before fees  "..A.Money(row.price),1,.82,.35,true)
        end
        if row.historyPending then tooltip:AddLine("Safe price pending history",1,.7,.35,true) end
        if row.historical then tooltip:AddLine("Includes historical prices. Check live prices.",1,.7,.35,true) end
    end
    if row.favorMeta then
        tooltip:AddLine(row.favorCost.." Merchant's Favor",1,.82,.35,true)
        tooltip:AddLine(P:FavorVendorText(row.favorMeta),.6,.85,1,true)
        tooltip:AddLine("Requires "..row.favorProfession.." "..row.favorSkill.." | Reputation: "..row.favorMeta[5],1,.82,.35,true)
    end
    tooltip:AddLine(P:DECrafterText(row), .7, .8, 1, true)
    tooltip:AddLine("Required level: "..(row.requiredLevel or "unknown"),.6,.85,1,true)
    local source = row.craftAccess and row.craftAccess.catalogue
    if source and source.req then tooltip:AddLine((row.recipe.profession or "Profession") .. " skill " .. source.req, .9, .8, .5, true) end
    if source and source.ri then tooltip:AddLine("Learn from: " .. (source.rn or "Recipe item " .. source.ri), .9, .8, .5, true) end
    tooltip:AddLine("Ingredients per craft:", 1, .82, .35)
    for _, material in ipairs(row.materials or {}) do
        tooltip:AddLine(material.quantity .. " x " .. A.ItemLabel(material, material.name or A.ResolveName(material.key))
            .. " | " .. A.MoneyText(material.cost, "cost"), 1, 1, 1, true)
    end
    tooltip:AddLine("Verify required tools, skill, cooldowns and recipe access. Crafter fees and lost deposits are excluded.", .8, .7, .5, true)
end
