local T = ...
local A,M,P,F,test,eq,check,near = T.A,T.M,T.A.Profession,T.scan,T.test,T.eq,T.check,T.near
local function plain(text) return (text:gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')) end
local function price(id, n)
    T.setupItem(id,1,7,1); M:Remember(T.key(id),'Material '..id,n,200)
end
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history}
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    P.craftRun,P.importJob,P.metadata,P.status=nil,nil,nil,nil
    A.options.conservative=false
    T.setupItem(101,2,4,10)
    price(201,100);price(10940,1000);price(10938,4000)
end
local function recipe(id, count, reagents)
    local r={id=id,spellID=id,itemID=101,key=T.key(101),link='item:101',name='Craft '..id,
        output=count or 1,ownerVerified=true,profession='Tailoring',at=time(),
        reagents=reagents or {{id=201,quantity=2}}}
    P:State().recipes[tostring(id)]=r;P:Changed();return r
end
local function finish()
    for _=1,2000 do
        A.BackgroundTick()
        if not P.craftDEJob then return P.craftDECache end
    end
    error('Craft DE job did not finish')
end
local function view()
    A.OpenProfessions('Craft -> DE');finish();return A.professionPanel
end
local function quotes(rows)
    for _=1,100 do
        T.tick()
        if not M:Busy() then return end
        local job=M.job
        if job and job.waiting then
            local id=job.key.itemID
            F.listings(id,rows and rows(id) or {{unitPrice=id==201 and 100 or id==10940 and 1000 or 4000,quantity=30}},true,true)
            T.event('COMMODITY_SEARCH_RESULTS_UPDATED',id)
        end
    end
    error('Selected price refresh did not finish')
end

local function savedRow(id,n)
    local row=T.setupItem(id,1,7,1);row.minPrice,row.totalQuantity=n,200;return row
end
local function refreshRecipeMarket(rows)
    check(A.RefreshLearnedCraftPrices());check(A.Scanner:Busy());check(not M:Busy())
    F.browse(rows,true);T.tick();T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');T.tick()
    check(not A.Scanner:Busy());check(A.snapshot.complete)
    for _=1,5000 do
        A.BackgroundTick()
        if not A.tabPreload and not P.craftDEJob and not A.HistoryPending() then return end
    end
    error('Shared recipe refresh did not finish preparing Craft -> DE')
end

test('recipe market refresh automatically updates visible craft DE costs and material proceeds',function()
    reset();A.Mailbox.job=nil;local r=recipe(1);local v=view();local old=P.craftDECache
    eq(v.data[1].deProfit,1852);local before=#T.calls()
    refreshRecipeMarket({savedRow(201,300),savedRow(10940,2000),savedRow(10938,8000)})
    check(P.craftDECache~=old);eq(v.data,P.craftDECache.rows);eq(#v.data,1)
    local q=v.data[1];eq(q.cost,600);eq(q.deNet,4104);eq(q.deProfit,3504)
    check(not A.MarketEstimate(r.key).price,'Craft-to-DE must not need an output AH price')
    eq(#T.calls(),before+1);eq(T.calls()[#T.calls()].name,'browse');check(not M.pending)
end)

test('refresh recipes shares new prices with craft DE on its next visit without another market request',function()
    reset();A.Mailbox.job=nil;recipe(1);view();local old=P.craftDECache
    A.OpenSuite('Crafting')
    refreshRecipeMarket({savedRow(201,300),savedRow(10940,2000),savedRow(10938,8000)})
    eq(P.craftDECache,old);check(not P.craftDEJob)
    local before=#T.calls();A.OpenProfessions('Craft -> DE')
    for _=1,100 do A.BackgroundTick()end
    local cache=P.craftDECache;check(cache~=old);eq(cache.rows[1].deProfit,3504)
    eq(A.professionPanel.data,cache.rows);check(not P.craftDEJob)
    for _=1,20 do A.RefreshProfessions();A.BackgroundTick()end
    eq(P.craftDECache,cache);eq(#T.calls(),before);check(not A.Scanner:Busy());check(not M:Busy())
end)

test('craft DE labels retained material references and drops profit after an explicit sold-out check',function()
    reset();A.Mailbox.job=nil;recipe(1);view();eq(#A.professionPanel.data,1)
    refreshRecipeMarket({savedRow(201,300),savedRow(10940,2000)})
    eq(#A.professionPanel.data,1);check(A.professionPanel.data[1].historical)
    check(A.MaterialQuotes()[10938].savedFallback);check(not M:Busy())
    T.advance(1);M:Remember(T.key(10938),'Essence',nil,0)
    check(not A.MaterialQuotes()[10938]);check(not P:CraftDEQuote(recipe(2),1))
    for _,c in ipairs(T.calls())do eq(c.name,'browse')end
end)

test('craft DE uses refreshed ingredient losses and restores profit on the next shared update',function()
    reset();A.Mailbox.job=nil;recipe(1);view()
    refreshRecipeMarket({savedRow(201,3000),savedRow(10940,1000),savedRow(10938,4000)})
    eq(#A.professionPanel.data,1);eq(A.professionPanel.data[1].deProfit,-3948)
    refreshRecipeMarket({savedRow(201,100),savedRow(10940,1000),savedRow(10938,4000)})
    eq(A.professionPanel.data[1].deProfit,1852);eq(#T.calls(),2)
    for _,c in ipairs(T.calls())do eq(c.name,'browse')end
end)
test('craft DE compares all ingredient costs with weighted net DE without an output AH ask',function()
    reset();local r=recipe(1);local q=P:CraftDEQuote(r,1)
    eq(q.cost,200);eq(q.quantity,1);near(q.grossDE,2400);eq(q.deNet,2052);eq(q.deProfit,1852)
    near(q.deROI,926);eq(#q.breakdown,2);check(not M.history[A.Key(r.key)])
    local before=#T.calls();local v=view();eq(#v.data,1);eq(v.data[1].deProfit,1852);eq(#T.calls(),before)
end)
test('craft DE multiplies both recipe output and ingredient cost by craft count',function()
    reset();local r=recipe(1,3);local q=P:CraftDEQuote(r,2)
    eq(q.crafts,2);eq(q.quantity,6);eq(q.cost,400);eq(q.deNet,12312);eq(q.deProfit,11912)
    check(not P:CraftDEQuote(r,0));check(not P:CraftDEQuote(r,1.5));check(not P:CraftDEQuote(r,10001))
end)
test('craft DE never values missing ingredients or DE materials at zero',function()
    reset();local r=recipe(1,1,{{id=202,quantity=2}});check(not P:CraftDEQuote(r))
    eq(#view().data,0);eq(P.craftDECache.summary.missing,1)
    r.reagents={{id=201,quantity=2}};M:Remember(T.key(10938),'Essence',nil,0)
    check(not P:CraftDEQuote(r));P:Changed();eq(#view().data,0)
end)
test('craft DE includes unlearned recipes but filters unsupported ambiguous and incomplete outputs',function()
    reset();local good=recipe(1);local bad=recipe(2);bad.ownerVerified=false
    local incomplete=recipe(3);incomplete.incomplete=true
    local ambiguous=recipe(4);ambiguous.ambiguous=true
    local wand=recipe(5);wand.itemID=11287;wand.key=T.key(11287);wand.link='item:11287';T.setupItem(11287,2,2,10)
    local disabled=recipe(6);disabled.disabled=true
    local v=view();eq(#v.data,2);eq(v.data[1].recipe,good);eq(v.data[2].recipe,bad)
end)
test('craft DE keeps former professions for planning without granting crafting access',function()
    reset();recipe(1)
    GetProfessions=function()return 1 end;GetProfessionInfo=function()return 'Alchemy',nil,10,nil,nil,nil,171 end
    local v=view();eq(#v.data,1);check(not P:OwnDECraft(v.data[1]));check(not P:QueueDECraft(v.data[1].recipe,1))
    v.craftDEMode='This character';A.RefreshProfessions();finish();eq(#v.data,0);v.craftDEMode=nil
    GetProfessions,GetProfessionInfo=nil,nil
end)
test('craft DE ignores resale candidate exclusions and counts owned ingredients at market value',function()
    reset();local r=recipe(1);local original=A.CraftCandidateContext
    A.CraftCandidateContext=function()error('DE costs consulted resale candidates')end
    local originalStock=A.InventoryCount;A.InventoryCount=function()return 999 end
    local q=P:CraftDEQuote(r);eq(q.cost,200);eq(#q.missing,0)
    A.CraftCandidateContext=original;A.InventoryCount=originalStock
end)
test('craft DE invalidates cached profits on fee buffer cap and saved price changes',function()
    reset();recipe(1);view();local old=P.craftDECache
    A.db.priceCaps[10940]=100;A.RefreshProfessions();finish()
    check(P.craftDECache~=old);eq(P.craftDECache.rows[1].deNet,1128)
    A.db.settings.cut=10;A.db.settings.haircut=20;A.RefreshProfessions()
    eq(A.professionPanel.data[1].cut,5);eq(A.professionPanel.data[1].haircut,10)
    finish()
    eq(P.craftDECache.rows[1].deNet,950)
    price(201,1000);A.RefreshProfessions();finish();eq(#P.craftDECache.rows,1);eq(P.craftDECache.rows[1].deProfit,-1050)
end)
test('craft DE rounds ingredient costs up and includes break-even estimates without enabling queueing',function()
    reset();local r=recipe(1,1,{{id=201,quantity=2}})
    local old=A.ItemYields[101];A.ItemYields[101]={{id=10940,expected=2}}
    A.db.settings.cut=0;A.db.settings.haircut=0;price(10940,1);price(201,.9)
    local q=P:CraftDEQuote(r);eq(q.cost,2);eq(q.deNet,2);eq(q.deProfit,0)
    local v=view();eq(#v.data,1);v.rows[1].scripts.OnClick(v.rows[1])
    check(not P:ActionReady(v,4));check(not P:QueueDECraft(r,1));eq(P.craftDECache.summary.priced,1)
    A.ItemYields[101]=old
end)
test('craft DE obeys price age and observed-yield safeguards without requiring an output quote',function()
    reset();local r=recipe(1)
    check(A.SaveQuality({maxAgeHours=1,fullScan=false,minDays=0,minSamples=0}))
    check(P:CraftDEQuote(r));T.advance(3601);check(not P:CraftDEQuote(r))
    check(A.SaveQuality({maxAgeHours=0,fullScan=false,minDays=0,minSamples=1}));check(not P:CraftDEQuote(r))
end)
test('craft DE supports learned Forever materials outside the baseline material list',function()
    reset();local r=recipe(1);price(99999,1000);A.options.useLearned=true;A.options.minDESamples=1
    local item=A.ReadItem(r.link,r.itemID);item.key=r.key
    check(A.RecordDisenchant(item,{[99999]=2}))
    local q=P:CraftDEQuote(r);eq(q.deNet,1710);eq(q.deProfit,1510);eq(q.breakdown[1].id,99999)
    check(q.deSource:find('Observed Forever',1,true))
end)
test('craft DE processes at most 128 recipes per timed slice and pauses away from the page',function()
    reset();for i=1,600 do recipe(i)end
    A.SavedMarketRows();for _=1,100 do A.BackgroundTick()end
    local original=P.CraftDEQuote;local count=0
    P.CraftDEQuote=function(self,...)count=count+1;return original(self,...)end
    A.OpenProfessions('Craft -> DE');local before=#T.calls()
    while P.craftDEJob.catalogue.phase~='ready' do A.CraftDEWork(function()return true end);check(count<=128) end
    local beforeSlice=count;A.CraftDEWork(function()return true end);eq(count-beforeSlice,128)
    local paused=count
    P:SelectPage('Recipes');for _=1,10 do A.BackgroundTick()end;eq(count,paused)
    P:SelectPage('Craft -> DE');finish();eq(count,600);eq(#A.professionPanel.data,25);eq(P.craftDECache.summary.priced,600);eq(#T.calls(),before)
    local cache=P.craftDECache
    for _=1,50 do A.RefreshProfessions();A.BackgroundTick()end
    eq(P.craftDECache,cache);eq(count,600);check(not P.craftDEJob)
    P.CraftDEQuote=original
end)
test('craft DE retains completed rows during a local refresh and searches recipe profession or item ID',function()
    reset();recipe(10);recipe(20,2);local v=view()
    local old=v.data;price(201,101);A.RefreshProfessions();eq(v.data,old);check(P.craftDEJob);finish()
    eq(v.data[1].recipe.id,20)
    v.queryText='tailoring';A.RefreshProfessions();finish();eq(#v.data,2)
    v.queryText='101';A.RefreshProfessions();finish();eq(#v.data,2)
    v.queryText='craft 10';A.RefreshProfessions();finish();eq(#v.data,1);eq(v.data[1].recipe.id,10)
end)
test('craft DE selected live check queries only deduplicated ingredients and DE materials',function()
    reset();local r=recipe(1,1,{{id=10940,quantity=1},{id=201,quantity=2}})
    view();local before=#T.calls();P:RefreshCraftDEPrices(r);check(M:Busy());quotes()
    local queried={};local n=0
    for i=before+1,#T.calls()do local c=T.calls()[i]
        if c.name=='search'then queried[c.args[1].itemID]=true;n=n+1 end
        check(c.name~='browse' and c.name~='replicate' and c.name~='postItem' and c.name~='buyItem')
    end
    eq(n,3);check(queried[201] and queried[10940] and queried[10938]);check(not queried[101]);check(not M.pending)
end)
test('craft DE empty live material results remove profits and interrupted checks are explicit',function()
    reset();local r=recipe(1);view()
    P:RefreshCraftDEPrices(r);quotes(function(id)return id==10938 and {} or {{unitPrice=id==201 and 100 or 1000,quantity=30}}end)
    A.RefreshProfessions();finish();eq(#A.professionPanel.data,0)
    P:RefreshCraftDEPrices(r);M:Stop('Stopped');A.RefreshProfessions()
    check(P.status:find('stopped',1,true));check(not P.craftDECheck)
end)
test('craft DE tab exposes cost net and profit and queues only explicit whole craft counts',function()
    reset();local r=recipe(1);local v=view();local before=#T.calls()
    v.rows[1].scripts.OnClick(v.rows[1]);eq(plain(v.rows[1].amount:GetText()),A.PlainMoney(200))
    eq(plain(v.rows[1].status:GetText()),A.PlainMoney(2052));eq(plain(v.rows[1].profit:GetText()),A.PlainMoney(1852));check(v.rows[1].profit:IsShown())
    check(v.detail:GetText():find('Profit / craft:',1,true))
    v.options.scripts.OnClick();T.choose('Full breakdown');check(v.detail:GetText():find('80.0% per DE',1,true))
    v.options.scripts.OnClick();T.choose('Compact details')
    v.fields[1]:SetText('3');v.actions[4].scripts.OnClick()
    eq(#P:State().craftQueue,1);eq(P:State().craftQueue[1].count,3);eq(#T.calls(),before)
    price(201,5000);check(not P:QueueDECraft(r,1));eq(P:State().craftQueue[1].count,3)
    P:SelectPage('Recipes');check(not v.rows[1].profit:IsShown())
end)
test('craft DE queue revalidates the latest recipe after a reimport',function()
    reset();local old=recipe(1);view()
    local current=recipe(1,1,{{id=201,quantity=100}})
    check(not P:QueueDECraft(old,1));eq(#P:State().craftQueue,0)
    current.reagents={{id=201,quantity=1}}
    check(P:QueueDECraft(old,2));eq(P:State().craftQueue[1].count,2)
end)
test('craft DE keeps the top 25 across profits and losses and searches before applying the cap',function()
    reset();for i=40,1,-1 do recipe(i,1,{{id=201,quantity=i}})end
    local v=view();eq(#v.data,25);eq(P.craftDECache.summary.priced,40);eq(P.craftDECache.summary.profitable,20)
    for i,q in ipairs(v.data)do eq(q.recipe.id,i);eq(q.deProfit,2052-i*100)end
    check(T.plain(v.count:GetText()):find('Top 25 of 40 priced recipes',1,true))
    check(T.plain(v.status:GetText()):find('20 profitable',1,true))
    v.queryText='craft 40';A.RefreshProfessions();finish()
    eq(#v.data,1);eq(v.data[1].recipe.id,40);eq(v.data[1].deProfit,-1948);eq(P.craftDECache.summary.priced,1)
    eq(#T.calls(),0)
end)

test('craft DE displays the smallest losses in red when every priced recipe loses money',function()
    reset();for i=45,1,-1 do recipe(i,1,{{id=201,quantity=30+i}})end
    local v=view();eq(#v.data,25);eq(P.craftDECache.summary.profitable,0);eq(P.craftDECache.summary.unprofitable,45)
    for i,q in ipairs(v.data)do eq(q.recipe.id,i);eq(q.deProfit,2052-(30+i)*100)end
    check(not v.empty:IsShown());v.rows[1].scripts.OnClick(v.rows[1])
    eq(v.rows[1].profit:GetText(),A.ProfitText(A.Money(-1048),-1048))
    check(T.plain(v.detail:GetText()):find('Loss / craft: '..A.PlainMoney(1048),1,true))
    check(not P:ActionReady(v,4));v.actions[4].scripts.OnClick();eq(#P:State().craftQueue,0)
    local cached=P.craftDECache;for _=1,20 do A.RefreshProfessions();A.BackgroundTick()end
    eq(P.craftDECache,cached);eq(#T.calls(),0)
end)

test('craft DE caps partial work and resolves equal profits deterministically',function()
    reset();local expected={};for i=1,70 do recipe(i);expected[#expected+1]=tostring(i)end
    table.sort(expected);A.OpenProfessions('Craft -> DE')
    for _=1,1000 do
        local job=P.craftDEJob;if not job then break end
        check(#job.rows<=25);A.CraftDEWork(function()return true end)
    end
    finish();eq(#P.craftDECache.rows,25);eq(P.craftDECache.summary.priced,70)
    for i,q in ipairs(P.craftDECache.rows)do eq(tostring(q.recipe.id),expected[i])end
    local first=P.craftDECache.rows;price(201,110);A.RefreshProfessions();eq(A.professionPanel.data,first);finish()
    for i,q in ipairs(P.craftDECache.rows)do eq(tostring(q.recipe.id),expected[i])end
    eq(#T.calls(),0)
end)

test('craft DE analysis does not restart when the clock crosses a minute',function()
    reset();for i=1,100 do recipe(i)end
    A.SavedMarketRows();for _=1,100 do A.BackgroundTick()end
    A.OpenProfessions('Craft -> DE');A.CraftDEWork(function()return true end)
    local job=P.craftDEJob;local cursor=job.cursor
    T.advance(61);A.RefreshProfessions();eq(P.craftDEJob,job);eq(job.cursor,cursor)
    finish();eq(#P.craftDECache.rows,25);eq(P.craftDECache.summary.priced,100);eq(P.craftDECache,job)
end)

test('Craft DE keeps warm results across minutes and expires aged ingredient and output prices',function()
    reset();recipe(1);A.SaveQuality({maxAgeHours=1,fullScan=false,minDays=0,minSamples=0})
    view();local cache=P.craftDECache;eq(#cache.rows,1)
    T.advance(120);A.RefreshProfessions();finish();eq(P.craftDECache,cache)
    T.advance(3481);A.RefreshProfessions();finish();check(P.craftDECache~=cache);eq(#P.craftDECache.rows,0);eq(#T.calls(),0)
end)
