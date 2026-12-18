local _, A = ...
local M=A.Market
-- A player GUID includes the realm ID. The realm's display name can change
-- between logins without changing the owner of the receipts.
local accountingIdentity = A.CharacterIdentity
function A.AccountCharacters(selection)
    local rows,interface={},select(4,GetBuildInfo())
    local identity = accountingIdentity(selection)
    for scope,s in pairs(A.db.features or {})do
        local matches = selection==scope or selection=="all" or selection=="market" and A.SameMarketScope(scope)
        if (s.interface==interface or scope==M.scope) and (matches or identity and identity==accountingIdentity(scope)) then
            rows[#rows+1]={scope=scope,identity=accountingIdentity(scope) or scope,state=s,name=A.CharacterLabel(scope),market=A.MarketGroup(scope) or scope}
        end
    end
    table.sort(rows,function(a,b)if a.name~=b.name then return a.name<b.name end;return a.scope<b.scope end)
    return rows
end
local function fingerprint(rows)
    local parts={tostring(A.ledgerRevision or 0)}
    for _,r in ipairs(rows)do parts[#parts+1]=r.scope..":"..tostring(r.state.ledger)..":"..#(r.state.ledger or {}) end
    return table.concat(parts,"|")
end
-- Keep the latest 50 purchases and sales together. Only inspect appended ledger
-- entries on later visits unless pruning or replacement invalidates the cache.
local TRADE_LIMIT = 50
local receiptsByView = {History=setmetatable({}, {__mode="k"}), Sniper=setmetatable({}, {__mode="k"})}
local function newerTrade(a,b)
    if a.at~=b.at then return a.at>b.at end
    return (a.id or 0)>(b.id or 0)
end
local function purchaseCost(e)
    return e.cash and -e.cash or e.unitCost and e.quantity and e.unitCost*e.quantity
end
local function addSniperPurchase(byItem,e)
    if not e.key or not e.quantity or e.quantity<=0 then return end
    local k=A.Key(e.key)
    local sums=byItem[k] or {quantity=0,paid=0}
    byItem[k]=sums
    sums.quantity=sums.quantity+e.quantity
    local cost=purchaseCost(e)
    if cost then sums.paid=sums.paid+cost else sums.missing=true end
end
local function recentReceipts(ledger,view,sessionID)
    local receiptsByLedger=receiptsByView[view]
    local n=#ledger
    local saved=receiptsByLedger[ledger]
    if not saved or saved.sessionID~=sessionID or n<saved.count or ledger[saved.count]~=saved.last then
        saved={count=0,rows={},byItem=view=="Sniper" and {} or nil,sessionID=sessionID};receiptsByLedger[ledger]=saved
    end
    local rows=saved.rows
    for i=n,saved.count+1,-1 do
        local e=ledger[i]
        local include=e.kind=="Purchase" or e.kind=="Sale"
        if view=="Sniper" then
            include=e.kind=="Purchase" and e.origin=="Sniper" and e.sniperSession==sessionID
            if include then addSniperPurchase(saved.byItem,e) end
        end
        if include and e.at and (#rows<TRADE_LIMIT or newerTrade(e,rows[TRADE_LIMIT])) then
            local j=math.min(TRADE_LIMIT,#rows+1)
            while j>1 and newerTrade(e,rows[j-1]) do rows[j]=rows[j-1];j=j-1 end
            rows[j]=e
        end
    end
    saved.count,saved.last=n,ledger[n]
    return rows,saved.byItem
end

local function appendRecentTrades(rows,entries,scope,cutoff)
    for _,e in ipairs(entries) do
        if e.at<cutoff then break end
        local quantity,total,unit=e.quantity
        if e.kind=="Purchase" then
            total=purchaseCost(e)
            unit=quantity and quantity>0 and total and total/quantity or e.unitCost
        else
            total=e.proceeds
            if total and quantity and quantity>0 then unit=(total+(e.fee or 0))/quantity end
        end
        rows[#rows+1]={entry=e,accountScope=scope,key=e.key or A.BasicKey(0),name=e.name,link=e.link,
            quantity=quantity,price=unit,total=total,seen=e.at}
    end
end

local recentTrades={}
function A.ResetSniperSession()
    local state=A.FeatureState()
    state.sniperSession=math.max(time(),(state.sniperSession or 0)+1)
    -- Every existing receipt predates the button press. Start the incremental
    -- index at the tail, including when a new receipt arrives in the same second.
    for _,source in ipairs(A.AccountCharacters(M.scope)) do
        local ledger=source.state.ledger
        if ledger then
            receiptsByView.Sniper[ledger]={count=#ledger,last=ledger[#ledger],rows={},byItem={},sessionID=state.sniperSession}
        end
    end
end
function A.RecentTradeRows(view)
    view=view=="Sniper" and "Sniper" or "History"
    local sessionID
    if view=="Sniper" then sessionID=A.FeatureState().sniperSession end
    local sources=A.AccountCharacters(M.scope)
    local signature=fingerprint(sources)
    local cached=recentTrades[view]
    if cached and cached.scope==M.scope and cached.signature==signature and cached.sessionID==sessionID and time()<cached.expires then return cached.rows,cached.sniperTotals end
    local rows,cutoff={},time()-A.HISTORY_SECONDS
    local sniperTotals=view=="Sniper" and {} or nil
    local seenLedgers={}
    for _,source in ipairs(sources) do
        local ledger=source.state.ledger
        if ledger and not seenLedgers[ledger] then
            seenLedgers[ledger]=true
            local entries,byItem=recentReceipts(ledger,view,sessionID)
            appendRecentTrades(rows,entries,source.scope,cutoff)
            if byItem then sniperTotals[#sniperTotals+1]=byItem end
        end
    end
    table.sort(rows,function(a,b)
        if a.seen==b.seen and a.accountScope~=b.accountScope then return a.accountScope<b.accountScope end
        return newerTrade(a.entry,b.entry)
    end)
    for i=#rows,TRADE_LIMIT+1,-1 do rows[i]=nil end
    recentTrades[view]={scope=M.scope,signature=signature,sessionID=sessionID,rows=rows,sniperTotals=sniperTotals,
        expires=rows[#rows] and rows[#rows].seen+A.HISTORY_SECONDS+1 or math.huge}
    return rows,sniperTotals
end

-- Seven local calendar dates, including today. Noon anchors avoid DST
-- transitions duplicating/skipping dates; no separate saved data or ledger pass.
function A.NewSaleProfitWeek(stamp)
    local d=date("*t",stamp)
    local noon=stamp+(12-d.hour)*3600-d.min*60-d.sec
    local week={to=stamp,buckets={},byDate={},profit=0,sales=0,valued=0,unknown=0}
    for i=1,7 do
        local at=noon-(7-i)*86400;local key=date("%Y-%m-%d",at)
        local b={at=at,key=key,profit=0,sales=0,units=0,proceeds=0,valued=0,unknown=0}
        week.buckets[i]=b;week.byDate[key]=b
    end
    return week
end
function A.AccumulateSaleProfitWeek(week,e)
    if e.kind~="Sale" or e.at>week.to or e.at<week.to-8*86400 then return end
    local b=week.byDate[date("%Y-%m-%d",e.at)];if not b then return end
    b.sales,b.units,b.proceeds=b.sales+1,b.units+(e.quantity or 0),b.proceeds+(e.proceeds or 0)
    week.sales=week.sales+1
    local profit,complete=A.RealizedResult(e)
    if profit~=nil then
        b.profit,b.valued=b.profit+profit,b.valued+1
        week.profit,week.valued=week.profit+profit,week.valued+1
    end
    if not complete then b.unknown=b.unknown+1;week.unknown=week.unknown+1 end
end
local function chartPeriod(days, stamp)
    if days == 1 then return math.floor(stamp / 3600) end
    return date("%Y-%m-%d", stamp)
end
function A.AccountReport(days,selection,keepVisible)
    days=(days==1 or days==7 or days==30 or days==90) and days or 30;selection=selection or "all"
    local sources=A.AccountCharacters(selection);local sig=fingerprint(sources)
    local cache, stamp = A.accountCache, time()
    local previous = cache and cache.days == days and cache.selection == selection
        and cache.db == A.db and cache.scope == M.scope and cache
    local period = chartPeriod(days, stamp)
    if previous and previous.signature == sig and not previous.refreshRequested and previous.period == period
        and stamp >= previous.totals.to and stamp < previous.expires then return previous end
    local job=A.accountJob
    if not job or job.days~=days or job.selection~=selection or job.signature~=sig or job.result.db~=A.db or job.result.scope~=M.scope then
        local result={days=days,selection=selection,signature=sig,characters=sources,transactions={},saleHistoryRows={},saleProfitWeek=A.NewSaleProfitWeek(stamp),totals=A.NewProfitReport(days,stamp,true),
            db=A.db,scope=M.scope,period=period,expires=math.huge}
        for _,r in ipairs(sources)do r.result=A.NewProfitReport(days,stamp) end
        A.accountJob={days=days,selection=selection,signature=sig,result=result,source=1,index=1}
    end
    if keepVisible then return previous end
end
local reportSorts = {
    {"goldActivity", function(a,b)
        if a.at~=b.at then return a.at>b.at end
        return a.scope<b.scope
    end},
    {"ledgerRows", function(a, b) return a.seen > b.seen end},
    {"salesRows", function(a, b)
        if a.profit ~= b.profit then return a.profit > b.profit end
        return a.groupKey < b.groupKey
    end},
    {"saleHistoryRows", function(a, b)
        if a.seen ~= b.seen then return a.seen > b.seen end
        if a.accountScope ~= b.accountScope then return a.accountScope < b.accountScope end
        return (a.entry.id or 0) > (b.entry.id or 0)
    end},
}
function A.AccountWork(budget)
    local job=A.accountJob;if not job then return end
    if job.signature~=fingerprint(A.AccountCharacters(job.selection))then
        A.accountJob=nil;A.AccountReport(job.days,job.selection);return
    end
    while not job.sortIndex and budget() do
        A.backgroundWorked=true
        local source=job.result.characters[job.source]
        if not source then
            A.FinishProfitReport(job.result.totals)
            job.sortIndex = 1
            break
        end
        local e=(source.state.ledger or {})[job.index]
        if e then
            job.index=job.index+1
            A.AccumulateProfit(source.result,e);A.AccumulateProfit(job.result.totals,e)
            A.AccumulateSaleProfitWeek(job.result.saleProfitWeek,e)
            A.AddAccountingEntry(job.result,source.scope,e)
            if e.at > job.result.totals.to then job.result.expires = math.min(job.result.expires, e.at) end
            if e.at>=job.result.totals.from and e.at<=job.result.totals.to then
                job.result.expires = math.min(job.result.expires, e.at + job.days * 86400 + 1)
                local saved={};for k,value in pairs(e)do saved[k]=value end
                if e.key then saved.key=M.CopyKey(e.key)end
                job.result.transactions[#job.result.transactions+1]={scope=source.scope,name=source.name,market=source.market,entry=saved}
            end
        else A.FinishProfitReport(source.result);job.source,job.index=job.source+1,1 end
    end
    while job.sortIndex do
        local spec = reportSorts[job.sortIndex]
        if not spec then
            job.result.salesGroups = nil
            job.result.activityByDay,job.result.itemTradeTotals=nil,nil
            A.accountCache, A.accountJob = job.result, nil
            return
        end
        local field, before = spec[1], spec[2]
        local rows = job.result[field]
        if rows and #rows > 1 then
            job.rows = job.rows or rows
            A.backgroundWorked = true
            if not A.PreloadSort(job, budget, before) then return end
            job.result[field], job.rows = job.rows, nil
        end
        job.sortIndex = job.sortIndex + 1
    end
end
local function csv(value,numeric)
    if value==nil then return '""' end
    if numeric then return tostring(value) end
    value=tostring(value):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("[\r\n]"," ")
    -- Quote escaping alone does not stop a spreadsheet interpreting a formula.
    if value:match("^%s*[=+@%-]") or value:match("^[\t\r]")then value="'"..value end
    return '"'..value:gsub('"','""')..'"'
end
function A.AccountCSV(result,page)
    if not result then return nil,"Prepare the report first." end
    local total=math.max(1,math.ceil(#result.transactions/500));page=math.max(1,math.min(math.floor(tonumber(page) or 1),total))
    local lines={"character,market,character_scope,entry_id,observed_at,kind,item_key,item,quantity,cash_copper,known_profit_copper,complete_cost,transfer_id,source"}
    for i=(page-1)*500+1,math.min(page*500,#result.transactions)do
        local r=result.transactions[i];local e=r.entry;local profit,known=A.RealizedResult(e)
        lines[#lines+1]=table.concat({csv(r.name),csv(r.market),csv(r.scope),csv(e.id,true),csv(date("%Y-%m-%d %H:%M:%S",e.at)),csv(e.kind),
            csv(e.key and A.Key(e.key)),csv(e.name),csv(e.quantity,true),csv(e.cash,true),csv(profit,true),csv(known),csv(e.transferID,true),csv(e.source)},",")
    end
    return table.concat(lines,"\r\n"),page,total
end
local function whole(n,lo,hi)return type(n)=="number" and n==n and n>=lo and n<=hi and n==math.floor(n)end
local function busy()return M.pending or M:Busy() or A.Scanner:Busy() or A.Mailbox.job or A.Profession.craftRun end
function A.PreviewTransfer(from,to,key,quantity,money)
    A.transferPreview=nil
    local states=A.db.features or {};local a,b=states[from],states[to];local interface=select(4,GetBuildInfo())
    if from==to or not a or not b or a.interface~=interface or b.interface~=interface or not A.MarketGroup(from) or A.MarketGroup(from)~=A.MarketGroup(to) then
        return false,"Choose two visited characters in the same region, realm, faction and client ruleset."
    end
    if not whole(quantity,0,100000) or not whole(money,0,1e12) or quantity==0 and money==0 or quantity>0 and (not key or not whole(key.itemID,1,1e8))then
        return false,"Enter a whole item quantity and/or a money amount for an already completed transfer."
    end
    local p={from=from,to=to,key=key and M.CopyKey(key),quantity=quantity,money=money,lots={},known=0,cost=0,
        fromLedger=a.ledger,toLedger=b.ledger,fromCount=#(a.ledger or {}),fromNext=a.nextLedgerID,remaining=quantity,at=time()}
    for index,e in ipairs(a.ledger or {})do
        if p.remaining>0 and (e.kind=="Purchase" or e.kind=="Craft output" or e.kind=="DE output" or e.kind=="Transfer in")
            and e.key and A.Key(e.key)==A.Key(key) and (e.remaining or 0)>0 and e.at>=time()-A.HISTORY_SECONDS and e.at<=time() then
            local n=math.min(e.remaining,p.remaining)
            p.lots[#p.lots+1]={entry=e,index=index,quantity=n,remaining=e.remaining,unitCost=e.unitCost}
            if e.unitCost then p.cost=p.cost+n*e.unitCost;p.known=p.known+n end
            p.remaining=p.remaining-n
        end
    end
    A.transferPreview=p
    return true,"Record completed transfer: "..A.CharacterLabel(from).." -> "..A.CharacterLabel(to).."\n"..quantity.." items | Money "..A.MoneyText(money)
        .." | Recorded item cost "..A.MoneyText(p.known==quantity and p.cost or nil,"cost","partly / fully unknown").."\nNo mail or items are sent. Both ledger sides are recorded without creating profit."
end
local function append(scope,e)
    local s=A.db.features[scope];s.ledger=s.ledger or {};s.nextLedgerID=s.nextLedgerID or 1
    e.id,e.at=s.nextLedgerID,time();s.nextLedgerID=e.id+1;s.ledger[#s.ledger+1]=e
end
function A.ConfirmTransfer()
    local p=A.transferPreview
    if not p or busy()then return false,"Finish the current task and preview the completed transfer first." end
    local a,b=A.db.features[p.from],A.db.features[p.to]
    if not a or not b or a.ledger~=p.fromLedger or b.ledger~=p.toLedger or time()-p.at>120 then return false,"The preview expired or ledger changed. Preview again." end
    if p.quantity>0 and (#(a.ledger or {})~=p.fromCount or a.nextLedgerID~=p.fromNext) then
        return false,"The sender's item records changed. Preview the transfer again."
    end
    for _,lot in ipairs(p.lots)do
        if a.ledger[lot.index]~=lot.entry or lot.entry.remaining~=lot.remaining or lot.entry.unitCost~=lot.unitCost then
            return false,"Recorded costs changed. Preview again."
        end
    end
    local id=A.db.nextTransferID or 1;A.db.nextTransferID=id+1
    local name=p.key and (A.ResolveName(p.key) or "Unknown item") or "Money"
    local text="Manually reconciled completed transfer #"..id
    append(p.from,{kind="Transfer out",key=p.key,name=name,quantity=p.quantity,cash=-p.money,cost=p.known==p.quantity and p.cost or nil,transferID=id,source=text})
    for _,lot in ipairs(p.lots)do
        lot.entry.remaining=lot.entry.remaining-lot.quantity
        append(p.to,{kind="Transfer in",key=p.key,name=name,quantity=lot.quantity,remaining=lot.quantity,unitCost=lot.unitCost,cash=0,transferID=id,source=text})
    end
    if p.remaining>0 then append(p.to,{kind="Transfer in",key=p.key,name=name,quantity=p.remaining,remaining=p.remaining,cash=0,transferID=id,source=text.."; unrecorded source cost"})end
    if p.money>0 then append(p.to,{kind="Transfer in",name="Money",quantity=0,cash=p.money,transferID=id,source=text})end
    A.ledgerRevision=(A.ledgerRevision or 0)+1;A.transferPreview,A.profitLossCache=nil,nil
    return true,"Transfer #"..id.." reconciled. Recorded cost moved to the recipient; no sale or profit was created."
end
