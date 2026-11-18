local _, A = ...
local M = A.Market
local function count(n) return type(n)=="number" and n==n and n>=0 and n<1e12 and n==math.floor(n) end
local function positive(n) return type(n)=="number" and n==n and n>0 and n<1e14 end
local function stamp(r) return r.meta.completedAt or r.meta.startedAt or 0 end
local function valid(j)
    return j.index==A.archiveIndex and j.state==A.features and j.scope==M.scope and j.archiveRevision==A.archiveRevision
        and j.historyRevision==A.historyRevision
        and j.ledgerRevision==A.ledgerRevision and j.ledger==A.features.ledger and j.minute==math.floor(time()/60)
        and j.book==A.features.depth[j.keyString]
end
function A.InsightsVisible()
    local f=A.suite
    return A.FrameVisible(f) and f.itemPane and A.FrameVisible(f.itemPane.insights)
        and f.selected and A.insightJob and A.Key(f.selected.key)==A.insightJob.keyString
end
function A.MarketInsights(key,days)
    days=(days==7 or days==90) and days or 30
    if not key or key.itemID<=0 or A.HistoryPending() then return nil,true end
    local state=A.FeatureState()
    local cache=A.insightCache
    if not cache or cache.state~=state then cache={state=state,items={},order={}};A.insightCache=cache end
    local k=A.Key(key);local id=k.."/"..days
    local saved=cache.items[id]
    if saved and valid(saved) then return saved.result,false end
    local j=A.insightJob
    if not j or j.id~=id or not valid(j) then
        local index=A.archiveIndex
        j={id=id,keyString=k,key=key,days=days,index=index,state=state,scope=M.scope,minute=math.floor(time()/60),
            archiveRevision=A.archiveRevision,historyRevision=A.historyRevision,ledgerRevision=A.ledgerRevision,ledger=state.ledger,book=state.depth[k],
            cutoff=time()-days*86400,interface=select(4,GetBuildInfo()),phase="refs",cursor=1,byRecord={},rows={},
            priceRows={unit={},starting={}},liveSources=index.liveSources,liveSource=1,
            refs=index.rows[k] and index.rows[k].points or {},result={days=days,samples=0,sum=0,sold=0,sales=0,expired=0,cancelled=0}}
        A.insightJob=j
    end
    return saved and saved.result or nil,true
end
local function before(a,b) return a.at<b.at or a.at==b.at and a.order<b.order end
local function priceObservation(j,p)
    if type(p.at)~="number" or p.at~=p.at or p.at<j.cutoff or p.at>time()+60 then return end
    if not positive(p.price) or p.quantity==0 then p.price=nil end
    local basis=p.basis=="starting" and "starting" or "unit"
    local rows=j.priceRows[basis];p.order=#rows+1;rows[#rows+1]=p
    local last=j.lastPriceObservation
    if p.price and (not last or p.at>last.at or p.at==last.at and basis=="unit") then
        j.lastPriceObservation=p;j.result.priceBasis=basis
    end
    if p.price and basis=="unit" and (not j.lastUnit or p.at>=j.lastUnit.at) then j.lastUnit=p end
end
local function sample(j,p,priceOnly)
    local result=j.result
    if not priceOnly and p.quantity==nil then j.volumeSegment=(j.volumeSegment or 0)+1 end
    if p.price==nil then j.priceSegment=(j.priceSegment or 0)+1 end
    p.volumeSegment,p.priceSegment=j.volumeSegment or 0,j.priceSegment or 0
    if not priceOnly and p.quantity~=nil then
        result.samples=result.samples+(p.samples or 1);result.sum=result.sum+p.quantity*(p.samples or 1)
        result.previous,result.latest=result.latest,p
    end
    if not priceOnly and p.price then result.lastPrice=p.price end
    -- Retain extrema, endpoints and gaps in 48 time buckets. This bounds the
    -- cached display, without altering any of the original 90-day scan data.
    local slot=math.min(48,math.max(1,math.floor((p.at-j.cutoff)/(j.days*86400)*48)+1))
    local b=j.buckets[slot] or {};j.buckets[slot]=b
    b.first=b.first or p;b.last=p
    if (not priceOnly and p.quantity==nil) or p.price==nil then b.gap=p end
    if not priceOnly and p.quantity~=nil then
        if not b.low or p.quantity<b.low.quantity then b.low=p end
        if not b.high or p.quantity>b.high.quantity then b.high=p end
    end
    if p.price then
        if not b.cheap or p.price<b.cheap.price then b.cheap=p end
        if not b.expensive or p.price>b.expensive.price then b.expensive=p end
    end
end
function A.MarketInsightsWork(budget,force)
    local j=A.insightJob;if not j or not force and not A.InsightsVisible() then return end
    if not valid(j) then A.insightJob=nil;A.uiRevision=(A.uiRevision or 0)+1;return end
    local slice=A.WorkBudget(160,.75)
    local function work()return slice() and budget()end
    while work() do
        A.backgroundWorked=true
        if j.phase=="refs" then
            local ref=j.refs[j.cursor]
            if ref then
                local r=ref[1];j.cursor=j.cursor+1
                local row=A.ArchiveRow(r,"market",ref[2])
                if row and r.interface==j.interface and r.meta.status~="Running" then
                    priceObservation(j,r.meta.daily and A.DailyHistoryPoint(row,r,true) or
                        {at=row.seen or stamp(r),price=row.checked and row.price or not row.checked and row.browsePrice,
                        quantity=row.quantity,basis=row.checked and "unit" or "starting"})
                    if r.meta.fullMarket and r.meta.complete and (not row.seen or row.seen >= (r.meta.startedAt or stamp(r))) then
                        j.byRecord[r] = {quantity = count(row.quantity) and row.quantity or nil,
                            price = row.checked and positive(row.price) and row.price or nil}
                    else
                        j.byRecord[r] = nil
                    end
                    if r.meta.daily and row.dailyStockCount>0 and row.seen>=j.cutoff and row.seen<=time()+60 then
                        j.rows[#j.rows+1]={at=row.seen,order=#j.rows+1,quantity=row.dailyStockSum/row.dailyStockCount,
                            samples=row.dailyStockCount,price=row.checked and row.dailyCount>0 and row.dailySum/row.dailyCount or nil}
                    end
                end
            else j.phase,j.cursor="live",1 end
        elseif j.phase=="live" then
            local source=j.liveSources[j.liveSource]
            if source then
                local h=source.history[j.keyString];local p=h and h.points and h.points[j.cursor]
                if p then
                    if not p.dailyRolled then priceObservation(j,{at=p.at,price=p.price,quantity=p.quantity,basis=p.basis or "unit"}) end
                    j.cursor=j.cursor+1
                else j.liveSource,j.cursor=j.liveSource+1,1 end
            else j.phase,j.cursor="scans",1 end
        elseif j.phase=="scans" then
            local r=j.index.scans[j.cursor]
            if not r then j.phase="sort" else
                local meta,at=r.meta,stamp(r)
                if not meta.historyRolled and r.interface==j.interface and meta.fullMarket==true and not meta.gearOnly and not meta.sourceScanID
                    and meta.method~="candidates" and meta.status~="Running" and at>=j.cutoff and at<=time()+60 then
                    local p={at=at,order=j.cursor,complete=meta.complete==true}
                    if p.complete then
                        local stock = j.byRecord[r]
                        if stock then p.quantity, p.price = stock.quantity, stock.price end
                    end
                    j.rows[#j.rows+1]=p
                end
                j.cursor=j.cursor+1
            end
        elseif j.phase=="sort" then
            if not A.PreloadSort(j,work,before) then return end
            j.phase,j.cursor,j.buckets="summary",1,{}
        elseif j.phase=="summary" then
            local p=j.rows[j.cursor]
            if p then sample(j,p,j.priceOnly);j.cursor=j.cursor+1
            else j.phase,j.cursor,j.rows,j.seen="samples",1,{},{} end
        elseif j.phase=="samples" then
            local b=j.buckets[j.cursor]
            if b then for _,p in pairs(b)do if not j.seen[p] then j.seen[p]=true;j.rows[#j.rows+1]=p end end end
            j.cursor=j.cursor+1
            if j.cursor>48 then j.phase="sampleSort" end
        elseif j.phase=="sampleSort" then
            if not A.PreloadSort(j,work,before) then return end
            if not j.priceOnly then
                j.result.points=j.rows
                -- Price observations include focused refreshes and catalogue
                -- asks, while stock remains complete full-market scans only.
                -- Never join whole-auction starting asks to per-item quotes.
                j.rows=j.priceRows[j.result.priceBasis or "unit"]
                j.priceRows=nil;j.priceOnly=true;j.priceSegment=0;j.phase="sort"
            else
                j.result.pricePoints=j.rows
                if j.lastUnit then j.result.lastPrice=j.lastUnit.price end
                j.phase,j.cursor="ledger",1
            end
        elseif j.phase=="ledger" then
            local e=j.ledger[j.cursor]
            if e then
                if e.key and A.Key(e.key)==j.keyString and (e.at or 0)>=j.cutoff and (e.at or 0)<=time()+60 then
                    if e.kind=="Sale" and count(e.quantity) then j.result.sold=j.result.sold+e.quantity;j.result.sales=j.result.sales+1
                    elseif e.kind=="Expiration" then j.result.expired=j.result.expired+1
                    elseif e.kind=="Cancellation" then j.result.cancelled=j.result.cancelled+1 end
                end
                j.cursor=j.cursor+1
            else
                j.phase,j.cursor="depth",1
                local b=j.book
                if b and b.at and b.at>=time()-A.HISTORY_SECONDS and b.at<=time()+60 then j.result.depth={at=b.at,levels={},total=0} end
            end
        elseif j.phase=="depth" then
            local depth=j.result.depth;local level=depth and j.book.levels[j.cursor]
            if level then
                if not positive(level.price) or not count(level.quantity) or depth.last and level.price<depth.last then
                    j.result.depth=nil;j.phase="finish"
                else
                    depth.total=depth.total+level.quantity;depth.last=level.price
                    depth.levels[#depth.levels+1]={price=level.price,quantity=depth.total};j.cursor=j.cursor+1
                end
            else j.phase="finish" end
        else
            local r=j.result;r.average=r.samples>0 and r.sum/r.samples or nil;r.perDay=r.sold/j.days
            r.change=r.latest and r.previous and r.latest.quantity-r.previous.quantity or nil
            local cache=A.insightCache
            if not cache.items[j.id] then cache.order[#cache.order+1]=j.id end
            if #cache.order>6 then cache.items[table.remove(cache.order,1)]=nil end
            cache.items[j.id]={result=r,index=j.index,state=j.state,scope=j.scope,keyString=j.keyString,minute=j.minute,
                ledger=j.ledger,ledgerRevision=j.ledgerRevision,archiveRevision=j.archiveRevision,historyRevision=j.historyRevision,book=j.book}
            A.insightJob=nil;A.uiRevision=(A.uiRevision or 0)+1;return
        end
    end
end
function A.InsightCompetition(report,price)
    local d=report and report.depth;if not d or not positive(price) then return end
    local low,high,found=1,#d.levels,0
    while low<=high do local middle=math.floor((low+high)/2)
        if d.levels[middle].price<=price then found=d.levels[middle].quantity;low=middle+1 else high=middle-1 end
    end
    return found,d.at
end
function A.InsightBatch(report,recipe,target)
    local crafts,yield=A.CraftsForItems(recipe,target)
    if not crafts then return end
    local amount=crafts*yield;local latest=report and report.latest
    if not latest then return {amount=amount} end
    return {amount=amount,stock=latest.quantity,at=latest.at,percent=latest.quantity>0 and amount/latest.quantity*100 or nil}
end

local function label(parent,text,x,y,w,h)
    local f=parent:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    f:SetPoint("TOPLEFT",x,y);f:SetSize(w,h or 20);f:SetJustifyH("LEFT");f:SetJustifyV("TOP");f:SetText(text)
    return A.Style(f,"Font")
end
local function number(n) return n and string.format(n==math.floor(n) and "%.0f" or "%.1f",n) or "--" end
local function chart(parent,y)
    local p=CreateFrame("Frame",nil,parent);p:SetPoint("TOPLEFT",52,y);p:SetSize(335,44);p.lines={}
    p.low=label(parent,"",0,y-29,48,15);p.high=label(parent,"",0,y+2,48,15)
    for _,n in ipairs({0,44})do local grid=p:CreateTexture(nil,"BACKGROUND");grid:SetColorTexture(1,1,1,.1);grid:SetSize(335,1);grid:SetPoint("BOTTOMLEFT",0,n)end
    p.empty=label(p,"",4,-12,327,30)
    p.dot=p:CreateTexture(nil,"OVERLAY");p.dot:SetSize(4,4);p.dot:Hide()
    p:EnableMouse(true)
    return p
end
local function draw(plot,report,field)
    if plot.report==report then return end;plot.report=report
    for _,line in ipairs(plot.lines)do line:Hide()end;plot.dot:Hide();plot.high:SetText("");plot.low:SetText("")
    local points,lo,hi={}
    local series=report and (field=="quantity" and report.points or report.pricePoints) or {}
    for _,p in ipairs(series)do
        local value=p[field];points[#points+1]={at=p.at,price=value,segment=field=="quantity" and p.volumeSegment or p.priceSegment}
        if value~=nil then lo=math.min(lo or value,value);hi=math.max(hi or value,value) end
    end
    if not lo then plot.empty:SetText(field=="quantity" and "No recorded stock quantities in this range" or "No saved prices in this range");return end
    plot.empty:SetText("")
    local function axis(n)
        if field=="quantity" then return n>=1e6 and string.format("%.1fm",n/1e6) or n>=10000 and string.format("%.1fk",n/1000) or number(n) end
        return A.ColorMoney(n>=10000 and string.format("%.1fg",n/10000) or n>=100 and string.format("%.1fs",n/100) or number(n).."c")
    end
    plot.high:SetText(axis(hi));plot.low:SetText(axis(lo))
    local first,last=points[1].at,points[#points].at;local previous,used=nil,0
    for _,p in ipairs(A.ChartSample(points,60))do
        if p.price~=nil then
            local x=(p.at-first)/math.max(1,last-first)*335;local y=hi==lo and 22 or 4+(p.price-lo)/(hi-lo)*36
            if previous and previous.segment==p.segment then
                used=used+1;local line=plot.lines[used] or plot:CreateLine(nil,"ARTWORK");plot.lines[used]=line
                line:SetTexture("Interface\\Buttons\\WHITE8X8");line:SetThickness(1.5);line:SetVertexColor(A.ValueRGB(field=="quantity" and "cost" or "value"))
                line:SetStartPoint("BOTTOMLEFT",plot,previous.x,previous.y);line:SetEndPoint("BOTTOMLEFT",plot,x,y);line:Show()
            end
            plot.dot:SetColorTexture(A.ValueRGB(field=="quantity" and "cost" or "value"));plot.dot:ClearAllPoints();plot.dot:SetPoint("CENTER",plot,"BOTTOMLEFT",x,y);plot.dot:Show()
            previous={x=x,y=y,segment=p.segment}
        else previous=nil end
    end
end
local function build(pane)
    local v=CreateFrame("Frame",nil,pane);v:SetPoint("TOPLEFT",0,-78);v:SetSize(395,255);pane.insights=v
    v.priceTitle=label(v,"Saved price history",0,0,280,20)
    v.range=CreateFrame("Button",nil,v,"UIPanelButtonTemplate");v.range:SetPoint("TOPLEFT",290,0);v.range:SetSize(100,20);A.Style(v.range,"Button");A.MarkDropdown(v.range)
    v.range.faMenuAlignRight=true
    v.range:SetScript("OnClick",function()
        A.ChoiceMenu(v,v.range,{{text="7 days",value=7},{text="30 days",value=30},{text="90 days",value=90}},A.ViewChoice("marketDays",30),function(days)
            A.SaveViewChoice("marketDays",days);A.RefreshSuite()
        end,"ForeverMarketRange")
    end)
    v.price=chart(v,-26);label(v,"Listed units (stock, not sales)",0,-76,230,20);v.volume=chart(v,-96)
    v.period=label(v,"",235,-76,152,20);v.period:SetJustifyH("RIGHT");v.period:SetTextColor(.65,.65,.65)
    v.stock=label(v,"",0,-145,395,29);v.competition=label(v,"",0,-179,395,20)
    v.sales=label(v,"",0,-202,395,20);v.batch=label(v,"",0,-225,395,28)
    A.HelpTip(v.price,"Saved price history","Uses saved scans and explicit price checks in this range. The latest priced observation selects starting prices or verified per-item asks; the two series are kept separate. Starting prices may be bids or whole stacks, not confirmed unit buyouts. Price history lets you view either series. Opening this chart sends no queries.")
    A.HelpTip(v.volume,"Listed stock history","Complete full-market scans only; partial scans and missing item quantities leave gaps. Zero is shown only when recorded. Stock changes include new listings, purchases, cancellations and expirations; they are not sales volume. Average is per observed scan, not time-weighted. Beyond seven days, charts show daily averages through 90 days.")
    v.volume:HookScript("OnEnter",function(self)
        local r=v.report
        if r and r.latest then GameTooltip:AddLine("Latest: "..number(r.latest.quantity).." units | "..date("%m/%d %H:%M",r.latest.at),1,1,1,true);GameTooltip:Show()end
    end)
    local function tip(font,title,body)
        local hit=CreateFrame("Frame",nil,v);hit:SetAllPoints(font);hit:EnableMouse(true);A.HelpTip(hit,title,body)
    end
    tip(v.competition,"Saved competing stock","Units at or below your entered sell price, or the saved unit ask. Uses the last complete item-listing check and excludes your own stock. Check prices or open live listings to update it; changing this view sends no queries.")
    tip(v.sales,"Your recorded sales","This character's matched item-variant sales imported from mail in the chosen period. Units/day divides recorded units by the full range. Unmatched invoices and other characters are excluded; this is not market-wide demand. Expired counts are returned auction listings, not units.")
    tip(v.batch,"Planned batch versus supply","Uses minimum recipe yield rounded up to whole crafts. Amber starts at 25% of last scanned stock, a supply-comparison heuristic only. Stock size cannot establish demand or predict how quickly your batch will sell.")
    return v
end
local supported={Scan=true,Shopping=true,Selling=true,["My Auctions"]=true,Materials=true,History=true,Deals=true,Crafting=true}
function A.RefreshMarketPane(row,pane)
    local f=A.suite;local compact=f.tab=="Crafting" or f.tab=="Selling"
    local expanded=f.tab=="Crafting" and f.craftMarketView or f.tab=="Selling" and f.sellMarketView
    local show=row and row.key and row.key.itemID>0 and supported[f.tab] and (not compact or expanded)
    if pane.marketToggle then pane.marketToggle:SetShown(compact and row~=nil);pane.marketToggle:SetEnabled(row~=nil and not M.pending and not f.craftRangeOpen);pane.marketToggle:SetText(expanded and (f.tab=="Selling" and "Back to posting" or "Materials") or "Market details")end
    if not show then if pane.insights then pane.insights:Hide()end;return end
    local v=pane.insights or build(pane);v:Show()
    pane.plot:Hide();pane.plot.low:Hide();pane.plot.high:Hide();pane.stats:Hide();pane.context:Hide()
    local days=A.ViewChoice("marketDays",30);local report,pending=A.MarketInsights(row.key,days)
    v.report=report;v.range:SetText(days.." days");draw(v.price,report,"price");draw(v.volume,report,"quantity")
    v.priceTitle:SetText(report and report.priceBasis=="starting" and "Saved starting prices" or report and report.priceBasis=="unit" and "Saved unit prices" or "Saved price history")
    if pending and not report then v.price.empty:SetText("Reading saved prices...") end
    local points=report and report.points or {};local first,lastPoint=points[1],points[#points]
    local format=first and date("%Y%m%d",first.at)==date("%Y%m%d",lastPoint.at) and "%H:%M" or "%m/%d"
    v.period:SetText(first and (date(format,first.at).." - "..date(format,lastPoint.at)) or "")
    local last=report and report.latest
    v.stock:SetText(last and ("Last scan: "..number(last.quantity).." units | "..A.PriceAge(last.at)
        .."\nChange: "..(report.change and ((report.change>0 and "+" or "")..number(report.change)) or "--")
        .." | Avg: "..number(report.average).." | "..report.samples.." scans") or pending and "Reading saved market history..." or "No comparable stock observations")
    local target=f.tab=="Selling" and f.sellPrice and f.sellPrice:GetCopper() or nil
    if not positive(target) then target=row.recipe and row.price or report and report.lastPrice end
    local units,at=A.InsightCompetition(report,target)
    v.competition:SetText(units and (number(units).." competing <= "..A.Money(target).." | "..A.PriceAge(at)) or "Competition: check this item's listings")
    v.sales:SetText(report and ("Your sales ("..days.."d): "..report.sold.." | "..number(report.perDay).."/day | "..report.expired.." expired") or "Your recorded sales: --")
    local batch=f.tab=="Crafting" and A.InsightBatch(report,row.recipe,tonumber(f.craftCount:GetText()))
    local text=batch and ("Batch "..batch.amount..": "..(batch.percent and (number(batch.percent).."% of listed stock") or batch.stock==0 and "none listed in last scan" or "stock unknown"))
        or "Saved observations; refresh prices when needed."
    v.batch:SetText(batch and batch.percent and batch.percent>=25 and A.WarningText(text) or text)
    return true
end
