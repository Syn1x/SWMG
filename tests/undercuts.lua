local T=...
local A,M,AH,test,eq,check=T.A,T.M,C_AuctionHouse,T.test,T.eq,T.check
local function reset()
    T.reset();M.history={};A.db.history={[M.scope]=M.history};M.pumpingSequence=nil
    if A.suite then A.suite:Hide()end
end
local function owned(id,itemID,quantity,buyout,status)
    return {auctionID=id,itemKey=T.key(itemID),quantity=quantity,buyoutAmount=buyout,status=status or 0}
end
local function withOwned(rows,fn)
    local count,info,full,cancel=AH.GetNumOwnedAuctions,AH.GetOwnedAuctionInfo,AH.HasFullOwnedAuctionResults,AH.CanCancelAuction
    AH.GetNumOwnedAuctions=function()return #rows end
    AH.GetOwnedAuctionInfo=function(i)return rows[i]end
    AH.HasFullOwnedAuctionResults=function()return true end
    AH.CanCancelAuction=function()return true end
    local ok,err=xpcall(fn,debug.traceback)
    AH.GetNumOwnedAuctions,AH.GetOwnedAuctionInfo,AH.HasFullOwnedAuctionResults,AH.CanCancelAuction=count,info,full,cancel
    assert(ok,err)
end
local function finish()
    for _=1,50 do
        if not M:Busy() then return end
        T.tick();local j=M.job
        if j and j.waiting then
            if j.kind=='owned' then T.event('OWNED_AUCTIONS_UPDATED')
            elseif j.kind=='search' then T.event(j.commodity and 'COMMODITY_SEARCH_RESULTS_UPDATED' or 'ITEM_SEARCH_RESULTS_UPDATED',j.commodity and j.key.itemID or j.key)end
        end
    end
    error('Undercut check did not finish')
end
local function noTrade()
    for _,c in ipairs(T.calls())do check(c.name~='cancelAuction' and c.name~='buyItem' and c.name~='postItem' and c.name~='postCommodity' and c.name~='startPurchase' and c.name~='confirmPurchase')end
end
local function commodity(amount,quantity,offers,fn)
    reset();T.setupItem(10940,1,7,1);T.scan.listings(10940,offers,true,true)
    local native=owned(11,10940,quantity,amount)
    withOwned({native},function()M:LoadOwned(true);finish();fn(M.owned[1],native)end)
    noTrade()
end

test('single cancellation waits for a valid fee and allows the next click',function()
    reset();local old=AH.GetCancelCost
    withOwned({owned(11,101,1,100)},function()
        M:LoadOwned(false);finish()
        AH.GetCancelCost=function()return nil end
        M:PrepareCancel(M.owned[1],true);eq(M.pending,nil);check(M.status:find('fee unavailable',1,true));noTrade()
        AH.GetCancelCost=function()return 0 end
        M:PrepareCancel(M.owned[1],true);check(M.pending);eq(M.pending.cost,0)
        M:ClearTrade()
    end)
    AH.GetCancelCost=old
end)

test('Auctions keeps active column sorting and shows newly sold rows first by payout time',function()
    reset()
    local oldest=owned(92,101,8,200,1);oldest.timeLeftSeconds=100
    local newest=owned(11,102,2,100,1);newest.timeLeftSeconds=3200
    local active1,active2=owned(15,103,3,90),owned(13,104,1,80)
    withOwned({oldest,active1,newest,active2},function()
        M:LoadOwned(false);finish()
        A.OpenSuite('My Auctions')
        local function order(first,second)
            A.RefreshSuite()
            local rows=A.suite.data
            eq(rows[1].auctionID,first);eq(rows[2].auctionID,second)
            eq(rows[3].auctionID,11);eq(rows[4].auctionID,92)
        end
        local requests=#T.calls();order(15,13)
        A.FeatureState().sorts['My Auctions']={field='quantity',descending=false};order(13,15)
        A.FeatureState().sorts['My Auctions'].descending=true;order(15,13)
        eq(M.owned[1].auctionID,92);eq(#T.calls(),requests)
    end)
    noTrade()
end)
test('Auctions shows buyers on individual sold portions and never promotes an active bidder to buyer',function()
    reset();T.setupItem(101,2,4,10)
    local active=owned(15,101,3,100);active.bidder='StillBidding'
    local first,second,anonymous=owned(15,101,1,100,1),owned(15,101,1,100,1),owned(16,101,1,100,1)
    first.bidder,second.bidder,anonymous.bidder='Ivy-Realm','Fern',''
    withOwned({first,active,second,anonymous},function()
        M:LoadOwned(false);finish();A.OpenSuite('My Auctions');A.RefreshSuite()
        local seen={}
        for _,frame in ipairs(A.suite.rows) do
            local row=frame.data
            if row and row.sold then
                seen[row.buyer or 'anonymous']=true
                if row.buyer then check(frame.cells[5]:GetText():find('Sold to '..row.buyer,1,true)) end
                check(A.UndercutDetails(row):find('Buyer: '..(row.buyer or 'Unavailable'),1,true))
            elseif row then eq(row.buyer,nil);check(not A.UndercutDetails(row):find('Buyer:',1,true)) end
        end
        check(seen['Ivy-Realm'] and seen.Fern and seen.anonymous);noTrade()
    end)
end)

test('untimed sold portions retain observation order across partial updates, reloads and server reordering',function()
    reset();A.options.saleAlerts=false
    local older=owned(91,101,1,100,1)
    local portion=owned(11,102,2,200,1)
    local active=owned(11,102,3,200)
    local source={older,active}
    withOwned(source,function()
        local function refresh()M:LoadOwned(false);finish();return A.SortTableRows('My Auctions',M.owned)end
        refresh()
        table.insert(source,1,portion)
        local rows=refresh()
        eq(rows[1].sold,false);eq(rows[2].auctionID,11);eq(rows[3].auctionID,91)
        local saved=A.db.inventory[M.scope].auctions.soldOrder
        local full=AH.HasFullOwnedAuctionResults
        AH.HasFullOwnedAuctionResults=function()return false end
        T.event('OWNED_AUCTIONS_UPDATED');eq(A.db.inventory[M.scope].auctions.soldOrder,saved)
        AH.HasFullOwnedAuctionResults=full
        -- A second identical sale belongs to the same ID; the other auction sold in between.
        local middle=owned(4,103,1,300,1);source[#source+1]=middle;refresh()
        source[#source+1]=owned(11,102,2,200,1)
        rows=refresh();eq(rows[2].soldOccurrence,2);eq(rows[3].auctionID,4);eq(rows[4].soldOccurrence,1)
        A.db.inventory=A.DecodeSavedData(A.EncodeSavedData(A.db.inventory));M.owned={}
        source[1],source[2]=source[2],source[1]
        rows=refresh()
        eq(rows[2].auctionID,11);eq(rows[2].soldOccurrence,2);eq(rows[3].auctionID,4)
        eq(rows[4].auctionID,11);eq(rows[4].soldOccurrence,1);eq(rows[5].auctionID,91)
        for i=#source,1,-1 do source[i]=nil end
        refresh();eq(A.db.inventory[M.scope].auctions.soldOrder,nil)
    end)
    noTrade()
end)

test('sold-only rows use stable server ties until actual payout countdowns distinguish them',function()
    reset()
    local first,second=owned(3,101,1,100,1),owned(44,102,2,100,1)
    local source={first,second}
    withOwned(source,function()
        local function top()M:LoadOwned(false);finish();return A.SortTableRows('My Auctions',M.owned)[1].auctionID end
        eq(top(),3);source[1],source[2]=second,first;eq(top(),3)
        second.timeLeftSeconds=3500;first.timeLeftSeconds=200;eq(top(),44)
    end)
    noTrade()
end)

local function notifySale()
    local format = ERR_AUCTION_SOLD_S
    ERR_AUCTION_SOLD_S = 'Your auction of %s sold.'
    T.event('CHAT_MSG_SYSTEM','Your auction of Potion sold.')
    ERR_AUCTION_SOLD_S = format
end

local function queriesFor(id)
    local count = 0
    for _, call in ipairs(T.calls()) do
        if call.name == 'search' and call.args[1].itemID == id then count = count + 1 end
    end
    return count
end

test('a partial sale during Check undercuts keeps other results and rechecks only the remaining stack',function()
    reset();A.options.saleAlerts=false
    local source={owned(11,101,1,1000),owned(22,102,5,5000),owned(33,103,1,2000)}
    for _,row in ipairs(source) do
        local id=row.itemKey.itemID
        T.setupItem(id,2,4,10)
        T.scan.listings(id,{T.itemOffer(99,800,1),T.itemOffer(row.auctionID,row.buyoutAmount,row.quantity,true)},false,true)
    end
    withOwned(source,function()
        A.OpenSuite('My Auctions');M:LoadOwned(true);T.tick();T.event('OWNED_AUCTIONS_UPDATED')
        T.tick();T.event('ITEM_SEARCH_RESULTS_UPDATED',T.key(101))
        local checked=M.owned[1].checked;eq(M.owned[1].check,'Undercut')
        local seq=M.sequence
        local remaining=source[2];remaining.quantity,remaining.buyoutAmount=2,2000
        table.insert(source,1,owned(22,102,3,3000,1))
        T.scan.listings(102,{T.itemOffer(98,700,1),T.itemOffer(22,2000,2,true)},false,true)
        notifySale();T.event('OWNED_AUCTIONS_UPDATED');M:RefreshDirtyOwned()
        eq(M.sequence,seq);finish()
        eq(M.owned[2].check,'Auction changed');eq(M.owned[3].check,'Undercut')
        A.SelectItemRow(M.owned[1]);eq(A.suite.selected,M.owned[1])
        M:RefreshDirtyOwned();finish()
        eq(M.owned[1].check,'Sold');eq(M.owned[1].checked,nil)
        eq(M.owned[2].check,'Undercut');eq(M.owned[2].checked,checked)
        eq(M.owned[2].competitor,800);eq(M.owned[2].itemsAhead,1)
        eq(A.suite.selected,M.owned[2]);eq(M.owned[3].quantity,2)
        eq(M.owned[3].check,'Undercut');eq(M.owned[3].competitor,700)
        eq(M.owned[4].check,'Undercut');check(M.status:find('3 undercut',1,true))
        eq(queriesFor(101),1);eq(queriesFor(102),2);eq(queriesFor(103),1)
        -- A second notice for the same sale must not trigger another rival search.
        notifySale();M:RefreshDirtyOwned();finish();eq(queriesFor(102),2)
        eq(M.owned[2].checked,checked)
    end)
    noTrade()
end)

test('a full sale during a check skips the sold listing and preserves the other auction and its check age',function()
    reset();A.options.saleAlerts=false
    local source={owned(11,101,1,1000),owned(22,102,1,2000)}
    for i,row in ipairs(source) do
        T.setupItem(100+i,2,4,10)
        T.scan.listings(100+i,{T.itemOffer(99,800,1),T.itemOffer(row.auctionID,row.buyoutAmount,1,true)},false,true)
    end
    withOwned(source,function()
        A.OpenSuite('My Auctions');M:LoadOwned(true);T.tick();T.event('OWNED_AUCTIONS_UPDATED')
        T.tick();T.event('ITEM_SEARCH_RESULTS_UPDATED',T.key(101))
        local checked=M.owned[1].checked
        source[2].status=1;notifySale();finish()
        A.SelectItemRow(M.owned[2]);eq(A.suite.selected,M.owned[2])
        M:RefreshDirtyOwned();finish()
        eq(M.owned[1].check,'Undercut');eq(M.owned[2].check,'Sold')
        eq(M.owned[2].itemsAhead,nil);eq(A.suite.selected,nil)
        check(M.status:find('1 undercut',1,true))
        eq(queriesFor(101),1);eq(queriesFor(102),1)
        T.advance(121);M:LoadOwned(false,true);finish();eq(M.owned[1].checked,checked)
        eq(M:ItemsAhead(M.owned[1]),1)
    end)
    noTrade()
end)

test('selling one whole listing rechecks its surviving sibling once and updates its queue position',function()
    reset();A.options.saleAlerts=false;T.setupItem(101,2,4,10);T.setupItem(102,2,4,10)
    local source={owned(11,101,1,1000),owned(12,101,1,1000),owned(13,102,1,1200)}
    T.scan.listings(101,{T.itemOffer(11,1000,1,true),T.itemOffer(99,2000,2),T.itemOffer(12,1000,1,true)},false,true)
    T.scan.listings(102,{T.itemOffer(13,1200,1,true)},false,true)
    withOwned(source,function()
        A.OpenSuite('My Auctions');M:LoadOwned(true);T.tick();T.event('OWNED_AUCTIONS_UPDATED')
        T.tick();T.event('ITEM_SEARCH_RESULTS_UPDATED',T.key(101));eq(M.owned[2].itemsAhead,2)
        source[1].status=1
        T.scan.listings(101,{T.itemOffer(12,1000,1,true),T.itemOffer(99,2000,2)},false,true)
        notifySale();finish();M:RefreshDirtyOwned();finish()
        eq(M.owned[1].check,'Sold');eq(M.owned[2].check,'Tied lowest');eq(M:ItemsAhead(M.owned[2]),2)
        eq(M.owned[3].check,'No rivals');eq(queriesFor(101),2);eq(queriesFor(102),1)
    end)
    noTrade()
end)

test('a passive sale refresh without an undercut check never starts a rival search',function()
    reset();A.options.saleAlerts=false;T.setupItem(101,2,4,10)
    local row=owned(11,101,3,3000)
    withOwned({row},function()
        A.OpenSuite('My Auctions');M:LoadOwned(false);finish()
        row.quantity,row.buyoutAmount=2,2000
        notifySale();M:RefreshDirtyOwned();finish()
        eq(M.owned[1].quantity,2);eq(M.owned[1].check,'Not checked');eq(queriesFor(101),0)
    end)
    noTrade()
end)

test('commodity owned unit quote is not divided again and matching competitor is tied',function()
    commodity(1200,6,{{unitPrice=1200,quantity=20,numOwnerItems=6,containsOwnerItem=true}},function(row)
        eq(row.price,1200);eq(row.total,1200);eq(row.competitor,1200);eq(row.check,'Tied lowest');check(not row.undercut)
        check(M.status:find('0 undercut',1,true));check(M.status:find('1 tied lowest',1,true))
    end)
end)
test('commodity undercut is detected from own unit bucket and reported with exact difference',function()
    commodity(1100,25,{{unitPrice=999,quantity=5,numOwnerItems=0},{unitPrice=1100,quantity=25,numOwnerItems=25,containsOwnerItem=true}},function(row)
        eq(row.price,1100);eq(row.competitor,999);eq(row.check,'Undercut');check(row.undercut)
        check(M.status:find('1 undercut',1,true));check(T.plain(A.UndercutDetails(row)):find('Undercut by 1s 01c',1,true))
    end)
end)
test('commodity owned stack convention also resolves correctly and own-only stock has no rivals',function()
    commodity(7200,6,{{unitPrice=1200,quantity=6,numOwnerItems=6,containsOwnerItem=true}},function(row)
        eq(row.price,1200);eq(row.total,7200);eq(row.competitor,nil);eq(row.check,'No rivals');check(not row.undercut)
        check(M.status:find('1 no rivals',1,true))
        check(T.plain(A.ListedAuctionsText()):find('Listed  '..A.PlainMoney(7200),1,true))
    end)
end)
test('same-variant item auctions use unit buyouts and one query with individual results',function()
    reset();T.setupItem(101,2,4,10)
    local rows={owned(11,101,2,1000),owned(12,101,2,1200)}
    T.scan.listings(101,{T.itemOffer(11,1000,2,true),T.itemOffer(12,1200,2,true),T.itemOffer(13,1100,2)},false,true)
    withOwned(rows,function()
        M:LoadOwned(true);finish();eq(M.owned[1].price,500);eq(M.owned[1].check,'Lowest')
        eq(M.owned[2].price,600);eq(M.owned[2].check,'Undercut');check(M.status:find('1 undercut | 1 lowest',1,true))
        local searches=0;for _,c in ipairs(T.calls())do if c.name=='search' then searches=searches+1 end end;eq(searches,1)
    end);noTrade()
end)
test('ambiguous commodity price buckets stay unresolved instead of claiming lowest',function()
    commodity(1200,6,{{unitPrice=200,quantity=6,numOwnerItems=6,containsOwnerItem=true},{unitPrice=1200,quantity=6,numOwnerItems=6,containsOwnerItem=true}},function(row)
        eq(row.price,nil);eq(row.check,'Price unclear');check(not row.undercut)
        check(M.status:find('1 unresolved',1,true))
    end)
end)
test('exact own commodity auction ID resolves otherwise ambiguous buckets',function()
    commodity(1200,6,{{unitPrice=200,quantity=6,numOwnerItems=6,containsOwnerItem=true,auctionID=12},{unitPrice=1200,quantity=6,numOwnerItems=6,containsOwnerItem=true,auctionID=11}},function(row)
        eq(row.price,1200);eq(row.check,'No rivals')
    end)
end)
test('account-only and unowned commodity buckets cannot identify this characters unit price',function()
    commodity(1200,6,{{unitPrice=1200,quantity=6,numOwnerItems=0,containsAccountItem=true}},function(row)
        eq(row.price,nil);eq(row.check,'Price unclear');check(not row.undercut)
    end)
end)
test('failed and changed owned auctions never receive a successful undercut result',function()
    reset();T.setupItem(101,2,4,10);local native=owned(11,101,2,1000)
    withOwned({native},function()
        M:LoadOwned(false);finish();T.scan.listings(101,{T.itemOffer(13,800,2)},false,true)
        M:CheckUndercuts();native.quantity=1;finish();eq(M.owned[1].check,'Auction changed');check(not M.owned[1].undercut)
        native.quantity=2;M:CheckUndercuts();T.tick();T.tick(46)
        eq(M.owned[1].check,'Query failed');check(M.status:find('1 unresolved',1,true))
    end);noTrade()
end)
test('stopping a new undercut check clears old flags and pending labels without new queries',function()
    commodity(1100,25,{{unitPrice=999,quantity=5,numOwnerItems=0},{unitPrice=1100,quantity=25,numOwnerItems=25}},function(row)
        check(row.undercut);M:CheckUndercuts();eq(row.check,'Checking');check(not row.undercut);check(not row.checked)
        local calls=#T.calls();M:Stop('Stopped');eq(row.check,'Not checked');eq(#T.calls(),calls)
    end)
end)
test('sold and bid-only auctions do not produce rival queries or misleading results',function()
    reset();T.setupItem(101,2,4,10)
    withOwned({owned(11,101,1,1000,1),owned(12,101,1,nil),owned(13,101,1,0)},function()
        M:LoadOwned(true);finish();eq(M.owned[1].check,'Sold');eq(M.owned[2].check,'Bid only');eq(M.owned[3].check,'Bid only')
        eq(M.status,'No active buyout auctions to check.');eq(#T.calls(),1)
    end);noTrade()
end)
test('auction result colors and selected details remain visible beside market charts',function()
    commodity(1100,25,{{unitPrice=999,quantity=5,numOwnerItems=0},{unitPrice=1100,quantity=25,numOwnerItems=25}},function(row)
        A.OpenSuite('My Auctions');A.SelectItemRow(row);local f=A.suite
        eq(f.headers[5]:GetText(),'Result');check(f.rows[1].cells[5]:GetText():find('|cffef8585Undercut',1,true))
        check(f.itemPane.summary:GetText():find('Undercut by',1,true));check(T.plain(f.itemPane.summary:GetText()):find('You / item: 11s 00c | Rival: 9s 99c',1,true))
        for status,color in pairs({Lowest='71d9a1',['No rivals']='71d9a1',['Tied lowest']='e5b56f',['Price unclear']='e5b56f'})do
            row.check=status;A.RefreshSuite();check(f.rows[1].cells[5]:GetText():find('|cff'..color,1,true))
        end
        local calls=#T.calls();for _=1,20 do A.RefreshSuite()end;eq(#T.calls(),calls)
    end)
end)

local function offer(id,price,quantity,own)
    return {auctionID=id,unitPrice=price,quantity=quantity,numOwnerItems=own and quantity or 0,
        containsOwnerItem=own,owners={own and 'player' or 'rival'},totalNumberOfOwners=1}
end
test('items ahead counts all cheaper and tied units and excludes own and account stock',function()
    local alt=offer(92,1200,8);alt.containsAccountItem=true;alt.owners={'alt'}
    commodity(1200,6,{offer(93,1000,10),offer(90,1200,7,true),alt,offer(89,1200,20),offer(11,1200,6,true),offer(94,1200,50)},function(row)
        eq(row.itemsAhead,80);eq(row.aheadCheaper,10);eq(row.aheadTied,70);eq(M:ItemsAhead(row),80)
        A.OpenSuite('My Auctions');A.SelectItemRow(row);local f=A.suite
        eq(f.headers[6]:GetText(),'Items ahead');eq(T.plain(f.rows[1].cells[6]:GetText()),'~80')
        check(T.plain(f.itemPane.summary:GetText()):find('Items ahead: ~80',1,true))
    end)
end)
test('all tied competitors count even when the AH returns the owned auction first',function()
    commodity(1200,6,{offer(11,1200,6,true),offer(999,1200,30)},function(row)
        eq(row.check,'Tied lowest');eq(row.itemsAhead,30);eq(row.aheadCheaper,0);eq(row.aheadTied,30)
        eq(T.plain(A.ItemsAheadText(row)),'~30')
    end)
end)
test('several own auctions at one price share the rival count from a single search',function()
    reset();T.setupItem(10940,1,7,1)
    T.scan.listings(10940,{offer(11,1200,6,true),offer(93,1200,30),offer(12,1200,4,true)},true,true)
    withOwned({owned(11,10940,6,1200),owned(12,10940,4,1200)},function()
        M:LoadOwned(true);finish();eq(M.owned[1].itemsAhead,30);eq(M.owned[2].itemsAhead,30)
        local searches=0;for _,c in ipairs(T.calls())do if c.name=='search' then searches=searches+1 end end;eq(searches,1)
    end);noTrade()
end)
test('mixed anonymous duplicate and reordered listings use price level quantities',function()
    local mixed=offer(11,1200,20,true);mixed.numOwnerItems=6
    local multi=offer(90,1200,20);multi.totalNumberOfOwners=3
    local missing=offer(nil,1200,20)
    local invalid=offer(90,1200,20);invalid.numOwnerItems=21
    for _,case in ipairs({{14,mixed},{20,offer(11,1200,6,true),multi},{20,missing,offer(11,1200,6,true)},
        {20,invalid,offer(11,1200,6,true)},{0,offer(12,1200,6,true)},{0,offer(11,1200,5,true)},
        {0,offer(11,1200,6,true),offer(11,1200,6,true)},{0,offer(90,1300,20),offer(11,1200,6,true)}})do
        local expected=table.remove(case,1)
        commodity(1200,6,case,function(row)eq(row.itemsAhead,expected);eq(T.plain(A.ItemsAheadText(row)),'~'..expected)end)
    end
end)
test('combined cheaper stock contributes known quantities without claiming same-price ordering',function()
    local lower=offer(nil,1000,25,true);lower.numOwnerItems=5;lower.totalNumberOfOwners=3
    commodity(1200,6,{lower,offer(11,1200,6,true)},function(row)
        eq(row.itemsAhead,20);eq(row.aheadCheaper,20);eq(row.aheadTied,0)
    end)
end)
test('first check of grouped item auctions subtracts every active own unit across price levels',function()
    reset();T.setupItem(101,2,4,10)
    local function bucket(price,qty)
        return {buyoutAmount=price,quantity=qty,totalNumberOfOwners=3,containsOwnerItem=true}
    end
    T.scan.listings(101,{bucket(900,7),bucket(1000,12),bucket(1500,90)},false,true)
    withOwned({owned(11,101,1,900),owned(12,101,1,1000),owned(13,101,1,1000),owned(14,101,1,1000,1)},function()
        M:LoadOwned(false);finish()
        local row=M.owned[2];eq(T.plain(A.ItemsAheadText(row)),'Check first')
        M:CheckUndercuts({row});finish()
        eq(row.check,'Undercut');eq(row.competitor,900);eq(row.aheadCheaper,6);eq(row.aheadTied,10)
        eq(row.itemsAhead,16);eq(queriesFor(101),1)
    end);noTrade()
end)
test('anonymous commodity levels give an estimate without promoting inferred unit prices to verified ties',function()
    commodity(7200,6,{{unitPrice=1200,quantity=26},{unitPrice=1400,quantity=9}},function(row)
        eq(row.check,'Price unclear');eq(row.price,nil);eq(row.itemsAhead,20);eq(row.aheadTied,20)
        check(not A.PrepareCancelTied(true))
    end)
end)
test('a recorded posting price resolves a later first check of anonymous commodity levels',function()
    reset();T.setupItem(10940,1,7,1)
    local key=T.key(10940)
    table.insert(A.FeatureState().posts,{auctionID=11,key=key,price=1200,at=time(),status='Active',remaining=6})
    T.scan.listings(10940,{{unitPrice=1200,quantity=25},{unitPrice=1000,quantity=6}},true,true)
    withOwned({owned(11,10940,6,7200)},function()
        M:LoadOwned(true);finish()
        local row=M.owned[1];eq(row.check,'Undercut');eq(row.price,1200);eq(row.aheadCheaper,6);eq(row.aheadTied,19)
        eq(row.itemsAhead,25)
    end);noTrade()
end)
test('items ahead waits for complete search pagination and preserves requested server sorts',function()
    reset();T.setupItem(10940,1,7,1)
    local send=AH.SendSearchQuery;local sorts
    AH.SendSearchQuery=function(k,s,...)sorts=s;return send(k,s,...)end
    local ok,why=pcall(function()withOwned({owned(11,10940,6,1200)},function()
        T.scan.listings(10940,{offer(90,1200,30)},true,false)
        M:LoadOwned(true);T.tick();T.event('OWNED_AUCTIONS_UPDATED');T.tick();T.event('COMMODITY_SEARCH_RESULTS_UPDATED',10940)
        eq(M.owned[1].itemsAhead,nil);check(M:Busy());eq(sorts[1].sortOrder,0);eq(sorts[1].reverseSort,false)
        T.scan.listings(10940,{offer(90,1200,30),offer(11,1200,6,true)},true,true)
        finish();eq(M.owned[1].itemsAhead,30)
    end)end)
    AH.SendSearchQuery=send;check(ok,why);noTrade()
end)
test('item searches request buyout order without changing ordinary shopping queries',function()
    reset();T.setupItem(101,2,4,10)
    local send=AH.SendSearchQuery;local sorts={}
    AH.SendSearchQuery=function(k,s,...)sorts[#sorts+1]=s;return send(k,s,...)end
    local ok,why=pcall(function()withOwned({owned(11,101,2,1000)},function()
        T.scan.listings(101,{T.itemOffer(90,500,1),T.itemOffer(11,1000,2,true)},false,true)
        M:LoadOwned(true);finish();eq(M.owned[1].itemsAhead,1);eq(sorts[1][1].sortOrder,4)
        M:Search(T.key(101));finish();eq(#sorts[2],0)
    end)end)
    AH.SendSearchQuery=send;check(ok,why);noTrade()
end)
test('old estimates remain visible and a failed stopped or changed check has a distinct status',function()
    commodity(1200,6,{offer(90,1200,20),offer(11,1200,6,true)},function(row,native)
        eq(M:ItemsAhead(row),20);T.advance(121);eq(M:ItemsAhead(row),20);eq(T.plain(A.ItemsAheadText(row)),'~20')
        check(A.ItemsAheadText(row):find(A.ValueText('~20','muted',true),1,true))
        M:CheckUndercuts();eq(row.itemsAhead,nil);M:Stop();eq(row.itemsAhead,nil)
        M:CheckUndercuts();native.quantity=5;finish();eq(row.check,'Auction changed');eq(row.itemsAhead,nil)
        native.quantity=6;M:CheckUndercuts();T.tick();T.tick(46);eq(row.check,'Query failed');eq(row.itemsAhead,nil)
        eq(T.plain(A.ItemsAheadText(row)),'Recheck')
    end)
end)
test('items ahead column resizes with rows and does not leak into other tables',function()
    commodity(1200,6,{offer(11,1200,6,true),offer(90,1200,30)},function(row)
        A.OpenSuite('My Auctions');local f=A.suite;A.SetCanvasHeight(f,660);A.RefreshSuite()
        local small=f.visibleRows;check(f.headers[6]:IsShown());check(f.headerButtons[6]:IsShown())
        eq(f.headers[6].point[2],536);eq(f.headerButtons[6].point[2],536);eq(f.rows[1].cells[6].point[2],516)
        A.SetCanvasHeight(f,1200);A.RefreshSuite();check(f.visibleRows>small)
        check(f.rows[f.visibleRows].cells[6]:IsShown());eq(f.rows[f.visibleRows].cells[6].point[2],516)
        A.OpenSuite('Shopping');check(not f.headers[6]:IsShown());check(not f.headerButtons[6]:IsShown())
        check(not f.rows[1].cells[6]:IsShown());eq(f.headers[5].point[2],538)
        A.OpenSuite('My Auctions');check(f.headers[6]:IsShown());eq(f.headers[5].point[2],420)
        local calls=#T.calls();for i=1,20 do A.RefreshSuite()end;eq(#T.calls(),calls)
        A.SetCanvasHeight(f,660)
    end)
end)
test('unknown items-ahead values sort after known quantities in both directions',function()
    reset();local rows={{key=T.key(1),itemsAhead=0,checked=time()},{key=T.key(2),itemsAhead=30,checked=time()},{key=T.key(3),checked=time()}}
    A.FeatureState().sorts['My Auctions']={field='itemsAhead',descending=false}
    local result=A.SortTableRows('My Auctions',rows);eq(result[1],rows[1]);eq(result[3],rows[3])
    A.FeatureState().sorts['My Auctions'].descending=true
    result=A.SortTableRows('My Auctions',rows);eq(result[1],rows[2]);eq(result[3],rows[3])
end)

test('undercut checks prefer the active remainder over sold portions with the same auction ID',function()
    for _,first in ipairs({true,false})do
        reset();T.setupItem(10940,1,7,1)
        local active=owned(11,10940,7,1200);local sold=owned(11,10940,2,1300,1)
        local rows=first and {sold,active} or {active,sold}
        T.scan.listings(10940,{offer(90,1100,10),offer(11,1200,7,true)},true,true)
        withOwned(rows,function()
            M:LoadOwned(true);finish()
            local result=M.owned[first and 2 or 1];local sale=M.owned[first and 1 or 2]
            eq(result.check,'Undercut');eq(result.price,1200);eq(result.itemsAhead,10)
            eq(sale.check,'Sold');eq(sale.itemsAhead,nil)
            local searches=0;for _,c in ipairs(T.calls())do if c.name=='search' then searches=searches+1 end end;eq(searches,1)
        end);noTrade()
    end
end)
reset()
