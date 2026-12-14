local addonName, A = ...
-- Shared action wording; callbacks and transaction approvals stay with each view.
A.ActionText = {
    search="Search", checkPrices="Check prices", listings="View listings",
    history="Price history", importProfession="Import profession", recalculate="Recalculate",
    buyNow="Buy now", buyNext="Buy next",
}
-- Return the caption, whether the checked order can proceed, and any funding
-- warning together so a disabled button and its explanation stay in sync.
function A.MaterialBuyText(plan, showQuantity, busy)
    local review=plan and plan.priceReview and not A.CraftReviewReady(plan)
    if review and busy then return "Checking prices...",false end
    if review and plan.prepared then return "Quote expired",false end
    local ready=false
    if plan and plan==A.craftMaterialOrder and not plan.checking and (plan.ready or plan.goldRequired) then
        local cost,missing=A.CraftMaterialTotals(plan)
        local available=GetMoney()
        cost=plan.goldRequired or cost
        if missing==0 and cost>available then
            return "Not enough gold",false,A.MaterialGoldMessage(cost,available)
        end
        if plan.goldRequired then return "Recheck prices",false,"Gold available. Check prices again before buying." end
        ready=missing==0 and cost>0
    end
    if review then return "No quote",false end
    local text=plan and not plan.priceReview and (plan.spent or 0)>0 and A.ActionText.buyNext or A.ActionText.buyNow
    local prepared=showQuantity and plan and plan.prepared
    if prepared then
        local quantity=prepared.row and prepared.row.quantity or prepared.quote and prepared.quote.quantity
        if quantity then text=text.." ("..quantity..")" end
    end
    return text,ready
end
local surface = .08
local locale = GetLocale and GetLocale()
-- Use the client's localized typeface where the Latin font lacks glyphs.
local localizedFont = {koKR=true, zhCN=true, zhTW=true, ruRU=true}
local fontPath = localizedFont[locale] and STANDARD_TEXT_FONT
    or ("Interface\\AddOns\\" .. addonName .. "\\Fonts\\BarlowSemiCondensed-SemiBold.ttf")
local textRoles = {
    title={.93,.87,.73}, heading={.83,.78,.66},
    muted={.74,.77,.79}, number={.91,.92,.92},
}
-- Item names use rarity colors. These roles describe values and supporting text.
local valueColors = {
    positive="71d9a1", negative="ef8585", cost="e2bb76", value="7fc8df",
    warning="e5b56f", muted="9aa5b1",
}
local valueRGB = {}
for role, hex in pairs(valueColors) do
    valueRGB[role] = {tonumber(hex:sub(1,2),16)/255, tonumber(hex:sub(3,4),16)/255, tonumber(hex:sub(5,6),16)/255, 1}
end
function A.ValueRGB(role) return unpack(valueRGB[role]) end
function A.ProfitRole(value)
    return value and (value > 0 and "positive" or value < 0 and "negative" or "muted") or "warning"
end
local function colorText(text,hex)
    local color="|cff"..hex
    -- WoW resets to the font color, not the enclosing inline color. Restore
    -- the role after each coin so labels, loss signs and suffixes keep it.
    return color..tostring(text):gsub("|r","|r"..color).."|r"
end
function A.ValueText(text, role, value)
    return colorText(text,valueColors[value == nil and "warning" or role])
end
function A.ProfitText(text, value)
    return colorText(text,valueColors[A.ProfitRole(value)])
end
function A.MoneyText(value, role, missing)
    local text = value and A.Money(value) or missing or "--"
    if role == "profit" then return A.ProfitText(text, value) end
    return A.ValueText(text, role or "value", value)
end
function A.WarningText(text, count)
    return A.ValueText(text, count and count == 0 and "muted" or "warning", true)
end
-- Font roles only affect color. Text, width and row reuse must never change
-- the selected size, including when a page is created after an option change.
local styledFonts = setmetatable({}, {__mode="k"})
local fontSize = 13
function A.ApplyFontSize()
    local size = A.Option("fontSize")
    if size == fontSize then return end
    fontSize = size
    for font in pairs(styledFonts) do font:SetFont(fontPath, size, "") end
    A.GoldSession:LayoutFonts()
    if A.LootRolls and A.LootRolls.frame then A.LootRolls:Render() end
    A.MageRequests:LayoutFonts()
end

-- Lists keep a fixed pitch as names change. The smallest item row is 25px,
-- enough for the largest selectable font (18px) plus vertical padding.
function A.ItemListSize(step,space)
    return math.min(80,math.max(1,math.floor(space/step))),step
end
function A.SingleLineItemCell(font)
    font:SetWordWrap(false)
    font:SetMaxLines(1)
    font:SetJustifyV("MIDDLE")
end

-- Lightweight rows without a standard item tooltip, such as enchant names.
function A.SingleLineRowName(row)
    A.SingleLineItemCell(row.name)
    row:EnableMouse(true)
    row:SetScript("OnEnter",function(self)
        if GameTooltip and self.name:IsTruncated() then
            GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
            GameTooltip:SetText(self.name:GetText())
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave",function(self)
        if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
end

-- Borrow only the blank space before an adjacent right-aligned value.
-- Keep the full label (including links and color codes) on the FontString.
-- WoW can ellipsize the remainder, and the row tooltip shows the full item.
function A.FitItemName(name,amount,base)
    local text=amount:GetText()
    local width=amount:GetWidth()
    local room=0
    if name.faAmount==text and name.faAmountSize==fontSize and name.faAmountWidth==width then
        room=name.faNameRoom
    else
        local used=amount.GetUnboundedStringWidth and amount:GetUnboundedStringWidth() or amount:GetStringWidth()
        if used and used>0 then room=math.max(0,math.floor(width-used)-2) end
        name.faAmount,name.faAmountSize,name.faAmountWidth,name.faNameRoom=text,fontSize,width,room
    end
    if name:GetWidth()~=base+room then name:SetWidth(base+room) end
end
-- Very long prices and statuses must remain readable even at maximum size.
-- The item itself already has the full name in its normal tooltip.
function A.AddItemOverflow(tooltip,cells,headers)
    for i=2,#cells do
        local cell=cells[i]
        if cell:IsShown() and cell:IsTruncated() then
            tooltip:AddDoubleLine(headers[i]:GetText(),cell:GetText(),.8,.8,.8,1,1,1)
        end
    end
end

local function styleFont(frame)
    local role=textRoles[frame.faTextRole]
    styledFonts[frame] = true
    frame:SetFont(fontPath, fontSize, "")
    frame:SetShadowOffset(0,0)
    if role then frame:SetTextColor(role[1],role[2],role[3])
    else frame:SetTextColor(.93,.93,.93) end
    if frame.faTextAlign then frame:SetJustifyH(frame.faTextAlign) end
end
function A.Style(frame,kind)
    styleFont(frame)
    if kind=="EditBox" then
        frame:SetJustifyH("CENTER")
        frame:SetTextInsets(4,4,0,0)
    end
    if frame.faCoinUnit then frame:SetTextColor(A.CoinRGB(frame.faCoinUnit)) end
    return frame
end

-- Two plain textures follow any control size without a backdrop frame or update loop.
local function controlFace(frame,fillShade)
    local border=frame:CreateTexture(nil,"BACKGROUND",nil,-2)
    border:SetAllPoints(frame);border:SetColorTexture(.18,.18,.18,1)
    local fill=frame:CreateTexture(nil,"BACKGROUND",nil,-1)
    fill:SetPoint("TOPLEFT",frame,"TOPLEFT",1,-1);fill:SetPoint("BOTTOMRIGHT",frame,"BOTTOMRIGHT",-1,1)
    fill:SetColorTexture(fillShade,fillShade,fillShade,1)
end
local function buttonOverlay(button,layer,opacity)
    local texture=button:CreateTexture(nil,layer)
    texture:SetAllPoints(button)
    texture:SetColorTexture(1,1,1,opacity)
    return texture
end
local function enableLabel(button) button:GetFontString():SetTextColor(.93,.93,.93) end
local function disableLabel(button) button:GetFontString():SetTextColor(.50,.50,.50) end
function A.CreateActionButton(parent,template)
    local button=CreateFrame("Button",nil,parent,template)
    controlFace(button,.085)
    local label=button:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    label:SetPoint("LEFT",button,"LEFT",3,0);label:SetPoint("RIGHT",button,"RIGHT",-3,0)
    label:SetJustifyH("CENTER");label:SetJustifyV("MIDDLE");label:SetWordWrap(false)
    styleFont(label);button:SetFontString(label)
    button:SetHighlightTexture(buttonOverlay(button,"HIGHLIGHT",.08),"BLEND")
    button:SetPushedTexture(buttonOverlay(button,"ARTWORK",.12))
    button:SetDisabledTexture(buttonOverlay(button,"ARTWORK",.04))
    button:SetScript("OnEnable",enableLabel);button:SetScript("OnDisable",disableLabel)
    return button
end
function A.CreateCheckbox(parent, caption, width)
    local box = CreateFrame("CheckButton", nil, parent)
    box:SetSize(width, 20)
    local edge = box:CreateTexture(nil, "BACKGROUND")
    edge:SetSize(15, 15)
    edge:SetPoint("LEFT")
    edge:SetColorTexture(.48, .49, .5, 1)
    local fill = box:CreateTexture(nil, "BORDER")
    fill:SetPoint("TOPLEFT", edge, "TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", edge, "BOTTOMRIGHT", -1, 1)
    fill:SetColorTexture(.075, .075, .075, 1)
    local mark = box:CreateTexture(nil, "ARTWORK")
    mark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    box:SetCheckedTexture(mark)
    mark:ClearAllPoints()
    mark:SetAllPoints(edge)
    local captionText = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    A.TextRole(captionText, "value")
    captionText:SetPoint("LEFT", edge, "RIGHT", 6, 0)
    captionText:SetPoint("RIGHT", box, "RIGHT", 0, 0)
    captionText:SetJustifyH("LEFT");captionText:SetWordWrap(false)
    captionText:SetText(caption)
    box.caption=captionText
    return box
end
function A.CreateTextField(parent)
    local field=CreateFrame("EditBox",nil,parent,"InputBoxScriptTemplate")
    controlFace(field,.045)
    field:SetAutoFocus(false)
    return A.Style(field,"EditBox")
end
function A.CoinStyle(frame,unit,kind)
    frame.faCoinUnit=unit;return A.Style(frame,kind or "Font")
end
function A.TextRole(font,role)
    font.faTextRole=role;return A.Style(font,"Font")
end
-- Output labels only: preserve edit-box change callbacks and foreign frames.
function A.UpdateText(font,text)
    text=tostring(text or "")
    if font:GetText()~=text then font:SetText(text) end
end
function A.HelpTip(frame,title,body)
    frame:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP");GameTooltip:ClearLines()
        GameTooltip:AddLine(type(title)=="function" and title() or title,.83,.78,.66)
        GameTooltip:AddLine(type(body)=="function" and body() or body,.9,.92,.93,true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave",function()GameTooltip:Hide()end)
end
-- Search hints describe an empty field without becoming its value or issuing a query.
function A.SearchHint(field,text)
    local hint=field:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    -- Follow both edges when import/filter controls narrow the search field.
    hint:SetPoint("LEFT",field,"LEFT",5,0);hint:SetPoint("RIGHT",field,"RIGHT",-5,0);hint:SetHeight(20)
    hint.faTextAlign="CENTER"
    hint:SetJustifyH("CENTER");hint:SetWordWrap(false);A.Style(hint,"Font");A.TextRole(hint,"muted");hint:SetText(text)
    field.searchHint=hint
    local function refresh()hint:SetShown(field:GetText()=="" and not field.searchFocused)end
    field:HookScript("OnTextChanged",refresh)
    field:HookScript("OnEditFocusGained",function()field.searchFocused=true;refresh()end)
    field:HookScript("OnEditFocusLost",function()field.searchFocused=false;refresh()end)
    refresh();return field
end
function A.RangeChoices(includeDay)
    local choices={}
    for _,days in ipairs(includeDay and {1,7,30,90} or {7,30,90})do
        choices[#choices+1]={text=A.RangeLabel(days),value=days}
    end
    return choices
end
function A.RangeLabel(days)return days==1 and "24 hours" or days.." days"end
function A.ReadableRow(row,index)
    local stripe=row:CreateTexture(nil,"BACKGROUND")
    stripe:SetAllPoints(row);stripe:SetColorTexture(1,1,1,index%2==0 and .035 or .012)
    row.faSelection=row:CreateTexture(nil,"BACKGROUND",nil,1)
    row.faSelection:SetAllPoints(row);row.faSelection:SetColorTexture(.26,.58,.52,.20);row.faSelection:Hide()
    row.faMarker=row:CreateTexture(nil,"ARTWORK")
    row.faMarker:SetPoint("TOPLEFT",0,-3);row.faMarker:SetPoint("BOTTOMLEFT",0,3);row.faMarker:SetWidth(2)
    row.faMarker:SetColorTexture(.43,.72,.64,.9);row.faMarker:Hide()
end
function A.SelectReadableRow(row,selected)
    row.faSelection:SetShown(selected==true);row.faMarker:SetShown(selected==true)
end
function A.CloseActionMenu()
    local menu=A.actionMenu
    A.actionMenu=nil
    if menu then menu:Hide() end
end
function A.ToggleActionMenu(owner,anchor,items,name)
    if A.Market.pending then A.CloseActionMenu();return end
    local menu=owner.faActionMenu
    if menu and A.actionMenu==menu and menu.anchor==anchor then A.CloseActionMenu();return end
    A.CloseActionMenu()
    if not menu then
        menu=CreateFrame("Frame",name,owner);owner.faActionMenu=menu
        menu:SetAllPoints(owner)
        menu.dismiss=CreateFrame("Button",nil,menu);menu.dismiss:SetAllPoints(menu)
        menu.dismiss:SetScript("OnClick",A.CloseActionMenu)
        menu.panel=CreateFrame("Frame",nil,menu,"BackdropTemplate")
        menu.panel:EnableMouse(true);menu.panel:SetClampedToScreen(true)
        menu.panel:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",edgeFile="Interface\\Buttons\\WHITE8X8",edgeSize=1})
        menu.panel:SetBackdropColor(.045,.055,.06,.99);menu.panel:SetBackdropBorderColor(.25,.31,.32,1)
        menu.rows={}
        menu:SetScript("OnHide",function(self) if A.actionMenu==self then A.actionMenu=nil end end)
        owner:HookScript("OnHide",function() if A.actionMenu==menu then A.CloseActionMenu() end end)
        tinsert(UISpecialFrames,name)
        menu:Hide()
    end
    local level=owner:GetFrameLevel()
    level=math.max(200,(type(level)=="number" and level or 0)+100)
    menu:SetFrameLevel(level);menu.dismiss:SetFrameLevel(level+1);menu.panel:SetFrameLevel(level+2)
    menu.anchor=anchor
    menu.panel:ClearAllPoints()
    local edge=anchor.faMenuAlignRight and "RIGHT" or "LEFT"
    menu.panel:SetPoint((anchor.faMenuAbove and "BOTTOM" or "TOP")..edge,anchor,
        (anchor.faMenuAbove and "TOP" or "BOTTOM")..edge,0,anchor.faMenuAbove and 4 or -4)
    local y=8
    for i,item in ipairs(items) do
        local row=menu.rows[i]
        if not row then
            row=CreateFrame("Button",nil,menu.panel);menu.rows[i]=row
            row:SetSize(224,25)
            local text=row:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
            text:SetPoint("LEFT",8,0);text:SetPoint("RIGHT",-8,0);text:SetJustifyH("LEFT");text:SetWordWrap(false)
            row:SetFontString(text);styleFont(text)
            row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight","ADD")
            A.HelpTip(row,function()return row.entry and row.entry.text or "" end,function()
                return row.entry and row.entry.selected and "Current selection" or "Choose this option"
            end)
            row:SetScript("OnClick",function(self)
                local entry=self.entry;A.CloseActionMenu()
                if entry and entry.action and not entry.disabled and not entry.heading and (not entry.selected or entry.reselect) and not A.Market.pending then entry.action() end
            end)
        end
        row:SetFrameLevel(level+3)
        row.entry=item;row:ClearAllPoints();row:SetPoint("TOPLEFT",8,-y)
        row:SetHeight(item.heading and 20 or 25);row:SetText(item.text)
        row:SetEnabled(not item.heading and (not item.selected or item.reselect==true) and not item.disabled)
        if item.heading or item.selected or item.disabled then row:GetFontString():SetTextColor(A.ValueRGB(item.selected and "positive" or "muted"))
        else row:GetFontString():SetTextColor(.91,.92,.92) end
        row:Show();y=y+(item.heading and 20 or 26)
    end
    for i=#items+1,#menu.rows do menu.rows[i]:Hide() end
    menu.panel:SetSize(240,y+8);A.actionMenu=menu;menu:Show()
end
function A.MarkDropdown(button,above)
    if button.faDropdown then return button end
    local arrow=button:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    A.Style(arrow,"Font");arrow:SetPoint("RIGHT",-7,0);arrow:SetSize(10,20);arrow:SetText("v");arrow:SetTextColor(.74,.77,.79)
    button.faDropdown,button.faMenuAbove=arrow,above
    local text=button:GetFontString();text:ClearAllPoints();text:SetPoint("LEFT",8,0);text:SetPoint("RIGHT",-22,0)
    text:SetWordWrap(false)
    return button
end
function A.ChoiceMenu(owner,anchor,choices,current,onSelect,name,available,emptyText)
    if A.Market.pending or available and not available() then A.CloseActionMenu();return end
    local state,scope=A.FeatureState(),A.Market.scope
    local selected=1
    for i,choice in ipairs(choices)do if choice.value==current then selected=i;break end end
    -- Reuse the styled menu; keep long saved lists bounded and reachable.
    local function show(page)
        local items={};local first=(page-1)*10+1
        if #choices==0 then items[1]={text=emptyText or "No saved choices",heading=true}end
        for i=first,math.min(#choices,first+9)do
            local choice=choices[i]
            items[#items+1]={text=choice.text,selected=choice.value==current,reselect=choice.reselect,disabled=choice.disabled,action=function()
                if A.FeatureState()~=state or A.Market.scope~=scope or available and not available() then return end
                onSelect(choice.value)
            end}
        end
        if #choices>10 then
            items[#items+1]={text="Previous choices",disabled=page==1,action=function()show(page-1)end}
            items[#items+1]={text="More choices",disabled=first+9>=#choices,action=function()show(page+1)end}
        end
        A.ToggleActionMenu(owner,anchor,items,name)
    end
    show(math.floor((selected-1)/10)+1)
end
function A.RegisterSkin()
    if A.skinRegistered or not EllesmereUI or not EllesmereUI.RegisterSkin then return end
    A.skinRegistered = true
    EllesmereUI.RegisterSkin("ForeverAuction", function(skin)
        A.skin = skin
        -- Only the launcher belongs to the surrounding auction-house tab row.
        if A.auctionButton then
            if skin.Tab then skin.Tab(A.auctionButton) end
            if skin.SetTabSelection then skin.SetTabSelection(A.auctionButton,A.suite and A.suite:IsShown() and not A.suiteDetached) end
        end
    end)
end
-- Use the same opaque surface for docked content, pop-outs and price warnings.
function A.RefreshSurface()
    if A.surface then A.surface:SetColorTexture(surface,surface,surface,1) end
    local review = A.suite and A.suite.review
    if review and review.surface then review.surface:SetColorTexture(surface,surface,surface,1) end
    for _, host in pairs({A.auctionFloat, A.professionHost}) do
        if host and host.faWindowID then host:SetBackdropColor(surface,surface,surface,1) end
    end
end
function A.LayoutAuctionTab()
    local tab = A.auctionButton
    -- LibAHTab positions each button relative to its predecessor. Moving our
    -- shared button also moves every addon's tab that follows it.
    if A.tabLibrary or not tab or not AuctionHouseFrame then return end
    -- Match the native row's bottom inset, using a single corner anchor
    -- so no combination of anchors can stretch the tab.
    local native = AuctionHouseFrame.Tabs and AuctionHouseFrame.Tabs[1]
    tab:ClearAllPoints()
    tab:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -20, -28)
    if native then tab:SetHeight(native:GetHeight()) end
end
function A.RainbowColor(hue)
    local h = (hue % 1) * 6
    local sector, blend = math.floor(h), h % 1
    if sector == 0 then return 1, blend, 0
    elseif sector == 1 then return 1 - blend, 1, 0
    elseif sector == 2 then return 0, 1, blend
    elseif sector == 3 then return 0, 1 - blend, 1
    elseif sector == 4 then return blend, 0, 1
    else return 1, 0, 1 - blend end
end
function A.GlowPhase()
    return (GetTime() * A.Option("glowSpeed") / 8) % 1
end
function A.SatinColor(hue)
    local r, g, b = A.RainbowColor(hue)
    return .16 + .58 * r, .16 + .58 * g, .16 + .58 * b
end
local WAVE_STEPS = 96
local function textChannel(value, peak)
    return math.floor((.20 + .80 * value) * peak + .5)
end
function A.UpdateWaveText(font, text, suffix, phase, brightness)
    local wave = font.faTextWave
    if not wave or wave.text ~= text or wave.suffix ~= suffix or wave.brightness ~= brightness then
        wave = {text = text, suffix = suffix, brightness = brightness, glyphs = {}, frames = {}}
        -- A color escape must never split a UTF-8 glyph such as the heading separator.
        for glyph in text:gmatch("[^\128-\191][\128-\191]*") do
            table.insert(wave.glyphs, glyph)
        end
        font.faTextWave = wave
    end
    local step = math.floor(phase * WAVE_STEPS)
    if not wave.frames[step] then
        local letters = {}
        local peak = (.60 + .38 * brightness) * 255
        for i, glyph in ipairs(wave.glyphs) do
            local r, g, b = A.RainbowColor((i - 1) / #wave.glyphs - step / WAVE_STEPS)
            -- Lift deep blue toward azure so small letters stay readable.
            g = g + .34 * b * (1 - g)
            letters[i] = string.format("|cff%02x%02x%02x%s|r", textChannel(r, peak),
                textChannel(g, peak), textChannel(b, peak), glyph)
        end
        wave.frames[step] = table.concat(letters) .. suffix
    end
    A.UpdateText(font, wave.frames[step])
end
local function paintSectionGlow(glow)
    local brightness = A.Option("glowBrightness")
    local phase = A.GlowPhase()
    for i = 1, glow.count or 0 do
        local segment = glow.segments[i]
        local r, g, b = A.SatinColor(segment.position - phase)
        segment.halo:SetVertexColor(r, g, b, .025 * brightness)
        segment.soft:SetVertexColor(r, g, b, .07 * brightness)
        segment.core:SetVertexColor(r, g, b, .68 * brightness)
    end
    if glow.closed then
        local prompt = glow.owner
        A.UpdateWaveText(prompt.title, prompt.headingText, prompt.headingSuffix, phase, brightness)
    end
end
local function layoutSectionGlow(glow)
    local tab = glow.owner
    if not tab then return end
    local inset = glow.inset
    local width, height = math.max(1, tab:GetWidth() - 2*inset), math.max(1, tab:GetHeight() - 2*inset)
    if glow.width == width and glow.height == height then return end
    glow.width, glow.height = width, height
    local pathLength, offset, count = (glow.closed and 2 or 1) * width + 2 * height, 0, 0
    local step = glow.closed and math.max(3,pathLength/96) or 3
    local thicknessScale = glow.closed and 1.5 or 1
    local function edge(x1, y1, x2, y2, length)
        -- Short, joined segments keep the rainbow smooth at every corner.
        local pieces = math.max(1, math.ceil(length / step))
        for i = 1, pieces do
            count = count + 1
            local segment = glow.segments[count]
            if not segment then
                segment = {}
                for layer, thickness in pairs({halo = 4, soft = 2, core = 1.1}) do
                    local line = glow:CreateLine(nil, "OVERLAY", nil, layer == "core" and 2 or layer == "soft" and 1 or 0)
                    line:SetTexture("Interface\\Buttons\\WHITE8X8"); line:SetThickness(thickness * thicknessScale)
                    if line.SetBlendMode then line:SetBlendMode("BLEND") end
                    segment[layer] = line
                end
                glow.segments[count] = segment
            end
            local start, finish = (i - 1) / pieces, i / pieces
            segment.position = (offset + length * (start + finish) / 2) / pathLength
            for _, line in ipairs({segment.halo, segment.soft, segment.core}) do
                line:SetStartPoint("BOTTOMLEFT", glow, x1 + (x2 - x1) * start, y1 + (y2 - y1) * start)
                line:SetEndPoint("BOTTOMLEFT", glow, x1 + (x2 - x1) * finish, y1 + (y2 - y1) * finish)
                line:Show()
            end
        end
        offset = offset + length
    end
    -- Tabs leave the bottom open. A notification continues around to its starting corner.
    edge(0, 0, 0, height, height)
    edge(0, height, width, height, width)
    edge(width, height, width, 0, height)
    if glow.closed then edge(width, 0, 0, 0, width) end
    for i = #glow.segments, count + 1, -1 do
        local segment = glow.segments[i]
        segment.halo:Hide(); segment.soft:Hide(); segment.core:Hide()
    end
    glow.count = count
end
local function showGlow(owner,glow,closed)
    if not glow then
        glow = CreateFrame("Frame", nil, owner)
        glow.segments, glow.elapsed = {}, 0
        glow.closed, glow.inset = closed, closed and 1 or 3
        glow:EnableMouse(false)
        glow:SetScript("OnUpdate", function(self, elapsed)
            self.elapsed = self.elapsed + elapsed
            if self.elapsed < 1 / 30 then return end
            self.elapsed = self.elapsed % (1 / 30)
            paintSectionGlow(self)
        end)
        glow:SetScript("OnSizeChanged", layoutSectionGlow)
    end
    local changedOwner = glow.owner ~= owner
    if changedOwner then
        glow.owner = owner
        local inset=glow.inset
        glow:SetParent(owner); glow:ClearAllPoints()
        glow:SetPoint("TOPLEFT", owner, "TOPLEFT", inset, -inset)
        glow:SetPoint("BOTTOMRIGHT", owner, "BOTTOMRIGHT", -inset, inset)
        layoutSectionGlow(glow)
    end
    if changedOwner or closed then paintSectionGlow(glow) end
    if not glow:IsShown() then glow:Show() end
    return glow
end
function A.RefreshPromptGlow(frame)
    if A.Option("glow") then
        frame.promptGlow=showGlow(frame,frame.promptGlow,true)
    else
        if frame.promptGlow then frame.promptGlow:Hide() end
        A.UpdateText(frame.title, frame.headingText .. frame.headingSuffix)
    end
end
function A.CreateSectionTab(parent, text, x, callback, width)
    local tab = CreateFrame("Button", nil, parent)
    tab:SetPoint("TOPLEFT", x, -8); tab:SetSize(width or 112, 36)
    tab.selection = tab:CreateTexture(nil, "OVERLAY")
    tab.selection:SetColorTexture(.35, .9, .72, .8); tab.selection:SetSize((width or 112) - 12, 2)
    tab.selection:SetPoint("BOTTOM", 0, 2); tab.selection:Hide()
    local caption = tab:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    caption:SetAllPoints(tab); tab:SetFontString(caption); tab:SetText(text)
    tab:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    tab:SetScript("OnClick", callback)
    caption:SetWordWrap(false)
    styleFont(caption)
    return tab
end
function A.SelectSectionTab(tab, selected, enabled)
    tab:SetEnabled(enabled)
    tab.selection:SetShown(selected and not A.Option("glow"))
    if selected and A.Option("glow") then A.sectionGlow=showGlow(tab,A.sectionGlow,false)
    elseif A.sectionGlow and A.sectionGlow.owner == tab then
        A.sectionGlow:Hide(); A.sectionGlow.owner = nil
    end
    tab:GetFontString():SetTextColor(selected and 1 or .72, selected and 1 or .72, selected and 1 or .72)
end
local function paintProgress(bar)
    local value=math.max(0,math.min(1,bar.faProgressValue or 0))
    local width,height=math.max(1,bar:GetWidth()),math.max(1,bar:GetHeight())
    local animated=A.Option("glow")
    local phase=animated and A.GlowPhase() or 0
    local alpha=.60*A.Option("glowBrightness")
    local resized=bar.faPaintWidth~=width or bar.faPaintHeight~=height
    for i,segment in ipairs(bar.faSegments)do
        local start=(i-1)/#bar.faSegments
        local finish=math.min(value,i/#bar.faSegments)
        if finish>start then
            if resized or segment.finish~=finish then
                segment.finish=finish
                segment.texture:ClearAllPoints()
                segment.texture:SetPoint("TOPLEFT",bar,"TOPLEFT",start*width,0)
                segment.texture:SetSize((finish-start)*width,height)
                segment.texture:Show()
            end
            local r,g,b=A.SatinColor(start-phase)
            local rr,gg,bb=A.SatinColor(finish-phase)
            if not animated then r,g,b,rr,gg,bb=.2,.65,.55,.2,.65,.55 end
            if segment.left then
                local left,right=segment.left,segment.right
                left.r,left.g,left.b,left.a=r,g,b,alpha
                right.r,right.g,right.b,right.a=rr,gg,bb,alpha
                segment.texture:SetGradient("HORIZONTAL",left,right)
            elseif segment.texture.SetGradientAlpha then
                segment.texture:SetGradientAlpha("HORIZONTAL",r,g,b,alpha,rr,gg,bb,alpha)
            else segment.texture:SetColorTexture(r,g,b,alpha) end
        elseif segment.finish then segment.finish=nil;segment.texture:Hide() end
    end
    bar.faPaintWidth,bar.faPaintHeight=width,height
    bar.faPaintAnimated,bar.faPaintAlpha=animated,alpha
end
function A.SetProgressValue(bar,value)
    value = math.max(0, math.min(1, value or 0))
    -- Resize/show and the animation timer paint independently of status text.
    if bar.faProgressValue == value and bar.faPaintAnimated == A.Option("glow")
        and bar.faPaintAlpha == .60 * A.Option("glowBrightness") then return end
    bar.faProgressValue = value
    bar:SetValue(value)
    paintProgress(bar)
end
local function attachWave(bar, readValue)
    -- Fixed reusable gradients: no textures or color objects are allocated
    -- during animation, and only the filled portion is painted.
    bar.faSegments={}
    for i=1,24 do
        local texture=bar:CreateTexture(nil,"ARTWORK")
        texture:SetColorTexture(1,1,1,1);texture:Hide()
        if texture.SetSnapToPixelGrid then texture:SetSnapToPixelGrid(false) end
        if texture.SetTexelSnappingBias then texture:SetTexelSnappingBias(0) end
        local segment={texture=texture}
        if CreateColor and texture.SetGradient then segment.left,segment.right=CreateColor(1,1,1),CreateColor(1,1,1) end
        bar.faSegments[i]=segment
    end
    bar:SetScript("OnSizeChanged",paintProgress)
    bar:SetScript("OnShow",paintProgress)
    bar:SetScript("OnUpdate",function(self,elapsed)
        local glow=A.Option("glow")
        if not A.FrameVisible(self) then return end
        -- Repaint once when animation is switched off on an open window.
        if not glow and not readValue and self.faPaintAnimated==false then return end
        self.faElapsed=(self.faElapsed or 0)+elapsed
        if self.faElapsed<.05 then return end
        self.faElapsed=self.faElapsed%.05
        if readValue then
            local value=readValue()
            if value~=self.faProgressValue or not glow then
                A.SetProgressValue(self,value)
                return
            end
        end
        paintProgress(self)
    end)
end

function A.CreateWaveLine(parent)
    local line=CreateFrame("Frame",nil,parent)
    line:EnableMouse(false)
    line:SetPoint("TOPLEFT");line:SetPoint("TOPRIGHT");line:SetHeight(1)
    line.faProgressValue=1
    attachWave(line)
    paintProgress(line)
    return line
end

function A.CreateProgress(parent, x, y, width, readValue)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetPoint("TOPLEFT", x, y); bar:SetSize(width, 18)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetMinMaxValues(0, 1); bar:SetValue(0); bar:SetStatusBarColor(1,1,1,0)
    local bg = bar:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(bar); bg:SetColorTexture(.06, .06, .06, .9)
    attachWave(bar,readValue)
    bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.text:SetAllPoints(bar); bar.text:SetWordWrap(false)
    bar.text:SetJustifyH("CENTER");bar.text:SetJustifyV("MIDDLE")
    A.Style(bar.text, "Font")
    bar.text:SetShadowColor(0,0,0,.9);bar.text:SetShadowOffset(1,-1)
    A.SetProgressValue(bar,0)
    return bar
end
function A.UpdateProgress(bar)
    -- One shared status strip stays above every page, including item history.
    local shared=A.suite and bar==A.suite.progress
    local _, text = A.Scanner:Progress()
    local job=A.scanViewJob
    local scanPage=A.suite and A.suite.tab=="Scan"
    local dePage=A.suite and A.suite.tab=="Disenchant"
    local dePreparing=dePage and A.DEVisible() and (A.dePreviewJob or A.deJob and not A.deJob.keepRows)
    local active=A.Scanner:Busy() or A.loadJob or dePreparing
        or A.Market.sequence and A.Market.sequence.craftCandidates
        or A.HistoryPending() and not (dePage and A.HasDEResults()) or job and not job.background and scanPage
    local record=A.LatestMarketRecord()
    local complete=record and record.meta
    local snapshot=A.snapshot
    if snapshot and snapshot.fullMarket and snapshot.complete==false
        and (not complete or (snapshot.completedAt or snapshot.startedAt or 0)>=(complete.completedAt or complete.startedAt or 0)) then complete=snapshot end
    bar:SetShown(shared or active~=nil and active~=false or complete~=nil or scanPage==true)
    local foreground=A.loadJob or dePreparing
        or A.Market.sequence and A.Market.sequence.craftCandidates
    if not A.Scanner:Busy() and not foreground then
        if dePage and snapshot and snapshot.gearSummary then
            text=snapshot.complete and "DE gear updated" or "DE gear update incomplete"
        elseif complete then
            text=complete.complete and "Market updated" or "Market update incomplete"
        elseif shared or scanPage then text="No saved market scan" end
    end
    if job and not job.background and A.suite and A.suite.tab=="Scan" and bar==A.suite.progress and not A.Scanner:Busy() and not A.loadJob then
        text=job.phase=="filter" and "Filtering saved Scan results locally..." or "Sorting saved Scan results locally..."
    end
    local list=A.listRefreshStatus
    local latest=record and (record.meta.completedAt or record.meta.startedAt) or 0
    if list and list.scope==A.Market.scope and not A.Scanner:Busy() and list.at>=latest then
        text=list.text
        if not A.Market:Busy() and A.LocalViewPreparing() then
            text=text:gsub(" | List updated$","").." | Recalculating results locally..."
        end
    end
    if not A.Scanner:Busy() and not foreground and not A.Market:Busy() and not A.Market.pending then
        text=A.SavedPriceLoadingText() or text
    end
    -- A full-width status strip avoids repeated fill/reset cycles when
    -- totals are unknown or the scan changes phase. Text carries progress.
    A.SetProgressValue(bar,1);A.UpdateText(bar.text,text)
end
function A.LayoutSuite()
    local f, host = A.suite, A.suiteHost
    if not f or A.layingOutSuite then return end
    A.LayoutSuiteActions()
    if A.suiteDetached then
        A.layingOutSuite = true; A.LayoutFloatingWindow(A.auctionFloat); A.LayoutAuctionTab(); A.layingOutSuite = nil
        return
    end
    if not host then return end
    A.layingOutSuite = true
    A.FitCanvas(f, host)
    A.LayoutAuctionTab()
    A.layingOutSuite = nil
end
function A.NativeBuy()
    if AuctionHouseFrame and AuctionHouseFrameDisplayMode then
        AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
    end
end
function A.FillAuctionSearch(row)
    if not A.Market:Ready() then return end
    local frame=AuctionHouseFrame
    local bar=frame and frame.SearchBar
    local box=bar and bar.SearchBox
    if not box or not AuctionHouseFrameDisplayMode then
        A.Market:Status("The auction house search field is unavailable.");return
    end
    local name=A.ResolveName(row.key,row.link,row.name)
    if not name then A.Market:Status("Item name is loading. Alt-click again in a moment.");return end
    -- Showing the native Buy tab can reset its search box. Fill it afterwards.
    if frame.displayMode~=AuctionHouseFrameDisplayMode.Buy then A.NativeBuy() end
    name=name:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")
    if bar.SetSearchText then bar:SetSearchText(name) else box:SetText(name) end
    A.FocusFloatingWindow(nil)
    box:SetFocus()
end
function A.ActivateSuite()
    if A.activatingSuite then return false end
    if A.suiteDetached or A.WindowState("auction").detached == true then
        if A.ahOpen then A.AttachAuctionButton() end
        if not A.suiteDetached then return A.SetSuiteDetached(true) end
        A.ShowFloatingSuite(); return true
    end
    if not A.ahOpen or not AuctionHouseFrame then A.Print("Open the auction house and click its SWMG tab. Use Pop out to reopen saved prices anywhere with /sw."); return false end
    A.AttachAuctionButton()
    -- Re-selecting a shared-library tab hides its content first. Avoid that
    -- when already open, so slash navigation cannot dismiss a live review.
    if A.FrameVisible(A.suite) then return true end
    A.activatingSuite = true
    A.suiteHost:Show()
    if A.tabLibrary then A.tabLibrary:SetSelected("ForeverAuction")
    else
        AuctionHouseFrame:SetDisplayMode(A.auctionMode)
        for _, tab in ipairs(AuctionHouseFrame.Tabs or {}) do PanelTemplates_DeselectTab(tab) end
        PanelTemplates_SelectTab(A.auctionButton)
        AuctionHouseFrame:SetTitle("Shadow Wizard Money Gang")
        A.suite:Show()
    end
    -- The shared tab library hides its old content before showing the selected
    -- frame. Its parent must still be visible after that transition.
    A.suiteHost:Show()
    A.activatingSuite = false
    A.LayoutSuite()
    if A.skin and A.skin.SetTabSelection then A.skin.SetTabSelection(A.auctionButton, true) end
    return true
end
function A.AttachAuctionButton()
    if not AuctionHouseFrame or A.auctionButton then return end
    A.RegisterSkin()
    local host = CreateFrame("Frame", nil, AuctionHouseFrame)
    A.suiteHost = host
    host:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPLEFT", 2, -28)
    host:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -2, 29)
    host:Hide()
    A.surface = host:CreateTexture(nil, "BACKGROUND")
    A.surface:SetAllPoints(host); A.RefreshSurface()
    A.BuildSuite()
    if not A.suiteDetached then A.ParentCanvas(A.suite, host) end
    A.LayoutSuite()
    host:SetScript("OnSizeChanged", A.LayoutSuite)
    -- The tab library owns this proxy, never the movable content frame. Native
    -- Buy/Sell tabs may hide their registered frames while SWMG is popped out.
    local proxy = CreateFrame("Frame", nil, host); A.dockProxy = proxy
    proxy:SetAllPoints(host); proxy:Hide()
    proxy:SetScript("OnShow", function()
        if not A.suiteDetached then host:Show(); A.suite:Show() end
    end)
    proxy:SetScript("OnHide", function()
        if not A.suiteDetached and not A.activatingSuite and not A.movingSuite then A.suite:Hide(); host:Hide() end
    end)
    local lib = LibStub and LibStub.GetLibrary and LibStub:GetLibrary("LibAHTab-1-0", true)
    if lib then
        lib:CreateTab("ForeverAuction", proxy, "SWMG", "Shadow Wizard Money Gang")
        A.auctionButton, A.tabLibrary = lib:GetButton("ForeverAuction"), lib
        A.auctionButton:SetScript("OnClick", function() A.OpenSuite() end)
    else
        A.auctionMode = {}
        -- The inherited tab template appends itself to its parent's Tabs
        -- array. Keep it off Blizzard's native array.
        local tabHost = CreateFrame("Frame", nil, AuctionHouseFrame)
        A.auctionTabHost = tabHost
        tabHost:SetSize(1, 1)
        tabHost:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPLEFT")
        local tab = CreateFrame("Button", "ForeverAuctionAHTab", tabHost, "AuctionHouseFrameDisplayModeTabTemplate")
        A.auctionButton = tab
        tab:SetText("SWMG"); PanelTemplates_TabResize(tab, 20, nil, 65)
        tab:SetPoint("TOPLEFT", tabHost, "TOPLEFT", 0, 0)
        PanelTemplates_DeselectTab(tab)
        tab:SetScript("OnClick", function() A.OpenSuite() end)
        tab:Show()
    end
    if A.skin and A.skin.Tab then A.skin.Tab(A.auctionButton) end
    if not lib then
        A.LayoutAuctionTab()
        AuctionHouseFrame:HookScript("OnShow", A.LayoutAuctionTab)
    end
    hooksecurefunc(AuctionHouseFrame, "SetDisplayMode", function(_, mode)
        if not A.suiteDetached and not A.activatingSuite and not A.movingSuite and mode ~= A.auctionMode then
            A.suite:Hide()
            PanelTemplates_DeselectTab(A.auctionButton)
            if A.skin and A.skin.SetTabSelection then A.skin.SetTabSelection(A.auctionButton, false) end
        end
    end)
    A.suite:HookScript("OnShow", function()
        A.LayoutSuite()
        if not A.suite.tab then A.SelectSuiteTab("Home") end
        if A.skin and A.skin.SetTabSelection then A.skin.SetTabSelection(A.auctionButton, not A.suiteDetached) end
    end)
    A.suite:HookScript("OnHide", function() if not A.activatingSuite and not A.movingSuite and not A.suiteDetached then host:Hide() end end)
    if not A.suiteDetached then A.suite:Hide() end
end
