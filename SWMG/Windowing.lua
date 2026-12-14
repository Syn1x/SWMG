local _, A = ...
local BASE_W, BASE_H, PAD, TITLE, FOOT = 1080, 660, 8, 38, 18
local function finite(n) return type(n) == "number" and n == n and n > -math.huge and n < math.huge end
local function clamp(n, lo, hi) return math.max(lo, math.min(hi, n)) end
function A.WindowState(id)
    A.db.windows = type(A.db.windows) == "table" and A.db.windows or {}
    if type(A.db.windows[id]) ~= "table" then A.db.windows[id] = {} end
    return A.db.windows[id]
end
function A.WindowScreen()
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    return finite(w) and w > 0 and w or 1920, finite(h) and h > 0 and h or 1080
end
function A.WindowGeometry(state, screenW, screenH)
    local maxW, maxH = math.max(1, screenW - 16), math.max(1, screenH - 16)
    local minW, minH = math.min(660, maxW), math.min(430, maxH)
    local width = clamp(finite(state.width) and state.width or BASE_W + PAD * 2, minW, maxW)
    local height = clamp(finite(state.height) and state.height or BASE_H + TITLE + FOOT, minH, maxH)
    -- Normalized center coordinates survive changes in resolution / UI scale.
    local x = clamp(finite(state.x) and state.x or .5, width / screenW / 2, 1 - width / screenW / 2)
    local y = clamp(finite(state.y) and state.y or .5, height / screenH / 2, 1 - height / screenH / 2)
    return width, height, x, y, minW, minH, maxW, maxH
end
function A.SaveWindowGeometry(host)
    if not host or not host.faWindowID or host.faRestoring then return end
    local state, screenW, screenH = A.WindowState(host.faWindowID), A.WindowScreen()
    local w, h = host:GetWidth(), host:GetHeight()
    if finite(w) and finite(h) and w > 0 and h > 0 then state.width, state.height = w, h end
    local x, y = host:GetCenter()
    local parentScale, hostScale = UIParent:GetEffectiveScale(), host:GetEffectiveScale()
    local ratio = finite(parentScale) and parentScale > 0 and finite(hostScale) and hostScale / parentScale or 1
    if finite(x) and finite(y) then state.x, state.y = x * ratio / screenW, y * ratio / screenH end
end
function A.RestoreWindowGeometry(host, reset)
    if not host or host.faRestoring then return end
    local state = A.WindowState(host.faWindowID)
    if reset then state.width, state.height, state.x, state.y = nil, nil, nil, nil end
    local sw, sh = A.WindowScreen()
    local w, h, x, y, minW, minH, maxW, maxH = A.WindowGeometry(state, sw, sh)
    host.faRestoring = true
    host:SetScale(1)
    if host.SetResizeBounds then host:SetResizeBounds(minW, minH, maxW, maxH)
    elseif host.SetMinResize then host:SetMinResize(minW, minH); if host.SetMaxResize then host:SetMaxResize(maxW, maxH) end end
    host:SetSize(w, h); host:ClearAllPoints(); host:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * sw, y * sh)
    host.faRestoring = nil
    state.width, state.height, state.x, state.y = w, h, x, y
    A.LayoutFloatingWindow(host)
end
-- Floating windows gain logical height after reaching normal text size.
-- Docked AH pages keep their established size and skin integration.
function A.CanvasExtraHeight(canvas)
    return math.max(0, (canvas and canvas.faCanvasHeight or BASE_H) - BASE_H)
end
-- Track only bottom controls of shared table pages. Their filters and
-- right-hand item panels stay anchored while the list gains real rows.
function A.AnchorTableControl(widget,parent,x,y)
    local owner=parent.faTableOwner
    if owner and y<=-428 then
        y=y-(parent.faFooterShift or 0)
        owner.tableFooterControls=owner.tableFooterControls or {}
        owner.tableFooterControls[#owner.tableFooterControls+1]={widget=widget,x=x,y=y}
        y=y-A.CanvasExtraHeight(owner)
    end
    widget:SetPoint("TOPLEFT",x,y)
end
function A.LayoutGrowingList(view,canvas)
    if not view then return false end
    local extra=A.CanvasExtraHeight(canvas)
    local count=math.min(80,view.baseRows+math.floor(extra/view.rowStep))
    local changed=view.visibleRows~=count
    view:EnsureRows(count);view.visibleRows=count
    if view.layoutExtra~=extra then
        view.layoutExtra=extra
        view.footer:ClearAllPoints();view.footer:SetPoint("TOPLEFT",0,-extra)
    end
    return changed
end
function A.GrowingPage(f)
    if f.tab=="Enchant value" then return f.enchantValue end
    return f.tab=="Accounts" and f.accountsUI
end
function A.SetCanvasHeight(canvas, height)
    if canvas.faCanvasHeight == height then return end
    canvas.faCanvasHeight = height; canvas:SetHeight(height)
    A.ResizeWindowLists(canvas)
end
function A.ResizeWindowLists(canvas)
    if canvas.faResizingList then return end
    canvas.faResizingList = true
    if canvas == A.suite then
        local v = A.professionPanel
        if v and canvas.panels and v:GetParent() == canvas.panels.Profession then
            A.SetCanvasHeight(v, canvas.faCanvasHeight or BASE_H)
        end
        if canvas.itemView and canvas.itemView:IsShown() and A.LayoutHistoryRows then
            if A.LayoutHistoryRows() then
                if canvas.itemView.mode=="log" then A.RenderScanLog()else A.RenderHistoryChart()end
            end
        elseif canvas.tab=="Disenchant" and A.LayoutDEList then
            if A.LayoutDEList() and A.FrameVisible(canvas)then A.Refresh()end
        elseif canvas.tab=="ProfitLoss" and canvas.profitLoss and canvas.profitLoss.plot then
            A.ResizeProfitChart(canvas.profitLoss)
        elseif canvas.tab=="GoldOverview" and canvas.goldOverview then
            A.LayoutGoldActivity(canvas.goldOverview)
        elseif A.GrowingPage(canvas) then
            if A.LayoutGrowingList(A.GrowingPage(canvas),canvas) and A.FrameVisible(canvas)then A.RefreshSuite()end
        elseif A.IsSuiteTablePage and A.IsSuiteTablePage(canvas.tab) and canvas.rows and A.LayoutSuiteTable then
            local previous = canvas.visibleRows
            local count = A.LayoutSuiteTable(canvas)
            if previous ~= count and A.FrameVisible(canvas) then A.RefreshSuite()
            elseif canvas.tab=="Crafting" and canvas.bagCrafts and canvas.bagCrafts.frame:IsShown() then A.RefreshBagCrafting(canvas) end
        end
    elseif canvas == A.professionPanel and canvas.fields and canvas.EnsureRows then
        local previous = canvas.visibleRows
        local count = A.Profession:LayoutView(canvas)
        if previous ~= count and A.FrameVisible(canvas) then A.RefreshProfessions()
        elseif canvas.page=="First Aid" and canvas.firstAid then A.Profession:FirstAidLayout(canvas,true) end
    end
    canvas.faResizingList = nil
end
function A.FitCanvas(canvas, parent, width, height, optionScale)
    if not canvas or not parent then return end
    width, height = width or parent:GetWidth(), height or parent:GetHeight()
    if not finite(width) or not finite(height) or width <= 0 or height <= 0 then return end
    local factor = finite(optionScale) and clamp(optionScale, .1, 1) or A.Option("uiScale")
    local expandable = parent.faExpandableCanvas == true
    local scale = math.max(.01, math.min(expandable and 1 or math.huge, width / BASE_W, height / BASE_H) * factor)
    if canvas.faLayoutScale ~= scale then canvas.faLayoutScale = scale; canvas:SetScale(scale) end
    if canvas.faLayoutHost ~= parent then
        canvas.faLayoutHost = parent; canvas:ClearAllPoints(); canvas:SetPoint("TOP", parent, "TOP", 0, 0)
    end
    A.SetCanvasHeight(canvas, expandable and math.max(BASE_H, math.floor(height / scale + .001)) or BASE_H)
    return scale
end
function A.LayoutFloatingWindow(host)
    if not host or host.faRestoring or host.faLayoutBusy then return end
    host.faLayoutBusy = true
    local width, height = math.max(1, host:GetWidth() - PAD * 2), math.max(1, host:GetHeight() - TITLE - FOOT)
    -- Explicit body size also keeps the scale calculation deterministic while
    -- the engine is still resolving anchor updates during a resize callback.
    host.body:SetSize(width, height)
    if host.canvas and host.canvas:GetParent() == host.body then
        local scale = A.FitCanvas(host.canvas, host.body, width, height)
        host.zoom:SetText(scale and (math.floor(scale * 100 + .5) .. "%  |  Drag corner to resize") or "")
    end
    if host.dock then host.dock:SetEnabled(A.ahOpen == true) end
    host.faLayoutBusy = nil
end
-- Only our floating hosts change layers. Docked content follows the native AH.
local function lowerOtherWindow(host, active)
    if host and host ~= active and host:IsShown() and host:GetFrameStrata() ~= "LOW" then
        host:SetFrameStrata("LOW")
        host:Lower()
    end
end
function A.FocusFloatingWindow(active, opening)
    lowerOtherWindow(A.auctionFloat, active)
    lowerOtherWindow(A.professionHost, active)
    if active and (opening or active:GetFrameStrata() ~= "HIGH") then
        active:SetFrameStrata("HIGH")
        active:Raise()
    end
end
local function owningWindow(region)
    while region and region ~= UIParent do
        if region.IsForbidden and region:IsForbidden() then return end
        if region == A.auctionFloat or region == A.professionHost then return region end
        if region == A.suite then return A.suiteDetached and A.auctionFloat or region end
        region = region:GetParent()
    end
end
local function mouseTarget()
    if GetMouseFoci then
        -- Motion-only overlays can precede the frame that actually receives the click.
        for _, region in ipairs(GetMouseFoci()) do
            if region.IsForbidden and region:IsForbidden() then return region end
            if not region.IsMouseClickEnabled or region:IsMouseClickEnabled() ~= false then return region end
        end
    elseif GetMouseFocus then
        return GetMouseFocus()
    end
end
function A.WindowMouseDown()
    if not A.FrameVisible(A.suite) and not A.FrameVisible(A.professionHost) then return end
    local clicked = owningWindow(mouseTarget())
    local edit = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
    if edit then
        local owner = owningWindow(edit)
        if owner and owner ~= clicked then edit:ClearFocus() end
    end
    if A.actionMenu and owningWindow(A.actionMenu) ~= clicked then A.CloseActionMenu() end
    if clicked == A.suite then clicked = nil end
    A.FocusFloatingWindow(clicked)
end
local function chromeButton(host, text, right, width, callback)
    local b = A.CreateActionButton(host)
    b:SetPoint("TOPRIGHT", right, -6); b:SetSize(width, 25); b:SetText(text); b:SetScript("OnClick", callback)
    return b
end
function A.CreateFloatingWindow(id, name, title, close, dock)
    local host = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    host.faWindowID = id; host:SetFrameStrata("HIGH"); host:EnableMouse(true); host:SetMovable(true); host:SetResizable(true); host:SetClampedToScreen(true)
    host:SetToplevel(true); host:SetDontSavePosition(true)
    host:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
    host:SetBackdropColor(.045, .055, .06, .98); host:SetBackdropBorderColor(.18, .25, .27, 1)
    host.body = CreateFrame("Frame", nil, host); host.body.faExpandableCanvas = true; host.body:SetPoint("TOP", host, "TOP", 0, -TITLE)
    local drag = CreateFrame("Frame", nil, host); host.drag = drag
    drag:SetPoint("TOPLEFT", 4, -3); drag:SetPoint("TOPRIGHT", id=="auction" and -268 or -246, -3); drag:SetHeight(30); drag:EnableMouse(true); drag:RegisterForDrag("LeftButton")
    local caption = drag:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); caption:SetPoint("LEFT", 12, 0); caption:SetPoint("RIGHT", -8, 0); caption:SetJustifyH("LEFT"); caption:SetWordWrap(false)
    caption:SetText(title); A.Style(caption, "Font")
    local function finish()
        host:StopMovingOrSizing(); host.faResizing = nil; A.SaveWindowGeometry(host); A.RestoreWindowGeometry(host)
    end
    drag:SetScript("OnDragStart", function() if not InCombatLockdown() then host:Raise(); host:StartMoving() end end)
    drag:SetScript("OnDragStop", finish)
    host.close = chromeButton(host, "X", -8, 28, close)
    host.reset = chromeButton(host, "Reset", -44, 68, function() host:StopMovingOrSizing(); host.faResizing = nil; A.RestoreWindowGeometry(host, true) end)
    if dock then host.dock = chromeButton(host, "Dock", -120, 68, dock) end
    local grip = CreateFrame("Button", nil, host); host.grip = grip
    grip:SetPoint("BOTTOMRIGHT", -2, 2); grip:SetSize(20, 20)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function(_, mouse)
        if mouse == "LeftButton" and not InCombatLockdown() then host.faResizing = true; host:StartSizing("BOTTOMRIGHT") end
    end)
    grip:SetScript("OnMouseUp", finish)
    host.zoom = host:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    A.Style(host.zoom,"Font");host.zoom:SetPoint("BOTTOMLEFT", 12, 3); host.zoom:SetTextColor(.65, .75, .75)
    host:SetScript("OnSizeChanged", function() A.LayoutFloatingWindow(host) end)
    host:SetScript("OnHide", function()
        A.CloseActionMenu()
        host:StopMovingOrSizing(); host.faResizing = nil; A.SaveWindowGeometry(host)
        if id == "auction" and not A.movingSuite and A.suiteDetached and A.suite then A.suite:Hide() end
    end)
    tinsert(UISpecialFrames, name)
    A.RestoreWindowGeometry(host); host:Hide()
    return host
end
function A.ParentCanvas(canvas, parent)
    if canvas:GetParent() ~= parent then canvas:SetParent(parent); canvas.faLayoutHost = nil end
    local level = parent:GetFrameLevel()
    if type(level) == "number" then canvas:SetFrameLevel(level + 1) end
end
function A.LayoutSuiteActions()
    local f=A.suite;if not f or not f.settingsButton then return end
    local host=A.suiteDetached and A.auctionFloat
    local parent,anchor=host or f,host and host.dock or f.floatToggle
    if f.faActionAnchor==anchor and f.help:GetParent()==parent and f.settingsButton:GetParent()==parent then return end
    f.faActionAnchor=anchor
    for _,control in ipairs({f.help,f.settingsButton}) do
        control:SetParent(parent)
        control:SetFrameLevel(parent:GetFrameLevel()+20);control:ClearAllPoints();control:Show()
    end
    f.help:SetPoint("RIGHT",anchor,"LEFT",-8,0)
    f.settingsButton:SetPoint("RIGHT",f.help,"LEFT",-8,0)
end
function A.BindFloatingCanvas(host, canvas)
    host.canvas = canvas
    A.ParentCanvas(canvas, host.body)
    A.LayoutFloatingWindow(host)
end
function A.ShowFloatingSuite()
    A.CloseActionMenu()
    if not A.suite then A.BuildSuite() end
    if not A.auctionFloat then
        A.auctionFloat = A.CreateFloatingWindow("auction", "ForeverAuctionFloatingWindow", "Shadow Wizard Money Gang", function()
            A.auctionFloat:Hide()
        end, function() A.SetSuiteDetached(false) end)
        A.RefreshSurface()
    end
    A.suiteDetached = true
    A.BindFloatingCanvas(A.auctionFloat, A.suite)
    A.LayoutSuiteActions()
    A.auctionFloat:Show(); A.FocusFloatingWindow(A.auctionFloat, true); A.suite:Show()
    if A.suite.floatToggle then A.suite.floatToggle:Hide() end
end
function A.SetSuiteDetached(detached)
    A.CloseActionMenu()
    detached = detached == true
    if A.Market.pending then A.Market:Status("Finish the transaction review before moving the window."); return false end
    if not detached and not A.ahOpen then A.Print("Open the auction house before docking the window."); return false end
    if not detached and not AuctionHouseFrame then return false end
    A.movingSuite = true
    A.suiteDetached = detached; A.WindowState("auction").detached = detached
    if detached then
        A.ShowFloatingSuite()
        if A.suiteHost then A.suiteHost:Hide() end
        if A.dockProxy then A.dockProxy:Hide() end
        if A.ahOpen then A.NativeBuy() end
        if A.auctionButton then
            PanelTemplates_DeselectTab(A.auctionButton)
            if A.skin and A.skin.SetTabSelection then A.skin.SetTabSelection(A.auctionButton, false) end
        end
    else
        A.AttachAuctionButton()
        A.ParentCanvas(A.suite, A.suiteHost); A.suite.faLayoutHost = nil
        if A.auctionFloat then A.auctionFloat:Hide() end
        A.suite:Hide(); A.ActivateSuite()
        if A.suite.floatToggle then A.suite.floatToggle:SetText("Pop out") end
    end
    A.movingSuite = nil
    A.LayoutSuite()
    if A.suite and not A.suite.tab then A.SelectSuiteTab("Home") end
    if A.suite then A.RefreshSuite() end
    return true
end
function A.LayoutProfessions()
    local v = A.professionPanel; if not v then return end
    if A.professionHost and v:GetParent() == A.professionHost.body then
        A.LayoutFloatingWindow(A.professionHost)
    else
        if v.faLayoutScale ~= 1 then v.faLayoutScale = 1; v:SetScale(1) end
        v.faLayoutHost = nil
        if A.suite and A.suite.panels and v:GetParent() == A.suite.panels.Profession then
            A.SetCanvasHeight(v, A.suite.faCanvasHeight or BASE_H)
        end
    end
end
function A.RelayoutWindows()
    for _, host in pairs({A.auctionFloat, A.professionHost}) do
        if host and host.faWindowID then
            host:StopMovingOrSizing(); host.faResizing = nil; A.RestoreWindowGeometry(host)
        end
    end
    A.MageRequests:RestorePosition()
    A.LayoutSuite(); A.LayoutProfessions()
end
function A.ResetWindows()
    for _, id in ipairs({"auction", "professions", "mageRequest"}) do
        local s = A.WindowState(id); s.width, s.height, s.x, s.y = nil, nil, nil, nil
    end
    A.RelayoutWindows()
end
