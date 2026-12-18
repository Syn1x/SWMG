local _, A = ...
local P = A.Profession
-- The requested count is in recipe casts. The accounting observer below
-- separately verifies inventory and costs for individual outputs.
function P:RequestCraftBatch(recipe, quantity, fn, id)
    local previous=self.requestedBatch
    local batch={recipe=recipe, spell=self.RecipeSpellID(recipe), total=quantity, done=0, spells=0, seenCasts={},
        db=A.db, scope=A.Market.scope, lastActivity=GetTime()}
    -- Some profession clients report the first result without a start event.
    -- Capture a baseline before dispatch. A request alone never consumes lots.
    if recipe.ownerVerified and not recipe.incomplete and recipe.key and recipe.reagents then
        batch.before=A.BagSnapshot(false,true)
    end
    -- The client can dispatch craft events from inside the API call.
    self.requestedBatch=batch
    local ok,result=pcall(fn,id,quantity)
    if not ok or result==false then self.requestedBatch=previous end
    A.RefreshCraftBatchBars()
    return ok and result~=false
end

local function finishBatch(batch,status)
    batch.status=status
    batch.hideAt=GetTime()+4
    A.RefreshCraftBatchBars()
end

function P:CraftBatchTick()
    local b=self.requestedBatch
    if not b then return end
    local now=GetTime()
    if b.db~=A.db or b.scope~=A.Market.scope or (b.hideAt and now>=b.hideAt) then
        self.requestedBatch=nil
        A.RefreshCraftBatchBars()
    elseif not b.status and ((b.stopAt and now>=b.stopAt and not self.Call(UnitCastingInfo,"player")) or now-b.lastActivity>45) then
        finishBatch(b,b.stopAt and "Stopped" or "Unconfirmed")
    end
end

local function batchEvent(b,event,unit,guid,spell)
    if b.status or b.db~=A.db or b.scope~=A.Market.scope then return end
    if event=="UPDATE_TRADESKILL_CAST_STOPPED" or event=="TRADE_SKILL_CLOSE" then
        -- A final receipt can follow the native repeat-stop notification.
        if unit~=true then b.stopAt=GetTime()+2 end
        return
    end
    if event=="TRADE_SKILL_CRAFT_BEGIN" then
        if b.spell and unit~=b.spell then finishBatch(b,"Stopped")
        else b.lastActivity=GetTime(); b.stopAt=nil end
        return
    end
    local done
    if event=="TRADE_SKILL_ITEM_CRAFTED_RESULT" then
        -- Some clients report only the item result. Once player spell receipts
        -- arrive, they identify individual casts even for multi-output recipes.
        if b.spells>0 or type(unit)~="table" or unit.itemID~=b.recipe.itemID
            or unit.isEnchant or unit.bonusCraft or unit.firstCraftReward or unit==b.lastResult then return end
        if b.cast and b.resultCast==b.cast then return end
        b.lastResult,b.resultCast=unit,b.cast
        done=b.done+1
    elseif unit=="player" and spell then
        if b.spell~=spell then
            if b.spell or P.Call((C_Spell or {}).GetSpellName or GetSpellInfo,spell)~=b.recipe.name then return end
            b.spell=spell
        end
        if event=="UNIT_SPELLCAST_START" then
            b.cast,b.lastActivity,b.stopAt=guid,GetTime(),nil
            return
        elseif event=="UNIT_SPELLCAST_FAILED" or event=="UNIT_SPELLCAST_INTERRUPTED" then
            if guid and (b.seenCasts[guid] or b.cast and guid~=b.cast) then return end
            finishBatch(b,"Stopped")
            return
        elseif event~="UNIT_SPELLCAST_SUCCEEDED" then return end
        if guid then
            if b.seenCasts[guid] then return end
            b.seenCasts[guid]=true
        end
        if b.cast==guid then b.cast=nil end
        b.spells=b.spells+1
        done=math.max(b.done,b.spells)
    else return end
    b.done,b.lastActivity=math.min(b.total,done),GetTime()
    if b.done==b.total then finishBatch(b,"Complete") else A.RefreshCraftBatchBars() end
end

local function startCraft(r,snapshot)
    if not r.key or not r.reagents or not next(r.reagents) then return end
    local required,keys={},{}
    for _,mat in ipairs(r.reagents) do
        local key=mat.id and A.KeyForLink(mat.id)
        if not key or not P.Whole(mat.quantity,1,100000) then return end
        local k=A.Key(key)
        required[k],keys[k]=(required[k] or 0)+mat.quantity,key
    end
    snapshot=snapshot or A.BagSnapshot(false,true)
    return {recipe=r,before=snapshot,required=required,keys=keys,started=GetTime(),
        costOrder=A.CraftReceiptOrder(r),
        reservationWatch=A.TrackCraftReservation(r,snapshot),spells=0,results=0,casts={}}
end

function P:ObserveCraft(id,fromSpell)
    if not id then return end
    local r=A.FeatureState().recipes[tostring(id)]
    if r and not r.ownerVerified then r=nil end
    local batch=self.requestedBatch
    if batch and not batch.status and batch.db==A.db and batch.scope==A.Market.scope
        and batch.spell==id and batch.recipe.ownerVerified then r=batch.recipe end
    -- Avoid a profession scan for each unrelated player spell.
    if not r and not fromSpell then
        for _,candidate in pairs(self:State().recipes) do
            if candidate.ownerVerified and (self.RecipeSpellID(candidate)==id or candidate.id==id) then r=candidate;break end
        end
    end
    if not r or r.incomplete then return end
    self.lastCraft=nil
    local run=self.craftRun
    if run then
        self:TransactionTick()
        if self.craftRun then
            -- The next start can overtake BAG_UPDATE_DELAYED. Keep the first
            -- baseline until the confirmed casts have actually settled.
            if run.confirmed then
                run.nextRecipe=r
                if self.RecipeSpellID(run.recipe)==self.RecipeSpellID(r) then return end
                run.bagChanged=true
                self:TransactionTick()
                return
            elseif self.RecipeSpellID(run.recipe)==self.RecipeSpellID(r) then return end
        end
    end
    local before
    if batch and batch.recipe==r then
        if batch.db==A.db and batch.scope==A.Market.scope and GetTime()-batch.lastActivity<2 then before=batch.before end
        batch.before=nil
    end
    self.craftRun=startCraft(r,before)
end

-- Each reagent is read from the FIFO ledger once per bag update. Keep its
-- component costs separate so one missing vial cannot unprice the batch.
local function recordCrafts(run,casts,yield)
    local r=run.recipe
    local materials={}
    for k,n in pairs(run.required) do
        local key=run.keys and run.keys[k]
        if not key then
            for _,mat in ipairs(r.reagents) do
                local candidate=A.KeyForLink(mat.id)
                if A.Key(candidate)==k then key=candidate;break end
            end
        end
        if not key then return end
        materials[#materials+1]={key=key,n=n,lots={},index=1}
    end
    for _,m in ipairs(materials) do A.CostLots(m.key,m.n*casts,true,run.before.at,m.lots,run.costOrder) end
    local entry
    for i=1,casts do
        local inputs,cost,complete={},0,true
        for _,m in ipairs(materials) do
            local left,known,paid=m.n,0,0
            while left>0 and m.lots[m.index] do
                local lot=m.lots[m.index]
                local n=math.min(left,lot.quantity)
                if lot.unitCost then known,paid=known+n,paid+lot.unitCost*n end
                lot.quantity,left=lot.quantity-n,left-n
                if lot.quantity==0 then m.index=m.index+1 end
            end
            inputs[#inputs+1]={key=m.key,quantity=m.n,cost=known==m.n and paid or nil,knownCost=paid,
                knownQuantity=known~=m.n and known or nil}
            if known~=m.n then
                A.CostCheck("inputs",r.name,"missing "..(m.n-known).." x reagent #"..m.key.itemID)
            end
            cost,complete=cost+paid,complete and known==m.n
        end
        entry=A.AddLedger({kind="Craft output",key=A.Market.CopyKey(r.key),name=r.name,link=r.link,
            quantity=yield,remaining=yield,unitCost=complete and cost/yield or nil,cost=complete and cost or nil,
            recipeID=r.id,inputs=inputs,cash=0,source=complete and "Confirmed craft; recorded ingredient costs" or "Confirmed craft; some ingredient costs unknown"})
        A.CostCheck(complete and "complete" or "partial")
    end
    return entry
end

function P:TransactionTick()
    local run=self.craftRun
    if not run then return end
    if GetTime()-run.started>45 then
        if run.confirmed then A.CostCheck("missed",run.recipe.name,"bag changes did not match the recipe") end
        self.craftRun=nil;self.status="Craft tracking timed out. No cost was recorded.";return
    end
    if not run.confirmed then return end
    local confirmed=math.max(1,run.spells or 0,run.results or 0)
    if run.bagChanged then
        run.after=A.BagSnapshot(false,true)
        run.bagChanged=nil
        A.ReconcileCraftReservations(run,run.after.counts)
    elseif not run.after or (run.checkedQuantity==run.quantity and run.checkedCount==confirmed) then return end
    run.checkedQuantity,run.checkedCount=run.quantity,confirmed
    local before,after,r=run.before.counts,run.after.counts,run.recipe
    local output=A.Key(r.key)
    local quantity=(after[output] or 0)-(before[output] or 0)
    if quantity<=0 then return end
    local casts
    for k,n in pairs(run.required) do
        local count=((before[k] or 0)-(after[k] or 0))/n
        if not P.Whole(count,1,confirmed) or casts and casts~=count then return end
        casts=count
    end
    if not casts or quantity%casts~=0 then return end
    local yield=quantity/casts
    if run.quantity and run.quantity~=yield then return end
    -- A shared bag update must still balance exactly. Never manufacture a
    -- receipt from a timer, a requested count, or unrelated inventory moves.
    for k,n in pairs(before) do
        if k~=output and not run.required[k] and (after[k] or 0)~=n then return end
    end
    for k,n in pairs(after) do
        if k~=output and not run.required[k] and (before[k] or 0)~=n then return end
    end
    self.craftRun=nil
    local entry=recordCrafts(run,casts,yield)
    if not entry then return end
    -- Some clients emit only one craft start per batch. Retain the last
    -- verified snapshot briefly without keeping trading locked between casts.
    local batch=self.requestedBatch
    if batch and batch.recipe.id==r.id and batch.db==A.db and batch.scope==A.Market.scope then
        batch.accounted=(batch.accounted or 0)+casts
    else batch=nil end
    self.lastCraft={recipe=r,after=run.after,at=GetTime(),db=A.db,scope=A.Market.scope,casts=run.casts,
        result=run.lastResult,batch=batch}
    if (run.spells or 0)>casts or run.nextRecipe or (batch and batch.accounted<batch.total and confirmed>casts) then
        local nextRun=startCraft(run.nextRecipe or r,run.after)
        self.craftRun=nextRun
        if nextRun and confirmed>casts then
            nextRun.spells,nextRun.results=math.max(0,(run.spells or 0)-casts),math.max(0,(run.results or 0)-casts)
            nextRun.confirmed,nextRun.quantity,nextRun.casts=true,run.quantity,run.casts
        end
    end
    self.status="Created "..quantity.." x "..A.ItemLabel(r)..". "..entry.source.."."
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
function P:AppendTooltip(tooltip, row)
    if not IsShiftKeyDown or not IsShiftKeyDown() or tooltip.faProfessionAdded then return end
    tooltip.faProfessionAdded = true
    local recipes = self:OutputRecipes(row.key)
    if #recipes > 0 then
        local q = self:Returns(recipes[1], 1)
        tooltip:AddDoubleLine(A.ValueText("Craft cost","cost",q.cost), A.MoneyText(q.cost,"cost","Unknown"), 1, 1, 1, 1, 1, 1)
        tooltip:AddDoubleLine(A.ProfitText("Best craft use",q.best and q.bestProfit), A.ProfitText(q.best and (q.best .. " (" .. A.Money(q.bestProfit) .. ")") or "Unpriced",q.best and q.bestProfit), 1, 1, 1, 1, 1, 1)
    end
end
function P:Event(event, arg, arg2, arg3)
    local batch=self.requestedBatch
    if batch and batch.before and not self.craftRun and not batch.status and batch.db==A.db
        and batch.scope==A.Market.scope and GetTime()-batch.lastActivity<=45 then
        local result=event=="TRADE_SKILL_ITEM_CRAFTED_RESULT" and type(arg)=="table" and arg.itemID==batch.recipe.itemID
            and not arg.isEnchant and not arg.bonusCraft and not arg.firstCraftReward
        local cast=event=="UNIT_SPELLCAST_SUCCEEDED" and arg=="player" and arg3 and arg3==batch.spell
        if result or cast then
            local run=startCraft(batch.recipe,batch.before)
            batch.before=nil
            if run then run.bagChanged=true;self.craftRun=run end
        end
    end
    if self.requestedBatch then batchEvent(self.requestedBatch,event,arg,arg2,arg3) end
    A.CraftReservationEvent(event,arg,arg2,arg3)
    if event=="UNIT_SPELLCAST_START" and arg=="player" then self:ObserveCraft(arg3,true)
    elseif event == "TRADE_SKILL_CRAFT_BEGIN" then self:ObserveCraft(arg)
    elseif event == "TRADE_SKILL_ITEM_CRAFTED_RESULT" and type(arg) == "table" then
        local run,previous=self.craftRun,self.lastCraft
        -- Some clients emit a single start and one result per cast, without
        -- spell successes. Resume only the same requested batch. The exact
        -- reagent and output deltas are still required before posting costs.
        if not run and previous and previous.batch and previous.batch==batch and batch.spells==0 and batch.accounted<batch.total
            and (not batch.status or batch.status=="Complete") and previous.result and previous.result~=arg
            and previous.db==A.db and previous.scope==A.Market.scope and GetTime()-previous.at<=45
            and batch.recipe.itemID==arg.itemID and previous.recipe.itemID==arg.itemID
            and not arg.isEnchant and not arg.firstCraftReward and not arg.bonusCraft then
            run=startCraft(previous.recipe,previous.after)
            if run then run.bagChanged=true;self.craftRun=run end
        end
        if not run then return end
        if not arg.isEnchant and not arg.firstCraftReward and not arg.bonusCraft and arg.itemID==run.recipe.itemID and arg~=run.lastResult then
            local old=math.max(run.spells or 0,run.results or 0)
            run.lastResult,run.results=arg,(run.results or 0)+1
            if run.results>old then run.nextRecipe=nil end
            run.confirmed,run.quantity,run.started=true,arg.quantity,GetTime()
        end
    elseif event == "TRADE_SKILL_DETAILS_UPDATE" then
        for _, r in pairs(self:State().recipes) do if r.ownerVerified and r.profession == self.currentProfession then self:QueueMetadata(r) end end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" and arg == "player" then
        local run,previous=self.craftRun,self.lastCraft
        if not run and previous and arg2 and arg3 and previous.db==A.db and previous.scope==A.Market.scope
            and GetTime()-previous.at<=45 and self.RecipeSpellID(previous.recipe)==arg3
            and previous.casts and not previous.casts[arg2] then
            run=startCraft(previous.recipe,previous.after)
            if run then
                run.bagChanged=true
                self.craftRun=run
            end
        end
        if run and arg3 and self.RecipeSpellID(run.recipe)==arg3 and (not arg2 or not run.casts[arg2]) then
            if arg2 then run.casts[arg2]=true end
            run.spells=(run.spells or 0)+1
            if run.spells>(run.results or 0) then run.nextRecipe=nil end
            run.confirmed,run.started=true,GetTime()
        end
        if self.gather then
            local api = C_Spell or {}; local name = P.Call(api.GetSpellName or GetSpellInfo, arg3)
            for _, id in ipairs({2575, 2366, 7620, 8613}) do
                if name and name == P.Call(api.GetSpellName or GetSpellInfo, id) then self.gatherSpell = GetTime() + (id == 7620 and 45 or 15); break end
            end
        end
    elseif (event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED") and arg == "player" then
        local run=self.craftRun
        if run and self.RecipeSpellID(run.recipe)==arg3 then
            run.nextRecipe=nil
            if not run.confirmed then self.craftRun=nil end
        end
    elseif event == "BAG_UPDATE_DELAYED" then
        if self.craftRun then self.craftRun.bagChanged = true end
        self.plan = nil
    elseif event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then self:CaptureVendor()
    elseif event == "MERCHANT_CLOSED" and A.CancelVendorCapture then A.CancelVendorCapture()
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
    elseif event=="PLAYER_LOGOUT" or event=="PLAYER_REGEN_DISABLED" then
        if self.craftRun and self.craftRun.confirmed then self.craftRun.bagChanged=true;self:TransactionTick() end
        self.lastCraft=nil
        if event=="PLAYER_LOGOUT" then self:GatherStop() end
        if self.craftRun and not self.craftRun.confirmed then self.craftRun=nil end
    end
end
