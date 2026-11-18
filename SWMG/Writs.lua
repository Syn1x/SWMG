local _,A=...
local P,M=A.Profession,A.Market
local tierReputation={Journeyman=75,Expert=125,Artisan=200}
function A.WritsVisible()
    return A.FrameVisible(A.professionPanel) and A.professionPanel.page=="Writs"
end
function P:WritSettings()
    local s=self:State();s.writOptions=s.writOptions or {}
    local o=s.writOptions
    if o.owned==nil then o.owned=true end
    if o.available==nil then o.available=true end
    if not P.Whole(o.averageCount,1,150)then o.averageCount=5 end
    if not tierReputation[o.tier]then o.tier=nil end
    return o
end
function P:WritTierLabel(tier)
    return tierReputation[tier] and (tier.." - "..tierReputation[tier].." rep") or "All difficulties"
end
local function resetSeconds(value)
    return type(value)=="number" and value==value and value>=0 and value<=93600
end
function P:WritResetSeconds()
    local now=GetTime();local cache=self.writReset
    if not cache or cache.scope~=M.scope then cache={scope=M.scope};self.writReset=cache end
    local expired=cache.deadline and now>=cache.deadline and not cache.expired
    if expired then
        cache.expired=true
        A.writQuestRevision=(A.writQuestRevision or 0)+1;A.uiRevision=(A.uiRevision or 0)+1
    end
    if expired or not cache.nextCheck or now>=cache.nextCheck then
        local seconds=P.Call((C_DateAndTime or {}).GetSecondsUntilDailyReset)
        if not resetSeconds(seconds)then seconds=P.Call(GetQuestResetTime)end
        if resetSeconds(seconds)then
            if cache.expired and not expired and seconds>0 then
                A.writQuestRevision=(A.writQuestRevision or 0)+1;A.uiRevision=(A.uiRevision or 0)+1
            end
            cache.deadline=now+seconds;cache.expired=seconds==0
        elseif not cache.deadline or cache.deadline<now then cache.deadline=nil end
        cache.nextCheck=now+(cache.expired and 5 or 30)
    end
    return cache.deadline and math.max(0,math.ceil(cache.deadline-now)) or nil
end
function P:WritResetText(seconds)
    if seconds==nil then return "Reset unknown"end
    if seconds<=0 then return "Resetting..."end
    return string.format("%d:%02d:%02d",math.floor(seconds/3600),math.floor(seconds/60)%60,seconds%60)
end
function P:WritUnlockText(row)
    if row.done then
        local seconds=self:WritResetSeconds()
        return seconds==nil and "Completed today. Daily reset time is unavailable from the client."
            or seconds==0 and "Completed today. Waiting for the server to reset daily quests."
            or ("Completed today. Daily reset in "..self:WritResetText(seconds)..".")
    end
    return row.eligible and "Available today." or ("Requires character level "..row.writ.minLevel.."; a daily reset does not unlock this writ.")
end
function P:UpdateWritCountdown(v)
    if not v or not v.writCooldown then return end
    local locked=v.page=="Writs" and not self:WritSettings().available
    v.writCooldown:SetShown(locked);if not locked then return end
    local clock=self:WritResetText(self:WritResetSeconds())
    A.UpdateText(v.writCooldown,"Daily reset: "..clock.." | Level locks require the listed level.")
    for _,b in ipairs(v.rows)do
        if b:IsShown() and b.data and b.data.done then A.UpdateText(b.batch,A.ValueText(clock,"warning",true))end
    end
    if v.selected and not v.selected.eligible and v.writBuy then A.UpdateText(v.writBuy.prices.status,self:WritUnlockText(v.selected))end
end
function A.WritCountdownTick()
    if not A.WritsVisible()then return end
    P:WritResetSeconds();P:UpdateWritCountdown(A.professionPanel)
end
local function destination(w)
    return w.zone and w.npc and (w.zone.."\031"..w.npc) or "?"
end
function P:WritDestinationText(w)
    return w and destination(w)~="?" and (w.npc.." - "..w.zone) or "Unknown destination"
end
function P:WritDestinations()
    local cache=self.writDestinations
    if cache and cache.source==A.Writs then return cache end
    cache={source=A.Writs,zones={},byZone={},byKey={},unknown=0}
    for _,w in ipairs(A.Writs)do
        local key=destination(w)
        if key=="?"then cache.unknown=cache.unknown+1
        else
            local zone=cache.byZone[w.zone]
            if not zone then zone={name=w.zone,count=0,places={}};cache.byZone[w.zone]=zone;cache.zones[#cache.zones+1]=zone end
            local place=cache.byKey[key]
            if not place then place={key=key,name=w.npc,zone=w.zone,count=0};cache.byKey[key]=place;zone.places[#zone.places+1]=place end
            zone.count=zone.count+1;place.count=place.count+1
        end
    end
    table.sort(cache.zones,function(a,b)return a.name<b.name end)
    for _,zone in ipairs(cache.zones)do table.sort(zone.places,function(a,b)return a.name<b.name end)end
    self.writDestinations=cache;return cache
end
local function viewKey(query,pricesOnly)
    local o=P:WritSettings()
    return table.concat({query or "",pricesOnly and "" or o.sort or "Total",pricesOnly and "" or o.averageCount,
        o.profession or "",o.zone or "",o.destination or "",o.tier or "",tostring(o.available),tostring(o.owned)},"\030")
end
local function revision(query,pricesOnly)
    local o=P:WritSettings()
    return table.concat({M.scope or "",tostring(A.Writs),tostring(P:State().recipes),P.revision,A.recipeRevision or 0,A.PriceRevision(),A.inventoryRevision or 0,A.craftMaterialRevision or 0,A.qualityRevision or 0,
        A.writQuestRevision or 0,math.floor(time()/60),P.Call(UnitLevel,"player") or 0,query or "",
        viewKey(query,pricesOnly)},"/")
end
local function stock()
    local counts={};local inv=A.db.inventory and A.db.inventory[M.scope]
    local bags=inv and inv.interface==select(4,GetBuildInfo()) and inv.bags
    if bags and bags.at>=time()-A.HISTORY_SECONDS then
        for token,n in pairs(bags.counts or {})do local id=tonumber(token:match("^(%d+):"));if id then counts[id]=(counts[id] or 0)+n end end
    end
    local saved=A.FeatureState().craftShopping
    for _,order in pairs(saved and saved.orders or {})do
        for token,n in pairs(order.amounts or {})do local id=tonumber(token:match("^(%d+):"));if id then counts[id]=math.max(0,(counts[id] or 0)-n)end end
    end
    return counts
end
local function cost(id,quantity,job,name)
    local have=job.owned and (job.stock[id] or 0) or 0
    local need=math.max(0,quantity-have)
    local q=A.MarketEstimate(A.BasicKey(id))
    local part={key=q.key or A.BasicKey(id),name=name,quantity=quantity,have=math.min(quantity,have),need=need,
        at=q.at,starting=q.mayBeBid or q.starting,partial=q.partial,method="AH"}
    if need==0 then part.cost,part.method=0,"Bags";return part end
    if q.price and not q.ambiguous and A.QualityPrice(part.key,q.at,q.complete)then
        if q.quantity~=nil and q.quantity<need then part.reason="Not enough scanned stock"
        else part.cost=math.ceil(q.price*need)end
    end
    local vendor=P:State().vendorQuotes[id]
    if vendor and vendor.at and vendor.at>=time()-A.HISTORY_SECONDS and not vendor.extended
        and P.Whole(vendor.bundle,1) and P.Whole(vendor.price,1,1e12) then
        local bundles=math.ceil(need/vendor.bundle);local units=bundles*vendor.bundle
        local total=bundles*vendor.price
        if (vendor.available==-1 or (vendor.available or 0)>=units) and (not part.cost or total<part.cost)then
            part.cost,part.at,part.method,part.starting,part.partial=total,vendor.at,"Vendor",false,false
            part.vendor,part.buyQuantity=vendor.vendor,units
        end
    end
    return part
end
local function routeCost(parts)
    local total,at,starting,partial=0,nil,false,false
    for _,p in ipairs(parts)do
        if p.cost==nil then return end
        total=total+p.cost
        if p.need>0 then at=p.at and math.min(at or p.at,p.at) or at;starting=starting or p.starting;partial=partial or p.partial end
    end
    return total,at,starting,partial
end
function P:WritQuote(w,job)
    local active=P.Call((C_QuestLog or {}).IsOnQuest,w.quest)==true
    local completed=(C_QuestLog or {}).IsQuestFlaggedCompleted or IsQuestFlaggedCompleted
    local completion=P.Call(completed,w.quest);local done=completion==true
    local level=job.level
    local row={key=A.BasicKey(w.id),name=w.name,quality=3,writ=w,done=done,active=active,
        eligible=not done and level~=nil and level>=w.minLevel,dailyKnown=type(completion)=="boolean",rep=w.rep,recipeOptions=job.recipes[w.itemID] or {}}
    row.writPart=cost(w.id,active and 0 or 1,job,"Craftsman's Writ: "..w.name)
    row.buyPart=cost(w.itemID,w.quantity,job,w.name)
    local best={row.writPart,row.buyPart}
    row.buyCost=routeCost(best);row.total=row.buyCost;row.route=row.buyPart.need==0 and "Owned item" or "Buy item"
    row.parts=best
    -- Price a whole number of crafts using the guaranteed/minimum yield. A
    -- leftover output is never credited as cash or assumed to sell.
    if row.buyPart.need>0 then for _,recipe in ipairs(row.recipeOptions)do
        local yield=recipe.minimumOutput or recipe.output
        local output=type(yield)=="number" and yield==yield and yield>=1 and yield<=10000 and math.floor(yield) or 0
        if output>0 and not recipe.incomplete and not recipe.disabled and not recipe.ambiguous then
            local crafts=math.ceil(row.buyPart.need/output);local combined,parts,valid={}, {row.writPart},true
            for _,r in ipairs(recipe.reagents or {})do
                if P.Whole(r.id,1,10000000) and P.Whole(r.quantity,1) then
                    local p=combined[r.id] or {quantity=0,name=r.name};combined[r.id]=p;p.quantity=p.quantity+r.quantity*crafts
                else valid=false end
            end
            for id,r in pairs(combined)do parts[#parts+1]=cost(id,r.quantity,job,r.name or ("Item "..id))end
            local total=valid and next(combined) and routeCost(parts) or nil
            if total and (row.craftCost==nil or total<row.craftCost)then row.craftCost,row.craftRecipe,row.crafts=total,recipe,crafts end
            if total and (row.total==nil or total<row.total)then row.total,row.route,row.recipe,row.parts=total,"Craft",recipe,parts end
        end
    end end
    local _,at,starting,partial=routeCost(row.parts)
    row.priceAt,row.starting,row.partial=at,starting,partial
    row.perRep=row.total and row.total/w.rep
    row.status=done and "Done today" or level==nil and "Level unknown" or level<w.minLevel and ("Level "..w.minLevel)
        or row.total==nil and "Missing price" or active and "Active quest" or row.route
    return row
end
local function less(a,b,sort)
    if a.eligible~=b.eligible then return a.eligible end
    if (a.total~=nil)~=(b.total~=nil)then return a.total~=nil end
    local x,y=sort=="Rep" and a.perRep or a.total,sort=="Rep" and b.perRep or b.total
    if x~=y then return (x or math.huge)<(y or math.huge)end
    if a.name~=b.name then return a.name<b.name end
    return a.writ.id<b.writ.id
end
function P:HoldWritOrder(v)
    local cache=self.writCache
    if not v or v.page~="Writs" or not cache or cache.scope~=M.scope then return end
    local hold={viewKey=cache.viewKey,scope=M.scope,state=self:State(),source=A.Writs,rows={},groups={}}
    for i,row in ipairs(cache.rows)do hold.rows[row.writ.id]=i end
    for i,group in ipairs(cache.summary.groups or {})do hold.groups[group.key]=i end
    self.writOrder=hold
end
function P:CacheWritRows(job)
    local rows,summary={},{}
    for i,row in ipairs(job.rows)do rows[i]=row end
    for _,key in ipairs({"total","hidden","missing","priced"})do summary[key]=job.summary[key]end
    table.sort(rows,function(a,b)return less(a,b,job.sort)end)
    local hold=self.writOrder
    if hold and (hold.viewKey~=job.viewKey or hold.scope~=M.scope or hold.state~=self:State() or hold.source~=A.Writs)then self.writOrder=nil;hold=nil end
    local function heldLess(a,b)
        local x,y=hold.rows[a.writ.id],hold.rows[b.writ.id]
        if x~=y then return (x or math.huge)<(y or math.huge)end
        return less(a,b,job.sort)
    end
    if job.sort=="Destination" or job.sort=="DestinationCost"then
        local groups,byKey={},{}
        for _,row in ipairs(rows)do
            local key=destination(row.writ);local group=byKey[key]
            if not group then
                group={key=key,name=self:WritDestinationText(row.writ),rows={},sum=0,count=0,target=job.averageCount,eligible=0,missing=0}
                byKey[key]=group;groups[#groups+1]=group
            end
            group.rows[#group.rows+1]=row
            if row.eligible then
                group.eligible=group.eligible+1
                if row.total==nil then group.missing=group.missing+1
                elseif key~="?" and group.count<group.target then group.sum=group.sum+row.total;group.count=group.count+1 end
            end
        end
        for _,group in ipairs(groups)do if group.count>0 then group.average=group.sum/group.count end end
        table.sort(groups,function(a,b)
            if hold then
                local x,y=hold.groups[a.key],hold.groups[b.key]
                if x~=y then return (x or math.huge)<(y or math.huge)end
            end
            if a.key=="?" or b.key=="?"then return a.key~="?" and b.key=="?" end
            if job.sort=="DestinationCost"then
                if (a.average~=nil)~=(b.average~=nil)then return a.average~=nil end
                if a.average~=b.average then return (a.average or math.huge)<(b.average or math.huge)end
            end
            return a.key<b.key
        end)
        -- Transaction rows stay separate from headings. The UI reuses fifteen
        -- visible controls over this one cached, continuous display list.
        rows={};local display={}
        for _,group in ipairs(groups)do
            -- Averages use the cheapest fresh costs above; display order is
            -- pinned independently while checking and buying a turn-in.
            if hold then table.sort(group.rows,heldLess)end
            display[#display+1]={writGroup=group}
            for _,row in ipairs(group.rows)do
                rows[#rows+1]=row;display[#display+1]=row
            end
        end
        summary.groups,summary.display=groups,display
    elseif hold then table.sort(rows,heldLess)end
    summary.display=summary.display or rows
    self.writCache={revision=job.revision,pricingRevision=job.pricingRevision,viewKey=job.viewKey,scope=M.scope,
        questRevision=A.writQuestRevision,level=P.Call(UnitLevel,"player"),baseRows=job.rows,rows=rows,summary=summary}
    self.writJob=nil
    return rows,summary,false
end
function P:WritRows(query)
    query=(query or ""):lower():match("^%s*(.-)%s*$")
    local rev=revision(query);local cache=self.writCache
    if cache and cache.revision==rev then return cache.rows,cache.summary,false end
    local pricingRevision=revision(query,true);local o=self:WritSettings()
    if cache and cache.scope==M.scope and cache.pricingRevision==pricingRevision then
        return self:CacheWritRows({revision=rev,pricingRevision=pricingRevision,viewKey=viewKey(query),rows=cache.baseRows,
            summary=cache.summary,sort=o.sort,averageCount=o.averageCount})
    end
    local job=self.writJob
    if not job or job.revision~=rev then
        job={revision=rev,pricingRevision=pricingRevision,viewKey=viewKey(query),query=query,professions=A.OwnCraftingProfessions(),recipes={},index=1,phase="recipes",rows={},
            level=P.Call(UnitLevel,"player"),stock=stock(),owned=o.owned,available=o.available,profession=o.profession,sort=o.sort,
            zone=o.zone,destination=o.destination,tier=o.tier,averageCount=o.averageCount,
            state=self:State(),scope=M.scope,summary={total=#A.Writs,hidden=0,missing=0,priced=0}}
        self.writJob=job
    end
    local reusable=cache and cache.scope==M.scope and cache.viewKey==job.viewKey
        and cache.questRevision==A.writQuestRevision and cache.level==job.level
    return reusable and cache.rows or {},reusable and cache.summary or job.summary,true
end
function A.WritWork(budget)
    local job=P.writJob;if not job or not A.WritsVisible()then return end
    if job.state~=A.FeatureState() or job.scope~=M.scope or job.revision~=revision(job.query)then P.writJob=nil;return end
    local market=A.SavedMarketIndex()
    if market and not market.ready or A.CurrentPricesPending()then return end
    local slice=A.WorkBudget(32,1.5)
    while slice() and budget()do
        A.backgroundWorked=true
        if job.phase=="recipes" then
            local key,r=next(job.state.recipes,job.cursor);job.cursor=key
            if not key then job.phase,job.index="writs",1
            else
                if r.itemID and A.ActiveCraftRecipe(r,job.professions)then
                    job.recipes[r.itemID]=job.recipes[r.itemID] or {};table.insert(job.recipes[r.itemID],r)
                end
            end
        else
            local w=A.Writs[job.index];job.index=job.index+1
            if not w then
                P:CacheWritRows(job)
                return
            end
            local text=(w.name.." "..w.profession.." "..(w.zone or "").." "..(w.npc or "")):lower()
            if (not job.profession or w.profession:find(job.profession,1,true))
                and (not job.tier or w.tier==job.tier)
                and (not job.zone or w.zone==job.zone)
                and (not job.destination or destination(w)==job.destination)
                and (job.query=="" or text:find(job.query,1,true) or tostring(w.id)==job.query or tostring(w.itemID)==job.query)then
                local row=P:WritQuote(w,job)
                if (job.available and not row.eligible) or (not job.available and row.eligible) then job.summary.hidden=job.summary.hidden+1
                else
                    job.rows[#job.rows+1]=row
                    local field=row.total==nil and "missing" or "priced";job.summary[field]=job.summary[field]+1
                end
            end
        end
    end
end
function P:WritPurchaseRecipe(row)
    if not row or not row.writ then return nil,"Select a writ to buy its turn-in items." end
    if row.crate then return self:CratePurchaseRecipe(row)end
    local w=row.writ;local level=P.Call(UnitLevel,"player")
    if not level or level<w.minLevel then return nil,"This writ requires character level "..w.minLevel.."." end
    if P.Call((C_QuestLog or {}).IsQuestFlaggedCompleted or IsQuestFlaggedCompleted,w.quest)==true then return nil,"This writ is already completed today." end
    local active=P.Call((C_QuestLog or {}).IsOnQuest,w.quest)==true
    local cached=self.writPurchaseRecipe
    if cached and cached.writ==w and cached.active==active then return cached.recipe end
    local recipe={id="writ:"..w.id,key=A.BasicKey(w.id),itemID=w.id,name=w.name,output=1,minimumOutput=1,reagents={}}
    if not active then recipe.reagents[#recipe.reagents+1]={id=w.id,quantity=1,name="Craftsman's Writ: "..w.name}end
    recipe.reagents[#recipe.reagents+1]={id=w.itemID,quantity=w.quantity,name=w.name}
    self.writPurchaseRecipe={writ=w,active=active,recipe=recipe}
    return recipe
end
function A.WritOrderCurrent(plan)
    if not plan or not plan.writ or not (A.WritsVisible() or A.CratesVisible())then return false end
    local row=A.professionPanel.selected
    if not row or row.writ.id~=plan.writ then return false end
    local recipe=P:WritPurchaseRecipe(row)
    local target=plan.forged and P.Whole(plan.target,1,10000) and plan.target or 1
    if row.crate and not row.forged then target=P:CrateSetCount(A.professionPanel)end
    return recipe~=nil and A.CraftMaterialMatches(plan,recipe,target)
end
function P:CheckWritPurchase(v)
    if v.page=="Crates"then return self:CheckCratePurchase(v)end
    local recipe,why=self:WritPurchaseRecipe(v.selected)
    if not recipe then self.status=why;A.RefreshProfessions();return false end
    self.status=nil
    self:HoldWritOrder(v)
    return A.CheckCraftMaterials(recipe,1,{writ=v.selected.writ.id})
end
-- Keep display-only live prices separate from the capped purchase quote.
-- Finding an offer never approves its price or makes a whole stack divisible.
function A.ObserveWritPrices(plan,e,result,reason)
    local prices={reason=reason};e.writPrices=prices
    if plan.forged then e.forgedTier=not reason and A.ForgedCrateTier(result) or nil end
    if reason or not result then prices.reason=reason or "Price check unavailable";return end
    local eligible={commodity=result.commodity,rows={}}
    local single=e.key.itemID==plan.writ and not plan.forgedBatch and not plan.crateBatch
    for _,r in ipairs(result.rows or {})do
        if (r.available or 0)>0 and type(r.price)=="number" and r.price>0 and r.price<=1e12 and (result.commodity or not r.own) then
            if result.commodity or r.auctionID and P.Whole(r.quantity,1,100000) and P.Whole(r.total,1,1e14) then
                if single and not result.commodity and r.quantity~=1 then
                    if not prices.stack or r.total<prices.stack.total then
                        prices.stack={price=r.price,total=r.total,quantity=r.quantity}
                    end
                else
                    eligible.rows[#eligible.rows+1]=r
                    prices.lowest=math.min(prices.lowest or math.huge,r.price)
                end
            end
        end
    end
    local quote
    if plan.crateBatch and e.key.itemID==plan.writ then
        local maximum=0;for _,r in ipairs(eligible.rows)do maximum=math.max(maximum,math.ceil(r.price))end
        if maximum>0 then quote=A.CraftMaterialQuote(eligible,e.need,maximum,1,false)end
        if quote and quote.quantity<e.need then quote=nil end
    else quote=A.CraftMaterialQuote(eligible,e.need)end
    if quote then prices.quote={cost=quote.cost,quantity=quote.quantity,highest=quote.highest,extra=quote.extra}end
end
local function purchasePrices(e)
    if e.need>0 and e.writPrices then
        local prices=e.writPrices
        if prices.reason then return nil,nil,"Check failed" end
        if e.quote and e.cost and e.quote.quantity>=e.need then return e.quote.highest,e.cost,"Live",e.quote end
        if prices.quote then
            return prices.quote.highest,prices.quote.cost,"Price changed",prices.quote
        end
        if prices.stack then return prices.stack.price,nil,"Stack only" end
        return prices.lowest,nil,prices.lowest and "Short stock" or "No buyout"
    end
    local q=A.MarketEstimate(e.key)
    local unit=q.price and not q.ambiguous and A.QualityPrice(e.key,q.at,q.complete) and q.price or nil
    local cost=e.cost or e.need==0 and 0 or unit and math.ceil(unit*e.need)
    local quoted=e.quote and e.checked
    return quoted and e.quote.highest or unit,cost,e.need==0 and "Covered" or quoted and "Live" or "Saved",e.quote
end
function P:RefreshWritPurchase(v)
    local ui=v.writBuy;if not ui then return end
    local crates=v.page=="Crates"
    local forged=crates and v.selected and v.selected.forged
    ui:SetShown(v.page=="Writs" or crates);if v.page~="Writs" and not crates then return end
    if ui.setsOwner~=self:State()then
        ui.setsOwner=self:State();ui.syncingSets=true;ui.sets:SetText(tostring(self:CrateSettings().sets or 1));ui.syncingSets=nil
    end
    local favorMode=crates and not self:ForgedCrateMode()
    ui.sets:SetShown(favorMode);ui.setsLabel:SetShown(favorMode)
    local target,countReason=1,nil
    if favorMode then target,countReason=self:CrateSetCount(v)end
    local recipe,why=self:WritPurchaseRecipe(v.selected)
    if not target then why=countReason end
    if crates and not v.selected then why="Select a crate to compare its filling options."end
    local busy=M:Busy() or M.pending or A.Scanner:Busy()
    local plan=A.craftMaterialOrder
    if not plan or not plan.writ or not A.WritOrderCurrent(plan)then
        if not recipe or not target then ui.preview=nil
        elseif not A.CraftMaterialMatches(ui.preview,recipe,target) or ui.inventoryRevision~=A.inventoryRevision
            or ui.materialRevision~=A.craftMaterialRevision or ui.limitRevision~=A.craftMaterialLimitRevision then
            ui.preview,why=A.CraftMaterialPlan(recipe,target)
            if ui.preview and favorMode then ui.preview.crate=true;ui.preview.crateBatch=target>1 or nil end
            if ui.preview and forged then ui.preview.forged=true;A.RefreshCraftMaterialNeeds(ui.preview) end
        end
        plan=ui.preview
    elseif not busy and (ui.inventoryRevision~=A.inventoryRevision or ui.materialRevision~=A.craftMaterialRevision)then
        if A.RefreshCraftMaterialNeeds(plan)then A.StopCraftMaterialOrder();plan.status="Items changed. Check prices again."end
    end
    if not busy or plan~=A.craftMaterialOrder then ui.inventoryRevision,ui.materialRevision=A.inventoryRevision,A.craftMaterialRevision end
    ui.limitRevision=A.craftMaterialLimitRevision;ui.plan,ui.reason=plan,why
    ui.check:Show();ui.buy:Show()
    ui.check:SetEnabled(not busy and A.ahOpen and recipe~=nil and target~=nil)
    ui.sets:SetEnabled(not busy and recipe~=nil)
    ui.buy:SetEnabled(not busy and A.ahOpen and plan and plan==A.craftMaterialOrder and plan.ready and plan.prepared and A.CraftMaterialTotals(plan)>0)
    ui.buy:SetText(A.MaterialBuyText(plan))
    ui.remainder:Hide()
    local tier=forged and plan and plan==A.craftMaterialOrder and plan.entries[1].forgedTier or nil
    local newBatch=tier and not plan.forgedBatch and (plan.entries[1].purchased or 0)==0
    ui.buyAll:SetShown(crates and self:ForgedCrateMode())
    ui.buyAll:SetText(newBatch and ("Buy all ("..tier.quantity..")") or "Buy all at this price")
    ui.buyAll:SetEnabled(not busy and A.ahOpen and newBatch and tier.quantity>=1 and tier.quantity<=10000 and tier.serial==M.serial
        and GetTime()-tier.at<=30 and not plan.approvedRemaining)
    ui.details:Show();ui.details:SetEnabled(v.selected~=nil)
    ui.details:SetText(v.writDetailsExpanded and "Back to prices" or "More details")
    ui.prices:SetShown(not v.writDetailsExpanded);v.detailScroll:SetShown(v.writDetailsExpanded==true)
    local prices=ui.prices;local total,unknown,priceChanged=0,false,false
    prices.status:SetHeight(favorMode and 64 or 90)
    local detailHeight=favorMode and 266 or 300
    if v.detailScroll:GetHeight()~=detailHeight then v.detailScroll:SetHeight(detailHeight)end
    for _,heading in ipairs(prices.headings)do heading:SetShown(plan~=nil)end
    for i,display in ipairs(prices.rows)do
        local e=plan and plan.entries[i];display:SetShown(e~=nil)
        if e then
            local unit,cost,status,quote=purchasePrices(e);local writ=e.key.itemID==v.selected.writ.id
            A.UpdateText(display.name,writ and (crates and "Waylaid Crate" or "Craftsman's Writ") or A.ItemLabel(e))
            A.UpdateText(display.quantity,quote and quote.quantity or e.need)
            A.UpdateText(display.unit,A.MoneyText(unit,"cost"));A.UpdateText(display.total,A.MoneyText(cost,"cost"))
            local note=status.." | Need "..e.required.." | Bags/mail "..math.min(e.owned,e.required)
            if forged then
                if plan.forgedBatch then note=(e.purchased or 0).." / "..plan.target.." bought | Limit "..A.Money(plan.forgedCeiling).." each"
                elseif tier and (e.purchased or 0)==0 then note=tier.quantity.." at "..A.Money(tier.price).." each | All: "..A.Money(tier.cost)
                else note=e.need==0 and "Purchased | Check prices to buy more" or "Buy an additional crate; bags/mail kept" end
            elseif status=="Stack only" then
                local stack=e.writPrices.stack;note="Stack only: "..stack.quantity.." for "..A.Money(stack.total).." | Need 1"
            elseif writ and not plan.crateBatch then note=note.." | Singles only"end
            if quote and (quote.extra or 0)>0 then note=note.." | +"..quote.extra.." in whole stacks"end
            A.UpdateText(display.have,note)
            if status=="Price changed" then priceChanged=true end
            if cost==nil then unknown=true else total=total+cost end
        end
    end
    if forged and plan then
        local receipt=prices.rows[2];receipt:Show()
        A.UpdateText(receipt.name,"Forged receipt");A.UpdateText(receipt.quantity,plan.target)
        A.UpdateText(receipt.unit,A.ValueText("15 Favor","cost",true));A.UpdateText(receipt.total,A.ValueText((15*plan.target).." Favor","cost",true))
        A.UpdateText(receipt.have,"Vendor only | Friendly | Buy from the scribe")
    end
    A.UpdateText(prices.total,plan and ((priceChanged and "New live total: " or forged and "Empty crate to buy: " or "Total to buy: ")..A.MoneyText(not unknown and total or nil,"cost")) or "")
    local favor=crates and v.selected and v.selected.crate.favor
    local reward=v.selected and v.selected.writ.rep
    local repText=reward and (self:WritTierLabel(v.selected.writ.tier).." (base)\nBuy cost / rep: "..A.MoneyText(not unknown and math.ceil((total+(plan and plan.spent or 0))/reward) or nil,"cost")) or "Reputation unknown"
    A.UpdateText(prices.limits,plan and (crates and (favor and (favor.." base Favor | Cost / Favor: "..A.MoneyText(not unknown and math.ceil((total+(plan.spent or 0))/favor) or nil,"cost")) or "Favor reward unknown") or repText) or "")
    if favorMode and plan then
        local reward=favor and favor*plan.crafts
        A.UpdateText(prices.limits,plan.crafts.." set(s) | "..(reward and (reward.." base Favor") or "Favor reward unknown")
            .."\nBuy cost / Favor: "..A.MoneyText(not unknown and reward and math.ceil((total+(plan.spent or 0))/reward) or nil,"cost"))
    end
    if forged and plan then
        local value=v.selected.receiptValue
        local rep=50*plan.target
        local full=not unknown and value and (total+(plan.spent or 0)+value*plan.target) or nil
        A.UpdateText(prices.limits,rep.." base rep | Est. cost / rep: "..A.MoneyText(full and math.ceil(full/rep),"cost").."\nFavor valued from saved filling costs.")
    end
    local text=why or (plan and (v.selected.active and "Writ already accepted. " or "").."Check prices for this turn-in, then buy here." or (crates and "Select a crate to compare its filling options." or "Select a writ to see its prices."))
    if plan and plan==A.craftMaterialOrder then
        text=P.status or plan.status or text
        if not busy and not plan.ready then
            for _,e in ipairs(plan.entries)do if e.need>0 and e.reason then text=(e.key.itemID==plan.writ and (crates and "Crate: " or "Writ: ") or "Items: ")..e.reason;break end end
            if priceChanged then text=text..". Check prices again before buying." end
        end
    elseif P.status then text=P.status end
    if not A.ahOpen then text="Saved prices. Visit an auction house to buy."end
    if forged then text=text.."\nThis button buys only the empty crate."end
    if plan and not plan.priceReview then text=A.TradeProgressText(v.page,text,plan) end
    A.UpdateText(prices.status,text)
end
function P:WritPurchaseText(row)
    local ui=A.professionPanel and A.professionPanel.writBuy
    local plan=ui and ui.plan
    local recipe=self:WritPurchaseRecipe(row)
    if not plan or not recipe or plan.recipe.id~=recipe.id then return ui and ui.reason or "Select Check prices to quote this turn-in." end
    local lines={A.ValueText(row.forged and ("Buy "..plan.target.." empty crate(s)") or row.crate and ("Buy "..plan.crafts.." crate set(s) + filling items") or "Buy writ + finished items","value",true)}
    local total,unknown=0,false
    if row.active then lines[#lines+1]="Writ accepted: no new writ needed."end
    for _,e in ipairs(plan.entries)do
        local unit,cost,status,quote=purchasePrices(e)
        local label=e.key.itemID==row.writ.id and (row.crate and "Crate" or "Writ") or e.name
        lines[#lines+1]=label.." x "..e.required..(row.forged and (" | Bought "..(e.purchased or 0)) or (" | Have "..math.min(e.owned,e.required))).." / Buy "..(quote and quote.quantity or e.need)
        lines[#lines+1]=status..": "..A.MoneyText(unit,"cost").." each | "..A.MoneyText(cost,"cost").." total"
        if status=="Stack only" then local s=e.writPrices.stack;lines[#lines+1]=A.WarningText("Only whole stacks: "..s.quantity.." for "..A.Money(s.total)..". One writ cannot be bought from that auction.")end
        if quote and (quote.extra or 0)>0 then lines[#lines+1]=A.WarningText("Whole stacks include "..quote.extra.." extra.")end
        if e.cost==nil and e.reason then lines[#lines+1]=A.WarningText(e.reason)end
        if cost==nil then unknown=true else total=total+cost end
    end
    lines[#lines+1]="Purchase total: "..A.MoneyText(not unknown and total or nil,"cost")
    if plan.spent and plan.spent>0 then lines[#lines+1]="Already spent: "..A.Money(plan.spent)end
    if plan==A.craftMaterialOrder then
        lines[#lines+1]=(plan.checking or M:Busy()) and (M.status or "Checking prices...") or P.status or plan.status
    else lines[#lines+1]=row.forged and "Check fresh prices, then buy the empty crate here. The receipt costs 15 Favor at the scribe." or row.crate and "Check fresh prices, then buy the crate and its filling items here." or "Check fresh prices, then buy the writ and its turn-in items here."end
    if not A.ahOpen then lines[#lines+1]="Visit an auction house to buy."end
    return table.concat(lines,"\n")
end
function P:WritDetail(row)
    if not row then return "Ranks each writ independently using saved market prices.\n\nTotal includes the writ and the cheapest eligible supply route: buy the item or craft a recipe known by this character.\n\nBag items can reduce cash needed. Items reserved for other recipes are excluded.\n\nBase reputation; cost is before the Coin Pouch reward. Select a writ for its item, quantities and turn-in location."end
    local w=row.writ;local lines={self:WritPurchaseText(row),"",A.ValueText("Turn-in comparison","value",true),A.ValueText(w.tier.." | "..w.profession,"value",true),
        "Deliver: "..w.quantity.." x "..w.name,A.ValueText(w.rep.." base reputation","positive",true),
        "Total to spend: "..A.MoneyText(row.total,"cost"),"Cost / rep: "..A.MoneyText(row.perRep and math.ceil(row.perRep),"cost"),
        "Route: "..row.route..(row.status~=row.route and (" | "..row.status) or ""),""}
    for _,part in ipairs(row.parts)do
        if part==row.writPart and row.active then lines[#lines+1]="Writ already accepted; no additional writ needed."
        else
        lines[#lines+1]=(part.name or tostring(part.key.itemID)).." x "..part.quantity
        lines[#lines+1]="  Have "..part.have.." | Need "..part.need.." | "..A.MoneyText(part.cost,"cost").." ("..part.method..")"
        if part.reason and part.cost==nil then lines[#lines+1]=A.WarningText(part.reason)end
        end
    end
    if row.recipe then lines[#lines+1]="Craft "..row.crafts.." time(s); whole crafts included."end
    lines[#lines+1]="";lines[#lines+1]="Buy route: "..A.MoneyText(row.buyCost,"cost")
    lines[#lines+1]="Craft route: "..(#row.recipeOptions==0 and "Recipe not known on this character" or A.MoneyText(row.craftCost,"cost"))
    lines[#lines+1]="";lines[#lines+1]=self:WritDestinationText(w)..(w.x and w.y and (" ("..w.x..", "..w.y..")") or "")
    if destination(w)=="?"then lines[#lines+1]="Turn-in location not recorded. Use the quest map."end
    lines[#lines+1]="Requires character level "..w.minLevel..". Each writ is a separate daily."
    if row.done then lines[#lines+1]="Completed today. The live daily-reset countdown is below the list."end
    if not row.dailyKnown then lines[#lines+1]=A.WarningText("Client daily completion status unavailable; check your quest log.")end
    lines[#lines+1]=row.priceAt and ("Oldest used price: "..A.PriceAge(row.priceAt)) or "Uses owned items or missing prices."
    if row.starting then lines[#lines+1]=A.WarningText("Starting asks may be bids. View listings before buying.")end
    if row.partial then lines[#lines+1]=A.WarningText("Includes a partial market scan.")end
    lines[#lines+1]="One turn-in estimate, before Coin Pouch rewards. Bag credit: "..(self:WritSettings().owned and "on (unreserved stock only)." or "off.")
    return table.concat(lines,"\n")
end
function P:WritChoices(v,kind)
    if v.page~="Writs" or M.pending or M:Busy() or A.Scanner:Busy()then return end
    local o=self:WritSettings();local choices,selected,anchor
    if kind=="sort"then choices={{text="Lowest cost / rep",value="Rep"},{text="Lowest total",value="Total"},{text="By destination",value="Destination"},{text="Cheapest locations",value="DestinationCost"}};selected=o.sort or "Total";anchor=v.modeButton
    elseif kind=="tier"then
        choices={{text="All difficulties",value=false}};selected=o.tier or false;anchor=v.writTier
        for _,tier in ipairs({"Journeyman","Expert","Artisan"})do choices[#choices+1]={text=self:WritTierLabel(tier),value=tier}end
    else
        choices={{text="All professions",value=false}};selected=o.profession or false;anchor=v.professionFilter
        for _,name in ipairs({"Alchemy","Blacksmithing","Engineering","Leatherworking","Tailoring"})do choices[#choices+1]={text=name,value=name}end
    end
    A.ChoiceMenu(v,anchor,choices,selected,function(value)
        if kind=="sort"then o.sort=value elseif kind=="tier"then o.tier=value or nil else o.profession=value or nil end
        v.selected,v.offset=nil,0;A.RefreshProfessions()
    end,"ForeverProfessionToolsMenu",function()return v.page=="Writs" and not M.pending and not M:Busy() and not A.Scanner:Busy()end)
end
function P:SetWritAverage(value)
    if not P.Whole(value,1,150)then return false,"Enter a whole number from 1 to 150."end
    if M.pending or M:Busy() or A.Scanner:Busy()then return false,"Wait for the current check or purchase."end
    local o=self:WritSettings()
    if o.averageCount~=value then
        o.averageCount=value
        if A.craftMaterialOrder and A.craftMaterialOrder.writ then A.StopCraftMaterialOrder()end
        local v=A.professionPanel;if v then v.selected,v.offset=nil,0 end
    end
    return true
end
function P:WritGroupAverage(group)
    if not self:WritSettings().available then return #group.rows.." completed / locked"end
    if group.key=="?"then return "Destination unverified"end
    if not group.average then return "No priced, available writs"end
    return "Avg "..group.count.."/"..group.target..": "..A.MoneyText(math.ceil(group.average),"cost")
end
function P:WritGroupHelp(group)
    if not self:WritSettings().available then return "Only completed or locked writs matching your filters. These writs are excluded from available turn-in cost averages."end
    if group.key=="?"then return "These writs have unrecorded destinations. They are not treated as one delivery trip and are excluded from destination averages."end
    return "Average total turn-in cost of the cheapest "..group.count.." of "..group.target.." requested writs in this filtered group.\n"
        .."Includes the writ and its cheapest eligible supply route. Completed, level-locked and unpriced writs are excluded.\n"
        ..group.missing.." available writ(s) lack prices.\nPer-writ estimates; shared bag items are not reserved across the group."
end
function P:WritScrollView(v,summary)
    v.writDisplay=summary and summary.display or v.data
    local maximum=math.max(0,#v.writDisplay-(v.visibleRows or 15))
    v.offset=math.max(0,math.min(v.offset or 0,maximum))
    v.previousPage:Hide();v.nextPage:Hide();v.writWheel:Show()
    local height=(v.visibleRows or 15)*25
    local layout="writ:"..height
    if v.listScrollLayout~=layout then
        v.listScrollLayout=layout
        v.writWheel:ClearAllPoints();v.writWheel:SetPoint("TOPLEFT",20,-173);v.writWheel:SetSize(650,height)
        v.writScroll:ClearAllPoints();v.writScroll:SetPoint("TOPLEFT",678,-173);v.writScroll:SetHeight(height)
    end
    local scroll=v.writScroll
    scroll.updating=true;scroll:SetMinMaxValues(0,maximum);scroll:SetValue(v.offset);scroll.updating=false
    scroll:SetShown(maximum>0);scroll:SetEnabled(maximum>0)
    if scroll.thumb then scroll.thumb:SetHeight(math.max(24,height*math.min(1,(v.visibleRows or 15)/math.max(1,#v.writDisplay))))end
end
function P:ScrollWrits(v,offset)
    if v.page~="Writs" and v.page~="Crates" or not v.writDisplay or type(offset)~="number" or offset~=offset then return end
    offset=math.floor(math.max(0,math.min(math.max(0,#v.writDisplay-(v.visibleRows or 15)),offset))+.5)
    if offset==v.offset then return end
    v.offset=offset
    if GameTooltip then GameTooltip:Hide()end
    A.RefreshProfessions()
end
function P:WritDestinationLabel()
    local o=self:WritSettings();local place=o.destination and self:WritDestinations().byKey[o.destination]
    return "Deliver to: "..(o.destination=="?" and "Unknown" or place and place.name or o.zone or "All")
end
function P:WritDestinationChoices(v,zoneName)
    local function available()return v.page=="Writs" and not M.pending and not M:Busy() and not A.Scanner:Busy()end
    if not available()then A.CloseActionMenu();return end
    local index=self:WritDestinations();local o=self:WritSettings();local zone=zoneName and index.byZone[zoneName]
    local choices,selected={}
    if zone then
        choices={{text="< All destinations",value="back"},{text="All in "..zone.name,value="zone"}}
        selected=o.destination or (o.zone==zone.name and "zone")
        for _,place in ipairs(zone.places)do choices[#choices+1]={text=place.name.." ("..place.count..")",value=place.key}end
    else
        choices={{text="All destinations",value="all"},{text="Unknown destination ("..index.unknown..")",value="?"}}
        selected=o.destination=="?" and "?" or not o.zone and not o.destination and "all" or o.zone
        for _,entry in ipairs(index.zones)do choices[#choices+1]={text=entry.name.." ("..entry.count..") >",value=entry.name,reselect=true}end
    end
    A.ChoiceMenu(v,v.writDestination,choices,selected,function(value)
        if value=="back"then self:WritDestinationChoices(v);return end
        if not zone and value~="all" and value~="?"then self:WritDestinationChoices(v,value);return end
        o.zone=zone and zone.name or nil
        o.destination=value~="all" and value~="zone" and value or nil
        if A.craftMaterialOrder and A.craftMaterialOrder.writ then A.StopCraftMaterialOrder()end
        v.selected,v.offset=nil,0;v.detailScroll:SetVerticalScroll(0);self.status=nil;A.RefreshProfessions()
    end,"ForeverProfessionToolsMenu",available)
end
function P:CheckWritPrices(row)
    if not row or not M:Ready()then return end
    local ids,keys,seen={row.writ.id,row.writ.itemID},{},{}
    for _,r in ipairs(row.recipeOptions)do for _,mat in ipairs(r.reagents or {})do ids[#ids+1]=mat.id end end
    for _,id in ipairs(ids)do if not seen[id]then
        local key,ambiguous,cache=A.SavedMarketKey(A.BasicKey(id))
        if ambiguous or cache and not cache.ready then P.status="Saved item variants are unclear or still preparing.";A.RefreshProfessions();return end
        seen[id]=true;keys[#keys+1]=key
    end end
    local sequence={entries=keys,failures=0};P.status="Checking only this writ, its item and known recipe materials..."
    M:StartSequence(sequence,function(key,run)
        M:Search(key,function(result)if M.sequence~=run then return end;if not result then run.failures=run.failures+1 end;M:AdvanceSequence(run)end,true)
    end,function(run)
        P:Changed();P.status="Writ prices checked; "..run.failures.." unavailable queries. "..(run.failures>0 and "Failed checks may retain older estimates." or "Review live quantities before buying.")
        A.RefreshProfessions()
    end)
    A.RefreshProfessions()
end
function A.WritQuestChanged(event,id)
    if not A.db then return end
    if event=="DAILY_QUESTS_RESET"then P.writReset=nil end
    if event=="QUEST_TURNED_IN"then
        local found=false;for _,w in ipairs(A.Writs)do if w.quest==id then found=true;break end end
        if not found then return end
    end
    A.writQuestRevision=(A.writQuestRevision or 0)+1;A.uiRevision=(A.uiRevision or 0)+1
end
