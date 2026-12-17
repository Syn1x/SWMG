local _, A = ...
local M = A.Market
local cached

local function validPrice(n)
    return type(n)=="number" and n>0 and n<1e14
end
-- The Companion's Market view reads up to fourteen UTC days for a base item.
-- Its own accessor enforces the active realm and the player's delivery settings.
local function companion()
    local stub = _G.LibStub
    local ace = type(stub) == "table" and type(stub.GetLibrary) == "function" and stub:GetLibrary("AceAddon-3.0", true)
    return ace and type(ace.GetAddon) == "function" and ace:GetAddon("BootyBayBroker", true)
end

function A.BrokerHistoryStatus()
    local addon=companion()
    if not addon then return "Enable the BBB Companion addon to see its daily market values." end
    if type(addon.PriceMarketByDay) ~= "function" then return "This Companion version does not provide daily price history." end
    if type(addon.PriceMarketByDayHeld) == "function" then
        local ok,held=pcall(addon.PriceMarketByDayHeld,addon)
        if not ok or not held then return "The Companion has no daily price history available for this market yet." end
    end
    return "Purple points show the days the Companion supplies for the selected item."
end

local historyCache
function A.BrokerDailyHistory(key, days)
    if M.neutralScope then return end
    if not A.ViewChoice("brokerHistory", false) or not key or (key.itemSuffix or 0) ~= 0
        or (key.battlePetSpeciesID or 0) ~= 0 or not key.itemID or key.itemID <= 0 then return end
    if (key.itemLevel or 0) > 0 then
        local _, _, _, baseLevel = C_Item.GetItemInfo(key.itemID)
        if baseLevel ~= key.itemLevel then return end
    end
    local addon = companion()
    local get = addon and addon.PriceMarketByDay
    if type(get) ~= "function" then return end
    local now = time()
    local today = math.floor(now / 86400)
    local cache = historyCache
    if not cache or cache.addon ~= addon or cache.get ~= get or cache.scope ~= M.scope
        or cache.id ~= key.itemID or cache.days ~= days or cache.today ~= today then
        cache = {addon=addon, get=get, scope=M.scope, id=key.itemID, days=days, today=today}
        historyCache = cache
    end
    if cache.readAt and now >= cache.readAt and now < cache.readAt + 15 then return cache.series end
    cache.readAt = now
    local ok, daily, lastDay = pcall(get, addon, key.itemID)
    if not ok or type(daily) ~= "table" or type(lastDay) ~= "number" or lastDay ~= math.floor(lastDay)
        or lastDay >= today or lastDay < today - days then cache.series = nil; return end
    local points, low, high = {}
    for i = 1, 14 do
        local day, price = lastDay - 14 + i, daily[i]
        if day >= today - days and validPrice(price) and price == math.floor(price) then
            points[#points+1] = {at=day*86400, price=price}
            low, high = math.min(low or price,price), math.max(high or price,price)
        end
    end
    if #points == 0 then cache.series = nil; return end
    local old = cache.series and cache.series.points
    if old and #old == #points then
        local same = true
        for i, p in ipairs(points) do
            if old[i].at ~= p.at or old[i].price ~= p.price then same = false; break end
        end
        if same then return cache.series end
    end
    cache.series = {points=points, low=low, high=high, first=points[1].at, last=points[#points].at}
    return cache.series
end

function A.BrokerChartBounds(series, low, high, first, last)
    if not series then return low, high, first, last end
    return math.min(low or series.low, series.low), math.max(high or series.high, series.high),
        math.min(first or series.first, series.first), math.max(last or series.last, series.last)
end

A.BrokerChartLabel = "|cffc6a3ffBBB daily|r"
function A.DrawBrokerHistory(plot, series, first, last, low, high, width, height, inset)
    local dots, lines = plot.brokerDots, plot.brokerLines
    if not series and not dots then return end
    if not dots then dots, lines = {}, {}; plot.brokerDots, plot.brokerLines = dots, lines end
    local used, edges, previous = 0, 0, nil
    if series then
        for i, point in ipairs(series.points) do
            local x = last == first and width/2 or (point.at-first)/(last-first)*width
            local y = high == low and height/2 or inset+(point.price-low)/(high-low)*(height-2*inset)
            local dot = dots[i]
            if not dot then
                dot = CreateFrame("Frame", nil, plot); dots[i] = dot
                dot:SetSize(8,8); dot:EnableMouse(true)
                local fill = dot:CreateTexture(nil, "OVERLAY"); fill:SetSize(4,4); fill:SetPoint("CENTER")
                fill:SetColorTexture(.78,.64,1)
                A.HelpTip(dot, "BBB daily market value", function()
                    return date("!%Y-%m-%d",dot.pointData.at).." UTC  |  "..A.MoneyText(dot.pointData.price)
                end)
            end
            dot.pointData = point; dot:ClearAllPoints(); dot:SetPoint("CENTER",plot,"BOTTOMLEFT",x,y); dot:Show()
            if previous and point.at == previous.pointData.at + 86400 then
                edges = edges + 1
                local line = lines[edges] or plot:CreateLine(nil,"ARTWORK"); lines[edges] = line
                line:SetThickness(1.5); line:SetColorTexture(.78,.64,1,.95)
                line:SetStartPoint("CENTER",previous,0,0); line:SetEndPoint("CENTER",dot,0,0); line:Show()
            end
            previous, used = dot, i
        end
    end
    for i=used+1,#dots do dots[i]:Hide() end
    for i=edges+1,#lines do lines[i]:Hide() end
end

local function exactReference(key,link)
    if (key.battlePetSpeciesID or 0)~=0 then return end
    local suffix=key.itemSuffix or 0
    if suffix~=0 and not link and C_AuctionHouse.GetItemKeySampleLink then
        link=C_AuctionHouse.GetItemKeySampleLink(key)
    end
    if type(link)=="string" and A.ItemID(link)==key.itemID then
        local actual=tonumber(link:match("item:%d+:[^:|]*:[^:|]*:[^:|]*:[^:|]*:[^:|]*:([%-]?%d+)")) or 0
        if actual==suffix then return link end
    end
    if suffix==0 then return key.itemID end
    -- The documented item-string form keeps a saved random suffix even offline.
    return "item:"..key.itemID.."::::::"..suffix
end

local function localObservation(key)
    local q=A.MarketEstimate(key)
    if q.ambiguous then return end
    local at,price,quantity,starting,commodity=q.at,q.price,q.quantity,q.starting,q.commodity
    -- A focused search can finish after this row was seen but before its
    -- enclosing scan completed. Compare item observation times, not scan end times.
    local p=A.NewerLivePoint(q.key or key,0)
    if p and (not at or p.at>=at or not price and quantity~=0) then
        at,price,quantity,starting,commodity=p.at,p.price,p.quantity,p.basis=="starting",p.commodity
    end
    if type(at)~="number" or at<=0 or at>time() or at<time()-A.HISTORY_SECONDS then return end
    if quantity==0 then return {label="SWMG",description="SWMG scan",at=at,empty=true,quantity=0} end
    if not validPrice(price) then return end
    local catalogue=starting and not commodity
    return {label=catalogue and "SWMG ask" or "SWMG",description=catalogue and "SWMG catalogue starting ask" or "SWMG unit ask",
        price=price,at=at,quantity=quantity,catalogue=catalogue}
end

local function itemFacts(key,ref,observation)
    local facts={"Item ID "..key.itemID}
    if ref then
        local _,_,_,level,_,category,subtype,stack,_,_,vendor=C_Item.GetItemInfo(ref)
        if subtype and subtype~="" then facts[#facts+1]=subtype
        elseif category and category~="" then facts[#facts+1]=category end
        if level and level>0 then facts[#facts+1]="Item level "..level end
        if stack and stack>1 then facts[#facts+1]="Stack "..stack end
        if vendor and vendor>0 then facts[#facts+1]="Vendor "..A.Money(vendor) end
    end
    if observation and observation.quantity then facts[#facts+1]="Last seen stock "..observation.quantity end
    return table.concat(facts,"    |    ")
end

function A.SelectedItemPrices(row)
    local key=row and row.key
    if type(key)~="table" or type(key.itemID)~="number" or key.itemID<=0 then return end
    local link=row.link or row.item and row.item.link or row.recipe and row.recipe.link
    local api=not M.neutralScope and _G.BootyBayBrokerAPI
    local getter=type(api)=="table" and api.VERSION==1 and api.GetItemPrice
    local token,revision,now=A.Key(key),A.PriceRevision(),time()
    local focus=A.archiveIndex and A.archiveIndex.focus
    local history=focus and focus.token==token and focus.h
    if cached and cached.token==token and cached.link==link and cached.getter==getter and cached.history==history
        and cached.revision==revision and cached.metadata==A.itemDataRevision and now>=cached.readAt and now<cached.readAt+15 then return cached end

    local report={token=token,link=link,getter=getter,history=history,revision=revision,metadata=A.itemDataRevision,readAt=now}
    report.swmg=localObservation(key)
    local ref=exactReference(key,link)
    report.ref=ref
    if ref and type(getter)=="function" then
        local ok,price,source,age=pcall(getter,ref)
        if ok and validPrice(price) and price==math.floor(price) and (source=="scan" or source=="delivered") then
            local dated=type(age)=="number" and age>=0 and age<now and age==math.floor(age)
            report.bbb={label="BBB",description=source=="scan" and "BBB scan value" or "BBB delivered value",
                price=price,at=dated and now-age or nil}
        end
    end
    local own,broker=report.swmg,report.bbb
    -- A catalogue starting ask can represent a bid or a whole stack.
    if broker and (not own or own.catalogue or broker.at and broker.at>own.at) then
        report.first,report.second=broker,own
    else report.first,report.second=own,broker end
    report.facts=itemFacts(key,ref,own)
    report.revision=A.PriceRevision()
    cached=report
    return report
end

local function quoteLine(q,short)
    local value=q.empty and "No listings" or A.Money(q.price)
    local age=q.at and A.PriceAge(q.at) or "age unknown"
    if short then return q.label.." "..value.." "..age:gsub(" old$","") end
    return q.description.."  "..value.."  "..age
end
local function detailText(report, historyPending)
    local lines={}
    if report.first then lines[1]=quoteLine(report.first) end
    if report.second then lines[#lines+1]=quoteLine(report.second) end
    if not report.swmg then lines[#lines+1]=historyPending and "Checking saved SWMG prices..." or "SWMG price unavailable" end
    if report.getter and not report.bbb then lines[#lines+1]="BBB value unavailable" end
    return table.concat(lines,"    |    ")
end
function A.RefreshItemPriceCaption(view)
    local report=A.SelectedItemPrices(view.item)
    if not report then return end
    A.UpdateText(view.caption,detailText(report,view.chartPending))
    A.UpdateText(view.facts,report.facts)
    local command=_G.SlashCmdList and _G.SlashCmdList.ACECONSOLE_BBB
    view.brokerMarket:SetShown(report.ref~=nil and type(report.getter)=="function" and type(command)=="function" and _G.SLASH_ACECONSOLE_BBB1=="/bbb")
    view.brokerLink:SetShown(report.ref~=nil)
end

-- A price label doubles as the link to the existing item history view.
function A.BuildItemPriceControl(parent,title,width)
    local b=CreateFrame("Button",nil,parent)
    b:SetSize(width,26)
    if title then b:SetPoint("TOPLEFT",title,"TOPRIGHT",4,0) end
    b.title,b.priceWidth=title,width
    local text=b:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    text:SetAllPoints(b);text:SetJustifyH(title and "RIGHT" or "LEFT");text:SetJustifyV("MIDDLE")
    text:SetWordWrap(false);A.Style(text,"Font");b.text=text
    b:SetScript("OnEnter",function(self)
        if not self.row then return end
        local report=A.SelectedItemPrices(self.row)
        GameTooltip:SetOwner(self,"ANCHOR_RIGHT");GameTooltip:ClearLines()
        if report.ref then
            if type(report.ref)=="string" then GameTooltip:SetHyperlink(report.ref) else GameTooltip:SetItemByID(report.ref) end
        end
        GameTooltip:AddLine(report.facts,.78,.81,.83,true)
        GameTooltip:AddLine(detailText(report),.85,.87,.89,true)
        GameTooltip:AddLine(A.FrameVisible(A.suite) and "Click for price history and the BBB item page." or "Click to copy the BBB item link.",.78,.81,.83,true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave",function()GameTooltip:Hide()end)
    b:SetScript("OnClick",function(self)
        if not self.row or M.pending then return end
        if A.FrameVisible(A.suite) then A.ShowPriceHistory(self.row,A.suite.tab=="Disenchant")
        else A.CopyBrokerItemLink(self,self,self.row) end
    end)
    b:Hide()
    return b
end
function A.UpdateItemPriceControl(b,row,titleWidth)
    local report=A.SelectedItemPrices(row)
    if b.urlField and (not report or b.urlItem~=row.key.itemID) then b.urlField:Hide() end
    b.row=report and row or nil
    if b.title then
        local width=report and titleWidth-b.priceWidth-4 or titleWidth
        if b.title:GetWidth()~=width then b.title:SetWidth(width) end
    end
    b:SetShown(report~=nil)
    if not report then return end
    local text=report.first and quoteLine(report.first,true) or "Item info"
    if report.second then text=text.."\n"..quoteLine(report.second,true) end
    A.UpdateText(b.text,text)
end

function A.BrokerItemURL(row)
    local id=row and row.key and row.key.itemID
    if type(id)~="number" or id<=0 or id~=math.floor(id) or (row.key.battlePetSpeciesID or 0)~=0 then return end
    local name=C_Item.GetItemInfo(id) or row.name or ""
    local slug=name:lower():gsub("'",""):gsub("[^a-z0-9]+","-"):gsub("^%-",""):gsub("%-$","")
    local url="https://bootybaybroker.com/forever/item/"..id.."/"..(slug~="" and slug or "item")
    local region=GetCurrentRegion and GetCurrentRegion()
    local faction=UnitFactionGroup and UnitFactionGroup("player")
    local params={}
    if region==1 or region==3 then params[#params+1]="region="..(region==1 and "us" or "eu") end
    if faction=="Horde" or faction=="Alliance" then params[#params+1]="faction="..faction:lower() end
    return url..(#params>0 and "?"..table.concat(params,"&") or "")
end

function A.CopyBrokerItemLink(parent,anchor,row)
    local url=A.BrokerItemURL(row)
    if not url then return end
    local edit=parent.urlField
    if not edit then
        edit=A.CreateTextField(parent);parent.urlField=edit
        edit:SetAllPoints(anchor);edit:SetAutoFocus(false)
        edit:SetScript("OnEditFocusLost",function(self)self:Hide() end)
        edit:SetScript("OnEscapePressed",function(self)self:ClearFocus();self:Hide() end)
        edit:SetScript("OnEnterPressed",edit:GetScript("OnEscapePressed"))
    end
    parent.urlItem=row.key.itemID
    edit:SetText(url);edit:Show();edit:SetFocus();edit:HighlightText()
end
