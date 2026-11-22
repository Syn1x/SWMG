-- Reconcile a submitted cancellation when Forever omits its receipt.
-- Owned-list queries are read-only; the next cancellation still needs a click.
local _,A=...
local M,AH=A.Market,C_AuctionHouse
local function submitted(p)
    return p and M.pending==p and p.kind=="cancel" and p.state=="waiting"
        and p.action=="CancelAuction" and p.call and p.call.action=="CancelAuction"
end
function M:AmbiguousCancelReceiptBlocked()
    local guard=self.cancelReceiptGuard
    return guard and guard.db==A.db and guard.scope==self.scope and GetTime()<guard.untilAt
end
function M:CancelVerificationTick(p)
    if not submitted(p) or not A.ahOpen or InCombatLockdown() or self:Busy() or A.Scanner:Busy()
        or type(AH.QueryOwnedAuctions)~="function" then return end
    local now=GetTime()
    local v=p.cancelVerification
    -- Give the normal receipt a short head start, then verify promptly.
    -- Bound recovery to three queries, including a later slow-server check.
    if not v then v={due=p.at+.25,requests=0};p.cancelVerification=v end
    if v.requests>=3 or now<v.due
        or now-math.max(self.lastRequest or -1,A.lastAHRequest or -1)<.8
        or AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then return end
    v.requests=v.requests+1
    v.waiting,v.due=true,now+(v.requests==1 and 1.25 or 5)
    self.lastRequest,A.lastAHRequest=now,now
    -- Set waiting before the API: cached owned results may arrive synchronously.
    local ok,reason=pcall(AH.QueryOwnedAuctions,{})
    if not ok and self.pending==p then
        v.waiting=false;v.error=tostring(reason)
    end
end
function M:CancelOwnedUpdate()
    local p=self.pending
    local v=p and p.cancelVerification
    -- Confirm() checked this exact auction in the live owned cache before
    -- submitting. Accept its removal on any complete native update; waiting
    -- for any fallback delay would hold up a response we already received.
    if not submitted(p) or not A.ahOpen
        or not AH.HasFullOwnedAuctionResults or not AH.HasFullOwnedAuctionResults() then return end
    local rows,complete,sales=self:OwnedIndex(true,p.row.auctionID)
    -- Missing rows or conflicting active identities are not proof of removal.
    if not complete then return end
    local target=rows[p.row.auctionID]
    if target and target.status==1 then
        local newSale=false
        for signature,count in pairs(sales[p.row.auctionID] or {})do
            if count>((p.cancelSoldBefore or {})[signature] or 0) then newSale=true;break end
        end
        -- Old sold portions survive cancellation of the active remainder.
        -- A new sold portion still takes the existing sale-race failure path.
        if not newSale then target=nil end
    end
    if v then v.waiting=false end
    if target then
        if target.status==1 then
            for _,row in ipairs(self.owned)do
                if row.auctionID==target.auctionID and not row.sold then
                    -- Just confirmed; the next full list assigns its saved sale order.
                    row.sold,row.check,row.undercut,row.soldOrder=true,"Sold",false,math.huge
                end
            end
            self:ForgetAuctionStock(target.auctionID)
            self:FailTrade("That auction sold while cancellation was pending. Remaining cancellations stopped; check your mail.")
        elseif not self:SameOwnedAuction(p.row,target) then
            self:FailTrade("That auction changed while cancellation was pending. Check undercuts again before continuing.")
        end
        return
    end
    -- Absence proves removal, not whether cancellation beat a sale/expiry.
    -- Resolve the UI without inventing cancellation fees or lost deposits.
    p.removalVerified=true
    self.cancelReceiptGuard={db=A.db,scope=self.scope,untilAt=p.at+(p.timeout or 15)}
    self:CompleteTrade(p,"Owned auction removal verified",true)
end
