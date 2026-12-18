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

test('neutral AH detects known auctioneers and towns without using a stale target',function()
    reset()
    local guid,sub,unitName,map=UnitGUID,GetSubZoneText,UnitName,C_Map
    local npc,location
    UnitGUID=function(unit) if unit=="npc" then return npc elseif unit=="target" then return "Creature-0-0-0-0-8661-1" end end
    UnitName=function() end
    GetSubZoneText=function() return location end
    C_Map=nil
    check(not A.DetectNeutralHouse())
    for _,id in ipairs({8661,9857,9858,15677,15681,258878}) do
        npc="Creature-0-3319-0-100-"..id.."-ABCD"
        check(A.DetectNeutralHouse())
    end
    npc=nil
    for _,town in ipairs({"Gadgetzan","Everlook","Booty Bay"}) do location=town;check(A.DetectNeutralHouse()) end
    location="Stormwind City";check(not A.DetectNeutralHouse())
    C_Map={GetBestMapForUnit=function() return 1433 end,GetPlayerMapPosition=function()return {x=.097,y=.72}end}
    check(A.DetectNeutralHouse())
    C_Map.GetPlayerMapPosition=function()return {x=.7,y=.72}end
    check(not A.DetectNeutralHouse())
    UnitGUID,GetSubZoneText,UnitName,C_Map=guid,sub,unitName,map
end)

test('neutral scans, live prices, tiers and charts stay separate while tooltips keep faction prices',function()
    reset()
    local key,scope,features=T.key(101),M.scope,A.FeatureState()
    local function depth(price)
        A.RememberDepth({seen=time(),key=key,commodity=true,rows={{quantity=3,available=3,price=price}}})
    end
    local faction=seed()
    M:Remember(key,"Potion",950,3); depth(950)
    local old=M.history
    local tip=A.AuctionTooltipLines({key=key,quantity=2})
    eq(tip[1][2],A.Money(950))
    local sub=GetSubZoneText
    T.event("AUCTION_HOUSE_CLOSED")
    GetSubZoneText=function() return "Gadgetzan" end
    T.event("AUCTION_HOUSE_SHOW")
    GetSubZoneText=sub
    local neutral=A.PriceScope()
    check(neutral~=scope);eq(M.scope,scope);eq(A.FeatureState(),features)
    eq(A.LatestMarketRecord(),nil);check(not A.MarketEstimate(key).price);eq(M:ShoppingDepth(key),nil)
    eq(A.AuctionTooltipLines({key=key})[1][2],tip[1][2])
    local rec=seed({row(101,8800),row(201,2200),row(202,7444)})
    eq(rec.ownerScope,neutral);eq(rec.id,faction.id);eq(#A.SharedArchive().scans,1)
    eq(A.MarketEstimate(key).price,8800)
    M:Remember(key,"Potion",8700,3);depth(8700)
    eq(A.MarketEstimate(key).price,8700);eq(M:ShoppingDepth(key).levels[1].price,8700)
    eq(A.EstimateLines({key=key,quantity=2})[2][2],tip[2][2])
    eq(A.AuctionTooltipLines({key=T.key(202)})[1][2],"No recorded price")
    local ok=pcall(A.WithFactionPrices,function() error("test") end)
    check(not ok);eq(A.PriceScope(),neutral);eq(M.history,A.db.history[neutral])
    eq(A.db.scans[neutral].archiveID,rec.id)
    T.event("AUCTION_HOUSE_CLOSED")
    eq(A.PriceScope(),scope);eq(M.history,old);eq(A.LatestMarketRecord(),faction)
    eq(A.MarketEstimate(key).price,950);eq(M:ShoppingDepth(key).levels[1].price,950)
    check(not A.MarketEstimate(T.key(202)).price)
    eq(#A.SharedArchive().scans,1)
    check(A.SelectAuctionHouse(true));drain()
    eq(A.LatestMarketRecord(),rec);eq(A.MarketEstimate(key).price,8700)
    check(A.SelectAuctionHouse(false))
end)

local goldCoin="|TInterface\\MoneyFrame\\UI-GoldIcon:14:14:0:0|t "
local silverCoin="|TInterface\\MoneyFrame\\UI-SilverIcon:14:14:0:0|t "
test('house selector keeps neutral listings distinct and invalidates the previous selling price',function()
    reset();T.setupItem(101,1,7,10)
    local key=T.key(101)
    local listing={row={key=key},quantity=4,price=100,duration=1}
    A.RecordPostedAuction(listing,111)
    A.OpenSuite("Selling")
    local f=A.suite
    A.OpenSuite("My Auctions")
    eq(f.house:GetParent(),f.panels["My Auctions"])
    eq(T.plain(f.house:GetText()),"AH")
    f.selected=listing.row;M.sellResult={key=key,minimum=100};f.sellPrice:SetCopper(99)
    f.house.scripts.OnClick()
    eq(A.actionMenu.panel.point[1],"TOPRIGHT");eq(A.actionMenu.panel.point[2],f.house)
    T.choose("Neutral AH")
    eq(T.plain(f.house:GetText()),"NH");eq(M.sellResult,nil);eq(f.selected,nil)
    eq(A.CraftAuctionCount(listing.row),0)
    listing.quantity,listing.price=7,2300
    A.RecordPostedAuction(listing,222)
    eq(A.CraftAuctionCount(listing.row),7)
    eq(T.plain(A.SellingHouseLabel(listing.row,"Potion")),goldCoin.."~4  "..silverCoin.."~7  Potion")
    eq(A.SellingHouseLabel({key=T.key(102)},"Other"),"Other")
    M.pending={state="waiting"};check(not A.SelectAuctionHouse(false));check(M.neutralScope);M.pending=nil
    f.house.scripts.OnClick();T.choose("Faction AH")
    eq(A.CraftAuctionCount(listing.row),4)
    eq(select(2,A.ListedAuctionsText()),380)
    T.advance(7201);eq(A.SellingHouseLabel(listing.row,"Potion"),"Potion")
end)

test('Selling shows one silver coin count for neutral-only stock and preserves the colored item name',function()
    reset();check(A.SelectAuctionHouse(true))
    local row={key=T.key(101)}
    local name="|cff1eff00Potion|r"
    A.RecordPostedAuction({row=row,quantity=1,price=100,duration=1},232)
    eq(A.SellingHouseLabel(row,name),silverCoin.."|cff"..A.CoinColors.s.."~1|r  "..name)
    local variant=T.key(101);variant.itemSuffix=4
    eq(A.SellingHouseLabel({key=variant},name),name)
    A.ForgetAuctionStock(232)
    eq(A.SellingHouseLabel(row,name),name)
end)

test('neutral and faction scans retain independent daily averages and last five full scans after saving',function()
    reset()
    local function fill(scope,price)
        local archive=A.InitScanArchive(scope)
        for i=1,7 do
            local at=math.floor(time()/86400)*86400-86400+i
            archive.scans[i]={id=i,interface=16001,ownerScope=scope,
                meta={completedAt=at,startedAt=at,status="Complete",complete=true,fullMarket=true},
                market={{key=T.key(101),name="Potion",seen=at,checked=true,quantity=1,price=price+2*i}},
                offers={},prices={}}
        end
        archive.nextID=8
        A.db.scans[scope]={schema=2,interface=16001,archiveID=7}
    end
    fill(M.scope,100);fill(A.NeutralPriceScope(M.scope),5000)
    A.archiveRevision=A.archiveRevision+1
    A.RequestHistoryRetention()
    for _=1,100 do A.HistoryRetentionWork(A.WorkBudget(40,100)) end
    check(not A.retentionJob)
    local saved=A.DecodeSavedData(A.EncodeSavedData(A.db))
    A.db=saved;M:Init();A.InitFeatures();A.archiveIndex=nil
    for _,neutral in ipairs({false,true}) do
        check(A.SelectAuctionHouse(neutral));drain()
        local points=A.PriceHistory(T.key(101),90*86400,"unit",true)
        eq(#points,6);check(points[1].daily);eq(points[1].samples,2)
        eq(points[1].price,neutral and 5003 or 103)
        eq(A.MarketEstimate(T.key(101)).price,neutral and 5014 or 114)
        for i=2,6 do check(not points[i].daily) end
    end
    check(A.SelectAuctionHouse(false))
end)

test('neutral post receipt arriving after AH close stays with its original house',function()
    reset();check(A.SelectAuctionHouse(true))
    local key=T.key(101)
    local p={kind="post",state="waiting",quantity=3,price=540,deposit=2,duration=1,
        row={key=key,name="Potion",quantity=3,itemID=101,bag=0,slot=1}}
    M.pending=p
    T.event("AUCTION_HOUSE_CLOSED")
    eq(M.deferredHouse,false);check(M.neutralScope)
    M:CompleteTrade(p,"AUCTION_HOUSE_AUCTION_CREATED",false,1700)
    A.eventFrame.scripts.OnUpdate(A.eventFrame,.12)
    eq(A.PriceScope(),M.scope);eq(A.CraftAuctionCount(p.row),0)
    eq(A.db.inventory[M.scope].neutralAuctions.listings[1700].quantity,3)
    eq(A.FeatureState().posts[1].neutral,true)
end)

test('neutral AH keeps cold faction tooltip lookups and SW Farm on faction prices',function()
    reset()
    local rows={}
    for id=101,461 do rows[#rows+1]=row(id,500) end
    seed(rows);A.savedMarketIndex,A.archiveIndex=nil,nil
    check(A.SelectAuctionHouse(true))
    seed({row(101,8500)})
    A.AuctionTooltipLines({key=T.key(101)})
    for i=1,16 do A.FactionLookupTick() end
    local tip=A.AuctionTooltipLines({key=T.key(101)})
    check(tip[1][2]:find(A.Money(500),1,true),tip[1][2])
    eq(SWMG_GetLootUnitValue("item:101"),500)
    eq(A.MarketEstimate(T.key(101)).price,8500)
    check(A.SelectAuctionHouse(false))
end)

test('neutral and faction posts of one potion keep separate stock even in mixed owned results',function()
    reset()
    local key=T.key(101)
    local function post(id,qty,price)
        A.RecordTrade({kind="post",row={key=key,name="Potion"},quantity=qty,price=price,duration=1,deposit=1},id)
        return {auctionID=id,itemKey=key,quantity=qty,buyoutAmount=price*qty,status=0,timeLeftSeconds=120}
    end
    local one=post(721,2,100)
    check(A.SelectAuctionHouse(true))
    local two=post(722,4,3000)
    local api=C_AuctionHouse
    local count,read,full=api.GetNumOwnedAuctions,api.GetOwnedAuctionInfo,api.HasFullOwnedAuctionResults
    api.GetNumOwnedAuctions=function()return 2 end
    api.GetOwnedAuctionInfo=function(i)return i==1 and one or two end
    api.HasFullOwnedAuctionResults=function()return true end
    A.Profession:CaptureAuctions()
    eq(A.CraftAuctionCount({key=key}),4)
    eq(T.plain(A.SellingHouseLabel({key=key},"Potion")),goldCoin.."~2  "..silverCoin.."4  Potion")
    M:RemoveCancelledAuction(722);check(M:IsCancelledAuction(722));eq(A.CraftAuctionCount({key=key}),0)
    check(A.SelectAuctionHouse(false));check(not M:IsCancelledAuction(722))
    A.Profession:CaptureAuctions()
    eq(A.CraftAuctionCount({key=key}),2)
    eq(T.plain(A.SellingHouseLabel({key=key},"Potion")),goldCoin.."2  Potion")
    api.GetNumOwnedAuctions,api.GetOwnedAuctionInfo,api.HasFullOwnedAuctionResults=count,read,full
end)

test('neutral AH shares compatible alt prices without crossing realms, client versions or faction history',function()
    reset()
    local k=T.key(101)
    local function alt(scope,price,version)
        A.db.historyInterfaces[scope]=version
        A.db.history[scope]={[A.Key(k)]={key=k,name="Potion",price=price,quantity=4,seen=time(),
            points={{at=time(),price=price,quantity=4}}}}
    end
    local realm=M.scope:match("^(.-/.-)/")
    alt(realm.."/Neutral/Player-Other",1900,16001)
    alt(realm.."/Neutral/Player-OldBuild",3333,99999)
    alt("1/OtherRealm/Neutral/Player-Other",4444,16001)
    check(not A.MarketEstimate(k).price)
    check(A.SelectAuctionHouse(true))
    eq(#A.LiveHistorySources(),2);eq(A.MarketEstimate(k).price,1900)
    check(A.SelectAuctionHouse(false));check(not A.MarketEstimate(k).price)
end)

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

test('Shopping Search searches names IDs and links without network traffic or mutating scan rows',function()
    reset();local source=seed();F.item(101).name='Bright Potion';source.market[1].name='Bright Potion';local hash=A.StorageIdentity(source)
    local calls=#T.calls();A.OpenSuite('Shopping');drain();eq(M.view,'savedCatalogue');eq(#M.rows,2)
    for _,query in ipairs({'potion','101','item:101'}) do
        A.suite.search:SetText(query);A.suite.findSaved.scripts.OnClick();drain();eq(#M.rows,1);eq(M.rows[1].key.itemID,101)
    end
    eq(#T.calls(),calls);check(not M.rows[1].auctionID);eq(A.StorageIdentity(source),hash)
    check(not A.suite.buy:IsShown());A.suite.rows[1].scripts.OnClick(A.suite.rows[1]);check(not M.pending);check(M.job and M.job.kind=='search')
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
    for _,tab in ipairs({'Home','Scan','Shopping','Selling','My Auctions','Disenchant','Materials','History','Deals','Crafting','Ledger','Settings','Workbench'}) do
        A.OpenSuite(tab);drain();A.RefreshSuite();eq(#T.calls(),calls,tab)
    end
    for _,page in ipairs({'Recipes','Restock','Cooldowns','Leveling','Sales','Groups','Services','Gathering'}) do
        A.OpenProfessions(page);eq(A.professionPanel.page,page);A.RefreshProfessions();drain();eq(#T.calls(),calls,page)
    end
end)

test('Update market is the explicit shared full-scan action and offline crafting still works away from AH',function()
    reset();recipe(1,101);seed();A.OpenSuite('Crafting');local calls=#T.calls()
    A.ahOpen=false;A.RefreshSuite();check(not A.suite.updateMarket.enabled);check(not A.suite.craftPriceAll.enabled)
    A.suite.craftFind.scripts.OnClick();eq(#A.suite.data,1);eq(#T.calls(),calls)
    A.ahOpen=true;A.RefreshSuite();A.suite.updateMarket.scripts.OnClick();check(S:Busy());eq(S.run.method,'summary');eq(A.suite.tab,'Crafting')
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

test('the shared refresh button follows AH and busy state on dashboard pages',function()
    reset();seed({row(101,1000,false)});T.bag({itemID=101,hyperlink='item:101',stackCount=1})
    A.OpenSuite('Home');A.ahOpen=false;A.RefreshSuite();check(not A.suite.updateMarket.enabled)
    A.ahOpen=true;A.RefreshSuite();check(A.suite.updateMarket.enabled)
end)

test('DE tooltip materials use the latest saved catalogue without first opening or refreshing DE',function()
    reset();seed({row(101,1000,false),row(10940,1000),row(10938,4000)})
    check(not next(A.prices));local calls=#T.calls();local value=A.CompareItem({key=T.key(101),item=A.ReadItem('item:101',101)})
    eq(value.de,2052);eq(#T.calls(),calls);check(not next(A.prices));check(not S:Busy())
end)
