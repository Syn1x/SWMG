local T=...
local A,M,P,test,eq,check=T.A,T.M,T.A.Profession,T.test,T.eq,T.check
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history}
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    P.craftRun,P.importJob,P.metadata,P.status=nil,nil,nil,nil
    A.options.conservative=false;A.Mailbox.job=nil
    T.setupItem(101,2,4,10)
    for id,price in pairs({[201]=1000,[10940]=1000,[10938]=4000})do
        T.setupItem(id,1,7,1);M:Remember(T.key(id),'Material '..id,price,200)
    end
end
local function row(output,minimum,cost)
    if cost then M:Remember(T.key(201),'Ingredient',cost,200)end
    local r={id=1,itemID=101,key=T.key(101),link='item:101',name='Craft 1',output=output or 1,
        minimumOutput=minimum,ownerVerified=true,profession='Tailoring',reagents={{id=201,quantity=1}}}
    local q,why=P:CraftDEQuote(r,1);check(q,why);return q
end
local function mount(rows)
    local old=P.PageRows
    P.PageRows=function(self,v)
        if v.page=='Craft -> DE'then return rows,{learned=#rows,missing=0,unsupported=0},false end
        return old(self,v)
    end
    A.OpenProfessions('Craft -> DE')
    return function()P.PageRows=old end
end
local function drain()
    for _=1,2000 do A.DEBatchWork(A.WorkBudget(10000,100))end
end
local function copies(base,count)
    local rows={}
    for i=1,count do
        local q={};for k,v in pairs(base)do if k~='craftBatchRow' and k~='craftBatchUnavailable'then q[k]=v end end
        local r={};for k,v in pairs(base.recipe)do r[k]=v end;r.id=i;q.recipe=r;rows[i]=q
    end
    return rows
end
local function learned(count)
    A.options.useLearned=true;A.options.minDESamples=5
    local item=T.armor(101);item.key=T.key(101)
    A.RecordDisenchant(item,{[10940]=1})
    local events=A.LearningEvents(item)
    for i=2,count do events[i]={at=time(),outputs=i%5==0 and {[10938]=2} or {[10940]=1}}end
    return item
end
local function ready(q)
    local restore=mount({q});drain();restore();return P:CraftDEBatch(q,false)
end
test('craft batch column shows profit odds for one five and ten casts',function()
    reset();local q=row(1,1);local b=ready(q)
    for i,count in ipairs({1,5,10})do
        local plan=b.quotes[i];eq(plan.crafts,count);eq(plan.quantity,count)
        eq(plan.cost,1000*count);eq(plan.profit,1052*count);if count==1 then T.near(plan.chance,.6) else check(plan.chance>.8) end
    end
    eq(P:CraftDEBatchCell(q,false),A.DEBatchOddsCell(b.model))
    check(P:CraftDEBatchText(q):find('5 crafts / 5 DE items',1,true));eq(#T.calls(),0)
end)
test('craft odds include every item from fixed multiple outputs',function()
    reset();local q=row(3,3,3000);local b=ready(q)
    for i,count in ipairs({1,5,10})do
        local plan=b.quotes[i];eq(plan.crafts,count);eq(plan.quantity,count*3)
        eq(plan.cost,3000*count);eq(plan.profit,3156*count);check(plan.chance>.8)
    end
    check(not b.variableOutput)
end)
test('variable recipe output uses the minimum without inventing a craft distribution',function()
    reset();local q=row(2.5,1);local b=ready(q)
    check(b.variableOutput);eq(b.minimumOutput,1);eq(b.quotes[1].quantity,1)
    eq(b.quotes[1].cost,1000);eq(b.quotes[1].profit,1052)
    check(P:CraftDEBatchText(q):find('minimum 1 items',1,true));check(q.deProfit>1052)
end)
test('profitable average recipes still show negative batch projections at minimum output',function()
    reset();local q=row(2,1,3000);check(q.deProfit>0);local b=ready(q)
    check(b.quotes[1].profit<0);check(b.quotes[1].chance<.5)
    check(P:CraftDEBatchText(q):find('extra outputs are not assumed',1,true))
end)
test('loss-making crafts retain honest batch odds and negative expected batch profits',function()
    reset();local q=row(1,1,3000);check(q.deProfit<0);local b=ready(q)
    for i,count in ipairs({1,5,10})do
        eq(b.quotes[i].profit,-948*count);check(b.quotes[i].chance>=0 and b.quotes[i].chance<.5)
    end
    check(b.quotes[3].chance<b.quotes[1].chance);check(P:CraftDEBatchCell(q,false):find('%%'))
    q=row(1,1,10000);b=ready(q)
    for _,plan in ipairs(b.quotes)do eq(plan.chance,0);check(plan.profit<0)end
    eq(#T.calls(),0)
end)

test('unknown or invalid recipe minimums cannot be treated as fixed multiple outputs',function()
    reset()
    for _,minimum in ipairs({0,-1,1.5,4})do eq(P:CraftDEBatchCell(row(3,minimum),true),'--')end
    local q=row(2,nil);eq(P:CraftDEBatchCell(q,true),'--');check(not q.craftBatchRow)
    check(P:CraftDEBatchText(q):find('reimport',1,true));check(ready(row(1,nil)))
end)
test('unknown craft drop models withhold odds while tiny margins retain finite batch projections',function()
    reset();local original=A.ItemYields[101];A.ItemYields[101]={{id=10940,expected=2}}
    local q=row(1,1);eq(P:CraftDEBatchCell(q,true),'--')
    check(P:CraftDEBatchText(q):find('unknown',1,true));A.ItemYields[101]=original
    q=row(1,1,2051);local b=ready(q);check(b.quotes[1].chance);eq(b.quotes[3].profit,10)
end)
test('only visible craft rows build odds and repeated redraws reuse completed results',function()
    reset();local rows=copies(row(1,1),1000)
    local restore=mount(rows);local v=A.professionPanel;local requests=#T.calls();drain()
    eq(v.batchHeading:GetText(),'Odds 1/5/10')
    local pageSize=v.visibleRows
    for i=1,pageSize do check(v.rows[i].batch:GetText():find('%%'))end
    check(not rows[pageSize+1].craftBatchRow);check(not rows[1000].craftBatchRow)
    local cached=P:CraftDEBatch(rows[1],false)
    for _=1,50 do A.RefreshProfessions();A.RefreshCraftDEBatchCells()end
    eq(P:CraftDEBatch(rows[1],false),cached);check(not cached.model.job);eq(#T.calls(),requests)
    v.offset=pageSize;A.RefreshProfessions();check(rows[2*pageSize].craftBatchRow);check(not rows[2*pageSize+1].craftBatchRow)
    v.offset=0;A.RefreshProfessions();eq(P:CraftDEBatch(rows[1],false),cached)
    eq(P:State().craftQueue,nil);check(not M.pending);restore()
end)
test('all visible learned craft batches finish without selecting individual recipes',function()
    reset();learned(20);local rows=copies(row(1,1),20);local restore=mount(rows)
    local v=A.professionPanel;local requests=#T.calls();check(not v.selected)
    for i=1,v.visibleRows do eq(v.rows[i].batch:GetText(),'...')end
    drain()
    for i=1,v.visibleRows do
        local model=rows[i].craftBatchRow.deBatchModel
        check(model.available and not model.pending);eq(model.samples,20)
        eq(v.rows[i].batch:GetText(),A.DEBatchOddsCell(model))
    end
    check(not rows[v.visibleRows+1].craftBatchRow);check(not A.deBatchJob);eq(#T.calls(),requests);restore()
end)
test('learned craft batch work is bounded and pauses for offscreen rows and other tabs',function()
    reset();learned(1000);local rows=copies(row(1,1),20);local restore=mount(rows)
    local v=A.professionPanel;local first=rows[1].craftBatchRow.deBatchModel
    A.DEBatchWork(A.WorkBudget(10000,100));eq(first.job.index,151)
    v.offset=1;A.RefreshProfessions();A.DEBatchWork(A.WorkBudget(10000,100))
    local second=rows[2].craftBatchRow.deBatchModel
    eq(first.job.index,151);eq(second.job.index,151)
    local requests=#T.calls();A.OpenSuite('Scan');drain()
    eq(first.job.index,151);eq(second.job.index,151);check(not A.deBatchJob)
    A.OpenProfessions('Craft -> DE');eq(v.offset,1)
    A.DEBatchWork(A.WorkBudget(10000,100));eq(first.job.index,151);eq(second.job.index,301)
    v.offset=0;A.RefreshProfessions();drain();check(first.available);eq(#T.calls(),requests);restore()
end)
test('craft and gear learned batches share one scheduler without losing paused progress',function()
    reset();local item=learned(400);local q=row(1,1);local restore=mount({q})
    A.DEBatchWork(A.WorkBudget(10000,100));local craft=q.craftBatchRow.deBatchModel;eq(craft.job.index,151)
    A.OpenSuite('Disenchant')
    local gear=A.Evaluate({item=item,key=item.key,quantity=1,buyout=1000},
        {[10940]={price=1000},[10938]={price=4000}},A.db.settings,A.db.priceCaps)
    A.rows={gear};A.Refresh();A.DEBatchWork(A.WorkBudget(10000,100))
    eq(gear.deBatchModel.job.index,151);eq(craft.job.index,151)
    drain();check(gear.deBatchModel.available);check(craft.pending)
    A.OpenProfessions('Craft -> DE');drain();check(craft.available);restore()
end)
test('changed prices and learned outcomes cannot reuse an old craft batch target',function()
    reset();local q=row(1,1);local initial=ready(q)
    local updated=row(1,1,1800);local changed=ready(updated)
    check(changed.quotes[1].chance<initial.quotes[1].chance);check(updated.craftBatchRow~=q.craftBatchRow)
    local item=learned(20);local observed=row(1,1)
    local rows={observed};local restore=mount(rows);drain()
    local old=observed.craftBatchRow.deBatchModel
    A.RecordDisenchant(item,{[10940]=10})
    A.RefreshProfessions();drain();check(observed.craftBatchRow.deBatchModel~=old)
    eq(P:CraftDEBatchCell(observed,false),'--') -- old mean is not the new retained distribution
    rows[1]=row(1,1);A.RefreshProfessions();drain();check(P:CraftDEBatch(rows[1],false))
    restore()
end)
test('craft batch details and tooltips update locally and non-DE profession pages hide the column',function()
    reset();learned(200);local q=row(1,1);local restore=mount({q})
    local v=A.professionPanel;local requests=#T.calls()
    v.detailsExpanded=false;v.rows[1].scripts.OnClick(v.rows[1]);check(v.detail:GetText():find('...',1,true))
    drain();check(v.detail:GetText():find('Profit chance 1 / 5 / 10',1,true))
    v.detailsExpanded=true;A.RefreshProfessions();check(v.detail:GetText():find('Profit chance by batch',1,true));v.detailsExpanded=false
    v.rows[1].scripts.OnEnter(v.rows[1]);v.batchHelp.scripts.OnEnter(v.batchHelp)
    eq(#T.calls(),requests);P:SelectPage('Recipes')
    check(not v.batchHeading:IsShown());check(not v.batchHelp:IsShown());check(not v.rows[1].batch:IsShown())
    restore()
end)
