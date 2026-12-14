local T=...
local A,M,P,F,test,eq,check=T.A,T.M,T.A.Profession,T.scan,T.test,T.eq,T.check
local primary=M.scope
local function reset()
    M.scope=primary;T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.options.conservative=false
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    for _,id in ipairs({6450,6451,4306})do T.setupItem(id,1,7,1)end
    F.item(6450).vendor=200;F.item(6451).vendor=400
    A.BuiltinRecipes={['First Aid']={
        {s=7928,i=6450,n='Silk Bandage',c=1,q=1,req=150,r={{4306,1,'Silk Cloth'}}},
        {s=7929,i=6451,n='Heavy Silk Bandage',c=1,q=1,req=180,r={{4306,2,'Silk Cloth'}}}}}
    M:Remember(T.key(4306),'Silk Cloth',150,200);return P:State()
end
local function settle()
    for _=1,3000 do A.BackgroundTick();A.RefreshProfessions();if not P.firstAidJob then return end end
    error('First Aid analysis did not settle')
end
local function view()A.OpenProfessions('First Aid');settle();return A.professionPanel end
local function known()
    local r=P:CatalogueRecipe(A.BuiltinRecipes['First Aid'][1],'First Aid');r.ownerVerified=true
    P:State().recipes[tostring(r.id)]=r;P:Changed();return r
end

test('First Aid vendor margins price silk cloth without an AH output quote or auction fees',function()
    reset();A.db.settings.cut=99;A.db.settings.haircut=99;local v=view();eq(#v.data,2)
    local heavy,light=v.data[1],v.data[2]
    eq(heavy.recipe.id,7929);eq(heavy.cost,300);eq(heavy.vendorProceeds,400);eq(heavy.profit,100)
    eq(light.cost,150);eq(light.vendorProceeds,200);eq(light.profit,50);eq(#T.calls(),0)
end)
test('First Aid buy limits require strictly positive profit and compare equal cloth batches',function()
    reset();local v=view();local heavy,light=v.data[1],v.data[2]
    eq(heavy.maxBuy,199);eq(light.maxBuy,199);eq(heavy.stackCrafts,10);eq(light.stackCrafts,20)
    eq(heavy.stackProfit,1000);eq(light.stackProfit,1000)
    M:Remember(T.key(4306),'Silk Cloth',200,200);A.RefreshProfessions();settle()
    for _,row in ipairs(v.data)do eq(row.profit,0)end
end)
test('First Aid keeps losses visible and Profitable filters zero negative and unknown margins',function()
    reset();M:Remember(T.key(4306),'Silk Cloth',250,200);local v=view();eq(#v.data,2);check(v.data[1].profit<0)
    v.modeButton.scripts.OnClick();T.choose('Profitable');settle();eq(#v.data,0)
    v.modeButton.scripts.OnClick();T.choose('All margins');settle();eq(#v.data,2);eq(#T.calls(),0)
end)
test('First Aid missing input prices and uncached vendor values remain unknown instead of free',function()
    reset();A.BuiltinRecipes['First Aid'][1].r={{999,1,'Unknown cloth'}};F.item(6451).uncached=true
    local v=view();eq(#v.data,2)
    for _,row in ipairs(v.data)do eq(row.profit,nil);check(P:FirstAidDetail(row):find('Profit / craft: Unknown',1,true))end
    eq(#T.calls(),0)
end)
test('First Aid zero vendor values and incomplete recipes never become profitable',function()
    reset();F.item(6450).vendor=0;local r=known();r.disabled=true
    local v=view();local row
    for _,q in ipairs(v.data)do if q.recipe.id==7928 then row=q end end
    check(row);eq(row.vendorProceeds,0);eq(row.profit,nil);eq(row.cost,nil)
end)
test('First Aid minimum yield and duplicate ingredients are counted once in the full craft cost',function()
    reset();local r=known();r.output=3;r.minimumOutput=2;r.reagents={{id=4306,quantity=1},{id=4306,quantity=2}}
    local v=view();local row
    for _,q in ipairs(v.data)do if q.recipe.id==7928 then row=q end end
    eq(#row.materials,1);eq(row.materials[1].quantity,3);eq(row.quantity,2);eq(row.cost,450);eq(row.vendorProceeds,400);eq(row.profit,-50);eq(row.maxBuy,133)
end)
test('First Aid bag stock retains its market cost and AH output prices cannot inflate vendor profit',function()
    reset();T.bag({itemID=4306,hyperlink='item:4306',stackCount=100});A.CaptureInventory(false);M:Remember(T.key(6450),'Bandage',100000,200)
    local v=view();eq(v.data[1].profit,100);eq(v.data[2].profit,50);eq(v.data[2].cost,150)
end)
test('First Aid Learned only uses verified current character recipes without hiding future catalogue plans',function()
    reset();known();local v=view();eq(#v.data,2)
    v.firstAid.access.scripts.OnClick();T.choose('This character');settle();eq(#v.data,1);check(v.data[1].known)
    v.firstAid.access.scripts.OnClick();T.choose('All recipes');settle();eq(#v.data,2)
    local unlearned=v.data[1];check(not unlearned.known);eq(unlearned.requiredSkill,180);eq(#T.calls(),0)
end)
test('First Aid searches names item IDs and spell IDs while extra learned recipes are merged once',function()
    reset();local r=known();r.id,r.spellID,r.name=9999,9999,'Extra dressing';P:State().recipes['9999']=r
    local v=view();eq(#v.data,3)
    for _,query in ipairs({'Extra','9999'})do v.query:SetText(query);v.query.scripts.OnEnterPressed();settle();eq(#v.data,1);eq(v.data[1].recipe.id,9999)end
    v.query:SetText('6451');v.query.scripts.OnEnterPressed();settle();eq(#v.data,1);eq(v.data[1].recipe.id,7929)
end)

test('First Aid access and profit dropdowns combine locally and migrate legacy view choices',function()
    reset();known();A.SaveViewChoice('firstAidMode','Learned only');local v=view()
    eq(#v.data,1);eq(v.firstAid.access:GetText(),'This character');eq(v.modeButton:GetText(),'All margins')
    v.modeButton.scripts.OnClick();T.choose('Profitable');settle();eq(#v.data,1);check(v.data[1].known)
    M:Remember(T.key(4306),'Silk Cloth',250,200);A.RefreshProfessions();settle();eq(#v.data,0)
    v.modeButton.scripts.OnClick();T.choose('All margins');settle();eq(#v.data,1);check(v.data[1].profit<0)
    v.firstAid.access.scripts.OnClick();T.choose('All recipes');settle();eq(#v.data,2)
    eq(P:FirstAidAccess(),'All recipes');check(not P:FirstAidProfitable());eq(#T.calls(),0)
end)

test('First Aid compact layout pages every recipe and restores shared profession controls',function()
    reset();local list=A.BuiltinRecipes['First Aid'];for i=3,21 do list[i]={s=8000+i,i=6450,n='Bandage '..i,c=1,req=1,r={{4306,1}}}end
    local v=view();eq(v.visibleRows,13);check(v.rows[13]:IsShown());check(not v.rows[14]:IsShown())
    local cache=P.firstAidCache;v.nextPage.scripts.OnClick();eq(v.offset,8)
    v.nextPage.scripts.OnClick();eq(v.offset,8);eq(v.rows[13].data,v.data[21])
    v.rows[13].scripts.OnClick(v.rows[13]);check(not v.detailScroll:IsShown());check(v.firstAid.materials:IsShown())
    check(v.actions[1]:IsShown() and v.actions[2]:IsShown());check(not v.status:IsShown())
    v.firstAid.details.scripts.OnClick();check(v.detailScroll:IsShown());check(not v.actions[2]:IsShown())
    v.firstAid.details.scripts.OnClick();check(v.actions[2]:IsShown());eq(P.firstAidCache,cache)
    A.OpenProfessions('Recipes');eq(v.rows[1].point[3],-173);eq(v.actions[4].point[3],-578)
    check(not v.firstAid:IsShown());eq(v.query.searchHint:GetText(),'Search this page')
    A.OpenProfessions('First Aid');settle();eq(v.rows[1].point[3],-199);eq(v.visibleRows,13);eq(#T.calls(),0)
end)
test('First Aid metadata arrivals and refreshed cloth prices update estimates without a new scan',function()
    reset();F.item(6451).uncached=true;local v=view();check(P.firstAidCache.summary.loading>0)
    F.item(6451).uncached=false;A.itemDataRevision=(A.itemDataRevision or 0)+1;A.RefreshProfessions();settle();eq(v.data[1].profit,100)
    M:Remember(T.key(4306),'Silk Cloth',180,200);A.RefreshProfessions();settle();eq(v.data[1].profit,40);eq(#T.calls(),0)
end)
test('First Aid warm tabs reuse estimates without building the full craft catalogue or querying auctions',function()
    reset();local v=view();local cache=P.firstAidCache;local full=P.craftCatalogue
    for _=1,30 do A.OpenProfessions('Cooldowns');A.OpenProfessions('First Aid');A.BackgroundTick();A.RefreshProfessions()end
    eq(P.firstAidCache,cache);eq(P.craftCatalogue,full);eq(#T.calls(),0)
end)
test('First Aid work yields pauses offscreen and separates character caches',function()
    reset();local list=A.BuiltinRecipes['First Aid'];for i=3,400 do list[i]={s=8000+i,i=6450,n='Bandage '..i,c=1,req=1,r={{4306,1}}}end
    A.OpenProfessions('First Aid');check(P.firstAidJob);A.FirstAidWork(function()return true end);check(P.firstAidJob)
    local job=P.firstAidJob;local index=job.index;A.OpenProfessions('Cooldowns');for _=1,20 do A.BackgroundTick()end;eq(job.index,index)
    A.OpenProfessions('First Aid');settle();eq(#A.professionPanel.data,400)
    local cache=P.firstAidCache;M.scope=primary..'-alt';A.InitFeatures();A.OpenProfessions('First Aid');settle();check(P.firstAidCache~=cache);eq(#T.calls(),0)
end)
test('First Aid shared table restores DE controls and disables live actions away from the AH',function()
    reset();local v=view();v.rows[1].scripts.OnClick(v.rows[1]);eq(T.plain(v.statusHeading:GetText()),'Mat. cost')
    check(v.actions[1].enabled);check(not v.actions[2].enabled);check(not v.batchHelp:IsShown())
    v.firstAid.details.scripts.OnClick();check(v.detail:GetText():find('Buy limit / material:',1,true));check(v.detail:GetText():find('Batch profit:',1,true));v.firstAid.details.scripts.OnClick()
    A.ahOpen=false;A.RefreshProfessions();check(not v.actions[1].enabled);check(not v.actions[2].enabled)
    P:CheckFirstAidPrices(v.selected);P:OpenFirstAidMaterial(v.selected);eq(#T.calls(),0)
    A.ahOpen=true;A.OpenProfessions('Craft -> DE');check(v.batchHelp:IsShown());eq(T.plain(v.statusHeading:GetText()),'Net DE / craft')
    A.OpenProfessions('First Aid');settle();check(not v.batchHelp:IsShown())
end)
test('First Aid material listing action searches cloth and never submits a purchase',function()
    reset();local v=view();v.rows[1].scripts.OnClick(v.rows[1])
    P:OpenFirstAidMaterial(v.selected);eq(A.suite.tab,'Shopping');check(M.job and M.job.key.itemID==4306)
    check(not M.pending);eq(A.suite.buyQty:GetText(),'2')
    for _,c in ipairs(T.calls())do check(c.name~='buyItem' and c.name~='startPurchase')end
end)
test('First Aid respects price-age filters without turning rejected materials into free profit',function()
    reset();T.advance(7200);A.SaveQuality({maxAgeHours=1,fullScan=false,minDays=0,minSamples=0});local v=view()
    for _,row in ipairs(v.data)do eq(row.cost,nil);eq(row.profit,nil);check(row.filtered)end
end)
test('First Aid price refresh targets only selected recipe materials and cannot send a purchase',function()
    reset();local v=view();eq(#T.calls(),0);P:CheckFirstAidPrices(v.data[1])
    check(M.sequence);eq(#M.sequence.entries,1);eq(M.sequence.entries[1].itemID,4306)
    check(not M.pending);check(not A.Scanner:Busy());M:Stop('End test')
end)
test('First Aid lists the full bundled catalogue without depending on another addon or saved output prices',function()
    reset();A.BuiltinRecipes=T.builtinRecipes;local source=A.BuiltinRecipes['First Aid'];check(#source>25)
    local v=view();eq(#v.data,#source);local seen={}
    for _,row in ipairs(v.data)do check(not seen[row.recipe.id]);seen[row.recipe.id]=true end
    check(seen[7928] and seen[7929] and seen[18630]);eq(#T.calls(),0)
end)
test('First Aid recovers an open material panel when saved prices arrive without reload or a new click',function()
    reset();M.history={};A.db.history={[M.scope]=M.history}
    local v=view();v.rows[1].scripts.OnClick(v.rows[1])
    check(v.selected.cost==nil);eq(v.fields[2]:GetText(),'');check(v.firstAidAwaitingLimit)
    local count=#T.calls()
    M:Remember(T.key(4306),'Silk Cloth',150,200);A.RefreshProfessions();settle()
    eq(v.selected.cost,150*v.selected.materials[1].quantity)
    eq(v.firstAid.plan.entries[1].estimate,150*v.firstAid.plan.entries[1].need)
    check(v.firstAid.rows[1].cost:GetText():find('~',1,true))
    eq(P:ParseMoney(v.fields[2]:GetText()),170);check(v.actions[1].enabled)
    check(not v.actions[2].enabled);eq(#T.calls(),count)
    local preview=v.firstAid.plan
    for _=1,20 do A.RefreshProfessions()end
    eq(v.firstAid.plan,preview)
end)

test('First Aid never replaces an edited price cap when saved prices recover',function()
    reset();M.history={};A.db.history={[M.scope]=M.history}
    local v=view();v.rows[1].scripts.OnClick(v.rows[1])
    v.fields[2]:SetText('1s');v.fields[2].scripts.OnTextChanged()
    M:Remember(T.key(4306),'Silk Cloth',150,200);A.RefreshProfessions();settle()
    eq(P:ParseMoney(v.fields[2]:GetText()),100)
    v.fields[2]:SetText('');v.fields[2].scripts.OnTextChanged()
    M:Remember(T.key(4306),'Silk Cloth',180,200);A.RefreshProfessions();settle()
    eq(v.fields[2]:GetText(),'');check(not v.actions[1].enabled)
end)

test('First Aid reprices a selected preview after a refresh without changing its quantity or explicit limit',function()
    reset();local v=view();v.rows[1].scripts.OnClick(v.rows[1])
    v.fields[1]:SetText('7');v.fields[2]:SetText('1s 60c');A.RefreshProfessions()
    local old=v.firstAid.plan;local calls=#T.calls()
    M:Remember(T.key(4306),'Silk Cloth',175,200);A.RefreshProfessions();settle()
    check(v.firstAid.plan~=old)
    eq(v.firstAid.plan.entries[1].estimate,175*v.firstAid.plan.entries[1].need)
    eq(v.fields[1]:GetText(),'7');eq(P:ParseMoney(v.fields[2]:GetText()),160);eq(#T.calls(),calls)
end)

reset()

test('First Aid keeps warm results across minutes and observes material age limits',function()
    reset();A.SaveQuality({maxAgeHours=1,fullScan=false,minDays=0,minSamples=0})
    view();local cache=P.firstAidCache;eq(cache.rows[1].profit,100)
    T.advance(120);A.RefreshProfessions();settle();eq(P.firstAidCache,cache)
    T.advance(3481);A.RefreshProfessions();settle();check(P.firstAidCache~=cache)
    eq(P.firstAidCache.rows[1].profit,nil);check(P.firstAidCache.rows[1].filtered);eq(#T.calls(),0)
end)
