local _, A = ...
local P,M=A.Profession,A.Market

function A.RecipeDiscovery()return A.FeatureState().filters.craftDiscover==true end
function A.FavorRecipeView()return A.FeatureState().filters.craftFavor==true end
function P:DiscoverySkill(profession)
    profession=profession or A.FeatureState().filters.craftProfession
    local saved=A.FeatureState().filters.craftLearnSkills
    local rank=type(saved)=="table" and saved[profession or ""]
    if not P.Whole(rank,1,1000) then rank=self:RecipeSkillRanks().names[profession or ""] end
    return P.Whole(rank,1,1000) and rank or 0
end
function P:SetDiscoverySkill(rank)
    if M.pending or M:Busy() or A.Scanner:Busy() then return false,"Finish the current task first." end
    local filters=A.FeatureState().filters
    if not filters.craftProfession then return false,"Choose a profession first." end
    if not P.Whole(rank,1,1000) then return false,"Enter your profession skill from 1 to 1000." end
    if type(filters.craftLearnSkills)~="table" then filters.craftLearnSkills={} end
    filters.craftLearnSkills[filters.craftProfession]=rank
    M.status=nil;A.craftCatalogueJob=nil
    if A.suite then A.suite.selected,A.suite.offset=nil,0 end
    return true
end
function A.SetCraftResultMode(value)
    if M.pending or M:Busy() or A.Scanner:Busy() then return end
    local filters=A.FeatureState().filters
    filters.craftDiscover=(value=="learn" or value=="favor") or nil
    filters.craftFavor=value=="favor" or nil
    if value~="learn" and value~="favor" then filters.craftProfitOnly=value==true
    elseif value=="favor" then -- Keep the ordinary crafting profession and margin filters intact.
    elseif not filters.craftProfession then
        local names={};local ranks=P:RecipeSkillRanks()
        for name in pairs(P:DERecipeSource() or {})do if ranks.names[name] then names[#names+1]=name end end
        table.sort(names);filters.craftProfession=names[1]
    end
    local f=A.suite
    if f then f.selected,f.offset,f.craftRangeOpen=nil,0,false;if f.craftAdvanced then f.craftAdvanced:Hide()end end
    M.status=nil;A.RefreshSuite()
end
function P:SetDiscoveryAllSkills(allSkills)
    if M.pending or M:Busy() or A.Scanner:Busy() then return false end
    A.FeatureState().filters.craftLearnAllSkills=allSkills==true or nil
    M.status=nil;A.craftCatalogueJob=nil
    if A.suite then A.suite.selected,A.suite.offset=nil,0;A.RefreshSuite() end
    return true
end
function P:DiscoveryMatches(entry,profession,skill,allSkills)
    if not profession or skill==0 and not allSkills then return false,"setup" end
    if entry.currentRecipe or entry.spellID and (P.Call(IsPlayerSpell,entry.spellID) or P.Call(IsSpellKnown,entry.spellID)) then return false,"known" end
    local source=entry.catalogue
    if not source or not P.Whole(source.ri,1,10000000) then return false,"source" end
    local required=self:CraftDESkill(entry)
    if required==nil then return false,"learnSkillUnknown" end
    if required>skill and not allSkills then return false,"learnSkill" end
    local faction=P.Call(UnitFactionGroup,"player")
    if source.side and (source.side=="A" and faction~="Alliance" or source.side=="H" and faction~="Horde") then return false,"faction" end
    return true
end
function P:DiscoveryQuote(row)
    local source=row.craftAccess.catalogue
    local quote=A.MarketEstimate(A.BasicKey(source.ri))
    row.learnItemID,row.learnName=source.ri,source.rn or ("Recipe item "..source.ri)
    row.learnCost,row.learnAt,row.learnStarting=quote.price,quote.at,quote.starting==true
    if quote.ambiguous or quote.pending then row.learnCost=nil end
    row.learnPayback=row.learnCost and not row.learnStarting and row.profit and row.profit>0 and math.ceil(row.learnCost/row.profit) or nil
    row.learnRequiredSkill=self:CraftDESkill(row.craftAccess)
    row.learnAboveSkill=row.learnRequiredSkill and row.learnRequiredSkill>self:DiscoverySkill(row.recipe.profession) or nil
end
function P:DiscoveryEmpty(summary,preparing)
    if A.FavorRecipeView() then return preparing and "Reading unlearned Favor recipes and saved prices..."
        or "No unlearned Favor recipes match this view.\nChoose All professions or clear the search to show more." end
    if not A.FeatureState().filters.craftProfession then return "Choose a profession, then enter your skill below.\nLearn recipes uses your saved market prices." end
    if self:DiscoverySkill()==0 and not A.FeatureState().filters.craftLearnAllSkills then return "Enter your profession skill below, choose Use my skill, or choose All skills." end
    if preparing then return "Finding unlearned recipes..." end
    local reasons=summary and summary.reasons or {};local parts={}
    for _,spec in ipairs({{"known","already learned"},{"learnSkill","above your skill"},{"learnSkillUnknown","unknown skill requirement"},
        {"source","no recipe-item source"},{"faction","other faction"},{"prices","missing prices"},{"priceData","incomplete price data"},{"profit","not profitable"}})do
        if (reasons[spec[1]] or 0)>0 then parts[#parts+1]=reasons[spec[1]].." "..spec[2] end
    end
    return "No unlearned recipes match this view.\n"..table.concat(parts," | ")
        ..(A.FeatureState().filters.craftLearnProfitOnly and "\nChoose Show all margins in Options to include losses and unknown profits." or "")
        .."\nChoose All skills to include upcoming recipes."
end
function P:DiscoveryBookText()
    local profession=A.FeatureState().filters.craftProfession
    local info=self:State().professionInfo[profession or ""]
    return info and info.at and ("Learned book imported "..A.PriceAge(info.at).."; import again after learning recipes.")
        or "Import your own profession to verify which recipes are unlearned before buying."
end
function P:OpenLearningRecipe(row)
    if not row or not row.learnItemID or not M:Ready() then return end
    local item=A.ReadItem(nil,row.learnItemID)
    if item and (item.bindType==1 or item.bindType==4) then M:Status("This recipe binds on pickup; check its acquisition source.");return end
    local base=A.BasicKey(row.learnItemID)
    local key,ambiguous,cache,pending=A.SavedMarketKey(base)
    -- An unchanged basic key can also mean the recipe has never been scanned.
    local known=not ambiguous and not pending and (A.Key(key)~=A.Key(base) or cache and cache.byKey[A.Key(key)])
    if not A.VisitShopping() then return end
    A.suite.selected,A.suite.offset=nil,0;A.suite.buyQty:SetText("1");A.suite.maximum:SetText("0")
    M:OpenListings({key=known and key or base,name=row.learnName,findItemKey=not known})
end
local function label(parent,text,x,y,w,h)
    local f=parent:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    f:SetPoint("TOPLEFT",x,y);f:SetSize(w,h or 22);f:SetJustifyH("LEFT");f:SetJustifyV("TOP");f:SetText(text)
    return A.Style(f,"Font")
end
local function button(parent,text,x,y,w,click)
    local f=A.CreateActionButton(parent);f:SetPoint("TOPLEFT",x,y);f:SetSize(w,25)
    f:SetText(text);f:SetScript("OnClick",click);return f
end
function A.RefreshLearningControls(f,busy)
    local active=A.RecipeDiscovery()
    if f.favorControls then f.favorControls:SetShown(active and A.FavorRecipeView()) end
    if active and A.FavorRecipeView() then
        if f.learnControls then f.learnControls:Hide() end
        A.RefreshFavorControls(f,busy);return
    end
    if not active then if f.learnControls then f.learnControls:Hide()end;return end
    if not f.learnControls then
        local v=CreateFrame("Frame",nil,f.panels.Crafting);f.learnControls=v
        -- Keep the entire skill row above the summary as the list grows.
        v:SetSize(1080,48);v:SetPoint("BOTTOMLEFT",f.panels.Crafting,"BOTTOMLEFT",0,69)
        label(v,"Profession skill",20,0,160)
        v.skill=A.CreateTextField(v);v.skill:SetPoint("TOPLEFT",26,-22);v.skill:SetSize(130,25)
        v.skill:SetAutoFocus(false);v.skill:SetMaxLetters(4)
        v.apply=button(v,"Apply skill",175,-22,125,function()
            local ok,why=P:SetDiscoverySkill(tonumber(v.skill:GetText()));if not ok then M:Status(why)else A.RefreshSuite()end
        end)
        v.skill:SetScript("OnEnterPressed",function(self)self:ClearFocus();v.apply:GetScript("OnClick")()end)
        v.skill:SetScript("OnEscapePressed",function(self)self:ClearFocus()end)
        v.mine=button(v,"Use my skill",315,-22,155,function()
            local profession=A.FeatureState().filters.craftProfession
            local rank=P:RecipeSkillRanks(true).names[profession or ""]
            local ok,why=P:SetDiscoverySkill(rank)
            if not ok then M:Status(rank and why or "Open your profession or Skills panel, or enter your skill manually.")else A.RefreshSuite()end
        end)
        v.range=button(v,"Within skill",490,-22,315,function()
            A.ChoiceMenu(f,v.range,{{text="Within skill",value=false},{text="All skills",value=true}},
                A.FeatureState().filters.craftLearnAllSkills==true,function(value)P:SetDiscoveryAllSkills(value)end,"ForeverRecipeSkillMenu")
        end);A.MarkDropdown(v.range)
        A.HelpTip(v.range,"Recipe skill range","Within skill shows recipes at or below the entered profession skill. All skills also shows upcoming recipes, with their requirements in item details.")
        v.shop=button(v,"Check recipe on AH",825,-22,220,function()P:OpenLearningRecipe(f.selected)end)
        A.HelpTip(v.shop,"Recipe listings","Checks this recipe item only. Select an available listing in Shopping and review its price before buying. No purchase is sent by this button.")
    end
    local v=f.learnControls;v:Show()
    local state=A.FeatureState();local profession=state.filters.craftProfession;local skill=P:DiscoverySkill(profession)
    local signature=tostring(state).."/"..tostring(profession).."/"..skill
    if v.signature~=signature then v.signature=signature;v.skill:SetText(skill>0 and tostring(skill) or "")end
    v.skill:SetEnabled(not busy);v.apply:SetEnabled(not busy and profession~=nil);v.mine:SetEnabled(not busy and profession~=nil)
    v.range:SetText(state.filters.craftLearnAllSkills and "All skills" or "Within skill");v.range:SetEnabled(not busy)
    local row=f.selected;local item=row and row.learnItemID and A.ReadItem(nil,row.learnItemID)
    v.shop:SetEnabled(not busy and A.ahOpen and row~=nil and not (item and (item.bindType==1 or item.bindType==4)))
    f.craftMode:SetText("Learn recipes");f.craftProfession:SetText(profession or "Choose profession");f.craftOptions:SetText("Options")
    local summary=f.craftStats;local text=f.craftPreparing and "Finding unlearned recipes..." or ((summary and summary.shown or 0)
        ..(state.filters.craftLearnProfitOnly and " profitable unlearned recipes" or " unlearned recipes"))
    local hidden=summary and summary.reasons and summary.reasons.learnSkill or 0
    if not f.craftPreparing and hidden>0 then text=text.." | "..hidden.." above skill (choose All skills)" end
    f.craftSummary:SetText((M.status or text)..(profession and (" | "..profession.." skill "..skill) or "").."\n"..P:DiscoveryBookText())
end
function A.RefreshLearningPane(row,pane)
    local active=A.suite.tab=="Crafting" and A.RecipeDiscovery()
    if pane.learnDetails then pane.learnDetails:SetShown(active)end
    if not active then return false end
    if A.FavorRecipeView() then return A.RefreshFavorPane(row,pane) end
    if not pane.learnDetails then pane.learnDetails=label(pane,"",0,-86,395,242) end
    pane.learnDetails:Show();pane.plot:Hide();pane.plot.low:Hide();pane.plot.high:Hide();pane.stats:Hide();pane.context:Hide()
    if pane.insights then pane.insights:Hide()end
    if pane.marketToggle then pane.marketToggle:Hide()end
    pane.history:SetShown(row~=nil);pane.history:SetEnabled(row~=nil and not M.pending)
    if not row then
        pane.title:SetText("Recipes to learn");pane.summary:SetText("Choose a profession and skill. Select a recipe to compare its purchase cost with crafting profit.")
        pane.learnDetails:SetText("Choose All skills to include upcoming recipes. Options lets you show only profitable crafts.\n\n"..P:DiscoveryBookText());return true
    end
    pane.title:SetText(A.ItemLabel(row))
    pane.summary:SetText("Est. profit / craft: "..A.MoneyText(row.profit,"profit","Unknown")
        .." | Materials: "..A.MoneyText(row.cost,"cost").."\n"..A.CraftSaleText(row)
        .."\n"..(row.learnAboveSkill and A.WarningText("Requires skill "..row.learnRequiredSkill.." (yours: "..P:DiscoverySkill(row.recipe.profession)..")")
            or "Craft skill: "..P:CraftDESkill(row.craftAccess)).." | "..A.PriceAge(row.priceAt))
    local item=A.ReadItem(nil,row.learnItemID)
    local parts={"Learn from: "..A.ItemLabel({itemID=row.learnItemID,name=row.learnName}),
        (row.learnStarting and "Recipe starting ask: " or "Recipe saved price: ")..A.MoneyText(row.learnCost,"cost","Unknown")
            ..(row.learnAt and (" | "..A.PriceAge(row.learnAt)) or ""),
        row.learnPayback and ("Recover recipe cost: ~"..row.learnPayback.." profitable crafts")
            or row.profit==nil and "Payback unknown until crafting profit can be estimated."
            or row.profit<=0 and "At these prices, crafting will not recover the recipe cost."
            or row.learnStarting and "Check the live buyout to estimate recipe payback." or "Recipe payback needs a saved buyout price.",
        "",P:DiscoveryBookText()}
    if next(row.craftAccess.alts) then parts[#parts+1]=P:DECrafterText(row)end
    if row.recipe.source then parts[#parts+1]="Source: "..row.recipe.source end
    if item and (item.bindType==1 or item.bindType==4) then parts[#parts+1]=A.WarningText("Recipe binds on pickup; obtain it from its source.")
    else parts[#parts+1]="Check recipe on AH to see current availability."end
    parts[#parts+1]="Check tools, cooldowns, reputation and specialization."
    parts[#parts+1]="Profit assumes crafted items sell; deposits are excluded."
    pane.learnDetails:SetText(table.concat(parts,"\n"));return true
end
