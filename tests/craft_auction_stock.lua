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
        check(A.CraftAuctionLabel({key=T.key(101)},'Potion'):find('|t 7+  Potion',1,true))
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
test('crafting coin shows remaining output units across stacks and keeps the rarity-colored name',function()
    fixture(function(set)
        local row={key=T.key(202),recipe={key=T.key(101)}}
        local name='|cff1eff00Potion|r'
        local icon='|TInterface\\GossipFrame\\AuctioneerGossipIcon:14:14:0:0|t '
        set({auction(1,101,5),auction(2,101,7),auction(3,202,99)});P:CaptureAuctions()
        eq(A.CraftAuctionLabel(row,name),icon..'12  '..name)
        set({auction(1,101,4,1),auction(1,101,1),auction(2,101,7)});P:CaptureAuctions()
        eq(A.CraftAuctionLabel(row,name),icon..'8  '..name)
        M:RemoveCancelledAuction(2);eq(A.CraftAuctionLabel(row,name),icon..'1  '..name)
        M:RemoveCancelledAuction(1);eq(A.CraftAuctionLabel(row,name),name)
        eq(A.CraftAuctionLabel({key=T.key(102)},name),name);eq(#T.calls(),0)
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
            local label=display.cells[1]:GetText()
            eq(not not label:find('AuctioneerGossipIcon',1,true),display.data.key.itemID==101)
            if display.data.key.itemID==101 then check(label:find('|t 5  ',1,true)) end
        end end
        local selected=A.suite.data[1];A.SelectItemRow(selected)
        M.owned={{auctionID=1,key=T.key(101),name='Potion',quantity=5,total=1000}}
        A.OpenSuite('My Auctions');A.RefreshSuite()
        check(not A.suite.rows[1].cells[1]:GetText():find('AuctioneerGossipIcon',1,true));eq(#T.calls(),0)
    end)
end)


local function listed(title,gross,cut)
    return title..'  '..A.PlainMoney(gross)..'   |   Est. after fee  '..A.PlainMoney(math.floor(gross*(100-cut)/100))
end
local function header(listedText,mailTitle,mail,total,totalTitle)
    return listedText..'   |   '..mailTitle..'  '..(mail and A.PlainMoney(mail) or '--')
        ..'   |   '..(totalTitle or 'Total')..'  '..(total and A.PlainMoney(total) or '--')
end
test('Selling toolbar values active remaining units using the posted ask and selected fee',function()
    fixture(function(set,reads)
        A.db.settings.cut=5
        local gear=auction(11,101,1);gear.buyoutAmount=50000
        local stack=auction(12,10940,6);stack.buyoutAmount=7200
        local bid=auction(13,102,1);bid.bidAmount=301
        local sold=auction(12,10940,4,1);sold.buyoutAmount=1200
        local expired=auction(14,101,1,0,0);expired.buyoutAmount=99999
        A.FeatureState().posts[1]={auctionID=12,key=T.key(10940),price=1200}
        set({gear,stack,bid,sold,expired});P:CaptureAuctions()
        A.OpenSuite('Selling');A.RefreshSellingDraft()
        eq(T.plain(A.suite.listedValue:GetText()),listed('Listed',57501,5))
        stack.quantity=2;stack.buyoutAmount=1200;P:CaptureAuctions()
        A.db.settings.cut=10;A.RefreshSellingDraft()
        eq(T.plain(A.suite.listedValue:GetText()),listed('Listed',52701,10))
        local before=reads();for _=1,100 do A.RefreshSellingDraft()end
        eq(reads(),before);eq(calls('search'),0);eq(calls('browse'),0)
        set({},false);P:CaptureAuctions();eq(T.plain(A.ListedAuctionsText()),listed('Listed',52701,10))
        set({});P:CaptureAuctions();eq(T.plain(A.ListedAuctionsText()),listed('Listed',0,10))
    end)
end)
test('Auctions shows the same listed value as Selling through cancellations and offline viewing',function()
    fixture(function(set,reads)
        A.db.settings.cut=5
        local first=auction(31,101,1);first.buyoutAmount=20000
        local second=auction(32,102,1);second.buyoutAmount=10000
        local sold=auction(33,101,1,1);sold.buyoutAmount=99999
        set({first,second,sold});P:CaptureAuctions()
        local before=reads()
        A.OpenSuite('My Auctions')
        local f=A.suite
        eq(T.plain(f.auctionTotals:GetText()),header(listed('Listed',30000,5),'Est. gold on the way',94999,123499))
        A.OpenSuite('Selling');eq(T.plain(f.listedValue:GetText()),listed('Listed',30000,5))
        A.OpenSuite('My Auctions');M:RemoveCancelledAuction(31);A.RefreshSuite()
        eq(T.plain(f.auctionTotals:GetText()),header(listed('Listed',10000,5),'Est. gold on the way',94999,104499))
        A.ahOpen=false;A.RefreshSuite()
        eq(T.plain(f.auctionTotals:GetText()),header(listed('Last listed',10000,5),'Last est. gold on the way',94999,104499))
        eq(reads(),before);eq(#T.calls(),0)
    end)
end)
test('listed value follows repeated posting receipts, cancellations and offline expiry',function()
    fixture(function(set)
        A.db.settings.cut=5
        local row=auction(21,101,1,0,30);row.buyoutAmount=50000
        set({row});P:CaptureAuctions()
        local post={row={key=T.key(10940)},price=1200,quantity=5,duration=1}
        A.RecordPostedAuction(post,22);A.RecordPostedAuction(post,22)
        eq(T.plain(A.ListedAuctionsText()),listed('Listed',56000,5))
        M:RemoveCancelledAuction(21);eq(T.plain(A.ListedAuctionsText()),listed('Listed',6000,5))
        A.RecordPostedAuction(post,nil);eq(T.plain(A.ListedAuctionsText()),listed('Listed (known)',6000,5))
        A.ahOpen=false;eq(T.plain(A.ListedAuctionsText()),listed('Last listed (known)',6000,5))
        T.advance(2*3600+1);eq(A.ListedAuctionsText(),'Listed value pending')
    end)
end)
test('older saved listings use exact posting IDs and distinguish unknown stack prices from zero',function()
    fixture(function(set)
        A.db.settings.cut=5
        eq(A.ListedAuctionsText(),'Listed value pending')
        A.ahOpen=false;eq(A.ListedAuctionsText(),'Visit the AH for listed value')
        local posts=A.FeatureState().posts
        posts[1]={auctionID=71,key=T.key(10940),price=1200}
        posts[2]={auctionID=72,key=T.key(102),price=50000}
        A.db.inventory[M.scope]={auctions={at=time(),listings={
            [71]={key=A.Key(T.key(10940)),quantity=3,expires=time()+30},
            [72]={key=A.Key(T.key(10940)),quantity=10,expires=time()+30}}}}
        eq(T.plain(A.ListedAuctionsText()),listed('Last listed (known)',3600,5));eq(#T.calls(),0)
        A.ahOpen=true;T.setupItem(10940,1,7,1)
        local unknown=auction(91,10940,10);unknown.buyoutAmount=1200
        set({unknown});P:CaptureAuctions();check(A.ListedAuctionsText():find('unverified',1,true))
    end)
end)

local function mailText(title,amount)
    return title..'  '..(amount and A.PlainMoney(amount) or '--')
end
local liveMail, savedMail = 'Est. gold on the way', 'Last est. gold on the way'

test('Auctions counts sold portions once and separates pending mail from unsold value',function()
    fixture(function(set,reads)
        A.db.settings.cut=5
        A.RecordTrade({kind='post',row={key=T.key(10940),name='Dust'},price=1200,quantity=13,deposit=100,duration=1},11)
        local active=auction(11,10940,6,0,900);active.buyoutAmount=1200
        local unit=auction(11,10940,2,1,90);unit.buyoutAmount=1200
        local total=auction(11,10940,3,1,120);total.buyoutAmount=3600
        local bid=auction(12,101,1,1,120);bid.bidAmount=1000;bid.buyoutAmount=5000;bid.bidder='Buyer'
        local due=auction(13,102,1,1,0);due.buyoutAmount=99999
        set({unit,active,unit,total,bid,due})
        T.event('OWNED_AUCTIONS_UPDATED');A.OpenSuite('My Auctions');local f=A.suite
        local function expect(gross,cut,mail,total)
            eq(T.plain(f.auctionTotals:GetText()),header(listed('Listed',gross,cut),liveMail,mail,total))
        end
        expect(7200,5,8930,15770)
        T.event('OWNED_AUCTIONS_UPDATED');A.RefreshSuite()
        expect(7200,5,8930,15770)
        local before=reads()
        for _=1,50 do A.RefreshSuite() end
        eq(reads(),before);eq(#T.calls(),0)
        A.db.settings.cut=10;A.RefreshSuite()
        expect(7200,10,8460,14940)
        local function advance(seconds)
            T.advance(seconds);A.eventFrame.scripts.OnUpdate(A.eventFrame,1)
        end
        advance(90);expect(7200,10,4140,10620)
        advance(30);expect(7200,10,0,6480)
        advance(780);expect(0,10,0,0)
        eq(reads(),before);eq(#T.calls(),0)
    end)
end)

test('Auctions total labels incomplete estimates and adds the independently rounded net amounts',function()
    fixture(function(set)
        A.db.settings.cut=5
        local missing='Listed  --   |   Est. after fee  --'
        A.OpenSuite('My Auctions');local f=A.suite
        eq(T.plain(f.auctionTotals:GetText()),header(missing,liveMail,nil,nil))
        local active=auction(1,101,1,0,5);active.buyoutAmount=101
        local sold=auction(2,102,1,1,10);sold.buyoutAmount=101
        local unknown=auction(3,103,1,1,15)
        set({active,sold,unknown});P:CaptureAuctions();A.RefreshSuite()
        eq(T.plain(f.auctionTotals:GetText()),header(listed('Listed',101,5),liveMail..' (known)',95,190,'Total (known)'))
        T.advance(5);A.eventFrame.scripts.OnUpdate(A.eventFrame,1)
        eq(T.plain(f.auctionTotals:GetText()),header(listed('Listed',0,5),liveMail..' (known)',95,95,'Total (known)'))
        set({auction(4,104,1),sold});P:CaptureAuctions();A.RefreshSuite()
        eq(T.plain(f.auctionTotals:GetText()),header(missing,liveMail,95,95,'Total (known)'))
        set({unknown});P:CaptureAuctions();A.RefreshSuite()
        eq(T.plain(f.auctionTotals:GetText()),header(listed('Listed',0,5),liveMail,nil,nil))
        set({});P:CaptureAuctions();A.RefreshSuite()
        eq(T.plain(f.auctionTotals:GetText()),header(listed('Listed',0,5),liveMail,0,0))
        eq(#T.calls(),0)
    end)
end)

test('mail estimates survive partial refreshes posts cancellations and reload without identifying another character',function()
    fixture(function(set)
        local sold=auction(11,101,5,1,120);sold.buyoutAmount=10000
        local bid=auction(12,102,1,1,120);bid.buyoutAmount=0;bid.bidAmount=500
        set({sold,bid});P:CaptureAuctions()
        local function expect(title,amount)eq(T.plain(A.PendingAuctionMailText()),mailText(title,amount))end
        expect(liveMail,9975)
        set({},false);P:CaptureAuctions();expect(liveMail,9975)
        set({{quantity=1}});P:CaptureAuctions();expect(liveMail,9975)
        A.RecordPostedAuction({row={key=T.key(101)},price=1000,quantity=1,duration=1},99)
        M:RemoveCancelledAuction(99);expect(liveMail,9975)
        A.ahOpen=false;A.db.inventory=A.DecodeSavedData(A.EncodeSavedData(A.db.inventory))
        expect(savedMail,9975)
        local scope=M.scope;M.scope='different character';expect(liveMail,nil);M.scope=scope
        T.advance(120);expect(savedMail,0)
        A.ahOpen=true;set({});P:CaptureAuctions();expect(liveMail,0)
        eq(#T.calls(),0)
    end)
end)

test('missing or untimed pending sale prices distinguish a known subtotal from zero and old saves from empty lists',function()
    fixture(function(set)
        A.db.inventory[M.scope]={auctions={counts={},at=time()}}
        eq(T.plain(A.PendingAuctionMailText()),mailText(liveMail,nil))
        local timed=auction(11,101,1,1,15);timed.buyoutAmount=10000
        local unknown=auction(12,102,1,1,20)
        set({unknown,timed});P:CaptureAuctions()
        eq(T.plain(A.PendingAuctionMailText()),mailText(liveMail..' (known)',9500))
        T.advance(15);eq(T.plain(A.PendingAuctionMailText()),mailText(liveMail,nil))
        T.advance(5);eq(T.plain(A.PendingAuctionMailText()),mailText(liveMail,0))
        local untimed=auction(13,103,1,1);untimed.buyoutAmount=20000
        set({untimed});P:CaptureAuctions();eq(T.plain(A.PendingAuctionMailText()),mailText(liveMail,19000))
        A.ahOpen=false;T.advance(3600);eq(T.plain(A.PendingAuctionMailText()),mailText(savedMail,nil))
        A.ahOpen=true;set({});P:CaptureAuctions();eq(T.plain(A.PendingAuctionMailText()),mailText(liveMail,0))
        eq(#T.calls(),0)
    end)
end)

local function payout(id,seconds,gross,quantity)
    local row=auction(id,101,quantity or 1,1,seconds)
    row.buyoutAmount=gross
    return row
end
local function hoverETA()
    A.OpenSuite('My Auctions')
    local button=A.suite.auctionETA
    button.scripts.OnEnter(button)
    check(button.panel:IsShown())
    return button.panel,button
end

test('auction ETA shows timed proceeds cumulatively, ages in place and never queries the AH',function()
    fixture(function(set,reads)
        T.setupItem(101,2,7,1);A.RememberResolvedName(T.key(101),'Mana Potion')
        A.db.settings.cut=5
        local active=auction(99,101,1,0,120);active.buyoutAmount=1000000
        set({payout(1,1801,40000),payout(2,900,20000),payout(3,1800,30000),
            payout(4,300,10000,4),payout(5,0,77777),active,payout(6,nil,50000)})
        P:CaptureAuctions();local before=reads()
        local p=hoverETA()
        local function expect(five,fifteen,thirty)
            for i,n in ipairs({five,fifteen,thirty})do eq(T.plain(p.amounts[i]:GetText()),A.PlainMoney(n))end
        end
        expect(9500,28500,57000)
        eq(T.plain(p.lines[1].item:GetText()),'4 × Mana Potion')
        eq(p.lines[1].wait:GetText(),'5m 00s');eq(p.lines[1].clock:GetText(),date('%H:%M:%S',time()+300))
        eq(p.lines[5].clock:GetText(),'Unknown');check(not p.lines[6]:IsShown())
        eq(select(2,A.PendingAuctionMailText()),142500)
        local schedule=A.AuctionMailSchedule()
        T.advance(1);p.scripts.OnUpdate(p,1);expect(9500,28500,95000)
        eq(p.lines[1].wait:GetText(),'4m 59s');eq(A.AuctionMailSchedule(),schedule)
        T.advance(299);p.scripts.OnUpdate(p,1);expect(0,19000,85500)
        eq(p.lines[1].wait:GetText(),'10m 00s');eq(select(2,A.PendingAuctionMailText()),133000)
        A.db.settings.cut=10;A.RefreshSuite();expect(0,18000,81000)
        eq(reads(),before);eq(#T.calls(),0);p:Hide()
    end)
end)

test('auction ETA scrolls between sales and stays open across both hover targets only',function()
    fixture(function(set)
        local sales={}
        for i=1,14 do sales[i]=payout(i,60*i,10000) end
        set(sales);P:CaptureAuctions()
        local p,b=hoverETA()
        b.scripts.OnLeave(b);T.advance(.05);p.scripts.OnUpdate(p,.05);check(p:IsShown())
        p.scripts.OnEnter(p);T.advance(.2);p.scripts.OnUpdate(p,.2);check(p:IsShown())
        p.scripts.OnMouseWheel(p,-100)
        eq(p.offset,6);eq(p.lines[8].clock:GetText(),date('%H:%M:%S',A.AuctionMailSchedule().at+840))
        p.scripts.OnLeave(p);b.scripts.OnEnter(b);T.advance(.2);p.scripts.OnUpdate(p,.2)
        check(p:IsShown());eq(p.offset,6)
        p.scripts.OnMouseWheel(p,1);eq(p.offset,5)
        b.scripts.OnLeave(b);p.scripts.OnEnter(p);p.scripts.OnLeave(p)
        T.advance(.2);p.scripts.OnUpdate(p,.2);check(not p:IsShown())
        b.scripts.OnEnter(b);eq(p.offset,0)
        p.scripts.OnMouseWheel(p,-2);set({});P:CaptureAuctions();A.RefreshSuite()
        eq(p.offset,0);check(p.empty:IsShown());check(not p.lines[1]:IsShown())
        A.OpenSuite('Selling');check(not p:IsShown())
    end)
end)

test('auction ETA keeps same-second sales separate, reconciles rounding and reads earlier saves',function()
    fixture(function(set)
        A.db.settings.cut=5
        set({payout(1,30,101),payout(1,30,101),payout(2,45,nil)})
        P:CaptureAuctions()
        A.ahOpen=false;A.db.inventory=A.DecodeSavedData(A.EncodeSavedData(A.db.inventory))
        local p=hoverETA()
        local s,live=A.AuctionMailSchedule()
        check(not live);eq(#s.rows,3);eq(s.rows[1].key.itemID,101)
        eq(s.rows[1].net+s.rows[2].net,(select(2,A.PendingAuctionMailText())))
        eq(T.plain(p.amounts[1]:GetText()),A.PlainMoney(191)..'+')
        eq(T.plain(p.lines[3].amount:GetText()),'--')
        local stock=A.db.inventory[M.scope].auctions
        stock.pendingMail={at=time(),buckets={[time()+60]={gross=1200}}}
        A.RefreshSuite();eq(p.lines[1].item:GetText(),'Saved payout')
        eq(T.plain(p.lines[1].amount:GetText()),A.PlainMoney(1140));check(not p.lines[2]:IsShown())
        stock.pendingMail={at=time(),buckets={[0]={gross=1200}}}
        A.RefreshSuite();eq(T.plain(p.amounts[1]:GetText()),'--');eq(p.lines[1].clock:GetText(),'Unknown')
        T.advance(3600);p.scripts.OnUpdate(p,1);check(p.empty:IsShown())
        stock.pendingMail=nil;A.RefreshSuite();check(p.empty:IsShown());eq(p.source:GetText(),'No auction data')
        p:Hide()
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
