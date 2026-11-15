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

test('commodity owned unit quote is not divided again and matching competitor is tied',function()
    commodity(1200,6,{{unitPrice=1200,quantity=20,numOwnerItems=6,containsOwnerItem=true}},function(row)
        eq(row.price,1200);eq(row.total,1200);eq(row.competitor,1200);eq(row.check,'Tied lowest');check(not row.undercut)
        check(M.status:find('0 undercut',1,true));check(M.status:find('1 tied lowest',1,true));eq(A.QueueUndercuts(),0)
    end)
end)
test('commodity undercut is detected from own unit bucket and reported with exact difference',function()
    commodity(1100,25,{{unitPrice=999,quantity=5,numOwnerItems=0},{unitPrice=1100,quantity=25,numOwnerItems=25,containsOwnerItem=true}},function(row)
        eq(row.price,1100);eq(row.competitor,999);eq(row.check,'Undercut');check(row.undercut)
        check(M.status:find('1 undercut',1,true));check(T.plain(A.UndercutDetails(row)):find('Undercut by 1s 01c',1,true))
        eq(A.QueueUndercuts(),1)
    end)
end)
test('commodity owned stack convention also resolves correctly and own-only stock has no rivals',function()
    commodity(7200,6,{{unitPrice=1200,quantity=6,numOwnerItems=6,containsOwnerItem=true}},function(row)
        eq(row.price,1200);eq(row.total,7200);eq(row.competitor,nil);eq(row.check,'No rivals');check(not row.undercut)
        check(M.status:find('1 no rivals',1,true))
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
        check(M.status:find('1 unresolved',1,true));eq(A.QueueUndercuts(),0)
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
        eq(M.owned[1].check,'Query failed');check(M.status:find('1 unresolved',1,true));eq(A.QueueUndercuts(),0)
    end);noTrade()
end)
test('stopping a new undercut check clears old flags and pending labels without new queries',function()
    commodity(1100,25,{{unitPrice=999,quantity=5,numOwnerItems=0},{unitPrice=1100,quantity=25,numOwnerItems=25}},function(row)
        check(row.undercut);M:CheckUndercuts();eq(row.check,'Checking');check(not row.undercut);check(not row.checked)
        local calls=#T.calls();M:Stop('Stopped');eq(row.check,'Not checked');eq(A.QueueUndercuts(),0);eq(#T.calls(),calls)
    end)
end)
test('sold and bid-only auctions do not produce rival queries or misleading results',function()
    reset();T.setupItem(101,2,4,10)
    withOwned({owned(11,101,1,1000,1),owned(12,101,1,nil),owned(13,101,1,0)},function()
        M:LoadOwned(true);finish();eq(M.owned[1].check,'Sold');eq(M.owned[2].check,'Bid only');eq(M.owned[3].check,'Bid only')
        eq(M.status,'No active buyout auctions to check.');eq(#T.calls(),1)
    end);noTrade()
end)
test('commodity repost review uses the verified unit price and still requires cancellation confirmation',function()
    commodity(1100,25,{{unitPrice=999,quantity=5,numOwnerItems=0},{unitPrice=1100,quantity=25,numOwnerItems=25}},function(row,native)
        eq(A.QueueUndercuts(),1);local entry=A.RepostQueue()[1]
        check(A.ReviewRepostCancel(entry.id));finish();check(M.pending and M.pending.kind=='cancel');eq(M.pending.row.total,native.buyoutAmount)
        eq(M.pending.state,'review');noTrade();M:ClearTrade()
        -- A later ambiguous response must never silently clear an undercut or cancel it.
        T.scan.listings(10940,{{unitPrice=44,quantity=25,numOwnerItems=25},{unitPrice=1100,quantity=25,numOwnerItems=25}},true,true)
        A.ReviewRepostCancel(entry.id);finish();check(not M.pending);eq(entry.stage,'Review cancellation');check(M.status:find('could not be verified',1,true))
    end)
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
reset()
