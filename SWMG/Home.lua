local _, A = ...
local function signature()
    local s=A.db.settings
    return table.concat({A.AnalyticsRevision(),tostring(A.Option("craftSafePrices")),A.ledgerRevision or 0,A.Profession.revision or 0,A.itemDataRevision or 0,
        A.qualityRevision or 0,s.cut,s.haircut,s.minProfit,s.minROI,s.maxBuyout,A.FeatureState().filters.craftMinimum or 0},":")
end
local function top(rows, row)
    rows[#rows+1]=row;table.sort(rows,function(a,b)return a.profit>b.profit end)
    if #rows>3 then rows[4]=nil end
end
function A.HomeData()
    A.CurrentPricesPending()
    local state, sig = A.FeatureState(), signature()
    local now=time()
    local day=date("%Y-%m-%d",now)
    if A.homeCache and A.homeCache.state==state and A.homeCache.signature==sig and A.homeCache.day==day then return A.homeCache end
    if not A.homeJob or A.homeJob.state~=state or A.homeJob.signature~=sig or A.homeJob.model.day~=day then
        local d=date("*t",now)
        local midnight=now-(d.hour*3600+d.min*60+d.sec)
        local model={state=state,signature=sig,today=0,todayValued=0,valued=0,netSales=0,unknown=0,sales=0,crafts=0,learned=0,restock=0,opportunities={},buckets={},from=midnight-6*86400}
        model.day=day
        model.pricedSales,model.excludedNet=0,0
        if A.MageTrades.IsMage() then model.mageTrend=A.MageTrades.NewTrend(now) end
        -- Local calendar midnights handle 23/25-hour days. Older clients can
        -- fall back to timestamp arithmetic if time(table) is unavailable.
        for i=7,1,-1 do
            local ok,at=pcall(time,{year=d.year,month=d.month,day=d.day-(7-i),hour=0,min=0,sec=0})
            local check=ok and type(at)=="number" and date("*t",at)
            if not check or check.hour~=0 or check.min~=0 or check.sec~=0 or at>now or (i<7 and at>=model.buckets[i+1].at) then
                at=i==7 and midnight or model.buckets[i+1].at-86400
            end
            model.buckets[i]={at=at,profit=0,unknown=0,outcomes=0,valued=0}
        end
        model.from=model.buckets[1].at
        A.homeJob={state=state,signature=sig,model=model,index=1,phase="ledger",professions=A.OwnCraftingProfessions()}
    end
    -- Work runs in the shared frame budget, never in the tab click handler.
    return nil
end
function A.HomeWork(budget)
    local job=A.homeJob;if not job then return end
    if A.FeatureState()~=job.state or signature()~=job.signature then A.homeJob=nil;return end
    local pricesPending=A.CurrentPricesPending() or A.loadJob
    local m=job.model
    if pricesPending and (not m.mageTrend or job.phase=="recipes") then return end
    while budget() do
        A.backgroundWorked=true
        if job.phase=="ledger" then
            local e=job.state.ledger[job.index]
            if e then
                job.index=job.index+1
                if m.mageTrend and e.mageService then A.MageTrades.AddToTrend(m.mageTrend,e) end
                if e.at>=m.from and e.at<=time() then
                    local index=7;while index>1 and e.at<m.buckets[index].at do index=index-1 end
                    local b=m.buckets[index]
                    local profit,known=A.RealizedResult(e)
                    if known~=nil then
                        b.outcomes=b.outcomes+1
                        if known==false then b.unknown=b.unknown+1 end
                        if profit~=nil then b.profit=b.profit+profit;b.valued=b.valued+1;m.valued=m.valued+1 end
                    end
                    if index==7 and e.kind=="Sale" then
                        m.sales=m.sales+1
                        if known then m.pricedSales=m.pricedSales+1
                        else
                            local covered=profit and e.knownQuantity/e.quantity or 0
                            m.excludedNet=m.excludedNet+(e.proceeds or 0)*(1-covered)
                        end
                    end
                    if e.kind=="Sale" then m.netSales=m.netSales+(e.proceeds or 0) end
                end
            else
                m.today,m.unknown,m.todayValued=m.buckets[7].profit,m.buckets[7].unknown,m.buckets[7].valued
                job.phase=m.mageTrend and "mage" or "recipes"
            end
        elseif job.phase=="mage" then
            if not A.MageTrades.FinishTrend(m.mageTrend,budget) then return end
            job.phase="recipes"
            A.uiRevision=(A.uiRevision or 0)+1
            if pricesPending then return end
        elseif job.phase=="recipes" then
            local id,r=next(job.state.recipes,job.cursor);job.cursor=id
            if not id then job.phase="done"
            elseif A.ActiveCraftRecipe(r,job.professions) then
                m.learned=m.learned+1
                local row=A.CraftQuote(r)
                if row and row.profit and row.profit>0 and row.profit>=(job.state.filters.craftMinimum or 0) and A.QualityCraft(row) then
                    m.crafts=m.crafts+1
                    top(m.opportunities,{name=row.name,key=row.key,link=row.link,cost=row.cost,profit=row.profit,kind="Crafting",row=row})
                    local rule=job.state.craftRestock and job.state.craftRestock[tostring(r.id)]
                    if rule and row.profit/row.quantity>=rule.minimum and not row.stale and not row.incomplete then
                        local stock=A.Profession:Stock(r.key,A.Option("includeAlts"))
                        if stock.total<rule.target then m.restock=m.restock+1 end
                    end
                end
            end
        else
            A.homeCache=m;A.homeJob=nil;return
        end
    end
end
function A.HomeOpportunities(model)
    local rows={}
    for _,row in ipairs(model and model.opportunities or {}) do top(rows,row) end
    -- Only the top three eligible DE listings are needed. The DE cache is sorted
    -- by the user's chosen field, so use its rows without changing that ordering.
    if not A.DEPreparing() and not A.deValuationDirty and not A.Scanner:Busy() then
        local cached=A.homeDETop
        if not cached or cached.source~=A.rows then
            -- This is prepared alongside the DE job, not by scanning on every refresh.
            cached={source=A.rows,rows=A.deTop or {}};A.homeDETop=cached
        end
        for _,row in ipairs(cached.rows) do top(rows,{name=row.item.name,key=row.key,link=row.item.link,cost=row.buyout,profit=row.profit,kind="Disenchant",row=row}) end
    end
    return rows
end
function A.HomeScanText()
    if A.Scanner:Busy() then
        local run=A.Scanner.run
        local task=run.gearOnly and "DE gear refresh in progress (saved material prices)"
            or run.method=="candidates" and "DE candidate check in progress" or "Market scan in progress"
        return task.." | previous scans remain in 90-day history"
    end
    local record=A.LatestMarketRecord()
    local s=record and record.meta
    if not s then return "No saved market scan. Update market at the auction house to get started." end
    local stamp=s.completedAt or s.startedAt
    return A.CharacterLabel(record.ownerScope or A.Market.scope).." | "..(s.complete and "Complete market scan" or "Partial market scan").."  |  "..(stamp and A.PriceAge(stamp) or "Unknown age").."  |  "
        ..A.ArchiveCount(record,"market").." variants  |  90-day history"
end
