local T=...
local A,test,eq,check,near=T.A,T.test,T.eq,T.check,T.near
local function reset()
    T.reset();T.bag(nil);A.Market.history={};A.db.history={[A.Market.scope]=A.Market.history};A.Mailbox.job=nil
end
local function row(cost,quantity,item,prices)
    local r=A.Evaluate({item=item or T.armor(101),key=T.key(101),quantity=quantity or 1,buyout=cost or 1000},
        prices or {[10940]={price=1000},[10938]={price=4000}},A.db.settings,A.db.priceCaps)
    check(r);return r
end
local function drain()for _=1,5000 do A.BackgroundTick()end end
local function ready(r)
    A.OpenSuite('Disenchant');A.rows={};A.selected=r
    local m=A.RequestDEBatch(r);drain();A.selected=nil;return m
end

test('DE batch model uses chance times quantity and includes quantity variance without double weighting',function()
    reset();local r=row();local m=A.RequestDEBatch(r)
    check(m.available);near(m.expectedNet,2052);near(m.mean,2052);near(m.margin,1052)
    -- Four whole outcomes: 855(.4), 1710(.4), 3420(.1), 6840(.1).
    near(m.variance,3099546);near(m.singleChance,.6);eq(#T.calls(),0)
    ready(r)
    for _,n in ipairs({1,5,10})do
        local q=A.DEBatchQuote(m,n);if n==1 then near(q.chance,.6) else check(q.chance and q.chance>.8) end;check(q.upper>=q.chance)
        eq(q.cost,n*1000);eq(q.profit,n*1052)
    end
    eq(A.RequestDEBatch(r),m)
end)

test('batch projections account for all newly purchased items instead of amortizing one purchase',function()
    reset();local m=A.RequestDEBatch(row());local q=A.DEBatchQuote(m,10)
    eq(q.cost,10000);eq(q.net,20520);eq(q.profit,10520)
    local q2=A.DEBatchQuote(m,25);eq(q2.cost,25000);eq(q2.profit,26300)
end)

test('nonpositive averages cannot be fixed by buying a larger batch',function()
    reset();local m=A.RequestDEBatch(row(2052));near(m.margin,0)
    check(not A.SuggestDEBatch) -- no arbitrary minimum batch advice remains
    m=A.RequestDEBatch(row(3000));eq(A.DEBatchQuote(m,50).profit,-47400)
end)

test('every profitable modeled single outcome can meet the target with one item',function()
    reset();local m=A.RequestDEBatch(row(800));local q=A.DEBatchQuote(m,1)
    eq(q.quantity,1);eq(q.chance,1);check(q.exact)
    local fixed=row(800,1,T.armor(101,10,3),{[10978]={price=1000}})
    m=A.RequestDEBatch(fixed);near(m.variance,0);eq(A.DEBatchQuote(m,1).chance,1)
    eq(A.DEBatchQuote(m,25).chance,1)
end)

test('a certain material with variable quantity is not treated as a certain return',function()
    reset();local r=row(2600,1,T.armor(101,40,4),{[11177]={price=1000}})
    local m=A.RequestDEBatch(r);near(m.mean,2565);near(m.variance,487350)
    near(m.singleChance,1/3);check(not A.SuggestDEBatch) -- no arbitrary minimum batch advice remains
end)

test('whole-stack projections round item counts up and preserve exact purchase costs',function()
    reset();local m=A.RequestDEBatch(row(1001,3));local q=A.DEBatchQuote(m,10)
    eq(q.quantity,12);eq(q.cost,4004);eq(q.profit,20620)
    eq(A.DEBatchQuote(m,5).quantity,6)
end)

test('batch estimates use the same caps fees and buffer as the DE result',function()
    reset();A.db.priceCaps[10940]=800;A.db.settings.cut=10;A.db.settings.haircut=25
    local r=row(1000);local m=A.RequestDEBatch(r)
    near(m.mean,1458);near(m.margin,458);eq(A.DEBatchQuote(m,10).profit,4580)
    near(m.mean,r.gross*.9*.75)
end)

test('unknown custom outcome distributions keep expected totals but withhold confidence and batch advice',function()
    reset();A.ItemYields[101]={{id=10940,expected=1.5,chance=.75}}
    local r=row(500);local m=A.RequestDEBatch(r);check(not m.available)
    local q=A.DEBatchQuote(m,10);eq(q.profit,7825);check(not q.chance)
    eq(A.DEBatchOddsCell(m),'--')
    A.ItemYields[101]=nil
end)

test('tiny margins show finite batch odds instead of enormous required purchases',function()
    reset();local m=ready(row(2051))
    for _,n in ipairs({1,5,10})do local q=A.DEBatchQuote(m,n);check(q.chance and q.chance<.95);eq(q.profit,n)end
    check(not A.DEBatchQuote(m,0));check(not A.DEBatchQuote(m,0/0));check(not A.DEBatchQuote(m,100001))
end)

-- Independent exhaustive enumeration of multinomial counts; no production
-- grid/binning code is reused to establish the expected probabilities.
local function exact(outcomes,n,cost)
    local factorial={[0]=1};for i=1,n do factorial[i]=factorial[i-1]*i end
    local function visit(i,left,value,weight)
        if i==#outcomes then
            return value+left*outcomes[i][1]>=cost+1 and weight*outcomes[i][2]^left/factorial[left] or 0
        end
        local total=0
        for k=0,left do total=total+visit(i+1,left-k,value+k*outcomes[i][1],weight*outcomes[i][2]^k/factorial[k])end
        return total
    end
    return visit(1,n,0,factorial[n])
end
local function synthetic(outcomes,cost,block)
    local r={quantity=block or 1,buyout=cost*(block or 1),cut=0,haircut=0,source='Classic estimate',breakdown={},gross=0}
    for i,o in ipairs(outcomes)do
        r.breakdown[i]={id=i,price=o[1],chance=o[2],average=1};r.gross=r.gross+o[1]*o[2]*(block or 1)
    end
    return r
end
test('batch probabilities enclose exact binomial results including losses ties and rare jackpots',function()
    reset()
    for _,p in ipairs({.01,.1,.5,.6,.9})do
        local outcomes={{1,1-p},{101,p}}
        for _,cost in ipairs({20,41,51,80})do
            local m=ready(synthetic(outcomes,cost))
            for _,n in ipairs({1,5,10})do
                local q=A.DEBatchQuote(m,n);local expected=exact(outcomes,n,cost*n)
                check(q.chance<=expected+1e-9,'lower exceeds exact');check(q.upper>=expected-1e-9,'upper below exact')
                near(q.upper,q.chance) -- discrete ties remain exact on a common spacing
            end
        end
    end
end)
test('fractional values with profitable minimums still require a whole copper of batch profit',function()
    reset();local outcomes={{10.03,.6},{11.03,.4}};local m=ready(synthetic(outcomes,10))
    for _,n in ipairs({1,5,10})do
        local q=A.DEBatchQuote(m,n);local expected=exact(outcomes,n,10*n)
        check(q.chance<=expected+1e-9);check(q.upper>=expected-1e-9)
    end
end)
test('large craft-output batches keep expected totals while withholding unavailable odds',function()
    reset();local r=synthetic({{1,.5},{101,.5}},50,60);r.batchUnit=60
    local m=ready(r);check(not m.oddsPending);check(m.oddsReason:find('too large',1,true))
    eq(A.DEBatchQuote(m,600).profit,600);check(not A.DEBatchQuote(m,600).chance)
end)
test('screenshot Hillman shoulders odds use actual drop outcomes instead of the 332 item bound',function()
    reset()
    local outcomes={{439*.855,.375},{878*.855,.375},{1909*.855,.1},{3818*.855,.1},{2290*.855,.05}}
    local m=ready(synthetic(outcomes,800))
    near(m.expectedNet,1009.819125)
    local values={}
    for _,n in ipairs({1,5,10})do
        local q=A.DEBatchQuote(m,n);local expected=exact(outcomes,n,800*n)
        check(q.chance<=expected+1e-9);check(q.upper>=expected-1e-9);check(q.upper-q.chance<.02)
        values[#values+1]=n..'='..string.format('%.2f%%',expected*100)..' ('..A.DEBatchChanceText(q)..')'
    end
    print('SCREENSHOT BATCH ODDS: '..table.concat(values,', '))
end)
test('saturated jackpot states preserve probability mass without inventing wins',function()
    reset();local outcomes={{1,.999},{1e8,.001}};local m=ready(synthetic(outcomes,100))
    for _,n in ipairs({1,5,10})do local q=A.DEBatchQuote(m,n);near(q.chance,1-.999^n);near(q.upper,q.chance)end
end)
test('probability convolution is bounded paused offscreen and cached after completion',function()
    reset();A.OpenSuite('Disenchant');local r=row();A.rows={r};A.Refresh()
    local m=r.deBatchModel;check(m.oddsPending);A.DEBatchWork(A.WorkBudget(10,100))
    local job=m.job;check(job.operations<=2000);local before=job.operations
    A.OpenSuite('Scan');drain();eq(job.operations,before)
    A.OpenSuite('Disenchant');A.rows={r};A.Refresh();drain();check(not m.oddsPending);check(not m.job)
    local odds=m.odds;for _=1,100 do A.Refresh()end;eq(m.odds,odds);eq(#T.calls(),0)
end)

test('learned models use whole correlated material outcomes and preserve their expected value',function()
    reset();A.OpenSuite('Disenchant');A.options.minDESamples=5
    local item=T.armor(101);item.key=T.key(101)
    for _=1,4 do A.RecordDisenchant(item,{[10940]=1,[10938]=1})end
    A.RecordDisenchant(item,{[10940]=2,[10938]=2})
    local r=row(1000,1,item);A.selected=r;local m=A.RequestDEBatch(r);check(m.pending)
    drain();check(m.available and not m.pending);eq(m.samples,5)
    near(m.mean,5130);near(m.variance,2924100);eq(m.singleChance,1);eq(#T.calls(),0)
end)

test('observed batch work is bounded cancelled safely and restarted only when requested',function()
    reset();A.OpenSuite('Disenchant');A.options.minDESamples=5
    local item=T.armor(101);item.key=T.key(101);A.RecordDisenchant(item,{[10940]=1})
    local events=A.LearningEvents(item)
    for i=2,1000 do events[i]={at=time(),outputs={[10940]=i%2+1}}end
    local r=row(500,1,item);A.selected=r;local m=A.RequestDEBatch(r)
    A.DEBatchWork(A.WorkBudget(1000,100));eq(A.deBatchJob.index,151)
    A.ClearSelection();check(not A.deBatchJob)
    A.selected=r;local restarted=A.RequestDEBatch(r);check(restarted~=m)
    drain();check(restarted.available);eq(restarted.samples,1000)
    local before=#T.calls();for _=1,100 do A.RequestDEBatch(r);A.BackgroundTick()end
    check(not A.deBatchJob);eq(#T.calls(),before)
end)

test('very diverse learned outcomes retain averages without unbounded probability work',function()
    reset();A.options.useLearned=true;A.options.minDESamples=5
    local item=T.armor(101);item.key=T.key(101);A.RecordDisenchant(item,{[10940]=1})
    local events=A.LearningEvents(item)
    for i=2,300 do events[i]={at=time(),outputs={[10940]=i}}end
    local m=ready(row(100000,1,item));check(m.available and not m.oddsPending)
    eq(m.samples,300);check(m.outcomesTooComplex);check(m.oddsReason:find('distinct',1,true))
    check(A.DEBatchQuote(m,5).profit>0);check(not A.DEBatchQuote(m,5).chance);eq(#T.calls(),0)
end)

test('DE batch view toggles without rescanning or losing the selected buyout',function()
    reset();A.OpenSuite('Disenchant');local r=row();A.window.deDetailsExpanded=true;A.ShowDetails(r)
    drain();local panel=A.window.breakdown;check(not panel.batch:IsShown());eq(panel.batchButton:GetText(),'Batch plan')
    local calls=#T.calls();panel.batchButton.scripts.OnClick();drain()
    check(panel.batch:IsShown());check(not panel.rows[1]:IsShown());check(not panel.summary:IsShown())
    check(panel.batch.plan:GetText():find('one item',1,true));check(T.plain(panel.batch.average:GetText()):find('10s 52c',1,true))
    check(T.plain(panel.batch.cards[1]:GetText()):find('10s 52c',1,true));check(A.window.reviewBuy.enabled)
    eq(A.selected,r);eq(#T.calls(),calls)
    panel.batchButton.scripts.OnClick();check(panel.rows[1]:IsShown());check(panel.summary:IsShown());check(not panel.batch:IsShown())
    panel.batchButton.scripts.OnClick();check(panel.batch:IsShown());eq(A.window.itemPane.details:GetText(),'DE materials')
    A.window.itemPane.details.scripts.OnClick();check(panel:IsShown());check(not panel.batch:IsShown());check(panel.rows[1]:IsShown())
    panel.batchButton.scripts.OnClick();A.ShowDetails(r);A.Refresh();check(panel.batch:IsShown()) -- passive updates retain the batch view
    local other=row(500);A.rows={other};A.Refresh();A.window.rows[1].scripts.OnClick(A.window.rows[1])
    eq(A.selected,other);check(panel:IsShown());check(not panel.batch:IsShown());check(panel.rows[1]:IsShown())
    eq(panel.offset,0);eq(#T.calls(),calls)
    A.ClearSelection();check(not panel:IsShown())
end)

test('batch view shows negative averages with the correct sign and does not promise a profitable batch',function()
    reset();A.OpenSuite('Disenchant');local r=row(3000);A.window.deDetailsExpanded=true;A.ShowDetails(r)
    local panel=A.window.breakdown;panel.batchButton.scripts.OnClick();drain()
    check(T.plain(panel.batch.average:GetText()):find('-9s 48c',1,true))
    check(panel.batch.plan:GetText():find('No profitable average',1,true))
    panel.batchButton.scripts.OnClick();A.ClearSelection()
end)

test('DE list shows the same suggested batch without selection and caches only visible rows',function()
    reset();A.OpenSuite('Disenchant')
    local rows={};for i=1,5000 do rows[i]=row()end;A.rows=rows
    local requests=#T.calls();A.Refresh();drain()
    eq(A.window.columns[8]:GetText(),'Odds 1/5/10');check(not A.selected)
    for i=1,A.window.visibleRows do eq(A.window.rows[i].fields[8]:GetText(),A.DEBatchOddsCell(rows[i].deBatchModel))end
    check(not rows[A.window.visibleRows+1].deBatchModel);check(not rows[5000].deBatchModel)
    local model=rows[1].deBatchModel;local odds=model.odds
    for _=1,100 do A.Refresh()end
    eq(rows[1].deBatchModel,model);eq(model.odds,odds);check(not model.job);eq(#T.calls(),requests)
    A.window.deDetailsExpanded=true;A.ShowDetails(rows[1]);A.window.breakdown.batchButton.scripts.OnClick()
    check(A.window.breakdown.batch.plan:GetText():find('one item',1,true))
    A.window.breakdown.batchButton.scripts.OnClick();A.ClearSelection()
end)

local function learnedRows(count,eventsPerItem)
    A.options.minDESamples=5
    local rows={}
    for id=101,100+count do
        local item=T.armor(id);item.key=T.key(id);item.link='item:'..id
        A.RecordDisenchant(item,{[10940]=1})
        local events=A.LearningEvents(item)
        for i=2,eventsPerItem do events[i]={at=time(),outputs=i%5==0 and {[10938]=2} or {[10940]=1}}end
        rows[#rows+1]=A.Evaluate({item=item,key=item.key,quantity=1,buyout=1000},
            {[10940]={price=1000},[10938]={price=4000}},A.db.settings,A.db.priceCaps)
    end
    return rows
end

test('all visible learned DE rows finish without clicking or repeatedly cancelling each other',function()
    reset();A.OpenSuite('Disenchant');A.rows=learnedRows(A.DEPageSize()+1,20)
    local requests=#T.calls();A.Refresh();check(not A.selected)
    for i=1,A.window.visibleRows do eq(A.window.rows[i].fields[8]:GetText(),'...')end
    check(not A.rows[A.window.visibleRows+1].deBatchModel);drain()
    for i=1,A.window.visibleRows do
        local model=A.rows[i].deBatchModel
        check(model.available and not model.pending);eq(model.samples,20)
        eq(A.window.rows[i].fields[8]:GetText(),A.DEBatchOddsCell(model))
    end
    check(not A.deBatchJob);eq(#T.calls(),requests);check(not A.rows[A.window.visibleRows+1].deBatchModel)
end)

test('learned list calculations pause offscreen and resume bounded work when returning',function()
    reset();A.OpenSuite('Disenchant');local rows=learnedRows(A.DEPageSize()+1,1000);A.rows=rows;A.Refresh()
    local first=rows[1].deBatchModel;A.DEBatchWork(A.WorkBudget(1000,100));eq(first.job.index,151)
    A.offset=1;A.Refresh();A.DEBatchWork(A.WorkBudget(1000,100))
    eq(first.job.index,151);eq(rows[2].deBatchModel.job.index,151)
    local requests=#T.calls();A.OpenSuite('Scan');drain()
    eq(first.job.index,151);eq(rows[2].deBatchModel.job.index,151);check(not A.deBatchJob)
    A.OpenSuite('Disenchant');A.rows=rows;A.offset=0;A.Refresh()
    A.DEBatchWork(A.WorkBudget(1000,100));eq(first.job.index,301)
    drain();check(first.available);eq(#T.calls(),requests)
end)

test('list placeholders distinguish insufficient drop data and the planning limit',function()
    reset();A.OpenSuite('Disenchant')
    A.ItemYields[101]={{id=10940,expected=2}};local custom=row(500);A.ItemYields[101]=nil
    A.rows={custom,row(2051),row()};A.Refresh();drain()
    eq(A.window.rows[1].fields[8]:GetText(),'--')
    check(A.window.rows[2].fields[8]:GetText():find('%%'))
    check(A.window.rows[3].fields[8]:GetText():find('%%'));eq(#T.calls(),0)
end)

test('clearing a selected pending model cannot leave a visible list batch stuck preparing',function()
    reset();A.OpenSuite('Disenchant');A.rows=learnedRows(1,1000);A.Refresh()
    local r=A.rows[1];A.selected=r;local old=r.deBatchModel
    A.ClearSelection();check(not old.job);A.Refresh()
    check(r.deBatchModel~=old);drain()
    check(r.deBatchModel.available);check(A.window.rows[1].fields[8]:GetText()~='...')
end)

test('new prices and learning revisions invalidate the displayed suggestion',function()
    reset();A.OpenSuite('Disenchant');A.rows={row()};A.Refresh();drain()
    local old=A.rows[1].deBatchModel;local chance=A.DEBatchQuote(old,5).chance
    A.learningRevision=(A.learningRevision or 0)+1;A.Refresh();check(A.rows[1].deBatchModel~=old)
    A.rows={row(1500)};A.Refresh();drain()
    check(A.DEBatchQuote(A.rows[1].deBatchModel,5).chance<chance);eq(#T.calls(),0)
end)
