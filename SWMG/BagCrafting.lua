local _, A = ...
local P = A.Profession

-- Crafting consumes an item ID, while the market inventory separates variants.
local function carriedItems(snapshot)
    local items = {}
    for key, count in pairs(snapshot and snapshot.counts or {}) do
        local id = tonumber(key:match("^(%d+):"))
        if id then items[id] = (items[id] or 0) + count end
    end
    return items
end

local function bagCapacity(recipe, items)
    if recipe.incomplete or recipe.service or not recipe.itemID or not recipe.reagents then return 0 end
    local required, maximum = {}, nil
    for _, mat in ipairs(recipe.reagents) do
        if not mat.id or not P.Whole(mat.quantity, 1, 100000) or not items[mat.id] then return 0 end
        required[mat.id] = (required[mat.id] or 0) + mat.quantity
    end
    for id, quantity in pairs(required) do
        local count = math.floor(items[id] / quantity)
        maximum = math.min(maximum or count, count)
    end
    return maximum or 0
end

local function cooldownCapacity(maximum, cooldown)
    if not cooldown or not cooldown.hasCooldown then return maximum end
    local charges = cooldown.charges or 0
    if cooldown.readyAt <= time() then charges = math.max(1, charges) end
    return math.min(maximum, charges)
end

local cache
local function recipesFromBags()
    local state, scope = P:State(), A.Market.scope
    local profession = state.filters.craftProfession
    if cache and cache.state == state and cache.scope == scope and cache.profession == profession
        and cache.inventory == A.inventoryRevision and cache.recipes == A.recipeRevision
        and cache.revision == P.revision and (not cache.expires or cache.expires > time()) then return cache end
    local saved = A.db.inventory and A.db.inventory[scope]
    local items = carriedItems(saved and saved.bags or A.BagSnapshot(false, true))
    local professions, seen = A.OwnCraftingProfessions(), {}
    cache = {state=state, scope=scope, profession=profession, inventory=A.inventoryRevision,
        recipes=A.recipeRevision, revision=P.revision, rows={}, index={}}
    for _, r in pairs(state.recipes) do
        if (not profession or r.profession == profession) and A.ActiveCraftRecipe(r, professions) then
            local available = bagCapacity(r, items)
            if available > 0 then
                local cd = state.cooldowns[tostring(r.id)]
                available = cooldownCapacity(available, cd)
                if cd and cd.readyAt > time() then cache.expires = math.min(cache.expires or cd.readyAt, cd.readyAt) end
                local key = tostring(P.RecipeSpellID(r) or r.id)
                if available > 0 and not seen[key] then
                    seen[key] = true
                    cache.rows[#cache.rows+1] = {recipe=r, count=available, key=key}
                end
            end
        end
    end
    table.sort(cache.rows, function(a, b)
        local left, right = a.recipe.name or "", b.recipe.name or ""
        if left == right then return a.key < b.key end
        return left < right
    end)
    for i, row in ipairs(cache.rows) do cache.index[row.key] = i end
    return cache
end

-- The book can import new recipe objects, names and counts in several passes.
-- Keep the displayed slots separate from the alphabetically sorted cache.
local function displayRows(current, previous, selected, waiting)
    local rows, seen = {}, {}
    if previous and #previous > 0 then
        for _, old in ipairs(previous) do
            local fresh = current.rows[current.index[old.key]]
            if fresh then
                rows[#rows+1] = fresh
            elseif waiting then
                -- Never slide another Craft button into a temporarily empty slot.
                rows[#rows+1] = {key=old.key, recipe=old.recipe, count=0}
            end
            seen[old.key] = true
        end
    elseif current.index[selected] then
        rows[1] = current.rows[current.index[selected]]
        seen[selected] = true
    end
    for _, row in ipairs(current.rows) do
        if not seen[row.key] then rows[#rows+1] = row end
    end
    return rows
end

-- Resolve the current legacy index at click time. Collapsing a category or
-- changing a filter can put a different recipe at its imported index.
local function legacyRecipe(r)
    local expected = P.RecipeSpellID(r)
    for i = 1, P.Call(GetNumTradeSkills) or 0 do
        local name, kind, count = P.Call(GetTradeSkillInfo, i)
        if kind and kind ~= "header" and kind ~= "subheader" and kind ~= "unlearned" and kind ~= "unavailable" then
            local link = P.Call(GetTradeSkillRecipeLink, i)
            local id = link and tonumber(link:match("enchant:(%d+)") or link:match("spell:(%d+)"))
            if link == r.id or (expected and id == expected)
                or (not link and (P.Call(GetTradeSkillItemLink, i) == r.id or name == r.id)) then
                return i, count
            end
        end
    end
end

local function bookReady(r, api)
    local name, id = A.CurrentCraftingProfession()
    return (name and name == r.profession or id and id == r.professionID)
        and (P.recipeWindowOpen or P.Call(api.IsTradeSkillReady) or TradeSkillFrame and TradeSkillFrame:IsShown())
        and A.CanReadOwnRecipes()
end

local function startCraft(v, row, quantity, all)
    local r = P:KnownRecipe(row.recipe.id)
    if not r or r.itemID ~= row.recipe.itemID or not A.ActiveCraftRecipe(r, A.OwnCraftingProfessions()) then
        return "This character no longer knows that recipe."
    end
    if InCombatLockdown() or P.Call(UnitCastingInfo, "player") or P.Call(UnitChannelInfo, "player") then
        return "Finish the current cast or leave combat, then click Craft."
    end
    if A.Market.pending then return "Finish the current purchase before crafting." end
    if not A.CanReadOwnRecipes() then return "Open your own profession and wait for its recipes to load." end
    local api = C_TradeSkillUI or {}
    if not bookReady(r, api) then
        -- OpenTradeSkill can refresh the suite before it returns.
        v.waiting = true
        v.retry:SetText("Click again when "..(r.profession or "your profession").." is ready.")
        local info = P:State().professionInfo[r.profession]
        local id = r.professionID or info and info.id
        if not (id and type(api.OpenTradeSkill) == "function" and pcall(api.OpenTradeSkill, id)) then
            v.retry:SetText("Open "..(r.profession or "your profession").." and click again.")
        end
        if not bookReady(r, api) then return end
    end
    local maximum = bagCapacity(r, carriedItems(A.BagSnapshot(false, true)))
    local id, fn, available = P.RecipeSpellID(r), api.CraftRecipe, nil
    local info = id and P.Call(api.GetRecipeInfo, id)
    if type(info) == "table" and type(fn) == "function" then
        if info.learned ~= true then return "This recipe is unavailable in your open profession." end
        if info.disabled then return info.disabledReason or "This recipe cannot be crafted here." end
        available = P.Call(api.GetCraftableCount, id) or info.numAvailable
        local seconds, _, charges = P.Call(api.GetRecipeCooldown, id)
        if type(seconds) == "number" and seconds > 0 and (charges or 0) < 1 then return "This recipe is on cooldown." end
        if type(charges) == "number" and charges > 0 then maximum = math.min(maximum, charges) end
    elseif type(DoTradeSkill) == "function" then
        id, available = legacyRecipe(r)
        if not id then return "Show this recipe in your profession window, then try again." end
        if (P.Call(GetTradeSkillCooldown, id) or 0) > 0 then return "This recipe is on cooldown." end
        fn = DoTradeSkill
    else return "This recipe is unavailable in your open profession." end
    if type(available) == "number" and available >= 0 then maximum = math.min(maximum, available) end
    maximum = math.min(maximum, row.count)
    if maximum < 1 then return "Cannot craft here. Check your bags, tools and crafting station." end
    quantity = all and maximum or tonumber(quantity)
    if not P.Whole(quantity, 1, maximum) then return "Enter a whole number from 1 to "..maximum.."." end
    if not P:RequestCraftBatch(r,quantity,fn,id) then
        return "WoW could not start this craft. Check your profession window."
    end
    v.waiting = nil
    return "Requested "..quantity.." × "..(r.name or "recipe").."."
end

local STEP = 26

local function button(parent, caption, x, width, action)
    local b = A.CreateActionButton(parent)
    b:SetPoint("TOPLEFT", x, 0); b:SetSize(width, 23); b:SetText(caption); b:SetScript("OnClick", action)
    return b
end

local function textField(parent, x, width)
    local text = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("TOPLEFT", x, 0); text:SetSize(width, 23); text:SetJustifyH("LEFT")
    text:SetWordWrap(false); A.Style(text, "Font")
    return text
end

local function createRow(v)
    local line = CreateFrame("Frame", nil, v.content)
    line:SetSize(367, STEP)
    line.icon = A.CreateItemIcon(line, 20)
    line.icon:ClearAllPoints(); line.icon:SetPoint("TOPLEFT", 0, -2)
    line.name = textField(line, 25, 120); A.SingleLineItemCell(line.name)
    line.count = textField(line, 146, 43); line.count:SetJustifyH("RIGHT")
    line.qty = A.CreateTextField(line); line.qty:SetPoint("TOPLEFT", 195, 0); line.qty:SetSize(39,23)
    line.qty:SetNumeric(true); line.qty:SetMaxLetters(6); line.qty:SetAutoFocus(false)
    line.qty:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    line.qty:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    local function submit(b, all)
        local pressed = b.pressedKey
        b.pressedKey = nil
        if not line.data or line.data.count < 1 or (pressed and pressed ~= line.data.key) then return end
        local message = startCraft(v, line.data, line.qty:GetText(), all)
        line.qty:ClearFocus()
        v.message = message
        A.RefreshBagCrafting(A.suite)
    end
    local function remember(b) b.pressedKey = line.data and line.data.key end
    line.craft = button(line, "Craft", 239, 53, function() submit(line.craft, false) end)
    line.all = button(line, "Craft all", 297, 70, function() submit(line.all, true) end)
    line.craft:SetScript("OnMouseDown", remember)
    line.all:SetScript("OnMouseDown", remember)
    line.qty:SetScript("OnTextChanged", function(self)
        if line.data then
            v.amounts[line.data.key] = self:GetText()
            line.craft:SetEnabled(not A.Market.pending and P.Whole(tonumber(self:GetText()), 1, line.data.count))
        end
    end)
    line:EnableMouse(true)
    A.HelpTip(line, function() return line.data and line.data.recipe.name or "From bags" end, function()
        local entry = line.data
        if not entry then return "" end
        if entry.count == 0 then return "This recipe is currently unavailable." end
        local yield = entry.recipe.minimumOutput or 1
        return entry.count.." crafts from carried materials"..(yield > 1 and (" (at least "..entry.count*yield.." items)") or "").."."
    end)
    A.HelpTip(line.qty, "Number of crafts", "Enter how many times to make this recipe.")
    return line
end

local function render(v, offset)
    local rows = v.rows
    local height = v.height
    local step=STEP
    local extent = v.header + (#rows>0 and #rows*step or 38)
    v.content:SetHeight(math.max(height, extent))
    v.offset = math.max(0, math.min(offset, extent-height))
    v.scroll:SetVerticalScroll(v.offset)
    v.up:SetEnabled(v.offset>0); v.down:SetEnabled(v.offset+height<extent)
    v.empty:SetShown(#rows == 0)
    v.empty:ClearAllPoints(); v.empty:SetPoint("TOPLEFT", 0, -v.header)
    local first = math.max(1, math.floor((v.offset-v.header)/step)+1)
    local last = math.min(#rows, math.ceil((v.offset+height-v.header)/step))
    for i=1, math.max(#v.lines,last-first+1) do
        local index = first+i-1
        local line = v.lines[i] or createRow(v); v.lines[i] = line
        local entry = index <= last and rows[index] or nil
        local previous = line.data
        line.data = entry
        if not previous or not entry or previous.key ~= entry.key or line.owner ~= v.state then
            line.qty:ClearFocus(); line.owner = v.state
            if entry then line.qty:SetText(v.amounts[entry.key] or "1") end
        end
        line:SetShown(entry ~= nil)
        if entry then
            if line.pitch~=step then
                line.pitch=step;line:SetHeight(step);line.name:SetHeight(step)
                local y=-math.floor((step-23)/2)
                for _,entry in ipairs({{line.icon,0,y-1},{line.count,146,y},{line.qty,195,y},{line.craft,239,y},{line.all,297,y}}) do
                    entry[1]:ClearAllPoints();entry[1]:SetPoint("TOPLEFT",entry[2],entry[3])
                end
            end
            line:ClearAllPoints(); line:SetPoint("TOPLEFT", 0, -v.header-(index-1)*step)
            local recipe = entry.recipe
            A.SetItemIcon(line.icon, recipe.key and recipe or {key=A.BasicKey(recipe.itemID),link=recipe.link})
            A.UpdateText(line.name, A.ItemLabel(recipe,recipe.name))
            A.UpdateText(line.count, entry.count > 0 and A.ValueText("×"..entry.count,"positive",entry.count) or "--")
            A.FitItemName(line.name,line.count,120)
            line.craft:SetEnabled(not A.Market.pending and P.Whole(tonumber(line.qty:GetText()),1,entry.count))
            line.all:SetEnabled(not A.Market.pending and entry.count > 0)
        end
    end
end

local function parentAt(widget,parent,anchor,point,offset)
    widget:SetParent(parent); widget:ClearAllPoints(); widget:SetPoint("TOPLEFT",anchor,point,0,offset)
end

function A.RefreshBagCrafting(f)
    local v = f.bagCrafts
    if not v then return end
    local pane, materials = f.itemPane, f.craftMaterials
    local layout = f.tab == "Crafting" and not A.RecipeDiscovery() and not f.craftRangeOpen
        and not (f.craftRecipeSettings and f.craftRecipeSettings:IsShown())
    if layout ~= v.layout then
        pane.history:SetWidth(layout and 132 or 165)
        pane.marketToggle:ClearAllPoints()
        pane.marketToggle:SetPoint("TOPLEFT", layout and 139 or 185, -337)
        pane.marketToggle:SetWidth(layout and 134 or 165)
        v.toggle:SetShown(layout); v.layout = layout
    end
    local open = layout and A.ViewChoice("craftFromBags",false)
    v.toggle:SetChecked(open == true); v.frame:SetShown(open == true)
    local summary = open and not f.craftMarketView and f.selected ~= nil
    if summary then
        if materials.batchSummary:GetParent() ~= v.content then
            parentAt(materials.batchSummary,v.content,v.content,"TOPLEFT",0)
            materials.batchSummary:SetWidth(365)
        end
    elseif materials.batchSummary:GetParent() == v.content then
        parentAt(materials.batchSummary,materials,pane.history,"BOTTOMLEFT",-6)
        materials.batchSummary:SetWidth(390)
    end
    -- Long shopping quotes normally follow the batch estimate. Scroll both
    -- together above the recipes so neither can cover the craft buttons.
    local statusParent = summary and materials.purchaseProgress.statusOffset == -5 and v.content or materials
    if materials.status:GetParent() ~= statusParent then
        materials.status:SetParent(statusParent)
        materials.status:SetWidth(statusParent == v.content and 365 or 390)
    end
    if not open then
        v.rows,v.waiting,v.lastSelection,v.message,v.due,v.offset = nil,nil,nil,nil,nil,0
        return
    end
    local estimateHeight = summary and 57 or 0
    if statusParent == v.content then estimateHeight = estimateHeight+68 end
    local current = recipesFromBags()
    local selected = f.selected and f.selected.recipe
    -- The profit list may clear and restore its selection during the import.
    local key = selected and tostring(P.RecipeSpellID(selected) or selected.id) or (v.waiting and v.lastSelection)
    local changed = current.state ~= v.state or current.scope ~= v.scope
    if changed or current.profession ~= v.profession or v.marketView ~= f.craftMarketView
        or key ~= v.lastSelection then
        v.rows,v.waiting,v.message,v.offset = nil,nil,nil,0
        if changed then v.amounts={} end
    end
    -- Reserve the previous summary space and use the heading for the retry
    -- hint so the bottom button stays under the cursor even at minimum height.
    if v.waiting then estimateHeight = math.max(estimateHeight, v.header - 20) end
    if not v.rows or current ~= v.catalogue or v.heldSlots ~= v.waiting then
        v.rows = displayRows(current, v.rows, key, v.waiting)
        v.heldSlots = v.waiting
    end
    v.catalogue,v.state,v.profession,v.lastSelection = current,current.state,current.profession,key
    v.scope,v.marketView = current.scope,f.craftMarketView
    v.due = current.expires
    v.headings:SetShown(#v.rows > 0 and not v.waiting)
    v.headings:ClearAllPoints(); v.headings:SetPoint("TOPLEFT",0,-estimateHeight)
    v.retry:SetShown(v.waiting == true)
    v.retry:ClearAllPoints(); v.retry:SetPoint("TOPLEFT",0,-estimateHeight)
    v.header = estimateHeight + (#v.rows > 0 and 20 or 0)
    v.height = 115+A.CanvasExtraHeight(f)-(v.message and 23 or 0)
    v.scroll:SetHeight(v.height)
    v.feedback:SetShown(v.message ~= nil); A.UpdateText(v.feedback,v.message or "")
    render(v,v.offset or 0)
end

function A.BuildBagCrafting(f,parent)
    local v = {lines={},amounts={},offset=0}
    f.bagCrafts = v
    v.toggle = A.CreateCheckbox(parent,"From bags",113)
    v.toggle:SetPoint("LEFT",f.itemPane.marketToggle,"RIGHT",8,0)
    v.toggle:SetScript("OnClick",function(self)
        A.SaveViewChoice("craftFromBags",not not self:GetChecked()); A.RefreshBagCrafting(f)
    end)
    A.HelpTip(v.toggle,"Craft from bags","Show learned recipes you can make with carried ingredients. Each count is for that recipe on its own.")
    v.frame=CreateFrame("Frame",nil,parent); v.frame:SetSize(392,115)
    v.frame:SetPoint("TOPLEFT",f.itemPane.history,"BOTTOMLEFT",0,-6)
    v.scroll=CreateFrame("ScrollFrame",nil,v.frame); v.scroll:SetPoint("TOPLEFT"); v.scroll:SetSize(369,115)
    v.content=CreateFrame("Frame",nil,v.scroll); v.content:SetSize(369,115); v.scroll:SetScrollChild(v.content)
    v.headings=CreateFrame("Frame",nil,v.content); v.headings:SetSize(367,20)
    v.retry=textField(v.content,0,367); v.retry:SetHeight(20)
    for _,column in ipairs({{"Recipe",25,120,"LEFT"},{"Crafts",145,44,"RIGHT"},{"Qty",195,39,"CENTER"}}) do
        local title=textField(v.headings,column[2],column[3])
        title:SetHeight(19); title:SetJustifyH(column[4]); title:SetText(column[1]); A.TextRole(title,"heading")
    end
    v.empty=textField(v.content,0,365); v.empty:SetText("No learned recipes in this view have enough materials in your bags.")
    v.empty:SetWordWrap(true); v.empty:SetHeight(38)
    v.feedback=textField(v.frame,0,392); v.feedback:ClearAllPoints()
    v.feedback:SetPoint("TOPLEFT",v.scroll,"BOTTOMLEFT",0,0)
    local function scroll(delta) render(v,v.offset+delta*STEP) end
    v.up=button(v.frame,"",372,22,function()scroll(-1)end)
    v.down=button(v.frame,"",372,22,function()scroll(1)end)
    A.CreateChevron(v.up,1):SetPoint("CENTER"); A.CreateChevron(v.down,-1):SetPoint("CENTER")
    v.down:ClearAllPoints(); v.down:SetPoint("TOPLEFT",v.up,"BOTTOMLEFT",0,-2)
    v.scroll:EnableMouseWheel(true); v.scroll:SetScript("OnMouseWheel",function(_,delta)scroll(-delta)end)
    v.frame:Hide()
end
