local _, A = ...
local M=A.Market
-- A player GUID includes the realm ID. The realm's display name can change
-- between logins without changing the owner of the receipts.
local function accountingIdentity(scope)
    if type(scope) ~= "string" then return end
    local region, faction, guid = scope:match("^(%d+)/[^/]+/([^/]+)/(Player%-%d+%-%x+)$")
    if region and faction ~= "?" then return region.."/"..faction.."/"..guid end
end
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
    local parts={tostring(A.ledgerRevision or 0),tostring(math.floor(time()/60))}
    for _,r in ipairs(rows)do parts[#parts+1]=r.scope..":"..tostring(r.state.ledger)..":"..#(r.state.ledger or {}) end
    return table.concat(parts,"|")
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
    if complete and profit~=nil then
        b.profit,b.valued=b.profit+profit,b.valued+1
        week.profit,week.valued=week.profit+profit,week.valued+1
    else b.unknown=b.unknown+1;week.unknown=week.unknown+1 end
end
function A.AccountReport(days,selection)
    days=(days==1 or days==7 or days==30 or days==90) and days or 30;selection=selection or "all"
    local sources=A.AccountCharacters(selection);local sig=fingerprint(sources)
    local cache=A.accountCache
    if cache and cache.days==days and cache.selection==selection and cache.signature==sig then return cache end
    local job=A.accountJob
    if not job or job.days~=days or job.selection~=selection or job.signature~=sig then
        local stamp=time();local result={days=days,selection=selection,signature=sig,characters=sources,transactions={},saleHistoryRows={},saleProfitWeek=A.NewSaleProfitWeek(stamp),totals=A.NewProfitReport(days,stamp)}
        for _,r in ipairs(sources)do r.result=A.NewProfitReport(days,stamp) end
        A.accountJob={days=days,selection=selection,signature=sig,result=result,source=1,index=1}
    end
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
            if e.at>=job.result.totals.from and e.at<=job.result.totals.to then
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
        fromLedger=a.ledger,toLedger=b.ledger,remaining=quantity,at=time()}
    for _,e in ipairs(a.ledger or {})do
        if p.remaining>0 and (e.kind=="Purchase" or e.kind=="Craft output" or e.kind=="DE output" or e.kind=="Transfer in")
            and e.key and A.Key(e.key)==A.Key(key) and (e.remaining or 0)>0 and e.at>=time()-A.HISTORY_SECONDS and e.at<=time() then
            local n=math.min(e.remaining,p.remaining)
            p.lots[#p.lots+1]={entry=e,quantity=n,remaining=e.remaining,unitCost=e.unitCost}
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
    for _,lot in ipairs(p.lots)do if lot.entry.remaining~=lot.remaining or lot.entry.unitCost~=lot.unitCost then return false,"Recorded costs changed. Preview again." end end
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
    A.ledgerRevision=(A.ledgerRevision or 0)+1;A.transferPreview,A.accountCache,A.profitLossCache=nil,nil,nil
    return true,"Transfer #"..id.." reconciled. Recorded cost moved to the recipient; no sale or profit was created."
end
