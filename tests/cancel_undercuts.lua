local T=...
local A,M,AH,test,eq,check=T.A,T.M,C_AuctionHouse,T.test,T.eq,T.check
local clicking=false
local function click(fn)
    clicking=true;local ok,err=pcall(fn);clicking=false;check(ok,err)
end
local function fixture(n,fn)
    T.reset();T.bag(nil);M.pumpingSequence=nil;M.history={};A.db.history={[M.scope]=M.history}
    local w={live={},fees={},money=1000000,full=true,sent={}}
    local originals={}
    for _,k in ipairs({'GetNumOwnedAuctions','GetOwnedAuctionInfo','HasFullOwnedAuctionResults','CanCancelAuction','GetCancelCost','CancelAuction'})do originals[k]=AH[k]end
    local money=GetMoney
    GetMoney=function()return w.money end
    AH.GetNumOwnedAuctions=function()return #w.live end
    AH.GetOwnedAuctionInfo=function(i)return w.live[i]end
    AH.HasFullOwnedAuctionResults=function()return w.full end
    AH.CanCancelAuction=function(id)for _,r in ipairs(w.live)do if r.auctionID==id then return not r.blocked and r.status~=1 end end;return false end
    AH.GetCancelCost=function(id)return w.fees[id]end
    AH.CancelAuction=function(id)check(clicking,'Cancellation sent without a physical click');w.sent[#w.sent+1]=id;originals.CancelAuction(id)end
    for i=1,n do
        local id=100+i;T.setupItem(id,2,4,10)
        local r={auctionID=i,key=T.key(id),name='Checked item '..i,quantity=2,total=2000,
            price=1000,competitor=900,checked=time(),check='Undercut',undercut=true}
        M.owned[#M.owned+1]=r
        w.live[#w.live+1]={auctionID=i,itemKey=T.key(id),quantity=2,buyoutAmount=2000,status=0}
        w.fees[i]=50
    end
    w.ack=function(id,payload)
        for i=#w.live,1,-1 do if w.live[i].auctionID==id then table.remove(w.live,i)end end
        T.event('AUCTION_CANCELED',payload~=nil and payload or id)
    end
    A.OpenSuite('My Auctions')
    local ok,err=xpcall(function()fn(w)end,debug.traceback)
    for k,v in pairs(originals)do AH[k]=v end
    GetMoney=money;A.StopUndercutCancellation();M.pending=nil;A.HideReview()
    check(ok,err)
end
local function prepare()click(A.PrepareCancelUndercuts);check(M.pending and M.pending.kind=='cancelUndercuts',M.status)end
local function chooseCancelType(text)
    local selector=A.suite.cancelType
    if selector:GetText()==text then return end
    check(selector.enabled,"Cancellation type should be available")
    selector.scripts.OnClick()
    for _,row in ipairs(A.actionMenu.rows)do
        if row:IsShown() and row:GetText()==text then
            check(row.enabled);row.scripts.OnClick(row);eq(selector:GetText(),text);return
        end
    end
    error("Missing cancellation type "..text)
end
local function start()
    chooseCancelType('Undercut only')
    click(A.suite.cancel.scripts.OnClick)
end

test('zero-ID cancellation receipts unlock each next auction without automatic submissions',function()
    fixture(3,function(w)
        start();local q=A.cancelUndercutBatch;eq(#w.sent,1)
        for id=1,3 do
            w.ack(id,0);check(not M.pending,'Zero-ID receipt left cancellation waiting')
            eq(q.confirmed,id);eq(q.index,id+1);eq(#M.owned,3-id)
            T.event('AUCTION_CANCELED',0);eq(q.confirmed,id)
            T.tick(1);eq(#w.sent,id)
            if id<3 then
                check(A.suite.cancel.enabled);eq(A.suite.cancel:GetText(),'Cancel next ('..(3-id)..')')
                click(A.suite.cancel.scripts.OnClick);eq(#w.sent,id+1);eq(w.sent[id+1],id+1)
            end
        end
        check(not A.cancelUndercutBatch);eq(#A.FeatureState().ledger,3)
        check(M.status:find('Cancelled all 3',1,true))
    end)
end)

test('synchronous zero-ID cancellation replies preserve completed state and leave the next click ready',function()
    fixture(2,function(w)
        local old=AH.CancelAuction
        AH.CancelAuction=function(id)old(id);w.ack(id,0)end
        start();check(not M.pending);eq(A.cancelUndercutBatch.confirmed,1)
        check(A.suite.cancel.enabled);check(not A.suite.review:IsShown())
        check(M.status:find('Cancelled 1 / 2',1,true));eq(M.lastTradeCall.state,'Confirmed')
        T.tick(1);eq(#w.sent,1);click(A.suite.cancel.scripts.OnClick)
        check(not M.pending and not A.cancelUndercutBatch);eq(#w.sent,2);eq(#A.FeatureState().ledger,2)
    end)
end)

test('zero-ID cancellation cannot confirm an unsent review or a different transaction',function()
    fixture(2,function(w)
        prepare();local review=M.pending;T.event('AUCTION_CANCELED',0);eq(M.pending,review);eq(#w.sent,0)
        A.suite.review.cancel.scripts.OnClick()
        M:PrepareCancel(M.owned[1]);local pending=M.pending
        T.event('AUCTION_CANCELED',0);eq(M.pending,pending)
        pending.state='waiting';T.event('AUCTION_CANCELED',0);eq(M.pending,pending);eq(#A.FeatureState().ledger,0)
        pending.state='review';click(A.suite.review.confirm.scripts.OnClick);eq(#w.sent,1)
        T.event('AUCTION_CANCELED',999);eq(M.pending,pending)
        w.ack(1,0);check(not M.pending);eq(#A.FeatureState().ledger,1)
        M.job=nil;M.pending={kind='item',state='waiting',row={auctionID=2,key=T.key(102)},total=2000,at=GetTime()}
        pending=M.pending;T.event('AUCTION_CANCELED',0);eq(M.pending,pending);eq(#A.FeatureState().ledger,1)
    end)
end)

test('zero-ID cancellation still records a sent request after Stop closure or combat without continuing',function()
    for _,action in ipairs({'Stop','AUCTION_HOUSE_CLOSED','PLAYER_REGEN_DISABLED'})do
        fixture(2,function(w)
            start();if action=='Stop' then A.suite.stop.scripts.OnClick()else T.event(action)end
            check(M.pending);check(not A.cancelUndercutBatch)
            w.ack(1,0);check(not M.pending);eq(#A.FeatureState().ledger,1)
            T.tick(2);eq(#w.sent,1);T.event('AUCTION_CANCELED',0);eq(#A.FeatureState().ledger,1)
        end)
    end
end)

test('late zero-ID cancellation responses cannot revive a rejected batch',function()
    fixture(2,function(w)
        start();T.event('UI_ERROR_MESSAGE',1,ERR_AUCTION_DATABASE_ERROR)
        check(not M.pending and not A.cancelUndercutBatch)
        T.event('AUCTION_CANCELED',0);T.tick(1)
        eq(#A.FeatureState().ledger,0);eq(#w.sent,1);eq(#M.owned,2)
    end)
end)

test('batch start submits directly while the clicked page button stays available',function()
    fixture(2,function(w)
        A.suite.cancel:Show() -- The mock defaults new frames to hidden.
        local old=AH.CancelAuction
        AH.CancelAuction=function(id)
            local f=A.suite
            check(not f.review:IsShown() and not f.reviewShade:IsShown(),'Unexpected cancellation popup')
            check(f.cancel:IsShown() and f.cancel.enabled,'Clicked button changed before submission')
            return old(id)
        end
        click(A.suite.cancel.scripts.OnClick);eq(#w.sent,1)
        check(not A.suite.review:IsShown());check(not A.suite.reviewShade:IsShown())
        eq(A.cancelUndercutBatch.confirmed,0);w.ack(1);eq(A.cancelUndercutBatch.confirmed,1)
    end)
end)

test('cancel all undercut reviews one exact batch and sends each cancellation only on a click',function()
    fixture(3,function(w)
        prepare();local q=A.cancelUndercutBatch
        eq(#q.entries,3);eq(q.quantity,6);eq(q.cost,150);eq(#w.sent,0)
        check(not A.suite.review:IsShown());check(A.suite.cancel.enabled)
        click(function()M:Confirm()end);eq(#w.sent,1);eq(w.sent[1],1);check(not A.suite.review:IsShown())
        M:TradeEvent('AUCTION_CANCELED',99);eq(q.confirmed,0);check(M.pending)
        w.ack(1);eq(q.confirmed,1);eq(#M.owned,2);eq(A.suite.cancel:GetText(),'Cancel next (2)')
        for _=1,100 do T.tick(.01)end;eq(#w.sent,1);check(not M.pending)
        click(A.CancelNextUndercut);eq(#w.sent,2);w.ack(2);T.advance(1)
        click(A.CancelNextUndercut);eq(#w.sent,3);w.ack(3)
        check(not A.cancelUndercutBatch);eq(#M.owned,0);check(M.status:find('Cancelled all 3',1,true))
        eq(#T.calls(),3);check(not A.suite.cancel.enabled)
        local cancels=0;for _,e in ipairs(A.FeatureState().ledger)do if e.kind=='Cancellation' then cancels=cancels+1 end end;eq(cancels,3)
    end)
end)
test('undercut batch excludes tied sold protected stale unresolved and noncancellable auctions',function()
    fixture(8,function(w)
        M.owned[2].competitor=1000;M.owned[2].check='Tied lowest'
        M.owned[3].sold=true;w.live[3].status=1
        A.FeatureState().protected[A.Key(M.owned[4].key)]=true
        M.owned[5].checked=time()-121
        M.owned[6].price=nil;M.owned[6].check='Price unclear'
        w.live[7].blocked=true;w.fees[8]=nil
        M.owned[#M.owned+1]=M.owned[1]
        prepare();eq(#A.cancelUndercutBatch.entries,1);eq(A.cancelUndercutBatch.entries[1].auctionID,1);eq(#w.sent,0)
    end)
end)
test('undercut batch refuses unchecked and incomplete owned data without new searches',function()
    fixture(2,function(w)
        w.full=false;click(A.CancelNextUndercut);check(not M.pending)
        w.full=true;for _,r in ipairs(M.owned)do r.checked=nil end
        click(A.CancelNextUndercut);check(not M.pending);check(M.status:find('Check undercuts',1,true));eq(#T.calls(),0)
    end)
end)
test('undercut batch checks total fees and changed money before approval',function()
    fixture(2,function(w)
        w.money=99;click(A.CancelNextUndercut);check(not M.pending)
        w.money=100;prepare();w.money=99;click(function()M:Confirm()end)
        check(not M.pending and not A.cancelUndercutBatch);eq(#w.sent,0)
    end)
end)
test('undercut batch rejects changed price quantity variant fees and protection after review',function()
    for _,change in ipairs({function(w)w.live[2].buyoutAmount=1999 end,function(w)w.live[2].quantity=1 end,
        function(w)w.live[2].itemKey=T.key(999)end,function(w)w.fees[2]=51 end,
        function()A.FeatureState().protected[A.Key(M.owned[2].key)]=true end})do
        fixture(2,function(w)prepare();change(w);click(function()M:Confirm()end);eq(#w.sent,0);check(not M.pending and not A.cancelUndercutBatch)end)
    end
end)
test('undercut batch keeps throttled approval open and never retries automatically',function()
    fixture(2,function(w)
        prepare();T.scan.ready(false);click(function()M:Confirm()end)
        check(not A.suite.review:IsShown());check(M.status:find('Server busy',1,true));check(A.suite.cancel.enabled);eq(#w.sent,0)
        T.scan.ready(true);T.tick(1);eq(#w.sent,0)
        click(function()M:Confirm()end);eq(#w.sent,1)
    end)
end)
test('undercut batch serializes requests and preserves next position while throttled',function()
    fixture(2,function(w)
        start();click(A.CancelNextUndercut);eq(#w.sent,1)
        w.ack(1);T.scan.ready(false);click(A.CancelNextUndercut);eq(#w.sent,1)
        T.advance(1);click(A.CancelNextUndercut);eq(#w.sent,1)
        T.scan.ready(true);T.tick(1);eq(#w.sent,1);click(A.CancelNextUndercut);eq(#w.sent,2)
    end)
end)
test('undercut batch stops if a remaining auction changes or its check expires',function()
    for _,change in ipairs({function(w)w.live[1].quantity=1 end,function()M.owned[1].checked=time()-121 end,
        function()M.owned[1].undercut=false end,function()M.owned={}end})do
        fixture(2,function(w)start();w.ack(1);T.advance(1);change(w);click(A.CancelNextUndercut)
            eq(#w.sent,1);check(not M.pending and not A.cancelUndercutBatch)
        end)
    end
end)
test('stopping an in-flight undercut batch still records its matching acknowledgement once',function()
    fixture(2,function(w)
        start();A.suite.stop.scripts.OnClick();check(not A.cancelUndercutBatch);check(M.pending)
        w.ack(1);eq(#w.sent,1);check(not M.pending);eq(#M.owned,1)
        M:TradeEvent('AUCTION_CANCELED',1);eq(#M.owned,1);T.tick(2);eq(#w.sent,1)
    end)
end)
test('undercut batch clears on dismissal tab changes closing AH and combat',function()
    fixture(2,function()prepare();A.suite.review.cancel.scripts.OnClick();check(not M.pending and not A.cancelUndercutBatch)end)
    fixture(2,function(w)start();w.ack(1);A.OpenSuite('Scan');check(not A.cancelUndercutBatch);eq(#w.sent,1)end)
    for _,event in ipairs({'AUCTION_HOUSE_CLOSED','PLAYER_REGEN_DISABLED'})do
        fixture(2,function(w)start();T.event(event);check(not A.cancelUndercutBatch);w.ack(1);T.tick(1);eq(#w.sent,1)end)
    end
end)
test('undercut batch stops on rejection timeout and API failure without retrying',function()
    for _,fail in ipairs({function()M:TradeEvent('UI_ERROR_MESSAGE',1,ERR_AUCTION_DATABASE_ERROR)end,
        function()M:TradeEvent('AUCTION_HOUSE_SHOW_ERROR',1)end,function()T.tick(46)end})do
        fixture(2,function(w)start();fail();check(not M.pending and not A.cancelUndercutBatch);T.tick(1);eq(#w.sent,1)end)
    end
    fixture(2,function(w)AH.CancelAuction=nil;start();check(not M.pending and not A.cancelUndercutBatch);eq(#w.sent,0)end)
end)
test('undercut batch rejects an expired review before sending any requests',function()
    fixture(2,function(w)prepare();T.advance(31);click(function()M:Confirm()end);eq(#w.sent,0);check(not M.pending and not A.cancelUndercutBatch)end)
end)
test('undercut batch blocks competing refreshes and unchanged UI does no owned-data walks',function()
    fixture(2,function(w)
        start();w.ack(1);local requests=#T.calls();M:LoadOwned(true);eq(#T.calls(),requests);check(not M:Busy())
        local old=AH.GetOwnedAuctionInfo;local reads=0
        AH.GetOwnedAuctionInfo=function(...)reads=reads+1;return old(...)end
        for _=1,50 do A.RefreshSuite()end
        eq(reads,0);eq(#T.calls(),requests);eq(A.suite.cancel:GetText(),'Cancel next (1)')
        check(A.suite.cancel.enabled);check(not A.suite.cancelType.enabled);check(not A.suite.updateMarket.enabled)
    end)
end)

test('cancel all acts directly when Auctions is the first lazily built trading page',function()
    fixture(3,function(w)
        local fields={'suite','suiteHost','auctionButton','auctionTabHost','auctionFloat','dockProxy','window','priceWindow','tabLibrary','sectionGlow','professionPanel','professionHost','suiteDetached'}
        local previous={};for _,field in ipairs(fields)do previous[field]=A[field]end
        local detached=A.WindowState('auction').detached
        A.suite:Hide()
        A.suite,A.suiteHost,A.auctionButton,A.auctionTabHost,A.auctionFloat,A.dockProxy,A.window,A.priceWindow,A.tabLibrary,A.sectionGlow=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil
        A.professionPanel,A.professionHost=nil,nil
        A.suiteDetached=false;A.WindowState('auction').detached=false
        local ok,err=pcall(function()
            A.OpenSuite('My Auctions');A.suite.selected=M.owned[1]
            check(not A.suite.sellPrice and not A.suite.buy)
            click(A.suite.cancel.scripts.OnClick)
            check(not A.suite.review:IsShown() and not A.suite.reviewShade:IsShown());eq(#w.sent,1)
            w.ack(1)
            check(not A.suite.review:IsShown() and not A.suite.reviewShade:IsShown())
        end)
        if A.suite then A.suite:Hide()end
        for _,field in ipairs(fields)do A[field]=previous[field]end
        A.WindowState('auction').detached=detached
        check(ok,err)
    end)
end)

test('prepared cancellation reports page redraw errors without creating a modal',function()
    fixture(2,function(w)
        local refresh=A.RefreshSuite;A.RefreshSuite=function()error('Injected page rendering failure')end
        local ok,err=pcall(A.PrepareCancelUndercuts);A.RefreshSuite=refresh
        check(ok,err);check(M.pending and M.pending.kind=='cancelUndercuts')
        check(M.reviewError:find('Injected page rendering failure',1,true))
        check(not A.suite.review:IsShown() and not A.suite.reviewShade:IsShown());eq(#w.sent,0)
        click(A.suite.cancel.scripts.OnClick);eq(#w.sent,1);w.ack(1)
    end)
end)

test('prepared cancellation permits page redraws and Stop releases its state',function()
    fixture(2,function(w)
        prepare()
        for _=1,100 do A.RefreshSuite()end
        check(not A.suite.review:IsShown());eq(#w.sent,0);check(A.suite.cancel.enabled)
        M:ClearTrade();A.RefreshSuite()
        check(not M.pending and not A.cancelUndercutBatch);check(A.suite.cancel.enabled)
    end)
end)

test('cancel all never invokes the legacy confirmation window',function()
    fixture(2,function(w)
        local show=A.ShowReview;A.ShowReview=function()error('Unexpected confirmation popup')end
        local ok,err=pcall(function()start()end);A.ShowReview=show
        check(ok,err);eq(#w.sent,1);check(M.pending)
        check(not A.suite.review:IsShown() and not A.suite.reviewShade:IsShown());w.ack(1)
    end)
end)

test('blocked cancellation requests stop immediately without waiting or auto retrying',function()
    for _,event in ipairs({'ADDON_ACTION_BLOCKED','ADDON_ACTION_FORBIDDEN'})do fixture(2,function(w)
        AH.CancelAuction=function()T.event(event,'SWMG','C_AuctionHouse.CancelAuction()')end
        start();check(not M.pending and not A.cancelUndercutBatch);eq(#w.sent,0)
        check(M.status:find('Cancellation not confirmed',1,true));check(not A.suite.reviewShade:IsShown())
        T.tick(60);eq(#w.sent,0);eq(#A.FeatureState().ledger,0)
    end)end
end)

test('reskinned hosts never show a cancellation modal or input blocker',function()
    fixture(2,function(w)
        local f=A.suite
        f:SetFrameStrata('DIALOG');f:SetFrameLevel(900)
        start();eq(#w.sent,1)
        check(not f.review:IsShown() and not f.reviewShade:IsShown())
        w.ack(1);check(f.cancel.enabled)
    end)
end)

test('cancellation progress retains confirmed counts after the batch and owned-list refresh',function()
    fixture(3,function(w)
        start();local g=A.cancelUndercutBatch.tradeProgress
        eq(g.total,3);eq(g.done,0);eq(g.state,'Waiting for server')
        w.ack(1,0);eq(g.done,1);eq(g.spent,50);eq(g.state,'Ready for next click')
        T.event('AUCTION_CANCELED',0);eq(g.done,1)
        for id=2,3 do T.advance(1);click(A.CancelNextUndercut);w.ack(id,0)end
        eq(g.done,3);eq(g.spent,150);eq(g.state,'Complete')
        M:Status('0 owned auctions loaded.');A.RefreshSuite()
        local text=T.plain(A.suite.status:GetText())
        check(text:find('3/3 auctions',1,true));check(text:find('Complete',1,true))
        A.OpenSuite('Scan');A.OpenSuite('My Auctions')
        check(T.plain(A.suite.status:GetText()):find('3/3 auctions',1,true));eq(#w.sent,3)
    end)
end)

test('cancellation failure retains the successful portion and displays the actual stop reason',function()
    fixture(3,function(w)
        start();local g=A.cancelUndercutBatch.tradeProgress;w.ack(1)
        T.advance(1);click(A.CancelNextUndercut)
        T.event('UI_ERROR_MESSAGE',1,ERR_AUCTION_DATABASE_ERROR)
        eq(g.done,1);eq(g.spent,50);eq(g.state,'Not confirmed')
        check(not M.pending);check(not A.cancelUndercutBatch)
        check(A.suite.status:GetText():find(ERR_AUCTION_DATABASE_ERROR,1,true))
        check(T.plain(A.suite.status:GetText()):find('1/3 auctions',1,true))
        T.event('AUCTION_CANCELED',0);eq(g.done,1);eq(#w.sent,2)
    end)
end)

test('single cancellation keeps its review usable when the server throttle is busy',function()
    fixture(1,function(w)
        A.suite.selected=M.owned[1];M:PrepareCancel(M.owned[1]);local pending=M.pending;T.scan.ready(false)
        click(A.suite.review.confirm.scripts.OnClick)
        eq(#w.sent,0);eq(M.pending,pending);eq(pending.state,'review')
        check(not A.suite.review:IsShown() and A.suite.cancel.enabled)
        check(M.status:find('Server busy',1,true))
        eq(#A.FeatureState().ledger,0);T.scan.ready(true)
        click(A.suite.review.confirm.scripts.OnClick);eq(#w.sent,1)
        w.ack(1,0);check(not M.pending);eq(#A.FeatureState().ledger,1)
    end)
end)

test('single cancellation has a visible bounded wait and unlocks without retrying or recording success',function()
    fixture(1,function(w)
        M:PrepareCancel(M.owned[1]);click(A.suite.review.confirm.scripts.OnClick)
        local p=M.pending;eq(p.state,'waiting');eq(#w.sent,1)
        T.advance(5);A.RefreshSuite()
        check(T.plain(A.suite.status:GetText()):find('Waiting for server (10s)',1,true))
        T.event('AUCTION_CANCELED',999);eq(M.pending,p)
        T.advance(10);M:TradeTick();check(not M.pending)
        eq(#w.sent,1);eq(#w.live,1);eq(#A.FeatureState().ledger,0)
        eq(p.call.state,'Not confirmed');check(M.status:find('Cancellation not confirmed',1,true))
        check(A.suite.updateMarket.enabled);A.OpenSuite('Home');eq(A.suite.tab,'Home')
        T.tick(20);eq(#w.sent,1)
    end)
end)

test('cancellation watchdog releases the UI even when optional background work raises an error',function()
    fixture(1,function(w)
        M:PrepareCancel(M.owned[1]);click(A.suite.review.confirm.scripts.OnClick)
        local background=A.BackgroundTick
        A.BackgroundTick=function()error('simulated background failure')end
        T.advance(16)
        local ok,why=pcall(A.eventFrame.scripts.OnUpdate,A.eventFrame,.1)
        A.BackgroundTick=background
        check(not ok and tostring(why):find('simulated background failure',1,true))
        check(not M.pending);check(A.suite.updateMarket.enabled);eq(#A.FeatureState().ledger,0)
        A.OpenSuite('Home');eq(A.suite.tab,'Home');eq(#w.sent,1)
    end)
end)

test('synchronous cancellation blocks report the blamed addon and release waiting state',function()
    fixture(1,function(w)
        local cancel=AH.CancelAuction
        AH.CancelAuction=function(id)
            cancel(id);T.event('ADDON_ACTION_FORBIDDEN','ExampleHookAddon','C_AuctionHouse.CancelAuction()')
        end
        M:PrepareCancel(M.owned[1]);click(A.suite.review.confirm.scripts.OnClick)
        check(not M.pending);eq(#w.sent,1);eq(#A.FeatureState().ledger,0)
        eq(M.lastTradeCall.state,'Not confirmed')
        check(M.status:find('WoW blocked CancelAuction (ExampleHookAddon)',1,true))
        check(not A.suite.review:IsShown());check(A.suite.updateMarket.enabled)
    end)
end)

test('a throttle change at batch submission leaves Cancel next available for a new click',function()
    fixture(2,function(w)
        local ready=AH.IsThrottledMessageSystemReady;local checks=0
        AH.IsThrottledMessageSystemReady=function()checks=checks+1;return checks<3 end
        local ok,why=pcall(start);AH.IsThrottledMessageSystemReady=ready;check(ok,why)
        eq(#w.sent,0);check(not M.pending);check(A.cancelUndercutBatch and A.cancelUndercutBatch.approved)
        check(A.suite.cancel.enabled);check(not A.suite.review:IsShown())
        T.advance(1);click(A.CancelNextUndercut);eq(#w.sent,1);w.ack(1,0)
        eq(A.cancelUndercutBatch.confirmed,1)
    end)
end)

local function removalNotices(fn)
    local enum,removed=Enum.AuctionHouseNotification,ERR_AUCTION_REMOVED
    Enum.AuctionHouseNotification={AuctionRemoved=1,AuctionSold=4,AuctionWon=2,AuctionExpired=5}
    ERR_AUCTION_REMOVED='Test localized auction removed.'
    local function notify()T.event('AUCTION_HOUSE_SHOW_NOTIFICATION',Enum.AuctionHouseNotification.AuctionRemoved)end
    local function chat()T.event('CHAT_MSG_SYSTEM',ERR_AUCTION_REMOVED)end
    local ok,why=xpcall(function()fn(notify,chat)end,debug.traceback)
    Enum.AuctionHouseNotification,ERR_AUCTION_REMOVED=enum,removed
    check(ok,why)
end

test('single cancellation accepts removal notices and immediately removes only the confirmed listing',function()
    for _,source in ipairs({'notification','chat','exact','zero'})do
        fixture(3,function(w)removalNotices(function(notify,chat)
            local row,other=M.owned[1],M.owned[2];local owned=M.owned
            A.SelectItemRow(row);M:PrepareCancel(row);click(A.suite.review.confirm.scripts.OnClick)
            -- The native owned cache may still include the just-cancelled row.
            if source=='notification'then notify()elseif source=='chat'then chat()
            else T.event('AUCTION_CANCELED',source=='exact' and 1 or 0)end
            check(not M.pending);eq(M.lastTradeCall.state,'Confirmed');eq(#M.owned,2)
            eq(M.owned,owned);eq(M.owned[1],other);eq(other.check,'Undercut');check(other.undercut)
            check(not A.suite.selected);eq(#A.suite.data,2);check(not M:Busy())
            eq(#A.FeatureState().ledger,1);eq(A.FeatureState().ledger[1].kind,'Cancellation')
            T.tick(16);eq(#T.calls(),1);eq(#w.sent,1)
            check(not A.suite.status:GetText():find('Not confirmed',1,true))
        end)end)
    end
end)

test('duplicate cancellation receipt formats record and remove an auction only once',function()
    fixture(2,function(w)removalNotices(function(notify,chat)
        M:PrepareCancel(M.owned[1]);click(A.suite.review.confirm.scripts.OnClick)
        notify();chat();T.event('AUCTION_CANCELED',0);T.event('AUCTION_CANCELED',1);notify()
        eq(#A.FeatureState().ledger,1);eq(#M.owned,1);eq(M.owned[1].auctionID,2)
        eq(#w.sent,1);eq(#T.calls(),1);check(not M.pending);check(not M:Busy())
    end)end)
end)

test('removal notices cannot confirm unsent reviews purchases postings sales or unrelated chat',function()
    fixture(2,function(w)removalNotices(function(notify,chat)
        M:PrepareCancel(M.owned[1]);local p=M.pending
        notify();chat();eq(M.pending,p);eq(#M.owned,2);eq(#w.sent,0)
        p.state='waiting';notify();chat();eq(M.pending,p)
        p.state='review';click(A.suite.review.confirm.scripts.OnClick)
        for _,kind in ipairs({2,4,5,999})do T.event('AUCTION_HOUSE_SHOW_NOTIFICATION',kind,'Another item')end
        T.event('AUCTION_HOUSE_SHOW_NOTIFICATION');T.event('CHAT_MSG_SYSTEM','Unrelated message')
        eq(M.pending,p);eq(#A.FeatureState().ledger,0)
        for _,kind in ipairs({'item','commodity','post'})do
            p.kind=kind;notify();chat();eq(M.pending,p)
        end
        p.kind='cancel';local notification=Enum.AuctionHouseNotification
        Enum.AuctionHouseNotification=nil;T.event('AUCTION_HOUSE_SHOW_NOTIFICATION',1);eq(M.pending,p)
        Enum.AuctionHouseNotification=notification
        notify();check(not M.pending);eq(#A.FeatureState().ledger,1)
    end)end)
end)

test('removal notices advance a cancellation batch without another query or submission',function()
    fixture(3,function(w)removalNotices(function(notify,chat)
        start();local batch=A.cancelUndercutBatch
        for id=1,3 do
            table.remove(w.live,1)
            if id%2==1 then notify()else chat()end
            eq(batch.confirmed,id);eq(#M.owned,3-id)
            check(not M.pending);eq(#w.sent,id);eq(#T.calls(),id)
            if id<3 then
                T.tick(1);check(A.suite.cancel.enabled);eq(#w.sent,id)
                click(A.suite.cancel.scripts.OnClick)
            end
        end
        check(not A.cancelUndercutBatch);eq(#A.FeatureState().ledger,3)
    end)end)
end)

test('synchronous removal notices preserve confirmation and remove the selected listing before the API returns',function()
    fixture(1,function(w)removalNotices(function(notify)
        local cancel=AH.CancelAuction
        AH.CancelAuction=function(id)cancel(id);notify()end
        A.SelectItemRow(M.owned[1]);M:PrepareCancel(M.owned[1]);click(A.suite.review.confirm.scripts.OnClick)
        check(not M.pending and not A.suite.selected);eq(#M.owned,0);eq(#A.suite.data,0)
        eq(M.lastTradeCall.state,'Confirmed');eq(#A.FeatureState().ledger,1)
        check(not A.suite.review:IsShown());eq(#w.sent,1)
    end)end)
end)

test('cancellation receipts update the list before an optional chat observer can fail',function()
    for _,source in ipairs({'notification','chat'})do
        fixture(1,function(w)removalNotices(function(notify,chat)
            M:PrepareCancel(M.owned[1]);click(A.suite.review.confirm.scripts.OnClick)
            local alert=A.AuctionSaleAlert
            A.AuctionSaleAlert=function()error('Simulated optional sale alert error')end
            local ok,why=pcall(source=='notification' and notify or chat)
            A.AuctionSaleAlert=alert
            check(not ok and tostring(why):find('Simulated optional sale alert error',1,true))
            check(not M.pending);eq(#M.owned,0);eq(#A.suite.data,0)
            eq(M.lastTradeCall.state,'Confirmed');eq(#A.FeatureState().ledger,1);eq(#w.sent,1)
        end)end)
    end
end)

test('owned updates cannot confirm an unsent review and late notices cannot revive a timeout',function()
    fixture(1,function(w)removalNotices(function(notify,chat)
        M:PrepareCancel(M.owned[1]);local live=w.live
        w.live={};T.event('OWNED_AUCTIONS_UPDATED');check(M.pending);eq(#w.sent,0)
        w.live=live;click(A.suite.review.confirm.scripts.OnClick)
        T.tick(16);check(not M.pending);eq(#A.FeatureState().ledger,0)
        w.live={};T.event('OWNED_AUCTIONS_UPDATED')
        notify();chat();eq(#A.FeatureState().ledger,0);eq(M.lastTradeCall.state,'Not confirmed')
        eq(#w.sent,1)
    end)end)
end)

-- Missing Forever receipts must not leave either cancellation UI waiting.
local function ownedQueries()
    local n=0;for _,call in ipairs(T.calls())do if call.name=='owned' then n=n+1 end end;return n
end
local function removeLive(w,id)
    for i=#w.live,1,-1 do if w.live[i].auctionID==id then table.remove(w.live,i)end end
end
local function verifyOwned()
    T.advance(2.1);M:TradeTick();T.event('OWNED_AUCTIONS_UPDATED')
end
test('a payload-free cancellation receipt completes single and batch actions only after submission',function()
    fixture(2,function(w)
        M:PrepareCancel(M.owned[1]);T.event('AUCTION_CANCELED');check(M.pending);eq(#w.sent,0)
        click(A.suite.review.confirm.scripts.OnClick);T.event('AUCTION_CANCELED')
        check(not M.pending);eq(#M.owned,1);eq(#A.FeatureState().ledger,1);eq(ownedQueries(),0)
    end)
    fixture(2,function(w)
        start();T.event('AUCTION_CANCELED');eq(A.cancelUndercutBatch.confirmed,1)
        T.advance(1);click(A.suite.cancel.scripts.OnClick);T.event('AUCTION_CANCELED')
        check(not A.cancelUndercutBatch and not M.pending);eq(#w.sent,2);eq(#A.FeatureState().ledger,2)
    end)
end)
test('formatted cancellation notifications honor an explicit auction ID and ignore sale and expiry notices',function()
    fixture(2,function(w)removalNotices(function()
        M:PrepareCancel(M.owned[1])
        T.event('AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION',1,'Removed',1);check(M.pending)
        click(A.suite.review.confirm.scripts.OnClick);local p=M.pending
        for _,notice in ipairs({{1,999},{4,1},{5,1}})do
            T.event('AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION',notice[1],'Test',notice[2]);eq(M.pending,p)
        end
        T.event('AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION',1,'Removed',1)
        check(not M.pending);eq(#M.owned,1);eq(#A.FeatureState().ledger,1);eq(#w.sent,1)
    end)end)
end)
test('formatted removal notifications without an ID also release the next batch click',function()
    fixture(2,function(w)removalNotices(function()
        start();T.event('AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION',1,'Removed')
        check(not M.pending);eq(A.cancelUndercutBatch.confirmed,1);check(A.suite.cancel.enabled)
        T.advance(1);click(A.suite.cancel.scripts.OnClick)
        T.event('AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION',1,'Removed',0)
        check(not A.cancelUndercutBatch);eq(#w.sent,2)
    end)end)
end)
test('single cancellation without a receipt verifies disappearance and updates the page without recording inferred costs',function()
    fixture(2,function(w)
        local source,other=M.owned,M.owned[2]
        A.SelectItemRow(M.owned[1]);M:PrepareCancel(M.owned[1]);click(A.suite.review.confirm.scripts.OnClick)
        local p=M.pending
        -- An update still containing the target cannot confirm its removal.
        T.event('OWNED_AUCTIONS_UPDATED');eq(M.pending,p);eq(ownedQueries(),0)
        removeLive(w,1);verifyOwned()
        eq(ownedQueries(),1);eq(#w.sent,1);check(not M.pending and not M:Busy())
        eq(M.owned,source);eq(#M.owned,1);eq(M.owned[1],other);check(not A.suite.selected)
        eq(#A.suite.data,1);check(A.suite.updateMarket.enabled)
        eq(#A.FeatureState().ledger,0);check(p.removalVerified);eq(p.tradeProgress.spent,0)
        check(A.suite.status:GetText():find('Auction no longer listed',1,true))
        T.tick(20);eq(ownedQueries(),1);eq(#w.sent,1)
    end)
end)
test('a whole undercut batch recovers missing receipts without resetting its source or auto cancelling the next entry',function()
    fixture(3,function(w)
        start();local batch=A.cancelUndercutBatch;local original=M.owned
        for id=1,3 do
            removeLive(w,id);verifyOwned()
            eq(batch.confirmed,id);eq(batch.verifiedRemovals,id);eq(M.owned,original);eq(#M.owned,3-id)
            check(not M.pending);eq(#w.sent,id);eq(ownedQueries(),id);eq(#A.FeatureState().ledger,0)
            if id<3 then
                check(A.suite.cancel.enabled);eq(A.suite.cancel:GetText(),'Cancel next ('..(3-id)..')')
                T.tick(1);eq(#w.sent,id);click(A.suite.cancel.scripts.OnClick)
            end
        end
        check(not A.cancelUndercutBatch);eq(batch.tradeProgress.state,'Complete');eq(batch.tradeProgress.done,3)
        check(M.status:find('no longer listed',1,true))
    end)
end)
test('incomplete owned results and incomplete rows cannot confirm a cancellation',function()
    fixture(1,function(w)
        start();local p=M.pending;removeLive(w,1)
        T.advance(2.1);M:TradeTick();eq(ownedQueries(),1)
        w.full=false;T.event('OWNED_AUCTIONS_UPDATED');eq(M.pending,p)
        w.full=true;w.live={{}};T.event('OWNED_AUCTIONS_UPDATED');eq(M.pending,p)
        w.live={};T.event('OWNED_AUCTIONS_UPDATED');check(not M.pending);eq(#M.owned,0)
    end)
end)
test('an auction still present never receives a false confirmation and verification requests are bounded',function()
    fixture(1,function(w)
        start();local p=M.pending
        for _=1,140 do T.advance(.1);M:TradeTick();if ownedQueries()>0 then T.event('OWNED_AUCTIONS_UPDATED')end end
        eq(ownedQueries(),3);eq(#w.sent,1);eq(M.pending,p);eq(#M.owned,1);eq(#A.FeatureState().ledger,0)
        T.advance(2);M:TradeTick();check(not M.pending and not A.cancelUndercutBatch)
        check(M.status:find('Cancellation not confirmed',1,true));T.tick(20);eq(ownedQueries(),3);eq(#w.sent,1)
    end)
end)
test('verification handles stale first results followed by a fresh removal',function()
    fixture(1,function(w)
        start();verifyOwned();check(M.pending);eq(ownedQueries(),1)
        removeLive(w,1);T.advance(5);M:TradeTick();T.event('OWNED_AUCTIONS_UPDATED')
        check(not M.pending);eq(ownedQueries(),2);eq(#w.sent,1)
    end)
end)
test('sold or changed auctions stop verification without claiming a successful cancellation',function()
    for _,sold in ipairs({true,false})do fixture(2,function(w)
        start();if sold then w.live[1].status=1 else w.live[1].quantity=1 end
        verifyOwned();check(not M.pending and not A.cancelUndercutBatch)
        eq(#w.sent,1);eq(#A.FeatureState().ledger,0)
        if sold then check(M.owned[1].sold);eq(M.owned[1].check,'Sold');check(M.status:find('sold',1,true))
        else check(M.status:find('changed',1,true))end
    end)end
end)
test('a late generic receipt after verified removal cannot finish the next submitted cancellation',function()
    fixture(3,function(w)removalNotices(function(notify,chat)
        start();removeLive(w,1);verifyOwned();click(A.CancelNextUndercut);local nextRequest=M.pending
        T.event('AUCTION_CANCELED',0);T.event('AUCTION_CANCELED');notify();chat()
        T.event('AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION',1,'Removed')
        T.event('AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION',1,'Removed',1)
        eq(M.pending,nextRequest);eq(#M.owned,2);eq(A.cancelUndercutBatch.confirmed,1);eq(#A.FeatureState().ledger,0)
        -- An exact receipt for the actual next ID is still accepted.
        w.ack(2);check(not M.pending);eq(A.cancelUndercutBatch.confirmed,2);eq(#A.FeatureState().ledger,1)
        eq(#w.sent,2)
    end)end)
end)
test('normal receipts arriving while verification is outstanding finish once and late owned responses do not affect the next request',function()
    fixture(3,function(w)
        start();T.advance(2.1);M:TradeTick();eq(ownedQueries(),1);w.ack(1)
        check(not M.pending);eq(#A.FeatureState().ledger,1);click(A.CancelNextUndercut)
        local p=M.pending;T.event('OWNED_AUCTIONS_UPDATED');eq(M.pending,p);eq(A.cancelUndercutBatch.confirmed,1)
        w.ack(2);eq(#A.FeatureState().ledger,2);eq(#w.sent,2)
    end)
end)
test('owned-query errors and server throttling cannot lock cancellation forever or resend it',function()
    fixture(1,function(w)
        local query=AH.QueryOwnedAuctions;local reads=0
        AH.QueryOwnedAuctions=function()reads=reads+1;error('Test owned-query failure')end
        local ok,why=pcall(function()
            start();for _=1,160 do T.advance(.1);M:TradeTick()end
            check(not M.pending and not A.cancelUndercutBatch);eq(reads,3);eq(#w.sent,1)
        end)
        AH.QueryOwnedAuctions=query;check(ok,why)
    end)
    fixture(1,function(w)
        start();T.scan.ready(false);T.advance(3);M:TradeTick();eq(ownedQueries(),0)
        T.scan.ready(true);M:TradeTick();eq(ownedQueries(),1)
    end)
end)
test('closing the AH or entering combat prevents background verification queries',function()
    for _,event in ipairs({'AUCTION_HOUSE_CLOSED','PLAYER_REGEN_DISABLED'})do fixture(2,function(w)
        start();T.event(event);local original=InCombatLockdown
        if event=='PLAYER_REGEN_DISABLED' then InCombatLockdown=function()return true end end
        T.advance(3);local ok,why=pcall(M.TradeTick,M);InCombatLockdown=original
        check(ok,why);eq(ownedQueries(),0)
        w.ack(1);check(not M.pending and not A.cancelUndercutBatch);eq(#w.sent,1)
    end)end
end)
test('synchronous owned-query results resolve the correct pending request without overwriting completion',function()
    fixture(1,function(w)
        local query=AH.QueryOwnedAuctions
        AH.QueryOwnedAuctions=function(...)query(...);removeLive(w,1);T.event('OWNED_AUCTIONS_UPDATED')end
        local ok,why=pcall(function()
            start();T.advance(2.1);M:TradeTick()
            check(not M.pending);eq(#M.owned,0);eq(ownedQueries(),1);eq(#w.sent,1)
            check(M.status:find('no longer listed',1,true))
        end)
        AH.QueryOwnedAuctions=query;check(ok,why)
    end)
end)
test('cancellation recovery completes before optional owned-stock observers can fail',function()
    fixture(1,function(w)
        start();removeLive(w,1);T.advance(2.1);M:TradeTick()
        local capture=A.Profession.CaptureAuctions
        A.Profession.CaptureAuctions=function()error('Test optional stock observer failure')end
        local ok,why=pcall(T.event,'OWNED_AUCTIONS_UPDATED')
        A.Profession.CaptureAuctions=capture
        check(not ok and tostring(why):find('optional stock observer',1,true))
        check(not M.pending and not A.cancelUndercutBatch);eq(#M.owned,0);eq(#w.sent,1)
    end)
end)

test('optional crafting-stock failures cannot strand a cancellation receipt or its next batch action',function()
    for _,fallback in ipairs({false,true})do fixture(2,function(w)
        start();local stock=A.ForgetAuctionStock
        A.ForgetAuctionStock=function()error('Test stock badge failure')end
        local ok,why=pcall(function()
            if fallback then removeLive(w,1);verifyOwned()else w.ack(1)end
        end)
        A.ForgetAuctionStock=stock
        check(ok,why);check(not M.pending);eq(A.cancelUndercutBatch.confirmed,1)
        eq(#M.owned,1);check(A.suite.cancel.enabled)
        eq(A.cancelUndercutBatch.tradeProgress.state,'Ready for next click')
        check(M.auctionStockError:find('Test stock badge failure',1,true))
        eq(#A.FeatureState().ledger,fallback and 0 or 1);eq(#w.sent,1)
    end)end
end)
test('missing optional crafting-stock integration cannot prevent single cancellation acknowledgement',function()
    fixture(1,function(w)
        M:PrepareCancel(M.owned[1]);click(A.suite.review.confirm.scripts.OnClick)
        local stock=A.ForgetAuctionStock;A.ForgetAuctionStock=nil
        local ok,why=pcall(w.ack,1);A.ForgetAuctionStock=stock
        check(ok,why);check(not M.pending);eq(#M.owned,0);eq(#A.FeatureState().ledger,1)
    end)
end)

local function withSounds(fn)
    local old=PlaySound;local sounds={}
    PlaySound=function(id,channel)sounds[#sounds+1]={id=id,channel=channel}end
    local ok,why=xpcall(function()fn(sounds)end,debug.traceback)
    PlaySound=old;check(ok,why)
end

test('single cancellation plays one coin sound and redraws the selected auction away immediately',function()
    withSounds(function(sounds)fixture(3,function(w)
        local row=M.owned[2];local other=M.owned[1]
        A.suite.selected=row;A.RefreshSuite()
        local revision=A.uiRevision
        M:PrepareCancel(row);click(A.suite.review.confirm.scripts.OnClick)
        eq(#sounds,0);w.ack(2)
        eq(#sounds,1);eq(sounds[1].id,891);eq(#M.owned,2);eq(#A.suite.data,2)
        check(A.uiRevision>revision);check(not A.suite.selected)
        eq(M.owned[1],other);eq(other.check,'Undercut');check(other.undercut)
        for _,r in ipairs(A.suite.data)do check(r.auctionID~=2)end
        T.event('AUCTION_CANCELED',2);T.event('AUCTION_CANCELED',0)
        eq(#sounds,1);eq(ownedQueries(),0)
    end)end)
end)

test('each batch cancellation sounds once and removes only its confirmed row',function()
    withSounds(function(sounds)fixture(3,function(w)
        start();eq(#sounds,0)
        for id=1,3 do
            w.ack(id);eq(#sounds,id);eq(#A.suite.data,3-id);eq(#w.sent,id)
            T.event('AUCTION_CANCELED',id);eq(#sounds,id)
            if id<3 then T.advance(1);click(A.CancelNextUndercut);eq(#sounds,id)end
        end
        check(not A.cancelUndercutBatch and not M.pending);eq(ownedQueries(),0)
    end)end)
end)

test('verified removal sounds once even when the server omits its cancellation receipt',function()
    withSounds(function(sounds)fixture(2,function(w)
        start();removeLive(w,1);verifyOwned()
        eq(#sounds,1);eq(#A.suite.data,1);eq(A.suite.data[1].auctionID,2)
        T.event('OWNED_AUCTIONS_UPDATED');T.event('AUCTION_CANCELED',1);eq(#sounds,1)
        check(A.suite.cancel.enabled)
    end)end)
end)

test('pending rejected and sold auctions do not play a successful cancellation sound',function()
    withSounds(function(sounds)
        fixture(1,function(w)
            M:PrepareCancel(M.owned[1]);T.event('AUCTION_CANCELED',0);eq(#sounds,0)
            click(A.suite.review.confirm.scripts.OnClick);eq(#sounds,0)
            T.event('AUCTION_HOUSE_SHOW_ERROR',1);eq(#sounds,0);eq(#M.owned,1)
        end)
        fixture(1,function(w)
            start();w.live[1].status=1;verifyOwned();eq(#sounds,0)
            check(not M.pending and M.owned[1].sold)
        end)
    end)
end)

test('audio errors cannot stop list removal or the next batch cancellation',function()
    fixture(2,function(w)
        start();local old=PlaySound;PlaySound=function()error('Audio unavailable')end
        local ok,why=pcall(w.ack,1);PlaySound=old
        check(ok,why);eq(#A.suite.data,1);check(not M.pending)
        check(A.suite.cancel.enabled);eq(A.cancelUndercutBatch.confirmed,1)
    end)
end)

test('stale owned results cannot reinsert a confirmed cancelled auction',function()
    fixture(2,function(w)
        M:PrepareCancel(M.owned[1]);click(A.suite.review.confirm.scripts.OnClick)
        -- Receipt precedes the native cache removing the cancelled listing.
        T.event('AUCTION_CANCELED',1);eq(#M.owned,1);eq(#w.live,2)
        M:LoadOwned(false,true);T.tick(1);T.event('OWNED_AUCTIONS_UPDATED')
        eq(#M.owned,1);eq(M.owned[1].auctionID,2);eq(#A.suite.data,1)
        local original=M.scope;M.scope='different character';check(not M:IsCancelledAuction(1));M.scope=original
        local db=A.db;A.db={};check(not M:IsCancelledAuction(1));A.db=db
        check(M:IsCancelledAuction(1));check(not M:IsCancelledAuction(2))
    end)
end)

test('cancelled-list suppression still works if the optional stock observer fails',function()
    fixture(2,function(w)
        M:PrepareCancel(M.owned[1]);click(A.suite.review.confirm.scripts.OnClick)
        local old=A.ForgetAuctionStock;A.ForgetAuctionStock=function()error('Stock unavailable')end
        local ok,why=pcall(T.event,'AUCTION_CANCELED',1);A.ForgetAuctionStock=old;check(ok,why)
        check(M:IsCancelledAuction(1));M:LoadOwned(false,true);T.tick(1);T.event('OWNED_AUCTIONS_UPDATED')
        eq(#A.suite.data,1);eq(A.suite.data[1].auctionID,2)
    end)
end)


test('native owned removal completes a single cancellation immediately without a verification query',function()
    withSounds(function(sounds)fixture(2,function(w)
        A.SelectItemRow(M.owned[1]);M:PrepareCancel(M.owned[1])
        click(A.suite.review.confirm.scripts.OnClick);local p=M.pending;local at=GetTime()
        removeLive(w,1);T.event('OWNED_AUCTIONS_UPDATED')
        check(not M.pending,'Native removal was ignored until the delayed verification query')
        eq(GetTime(),at);eq(ownedQueries(),0);eq(#w.sent,1)
        eq(#M.owned,1);eq(#A.suite.data,1);check(not A.suite.selected)
        eq(#sounds,1);check(p.removalVerified);eq(#A.FeatureState().ledger,0)
        T.event('OWNED_AUCTIONS_UPDATED');w.ack(1);T.tick(3)
        eq(#sounds,1);eq(ownedQueries(),0);eq(#w.sent,1)
    end)end)
end)

test('native owned updates release every batch step without waiting or accepting a late previous receipt',function()
    fixture(3,function(w)
        start();local batch=A.cancelUndercutBatch
        for id=1,3 do
            local p=M.pending
            T.event('OWNED_AUCTIONS_UPDATED');eq(M.pending,p)
            if id>1 then T.event('AUCTION_CANCELED',0);eq(M.pending,p)end
            removeLive(w,id);T.event('OWNED_AUCTIONS_UPDATED')
            check(not M.pending,'Batch removal waited for the fallback query')
            eq(batch.confirmed,id);eq(batch.verifiedRemovals,id)
            eq(#M.owned,3-id);eq(#w.sent,id);eq(ownedQueries(),0)
            if id<3 then
                check(A.suite.cancel.enabled)
                T.advance(.1);click(A.CancelNextUndercut)
            end
        end
        check(not A.cancelUndercutBatch);eq(#A.FeatureState().ledger,0)
    end)
end)

test('synchronous owned removal during CancelAuction cannot be overwritten with waiting status',function()
    fixture(1,function(w)
        local cancel=AH.CancelAuction
        AH.CancelAuction=function(id)
            cancel(id);removeLive(w,id);T.event('OWNED_AUCTIONS_UPDATED')
        end
        start()
        check(not M.pending and not A.cancelUndercutBatch)
        eq(M.lastTradeCall.state,'Removal verified');eq(#M.owned,0)
        eq(ownedQueries(),0);eq(#w.sent,1)
        check(not M.status:find('Waiting for server',1,true))
    end)
end)

test('native incomplete or unrelated owned updates never remove the submitted auction',function()
    fixture(2,function(w)
        start();local p=M.pending;local target=w.live[1]
        removeLive(w,2);T.event('OWNED_AUCTIONS_UPDATED');eq(M.pending,p)
        removeLive(w,1);w.full=false
        T.event('OWNED_AUCTIONS_UPDATED');eq(M.pending,p)
        w.full=true;w.live={{}}
        T.event('OWNED_AUCTIONS_UPDATED');eq(M.pending,p)
        w.live={target};T.event('OWNED_AUCTIONS_UPDATED');eq(M.pending,p)
        eq(#M.owned,2);eq(#w.sent,1);eq(ownedQueries(),0)
        w.live={};T.event('OWNED_AUCTIONS_UPDATED');check(not M.pending)
        eq(#M.owned,1);eq(M.owned[1].auctionID,2);eq(ownedQueries(),0)
    end)
end)


test('batch cancellation keeps conservative pacing only when the client has no readiness API',function()
    fixture(2,function(w)
        local ready=AH.IsThrottledMessageSystemReady
        AH.IsThrottledMessageSystemReady=nil
        local ok,why=pcall(function()
            start();w.ack(1);click(A.CancelNextUndercut);eq(#w.sent,1)
            T.advance(.9);click(A.CancelNextUndercut);eq(#w.sent,2);w.ack(2)
            check(not M.pending and not A.cancelUndercutBatch)
        end)
        AH.IsThrottledMessageSystemReady=ready;check(ok,why)
    end)
end)

local function tied(row)
    row.check,row.undercut,row.competitor='Tied lowest',false,row.price
    row.itemsAhead=10
end
local function startTied()chooseCancelType('Tied only');click(A.suite.cancel.scripts.OnClick)end

test('Cancel all tied starts directly and advances only its tied listings after receipts',function()
    fixture(4,function(w)
        tied(M.owned[1]);tied(M.owned[3]);tied(M.owned[4]);A.RefreshSuite()
        local f=A.suite;f.cancel:Show();local old=AH.CancelAuction
        AH.CancelAuction=function(id)
            check(f.cancel:IsShown() and f.cancel.enabled,'Clicked tied button changed before submission')
            check(not f.review:IsShown() and not f.reviewShade:IsShown());return old(id)
        end
        startTied();local q=A.cancelUndercutBatch;eq(q.mode,'tied');eq(#q.entries,3);eq(q.cost,150);eq(w.sent[1],1)
        for i,id in ipairs({1,3,4})do
            if i>1 then startTied();eq(w.sent[i],id)end
            eq(#w.sent,i);w.ack(id,0);eq(q.confirmed,i);T.tick(1);eq(#w.sent,i)
            if i<3 then check(f.cancel.enabled);check(not f.cancelType.enabled);eq(f.cancel:GetText(),'Cancel next ('..(3-i)..')')end
        end
        check(not A.cancelUndercutBatch and not M.pending);eq(#M.owned,1);eq(M.owned[1].auctionID,2)
        eq(#A.FeatureState().ledger,3);check(M.status:find('Cancelled all 3 checked tied',1,true))
        check(f.cancelType.enabled);eq(f.cancel:GetText(),'Cancel');eq(f.cancelType:GetText(),'Tied only')
        eq(#T.calls(),3)
    end)
end)

test('tied cancellation excludes undercuts own-only lowest protected sold stale and unresolved listings',function()
    fixture(12,function(w)
        for _,row in ipairs(M.owned)do tied(row)end
        M.owned[2].check,M.owned[2].undercut,M.owned[2].competitor='Undercut',true,900
        M.owned[3].check,M.owned[3].competitor='Lowest',1100
        M.owned[4].check,M.owned[4].competitor='No rivals',nil
        M.owned[5].sold=true;w.live[5].status=1
        A.SetProtected(M.owned[6].key,true);M.owned[7].checked=time()-121;M.owned[8].checked=nil
        w.live[9].blocked=true;M.owned[10].check,M.owned[10].price='Price unclear',nil
        M.owned[11].undercut=true;M.owned[12].checked=time()+1
        M.owned[#M.owned+1]=M.owned[1]
        startTied();eq(#A.cancelUndercutBatch.entries,1);eq(w.sent[1],1);eq(#w.sent,1)
        w.ack(1);eq(#w.sent,1);check(not A.cancelUndercutBatch)
    end)
end)

test('switching cancellation categories never submits or advances the other batch',function()
    for _,mode in ipairs({'tied','undercut'})do
        fixture(3,function(w)
            if mode=='tied' then tied(M.owned[1]);tied(M.owned[2]) else tied(M.owned[3]) end
            local begin=mode=='tied' and startTied or start
            local other=mode=='tied' and A.CancelNextUndercut or A.CancelNextTied
            begin();local pending=M.pending;click(other);eq(M.pending,pending);eq(#w.sent,1)
            w.ack(1);local q=A.cancelUndercutBatch;eq(q.index,2)
            click(other);eq(A.cancelUndercutBatch,q);eq(q.index,2);eq(#w.sent,1)
            T.tick(1);begin();eq(w.sent[2],2);eq(#w.sent,2);w.ack(2)
        end)
    end
end)

test('tied batch revalidates equality freshness variants quantities fees and protection before each next click',function()
    for _,change in ipairs({function(w,r)r.check,r.undercut,r.competitor='Undercut',true,900 end,
        function(w,r)r.check,r.competitor='Lowest',1100 end,function(w,r)r.checked=time()-121 end,
        function(w,r)w.live[1].itemKey=T.key(999)end,function(w,r)w.live[1].quantity=1 end,
        function(w,r)w.fees[2]=51 end,function(w,r)A.SetProtected(r.key,true)end})do
        fixture(2,function(w)
            tied(M.owned[1]);tied(M.owned[2]);startTied();w.ack(1)
            change(w,M.owned[1]);T.tick(1);startTied()
            eq(#w.sent,1);check(not M.pending and not A.cancelUndercutBatch);eq(#A.FeatureState().ledger,1)
        end)
    end
end)

test('tied cancellation keeps the same button ready when server throttling blocks first or later clicks',function()
    fixture(2,function(w)
        tied(M.owned[1]);tied(M.owned[2]);T.scan.ready(false);startTied()
        eq(#w.sent,0);check(M.pending);eq(A.cancelUndercutBatch.mode,'tied')
        check(A.suite.cancel.enabled);check(not A.suite.cancelType.enabled)
        check(M.status:find('Cancel again',1,true));check(not A.suite.review:IsShown())
        T.scan.ready(true);T.tick(1);eq(#w.sent,0);startTied();eq(#w.sent,1);w.ack(1)
        T.scan.ready(false);startTied();eq(#w.sent,1);check(not M.pending);check(A.suite.cancel.enabled)
        T.scan.ready(true);T.tick(1);eq(#w.sent,1);startTied();eq(#w.sent,2);w.ack(2)
    end)
end)

test('tied batch checks total cancellation fees and rechecks them before sending',function()
    fixture(2,function(w)
        tied(M.owned[1]);tied(M.owned[2]);w.money=99;startTied();eq(#w.sent,0);check(not M.pending)
        w.money=100;click(A.PrepareCancelTied);check(M.pending);eq(A.cancelUndercutBatch.cost,100)
        w.fees[2]=51;startTied();eq(#w.sent,0);check(not M.pending and not A.cancelUndercutBatch)
    end)
end)

test('failed tied cancellation releases controls without inventing receipts or advancing',function()
    fixture(2,function(w)
        tied(M.owned[1]);tied(M.owned[2]);startTied()
        T.event('UI_ERROR_MESSAGE',1,ERR_AUCTION_DATABASE_ERROR)
        check(not M.pending and not A.cancelUndercutBatch);eq(#A.FeatureState().ledger,0)
        eq(#M.owned,2);check(A.suite.cancel.enabled);check(A.suite.cancelType.enabled)
        T.tick(1);eq(#w.sent,1)
    end)
end)

test('tied batches stop explicitly and still account for an already sent receipt exactly once',function()
    fixture(2,function(w)
        tied(M.owned[1]);tied(M.owned[2]);startTied();A.suite.stop.scripts.OnClick()
        check(not A.cancelUndercutBatch);check(M.pending);w.ack(1,0);T.event('AUCTION_CANCELED',0)
        eq(#A.FeatureState().ledger,1);check(not M.pending);T.tick(1);eq(#w.sent,1)
        eq(#M.owned,1);check(A.suite.cancel.enabled)
    end)
end)

test('commodity ties from the real competitor check can be cancelled without dividing unit prices again',function()
    fixture(1,function(w)
        T.setupItem(10940,1,7,1)
        local row=M.owned[1];row.key=T.key(10940);row.quantity=6;row.total=1200
        w.live[1].itemKey,w.live[1].quantity,w.live[1].buyoutAmount=row.key,6,1200
        T.scan.listings(10940,{{auctionID=99,unitPrice=1200,quantity=14},
            {auctionID=1,unitPrice=1200,quantity=6,numOwnerItems=6,containsOwnerItem=true}},true,true)
        M:CheckUndercuts();T.tick();T.event('COMMODITY_SEARCH_RESULTS_UPDATED',10940)
        check(not M:Busy());eq(row.check,'Tied lowest');eq(row.price,1200);eq(row.competitor,1200)
        startTied();eq(w.sent[1],1);eq(M.pending.row.total,1200);w.ack(1)
        eq(#M.owned,0);eq(#A.FeatureState().ledger,1)
    end)
end)

test('empty tied cancellation gives an inline hint without queries or a confirmation window',function()
    fixture(2,function(w)
        startTied();eq(#w.sent,0);check(not M.pending and not A.cancelUndercutBatch)
        check(M.status:find('Only Tied lowest',1,true));check(not A.suite.review:IsShown());eq(#T.calls(),0)
    end)
end)


test('tied batches include unknown positions but skip confirmed front positions',function()
    fixture(6,function(w)
        for _,row in ipairs(M.owned)do tied(row)end
        M.owned[1].itemsAhead=0;M.owned[2].itemsAhead=nil;M.owned[3].itemsAhead=-1
        M.owned[4].itemsAhead=0/0;M.owned[5].itemsAhead=1.5
        startTied();local q=A.cancelUndercutBatch;eq(#q.entries,5)
        for i,id in ipairs({2,3,4,5,6})do
            if i>1 then startTied()end
            eq(#w.sent,i);eq(w.sent[i],id);w.ack(id);eq(q.confirmed,i)
        end
        check(not A.cancelUndercutBatch);eq(#M.owned,1);eq(M.owned[1].auctionID,1)
    end)
end)
test('position changes after batch preparation or between clicks stop tied cancellations',function()
    for _,value in ipairs({0,false,30})do
        for _,prepared in ipairs({true,false})do fixture(2,function(w)
            for _,row in ipairs(M.owned)do tied(row)end
            if prepared then click(A.PrepareCancelTied)else startTied();w.ack(1)end
            M.owned[1].itemsAhead=value or nil;startTied()
            eq(#w.sent,prepared and 0 or 1);check(not M.pending and not A.cancelUndercutBatch)
        end)end
    end
end)
test('mixed commodity price buckets allow cancellation using the estimated rival units',function()
    fixture(1,function(w)
        T.setupItem(10940,1,7,1)
        local row=M.owned[1];row.key=T.key(10940);row.quantity=6;row.total=1200
        w.live[1].itemKey,w.live[1].quantity,w.live[1].buyoutAmount=row.key,6,1200
        T.scan.listings(10940,{{auctionID=1,unitPrice=1200,quantity=20,numOwnerItems=6,containsOwnerItem=true}},true,true)
        M:CheckUndercuts();T.tick();T.event('COMMODITY_SEARCH_RESULTS_UPDATED',10940)
        eq(row.check,'Tied lowest');eq(row.itemsAhead,14);eq(M:ItemsAhead(row),14)
        startTied();eq(#w.sent,1);eq(w.sent[1],1);check(M.pending)
        w.ack(1);check(not M.pending and not A.cancelUndercutBatch);eq(#M.owned,0)
    end)
end)


local function startBoth()chooseCancelType('Undercut + tied');click(A.suite.cancel.scripts.OnClick)end
test('cancellation dropdown defaults to both and choosing a type only changes the next action',function()
    fixture(3,function(w)
        local f=A.suite
        tied(M.owned[1]);tied(M.owned[3]);M.owned[3].itemsAhead=0
        eq(f.cancelType:GetText(),'Undercut + tied');eq(f.cancel:GetText(),'Cancel')
        click(f.cancel.scripts.OnClick);eq(#w.sent,1);eq(w.sent[1],1)
        local batch=A.cancelUndercutBatch
        eq(batch.mode,'both');eq(#batch.entries,2);eq(batch.entries[2].auctionID,2)
        w.ack(1);click(f.cancel.scripts.OnClick);eq(w.sent[2],2);w.ack(2)
        chooseCancelType('Tied only');eq(#w.sent,2);check(not M.pending)
        A.OpenSuite('Home');A.OpenSuite('My Auctions');eq(f.cancelType:GetText(),'Tied only')
        eq(A.ViewChoice('cancelMode','both'),'tied')
        click(f.cancel.scripts.OnClick);eq(#w.sent,2);eq(#M.owned,1)
    end)
end)

test('combined cancellation includes both categories once and skips ineligible listings',function()
    fixture(11,function(w)
        tied(M.owned[1]);tied(M.owned[3]);tied(M.owned[4]);tied(M.owned[11])
        M.owned[3].itemsAhead=0;M.owned[4].itemsAhead=nil;M.owned[5].checked=time()-121
        A.SetProtected(M.owned[6].key,true);M.owned[7].sold=true;w.live[7].status=1
        M.owned[8].check,M.owned[8].undercut,M.owned[8].competitor='Lowest',false,1100
        M.owned[9].check,M.owned[9].undercut,M.owned[9].competitor='No rivals',false,nil
        M.owned[10].checked=nil;M.owned[#M.owned+1]=M.owned[2];A.RefreshSuite()
        local f=A.suite;f.cancel:Show();local old=AH.CancelAuction
        AH.CancelAuction=function(id)
            check(f.cancel:IsShown() and f.cancel.enabled,'Combined button changed before native submission')
            check(not f.review:IsShown() and not f.reviewShade:IsShown());return old(id)
        end
        startBoth();local q=A.cancelUndercutBatch;eq(q.mode,'both');eq(#q.entries,4);eq(q.cost,200)
        for i,id in ipairs({1,2,4,11})do
            if i>1 then startBoth()end
            eq(#w.sent,i);eq(w.sent[i],id);w.ack(id,0);T.event('AUCTION_CANCELED',0);T.tick(1)
            eq(q.confirmed,i);eq(#w.sent,i)
            if i<4 then
                check(f.cancel.enabled);check(not f.cancelType.enabled)
                eq(f.cancel:GetText(),'Cancel next ('..(4-i)..')')
            end
        end
        check(not M.pending and not A.cancelUndercutBatch);eq(#A.FeatureState().ledger,4)
        eq(#T.calls(),4);check(M.status:find('Cancelled all 4 checked tied or undercut auctions',1,true))
        eq(f.cancel:GetText(),'Cancel');check(f.cancelType.enabled and f.cancel.enabled)
    end)
end)
test('combined batches recheck tied positions before preparation approval and each next click',function()
    for _,value in ipairs({0,false,30})do
        for _,prepared in ipairs({true,false})do fixture(2,function(w)
            tied(M.owned[2])
            if prepared then click(A.PrepareCancelTiedUndercuts)else startBoth();w.ack(1)end
            M.owned[prepared and 2 or 1].itemsAhead=value or nil;startBoth()
            eq(#w.sent,prepared and 0 or 1);check(not M.pending and not A.cancelUndercutBatch)
        end)end
    end
end)
test('an active cancellation batch locks the dropdown and rejects other cancellation modes',function()
    local starts={undercut=start,tied=startTied,both=startBoth}
    local otherActions={undercut=A.CancelNextUndercut,tied=A.CancelNextTied,both=A.CancelNextTiedUndercut}
    for mode,begin in pairs(starts)do fixture(2,function(w)
        if mode=='tied' then tied(M.owned[1]);tied(M.owned[2])elseif mode=='both' then tied(M.owned[2])end
        begin();local p=M.pending;local q=A.cancelUndercutBatch
        check(not A.suite.cancelType.enabled);A.suite.cancelType.scripts.OnClick();check(not A.actionMenu)
        for other,action in pairs(otherActions)do if other~=mode then click(action);eq(M.pending,p);eq(#w.sent,1)end end
        w.ack(1);eq(q.index,2)
        check(not A.suite.cancelType.enabled);A.suite.cancelType.scripts.OnClick();check(not A.actionMenu)
        for other,action in pairs(otherActions)do if other~=mode then click(action);eq(q.index,2);eq(#w.sent,1)end end
        begin();eq(#w.sent,2);w.ack(2);check(not M.pending and not A.cancelUndercutBatch)
    end)end
end)
test('combined cancellation waits through throttle and recovers from rejection without skipping an auction',function()
    fixture(2,function(w)
        tied(M.owned[2]);T.scan.ready(false);startBoth();eq(#w.sent,0)
        check(A.suite.cancel.enabled);check(not A.suite.cancelType.enabled)
        check(M.status:find('Cancel again',1,true));check(not A.suite.review:IsShown())
        T.scan.ready(true);T.tick(1);eq(#w.sent,0);startBoth();eq(#w.sent,1);w.ack(1)
        T.scan.ready(false);startBoth();eq(#w.sent,1);check(not M.pending)
        T.scan.ready(true);startBoth();eq(#w.sent,2)
        T.event('UI_ERROR_MESSAGE',1,ERR_AUCTION_DATABASE_ERROR)
        check(not M.pending and not A.cancelUndercutBatch);eq(#A.FeatureState().ledger,1);eq(#M.owned,1)
        check(A.suite.cancel.enabled and A.suite.cancelType.enabled)
        T.tick(1);eq(#w.sent,2)
    end)
end)
test('combined batches work with only one eligible category and respect total cancellation fees',function()
    for _,mode in ipairs({'undercut','tied'})do fixture(1,function(w)
        if mode=='tied' then tied(M.owned[1])end
        w.money=49;startBoth();eq(#w.sent,0);check(not M.pending)
        w.money=50;startBoth();eq(#w.sent,1);eq(A.cancelUndercutBatch.mode,'both');w.ack(1)
        check(not M.pending and not A.cancelUndercutBatch);eq(#M.owned,0)
    end)end
end)
test('empty combined batch stays inline without queries while stop preserves a sent receipt',function()
    fixture(2,function(w)
        tied(M.owned[1]);tied(M.owned[2]);M.owned[1].itemsAhead=0;M.owned[2].itemsAhead=0
        startBoth();eq(#w.sent,0);eq(#T.calls(),0);check(not M.pending and not A.cancelUndercutBatch)
        check(M.status:find('No eligible tied or undercut',1,true));check(not A.suite.review:IsShown())
    end)
    fixture(2,function(w)
        tied(M.owned[2]);startBoth();A.suite.stop.scripts.OnClick()
        check(not A.cancelUndercutBatch);check(M.pending);w.ack(1);T.event('AUCTION_CANCELED',1)
        eq(#A.FeatureState().ledger,1);T.tick(1);eq(#w.sent,1);check(not M.pending)
    end)
end)


-- Forever can expose sold portions and the remaining listing under one ID.
local function soldCopies(w,first,id)
    id=id or 1
    local active
    for _,r in ipairs(w.live)do if r.auctionID==id and r.status~=1 then active=r;break end end
    local sold={auctionID=id,itemKey=active.itemKey,quantity=1,buyoutAmount=3000,status=1}
    local row={auctionID=id,key=active.itemKey,quantity=1,total=3000,sold=true,check='Sold',name='Sold portion'}
    table.insert(w.live,first and 1 or #w.live+1,sold);M.owned[#M.owned+1]=row
    AH.CanCancelAuction=function(target)
        for _,r in ipairs(w.live)do if r.auctionID==target and r.status~=1 then return not r.blocked end end
        return false
    end
    return sold,row
end
local function removeActive(w,id)
    for i=#w.live,1,-1 do if w.live[i].auctionID==id and w.live[i].status~=1 then table.remove(w.live,i)end end
end
test('sold portions cannot block cancellation batches sharing an auction ID in either native order',function()
    for _,begin in ipairs({start,startTied,startBoth})do for _,first in ipairs({true,false})do fixture(1,function(w)
        if begin~=start then tied(M.owned[1])end
        local sold,row=soldCopies(w,first);begin()
        eq(#w.sent,1,'Active remainder should be cancellable alongside sold portions')
        removeActive(w,1);T.event('AUCTION_CANCELED',1)
        check(not M.pending and not A.cancelUndercutBatch);eq(#M.owned,1);eq(M.owned[1],row)
        check(row.sold and not row.cancelled);eq(w.live[1],sold)
    end)end end
end)


test('active and sold selections stay separate through redraws navigation and list refresh',function()
    fixture(1,function(w)
        chooseCancelType('Selected auction')
        local active=M.owned[1];local _,sold=soldCopies(w,true)
        -- Even identical quantity and price must not turn a sold selection into an active order.
        sold.quantity,sold.total=active.quantity,active.total
        A.SelectItemRow(active);A.RefreshSuite();eq(A.suite.selected,active);check(A.suite.cancel.enabled)
        eq(T.plain(A.suite.itemPane.summary:GetText()):match('^Sold'),nil)
        check(not A.SameRow(active,sold));check(not A.SameRow(sold,active))
        A.SelectItemRow(sold);A.RefreshSuite();eq(A.suite.selected,sold);check(not A.suite.cancel.enabled)
        click(function()A.CancelAuctionNow(sold)end);eq(#w.sent,0);check(not M.pending)
        local f=A.suite;f.restoreSelection=active;A.RestoreListSelection(f,{sold,active},false);eq(f.selected,active)
        f.restoreSelection=sold;A.RestoreListSelection(f,{active,sold},false);eq(f.selected,sold)
        A.SelectItemRow(active);click(function()A.CancelAuctionNow(active)end);eq(#w.sent,1)
        removeActive(w,1);T.event('AUCTION_CANCELED',1);eq(#M.owned,1);eq(M.owned[1],sold)
    end)
end)
test('pending cancellation ignores preexisting sold fragments and completes when only the active part disappears',function()
    for _,first in ipairs({true,false})do fixture(2,function(w)
        local _,sold=soldCopies(w,first)
        start();local q=A.cancelUndercutBatch;local p=M.pending;eq(#w.sent,1)
        T.event('OWNED_AUCTIONS_UPDATED');eq(M.pending,p);check(not p.removalVerified)
        removeActive(w,1);T.event('OWNED_AUCTIONS_UPDATED')
        check(not M.pending);check(p.removalVerified);eq(q.confirmed,1);eq(#A.FeatureState().ledger,0)
        eq(#M.owned,2);check(sold.sold and not sold.cancelled);check(A.suite.cancel.enabled)
        start();eq(w.sent[2],2);w.ack(2);check(not M.pending and not A.cancelUndercutBatch)
        eq(#M.owned,1);eq(M.owned[1],sold)
    end)end
end)
test('a new sale after submission is not confused with an old sold portion',function()
    fixture(1,function(w)
        local active=M.owned[1];local native,sold=soldCopies(w,false)
        start();local p=M.pending
        removeActive(w,1)
        -- An identical additional sale must be detected by multiplicity, not only its fields.
        w.live[#w.live+1]={auctionID=1,itemKey=native.itemKey,quantity=1,buyoutAmount=3000,status=1}
        T.event('OWNED_AUCTIONS_UPDATED')
        check(not M.pending and not A.cancelUndercutBatch);check(not p.removalVerified)
        check(M.status:find('sold while cancellation',1,true));eq(#A.FeatureState().ledger,0)
        check(active.sold);check(sold.sold and not sold.cancelled);eq(#w.sent,1)
    end)
end)
test('a changed active quantity still blocks cancellation even beside older sold portions',function()
    fixture(1,function(w)
        local active=M.owned[1];soldCopies(w,false);start();local p=M.pending
        for _,r in ipairs(w.live)do if r.status~=1 then r.quantity=1 end end
        T.event('OWNED_AUCTIONS_UPDATED');check(not M.pending and not A.cancelUndercutBatch)
        check(not active.sold);check(not p.removalVerified);check(M.status:find('changed while cancellation',1,true))
        eq(#A.FeatureState().ledger,0)
    end)
end)
test('confirmed cancellation preserves sold rows in refreshed owned data including repeated identical portions',function()
    fixture(1,function(w)
        soldCopies(w,true);soldCopies(w,false)
        start();removeActive(w,1);T.event('AUCTION_CANCELED',1)
        M:LoadOwned(false,true);T.tick();T.event('OWNED_AUCTIONS_UPDATED')
        eq(#M.owned,2);check(M.owned[1].sold and M.owned[2].sold)
        eq(M.owned[1].soldOccurrence,1);eq(M.owned[2].soldOccurrence,2)
        check(not A.SameRow(M.owned[1],M.owned[2]));A.SelectItemRow(M.owned[1]);A.RefreshSuite();eq(A.suite.selected,M.owned[1])
        chooseCancelType('Selected auction')
        A.SelectItemRow(M.owned[2]);A.RefreshSuite();eq(A.suite.selected,M.owned[2]);check(not A.suite.cancel.enabled)
        check(M:IsCancelledAuction(1));eq(#A.FeatureState().ledger,1)
    end)
end)
test('native active-auction lookup remains ID-specific with the same item in several listings',function()
    fixture(2,function(w)
        w.live[2].itemKey=M.owned[1].key;M.owned[2].key=M.owned[1].key
        soldCopies(w,true);eq(M:OwnedAuction(1).status,0);eq(M:OwnedAuction(2).auctionID,2)
        check(not M:SameOwnedAuction(M.owned[1],M:OwnedAuction(2)))
        removeActive(w,1);click(function()A.CancelAuctionNow(M.owned[1])end)
        eq(#w.sent,0);check(not M.pending);eq(M:OwnedAuction(1).status,1)
    end)
end)
test('conflicting active identities do not become a cancellation or a false removal confirmation',function()
    fixture(1,function(w)
        start();local p=M.pending;local first=w.live[1]
        w.live[2]={auctionID=1,itemKey=first.itemKey,quantity=1,buyoutAmount=first.buyoutAmount,status=0}
        T.event('OWNED_AUCTIONS_UPDATED');eq(M.pending,p);check(not p.removalVerified)
        eq(M:OwnedAuction(1),nil);eq(#A.FeatureState().ledger,0)
    end)
end)


test('missing cancellation receipts start bounded verification after a quarter second',function()
    fixture(2,function(w)
        start();local p=M.pending;local at=GetTime()
        T.advance(.24);M:TradeTick();eq(ownedQueries(),0);eq(M.pending,p)
        T.advance(.02);M:TradeTick();eq(ownedQueries(),1,'Fallback should not wait two seconds')
        removeActive(w,1);T.event('OWNED_AUCTIONS_UPDATED')
        check(not M.pending);check(p.removalVerified);check(GetTime()-at<.3)
        check(A.suite.cancel.enabled);eq(#w.sent,1)
        for i=1,20 do T.advance(.02);M:TradeTick()end
        eq(ownedQueries(),1);eq(#w.sent,1)
    end)
end)
test('a stale first fallback retries promptly and never confirms an auction still present',function()
    fixture(1,function(w)
        start();local p=M.pending
        T.advance(.26);M:TradeTick();eq(ownedQueries(),1);T.event('OWNED_AUCTIONS_UPDATED');eq(M.pending,p)
        T.advance(1.24);M:TradeTick();eq(ownedQueries(),1)
        T.advance(.02);M:TradeTick();eq(ownedQueries(),2)
        T.event('OWNED_AUCTIONS_UPDATED');eq(M.pending,p);eq(#M.owned,1)
        for i=1,100 do T.advance(.1);M:TradeTick()end
        eq(ownedQueries(),3);eq(#w.sent,1);eq(#A.FeatureState().ledger,0)
    end)
end)
test('early verification still respects recent query spacing and server readiness',function()
    fixture(1,function(w)
        start();M.lastRequest=GetTime();A.lastAHRequest=GetTime()
        T.advance(.3);M:TradeTick();eq(ownedQueries(),0)
        T.advance(.51);T.scan.ready(false);M:TradeTick();eq(ownedQueries(),0)
        T.scan.ready(true);M:TradeTick();eq(ownedQueries(),1)
        removeActive(w,1);T.event('OWNED_AUCTIONS_UPDATED');check(not M.pending)
    end)
end)
test('a quick native receipt avoids all early verification traffic',function()
    fixture(1,function(w)
        start();T.advance(.1);w.ack(1);check(not M.pending)
        T.advance(.2);M:TradeTick();eq(ownedQueries(),0);eq(#w.sent,1)
    end)
end)
test('single-auction checks avoid indexing unrelated sold histories',function()
    fixture(1,function(w)
        soldCopies(w,true)
        for i=1,2000 do w.live[#w.live+1]={auctionID=100+i,itemKey=T.key(300+i),quantity=1,buyoutAmount=500,status=1}end
        local key=A.Key;local reads=0
        A.Key=function(...)reads=reads+1;return key(...)end
        local ok,why=pcall(function()
            local active,sales,complete=M:OwnedAuction(1,true)
            check(complete);eq(active.status,0);eq(active.auctionID,1)
            local count=0;for _ in pairs(sales)do count=count+1 end;eq(count,1)
            check(reads<5,'Target lookup processed every unrelated sold portion: '..reads)
        end)
        A.Key=key;check(ok,why)
    end)
end)


test('a later bounded fallback still recovers server removals after both fast checks',function()
    fixture(2,function(w)
        start();local p=M.pending
        T.advance(.26);M:TradeTick();T.event('OWNED_AUCTIONS_UPDATED');eq(ownedQueries(),1);eq(M.pending,p)
        T.advance(1.26);M:TradeTick();T.event('OWNED_AUCTIONS_UPDATED');eq(ownedQueries(),2);eq(M.pending,p)
        T.advance(3);removeActive(w,1);M:TradeTick();eq(ownedQueries(),2);eq(M.pending,p)
        T.advance(2.01);M:TradeTick();eq(ownedQueries(),3);T.event('OWNED_AUCTIONS_UPDATED')
        check(not M.pending);check(p.removalVerified);eq(#w.sent,1);eq(#M.owned,1)
        check(A.suite.cancel.enabled);eq(#A.FeatureState().ledger,0)
        T.advance(10);M:TradeTick();eq(ownedQueries(),3);eq(#w.sent,1)
    end)
end)


test('individual cancellation needs neither an ahead count nor a competitor price check',function()
    fixture(1,function(w)
        chooseCancelType('Selected auction');check(not A.suite.cancel.enabled)
        local row=M.owned[1];row.itemsAhead,row.checked,row.price,row.competitor,row.check,row.undercut=nil,nil,nil,nil,nil,nil
        A.SelectItemRow(row);A.RefreshSuite();check(A.suite.cancel.enabled)
        click(A.suite.cancel.scripts.OnClick);eq(#w.sent,1);eq(w.sent[1],1)
        w.ack(1);check(not M.pending);eq(#M.owned,0)
    end)
end)

test('unknown ties still exclude unchecked stale protected sold and mismatched prices',function()
    for _,begin in ipairs({startTied,startBoth})do fixture(7,function(w)
        for _,row in ipairs(M.owned)do tied(row);row.itemsAhead=nil end
        M.owned[1].checked=nil;M.owned[2].checked=time()-121
        A.SetProtected(M.owned[3].key,true);M.owned[4].sold=true;w.live[4].status=1
        M.owned[5].competitor=nil;M.owned[6].competitor=1100
        begin();eq(#w.sent,1);eq(w.sent[1],7);eq(#A.cancelUndercutBatch.entries,1)
        w.ack(7);check(not M.pending and not A.cancelUndercutBatch);eq(#M.owned,6)
    end)end
end)

test('unknown ties are revalidated if their position becomes known before cancellation',function()
    for _,begin in ipairs({startTied,startBoth})do
        for _,count in ipairs({0,10})do fixture(2,function(w)
            for _,row in ipairs(M.owned)do tied(row);row.itemsAhead=nil end
            begin();w.ack(1);M.owned[1].itemsAhead=count
            begin();eq(#w.sent,1);check(not M.pending and not A.cancelUndercutBatch)
            begin();eq(#w.sent,count==0 and 1 or 2)
            if count>0 then w.ack(2);eq(#M.owned,0)else eq(#M.owned,1)end
        end)end
    end
end)
