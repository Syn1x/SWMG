local _,A=...
local M=A.Market
local LIMIT=100
local colors={match="8accca",sent="a9c3e6",success="84d796",warning="e6c07b",error="ef9696"}
local function session()
    local s=A.sniperActivity
    if not s or s.scope~=M.scope or s.db~=A.db then
        s={scope=M.scope,db=A.db,entries={},revision=0}
        A.sniperActivity=s
    end
    return s
end

-- Keep only scalar observations. The log must not retain an order's auction
-- book or redraw frames in the hardware-click path.
function A.LogSniperActivity(order,kind,title,detail,quantity,total)
    if not order or order.scope~=M.scope or not order.result then return end
    local s=session()
    local plan=order.plan
    local e={at=time(),kind=kind,title=title,detail=detail,name=order.result.name or order.text,
        quantity=quantity or plan.quantity,total=total or plan.total,cap=order.cap,
        auctionID=not order.result.commodity and plan.row and plan.row.auctionID or nil}
    table.insert(s.entries,1,e)
    if #s.entries>LIMIT then s.entries[LIMIT+1]=nil end
    s.revision=s.revision+1
    return e
end

function A.SniperMatchSeen(order)
    local plan=order.plan
    local row=plan.row
    if not row then order.lastMatch=nil;return end
    local previous=order.lastMatch
    if previous and previous.quantity==plan.quantity and previous.total==plan.total
        and (order.result.commodity or previous.auctionID==row.auctionID) then return end
    order.lastMatch=A.LogSniperActivity(order,"match","Stack found","Eligible at the selected unit cap and buy mode.")
end
function A.SniperQuoteRequested(p)
    local entry=p.sniperOrder.lastMatch
    if entry and not entry.quoteRequested then
        entry.quoteRequested=true
        if entry.quantity~=p.quantity then
            entry.detail="Found "..entry.quantity.." eligible units. Requested "..p.quantity.." within the price cap and available budget."
            entry.quantity,entry.total=p.quantity,p.previewTotal
        end
        local log=session()
        log.revision=log.revision+1
    end
end

function A.SniperDatabaseError(event,code,text)
    local errors=Enum and Enum.AuctionHouseError
    return event=="AUCTION_HOUSE_SHOW_ERROR" and code==(errors and errors.DatabaseError or 10)
        or (event=="AUCTION_HOUSE_SHOW_ERROR" or event=="UI_ERROR_MESSAGE") and text and text==ERR_AUCTION_DATABASE_ERROR
end
local function errorTitle(event,code,text)
    if A.SniperDatabaseError(event,code,text) then return "Internal auction error" end
    local errors=Enum and Enum.AuctionHouseError
    if event=="AUCTION_HOUSE_SHOW_ERROR" and errors and code~=nil then
        if code==errors.ItemNotFound then return "Listing unavailable" end
    end
    if text and text==ERR_ITEM_NOT_FOUND then return "Listing unavailable" end
    return event=="COMMODITY_PRICE_UNAVAILABLE" and "Quote unavailable" or "Purchase unconfirmed"
end
local function eventDetail(event,code)
    return event and (event..(code~=nil and (" ("..tostring(code)..")") or ""))
end
function A.SniperTradeFailed(p,reason,event,code,serverText)
    local title=p.sniperFailureTitle or errorTitle(event,code,serverText)
    if event=="COMMODITY_PURCHASE_FAILED" and not p.sniperFailureTitle then title="Purchase failed" end
    if title=="Purchase unconfirmed" and p.action=="StartCommoditiesPurchase" then title="Quote interrupted" end
    local e=A.LogSniperActivity(p.sniperOrder,"error",title,reason,p.quantity,p.rejectedQuote or p.total or p.previewTotal or p.maxTotal)
    if not e then return end
    if p.kind=="commodity" then
        e.cap,e.previewTotal,e.quotedUnit=p.limit,p.previewTotal,p.unit
        e.quoted=p.rejectedQuote~=nil or p.total~=nil
        if p.sniperComparison then
            e.comparison=p.sniperComparison
        elseif p.rejectedQuote and p.unit>p.limit then
            e.comparison="WoW "..A.Money(p.unit).." each  ·  Cap "..A.Money(p.limit)
        elseif p.rejectedQuote and p.rejectedQuote>p.maxTotal then
            e.comparison=A.Money(p.rejectedQuote-p.maxTotal).." over  ·  Quote "..A.Money(p.rejectedQuote).."  ·  Max "..A.Money(p.maxTotal)
        elseif title=="Quote interrupted" then
            e.comparison="Stopped before buy submission"
        end
    end
    e.event=eventDetail(event,code)
    -- A generic failure may be followed in this frame by the localized
    -- diagnostic for the same transaction. Never use it to submit a retry.
    if event=="COMMODITY_PURCHASE_FAILED" then
        e.failedFrame,e.serial,e.call=GetTime(),M.serial,p.call
    end
end
function A.SniperFailureDetail(event,code,text)
    local s=A.sniperActivity
    local e=s and s.entries[1]
    if not e or e.failedFrame~=GetTime() or e.call~=M.lastTradeCall or e.serial~=M.serial
        or s.scope~=M.scope or s.db~=A.db or M.job or M.pending then return end
    local title=errorTitle(event,code,text)
    local detail=eventDetail(event,code)
    if e.extraEvent==detail or e.extraText and e.extraText==text then return end
    if title~="Purchase unconfirmed" then e.title=title end
    e.extraEvent,e.extraText=detail,text
    s.revision=s.revision+1
    local f=A.suite
    if f and f.tab=="Sniper" and f.sniper and A.FrameVisible(f) then A.RefreshSniperActivity(f.sniper.activityLog) end
end

local function showDetail(row)
    local e=row.entry
    if not e then return end
    GameTooltip:SetOwner(row,"ANCHOR_LEFT")
    GameTooltip:SetText(e.title)
    GameTooltip:AddLine(date("%H:%M:%S",e.at).."   "..e.quantity.." x "..e.name,1,1,1,true)
    local estimateOnly=e.quoted==false and e.previewTotal
    local totalLabel=e.quoted and "Server quote  " or estimateOnly and "Listing estimate  " or "Order total  "
    GameTooltip:AddLine(totalLabel..A.Money(e.total).."   |   Unit cap  "..A.Money(e.cap),1,1,1,true)
    if estimateOnly then GameTooltip:AddLine("WoW returned no purchase quote.",1,.78,.4,true)
    elseif e.previewTotal then GameTooltip:AddLine("Listing estimate  "..A.Money(e.previewTotal).." total",1,1,1,true) end
    if e.quotedUnit then GameTooltip:AddLine("WoW quoted unit price  "..A.Money(e.quotedUnit),1,1,1,true) end
    if e.quantity>1 then
        local average=e.total/e.quantity
        local text=A.UnitAskText(average)
        if e.total%e.quantity~=0 then
            text="between "..A.Money(math.floor(average)).." and "..A.Money(math.ceil(average))
        end
        GameTooltip:AddLine((estimateOnly and "Estimated per unit  " or "Average per unit  ")..text,1,1,1,true)
    end
    if e.auctionID then GameTooltip:AddLine("Auction ID  "..e.auctionID,.75,.75,.75) end
    if e.detail then GameTooltip:AddLine(e.detail,1,1,1,true) end
    if e.event then GameTooltip:AddLine(e.event,.75,.75,.75,true) end
    if e.extraEvent then GameTooltip:AddLine(e.extraEvent..(e.extraText and ("  "..e.extraText) or ""),.9,.75,.65,true) end
    GameTooltip:Show()
end
local function draw(log)
    local entries=log.session.entries
    log.empty:SetShown(#entries==0)
    A.UpdateText(log.range,#entries>#log.rows and string.format("%d–%d of %d",log.offset+1,math.min(log.offset+#log.rows,#entries),#entries) or "")
    for i,row in ipairs(log.rows) do
        local e=entries[log.offset+i]
        row.entry=e;row:SetShown(e~=nil)
        if e then
            local heading=date("%H:%M:%S",e.at).."  |cff"..colors[e.kind]..e.title.."|r"
            if e.quoteRequested then heading=heading.." · Quote requested" end
            if e.comparison then heading=heading.."  ·  "..e.quantity.." x "..e.name end
            A.UpdateText(row.head,heading)
            A.UpdateText(row.body,e.comparison or e.quantity.." x "..e.name.."  ·  "..A.Money(e.total))
            if GameTooltip:IsOwned(row) then showDetail(row) end
        end
    end
end
local function leave(row)
    if GameTooltip:IsOwned(row) then GameTooltip:Hide() end
end
function A.RefreshSniperActivity(log)
    if not log then return end
    local s=session()
    if log.session==s and log.revision==s.revision then return end
    if log.session~=s then log.offset=0
    elseif log.offset>0 then
        local anchor=log.rows[1].entry
        for i,e in ipairs(s.entries) do if e==anchor then log.offset=i-1;break end end
    end
    log.offset=math.max(0,math.min(log.offset,#s.entries-#log.rows))
    log.session,log.revision=s,s.revision
    draw(log)
end
function A.BuildSniperActivity(log,label,width)
    log.rows,log.offset={},0
    label(log,"Activity",76,0,width-152,20):SetJustifyH("CENTER")
    log.range=label(log,"",width-76,0,76,20);log.range:SetJustifyH("RIGHT")
    log.empty=label(log,"Matches and purchase results appear here.",0,-29,width,36)
    local function scroll(_,delta)
        if not log.session then return end
        log.offset=math.max(0,math.min(log.offset-delta,#log.session.entries-#log.rows))
        draw(log)
    end
    for i=1,6 do
        local row=CreateFrame("Frame",nil,log)
        row:SetPoint("TOPLEFT",0,-25-(i-1)*32);row:SetSize(width,32)
        row.head=label(row,"",0,0,width,16);row.head:SetWordWrap(false)
        row.body=label(row,"",0,-15,width,16);row.body:SetWordWrap(false)
        row:EnableMouse(true);row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel",scroll);row:SetScript("OnEnter",showDetail)
        row:SetScript("OnLeave",leave);row:SetScript("OnHide",leave)
        log.rows[i]=row
    end
    log:EnableMouseWheel(true);log:SetScript("OnMouseWheel",scroll)
    return log
end
