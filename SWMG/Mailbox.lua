local _, A = ...
local M = {interval = .4, timeout = 12, hooks = {}}
A.Mailbox = M
local modes = {sales = "Proceeds", purchases = "Purchases", returns = "Returns", all = "Collect all"}
local function call(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, a, b, c, d, e, f, g, h, i, j, k, l = pcall(fn, ...)
    if ok then return a, b, c, d, e, f, g, h, i, j, k, l end
end
local function number(value)
    return type(value) == "number" and value == value and value >= 0 and value < 1e14
end
local function matches(subject, format) return A.MailSubjectMatches(subject, format) end
local function commandPending() return C_Mail and call(C_Mail.IsCommandPending) == true end
local function canCollect(row, mode)
    if row.cod > 0 or row.kind == "seller_temp_invoice" then return false end
    if mode == "all" then return true end
    if mode == "sales" then return row.kind == "seller" or row.sale end
    if mode == "purchases" then return row.kind == "buyer" or row.purchase end
    return mode == "returns" and row.returned
end
function M:Read()
    local count, total = call(GetInboxNumItems)
    local view = {rows = {}, byIndex = {}, signatures = {}, count = count or 0, total = total or count or 0, ready = true, contentsReady = true, cod = 0}
    self.view = view
    if not number(count) or not number(total or count) then view.ready = false; return view end
    for index = 1, count do
        local _, _, sender, subject, money, cod, days, items = call(GetInboxHeaderInfo, index)
        if not sender or not subject or not number(money) or not number(cod) or not number(days) then
            view.ready = false
        else
            local row = {index = index, sender = sender, subject = subject, money = money, cod = cod, attachments = {}, ready = true}
            local kind, name, player, bid, _, deposit, fee, _, _, _, quantity, commerce = call(GetInboxInvoiceInfo, index)
            row.kind = kind
            row.sale = matches(subject, AUCTION_SOLD_MAIL_SUBJECT)
            row.purchase = matches(subject, AUCTION_WON_MAIL_SUBJECT)
            row.expired = matches(subject, AUCTION_EXPIRED_MAIL_SUBJECT)
            row.returned = row.expired or matches(subject, AUCTION_REMOVED_MAIL_SUBJECT)
            if kind == "seller" then
                row.buyer=A.AuctionBuyerName(player,commerce)
                row.receipt = A.SaleMailSignature(kind, sender, subject, name, bid, deposit, fee, quantity)
                row.expires = time() + days * 86400
                row.ready = row.receipt ~= nil
            elseif kind == "buyer" then row.ready = name ~= nil
            elseif kind ~= "seller_temp_invoice" and (row.sale or row.purchase) then row.ready = false end
            -- Header counts are attachment slots, not the number of items in a stack.
            local parts = {sender, subject, tostring(money), tostring(cod), tostring(items or 0)}
            if items and items > 0 then
                for slot = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
                    local itemName, id, _, quantity = call(GetInboxItem, index, slot)
                    if itemName then
                        local link = call(GetInboxItemLink, index, slot)
                        if not link or not A.TooltipQuantity(quantity) then row.ready = false; view.contentsReady = false else
                            row.attachments[#row.attachments + 1] = {slot = slot, link = link, quantity = quantity, id = id}
                            parts[#parts + 1] = slot .. ":" .. link .. ":" .. quantity
                        end
                    end
                end
                if #row.attachments ~= items then row.ready = false; view.contentsReady = false end
                -- Expired auction metadata must reach the ledger before its item leaves the inbox.
                if row.expired and row.attachments[1] then
                    local itemName = call(C_Item and C_Item.GetItemInfo or GetItemInfo, row.attachments[1].link)
                    if not itemName then row.ready = false end
                end
            end
            row.signature = table.concat(parts, "\031")
            view.signatures[row.signature] = (view.signatures[row.signature] or 0) + 1
            view.rows[#view.rows + 1] = row
            view.byIndex[index] = row
            if cod > 0 then view.cod = view.cod + 1 end
        end
    end
    -- New identical mail can arrive while a request is in flight. Track its
    -- observed multiplicity so removing one still produces a measurable drop.
    local pending = self.job and self.job.pending
    if pending and view.ready and view.contentsReady then
        local copies = view.signatures[pending.signature] or 0
        if pending.saleReceipt and copies < pending.copies then pending.saleReceipt.goldCollected = true end
        pending.copies = math.max(pending.copies, copies)
    end
    self.view = view
    return view
end
function M:Selection(view, mode)
    local remaining, waiting, nextAction = 0, false, nil
    -- Re-read and walk backwards after every response. Inbox indexes are not IDs.
    for i = #view.rows, 1, -1 do
        local row = view.rows[i]
        if canCollect(row, mode) then
            if not row.ready then waiting = true else
                if row.money > 0 and (mode == "sales" or mode == "all") then
                    remaining = remaining + 1
                    nextAction = nextAction or {kind = "money", row = row, amount = row.money}
                end
                if mode ~= "sales" then
                    for _, item in ipairs(row.attachments) do
                        remaining = remaining + 1
                        nextAction = nextAction or {kind = "item", row = row, item = item}
                    end
                end
            end
        end
    end
    return nextAction, remaining, waiting
end
function M:Stop(reason, complete)
    if self.job then self.summary = self.job; self.job = nil end
    self.status = reason or "Stopped."
    self.complete = complete or false
    if A.RefreshMailbox then A.RefreshMailbox() end
end
-- Ledger import also runs for the native mailbox and other collectors. These
-- transparent wrappers read before a loot call can remove its invoice; they
-- never delay, retry or issue a collection request themselves.
function M:InstallLedgerHooks()
    self.ledgerHooks = self.ledgerHooks or {}
    for _, name in ipairs({"TakeInboxMoney", "TakeInboxItem", "AutoLootMailItem"}) do
        if not self.ledgerHooks[name] and type(_G[name]) == "function" then
            local original = _G[name]
            local wrapper = function(...)
                if A.mailOpen and A.db and not self.issuing and not self.readingLedger then
                    self:QueueLedgerScan()
                    local index=select(1,...)
                    local complete,receipt,copies=self:ReadLedger(index)
                    if complete and receipt and copies and name~="TakeInboxItem" then
                        self.nativeCollection={receipt=receipt,key=receipt.signature,copies=copies,at=GetTime(),state=A.FeatureState()}
                    end
                end
                return original(...)
            end
            self.ledgerHooks[name] = wrapper
            _G[name] = wrapper
        end
    end
end
function M:ReadLedger(index)
    if self.readingLedger then return false end
    if self.awaitingInbox and not index then
        if not self.emptyInboxAt or GetTime()-self.emptyInboxAt<1 then return false end
        self.awaitingInbox,self.emptyInboxAt=nil,nil
    end
    self.readingLedger = true
    local ok, complete, _, _, receipt, copies = pcall(function()
        -- Inbox events may run before the collector ticks. Acknowledge removed
        -- gold before the ledger assigns identical receipts to surviving mail.
        local pending = self.job and self.job.pending
        if pending and pending.saleReceipt and not pending.saleReceipt.goldCollected then self:Read() end
        return A.ScanMailbox(index)
    end)
    self.readingLedger = nil
    self.ledgerError = not ok and tostring(complete) or nil
    return ok and complete == true, receipt, copies
end
function M:QueueLedgerScan()
    if not A.mailOpen then return end
    local now = GetTime()
    self.ledgerScan = {due = now + .25, untilAt = now + 10}
end
function M:LedgerTick()
    local scan = self.ledgerScan
    if not scan then return end
    if not A.mailOpen then self.ledgerScan = nil; return end
    local now = GetTime()
    if now < scan.due then return end
    if self:ReadLedger() or now >= scan.untilAt then
        self.ledgerScan = nil
    else
        scan.due = now + .25
    end
end
function M:InstallHooks()
    self:InstallLedgerHooks()
    if not hooksecurefunc then return end
    for _, name in ipairs({"TakeInboxMoney", "TakeInboxItem", "AutoLootMailItem", "ReturnInboxItem", "DeleteInboxItem", "SendMail"}) do
        if not self.hooks[name] and type(_G[name]) == "function" then
            self.hooks[name] = pcall(hooksecurefunc, _G, name, function()
                if self.job and not self.issuing then self:Stop("Another mail action started. Collection stopped.") end
            end)
        end
    end
end
function M:Start(mode)
    if self.job then return false end
    if not modes[mode] then return false end
    if not A.mailOpen then self:Stop("Visit a mailbox to collect mail."); return false end
    if InCombatLockdown() then self:Stop("Collection is unavailable during combat."); return false end
    if commandPending() then self:Stop("Wait for the current mail action to finish."); return false end
    if type(TakeInboxMoney) ~= "function" or type(TakeInboxItem) ~= "function" then self:Stop("Mail collection is unavailable in this client."); return false end
    self:InstallHooks()
    self.complete, self.summary = false, nil
    self.job = {mode = mode, done = 0, money = 0, items = 0, nextAt = GetTime(), idleAt = GetTime()}
    self.status = "Checking inbox..."
    self:Tick()
    A.RefreshMailbox()
    return true
end
function M:RefreshInbox()
    if not A.mailOpen or self.job or commandPending() then return end
    local allowed, seconds = true, 0
    if C_Mail and C_Mail.CanCheckInbox then allowed, seconds = call(C_Mail.CanCheckInbox) end
    if allowed ~= true then self:Stop("Inbox refresh available in " .. math.ceil(seconds or 1) .. "s."); return end
    if self.lastCheck and GetTime() - self.lastCheck < 60 and not (C_Mail and C_Mail.CanCheckInbox) then
        self:Stop("Wait a moment before refreshing the inbox again."); return
    end
    if type(CheckInbox) ~= "function" then self:Stop("Use the mailbox's refresh control."); return end
    self.lastCheck = GetTime()
    local ok = pcall(CheckInbox)
    self.status = ok and "Refreshing inbox..." or "Inbox refresh failed. Try again."
    A.RefreshMailbox()
end
function M:Tick()
    local job = self.job
    if not job then return end
    if not A.mailOpen then self:Stop("Mailbox closed."); return end
    if InCombatLockdown() then self:Stop("Combat started. Collection stopped."); return end
    local now = GetTime()
    if now < job.nextAt then return end
    if commandPending() then
        if now - job.idleAt > self.timeout then self:Stop("Mail response timed out. Check the inbox, then try again.") end
        return
    end
    local view = self:Read()
    if not view.ready then
        self.status = "Waiting for inbox headers..."
        if now - job.idleAt > self.timeout then self:Stop("Inbox data is still loading. Try collection again shortly.") end
        return
    end
    if job.pending then
        local p = job.pending
        if not view.contentsReady then
            if now - p.at > self.timeout then self:Stop("Item data is still loading. Check the inbox, then try again.") end
            return
        end
        if (view.signatures[p.signature] or 0) >= p.copies then
            if now - p.at > self.timeout then self:Stop("No collection confirmed. Check bag space and the inbox, then try again.") end
            return
        end
        -- A success event alone is insufficient: verify the mail contents changed.
        job.done = job.done + 1
        if p.kind == "money" then job.money = job.money + p.amount else job.items = job.items + 1 end
        job.pending, job.idleAt = nil, now
    end
    local action, remaining, waiting = self:Selection(view, job.mode)
    job.remaining = remaining
    if action then
        -- Import settled invoices/expirations before TakeInbox* can remove them.
        local row = action.row
        local ok, _, receipt, expires, saleReceipt = pcall(A.ScanMailbox, row.index)
        if self.job ~= job then return end
        if not ok then self:Stop("Could not record the mailbox receipt. Try collection again."); return end
        local fresh = self:Read()
        local current = fresh.byIndex[row.index]
        -- Invoice reads can trigger updates. Check the exact current contents and
        -- COD again immediately before issuing an indexed mailbox operation.
        if not fresh.ready or not current or not current.ready or current.signature ~= row.signature or current.buyer~=row.buyer
            or not canCollect(current, job.mode) or commandPending() then
            job.nextAt = now + self.interval
            return
        end
        if current.kind == "seller" and (not saleReceipt or current.receipt ~= receipt or not expires
            or math.abs(current.expires - expires) >= 120 or current.buyer and saleReceipt.buyer and current.buyer~=saleReceipt.buyer) then
            self.status = "Waiting to record the sale before collecting its gold..."
            if now - job.idleAt > self.timeout then self:Stop("Sale receipt unavailable. Reopen the mailbox and try again.") end
            job.nextAt = now + self.interval
            return
        end
        job.pending = {signature = row.signature, copies = fresh.signatures[row.signature], at = now,
            kind = action.kind, amount = action.amount, saleReceipt = action.kind == "money" and saleReceipt}
        job.nextAt, job.idleAt, job.paging = now + self.interval, now, nil
        self.status = modes[job.mode] .. ": " .. row.subject
        self.issuing = true
        local ok
        if action.kind == "money" then ok = pcall(TakeInboxMoney, row.index)
        else ok = pcall(TakeInboxItem, row.index, action.item.slot) end
        self.issuing = nil
        if not ok then self:Stop("The mail action could not be completed. Try again from the mailbox.") end
        return
    end
    if waiting then
        self.status = "Waiting for auction invoice or item details..."
        if now - job.idleAt > self.timeout then self:Stop("Some mail details are unavailable. Reopen the mailbox and try again.") end
        return
    end
    if view.total > view.count then
        self.status = "Loading more mail..."
        if job.paging then
            if view.count ~= job.paging.count or view.total ~= job.paging.total then job.paging = nil; job.idleAt = now
            elseif now - job.paging.at > self.timeout then self:Stop("Loaded mail is finished; more remains on the server. Refresh or clear other mail, then collect again.") end
            return
        end
        local allowed, seconds = true, 0
        if C_Mail and C_Mail.CanCheckInbox then allowed, seconds = call(C_Mail.CanCheckInbox)
        elseif self.lastCheck and now - self.lastCheck < 60 then allowed, seconds = false, 60 - (now - self.lastCheck) end
        if allowed ~= true then
            self.status = "More mail can load in " .. math.ceil(seconds or 1) .. "s."
            job.nextAt, job.idleAt = now + math.max(1, math.min(seconds or 1, 60)), now
            return
        end
        if type(CheckInbox) ~= "function" then self:Stop("Loaded mail is finished. Refresh the mailbox for the remaining mail."); return end
        job.paging = {count = view.count, total = view.total, at = now}
        self.lastCheck, job.idleAt, job.nextAt = now, now, now + self.interval
        if not pcall(CheckInbox) then self:Stop("Could not load more mail. Refresh the mailbox and try again.") end
        return
    end
    self:Stop((job.done > 0 and "Collection complete." or "No matching mail to collect.")
        .. (view.cod > 0 and (" " .. view.cod .. " COD mail skipped.") or ""), true)
end
function M:Event(event, message)
    if event == "MAIL_CLOSED" or event == "PLAYER_LOGOUT" then
        self.ledgerScan,self.nativeCollection,self.awaitingInbox,self.emptyInboxAt=nil,nil,nil,nil
        if self.job then self:Stop("Mailbox closed. Collection stopped.") end
        if A.mailboxPanel then A.mailboxPanel:Hide() end
    elseif event == "MAIL_FAILED" then
        self.nativeCollection=nil
        if self.job then self:Stop("Collection stopped. Check bag space or any mail error.") end
    elseif event == "PLAYER_REGEN_DISABLED" then
        if self.job then self:Stop("Combat started. Collection stopped.") end
    elseif self.job and (event == "MAIL_OPEN_ALL_CANCELED" or event == "UI_ERROR_MESSAGE") then
        self:Stop(type(message) == "string" and ("Collection stopped: " .. message) or "Collection stopped. Check bag space or any mail error, then try again.")
    end
end

local function label(parent, text, x, y, width, height)
    local font = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    font:SetPoint("TOPLEFT", x, y); font:SetSize(width, height); font:SetJustifyH("LEFT"); font:SetText(text)
    return A.Style(font, "Font")
end
function A.AttachMailbox()
    if not MailFrame or not A.mailOpen then return end
    M:InstallHooks()
    if not A.mailboxPanel then
        local f = CreateFrame("Frame", "ForeverAuctionMailbox", InboxFrame or MailFrame.InboxFrame or MailFrame, "BackdropTemplate")
        A.mailboxPanel = f
        f:SetPoint("TOPLEFT", MailFrame, "BOTTOMLEFT", 0, -32)
        f:SetPoint("TOPRIGHT", MailFrame, "BOTTOMRIGHT", 0, -32); f:SetHeight(156)
        f:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
        f:SetBackdropColor(.08,.08,.08,1);f:SetBackdropBorderColor(.22,.22,.22,1)
        f.title = A.TextRole(label(f, "SWMG mailbox", 10, -8, 320, 18),"title")
        f.buttons = {}
        local choices = {{"Proceeds", "sales"}, {"Purchases", "purchases"}, {"Returns", "returns"}, {"Collect all", "all"}, {"Refresh inbox", "refresh"}, {"Stop", "stop"}}
        for i, choice in ipairs(choices) do
            local mode = choice[2]
            local b = A.CreateActionButton(f)
            b:SetText(choice[1]); b:SetHeight(25); f.buttons[mode] = b
            b:SetScript("OnClick", function()
                if mode == "stop" then M:Stop("Stopped by you.")
                elseif mode == "refresh" then M:RefreshInbox()
                else M:Start(mode) end
            end)
        end
        f.progress = A.CreateProgress(f, 10, -91, 320)
        f.status = A.TextRole(label(f, "", 10, -112, 320, 36),"muted"); f.status:SetWordWrap(true)
        local function layout()
            local width = math.max(300, MailFrame:GetWidth())
            local buttonWidth = (width - 32) / 3
            for i, choice in ipairs(choices) do
                local b = f.buttons[choice[2]]
                b:ClearAllPoints(); b:SetPoint("TOPLEFT", 10 + ((i - 1) % 3) * (buttonWidth + 6), -30 - math.floor((i - 1) / 3) * 29)
                b:SetWidth(buttonWidth)
            end
            f.title:SetWidth(width - 20); f.progress:SetWidth(width - 20); f.status:SetWidth(width - 20)
        end
        f:SetScript("OnSizeChanged", layout); layout()
        f:SetScript("OnHide", function() if M.job then M:Stop("Mailbox view closed. Collection stopped.") end end)
    end
    A.mailboxPanel:Show(); A.RefreshMailbox()
end
function A.RefreshMailbox()
    local f = A.mailboxPanel
    if not f then return end
    local job, summary, view = M.job, M.job or M.summary, M.view
    local active = job ~= nil
    for mode, b in pairs(f.buttons) do b:SetEnabled(mode == "stop" and active or mode ~= "stop" and not active and A.mailOpen and not InCombatLockdown()) end
    local done, remaining = summary and summary.done or 0, job and job.remaining or 0
    A.SetProgressValue(f.progress,M.complete and 1 or (done + remaining > 0 and done / (done + remaining) or 0))
    f.progress.text:SetText(active and (done .. " collected | " .. remaining .. " remaining (loaded)")
        or summary and (A.MoneyText(summary.money) .. " received | " .. summary.items .. " item collections")
        or (view and (view.count .. " / " .. view.total .. " mail loaded") or "Open your inbox"))
    f.status:SetText(M.status or "Choose what to collect.\nCOD and empty letters are left in the inbox.")
end
function A.OpenMailbox()
    if not A.mailOpen then A.Print("Visit a mailbox, then use its Shadow Wizard Money Gang collection bar."); return end
    A.AttachMailbox()
end
