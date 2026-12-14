local _,A=...
local P,M=A.Profession,A.Market
-- Forged Delivery Receipt (262902), Friendly: 15 Favor + one empty crate -> 50 base rep.
-- See THIRD-PARTY-NOTICES.txt. These comparisons exclude turn-in coin rewards.
local receiptFavor,receiptRep=15,50
function A.CratesVisible()return A.FrameVisible(A.professionPanel) and A.professionPanel.page=="Crates"end
function P:CrateSettings()
    local s=self:State();s.crateOptions=s.crateOptions or {};return s.crateOptions
end
function P:ForgedCrateMode()return self:CrateSettings().purpose=="Rep"end
function P:CrateSetCount(v)
    local ui=v and v.writBuy
    local count=ui and ui.setsOwner==self:State() and tonumber(ui.sets:GetText()) or nil
    if not ui or ui.setsOwner~=self:State() then count=self:CrateSettings().sets or 1 end
    if not P.Whole(count,1,10000) then return nil,"Enter a whole number of sets from 1 to 10000." end
    return count
end
function P:CrateSetsChanged(v)
    local ui=v.writBuy
    if ui.syncingSets or v.page~="Crates" or self:ForgedCrateMode()then return end
    if M.pending or M:Busy() or A.Scanner:Busy()then
        ui.syncingSets=true;ui.sets:SetText(tostring(self:CrateSettings().sets or 1));ui.syncingSets=nil;return
    end
    local count=self:CrateSetCount(v)
    if count then self:CrateSettings().sets=count end
    local plan=A.craftMaterialOrder
    if plan and plan.crate and not plan.forged then A.StopCraftMaterialOrder()end
    self.status,ui.preview=nil,nil;A.RefreshProfessions()
end
local function viewKey(query)
    local o=P:CrateSettings();return table.concat({query or "",o.sort or "Favor",o.tier or "",tostring(o.owned==true),o.purpose or "Favor"},"/")
end
local function revision(query)
    return table.concat({M.scope or "",tostring(A.Crates),A.PriceRevision(),
        A.inventoryRevision or 0,A.craftMaterialRevision or 0,A.qualityRevision or 0,P.Call(UnitLevel,"player") or 0,viewKey(query)},"/")
end
function P:CrateQuote(c,job)
    local row={crate=c,writ=c,name=c.name,key=A.BasicKey(c.id),quality=c.quality,rep=c.favor,eligible=job.level and job.level>=c.minLevel or false,fills={}}
    row.cratePart=self:TurnInItemCost(c.id,"Waylaid Crate: "..c.name,1,job)
    for _,f in ipairs(c.fills)do row.fills[#row.fills+1]=self:TurnInItemCost(f.id,f.name,f.quantity,job)end
    table.sort(row.fills,function(a,b)if a.cost~=b.cost then return (a.cost or math.huge)<(b.cost or math.huge)end;return a.id<b.id end)
    row.fill=row.fills[1];row.fillCost=row.fill and row.fill.cost;row.crateCost=row.cratePart.cost
    row.total=row.crateCost and row.fillCost and row.crateCost+row.fillCost
    row.perRep=row.total and c.favor and row.total/c.favor
    return row
end
function P:ForgedCrateCosts(row,source)
    row.forged,row.rep,row.favorSpent=true,receiptRep,receiptFavor
    row.favorSource=source
    row.receiptValue=source and source.perFavor*receiptFavor or nil
    row.total=row.crateCost and row.receiptValue and row.crateCost+row.receiptValue
    row.perRep=row.total and row.total/receiptRep
    row.cashPerRep=row.crateCost and row.crateCost/receiptRep
    return row
end
function P:CrateRows(query)
    query=(query or ""):lower():match("^%s*(.-)%s*$")
    local rev=revision(query);local cache=self.crateCache
    if cache and cache.state==self:State() and cache.revision==rev and (not cache.refreshAt or time()<cache.refreshAt) then return cache.rows,cache.summary,false end
    if not self.crateJob or self.crateJob.revision~=rev then
        local o=self:CrateSettings();local stock={};local inv=A.db.inventory and A.db.inventory[M.scope]
        local bags=inv and inv.bags
        if o.owned and bags and inv.interface==select(4,GetBuildInfo()) and bags.at>=time()-A.HISTORY_SECONDS then
            for k,n in pairs(bags.counts or {})do local id=tonumber(k:match("^(%d+):"));if id then stock[id]=(stock[id] or 0)+n end end
            local shopping=self:State().craftShopping
            for _,order in pairs(shopping and shopping.orders or {})do for k,n in pairs(order.amounts or {})do
                local id=tonumber(k:match("^(%d+):"));if id then stock[id]=math.max(0,(stock[id] or 0)-n)end
            end end
        end
        self.crateJob={refreshAt=o.owned and bags and bags.at and bags.at>=time()-A.HISTORY_SECONDS and bags.at+A.HISTORY_SECONDS+1 or nil,
            revision=rev,viewKey=viewKey(query),query=query,sort=o.sort,owned=o.owned,stock=stock,tier=o.tier,forged=self:ForgedCrateMode(),
            level=P.Call(UnitLevel,"player"),state=self:State(),scope=M.scope,index=1,rows={},materialSeen={},
            summary={refreshMaterials={},missing=0,priced=0,unknownReward=0}}
    end
    local usable=cache and cache.state==self:State() and cache.viewKey==viewKey(query)
    return usable and cache.rows or {},usable and cache.summary or self.crateJob.summary,true
end
function A.CrateWork(budget)
    local job=P.crateJob;if not job or not A.CratesVisible()then return end
    if job.state~=P:State() or job.scope~=M.scope or job.revision~=revision(job.query)then P.crateJob=nil;return end
    if A.CurrentPricesPending() then return end
    local slice=A.WorkBudget(8,1)
    while slice() and budget()do
        local c=A.Crates[job.index];job.index=job.index+1
        if not c then
            if job.forged then
                job.summary.priced,job.summary.missing,job.summary.unknownReward=0,0,0
                for _,row in ipairs(job.rows)do
                    P:ForgedCrateCosts(row,job.favorSource)
                    local field=row.total~=nil and "priced" or "missing";job.summary[field]=job.summary[field]+1
                end
                job.summary.favorSource=job.favorSource
            end
            local hold=P.crateOrder
            if hold and (hold.viewKey~=job.viewKey or hold.state~=job.state or hold.scope~=M.scope or hold.source~=A.Crates)then P.crateOrder=nil;hold=nil end
            table.sort(job.rows,function(a,b)
                if hold and hold.ids[a.crate.id]~=hold.ids[b.crate.id]then return (hold.ids[a.crate.id] or math.huge)<(hold.ids[b.crate.id] or math.huge)end
                local x,y=job.sort=="Total" and a.total or a.perRep,job.sort=="Total" and b.total or b.perRep
                if x~=y then return (x or math.huge)<(y or math.huge)end
                if job.forged and a.crateCost~=b.crateCost then return (a.crateCost or math.huge)<(b.crateCost or math.huge)end
                return a.crate.id<b.crate.id
            end)
            P.crateCache={refreshAt=job.refreshAt,state=job.state,scope=M.scope,revision=job.revision,viewKey=job.viewKey,rows=job.rows,summary=job.summary};P.crateJob=nil;return
        end
        -- Favor is valued from every level-eligible, fully priced crate, independent
        -- of the display filters and bag credit. Owned Favor is not valued as free.
        local base,favorCandidate
        if job.forged then
            base=A.WithPriceExpiry(job,P.CrateQuote,P,c,{level=job.level,owned=false,stock={}})
            favorCandidate=base.eligible and c.favor
            if favorCandidate and base.perRep and (not job.favorSource or base.perRep<job.favorSource.perFavor
                or base.perRep==job.favorSource.perFavor and c.id<job.favorSource.crate.id)then
                job.favorSource={crate=c,fill=base.fill,total=base.total,perFavor=base.perRep}
            end
        end
        local text=c.name:lower();if not job.forged then for _,f in ipairs(c.fills)do text=text.." "..f.name:lower()end end
        local visible=(not job.tier or c.tier==job.tier) and (job.query=="" or text:find(job.query,1,true) or tostring(c.id)==job.query)
        if visible or favorCandidate then
            P:AddRefreshItem(job,c.id)
            if not job.forged or favorCandidate then P:AddRefreshMaterials(job,c.fills) end
        end
        if visible then
            local row=base and not job.owned and base or A.WithPriceExpiry(job,P.CrateQuote,P,c,job);job.rows[#job.rows+1]=row
            local key=row.total~=nil and "priced" or "missing";job.summary[key]=job.summary[key]+1
            if not c.favor then job.summary.unknownReward=job.summary.unknownReward+1 end
        end
        A.backgroundWorked=true
    end
end
function P:CrateSelectedFill(row)
    if not row or not row.crate or row.forged then return end
    local id=A.professionPanel.crateFillID
    if id then for _,f in ipairs(row.fills)do if f.id==id then return f end end end
    return row.fill
end
function A.ForgedCrateTier(result)
    if not result then return end
    local tier={quantity=0,cost=0,at=GetTime(),serial=M.serial,result={commodity=result.commodity,rows={}}}
    local seen={}
    for _,r in ipairs(result.rows or {})do
        local quantity=result.commodity and r.available or r.quantity
        local price=r.price
        if type(price)=="number" and price>0 and price<=1e12 and (r.available or 0)>0 and P.Whole(quantity,1,100000000)
            and (result.commodity or not r.own and r.auctionID and not seen[r.auctionID] and not A.PurchasedAuctionHidden(r)
                and P.Whole(r.total,1,1e14) and price==r.total/quantity)then
            if not result.commodity then seen[r.auctionID]=true end
            if not tier.price or price<tier.price then tier.price=price;tier.quantity=0;tier.cost=0;tier.result.rows={} end
            if price==tier.price then
                local supply=r.listedQuantity and A.ListingSupply(r) or quantity
                tier.quantity=tier.quantity+supply
                local cost=(result.commodity or r.listedQuantity) and price*supply or r.total
                tier.cost=tier.cost+cost
                tier.result.rows[#tier.result.rows+1]=r
            end
        end
    end
    return tier.quantity>0 and tier or nil
end
function P:CratePurchaseRecipe(row)
    local c=row.crate
    if row.forged then
        local cached=self.forgedPurchaseRecipe
        if cached and cached.crate==c then return cached.recipe end
        local recipe={id="forged:"..c.id,key=A.BasicKey(c.id),itemID=c.id,name=c.name,output=1,minimumOutput=1,
            reagents={{id=c.id,name="Waylaid Crate: "..c.name,quantity=1}}}
        self.forgedPurchaseRecipe={crate=c,recipe=recipe};return recipe
    end
    local fill=self:CrateSelectedFill(row)
    local level=P.Call(UnitLevel,"player")
    if not level or level<c.minLevel then return nil,"This crate requires character level "..c.minLevel.."."end
    if not fill then return nil,"Choose a filling item."end
    local cached=self.cratePurchaseRecipe
    if cached and cached.crate==c and cached.fill==fill.id then return cached.recipe end
    local recipe={id="crate:"..c.id..":"..fill.id,key=A.BasicKey(c.id),itemID=c.id,name=c.name,output=1,minimumOutput=1,
        reagents={{id=c.id,name="Waylaid Crate: "..c.name,quantity=1},{id=fill.id,name=fill.name,quantity=fill.quantity}}}
    self.cratePurchaseRecipe={crate=c,fill=fill.id,recipe=recipe};return recipe
end
function P:CheckCratePurchase(v)
    if not v.selected then return false end
    local target,reason=1,nil
    if not v.selected.forged then target,reason=self:CrateSetCount(v)end
    if not target then self.status=reason;A.RefreshProfessions();return false end
    local fill=self:CrateSelectedFill(v.selected);if not fill and not v.selected.forged then return false end
    v.crateFillID=fill and fill.id
    local recipe,why=self:CratePurchaseRecipe(v.selected)
    if not recipe then self.status=why;A.RefreshProfessions();return false end
    local cache=self.crateCache
    if cache then
        local hold={viewKey=cache.viewKey,state=self:State(),scope=M.scope,source=A.Crates,ids={}}
        for i,row in ipairs(cache.rows)do hold.ids[row.crate.id]=i end;self.crateOrder=hold
    end
    self.status=nil;return A.CheckCraftMaterials(recipe,target,{writ=v.selected.crate.id,crate=true,forged=v.selected.forged})
end
function P:CrateChoices(v,kind)
    if M.pending or M:Busy() or A.Scanner:Busy()then return end
    local o=self:CrateSettings();local choices,selected,anchor
    if kind=="purpose"then choices={{text="Earn Merchant's Favor",value="Favor"},{text="Forged reputation",value="Rep"}};selected=o.purpose or "Favor";anchor=v.cratePurpose
    elseif kind=="sort"then choices={{text=self:ForgedCrateMode() and "Lowest cost / rep" or "Lowest cost / favor",value="Favor"},{text="Lowest total",value="Total"}};selected=o.sort or "Favor";anchor=v.modeButton
    elseif kind=="tier"then
        choices={{text="All tiers",value=false}};for _,tier in ipairs({"Apprentice","Journeyman","Expert","Artisan"})do choices[#choices+1]={text=tier,value=tier}end
        selected=o.tier or false;anchor=v.professionFilter
    else
        choices={};local row=v.selected;if not row then return end
        for _,f in ipairs(row.fills)do choices[#choices+1]={text=f.quantity.." x "..f.name.." - "..A.Money(f.cost),value=f.id}end
        local fill=self:CrateSelectedFill(row);selected=fill and fill.id;anchor=v.crateFill
    end
    A.ChoiceMenu(v,anchor,choices,selected,function(value)
        if kind=="fill"then v.crateFillID=value;A.StopCraftMaterialOrder();A.craftMaterialOrder=nil
        else o[kind]=value or nil;v.selected,v.offset,v.crateFillID=nil,0,nil end
        A.RefreshProfessions()
    end,"ForeverProfessionToolsMenu",function()return v.page=="Crates" and not M.pending and not M:Busy() and not A.Scanner:Busy()end)
end
function P:CrateOptions(v)
    local o=self:CrateSettings()
    A.ToggleActionMenu(v,v.options,{{text=o.owned and "Use full purchase costs" or "Credit unreserved bag items",disabled=M.pending~=nil or M:Busy(),action=function()
        o.owned=not o.owned;v.selected,v.offset,v.crateFillID=nil,0,nil;A.RefreshProfessions()
    end}},"ForeverProfessionToolsMenu")
end
function P:CrateDetail(row)
    if row and row.forged then return self:ForgedCrateDetail(row)end
    if not row then return "Compare one crate plus one accepted filling bundle using saved prices.\nLowest cost per base Merchant's Favor appears first. Unknown rewards are not ranked as free.\n\nSelect a crate to check and buy its items."end
    local c=row.crate;local lines={self:WritPurchaseText(row),"",A.ValueText(c.favor and (c.favor.." base Merchant's Favor / set") or "Favor reward unknown","positive",c.favor~=nil),
        "Saved total / set: "..A.MoneyText(row.total,"cost"),"Cost / favor: "..A.MoneyText(row.perRep and math.ceil(row.perRep),"cost"),"","Per set, choose ONE filling bundle:"}
    for _,f in ipairs(row.fills)do lines[#lines+1]=f.quantity.." x "..f.name.." - "..(f.reason or A.MoneyText(f.cost,"cost"))end
    lines[#lines+1]="";lines[#lines+1]="Turn in: "..(UnitFactionGroup("player")=="Horde" and "Durotar Supply and Logistics, west of the Crossroads, The Barrens." or "Azeroth Commerce Authority, Three Corners, Redridge Mountains.")
    lines[#lines+1]="Requires level "..c.minLevel..". No profession required to fill."
    lines[#lines+1]="Base repeatable Favor; excludes the one-time Shipping Label and random Performance Bonus. Cost is before turn-in coin rewards."
    if not c.favor then lines[#lines+1]="Artisan Favor rewards are unconfirmed; cost / favor stays unknown."end
    return table.concat(lines,"\n")
end
function P:ForgedCrateDetail(row)
    local source=row.favorSource
    local lines={self:WritPurchaseText(row),"",A.ValueText("Forged Delivery Receipt - 50 base rep","positive",true),
        "One EMPTY crate + 15 Merchant's Favor. No filling items.",
        "Empty crate: "..A.MoneyText(row.crateCost,"cost"),
        "15 Favor estimated value: "..A.MoneyText(row.receiptValue and math.ceil(row.receiptValue),"cost"),
        "Estimated combined cost: "..A.MoneyText(row.total and math.ceil(row.total),"cost"),
        "Estimated cost / rep: "..A.MoneyText(row.perRep and math.ceil(row.perRep),"cost"),
        "Cash only: "..A.MoneyText(row.cashPerRep and math.ceil(row.cashPerRep),"cost").." / rep + 0.3 Favor / rep.",""}
    if source then
        lines[#lines+1]="Favor valuation: "..source.crate.name.." filled with "..source.fill.quantity.." x "..source.fill.name.."."
        lines[#lines+1]="One filled crate: "..A.Money(source.total).." for "..source.crate.favor.." Favor."
        local n=math.ceil(receiptFavor/source.crate.favor)
        lines[#lines+1]="Starting with no Favor, this route needs "..n.." filled crate(s) ("..A.Money(n*source.total)..") plus a separate empty crate; "..(n*source.crate.favor-receiptFavor).." Favor left over."
    else lines[#lines+1]=A.WarningText("Favor value unknown: no level-eligible filling route has complete saved prices and a known reward. The 15 Favor is still required.")end
    local horde=UnitFactionGroup("player")=="Horde"
    lines[#lines+1]="";lines[#lines+1]="Requires Friendly with your supply faction. Buy the receipt from "..(horde and "Kurvelk Shadowhoof, west of the Crossroads, The Barrens." or "Dianne Softstep, Three Corners, Redridge Mountains.")
    lines[#lines+1]="Use the receipt on the empty crate, then return the Notarized Shipping Container to "..(horde and "Dokimi." or "Marcy Baker.")
    lines[#lines+1]="Check prices / Buy now purchases only the empty crate. Buy the receipt at the scribe for 15 Favor."
    lines[#lines+1]="Favor value is an estimate of its replacement cost over repeated turn-ins, not a gold charge. Full purchase prices are used for its valuation. Excludes turn-in coin rewards, random bonuses and the one-time Shipping Label."
    return table.concat(lines,"\n")
end
