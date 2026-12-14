local _,A=...
local P,M=A.Profession,A.Market
function A.FirstAidVisible()
    return A.FrameVisible(A.professionPanel) and A.professionPanel.page=="First Aid"
end
local function revision()
    return table.concat({M.scope or "",tostring(P:State()),tostring(A.BuiltinRecipes),P.revision,A.recipeRevision or 0,
        A.PriceRevision(),A.qualityRevision or 0,A.craftRefreshRevision or 0},"/")
end
function P:FirstAidMode()return A.ViewChoice("firstAidMode","All recipes")end
function P:FirstAidAccess()return A.ViewChoice("firstAidAccess",self:FirstAidMode()=="Learned only" and "This character" or "All recipes")end
function P:FirstAidProfitable()return A.ViewChoice("firstAidProfitOnly",self:FirstAidMode()=="Profitable")==true end
function P:FirstAidQuote(recipe,raw,known)
    -- A vendor sale needs ingredient quotes and the client's vendor value,
    -- never an AH output price, sale fee, price buffer or free bag materials.
    local r={};for k,v in pairs(recipe)do r[k]=v end
    r.output=recipe.minimumOutput or recipe.output
    local row=A.CraftQuote(r,1,true)
    if not row then return end
    row.known,row.requiredSkill=known,raw and raw.req
    row.item=A.ReadItem(recipe.link,recipe.itemID)
    row.vendorUnit=row.item and row.item.vendor
    row.vendorProceeds=row.vendorUnit and P.Whole(row.quantity,1,10000) and row.vendorUnit*row.quantity or nil
    row.loading=not row.item
    if row.loadingPrices or recipe.incomplete or recipe.disabled or recipe.ambiguous or recipe.service then row.cost=nil end
    for _,mat in ipairs(row.materials)do
        if not A.QualityPrice(mat.key,mat.priceAt,mat.complete)then row.cost=nil;row.filtered=true end
    end
    if row.vendorProceeds and row.cost then
        row.profit=row.vendorProceeds-row.cost
        row.roi=row.cost>0 and row.profit/row.cost*100 or nil
    end
    if #row.materials==1 and row.vendorProceeds then
        local mat=row.materials[1]
        -- Strictly positive profit, including fractional per-unit break-even.
        row.maxBuy=math.max(0,math.ceil(row.vendorProceeds/mat.quantity)-1)
        row.stackCrafts=math.floor(20/mat.quantity)
        row.stackProfit=row.profit and row.profit*row.stackCrafts or nil
    end
    row.status=row.loading and "Loading vendor value" or row.cost==nil and (row.filtered and "Price filter" or "Missing material prices")
        or row.vendorUnit==0 and "No vendor value" or row.starting and "Starting ask estimate" or "Saved-price estimate"
    return row
end
function P:FirstAidRows(query)
    query=(query or ""):lower():match("^%s*(.-)%s*$")
    local rev=revision();local mode=self:FirstAidAccess().."/"..tostring(self:FirstAidProfitable());local cache=self.firstAidCache
    if cache and cache.revision==rev and cache.query==query and cache.mode==mode and time()<(cache.refreshAt or math.huge)
        and (cache.summary.loading==0 or cache.itemRevision==(A.itemDataRevision or 0))then
        self.firstAidJob=nil;return cache.rows,cache.summary,false
    end
    local job=self.firstAidJob
    if not job or job.revision~=rev or job.query~=query or job.mode~=mode then
        job={revision=rev,query=query,mode=mode,learned=self:FirstAidAccess()=="This character",profitable=self:FirstAidProfitable(),state=self:State(),scope=M.scope,professions=A.OwnCraftingProfessions(),
            source=(self:DERecipeSource() or {})["First Aid"] or {},phase="owned",known={},seen={},rows={},index=1,
            itemRevision=A.itemDataRevision or 0,materialSeen={},summary={refreshMaterials={},recipes=0,profitable=0,missing=0,loading=0}}
        self.firstAidJob=job
    end
    local reuse=cache and cache.scope==M.scope and cache.query==query and cache.mode==mode
    return reuse and cache.rows or {},reuse and cache.summary or job.summary,true
end
local function add(job,recipe,raw,known)
    if not recipe or not recipe.itemID or not recipe.key or recipe.service then return end
    if job.learned and not known then return end
    if job.query~="" and not (recipe.name or ""):lower():find(job.query,1,true)
        and tostring(recipe.itemID)~=job.query and tostring(recipe.id)~=job.query then return end
    local row=A.WithPriceExpiry(job,P.FirstAidQuote,P,recipe,raw,known);if not row then return end
    P:AddRefreshMaterials(job,recipe.reagents)
    local s=job.summary;s.recipes=s.recipes+1
    if row.loading or row.loadingPrices then s.loading=s.loading+1 end
    if row.profit==nil then s.missing=s.missing+1 elseif row.profit>0 then s.profitable=s.profitable+1 end
    if not job.profitable or row.profit and row.profit>0 then job.rows[#job.rows+1]=row end
end
function A.FirstAidWork(budget)
    local job=P.firstAidJob;if not job or not A.FirstAidVisible()then return end
    if job.state~=A.FeatureState() or job.revision~=revision()then P.firstAidJob=nil;return end
    if A.CurrentPricesPending() then return end
    local slice=A.WorkBudget(4,1)
    while slice() and budget()do
        A.backgroundWorked=true
        if job.phase=="owned"then
            local key,r=next(job.state.recipes,job.cursor);job.cursor=key
            if not key then job.phase="catalogue"
            elseif (r.profession=="First Aid" or r.professionID==129) and A.ActiveCraftRecipe(r,job.professions)then
                local id=tonumber(r.spellID) or tonumber(r.id) or tonumber(tostring(r.id):match("enchant:(%d+)"))
                if id then job.known[id]=r end
            end
        elseif job.phase=="catalogue"then
            local packed=job.source[job.index];job.index=job.index+1
            if not packed then job.phase,job.cursor="extras",nil
            else
                local raw=P:DecodeDERecipe(packed)
                if raw and not job.seen[raw.s]then
                    job.seen[raw.s]=true;local own=job.known[raw.s]
                    add(job,own or P:CatalogueRecipe(raw,"First Aid"),raw,own~=nil)
                end
            end
        else
            local id,r=next(job.known,job.cursor);job.cursor=id
            if id then if not job.seen[id]then add(job,r,nil,true)end
            else
                table.sort(job.rows,function(a,b)
                    if (a.profit~=nil)~=(b.profit~=nil)then return a.profit~=nil end
                    if a.profit~=b.profit then return (a.profit or -math.huge)>(b.profit or -math.huge)end
                    return tostring(a.recipe.id)<tostring(b.recipe.id)
                end)
                job.materialSeen=nil
                P.firstAidCache=job;P.firstAidJob=nil;return
            end
        end
    end
end
function P:FirstAidDetail(row)
    if not row then return "Craft First Aid items, then sell them to a vendor.\n\nUses saved material prices and vendor sell values from this client. Sorted by profit per craft; losses and unknown prices stay visible in All recipes.\n\nSelect a bandage to see its cloth buy limit and profit using 20 cloth. No AH fee applies to a vendor sale."end
    local plan=A.craftMaterialOrder
    if plan and plan.firstAid and A.CraftReviewReady(plan) and A.FirstAidOrderCurrent(plan) then
        return A.WarningText(A.CraftPriceReviewText(plan)).."\n\n"..A.ItemLabel(plan.entries[1])
            .."\nThe reviewed cloth price leaves a vendor profit."
    end
    local lines={A.ProfitText("Profit / craft: "..(row.profit~=nil and A.Money(row.profit) or "Unknown"),row.profit),
        "Materials: "..A.MoneyText(row.cost,"cost"),"Vendor payout: "..A.MoneyText(row.vendorProceeds,"value"),
        "Output: "..row.quantity.." x "..A.ItemLabel(row),
        A.ValueText(row.known and "Known on this character" or "Recipe not imported as learned",row.known and "positive" or "warning",true),
        "First Aid skill required: "..(row.requiredSkill or "Unknown"),""}
    for _,mat in ipairs(row.materials)do lines[#lines+1]=mat.quantity.." x "..A.ItemLabel(mat,mat.name or A.ResolveName(mat.key))..": "..A.MoneyText(mat.cost,"cost")end
    if row.maxBuy then
        lines[#lines+1]="";lines[#lines+1]="Buy limit / material: "..A.MoneyText(row.maxBuy,"cost")
        lines[#lines+1]="At or below this price leaves a positive craft margin."
        if row.maxBuy==0 then lines[#lines]="No positive-price material purchase leaves a profit."end
        if row.stackCrafts>0 then
            lines[#lines+1]="Using "..row.stackCrafts*row.materials[1].quantity.." of 20 materials: "..row.stackCrafts.." crafts"
            lines[#lines+1]=A.ProfitText("Batch profit: "..(row.stackProfit~=nil and A.Money(row.stackProfit) or "Unknown"),row.stackProfit)
        end
    end
    lines[#lines+1]="";lines[#lines+1]=row.status..(row.priceAt and (" | "..A.PriceAge(row.priceAt)) or "")
    if row.starting then lines[#lines+1]=A.WarningText("Starting asks may be bids; verify live buyouts before buying.")end
    lines[#lines+1]="No AH fee or price buffer. Owned materials retain their market cost."
    lines[#lines+1]="Check recipe access and live quantities. Crafting time is not priced."
    return table.concat(lines,"\n")
end
function P:FirstAidChoices(v,access)
    local choices=access and {{text="All recipes",value="All recipes"},{text="This character",value="This character"}}
        or {{text="All margins",value=false},{text="Profitable",value=true}}
    local selected;if access then selected=self:FirstAidAccess()else selected=self:FirstAidProfitable()end
    A.ChoiceMenu(v,access and v.firstAid.access or v.modeButton,choices,selected,function(value)
        A.SaveViewChoice(access and "firstAidAccess" or "firstAidProfitOnly",value)
        v.selected,v.offset=nil,0;A.RefreshProfessions()
    end,"ForeverProfessionToolsMenu",function()return v.page=="First Aid" and not M:Busy() and not A.Scanner:Busy()end)
end
function P:CheckFirstAidPrices(row)
    if not row or not M:Ready()then return end
    local keys={}
    for _,mat in ipairs(row.materials)do
        local key,ambiguous,index=A.SavedMarketKey(mat.key)
        if ambiguous or index and not index.ready then self.status="Saved material variants are unclear or still preparing.";A.RefreshProfessions();return end
        keys[#keys+1]=key
    end
    if #keys==0 then return end
    self.status="Checking only this recipe's materials..."
    M:StartSequence({entries=keys,failures=0},function(key,run)
        M:Search(key,function(result)if M.sequence~=run then return end;if not result then run.failures=run.failures+1 end;M:AdvanceSequence(run)end,true)
    end,function(run)
        P:Changed();P.status="Material prices checked; "..run.failures.." unavailable queries. Review live buyouts and quantities."
        A.RefreshProfessions()
    end);A.RefreshProfessions()
end
function P:OpenFirstAidMaterial(row)
    if not row or #row.materials~=1 or not M:Ready()then return end
    local mat=row.materials[1]
    A.VisitShopping();A.suite.buyQty:SetText(tostring(mat.quantity));A.suite.maximum:SetText("0")
    M:OpenListings({key=mat.key,name=mat.name or A.ResolveName(mat.key)})
end

function P:FirstAidBuyLimit(row)
    if not row or not row.recipe or #row.materials~=1 then return nil,"Capped buying supports single-material recipes such as bandages." end
    local crafts,yield=A.CraftsForItems(row.recipe,1)
    if not crafts then return nil,yield end
    local units=row.materials[1].quantity
    local item=A.ReadItem(row.recipe.link,row.recipe.itemID)
    if not item or not P.Whole(item.vendor,1,1e12) or not P.Whole(units,1,100000)then return nil,"Vendor value or ingredient quantity is unavailable." end
    local cap=math.ceil(item.vendor*yield/units)-1
    if cap<1 then return nil,"No positive-price material purchase leaves a vendor profit." end
    return cap
end
function P:FirstAidDraft(v)
    local row=v and v.selected
    local limit,why=self:FirstAidBuyLimit(row);if not limit then return nil,why end
    local target=tonumber(v.fields[1]:GetText());local crafts,reason=A.CraftsForItems(row.recipe,target)
    if not crafts then return nil,reason end
    local cap=self:ParseMoney(v.fields[2]:GetText())
    if not P.Whole(cap,1,1e12)then return nil,"Enter a positive maximum material price, for example 1s 99c. Zero is not unlimited." end
    if cap>limit then return nil,"Keep the material limit at or below "..A.Money(limit).." to leave a vendor profit." end
    return row.recipe,target,cap
end
function A.FirstAidOrderCurrent(plan)
    if not plan or not plan.firstAid or not A.FirstAidVisible()then return false end
    local recipe,target,cap=P:FirstAidDraft(A.professionPanel)
    return recipe~=nil and cap==plan.unitMaximum and A.CraftMaterialMatches(plan,recipe,target)
end
function P:CheckFirstAidMaterials(v)
    local recipe,target,cap=self:FirstAidDraft(v)
    if not recipe then M:Status(target);self.status=target;A.RefreshProfessions();return false end
    self.status=nil
    local plan=A.craftMaterialOrder
    local review=plan and plan.priceReview and A.FirstAidOrderCurrent(plan)
    return A.CheckCraftMaterials(recipe,target,{firstAid=true,maximum=cap,marketPrices=review})
end
function P:FirstAidBuyStatus(v)
    local plan=A.craftMaterialOrder
    if plan and plan.firstAid and A.FirstAidOrderCurrent(plan) then
        return (plan.checking or M:Busy()) and M.status or plan.status or M.status
    end
    local recipe,why=self:FirstAidDraft(v)
    return not v.selected and "Select a bandage, enter how many to make and a maximum cloth price, then Check prices."
        or not recipe and why or "Default limit: saved cloth price + 20c, capped below vendor break-even. Check prices quotes only stock within the limit. Review remainder shows current prices for Buy now."
end
