local T=...
local A,M,P,F,test,eq,check,near=T.A,T.M,T.A.Profession,T.scan,T.test,T.eq,T.check,T.near
local data,questAPI,levelAPI=A.Writs,C_QuestLog,UnitLevel
local done,active,level
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.options.conservative=false
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo,C_TradeSkillUI=nil,nil,nil,nil,nil
    done,active,level={},{},32;UnitLevel=function()return level end
    C_QuestLog={IsQuestFlaggedCompleted=function(id)return done[id]==true end,IsOnQuest=function(id)return active[id]==true end}
    A.Writs={
        {id=501,quest=901,itemID=101,name='Bright Potion',quantity=1,rep=175,minLevel=10,profession='Alchemy',tier='Journeyman',npc='Tester',zone='Wetlands',x=50.2,y=37.7},
        {id=502,quest=902,itemID=102,name='Cloth Vest',quantity=1,rep=225,minLevel=10,profession='Tailoring',tier='Expert'}}
    for _,id in ipairs({101,102,201,202,501,502})do T.setupItem(id,1,7,1);F.item(id).name='Item name '..id;F.item(id).maxStack=200 end
    M:Remember(T.key(501),'Potion writ',100,20);M:Remember(T.key(502),'Vest writ',1000,20)
    M:Remember(T.key(101),'Bright Potion',1000,500);M:Remember(T.key(102),'Cloth Vest',200,50)
    M:Remember(T.key(201),'Herb',100,500);M:Remember(T.key(202),'Vial',10,500)
    return P:State()
end
local function recipe(output,yield,ingredients)
    local r={id=11,itemID=output or 101,key=T.key(output or 101),name='Bright Potion',profession='Alchemy',ownerVerified=true,
        output=yield or 1,reagents=ingredients or {{id=201,quantity=2,name='Herb'}}}
    P:State().recipes['11']=r;P:Changed();return r
end
local function settle()
    for _=1,1000 do A.BackgroundTick();A.RefreshProfessions();if not P.writJob then return end end
    error('Writ work did not finish')
end
local function view()
    A.OpenProfessions('Writs');settle();return A.professionPanel
end
local function row(id)
    for _,r in ipairs(A.professionPanel.data)do if r.writ.id==id then return r end end
end
test('bundled writ catalogue contains all 150 unique quests with verified quantities levels and base reputation',function()
    eq(#data,150);local ids,quests,tiers={},{},{}
    for _,w in ipairs(data)do
        check(not ids[w.id] and not quests[w.quest]);ids[w.id],quests[w.quest]=true,true
        eq(w.minLevel,({Journeyman=10,Expert=20,Artisan=35})[w.tier]);check(w.quantity>=1);check(w.itemID>0 and w.spellID>0)
        eq(w.rep,({Journeyman=175,Expert=225,Artisan=300})[w.tier]);tiers[w.tier]=(tiers[w.tier]or 0)+1
        eq(A.WritTiers[w.tier].pouchMax,({Journeyman=10000,Expert=25000,Artisan=60000})[w.tier])
        if w.itemID==8069 then eq(w.quantity,200)end
    end
    eq(tiers.Journeyman,45);eq(tiers.Expert,60);eq(tiers.Artisan,45)
end)
test('writ rankings use the cheapest accessible stocked vendor or fall back to the AH',function()
    local s=reset()
    local function offer(name,price,stock,restricted)
        return {id=101,key=T.key(101),at=time(),bundle=1,price=price,available=stock,vendor=name,restricted=restricted}
    end
    s.vendorQuotes[101]=offer('Locked',1,-1,true)
    s.vendorStock={cheap=offer('Available',50,1,false),out=offer('Empty',5,0,false)}
    view();eq(row(501).buyPart.vendor,'Available');eq(row(501).total,150)
    s.vendorStock.cheap.restricted=true;P:Changed();A.RefreshProfessions();settle()
    eq(row(501).buyPart.method,'AH');eq(row(501).total,1100)
end)
test('unchanged writ prices survive a minute boundary and expire at the quality cutoff',function()
    reset();A.SaveQuality({fullScan=false,maxAgeHours=1,minDays=0,minSamples=0});view()
    local cache=P.writCache;T.advance(61)
    local rows,_,pending=P:WritRows('');eq(rows,cache.rows);check(not pending);check(cache.refreshAt)
    T.advance(cache.refreshAt-time()+1);rows,_,pending=P:WritRows('');check(pending)
end)
test('writ ranking includes purchase of the writ and supports total cost versus cost per reputation',function()
    reset();local v=view();eq(#v.data,2);eq(v.data[1].writ.id,502);eq(row(501).total,1100);eq(row(502).total,1200)
    near(row(501).perRep,1100/175);eq(P:WritSettings().sort,'Rep');eq(v.modeButton:GetText(),'Lowest cost / rep')
    P:WritSettings().sort='Total';A.RefreshProfessions();settle();eq(v.data[1].writ.id,501)
    eq(#T.calls(),0)
end)
test('maximum pouch sort can reverse the upfront ranking and keeps the purchase total intact',function()
    reset();M:Remember(T.key(502),'Vest writ',11000,20)
    local v=view();eq(v.data[1].writ.id,501);near(row(501).bestCasePerRep,(1100-10000)/175)
    v.modeButton.scripts.OnClick();T.choose('Best case / rep');settle()
    eq(v.data[1].writ.id,502);eq(T.plain(v.profitHeading:GetText()),'Best case / rep')
    eq(row(502).total,11200);near(row(502).bestCasePerRep,(11200-25000)/225)
    v.selected=row(502);A.RefreshProfessions()
    local prices=v.writBuy.prices;local text=T.plain(prices.limits:GetText())
    check(text:find('Pouch up to '..A.PlainMoney(25000),1,true))
    check(text:find('Best case / rep: '..A.PlainMoney(math.ceil(-13800/225)),1,true))
    check(T.plain(prices.total:GetText()):find(A.PlainMoney(11200),1,true))
    M:Remember(T.key(502),'Vest writ',24800,20);A.RefreshProfessions();settle();eq(row(502).bestCasePerRep,0)
    M:Remember(T.key(502),'Vest writ',nil,0);A.RefreshProfessions();settle()
    eq(row(502).bestCasePerRep,nil);eq(v.data[#v.data].writ.id,502)
    check(T.plain(prices.limits:GetText()):find('Best case / rep: --',1,true))
end)
test('writs compare known crafting recipes with finished-item prices without using unlearned or alt recipes',function()
    local s=reset();local r=recipe();view();eq(row(501).route,'Craft');eq(row(501).total,300)
    s.recipes={};A.BuiltinRecipes={Alchemy={{s=11,i=101,n='Bright Potion',c=1,r={{201,2,'Herb'}}}}}
    A.db.features[M.scope:gsub('[^/]+$','Alt')]={interface=16001,characterName='Alt',recipes={['11']=r},recipeBook={}}
    P:Changed();A.RefreshProfessions();settle();eq(row(501).route,'Buy item');eq(row(501).total,1100);eq(#T.calls(),0)
end)
test('writ craft costs round to whole guaranteed-yield batches including ammunition quantities',function()
    reset();local r=recipe(101,2.5);r.minimumOutput=2;A.Writs[1].quantity=5;view()
    eq(row(501).crafts,3);eq(row(501).total,700)
    r.output,r.minimumOutput=200,200;A.Writs[1].quantity=200;P:Changed();A.RefreshProfessions();settle()
    eq(row(501).crafts,1);eq(row(501).total,300)
end)
test('writs keep unknown costs unranked and can craft when the finished item has no price',function()
    reset();recipe();M:Remember(T.key(101),'Bright Potion',nil,0);view();eq(row(501).total,300)
    M:Remember(T.key(201),'Herb',nil,0);A.RefreshProfessions();settle();eq(row(501).total,nil)
    eq(A.professionPanel.data[1].writ.id,502);eq(A.professionPanel.data[2].status,'Missing price')
    M:Remember(T.key(101),'Bright Potion',1000,500);A.RefreshProfessions();settle();eq(row(501).total,1100)
    M:Remember(T.key(501),'Potion writ',nil,0);A.RefreshProfessions();settle();eq(row(501).total,nil)
end)
test('writs reject a supply route with insufficient saved stock or malformed recipe materials',function()
    reset();local r=recipe();M:Remember(T.key(201),'Herb',100,1);view();eq(row(501).total,1100)
    M:Remember(T.key(201),'Herb',100,500);r.reagents={{id=201,quantity=1},{id=202,quantity=-1}}
    P:Changed();A.RefreshProfessions();settle();eq(row(501).total,1100)
    r.output='invalid';P:Changed();A.RefreshProfessions();settle();eq(row(501).total,1100)
end)
test('writ bag stock excludes materials reserved for other recipes and combines duplicate reagents',function()
    local s=reset();recipe(101,1,{{id=201,quantity=1,name='Herb'},{id=201,quantity=1,name='Herb'}})
    A.Writs[1].quantity=5
    T.bag({itemID=201,hyperlink='item:201',stackCount=6})
    s.craftShopping={items={},orders={other={at=time(),amounts={[A.Key(T.key(201))]=4}}}}
    view();eq(row(501).total,900);eq(#row(501).parts,2);eq(row(501).parts[2].have,2);eq(row(501).parts[2].need,8)
    eq(s.craftShopping.orders.other.amounts[A.Key(T.key(201))],4)
end)
test('owned writs reduce cash needed but disabling bag credit restores the full unknown cost',function()
    reset();M:Remember(T.key(501),'Potion writ',nil,0);T.bag({itemID=501,hyperlink='item:501',stackCount=1})
    view();eq(row(501).writPart.cost,0);eq(row(501).total,1000)
    P:WritSettings().owned=false;A.RefreshProfessions();settle();eq(row(501).total,nil);eq(#T.calls(),0)
end)
test('accepted writ quests do not require a second writ and completed writs stay hidden on this character',function()
    reset();active[901]=true;M:Remember(T.key(501),'Potion writ',nil,0);view();eq(row(501).total,1000)
    done[901]=true;T.event('QUEST_TURNED_IN',901);A.RefreshProfessions();settle();check(not row(501))
    P:WritSettings().available=false;A.RefreshProfessions();settle();check(row(501).done);eq(#A.professionPanel.data,1);eq(A.professionPanel.data[1].writ.id,501)
    done[901]=false;P:WritSettings().available=true;T.event('DAILY_QUESTS_RESET');A.RefreshProfessions();settle();check(not row(501))
end)
test('writ availability follows character level and keeps all locked entries accessible through Options',function()
    reset();level=9;view();eq(#A.professionPanel.data,0)
    P:WritSettings().available=false;A.RefreshProfessions();settle();eq(#A.professionPanel.data,2);check(not row(501).eligible)
    P:WritSettings().available=true;level=10;T.event('PLAYER_LEVEL_UP',10);A.RefreshProfessions();settle();eq(#A.professionPanel.data,2)
end)
test('writ estimates honor price-age safeguards and never treat filtered inputs as free',function()
    reset();recipe();T.advance(7200);A.SaveQuality({maxAgeHours=1,fullScan=false,minDays=0,minSamples=0});view()
    eq(row(501).total,nil);eq(row(502).total,nil);eq(A.professionPanel.data[1].perRep,nil)
end)
test('writ vendor costs include whole bundles and reject insufficient or extended-currency offers',function()
    local s=reset();recipe();s.vendorQuotes[201]={key=T.key(201),at=time(),bundle=5,price=50,available=-1,vendor='Herb vendor'}
    view();eq(row(501).total,150);eq(row(501).parts[2].method,'Vendor');eq(row(501).parts[2].buyQuantity,5)
    s.vendorQuotes[201].available=1;P:Changed();A.RefreshProfessions();settle();eq(row(501).total,300)
    s.vendorQuotes[201].available=-1;s.vendorQuotes[201].extended=true;P:Changed();A.RefreshProfessions();settle();eq(row(501).total,300)
    s.vendorQuotes[201].extended=false;s.vendorQuotes[201].price=math.huge;P:Changed();A.RefreshProfessions();settle();eq(row(501).total,300)
end)
test('warm writ tab switches reuse cost rows without rebuilding the recipe catalogue or sending queries',function()
    reset();recipe();local v=view();local rows=v.data;local quote,catalogue=P.WritQuote,P.DECatalogueStep;local work=0
    P.WritQuote=function(...)work=work+1;return quote(...)end
    P.DECatalogueStep=function(...)work=work+1;return catalogue(...)end
    for _=1,20 do A.OpenProfessions('Cooldowns');A.OpenProfessions('Writs');settle()end
    eq(v.data,rows);eq(work,0);eq(#T.calls(),0)
    P.WritQuote,P.DECatalogueStep=quote,catalogue
end)
test('writ filters use separate dropdowns and preserve other profession page settings',function()
    reset();local v=view();local old=P:CraftDEProfession()
    v.professionFilter.scripts.OnClick();T.choose('Tailoring');settle();eq(#v.data,1);eq(v.data[1].writ.id,502);eq(P:CraftDEProfession(),old)
    v.modeButton.scripts.OnClick();T.choose('Lowest total');settle();eq(P:WritSettings().sort,'Total')
    v.professionFilter.scripts.OnClick();T.choose('All professions');settle()
    v.query:SetText('Wetlands');v.searchButton.scripts.OnClick();settle();eq(#v.data,1);eq(v.data[1].writ.id,501)
    eq(#T.calls(),0)
end)
test('writ list and details show costs reputation materials and locations without enabling offline trades',function()
    reset();recipe();local v=view();v.rows[1].scripts.OnClick(v.rows[1]);v.writBuy.details.scripts.OnClick();local detail=T.plain(v.detail:GetText())
    check(detail:find('175 base reputation',1,true));check(detail:find('Wetlands',1,true));check(detail:find('Herb x 2',1,true))
    check(v.profitHeading:IsShown() and v.batchHeading:IsShown());check(not v.batchHelp:IsShown())
    A.ahOpen=false;A.RefreshProfessions();for i=1,3 do check(not v.actions[i].enabled)end;eq(#T.calls(),0)
    A.ahOpen=true;A.OpenProfessions('Craft -> DE');eq(v.profitHeading:GetText(),A.ValueText('Profit / craft','positive',true))
    eq(v.batchHeading:GetText(),'Odds 1/5/10')
end)
test('writ live refresh is explicit limited to selected IDs and cannot place a transaction',function()
    reset();recipe(101,1,{{id=201,quantity=1},{id=201,quantity=1}});view();eq(#T.calls(),0)
    P:CheckWritPrices(row(501));check(M.sequence);eq(#M.sequence.entries,3)
    local seen={};for _,key in ipairs(M.sequence.entries)do check(not seen[key.itemID]);seen[key.itemID]=true end
    check(seen[501] and seen[101] and seen[201]);check(not M.pending);check(not A.Scanner:Busy())
    M:Stop('End test');check(not M.sequence)
end)
test('writ work yields pauses offscreen and separates cached results by character',function()
    reset();local w=A.Writs[1];A.Writs={}
    for i=1,150 do local r={};for k,x in pairs(w)do r[k]=x end;r.id=500+i;r.quest=900+i;A.Writs[i]=r end
    A.OpenProfessions('Writs');local job=P.writJob;A.WritWork(A.WorkBudget(2,100));check(P.writJob);check(job.index<=3)
    A.OpenProfessions('Cooldowns');local index=job.index;for _=1,10 do A.BackgroundTick()end;eq(job.index,index)
    A.OpenProfessions('Writs');settle();eq(#A.professionPanel.data,150)
    local scope=M.scope;M.scope=scope:gsub('[^/]+$','NewCharacter');A.InitFeatures()
    local rows=P:WritRows('');eq(#rows,0);M.scope=scope;A.InitFeatures();eq(#T.calls(),0)
end)
test('new saved prices invalidate writ estimates without requiring a full market scan',function()
    reset();recipe();view();eq(row(501).total,300);local rows=A.professionPanel.data
    T.advance(1);M:Remember(T.key(201),'Herb',600,500);A.RefreshProfessions();settle()
    check(A.professionPanel.data~=rows);eq(row(501).route,'Buy item');eq(row(501).total,1100);eq(#T.calls(),0)
end)
test('writ destination catalogue separates zones caches groups and keeps unknown locations explicit',function()
    reset();A.Writs=data;local index=P:WritDestinations();eq(index.unknown,86)
    eq(index.byKey['Wetlands\031Kixxle'].count,5);eq(P:WritDestinations(),index)
    reset();A.Writs[2].npc,A.Writs[2].zone='Tester','Duskwood'
    index=P:WritDestinations();eq(#index.zones,2);check(index.byKey['Wetlands\031Tester']~=index.byKey['Duskwood\031Tester'])
    eq(P:WritDestinationText({}),'Unknown destination');eq(#T.calls(),0)
end)

test('writ destination menus filter NPCs zones and unknowns locally with other filters',function()
    reset();local v=view()
    v.writDestination.scripts.OnClick();T.choose('Wetlands (1) >');T.choose('Tester (1)')
    eq(#v.data,0);settle();eq(#v.data,1);eq(v.data[1].writ.id,501)
    eq(P:WritSettings().destination,'Wetlands\031Tester');eq(v.writDestination:GetText(),'Deliver to: Tester')
    v.professionFilter.scripts.OnClick();T.choose('Tailoring');settle();eq(#v.data,0)
    v.professionFilter.scripts.OnClick();T.choose('All professions');settle();eq(#v.data,1)
    v.writDestination.scripts.OnClick();T.choose('Unknown destination (1)');settle();eq(v.data[1].writ.id,502)
    eq(P:WritSettings().zone,nil);eq(P:WritDestinationText(v.data[1].writ),'Unknown destination')
    v.writDestination.scripts.OnClick();T.choose('All destinations');settle();eq(#v.data,2)
    v.query:SetText('tester');v.searchButton.scripts.OnClick();settle();eq(#v.data,1);eq(v.data[1].writ.id,501)
    v.query:SetText('');v.searchButton.scripts.OnClick();settle()
    v.writDestination.scripts.OnClick();T.choose('Wetlands (1) >');T.choose('All in Wetlands');settle()
    eq(P:WritSettings().zone,'Wetlands');eq(P:WritSettings().destination,nil);eq(#v.data,1);eq(#T.calls(),0)
end)

test('writ destination sorting groups matching turn-ins and leaves unknown destinations last',function()
    reset();local base=A.Writs[1];local extra={};for k,x in pairs(base)do extra[k]=x end
    extra.id,extra.quest=503,903;A.Writs[3]=extra
    A.Writs[2].npc,A.Writs[2].zone='Another','Arathi Highlands'
    local unknown={};for k,x in pairs(base)do unknown[k]=x end
    unknown.id,unknown.quest,unknown.zone,unknown.npc=504,904,nil,nil;A.Writs[4]=unknown
    local v=view();v.modeButton.scripts.OnClick();T.choose('By destination');settle()
    eq(v.data[1].writ.id,502);eq(v.data[2].writ.id,501);eq(v.data[3].writ.id,503);eq(v.data[4].writ.id,504)
    eq(v.modeButton:GetText(),'By destination');eq(#T.calls(),0)
end)

test('writ destination changes clear prepared purchases and stale menu callbacks cannot change another page',function()
    reset();local v=view();v.rows[1].scripts.OnClick(v.rows[1])
    A.craftMaterialOrder={writ=501,ready=true,prepared={}}
    v.writDestination.scripts.OnClick();T.choose('Unknown destination (1)')
    eq(v.selected,nil);check(not A.craftMaterialOrder or not A.craftMaterialOrder.ready);settle()
    v.writDestination.scripts.OnClick();local entry=A.actionMenu.rows[1].entry
    A.OpenProfessions('Recipes');entry.action();eq(P:WritSettings().destination,'?')
    A.OpenProfessions('Writs');settle();v.writDestination.scripts.OnClick();entry=A.actionMenu.rows[1].entry
    M.pending={};entry.action();eq(P:WritSettings().destination,'?');M.pending=nil;A.CloseActionMenu()
    eq(#T.calls(),0)
end)

test('flat writ lists scroll with the wheel and scrollbar and restore other profession controls',function()
    reset();local w=A.Writs[1];A.Writs={}
    for i=1,23 do local r={};for k,x in pairs(w)do r[k]=x end;r.id=500+i;r.quest=900+i;A.Writs[i]=r end
    local v=view();eq(v.visibleRows,15);check(not v.rows[1].groupTitle:IsShown());check(v.rows[15]:IsShown())
    check(not v.previousPage:IsShown() and not v.nextPage:IsShown());check(v.writScroll:IsShown())
    v.rows[1].scripts.OnMouseWheel(v.rows[1],-1);eq(v.offset,3);eq(v.rows[1].data,v.data[4])
    v.writScroll:SetValue(8);eq(v.offset,8);eq(v.rows[1].data,v.data[9])
    v.rows[15].scripts.OnClick(v.rows[15]);eq(v.selected,v.data[23])
    A.OpenProfessions('Recipes');check(not v.writDestination:IsShown());check(not v.rows[1].groupTitle:IsShown());eq(v.visibleRows,15)
    check(not v.writScroll:IsShown() and v.writWheel:IsShown());check(v.rows[1].wheelEnabled)
    A.OpenProfessions('First Aid');eq(v.visibleRows,13);check(not v.writDestination:IsShown())
    A.OpenProfessions('Writs');settle();eq(v.visibleRows,15);check(not v.rows[1].groupTitle:IsShown());eq(#T.calls(),0)
end)

local function groupedFixture()
    reset();A.Writs[2].npc,A.Writs[2].zone='Tailor','Duskwood'
    local function add(base,id,price)
        local w={};for k,x in pairs(A.Writs[base])do w[k]=x end
        w.id,w.quest=id,id+400;A.Writs[#A.Writs+1]=w
        T.setupItem(id,1,7,1);M:Remember(T.key(id),'Writ '..id,price,20);return w
    end
    add(1,503,9000);add(2,504,1200)
    local w=add(2,505,1);w.npc,w.zone=nil,nil
    add(1,506,nil);add(1,507,1).minLevel=99;add(1,508,1);done[908]=true
    P:WritSettings().available=true;P:WritSettings().sort='DestinationCost'
    return view()
end

test('writ location averages use cheapest eligible priced turn-ins with honest partial counts',function()
    local v=groupedFixture();local groups=P.writCache.summary.groups
    eq(#groups,3);eq(groups[1].name,'Tailor - Duskwood');eq(groups[1].count,2);eq(groups[1].target,5);eq(groups[1].average,1300)
    eq(groups[2].count,2);eq(groups[2].average,5550);eq(groups[2].missing,1)
    eq(groups[3].key,'?');eq(groups[3].average,nil)
    check(T.plain(P:WritGroupAverage(groups[1])):find('Avg 2/5:',1,true))
    eq(v.rows[1].data,nil);eq(v.rows[1].writGroup,groups[1]);eq(v.rows[2].data.writ.id,502)
    v.rows[2].scripts.OnClick(v.rows[2]);local selected=v.selected
    v.rows[1].scripts.OnClick(v.rows[1]);eq(v.selected,selected);eq(#T.calls(),0)
end)

test('changing writ average count reorders cached categories without re-quoting or auction requests',function()
    local v=groupedFixture();local quote,finish=P.WritQuote,P.CacheWritRows;local quotes,builds=0,0
    P.WritQuote=function(...)quotes=quotes+1;return quote(...)end
    P.CacheWritRows=function(...)builds=builds+1;return finish(...)end
    v.writAverage.count:SetText('1');v.writAverage.apply.scripts.OnClick()
    eq(P:WritSettings().averageCount,1);eq(P.writJob,nil);eq(P.writCache.summary.groups[1].name,'Tester - Wetlands')
    eq(P.writCache.summary.groups[1].average,1100);eq(quotes,0);eq(builds,1)
    local rows,display=v.data,P.writCache.summary.display
    for _=1,30 do A.OpenProfessions('Recipes');A.OpenProfessions('Writs');A.RefreshProfessions()end
    eq(v.data,rows);eq(P.writCache.summary.display,display);eq(quotes,0);eq(builds,1)
    v.modeButton.scripts.OnClick();T.choose('By destination');eq(P.writJob,nil);eq(quotes,0)
    eq(P.writCache.summary.groups[1].name,'Tailor - Duskwood')
    P.WritQuote,P.CacheWritRows=quote,finish;eq(#T.calls(),0)
end)

test('writ averaging settings validate persist and reject changes during transactions',function()
    local v=groupedFixture()
    for _,value in ipairs({0,-1,1.5,151,math.huge,0/0,'five'})do check(not P:SetWritAverage(value));eq(P:WritSettings().averageCount,5)end
    v.writAverage.count:SetText('0');v.writAverage.apply.scripts.OnClick();check(v.writAverage.note:GetText():find('1 to 150',1,true))
    M.pending={};check(not P:SetWritAverage(2));eq(P:WritSettings().averageCount,5);M.pending=nil
    v.rows[2].scripts.OnClick(v.rows[2]);A.craftMaterialOrder={writ=v.selected.writ.id,ready=true,prepared={}}
    v.writAverage.count:SetText('2');v.writAverage.count.scripts.OnEnterPressed()
    eq(v.selected,nil);check(not A.craftMaterialOrder.ready);eq(P:WritSettings().averageCount,2)
    A.OpenProfessions('Recipes');check(not v.writAverage:IsShown());A.OpenProfessions('Writs');eq(v.writAverage.count:GetText(),'2')
    eq(#T.calls(),0)
end)

test('continuous writ categories reach every item without duplicate headings or purchase selection jumps',function()
    reset();local base=A.Writs[1];A.Writs={}
    for group,size in ipairs({14,1,32})do for i=1,size do
        local w={};for k,x in pairs(base)do w[k]=x end
        w.id,w.quest,w.npc,w.zone=500+#A.Writs,900+#A.Writs,'Recipient '..group,'Zone '..group;A.Writs[#A.Writs+1]=w
    end end
    P:WritSettings().sort='Destination';local v=view();eq(#v.writDisplay,50)
    local seen,groups,actual={},0,0;local category
    for _,entry in ipairs(v.writDisplay)do
        if entry.writGroup then category=entry.writGroup;groups=groups+1
        else eq(P:WritDestinationText(entry.writ),category.name);check(not seen[entry.writ.id]);seen[entry.writ.id]=true;actual=actual+1 end
    end
    eq(actual,47);eq(groups,3);v.rows[2].scripts.OnClick(v.rows[2]);local selected=v.selected;local plan=v.writBuy.plan
    for offset=0,35 do
        v.writScroll:SetValue(offset);eq(v.offset,offset);eq(v.selected,selected);eq(v.writBuy.plan,plan)
        for i=1,15 do local entry=v.writDisplay[offset+i];eq(v.rows[i].data,not entry.writGroup and entry or nil)end
    end
    eq(v.rows[15].data,v.data[47]);eq(v.writScroll.maximum,35)
    v.rows[15].scripts.OnClick(v.rows[15]);eq(v.selected,v.data[47]);eq(v.offset,35)
    P:ScrollWrits(v,-100);eq(v.offset,0);eq(v.selected,v.data[47]);v.rows[1].scripts.OnClick(v.rows[1]);eq(v.selected,v.data[47])
    A.OpenProfessions('Recipes');eq(v.writDisplay,nil);check(not v.rows[1].groupTitle:IsShown());check(not v.writAverage:IsShown())
    eq(#T.calls(),0)
end)

test('writ scrolling reuses cached rows clamps filters and stays idle at the list edges',function()
    reset();local base=A.Writs[1];A.Writs={}
    for i=1,150 do local w={};for k,x in pairs(base)do w[k]=x end;w.id,w.quest=500+i,900+i;A.Writs[i]=w end
    P:WritSettings().sort='DestinationCost';local v=view();local rows,display=v.data,v.writDisplay
    local quote,finish,refresh=P.WritQuote,P.CacheWritRows,A.RefreshProfessions;local work,draws=0,0
    P.WritQuote=function(...)work=work+1;return quote(...)end
    P.CacheWritRows=function(...)work=work+1;return finish(...)end
    A.RefreshProfessions=function(...)draws=draws+1;return refresh(...)end
    for _=1,60 do v.writWheel.scripts.OnMouseWheel(v.writWheel,-1)end
    eq(v.offset,136);eq(v.data,rows);eq(v.writDisplay,display);eq(work,0);check(draws<=46)
    local atEdge=draws;for _=1,20 do v.writWheel.scripts.OnMouseWheel(v.writWheel,-1)end;eq(draws,atEdge)
    P.WritQuote,P.CacheWritRows,A.RefreshProfessions=quote,finish,refresh
    v.query:SetText('no such writ');v.searchButton.scripts.OnClick();settle()
    eq(v.offset,0);eq(#v.data,0);check(not v.writScroll:IsShown());eq(v.writScroll.maximum,0)
    check(not v.previousPage:IsShown() and not v.nextPage:IsShown());eq(#T.calls(),0)
end)

test('writ category averages respect filters changed prices and zero cash costs',function()
    local v=groupedFixture();P:SetWritAverage(1);A.RefreshProfessions()
    eq(P.writCache.summary.groups[1].average,1100)
    T.advance(1);M:Remember(T.key(501),'Potion writ',5000,20);A.RefreshProfessions();settle()
    eq(P.writCache.summary.groups[1].name,'Tailor - Duskwood')
    v.professionFilter.scripts.OnClick();T.choose('Alchemy');settle();eq(#P.writCache.summary.groups,1)
    eq(P.writCache.summary.groups[1].average,6000)
    local r=v.data[1];r.total=0;r.eligible=true
    P:CacheWritRows({rows={r},summary={total=1,priced=1,missing=0,hidden=0},sort='DestinationCost',averageCount=5})
    eq(P.writCache.summary.groups[1].average,0);eq(P.writCache.summary.groups[1].count,1);eq(#T.calls(),0)
end)

test('checked writ groups keep their positions while averages update and explicit sorting can reorder them',function()
    local v=groupedFixture();local ids={};for i,r in ipairs(v.writDisplay)do ids[i]=r.writ and r.writ.id or r.writGroup.key end
    P:HoldWritOrder(v);T.advance(1);M:Remember(T.key(502),'Vest writ',20000,20);A.RefreshProfessions();settle()
    for i,r in ipairs(v.writDisplay)do eq(r.writ and r.writ.id or r.writGroup.key,ids[i])end
    eq(P.writCache.summary.groups[1].average,10800);eq(P.writCache.summary.groups[1].rows[1].writ.id,502)
    P:SetWritAverage(1);A.RefreshProfessions();settle();eq(P.writOrder,nil)
    eq(P.writCache.summary.groups[1].name,'Tester - Wetlands');eq(P.writCache.summary.groups[1].average,1100)
    eq(P.writCache.summary.groups[2].average,1400);eq(#T.calls(),0)
end)

test('writ difficulty dropdown filters all three catalogue tiers without auction requests',function()
    reset();level=35;A.Writs=data;local v=view();eq(#v.data,150);check(v.writTier:IsShown())
    for _,case in ipairs({{'Journeyman',175,45},{'Expert',225,60},{'Artisan',300,45}})do
        v.writTier.scripts.OnClick();T.choose(case[1]..' - '..case[2]..' rep');settle()
        eq(#v.data,case[3]);eq(P:WritSettings().tier,case[1]);eq(v.writTier:GetText(),case[1]..' - '..case[2]..' rep')
        for _,r in ipairs(v.data)do eq(r.writ.tier,case[1]);eq(r.rep,case[2])end
    end
    v.writTier.scripts.OnClick();T.choose('All difficulties');settle();eq(#v.data,150);eq(P:WritSettings().tier,nil);eq(#T.calls(),0)
end)
test('real expert and artisan writs unlock at their hotfixed level boundaries',function()
    reset();level=19;A.Writs=data;local v=view();eq(#v.data,45)
    for _,case in ipairs({{20,105},{34,105},{35,150}})do
        level=case[1];T.event('PLAYER_LEVEL_UP',level);A.RefreshProfessions();settle();eq(#v.data,case[2])
    end
    eq(#T.calls(),0)
end)
test('writ difficulty combines with profession search destination and character availability',function()
    reset();A.Writs[2].npc,A.Writs[2].zone='Tester','Wetlands';local v=view()
    P:WritSettings().tier='Expert';P:WritSettings().profession='Tailoring';P:WritSettings().zone='Wetlands'
    v.queryText='vest';A.RefreshProfessions();settle();eq(#v.data,1);eq(v.data[1].writ.id,502)
    done[902]=true;T.event('QUEST_TURNED_IN',902);A.RefreshProfessions();settle();eq(#v.data,0)
    P:WritSettings().available=false;A.RefreshProfessions();settle();eq(#v.data,1);check(v.data[1].done)
    P:WritSettings().tier='Journeyman';A.RefreshProfessions();settle();eq(#v.data,0);eq(#T.calls(),0)
end)
test('writ cost per rep ranks 175 225 and 300 point turn-ins by full cost not sticker price',function()
    reset();A.Writs[3]={id=503,quest=903,itemID=103,name='Artisan Item',quantity=2,rep=300,minLevel=10,profession='Alchemy',tier='Artisan'}
    M:Remember(T.key(503),'Artisan writ',500,20);M:Remember(T.key(103),'Artisan Item',500,20)
    local v=view();eq(P:WritSettings().sort,'Rep')
    eq(v.data[1].writ.id,503);eq(v.data[2].writ.id,502);eq(v.data[3].writ.id,501)
    eq(row(503).total,1500);near(row(503).perRep,5);near(row(502).perRep,1200/225);near(row(501).perRep,1100/175)
    v.selected=row(503);A.RefreshProfessions();local text=T.plain(v.writBuy.prices.limits:GetText())
    check(text:find('Artisan - 300 rep (base)',1,true));check(text:find('Buy cost / rep: '..A.PlainMoney(5),1,true))
    M:Remember(T.key(103),'Artisan Item',nil,0);A.RefreshProfessions();settle();eq(row(503).perRep,nil)
    check(T.plain(v.writBuy.prices.limits:GetText()):find('Buy cost / rep: --',1,true));eq(#T.calls(),0)
end)
test('writ difficulty persists across warm tab changes and stays separate from crate tiers',function()
    reset();local v=view();v.writTier.scripts.OnClick();T.choose('Expert - 225 rep');settle();local rows=v.data
    local quote=P.WritQuote;local count=0;P.WritQuote=function(...)count=count+1;return quote(...)end
    for _=1,20 do A.OpenProfessions('Crates');check(not v.writTier:IsShown());A.OpenProfessions('Writs');settle()end
    eq(v.data,rows);eq(count,0);eq(P:WritSettings().tier,'Expert');eq(P:CrateSettings().tier,nil)
    P.WritQuote=quote;eq(#T.calls(),0)
end)
test('writ difficulty changes clear held list ordering and recompute destination averages',function()
    reset();A.Writs[2].npc,A.Writs[2].zone='Tester','Wetlands';local v=view()
    P:WritSettings().sort='DestinationCost';A.RefreshProfessions();settle();eq(P.writCache.summary.groups[1].average,1150)
    P:HoldWritOrder(v);v.selected=v.data[1];v.offset=1
    v.writTier.scripts.OnClick();T.choose('Expert - 225 rep');settle()
    eq(P.writOrder,nil);eq(v.selected,nil);eq(v.offset,0);eq(#v.data,1)
    eq(P.writCache.summary.groups[1].average,1200);eq(P.writCache.summary.groups[1].count,1);eq(#T.calls(),0)
end)
test('writ difficulty controls cannot alter a pending transaction',function()
    reset();local v=view();v.writTier.scripts.OnClick();check(A.actionMenu)
    M.pending={kind='test'};T.choose('Expert - 225 rep');eq(P:WritSettings().tier,nil)
    A.RefreshProfessions();check(not v.writTier.enabled);v.writTier.scripts.OnClick();check(not A.actionMenu)
    M.pending=nil;P:WritSettings().tier='invalid';eq(P:WritSettings().tier,nil)
    eq(#T.calls(),0)
end)

A.Writs,C_QuestLog,UnitLevel=data,questAPI,levelAPI
T.reset();T.bag(nil)
