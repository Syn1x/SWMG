local T=...
local A,M,P,F=T.A,T.M,T.A.Profession,T.scan
local test,eq,check=T.test,T.eq,T.check
local AH=C_AuctionHouse
local original=AH.SearchForItemKeys
local requests
local function reset(grouped)
    T.reset();T.bag(nil);A.Mailbox.job=nil;A.CloseActionMenu()
    M.history={};A.db.history={[M.scope]=M.history};P.importJob=nil
    A.OpenSuite('Home');requests={}
    AH.SearchForItemKeys=function(keys)
        local copy={};for _,k in ipairs(keys) do copy[#copy+1]=M.CopyKey(k) end
        requests[#requests+1]=copy
    end
    if grouped==false then AH.SearchForItemKeys=nil end
end
local function item(id,commodity,price)
    local r=T.setupItem(id,commodity and 1 or 2,commodity and 7 or 4,10)
    F.item(id).maxStack=commodity and 200 or 1
    r.minPrice,r.totalQuantity=price or 100,20
    return r
end
local function drain() for _=1,100 do A.BackgroundTick() end end
local function seed(rows)
    F.start(rows,'summary');drain();return A.LatestMarketRecord()
end
local function begin(rows,label)
    local context=A.ListRefreshContext
    A.ListRefreshContext=function()return {rows=rows,label=label or 'Test',count=#rows} end
    local ok=A.RefreshCurrentList();A.ListRefreshContext=context;check(ok);return M.sequence
end
local function run(answer,detail)
    for i=1,2000 do
        A.BackgroundTick();T.tick()
        local j=M.job
        if j and j.waiting then
            if j.kind=='listBrowse' then
                local rows=answer and answer(requests[#requests],#requests) or nil
                if not rows then rows={};for _,k in ipairs(requests[#requests]) do
                    rows[#rows+1]={itemKey=k,minPrice=k.itemID+100,totalQuantity=12}
                end end
                F.browse(rows,true);T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
            elseif j.kind=='search' then
                F.listings(j.key.itemID,detail and detail(j.key) or j.commodity and {{unitPrice=321,quantity=8}}
                    or {{auctionID=1,quantity=1,buyoutAmount=654,itemLink='item:'..j.key.itemID}},j.commodity,true)
                T.event(j.commodity and 'COMMODITY_SEARCH_RESULTS_UPDATED' or 'ITEM_SEARCH_RESULTS_UPDATED',j.commodity and j.key.itemID or j.key)
            end
        end
        if not M:Busy() then drain();return end
    end
    error('List refresh did not finish')
end
local function ids()
    local set={};for _,group in ipairs(requests) do for _,k in ipairs(group) do set[k.itemID]=true end end
    return set
end

local function searchEnchants(view,text)
    view.search:SetText(text);view.search.scripts.OnTextChanged(view.search)
end
test('enchant lookup uses the unlearned service catalogue and prices each material offline',function()
    reset();A.BuiltinRecipes=T.builtinRecipes;A.ahOpen=false;A.WindowState('auction').detached=true
    A.OpenSuite('Enchant value');local v=A.suite.enchantValue
    searchEnchants(v,'');check(#v.results>=170)
    v.next.scripts.OnClick();check(v.offset>0)
    v.rows[2].scripts.OnClick(v.rows[2]);eq(v.title:GetText(),v.rows[2].recipe.name)
    A.SetCanvasHeight(A.suite,741);eq(v.visibleRows,v.baseRows+3);A.SetCanvasHeight(A.suite,660)
    item(14344,true);item(12811,true)
    M:Remember(T.key(14344),'Large Brilliant Shard',2500,20)
    searchEnchants(v,'crUsader weapon');eq(#v.results,1);eq(v.offset,0)
    eq(v.selected.id,20034);eq(v.title:GetText(),'Enchant Weapon - Crusader')
    eq(T.plain(v.total:GetText()),'Unknown')
    check(v.priceNote:GetText():find('one material',1,true))
    local function row(id)
        for _,r in ipairs(v.materialRows) do
            if r:IsShown() and T.plain(r.name:GetText())==id then return r end
        end
    end
    eq(row('Large Brilliant Shard').quantity:GetText(),'4');eq(row('Righteous Orb').quantity:GetText(),'2')
    eq(T.plain(row('Righteous Orb').unit:GetText()),'Unpriced')
    M:Remember(T.key(12811),'Righteous Orb',12500,12);A.RefreshSuite()
    eq(T.plain(v.total:GetText()),T.plain(A.Money(35000)))
    eq(T.plain(row('Large Brilliant Shard').cost:GetText()),T.plain(A.Money(10000)))
    searchEnchants(v,'20034');eq(v.selected.id,20034)
    searchEnchants(v,'wizard oil');eq(#v.results,0);check(v.empty:IsShown());check(not v.details:IsShown())
    check(not A.ListRefreshContext());eq(#requests,0);eq(#T.calls(),0)
    A.ahOpen=true;A.SetSuiteDetached(false)
end)
test('enchant refresh batches only the distinct reagents for matches and updates the selected value',function()
    reset();A.BuiltinRecipes={Enchanting={
        {s=5001,n='Enchant Bracer - Test',r={{201,2,'Dust'},{202,1,'Shard'}}},
        {s=5002,n='Enchant Gloves - Test',r={{201,1,'Dust'}}},
        {s=5003,n='Enchant Boots - Speed',r={{203,1,'Essence'}}}}}
    item(201,true);item(202,true);item(203,true)
    A.OpenSuite('Enchant value');local v=A.suite.enchantValue;searchEnchants(v,'test')
    eq(#v.results,2);eq(#A.ListRefreshContext().rows,2);eq(#requests,0)
    check(A.RefreshCurrentList());run()
    eq(#requests,1);eq(#requests[1],2);check(ids()[201] and ids()[202] and not ids()[203])
    eq(A.suite.tab,'Enchant value');eq(v.selected.id,5001)
    eq(T.plain(v.total:GetText()),T.plain(A.Money(2*301+302)))
end)

test('list refresh batches every filtered row including offscreen items and never starts a full market scan',function()
    reset();local rows={};for id=1,125 do item(id,true);rows[#rows+1]={key=T.key(id)} end
    local calls=#T.calls();begin(rows);check(not A.Scanner:Busy());run()
    eq(#requests,3);eq(#requests[1],50);eq(#requests[2],50);eq(#requests[3],25)
    eq(#T.calls(),calls);eq(A.suite.tab,'Home');eq(A.MarketEstimate(T.key(125)).price,225)
    check(A.listRefreshStatus.text:find('125 prices updated',1,true))
end)
test('Shopping sorts by the listed buyout, keeps bids separate and retains both prices offline',function()
    reset();seed({item(11,false,16),item(22,true,139),item(33,false,1)})
    A.FeatureState().sorts.Shopping=nil
    A.OpenSuite('Shopping');drain();A.RefreshSuite()
    local rows=A.suite.data
    eq(rows[1].key.itemID,22);eq(rows[1].shoppingBuyout,139)
    eq(rows[2].shoppingBuyout,nil);eq(rows[3].shoppingBuyout,nil)
    T.advance(2);check(A.RefreshCurrentList())
    local detailed={}
    run(function(keys)
        eq(#keys,1);eq(keys[1].itemID,22)
        return {{itemKey=keys[1],minPrice=139,totalQuantity=7}}
    end,function(key)
        detailed[key.itemID]=true
        local auctions={{auctionID=1,quantity=1,bidAmount=7,minBid=3,buyoutAmount=0}}
        if key.itemID==11 then
            auctions[2]={auctionID=2,quantity=60,minBid=11,buyoutAmount=30}
            auctions[3]={auctionID=3,quantity=1,minBid=12,buyoutAmount=20}
        end
        return auctions
    end)
    check(detailed[11] and detailed[33]);eq(#requests,1)
    local function compare()
        A.RefreshSuite();rows=A.suite.data
        eq(rows[1].key.itemID,11);eq(rows[2].key.itemID,22);eq(rows[3].key.itemID,33)
        eq(rows[1].shoppingBid,7);eq(rows[1].shoppingBuyout,20);eq(rows[1].price,0.5)
        local cells=A.suite.rows[1].cells
        eq(T.plain(cells[3]:GetText()),T.plain(A.Money(7)));eq(T.plain(cells[4]:GetText()),T.plain(A.Money(20)))
        eq(rows[2].shoppingBid,nil);eq(rows[2].shoppingBuyout,139)
        eq(rows[3].shoppingBid,7);eq(rows[3].shoppingBuyout,nil);eq(rows[3].quantity,1)
    end
    compare()
    A.ahOpen=false;local calls=#T.calls();M:BrowseSaved('');drain();compare();eq(#T.calls(),calls)
    A.suite.headerButtons[4].scripts.OnClick();eq(A.suite.data[1].key.itemID,22);eq(A.suite.data[3].key.itemID,33)
    A.ahOpen=true;T.advance(2);seed({item(11,false,25)})
    M:BrowseSaved('11');drain();eq(M.rows[1].shoppingBid,7);eq(M.rows[1].shoppingBuyout,20)
    T.advance(2);M:Remember(T.key(11),'Sold out',nil,0)
    M:BrowseSaved('11');drain();eq(M.rows[1].shoppingBuyout,nil);eq(M.rows[1].shoppingBid,nil)
end)
test('older Shopping books recover the lowest exact auction buyout without inventing a bid',function()
    reset();seed({item(211780,false,16)})
    local key=T.key(211780)
    A.FeatureState().depth[A.Key(key)]={at=time(),commodity=false,levels={{quantity=60,price=.5}},
        lots={{quantity=60,price=.5,total=30},{quantity=1,price=20,total=20}}}
    A.OpenSuite('Shopping');A.ahOpen=false;local calls=#T.calls();M:BrowseSaved('211780');drain();A.RefreshSuite()
    local row=A.suite.data[1]
    eq(row.key.itemID,211780);eq(row.shoppingBid,nil);eq(row.shoppingBuyout,20)
    eq(M:SavedListingResult(row).listingBuyout,20);eq(#T.calls(),calls)
    A.SelectItemRow(row);A.RefreshSuite()
    eq(T.plain(A.suite.itemPane.shoppingCard.buyout.value:GetText()),T.plain(A.Money(20)))
end)
test('list refresh scopes recipe outputs reagents DE materials and learning scrolls without hidden recipes',function()
    reset();for id=101,110 do item(id,true) end
    local r={itemID=101,reagents={{id=102},{id=103},{id=102}}}
    begin({{recipe=r,learnItemID=104,breakdown={{id=105}}},{recipe={itemID=106,reagents={{id=103}}}}},'Crafting');run()
    local set=ids();for id=101,106 do check(set[id],id) end;check(not set[107]);eq(#requests,1);eq(#requests[1],6)
end)
test('120 non-commodity outputs and five shared ingredients use three batches with pooled misses',function()
    reset()
    local recipes={}
    for id=301,305 do item(id,true) end
    for id=1001,1120 do
        item(id,false)
        recipes[#recipes+1]={recipe={itemID=id,reagents={{id=301},{id=302},{id=303},{id=304},{id=305}}}}
    end
    local s=begin(recipes,'Crafting')
    local once,missing={},{}
    run(function(keys,round)
        eq(#keys,({50,50,25,3})[round])
        local rows={}
        for i,k in ipairs(keys) do
            if round<4 then check(not once[k.itemID]);once[k.itemID]=true
            else check(missing[k.itemID]) end
            if round<4 and i==1 then missing[k.itemID]=true
            else rows[#rows+1]={itemKey=k,minPrice=99,totalQuantity=8} end
        end
        return rows
    end,function()error('Unexpected individual search')end)
    eq(#requests,4);eq(s.done,125);eq(s.updated,125);eq(s.missing,0)
    for id=301,305 do eq(A.MarketEstimate(T.key(id)).price,99) end
    eq(A.HistorySummary(T.key(1001)).last.basis,'starting');check(not A.Scanner:Busy() and not M.pending)
end)
test('recipe lists without grouped search read the catalogue once and publish only matching items',function()
    reset(false)
    local source=seed({item(201,true,30),item(202,true,50)})
    local recipes,rows={},{}
    for id=1001,1060 do
        local raw=item(id,false,200);rows[#rows+1]=raw
        recipes[#recipes+1]={recipe={itemID=id,reagents={{id=201},{id=202}}}}
    end
    rows[#rows+1]=item(201,true,45)
    rows[#rows+1]=item(300,true,900)
    rows[#rows+1]=rows[1]
    local prior=#T.calls();local s=begin(recipes,'Crafting')
    for _=1,50 do A.BackgroundTick();T.tick();if M.job and M.job.waiting then break end end
    check(M.job and M.job.kind=='listBrowse' and M.job.waiting)
    F.browse({rows[1]},false);T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
    check(not M.history[A.Key(rows[1].itemKey)]);T.tick()
    T.tick(1);check(A.listRefreshStatus.text:find('listings received: 1',1,true))
    F.browse(rows,true);T.event('AUCTION_HOUSE_BROWSE_RESULTS_ADDED');run()
    local counts={}
    for i=prior+1,#T.calls() do local n=T.calls()[i].name;counts[n]=(counts[n] or 0)+1 end
    eq(counts.browse,1);eq(counts.moreBrowse,1);check(not counts.search)
    eq(s.done,62);eq(s.updated,61);eq(s.missing,1)
    eq(A.MarketEstimate(T.key(201)).price,45);eq(A.MarketEstimate(T.key(202)).price,50)
    check(not M.history[A.Key(T.key(300))]);eq(#M.history[A.Key(T.key(1001))].points,1)
    eq(A.LatestMarketRecord(),source);check(not A.Scanner:Busy() and not M.pending)
end)
test('Alchemy Profitable refresh prices 117 distinct outputs and ingredients in three visible batches',function()
    reset()
    local recipes,prices={},{}
    for i=1,47 do prices[#prices+1]=item(2000+i,true,100) end
    for i=1,70 do
        local output,herb=1000+i,2001+(i-1)%47
        recipes[i]={s=3000+i,i=output,n='Test potion '..i,c=1,q=1,req=1,r={{herb,2,'Herb'}}}
        prices[#prices+1]=item(output,true,1000)
    end
    seed(prices);A.BuiltinRecipes={Alchemy=recipes}
    local filters=A.FeatureState().filters
    filters.craftAccess,filters.craftProfession,filters.craftProfitOnly='All recipes','Alchemy',true
    A.OpenSuite('Crafting');drain();A.RefreshSuite()
    local calls=#T.calls()
    A.suite.refreshList.scripts.OnClick()
    local s=M.sequence
    local seen={}
    run(function(keys,batch)
        eq(#keys,({50,50,17})[batch]);eq(s.total,117);eq(s.done,(batch-1)*50)
        local rows={}
        for _,key in ipairs(keys) do
            check(not seen[key.itemID]);seen[key.itemID]=true
            rows[#rows+1]={itemKey=key,minPrice=key.itemID<2000 and 1500 or 155,totalQuantity=12}
        end
        return rows
    end,function()error('Unexpected individual Alchemy search')end)
    eq(#requests,3);eq(#T.calls(),calls);eq(s.done,117);eq(s.updated,117)
    eq(A.listRefreshStatus.text,'Crafting: List updated')
    for id=2001,2047 do eq(A.MarketEstimate(T.key(id)).price,155) end
end)
test('ready browse pages without a later event complete once for grouped and fallback recipe refreshes',function()
    for _,useGroups in ipairs({true,false}) do
        reset(useGroups);local row=item(201,true,130)
        local method=useGroups and 'SearchForItemKeys' or 'SendBrowseQuery'
        local send,more=AH[method],AH.RequestMoreBrowseResults
        local pages=0
        AH[method]=function()pages=pages+1;F.browse({},false);return true end
        AH.RequestMoreBrowseResults=function()pages=pages+1;F.browse({row},true);return true end
        local s=begin({{recipe={itemID=201}}},'Crafting')
        for _=1,20 do T.tick();if not M:Busy() then break end end
        AH[method],AH.RequestMoreBrowseResults=send,more
        check(not M:Busy());eq(pages,2);eq(s.updated,1)
        T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');eq(#M.history[A.Key(row.itemKey)].points,1)
    end
end)
test('a dropped crafting batch retries the same keys once and releases the list if rejected again',function()
    for _,recover in ipairs({true,false}) do
        reset();item(1,true);M:Remember(T.key(1),'Herb',15,20)
        local s=begin({{recipe={itemID=1}}},'Crafting')
        for _=1,8 do T.tick();if #requests==1 then break end end
        eq(#requests,1);T.event('AUCTION_HOUSE_BROWSE_FAILURE')
        T.event('AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED');T.tick(.5);eq(#requests,1)
        T.tick(2);eq(#requests,2);eq(requests[2][1].itemID,1)
        if recover then
            run();eq(s.updated,1);eq(A.MarketEstimate(T.key(1)).price,101)
        else
            T.event('AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED')
            check(A.listRefreshStatus.text:find('dropped the list request twice',1,true))
            eq(A.MarketEstimate(T.key(1)).price,15)
        end
        T.tick(3);check(not M:Busy());eq(#requests,2)
    end
end)
test('Profitable refresh updates shared ingredients and drops a loss even when neither output changes',function()
    reset()
    local source=seed({item(101,true,1000),item(102,true,2000),item(201,true,100),item(202,false,50)})
    A.options.conservative=false
    A.BuiltinRecipes={Alchemy={
        {s=501,i=101,n='Potion one',c=1,q=1,req=1,r={{201,2,'Herb'},{202,1,'Catalyst'}}},
        {s=502,i=102,n='Potion two',c=1,q=1,req=1,r={{201,1,'Herb'}}}}}
    local filters=A.FeatureState().filters
    filters.craftAccess,filters.craftProfession,filters.craftProfitOnly='All recipes','Alchemy',true
    A.OpenSuite('Crafting');drain();A.RefreshSuite()
    local f=A.suite;eq(#f.data,2);check(f.refreshList.enabled)
    A.SelectItemRow(f.data[1]);f.refreshList.scripts.OnClick()
    local calls=#T.calls()
    run(function()
        return {item(101,true,1000),item(102,true,2000),item(201,true,400),item(202,false,220)}
    end,function()error('Unexpected individual recipe search')end)
    drain();A.RefreshSuite()
    eq(#requests,1);eq(#requests[1],4);eq(#T.calls(),calls)
    eq(#f.data,1);eq(f.data[1].key.itemID,102)
    eq(f.data[1].cost,400);eq(f.data[1].profit,1500);eq(f.selected.cost,400)
    local estimate=A.MarketEstimate(T.key(202));eq(estimate.price,220);check(estimate.mayBeBid and not estimate.checked)
    eq(A.listRefreshStatus.text,'Crafting: List updated');eq(A.LatestMarketRecord(),source);check(not M.pending)
end)
test('crafting catalogue fallback discovers winners from an empty Profitable list and matches a full scan',function()
    reset(false)
    item(203,true)
    local source=seed({item(101,true,100),item(102,true,500),item(103,true,500),item(201,true,200),item(204,true,200)})
    A.options.conservative=false
    A.BuiltinRecipes={Alchemy={
        {s=501,i=101,n='Potion one',c=1,q=1,req=1,r={{201,2,'Herb'}}},
        {s=502,i=102,n='Potion two',c=1,q=1,req=1,r={{203,1,'Rare herb'}}}},
        Tailoring={{s=503,i=103,n='Cloth',c=1,q=1,req=1,r={{204,1,'Thread'}}}}}
    local filters=A.FeatureState().filters
    filters.craftAccess,filters.craftProfession,filters.craftProfitOnly='All recipes','Alchemy',true
    A.OpenSuite('Crafting');drain();A.RefreshSuite()
    local f=A.suite;eq(#f.data,0);check(f.refreshList.enabled)
    local oldInfo=C_Item.GetItemInfoInstant
    C_Item.GetItemInfoInstant=function(id)return id,nil,nil,nil,nil,id<200 and 0 or 7 end
    local rows={item(101,true,1700),item(102,true,2000),item(201,true,300),item(203,true,150),item(103,true,9000),item(204,true,1)}
    T.advance(2);local calls=#T.calls()
    f.refreshList.scripts.OnClick();run(function()return rows end)
    C_Item.GetItemInfoInstant=oldInfo
    eq(#requests,0);eq(#T.calls()-calls,1)
    local query=T.calls()[calls+1];eq(query.name,'browse')
    local classes={};for _,filter in ipairs(query.args[1].itemClassFilters)do classes[filter.classID]=true end
    check(classes[0] and classes[7]);eq(#query.args[1].itemClassFilters,2)
    eq(A.LatestMarketRecord(),source);check(not M.history[A.Key(T.key(103))]);check(not M.history[A.Key(T.key(204))])
    local function margins()
        drain();A.RefreshSuite();eq(#f.data,2)
        eq(f.data[1].key.itemID,102);eq(f.data[1].price,2000);eq(f.data[1].cost,150);eq(f.data[1].profit,1750)
        eq(f.data[2].key.itemID,101);eq(f.data[2].price,1700);eq(f.data[2].cost,600);eq(f.data[2].profit,1015)
    end
    margins()
    T.advance(2);seed(rows);check(A.LatestMarketRecord()~=source);margins()
end)
test('only missing reagents repeat together and an omitted key keeps its dated saved price',function()
    reset();seed({item(101,true,1000),item(201,true,100),item(202,true,100)})
    local recipe={id=501,itemID=101,key=T.key(101),name='Potion',output=1,reagents={{id=201,quantity=2},{id=202,quantity=1}}}
    begin({{recipe=recipe},{recipe=recipe}},'Crafting')
    run(function(keys,attempt)
        eq(#keys,attempt==1 and 3 or 2)
        local rows={};for _,k in ipairs(keys)do
            if k.itemID==101 then rows[#rows+1]={itemKey=k,minPrice=1000,totalQuantity=50} end
            if attempt==2 and k.itemID==201 then rows[#rows+1]={itemKey=k,minPrice=250,totalQuantity=20} end
        end;return rows
    end,function()error('Unexpected individual reagent search')end)
    eq(#requests,2);eq(A.MarketEstimate(T.key(201)).price,250)
    eq(A.MarketEstimate(T.key(202)).price,100);check(not M.history[A.Key(T.key(202))])
    eq(A.CraftQuote(recipe).cost,600)
    check(A.listRefreshStatus.text:find('1 unavailable; saved prices kept',1,true));check(not M.pending)
end)
test('a failed ingredient lookup keeps its dated price and lets the remaining ingredients refresh',function()
    reset();seed({item(101,true,900),item(201,false,200),item(202,false,300)})
    local calls=0
    begin({{recipe={itemID=101,reagents={{id=201},{id=202}}}}},'Leveling')
    run(nil,function(k)
        calls=calls+1
        if k.itemID==201 then M:Fail('A listing disappeared during the query');return {} end
        eq(k.itemID,202);return {{quantity=1,buyoutAmount=225}}
    end)
    eq(calls,2);eq(A.MarketEstimate(T.key(201)).price,200);eq(A.MarketEstimate(T.key(202)).price,225)
    check(not M.history[A.Key(T.key(201))])
    check(A.listRefreshStatus.text:find('1 unavailable; saved prices kept',1,true))
end)
test('grouped list refresh retries missing keys only and preserves old prices after three empty responses',function()
    reset();item(1,true);item(2,true);M:Remember(T.key(2),'Kept',777,5);T.advance(1)
    begin({{key=T.key(1)},{key=T.key(2)}});run(function(keys,n)
        if n==1 then return {{itemKey=T.key(1),minPrice=111,totalQuantity=8},{itemKey=T.key(2),minPrice=0,totalQuantity=0}} end
        return {}
    end)
    eq(#requests,3);eq(#requests[2],1);eq(requests[2][1].itemID,2);eq(M.history[A.Key(T.key(2))].price,777)
    eq(#M.history[A.Key(T.key(2))].points,1);check(A.listRefreshStatus.text:find('1 unavailable; saved prices kept',1,true))
end)
test('Forever zero-quantity first response recovers on a bounded grouped retry',function()
    reset();item(1,true);begin({{key=T.key(1)}})
    run(function(keys,n)return {{itemKey=keys[1],minPrice=n==1 and 0 or 555,totalQuantity=n==1 and 0 or 20}} end)
    eq(#requests,2);eq(A.MarketEstimate(T.key(1)).price,555);eq(#M.history[A.Key(T.key(1))].points,1)
end)
test('grouped refresh rejects unsolicited variants duplicate results and invalid prices',function()
    reset();item(1,false);item(2,true);local key=T.key(1);key.itemSuffix=99
    begin({{key=key}});run(function()return {
        {itemKey=T.key(1),minPrice=1,totalQuantity=8},{itemKey=T.key(2),minPrice=1,totalQuantity=8},
        {itemKey=key,minPrice=250,totalQuantity=8},{itemKey=key,minPrice=999,totalQuantity=8}} end)
    check(not M.history[A.Key(T.key(1))]);check(not M.history[A.Key(T.key(2))]);eq(M.history[A.Key(key)].price,250)
    eq(#M.history[A.Key(key)].points,1);eq(requests[1][1].itemSuffix,99)
end)
test('list refresh resolves recipe item variants but skips ambiguous basic keys',function()
    reset();local one=item(1,false);one.itemKey.itemLevel=10
    local two=item(2,false);two.itemKey.itemLevel=10
    local other=item(2,false);other.itemKey.itemLevel=20
    seed({one,two,other});begin({{recipe={itemID=1,reagents={{id=2}}}}})
    local checked={}
    run(nil,function(key) checked[#checked+1]=key;return {{quantity=1,buyoutAmount=700}} end)
    eq(#checked,1);eq(checked[1].itemLevel,10);eq(checked[1].itemID,1);check(A.listRefreshStatus.text:find('1 ambiguous',1,true))
end)
test('soft refresh saves price history without replacing or modifying the full-market archive',function()
    reset();local source=seed({item(1,true,100),item(2,false,200)})
    local identity=A.StorageIdentity(source);local pointer=A.db.scans[M.scope];T.advance(1)
    begin({{key=T.key(1)},{key=T.key(2)}});run()
    eq(A.LatestMarketRecord(),source);eq(A.db.scans[M.scope],pointer);eq(A.StorageIdentity(source),identity)
    eq(A.MarketEstimate(T.key(1)).price,101);eq(A.MarketEstimate(T.key(2)).price,102)
    check(A.MarketEstimate(T.key(2)).starting);check(A.MarketEstimate(T.key(2)).mayBeBid)
    check(not A.MarketEstimate(T.key(2)).checked);eq(A.MarketEstimate(T.key(2),true).price,200)
    local unit=A.PriceHistory(T.key(2),nil,'unit');eq(#unit,0)
    local starting=A.PriceHistory(T.key(2),nil,'starting');eq(starting[#starting].price,102)
    local commodity=A.PriceHistory(T.key(1),nil,'unit');eq(commodity[#commodity].price,101)
    eq(A.HistorySummary(T.key(2)).last.basis,'starting')
end)
test('new full scans and later exact buyouts supersede soft quotes including same-second updates',function()
    reset();seed({item(1,false,100)});begin({{key=T.key(1)}});run()
    M:Remember(T.key(1),'Exact',333,1);drain();eq(A.MarketEstimate(T.key(1)).price,333)
    check(not A.MarketEstimate(T.key(1)).starting)
    seed({item(1,false,444)});eq(A.MarketEstimate(T.key(1)).price,444)
end)
test('refreshed Scan rows use newer shared quotes without rewriting explicit historical snapshots',function()
    reset();local source=seed({item(1,false,900)});local row=A.ArchiveRow(source,'market',1)
    T.advance(1);begin({{key=T.key(1)}});run()
    local current=A.RefreshedMarketRow(row,source,false);eq(current.browsePrice,101);check(not current.checked)
    eq(row.browsePrice,900);eq(A.RefreshedMarketRow(row,source,true),row)
    A.OpenSuite('Scan');drain();A.RefreshSuite();eq(A.suite.data[1].browsePrice,101)
end)
test('soft refresh uses throttled exact search when the client has no grouped API',function()
    reset(false);item(1,true);item(2,false);begin({{key=T.key(1)},{key=T.key(2)}});run()
    eq(#requests,0);eq(A.MarketEstimate(T.key(1)).price,321);eq(A.MarketEstimate(T.key(2)).price,654)
    local queries=0;for _,c in ipairs(T.calls()) do if c.name=='search' then queries=queries+1 end;check(c.name~='browse') end
    eq(queries,2)
end)
test('soft refresh respects the shared throttle and Stop leaves no queued query or purchase',function()
    reset();item(1,true);F.ready(false);begin({{key=T.key(1)}})
    for _=1,6 do A.BackgroundTick();T.tick() end;eq(#requests,0)
    F.ready(true);T.tick();eq(#requests,1);M:Stop('Stopped');check(not M:Busy())
    F.browse({{itemKey=T.key(1),minPrice=999,totalQuantity=5}},true);T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
    check(not M.history[A.Key(T.key(1))]);check(not M.pending)
end)
test('soft refresh server timeout and AH closure stop safely without a full scan fallback',function()
    reset();item(1,true);begin({{key=T.key(1)}})
    for _=1,5 do A.BackgroundTick();T.tick() end;T.tick(46);check(not M:Busy());eq(#requests,1)
    check(A.listRefreshStatus.text:find('timed out',1,true));check(not A.Scanner:Busy())
    begin({{key=T.key(1)}});A.ahOpen=false;T.tick();check(not M:Busy());check(not M.pending)
end)
test('list refresh paginates grouped browse results before recording the complete quote',function()
    reset();item(1,true);begin({{key=T.key(1)}})
    for _=1,5 do A.BackgroundTick();T.tick() end
    F.browse({{itemKey=T.key(1),minPrice=50,totalQuantity=5}},false);T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
    check(not M.history[A.Key(T.key(1))]);T.tick()
    F.browse({{itemKey=T.key(1),minPrice=40,totalQuantity=10}},true);T.event('AUCTION_HOUSE_BROWSE_RESULTS_ADDED')
    check(not M:Busy());eq(M.history[A.Key(T.key(1))].price,40)
end)
test('separate global refresh buttons keep list refresh scoped and disable stale page data',function()
    reset();item(1,true);seed({item(1,true)});A.OpenSuite('Scan');drain();A.RefreshSuite()
    check(A.suite.refreshList:IsShown() and A.suite.updateMarket:IsShown());check(A.suite.refreshList.enabled)
    A.suite.refreshList.scripts.OnClick();check(M.sequence.listRefresh);check(not A.Scanner:Busy())
    check(not A.actionMenu);run();eq(A.suite.tab,'Scan')
    A.OpenSuite('Home');A.suite.data={{key=T.key(1)}};check(not A.ListRefreshContext());check(not A.suite.refreshList.enabled)
    A.OpenSuite('Settings');check(not A.ListRefreshContext())
    A.suite.tab='Scan';A.suite.data={};check(not A.ListRefreshContext())
end)
test('list refresh captures all matching rows once and is independent of later page changes',function()
    reset();item(1,true);item(2,true);item(3,true)
    A.suite.tab='Shopping';M.view='savedCatalogue';A.suite.data={{key=T.key(1)},{key=T.key(2)}}
    check(A.RefreshCurrentList());A.OpenSuite('Home');A.suite.data={{key=T.key(3)}};run()
    local set=ids();check(set[1] and set[2]);check(not set[3]);eq(A.suite.tab,'Home')
end)
test('list refresh preparation is bounded for large lists and rejects busy or offline requests',function()
    reset();item(1,true);local rows={};for i=1,5000 do rows[i]={key=T.key(1)} end
    local s=begin(rows);A.ListRefreshTick(s);check(s.row<5001);eq(#requests,0)
    check(not A.RefreshCurrentList());M:Stop('test');A.ahOpen=false;check(not A.RefreshCurrentList());eq(#requests,0)
end)
test('list refresh progress stays in the shared bar on other pages and completes without a market scan',function()
    reset();item(1,true);begin({{key=T.key(1)}},'Crafting');A.UpdateProgress(A.suite.progress)
    check(A.suite.progress.text:GetText():find('Crafting: preparing',1,true));run()
    A.OpenSuite('Home');A.UpdateProgress(A.suite.progress);check(A.suite.progress.text:GetText():find('List updated',1,true))
end)
test('DE list soft refresh updates gear and output material estimates without rescanning hidden gear',function()
    reset();seed({item(101,false,1000),item(102,false,9000),item(10940,true,1000),item(10938,true,4000)})
    A.tabPreload=nil;A.OpenSuite('Disenchant');drain();A.RefreshSuite();eq(#A.rows,1)
    check(A.RefreshCurrentList());run(function(keys)
        local rows={};for _,k in ipairs(keys) do rows[#rows+1]={itemKey=k,minPrice=k.itemID==101 and 500 or k.itemID==10940 and 2000 or 4000,totalQuantity=50} end
        return rows
    end)
    drain();A.RefreshSuite();local set=ids();check(set[101] and set[10940] and set[10938]);check(not set[102])
    eq(A.rows[1].buyout,500);eq(A.prices[10940].price,2000);check(A.rows[1].profit>1052);check(A.rows[1].snapshotOnly)
    check(not M.pending);eq(A.suite.tab,'Disenchant')
end)
test('crafting and craft to DE share the same refreshed material prices without further requests',function()
    reset();seed({item(101,false,1000),item(201,true,100),item(10940,true,1000),item(10938,true,4000)})
    local recipe={id=1,itemID=101,key=T.key(101),name='Test vest',output=1,profession='Tailoring',reagents={{id=201,quantity=2}}}
    A.craftUseScanOnly=true;begin({{recipe=recipe,breakdown={{id=10940},{id=10938}}}},'Craft -> DE')
    run(function(keys)local rows={};for _,k in ipairs(keys) do rows[#rows+1]={itemKey=k,minPrice=k.itemID==201 and 50 or k.itemID==101 and 2000 or 3000,totalQuantity=30} end;return rows end,
        function()error('Unexpected individual craft-to-DE search')end)
    local count=#requests;local quote=A.CraftQuote(recipe);eq(quote.cost,100);eq(quote.profit,1800)
    eq(A.MarketEstimate(T.key(10940)).price,3000);eq(#requests,count);check(not A.craftUseScanOnly)
end)
test('Shopping and Selling show refreshed prices without retaining old live labels or changing sell draft',function()
    reset();item(1,true);item(2,true)
    A.suite.tab='Shopping';M.view='savedCatalogue';local row={key=T.key(1),price=900,quantity=1,historical=true}
    M.rows={row};A.suite.data=M.rows;check(A.RefreshCurrentList());run()
    eq(row.price,101);eq(row.quantity,12);check(not row.historical);check(row.checked)
    T.bag({itemID=2,hyperlink='item:2',stackCount=1});A.OpenSuite('Selling')
    local bag=M.bags[1];A.SelectItemRow(bag);bag.price,bag.livePriceAt=888,time()
    A.SetSellPrice(1234);local signature=A.suite.sellPrice:Signature()
    check(A.RefreshCurrentList());run();eq(bag.price,102);check(not bag.livePriceAt);eq(bag.quantity,1)
    eq(A.suite.sellPrice:Signature(),signature);check(not M.pending)
end)
local function refreshMaterials(rows,expected)
    local source=A.LatestMarketRecord()
    local calls,before=#T.calls(),#requests
    check(A.suite.refreshList.enabled)
    T.advance(2);A.suite.refreshList.scripts.OnClick()
    check(M.sequence and M.sequence.materialsOnly and not A.Scanner:Busy())
    run(function(keys)
        eq(#keys,#expected)
        local allowed={};for _,key in ipairs(keys) do allowed[key.itemID]=true end
        for _,id in ipairs(expected) do check(allowed[id],id) end
        return rows
    end,function()error('Unexpected individual material search')end)
    eq(#T.calls(),calls);eq(#requests-before,1)
    eq(A.LatestMarketRecord(),source);check(not M.pending and not A.Scanner:Busy())
    drain();A.RefreshProfessions()
end
test('First Aid refresh finds profitable bandages from an empty view using only the filtered recipes cloth',function()
    reset()
    seed({item(4306,true,300),item(2589,true,50)})
    for _,id in ipairs({6450,6451,1251})do item(id,true);F.item(id).vendor=id==6451 and 400 or 200 end
    A.BuiltinRecipes={['First Aid']={
        {s=7928,i=6450,n='Silk Bandage',c=1,q=1,req=150,r={{4306,1}}},
        {s=7929,i=6451,n='Heavy Silk Bandage',c=1,q=1,req=180,r={{4306,2}}},
        {s=3275,i=1251,n='Linen Bandage',c=1,q=1,req=1,r={{2589,1}}}}}
    A.SaveViewChoice('firstAidProfitOnly',true)
    A.OpenProfessions('First Aid');local v=A.professionPanel
    v.query:SetText('silk');v.query.scripts.OnEnterPressed();drain();A.RefreshProfessions()
    eq(#v.data,0);eq(#v.refreshMaterials,1)
    local cheap=item(4306,true,150)
    refreshMaterials({cheap,item(2589,true,1)},{4306})
    eq(#v.data,2);eq(v.data[1].cost,300);eq(v.data[1].vendorProceeds,400);eq(v.data[1].profit,100)
    eq(v.data[2].profit,50);eq(A.MarketEstimate(T.key(2589)).price,50)
    check(not M.history[A.Key(T.key(6451))]);eq(#M.history[A.Key(T.key(4306))].points,1)
    refreshMaterials({item(4306,true,210)},{4306});eq(#v.data,0);check(A.suite.refreshList.enabled)
end)
test('Craft to DE refresh reprices hidden and unpriced recipes before ranking and excludes unrelated materials',function()
    reset();A.options.conservative=false
    seed({item(201,true,100),item(202,true,500),item(10940,true,1000),item(10938,true,4000)})
    item(203,true);item(204,true)
    local recipes={}
    for n=1,28 do
        local output=60000+n
        item(output,false)
        local reagent=n<=25 and 201 or n==26 and 202 or n==27 and 203 or 204
        recipes[n]={s=7000+n,i=output,n=n==28 and 'Other vest' or 'Robe '..n,c=1,q=2,req=1,r={{reagent,1}}}
    end
    A.BuiltinRecipes={Tailoring=recipes}
    A.OpenProfessions('Craft -> DE');local v=A.professionPanel
    v.query:SetText('robe');v.query.scripts.OnEnterPressed();drain();A.RefreshProfessions()
    eq(#v.data,25);eq(P.craftDECache.summary.priced,26);eq(#v.refreshMaterials,5)
    for _,row in ipairs(v.data)do check(row.recipe.itemID~=60026 and row.recipe.itemID~=60027)end
    local rows={item(201,true,1000),item(202,true,10),item(203,true,1),item(204,true,50),
        item(10940,true,2000),item(10938,true,8000)}
    refreshMaterials(rows,{201,202,203,10940,10938})
    local function checkMargins()
        eq(#v.data,25);eq(P.craftDECache.summary.priced,27)
        eq(v.data[1].recipe.itemID,60027);eq(v.data[1].cost,1);eq(v.data[1].deNet,4104);eq(v.data[1].deProfit,4103)
        eq(v.data[2].recipe.itemID,60026);eq(v.data[2].deProfit,4094)
    end
    checkMargins();check(not M.history[A.Key(T.key(204))])
    T.advance(2);seed(rows);A.RefreshProfessions();drain();checkMargins()
end)
test('Craft to DE can price its first recipe and learned drops with no prior market scan',function()
    reset()
    A.options.conservative,A.options.useLearned,A.options.minDESamples=false,true,1
    item(101,false);item(201,true);item(99999,true)
    A.BuiltinRecipes={Tailoring={{s=501,i=101,n='Test robe',c=1,q=2,req=1,r={{201,2}}}}}
    local robe=A.ReadItem('item:101',101);robe.key=T.key(101)
    check(A.RecordDisenchant(robe,{[99999]=2}))
    A.OpenProfessions('Craft -> DE');drain();A.RefreshProfessions()
    local v=A.professionPanel;eq(#v.data,0);eq(A.LatestMarketRecord(),nil)
    refreshMaterials({item(201,true,100),item(99999,true,1000)},{201,99999})
    eq(#v.data,1);eq(v.data[1].cost,200);eq(v.data[1].deNet,1710);eq(v.data[1].deProfit,1510)
    eq(v.data[1].breakdown[1].id,99999)
end)
test('profession refresh uses the current material list and blocks preparing or hidden page data',function()
    reset();A.OpenProfessions('Craft -> DE');local v=A.professionPanel
    local ids={2,3};v.data={{recipe={itemID=1}}};v.refreshMaterials=ids;v.listPreparing=false
    local c=A.ListRefreshContext();eq(c.rows,ids);eq(c.label,'Craft -> DE');check(c.materialsOnly)
    v.listPreparing=true;check(not A.ListRefreshContext());v.listPreparing=false
    v.page='Cooldowns';check(not A.ListRefreshContext())
end)
test('soft price history persists across index rebuild and remains subject to ninety day retention',function()
    reset();item(1,false);begin({{key=T.key(1)}});run()
    local history=M.history;A.archiveIndex=nil;A.savedMarketIndex=nil;A.sharedArchive=nil;drain()
    eq(M.history,history);eq(A.MarketEstimate(T.key(1)).price,101);eq(A.HistorySummary(T.key(1)).last.basis,'starting')
    T.advance(A.HISTORY_SECONDS+1);A.lastHistoryPrune=nil;A.PrunePriceHistory();drain()
    check(not A.MarketEstimate(T.key(1)).price)
end)
local function settleProfession()
    for _=1,2000 do
        A.BackgroundTick();A.RefreshProfessions()
        if A.professionPanel.page=='Writs' and not P.writJob or A.professionPanel.page=='Crates' and not P.crateJob then return end
    end
    error('Profession list did not settle')
end
test('a writ with missing prices can be ranked without a prior scan and locked writs stay outside the refresh',function()
    local savedWrits,level,quests=A.Writs,UnitLevel,C_QuestLog
    reset();UnitLevel=function()return 60 end
    C_QuestLog={IsQuestFlaggedCompleted=function(id)return id==903 end,IsOnQuest=function()return false end}
    A.Writs={
        {id=501,quest=901,itemID=101,name='First writ',quantity=2,rep=75,minLevel=10,profession='Alchemy',tier='Journeyman'},
        {id=502,quest=902,itemID=101,name='Second writ',quantity=6,rep=200,minLevel=10,profession='Alchemy',tier='Artisan'},
        {id=503,quest=903,itemID=103,name='Locked writ',quantity=1,rep=125,minLevel=10,profession='Tailoring',tier='Expert'}}
    A.OpenProfessions('Writs');settleProfession()
    local v=A.professionPanel;eq(#v.data,2);eq(P.writCache.summary.missing,2)
    refreshMaterials({item(501,false,100),item(502,false,100),item(101,true,100),item(503,false,1),item(103,true,1)},
        {501,502,101})
    settleProfession();eq(P.writCache.summary.priced,2);eq(A.LatestMarketRecord(),nil)
    eq(v.data[1].writ.id,502);eq(v.data[1].total,700);eq(v.data[1].perRep,3.5)
    eq(v.data[2].total,300);eq(v.data[2].perRep,4)
    eq(#M.history[A.Key(T.key(101))].points,1);check(not M.history[A.Key(T.key(503))] and not M.history[A.Key(T.key(103))])
    A.Writs,UnitLevel,C_QuestLog=savedWrits,level,quests
end)
test('completed writ list refresh reapplies total rep and destination-cost sorting after a pinned purchase order',function()
    local savedWrits,level,quests=A.Writs,UnitLevel,C_QuestLog
    for _,sort in ipairs({'Total','Rep','DestinationCost'})do
        reset();UnitLevel=function()return 60 end
        C_QuestLog={IsQuestFlaggedCompleted=function()return false end,IsOnQuest=function()return false end}
        A.Writs={
            {id=501,quest=901,itemID=101,name='First writ',quantity=2,rep=75,minLevel=10,profession='Alchemy',tier='Journeyman',npc='First vendor',zone='Alpha',x=10,y=10},
            {id=502,quest=902,itemID=102,name='Second writ',quantity=1,rep=125,minLevel=10,profession='Alchemy',tier='Expert',npc='Second vendor',zone='Beta',x=20,y=20}}
        for id,price in pairs({[501]=100,[502]=1000,[101]=300,[102]=10,[201]=10})do item(id,id<500);M:Remember(T.key(id),'Test '..id,price,100)end
        P:State().recipes['11']={id=11,itemID=101,key=T.key(101),profession='Alchemy',name='Bright Potion',ownerVerified=true,
            output=1,reagents={{id=201,quantity=1}}}
        P:Changed()
        P:WritSettings().sort=sort;A.OpenProfessions('Writs');settleProfession()
        local v=A.professionPanel;eq(v.data[1].writ.id,501);eq(v.data[1].route,'Craft');eq(v.data[1].total,120)
        v.selected=v.data[1];P:HoldWritOrder(v);check(P.writOrder)
        A.RefreshSuite()
        refreshMaterials({item(501,false,1800),item(502,false,265),item(101,true,70),item(102,true,25),item(201,true,250)},
            {501,502,101,102,201})
        settleProfession();eq(v.data[1].writ.id,502,sort);eq(P:WritSettings().sort,sort);check(not P.writOrder);eq(v.offset,0)
        if sort=='DestinationCost' then eq(P.writCache.summary.groups[1].rows[1].writ.id,502)end
        eq(v.data[1].total,290);eq(v.data[1].perRep,290/125)
        eq(v.selected.writ.id,501);eq(v.selected.total,1940);eq(v.selected.route,'Buy item')
    end
    A.Writs,UnitLevel,C_QuestLog=savedWrits,level,quests
end)
test('completed crate list refresh releases pinned order and reapplies selected cost-per-favor or total sort',function()
    local savedCrates,level=A.Crates,UnitLevel
    for _,sort in ipairs({'Favor','Total'})do
        reset();UnitLevel=function()return 60 end
        A.Crates={{id=501,name='First crate',minLevel=10,tier='Apprentice',favor=5,fills={{id=101,quantity=1,name='First fill'}}},
            {id=502,name='Second crate',minLevel=10,tier='Journeyman',favor=10,fills={{id=102,quantity=2,name='Second fill'},{id=103,quantity=4,name='Alternative'}}}}
        for id,price in pairs({[501]=100,[502]=1000,[101]=10,[102]=10})do item(id,id<500);M:Remember(T.key(id),'Test '..id,price,100)end
        item(103,true)
        P:CrateSettings().sort=sort;A.OpenProfessions('Crates');settleProfession()
        local v=A.professionPanel;eq(v.data[1].crate.id,501)
        P.crateOrder={viewKey=P.crateCache.viewKey,state=P:State(),scope=M.scope,source=A.Crates,ids={[501]=1,[502]=2}}
        refreshMaterials({item(501,false,200),item(502,false,80),item(101,true,30),item(102,true,60),item(103,true,5)},
            {501,502,101,102,103})
        settleProfession();eq(v.data[1].crate.id,502,sort);eq(P:CrateSettings().sort,sort);check(not P.crateOrder);eq(v.offset,0)
        eq(v.data[1].fill.id,103);eq(v.data[1].fillCost,20);eq(v.data[1].total,100);eq(v.data[1].perRep,10)
    end
    A.Crates,UnitLevel=savedCrates,level
end)
test('forged list refresh discovers a cheaper hidden Favor source and reranks displayed empty crates',function()
    local savedCrates,level=A.Crates,UnitLevel
    reset();UnitLevel=function()return 40 end
    local function crate(id,tier,favor,minLevel,fill,quantity)
        return {id=id,name='Crate '..id,minLevel=minLevel,tier=tier,favor=favor,fills={{id=fill,name='Fill '..fill,quantity=quantity}}}
    end
    A.Crates={crate(501,'Apprentice',5,10,101,2),crate(502,'Journeyman',10,10,102,5),
        crate(503,'Artisan',nil,35,103,10),crate(504,'Artisan',nil,35,104,10),crate(505,'Expert',50,60,105,1)}
    for id,price in pairs({[501]=50,[101]=25,[503]=100,[504]=200})do item(id,id<500);M:Remember(T.key(id),'Test '..id,price,100)end
    item(502,false);item(102,true)
    local options=P:CrateSettings();options.tier,options.purpose='Artisan','Rep'
    A.OpenProfessions('Crates');settleProfession()
    local v=A.professionPanel;eq(#v.data,2);eq(v.data[1].crate.id,503);eq(v.data[1].favorSource.crate.id,501)
    refreshMaterials({item(501,false,50),item(101,true,25),item(502,false,50),item(102,true,10),item(503,false,500),item(504,false,40)},
        {501,101,502,102,503,504})
    settleProfession();eq(#v.data,2)
    local best=v.data[1];eq(best.crate.id,504);eq(best.favorSource.crate.id,502);eq(best.favorSource.perFavor,10)
    eq(best.receiptValue,150);eq(best.total,190);eq(best.perRep,190/50)
    A.Crates,UnitLevel=savedCrates,level
end)
test('list refresh re-sorts fresh table prices in the chosen direction and returns to the first row',function()
    for _,descending in ipairs({false,true})do
        reset();local rows={};for id=1,12 do rows[#rows+1]=item(id,true,100+id)end;seed(rows)
        local order={field='price',descending=descending};A.FeatureState().sorts.Shopping=order
        A.OpenSuite('Shopping');drain();A.RefreshSuite();eq(#A.suite.data,12);A.suite.offset=4
        check(A.RefreshCurrentList());run(function(keys)local results={};for _,key in ipairs(keys)do results[#results+1]={itemKey=key,minPrice=2000-key.itemID*100,totalQuantity=20}end;return results end)
        A.RefreshSuite();eq(A.suite.data[1].key.itemID,descending and 1 or 12);eq(A.suite.offset,0)
        eq(A.FeatureState().sorts.Shopping,order);eq(order.descending,descending)
    end
end)
test('a stopped list refresh or a switch to another page does not reset the current scroll position',function()
    reset();local rows={};for id=1,12 do rows[#rows+1]=item(id,true)end;seed(rows)
    A.OpenSuite('Shopping');drain();A.RefreshSuite();A.suite.offset=4
    check(A.RefreshCurrentList());M:Stop('Stopped');eq(A.suite.offset,4)
    check(A.RefreshCurrentList());A.OpenSuite('Home');A.suite.offset=37;run();eq(A.suite.tab,'Home');eq(A.suite.offset,37)
end)
test('both header buttons disable for busy and offline states while empty pages retain full-market access',function()
    reset();seed({item(1,true)});A.OpenSuite('Scan');drain();A.RefreshSuite()
    local f=A.suite;check(f.refreshList.enabled and f.updateMarket.enabled)
    f.refreshList.scripts.OnClick();check(not f.refreshList.enabled and not f.updateMarket.enabled)
    M:Stop('Test');A.ahOpen=false;A.RefreshSuite();check(not f.refreshList.enabled and not f.updateMarket.enabled)
    A.ahOpen=true;A.OpenSuite('Home');check(not f.refreshList.enabled and f.updateMarket.enabled)
    local calls=#T.calls();f.refreshList.scripts.OnClick();check(not M:Busy() and not A.Scanner:Busy());eq(#T.calls(),calls)
end)

test('an unavailable soft refresh preserves a valid catalogue while retaining saved prices and history',function()
    reset();local source=seed({item(1,true,125)})
    local cache=A.SavedMarketIndex();check(cache.ready);eq(A.MarketEstimate(T.key(1)).price,125)
    local before=A.StorageIdentity(source);local revision=A.marketEstimateRevision
    begin({{key=T.key(1)}});run(function()return {}end)
    eq(A.SavedMarketIndex(),cache);check(A.marketEstimateRevision>revision)
    eq(A.MarketEstimate(T.key(1)).price,125);eq(A.StorageIdentity(source),before)
    check(not M.history[A.Key(T.key(1))]);eq(#requests,3)
    check(not A.Scanner:Busy() and not M.pending)
end)

test('soft refresh reuses lookup and immediately shares new prices without editing the archive',function()
    reset();local source=seed({item(1,true,125),item(2,true,250)})
    local cache=A.SavedMarketIndex();local before=A.StorageIdentity(source)
    begin({{key=T.key(1)}});run()
    eq(A.SavedMarketIndex(),cache);eq(A.MarketEstimate(T.key(1)).price,101)
    eq(A.MarketEstimate(T.key(2)).price,250);eq(A.StorageIdentity(source),before);eq(#requests,1)
end)
test('invalid catalogue structure scope or replacement scan still causes a bounded rebuild',function()
    reset();seed({item(1,true,125)});local cache=A.SavedMarketIndex();cache.byItem=nil
    A.ResetMarketPriceCache(true);check(A.SavedMarketIndex()~=cache);drain();cache=A.SavedMarketIndex()
    cache.scope='other';A.ResetMarketPriceCache(true);check(A.SavedMarketIndex()~=cache);drain();cache=A.SavedMarketIndex()
    seed({item(2,true,250)});check(A.SavedMarketIndex()~=cache);eq(A.MarketEstimate(T.key(2)).price,250)
    cache=A.SavedMarketIndex();A.ResetMarketPriceCache();check(A.SavedMarketIndex()~=cache)
end)

test('busy auction server exposes the actual wait and releases list refresh within thirty seconds',function()
    reset();item(1,true);M:Remember(T.key(1),'Saved',125,20);local before=A.StorageIdentity(M.history)
    F.ready(false);begin({{key=T.key(1)}},'Crafting')
    for _=1,6 do A.BackgroundTick();T.tick()end
    eq(#requests,0);check(M:Busy());check(A.listRefreshStatus.text:find('Auction server busy',1,true))
    A.UpdateProgress(A.suite.progress);check(A.suite.progress.text:GetText():find('Auction server busy',1,true))
    local since=M.job.action.notReadyAt;check(since)
    T.advance(since+30-GetTime());M:Tick()
    check(not M:Busy());check(not M.pending);eq(#requests,0);eq(A.StorageIdentity(M.history),before)
    check(A.listRefreshStatus.text:find('Close and reopen the AH',1,true))
    check(not A.deJob and not A.Scanner:Busy())
    F.ready(true);begin({{key=T.key(1)}},'Crafting');run();eq(#requests,1);eq(A.MarketEstimate(T.key(1)).price,101)
end)

test('a transient throttle resumes the same grouped recipe request without duplicates',function()
    reset();item(1,true);item(2,true);F.ready(false)
    begin({{recipe={itemID=1,reagents={{id=2}}}}},'Crafting')
    for _=1,10 do A.BackgroundTick();T.tick()end
    eq(#requests,0);local job=M.job;check(job.action.notReadyAt)
    F.ready(true);T.tick();eq(M.job,job);eq(#requests,1);check(job.waiting)
    T.tick(2);check(A.listRefreshStatus.text:find('Waiting for server response',1,true))
    run();eq(#requests,1);eq(#requests[1],2);check(not M:Busy());check(not A.deJob)
end)

test('Stop abandons a throttled recipe refresh and never sends it after server recovery',function()
    reset();item(1,true);F.ready(false);begin({{key=T.key(1)}},'Crafting')
    for _=1,6 do A.BackgroundTick();T.tick()end
    check(M.job.action.notReadyAt);M:Stop('Stopped by you');F.ready(true)
    T.tick(100);eq(#requests,0);check(not M:Busy());check(not M.pending)
end)

-- Hold the large history index cold without running its background worker.
local function coldHistory()
    local r={id=901,interface=16001,meta={status='Complete',complete=true,fullMarket=true,startedAt=time(),completedAt=time()},market={},offers={},prices={}}
    for i=1,4000 do r.market[i]={key=T.key(20000+i),name='Saved',price=100,checked=true,quantity=10,seen=time()}end
    A.db.scanArchive[M.scope]={schema=1,migrated=true,nextID=902,scans={r}}
    A.archiveIndex,A.savedMarketIndex=nil,nil;A.archiveRevision=A.archiveRevision+1
    A.lastHistoryPrune=time();check(A.HistoryPending());A.SavedMarketIndex();return r
end
test('exact list refresh starts while both saved indexes are still loading',function()
    for _,label in ipairs({'Selling','Shopping','Disenchant','Deals'})do
        reset();item(1,true);coldHistory()
        local s=begin({{key=T.key(1)}},label)
        for _=1,5 do T.tick()end
        eq(s.phase,'queries',label);eq(#requests,1,label)
        check(A.HistoryPending());check(not A.savedMarketIndex.ready)
        M:Stop('Test')
    end
end)
test('recipe refresh uses ready market variants without waiting for unrelated old history',function()
    reset();item(20001,true);item(20002,true);local source=coldHistory()
    source.market[1].key.itemLevel=17
    while not A.SavedMarketIndex().ready do A.SavedMarketWork(A.WorkBudget(1000,100))end
    local s=begin({{recipe={itemID=20001,reagents={{id=20002}}}}},'Crafting')
    for _=1,5 do T.tick()end
    eq(s.phase,'queries');eq(#requests,1);eq(#requests[1],2);eq(requests[1][1].itemLevel,17)
    check(A.HistoryPending());M:Stop('Test')
end)
test('recipe key preparation keeps waiting while history makes progress beyond thirty seconds',function()
    reset();item(1,true);item(2,true);coldHistory()
    while not A.SavedMarketIndex().ready do A.SavedMarketWork(A.WorkBudget(1000,100))end
    local s=begin({{recipe={itemID=1,reagents={{id=2}}}}},'Crafting')
    for _=1,8 do A.HistoryWork(A.WorkBudget(10,100));T.tick(5)end
    eq(M.sequence,s);eq(#requests,0);check(A.HistoryPending())
    check(A.listRefreshStatus.text:find('Older history:',1,true))
    while A.HistoryPending()do A.HistoryWork(A.WorkBudget(1000,100))end
    run();eq(#requests,1);eq(#requests[1],2)
end)
test('a stalled saved-key lookup times out safely and releases refresh controls',function()
    reset();coldHistory()
    while not A.SavedMarketIndex().ready do A.SavedMarketWork(A.WorkBudget(1000,100))end
    begin({{recipe={itemID=1}}},'Crafting')
    T.tick();T.tick(31)
    check(not M:Busy());eq(#requests,0)
    check(A.listRefreshStatus.text:find('Saved item details are still loading',1,true))
end)
test('an early exact refresh preserves in-progress catalogue indexing and its saved archive',function()
    reset();item(1,true);local source=coldHistory();local before=A.StorageIdentity(source)
    A.SavedMarketWork(A.WorkBudget(100,100));local cache=A.savedMarketIndex;local index=cache.index
    local s=begin({{key=T.key(1)}},'Selling')
    for _=1,5 do T.tick()end
    check(M.job and M.job.waiting);eq(s.phase,'queries')
    F.browse({{itemKey=T.key(1),minPrice=321,totalQuantity=12}},true);T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
    for _=1,5 do T.tick()end
    check(not M:Busy());eq(A.savedMarketIndex,cache);eq(cache.index,index)
    eq(A.StorageIdentity(source),before);eq(M.history[A.Key(T.key(1))].price,321)
end)
AH.SearchForItemKeys=original
