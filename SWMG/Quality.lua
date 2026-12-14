local _, A = ...
local defaults = {maxAgeHours = 0, fullScan = false, minDays = 0, minSamples = 0}
function A.QualitySettings()
    local s = A.FeatureState()
    if type(s.quality) ~= "table" then s.quality = {} end
    for k, v in pairs(defaults) do if type(s.quality[k]) ~= type(v) then s.quality[k] = v end end
    return s.quality
end
function A.SaveQuality(values)
    local bounds = {maxAgeHours = {0, 2160}, minDays = {0, 30}, minSamples = {0, 1000}}
    if type(values) ~= "table" or type(values.fullScan) ~= "boolean" then return false end
    for k, b in pairs(bounds) do
        local n = values[k]
        if type(n) ~= "number" or n ~= n or n < b[1] or n > b[2] or n ~= math.floor(n) then return false end
    end
    A.FeatureState().quality = {maxAgeHours = values.maxAgeHours, fullScan = values.fullScan, minDays = values.minDays, minSamples = values.minSamples}
    A.qualityRevision = (A.qualityRevision or 0) + 1
    A.deValuationDirty, A.craftCache, A.dealCache, A.dealJob, A.homeCache = true, nil, nil, nil, nil
    return true
end
function A.QualityActive()
    local q = A.QualitySettings()
    return q.maxAgeHours > 0 or q.fullScan or q.minDays > 0 or q.minSamples > 0
end
function A.QualityPrice(key, at, complete)
    local q = A.QualitySettings()
    if q.maxAgeHours > 0 and (not at or at > time() + 60 or time() - at > q.maxAgeHours * 3600) then return false, "Price too old / unknown age" end
    if q.fullScan and complete ~= true then return false, "Complete market scan required" end
    if q.minDays > 0 then
        local stats = A.PriceStats(key)
        if stats.pending then A.RequestItemHistory(key,false) end
        if stats.pending or (stats.scanDays or 0) < q.minDays then return false, "Not enough observed history days" end
    end
    return true
end
function A.QualityDE(row,snapshot,prices)
    if not A.QualityActive() then return true end
    snapshot = snapshot or A.snapshot or {}
    prices = prices or A.prices
    local at = row.seenAt or snapshot.completedAt or snapshot.startedAt
    local complete = snapshot.preview and snapshot.sourceFullMarket~=false and snapshot.sourceComplete
        or snapshot.complete and snapshot.fullMarket
    local ok, why = A.QualityPrice(row.key, at, complete)
    if not ok then return false, why end
    local q = A.QualitySettings()
    if q.minSamples > 0 and A.LearningStats(row.item).count < q.minSamples then return false, "Not enough observed DE results" end
    for _, output in ipairs(row.breakdown or {}) do
        local key, ambiguous = A.SavedMarketKey(A.BasicKey(output.id))
        if ambiguous then return false, "Material variant unclear" end
        local quote = (snapshot.preview or snapshot.gearOnly) and prices[output.id]
        local materialAt = snapshot.completedAt or snapshot.startedAt
        if snapshot.preview or snapshot.gearOnly then materialAt = quote and quote.at end
        local materialComplete=complete
        if quote and quote.complete~=nil then materialComplete=quote.complete end
        ok, why = A.QualityPrice(key, materialAt, materialComplete)
        if not ok then return false, why end
    end
    return true
end
function A.QualityCraft(row)
    local q = A.QualitySettings()
    if q.maxAgeHours == 0 and not q.fullScan and q.minDays == 0 then return true end
    local function check(key)
        local s = A.MarketEstimate(key,row.scanOnly or A.craftUseScanOnly)
        return A.QualityPrice(key, s.at, s.complete)
    end
    local ok, why = check(row.key)
    if not ok then return false, why end
    for _, material in ipairs(row.materials or {}) do
        ok, why = check(material.key); if not ok then return false, why end
    end
    return true
end
function A.QualityMarket(row)
    local snapshot = A.snapshot or {}
    return A.QualityPrice(row.key, row.seen, snapshot.complete and snapshot.fullMarket)
end
