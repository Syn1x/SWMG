local _,A=...
local P,M=A.Profession,A.Market

function P:FavorKnown(entry,professions)
    local id=entry.spellID
    if entry.currentRecipe or id and (P.Call(IsPlayerSpell,id) or P.Call(IsSpellKnown,id)) then return true end
    local r=id and self:State().recipeBook[tostring(id)]
    return r and r.ownerVerified and A.ActiveCraftRecipe(r,professions) or false
end
function P:FavorQuote(entry,meta)
    local recipe=entry.recipe
    local row=A.CraftQuote(recipe,1,recipe.service)
    if not row then return end
    row.craftAccess,row.favorMeta=entry,meta
    row.learnItemID=meta[1];row.learnName=entry.catalogue and entry.catalogue.rn or "Recipe: "..(recipe.name or meta[1])
    row.favorCost,row.favorSkill,row.favorProfession=meta[2],meta[3],meta[4]
    row.favorRank=self:RecipeSkillRanks().names[meta[4]] or 0
    row.favorReady=row.favorRank>=row.favorSkill
    if recipe.service then
        row.profit,row.proceeds,row.roi=nil,nil,nil
        row.status="Enchanting service; no AH sale price"
    elseif row.profit and not A.QualityCraft(row) then
        row.profit,row.roi=nil,nil;row.status="Saved prices excluded by data-quality settings"
    end
    return row
end
function P:AddFavorRecipe(job,entry)
    local meta=A.FavorRecipes[entry.spellID]
    if not meta or entry.alias then return end
    job.names[meta[4]]=true
    local r,s=entry.recipe,job.summary
    if job.profession and job.profession~=meta[4] then return end
    local query=job.query
    if query~="" and not (r.name or ""):lower():find(query,1,true)
        and not meta[4]:lower():find(query,1,true) and tostring(meta[1])~=query
        and tostring(entry.spellID)~=query and tostring(r.itemID)~=query then return end
    s.recipes=s.recipes+1
    if self:FavorKnown(entry,job.catalogue.professions) then s.learned=s.learned+1;return end
    local row=self:FavorQuote(entry,meta)
    if not row then return end
    if row.profit then
        s.priced=s.priced+1
        if row.profit>0 then s.profitable=s.profitable+1 end
    else s.unpriced=s.unpriced+1 end
    if row.loading or row.loadingPrices then s.loading=s.loading+1 end
    job.rows[#job.rows+1]=row
end
function P:FavorVendorText(meta)
    local vendors=A.FavorVendors[meta[4]] or {}
    local faction=P.Call(UnitFactionGroup,"player")
    local function text(v,side)
        return (side and side..": " or "")..v[2].."\n"..v[4]..", "..v[3]
    end
    if vendors[faction] then return text(vendors[faction]) end
    local parts={}
    for _,side in ipairs({"Alliance","Horde"})do if vendors[side]then parts[#parts+1]=text(vendors[side],side)end end
    return #parts>0 and table.concat(parts,"\n") or "Vendor location not recorded"
end
local function label(parent,text,x,y,w,h)
    local f=parent:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    f:SetPoint("TOPLEFT",x,y);f:SetSize(w,h);f:SetJustifyH("LEFT");f:SetJustifyV("TOP");f:SetText(text)
    return A.Style(f,"Font")
end
function A.RefreshFavorControls(f,busy)
    if not f.favorControls then
        local v=CreateFrame("Frame",nil,f.panels.Crafting);f.favorControls=v
        v:SetSize(1080,25);v:SetPoint("BOTTOMLEFT",f.panels.Crafting,"BOTTOMLEFT",0,56)
        v.note=label(v,"Includes losses, missing prices and recipes above your skill.",20,0,1000,25)
    end
    f.favorControls:Show()
    local profession=A.FeatureState().filters.craftFavorProfession
    f.craftMode:SetText("Merchant's Favor");f.craftProfession:SetText(profession or "All professions");f.craftOptions:SetText("Options")
    local summary=f.craftStats
    local text=f.craftPreparing and "Reading Favor recipes locally..." or ((summary and summary.shown or 0).." unlearned Favor recipes"
        .." | "..(summary and summary.learned or 0).." already learned")
    f.craftSummary:SetText((M.status or text).."\nOpen each profession to update your learned book. Uses saved prices; no market scan required.")
end
function A.RefreshFavorPane(row,pane)
    if not pane.learnDetails then pane.learnDetails=label(pane,"",0,-86,395,242)end
    pane.learnDetails:Show();pane.plot:Hide();pane.plot.low:Hide();pane.plot.high:Hide();pane.stats:Hide();pane.context:Hide()
    if pane.insights then pane.insights:Hide()end
    if pane.marketToggle then pane.marketToggle:Hide()end
    pane.history:SetShown(row~=nil and not row.recipe.service);pane.history:SetEnabled(row~=nil and not M.pending)
    if not row then
        pane.title:SetText("Merchant's Favor recipes")
        pane.summary:SetText("Select an unlearned recipe for its Favor price, vendor and requirements.")
        pane.learnDetails:SetText("All seven crafting professions.\n\nLosses and recipes above your skill stay visible.\n\nA missing price is unknown, not a loss. Bound crafts and enchanting services cannot use an AH sale estimate.\n\nVendor catalogue: "..A.FavorDataVersion)
        return true
    end
    local meta=row.favorMeta
    pane.title:SetText(A.ItemLabel(row))
    local outcome=row.profit and A.ProfitText((row.profit<0 and "Loss / craft: " or "Profit / craft: ")..A.Money(math.abs(row.profit)),row.profit)
        or A.WarningText(row.bound and "Not auctionable (binds on pickup)" or row.recipe.service and "Service: no AH sale estimate" or "Profit unknown: prices / item data missing")
    pane.summary:SetText(outcome.."\nMaterials: "..A.MoneyText(row.cost,"cost").." | Net sale: "..A.MoneyText(row.proceeds)
        .."\n"..A.ValueText(row.favorCost.." Merchant's Favor","cost",true))
    local parts={A.ValueText(P:FavorVendorText(meta),"value",true),"",
        "Requires "..row.favorProfession.." "..row.favorSkill.." | "..A.ValueText("Yours: "..row.favorRank,row.favorReady and "positive" or "warning",true),
        "Reputation: "..meta[5],
        "Learn from: "..row.learnName}
    local item=A.ReadItem(nil,row.learnItemID)
    if item and item.requiredLevel and item.requiredLevel>1 then parts[#parts+1]="Recipe use level: "..item.requiredLevel end
    if meta[6] then parts[#parts+1]=A.WarningText(meta[6])end
    parts[#parts+1]="Hover the recipe for client requirements."
    parts[#parts+1]=(row.priceAt and A.PriceAge(row.priceAt).." | " or "")..(row.status or "Saved price estimate")
    parts[#parts+1]="Favor is an unlock cost, not gold deducted per craft."
    pane.learnDetails:SetText(table.concat(parts,"\n"));return true
end
