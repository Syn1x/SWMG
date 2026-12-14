local _,A=...
local WIDTH, PAGE, PITCH = 528, 8, 25
local windows={5,15,30}

local function label(parent,x,y,w,role,align)
    local text=parent:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    text:SetPoint("TOPLEFT",x,-y);text:SetSize(w,22)
    text:SetJustifyH(align or "LEFT");A.SingleLineItemCell(text)
    return A.TextRole(text,role)
end

local function money(value,partial)
    if partial and value==0 then value=nil end
    return A.MoneyText(value)..(partial and value and "+" or "")
end

local function remaining(seconds)
    if seconds>=3600 then return math.floor(seconds/3600).."h "..(math.floor(seconds/60)%60).."m" end
    return string.format("%dm %02ds",math.floor(seconds/60),seconds%60)
end

local function refresh(panel)
    local schedule,live=A.AuctionMailSchedule()
    local now=time()
    local rows=schedule and schedule.rows or {}
    local count=#rows
    panel.offset=math.max(0,math.min(panel.offset,count-PAGE))
    if panel.updated==now and panel.schedule==schedule and panel.live==live
        and panel.drawnOffset==panel.offset and panel.revision==A.itemDataRevision then return end
    panel.updated,panel.schedule,panel.live=now,schedule,live
    panel.drawnOffset,panel.revision=panel.offset,A.itemDataRevision
    local shown=math.min(count,PAGE)
    if panel.shownRows~=shown then
        panel.shownRows=shown
        panel:SetHeight(149+math.max(1,shown)*PITCH)
    end
    A.UpdateText(panel.source,schedule and ((live and "Checked " or "Saved ")..date("%H:%M:%S",schedule.at)
        .."  ·  "..schedule.cut.."% fee") or "No auction data")

    -- Totals are cumulative. Stop before the untimed rows, which belong only
    -- in the overall estimate and at the end of the scrolling list.
    local index=0
    for i,minutes in ipairs(windows) do
        local untilTime=now+minutes*60
        while rows[index+1] and rows[index+1].due>0 and rows[index+1].due<=untilTime do index=index+1 end
        local last=rows[index]
        local value=last and last.through or (schedule and schedule.timed and 0 or nil)
        A.UpdateText(panel.amounts[i],money(value,last and last.partial))
    end
    panel.empty:SetShown(count==0)
    if count==0 then
        A.UpdateText(panel.empty,not schedule and "Visit the auction house to check incoming gold."
            or schedule.unknown and "Refresh your auctions to check pending mail." or "No payouts pending.")
    end
    for i,line in ipairs(panel.lines) do
        local sale=rows[panel.offset+i]
        line:SetShown(sale~=nil)
        if sale then
            local timed=sale.due>0
            A.UpdateText(line.wait,timed and remaining(sale.due-now) or "--")
            if line.sale~=sale or line.revision~=A.itemDataRevision then
                line.sale,line.revision=sale,A.itemDataRevision
                A.UpdateText(line.clock,timed and date("%H:%M:%S",sale.due) or "Unknown")
                local name=sale.key and A.ItemLabel(sale) or "Saved payout"
                if (sale.quantity or 0)>1 then name=sale.quantity.." × "..name end
                A.UpdateText(line.item,name)
                A.UpdateText(line.amount,money(sale.net,sale.unknown))
            end
        end
    end
    local hint=count==0 and "" or schedule.untimed and "Cumulative · Timed sales only"
        or schedule.unknown and "Cumulative · Known amounts only" or "Totals include earlier payouts"
    A.UpdateText(panel.hint,hint)
    A.UpdateText(panel.range,count>PAGE and ("Scroll  "..(panel.offset+1).."-"..(panel.offset+shown).." / "..count) or "")
end

local function createPanel(button)
    local p=CreateFrame("Frame",nil,button:GetParent(),"BackdropTemplate")
    p:SetWidth(WIDTH);p:SetPoint("TOPRIGHT",button,"BOTTOMRIGHT",0,0)
    p:SetClampedToScreen(true);p:SetFrameStrata("DIALOG")
    p:SetFrameLevel(button:GetFrameLevel()+50)
    p:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",edgeFile="Interface\\Buttons\\WHITE8X8",edgeSize=1})
    p:SetBackdropColor(.055,.055,.055,1);p:SetBackdropBorderColor(.30,.30,.30,1)
    p:EnableMouse(true);p:EnableMouseWheel(true)
    p.Refresh=refresh;p.offset=0;p.amounts={};p.lines={}
    label(p,12,8,220,"title"):SetText("Estimated auction payouts")
    p.source=label(p,236,8,280,"muted","RIGHT")
    for i,minutes in ipairs(windows) do
        local x=12+(i-1)*168
        label(p,x,36,168,"heading","CENTER"):SetText("Within "..minutes.." min")
        p.amounts[i]=label(p,x,58,168,"number","CENTER")
    end
    local divider=p:CreateTexture(nil,"ARTWORK")
    divider:SetPoint("TOPLEFT",12,-85);divider:SetSize(WIDTH-24,1);divider:SetColorTexture(.23,.23,.23,1)
    label(p,12,89,80,"heading"):SetText("Local time")
    label(p,98,89,72,"heading"):SetText("In")
    label(p,176,89,188,"heading"):SetText("Sale")
    label(p,368,89,148,"heading","RIGHT"):SetText("After fee")
    p.empty=label(p,12,115,WIDTH-24,"muted","CENTER")
    for i=1,PAGE do
        local line=CreateFrame("Frame",nil,p)
        line:SetPoint("TOPLEFT",0,-113-(i-1)*PITCH);line:SetSize(WIDTH,PITCH)
        line.clock=label(line,12,0,80,"number")
        line.wait=label(line,98,0,72,"muted")
        line.item=label(line,176,0,188,"number")
        line.amount=label(line,368,0,148,"number","RIGHT")
        p.lines[i]=line
    end
    p.hint=label(p,12,0,320,"muted")
    p.range=label(p,0,0,178,"muted","RIGHT")
    p.hint:ClearAllPoints();p.hint:SetPoint("BOTTOMLEFT",12,10)
    p.range:ClearAllPoints();p.range:SetPoint("BOTTOMRIGHT",-12,10)
    p:SetScript("OnMouseWheel",function(self,delta)
        self.offset=self.offset-delta
        self:Refresh()
    end)
    p:SetScript("OnEnter",function(self) self.closeAt=nil end)
    p:SetScript("OnLeave",function(self) self.closeAt=GetTime()+.12 end)
    p:SetScript("OnHide",function(self) self.schedule=nil end)
    -- A short grace period bridges the two hover targets. No timer runs
    -- while the panel is hidden, and the countdown uses saved timestamps.
    p:SetScript("OnUpdate",function(self)
        if self.closeAt and GetTime()>=self.closeAt then self:Hide()
        elseif self.updated~=time() then self:Refresh() end
    end)
    p:Hide()
    return p
end

function A.AttachAuctionETA(button)
    button:SetScript("OnEnter",function(self)
        local panel=self.panel or createPanel(self)
        self.panel=panel
        if not panel:IsShown() then panel.offset=0 end
        panel.closeAt=nil
        panel:Refresh();panel:Show()
    end)
    button:SetScript("OnLeave",function(self)
        if self.panel then self.panel.closeAt=GetTime()+.12 end
    end)
    button:GetParent():HookScript("OnHide",function() if button.panel then button.panel:Hide() end end)
end
