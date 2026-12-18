local _, A = ...
local LIMIT = 100000
A.DEBatchLimit = LIMIT
A.DEBatchSizes = {1,5,10}
local prepareOdds, oddsStep

local function finite(n) return type(n)=="number" and n==n and math.abs(n)<1e18 end
local function invalid(model,why)
    model.pending,model.available,model.reason=false,false,why
    return model
end
local function add(model,value,weight)
    local total=model.weight+weight
    local delta=value-model.mean
    model.mean=model.mean+weight*delta/total
    model.m2=model.m2+weight*delta*(value-model.mean)
    model.weight=total
    model.minimum=math.min(model.minimum or value,value)
    if not model.outcomesTooComplex then
        if not model.outcomeWeights[value] then model.outcomeCount=(model.outcomeCount or 0)+1 end
        if model.outcomeCount>128 then model.outcomesTooComplex=true;model.outcomeWeights={}
        else model.outcomeWeights[value]=(model.outcomeWeights[value] or 0)+weight end
    end
    if value>=math.floor(model.unitCost)+1 then model.singleWins=model.singleWins+weight end
end
local function finish(model)
    if model.weight<=0 then return invalid(model,"No retained drop outcomes") end
    model.variance=math.max(0,model.m2/model.weight)
    model.singleChance=model.singleWins/model.weight
    -- Never mix a different learned distribution with the selected price row.
    if math.abs(model.mean-model.expectedNet)>math.max(.00001,math.abs(model.expectedNet)*1e-9) then
        return invalid(model,"Drop data changed; refresh the saved DE list")
    end
    model.pending,model.available=false,true
    prepareOdds(model)
    return model
end

-- Quantity ranges for the EXISTING Classic estimate, not verified Forever
-- drops. Uniform integer ranges match its conditional means. Reference:
-- https://github.com/mangoszero/database/blob/master/World/Setup/FullDB/disenchant_loot_template.sql
local classicRanges={
    [1]={1,1},[1.5]={1,2},[2.5]={2,3},[3]={2,4},[3.5]={2,5},[5]={4,6},
}
function A.RequestDEBatch(row)
    if not row then return end
    local cached=row.deBatchModel
    if cached and cached.revision==(A.learningRevision or 0) then
        if cached.job then A.deBatchPending=true end
        if not (cached.pending or cached.oddsPending) or cached.job then return cached end
    end
    local model={revision=A.learningRevision or 0,weight=0,mean=0,m2=0,singleWins=0,
        block=row.quantity,unit=row.batchUnit or 1,source=row.source,prices={},outcomeWeights={},row=row}
    row.deBatchModel=model
    if not finite(row.quantity) or row.quantity<1 or row.quantity~=math.floor(row.quantity)
        or not finite(model.unit) or model.unit<1 or model.unit~=math.floor(model.unit)
        or not finite(row.buyout) or row.buyout<=0 or not finite(row.gross)
        or not finite(row.cut) or not finite(row.haircut) or row.cut<0 or row.cut>100 or row.haircut<0 or row.haircut>100 then
        return invalid(model,"Missing purchase or material values")
    end
    model.purchaseCost=row.buyout
    model.unitCost=row.buyout/row.quantity
    model.expectedNet=A.AdjustedValue(row.gross,row.cut,row.haircut)/row.quantity
    model.margin=model.expectedNet-model.unitCost
    if math.abs(model.margin)<1e-8 then model.margin=0 end
    for _,output in ipairs(row.breakdown or {}) do
        if not finite(output.price) or output.price<=0 then return invalid(model,"Missing material prices") end
        model.prices[output.id]=output.price
    end
    if type(row.source)=="string" and row.source:find("^Observed Forever") then
        model.pending=true
        A.deBatchPending=true
        model.job={row=row,model=model,events=A.LearningEvents(row.item),index=1,cutoff=time()-A.HISTORY_SECONDS}
        if not A.deBatchJob then A.deBatchJob=model.job end
        return model
    end
    if row.source~="Classic estimate" then
        return invalid(model,"Drop quantities / combined outcomes are unknown")
    end
    local total=0
    for _,output in ipairs(row.breakdown or {}) do
        local chance,average=output.chance,output.average
        if not finite(chance) or chance<=0 or chance>1 or not finite(average) then
            return invalid(model,"Drop chances are unknown")
        end
        local range
        for mean,counts in pairs(classicRanges) do if math.abs(mean-average)<1e-8 then range=counts;break end end
        if not range then return invalid(model,"Drop quantity distribution is unknown") end
        total=total+chance
        for quantity=range[1],range[2] do
            add(model,A.AdjustedValue(quantity*output.price,row.cut,row.haircut),chance/(range[2]-range[1]+1))
        end
    end
    if math.abs(total-1)>1e-8 then return invalid(model,"Drop chances do not form a complete outcome model") end
    return finish(model)
end

local function visibleRow(row)
    if A.FrameVisible(A.window) then
        if A.selected==row then return true end
        for _,display in ipairs(A.window.rows or {}) do
            if display.data==row and display:IsShown() then return true end
        end
    end
    local v=A.professionPanel
    if A.CraftDEVisible and A.CraftDEVisible() then
        if v.selected and v.selected.craftBatchRow==row then return true end
        for _,display in ipairs(v.rows) do
            if display:IsShown() and display.data and display.data.craftBatchRow==row then return true end
        end
    end
    return false
end
local function pendingJob(row)
    local model=row and row.deBatchModel
    return model and (model.pending or model.oddsPending) and model.revision==(A.learningRevision or 0) and model.job
end
local function publish(job)
    job.model.job=nil
    A.deBatchJob=nil
    A.deBatchPending=true -- pick up the next visible row on the following slice
    if A.RefreshDEBatchUI then A.RefreshDEBatchUI(job.row,job.model) end
    if A.RefreshDEBatchCells then A.RefreshDEBatchCells() end
    if A.RefreshCraftDEBatchCells then A.RefreshCraftDEBatchCells() end
end
function A.DEBatchWork(budget)
    local deVisible=A.FrameVisible(A.window)
    local v=A.professionPanel
    local craftVisible=A.CraftDEVisible and A.CraftDEVisible()
    if not deVisible and not craftVisible then A.deBatchJob,A.deBatchPending=nil,nil;return end
    local job=A.deBatchJob
    if job and (not visibleRow(job.row) or job.model.revision~=(A.learningRevision or 0)
        or job.model.job~=job) then job=nil;A.deBatchJob=nil end
    if not job then
        job=deVisible and pendingJob(A.selected) or nil
        if not job and deVisible then
            for _,display in ipairs(A.window.rows or {}) do
                if display:IsShown() then job=pendingJob(display.data);if job then break end end
            end
        end
        if not job and craftVisible then
            job=v.selected and pendingJob(v.selected.craftBatchRow)
            if not job then
                for _,display in ipairs(v.rows) do
                    if display:IsShown() and display.data then
                        job=pendingJob(display.data.craftBatchRow);if job then break end
                    end
                end
            end
        end
        A.deBatchJob=job
    end
    if not job then A.deBatchPending=nil;return end
    if job.odds then
        if oddsStep(job,budget) then publish(job) end
        return
    end
    local count=0
    while job.index<=#job.events and count<150 and budget() do
        A.backgroundWorked=true
        local event=job.events[job.index]
        if event.at>=job.cutoff then
            local gross=0
            for id,quantity in pairs(event.outputs) do
                local price=job.model.prices[id]
                if not price or not finite(quantity) or quantity<1 then
                    invalid(job.model,"Missing prices for an observed outcome");publish(job)
                    return
                end
                gross=gross+price*quantity
            end
            -- Whole events preserve materials that dropped together; treating
            -- their individual hit rates as independent would invent variance.
            add(job.model,A.AdjustedValue(gross,job.row.cut,job.row.haircut),1)
        end
        job.index=job.index+1;count=count+1
    end
    if job.index<=#job.events then return end
    job.model.samples=job.model.weight
    finish(job.model)
    if job.model.oddsPending then A.deBatchJob=job.model.job
    else publish(job) end
end

function A.DEBatchQuote(model,requested)
    if not model or not finite(model.margin) or not finite(requested) or requested<1 or requested>LIMIT then return end
    -- A detailed auction is bought as a whole stack. Projections use multiples
    -- of that stack; catalogue possibilities represent one item.
    local n=math.ceil(requested/model.block)*model.block
    if n>LIMIT then return end
    local cost=model.purchaseCost*(n/model.block)
    local row=model.row
    local q={quantity=n,cost=cost,net=A.NetProceeds(row.gross*(n/model.block),row.cut,row.haircut)}
    q.profit=q.net-cost
    if not model.available then return q end
    if n==1 then q.chance=model.singleChance;q.upper=q.chance;q.exact=true
    elseif model.minimum*n>=math.floor(cost)+1 then q.chance=1;q.upper=1;q.exact=true
    elseif model.odds and model.odds[n] then
        q.chance,q.upper=model.odds[n].lower,model.odds[n].upper
    end
    return q
end

-- Convolve whole drop outcomes for the requested 1/5/10 batches. Quantize
-- DOWN on a bounded grid and track the maximum rounding loss separately;
-- the resulting interval encloses the modeled probability. Unlike the old
-- variance-only bound this preserves rare drops and multi-material events.
-- Work and memory are bounded, and only visible rows are scheduled.
prepareOdds=function(model)
    model.odds,model.targets={},{}
    local horizon,needed,ceiling=0,false,0
    for _,count in ipairs(A.DEBatchSizes) do
        local n=math.ceil(count*model.unit/model.block)*model.block
        model.targets[n]=true;horizon=math.max(horizon,n)
        ceiling=math.max(ceiling,math.floor(model.purchaseCost*n/model.block)+1-model.minimum*n)
        if model.minimum*n<math.floor(model.purchaseCost*n/model.block)+1 then needed=true end
    end
    if not needed then model.outcomeWeights=nil;return end
    if model.outcomesTooComplex then model.oddsReason="Too many distinct observed outcomes for the local probability limit";model.outcomeWeights=nil;return end
    if horizon>400 then model.oddsReason="Batch too large for the local probability calculation";model.outcomeWeights=nil;return end
    local cap=4096
    local step=ceiling/cap
    if step<=0 then model.outcomeWeights=nil;return end
    -- Preserve a common outcome spacing when it fits the bounded grid. This
    -- resolves discrete break-even ties exactly instead of blurring their
    -- probability into the rounding interval (especially two-outcome models).
    local spacing,aligned
    for value in pairs(model.outcomeWeights) do
        local delta=value-model.minimum
        if delta>0 then spacing=math.min(spacing or delta,delta) end
    end
    if spacing then
        local safe,ok=spacing,true
        for value in pairs(model.outcomeWeights) do
            local delta=value-model.minimum
            local index=math.floor(delta/spacing+.5)
            if math.abs(delta-index*spacing)>1e-8*math.max(1,delta) then ok=false;break end
            if index>0 then safe=math.min(safe,delta/index) end
        end
        if ok and safe>0 and math.ceil(ceiling/safe)<=cap then
            aligned=spacing;step=safe;cap=math.ceil(ceiling/step)
        end
    end
    local weights,maxError={},0
    for value,weight in pairs(model.outcomeWeights) do
        local delta=value-model.minimum
        local index=math.min(cap,aligned and math.floor(delta/aligned+.5) or math.floor(delta/step))
        weights[index]=(weights[index] or 0)+weight/model.weight
        if index<cap then maxError=math.max(maxError,delta-index*step) end
    end
    model.outcomeWeights=nil
    local outcomes={}
    for index,weight in pairs(weights) do outcomes[#outcomes+1]={index=index,weight=weight} end
    table.sort(outcomes,function(a,b)return a.index<b.index end)
    model.oddsPending=true
    model.job={odds=true,row=model.row,model=model,cap=cap,step=step,error=maxError,outcomes=outcomes,
        states={[0]=1},keys={0},next={},nextKeys={},si=1,oi=1,n=1,horizon=horizon,operations=0}
    A.deBatchPending=true
end
oddsStep=function(job,budget)
    local count=0
    while count<2000 and budget() do
        A.backgroundWorked=true
        count=count+1;job.operations=job.operations+1
        if job.operations>2000000 then
            job.model.oddsPending=false;job.model.oddsReason="Drop distribution too complex for the local probability limit"
            return true
        end
        if job.sumIndex then
            local index=job.keys[job.sumIndex]
            if index then
                local value=index*job.step
                -- Saturated states exceed every target's cost; no mass is
                -- discarded or normalized away when the grid is capped.
                if index==job.cap or value>=job.threshold then job.lower=job.lower+job.states[index] end
                if index==job.cap or value+job.n*job.error>=job.threshold then job.upper=job.upper+job.states[index] end
                job.sumIndex=job.sumIndex+1
            else
                job.model.odds[job.n]={lower=math.min(1,job.lower),upper=math.min(1,job.upper)}
                job.sumIndex=nil;job.n=job.n+1
            end
        elseif job.n>job.horizon then job.model.oddsPending=false;return true
        elseif job.si>#job.keys then
            job.states,job.keys=job.next,job.nextKeys
            job.next,job.nextKeys,job.si,job.oi={},{},1,1
            if job.model.targets[job.n] then
                local cost=job.model.purchaseCost*job.n/job.model.block
                job.threshold=math.floor(cost)+1-job.model.minimum*job.n
                job.lower,job.upper,job.sumIndex=0,0,1
            else job.n=job.n+1 end
        else
            local index=job.keys[job.si]
            local outcome=job.outcomes[job.oi]
            local dest=math.min(job.cap,index+outcome.index)
            if not job.next[dest] then job.next[dest]=0;job.nextKeys[#job.nextKeys+1]=dest end
            job.next[dest]=job.next[dest]+job.states[index]*outcome.weight
            job.oi=job.oi+1
            if job.oi>#job.outcomes then job.oi=1;job.si=job.si+1 end
        end
    end
    return false
end
function A.DEBatchChanceText(q)
    if not q or q.chance==nil then return "unknown" end
    local lo=math.floor(q.chance*100+1e-8)
    local hi=math.ceil((q.upper or q.chance)*100-1e-8)
    return lo==hi and lo.."%" or lo.."-"..hi.."%"
end
function A.DEBatchOddsCell(model)
    if not model or model.pending or model.oddsPending then return "..." end
    if not model.available then return "--" end
    if model.oddsCell then return model.oddsCell end
    local cells={}
    for _,count in ipairs(A.DEBatchSizes) do
        local q=A.DEBatchQuote(model,count*model.unit)
        if not q or q.chance==nil then cells[#cells+1]="?"
        elseif (q.upper or q.chance)-q.chance>.02 then cells[#cells+1]="?"
        else cells[#cells+1]=tostring(math.floor(q.chance*100+1e-8)) end
    end
    -- Rounded down, at most two percentage points of numeric uncertainty.
    -- Details show the enclosing interval instead of implying exact odds.
    model.oddsCell=table.concat(cells,"/").."%"
    return model.oddsCell
end
function A.DEBatchCell(row,request)
    local model=row and row.deBatchModel
    if request and model and model.job then A.deBatchPending=true end
    if not model or model.revision~=(A.learningRevision or 0) or request and (model.pending or model.oddsPending) and not model.job then
        model=request and A.RequestDEBatch(row) or nil
    end
    return A.DEBatchOddsCell(model)
end
