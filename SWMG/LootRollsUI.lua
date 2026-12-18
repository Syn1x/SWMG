local _, A = ...
local R=A.LootRolls
local choiceColor={Need="73e2b7",Greed="edc275",Transmog="c4a0f2",Disenchant="b3a0f2",Pass="92989f",Waiting="92989f"}
local function text(parent,role,right)
    local label=parent:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    A.TextRole(label,role)
    A.SingleLineItemCell(label)
    label:SetJustifyH(right and "RIGHT" or "LEFT")
    return label
end
local function place(widget,x,y,width,height)
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT",x,-y)
    widget:SetSize(width,height)
end
local function fill(frame,r,g,b,a)
    local t=frame:CreateTexture(nil,"BACKGROUND")
    t:SetAllPoints(frame);t:SetColorTexture(r,g,b,a)
    return t
end
local function itemTip(self)
    local r=self.data
    if not r or not GameTooltip then return end
    GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
    if r.link then GameTooltip:SetHyperlink(r.link)
    elseif r.name then GameTooltip:SetText(r.name)
    else GameTooltip:Hide();return end
    GameTooltip:Show()
end
local function hideTip(self)
    if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
end
local function card(frame)
    local c=CreateFrame("Frame",nil,frame)
    c.rows={}
    local item=CreateFrame("Frame",nil,c)
    c.item=item
    fill(item,.15,.16,.17,.92)
    item.icon=A.CreateItemIcon(item,22)
    item.name=text(item,"title")
    item:EnableMouse(true);item:SetScript("OnEnter",itemTip);item:SetScript("OnLeave",hideTip)
    item:SetScript("OnHide",hideTip)
    c.status=text(c,"muted")
    c.time=text(c,"muted",true)
    return c
end
local function playerRow(parent)
    local row=CreateFrame("Frame",nil,parent)
    row.highlight=fill(row,.84,.60,.13,.19)
    row.name=text(row,"number")
    row.choice=text(row,"muted")
    row.value=text(row,"number",true)
    A.SingleLineRowName(row)
    return row
end

local function showCard(c,r,width,pitch)
    c.item.data=r
    place(c.item,0,0,width,28)
    c.item.icon:SetTexture(r.icon or 134400)
    local color=A.ItemQualityHex(r.quality) or (r.link and r.link:match("^|c(%x%x%x%x%x%x%x%x)")) or "ffebebeb"
    place(c.item.name,33,0,width-39,28)
    c.item.name:SetText("|c"..color..(r.name or "Loading item...").."|r"..((r.count or 1)>1 and " x"..r.count or ""))
    local y=30
    local choiceWidth=math.floor(width*.30)
    local choiceX=width-choiceWidth-44
    for i,p in ipairs(r.players) do
        local row=c.rows[i] or playerRow(c)
        c.rows[i]=row
        place(row,0,y,width,pitch)
        place(row.name,7,0,choiceX-13,pitch)
        place(row.choice,choiceX,0,choiceWidth,pitch)
        place(row.value,width-43,0,36,pitch)
        row.highlight:SetShown(p.won==true)
        local class=RAID_CLASS_COLORS and RAID_CLASS_COLORS[p.class]
        if class then row.name:SetTextColor(class.r,class.g,class.b)
        else row.name:SetTextColor(.9,.91,.92) end
        row.name:SetText(p.name)
        local choice=p.choice
        if r.finished and choice=="Waiting" then choice=r.passed and "Pass" or "--" end
        row.choice:SetText("|cff"..(choiceColor[choice] or choiceColor.Waiting)..choice.."|r")
        row.value:SetText(p.roll and tostring(p.roll) or "--")
        row:Show()
        y=y+pitch
    end
    for i=#r.players+1,#c.rows do c.rows[i]:Hide() end
    place(c.status,7,y+1,width-(r.finished and 14 or 68),pitch)
    place(c.time,width-56,y+1,49,pitch)
    c.status:SetText(r.winner and "|cffffd570Won by "..r.winner.name.."|r" or r.passed and "Everyone passed"
        or #r.players==0 and "Waiting for rolls" or "Rolling...")
    c:Show()
    return y+pitch+4
end

function R:Scroll(delta)
    local offset=math.max(0,math.min(#self.rolls-2,self.offset+delta))
    if offset~=self.offset then self.offset=offset;self:Render() end
end
local function arrow(parent,dir,x)
    local b=A.CreateActionButton(parent)
    b:SetSize(22,20);b:SetPoint("TOPRIGHT",x,-3)
    A.CreateChevron(b,dir):SetPoint("CENTER")
    b:SetScript("OnClick",function() R:Scroll(-dir) end)
    return b
end
local function create()
    local f=CreateFrame("Frame","SWMGLootTracker",UIParent)
    f:Hide()
    f:SetMovable(true);f:EnableMouse(true);f:SetClampedToScreen(true)
    f:SetFrameStrata("MEDIUM")
    local pos=A.WindowState("lootRolls")
    local w,h=A.WindowScreen()
    f:SetPoint("TOP",UIParent,"BOTTOMLEFT",(tonumber(pos.x) or .78)*w,(tonumber(pos.top) or .60)*h)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart",function(self) self:StartMoving() end)
    f:SetScript("OnDragStop",function(self)
        self:StopMovingOrSizing()
        local x,y=self:GetCenter(),self:GetTop()
        local sw,sh=A.WindowScreen()
        if not x or not y then return end
        local saved=A.WindowState("lootRolls")
        saved.x,saved.top=x/sw,y/sh
        self:ClearAllPoints();self:SetPoint("TOP",UIParent,"BOTTOMLEFT",x,y)
    end)
    fill(f,.065,.065,.07,.9)
    f.accent=A.CreateWaveLine(f)
    local title=text(f,"heading");place(title,9,0,112,26);title:SetText("SW Loot")
    f.page=text(f,"muted",true)
    f.page:SetPoint("TOPRIGHT",-58,0);f.page:SetSize(100,26)
    f.up,f.down=arrow(f,1,-30),arrow(f,-1,-5)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel",function(_,delta) R:Scroll(-delta) end)
    f.cards={card(f),card(f)}
    local elapsed=0
    f:SetScript("OnUpdate",function(_,dt)
        elapsed=elapsed+dt
        if elapsed>=.25 then elapsed=0;R:Tick() end
    end)
    return f
end

function R:UpdateTimers(now)
    for _,c in ipairs(self.frame.cards) do
        local r=c.item.data
        if r then
            local left=math.ceil(r.deadline-now)
            A.UpdateText(c.time,not r.finished and left>0 and (left.."s") or "")
        end
    end
end
function R:Render()
    local n=#self.rolls
    if n==0 then return end
    local f=self.frame or create()
    self.frame=f
    local size=A.Option("fontSize")
    local width,pitch=math.max(248,18*size),math.max(17,size+4)
    self.offset=math.min(self.offset,math.max(0,n-2))
    f.up:SetShown(n>2);f.down:SetShown(n>2)
    f.up:SetEnabled(self.offset>0);f.down:SetEnabled(self.offset+2<n)
    f.page:SetText(n>2 and (self.offset+1).."-"..(self.offset+2).." / "..n or "")
    local y=26
    for i,c in ipairs(f.cards) do
        local r=self.rolls[self.offset+i]
        if r then
            local height=showCard(c,r,width-8,pitch)
            place(c,4,y,width-8,height)
            y=y+height
        else
            c.item.data=nil;c:Hide()
        end
    end
    f:SetSize(width,y+2)
    self:UpdateTimers(GetTime())
    f:Show()
end
