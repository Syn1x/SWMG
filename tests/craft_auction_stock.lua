local T=...
local A,M,P,AH,test,eq,check=T.A,T.M,T.A.Profession,C_AuctionHouse,T.test,T.eq,T.check
local function auction(id,item,quantity,status,seconds)
    return {auctionID=id,itemKey=T.key(item),quantity=quantity,status=status or 0,timeLeftSeconds=seconds}
end
local function fixture(run)
    T.reset();T.bag(nil);P.catalogue,P.importJob,P.metadata=nil,nil,nil
    A.options.conservative=false;A.options.includeAlts=false;M.history={};A.db.history={[M.scope]=M.history}
    local getNum,getInfo,getFull=AH.GetNumOwnedAuctions,AH.GetOwnedAuctionInfo,AH.HasFullOwnedAuctionResults
    local rows,full,reads={},true,0
    AH.GetNumOwnedAuctions=function()return #rows end
    AH.GetOwnedAuctionInfo=function(i)reads=reads+1;return rows[i]end
    AH.HasFullOwnedAuctionResults=function()return full end
    local ok,why=xpcall(function()
        run(function(value,complete)rows=value;full=complete~=false end,function()return reads end)
    end,debug.traceback)
    AH.GetNumOwnedAuctions,AH.GetOwnedAuctionInfo,AH.HasFullOwnedAuctionResults=getNum,getInfo,getFull
    check(ok,why)
end
local function count(id)return A.CraftAuctionCount({key=T.key(id)})end
local function calls(name)local n=0;for _,c in ipairs(T.calls())do if c.name==name then n=n+1 end end;return n end

test('crafting stock sums active output variants and excludes sold expired and empty auctions',function()
    fixture(function(set)
        local variant=auction(2,101,7);variant.itemKey.itemSuffix=12
        set({auction(1,101,5),variant,auction(3,101,99,1),auction(4,101,99,0,0),auction(5,101,0),auction(6,102,4)})
        P:CaptureAuctions();eq(count(101),12);eq(count(102),4);eq(count(103),0)
        eq(P:Stock(T.key(101),false).auctions,5)
        local current=M.scope;M.scope='another character';eq(count(101),0);M.scope=current;eq(count(101),12)
        eq(#T.calls(),0)
    end)
end)
test('partial owned results and missing rows cannot erase known listed stock',function()
    fixture(function(set)
        set({auction(1,101,5)});P:CaptureAuctions()
        local saved=A.db.inventory[M.scope].auctions
        set({},false);P:CaptureAuctions();eq(count(101),5);eq(A.db.inventory[M.scope].auctions,saved)
        set({{quantity=5}});P:CaptureAuctions();eq(count(101),5)
        set({});P:CaptureAuctions();eq(count(101),0)
    end)
end)
test('saved crafting auction quantities survive offline use and expire per listing',function()
    fixture(function(set)
        set({auction(1,101,5,0,30),auction(2,101,7,0,90)});P:CaptureAuctions();A.ahOpen=false
        eq(count(101),12);T.advance(31);eq(count(101),7);T.advance(60);eq(count(101),0);eq(#T.calls(),0)
        set({auction(3,101,99)});P:CaptureAuctions();eq(count(101),0)
    end)
end)
test('older saved auction counts load without migration but stale and future snapshots cannot show icons',function()
    fixture(function()
        A.db.inventory[M.scope]={auctions={at=time(),counts={['101:0:0:0']=5,['101:10:1:0']=3}}}
        eq(count(101),8);local s=A.db.inventory[M.scope].auctions
        s.at=time()+5;eq(count(101),0);s.at=time()-48*3600;eq(count(101),0)
    end)
end)
test('confirmed posting stock upserts receipts and keeps other listings without double counting',function()
    fixture(function(set)
        set({auction(1,101,5),auction(2,102,4)});P:CaptureAuctions()
        local p={row={key=T.key(101)},quantity=7,duration=1}
        A.RecordPostedAuction(p,3);eq(count(101),12);eq(count(102),4)
        A.RecordPostedAuction(p,3);eq(count(101),12)
        set({auction(1,101,5),auction(2,102,4),auction(3,101,7)})
        P:CaptureAuctions();A.RecordPostedAuction(p,3);eq(count(101),12)
    end)
end)
test('a first posting before an owned snapshot reports a lower bound instead of pretending all stock is known',function()
    fixture(function()
        A.RecordPostedAuction({row={key=T.key(101)},quantity=7,duration=1},3)
        local n,s=count(101);eq(n,7);check(s.partial)
        local lines={};local tooltip={AddDoubleLine=function(_,a,b)lines[#lines+1]=a..': '..b end,AddLine=function(_,s)lines[#lines+1]=s end}
        A.AppendCraftAuctionTooltip(tooltip,{key=T.key(101)});check(lines[1]:find('At least 7',1,true));check(lines[2]:find('Last checked',1,true))
    end)
end)
test('confirmed cancellation removes its indicator immediately and stale native results cannot resurrect it',function()
    fixture(function(set)
        set({auction(1,101,5),auction(2,101,7)});P:CaptureAuctions()
        M:RemoveCancelledAuction(1);eq(count(101),7);M:RemoveCancelledAuction(1);eq(count(101),7)
        P:CaptureAuctions();eq(count(101),7)
        M:RemoveCancelledAuction(2);eq(count(101),0);P:CaptureAuctions();eq(count(101),0)
    end)
end)
test('unchanged auction events preserve valuation caches and many row lookups do not reread the native list',function()
    fixture(function(set,reads)
        local rows={};for i=1,2000 do rows[i]=auction(i,100+i%30,5)end;set(rows)
        P:CaptureAuctions();local revision=A.inventoryRevision
        P:CaptureAuctions();eq(A.inventoryRevision,revision);local before=reads()
        count(101);local cache=M.craftAuctionStock
        for i=1,10000 do A.CraftAuctionLabel({key=T.key(100+i%30)},'Potion')end
        eq(M.craftAuctionStock,cache);eq(reads(),before);eq(#T.calls(),0)
    end)
end)
test('crafting icons use recipe outputs instead of learning scrolls and retain rarity text',function()
    fixture(function(set)
        set({auction(1,101,5)});P:CaptureAuctions()
        local name='|cff1eff00Potion|r'
        local label=A.CraftAuctionLabel({key=T.key(202),recipe={key=T.key(101)}},name)
        check(label:find('AuctioneerGossipIcon',1,true));check(label:find(name,1,true))
        eq(A.CraftAuctionLabel({key=T.key(102)},name),name)
    end)
end)
test('crafting performs one queued owned query per AH visit and does not scan the market or query per redraw',function()
    fixture(function(set)
        set({auction(1,101,5)});A.OpenSuite('Crafting');T.event('AUCTION_HOUSE_SHOW')
        eq(#T.calls(),0);M:RefreshDirtyOwned();check(M:Busy());T.tick()
        eq(calls('owned'),1);T.event('OWNED_AUCTIONS_UPDATED');eq(count(101),5)
        for _=1,50 do A.RefreshSuite();M:RefreshDirtyOwned();T.tick(.1)end
        eq(calls('owned'),1);eq(calls('browse'),0);eq(calls('search'),0)
        T.event('AUCTION_HOUSE_CLOSED');A.OpenSuite('Crafting');M:RefreshDirtyOwned();T.tick()
        eq(calls('owned'),1)
        T.event('AUCTION_HOUSE_SHOW');M:RefreshDirtyOwned();T.tick();eq(calls('owned'),2)
    end)
end)
test('owned refresh waits for existing searches and never retries a failed query forever',function()
    fixture(function()
        A.OpenSuite('Crafting');M.ownedDirty={db=A.db,scope=M.scope}
        M.pending={};M:RefreshDirtyOwned();eq(calls('owned'),0);check(M.ownedDirty);M.pending=nil
        A.Scanner.run={};M:RefreshDirtyOwned();check(M.ownedDirty);A.Scanner.run=nil
        M:RefreshDirtyOwned();T.tick();eq(calls('owned'),1);T.tick(46)
        check(not M:Busy());for _=1,10 do M:RefreshDirtyOwned();T.tick(1)end;eq(calls('owned'),1)
    end)
end)
test('crafting rows show only listed outputs and shared rows clear the badge on other pages',function()
    fixture(function(set)
        local state=P:State();state.filters.craftProfitOnly=false;state.filters.craftProfession='Alchemy';state.filters.crafting=''
        for _,id in ipairs({101,102,201})do T.setupItem(id,1,7,1);M:Remember(T.key(id),'Item '..id,id==201 and 100 or 1000,100)end
        for _,id in ipairs({101,102})do state.recipes[tostring(id)]={id=id,itemID=id,key=T.key(id),name='Potion '..id,link='item:'..id,
            output=1,ownerVerified=true,profession='Alchemy',reagents={{id=201,quantity=2}}}end
        for _,r in pairs(state.recipes)do P:Observe(r)end
        P:Changed();set({auction(1,101,5)});P:CaptureAuctions();A.OpenSuite('Crafting')
        for _=1,100 do A.BackgroundTick()end;A.RefreshSuite();eq(#A.suite.data,2)
        for _,display in ipairs(A.suite.rows)do if display.data then
            eq(not not display.cells[1]:GetText():find('AuctioneerGossipIcon',1,true),display.data.key.itemID==101)
        end end
        local selected=A.suite.data[1];A.SelectItemRow(selected)
        M.owned={{auctionID=1,key=T.key(101),name='Potion',quantity=5,total=1000}}
        A.OpenSuite('My Auctions');A.RefreshSuite()
        check(not A.suite.rows[1].cells[1]:GetText():find('AuctioneerGossipIcon',1,true));eq(#T.calls(),0)
    end)
end)

test('sold notices update crafting stock even with chat alerts disabled',function()
    fixture(function(set)
        local original=ERR_AUCTION_SOLD_S;ERR_AUCTION_SOLD_S='Your auction of %s sold.'
        A.options.saleAlerts=false;A.OpenSuite('Crafting')
        A.AuctionSaleAlert('CHAT_MSG_SYSTEM','Your auction of Potion sold.')
        ERR_AUCTION_SOLD_S=original
        check(M.ownedDirty);set({auction(1,101,5,1)})
        M:RefreshDirtyOwned();T.tick();T.event('OWNED_AUCTIONS_UPDATED')
        eq(count(101),0);eq(calls('owned'),1);eq(calls('search'),0)
    end)
end)
