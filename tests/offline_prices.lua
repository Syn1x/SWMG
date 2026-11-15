local T=...
local A,M,F,test,eq,check=T.A,T.M,T.scan,T.test,T.eq,T.check
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.db.historyInterfaces={[M.scope]=16001}
    A.ahOpen=false;if A.suite then A.suite:Hide()end
end
local function drain()for _=1,1500 do A.BackgroundTick()end end
local function archive(id,price,at,level)
    local key=T.key(id);key.itemLevel=level or 0
    T.archivePrice(nil,{key=key,checked=false,browsePrice=price,at=at});return A.LatestMarketRecord(),key
end

test('offline shared prices recover exact historical item levels without inventing current stock',function()
    reset();local at=time()-45*86400
    local old,key=archive(13444,12199,at,59);local current=archive(101,700,time(),10)
    drain();local before=A.StorageIdentity(old);local requests=#T.calls()
    local q=A.MarketEstimate(A.BasicKey(13444))
    eq(A.Key(q.key),A.Key(key));eq(q.price,12199);eq(q.at,at);eq(q.quantity,nil)
    check(q.historical and q.savedFallback and q.starting and q.stale);check(not q.ambiguous)
    eq(A.StorageIdentity(old),before);eq(A.LatestMarketRecord(),current);eq(#T.calls(),requests)
end)

test('historical estimates cannot cross a newer sold-out observation or an unpriced current row',function()
    reset();local at=time()-3600;local _,key=archive(101,700,at,10);archive(102,800,time(),10);drain()
    eq(A.MarketEstimate(key).price,700)
    T.advance(1);M:Remember(key,'Vest',nil,0);drain();check(not A.MarketEstimate(key).price)
    T.advance(1);archive(101,nil,time(),10);drain();check(not A.MarketEstimate(key).price)
    eq(#T.calls(),0)
end)

test('historical lookups retain exact variant ambiguity and never mix suffix prices',function()
    reset();archive(101,700,time()-60,10);archive(101,900,time()-30,11);archive(102,500,time(),10);drain()
    local q=A.MarketEstimate(A.BasicKey(101));check(q.ambiguous);check(not q.price)
    local key=T.key(101);key.itemLevel=10;eq(A.MarketEstimate(key).price,700)
    key.itemSuffix=42;check(not A.MarketEstimate(key).price)
end)

test('scan-only historical estimates use archive observations while live checks retain priority normally',function()
    reset();local _,key=archive(101,700,time()-60,10);archive(102,500,time(),10);drain()
    T.advance(1);M:Remember(key,'Vest',900,5);drain()
    eq(A.MarketEstimate(key).price,900);eq(A.MarketEstimate(key,true).price,700)
    eq(A.MarketEstimate(key,true).quantity,nil);eq(#T.calls(),0)
    M:Remember(T.key(103),'Live only',500,2);drain()
    check(not A.MarketEstimate(T.key(103),true).price)
end)

test('shared saved labels populate Scan with a cold AH cache without modifying archived rows',function()
    reset();local old,key=archive(101,700,time()-60,10);old.market[1].name='Mooncloth Vest'
    local current=archive(101,800,time(),10);current.market[1].name='Item 101';drain()
    local before=A.StorageIdentity(current);A.nameCache={}
    local prior=C_AuctionHouse.GetItemKeyInfo;C_AuctionHouse.GetItemKeyInfo=function()error('Offline metadata unavailable')end
    eq(A.CachedItemName(key,nil,'Item 101'),'Mooncloth Vest')
    check(A.UseLatestMarketScan());drain();A.ScanViewRows('mooncloth')
    for _=1,100 do A.ScanViewWork(A.WorkBudget(100,2),true)end
    eq(#A.ScanViewRows('mooncloth'),1);eq(A.StorageIdentity(current),before);eq(#T.calls(),0)
    C_AuctionHouse.GetItemKeyInfo=prior
end)

test('resolved item names persist independently of the client cache and expire after ninety days',function()
    reset();local row=T.setupItem(101,2,4,10);local key=row.itemKey
    F.item(101).name='Silk Vest';eq(A.ResolveName(key),'Silk Vest');check(A.db.itemNames.items[A.Key(key)])
    A.nameCache={};F.item(101).uncached=true;F.info(101,nil)
    eq(A.CachedItemName(key),'Silk Vest')
    local other=T.key(101);other.itemSuffix=9;check(not A.CachedItemName(other))
    T.advance(91*86400);A.PrunePriceHistory(true);A.nameCache={};check(not A.CachedItemName(key))
    eq(next(A.db.itemNames.items),nil);eq(#T.calls(),0)
end)

test('persisted item names reject incompatible client metadata',function()
    reset();local key=T.key(101)
    A.db.itemNames={interface=99999,locale='enUS',items={[A.Key(key)]={name='Wrong item',at=time()}}}
    check(not A.CachedItemName(key))
    A.RememberResolvedName(key,'Right item');A.nameCache={};eq(A.CachedItemName(key),'Right item')
end)

test('cold tooltip metadata does not hide AH prices and later DE details do not duplicate AH lines',function()
    reset();T.archivePrice(1000);drain();local key=T.key(101)
    local tip=T.widget();local lines={};tip.AddDoubleLine=function(_,left,right)lines[#lines+1]={left,right}end
    A.AppendValueTooltip(tip,{key=key,link='item:101'});eq(#lines,2)
    A.AppendValueTooltip(tip,{key=key,link='item:101'});eq(#lines,2)
    T.setupItem(101,2,4,10);A.AppendValueTooltip(tip,{key=key,link='item:101'});eq(#lines,3)
    A.AppendValueTooltip(tip,{key=key,link='item:101'});eq(#lines,3);eq(#T.calls(),0)
end)

test('historical references still expire at the ninety-day boundary',function()
    reset();archive(101,700,time()-89*86400,10);archive(102,800,time(),10);drain()
    eq(A.MarketEstimate(A.BasicKey(101)).price,700)
    T.advance(2*86400);A.PrunePriceHistory(true);drain();check(not A.MarketEstimate(A.BasicKey(101)).price)
end)
test('opening Shopping offline restores saved results instead of leaving one stale live item',function()
    reset();archive(101,700,time()-60,10);archive(102,800,time(),10);drain()
    A.ahOpen=true;A.OpenSuite('Shopping');drain();A.ahOpen=false
    M.view='offers';M.rows={{key=T.key(101),price=700,auctionID=123}}
    A.SelectSuiteTab('Shopping');drain();eq(M.view,'savedCatalogue');eq(#M.rows,2)
    for _,row in ipairs(M.rows)do check(not row.auctionID)end
    eq(#T.calls(),0)
end)
reset()
