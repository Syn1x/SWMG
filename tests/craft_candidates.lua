local T=...
local A,M,F,test,eq,check=T.A,T.M,T.scan,T.test,T.eq,T.check
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.craftCache=nil;A.recipeRevision=0
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    A.Mailbox.job=nil
end
local function drain()for _=1,2000 do A.BackgroundTick()end end
local function row(id,price,commodity,level,suffix)
    local r=T.setupItem(id,commodity~=false and 1 or 2,commodity~=false and 7 or 4,10)
    r.minPrice,r.totalQuantity=price,20;r.itemKey.itemLevel=level or 0;r.itemKey.itemSuffix=suffix or 0
    F.item(id).maxStack=commodity~=false and 20 or 1
    return r
end
local function recipe(id,output,reagents,profession)
    local r={id=id,itemID=output,key=T.key(output),link='item:'..output,name='Craft '..id,output=1,
        ownerVerified=true,profession=profession or 'Alchemy',reagents=reagents or {{id=201,quantity=2}}}
    A.FeatureState().recipes[tostring(id)]=r;return r
end
local function seed(rows)F.start(rows,'summary');drain();return A.LatestMarketRecord()end
local function prepare()
    for _=1,1000 do
        if not M.sequence or M.sequence.phase=='queries' then return end
        A.BackgroundTick();T.tick()
    end
    error('Preparation did not finish')
end
local function finish(respond)
    for _=1,5000 do
        A.BackgroundTick();T.tick()
        if not M:Busy() then drain();return end
        local job=M.job
        if job and job.waiting then
            local rows=respond and respond(job)
            if rows=='fail' then M:Fail('Test unavailable')
            else
                if not rows then
                    local id=job.key.itemID
                    rows=job.commodity and {{unitPrice=id>=200 and 100 or 1000,quantity=30}}
                        or {{auctionID=id,quantity=1,buyoutAmount=1000,itemLink='item:'..id}}
                end
                F.listings(job.key.itemID,rows,job.commodity,true)
                T.event(job.commodity and 'COMMODITY_SEARCH_RESULTS_UPDATED' or 'ITEM_SEARCH_RESULTS_UPDATED',job.commodity and job.key.itemID or job.key)
            end
        end
    end
    error('Price checks did not finish')
end
local function counts()
    local result={};for _,c in ipairs(T.calls())do result[c.name]=(result[c.name] or 0)+1 end;return result
end

test('craft candidates use newest market prices and query only selected outputs and shared ingredients once',function()
    reset();local r1=recipe(1,101);local r2=recipe(2,102);local r3=recipe(3,103)
    seed({row(101,1000),row(102,1000),row(103,1000),row(201,100)})
    local source=seed({row(101,1000),row(102,150),row(103,900),row(201,100)})
    local identity=A.StorageIdentity(source);local pointer=A.db.scans[M.scope]
    A.RefreshCraftPrices();prepare();local s=M.sequence
    eq(s.candidates,2);eq(s.excluded,1);eq(#s.entries,3);check(s.plans[r2].excluded)
    check(not A.CraftQuote(r1).profit);finish()
    eq(counts().search,3);eq(counts().browse,2);check(not counts().bulk)
    eq(#A.CraftingRows(''),3);eq(A.CraftQuote(r1).profit,750);eq(A.CraftQuote(r3).profit,750)
    eq(A.CraftQuote(r2).profit,-58);eq(A.StorageIdentity(source),identity);eq(A.db.scans[M.scope],pointer)
end)

test('craft screening accounts for duplicate reagents average output fees and exact copper minimum',function()
    reset();local r=recipe(1,101,{{id=201,quantity=1},{id=201,quantity=1}});r.output=1.5
    seed({row(101,101),row(201,50)});A.FeatureState().filters.craftMinimum=44
    A.RefreshCraftPrices();prepare();eq(A.craftCandidateReport.excluded,1);eq(counts().search,nil);check(not M:Busy())
    A.FeatureState().filters.craftMinimum=43;A.RefreshCraftPrices();prepare();eq(M.sequence.candidates,1);eq(#M.sequence.entries,2)
    finish(function(job)return {{unitPrice=job.key.itemID==101 and 101 or 50,quantity=20}}end)
    eq(A.CraftQuote(r).profit,43)
end)

test('unknown craft prices remain candidates instead of borrowing older market quotes',function()
    reset();local r=recipe(1,101);seed({row(101,1000),row(201,100)})
    seed({row(101,nil),row(201,100)})
    A.RefreshCraftPrices();prepare();eq(M.sequence.candidates,1);eq(M.sequence.uncertain,1);eq(M.sequence.excluded,0)
    finish();eq(A.CraftQuote(r).profit,750)
end)

test('unclear noncommodity output starting prices cannot rule out possible crafts',function()
    reset();local r=recipe(1,101);seed({row(101,1,false),row(201,1000)})
    A.RefreshCraftPrices();prepare();eq(M.sequence.uncertain,1);eq(M.sequence.candidates,1);finish()
    check(A.CraftQuote(r).profit)
end)

test('noncommodity ingredient stacks use a conservative bound while live stack units determine final cost',function()
    reset();local r=recipe(1,101);local material=row(201,1000,false);F.item(201).maxStack=20
    seed({row(101,500),material});A.RefreshCraftPrices();prepare();eq(M.sequence.candidates,1)
    finish(function(job)if job.key.itemID==201 then return {{auctionID=201,quantity=5,buyoutAmount=2500,itemLink='item:201'}}end end)
    eq(A.CraftQuote(r).cost,1000);eq(A.CraftQuote(r).profit,-50);eq(#A.CraftingRows(''),1)
end)

test('current-character craft shortlist excludes other professions nontradeable and incomplete recipes',function()
    reset();recipe(1,101);local unlearned=recipe(2,102);unlearned.ownerVerified=false
    recipe(3,103,nil,'Blacksmithing');recipe(4,104);local incomplete=recipe(5,105);incomplete.incomplete=true
    seed({row(101,1000),row(102,1000),row(103,1000),row(104,1000),row(105,1000),row(201,100)})
    F.item(104).bindType=1
    GetProfessions=function()return 1 end;GetProfessionInfo=function()return 'Alchemy',0,75,150,0,0,171 end
    T.event('SKILL_LINES_CHANGED')
    A.FeatureState().filters.craftAccess='This character'
    A.RefreshCraftPrices();prepare();eq(M.sequence.learned,3);eq(M.sequence.candidates,1);eq(M.sequence.unsupported,2)
    eq(#M.sequence.entries,2);finish();eq(counts().search,2)
end)

test('selected profession narrows candidate scope and missing market data does not start a scan',function()
    reset();recipe(1,101);recipe(2,102,nil,'Cooking');A.RefreshCraftPrices();check(not M:Busy());eq(#T.calls(),0)
    check(M.status:find('Scan market once',1,true));seed({row(101,1000),row(102,1000),row(201,100)})
    A.FeatureState().filters.craftProfession='Cooking';A.RefreshCraftPrices();prepare();eq(M.sequence.candidates,1)
    eq(M.sequence.entries[1].itemID,102);finish();eq(counts().search,2)
end)

test('saved market preparation and recipe screening yield before network requests',function()
    reset();recipe(1,101);local rows={row(101,1000),row(201,100)}
    for id=10000,16000 do rows[#rows+1]={itemKey=T.key(id),minPrice=100,totalQuantity=1}end
    seed(rows);A.RefreshCraftPrices();T.tick();eq(M.sequence.phase,'index');check(M.sequence.sourceIndex<=151);check(not counts().search)
    local _,message=A.Scanner:Progress();check(message:find('Reading saved market',1,true))
    M:Stop('Stopped');T.tick();check(not M:Busy());check(not counts().search)
end)

test('craft candidate prices fail closed on timeout and do not present old quotes as refreshed profit',function()
    reset();local r=recipe(1,101);seed({row(101,1000),row(201,100)})
    M:Remember(T.key(101),'Potion',1000,10);M:Remember(T.key(201),'Herb',100,10);drain();eq(A.CraftQuote(r).profit,750)
    A.RefreshCraftPrices();finish(function(job)if job.key.itemID==201 then return 'fail'end end)
    check(not A.CraftQuote(r).profit);check(A.CraftQuote(r).status:find('incomplete',1,true));eq(A.craftCandidateReport.failures,1)
end)

test('cancelled checks keep unchecked recipes from appearing verified and ignore late responses',function()
    reset();local r=recipe(1,101);seed({row(101,1000),row(201,100)})
    M:Remember(T.key(101),'Potion',1000,10);M:Remember(T.key(201),'Herb',100,10)
    A.RefreshCraftPrices();prepare();T.tick();local n=#T.calls();M:Stop('Stopped by you')
    T.event('COMMODITY_SEARCH_RESULTS_UPDATED',101);eq(#T.calls(),n);check(not M:Busy())
    check(not A.CraftQuote(r).profit);check(A.CraftQuote(r).status:find('incomplete',1,true))
end)

test('sold-out outputs and missing material buyouts do not become zero-cost profitable recipes',function()
    reset();local a=recipe(1,101);local b=recipe(2,102,{{id=202,quantity=2}})
    seed({row(101,1000),row(102,1000),row(201,100),row(202,100)})
    A.RefreshCraftPrices();finish(function(job)if job.key.itemID==101 or job.key.itemID==202 then return {}end end)
    check(not A.CraftQuote(a).profit);check(not A.CraftQuote(b).profit);eq(#A.CraftingRows(''),2)
    for _,r in ipairs(A.CraftingRows(''))do check(r.profit==nil)end
end)

test('craft candidates resolve unique latest-market keys and never merge ambiguous variants',function()
    reset();local r=recipe(1,101);seed({row(101,1000,true,20),row(201,100,true,10)})
    A.RefreshCraftPrices();prepare();eq(M.sequence.plans[r].outputKey.itemLevel,20)
    eq(M.sequence.plans[r].reagentKeys[201].itemLevel,10);finish();eq(A.CraftQuote(r).profit,750)
    reset();r=recipe(1,101);seed({row(101,1000),row(201,100,true,10),row(201,100,true,20)})
    A.RefreshCraftPrices();prepare();eq(M.sequence.uncertain,1);check(M.sequence.plans[r].ambiguousReagents[201]);finish()
    check(not A.CraftQuote(r).profit)
    reset();r=recipe(1,101);seed({row(101,1000,true,10),row(101,1000,true,20),row(201,100)})
    A.RefreshCraftPrices();prepare();check(M.sequence.plans[r].outputAmbiguous);finish();check(not A.CraftQuote(r).profit)
end)

test('changes to crafting settings or recipe data cancel preparation without starting another scan',function()
    reset();recipe(1,101);seed({row(101,1000),row(201,100)});A.RefreshCraftPrices()
    A.FeatureState().filters.craftMinimum=123;T.tick();check(not M:Busy());check(not counts().search)
    A.RefreshCraftPrices();A.recipeRevision=A.recipeRevision+1;T.tick();check(not M:Busy());check(not counts().search)
end)

test('selected-recipe checks remain available without a market and can override excluded candidates',function()
    reset();local r=recipe(1,101);row(101,1000);row(201,100)
    A.RefreshCraftPrices(r);check(M.sequence and not M.sequence.craftCandidates);finish();eq(A.CraftQuote(r).profit,750)
    seed({row(101,100),row(201,100)});A.RefreshCraftPrices();prepare();check(not M:Busy());eq(A.CraftQuote(r).profit,-105)
    A.RefreshCraftPrices(r);finish();eq(A.CraftQuote(r).profit,750)
end)

test('recipe refresh UI starts a scoped refresh disables repeats and never performs an auction transaction',function()
    reset();recipe(1,101);seed({row(101,1000),row(201,100)});A.OpenSuite('Crafting')
    eq(A.suite.craftPriceAll:GetText(),'Refresh list');check(A.suite.craftPriceAll:IsShown());A.suite.craftPriceAll.scripts.OnClick();A.RefreshSuite()
    check(not A.suite.craftPriceAll.enabled);check(not A.suite.craftApply.enabled)
    check(M.sequence.listRefresh);check(not A.Scanner:Busy());A.UpdateProgress(A.suite.progress)
    check(A.suite.progress.text:GetText():find('Crafting: preparing',1,true));M:Stop('Test stop');A.RefreshSuite()
    check(A.suite.craftPriceAll.enabled);check(not M.pending);eq(#A.FeatureState().ledger,0)
    for _,c in ipairs(T.calls())do eq(c.name,'browse')end
end)

test('no-candidate result replaces outdated positive observations with source-scan losses without querying',function()
    reset();local r=recipe(1,101);seed({row(101,100),row(201,100)})
    T.advance(1);M:Remember(T.key(101),'Potion',1000,10);M:Remember(T.key(201),'Herb',100,10);drain();eq(#A.CraftingRows(''),1)
    A.RefreshCraftPrices();prepare();check(not M:Busy());eq(A.craftCandidateReport.excluded,1);check(not counts().search)
    local rows=A.CraftingRows('');eq(#rows,1);eq(rows[1].cost,200);eq(rows[1].profit,-105)
    check(rows[1].status:find('Not checked live',1,true));check(not counts().search)
    A.FeatureState().filters.craftProfitOnly=true;eq(#A.CraftingRows(''),0)
end)

test('excluded comparison quotes use source-scan age even when newer observed prices exist',function()
    reset();local r=recipe(1,101);seed({row(101,100),row(201,100)})
    A.RefreshCraftPrices();prepare();check(not M:Busy());eq(A.CraftQuote(r).profit,-105)
    T.advance(7200);M:Remember(T.key(101),'Potion',1000,10);M:Remember(T.key(201),'Herb',100,10);drain()
    A.SaveQuality({maxAgeHours=1,fullScan=false,minDays=0,minSamples=0})
    local q=A.CraftQuote(r);check(q.scanOnly);eq(q.profit,-105);check(not A.QualityCraft(q));eq(#A.CraftingRows(''),0)
    check(not counts().search)
end)

test('partial-source provenance and high-value copper prices remain explicit',function()
    reset();recipe(1,101);local source=seed({row(101,200000000),row(201,150000000)})
    source.meta.complete=false;source.meta.status='Partial';A.archiveRevision=A.archiveRevision+1
    A.RefreshCraftPrices();prepare();eq(A.craftCandidateReport.excluded,1);check(M.status:find('partial',1,true));check(not counts().search)
end)

test('market data remains immutable and a new market invalidates the prior crafting shortlist',function()
    reset();local r=recipe(1,101);local source=seed({row(101,100),row(201,100)})
    local identity=A.StorageIdentity(source);A.RefreshCraftPrices();prepare();eq(A.craftCandidateReport.excluded,1)
    eq(A.StorageIdentity(source),identity);eq(A.LatestMarketRecord(),source)
    seed({row(101,1000),row(201,100)});check(not A.CraftCandidateContext(r))
    A.RefreshCraftPrices();finish();eq(A.CraftQuote(r).profit,750)
end)

test('cold crafting key metadata gets a bounded wait and still obeys the shared server throttle',function()
    reset();recipe(1,101);seed({row(101,1000),row(201,100)});F.info(101,nil)
    A.RefreshCraftPrices();prepare();check(M.sequence.keyWait);check(not counts().search)
    local _,message=A.Scanner:Progress();check(message:find('Loading crafting item details',1,true))
    T.tick(10);check(not counts().search);F.info(101,{quality=1,isCommodity=true,isEquipment=false});F.ready(false)
    T.tick();check(not counts().search);F.ready(true);finish();eq(counts().search,2);eq(A.craftCandidateReport.failures,0)
end)

test('closing the AH or switching characters cancels craft preparation without network traffic',function()
    reset();recipe(1,101);seed({row(101,1000),row(201,100)});A.RefreshCraftPrices();T.event('AUCTION_HOUSE_CLOSED')
    T.tick();check(not M:Busy());check(not counts().search);A.ahOpen=true
    A.RefreshCraftPrices();local scope=M.scope;M.scope=scope..'-alt';T.tick();check(not M:Busy());check(not counts().search)
    M.scope=scope;A.InitFeatures()
end)

test('fractional copper stack unit quotes replace older ingredient costs during candidate checks',function()
    reset();local r=recipe(1,101);seed({row(101,1000),row(201,1,false)});F.item(201).maxStack=20
    M:Remember(T.key(201),'Material',100,20);A.RefreshCraftPrices()
    finish(function(job)if job.key.itemID==201 then return {{auctionID=201,quantity=5,buyoutAmount=1,itemLink='item:201'}}end end)
    T.near(A.PriceStats(T.key(201)).price,.2);T.near(A.CraftQuote(r).cost,.4);T.near(A.CraftQuote(r).profit,949.6)
end)

local function finishPages(rows)
    F.browse(rows,true);T.tick();T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
    for _=1,1000 do
        T.tick();A.BackgroundTick()
        if not A.Scanner:Busy() then drain();return end
    end
    error('Recipe market refresh did not finish')
end

test('recipe refresh batches hundreds of recipes into market pages with zero item searches',function()
    reset();local rows={row(201,100)}
    for i=1,250 do recipe(i,1000+i);rows[#rows+1]=row(1000+i,1000) end
    A.RefreshLearnedCraftPrices();check(A.Scanner:Busy());check(not M:Busy());T.tick()
    F.browse({rows[1]},false);T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');T.tick()
    eq(counts().browse,1);eq(counts().moreBrowse,1)
    finishPages(rows)
    eq(counts().search,nil);eq(counts().bulk,nil);eq(A.snapshot.method,'summary');check(A.snapshot.complete)
    eq(A.snapshot.marketCount,251);check(A.LatestMarketRecord());check(not M.pending)
    eq(A.CraftQuote(A.FeatureState().recipes['250']).profit,750)
end)

test('recipe page refresh updates profits and losses despite view filters and preserves them',function()
    reset();local a=recipe(1,101);local b=recipe(2,102,nil,'Cooking')
    local old=seed({row(101,100),row(102,1000),row(201,100)})
    local f=A.FeatureState().filters
    f.craftProfession='Engineering';f.crafting='hidden';f.craftMinimum=999999;f.craftProfitOnly=true;f.craftAccess='Known alts'
    A.RefreshLearnedCraftPrices();finishPages({row(101,1000),row(102,10),row(201,100)})
    check(A.LatestMarketRecord()~=old);eq(A.CraftQuote(a).profit,750);eq(A.CraftQuote(b).profit,-191)
    eq(f.craftProfession,'Engineering');eq(f.crafting,'hidden');eq(f.craftAccess,'Known alts');check(f.craftProfitOnly)
    eq(counts().search,nil)
    f.craftProfession=nil;f.crafting='';f.craftMinimum=0;f.craftProfitOnly=false;f.craftAccess='All recipes'
    A.OpenSuite('Crafting');drain();eq(#A.suite.data,2);eq(A.suite.data[2].profit,-191)
end)

test('recipe page refresh labels absent items as historical estimates and explicit sold-out checks stay unpriced',function()
    reset();local a=recipe(1,101);local b=recipe(2,102,{{id=202,quantity=1}})
    seed({row(101,2000),row(102,2000),row(201,100),row(202,100)})
    eq(A.CraftQuote(a).profit,1700)
    A.RefreshLearnedCraftPrices();finishPages({row(101,2000),row(202,100)})
    check(A.CraftQuote(a).historical);check(A.CraftQuote(b).historical);eq(counts().search,nil)
    T.advance(1);M:Remember(T.key(201),'Herb',nil,0);M:Remember(T.key(102),'Output',nil,0)
    check(not A.CraftQuote(a).profit);check(not A.CraftQuote(b).profit)
end)

test('selected recipe still checks exact output and shared material listings after page refresh',function()
    reset();local a=recipe(1,101,{{id=201,quantity=1},{id=201,quantity=1}})
    A.RefreshLearnedCraftPrices();finishPages({row(101,10),row(201,100)})
    eq(A.CraftQuote(a).profit,-191);eq(counts().search,nil)
    A.RefreshCraftPrices(a);finish();eq(counts().search,2);eq(A.CraftQuote(a).profit,750)
end)

test('recipe page refresh obeys throttle and can stop and retry without a per-item fallback',function()
    reset();local a=recipe(1,101);F.ready(false)
    A.RefreshLearnedCraftPrices();T.tick();eq(#T.calls(),0)
    A.Scanner:Stop('Stopped by you');F.ready(true);T.tick();check(not A.Scanner:Busy());eq(#T.calls(),0)
    A.RefreshLearnedCraftPrices();finishPages({row(101,1000),row(201,100)})
    eq(counts().browse,1);eq(counts().search,nil);eq(A.CraftQuote(a).profit,750)
end)

test('recipe page refresh rejects imports closed AH and pending purchases without changing reports',function()
    reset();local sentinel={};A.craftSelectedReport=sentinel
    A.Profession.importJob={};A.RefreshLearnedCraftPrices();check(not A.Scanner:Busy());A.Profession.importJob=nil
    A.ahOpen=false;A.RefreshLearnedCraftPrices();check(not A.Scanner:Busy());A.ahOpen=true
    M.pending={};A.RefreshLearnedCraftPrices();check(not A.Scanner:Busy());M.pending=nil
    eq(A.craftSelectedReport,sentinel);eq(#T.calls(),0)
    A.RefreshLearnedCraftPrices();T.event('AUCTION_HOUSE_CLOSED');T.tick();check(not A.Scanner:Busy());eq(#T.calls(),0)
end)

test('recipe page refresh works for built-in recipes without an imported profession book',function()
    reset();A.BuiltinRecipes={Alchemy={{s=1,i=101,n='Unknown craft',c=1,q=1,r={{201,2}}}}}
    A.RefreshLearnedCraftPrices();finishPages({row(101,1000),row(201,100)})
    A.OpenSuite('Crafting');drain();eq(#A.suite.data,1);eq(A.suite.data[1].profit,750);eq(counts().search,nil)
end)

test('recipe page refresh keeps noncommodity starting asks marked as estimates',function()
    reset();local a=recipe(1,101)
    A.RefreshLearnedCraftPrices();finishPages({row(101,1000,false),row(201,100)})
    local q=A.CraftQuote(a);check(q.starting);check(q.savedEstimate);check(q.status:find('may be a bid',1,true))
    check(not q.outputQuote.checked);eq(counts().search,nil)
end)

test('recipe page refresh timeout preserves a partial scan and never launches item checks',function()
    reset();A.RefreshLearnedCraftPrices();T.tick()
    F.browse({row(101,1000)},false);T.event('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');T.tick();T.tick(46)
    check(not A.Scanner:Busy());check(not A.snapshot.complete);eq(A.snapshot.marketCount,1)
    eq(counts().search,nil);check(A.status:find('Partial',1,true))
end)

test('recipe refresh reports missing catalogue API without discarding previous craft context',function()
    reset();local api=C_AuctionHouse.SendBrowseQuery;C_AuctionHouse.SendBrowseQuery=nil
    local sentinel={};A.craftSelectedReport=sentinel
    local ok,err=pcall(A.RefreshLearnedCraftPrices);C_AuctionHouse.SendBrowseQuery=api;check(ok,err)
    check(not A.Scanner:Busy());eq(A.craftSelectedReport,sentinel);eq(#T.calls(),0)
    check(M.status:find('Client API unavailable',1,true))
end)
