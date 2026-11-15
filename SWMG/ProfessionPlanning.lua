local _, A = ...
local P = A.Profession
local function clone(t) local r = {}; for k, v in pairs(t or {}) do r[k] = v end; return r end
local function count(snapshot, key) return snapshot and snapshot.at >= time() - A.HISTORY_SECONDS and (snapshot.counts[A.Key(key)] or 0) or 0 end
function P:Stock(key, alts, includeQueue)
    local result = {bags = 0, bank = 0, mail = 0, auctions = 0, queued = 0, total = 0, alts = 0}
    for scope, s in pairs(A.db.inventory or {}) do
        if self:SameMarket(scope, s) and (scope == A.Market.scope or alts) then
            for _, place in ipairs({"bags", "bank", "mail", "auctions"}) do
                local n = count(s[place], key)
                result[place], result.total = result[place] + n, result.total + n
                if scope ~= A.Market.scope then result.alts = result.alts + n end
                if s[place] then result.at = math.min(result.at or s[place].at, s[place].at) end
            end
        end
    end
    if includeQueue then
        for scope, s in pairs(A.db.features or {}) do
            if self:SameMarket(scope, s) and (scope == A.Market.scope or alts) then
                for _, e in ipairs(s.craftQueue or {}) do
                    local r = s.recipes and s.recipes[tostring(e.recipeID)]
                    if r and r.ownerVerified and r.key and A.Key(r.key) == A.Key(key) then
                        result.queued = result.queued + e.count * (r.minimumOutput or r.output or 1)
                    end
                end
            end
        end
        result.total = result.total + result.queued
    end
    return result
end
function P:SaveStock(place, counts)
    A.db.inventory = A.db.inventory or {}
    local s = A.db.inventory[A.Market.scope] or {interface = select(4, GetBuildInfo())}
    A.db.inventory[A.Market.scope] = s; s[place] = {counts = counts, at = time()}
    A.inventoryRevision = (A.inventoryRevision or 0) + 1
end
function P:CaptureMail()
    if not A.mailOpen or not GetInboxNumItems or not GetInboxItem then return end
    local counts = {}
    for i = 1, GetInboxNumItems() do
        local _, _, _, _, _, cod = GetInboxHeaderInfo(i)
        if not cod or cod == 0 then
            for j = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
                local _, id, _, n = GetInboxItem(i, j)
                local link = P.Call(GetInboxItemLink, i, j)
                if id and n and n > 0 then local key = A.Key(A.KeyForLink(link or id)); counts[key] = (counts[key] or 0) + n end
            end
        end
    end
    self:SaveStock("mail", counts)
end
function P:CaptureAuctions()
    local api, counts = C_AuctionHouse or {}, {}
    if not api.GetNumOwnedAuctions or not api.GetOwnedAuctionInfo then return end
    for i = 1, api.GetNumOwnedAuctions() do
        local r = api.GetOwnedAuctionInfo(i)
        if r and r.itemKey and (r.quantity or 0) > 0 and (not r.status or r.status == 0) then
            local k = A.Key(r.itemKey); counts[k] = (counts[k] or 0) + r.quantity
        end
    end
    self:SaveStock("auctions", counts)
end
function P:CaptureVendor()
    if A.CaptureVendorOffers then A.CaptureVendorOffers() end
end
function P:OutputRecipes(key)
    local signature = tostring(A.recipeRevision) .. ":" .. self.revision
    if not self.outputs or self.outputs.signature ~= signature or self.outputs.state ~= A.features then
        self.outputs = {signature = signature, state = A.features, byKey = {}}
        for _, r in pairs(self:State().recipes) do
            if r.ownerVerified and not r.incomplete and not r.disabled and not r.ambiguous and r.key then
                local k = A.Key(r.key); self.outputs.byKey[k] = self.outputs.byKey[k] or {}; table.insert(self.outputs.byKey[k], r)
            end
        end
    end
    return self.outputs.byKey[A.Key(key)] or {}
end
-- A full-quantity comparison. The usage map reserves prior depth/vendor units
-- across the entire plan, so two recipes cannot both consume the cheapest lot.
function P:Source(key, quantity, path, usage, depth, budget)
    path, usage, depth, budget = path or {}, usage or {}, depth or 0, budget or {left = 256}
    budget.left = budget.left - 1
    local k, candidates = A.Key(key), {}
    if not P.Whole(quantity, 1, 1e6) or depth > 8 or path[k] or budget.left < 0 then return {key = key, quantity = quantity, method = "Unknown", reason = "Recipe cycle / planning limit / unsupported quantity", leaves = {}, cost = nil}, usage end
    if depth > 0 then
        local stock = self:Stock(key, A.Option("includeAlts"), false)
        local used = usage["stock:" .. k] or 0
        local own = math.min(quantity, math.max(0, stock.bags + stock.bank + stock.mail - used))
        if own > 0 then
            local price = A.MarketEstimate(key).price
            local u = clone(usage); u["stock:" .. k] = used + own
            local result = {key = key, quantity = quantity, method = "Owned", cost = price and own * price,
                leaves = {{key = key, quantity = own, method = "Owned", cost = price and own * price}}, estimated = true}
            if own < quantity then
                local tail; tail, u = self:Source(key, quantity - own, path, u, depth, budget)
                result.cost = result.cost and tail.cost and result.cost + tail.cost
                result.dependencies = tail.dependencies
                for _, leaf in ipairs(tail.leaves) do result.leaves[#result.leaves + 1] = leaf end
            end
            return result, u
        end
    end
    local ahUsed = usage["ah:" .. k] or 0
    local book = A.DepthQuote(key, quantity + ahUsed)
    local prev = ahUsed > 0 and A.DepthQuote(key, ahUsed)
    local stats = A.MarketEstimate(key)
    if book and stats.sourceAt and book.at and book.at<stats.sourceAt then book,prev=nil,nil end
    local ahCost, estimated, at, highest, ahQuantity, lotEnd
    local stored = self:State().depth[k]
    if book and not book.commodity then
        -- Equipment auctions are indivisible, even when only one reagent is
        -- needed. Older depth snapshots without lot boundaries are not enough.
        if stored and stored.lots then
            local left, total, bought = quantity, 0, 0
            for i = (usage["lot:" .. k] or 0) + 1, #stored.lots do
                local lot = stored.lots[i]
                total, bought, left = total + lot.total, bought + lot.quantity, left - lot.quantity
                highest, lotEnd = math.max(highest or 0, lot.price), i
                if left <= 0 then break end
            end
            if left <= 0 then ahCost, ahQuantity, estimated, at = total, bought, book.stale, book.at end
        end
    elseif book then
        if book.cost and (ahUsed == 0 or prev and prev.cost) then ahCost = book.cost - (prev and prev.cost or 0); estimated = book.stale; at = book.at end
    elseif stats.price then ahCost, estimated, at = stats.price * quantity, true, stats.at end
    if ahCost then
        local u = clone(usage); u["ah:" .. k] = ahUsed + quantity
        if lotEnd then u["lot:" .. k] = lotEnd end
        local leaf = {key = key, quantity = ahQuantity or quantity, cost = ahCost, method = "Auction", estimated = estimated, at = at,
            wholeStacks = lotEnd ~= nil, maximum = highest or book and book.highest or stats.price}
        candidates[#candidates + 1] = {cost = ahCost, method = "Auction", leaves = {leaf}, usage = u, estimated = estimated, at = at}
    end
    local vendor = self:State().vendorQuotes[key.itemID]
    if vendor and vendor.at >= time() - A.HISTORY_SECONDS and not vendor.extended
        and A.Key(vendor.key or A.BasicKey(key.itemID)) == k then
        local used = usage["vendor:" .. key.itemID] or 0
        local bundles = math.ceil(quantity / vendor.bundle); local units = bundles * vendor.bundle
        if vendor.available == -1 or vendor.available and vendor.available >= used + units then
            local u = clone(usage); u["vendor:" .. key.itemID] = used + units
            candidates[#candidates + 1] = {cost = bundles * vendor.price, method = "Vendor", usage = u, estimated = true, at = vendor.at,
                leaves = {{key = key, quantity = units, cost = bundles * vendor.price, method = "Vendor", vendor = vendor.vendor, at = vendor.at, estimated = true}}}
        end
    end
    if self:State().sourceMode ~= "Buy" then
        local nextPath = clone(path); nextPath[k] = true
        for _, r in ipairs(self:OutputRecipes(key)) do
            local cd = self:State().cooldowns[tostring(r.id)]
            local output = r.minimumOutput or r.output
            if P.Whole(output, 1, 10000) and not (cd and cd.readyAt > time()) then
                local casts, cost, u, leaves, dependencies, uncertain = math.ceil(quantity / output), 0, clone(usage), {}, {}, false
                for _, mat in ipairs(r.reagents) do
                    local mk, ambiguous = A.KeyForLink(mat.id)
                    local sub; sub, u = self:Source(mk, mat.quantity * casts, nextPath, u, depth + 1, budget)
                    if ambiguous or not sub.cost then cost = nil; break end
                    cost = cost + sub.cost; uncertain = uncertain or sub.estimated
                    for _, leaf in ipairs(sub.leaves or {}) do leaves[#leaves + 1] = leaf end
                    for _, dep in ipairs(sub.dependencies or {}) do dependencies[#dependencies + 1] = dep end
                end
                if cost then
                    dependencies[#dependencies + 1] = {recipeID = r.id, count = casts}
                    candidates[#candidates + 1] = {cost = cost, method = "Craft", usage = u, leaves = leaves, dependencies = dependencies,
                        recipe = r, casts = casts, output = casts * output, estimated = uncertain}
                end
            end
        end
    end
    table.sort(candidates, function(a, b) return a.cost < b.cost end)
    local best = candidates[1] or {method = "Unknown", reason = book and "Insufficient observed supply" or "No complete quote", leaves = {}}
    if budget.left < 0 then best.estimated, best.reason = true, "Planning limit reached; cheaper paths may exist" end
    best.key, best.quantity = key, quantity
    return best, best.usage or usage
end
function P:AddQueue(id, quantity, front)
    local r, s = self:KnownRecipe(id), self:State()
    if not r or r.incomplete or r.disabled or not P.Whole(quantity, 1, 10000) then return false, "Select a complete learned recipe and 1-10000 crafts." end
    if self.craftRun then return false, "Wait for the current craft to settle." end
    for i, e in ipairs(s.craftQueue) do
        if tostring(e.recipeID) == tostring(id) then
            if e.count + quantity > 10000 then return false, "Recipe queue limit is 10000 crafts." end
            e.count = e.count + quantity
            if front and i > 1 then table.remove(s.craftQueue, i); table.insert(s.craftQueue, 1, e) end
            self:Changed(); return true
        end
    end
    local e = {recipeID = id, count = quantity, at = time()}
    if front then table.insert(s.craftQueue, 1, e) else s.craftQueue[#s.craftQueue + 1] = e end
    self:Changed(); return true
end
function P:RemoveQueue(entry)
    if self.craftRun then return false end
    for i, e in ipairs(self:State().craftQueue) do if e == entry then table.remove(self:State().craftQueue, i); self:Changed(); return true end end
    return false
end
function P:QueueRows()
    local rows = {}
    for _, e in ipairs(self:State().craftQueue) do
        local r = self:KnownRecipe(e.recipeID)
        rows[#rows + 1] = {name = r and r.name or "Recipe unavailable: " .. tostring(e.recipeID), key = r and r.key or A.BasicKey(0),
            recipe = r, queue = e, quantity = e.count, status = r and r.profession or "Reimport your profession"}
    end
    return rows
end
function P:QueuePlan()
    local signature = A.AnalyticsRevision() .. ":" .. self.revision
    if self.plan and self.plan.signature == signature and self.plan.state == A.features then return self.plan end
    local plan = {signature = signature, state = A.features, rows = {}, leaves = {}, dependencies = {}, cost = 0, complete = true, estimated = false}
    local needs, order, pending, usage = {}, {}, {}, {}
    for _, e in ipairs(self:State().craftQueue) do
        local r = self:KnownRecipe(e.recipeID)
        if r and not r.incomplete then
            local k = A.Key(r.key); pending[k] = (pending[k] or 0) + e.count * (r.minimumOutput or r.output)
            for _, mat in ipairs(r.reagents) do
                local key, ambiguous = A.KeyForLink(mat.id); k = A.Key(key)
                if not needs[k] then needs[k] = {key = key, quantity = 0, ambiguous = ambiguous}; order[#order + 1] = k end
                needs[k].quantity = needs[k].quantity + mat.quantity * e.count
            end
        else plan.complete = false end
    end
    -- Reserve all direct owned inputs before exploring optional intermediates.
    for _, k in ipairs(order) do
        local row = needs[k]; local stock = self:Stock(row.key, A.Option("includeAlts"), false)
        usage["stock:" .. k] = math.min(row.quantity, stock.bags + stock.bank + stock.mail)
    end
    local budget = {left = 1024}
    for _, k in ipairs(order) do
        local row = needs[k]; local stock = self:Stock(row.key, A.Option("includeAlts"), false)
        row.owned = math.min(row.quantity, stock.bags + stock.bank + stock.mail)
        row.queued = math.min(math.max(0, row.quantity - row.owned), pending[k] or 0)
        row.missing = math.max(0, row.quantity - row.owned - row.queued)
        row.name = A.ResolveName(row.key); row.stock = stock
        -- Owned materials carry their replacement value; only missing inputs
        -- contribute to the cash/material shopping plan below.
        local valuation = A.MarketEstimate(row.key).price
        row.ownedValue = valuation and row.owned * valuation
        if row.owned > 0 and not valuation then plan.complete = false end
        if row.ownedValue then plan.cost = plan.cost + row.ownedValue end
        if row.missing > 0 then
            row.source, usage = self:Source(row.key, row.missing, {}, usage, 0, budget)
            if row.ambiguous or not row.source.cost then plan.complete = false
            else plan.cost = plan.cost + row.source.cost end
            plan.estimated = plan.estimated or row.source.estimated
            for _, leaf in ipairs(row.source.leaves or {}) do plan.leaves[#plan.leaves + 1] = leaf end
            for _, dep in ipairs(row.source.dependencies or {}) do plan.dependencies[#plan.dependencies + 1] = dep end
        end
        plan.rows[#plan.rows + 1] = row
    end
    if not plan.complete then plan.cost = nil end
    self.plan = plan; return plan
end
function P:PrepareDependencies()
    local dependencies = self:QueuePlan().dependencies
    if self.craftRun then return 0 end
    local added = 0
    -- Reverse prepend preserves dependency-before-parent order.
    for i = #dependencies, 1, -1 do local d = dependencies[i]; if self:AddQueue(d.recipeID, d.count, true) then added = added + 1 end end
    self:Changed(); return added
end
function P:ShopQueue()
    local plan, rows, index = self:QueuePlan(), {}, {}
    for _, leaf in ipairs(plan.leaves) do
        if leaf.method == "Auction" then
            local k = A.Key(leaf.key); local row = index[k]
            if not row then row = {key = leaf.key, name = A.ResolveName(leaf.key), quantity = 0, maximum = 0}; rows[#rows + 1] = row; index[k] = row end
            row.quantity = row.quantity + leaf.quantity; row.maximum = math.max(row.maximum, math.ceil(leaf.maximum or 0))
        end
    end
    A.db.lists["Profession queue"] = rows; A.Market.listName = "Profession queue"
    if A.ahOpen then
        A.OpenSuite("Shopping"); A.suite.listName:SetText("Profession queue"); A.Market.rows, A.Market.view = rows, "saved"; A.RefreshSuite()
    end
    return #rows, plan.complete and "Shopping list saved. Refresh live prices before buying." or "Partial shopping list saved; resolve unknown sources in Materials."
end
function P:SaveRestock(id, target, minimum, cap)
    local r = self:KnownRecipe(id)
    if not r or not P.Whole(target, 0, 100000) or not P.Whole(minimum, 0, 1e12) or not P.Whole(cap, 1, 10000) then return false end
    self:State().craftRestock[tostring(id)] = {recipeID = id, target = target, minimum = minimum, cap = cap}
    self:Changed(); return true
end
function P:RestockRows()
    local rows = {}
    for _, rule in pairs(self:State().craftRestock) do
        local r = self:KnownRecipe(rule.recipeID)
        if r then
            local stock = self:Stock(r.key, A.Option("includeAlts"), true)
            local output = r.minimumOutput or r.output or 1
            local n = math.min(rule.cap, math.ceil(math.max(0, rule.target - stock.total) / output))
            local quote = n > 0 and self:Returns(r, n) or self:Returns(r, 1)
            local profitable = quote.profit and quote.profit / quote.quantity >= rule.minimum
            rows[#rows + 1] = {key = r.key, recipe = r, name = r.name, rule = rule, stock = stock, quantity = n,
                profit = quote.profit, ready = n > 0 and profitable and not quote.stale and not quote.incomplete,
                status = n == 0 and "Stock target met" or not profitable and "Below minimum / unknown profit" or quote.stale and "Refresh stale prices" or "Ready to queue"}
        end
    end
    table.sort(rows, function(a, b) return a.name < b.name end); return rows
end
function P:QueueRestock()
    local n = 0
    for _, row in ipairs(self:RestockRows()) do if row.ready and self:AddQueue(row.recipe.id, row.quantity) then n = n + 1 end end
    return n
end
function P:SaveGroup(name, rule, key)
    if not name or name == "" or #name > 40 or not rule or not P.Whole(rule.minimum, 0, 1e12)
        or not P.Whole(rule.normal, math.max(1, rule.minimum), 1e12) or not P.Whole(rule.maximum, rule.normal, 1e12)
        or not P.Whole(rule.cap, 1, 100000) or not P.Whole(rule.keep, 0, 100000) or not P.Whole(rule.expirations, 0, 10000)
        or not P.Whole(rule.duration, 1, 3) then return false end
    local old = self:State().sellGroups[name]; rule.items = old and old.items or {}
    if key then
        for _, group in pairs(self:State().sellGroups) do group.items[A.Key(key)] = nil end
        rule.items[A.Key(key)] = A.Market.CopyKey(key)
    end
    self:State().sellGroups[name] = rule; self:Changed(); return true
end
function P:GroupFor(key)
    for name, group in pairs(self:State().sellGroups) do if group.items[A.Key(key)] then return group, name end end
end
function P:GroupProfile(key)
    local g = self:GroupFor(key); if not g then return end
    return {floor = g.minimum, price = g.normal, duration = g.duration, quantity = g.cap}
end
function P:ValidateGroup(row, quantity, price)
    local g = self:GroupFor(row.key); if not g then return true end
    if price < g.minimum or price > g.maximum then return false, "Price is outside the group's minimum / maximum." end
    local stock = self:Stock(row.key, false, false)
    -- Keep stock uses live bags; stale bank/mail snapshots cannot authorize a sale.
    local bags = A.BagSnapshot().counts[A.Key(row.key)] or 0
    if bags - quantity < g.keep then return false, "This would use the group's keep-in-bags stock." end
    local inv = A.db.inventory and A.db.inventory[A.Market.scope]
    if not inv or not inv.auctions or time() - inv.auctions.at > 60 then return false, "Refresh your auctions before applying this group's posting cap." end
    if stock.auctions + quantity > g.cap then return false, "This would exceed the group's active unit cap." end
    if g.expirations > 0 and self:SalesMetrics(row.key, 90).expires >= g.expirations then return false, "Group expiration limit reached. Review its rule before posting again." end
    return true
end
