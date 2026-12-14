-- Session-only action receipts. Display state never submits or retries a trade.
local _, A = ...
local M = A.Market
-- A displayed receipt outlives the trade. Keep its identity for callers
-- holding a live plan without retaining that plan or its full listing book.
local progressOwners=setmetatable({}, {__mode="kv"})
local function page()
    local f,v=A.suite,A.professionPanel
    if f and A.FrameVisible(f) then return f.tab=="Profession" and v and v.page or f.tab end
    if v and A.FrameVisible(A.professionHost) then return v.page end
    return f and f.tab or "Shopping"
end
local function store()
    local s=A.tradeProgress
    if not s or s.db~=A.db or s.scope~=M.scope then
        s={db=A.db,scope=M.scope,pages={}};A.tradeProgress=s
    end
    return s
end
local function valid(g)
    return g and g.db==A.db and g.scope==M.scope
end
local function start(kind,owner)
    local s=store()
    local g=owner and owner.tradeProgress
    if valid(g) then s.pages[g.page]=g;return g end
    g={db=A.db,scope=M.scope,page=page(),kind=kind,done=0,total=1,spent=0,
        state="Ready",detail="",units=0,unitTotal=0,at=time()}
    if kind=="materials" then
        g.entries={};g.total=0
        for _,e in ipairs(owner.entries)do if (e.need or 0)>0 then
            g.entries[e]={target=e.need,bought=0};g.total=g.total+1;g.unitTotal=g.unitTotal+e.need
        end end
    elseif kind=="cancellations" then g.total=#owner.entries end
    if owner then owner.tradeProgress=g;progressOwners[g]=owner end
    s.pages[g.page]=g
    return g
end
function A.MaterialProgress(plan)
    return start("materials",plan)
end
function A.CancelProgress(batch)
    return start("cancellations",batch)
end
function A.TradeProgressStage(owner,state,detail)
    local g=owner and owner.tradeProgress
    if not valid(g) then return end
    g.notice=nil
    g.state,g.detail,g.awaitingDetail,g.at=state,detail or g.detail,detail==nil,time()
end
function A.TradeProgressBegin(p,action)
    local owner=p.craftOrder and p.craftOrder.plan or p.cancelBatch
    local g
    if owner then g=start(p.craftOrder and "materials" or "cancellations",owner)
    else g=start(p.kind=="cancel" and "cancellation" or p.kind=="post" and "posting" or "purchase",p) end
    p.tradeProgress=g;g.notice=nil
    local row=p.row or p
    g.item=A.ItemLabel(p.craftOrder and p.craftOrder.entry or row)
    g.quantity=p.quantity or row.quantity or 1
    g.state=action=="StartCommoditiesPurchase" and "Waiting for quote" or "Waiting for server"
    g.detail=g.quantity.." x "..g.item..". Waiting for confirmation."
    g.awaitingDetail=nil;g.at=time()
end
function A.TradeProgressConfirmed(p)
    local g=p.tradeProgress
    if not valid(g) or p.progressConfirmed then return end
    p.progressConfirmed=true;g.notice=nil;g.spent=g.spent+(p.removalVerified and 0 or p.total or p.cost or 0)
    if p.craftOrder then
        local e=g.entries[p.craftOrder.entry]
        local n=p.quantity or p.row and p.row.quantity or 0
        if e then
            local was=e.bought>=e.target
            g.units=g.units+math.min(n,math.max(0,e.target-e.bought));e.bought=e.bought+n
            if not was and e.bought>=e.target then g.done=g.done+1 end
        end
    else g.done=math.min(g.total,g.done+1) end
    g.state=g.done>=g.total and "Complete" or g.stopRequested and "Stopped" or "Ready for next click"
    g.detail=(p.removalVerified and "Auction no longer listed. Check your mailbox for its return."
        or p.kind=="cancel" and "Cancellation confirmed. Collect returns from your mailbox."
        or p.kind=="post" and "Posting confirmed." or "Purchase confirmed. Collect purchases from your mailbox.")
    if g.stopRequested and g.done<g.total then g.detail=g.detail.." Remaining actions stopped." end
    g.awaitingDetail=nil;g.at=time()
end
function A.TradeProgressStop(owner,reason)
    local g=owner and owner.tradeProgress
    if not valid(g) or g.state=="Complete" then return end
    local pending=M.pending
    local sent=pending and pending.tradeProgress==g and pending.state=="waiting"
    g.stopRequested=true
    g.state=sent and "Waiting for server" or "Stopped"
    g.detail=reason or (sent and "Stop requested; the sent action still needs confirmation." or "Stopped. Check prices before continuing.")
    g.awaitingDetail=nil;g.at=time()
end
function A.TradeProgressFailed(p,reason)
    local owner=p and (p.craftOrder and p.craftOrder.plan or p.cancelBatch or p)
    local g=owner and owner.tradeProgress
    if not valid(g) then return end
    g.notice=nil
    g.state="Not confirmed";g.detail=reason;g.awaitingDetail=nil;g.stopRequested=true;g.at=time()
end
function A.CaptureTradeProgressStatus(text)
    local s=store()
    for _,g in pairs(s.pages)do if g.awaitingDetail then
        g.detail=text or "";g.awaitingDetail=nil;g.notice=nil
    end end
    local g=s.pages[page()]
    if g and (g.state=="Complete" or g.state=="Stopped" or g.state=="Not confirmed") and text~=g.detail then g.notice=text end
end
function A.TradeProgressText(context,fallback,owner)
    local g=store().pages[context or page()]
    if not valid(g) or owner and progressOwners[g]~=owner then return fallback end
    local units=g.kind=="materials" and "materials" or (g.kind=="cancellations" or g.kind=="cancellation") and "auctions" or g.kind=="posting" and "listings" or "purchases"
    local role=g.state=="Complete" and "positive"
        or (g.state=="Stopped" or g.state=="Not confirmed" or g.state=="Ready for next click") and "warning" or "value"
    local state=g.state
    local pending=M.pending
    if pending and pending.kind=="cancel" and pending.state=="waiting" and pending.tradeProgress==g then
        state=state.." ("..math.max(0,math.ceil((pending.timeout or 45)-(GetTime()-pending.at))).."s)"
    end
    local summary=A.ValueText(state,role,true).." | "..g.done.."/"..g.total.." "..units
    if g.kind=="materials" and g.unitTotal>0 and g.state~="Complete" then
        summary=summary.." | "..g.units.."/"..g.unitTotal.." items covered"
    elseif g.spent>0 and g.kind~="posting" then
        summary=summary.." | "..((g.kind=="cancellation" or g.kind=="cancellations") and "Fees " or "Spent ")..A.Money(g.spent)
    end
    return (g.notice and "Last action: " or "")..summary.."\n"..(g.notice and fallback or g.detail)
end
