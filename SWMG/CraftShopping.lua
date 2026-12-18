local _, A = ...
local M = A.Market
local function whole(n, low, high)
    return type(n)=="number" and n==n and n>=low and n<=high and n==math.floor(n)
end
local function recipeKey(r)
    if not r or not r.key then return end
    local parts={tostring(r.id),A.Key(r.key),tostring(r.output),tostring(r.minimumOutput),tostring(r.incomplete)}
    for _,v in ipairs(r.reagents or {})do parts[#parts+1]=tostring(v.id).."="..tostring(v.quantity)end
    return table.concat(parts,"/")
end
local function reservationKey(r)
    return r and r.key and (tostring(r.id).."/"..A.Key(r.key)) or nil
end
-- Capture before the bag event consumes the reservation. Only a delivered
-- order provides a stronger match than ordinary inventory FIFO.
function A.CraftReceiptOrder(recipe)
    local key=reservationKey(recipe)
    local shopping=A.FeatureState().craftShopping
    local order=shopping and shopping.orders and shopping.orders[key]
    if not order then return end
    local amounts={}
    for k,n in pairs(order.amounts) do
        local credit=shopping.items and shopping.items[k]
        if credit and credit.incoming==0 and credit.bags>0 then
            amounts[k]=math.min(n,credit.bags)
        end
    end
    if next(amounts) then return {key=key,amounts=amounts,at=order.at} end
end
local function materialLimits(recipe)
    local key=recipeKey(recipe);if not key then return end
    local cache=A.craftMaterialLimits
    if not cache or cache.state~=A.FeatureState() or cache.scope~=M.scope then
        cache={state=A.FeatureState(),scope=M.scope,rows={},order={}};A.craftMaterialLimits=cache
    end
    if not cache.rows[key] then
        if #cache.order>=100 then cache.rows[table.remove(cache.order,1)]=nil end
        -- Only manual edits carry over to another check. Automatic amounts
        -- are display values from the last live check for this recipe.
        cache.rows[key]={manual={},automatic={},revision=0};cache.order[#cache.order+1]=key
    end
    return cache.rows[key]
end
function A.CraftMaterialLimitText(recipe,id)
    local limits=materialLimits(recipe)
    return limits and (limits.manual[id] or limits.automatic[id]) or "Auto"
end
function A.SetCraftMaterialLimit(recipe,id,text)
    local limits=materialLimits(recipe);if not limits then return end
    text=(text or ""):match("^%s*(.-)%s*$")
    if text=="" or text:lower()=="auto" then text=nil end
    if limits.manual[id]==text and not limits.automatic[id] then return end
    limits.manual[id],limits.automatic[id]=text,nil
    limits.revision=limits.revision+1
    A.craftMaterialLimitRevision=(A.craftMaterialLimitRevision or 0)+1
    local plan=A.craftMaterialOrder
    if plan and not plan.firstAid and plan.limits==limits then
        A.StopCraftMaterialOrder();plan.status="Material limit changed. Check prices again.";M:Status(plan.status)
    end
    A.uiRevision=(A.uiRevision or 0)+1
end
local function limitText(copper)
    local g=math.floor(copper/10000);local s=math.floor(copper%10000/100);local c=copper%100
    return ((g>0 and g.."g " or "")..(s>0 and s.."s " or "")..(c>0 and c.."c" or g==0 and s==0 and "0c" or "")):gsub("%s+$","")
end
A.CraftMaterialMoneyText=limitText
function A.CraftMaterialMatches(plan, recipe, target)
    return plan and plan.state==A.FeatureState() and plan.scope==M.scope
        and plan.recipeKey==recipeKey(recipe) and plan.target==target
        and (plan.firstAid or not plan.limits or (plan.limits==materialLimits(recipe) and plan.limitRevision==plan.limits.revision))
end
local function current(plan)
    if plan and plan.firstAid then return plan==A.craftMaterialOrder and A.FirstAidOrderCurrent(plan) end
    if plan and plan.writ then return plan==A.craftMaterialOrder and A.WritOrderCurrent(plan) end
    local f=A.suite
    return plan==A.craftMaterialOrder and plan.state==A.FeatureState() and plan.scope==M.scope
        and f and A.FrameVisible(f) and f.tab=="Crafting" and f.selected
        and A.CraftMaterialMatches(plan,f.selected.recipe,tonumber(f.craftMakeCount:GetText()))
end
local function receipts()
    local saved=A.craftMaterialReceipts
    if not saved or saved.state~=A.FeatureState() or saved.scope~=M.scope then
        local state=A.FeatureState()
        state.craftShopping=state.craftShopping or {items={},orders={}}
        saved={state=state,scope=M.scope,items=state.craftShopping.items,orders=state.craftShopping.orders}
        A.craftMaterialReceipts=saved
    end
    return saved.items,saved.orders
end
local function changedReservations()
    A.craftMaterialRevision=(A.craftMaterialRevision or 0)+1
    A.uiRevision=(A.uiRevision or 0)+1
end
local function reservedTotals(orders,except)
    local totals={}
    for id,order in pairs(orders)do if id~=except then
        for key,n in pairs(order.amounts)do totals[key]=(totals[key] or 0)+n end
    end end
    return totals
end
local function pruneOrders(orders)
    for id,order in pairs(orders)do
        for key,n in pairs(order.amounts)do if n<=0 then order.amounts[key]=nil end end
        if not next(order.amounts)then orders[id]=nil end
    end
end
local function syncInventory(counts)
    if A.ReconcileCraftReservations then A.ReconcileCraftReservations(nil,counts) end
    local credits,orders=receipts()
    local changed=false
    for key,r in pairs(credits)do
        local count=counts[key] or 0
        local incoming=math.max(0,r.incoming-math.max(0,count-r.bags))
        if incoming~=r.incoming or count~=r.bags then changed=true end
        r.incoming,r.bags=incoming,count
    end
    -- Wait for a tracked craft to settle so its own allocation is consumed,
    -- even when the second recipe is crafted before the first one.
    if not A.Profession.craftRun and not A.PendingCraftReservations() then
        local totals=reservedTotals(orders)
        local sorted
        for key,n in pairs(totals)do
            local extra=n-(counts[key] or 0)-(credits[key] and credits[key].incoming or 0)
            if extra>0 then
                if not sorted then
                    sorted={};for id,order in pairs(orders)do sorted[#sorted+1]={id=id,order=order}end
                    table.sort(sorted,function(a,b)return a.order.at==b.order.at and a.id<b.id or a.order.at<b.order.at end)
                end
                for _,entry in ipairs(sorted)do
                local amounts=entry.order.amounts;local take=math.min(extra,amounts[key] or 0)
                if take>0 then amounts[key]=amounts[key]-take;extra=extra-take;changed=true end
                if extra==0 then break end
            end end
        end
        pruneOrders(orders)
    end
    if changed then changedReservations() end
    return counts
end
function A.SyncCraftMaterialInventory(counts)
    local state=A.FeatureState()
    if state and state.craftShopping then syncInventory(counts) end
end
local function inventory()
    return syncInventory(A.BagSnapshot(false, true).counts)
end
local function reserve(plan)
    local _,orders=receipts()
    -- Empty crates are consumed with vendor receipts, not by a craft event.
    if plan.forged then
        if orders[plan.reservationKey] then orders[plan.reservationKey]=nil;changedReservations() end
        return
    end
    local order=orders[plan.reservationKey] or {at=time(),amounts={}}
    if plan.buyFullBatch then
        -- Reserve only confirmed purchases, never inventory merely shown in
        -- Have. Keep earlier unconsumed batches without allocating twice.
        local changed=false
        for _,e in ipairs(plan.entries)do
            local amount=math.min(e.required,e.purchased or 0)
            local added=amount-(e.reservedPurchased or 0)
            if added>0 then
                local key=A.Key(e.key);order.amounts[key]=(order.amounts[key] or 0)+added
                e.reservedPurchased=amount;changed=true
            end
        end
        if changed then orders[plan.reservationKey]=order;changedReservations() end
        return
    end
    order.amounts={}
    for _,e in ipairs(plan.entries)do
        local amount=math.min(e.required,e.owned)
        if amount>0 then order.amounts[A.Key(e.key)]=amount end
    end
    orders[plan.reservationKey]=order;pruneOrders(orders);changedReservations()
end
function A.HasCraftMaterialReservation(recipe)
    local key=reservationKey(recipe);if not key then return false end
    local _,orders=receipts();return orders[key]~=nil
end
function A.ReleaseCraftMaterials(recipe)
    if M:Busy() or M.pending or A.Scanner:Busy() or A.Profession.craftRun then return false end
    local key=reservationKey(recipe);if not key then return false end
    local _,orders=receipts();orders[key]=nil
    if A.craftMaterialOrder and A.craftMaterialOrder.reservationKey==key then A.StopCraftMaterialOrder();A.craftMaterialOrder=nil end
    changedReservations()
    M:Status("Recipe materials released for other recipes. Your bags and purchased items are unchanged.")
    return true
end
function A.CraftMaterialsConsumed(recipe,required,counts)
    local state=A.FeatureState();if not state or not state.craftShopping then return end
    local _,orders=receipts();local order=orders[reservationKey(recipe)]
    if order then
        for key,n in pairs(required)do order.amounts[key]=math.max(0,(order.amounts[key] or 0)-n)end
        pruneOrders(orders);changedReservations()
    end
    if counts then syncInventory(counts) end
end
-- Reservations use confirmed craft events and their own material/output
-- deltas. Ledger reconciliation remains stricter and never receives inferred costs.
local function craftWatches()
    local state=A.FeatureState()
    local watches=A.reservationCrafts
    if not watches or watches.state~=state or watches.scope~=M.scope then
        watches={state=state,scope=M.scope,rows={}};A.reservationCrafts=watches
    end
    return watches.rows,watches
end
local function confirmations(w)
    return math.max(w.spells or 0,w.results or 0,w.fallback or 0)
end
function A.PendingCraftReservations()
    local watches=A.reservationCrafts
    if not watches or watches.state~=A.FeatureState() or watches.scope~=M.scope then return false end
    for _,w in pairs(watches.rows)do
        if GetTime()-w.at<=45 and confirmations(w)>w.applied then return true end
    end
    return false
end
function A.TrackCraftReservation(recipe,snapshot)
    if not A.HasCraftMaterialReservation(recipe) then return end
    local key=reservationKey(recipe);local watches,context=craftWatches();local w=watches[key]
    context.sequence=(context.sequence or 0)+1
    -- Consecutive crafts may start before the previous bag event arrives.
    -- Keep their first baseline and cumulative confirmations until it settles.
    if w and GetTime()-w.at<=45 and confirmations(w)>w.applied then w.at,w.sequence=GetTime(),context.sequence;return w end
    local counts=(snapshot or A.BagSnapshot(false, true)).counts
    local required,before={},{}
    for _,r in ipairs(recipe.reagents or {})do
        if not whole(r.id,1,10000000) or not whole(r.quantity,1,100000) then return end
        local k=A.Key(A.KeyForLink(r.id));required[k]=(required[k] or 0)+r.quantity
        before[k]=counts[k] or 0
    end
    local output=A.Key(recipe.key);before[output]=counts[output] or 0
    local yield=recipe.minimumOutput or recipe.output
    if not whole(yield,1,100000) or not next(required) then return end
    w={recipe=recipe,required=required,before=before,output=output,yield=yield,at=GetTime(),
        applied=0,spells=0,results=0,casts={},sequence=context.sequence}
    watches[key]=w
    return w
end
function A.ReconcileCraftReservations(run,counts)
    local state=A.FeatureState()
    if not state or not state.craftShopping then A.craftReservationsDirty=nil;return end
    local watches=craftWatches()
    -- Also supports a craft already being tracked when its confirmation arrives.
    if run and run.confirmed then
        local key=reservationKey(run.recipe);local w=run.reservationWatch
        if not w and not watches[key] then w=A.TrackCraftReservation(run.recipe,run.before);run.reservationWatch=w end
        if w and watches[key]==w then w.fallback=1 end
    end
    counts=counts or A.BagSnapshot(false, true).counts
    for key,w in pairs(watches)do
        if GetTime()-w.at>45 or not A.HasCraftMaterialReservation(w.recipe) then watches[key]=nil
        else
            local done=math.min(confirmations(w),math.floor(math.max(0,(counts[w.output] or 0)-w.before[w.output])/w.yield))
            for k,n in pairs(w.required)do
                done=math.min(done,math.floor(math.max(0,w.before[k]-(counts[k] or 0))/n))
            end
            if done>w.applied then
                local used={};for k,n in pairs(w.required)do used[k]=n*(done-w.applied) end
                w.applied=done;A.CraftMaterialsConsumed(w.recipe,used)
                if not A.HasCraftMaterialReservation(w.recipe) then watches[key]=nil end
            end
        end
    end
    A.craftReservationsDirty=nil
end
function A.CraftReservationEvent(event,arg,arg2,arg3)
    if event~="UNIT_SPELLCAST_SUCCEEDED" and event~="TRADE_SKILL_ITEM_CRAFTED_RESULT" then return end
    local watches=A.reservationCrafts
    if not watches or watches.state~=A.FeatureState() or watches.scope~=M.scope then return end
    local match
    if event=="UNIT_SPELLCAST_SUCCEEDED" and arg=="player" and type(arg3)=="number" then
        for _,w in pairs(watches.rows)do
            if GetTime()-w.at<=45 and (tonumber(w.recipe.spellID)==arg3 or tonumber(w.recipe.id)==arg3) then
                if not match or w.sequence>match.sequence then match=w end
            end
        end
        if match and (not arg2 or not match.casts[arg2]) then
            if arg2 then match.casts[arg2]=true end
            match.spells=match.spells+1;match.at=GetTime();A.craftReservationsDirty=true
        end
    elseif event=="TRADE_SKILL_ITEM_CRAFTED_RESULT" and type(arg)=="table" and arg.itemID and not arg.isEnchant then
        for _,w in pairs(watches.rows)do
            if GetTime()-w.at<=45 and w.recipe.itemID==arg.itemID and (not match or w.sequence>match.sequence) then match=w end
        end
        if match then match.results=match.results+1;match.at=GetTime();A.craftReservationsDirty=true end
    end
end
local function credited(plan,entry)
    return (plan.buyFullBatch or plan.forged) and (entry.purchased or 0) or entry.owned
end
local function requestedUnits(plan,entry)
    if not plan.requestedCrafts then return entry.required end
    return entry.required/plan.crafts*plan.requestedCrafts
end
local function unboughtBatch(plan)
    for _,e in ipairs(plan.entries)do
        if requestedUnits(plan,e)>(e.purchased or 0) then return true end
    end
    return false
end
local function updateNeeds(plan)
    local counts,credits,changed=inventory(),receipts(),false
    local _,orders=receipts();local other=reservedTotals(orders,plan.reservationKey)
    for _,e in ipairs(plan.entries)do
        local k=A.Key(e.key)
        e.bags=counts[k] or 0;e.incoming=credits[k] and credits[k].incoming or 0
        e.reserved=other[k] or 0
        e.owned=math.max(0,e.bags+e.incoming-e.reserved)
        local need=math.max(0,e.required-credited(plan,e))
        if e.need~=need then e.need=need;e.quote=nil;e.writPrices=nil;e.cost=need==0 and 0 or nil;changed=true end
        credits[k]=credits[k] or {bags=e.bags,incoming=0}
    end
    if changed then plan.ready=false end
    return changed
end
function A.RefreshCraftMaterialNeeds(plan)
    if plan and plan.state==A.FeatureState() and plan.scope==M.scope then return updateNeeds(plan)end
end
function A.CraftsForItems(recipe,target)
    if not whole(target,1,100000) then return nil,"Enter a whole item quantity from 1 to 100000." end
    if not recipe or recipe.incomplete or recipe.disabled or recipe.ambiguous or recipe.service then
        return nil,"Select a complete item recipe; import its profession if recipe data is missing."
    end
    local yield=recipe.minimumOutput or (recipe.output==1 and 1)
    if not whole(yield,1,100000) then return nil,"Minimum output is unknown. Import this recipe from its profession first." end
    local crafts=math.ceil(target/yield)
    if crafts>10000 then return nil,"This order exceeds 10000 crafts." end
    return crafts,yield
end
function A.CraftMaterialPlan(recipe, target, buyFullBatch)
    local crafts,yield=A.CraftsForItems(recipe,target)
    if not crafts then return nil,yield end
    local plan={recipe=recipe,recipeKey=recipeKey(recipe),state=A.FeatureState(),scope=M.scope,target=target,
        reservationKey=reservationKey(recipe),crafts=crafts,output=crafts*yield,entries={},spent=0,buyFullBatch=buyFullBatch==true,status="Check live material prices."}
    plan.limits=materialLimits(recipe);plan.limitRevision=plan.limits.revision
    local combined={}
    for _,r in ipairs(recipe.reagents or {})do
        if not whole(r.id,1,10000000) or not whole(r.quantity,1,100000) then return nil,"Recipe ingredients are incomplete." end
        local e=combined[r.id]
        if not e then
            local key,ambiguous,index=A.SavedMarketKey(A.BasicKey(r.id))
            if ambiguous then return nil,"A material variant is unclear. Update market or import the exact recipe." end
            if index and not index.ready then return nil,"Preparing saved item variants locally. Try again shortly." end
            e={key=key,name=r.name or A.ResolveName(key),required=0};combined[r.id]=e;plan.entries[#plan.entries+1]=e
        end
        e.required=e.required+r.quantity*crafts
        if e.required>100000 then return nil,"A material order exceeds 100000 items; reduce the quantity." end
    end
    if #plan.entries==0 then return nil,"This recipe has no usable ingredient data." end
    updateNeeds(plan)
    return plan
end
-- Display-only estimates never make a plan ready or become a purchase quote.
function A.CraftMaterialPreview(recipe,target,buyFullBatch)
    local plan,reason=A.CraftMaterialPlan(recipe,target,buyFullBatch)
    if not plan then return nil,reason end
    for _,e in ipairs(plan.entries)do
        local q=A.MarketEstimate(e.key)
        e.estimate=e.need==0 and 0 or not q.ambiguous and q.price and q.price*e.need or nil
    end
    return plan
end
function A.CraftMaterialCostText(entry)
    if entry.cost~=nil then return A.MoneyText(entry.cost,"cost") end
    return (entry.estimate~=nil and "~" or "")..A.MoneyText(entry.estimate,"cost")
end
-- Small quotes return in the original search callback. Large combinations
-- resume locally across frames, retaining the exact offers and approval caps.
local pricingThread
local function resumePricing(job,...)
    local previous=pricingThread
    pricingThread=job.thread
    local ok,err=coroutine.resume(job.thread,...)
    pricingThread=previous
    if not ok then
        A.StopCraftMaterialOrder()
        M:ReadTaskFailed(job.sequence,err)
    elseif coroutine.status(job.thread)=="suspended" then
        M.materialPricing=job
        if not job.announced then
            job.announced=true
            M:Status("Comparing whole-stack totals at the checked prices...")
        end
    end
end
local function pricingCallback(plan,fn)
    return function(...)
        resumePricing({plan=plan,sequence=M.sequence,thread=coroutine.create(fn)},...)
    end
end
function A.ResumeMaterialPricing()
    local job=M.materialPricing
    if not A.ahOpen or InCombatLockdown() or not current(job.plan) then
        M:Stop("Material check stopped. Check prices again when ready.");return
    end
    M.materialPricing=nil
    resumePricing(job)
end

-- Record only the units in the quote. Equal prices arrive together in the
-- sorted book, including when the whole-stack solver skips some listings.
local function addQuotedUnits(quote,price,quantity,cost)
    local tiers=quote.tiers
    local tier=tiers[#tiers]
    if not tier or tier.price~=price then
        tier={price=price,quantity=0,cost=0}
        tiers[#tiers+1]=tier
    end
    tier.quantity=tier.quantity+quantity
    tier.cost=tier.cost+cost
    quote.quantity=quote.quantity+quantity
    quote.cost=quote.cost+cost
    quote.highest=math.max(quote.highest,price)
end

-- The server sells an item auction as a whole lot. Compare the copper actually
-- spent for the requested quantity, including any unavoidable surplus.
local function lotQuote(lots,needed)
    local quote={commodity=false,lots=lots,cost=0,quantity=0,highest=0,tiers={}}
    for _,row in ipairs(lots) do
        addQuotedUnits(quote,row.price,row.quantity,row.total)
    end
    quote.extra=math.max(0,quote.quantity-needed)
    return quote
end

local function chooseLots(rows,needed,group,extras,partial)
    if #rows==0 then return end
    local size=rows[1].quantity
    local uniform=true
    for _,r in ipairs(rows) do if r.quantity~=size then uniform=false;break end end
    if uniform then
        local n=math.min(#rows,extras and math.ceil(needed/size) or math.floor(needed/size))
        while n>0 and n*size<needed and n*size%group~=0 do n=n-1 end
        if n==0 or n*size<needed and not partial then return end
        local lots={}
        for i=1,n do lots[i]=rows[i] end
        return lotQuote(lots,needed)
    end
    -- A cheapest-unit prefix that fills exactly is also the minimum total.
    local units=0
    for i,r in ipairs(rows) do
        units=units+r.quantity
        if units==needed then
            local lots={};for j=1,i do lots[j]=rows[j] end
            return lotQuote(lots,needed)
        elseif units>needed then break end
    end
    -- One best predecessor per reachable quantity. Defer updates until the end
    -- of each lot so a single auction cannot appear twice in a purchase.
    local states={[0]={quantity=0,cost=0}}
    local slice=pricingThread and coroutine.running()==pricingThread
    local work=0
    for _,r in ipairs(rows) do
        local updates={}
        for qty,previous in pairs(states) do
            work=work+1
            if slice and work>=1024 then work=0;coroutine.yield() end
            if qty<needed then
                local n,c=qty+r.quantity,previous.cost+r.total
                if extras or n<=needed then
                    local k=math.min(n,needed)
                    local best=updates[k] or states[k]
                    if (not best or c<best.cost or c==best.cost and n<best.quantity)
                        and (not states[needed] or c<=states[needed].cost) then
                        updates[k]={quantity=n,cost=c,row=r,previous=previous}
                    end
                end
            end
        end
        for k,node in pairs(updates) do
            states[k]=node;work=work+1
            if slice and work>=1024 then work=0;coroutine.yield() end
        end
    end
    local best=states[needed]
    if not best and partial then
        for qty,node in pairs(states) do
            if qty>0 and qty%group==0 and (not best or qty>best.quantity) then best=node end
        end
    end
    if not best then return end
    local reverse,lots={},{}
    while best.row do reverse[#reverse+1]=best.row;best=best.previous end
    for i=#reverse,1,-1 do lots[#lots+1]=reverse[i] end
    return lotQuote(lots,needed)
end

local function buyableListing(r,commodity)
    return (r.available or 0)>0 and type(r.price)=="number" and r.price>0
        and (commodity or not r.own and r.auctionID and not A.PurchasedAuctionHidden(r)
            and whole(r.quantity,1,100000) and whole(r.total,1,1e14))
end

local function automaticLimit(result)
    local lowest
    for _,r in ipairs(result.rows or {}) do
        if buyableListing(r,result.commodity) and (not lowest or r.price<lowest) then lowest=r.price end
    end
    return lowest and math.min(1e12,math.floor(lowest+20))
end

function A.CraftMaterialQuote(result,needed,maximum,group,allowExtras)
    if needed==0 then return {cost=0,quantity=0,extra=0} end
    if not result then return nil,"Price check unavailable" end
    group=group or 1
    if maximum~=nil and not whole(maximum,1,1e12) or not whole(group,1,100000) then return nil,"Invalid material price limit" end
    local extras=maximum==nil or allowExtras
    local safe={commodity=result.commodity,rows={},withinLimit=0}
    local seen={}
    local allSingles,groupedExtra=true,0
    for _,r in ipairs(result.rows or {}) do
        local item=not result.commodity
        if buyableListing(r,result.commodity)
            and (not item or not seen[r.auctionID] and (extras or r.quantity<=needed)) then
            if item then seen[r.auctionID]=true end
            if maximum and (r.price>maximum or item and r.total>r.quantity*maximum) then
                safe.nextAboveLimit=math.min(safe.nextAboveLimit or math.huge,math.max(r.price,item and r.total/r.quantity or 0))
            else
                safe.rows[#safe.rows+1]=r
                safe.withinLimit=safe.withinLimit+(item and r.quantity or r.available)
                if item then
                    if r.quantity~=1 then allSingles=false
                    elseif r.listedQuantity then groupedExtra=groupedExtra+A.ListingSupply(r)-1 end
                end
            end
        end
    end
    local groupedSingles=allSingles and groupedExtra>0
    if groupedSingles then safe.withinLimit=safe.withinLimit+groupedExtra end
    local target=math.min(needed,safe.withinLimit)
    if target<needed then target=math.floor(target/group)*group end
    local quote
    if target>0 and (maximum or target==needed) then
        if result.commodity or groupedSingles then
            quote={commodity=result.commodity,cost=0,quantity=0,highest=0,extra=0,lots={},tiers={}}
            -- A grouped price can quote several units but exposes only the next auction ID.
            -- The purchase button rechecks the remaining stock after its receipt.
            if groupedSingles then quote.lots[1]=safe.rows[1] end
            for _,r in ipairs(safe.rows) do
                local count=math.min(target-quote.quantity,A.ListingSupply(r))
                addQuotedUnits(quote,r.price,count,count*r.price)
                quote.choice=r
                if quote.quantity==target then break end
            end
        else
            quote=chooseLots(safe.rows,target,group,extras,maximum~=nil)
        end
    end
    if not quote then
        return nil,(maximum and ("No complete craft's worth of stock at or below "..A.Money(maximum).." per material") or "Not enough buyout stock"),safe
    end
    quote.partial,quote.maximum=quote.quantity<needed,maximum
    return quote,nil,safe
end
function A.CraftMaterialTotals(plan)
    local cost,missing,extra=0,0,0
    for _,e in ipairs(plan and plan.entries or {})do
        if e.need>0 then
            if e.cost==nil then missing=missing+1 else cost=cost+e.cost end
            extra=extra+(e.quote and e.quote.extra or 0)
        end
    end
    return cost,missing,extra
end
local function writEntry(plan,entry)
    return plan.writ and entry.key and entry.key.itemID==plan.writ
end
local function allowExtras(plan,entry)
    return plan.allowStackExtras and not writEntry(plan,entry)
end
local function materialQuote(plan,entry,result,needed,group)
    local single=writEntry(plan,entry) and not plan.forgedBatch and not plan.crateBatch
    local noun=plan.crate and "crate" or "writ"
    if single and needed>0 and needed~=1 then return nil,"A turn-in can buy only one "..noun end
    if plan.forgedBatch and result then
        local capped={commodity=result.commodity,rows={}}
        for _,r in ipairs(result.rows or {})do
            if r.price and r.price<=plan.forgedCeiling and (result.commodity or r.total and r.quantity and r.quantity>0 and r.total/r.quantity<=plan.forgedCeiling)then
                capped.rows[#capped.rows+1]=r
            end
        end
        result=capped
    end
    local quote,why,safe=A.CraftMaterialQuote(result,needed,entry.unitMaximum,group,allowExtras(plan,entry))
    if single and needed>0 then
        if quote and (quote.quantity~=1 or (quote.extra or 0)>0)then quote=nil end
        if not quote and result then
            local prices=entry.writPrices
            if prices and prices.quote and entry.unitMaximum and prices.quote.highest>entry.unitMaximum then
                why="Single "..noun.." now costs "..A.Money(prices.quote.cost).."; checked price was "..A.Money(entry.unitMaximum)..". Check prices again"
            else
                why="No single-copy "..noun.." available"..(prices and prices.stack and (". Cheapest stack: "..prices.stack.quantity.." for "..A.Money(prices.stack.total)) or "")..". Larger stacks are excluded"
            end
        end
    end
    return quote,why,safe
end
-- Only a full live search can explain which tier blocked the original order.
-- Balancing a batch requotes already-filtered rows and must retain that observation.
local function recordLimitTier(plan,entry,safe)
    if plan.buyFullBatch then
        local remaining=requestedUnits(plan,entry)-(entry.purchased or 0)
        entry.nextAboveLimit=safe and safe.withinLimit<remaining and safe.nextAboveLimit or nil
    end
end
function A.CraftMaterialProgressText(plan,entry)
    if not plan or plan~=A.craftMaterialOrder or not plan.buyFullBatch then return end
    if not entry then
        -- A pending purchase or a stopped attempt belongs to the ingredient being checked.
        if plan.activeMaterial and plan.activeMaterial.need>0 then entry=plan.activeMaterial end
        if not entry and not plan.auto and not plan.checking then
            for _,material in ipairs(plan.entries)do
                if material.nextAboveLimit and (material.purchased or 0)<requestedUnits(plan,material) then
                    entry=material;break
                end
            end
        end
        entry=entry or plan.activeMaterial or plan.entries[1]
    end
    if not entry or (not entry.checked and not entry.purchased) then return end
    local bought=entry.purchased or 0
    local requested=requestedUnits(plan,entry)
    local name=A.ItemLabel(entry)
    if bought>requested then
        return "Bought "..bought.." "..name.." | "..requested.." needed | "..(bought-requested).." extra"
    end
    local text="Bought "..bought.." of "..requested.." "..name.." | "..(requested-bought).." remaining"
    local nextPrice=entry.nextAboveLimit
    if bought<requested and not plan.priceReview and nextPrice and entry.unitMaximum and nextPrice>entry.unitMaximum then
        local approx=nextPrice~=math.floor(nextPrice) and "~" or ""
        text=text.."\nNext tier (last check) "..approx..A.Money(nextPrice).." each | Your limit "..A.Money(entry.unitMaximum)
    end
    return text
end
function A.MaterialGoldMessage(cost,available)
    return "Not enough gold. Order costs "..A.Money(cost)..". You have "..A.Money(available).."."
end
local function affordable(plan)
    local cost,missing=A.CraftMaterialTotals(plan)
    if missing>0 then return false,"Check prices for every missing ingredient first." end
    local available=GetMoney()
    if cost>available then return false,A.MaterialGoldMessage(cost,available),cost end
    if not A.BudgetAllows(cost) then return false,"Materials cost "..A.Money(cost).." and exceed your remaining shopping budget." end
    return true
end
local function balanceMaterials(plan)
    -- Size every ingredient to the same complete batch before reserving or
    -- approving anything. Scarce herbs must not quote vials for a larger batch.
    local crafts=plan.crafts
    for _,e in ipairs(plan.entries)do
        if writEntry(plan,e) and e.need>0 and not e.quote then return false,e.reason or ("No single-copy "..(plan.crate and "crate" or "writ").." available")end
        if e.need>0 and not e.safeResult then return false,A.ItemLabel(e).." - "..(e.reason or "Material listings unavailable") end
        if plan.priceReview and e.need>0 and not e.quote then
            return false,A.ItemLabel(e).." - not enough buyout stock for one complete craft"
        end
        crafts=math.min(crafts,math.floor((credited(plan,e)+(e.quote and e.quote.quantity or 0))/(e.required/plan.crafts)))
    end
    if crafts<1 then return false,"Not enough stock within your limits for one complete craft" end
    plan.requestedCrafts=plan.crafts;plan.requestedOutput=plan.output
    for _,e in ipairs(plan.entries)do e.required=e.required/plan.crafts*crafts end
    plan.output=plan.output/plan.crafts*crafts;plan.crafts=crafts
    updateNeeds(plan)
    for _,e in ipairs(plan.entries)do
        e.quote,e.reason=materialQuote(plan,e,e.safeResult,e.need,1)
        e.cost=e.quote and e.quote.cost
        if e.need>0 and (not e.quote or e.quote.quantity<e.need) then return false,e.reason or "Material stock changed" end
        if plan.priceReview and e.need>0 then e.unitMaximum=math.ceil(e.quote.highest) end
    end
    return true
end
function A.CanReviewCraftRemainder(plan)
    if not plan or plan.writ or not A.ahOpen or not current(plan) or plan.priceReview or plan.checking or plan.auto or M:Busy() or M.pending or A.Scanner:Busy() then return false end
    local remaining=false
    for _,e in ipairs(plan.entries)do
        if requestedUnits(plan,e)>credited(plan,e) then
            if not e.unitMaximum and (plan.firstAid or not e.checked) then return false end
            remaining=true
        end
    end
    return remaining
end
function A.CraftReviewReady(plan)
    local offer=plan and plan.prepared
    return plan and plan.priceReview and plan.ready and offer and offer.serial==M.serial
        and GetTime()-offer.at<=30 and plan.checked and time()-plan.checked<=60
end
function A.CraftPriceReviewText(plan)
    if not A.CraftReviewReady(plan) then
        return plan.prepared and "Quote expired. Click Recheck market prices." or plan.status or "No current quote. Click Recheck market prices."
    end
    local cost,missing=A.CraftMaterialTotals(plan);local quantity=0
    for _,e in ipairs(plan.entries)do quantity=quantity+(e.quote and e.quote.quantity or 0)end
    if missing>0 then return plan.status or "Remainder unavailable; nothing purchased." end
    local text="Current quote: "..quantity..(plan.writ and " items for " or " materials for ")..A.Money(cost).."."
    for _,e in ipairs(plan.entries)do
        if e.need>0 and e.quote and e.previousMaximum and e.quote.highest>e.previousMaximum then
            text=text.."\n"..A.ItemLabel(e).." reaches "..A.Money(e.unitMaximum).."/unit (limit "..A.Money(e.previousMaximum)..")."
            break
        end
    end
    return text.."\nBuy now accepts these prices for this batch."
end
function A.ReviewCraftRemainder()
    local previous=A.craftMaterialOrder
    if not A.CanReviewCraftRemainder(previous) then return false end
    return A.CheckCraftMaterials(previous.recipe,previous.target,{remainder=previous,firstAid=previous.firstAid,maximum=previous.unitMaximum,writ=previous.writ})
end
function A.CheckCraftMaterials(recipe,target,limits)
    if not M:Ready() then return false end
    if A.Profession.craftRun then M:Status("Wait for the current craft and bag update before checking materials.");return false end
    local plan,why=A.CraftMaterialPlan(recipe,target,not (limits and limits.writ))
    if not plan then M:Status(why);return false end
    plan.writ=limits and limits.writ or nil
    plan.crate=limits and limits.crate or nil
    plan.forged=limits and limits.forged or nil
    plan.crateBatch=plan.crate and not plan.forged and target>1 or nil
    if plan.forged then updateNeeds(plan) end
    local previous=A.craftMaterialOrder
    if limits and limits.remainder then
        if limits.remainder~=A.craftMaterialOrder or not A.CanReviewCraftRemainder(limits.remainder)then return false end
        plan.priceReview=true
    elseif limits and limits.marketPrices then
        if not previous or not previous.priceReview or previous.firstAid~=limits.firstAid or previous.writ
            or not current(previous) or not A.CraftMaterialMatches(previous,recipe,target) then return false end
        plan.priceReview=true
    end
    if plan.priceReview and not limits.firstAid then
        for i,e in ipairs(plan.entries)do
            local old=previous.entries[i]
            e.previousMaximum=old.previousMaximum or old.unitMaximum
        end
    end
    if plan.writ then
        -- Writs quote the current market, not old saved or crafting limits.
        -- The checked total remains the ceiling once the user clicks Buy.
        plan.allowStackExtras=true
    elseif limits and limits.firstAid then
        if limits.firstAid~=true or #plan.entries~=1 or not whole(limits.maximum,1,1e12)then
            M:Status("Choose a valid single-material price limit.");return false
        end
        plan.firstAid,plan.unitMaximum=true,limits.maximum
        if plan.priceReview then plan.entries[1].previousMaximum=limits.maximum end
        plan.entries[1].unitMaximum=limits.maximum;plan.entries[1].purchaseGroup=plan.entries[1].required/plan.crafts
    else
        plan.allowStackExtras=true
    end
    if not (plan.firstAid or plan.writ or plan.priceReview) then
        for _,e in ipairs(plan.entries)do
            local text=plan.limits.manual[e.key.itemID]
            if text then
                e.unitMaximum=A.Profession:ParseMoney(text)
                if not whole(e.unitMaximum,1,1e12)then
                    M:Status("Enter a positive Max/unit for "..A.ItemLabel(e)..", such as 2s 50c, or Auto. Zero is not unlimited.");return false
                end
            end
        end
        plan.limits.automatic={}
    end
    if plan.buyFullBatch and previous and previous.buyFullBatch and previous.state==plan.state
        and previous.scope==plan.scope and previous.recipeKey==plan.recipeKey and previous.target==plan.target
        and previous.firstAid==plan.firstAid and unboughtBatch(previous) then
        -- A recheck or approved remainder resumes this batch, even after a
        -- limit edit. A completed batch starts fresh on the next Check prices.
        local bought={}
        for _,e in ipairs(previous.entries)do bought[A.Key(e.key)]=e end
        for _,e in ipairs(plan.entries)do
            local old=bought[A.Key(e.key)]
            if old then e.purchased,e.reservedPurchased=old.purchased,old.reservedPurchased end
        end
        plan.spent=previous.spent;updateNeeds(plan)
    elseif not plan.buyFullBatch and not plan.forged and A.CraftMaterialMatches(previous,recipe,target) then
        plan.spent=previous.spent
    end
    A.craftMaterialOrder=plan;plan.checking=true
    local entries={};for _,e in ipairs(plan.entries)do if e.need>0 then entries[#entries+1]=e end end
    -- WoW accepts the current search result for the first Buy click. Check
    -- that ingredient last so a completed review can use its live quote.
    if plan.priceReview and #entries>1 then
        local first=table.remove(entries,1);entries[#entries+1]=first
    end
    local sequence={entries=entries,craftMaterials=plan}
    M:StartSequence(sequence,function(e,s)
        if not current(plan) then M:Stop("Material check cancelled; recipe or page changed.");return end
        M:Search(e.key,pricingCallback(plan,function(result,reason)
            if M.sequence~=s then return end
            if not current(plan) then M:Stop("Material check cancelled; recipe or limits changed.");return end
            if plan.writ then A.ObserveWritPrices(plan,e,result,reason) end
            if plan.writ then
                local quote=e.writPrices and e.writPrices.quote
                e.unitMaximum=quote and math.ceil(quote.highest)
            elseif not plan.firstAid and not plan.priceReview and not e.unitMaximum and result and not reason then
                e.unitMaximum=automaticLimit(result)
                if e.unitMaximum then plan.limits.automatic[e.key.itemID]=limitText(e.unitMaximum) end
            end
            if plan.priceReview then
                -- A remainder check is only a proposal. Neither the old draft
                -- limits nor reservations change until the user approves it.
                local maximum=0
                for _,r in ipairs(result and result.rows or {})do
                    if (r.available or 0)>0 and r.price and r.price>0 and r.price<=1e12 and (result.commodity or not r.own)
                        and (not writEntry(plan,e) or result.commodity or r.quantity==1)then
                        maximum=math.max(maximum,math.ceil(r.price))
                    end
                end
                if plan.firstAid then
                    local vendor=A.Profession:FirstAidBuyLimit(A.professionPanel and A.professionPanel.selected)
                    maximum=math.min(maximum,vendor or 0)
                end
                e.unitMaximum=maximum>0 and maximum or e.previousMaximum
            end
            if e.unitMaximum then
                e.quote,e.reason,e.safeResult=materialQuote(plan,e,result,e.need,e.purchaseGroup)
                if plan.priceReview and e.quote then e.unitMaximum=math.ceil(e.quote.highest) end
            else
                e.reason=reason or (plan.crateBatch and writEntry(plan,e) and ("Not enough whole-crate stock for "..target.." sets") or writEntry(plan,e) and ("No single-copy "..(plan.crate and "crate" or "writ").." available. Larger stacks are excluded") or "Not enough buyout stock for the required items")
            end
            if reason then e.quote,e.safeResult,e.reason=nil,nil,reason
            elseif plan.priceReview and not e.quote then
                if plan.firstAid and e.safeResult and e.safeResult.nextAboveLimit then
                    e.reason="Cloth costs "..A.Money(e.safeResult.nextAboveLimit).." each. The vendor-profit limit is "..A.Money(e.unitMaximum)
                elseif not e.safeResult or e.safeResult.withinLimit==0 then e.reason="No buyout stock available" end
            end
            recordLimitTier(plan,e,e.safeResult)
            e.cost=e.quote and e.quote.cost;e.checked=time()
            M:AdvanceSequence(s)
        end),true,true)
    end,pricingCallback(plan,function()
        plan.checking=false
        if not current(plan) then return end
        if not plan.firstAid then
            local ok,reason=balanceMaterials(plan)
            for _,e in ipairs(plan.entries)do e.safeResult=nil end
            if not ok then plan.ready=false;plan.status=reason..". Nothing purchased.";M:Status(plan.status);return end
        else for _,e in ipairs(plan.entries)do e.safeResult=nil end end
        local cost,missing,extra=A.CraftMaterialTotals(plan)
        plan.ready=missing==0;plan.checked=time()
        if plan.ready and not plan.priceReview then reserve(plan) end
        plan.status=missing>0 and (missing.." materials unavailable; nothing purchased.") or cost==0 and "Materials covered. Collect any purchased ingredients from mail."
            or ("Live total: "..A.Money(cost)..(extra>0 and " | "..extra.." extra in whole stacks" or ""))
        if plan.firstAid and missing>0 then plan.status=(plan.entries[1].reason or "No stock within your material price limit")..". Nothing purchased." end
        M:Status(plan.status)
        -- Prepare the first purchase while checking prices. The later Buy
        -- click can then submit directly without opening a review.
        if plan.ready and cost>0 then plan.auto=true;A.NextCraftMaterial() end
    end))
    return true
end
function A.StopCraftMaterialOrder()
    local job=M.materialPricing
    if job then
        if M.sequence==job.sequence then M.sequence=nil end
        M.materialPricing=nil
    end
    local p=A.craftMaterialOrder
    if p then
        A.TradeProgressStop(p)
        p.auto=false;p.checking=false;p.ready=false;p.prepared=nil;p.approvedRemaining=nil
        p.goldRequired=nil
        p.status="Paused. Check prices again to continue."
    end
end
local function pause(reason,goldRequired)
    A.StopCraftMaterialOrder()
    if A.craftMaterialOrder then
        A.craftMaterialOrder.status=reason
        -- Retain only the funding requirement, never an executable offer.
        A.craftMaterialOrder.goldRequired=goldRequired
    end
    M:Status(reason)
end
function A.ValidateCraftPurchase(p)
    local c=p.craftOrder
    if not c then return true end
    if A.Profession.craftRun then return false,"Wait for the current craft and bag update before buying materials." end
    if not current(c.plan) or not c.plan.auto or not c.plan.approvedRemaining then return false,"Recipe material order changed or paused." end
    if updateNeeds(c.plan) then return false,"Bag contents changed. Check prices again before buying." end
    local quantity=p.quantity or p.row and p.row.quantity
    if writEntry(c.plan,c.entry) and not c.plan.forgedBatch and not c.plan.crateBatch and (quantity~=1 or c.entry.required~=1 or c.entry.need~=1
        or p.row and not p.row.commodity and p.row.quantity~=1)then
        return false,"Writ purchases are limited to one copy. Larger stacks are excluded. Nothing bought."
    end
    if c.plan.crateBatch and (not c.plan.crate or c.plan.forged or #c.plan.entries~=2
        or not whole(c.plan.target,2,10000) or c.plan.crafts~=c.plan.target
        or writEntry(c.plan,c.entry) and c.entry.required~=c.plan.target)then
        return false,"Crate set quantity changed. Check prices again before buying."
    end
    if c.plan.forgedBatch then
        local cap=c.plan.forgedCeiling
        if not c.plan.forged or not c.plan.crate or #c.plan.entries~=1 or not writEntry(c.plan,c.entry)
            or not whole(c.plan.target,1,10000) or type(cap)~="number" or not (cap>0 and cap<=1e12)
            or not whole(quantity,1,c.entry.need) or not whole(p.total,1,1e14) or p.total/quantity>cap
            or p.unit and p.unit>cap or p.row and (p.row.price>cap or p.row.total/p.row.quantity>cap)then
            return false,"Crate purchase exceeds the checked price or batch quantity. Nothing bought."
        end
        if p.kind=="commodity" then
            local ok,why=A.ValidateCappedCommodityDepth(p,cap);if not ok then return false,why end
        end
    end
    if c.entry.unitMaximum then
        if not whole(quantity,1,100000) or (quantity>c.entry.need and not (p.row and allowExtras(c.plan,c.entry))) or not whole(c.entry.approvedQuantity,1,100000)
            or quantity>c.entry.approvedQuantity or not whole(p.total,1,1e14)
            or p.total>quantity*c.entry.unitMaximum or p.unit and p.unit>c.entry.unitMaximum
            or p.row and (p.row.price>c.entry.unitMaximum or p.row.total>p.row.quantity*c.entry.unitMaximum) then
            return false,"Purchase exceeds the hard material price or quantity limit. Nothing bought."
        end
        if p.kind=="commodity" then
            local ok,why=A.ValidateCappedCommodityDepth(p,c.entry.unitMaximum)
            if not ok then return false,why end
        end
    end
    if not whole(p.total,1,1e14) or not c.entry.remainingCap or p.total>c.entry.remainingCap
        or p.total>c.plan.approvedRemaining then return false,"Purchase exceeds the approved material total. Check prices again." end
    return affordable(c.plan)
end
-- Only this explicit button starts a batch. The initial live price tier is a
-- fixed ceiling; later searches cannot add expensive stock or grow the order.
function A.BuyForgedCrateBatch()
    if not M:Ready() then return false end
    local plan=A.craftMaterialOrder
    local e=plan and plan.entries[1];local tier=e and e.forgedTier
    if not plan or not current(plan) or not plan.forged or not plan.crate or plan.forgedBatch
        or #plan.entries~=1 or (e.purchased or 0)>0 or plan.approvedRemaining then return false end
    if not tier or not whole(tier.quantity,1,10000) or tier.serial~=M.serial or GetTime()-tier.at>30 then
        M:Status("Check crate prices again for a fresh available quantity.");return false
    end
    if tier.cost>GetMoney() or not A.BudgetAllows(tier.cost) then
        M:Status("This crate batch exceeds your gold or shopping budget. Nothing bought.");return false
    end
    plan.target,plan.crafts,plan.output=tier.quantity,tier.quantity,tier.quantity
    plan.requestedCrafts,plan.requestedOutput=tier.quantity,tier.quantity
    plan.forgedBatch,plan.forgedCeiling=true,tier.price
    e.required,e.purchased,e.unitMaximum=tier.quantity,0,math.ceil(tier.price)
    updateNeeds(plan)
    local q,why=materialQuote(plan,e,tier.result,tier.quantity,1)
    if not q or q.quantity~=tier.quantity or q.cost~=tier.cost then pause(why or "Crate stock changed. Check prices again.");return false end
    e.quote,e.cost,e.reason=q,q.cost,nil
    plan.ready,plan.checked=true,time()
    local row=not q.commodity and q.lots[1] or nil
    plan.prepared={entry=e,quote=q,row=row,total=row and row.total or q.cost,serial=M.serial,at=GetTime()}
    A.BuyCraftMaterials()
    return true
end
function A.BuyCraftMaterials()
    if not M:Ready() then return end
    if A.Profession.craftRun then M:Status("Wait for the current craft and bag update before buying materials.");return end
    local plan=A.craftMaterialOrder
    if not plan or not current(plan) then M:Status("Choose a recipe and check its material prices first.");return end
    A.MaterialProgress(plan)
    A.TradeProgressStage(plan,"Ready for next click")
    if updateNeeds(plan) or not plan.ready then pause("Materials changed or are not fully priced. Check prices again.");return end
    local ok,why=affordable(plan);if not ok then A.TradeProgressStage(plan,"Stopped",why);M:Status(why);return end
    local cost=A.CraftMaterialTotals(plan)
    if cost==0 then A.TradeProgressStage(plan,"Complete","Materials covered. Collect any purchases from mail.");M:Status("Materials covered. Collect any purchases from mail.");return end
    if not plan.approvedRemaining and (not plan.checked or time()-plan.checked>60) then plan.ready=false;A.TradeProgressStage(plan,"Stopped","Material prices are over a minute old. Check prices again.");M:Status("Material prices are over a minute old. Check prices again.");return end
    if not C_AuctionHouse.IsThrottledMessageSystemReady() then M:Status("Server busy. Nothing bought; click Buy again when ready.");return end
    if plan.priceReview then
        if not A.CraftReviewReady(plan) then
            pause("The reviewed quote expired. Check current prices again before buying.");return
        end
        if plan.firstAid then
            local maximum=plan.entries[1].unitMaximum
            local limit=A.Profession:FirstAidBuyLimit(A.professionPanel and A.professionPanel.selected)
            if not limit or maximum>limit then pause("The higher cloth price would erase the vendor profit. Nothing bought.");return end
        end
        plan.reviewedPrices=true
        plan.priceReview=false
        reserve(plan)
    end
    plan.auto=true
    if not plan.approvedRemaining then
        plan.approvedRemaining=cost
        for _,e in ipairs(plan.entries)do
            e.remainingCap=e.cost or 0
            if e.unitMaximum then e.approvedQuantity=e.quote and e.quote.quantity or 0 end
        end
    end
    A.SendCraftMaterial()
end
-- Only purchase-button clicks enter this function. Search completion prepares
-- the next material; it never starts a restricted purchase itself.
function A.SendCraftMaterial()
    if not M:Ready() then return end
    local plan=A.craftMaterialOrder
    if not plan or not current(plan) or not plan.auto or not plan.approvedRemaining then return end
    local prepared=plan.prepared
    if not prepared or prepared.serial~=M.serial or GetTime()-prepared.at>30 then
        plan.prepared=nil;A.NextCraftMaterial();return
    end
    local context={plan=plan,entry=prepared.entry}
    local valid,why=A.ValidateCraftPurchase({craftOrder=context,total=prepared.total,
        quantity=prepared.row and prepared.row.quantity or prepared.quote.quantity,unit=prepared.quote.highest,row=prepared.row})
    if not valid then M:FailTrade(why,{craftOrder=context});return end
    if not C_AuctionHouse.IsThrottledMessageSystemReady() then
        M:Status("Server busy. Nothing bought; click Buy again when ready.");return
    end
    local spent=plan.spent
    plan.tradeProgress.stopRequested=nil
    plan.prepared=nil
    if prepared.quote.commodity then
        M:Buy(prepared.quote.choice,prepared.quote.quantity,prepared.entry.unitMaximum or math.ceil(prepared.quote.highest),prepared.total,context)
    else
        M:Buy(prepared.row,prepared.row.quantity,prepared.entry.unitMaximum or 0,nil,context)
    end
    if not M.pending and not M:Busy() and plan.auto and plan.spent==spent then
        M:FailTrade(M.status or "No purchase request was sent. Check prices again.",{craftOrder=context})
    end
end
local function preparePurchase(plan,e,q)
    local ok,why,goldRequired=affordable(plan);if not ok then pause(why,goldRequired);return end
    local row=not q.commodity and q.lots[1] or nil
    plan.prepared={entry=e,quote=q,row=row,total=row and row.total or q.cost,serial=M.serial,at=GetTime()}
    if plan.priceReview then
        plan.status=A.CraftPriceReviewText(plan)
    else
        plan.status="Ready: "..(row and row.quantity or q.quantity).." x "..A.ItemLabel(e)
            .." for "..A.Money(plan.prepared.total)..". Click "..A.MaterialBuyText(plan,plan.firstAid).."."
        if plan.forgedBatch then plan.status=plan.status.." "..(e.purchased or 0).." / "..plan.target.." bought; price locked." end
        if e.unitMaximum and not plan.writ then plan.status=plan.status.." Limit "..A.Money(e.unitMaximum).." each."
            ..(q.partial and (" Only "..q.quantity.." of "..e.need.." fit; the rest will not be bought.") or "")end
        if plan.requestedCrafts and plan.crafts<plan.requestedCrafts then
            plan.status=plan.status.." Batch: "..plan.crafts.." / "..plan.requestedCrafts.." crafts within limits."
        end
    end
    A.TradeProgressStage(plan,"Ready for next click",plan.status)
    M:Status(plan.status)
end
function A.NextCraftMaterial()
    local plan=A.craftMaterialOrder
    if not plan or not plan.auto or not current(plan) or not A.ahOpen then A.StopCraftMaterialOrder();return end
    if not M:Ready() then A.StopCraftMaterialOrder();return end
    local e;for _,entry in ipairs(plan.entries)do if entry.need>0 then e=entry;break end end
    if not e then
        plan.auto=false;plan.prepared=nil;plan.approvedRemaining=nil
        A.TradeProgressStage(plan,"Complete")
        plan.status=(plan.requestedCrafts and plan.crafts<plan.requestedCrafts and
            ("Materials for "..plan.crafts.." of "..plan.requestedCrafts.." crafts covered; the rest were not bought. ") or plan.forged and (plan.target.." empty crate(s) purchased. Receipts cost "..(15*plan.target).." Favor at the scribe. ") or plan.crateBatch and (plan.crafts.." crate sets purchased / covered. ") or plan.crate and "Crate and filling items purchased / covered. " or plan.writ and "Writ and turn-in items purchased / covered. " or plan.buyFullBatch and "Batch materials purchased. Check prices to buy another batch. " or "All materials purchased / covered. ")
            .."Collect purchases from your mailbox.";M:Status(plan.status);return
    end
    plan.prepared=nil
    plan.activeMaterial=e
    if plan.priceReview and e.quote then
        local row=e.quote.choice or e.quote.lots and e.quote.lots[1]
        if row and row.serial==M.serial and row.seen and time()-row.seen>=0 and time()-row.seen<=30 then
            preparePurchase(plan,e,e.quote);return
        end
    end
    local ceiling=e.cost
    A.TradeProgressStage(plan,"Checking next item",A.ItemLabel(e)..": checking price and availability.")
    M:Search(e.key,pricingCallback(plan,function(result,reason)
        if not plan.auto or not current(plan) then A.StopCraftMaterialOrder();return end
        if updateNeeds(plan) then pause("Bag contents changed. Check prices again.");return end
        if plan.writ then A.ObserveWritPrices(plan,e,result,reason) end
        local wanted=e.unitMaximum and e.approvedQuantity and math.min(e.need,e.approvedQuantity) or e.need
        local q,why,safe=materialQuote(plan,e,result,wanted,e.purchaseGroup)
        recordLimitTier(plan,e,not reason and safe)
        if q and e.unitMaximum then q.partial=q.quantity<e.need end
        if not q or not ceiling or q.cost>ceiling or (not plan.firstAid and q.quantity<e.need) then
            e.reason=reason or why or (q and q.quantity<e.need and "Stock within your limit decreased" or "Price increased");e.cost=nil;e.quote=nil
            pause(e.reason..". Check prices again before buying.");return
        end
        e.quote,e.cost=q,q.cost
        if plan.priceReview then e.unitMaximum=math.ceil(q.highest) end
        preparePurchase(plan,e,q)
    end),false,true)
end
function A.CraftMaterialTradeCompleted(p)
    local c=p.craftOrder;if not c then return end
    local plan,e=c.plan,c.entry
    if plan.state~=A.FeatureState() or plan.scope~=M.scope then return end
    local quantity=p.kind=="commodity" and p.quantity or p.row.quantity
    local credits=receipts();local k=A.Key(e.key);local credit=credits[k] or {bags=e.bags or 0,incoming=0}
    -- Keep incoming purchases across reloads and reserve the required amount
    -- for this recipe. Whole-stack surplus remains available to other recipes.
    credit.incoming=credit.incoming+quantity;credits[k]=credit
    if plan.forged or plan.buyFullBatch then e.purchased=(e.purchased or 0)+quantity end
    local previous=e.cost or 0
    updateNeeds(plan);e.cost=e.need==0 and 0 or math.max(0,previous-p.total)
    reserve(plan)
    if plan.approvedRemaining then plan.approvedRemaining=math.max(0,plan.approvedRemaining-p.total) end
    if e.remainingCap then e.remainingCap=math.max(0,e.remainingCap-p.total) end
    if e.approvedQuantity then e.approvedQuantity=math.max(0,e.approvedQuantity-quantity) end
    plan.spent=plan.spent+p.total;plan.ready=true
    plan.status="Purchased "..quantity.." x "..A.ItemLabel(e)..". Collect purchases from mail."
    if e.unitMaximum and e.need>0 and (e.approvedQuantity==0 or not e.remainingCap or e.remainingCap<=0 or e.cost==0)then
        plan.auto,plan.ready,plan.prepared,plan.approvedRemaining=false,false,nil,nil
        plan.status=plan.status.." "..e.need.." still needed; this capped batch is finished. Check prices for another batch."
        A.TradeProgressStage(plan,"Stopped",plan.status)
        M:Status(plan.status);return
    end
    if current(plan) and plan.auto then A.NextCraftMaterial() else plan.auto=false;M:Status(plan.status) end
end

function A.ValidateCappedCommodityDepth(p,maximum)
    -- The server's unit quote can be an average. Verify the actual price
    -- ladder too, so cheap units cannot mask an above-limit price tier.
    if not p.key or not p.key.itemID then return false,"Missing material. Check prices again." end
    local count,full,missing=A.SearchResultState(p.key,true)
    if missing or not full then return false,"Material listings are incomplete. Check prices again." end
    local left,total,previous,seen=p.quantity,0,0,{}
    for i=1,math.min(count,2000)do
        local r=A.ReadSearchListing(p.key,i,true)
        if not r then return false,"Material listings changed. Check prices again." end
        if r.quantity>0 and A.FirstListingObservation(seen,r.auctionID,i) then
            if not whole(r.unitPrice,1,1e12) or not whole(r.quantity,0,100000000)
                or r.numOwnerItems~=nil and not whole(r.numOwnerItems,0,r.quantity)
                or r.unitPrice<previous then return false,"Material listings changed. Check prices again." end
            previous=r.unitPrice
            local available=A.CompetingSearchQuantity(r,true)
            if available>0 then
                if r.unitPrice>maximum then
                    local order=p.craftOrder
                    if order and order.plan.buyFullBatch then order.entry.nextAboveLimit=r.unitPrice end
                    return false,"The live tier at "..A.Money(r.unitPrice).." each exceeds your material price limit of "..A.Money(maximum)..". Nothing bought."
                end
                local take=math.min(left,available);total=total+take*r.unitPrice;left=left-take
                if left==0 then
                    return total==p.total,total~=p.total and "Server quote and listed prices differ. Nothing bought; Check prices again." or nil
                end
            end
        end
    end
    return false,"Not enough verified stock within the material price limit. Nothing bought."
end
