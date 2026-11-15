local T=...
local A,M,S,F,test,eq,check,near=T.A,T.M,T.A.Scanner,T.scan,T.test,T.eq,T.check,T.near
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.recipeRevision=0;A.Mailbox.job=nil
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
end
local function drain()for _=1,2000 do A.BackgroundTick() end end
local function row(id,price,commodity,stack,level,suffix)
    local r=T.setupItem(id,commodity~=false and 1 or 2,commodity~=false and 7 or 4,10)
    r.minPrice,r.totalQuantity=price,500;r.itemKey.itemLevel=level or 0;r.itemKey.itemSuffix=suffix or 0
    F.item(id).maxStack=stack or (commodity~=false and 20 or 1)
    return r
end
local function recipe(id,output,mats)
    local r={id=id,itemID=output,key=T.key(output),link='item:'..output,name='Recipe '..id,output=1,ownerVerified=true,
        profession='Alchemy',reagents=mats or {{id=201,quantity=2}}}
    A.FeatureState().recipes[tostring(id)]=r;return r
end
local function seed(rows)F.start(rows or {row(101,1000),row(201,100)},'summary');drain();return A.LatestMarketRecord() end

test('crafting calculates possible profits directly from the latest summary with no AH queries',function()
    reset();local r=recipe(1,101);local source=seed();local before=A.StorageIdentity(source);local calls=#T.calls()
    A.OpenSuite('Crafting');eq(#A.suite.data,1);local q=A.suite.data[1]
    eq(q.cost,200);eq(q.proceeds,950);eq(q.profit,750);check(q.savedEstimate);eq(q.priceAt,source.market[1].seen)
    check(not A.PriceStats(T.key(101)).price);eq(#T.calls(),calls);eq(A.StorageIdentity(source),before)
    eq(A.suite.craftFind:GetText(),'Find craft profits');A.suite.craftFind.scripts.OnClick();drain();eq(#T.calls(),calls)
end)

test('saved craft math includes duplicate materials owned cost average yield and copper thresholds',function()
    reset();local r=recipe(1,101,{{id=201,quantity=1},{id=201,quantity=1}});r.output=1.5
    seed({row(101,101),row(201,50)})
    A.db.inventory[M.scope]={interface=16001,bags={at=time(),counts={[A.Key(T.key(201))]=99}}}
    local q=A.CraftQuote(r);eq(q.cost,100);eq(q.profit,43);eq(#q.missing,0)
    local batch=A.CraftQuote(r,3);eq(batch.cost,300);eq(batch.quantity,4.5);eq(batch.proceeds,431)
    A.FeatureState().filters.craftProfitOnly=true;A.FeatureState().filters.craftMinimum=44;eq(#A.CraftingRows(''),0)
    A.FeatureState().filters.craftMinimum=43;eq(#A.CraftingRows(''),1)
end)

test('a new market supersedes old profitable observations and missing outputs stay unknown',function()
    reset();local r=recipe(1,101);M:Remember(T.key(101),'Potion',9000,20);M:Remember(T.key(201),'Herb',1,20)
    T.advance(1);seed({row(101,100),row(201,100)});eq(A.CraftQuote(r).profit,-105);eq(#A.CraftingRows(''),1)
    seed({row(101,nil),row(201,100)});check(not A.CraftQuote(r).profit);check(not A.MarketEstimate(T.key(101)).price)
end)

test('newer explicit quotes override saved estimates while Find craft profits can restore scan-only values',function()
    reset();local r=recipe(1,101);seed();T.advance(1);M:Remember(T.key(101),'Potion',2000,20);drain()
    eq(A.CraftQuote(r).profit,1700);A.FindCraftProfits();eq(A.CraftQuote(r).profit,750)
    local calls=#T.calls();A.RefreshCraftPrices(r);check(M:Busy());check(not A.craftUseScanOnly);T.tick();check(#T.calls()>calls)
    M:Stop('test')
end)

test('non-commodity catalogue prices support craft estimates without inferring auction stack sizes',function()
    reset();local r=recipe(1,101);seed({row(101,1000,false),row(201,100,false,20)})
    eq(A.CraftQuote(r).profit,750);eq(A.MarketEstimate(T.key(201)).price,100)
    seed({row(101,1000,false),row(201,100)})
    local q=A.CraftQuote(r);eq(q.profit,750);check(q.starting);check(q.status:find('may be a bid',1,true))
end)
test('cold stackable material metadata cannot hide a fresh saved catalogue price',function()
    reset();local r=recipe(1,101);local source=seed({row(101,1000,false),row(201,100,false,20)})
    F.info(201,nil);F.item(201).uncached=true;local requests=#T.calls();local before=A.StorageIdentity(source)
    local q=A.CraftQuote(r);eq(q.cost,200);eq(q.profit,750)
    eq(A.MarketEstimate(T.key(201)).price,100);eq(A.StorageIdentity(source),before);eq(#T.calls(),requests)
end)

test('saved estimates keep unique levels exact and refuse ambiguous output variants',function()
    reset();local r=recipe(1,101);seed({row(101,1000,true,20,10),row(201,100,true,20,12)})
    local q=A.CraftQuote(r);eq(q.key.itemLevel,10);eq(q.materials[1].key.itemLevel,12);eq(q.profit,750)
    seed({row(101,1000,true,20,10),row(101,9000,true,20,11),row(201,100)})
    check(not A.CraftQuote(r).profit);check(A.MarketEstimate(T.key(101)).ambiguous)
end)

test('partial and old sources retain original dates and quality rules apply to every craft input',function()
    reset();local r=recipe(1,101);local source=seed();source.meta.complete=false;source.meta.status='Partial'
    local at=source.market[1].seen;T.advance(7200);local q=A.CraftQuote(r);check(q.partial);eq(q.priceAt,at)
    A.SaveQuality({maxAgeHours=0,fullScan=true,minDays=0,minSamples=0});eq(#A.CraftingRows(''),0)
    source.meta.complete=true;A.SaveQuality({maxAgeHours=1,fullScan=false,minDays=0,minSamples=0});eq(#A.CraftingRows(''),0)
end)

test('Shopping Find saved searches names IDs and links without network traffic or mutating scan rows',function()
    reset();local source=seed();F.item(101).name='Bright Potion';source.market[1].name='Bright Potion';local hash=A.StorageIdentity(source)
    local calls=#T.calls();A.OpenSuite('Shopping');drain();eq(M.view,'savedCatalogue');eq(#M.rows,2)
    for _,query in ipairs({'potion','101','item:101'}) do
        A.suite.search:SetText(query);A.suite.findSaved.scripts.OnClick();drain();eq(#M.rows,1);eq(M.rows[1].key.itemID,101)
    end
    eq(#T.calls(),calls);check(not M.rows[1].auctionID);eq(A.StorageIdentity(source),hash)
    A.SelectItemRow(M.rows[1]);eq(A.suite.buy:GetText(),'Check listings');A.suite.buy.scripts.OnClick();check(not M.pending);check(M.job and M.job.kind=='search')
end)

test('Shopping returns to refreshed saved catalogue after a newer market scan',function()
    reset();seed();A.OpenSuite('Shopping');drain();eq(#M.rows,2)
    seed({row(102,700)});local calls=#T.calls();A.OpenSuite('Shopping');drain();eq(#M.rows,3);eq(M.rows[1].key.itemID,102);eq(M.rows[1].price,700)
    for i=2,3 do check(M.rows[i].historical);eq(M.rows[i].quantity,nil)end
    eq(#T.calls(),calls)
end)

test('saved shopping lists show cached costs and restock quantities without changing configuration',function()
    reset();seed();M.listName='Default';A.db.lists.Default={{key=T.key(201),name='Herb',quantity=8,maximum=120,restock=true}}
    A.db.inventory[M.scope]={interface=16001,bags={at=time(),counts={[A.Key(T.key(201))]=3}}}
    local calls=#T.calls();local rows=A.SavedListRows();eq(rows[1].price,100);eq(rows[1].quantity,5);check(rows[1].deal)
    eq(A.db.lists.Default[1].quantity,8);check(not A.db.lists.Default[1].price);eq(#T.calls(),calls)
end)

test('selling selection uses cached prices even when legacy automatic checks were enabled',function()
    reset();seed({row(101,1000,false)});T.bag({itemID=101,hyperlink='item:101',stackCount=1})
    A.options.autoCompetitors=true;local calls=#T.calls();A.OpenSuite('Selling');A.SelectItemRow(M.bags[1])
    eq(A.suite.sellPrice:GetCopper(),1000);eq(M.bags[1].price,1000);check(not M:Busy());check(not M.pending);eq(#T.calls(),calls)
    M:SellSearch(M.bags[1]);T.tick();check(#T.calls()>calls);M:Stop('test')
end)

test('profession material sourcing and owned-material valuation use saved commodity prices',function()
    reset();seed();local calls=#T.calls();local plan=A.Profession:Source(T.key(201),3)
    eq(plan.cost,300);eq(plan.method,'Auction');check(plan.estimated);eq(#T.calls(),calls)
end)

test('deals use the latest saved catalogue even while a DE preview owns the visible snapshot',function()
    reset();local record
    for _,days in ipairs({4,3,2}) do T.archivePrice(1000,{key=T.key(201),at=time()-days*86400}) end
    record=seed({row(201,400)});A.SaveDealRule('Cheap','201',60,0,0);drain()
    A.marketSnapshot={};local calls=#T.calls();local rows=A.FindDeals();drain();rows=A.FindDeals()
    eq(#rows,1);eq(rows[1].price,400);eq(rows[1].discount,60);eq(#T.calls(),calls);eq(A.LatestMarketRecord(),record)
end)

test('large shared catalogue indexes yield and cancel cleanly on a newer market',function()
    reset();local rows={};for id=1,4000 do rows[id]=row(20000+id,100) end
    F.start(rows,'summary');local cache=A.SavedMarketIndex();check(not cache.ready);local calls=#T.calls()
    local r=recipe(1,20001);A.RefreshCraftPrices(r);check(not M:Busy());eq(#T.calls(),calls)
    A.SavedMarketWork(A.WorkBudget(10,2));check(cache.index<=11);eq(#T.calls(),calls)
    F.start({row(101,200)},'summary');drain();check(A.SavedMarketIndex().source~=cache.source);eq(#A.SavedMarketRows(),1)
end)

test('viewing every auction tab and profession page never sends a price query',function()
    reset();recipe(1,101);seed();A.options.autoCompetitors=true;local calls=#T.calls()
    for _,tab in ipairs({'Home','Scan','Shopping','Selling','My Auctions','Disenchant','Materials','History','Deals','Crafting','Ledger','Settings','Workbench','SellQueue'}) do
        A.OpenSuite(tab);drain();A.RefreshSuite();eq(#T.calls(),calls,tab)
    end
    for _,page in ipairs({'Recipes','Queue','Materials','Restock','Cooldowns','Leveling','Sales','Groups','Transfers','Services','Gathering'}) do
        A.OpenProfessions(page);eq(A.professionPanel.page,page);A.RefreshProfessions();drain();eq(#T.calls(),calls,page)
    end
end)

test('Update market is the explicit shared full-scan action and offline crafting still works away from AH',function()
    reset();recipe(1,101);seed();A.OpenSuite('Crafting');local calls=#T.calls()
    A.ahOpen=false;A.RefreshSuite();check(not A.suite.updateMarket.enabled);check(not A.suite.craftPriceAll.enabled)
    A.suite.craftFind.scripts.OnClick();eq(#A.suite.data,1);eq(#T.calls(),calls)
    A.ahOpen=true;A.RefreshSuite();A.suite.updateMarket.scripts.OnClick();check(S:Busy());eq(S.run.method,'summary');eq(A.suite.tab,'Scan')
    T.tick();eq(T.calls()[#T.calls()].name,'browse');S:Stop('test')
end)

test('wrong-interface and expired sources are not used for saved-market calculations',function()
    reset();local r=recipe(1,101);local source=seed();source.interface=99999;check(not A.LatestMarketRecord());check(not A.CraftQuote(r).profit)
    source.interface=16001;T.advance(91*86400);check(not A.LatestMarketRecord());check(not A.CraftQuote(r).profit)
end)

test('same-second explicit quotes win only over the market that preceded the check, including sold-out gaps',function()
    reset();local r=recipe(1,101);local clock=time;local stamp=time();time=function()return stamp end
    local source=seed();M:Remember(T.key(101),'Potion',2000,20);drain();eq(A.CraftQuote(r).profit,1700)
    local nextSource=seed({row(101,500),row(201,100)});check(nextSource.id~=source.id);eq(A.CraftQuote(r).profit,275)
    M:Remember(T.key(101),'Potion',nil,0);drain();check(not A.CraftQuote(r).profit)
    time=clock
end)

test('selected recipe checks resolve exact saved keys and failed checks never present old profit as refreshed',function()
    reset();local r=recipe(1,101,{{id=201,quantity=1},{id=201,quantity=1}})
    seed({row(101,1000,true,20,10),row(201,100,true,20,12)})
    A.RefreshCraftPrices(r);eq(#M.sequence.entries,2);eq(M.sequence.entries[1].itemLevel,10);eq(M.sequence.entries[2].itemLevel,12)
    check(not A.CraftQuote(r).profit);T.tick();M:Fail('Unavailable');M:Stop('test')
    check(not A.CraftQuote(r).profit);check(A.CraftQuote(r).status:find('incomplete',1,true))
    A.FindCraftProfits();eq(A.CraftQuote(r).profit,750)
end)

test('repost selection is local and the shared refresh button follows AH and busy state on dashboard pages',function()
    reset();seed({row(101,1000,false)});T.bag({itemID=101,hyperlink='item:101',stackCount=1})
    local q=A.RepostQueue();q[1]={id=1,key=T.key(101),stage='Ready to repost',remaining=1,collected=1}
    local calls=#T.calls();check(A.SelectRepost(1));check(not M:Busy());eq(#T.calls(),calls)
    A.OpenSuite('Home');A.ahOpen=false;A.RefreshSuite();check(not A.suite.updateMarket.enabled)
    A.ahOpen=true;A.RefreshSuite();check(A.suite.updateMarket.enabled)
end)

test('DE tooltip materials use the latest saved catalogue without first opening or refreshing DE',function()
    reset();seed({row(101,1000,false),row(10940,1000),row(10938,4000)})
    check(not next(A.prices));local calls=#T.calls();local value=A.CompareItem({key=T.key(101),item=A.ReadItem('item:101',101)})
    eq(value.de,2052);eq(#T.calls(),calls);check(not next(A.prices));check(not S:Busy())
end)
