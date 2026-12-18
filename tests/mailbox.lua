local T = ...
local A, M, test, eq, check = T.A, T.A.Mailbox, T.test, T.eq, T.check
local function mail(kind, money, attachments)
    return {kind = kind, money = money or 0, attachments = attachments or {}, name = 'Item 101', quantity = 2,
        bid = 1000, fee = 50, deposit = 20, expires = time() + 30 * 86400}
end
local function item(id, count) return {link = 'item:' .. id, id = id, count = count or 1} end
local function fixture(inbox, run)
    local globals = {'GetInboxNumItems', 'GetInboxHeaderInfo', 'GetInboxInvoiceInfo', 'GetInboxItem', 'GetInboxItemLink',
        'TakeInboxMoney', 'TakeInboxItem', 'CheckInbox', 'C_Mail', 'MailFrame', 'InboxFrame', 'InCombatLockdown',
        'AutoLootMailItem', 'DeleteInboxItem', 'ReturnInboxItem', 'SendMail', 'AUCTION_SOLD_MAIL_SUBJECT',
        'AUCTION_WON_MAIL_SUBJECT', 'AUCTION_EXPIRED_MAIL_SUBJECT', 'AUCTION_REMOVED_MAIL_SUBJECT'}
    local old = {}; for _, name in ipairs(globals) do old[name] = _G[name] end
    T.reset(); T.setupItem(101, 2, 4, 10); T.setupItem(2447, 1, 7, 1)
    M.job, M.summary, M.view, M.status, M.lastCheck, M.hooks = nil, nil, nil, nil, nil, {}
    M.ledgerHooks, M.ledgerScan, M.ledgerError, M.readingLedger = {}, nil, nil, nil
    A.mailboxPanel = nil
    local c = {requests = {}, inbox = inbox, extra = 0, refreshes = 0, allowed = true, busy = false, combat = false}
    AUCTION_SOLD_MAIL_SUBJECT, AUCTION_WON_MAIL_SUBJECT = 'Auction successful: %s', 'Auction won: %s'
    AUCTION_EXPIRED_MAIL_SUBJECT, AUCTION_REMOVED_MAIL_SUBJECT = 'Auction expired: %s', 'Auction cancelled: %s'
    local function subject(m)
        return m.subject or (m.kind == 'seller' and 'Auction successful: Item 101'
            or m.kind == 'buyer' and 'Auction won: Item 101' or 'Hello')
    end
    GetInboxNumItems = function() return #inbox, #inbox + c.extra end
    GetInboxHeaderInfo = function(index)
        local m = inbox[index]; if not m or m.headerMissing then return end
        local n = 0; for _ in pairs(m.attachments) do n = n + 1 end
        return nil, nil, 'Auction House', subject(m), m.money, m.cod or 0, (m.expires - time()) / 86400, n > 0 and n or nil
    end
    GetInboxInvoiceInfo = function(index)
        local m = inbox[index]; if not m or m.invoiceMissing then return end
        return m.kind, m.name, m.player, m.bid, m.bid, m.deposit, m.fee, nil, nil, nil, m.quantity,m.commerce
    end
    GetInboxItem = function(index, slot)
        local i = inbox[index] and inbox[index].attachments[slot]
        if i and not i.missing then return 'Item ' .. i.id, i.id, 1, i.count end
    end
    GetInboxItemLink = function(index, slot)
        local i = inbox[index] and inbox[index].attachments[slot]; return i and not i.missing and i.link
    end
    local function request(kind, index, slot)
        check(not c.pending, 'overlapping collection requests')
        local m = inbox[index]; check(m and (m.cod or 0) == 0, 'must never collect COD')
        local r = {kind = kind, index = index, slot = slot, mail = m, ledgerCount = #A.FeatureState().ledger}
        c.requests[#c.requests + 1], c.pending, c.busy = r, r, true
        if c.fail then error('simulated API rejection') end
        if c.sync then c.ack(false) end
    end
    TakeInboxMoney = function(index) request('money', index) end
    TakeInboxItem = function(index, slot) request('item', index, slot) end
    for _, name in ipairs({'AutoLootMailItem', 'DeleteInboxItem', 'ReturnInboxItem', 'SendMail'}) do _G[name] = function() c.external = true end end
    CheckInbox = function()
        c.refreshes = c.refreshes + 1
        if c.page then
            for _, m in ipairs(c.page) do inbox[#inbox + 1] = m end
            c.extra, c.page = 0, nil
            T.event('MAIL_INBOX_UPDATE')
        end
    end
    C_Mail = {IsCommandPending = function() return c.busy end, CanCheckInbox = function() return c.allowed, 2 end}
    InCombatLockdown = function() return c.combat end
    MailFrame, InboxFrame = T.widget(), T.widget(); InboxFrame:Show()
    function c.tick(seconds) T.advance(seconds or .5); M:Tick(); A.RefreshMailbox() end
    function c.ack(tick)
        local p = c.pending; check(p, 'no pending collection')
        if p.kind == 'money' then p.mail.money = 0 else p.mail.attachments[p.slot] = nil end
        if p.mail.money == 0 and not next(p.mail.attachments) and not p.mail.keep then
            for i, m in ipairs(inbox) do if m == p.mail then table.remove(inbox, i); break end end
        end
        c.pending, c.busy = nil, false
        T.event('MAIL_SUCCESS'); T.event('MAIL_INBOX_UPDATE')
        if tick ~= false then c.tick() end
    end
    function c.finish()
        for _ = 1, 100 do
            if not M.job then return end
            if c.pending then c.ack() else c.tick() end
        end
        error('collection did not finish')
    end
    local ok, err = pcall(function() T.event('MAIL_SHOW'); T.event('MAIL_INBOX_UPDATE'); run(c) end)
    M.job, M.summary, M.view, M.status, M.hooks = nil, nil, nil, nil, {}
    M.ledgerHooks, M.ledgerScan, M.ledgerError, M.readingLedger = {}, nil, nil, nil
    A.mailOpen, A.mailboxPanel = false, nil
    for _, name in ipairs(globals) do _G[name] = old[name] end
    if not ok then error(err) end
end

test('ordinary letters inspect old receipt state once per inbox pass and partial invoices keep their match',function()
    local inbox={}
    for i=1,24 do inbox[i]=mail(nil,0) end
    fixture(inbox,function()
        local reads=0
        local history=A.FeatureState().mailSeen
        local inactive={__index=function(_,key)
            if key=='active' then reads=reads+1;return false end
        end}
        for i=1,100 do history[i]=setmetatable({},inactive) end
        local pending={active=true,sender='Auction House',subject='Pending invoice'}
        history[101]=pending;inbox[1].subject='Pending invoice'
        check(not A.ScanMailbox());check(pending.active);eq(reads,100)
        inbox[1].subject='Personal letter';check(A.ScanMailbox());check(not pending.active)
        eq(#A.features.ledger,0)
    end)
end)
test('profession mail stock survives incomplete inbox pages and attachment loads and refreshes once on a real change',function()
    local letter=mail(nil,0,{item(2447,5)})
    fixture({letter},function(c)
        local function amount()return A.Profession:Stock(T.key(2447),false).mail end
        eq(amount(),5)
        local revision=A.inventoryRevision
        T.event('MAIL_INBOX_UPDATE');eq(A.inventoryRevision,revision)
        letter.headerMissing=true;T.event('MAIL_INBOX_UPDATE');eq(amount(),5)
        letter.headerMissing=nil;letter.attachments[1].missing=true
        T.event('MAIL_INBOX_UPDATE');eq(amount(),5)
        letter.attachments[1].missing=nil;letter.attachments[1].count=8;c.extra=1
        T.event('MAIL_INBOX_UPDATE');eq(amount(),5);eq(A.inventoryRevision,revision)
        c.extra=0;T.event('MAIL_INBOX_UPDATE');eq(amount(),8);eq(A.inventoryRevision,revision+1)
        c.inbox[1]=nil;T.event('MAIL_SHOW');eq(amount(),8)
        T.event('MAIL_INBOX_UPDATE');eq(amount(),0)
    end)
end)

T.clockTest('a prior-day sale survives persistence and repeated inbox reads without using another flask cost',function()
    fixture({},function(c)
        local key=T.key(101)
        T.advance(A.LocalMidnight(time(),1)-time()-600)
        A.RecordTrade({kind='commodity',name='Item 101',key=key,quantity=2,total=440})
        A.RecordTrade({kind='post',row={key=key,name='Item 101'},quantity=2,price=500,deposit=20,duration=1},900)
        A.RememberSaleTime({name='Item 101',itemID=101,quantity=2,auctionID=900,stamp=time()})
        local state=A.FeatureState()
        local thenAt=time()
        local saved=A.DecodeSavedData(A.EncodeSavedData({posts=state.posts,saleMoments=state.saleMoments}))
        state.posts,state.saleMoments=saved.posts,saved.saleMoments
        T.advance(32400)
        c.inbox[1]=mail('seller',970)
        T.event('MAIL_INBOX_UPDATE');T.event('MAIL_INBOX_UPDATE');A.ScanMailbox()
        local row=state.ledger[3]
        eq(#state.ledger,3);eq(row.at,thenAt);eq(row.recordedAt,time());eq(row.profit,510)
        eq(row.cash,970);eq(row.proceeds,950);eq(A.LedgerTotals().sales,1)
    end)
end)
test('cancellation mail releases a verified removal once without inventing a sale or deposit loss',function()
    fixture({},function(c)
        local key=T.key(101)
        local row={key=key,name='Item 101',auctionID=818,quantity=2}
        A.RecordTrade({kind='commodity',name=row.name,key=key,quantity=2,total=333})
        A.RecordTrade({kind='post',row=row,quantity=2,price=500,deposit=20,duration=1},818)
        A.MarkPostedRemoval(row)
        eq(A.RecordedCost(key,2),nil)
        local m=mail(nil,0,{item(101,2)});m.subject='Auction cancelled: Item 101'
        c.inbox[1]=m
        T.event('MAIL_INBOX_UPDATE');eq(A.RecordedCost(key,2),333)
        eq(A.TakeRecordedCost(key,2),333)
        T.event('MAIL_INBOX_UPDATE');eq(A.RecordedCost(key,2),nil)
        eq(A.LedgerTotals().sales,0);eq(A.LedgerTotals().profit,0)
    end)
end)
test('cancelled auction returns can be collected directly', function()
    local returned = mail(nil, 0, {item(101)})
    returned.subject = 'Auction cancelled: Item 101'
    fixture({returned}, function(c)
        check(M:Start('returns'));check(M.job)
        c.ack();c.tick();check(not M.job)
    end)
end)
test('collection records each sale before taking its gold even when quantities arrive late', function()
    local late, ready = mail('seller', 970), mail('seller', 970)
    late.quantity = nil
    fixture({ready, late}, function(c)
        check(M:Start('sales')); eq(#c.requests, 1); eq(c.requests[1].mail, ready)
        eq(c.requests[1].ledgerCount, 1); c.ack(); c.tick()
        eq(#c.requests, 1); eq(#c.inbox, 1)
        late.quantity = 3; c.tick(); eq(c.requests[2].mail, late)
        eq(c.requests[2].ledgerCount, 2); c.finish()
        eq(#A.FeatureState().ledger, 2); eq(A.FeatureState().ledger[2].quantity, 3)
    end)
end)

test('late identical paid invoices cannot reuse a collected receipt while a partial inbox is loading', function()
    for _,keep in ipairs({false,true}) do
        local first,late = mail('seller',970),mail('seller',970)
        first.keep=keep;late.quantity=nil
        fixture({first,late},function(c)
            M:Start('sales');c.ack();eq(#c.requests,1)
            late.quantity=2;c.tick();c.finish()
            eq(#c.requests,2);eq(#A.features.ledger,2)
            A.ScanMailbox();eq(#A.features.ledger,2)
        end)
    end
end)

test('collector rechecks that the exact selected sale reached the ledger', function()
    fixture({mail('seller', 970)}, function(c)
        local scan = A.ScanMailbox
        A.ScanMailbox = function() return true end
        local ok, err = pcall(function() M:Start('all'); c.tick(); eq(#c.requests, 0) end)
        A.ScanMailbox = scan; check(ok, err)
        c.finish(); eq(#c.requests, 1); eq(#A.FeatureState().ledger, 1)
    end)
end)

test('opening mail builds the collection bar without taking any money or items', function()
    fixture({mail('seller', 970)}, function(c)
        eq(#c.requests, 0); check(A.mailboxPanel:IsShown()); check(A.mailboxPanel.buttons.all.enabled)
        check(not A.mailboxPanel.buttons.stop.enabled); A.OpenMailbox(); eq(#c.requests, 0)
        eq(#T.calls(), 0)
    end)
end)
test('collect all drains money and sparse attachment slots while leaving COD, letters and pending proceeds', function()
    local gift = mail(nil, 500, {[2] = item(2447, 20), [5] = item(101)})
    local cod, pending, letter = mail(nil, 0, {item(101)}), mail('seller_temp_invoice', 0), mail(nil, 0)
    cod.cod = 200
    fixture({gift, cod, pending, letter}, function(c)
        check(M:Start('all')); check(not A.mailboxPanel.buttons.all.enabled); check(A.mailboxPanel.buttons.stop.enabled)
        c.finish(); eq(#c.requests, 3); eq(#c.inbox, 3); eq(M.summary.money, 500); eq(M.summary.items, 2)
        eq(M.summary.done, 3); check(M.complete); check(M.status:find('COD', 1, true)); check(not c.external)
    end)
end)
test('proceeds collection takes only settled auction money and keeps other mail', function()
    local sale = mail('seller', 970, {item(101)})
    fixture({mail(nil, 500), mail('buyer', 0, {item(2447, 20)}), sale}, function(c)
        M:Start('sales'); c.finish(); eq(#c.requests, 1); eq(c.requests[1].mail, sale); eq(c.requests[1].kind, 'money')
        eq(#c.inbox, 3); eq(M.summary.money, 970); eq(M.summary.items, 0)
    end)
end)
test('purchases and returns use separate filters without taking gifts or sale proceeds', function()
    local purchase, expired, cancelled = mail('buyer', 0, {item(101)}), mail(nil, 0, {item(101)}), mail(nil, 0, {item(2447)})
    expired.subject, cancelled.subject = 'Auction expired: Item 101', 'Auction cancelled: Item 2447'
    fixture({mail(nil, 100), purchase, expired, cancelled, mail('seller', 970)}, function(c)
        M:Start('purchases'); c.finish(); eq(#c.requests, 1); eq(c.requests[1].mail, purchase)
        M:Start('returns'); c.finish(); eq(#c.requests, 3); eq(#c.inbox, 2); eq(M.summary.items, 2)
    end)
end)
test('collector re-reads shifted inbox indexes and identical sales import once each', function()
    fixture({mail('seller', 970), mail('seller', 970)}, function(c)
        eq(#A.features.ledger, 2); M:Start('sales'); eq(c.requests[1].index, 2)
        table.insert(c.inbox, 1, mail('seller', 970))
        T.event('MAIL_INBOX_UPDATE'); eq(#A.features.ledger, 3)
        c.finish(); eq(#c.requests, 3); eq(M.summary.money, 2910); eq(#A.features.ledger, 3)
        T.event('MAIL_INBOX_UPDATE'); eq(#A.features.ledger, 3)
    end)
end)
test('collection preserves tracked sale profit and never adds a second cash transaction', function()
    fixture({}, function(c)
        A.RecordTrade({kind = 'commodity', key = T.key(101), name = 'Item 101', quantity = 2, total = 600})
        A.RecordTrade({kind = 'post', row = {key = T.key(101), name = 'Item 101'}, quantity = 2, price = 500, deposit = 20}, 88)
        c.inbox[1] = mail('seller', 970)
        M:Start('sales'); eq(c.requests[1].ledgerCount, 3)
        eq(A.features.ledger[3].profit, 350); c.finish(); eq(#A.features.ledger, 3)
        eq(A.features.ledger[3].cash, 970); eq(M.summary.money, 970)
    end)
end)
test('mail success events cannot advance the collector before contents change', function()
    fixture({mail(nil, 100), mail(nil, 200)}, function(c)
        M:Start('all'); c.busy = false
        T.event('MAIL_SUCCESS'); T.event('MAIL_SUCCESS'); c.tick(1)
        eq(#c.requests, 1); eq(M.job.done, 0)
        c.finish(); eq(#c.requests, 2); eq(M.summary.done, 2)
    end)
end)
test('missing mail responses time out without repeating a collection request', function()
    fixture({mail(nil, 100)}, function(c)
        M:Start('all'); c.busy = false; c.tick(13)
        check(not M.job); eq(#c.requests, 1); eq(M.summary.done, 0); check(not M.complete)
    end)
end)
test('full bags and mail failures stop the queue without crediting uncollected attachments', function()
    fixture({mail('buyer', 0, {item(101), item(2447, 20)})}, function(c)
        M:Start('purchases'); T.event('UI_ERROR_MESSAGE', 1, 'Inventory is full')
        check(not M.job); eq(M.summary.items, 0); check(M.status:find('Inventory is full', 1, true))
        c.pending, c.busy = nil, false; M:Start('purchases'); T.event('MAIL_FAILED')
        check(not M.job); eq(#c.requests, 2); eq(M.summary.items, 0)
    end)
end)
test('closing mail, combat and the stop button prevent further collections', function()
    for _, stop in ipairs({'close', 'combat', 'button'}) do
        fixture({mail(nil, 100), mail(nil, 200)}, function(c)
            M:Start('all')
            if stop == 'close' then T.event('MAIL_CLOSED')
            elseif stop == 'combat' then c.combat = true; T.event('PLAYER_REGEN_DISABLED')
            else A.mailboxPanel.buttons.stop.scripts.OnClick() end
            check(not M.job); c.ack(); c.tick(1); eq(#c.requests, 1)
        end)
    end
end)
test('an external mail action stops the collector but its own secure hooks do not', function()
    fixture({mail(nil, 100), mail(nil, 200)}, function(c)
        M:Start('all'); check(M.job); AutoLootMailItem(1)
        check(not M.job); check(M.status:find('Another mail action', 1, true)); c.ack(); eq(#c.requests, 1)
    end)
end)
test('uncached auction invoice details are imported before proceeds can be collected', function()
    local sale = mail('seller', 970); sale.invoiceMissing = true
    fixture({sale}, function(c)
        eq(#A.features.ledger, 0); M:Start('all'); eq(#c.requests, 0)
        sale.invoiceMissing = false; c.tick(1)
        eq(c.requests[1].ledgerCount, 1); c.finish(); eq(#A.features.ledger, 1)
    end)
end)
test('expired auctions wait for item metadata before collection and ledger import', function()
    local expired = mail(nil, 0, {item(9999)}); expired.subject = 'Auction expired: Item 9999'
    fixture({expired}, function(c)
        M:Start('returns'); eq(#c.requests, 0)
        T.setupItem(9999, 2, 4, 10); c.tick(1)
        eq(c.requests[1].ledgerCount, 1); eq(A.features.ledger[1].kind, 'Expiration'); c.finish()
    end)
end)
test('uncached headers and disappearing attachment metadata cannot falsely confirm collection', function()
    local purchase = mail('buyer', 0, {item(101)}); purchase.headerMissing = true
    fixture({purchase}, function(c)
        M:Start('all'); eq(#c.requests, 0)
        purchase.headerMissing = false; c.tick(1); eq(#c.requests, 1)
        c.busy = false; purchase.attachments[1].missing = true; c.tick(1); eq(M.job.done, 0)
        purchase.attachments[1].missing = false; c.tick(1); eq(M.job.done, 0)
        c.finish(); eq(M.summary.items, 1)
    end)
end)
test('overflow mail loads in a later page and joins the same collection', function()
    fixture({mail(nil, 100)}, function(c)
        c.extra, c.page = 2, {mail(nil, 200), mail('buyer', 0, {item(2447, 20)})}
        M:Start('all'); c.finish()
        eq(c.refreshes, 1); eq(#c.requests, 3); eq(M.summary.money, 300); eq(M.summary.items, 1); check(M.complete)
    end)
end)
test('overflow refresh honors the server cooldown and can be stopped while waiting', function()
    fixture({}, function(c)
        c.extra, c.allowed, c.page = 1, false, {mail(nil, 100)}
        M:Start('all'); c.tick(1); eq(c.refreshes, 0)
        c.allowed = true; c.tick(2); c.finish(); eq(c.refreshes, 1); eq(M.summary.money, 100)
    end)
end)
test('an unchanged overflow inbox stops with a partial result instead of a false completion', function()
    fixture({mail(nil, 0)}, function(c)
        c.extra = 2; M:Start('all'); eq(c.refreshes, 1)
        c.tick(13); check(not M.job); check(not M.complete); eq(c.refreshes, 1); eq(#c.requests, 0)
        check(M.status:find('server', 1, true))
    end)
end)
test('collection refuses closed mail, combat, overlapping commands and unsupported modes', function()
    fixture({mail(nil, 100)}, function(c)
        A.mailOpen = false; check(not M:Start('all')); A.mailOpen = true
        c.combat = true; check(not M:Start('all')); c.combat = false
        c.busy = true; check(not M:Start('all')); c.busy = false
        check(not M:Start('unknown')); eq(#c.requests, 0)
    end)
end)
test('synchronous mail completion and API failures leave a consistent collection state', function()
    fixture({mail(nil, 100), mail('buyer', 0, {item(101)})}, function(c)
        c.sync = true; M:Start('all'); c.finish(); eq(M.summary.done, 2); eq(M.summary.money, 100)
    end)
    fixture({mail(nil, 100)}, function(c)
        c.fail = true; M:Start('all'); check(not M.job); eq(M.summary.done, 0); eq(#c.requests, 1)
    end)
end)
test('classic mail collection works without optional C_Mail pending or cooldown APIs', function()
    fixture({mail(nil, 100), mail('buyer', 0, {item(2447, 20)})}, function(c)
        C_Mail = nil; M:Start('all'); c.finish(); eq(M.summary.done, 2); check(M.complete)
    end)
end)
test('a changed mail or COD amount is rechecked after ledger import before any collection call', function()
    local gift = mail(nil, 100)
    fixture({gift}, function(c)
        local scan = A.ScanMailbox
        A.ScanMailbox = function() scan(); gift.cod = 500 end
        local ok, err = pcall(function() M:Start('all'); eq(#c.requests, 0); c.tick(); check(not M.job); eq(#c.requests, 0) end)
        A.ScanMailbox = scan
        if not ok then error(err) end
    end)
end)

test('settled sale details arriving without another inbox event reach Accounting', function()
    local sale = mail('seller', 970); sale.invoiceMissing = true
    fixture({sale}, function(c)
        eq(#A.features.ledger, 0)
        sale.invoiceMissing = false
        T.advance(.3); A.eventFrame.scripts.OnUpdate(A.eventFrame, .3)
        eq(#A.features.ledger, 1)
        eq(A.features.ledger[1].proceeds, 950)
        eq(A.ProfitLoss(30).sales, 1)
        eq(#c.requests, 0)
    end)
end)
test('Named sale mail survives reorder and collection alongside identical anonymous and named invoices',function()
    local a,b,c=mail('seller',970),mail('seller',970),mail('seller',970)
    a.player,b.player='Moon-Realm','Fern'
    fixture({a,b},function(f)
        local ledger=A.FeatureState().ledger
        eq(#ledger,2);eq(ledger[1].buyer,'Moon-Realm');eq(ledger[2].buyer,'Fern')
        f.inbox[1],f.inbox[2],f.inbox[3]=c,b,a
        T.event('MAIL_INBOX_UPDATE');eq(#ledger,3);eq(ledger[3].buyer,nil)
        local _,_,_,receipt=A.ScanMailbox(3);eq(receipt.buyer,'Moon-Realm')
        TakeInboxMoney(2);f.ack(false);eq(#ledger,3);eq(A.ProfitLoss(30).saleNet,2850)
        T.event('MAIL_CLOSED');T.event('MAIL_SHOW');eq(#ledger,3)
    end)
end)
test('History shows a late buyer on the linked invoice without rebooking a sale, and hides commerce buyers',function()
    local a=mail('seller',970)
    fixture({a},function(f)
        local ledger=A.FeatureState().ledger;eq(#ledger,1);eq(ledger[1].buyer,nil)
        a.player='Ivy';T.event('MAIL_INBOX_UPDATE');eq(#ledger,1);eq(ledger[1].buyer,'Ivy')
        local hidden=mail('seller',970);hidden.player,hidden.commerce='Hidden',true;table.insert(f.inbox,1,hidden)
        T.event('MAIL_INBOX_UPDATE');eq(#ledger,2);eq(ledger[2].buyer,nil)
        local old=mail('seller',970);old.name='Legacy';old.player='LegacyBuyer';f.inbox[3]=old
        T.event('MAIL_INBOX_UPDATE');eq(#ledger,3)
        local seen=A.FeatureState().mailSeen[3];seen.ledgerID,seen.buyer,ledger[3].buyer=nil,nil,nil
        T.event('MAIL_INBOX_UPDATE');eq(#ledger,3);eq(ledger[3].buyer,nil)
        A.OpenSuite('RecentTrades');A.RefreshSuite()
        local tip=GameTooltip.AddLine;local buyer
        GameTooltip.AddLine=function(_,line) if line:find('Buyer: ',1,true) then buyer=line end end
        for _,row in ipairs(A.suite.rows) do
            if row.data and row.data.entry==ledger[1] then row.scripts.OnEnter(row);break end
        end
        GameTooltip.AddLine=tip;eq(buyer,'Buyer: Ivy')
    end)
end)
test('Collection rechecks the buyer if two otherwise identical invoices swap inbox positions',function()
    local a,b=mail('seller',970),mail('seller',970)
    a.player,b.player='Fern','Ivy'
    fixture({a,b},function(c)
        local scan=A.ScanMailbox
        A.ScanMailbox=function(index)
            local ok,sig,expiry,receipt=scan(index)
            if index then c.inbox[1],c.inbox[2]=c.inbox[2],c.inbox[1] end
            return ok,sig,expiry,receipt
        end
        local ok,err=pcall(M.Start,M,'sales');A.ScanMailbox=scan;check(ok,err)
        eq(#c.requests,0);c.finish();eq(#c.requests,2);eq(#A.features.ledger,2)
    end)
end)

test('ready sales import while an unrelated inbox header remains uncached', function()
    local letter = mail(nil, 0); letter.headerMissing = true
    fixture({letter, mail('seller', 970)}, function(c)
        eq(#A.features.ledger, 1); eq(#A.features.mailSeen, 1)
        check(A.features.mailSeen[1].active); check(not A.ScanMailbox())
        letter.headerMissing = false; check(A.ScanMailbox())
        eq(#A.features.ledger, 1)
        eq(#c.requests, 0)
    end)
end)

test('native money collection captures late-ready invoices before synchronous removal', function()
    local sale = mail('seller', 970); sale.invoiceMissing = true
    fixture({sale}, function(c)
        sale.invoiceMissing = false; c.sync = true
        TakeInboxMoney(1)
        eq(#c.requests, 1); eq(c.requests[1].ledgerCount, 1)
        eq(#c.inbox, 0); eq(#A.features.ledger, 1)
        eq(A.ProfitLoss(30).saleNet, 950); eq(A.ProfitLoss(30).unknown, 1)
        check(A.features.ledger[1].profit == nil)
        T.event('MAIL_INBOX_UPDATE'); T.event('MAIL_CLOSED'); T.event('MAIL_SHOW')
        eq(#A.features.ledger, 1)
    end)
end)

test('other collectors retain their original functions arguments and return values', function()
    local sale = mail('seller', 970); sale.invoiceMissing = true
    fixture({sale}, function(c)
        local calls, receivedIndex, receivedSlot, ledgerCount = 0
        M.ledgerHooks.AutoLootMailItem = nil
        AutoLootMailItem = function(index, slot)
            calls, receivedIndex, receivedSlot = calls + 1, index, slot
            ledgerCount = #A.features.ledger
            table.remove(c.inbox, index)
            return 'original result', 17
        end
        M:InstallLedgerHooks(); local wrapped = AutoLootMailItem
        M:InstallLedgerHooks(); eq(AutoLootMailItem, wrapped)
        sale.invoiceMissing = false
        local a, b = AutoLootMailItem(1, 3)
        eq(calls, 1); eq(receivedIndex, 1); eq(receivedSlot, 3)
        eq(ledgerCount, 1); eq(a, 'original result'); eq(b, 17)
        eq(#c.requests, 0); eq(#A.features.ledger, 1)
        T.event('MAIL_INBOX_UPDATE'); eq(#A.features.ledger, 1)
    end)
end)

test('mail retries stop when complete after a timeout or when the mailbox closes', function()
    local sale = mail('seller', 970); sale.invoiceMissing = true
    fixture({sale}, function(c)
        check(M.ledgerScan)
        local scan, calls = A.ScanMailbox, 0
        A.ScanMailbox = function() calls = calls + 1; return scan() end
        local ok, err = pcall(function()
            for _ = 1, 12 do T.advance(.25); M:LedgerTick() end
            check(calls > 0); check(M.ledgerScan)
            sale.invoiceMissing = false; T.advance(.25); M:LedgerTick()
            eq(#A.features.ledger, 1); check(not M.ledgerScan)
            local completeCalls = calls
            for _ = 1, 20 do T.advance(.25); M:LedgerTick() end
            eq(calls, completeCalls)
            sale.invoiceMissing = true; T.event('MAIL_INBOX_UPDATE')
            local start = calls
            for _ = 1, 50 do T.advance(.25); M:LedgerTick() end
            check(not M.ledgerScan); check(calls - start <= 40)
            local timeoutCalls = calls
            for _ = 1, 20 do T.advance(.25); M:LedgerTick() end
            eq(calls, timeoutCalls)
            T.event('MAIL_INBOX_UPDATE'); check(M.ledgerScan)
            T.event('MAIL_CLOSED'); check(not M.ledgerScan)
            local closedCalls = calls
            T.advance(1); M:LedgerTick(); eq(calls, closedCalls)
            sale.invoiceMissing = false; T.event('MAIL_SHOW')
            eq(#A.features.ledger, 1); eq(#c.requests, 0)
        end)
        A.ScanMailbox = scan
        check(ok, err)
    end)
end)

test('frozen expiry, an empty reopening view, and reordering do not rebook settled mail',function()
    local a,b=mail('seller',970),mail('seller',970)
    a.player,b.player='Buyer','Buyer'
    fixture({a},function(c)
        local state=A.FeatureState()
        for _,seconds in ipairs({200,460,900})do
            T.advance(seconds);a.expires=a.expires+seconds;T.event('MAIL_INBOX_UPDATE')
            eq(#state.ledger,1)
        end
        c.inbox[1]=nil;T.event('MAIL_CLOSED');T.event('MAIL_SHOW');T.event('MAIL_INBOX_UPDATE');T.advance(.3);M:LedgerTick()
        c.inbox[1],c.inbox[2]=b,a;T.event('MAIL_INBOX_UPDATE');eq(#state.ledger,2)
        c.inbox[1],c.inbox[2]=a,b;T.event('MAIL_INBOX_UPDATE');eq(#state.ledger,2)
        eq(A.ProfitLoss(30).saleNet,1900)
    end)
end)

test('native collection of one copy does not suppress an identical new paid receipt',function()
    local a=mail('seller',970);a.keep=true
    fixture({a},function(c)
        TakeInboxMoney(1);c.ack(false)
        c.inbox[2]=mail('seller',970);T.event('MAIL_INBOX_UPDATE')
        eq(#A.FeatureState().ledger,2);A.ScanMailbox();eq(#A.FeatureState().ledger,2)
    end)
end)

test('partial invoices never guess sale quantity or record invalid fees', function()
    local sale = mail('seller', 970); sale.quantity = nil
    fixture({sale}, function(c)
        eq(#A.features.ledger, 0); check(not A.ScanMailbox())
        sale.quantity = 2; sale.fee = nil; check(not A.ScanMailbox())
        sale.fee = -50; check(not A.ScanMailbox())
        sale.fee = 0/0; check(not A.ScanMailbox())
        eq(#A.features.mailSeen, 0); eq(#A.features.ledger, 0)
        sale.fee = 50; T.advance(.25); M:LedgerTick()
        eq(#A.features.ledger, 1); eq(A.features.ledger[1].quantity, 2)
        eq(A.features.ledger[1].cash, 970)
        eq(#c.requests, 0)
    end)
end)

test('identical sales remain distinct across native collection and mailbox reopening', function()
    local a, b = mail('seller', 970), mail('seller', 970)
    a.invoiceMissing, b.invoiceMissing = true, true
    fixture({a, b}, function(c)
        a.invoiceMissing, b.invoiceMissing = false, false
        TakeInboxMoney(2); eq(#A.features.ledger, 2); c.ack(false)
        TakeInboxMoney(1); c.ack(false)
        eq(#A.features.ledger, 2); eq(A.ProfitLoss(30).saleNet, 1900)
        T.event('MAIL_CLOSED'); T.event('MAIL_SHOW')
        eq(#A.features.ledger, 2)
        c.inbox[1] = mail('seller', 970); T.event('MAIL_INBOX_UPDATE')
        eq(#A.features.ledger, 3)
        T.advance(.25); M:LedgerTick(); eq(#A.features.ledger, 3)
    end)
end)

test('temporary sale notices and ordinary money mail never become settled sales', function()
    local sale = mail('seller_temp_invoice', 0)
    fixture({sale, mail(nil, 1000)}, function(c)
        T.advance(.25); M:LedgerTick(); eq(#A.features.ledger, 0)
        check(not M.ledgerScan); eq(#c.requests, 0)
        sale.kind, sale.money = 'seller', 970; T.event('MAIL_INBOX_UPDATE')
        eq(#A.features.ledger, 1)
        eq(A.ProfitLoss(30).saleNet, 950)
    end)
end)

test('mail stock observer failures cannot discard a settled sale receipt', function()
    local sale = mail('seller', 970); sale.invoiceMissing = true
    fixture({sale}, function(c)
        sale.invoiceMissing = false
        local original = A.Profession.CaptureMail
        A.Profession.CaptureMail = function() error('simulated optional stock failure') end
        local ok = pcall(T.event, 'MAIL_INBOX_UPDATE')
        A.Profession.CaptureMail = original
        check(not ok); eq(#A.features.ledger, 1)
        eq(A.ProfitLoss(30).sales, 1)
        T.advance(.25); M:LedgerTick()
        eq(#A.features.ledger, 1); eq(#c.requests, 0)
    end)
end)

test('an import error never suppresses retry receipts or blocks native money collection', function()
    local sale = mail('seller', 970); sale.invoiceMissing = true
    fixture({sale}, function(c)
        sale.invoiceMissing = false
        local original = A.RecordSale
        A.RecordSale = function() error('simulated ledger import failure') end
        local ok, err = pcall(TakeInboxMoney, 1)
        A.RecordSale = original
        check(ok, err); eq(#c.requests, 1)
        eq(#A.features.ledger, 0); eq(#A.features.mailSeen, 0)
        check(M.ledgerError); check(M.ledgerScan)
        T.advance(.25); M:LedgerTick()
        eq(#A.features.ledger, 1); check(not M.ledgerError)
        c.ack(false); eq(#A.features.ledger, 1)
    end)
end)

test('new mailbox sales invalidate a previously empty Accounting report', function()
    local sale = mail('seller', 970); sale.invoiceMissing = true
    fixture({sale}, function(c)
        A.AccountReport(30, A.Market.scope)
        for _ = 1, 10 do A.AccountWork(function() return true end) end
        local report = A.AccountReport(30, A.Market.scope)
        eq(report.totals.sales, 0)
        sale.invoiceMissing = false; T.advance(.25); M:LedgerTick()
        A.AccountReport(30, A.Market.scope)
        for _ = 1, 10 do A.AccountWork(function() return true end) end
        report = A.AccountReport(30, A.Market.scope)
        eq(report.totals.sales, 1); eq(report.totals.saleNet, 950)
        eq(report.totals.unknown, 1); eq(#c.requests, 0)
    end)
end)
