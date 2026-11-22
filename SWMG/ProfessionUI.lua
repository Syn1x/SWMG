local _, A = ...
local P = A.Profession
local pages = {"Crafting", "Writs"}
local primaryActions = {
    ["First Aid"]={[1]=true,[2]=true,[3]=true},
    Writs={},Crates={},
    ["Craft -> DE"]={[1]=true,[3]=true,[4]=true}, Recipes={[1]=true,[5]=true},
    Queue={[1]=true,[2]=true,[4]=true}, Materials={[1]=true,[3]=true}, Restock={[1]=true,[2]=true},
    Cooldowns={[1]=true}, Leveling={[1]=true,[2]=true}, Sales={[2]=true,[3]=true},
    Groups={[1]=true}, Transfers={[1]=true,[2]=true}, Services={[2]=true}, Gathering={[1]=true,[2]=true,[3]=true},
}
-- Routes already available through tabs or contextual actions.
local duplicateActions = {["Craft -> DE"]={[5]=true},Recipes={[4]=true},Queue={[5]=true},Restock={[4]=true}}
local function money(v) return v ~= nil and A.Money(v) or "Unknown" end
local function label(parent, text, x, y, w, h)
    local f = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f:SetPoint("TOPLEFT", x, y); f:SetSize(w, h or 22); f:SetJustifyH("LEFT"); f:SetJustifyV("TOP"); f:SetText(text)
    return A.Style(f, "Font")
end
local function button(parent, text, x, y, w, fn)
    local f = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    f:SetPoint("TOPLEFT", x, y); f:SetSize(w, 26); f:SetText(text); f:SetScript("OnClick", fn)
    return A.Style(f, "Button")
end
-- Shared navigation for crafting, enchanting and the profession tools.
-- Disenchant retains its internal route so scans, quotes and saved filters keep working.
function A.BuildProfessionNavigation(v, selectPage)
    v.tabs, v.enchantingTabs = {}, {}
    for i, name in ipairs(pages) do
        local page = name
        v.tabs[name] = button(v, name=="Writs" and "Merchant's Favor" or name,
            20+(i-1)*125, -76, name=="Writs" and 170 or 115, function() selectPage(page) end)
        v.tabs[name]:Show()
    end
    v.enchantingTitle = A.TextRole(label(v, "Enchanting", 475, -79, 105, 22), "muted")
    v.enchantingTitle:SetJustifyH("RIGHT");v.enchantingTitle:Hide()
    for i, name in ipairs({"Disenchant", "Craft -> DE"}) do
        local page = name
        v.enchantingTabs[name] = button(v, name, 590+(i-1)*135, -76, 125, function()
            if v.enchantingTabs[page]:IsShown() then selectPage(page) end
        end)
        v.enchantingTabs[name]:Hide()
    end
end
function A.RefreshProfessionNavigation(v, page)
    local enchanting=page=="Disenchant" or page=="Craft -> DE"
    if page=="Crafting" then
        local filters=A.FeatureState().filters
        local profession=filters.craftProfession
        if A.FavorRecipeView() then profession=filters.craftFavorProfession end
        enchanting=profession=="Enchanting"
    end
    v.enchantingTitle:SetShown(enchanting)
    local parent=page=="Crates" and "Writs" or (page=="First Aid" or page=="Recipes") and "Crafting" or page
    for name,b in pairs(v.tabs) do
        local active=name==parent
        b:SetEnabled(not active and not A.Market.pending)
        b:GetFontString():SetTextColor(active and .53 or .9,active and .8 or .9,active and .7 or .9)
    end
    for name,b in pairs(v.enchantingTabs) do
        local active=name==page
        b:SetShown(enchanting);b:SetEnabled(enchanting and not active and not A.Market.pending)
        b:GetFontString():SetTextColor(active and .53 or .9,active and .8 or .9,active and .7 or .9)
    end
end
local function input(parent, text, x, y, w)
    local f = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    f:SetPoint("TOPLEFT", x, y); f:SetSize(w, 24); f:SetAutoFocus(false); f:SetMaxLetters(180); f:SetText(text or "")
    f:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    f:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return A.Style(f, "EditBox")
end
function P:ParseMoney(text)
    text = (text or ""):lower():gsub("%s", "")
    if text == "0" then return 0 end
    local sum, consumed, units = 0, "", {g = 10000, s = 100, c = 1}
    for n, unit in text:gmatch("(%d+)([gsc])") do sum = sum + tonumber(n) * units[unit]; consumed = consumed .. n .. unit end
    if consumed == text and consumed ~= "" and P.Whole(sum, 0, 1e12) then return sum end
end
local function numeric(v, i) return tonumber(v.fields[i]:GetText()) end
local function coins(v, i) return P:ParseMoney(v.fields[i]:GetText()) end
local function cointext(n) return tostring(n or 0) .. "c" end
local function place(f,x,y,w,h)
    f:ClearAllPoints();f:SetPoint("TOPLEFT",x,y);if w then f:SetWidth(w)end;if h then f:SetHeight(h)end
end
local function buildFirstAid(v)
    local u=CreateFrame("Frame",nil,v);v.firstAid=u;u:SetAllPoints(v);u.rows={};u:Hide()
    u.positions={{835,-243,210},{655,-475,185},{850,-475,195}}
    u.columns={{v.nameHeading,"Recipe / crafter",20,213},{v.amountHeading,"Yield",238,40},{v.statusHeading,"Mat. cost",290,100},
        {v.profitHeading,"Est. profit",406,112},{v.batchHeading,"Return",534,96}}
    u.refresh=button(u,"Refresh list",20,-127,135,A.RefreshCurrentList)
    u.access=button(u,"All recipes",365,-127,145,function()P:FirstAidChoices(v,true)end);A.MarkDropdown(u.access)
    u.profession=button(u,"First Aid",680,-127,195,function()
        local summary=A.suite and A.suite.craftStats
        local choices=P:RecipeProfessionChoices("First Aid",summary and summary.professions,true)
        A.ChoiceMenu(v,u.profession,choices,"First Aid",function(name)
            if name=="First Aid"then return end
            A.FeatureState().filters.craftProfession=name;A.OpenCraftingProfits()
        end,"ForeverProfessionToolsMenu",function()return not A.Market:Busy() and not A.Scanner:Busy()end)
    end);A.MarkDropdown(u.profession)
    u.options=button(u,"Options",885,-127,160,function()
        local busy=A.Market:Busy() or A.Market.pending or A.Scanner:Busy()
        A.ToggleActionMenu(v,u.options,{
            {text=A.ActionText.importProfession,disabled=busy or P.importJob~=nil,action=function()A.ImportRecipes();P.status=A.craftingStatus;A.RefreshProfessions()end},
            {text=A.ActionText.checkPrices,disabled=busy or not A.ahOpen or not v.selected,action=function()P:CheckFirstAidPrices(v.selected)end},
            {text="View material listings",disabled=busy or not A.ahOpen or not v.selected or #v.selected.materials~=1,action=function()P:OpenFirstAidMaterial(v.selected)end},
        },"ForeverFirstAidOptions")
    end);u.options.faMenuAlignRight=true
    u.summary=label(u,"Select a recipe to compare vendor profit and plan its materials.",655,-194,395,44)
    u.materials=CreateFrame("Frame",nil,u);u.materials:SetPoint("TOPLEFT",655,-276);u.materials:SetSize(395,132)
    for _,c in ipairs({{"Material",0,143},{"Have",148,36},{"Buy",192,29},{"Cost",318,72}})do
        label(u.materials,c[1],c[2],0,c[3]):SetJustifyH(c[1]=="Material" and "LEFT" or "RIGHT")
    end
    for i=1,6 do
        local b=CreateFrame("Frame",nil,u.materials);b:SetPoint("TOPLEFT",0,-21-(i-1)*18);b:SetSize(395,18)
        b.icon=A.CreateItemIcon(b,15);place(b.icon,0,-1)
        b.name=label(b,"",20,0,123,18);b.name:SetWordWrap(false)
        b.have=label(b,"",148,0,36,18);b.buy=label(b,"",192,0,29,18);b.cost=label(b,"",318,0,72,18)
        b.have:SetJustifyH("RIGHT");b.buy:SetJustifyH("RIGHT");b.cost:SetJustifyH("RIGHT");u.rows[i]=b
    end
    u.feedback=A.TextRole(label(u,"",655,-409,390,61),"muted")
    u.details=button(u,"Recipe details",655,-501,165,function()v.firstAidExpanded=not v.firstAidExpanded;A.RefreshProfessions()end)
    u.history=button(u,A.ActionText.history,840,-501,165,function()if v.selected then A.ShowPriceHistory(v.selected)end end)
    u.count=A.TextRole(label(u,"",20,-603,880,32),"muted")
    local heading=v:CreateTexture(nil,"BACKGROUND");u.heading=heading;heading:SetColorTexture(.18,.16,.13,.45);heading:SetPoint("TOPLEFT",20,-164);heading:SetSize(610,30);heading:Hide()
    local divider=u:CreateTexture(nil,"BACKGROUND");divider:SetColorTexture(1,1,1,.12);divider:SetPoint("TOPLEFT",647,-164);divider:SetSize(1,365)
    local limitHelp=CreateFrame("Frame",nil,u.materials);limitHelp:SetPoint("TOPLEFT",230,0);limitHelp:SetSize(78,20);limitHelp:EnableMouse(true)
    A.HelpTip(limitHelp,"Maximum per material","Default: saved price + 20c, kept below vendor break-even. Only stock within the ceiling can be bought. A higher-price remainder needs explicit approval and must still leave a vendor profit.")
end
function P:FirstAidLayout(v,enabled)
    local extra=enabled and A.CanvasExtraHeight(v) or 0
    if v.firstAidLayout==enabled and v.firstAidExtra==extra then return end
    v.firstAidExtra=extra;v.firstAidLayout=enabled;v.firstAid.geometryReady=nil
    if not enabled then
        v.craftDELayout=nil;v.craftDEToolbar=nil;v.formPage=nil
        place(v.query,26,-116,345);place(v.modeButton,510,-116,160)
        v.query.searchHint:SetText("Search this page")
        v.query.searchHint:SetWidth(335)
        place(v.nameHeading,48,-152,290);place(v.detailTitle,726,-152,324);place(v.detailIcon,700,-152)
        v.batchHeading:SetWidth(90)
        place(v.detailScroll,700,-185,333);v.detailBody:SetWidth(328);v.detail:SetWidth(326)
        v.fieldLabels[2]:SetJustifyH("LEFT")
        for i=1,8 do v.fields[i]:SetSize(230,24);v.fieldLabels[i]:SetSize(247,22)end
        for i,b in ipairs(v.rows)do place(b,20,-173-(i-1)*25,650,24);place(b.name,28,-3);b.name:SetJustifyH("LEFT");b.batch:SetWidth(85)end
        return
    end
    v.firstAid.queryX=nil;place(v.query,165,-127,190);place(v.modeButton,520,-127,150)
    v.query.searchHint:SetWidth(180)
    place(v.detailTitle,681,-164,369);place(v.detailIcon,655,-164)
    place(v.detailScroll,655,-243,390,250);v.detailBody:SetWidth(385);v.detail:SetWidth(380)
    place(v.fieldLabels[1],655,-243,100);place(v.fields[1],757,-243,65)
    place(v.fieldLabels[2],885,-276,78);v.fieldLabels[2]:SetJustifyH("CENTER");place(v.fields[2],885,-297,78,17)
    place(v.firstAid.count,20,-611-extra)
    place(v.previousPage,20,-579-extra);place(v.nextPage,60,-579-extra);place(v.count,110,-586-extra)
    for i,b in ipairs(v.rows)do place(b,20,-199-(i-1)*28,610,28)end
end
function P:RefreshFirstAidUI(v,meta,preparing)
    local u=v.firstAid;local active=v.page=="First Aid";u:SetShown(active);u.heading:SetShown(active);if not active then return end
    -- Native buttons and editable drafts are reused, preserving the existing
    -- clicked transaction path and the First Aid price-cap checks.
    self:FirstAidLayout(v,true)
    local standalone=A.FrameVisible(A.professionHost)
    local queryX=standalone and 165 or 20
    if u.queryX~=queryX or v.query.firstAidLayout~=v.firstAidLayout then
        u.queryX=queryX;v.query.firstAidLayout=v.firstAidLayout
        place(v.query,queryX,-127,standalone and 190 or 335);v.query.searchHint:SetWidth(standalone and 180 or 325)
    end
    v.searchButton:Hide();v.importRecipes:Hide();v.options:Hide()
    v.query.searchHint:SetText("Recipe name / ID (Enter)")
    u.access:SetText(self:FirstAidAccess());v.modeButton:SetText(self:FirstAidProfitable() and "Profitable" or "All margins")
    local busy=A.Market:Busy() or A.Market.pending or A.Scanner:Busy()
    u.access:SetEnabled(not busy);u.profession:SetEnabled(not busy);v.modeButton:SetEnabled(not busy)
    u.refresh:SetShown(A.FrameVisible(A.professionHost));u.refresh:SetEnabled(not busy and A.ahOpen and not self.importJob);u.options:SetEnabled(not A.Market.pending)
    local row=v.selected;local expanded=v.firstAidExpanded==true and row~=nil
    u.details:SetEnabled(row~=nil);u.details:SetText(expanded and "Back to materials" or "Recipe details");u.history:SetEnabled(row~=nil)
    v.detailScroll:SetShown(expanded);u.materials:SetShown(not expanded);u.feedback:SetShown(not expanded)
    v.fieldLabels[1]:SetShown(not expanded);v.fields[1]:SetShown(not expanded)
    v.fieldLabels[1]:SetText("Items to make")
    local single=row and #row.materials==1
    v.fields[2]:SetShown(not expanded and single);v.fieldLabels[2]:SetShown(not expanded and single);v.fieldLabels[2]:SetText("Max/unit")
    for i=1,3 do local b=v.actions[i];local p=u.positions[i];if not u.geometryReady then place(b,p[1],p[2],p[3]);b.faActionSlot=nil end
        b:SetShown(not expanded and (i~=3 or self:ActionReady(v,3)))
    end
    for i,c in ipairs(u.columns)do if not u.geometryReady then place(c[1],c[3],-164,c[4]);c[1]:SetJustifyH(i==1 and "LEFT" or "RIGHT")end
        A.UpdateText(c[1],i==3 and A.ValueText(c[2],"cost",true)or i>=4 and A.ValueText(c[2],"positive",true)or c[2])end
    for _,b in ipairs(v.rows)do
        if not u.geometryReady then place(b.name,30,-7,183);place(b.amount,218,-7,40);place(b.status,270,-7,100);place(b.profit,386,-7,112);place(b.batch,514,-7,96)end
        local r=b.data;if r then
            b.name:SetText((r.known and "You: " or "Unlearned: ")..A.ItemLabel(r))
            b.amount:SetText(r.quantity);b.status:SetText(A.MoneyText(r.cost,"cost"));b.profit:SetText(A.MoneyText(r.profit,"profit"))
            b.batch:SetText(r.roi and A.ProfitText(string.format("%.1f%%",r.roi),r.roi) or "--")
        end
    end
    u.geometryReady=true
    if not row then v.detailTitle:SetText("Item details")end
    u.summary:SetText(row and ("Materials: "..A.MoneyText(row.cost,"cost").." | Vendor: "..A.MoneyText(row.vendorProceeds,"value")
        .."\n"..A.ProfitText("Profit / craft: "..money(row.profit),row.profit).." | Skill: "..(row.requiredSkill or "?")..(row.known and " (known)" or " (unlearned)"))
        or "Select a recipe to compare vendor profit and plan its materials.")
    local plan=A.craftMaterialOrder;local target=tonumber(v.fields[1]:GetText())
    local priceRevision=A.AnalyticsRevision()
    if not (plan and plan.firstAid and A.FirstAidOrderCurrent(plan))then
        if not A.CraftMaterialMatches(u.preview,row and row.recipe,target) or u.inventoryRevision~=A.inventoryRevision
            or u.materialRevision~=A.craftMaterialRevision or u.priceRevision~=priceRevision then
            u.preview=A.CraftMaterialPreview(row and row.recipe,target,true);u.priceRevision=priceRevision
        end
        plan=u.preview
    end
    u.inventoryRevision,u.materialRevision=A.inventoryRevision,A.craftMaterialRevision;u.plan=plan
    for i,b in ipairs(u.rows)do local e=plan and plan.entries[i];b:SetShown(e~=nil)
        if e then A.SetItemIcon(b.icon,e);b.name:SetText(A.ItemLabel(e));b.have:SetText(e.bags+e.incoming);b.buy:SetText(e.need);b.cost:SetText(A.CraftMaterialCostText(e))end
    end
    local text=self.status or self:FirstAidBuyStatus(v)
    if not self.status and plan and plan~=A.craftMaterialOrder and self:FirstAidDraft(v) then
        text=plan.crafts.." crafts | "..A.ProfitText("Est. vendor profit: "..money(row.profit and row.profit*plan.crafts),row.profit)
            .."\n~ = saved estimate. Check prices for stock within your limit."
    end
    if plan then text=A.TradeProgressText("First Aid",text,plan) end
    if plan and plan.priceReview and plan.prepared then text=A.WarningText(A.CraftPriceReviewText(plan))end
    u.feedback:SetText(text);v.status:Hide()
    v.count:SetText((#v.data>0 and v.offset+1 or 0).."-"..math.min(v.offset+(v.visibleRows or 8),#v.data).." of "..#v.data)
    u.count:SetText(preparing and "Reading saved recipes..." or (#v.data.." shown / "..(meta and meta.recipes or 0).." recipes loaded"))
end
local function status(ok, text) P.status = text or (ok and "Saved." or "Check the selected row and entered values."); A.RefreshProfessions() end
local function configure(v, fields)
    v.configuring=true
    v.fieldConfig=fields
    for i = 1, 8 do
        local field = fields[i]; v.fieldLabels[i]:SetShown(field ~= nil); v.fields[i]:SetShown(field ~= nil)
        if field then v.fieldLabels[i]:SetText(field[1]); v.fields[i]:SetText(tostring(field[2] or "")) end
    end
    v.configuring=nil
    P:LayoutView(v)
end
function P:ConfigureView()
    local v, s = A.professionPanel, self:State(); if not v then return end
    local row, page = v.selected, v.page
    local r = row and row.recipe
    if page=="First Aid"then
        local limit=self:FirstAidBuyLimit(row)
        local price=row and row.materials[1] and row.materials[1].price
        local cap=limit and price and price>0 and math.min(limit,math.max(1,math.floor(price+20))) or nil
        v.firstAidAwaitingLimit=row and not cap or nil
        configure(v,{{"Items to make",20},row and {"Max / material (g s c)",cap and A.PlainMoney(cap) or ""} or nil})
    elseif page == "Craft -> DE" then
        configure(v, self:OwnDECraft(row) and {{"Craft count for queue", 1}} or {})
    elseif page == "Recipes" then
        local rule = r and s.craftRestock[tostring(r.id)] or {}
        configure(v, {{"Craft count", 1}, {"Recipe source / personal note", r and s.recipeNotes[tostring(r.id)] or ""},
            {"Restock target (units)", rule.target or 0}, {"Min profit / unit (g s c)", cointext(rule.minimum)}, {"Restock batch cap (crafts)", rule.cap or 20}})
    elseif page == "Restock" then
        local rule = row and row.rule or {}; configure(v, {{"Target units", rule.target or 0}, {"Min profit / unit (g s c)", cointext(rule.minimum)}, {"Batch cap (crafts)", rule.cap or 20}})
    elseif page == "Leveling" then
        local name = self.currentProfession or ""; local skill = s.professionInfo[name]
        configure(v, {{"Profession (exact name)", name}, {"Target skill", skill and math.min((skill.rank or 0) + 10, skill.maximum or 300) or 75},
            {"Yellow skill-up (%)", 50}, {"Green skill-up (%)", 25}})
    elseif page == "Sales" then configure(v, {{"Relisting cost / unit (g s c)", cointext(v.relistCost)}})
    elseif page == "Groups" then
        local g = row and row.group or {}
        configure(v, {{"Group name", row and row.groupName or ""}, {"Minimum unit price (g s c)", cointext(g.minimum)},
            {"Normal unit price (g s c)", cointext(g.normal or 100)}, {"Maximum unit price (g s c)", cointext(g.maximum or 10000)},
            {"Active auction unit cap", g.cap or 20}, {"Keep in bags (units)", g.keep or 0},
            {"Stop after expirations (90d; 0 off)", g.expirations or 0}, {"Duration: 1=2h, 2=8h, 3=24h", g.duration or A.DefaultPostDuration()}})
    elseif page == "Transfers" then configure(v, {{"Mail recipient (Name-Realm)", row and not row.current and row.recipient or s.mailRecipient or ""}})
    elseif page == "Services" then configure(v, {{"Service charge (g s c)", "0c"}, {"Tip received (g s c)", "0c"},
        {"Customer supplied mats? yes / no", "yes"}, {"Own material cost (g s c)", ""}})
    else configure(v, {}) end
end
function P:SelectPage(page)
    A.CloseActionMenu()
    if A.Market.pending then A.Market:Status("Finish the transaction review before changing views.");return end
    if page=="Enchanting" then page=A.enchantingPage or "Disenchant" end
    if page=="Disenchant" then A.OpenProfessions(page);return end
    if page=="Crafting" then A.OpenCraftingProfits();return end
    if page=="Craft -> DE" then A.enchantingPage=page end
    local v = A.professionPanel; if not v then return end
    A.RememberProfessionPlace()
    v.page, v.offset, v.selected, v.queryText = page or "Recipes", 0, nil, ""
    v.crateFillID=nil
    if (v.page=="Writs" or v.page=="Crates") and not (A.db.inventory and A.db.inventory[A.Market.scope] and A.db.inventory[A.Market.scope].bags)then A.CaptureInventory(false, true)end
    v.mode=A.ViewChoice("recipeMode","All");v.craftDEMode=A.ViewChoice("craftDEAccess","All recipes")
    v.personalSales=A.ViewChoice("salesView",false)
    if v.page=="Craft -> DE" then v.queryText=self:CraftDESearch() end
    v.choiceState=A.FeatureState()
    v.craftDEFiltersOpen=nil
    local place=A.RestoreProfessionPlace(v.page)
    v.query:SetText(v.queryText); v.detailScroll:SetVerticalScroll(place and place.detail or 0)
    self.status, self.craftNavigationMessage = nil, nil; self:ConfigureView()
    if place then v.configuring=true;for i,text in ipairs(place.fields)do v.fields[i]:SetText(text)end;v.configuring=nil end
    A.RefreshProfessions()
end
function P:PageRows(v)
    local query = (v.queryText or ""):lower()
    if v.page=="First Aid"then return self:FirstAidRows(query)end
    if v.page=="Crates"then return self:CrateRows(query)end
    if v.page=="Writs"then return self:WritRows(query)end
    if v.page == "Recipes" then return self:RecipeRows(query, v.mode or "All") end
    if v.page == "Craft -> DE" then return self:CraftDERows(query, v.craftDEMode) end
    if v.page == "Queue" then return self:QueueRows() end
    if v.page == "Materials" then return self:QueuePlan().rows end
    if v.page == "Restock" then return self:RestockRows() end
    if v.page == "Cooldowns" then return self:CooldownRows() end
    if v.page == "Leveling" then return v.levelPlan and v.levelPlan.rows or {} end
    if v.page == "Sales" then
        if not v.personalSales then return self:ResaleRows(query, v.relistCost or 0) end
        local seen, rows = {}, {}
        for _, e in ipairs(self:State().ledger) do
            local k = e.key and A.Key(e.key)
            if k and e.key.itemID > 0 and not seen[k] and (query == "" or (e.name or ""):lower():find(query, 1, true) or tostring(e.key.itemID) == query) then
                seen[k] = true; rows[#rows + 1] = {key = e.key, name = e.name or A.ResolveName(e.key), link = e.link, metrics = self:SalesMetrics(e.key, 30)}
            end
        end
        table.sort(rows, function(a, b) return a.metrics.sold > b.metrics.sold end); return rows
    end
    if v.page == "Groups" then
        local rows = {}
        for name, g in pairs(self:State().sellGroups) do
            local any
            for _, key in pairs(g.items) do
                local n = A.ResolveName(key)
                if query == "" or n:lower():find(query, 1, true) or name:lower():find(query, 1, true) then
                    rows[#rows + 1] = {key = key, name = n, group = g, groupName = name}; any = true
                end
            end
            if not next(g.items) then rows[#rows + 1] = {key = A.BasicKey(0), name = "(no assigned items)", group = g, groupName = name} end
        end
        if v.groupItem then table.insert(rows, 1, {key = v.groupItem.key, name = v.groupItem.name or A.ResolveName(v.groupItem.key), status = "Assign this item"}) end
        table.sort(rows, function(a, b) return (a.groupName or "") < (b.groupName or "") end); return rows
    end
    if v.page == "Transfers" then return self:TransferRows() end
    if v.page == "Services" then
        local rows = {}
        for _, row in ipairs(self:RecipeRows(query, "Learned")) do
            if row.recipe.service or (row.recipe.profession or ""):lower():find("enchant", 1, true) then rows[#rows + 1] = row end
        end
        return rows
    end
    if v.page == "Gathering" then return self:GatherRows() end
    return {}
end
function P:Detail(row, v)
    if v.page=="First Aid"then return self:FirstAidDetail(row)end
    if v.page=="Crates"then return self:CrateDetail(row)end
    if v.page=="Writs"then return self:WritDetail(row)end
    if v.page == "Craft -> DE" then
        if not row then return "Top 25 priced DE crafts, including losses and unlearned recipes.\nRanked by expected profit per craft.\nSelect a recipe for ingredients and who can craft it.\nUses saved market prices. Check prices when needed.\n"
            .. (self:DERecipeSource() and "Built-in catalogue + imported character recipes." or "Built-in catalogue unavailable. Reinstall the addon; imported character recipes still work.") end
        local q = row
        local access = row.craftAccess
        local catalogue = access and access.catalogue
        local skill=self:CraftDESkill(access)
        if not v.detailsExpanded then
            local brief={
                A.ProfitText((q.deProfit<0 and "Loss / craft: " or "Profit / craft: ")..money(math.abs(q.deProfit))
                    ..(q.deROI and string.format(" (%.1f%%)",q.deROI) or ""),q.deProfit),
                A.ValueText("Materials: "..money(q.cost),"cost",q.cost).." | "..A.ValueText("Net DE: "..money(q.deNet),"value",q.deNet),
                "Output: "..q.quantity.." | Required level: "..(q.item.requiredLevel or "unknown"),
                (row.recipe.profession or "Profession").." | Skill "..(skill or "unknown"),
                A.ValueText(self:DECrafterText(row),access and access.currentRecipe and "positive" or access and next(access.alts) and "value" or "warning",true),
                "Profit chance 1 / 5 / 10: "..self:CraftDEBatchCell(row,true),
                tostring(q.deSource).." | "..A.PriceAge(q.priceAt),
                q.deSource=="Classic estimate" and "Drop chances unverified on Forever." or "Expected results; individual drops vary.",
            }
            if access and not access.currentRecipe then brief[#brief+1]=A.WarningText("Crafter fees / tips are not included.")end
            if q.deProfit<=0 and self:OwnDECraft(row) then brief[#brief+1]="Queue requires positive expected profit."end
            if q.item.bindType==1 then brief[#brief+1]=A.WarningText("Binds on pickup: the crafter must be able to disenchant it.")end
            brief[#brief+1]="Ingredients and drops: Options > Full breakdown."
            return table.concat(brief,"\n")
        end
        local lines = {(row.recipe.profession or "Profession") .. " | Skill " .. (skill or "unknown"),
            A.ValueText("Required level: " .. (q.item.requiredLevel or "unknown") .. " | Item level: " .. (q.item.level or "unknown"),"value",true),
            A.ValueText(self:DECrafterText(row), access and access.currentRecipe and "positive" or access and next(access.alts) and "value" or "warning", true),
            "Per craft (" .. tostring(q.quantity) .. " output items):",
            A.ValueText("Ingredients: " .. money(q.cost), "cost", q.cost),
            A.ValueText("Expected DE net: " .. money(q.deNet), "value", q.deNet),
            A.ProfitText((q.deProfit < 0 and "Expected loss: " or "Expected profit: ") .. money(math.abs(q.deProfit)) .. (q.deROI and string.format(" (%.1f%%)", q.deROI) or ""), q.deProfit),
            q.status .. " | " .. A.PriceAge(q.priceAt),
            tostring(q.deSource) .. (q.deSource == "Classic estimate" and "; chances unverified on Forever." or "; expected results, not guaranteed drops."),
            "Fee " .. q.cut .. "% | Buffer " .. q.haircut .. "%"}
        if access and not access.currentRecipe then lines[#lines+1] = A.ValueText("Crafter fees / tips are not included.", "warning", true) end
        if q.deProfit <= 0 and self:OwnDECraft(row) then lines[#lines+1] = "Queue requires positive expected profit." end
        if catalogue and catalogue.side then lines[#lines+1] = "Recipe faction: " .. (catalogue.side == "A" and "Alliance" or catalogue.side == "H" and "Horde" or catalogue.side) end
        if catalogue and catalogue.ri then lines[#lines+1] = "Learn from: " .. A.ItemLabel({itemID=catalogue.ri,name=catalogue.rn or "Recipe item " .. catalogue.ri}) end
        lines[#lines+1] = "Ingredients per craft:"
        for _, material in ipairs(q.materials or {}) do
            lines[#lines+1] = material.quantity .. " x " .. A.ItemLabel(material, material.name or A.ResolveName(material.key))
                .. " | " .. A.ValueText(money(material.cost), "cost", material.cost)
        end
        lines[#lines + 1] = v.detailsExpanded and self:CraftDEBatchText(row) or ("Profit chance 1 / 5 / 10: "..self:CraftDEBatchCell(row,true))
        for _, part in ipairs(q.breakdown or {}) do
            lines[#lines + 1] = A.ItemLabel({itemID = part.id, name = A.Materials[part.id]})
                .. ": " .. A.ValueText(part.chance and string.format("%.1f%% per DE", part.chance * 100) or "chance unknown", "value", part.chance)
                .. " | avg " .. string.format("%.3g", part.expected * q.quantity) .. " per craft"
                .. " | " .. A.ValueText(money(part.price) .. " each", "value", part.price)
        end
        if v.detailsExpanded then lines[#lines + 1] = "Queue count means crafts. Craft and disenchant manually after reviewing prices." end
        if q.item and q.item.bindType == 1 then lines[#lines + 1] = A.ValueText("Binds on pickup: the crafter must be able to disenchant it.", "warning", true) end
        if v.detailsExpanded then lines[#lines + 1] = "Verify live prices, supply and your DE skill before crafting." end
        return table.concat(lines, "\n")
    end
    if not row then return "Select an item or recipe for details." end
    local lines, r = {}, row.recipe
    if r then
        lines[#lines + 1] = (r.profession or "Profession") .. " | " .. (r.ownerVerified and "Learned" or "Unlearned")
        if r.itemID then
            local q = self:Returns(r, v.page == "Queue" and row.quantity or 1)
            lines[#lines + 1] = A.ValueText("Material cost: " .. money(q.cost), "cost", q.cost)
            lines[#lines + 1] = A.ProfitText("AH profit: " .. money(q.profit), q.profit) .. " | " .. A.ProfitText("Vendor: " .. money(q.vendorProfit), q.vendorProfit)
            lines[#lines + 1] = A.ProfitText("DE profit: " .. money(q.deProfit), q.deProfit)
            if q.deSource then lines[#lines + 1] = "DE model: " .. q.deSource .. "; probabilistic estimate" end
            lines[#lines + 1] = q.best and A.ProfitText("Best estimated use: " .. q.best .. " (" .. money(q.bestProfit) .. ")", q.bestProfit)
                or A.ValueText(q.status or "Unknown value", "warning", true)
            if q.best and q.status then lines[#lines + 1] = q.status end
            if q.breakdown and v.detailsExpanded then
                for _, part in ipairs(q.breakdown) do
                    lines[#lines + 1] = A.ItemLabel({itemID=part.id,name=part.name or A.Materials[part.id]}) .. ": "
                        .. A.ValueText(tostring(part.chance and math.floor(part.chance * 100) or "?") .. "%", "value", part.chance)
                        .. " | " .. A.ValueText(money(part.price) .. " each", "value", part.price)
                end
            end
        end
        if v.detailsExpanded then
        local crafters = self:Crafters(r.id)
        lines[#lines + 1] = "Crafters: " .. (#crafters > 0 and table.concat(crafters, ", ") or "None observed")
        lines[#lines + 1] = "Source: " .. (self:State().recipeNotes[tostring(r.id)] or r.source or "Not provided by this client; add a note below.")
        end
        if r.requirements and #r.requirements > 0 then lines[#lines + 1] = "Requires: " .. table.concat(r.requirements, "; ") end
    end
    if v.page == "Materials" then
        lines = {"Need: " .. row.quantity .. " | Owned: " .. row.owned .. " | Queued: " .. row.queued,
            A.ValueText("Missing: " .. row.missing, row.missing > 0 and "warning" or "muted", true),
            A.ValueText("Owned material value: " .. money(row.ownedValue), "value", row.ownedValue), "Acquisition: " .. (row.source and row.source.method or "Stock / queued output"),
            A.ValueText("Missing cost: " .. money(row.source and row.source.cost), "cost", row.source and row.source.cost), row.source and row.source.reason or "Prices are observed quotes; check before buying.",
            "Bags " .. row.stock.bags .. " | Bank " .. row.stock.bank .. " | Mail " .. row.stock.mail,
            "Stock includes last observed alt counts if Include alts is enabled.", "Vendor prices are last visited quotes. Buy-only excludes intermediate crafting."}
    elseif v.page == "Cooldowns" then
        lines = {row.character .. " | " .. row.status, "Last observed: " .. date("%m/%d %H:%M", row.at),
            "Alt timers are estimates from their last login. Open that character's profession to verify."}
    elseif v.page == "Leveling" then
        lines = {"Current chance: " .. math.floor(row.chance * 100) .. "% | Skill points: " .. row.skillUps,
            "Estimated crafts: " .. row.crafts, A.ValueText("Cost / expected skill point: " .. money(row.costPerPoint), "cost", row.costPerPoint),
            A.ValueText("Material cost: " .. money(row.cost), "cost", row.cost),
            A.ValueText("Net cost if all outputs sell: " .. money(row.netCost), "cost", row.netCost), v.levelPlan.note}
    elseif v.page == "Sales" then
        local m = row.metrics
        lines = {A.ValueText("Observed purchase ask: " .. money(row.price), "cost", row.price),
            A.ProfitText("Resale margin after fees / relisting: " .. money(row.resale), row.resale),
            A.ProfitText("Vendor margin: " .. money(row.vendorProfit), row.vendorProfit), "Recorded sales (30d): " .. m.sold .. " units / " .. m.sales .. " sales",
            string.format("Recorded velocity: %.2f units/day", m.perDay), "Suggested 7-day batch: " .. tostring(m.batch or "Insufficient sales"),
            "Oldest recorded lot: " .. (m.age and m.age .. " days" or "Unknown"), "Expirations: " .. m.expires .. " | Cancellations: " .. m.cancels,
            "Historical asks do not guarantee a sale. Recheck live listings before buying."}
    elseif v.page == "Groups" then
        lines = {"Group: " .. (row.groupName or "Unassigned"), "Save assigns the selected item to this group. Item-specific profiles override the group's suggested price; group limits still apply.",
            "Refresh My Auctions before posting. The cap counts active units. Keep stock protects units in your bags. Expirations count the last 90 days."}
    elseif v.page == "Transfers" then
        lines = {row.status, "Needed in bags: " .. row.quantity, "Crafter's bank: " .. row.bank .. " | Mail: " .. row.mail .. " | On alts: " .. row.alts,
            "Retrieve moves one whole bank stack. Attach prepares one whole bag stack on the Send Mail tab. Review quantities and recipient before sending."}
    elseif v.page == "Services" then
        local q = self:ServiceQuote(r, v.fields[3]:GetText():lower() == "yes", coins(v, 1), coins(v, 2))
        lines = {A.ItemLabel(r), A.ValueText("Service + tip: " .. money(q and q.charge), "value", q and q.charge),
            A.ValueText("Material estimate: " .. money(q and q.cost), "cost", q and q.cost),
            A.ProfitText("Estimated margin: " .. money(q and q.profit), q and q.profit), "Record only after the service is completed. Enter actual reagent cost for your own materials. These are manual ledger entries."}
    elseif v.page == "Gathering" then
        lines = {"Quantity: " .. row.quantity, A.ValueText("Value at collection: " .. money(row.value), "value", row.value),
            A.ValueText("Unpriced units: " .. row.unpriced, row.unpriced > 0 and "warning" or "muted", true),
            "Only loot collected after a recognized gathering cast is counted. Value is an asking-price estimate before fees, not realized profit."}
    end
    return table.concat(lines, "\n")
end
function P:Actions(v)
    local page, row = v.page, v.selected
    local r = row and row.recipe
    local function action(name, fn) return {name, fn} end
    local function saved(ok, text) status(ok, text) end
    if page=="First Aid"then
        local plan=A.craftMaterialOrder
        if not (plan and plan.firstAid and A.FirstAidOrderCurrent(plan)) then plan=nil end
        local review=plan and plan.priceReview
        return {action(A.ActionText.checkPrices,function()self:CheckFirstAidMaterials(v)end),
            action(A.MaterialBuyText(plan,true),function()A.BuyCraftMaterials()end),
            (review or A.CanReviewCraftRemainder(plan)) and action(review and "Keep limits" or "Review remainder",function()
                if review then A.DeclineCraftPriceReview()else A.ReviewCraftRemainder()end
            end) or nil}
    end
    if page=="Writs"then
        local o=self:WritSettings()
        local function listings(id,name)
            if not row or not A.Market:Ready()then return end
            A.VisitShopping();A.Market:OpenListings({key=A.BasicKey(id),name=name})
        end
        return {
            action(A.ActionText.checkPrices,function()self:CheckWritPrices(row)end),
            action("View writ listings",function()if row then listings(row.writ.id,"Craftsman's Writ: "..row.name)end end),
            action("View item listings",function()if row then listings(row.writ.itemID,row.name)end end),
            action(o.available and "Show completed / locked writs" or "Only available today",function()o.available=not o.available;v.selected,v.offset=nil,0;A.RefreshProfessions()end),
            action(o.owned and "Ignore bag items in costs" or "Use unreserved bag items",function()o.owned=not o.owned;v.selected,v.offset=nil,0;A.RefreshProfessions()end)}
    end
    if page == "Craft -> DE" then return {
        action(A.ActionText.importProfession, function() A.ImportRecipes(); saved(true, A.craftingStatus) end),
        action(A.ActionText.recalculate, function() self.craftDECache, self.craftDEJob, self.status = nil, nil, nil; A.RefreshProfessions() end),
        action(A.ActionText.checkPrices, function() if r then self:RefreshCraftDEPrices(r) else saved(false, "Select a recipe first.") end end),
        action("Add to queue", function() local ok, why = self:QueueDECraft(self:OwnDECraft(row), numeric(v, 1)); saved(ok, why or "Added to the crafting queue. Open Queue to review materials and craft.") end),
        action("Open queue", function() self:SelectPage("Queue") end)} end
    if page == "Recipes" then return {
        action("Add to queue", function() saved(self:AddQueue(r and r.id, numeric(v, 1))) end),
        action("Favorite", function() if r then r.favorite = not r.favorite; self:Changed(); A.RefreshProfessions() end end),
        action("Save source note", function() if r then self:State().recipeNotes[tostring(r.id)] = v.fields[2]:GetText(); self:Changed(); saved(true) end end),
        action("Save settings", function()
            local ok=self:SaveRestock(r and r.id, numeric(v, 3), coins(v, 4), numeric(v, 5))
            if ok then self:State().recipeNotes[tostring(r.id)]=v.fields[2]:GetText();self:Changed() end
            saved(ok,ok and "Recipe settings saved." or "Select a learned recipe and check the target, minimum profit and batch cap.")
        end),
        action(A.ActionText.checkPrices, function() if r and r.itemID then A.RefreshCraftPrices(r) end end)} end
    if page == "Queue" then return {
        action("Craft selected once", function() saved(self:Craft(row and row.queue)) end),
        action("Remove selected", function() saved(row and self:RemoveQueue(row.queue)) end),
        action("Queue intermediates", function() local n = self:PrepareDependencies(); saved(true, n .. " intermediate entries prepared. Review Materials again.") end),
        action("Save shopping list", function() local n, text = self:ShopQueue(); saved(true, n .. " items. " .. text) end),
        action("Materials", function() self:SelectPage("Materials") end)} end
    if page == "Materials" then return {
        action("Save shopping list", function() local n, text = self:ShopQueue(); saved(true, n .. " items. " .. text) end),
        action("Material sources", function()
            A.ChoiceMenu(v,v.options,{{text="Buy materials",value="Buy"},{text="Best source",value="Best"}},self:State().sourceMode or "Best",function(value)
                self:State().sourceMode=value;self:Changed();saved(true,"Source mode: "..value)
            end,"ForeverProfessionToolsMenu")
        end),
        action(A.ActionText.checkPrices, function() if row and A.Market:Ready() then A.Market:Search(row.key, function() self:Changed(); A.RefreshProfessions() end) end end),
        action("Bank / alt materials", function() self:SelectPage("Transfers") end)} end
    if page == "Restock" then return {
        action("Queue profitable restock", function() saved(true, self:QueueRestock() .. " recipes queued; existing queued outputs count toward targets.") end),
        action("Save selected rule", function() saved(self:SaveRestock(r and r.id, numeric(v, 1), coins(v, 2), numeric(v, 3))) end),
        action("Remove selected rule", function() if r then self:State().craftRestock[tostring(r.id)] = nil; self:Changed(); v.selected = nil; A.RefreshProfessions() end end),
        action("Choose a craft", function() A.OpenCraftingProfits() end)} end
    if page == "Cooldowns" then return {
        action(A.ActionText.importProfession, function() A.ImportRecipes(); saved(true, A.craftingStatus) end),
        action("Toggle ready reminders", function() self:State().silentCooldowns = not self:State().silentCooldowns; saved(true, self:State().silentCooldowns and "Ready reminders off." or "Ready reminders on.") end)} end
    if page == "Leveling" then return {
        action("Build projection", function() local plan, err = self:LevelPlan(v.fields[1]:GetText(), numeric(v, 2), (numeric(v, 3) or 0) / 100, (numeric(v, 4) or 0) / 100); v.levelPlan = plan; v.selected = nil; saved(plan ~= nil, err or plan.note) end),
        action("Queue selected projection", function() saved(self:AddQueue(r and r.id, row and row.crafts)) end),
        action("Queue one / recheck", function() saved(self:AddQueue(r and r.id, 1)) end)} end
    if page == "Sales" then return {
        action("Apply relisting cost", function() local n = coins(v, 1); if n then v.relistCost = n; self.resale = nil; saved(true) else saved(false, "Use copper, silver or gold, for example 1g 20s 5c.") end end),
        action(v.personalSales and "Personal sales" or "Opportunities", function()
            A.ChoiceMenu(v,v.actions[2],{{text="Opportunities",value=false},{text="Personal sales",value=true}},v.personalSales==true,function(value)
                v.personalSales=value;A.SaveViewChoice("salesView",value);v.selected,v.offset=nil,0;A.RefreshProfessions()
            end,"ForeverProfessionToolsMenu")
        end),
        action(A.ActionText.listings, function() if row and A.ahOpen then A.VisitShopping(); A.Market:OpenListings(row) else saved(false, "Open the AH to check live listings.") end end),
        action(A.ActionText.history, function() if row and A.ahOpen then A.ShowPriceHistory(row, true) else saved(false, "Open the AH to view the item's price chart.") end end)} end
    if page == "Groups" then return {
        action("Save / assign selected", function() saved(self:SaveGroup(v.fields[1]:GetText(), {minimum = coins(v, 2), normal = coins(v, 3), maximum = coins(v, 4),
            cap = numeric(v, 5), keep = numeric(v, 6), expirations = numeric(v, 7), duration = numeric(v, 8)}, row and row.key.itemID > 0 and row.key or nil)) end),
        action("Remove selected item", function() if row and row.group then row.group.items[A.Key(row.key)] = nil; self:Changed(); v.selected = nil; saved(true) end end),
        action("Delete empty group", function() if row and row.group and not next(row.group.items) then self:State().sellGroups[row.groupName] = nil; v.selected = nil; self:Changed(); saved(true) else saved(false, "Remove assigned items before deleting a group.") end end)} end
    if page == "Transfers" then return {
        action("Retrieve bank stack", function() saved(self:RetrieveStack(row)) end),
        action("Attach bag stack", function() local who = v.fields[1]:GetText(); self:State().mailRecipient = who; saved(self:PrepareMail(row, who)) end),
        action("Refresh inventory", function() A.CaptureInventory(false, true); if A.bankOpen then A.CaptureInventory(true, true) end; self:CaptureMail(); self:Changed(); A.RefreshProfessions() end)} end
    if page == "Services" then return {
        action(A.ActionText.recalculate, function() A.RefreshProfessions() end),
        action("Record completed service", function() saved(self:RecordService(r, v.fields[3]:GetText():lower() == "yes", coins(v, 1), coins(v, 2), coins(v, 4))) end)} end
    if page == "Gathering" then return {
        action("Start session", function() saved(self:GatherStart(), "Gathering session started; only collected gathering loot is counted.") end),
        action("Pause / resume", function() self:GatherPause(); A.RefreshProfessions() end),
        action("Finish / save session", function() self:GatherStop(); A.RefreshProfessions() end),
        action("GatherMate2 map", function() saved(self:GatherMap()) end)} end
    return {}
end
local searchable = {Recipes=true,["Craft -> DE"]=true,Sales=true,Groups=true,Services=true}
local fieldSelection = {Recipes=true,["Craft -> DE"]=true,["First Aid"]=true,Restock=true,Services=true}
local headings = {
    Recipes={"Profession","Learned / available"},Queue={"Crafts","Ready / missing"},Materials={"Required","Missing / source"},
    Restock={"Crafts to queue","Rule status"},Cooldowns={"Character","Ready in"},Leveling={"Cost / skill point","Estimated crafts"},
    Sales={"Est. profit","Sale / use"},Groups={"Group","Unit cap"},Transfers={"Needed","Recipient"},
    Services={"Profession","Status"},Gathering={"Collected","Est. value"},
}
local emptyHelp = {
    ["First Aid"]="No First Aid recipes match. Choose All recipes or clear the search. Open First Aid to import learned recipes.",
    Recipes="Open a profession, then Import profession.",["Craft -> DE"]="No fully priced DE crafts match. Check level/skill limits, search and missing prices below.",
    Queue="Your queue is empty. Add recipes from Crafting, Craft -> DE or Recipes.",Materials="No materials needed. Add recipes to your queue first.",
    Restock="No restock rules yet. Select a recipe and open Options > Recipe settings.",
    Cooldowns="Open a profession to record its cooldowns.",Leveling="Choose a profession and target skill, then build a projection.",
    Groups="Create a selling group below, or assign an item from Selling.",Gathering="Start a session to track gathered items.",
}
function P:LayoutView(v)
    local extra=A.CanvasExtraHeight(v)
    if v.page=="First Aid"then
        v.visibleRows=math.min(80,13+math.floor(extra/28));v:EnsureRows(v.visibleRows)
        place(v.status,20,-616-extra)
        return v.visibleRows
    end
    local expanded=v.advancedPages and v.advancedPages[v.page]
    local shown=0
    for i=1,8 do
        local field=v.fieldConfig and v.fieldConfig[i]
        local visible=field~=nil and (not fieldSelection[v.page] or v.selected~=nil)
            and (expanded or v.page~="Recipes" or i==1) and (expanded or v.page~="Groups" or i<=4)
        v.fields[i]:SetShown(visible);v.fieldLabels[i]:SetShown(visible)
        if visible then shown=shown+1 end
    end
    local rows=math.ceil(shown/4)
    local visibleRows=math.min(80,(rows==0 and 15 or rows==1 and 12 or 10)+math.floor(extra/25))
    v:EnsureRows(visibleRows);v.visibleRows=visibleRows
    if v.formRows~=rows or v.formPage~=v.page or v.formExpanded~=expanded or v.formExtra~=extra then
        v.formRows,v.formPage,v.formExpanded,v.formExtra=rows,v.page,expanded,extra
        place(v.status,20,-616-extra);place(v.writCooldown,20,-579-extra)
        for _,b in ipairs(v.actions)do if b.faActionSlot~=nil then
            place(b,20+b.faActionSlot*208,-578-extra);b.faActionExtra=extra
        end end
        local slot=0
        for i=1,8 do if v.fields[i]:IsShown() then
            local x=26+(slot%4)*258;local y=-(rows==2 and 480 or 532)-math.floor(slot/4)*52-extra
            v.fields[i]:ClearAllPoints();v.fields[i]:SetPoint("TOPLEFT",x,y)
            v.fieldLabels[i]:ClearAllPoints();v.fieldLabels[i]:SetPoint("TOPLEFT",x-5,y+22);slot=slot+1
        end end
        local y=(rows==0 and -552 or rows==1 and -478 or -428)-extra
        v.previousPage:ClearAllPoints();v.previousPage:SetPoint("TOPLEFT",20,y)
        v.nextPage:ClearAllPoints();v.nextPage:SetPoint("TOPLEFT",60,y)
        v.count:ClearAllPoints();v.count:SetPoint("TOPLEFT",(v.page=="Writs" or v.page=="Crates") and 20 or 110,y-3)
        v.detailScroll:SetHeight((v.page=="Writs" or v.page=="Crates") and 300 or (rows==0 and 380 or rows==1 and 312 or 260)+extra)
    end
    return visibleRows
end
local selectedActions = {
    Writs={[1]=true,[2]=true,[3]=true},
    ["Craft -> DE"]={[3]=true,[4]=true},Recipes={[1]=true,[2]=true,[3]=true,[4]=true,[5]=true},
    Queue={[1]=true,[2]=true},Materials={[3]=true},Restock={[2]=true,[3]=true},Leveling={[2]=true,[3]=true},
    Sales={[3]=true,[4]=true},Groups={[2]=true,[3]=true},Transfers={[1]=true,[2]=true},Services={[2]=true},
}
function P:ActionReady(v,index)
    if A.Market.pending then return false end
    if v.page=="First Aid"then
        if not v.selected or P.firstAidJob or not A.ahOpen or A.Market:Busy() or A.Scanner:Busy()then return false end
        if index==1 then return self:FirstAidDraft(v)~=nil end
        local plan=A.craftMaterialOrder
        if index==3 then return plan and plan.firstAid and A.FirstAidOrderCurrent(plan) and (plan.priceReview or A.CanReviewCraftRemainder(plan)) end
        return plan and plan.firstAid and A.FirstAidOrderCurrent(plan) and plan.ready and plan.prepared~=nil and A.CraftMaterialTotals(plan)>0
    end
    if v.page=="Writs" and index<=3 then return v.selected~=nil and v.selected.eligible and not P.writJob and A.ahOpen and not A.Market:Busy() and not A.Scanner:Busy()end
    if v.page=="Writs" and index==4 then return not A.Market:Busy() and not A.Scanner:Busy()end
    if v.page == "Craft -> DE" and index == 4 then return self:OwnDECraft(v.selected) ~= nil and (v.selected.deProfit or 0) > 0 end
    return not (selectedActions[v.page] and selectedActions[v.page][index]) or v.selected~=nil
end
function P:OpenOptions(v)
    if v.page=="Crates"then self:CrateOptions(v);return end
    local entries={}
    if v.page=="Craft -> DE" then entries[#entries+1]={text="Material prices / caps",action=function()A.OpenSuite("Materials")end}end
    if v.page=="Recipes" or v.page=="Groups" then
        local title=v.page=="Recipes" and "Recipe settings" or "Stock limits"
        local expanded=v.advancedPages and v.advancedPages[v.page]
        entries[#entries+1]={text=expanded and "Hide "..title:lower() or title,disabled=v.page=="Recipes" and not v.selected,action=function()
            v.advancedPages=v.advancedPages or {};v.advancedPages[v.page]=not expanded
            self:LayoutView(v);A.RefreshProfessions()
        end}
    end
    if v.page=="Recipes" or v.page=="Craft -> DE" or v.page=="Queue" or v.page=="Restock" then
        entries[#entries+1]={text=v.detailsExpanded and "Compact details" or "Full breakdown",disabled=not v.selected,action=function()
            v.detailsExpanded=not v.detailsExpanded;A.RefreshProfessions()
        end}
    end
    local visibleActions,duplicates=primaryActions[v.page],duplicateActions[v.page]
    for i,action in ipairs(self:Actions(v)) do
        if not (visibleActions and visibleActions[i]) and not (duplicates and duplicates[i]) then
            -- Saving hidden recipe fields is offered only after opening them.
            if v.page~="Recipes" or i<3 or i>4 or v.advancedPages and v.advancedPages.Recipes then
                local index=i;local fn=action[2]
                entries[#entries+1]={text=action[1],disabled=not self:ActionReady(v,index),action=function()
                    if self:ActionReady(v,index)then fn()end
                end}
            end
        end
    end
    A.ToggleActionMenu(v,v.options,entries,"ForeverProfessionToolsMenu")
end
function P:ToggleCraftDEFilters(v)
    if A.Market.pending then return end
    v.craftDEFiltersOpen=not v.craftDEFiltersOpen
    if v.craftDEFiltersOpen then
        A.LoadRecipeRangeEditor(v.craftDEFilters,self:CraftDEFilters())
    end
    A.RefreshProfessions()
end
function A.UpdateRecipeSkillMode(box)
    box.mySkill:SetText(box.mySkills and "My profession skills: On" or "Use my profession skill")
    box.mySkill:SetEnabled(not A.Market.pending)
    box.fields.skillMin:SetEnabled(not box.mySkills and not A.Market.pending)
    box.fields.skillMax:SetEnabled(not box.mySkills and not A.Market.pending)
end
function A.LoadRecipeRangeEditor(box,values)
    for key,field in pairs(box.fields)do field:SetText(tostring(values[key]))end
    box.mySkills=values.mySkills==true
    if box.mySkills then box.fields.skillMin:SetText("0");box.fields.skillMax:SetText("Auto")end
    box.error:SetText("");A.UpdateRecipeSkillMode(box)
end
function A.BuildRecipeRangeEditor(parent,page,onApply,onClose)
    local box=CreateFrame("Frame",nil,parent)
    box:SetPoint("TOPLEFT",700,-185);box:SetSize(345,330);box.fields={};box:Hide()
    for i,section in ipairs({{page=="Crafting" and "Item required level" or "Gear required level","level"},{"Profession skill required","skill"}})do
        local y=-(i-1)*88
        A.TextRole(label(box,section[1],0,y,340),"heading")
        for j,bound in ipairs({"Min","Max"})do
            local x=(j-1)*175
            label(box,bound,x,y-22,145)
            local f=input(box,"0",x+6,y-44,139);f:SetMaxLetters(4)
            box.fields[section[2]..bound]=f
        end
    end
    box.myLevel=button(box,"Use my level",0,-174,160,function()
        local level=P.Call(UnitLevel,"player")
        if P.Whole(level,1,1000) then box.fields.levelMin:SetText("0");box.fields.levelMax:SetText(tostring(level)) end
    end)
    box.clear=button(box,"Clear limits",180,-174,150,function()
        if A.Market.pending then return end
        box.mySkills=false;for _,field in pairs(box.fields)do field:SetText("0")end
        A.UpdateRecipeSkillMode(box)
    end)
    box.mySkill=button(box,"Use my profession skill",0,-207,330,function()
        if A.Market.pending then return end
        if not box.mySkills then
            local ranks=P:RecipeSkillRanks(true)
            if not ranks.readable or not next(ranks.names) then
                box.error:SetText("Profession skills unavailable. Open your profession or Skills panel, then try again.");return
            end
        end
        box.mySkills=not box.mySkills;box.fields.skillMin:SetText("0");box.fields.skillMax:SetText(box.mySkills and "Auto" or "0")
        box.error:SetText("");A.UpdateRecipeSkillMode(box)
    end)
    A.HelpTip(box.mySkill,"Use my profession skill",function()
        local ranks=P:RecipeSkillRanks();local source=P:DERecipeSource();local parts={}
        for name,rank in pairs(ranks.names)do if not source or source[name] then parts[#parts+1]=name.." "..rank end end
        table.sort(parts)
        return (#parts>0 and table.concat(parts," | ").."\n" or "")
            .."Uses each recipe's profession rank on this character. Other professions and unknown requirements are hidden. Updates as your skills change. Click again for manual limits; Apply saves your choice."
    end)
    label(box,"0 / blank = no manual limit. My skill matches each profession. Use This character for learned recipes.",0,-242,340,39)
    box.apply=button(box,"Apply",0,-285,160,function()
        local values={mySkills=box.mySkills==true}
        for key,field in pairs(box.fields)do
            local text=field:GetText():match("^%s*(.-)%s*$");values[key]=text=="" and 0 or tonumber(text)
        end
        if values.mySkills then values.skillMin,values.skillMax=0,0 end
        local ok,why=P:SetRecipeFilters(values,page)
        if not ok then box.error:SetText(why);return end
        onApply()
    end)
    box.cancel=button(box,"Cancel",180,-285,150,onClose)
    box.error=A.TextRole(label(box,"",0,-319,340,45),"warning")
    for _,field in pairs(box.fields)do field:SetScript("OnEnterPressed",function(self)self:ClearFocus();box.apply:GetScript("OnClick")()end)end
    return box
end
function A.BuildProfessionPanel(parent)
    if A.professionPanel then return A.professionPanel end
    local v = CreateFrame("Frame", nil, parent); A.professionPanel = v
    v:SetSize(1080, 660); v.faCanvasHeight=660; v:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0); v.page, v.offset = "Recipes", 0; v.tabs, v.rows, v.fields, v.fieldLabels, v.actions = {}, {}, {}, {}, {}
    A.BuildProfessionNavigation(v,function(page) P:SelectPage(page) end)
    v.commerceTabs={}
    for i,page in ipairs({"Writs","Crates"})do
        local destination=page
        v.commerceTabs[page]=button(v,page,590+(i-1)*110,-76,100,function()P:SelectPage(destination)end)
        v.commerceTabs[page]:Hide()
    end
    v.query = input(v, "", 26, -116, 345)
    A.SearchHint(v.query,"Search this page")
    local function search()
        v.query:ClearFocus();v.queryText=v.query:GetText();v.offset,v.selected,v.restorePlace=0,nil,nil
        if v.page=="Craft -> DE" then A.FeatureState().filters.craftDEQuery=v.queryText end
        A.RefreshProfessions()
    end
    v.query:SetScript("OnEnterPressed", search)
    A.HelpTip(v.query,"Professions","Search the current page by name or item ID. Import from an open profession to update recipes. Money fields accept 1g 20s 5c. Saved prices and stock expire after 90 days; queues and rules remain saved.")
    v.searchButton=button(v, A.ActionText.search, 390, -116, 100, search)
    v.options=button(v,"Options",700,-116,140,function() P:OpenOptions(v) end)
    A.HelpTip(v.options,"Page options","Extra actions, recipe settings and the full breakdown. Everyday actions stay below the list.")
    v.importRecipes=button(v,A.ActionText.importProfession,865,-116,180,function() A.ImportRecipes();status(true,A.craftingStatus) end)
    v.levelFilters=button(v,"Level / skill",865,-116,180,function()P:ToggleCraftDEFilters(v)end);v.levelFilters:Hide()
    A.HelpTip(v.levelFilters,"Craft -> DE limits","Limit the output item's required character level and the recipe's profession skill. Use my level sets the character-level maximum. These filters run before choosing the top 25.")
    v.modeButton = button(v, "All recipes", 510, -116, 160, function()
        if A.Market.pending then return end
        if v.page=="First Aid"then P:FirstAidChoices(v);return end
        if v.page=="Crates"then P:CrateChoices(v,"sort");return end
        if v.page=="Writs"then P:WritChoices(v,"sort");return end
        local page=v.page;local de=page=="Craft -> DE"
        local choices={};for _,mode in ipairs(de and {"All recipes","This character","Known alts"}or {"All","Learned","Missing","Favorites"})do
            choices[#choices+1]={text=mode,value=mode}
        end
        A.ChoiceMenu(v,v.modeButton,choices,de and (v.craftDEMode or "All recipes") or (v.mode or "All"),function(value)
            if de then v.craftDEMode=value;A.SaveViewChoice("craftDEAccess",value)
            else v.mode=value;A.SaveViewChoice("recipeMode",value)end
            v.selected,v.offset=nil,0;A.RefreshProfessions()
        end,"ForeverProfessionToolsMenu",function()return v.page==page end)
    end)
    A.MarkDropdown(v.modeButton)
    v.professionFilter=button(v,"All professions",520,-116,175,function()
        if v.page=="Crates"then P:CrateChoices(v,"tier");return end
        if v.page=="Writs"then P:WritChoices(v,"profession");return end
        local _,summary=P:CraftDERows(v.queryText,v.craftDEMode)
        local current=P:CraftDEProfession();local choices={{text="All professions"}};local found=not current
        for _,name in ipairs(summary.professions or {})do choices[#choices+1]={text=name,value=name};if name==current then found=true end end
        if not found then choices[#choices+1]={text=current,value=current}end
        A.ChoiceMenu(v,v.professionFilter,choices,current,function(value)
            if P:SetCraftDEProfession(value) then v.selected,v.offset=nil,0;A.RefreshProfessions()end
        end,"ForeverProfessionToolsMenu",function()return v.page=="Craft -> DE"end)
    end)
    A.MarkDropdown(v.professionFilter);v.professionFilter:Hide()
    A.HelpTip(v.professionFilter,"Profession filter","Choose which profession's items to compare using your saved prices.")
    v.writDestination=button(v,"Deliver to: All",710,-116,235,function()P:WritDestinationChoices(v)end)
    A.MarkDropdown(v.writDestination);v.writDestination.faMenuAlignRight=true;v.writDestination:Hide()
    A.HelpTip(v.writDestination,function()return P:WritDestinationLabel()end,
        "Choose a zone, then a delivery NPC. Counts are distinct writs in the catalogue, before other filters. Unknown destinations stay separate. Each named writ is a separate daily quest.")
    v.crateFill=button(v,"Select a crate",710,-116,235,function()P:CrateChoices(v,"fill")end)
    A.MarkDropdown(v.crateFill);v.crateFill.faMenuAlignRight=true;v.crateFill:Hide()
    v.cratePurpose=button(v,"Earn Merchant's Favor",810,-76,235,function()P:CrateChoices(v,"purpose")end)
    A.MarkDropdown(v.cratePurpose);v.cratePurpose.faMenuAlignRight=true;v.cratePurpose:Hide()
    v.crateConversion=label(v,A.ValueText("15 Favor -> 50 base rep","positive",true),710,-119,235,23);v.crateConversion:Hide()
    v.writTier=button(v,"All difficulties",810,-76,235,function()P:WritChoices(v,"tier")end)
    A.MarkDropdown(v.writTier);v.writTier.faMenuAlignRight=true;v.writTier:Hide()
    A.HelpTip(v.writTier,"Writ difficulty","Filter by Journeyman (75 base rep), Expert (125) or Artisan (200). Cost / rep includes the writ plus its required supplies. Completed daily writs stay hidden when Only available today is enabled.")
    A.HelpTip(v.crateFill,"Filling bundle","Each crate accepts ONE bundle. The list compares the cheapest saved option; choose a different bundle here to check or buy it.")
    v.nameHeading = label(v, "Item / recipe", 48, -152, 290)
    v.amountHeading = label(v, "Amount / value", 340, -152, 150)
    v.statusHeading = label(v, "Status", 505, -152, 165)
    v.profitHeading = label(v, A.ValueText("Profit / craft", "positive", true), 470, -152, 100); v.profitHeading:Hide()
    v.batchHeading = label(v, "Odds 1/5/10", 580, -152, 90); v.batchHeading:Hide()
    v.batchHelp = CreateFrame("Frame", nil, v); v.batchHelp:SetPoint("TOPLEFT", 580, -150); v.batchHelp:SetSize(90, 24); v.batchHelp:EnableMouse(true); v.batchHelp:Hide()
    v.batchHelp:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:ClearLines(); GameTooltip:AddLine("Profit chance by craft batch", .4, 1, .7)
        GameTooltip:AddLine("Profit chance for 1, 5 and 10 crafts, rounded down. Counts all output items using the recipe minimum. Hover a row for batch costs, expected profit and probability ranges. These are batch choices, not minimum craft counts. ? means unavailable or imprecise odds.", 1, 1, 1, true)
        GameTooltip:AddLine("... = calculating; -- = insufficient drop or recipe data. Classic drop chances are unverified on Forever.", .7, .7, .7, true)
        GameTooltip:Show()
    end)
    v.batchHelp:SetScript("OnLeave", function() GameTooltip:Hide() end)
    function v:EnsureRows(count)
    local added=#self.rows<count
    for i = #self.rows+1, count do
        local b = CreateFrame("Button", nil, v); v.rows[i] = b; b:SetSize(650, 24); b:SetPoint("TOPLEFT", 20, -173 - (i - 1) * 25)
        A.ReadableRow(b,i)
        b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetSize(20, 20); b.icon:SetPoint("LEFT", 2, 0)
        b.name = label(b, "", 28, -3, 280, 21); b.amount = label(b, "", 320, -3, 160, 21); b.status = label(b, "", 485, -3, 165, 21)
        b.groupTitle=A.TextRole(label(b,"",8,-3,370,21),"heading");b.groupTitle:SetWordWrap(false);b.groupTitle:Hide()
        b.groupAverage=label(b,"",382,-3,260,21);b.groupAverage:SetJustifyH("RIGHT");b.groupAverage:SetWordWrap(false);b.groupAverage:Hide()
        b.groupBackground=b:CreateTexture(nil,"BACKGROUND");b.groupBackground:SetAllPoints(b);b.groupBackground:SetColorTexture(.12,.2,.19,.9);b.groupBackground:Hide()
        b.profit = A.TextRole(label(b, "", 450, -3, 100, 21), "number")
        b.profit:SetWordWrap(false); b.profit:Hide()
        b.batch = A.TextRole(label(b, "", 560, -3, 85, 21), "number")
        b.batch:SetWordWrap(false); b.batch:Hide()
        b.name:SetWordWrap(false);b.amount:SetWordWrap(false);b.status:SetWordWrap(false)
        A.TextRole(b.amount,"number");A.TextRole(b.status,"muted")
        b:SetScript("OnClick", function(self) if self.writGroup or not self.data then return end;v.craftDEFiltersOpen=false;if v.selected~=self.data then v.crateFillID=nil end;v.selected = self.data; v.detailScroll:SetVerticalScroll(0); P:ConfigureView(); A.RefreshProfessions() end)
        b:SetScript("OnEnter", function(self)
            if self.writGroup and GameTooltip then
                GameTooltip:SetOwner(self,"ANCHOR_RIGHT");GameTooltip:ClearLines();GameTooltip:AddLine(self.writGroup.name,.65,.85,.8)
                GameTooltip:AddLine(P:WritGroupHelp(self.writGroup),1,1,1,true);GameTooltip:Show();return
            end
            local row = self.data; if row and row.key and row.key.itemID > 0 and GameTooltip then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetHyperlink(row.link or ("item:" .. row.key.itemID))
                if v.page == "Craft -> DE" then
                    GameTooltip:AddLine(P:DECrafterText(row), .7, .8, 1, true)
                    GameTooltip:AddLine("Required level: "..(row.item.requiredLevel or "unknown").." | Profession skill: "..(P:CraftDESkill(row.craftAccess) or "unknown"),.6,.85,1,true)
                    GameTooltip:AddLine(P:CraftDEBatchText(row), .4, 1, .7, true)
                end
                if v.page=="Writs"then
                    GameTooltip:AddLine(P:WritTierLabel(row.writ.tier).." (base)",.53,.8,.7,true)
                    GameTooltip:AddLine(P:WritDestinationText(row.writ),.65,.85,.8,true)
                    if not row.eligible then GameTooltip:AddLine(P:WritUnlockText(row),1,.75,.4,true)end
                end
                GameTooltip:Show()
            end
        end)
        b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        b:SetScript("OnMouseWheel",function(_,delta)P:ScrollList(v,(v.offset or 0)-delta*3)end)
    end
    if added then self.craftDELayout=nil;self.firstAidLayout=nil end
    end
    v:EnsureRows(15)
    v.writWheel=CreateFrame("Frame",nil,v);v.writWheel:SetPoint("TOPLEFT",20,-173);v.writWheel:SetSize(650,375)
    v.writWheel:SetFrameLevel(v:GetFrameLevel());v.writWheel:EnableMouseWheel(true);v.writWheel:Hide()
    v.writWheel:SetScript("OnMouseWheel",function(_,delta)P:ScrollList(v,(v.offset or 0)-delta*3)end)
    local scroll=CreateFrame("Slider",nil,v);v.writScroll=scroll;scroll:SetPoint("TOPLEFT",678,-173);scroll:SetSize(12,375)
    scroll:SetOrientation("VERTICAL");scroll:SetMinMaxValues(0,0);scroll:SetValueStep(1);scroll:SetObeyStepOnDrag(true)
    scroll:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob");scroll.thumb=scroll:GetThumbTexture()
    if scroll.thumb then scroll.thumb:SetWidth(12);scroll.thumb:SetVertexColor(.55,.72,.67,.9)end
    local track=scroll:CreateTexture(nil,"BACKGROUND");track:SetAllPoints(scroll);track:SetColorTexture(.1,.14,.14,.8)
    scroll:EnableMouseWheel(true);scroll:SetScript("OnMouseWheel",function(_,delta)P:ScrollList(v,(v.offset or 0)-delta*3)end)
    scroll:SetScript("OnValueChanged",function(self,value)if not self.updating then P:ScrollList(v,value)end end);scroll:Hide()
    v.previousPage = button(v, "<", 20, -403, 35, function() v.offset = math.max(0, v.offset - (v.visibleRows or 15)); v.selected = nil; A.RefreshProfessions() end)
    v.nextPage = button(v, ">", 60, -403, 35, function() v.offset = math.min(math.max(0, #v.data - (v.visibleRows or 15)), v.offset + (v.visibleRows or 15)); v.selected = nil; A.RefreshProfessions() end)
    v.count = label(v, "", 110, -406, 555)
    v.empty=label(v,"",40,-230,600,90);A.TextRole(v.empty,"muted")
    A.TextRole(v.count,"muted")
    v.writAverage=CreateFrame("Frame",nil,v);local average=v.writAverage;average:SetAllPoints(v);average:Hide()
    average.label=label(average,"Average cheapest",20,-581,145)
    average.count=input(average,"5",168,-578,45);average.count:SetMaxLetters(3)
    average.note=A.TextRole(label(average,"",310,-581,355,28),"muted")
    local function applyAverage()
        if v.page~="Writs"then return end
        local ok,why=P:SetWritAverage(tonumber(average.count:GetText()))
        average.error=why;average.count:ClearFocus();A.RefreshProfessions()
    end
    average.apply=button(average,"Apply",230,-578,65,applyAverage)
    average.count:SetScript("OnEnterPressed",applyAverage)
    average.count:SetScript("OnEscapePressed",function(self)average.error=nil;self:SetText(P:WritSettings().averageCount);self:ClearFocus();A.RefreshProfessions()end)
    A.HelpTip(average.count,"Writs per destination average","Use a whole number from 1 to 150. Press Enter or Apply. The average uses available, priced writs matching your filters; fewer than requested is shown explicitly.")
    v.detailIcon=A.CreateItemIcon(v,20);v.detailIcon:ClearAllPoints();v.detailIcon:SetPoint("TOPLEFT",700,-152)
    v.writCooldown=A.TextRole(label(v,"",20,-579,650,25),"muted");v.writCooldown:Hide()
    v.detailTitle = A.TextRole(label(v, "", 726, -152, 324, 26),"title");v.detailTitle:SetWordWrap(false)
    local scroll = CreateFrame("ScrollFrame", nil, v, "UIPanelScrollFrameTemplate"); v.detailScroll = scroll
    scroll:SetPoint("TOPLEFT", 700, -185); scroll:SetSize(333, 266)
    local child = CreateFrame("Frame", nil, scroll); child:SetSize(328, 600); scroll:SetScrollChild(child)
    v.detailBody=child
    v.detail = label(child, "", 0, 0, 326, 600)
    A.TextRole(v.detail,"number")
    v.writBuy=CreateFrame("Frame",nil,v);v.writBuy:SetAllPoints(v);v.writBuy:Hide()
    local prices=CreateFrame("Frame",nil,v.writBuy);prices:SetPoint("TOPLEFT",700,-185);prices:SetSize(340,300);v.writBuy.prices=prices
    prices.headings={};prices.rows={}
    for i,c in ipairs({{"Item",0,145},{"Buy",150,32},{"Each",190,65},{"Total",263,77}})do
        prices.headings[i]=A.TextRole(label(prices,c[1],c[2],0,c[3]),"heading")
        if i>1 then prices.headings[i]:SetJustifyH("RIGHT")end
    end
    for i=1,2 do
        local row=CreateFrame("Frame",nil,prices);row:SetPoint("TOPLEFT",0,-26-(i-1)*48);row:SetSize(340,44);prices.rows[i]=row
        row.name=label(row,"",0,0,145);row.name:SetWordWrap(false)
        row.have=A.TextRole(label(row,"",0,-21,340),"muted")
        row.quantity=label(row,"",150,0,32);row.unit=label(row,"",190,0,65);row.total=label(row,"",263,0,77)
        row.quantity:SetJustifyH("RIGHT");row.unit:SetJustifyH("RIGHT");row.total:SetJustifyH("RIGHT")
    end
    prices.total=A.TextRole(label(prices,"",0,-128,340,26),"heading")
    prices.limits=A.TextRole(label(prices,"",0,-157,340,40),"muted")
    prices.status=label(prices,"",0,-206,340,90)
    v.writBuy.setsLabel=A.TextRole(label(v.writBuy,"Sets",700,-467,45,22),"heading")
    v.writBuy.sets=input(v.writBuy,"1",750,-465,110);v.writBuy.sets:SetMaxLetters(5);v.writBuy.sets:SetNumeric(true)
    v.writBuy.sets:SetScript("OnTextChanged",function()P:CrateSetsChanged(v)end)
    v.writBuy.sets:Hide();v.writBuy.setsLabel:Hide()
    A.HelpTip(v.writBuy.sets,"Crate sets","Each set needs one empty crate plus one chosen filling bundle. Unreserved bags/mail reduce what you need to buy. Change the quantity, then Check prices. Purchases keep the checked price limits; separate auctions need separate clicks.")
    v.writBuy.check=button(v.writBuy,A.ActionText.checkPrices,700,-500,160,function()P:CheckWritPurchase(v)end)
    v.writBuy.buy=button(v.writBuy,A.ActionText.buyNow,870,-500,170,A.BuyCraftMaterials)
    v.writBuy.remainder=button(v.writBuy,"Review remainder",700,-534,160,function()
        local plan=A.craftMaterialOrder
        if plan and plan.priceReview then A.DeclineCraftPriceReview()else A.ReviewCraftRemainder()end
    end)
    v.writBuy.details=button(v.writBuy,"More details",870,-534,170,function()
        v.writDetailsExpanded=not v.writDetailsExpanded;v.detailScroll:SetVerticalScroll(0);A.RefreshProfessions()
    end)
    v.writBuy.buyAll=button(v.writBuy,"Buy all at this price",700,-534,160,A.BuyForgedCrateBatch)
    v.writBuy.buyAll:Hide()
    A.HelpTip(v.writBuy.buyAll,"Buy the lowest-price crate batch","Check prices to enable this button, even when only one crate is available. Buys additional empty crates at the lowest checked price, with no higher-price listings. Separate item auctions need a Buy next click each. Receipts are bought separately at the scribe for 15 Favor per crate.")
    A.HelpTip(v.writBuy.check,"Buy this turn-in","Checks fresh live prices for one writ and the finished items still needed. Old price limits do not apply. Buy now submits the prepared purchase; Buy next continues with the next required item. Price changes require a fresh check. The list stays in place.")
    v.craftDEFilters=A.BuildRecipeRangeEditor(v,"Craft -> DE",function()
        v.craftDEFiltersOpen,v.selected,v.offset=false,nil,0;P:ConfigureView();A.RefreshProfessions()
    end,function()v.craftDEFiltersOpen=false;A.RefreshProfessions()end)
    for i = 1, 8 do
        local x, y = 26 + ((i - 1) % 4) * 258, -490 - math.floor((i - 1) / 4) * 52
        v.fieldLabels[i] = A.TextRole(label(v, "", x - 5, y + 22, 247, 22),"heading"); v.fields[i] = input(v, "", x, y, 230)
        v.fields[i]:SetScript("OnEnterPressed",function(self) self:ClearFocus();A.RefreshProfessions() end)
        v.fields[i]:SetScript("OnTextChanged",function()
            if v.page=="First Aid" and not v.configuring then
                if i==2 then v.firstAidAwaitingLimit=nil end
                local plan=A.craftMaterialOrder
                if plan and plan.firstAid and not A.FirstAidOrderCurrent(plan)then A.StopCraftMaterialOrder()end
                P.status=nil
                A.RefreshProfessions()
            end
        end)
    end
    for i = 1, 5 do
        local index = i
        v.actions[i] = button(v, "", 20 + (i - 1) * 208, -578, 198, function()
            local actions = P:Actions(v); if actions[index] and P:ActionReady(v,index) then actions[index][2]() end
        end)
    end
    v.status = A.TextRole(label(v, "", 20, -616, 1035, 40),"muted")
    buildFirstAid(v)
    P:ConfigureView(); return v
end
function A.RefreshProfessions()
    if A.DeferUIRefresh("Professions") then return end
    local v = A.professionPanel; if not v or not A.FrameVisible(v) then return end
    if v.firstAidLayout and v.page~="First Aid"then P:FirstAidLayout(v,false)end
    if P.craftDECheck and A.Market.sequence ~= P.craftDECheck then
        if not P.craftDECheck.done then P.status = "Selected price check stopped. Saved prices may be partially updated." end
        P.craftDECheck = nil
    end
    local data, meta, preparing = P:PageRows(v); v.data = data or {};v.listPreparing=preparing
    if v.restorePlace then
        if preparing then v.selected=nil
        else v.offset,v.selected=v.restorePlace.offset,v.restorePlace.selected;v.restorePlace=nil end
    end
    A.UpdateListRefreshButton()
    local crates=v.page=="Crates"
    local forged=crates and P:ForgedCrateMode()
    local craftDE,writs,firstAid = v.page == "Craft -> DE",v.page=="Writs" or crates,v.page=="First Aid"
    local comparison=craftDE or firstAid
    local pageSize=P:LayoutView(v)
    local layout=crates and "Crates" or writs and "Writs" or comparison and "DE" or "Normal"
    -- Reposition the shared table only on page changes, not every update.
    if v.craftDELayout ~= layout then
        v.craftDELayout = layout
        v.nameHeading:SetWidth(writs and 235 or comparison and 175 or 290)
        v.amountHeading:ClearAllPoints(); v.amountHeading:SetPoint("TOPLEFT",writs and 295 or comparison and 240 or 340, -152)
        v.amountHeading:SetWidth(writs and 105 or comparison and 100 or 150)
        v.statusHeading:ClearAllPoints(); v.statusHeading:SetPoint("TOPLEFT",writs and 410 or comparison and 355 or 505, -152)
        v.statusHeading:SetWidth(crates and 100 or writs and 65 or comparison and 100 or 165)
        v.profitHeading:ClearAllPoints();v.profitHeading:SetPoint("TOPLEFT",crates and 525 or writs and 490 or 470,-152)
        v.profitHeading:SetWidth(crates and 55 or writs and 90 or 100)
        v.batchHeading:ClearAllPoints();v.batchHeading:SetPoint("TOPLEFT",crates and 585 or writs and 595 or 580,-152)
        v.batchHeading:SetWidth(crates and 85 or 90)
        v.profitHeading:SetShown(comparison or writs)
        v.batchHeading:SetShown(comparison or writs)
        v.amountHeading:SetJustifyH((comparison or writs) and "RIGHT" or "LEFT")
        v.statusHeading:SetJustifyH((comparison or writs) and "RIGHT" or "LEFT")
        v.profitHeading:SetJustifyH("RIGHT");v.batchHeading:SetJustifyH(crates and "CENTER" or writs and "LEFT" or "RIGHT")
        for i, b in ipairs(v.rows) do
            place(b,20,-173-(i-1)*25,650,24)
            b.name:SetWidth(writs and 235 or comparison and 180 or 280)
            b.amount:ClearAllPoints(); b.amount:SetPoint("TOPLEFT",writs and 275 or comparison and 220 or 320, -3); b.amount:SetWidth(writs and 105 or comparison and 100 or 160)
            b.status:ClearAllPoints(); b.status:SetPoint("TOPLEFT",writs and 390 or comparison and 335 or 485, -3); b.status:SetWidth(crates and 100 or writs and 65 or comparison and 100 or 165)
            b.profit:ClearAllPoints();b.profit:SetPoint("TOPLEFT",crates and 505 or writs and 470 or 450,-3)
            b.profit:SetWidth(crates and 55 or writs and 90 or 100)
            b.batch:ClearAllPoints();b.batch:SetPoint("TOPLEFT",crates and 565 or writs and 575 or 560,-3)
            b.profit:SetShown(comparison or writs)
            b.batch:SetShown(comparison or writs)
            b.amount:SetJustifyH((comparison or writs) and "RIGHT" or "LEFT")
            b.status:SetJustifyH((comparison or writs) and "RIGHT" or "LEFT")
            b.profit:SetJustifyH("RIGHT");b.batch:SetJustifyH(crates and "CENTER" or writs and "LEFT" or "RIGHT")
        end
    end
    v.batchHelp:SetShown(craftDE)
    local titles=headings[v.page] or {"Amount / value","Status"}
    v.nameHeading:SetText(crates and "Waylaid crate" or writs and "Craftsman's writ" or firstAid and "First Aid recipe" or "Item / recipe")
    v.amountHeading:SetText(crates and A.ValueText("Crate cost","cost",true) or writs and A.ValueText("Total cost","cost",true) or comparison and A.ValueText("Cost / craft", "cost", true) or titles[1])
    v.statusHeading:SetText(forged and A.ValueText("Favor value*","cost",true) or crates and A.ValueText("Fill cost","cost",true) or firstAid and A.ValueText("Vendor / craft","value",true) or writs and A.ValueText("Rep","positive",true) or craftDE and A.ValueText("Net DE / craft", "value", true) or titles[2])
    v.profitHeading:SetText(forged and A.ValueText("Rep","positive",true) or crates and A.ValueText("Favor","positive",true) or writs and A.ValueText("Cost / rep","cost",true) or A.ValueText("Profit / craft","positive",true))
    v.batchHeading:SetText(forged and A.ValueText("Est. cost/rep","cost",true) or crates and A.ValueText("Cost / favor","cost",true) or firstAid and "Skill" or writs and "Status" or "Odds 1/5/10")
    if writs and not crates and not P:WritSettings().available then v.batchHeading:SetText("Available in")end
    local selectedIndex
    if v.selected then
        local old, replacement = v.selected, nil
        for index, row in ipairs(v.data) do
            if row == old or row.writ and old.writ and row.writ.id==old.writ.id or row.key and old.key and A.Key(row.key) == A.Key(old.key)
                and (row.recipe and tostring(row.recipe.id) or "") == (old.recipe and tostring(old.recipe.id) or "")
                and row.groupName == old.groupName and row.scope == old.scope then replacement,selectedIndex = row,index; break end
        end
        v.selected = replacement
    end
    if writs then P:WritScrollView(v,meta)
    else
    P:ListScrollView(v,pageSize,firstAid)
    end
    v.query:SetShown(firstAid or writs or searchable[v.page]==true);v.searchButton:SetShown(firstAid or writs or searchable[v.page]==true)
    local compact=craftDE or writs
    local toolbar=writs and "Writs" or compact and "DE" or "Normal"
    if v.craftDEToolbar~=toolbar then
        v.craftDEToolbar=toolbar
        v.query:SetWidth(compact and 210 or 345)
        v.query.searchHint:SetWidth(compact and 200 or 335)
        v.searchButton:ClearAllPoints();v.searchButton:SetPoint("TOPLEFT",compact and 250 or 390,-116);v.searchButton:SetWidth(compact and 80 or 100)
        v.modeButton:ClearAllPoints();v.modeButton:SetPoint("TOPLEFT",compact and 345 or 510,-116)
        v.options:ClearAllPoints();v.options:SetPoint("TOPLEFT",writs and 955 or compact and 710 or 700,-116);v.options:SetWidth(writs and 90 or compact and 130 or 140)
    end
    v.professionFilter:SetShown(compact);v.professionFilter:SetEnabled(not A.Market.pending)
    v.professionFilter:SetText(crates and (P:CrateSettings().tier or "All tiers") or (writs and P:WritSettings().profession or not writs and P:CraftDEProfession()) or "All professions")
    v.writDestination:SetShown(writs and not crates)
    v.writTier:SetShown(writs and not crates)
    if writs and not crates then
        v.writTier:SetText(P:WritTierLabel(P:WritSettings().tier))
        v.writTier:SetEnabled(not A.Market.pending and not A.Market:Busy() and not A.Scanner:Busy())
    end
    v.crateFill:SetShown(crates and not forged)
    v.cratePurpose:SetShown(crates);v.crateConversion:SetShown(forged)
    if crates then
        v.cratePurpose:SetText(forged and "Forged reputation" or "Earn Merchant's Favor")
        v.cratePurpose:SetEnabled(not A.Market.pending and not A.Market:Busy() and not A.Scanner:Busy())
    end
    if crates then
        local fill=P:CrateSelectedFill(v.selected)
        v.crateFill:SetText(fill and (fill.quantity.." x "..fill.name) or "Select a crate")
        v.crateFill:SetEnabled(fill~=nil and not A.Market.pending and not A.Market:Busy() and not A.Scanner:Busy())
    end
    if writs and not crates then
        v.writDestination:SetEnabled(not A.Market.pending and not A.Market:Busy() and not A.Scanner:Busy())
        A.UpdateText(v.writDestination,P:WritDestinationLabel())
    end
    local average=v.writAverage;local grouped=writs and not crates and P:WritSettings().available and (P:WritSettings().sort=="Destination" or P:WritSettings().sort=="DestinationCost")
    average:SetShown(grouped)
    if grouped then
        local o=P:WritSettings();local busy=A.Market.pending or A.Market:Busy() or A.Scanner:Busy()
        if average.state~=A.FeatureState() or average.saved~=o.averageCount then
            average.state,average.saved,average.error=A.FeatureState(),o.averageCount,nil;average.count:SetText(o.averageCount)
        end
        average.count:SetEnabled(not busy);average.apply:SetEnabled(not busy)
        A.UpdateText(average.note,average.error and A.WarningText(average.error) or "writs / destination; priced and available only")
    end
    v.importRecipes:SetShown(firstAid or v.page=="Recipes");v.importRecipes:SetEnabled(not A.Market.pending and not P.importJob)
    v.levelFilters:SetShown(craftDE);v.levelFilters:SetEnabled(not A.Market.pending)
    local ranges=P:CraftDEFilters()
    local limited=ranges.mySkills or ranges.levelMin>0 or ranges.levelMax>0 or ranges.skillMin>0 or ranges.skillMax>0
    v.levelFilters:SetText(limited and "Level / skill *" or "Level / skill")
    local filterOpen=craftDE and v.craftDEFiltersOpen
    v.craftDEFilters:SetShown(filterOpen==true);v.detailScroll:SetShown(not filterOpen)
    v.craftDEFilters.myLevel:SetEnabled(not A.Market.pending and P.Whole(P.Call(UnitLevel,"player"),1,1000))
    v.craftDEFilters.apply:SetEnabled(not A.Market.pending)
    A.UpdateRecipeSkillMode(v.craftDEFilters)
    v.options:SetShown(not firstAid);v.options:SetEnabled(not A.Market.pending)
    if firstAid then
        local busy=A.Market.pending or A.Market:Busy() or A.Scanner:Busy()
        local plan=A.craftMaterialOrder
        busy=busy or plan and plan.priceReview and A.FirstAidOrderCurrent(plan)
        v.fields[1]:SetEnabled(not busy);v.fields[2]:SetEnabled(not busy)
    else v.fields[1]:SetEnabled(true);v.fields[2]:SetEnabled(true)end
    v.empty:SetShown(#v.data==0);A.UpdateText(v.empty,craftDE and P:RecipeEmptyText(meta,preparing)
        or preparing and "Reading saved prices..." or crates and "No crates match this view. Clear the search or tier filter." or writs and "No writs match this view.\nClear search / profession / difficulty / destination, or use Options to show completed and locked writs." or emptyHelp[v.page] or "No entries yet.")
    if writs and not crates and not P:WritSettings().available and not preparing then
        A.UpdateText(v.empty,"No completed or locked writs match this view.\nOptions > Only available today returns to the available list.")
    end
    A.RefreshProfessionNavigation(v,v.page)
    for page,b in pairs(v.commerceTabs)do
        b:SetShown(writs);b:SetEnabled(page~=v.page and not A.Market.pending and not A.Market:Busy())
        b:GetFontString():SetTextColor(page==v.page and .53 or .9,page==v.page and .8 or .9,page==v.page and .7 or .9)
    end
    v.modeButton:SetShown(firstAid or v.page == "Recipes" or compact); v.modeButton:SetEnabled(not A.Market.pending)
    v.modeButton:SetText(crates and (P:CrateSettings().sort=="Total" and "Lowest total" or forged and "Est. cost / rep" or "Cost / favor") or firstAid and P:FirstAidMode() or writs and (P:WritSettings().sort=="Rep" and "Lowest cost / rep" or P:WritSettings().sort=="Destination" and "By destination" or P:WritSettings().sort=="DestinationCost" and "Cheapest locations" or "Lowest total") or craftDE and (v.craftDEMode or "All recipes") or (v.mode or "All") .. " recipes")
    for i, b in ipairs(v.rows) do
        local entry=i<=pageSize and (v.writDisplay or v.data)[v.offset+i] or nil
        local group=entry and entry.writGroup;local row=not group and entry or nil
        b.data,b.writGroup=row,group;b:SetShown(entry~=nil);b:EnableMouseWheel(true)
        b.groupTitle:SetShown(group~=nil);b.groupAverage:SetShown(group~=nil);b.groupBackground:SetShown(group~=nil)
        for _,cell in ipairs({b.icon,b.name,b.amount,b.status})do cell:SetShown(not group)end
        b.profit:SetShown(not group and (comparison or writs));b.batch:SetShown(not group and (comparison or writs))
        if group then
            A.UpdateText(b.groupTitle,A.ValueText(group.name..(entry.continued and " (cont.)" or ""),"value",true))
            A.UpdateText(b.groupAverage,P:WritGroupAverage(group));A.SelectReadableRow(b,false)
        end
        if row then
            local icon = row.key and row.key.itemID > 0 and P.Call((C_Item or {}).GetItemIconByID or GetItemIcon, row.key.itemID)
            b.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            local access = craftDE and row.craftAccess
            local tag = access and A.ValueText(access.currentRecipe and "You: " or next(access.alts) and "Alt: " or "Request: ",
                access.currentRecipe and "positive" or next(access.alts) and "value" or "warning",true) or ""
            A.UpdateText(b.name,tag .. (row.favorite and "|cffffd65a* |r" or "") .. A.ItemLabel(row,row.name))
            local value, state = row.quantity or "", row.status or ""
            if v.page == "Recipes" then value, state = row.profession or "", row.status
            elseif crates then
                value,state=A.MoneyText(row.crateCost,"cost"),A.MoneyText(row.forged and row.receiptValue and math.ceil(row.receiptValue) or not row.forged and row.fillCost or nil,"cost")
                A.UpdateText(b.profit,A.ValueText(row.forged and "50" or row.crate.favor and tostring(row.crate.favor) or "?","positive",row.forged or row.crate.favor~=nil))
                A.UpdateText(b.batch,A.MoneyText(row.perRep and math.ceil(row.perRep),"cost"))
            elseif writs then
                value,state=A.MoneyText(row.total,"cost"),A.ValueText(tostring(row.rep),"positive",true)
                A.UpdateText(b.profit,A.MoneyText(row.perRep and math.ceil(row.perRep),"cost"))
                local status=row.done and "Done" or not row.eligible and ("Lvl "..row.writ.minLevel) or row.total==nil and "No price" or row.active and "Active" or row.route=="Owned item" and "Owned" or row.route=="Buy item" and "Buy" or "Craft"
                A.UpdateText(b.batch,A.ValueText(status,row.eligible and row.total~=nil and "positive" or "warning",true))
            elseif firstAid then
                value,state=A.MoneyText(row.cost,"cost"),A.MoneyText(row.vendorProceeds,"value")
                A.UpdateText(b.profit,A.ProfitText(money(row.profit),row.profit))
                A.UpdateText(b.batch,A.ValueText(row.known and "Known" or tostring(row.requiredSkill or "?"),row.known and "positive" or "warning",true))
            elseif craftDE then
                value, state = A.ValueText(money(row.cost), "cost", row.cost), A.ValueText(money(row.deNet), "value", row.deNet)
                A.UpdateText(b.profit,A.ProfitText(money(row.deProfit), row.deProfit))
                A.UpdateText(b.batch,P:CraftDEBatchCell(row, true))
            elseif v.page == "Materials" then value, state = "Need " .. row.quantity,
                A.ValueText("Missing " .. row.missing, row.missing > 0 and "warning" or "muted", true) .. " / " .. (row.source and row.source.method or "Stock")
            elseif v.page == "Restock" then value = "Queue " .. row.quantity
            elseif v.page == "Cooldowns" then value = row.character
            elseif v.page == "Leveling" then value, state = A.ValueText(money(row.costPerPoint), "cost", row.costPerPoint), row.crafts .. " projected casts"
            elseif v.page == "Sales" then value, state = A.ProfitText(money(row.profit), row.profit), row.method or (row.metrics.sold .. " sold / 30d")
            elseif v.page == "Groups" then value, state = row.groupName or "Assign item", row.group and ("Cap " .. row.group.cap) or ""
            elseif v.page == "Transfers" then state = row.recipient or "Unknown crafter"
            elseif v.page == "Gathering" then value, state = row.quantity, A.ValueText(money(row.value), "value", row.value) end
            A.UpdateText(b.amount,tostring(value)); A.UpdateText(b.status,state)
            A.SelectReadableRow(b,v.selected == row or v.selected and v.selected.recipe and v.selected.recipe == row.recipe)
        end
    end
    local countText = #v.data .. " entries"
    if firstAid then countText=#v.data.." recipes | "..(meta and meta.profitable or 0).." profitable | "..(meta and meta.missing or 0).." unpriced"..(preparing and " | Updating..." or "")end
    if writs then countText=#v.data.." / "..#A.Writs.." writs | "..(meta and meta.missing or 0).." unpriced"..(preparing and " | Updating saved costs..." or "")end
    if writs and not crates then countText=#v.data..(P:WritSettings().available and " available today" or " completed / locked").." | "..(meta and meta.missing or 0).." unpriced"..(preparing and " | Updating saved costs..." or "")end
    if crates then countText=#v.data.." / "..#A.Crates.." crates | "..(meta and meta.missing or 0).." unpriced | "..(meta and meta.unknownReward or 0).." rewards unknown"..(preparing and " | Updating..." or "")end
    if forged then countText=#v.data.." / "..#A.Crates.." crates | *15 Favor valued at saved filling cost | "..(meta and meta.missing or 0).." unpriced"..(preparing and " | Updating..." or "")end
    if craftDE then
        local priced = meta and meta.priced or #v.data
        countText = (priced > #v.data and not preparing and "Top " .. #v.data .. " of " .. priced or tostring(#v.data)) .. " priced recipes"
        if limited then countText=countText.." | "..P:CraftDEFilterText(ranges) end
    end
    A.UpdateText(v.count,countText .. ((v.page == "Sales" and meta == true or craftDE and preparing) and " | Checking saved prices..." or ""))
    P:RefreshWritPurchase(v)
    A.SetItemIcon(v.detailIcon,not filterOpen and v.selected or nil)
    A.UpdateText(v.detailTitle,filterOpen and "Level / skill filters" or v.selected and A.ItemLabel(v.selected,v.selected.name) or v.page)
    local detailText=(writs and not v.writDetailsExpanded or firstAid and not v.firstAidExpanded) and "" or P:Detail(v.selected,v)
    if v.detail:GetText()~=detailText then
        A.UpdateText(v.detail,detailText)
        local detailHeight=math.max(600,(v.detail:GetStringHeight() or 0)+16)
        v.detail:SetHeight(detailHeight);v.detailBody:SetHeight(detailHeight)
    end
    if firstAid and v.firstAidAwaitingLimit and v.selected and v.fields[2]:GetText()=="" then
        local limit=P:FirstAidBuyLimit(v.selected)
        local price=v.selected.materials[1] and v.selected.materials[1].price
        if limit and price and price>0 then
            v.configuring=true;v.fields[2]:SetText(A.PlainMoney(math.min(limit,math.max(1,math.floor(price+20)))))
            v.configuring=false;v.firstAidAwaitingLimit=nil
        end
    end
    local actions = P:Actions(v)
    local slot=0;local visibleActions=primaryActions[v.page]
    for i,b in ipairs(v.actions) do
        local visible=actions[i]~=nil and (visibleActions and visibleActions[i]==true
            or v.page=="Recipes" and i==4 and v.advancedPages and v.advancedPages.Recipes)
        if craftDE and i == 4 and v.selected and not P:OwnDECraft(v.selected) then visible = false end
        b:SetShown(visible);b:SetEnabled(P:ActionReady(v,i))
        local dropdown=v.page=="Sales" and i==2
        if dropdown then A.MarkDropdown(b,true)end
        if b.faDropdown then b.faDropdown:SetShown(dropdown)end
        if actions[i] then b:SetText(actions[i][1]) end
        if visible then
            if not firstAid and (b.faActionSlot~=slot or b.faActionExtra~=v.formExtra) then
                b:ClearAllPoints();b:SetPoint("TOPLEFT",20+slot*208,-578-(v.formExtra or 0));b:SetWidth(198)
                b.faActionSlot,b.faActionExtra=slot,v.formExtra
            end
            slot=slot+1
        end
    end
    local text = P.status or "Saved recipes and prices"
    if firstAid and not P.status then text=P:FirstAidBuyStatus(v)end
    if writs and not P.status then text=preparing and "Comparing writs locally using saved prices..." or "Each row is one independent turn-in. Base reputation; cost before Coin Pouch reward. "..(P:WritSettings().owned and "Unreserved bag items included." or "Bag credit off.")end
    if craftDE and not P.status then
        text = preparing and "Calculating locally from saved prices. No auction queries."
            or ((meta and meta.recipes or 0) .. " recipes | " .. A.ProfitText((meta and meta.profitable or 0) .. " profitable", meta and meta.profitable or 0) .. " | "
                .. A.ValueText((meta and meta.missing or 0) .. " missing prices / filtered", meta and meta.missing > 0 and "warning" or "muted", true)
                .. " | " .. (meta and meta.fullCatalogue and "Built-in catalogue + imports" or "Imports only; built-in catalogue unavailable"))
        if not preparing and meta and (meta.rangeFiltered or 0)>0 then text=text.." | "..meta.rangeFiltered.." outside limits" end
        if not preparing and meta and (meta.requirementsMissing or 0)>0 then text=text.." | "..A.ValueText(meta.requirementsMissing.." unknown requirements","warning",true) end
    end
    if P.importJob then text = A.craftingStatus end
    if not P.status and v.page == "Materials" then local plan = P:QueuePlan(); text = "Source mode: " .. (P:State().sourceMode or "Best") .. " | " .. A.ValueText("Material plan: " .. money(plan.cost), "cost", plan.cost) .. ". " .. (plan.estimated and "Includes estimated quotes. " or "") .. "Owned materials retain value; queued outputs are pending." end
    if not P.status and not P.importJob and v.page == "Recipes" then text = "Import an open profession to update learned recipes." end
    if not P.status and v.page == "Gathering" and type(meta) == "table" then text = A.ValueText("Collected " .. money(meta.total), "value", meta.total) .. " | " .. A.ValueText(money(meta.rate) .. "/hour", "value", meta.rate) .. " | " .. math.floor(meta.elapsed / 60) .. " min | " .. A.ValueText(meta.unknown .. " unpriced units", meta.unknown > 0 and "warning" or "muted", true) end
    v.status:SetShown(not writs);A.UpdateText(v.status,text)
    P:RefreshFirstAidUI(v,meta,preparing)
    P:UpdateWritCountdown(v)
end
function A.RefreshCraftDEBatchCells()
    local v = A.professionPanel
    if not A.CraftDEVisible() then return end
    for _, display in ipairs(v.rows) do
        if display:IsShown() and display.data then display.batch:SetText(P:CraftDEBatchCell(display.data, false)) end
    end
    if v.selected then A.UpdateText(v.detail,P:Detail(v.selected, v)) end
end
function A.OpenCraftingProfits()
    if A.Market.pending then A.Market:Status("Finish the current transaction before changing views.");return end
    if not A.ahOpen and not A.suiteDetached and not A.WindowState("auction").detached then
        P.status="Open the auction house, or pop out its window, to use the crafting profit view."
        P.craftNavigationMessage=P.status
        A.RefreshProfessions();return
    end
    if P.craftNavigationMessage and P.status==P.craftNavigationMessage then P.status=nil end
    P.craftNavigationMessage=nil
    A.OpenSuite("Crafting")
    if A.professionHost then A.professionHost:Hide() end
end
function A.OpenProfessions(page, item)
    A.CloseActionMenu()
    if not page then page=A.LastProfessionPage() or "Crafting" end
    if page=="Enchanting" then page=A.enchantingPage or "Disenchant" end
    if not page and A.suite and A.suite.tab=="Disenchant" then page="Disenchant" end
    if page=="Crafting" then A.OpenCraftingProfits();return end
    if A.Market.pending then A.Market:Status("Finish the current transaction before changing views."); return end
    if page=="Disenchant" then
        A.OpenSuite("Disenchant")
        if A.professionHost and A.suite and A.suite:IsShown() then A.professionHost:Hide() end
        return
    end
    if (A.ahOpen or A.suiteDetached) and P.craftNavigationMessage then
        if P.status==P.craftNavigationMessage then P.status=nil end
        P.craftNavigationMessage=nil
    end
    if A.ahOpen or A.suiteDetached and A.suite then
        A.BuildSuite(); A.OpenSuite("Profession")
        if not A.professionPanel then A.BuildProfessionPanel(A.suite.panels.Profession) end
        A.ParentCanvas(A.professionPanel, A.suite.panels.Profession); A.professionPanel:ClearAllPoints(); A.professionPanel:SetPoint("TOPLEFT", A.suite.panels.Profession, "TOPLEFT", 0, 0)
        if A.professionHost then A.professionHost:Hide() end
    else
        if not A.professionHost then
            A.professionHost = A.CreateFloatingWindow("professions", "ForeverProfessionsWindow", "Shadow Wizard Money Gang | Professions",
                function() A.professionHost:Hide() end,
                function() if A.ahOpen then A.OpenProfessions() else A.Print("Open the auction house before docking professions.") end end)
            A.RefreshSurface()
        end
        A.professionHost:Show(); A.FocusFloatingWindow(A.professionHost, true)
        if not A.professionPanel then A.BuildProfessionPanel(A.professionHost.body) end
        A.BindFloatingCanvas(A.professionHost, A.professionPanel)
    end
    A.LayoutProfessions()
    A.professionPanel:Show(); if item then A.professionPanel.groupItem = item end
    if page then P:SelectPage(page) else A.RefreshProfessions() end
end
function A.BuildProfessionLinks(f)
    A.RegisterSuiteBuilder(f,"Crafting",function()
        local nav=CreateFrame("Frame",nil,f.panels.Crafting);nav:SetAllPoints(f.panels.Crafting)
        nav.page="Crafting";f.craftNavigation=nav
        A.BuildProfessionNavigation(nav,A.OpenProfessions)
        A.RefreshCraftingNavigation()
    end)
    A.RegisterSuiteBuilder(f,"Disenchant",function()
        local nav=CreateFrame("Frame",nil,f.panels.Disenchant);nav:SetAllPoints(f.panels.Disenchant)
        f.deNavigation=nav
        A.BuildProfessionNavigation(nav,A.OpenProfessions)
        A.RefreshProfessionNavigation(nav,"Disenchant")
    end)
    A.RegisterSuiteBuilder(f,"Selling",function()
    f.sellGroupLink = button(f.sellAdvanced, "Selling groups", 580, -607, 135, function() A.OpenProfessions("Groups", f.selected) end)
    end)
end

function A.RefreshCraftingNavigation()
    local nav=A.suite and A.suite.craftNavigation;if not nav then return end
    A.RefreshProfessionNavigation(nav,"Crafting")
end
