local _, A = ...
local F = A.FarmPins
local pageSize = 5

local function label(parent, role, y)
    local text = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    A.TextRole(text, role)
    text:SetPoint("TOPLEFT", 10, -y)
    text:SetPoint("TOPRIGHT", -10, -y)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    return text
end

local function button(parent, caption, width, x, y)
    local b = A.CreateActionButton(parent)
    b:SetSize(width, 21)
    b:SetPoint("TOPLEFT", x, -y)
    b:SetText(caption)
    return b
end

local function checkbox(panel, key, caption, y)
    local box = A.CreateCheckbox(panel, caption, 214)
    box:SetPoint("TOPLEFT", 10, -y)
    box:SetScript("OnClick", function()
        local settings = F:Settings()
        settings[key] = not settings[key]
        box:SetChecked(settings[key])
        F:Sync()
        panel.refresh()
    end)
    return box
end

local function paintRows(panel)
    local choices, settings = panel.choices, F:Settings()
    local total = #choices
    local pages = math.max(1, math.ceil(total / pageSize))
    panel.page = math.max(1, math.min(panel.page, pages))
    for i, row in ipairs(panel.rows) do
        local choice = choices[(panel.page - 1) * pageSize + i]
        row.choice = choice
        if choice then
            row:SetText(choice.name)
            row:GetFontString():SetTextColor(A.ValueRGB(choice.key == settings.mob and "positive" or "value"))
        end
        row:SetShown(choice ~= nil)
    end
    panel.previous:SetEnabled(panel.page > 1)
    panel.nextPage:SetEnabled(panel.page < pages)
    panel.count:SetText(total == 0 and "No matches" or (panel.page .. " / " .. pages))
    panel.tracked:SetText(settings.mob and ((settings.mobs and "Tracking: " or "Selected: ") .. (settings.mobName or settings.mob:sub(2))) or "Choose a mob to track")
    panel.chests:SetChecked(settings.chests or false)
    panel.mobs:SetChecked(settings.mobs or false)
    local mapped=F:KnownMobCount(settings.mob)
    panel.mobs.caption:SetText(mapped and string.format("Mob spawns (%d mapped)",mapped) or "Mob spawns")
    panel.useTarget:SetEnabled(F.TargetMob() ~= nil)
end

local function update(panel)
    local count = F:KnownChestCount()
    panel.chests.caption:SetText(count and string.format("Chest spots (%d mapped)", count) or "Chest spots")
    panel.choices = F:MobChoices(panel.search:GetText())
    panel.page = 1
    paintRows(panel)
end

local function selectMob(panel, key, name)
    if not key then return end
    local settings = F:Settings()
    settings.mob, settings.mobName, settings.mobs = key, name or ("NPC " .. key:sub(2)), true
    F:Sync()
    paintRows(panel)
end

local function createMenu(frame)
    local p = CreateFrame("Frame", "SWMGFarmPinsMenu", frame, "BackdropTemplate")
    p:SetSize(240, 322)
    p:SetClampedToScreen(true)
    p:SetFrameStrata("DIALOG")
    p:EnableMouse(true)
    p:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8", edgeFile="Interface\\Buttons\\WHITE8X8", edgeSize=1})
    p:SetBackdropColor(.055, .055, .055, 1)
    p:SetBackdropBorderColor(.30, .30, .30, 1)
    label(p, "heading", 8):SetText("Map pins")
    p.chests = checkbox(p, "chests", "Chest spots", 29)
    A.HelpTip(p.chests, "Known chest spawns", "The minimap shows spots within view. Open the zone map for all mapped spots.")
    p.mobs = checkbox(p, "mobs", "Mob spawns", 50)
    A.HelpTip(p.mobs, "Mob spawns", "Choose a mob to see its mapped spawns. A glowing pin shows a living mob at the position reported by the game.")
    p.mark = button(p, "Mark chest here", 109, 10, 76)
    A.HelpTip(p.mark, "Save an extra chest spot", "Use this when you find a chest missing from the catalogue. Known locations are already on the map.")
    p.mark:SetScript("OnClick", function()
        if F:MarkChest() then
            F:Settings().chests = true
            F:Sync()
            paintRows(p)
            p.mark:SetText("Chest saved")
        else
            p.mark:SetText("No map position")
        end
    end)
    p.useTarget = button(p, "Track target", 105, 125, 76)
    p.useTarget:SetScript("OnClick", function() selectMob(p, F.TargetMob()) end)
    p.tracked = label(p, "value", 105)
    p.search = A.CreateTextField(p)
    p.search:SetSize(220, 21)
    p.search:SetPoint("TOPLEFT", 10, -126)
    A.SearchHint(p.search, "Search mobs in this zone")
    p.search:HookScript("OnTextChanged", function() if p:IsShown() then update(p) end end)
    p.search:SetScript("OnEscapePressed", function(field) field:ClearFocus(); p:Hide() end)
    p.refresh = function() paintRows(p) end
    p.rows = {}
    for i = 1, pageSize do
        local row = button(p, "", 220, 10, 153 + (i-1)*23)
        row:GetFontString():SetJustifyH("LEFT")
        row:SetScript("OnClick", function(self)
            if self.choice then selectMob(p, self.choice.key, self.choice.name) end
        end)
        A.HelpTip(row, function() return row.choice and row.choice.name or "" end,
            function() return row.choice and ("NPC " .. row.choice.key:sub(2)) or "" end)
        p.rows[i] = row
    end
    local function turn(delta)
        p.page = p.page + delta
        paintRows(p)
    end
    p.previous = button(p, "Previous", 68, 10, 283)
    p.nextPage = button(p, "Next", 68, 162, 283)
    p.previous:SetScript("OnClick", function() turn(-1) end)
    p.nextPage:SetScript("OnClick", function() turn(1) end)
    p:EnableMouseWheel(true)
    p:SetScript("OnMouseWheel", function(_, delta) turn(delta > 0 and -1 or 1) end)
    p.count = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    A.TextRole(p.count, "muted")
    p.count:SetPoint("CENTER", p, "TOP", 0, -293)
    p:SetScript("OnEvent", function(self, event)
        if event == "GLOBAL_MOUSE_DOWN" then
            if MouseIsOver and not MouseIsOver(self) and not MouseIsOver(frame.pinMenuButton) then self:Hide() end
        elseif event == "PLAYER_TARGET_CHANGED" then
            self.useTarget:SetEnabled(F.TargetMob() ~= nil)
        else
            self.mark:SetText("Mark chest here")
            update(self)
        end
    end)
    p:SetScript("OnShow", function(self)
        self:RegisterEvent("PLAYER_TARGET_CHANGED")
        self:RegisterEvent("ZONE_CHANGED_NEW_AREA")
        self:RegisterEvent("ZONE_CHANGED")
        pcall(self.RegisterEvent, self, "GLOBAL_MOUSE_DOWN")
        self.mark:SetText("Mark chest here")
        update(self)
    end)
    p:SetScript("OnHide", function(self)
        self:UnregisterAllEvents()
        self.search:ClearFocus()
    end)
    if UISpecialFrames then table.insert(UISpecialFrames, "SWMGFarmPinsMenu") end
    p:Hide()
    return p
end

function F:Attach(frame, arrow)
    local b = A.CreateActionButton(frame)
    b:SetSize(54, 20)
    b:SetPoint("RIGHT", arrow, "LEFT", -4, 0)
    b:SetText("Pins")
    A.MarkDropdown(b)
    frame.pinMenuButton = b
    frame.controlsWidth = frame.controlsWidth + 58
    b:SetScript("OnClick", function()
        local p = frame.pinMenu
        if p and p:IsShown() then p:Hide(); return end
        if not p then p = createMenu(frame); frame.pinMenu = p end
        local above = (frame:GetBottom() or math.huge) < 326
        p:ClearAllPoints()
        p:SetPoint(above and "BOTTOMRIGHT" or "TOPRIGHT", frame, above and "TOPRIGHT" or "BOTTOMRIGHT", 0, above and 2 or -2)
        p:Show()
    end)
    A.HelpTip(b, "Minimap pins", "Choose chest spots and the mob to track.")
    frame:HookScript("OnHide", function() if frame.pinMenu then frame.pinMenu:Hide() end end)
end
