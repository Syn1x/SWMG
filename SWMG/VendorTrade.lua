local _, A = ...
local P, M = A.Profession, A.Market
local function whole(n,low,high) return P.Whole(n,low,high) end
local function state()
    local s=P:State();s.vendorStock=s.vendorStock or {}
    if not s.vendorStockVersion then
        -- Earlier versions retained one visited vendor quote per item.
        -- Preserve its actual observation date; do not manufacture a visit.
        for id,q in pairs(s.vendorQuotes) do
            if q.key or tonumber(id) then
                local copy={};for k,v in pairs(q) do copy[k]=v end
                copy.key=copy.key or A.BasicKey(tonumber(id));copy.id=copy.key.itemID
                copy.vendorID=copy.vendorID or "legacy"
                s.vendorStock["legacy:"..A.Key(copy.key)]=copy
            end
        end
        s.vendorStockVersion=1
    end
    return s
end
local function vendorIdentity()
    local name=P.Call(UnitName,"npc") or "Unknown vendor"
    local guid=P.Call(UnitGUID,"npc")
    local npc=guid and guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
    local zone=P.Call(GetZoneText) or "Location not recorded"
    local area=P.Call(GetSubZoneText)
    local map=C_Map and P.Call(C_Map.GetBestMapForUnit,"player")
    local pos=map and P.Call(C_Map.GetPlayerMapPosition,map,"player")
    local x,y
    if pos and type(pos.GetXY)=="function" then x,y=pos:GetXY() end
    return {id=tostring(npc or name)..":"..tostring(map or zone),name=name,guid=guid,zone=zone,
        area=area and area~="" and area~=zone and area or nil,map=map,x=x,y=y}
end
local function merchantItem(index)
    local modern=C_MerchantFrame and P.Call(C_MerchantFrame.GetItemInfo,index)
    if type(modern)=="table" then return modern end
    if type(GetMerchantItemInfo)~="function" then return end
    local ok,name,texture,price,bundle,available,usable,extended=pcall(GetMerchantItemInfo,index)
    if ok then return {name=name,texture=texture,price=price,stackCount=bundle,numAvailable=available,
        isUsable=usable,hasExtendedCost=extended} end
end
function A.CaptureVendorOffers()
    local count=P.Call(GetMerchantNumItems)
    if not whole(count,0,10000) then return end
    local vendor=vendorIdentity()
    local current=A.vendorCapture
    if current and current.vendor.id==vendor.id and current.vendor.guid==vendor.guid then current.repeatVisit=true;return end
    A.vendorCapture={state=state(),vendor=vendor,count=count,index=1,seen={},complete=true}
    A.VendorCaptureWork(A.WorkBudget(20,2))
end
function A.CancelVendorCapture()
    if A.vendorCapture then
        A.vendorCapture=nil;A.vendorRevision=(A.vendorRevision or 0)+1;P:Changed()
    end
end
function A.VendorCaptureWork(budget)
    local job=A.vendorCapture;if not job then return end
    if job.state~=state() then A.vendorCapture=nil;return end
    local identity=vendorIdentity()
    if identity.id~=job.vendor.id or identity.guid~=job.vendor.guid then A.CancelVendorCapture();return end
    local count=0
    while job.index<=job.count and count<20 and budget() do
        local i=job.index;job.index=i+1;count=count+1;A.backgroundWorked=true
        local info=merchantItem(i)
        local link=P.Call(GetMerchantItemLink,i);local id=A.ItemID(link)
        local key,ambiguous
        if id then key,ambiguous=A.KeyForLink(link) end
        if id and key and not ambiguous then
            local token=job.vendor.id.."/"..A.Key(key);job.seen[token]=true
            if info and whole(info.price,1,1e12) and whole(info.stackCount,1,100000) and not info.hasExtendedCost
                and (info.numAvailable==-1 or whole(info.numAvailable,0,1000000)) then
                local v=job.vendor
                local q={id=id,key=key,link=link,name=info.name,price=info.price,bundle=info.stackCount,
                    available=info.numAvailable,restricted=info.isPurchasable==false,at=time(),vendor=v.name,
                    vendorID=v.id,zone=v.zone,area=v.area,map=v.map,x=v.x,y=v.y,extended=false}
                job.state.vendorStock[token]=q;job.state.vendorStock["legacy:"..A.Key(key)]=nil
                job.state.vendorQuotes[id]=q
            else
                job.state.vendorStock[token]=nil
                local previous=job.state.vendorQuotes[id]
                if previous and previous.vendorID==job.vendor.id then job.state.vendorQuotes[id]=nil end
            end
        else job.complete=false end
    end
    if job.index<=job.count then return end
    -- Only remove offers absent from a fully read vendor inventory. Missing
    -- item links must not erase old observations or refresh their timestamps.
    if job.complete and job.count>0 and not job.cleaned then
        local count=0
        while count<20 and budget() do
            count=count+1;A.backgroundWorked=true
            local token,q=next(job.state.vendorStock,job.cleanupCursor);job.cleanupCursor=token
            if not token then job.cleaned=true;break end
            if q.vendorID==job.vendor.id and not job.seen[token] then
                job.state.vendorStock[token]=nil
                if job.state.vendorQuotes[q.id]==q then job.state.vendorQuotes[q.id]=nil end
            end
        end
        if not job.cleaned then return end
    end
    A.vendorCapture=nil;A.vendorRevision=(A.vendorRevision or 0)+1;P:Changed()
    if job.repeatVisit then A.CaptureVendorOffers() end
end
function A.VendorLocation(q)
    local text=q.zone or "Location not recorded"
    if q.area then text=text.." / "..q.area end
    if type(q.x)=="number" and type(q.y)=="number" then text=text..string.format(" (near %.1f, %.1f)",q.x*100,q.y*100) end
    return text
end
local function revision()
    return table.concat({A.vendorRevision or 0,A.archiveRevision or 0,A.historyRevision or 0,A.marketEstimateRevision or 0,
        A.itemDataRevision or 0,A.qualityRevision or 0,A.db.settings.cut,A.db.settings.haircut},":")
end
function A.VendorFlipQuote(q,token)
    if not q or type(q.key)~="table" or not whole(q.key.itemID,1,100000000) or not whole(q.price,1,1e12) or not whole(q.bundle,1,100000)
        or q.extended or (q.at or 0)<time()-A.HISTORY_SECONDS then return nil,"unsupported" end
    local item=A.ReadItem(q.link,q.key.itemID)
    if not item or item.bindType==nil then return nil,"loading" end
    if (item.bindType~=0 and item.bindType~=2 and item.bindType~=3) or item.classID==12 then return nil,"bound" end
    local quote=A.MarketEstimate(q.key)
    if not quote.price or quote.price<=0 or not quote.at or quote.at<time()-A.HISTORY_SECONDS
        or not A.QualityPrice(q.key,quote.at,quote.complete) then return nil,"unpriced" end
    local settings=A.db.settings
    local net=math.floor(quote.price*q.bundle*(1-settings.cut/100)*(1-settings.haircut/100))
    if net<=q.price then return nil,"unprofitable" end
    local status=q.restricted and "Restricted" or q.available==0 and "Sold out" or q.available==-1 and "Unlimited"
        or q.available and ("Limited: "..q.available) or "Stock unknown"
    return {key=q.key,link=q.link or item.link,name=item.name,item=item,quantity=q.bundle,price=q.price/q.bundle,
        cost=q.price,ahPrice=quote.price,net=net,profit=net-q.price,roi=(net-q.price)/q.price*100,
        status=status,seen=quote.at,starting=quote.starting,vendorQuote=q,vendorOffer=token,
        workflow="vendorFlip",cut=settings.cut,haircut=settings.haircut}
end
function A.VendorFlipRows(query)
    local s,rev=state(),revision();query=(query or ""):lower()
    local cache,job=A.vendorFlipCache,A.vendorFlipJob
    if cache and cache.state==s and cache.revision==rev and cache.query==query and time()<cache.expires then return cache.rows,cache.summary,false end
    if not job or job.state~=s or job.revision~=rev or job.query~=query then
        job={state=s,revision=rev,query=query,rows={},summary={known=0,unpriced=0,loading=0},cursor=nil};A.vendorFlipJob=job
    end
    if cache and cache.state==s and cache.query==query then return cache.rows,cache.summary,true end
    return job.rows,job.summary,true
end
function A.VendorFlipWork(budget,preload)
    local job=A.vendorFlipJob
    if not job or not preload and (not A.FrameVisible(A.suite) or A.suite.tab~="VendorFlips") then return end
    if job.state~=state() or job.revision~=revision() then A.vendorFlipJob=nil;return end
    if A.vendorCapture then return end
    local _,pending=A.SavedMarketRows()
    if pending or A.HistoryPending() then return end
    local count=0
    while count<20 and budget() do
        A.backgroundWorked=true;count=count+1
        local token,q=next(job.state.vendorStock,job.cursor);job.cursor=token
        if not token then
            table.sort(job.rows,function(a,b)if a.profit==b.profit then return a.vendorOffer<b.vendorOffer end;return a.profit>b.profit end)
            A.vendorFlipCache={state=job.state,revision=job.revision,query=job.query,rows=job.rows,summary=job.summary,expires=time()+60}
            A.vendorFlipJob=nil;return
        end
        job.summary.known=job.summary.known+1
        local row,why=A.VendorFlipQuote(q,token)
        if row then
            if job.query=="" or job.query==tostring(q.key.itemID) or row.name:lower():find(job.query,1,true)
                or (q.vendor or ""):lower():find(job.query,1,true) then job.rows[#job.rows+1]=row end
        elseif why=="unpriced" or why=="loading" then job.summary[why]=job.summary[why]+1 end
    end
end
function A.CheckVendorAH(row)
    if not row or row.workflow~="vendorFlip" or not A.ahOpen or A.Scanner:Busy() or M:Busy() or M.pending then return false end
    M:Search(row.key,function(result,reason)
        if not result then M:Status(reason or "Price check failed.");return end
        A.vendorFlipCache=nil;M:Status("Selected item's AH price updated. Vendor costs remain from your last visit.")
        if A.suite then A.suite.selected=nil;A.RefreshSuite() end
    end)
    return true
end

-- AH -> vendor bargains use the shared saved market, not visited-vendor costs.
function A.DealMode()
    return A.ViewChoice("dealMode")=="Saved searches" and "Saved searches" or "Vendor bargains"
end
local function bargainRevision()
    return table.concat({A.archiveRevision or 0,A.historyRevision or 0,A.marketEstimateRevision or 0,A.qualityRevision or 0,A.workflowRevision or 0},":")
end
local function bargainItem(row)
    local key=row and row.key
    if not key or (key.battlePetSpeciesID or 0)>0 then return nil,"unsupported" end
    local link=row.link or C_AuctionHouse.GetItemKeySampleLink and C_AuctionHouse.GetItemKeySampleLink(key)
    local item=A.ReadItem(link,key.itemID,true)
    if not item or (key.itemLevel or 0)>0 and item.level~=key.itemLevel then return nil,"loading" end
    return item
end
local function requestBargainItem(id)
    local now=GetTime()
    if A.itemLoadRequests and now-(A.itemLoadRequests[id] or -100)<5 then return end
    if now>=(A.vendorBargainRequestAt or 0) then A.vendorBargainRequestAt=now+.1;A.vendorBargainRequests=0 end
    if (A.vendorBargainRequests or 0)>=4 then return end
    A.vendorBargainRequests=(A.vendorBargainRequests or 0)+1;A.RequestItemData(id)
end
function A.VendorBargainRows()
    local source,pending=A.SavedMarketRows()
    if not pending and #source==0 then A.vendorBargainJob=nil;return {},{scanned=0,loading=0,unpriced=0},false end
    local s,rev=A.FeatureState(),bargainRevision()
    local cache,job=A.vendorBargainCache,A.vendorBargainJob
    local function matches(v)return v and v.state==s and v.scope==M.scope and v.revision==rev and v.source==source end
    if not pending and matches(cache) and time()<cache.expires
        and (cache.summary.loading==0 or cache.metadata==(A.itemDataRevision or 0)) then return cache.rows,cache.summary,false end
    if pending or A.HistoryPending() then return {},{scanned=0,loading=0,unpriced=0},true end
    if not matches(job) then
        local retry=matches(cache) and time()<cache.expires and cache.summary.loading>0
        job={state=s,scope=M.scope,source=source,revision=rev,index=1,rows={},missing={},
            metadata=A.itemDataRevision or 0,expires=time()+A.HISTORY_SECONDS,summary={scanned=0,loading=0,unpriced=0}}
        if retry then
            job.retrySource,job.prefix,job.prefixIndex=cache.missing,cache.rows,1
            job.summary.scanned,job.summary.unpriced,job.expires=cache.summary.scanned,cache.summary.unpriced,cache.expires
        end
        A.vendorBargainJob=job
    end
    -- Keep a completed list visible while newly arrived item data is resolved.
    if matches(cache) then return cache.rows,cache.summary,true end
    return {},job.summary,true
end
function A.VendorBargainWork(budget,preload)
    local job=A.vendorBargainJob
    if not job or not preload and (not A.FrameVisible(A.suite) or A.suite.tab~="Deals" or A.DealMode()~="Vendor bargains") then return end
    if job.state~=A.FeatureState() or job.scope~=M.scope or job.revision~=bargainRevision() then A.vendorBargainJob=nil;return end
    local slice=A.WorkBudget(48,1)
    local function allowed()return slice() and budget()end
    -- Metadata arrival retries only unresolved items. Copy the visible results
    -- incrementally so the completed list never mutates underneath selection.
    while job.prefix and job.prefixIndex<=#job.prefix and allowed() do
        A.backgroundWorked=true;job.rows[#job.rows+1]=job.prefix[job.prefixIndex];job.prefixIndex=job.prefixIndex+1
    end
    if job.prefix and job.prefixIndex<=#job.prefix then return end
    job.prefix=nil
    local source=job.retrySource or job.source
    while job.index<=#source and allowed() do
        A.backgroundWorked=true
        local row=source[job.index];job.index=job.index+1
        if not job.retrySource then job.summary.scanned=job.summary.scanned+1 end
        local item,why=bargainItem(row)
        if why=="loading" then
            job.summary.loading=job.summary.loading+1;job.missing[#job.missing+1]=row;requestBargainItem(row.key.itemID)
        elseif item and item.vendor>0 and not A.IsProtected(row.key) then
            local quote=A.MarketEstimate(row.key)
            local price,at=quote.price,quote.at
            if not price or price<=0 or not at or at<time()-A.HISTORY_SECONDS or quote.ambiguous or quote.pending
                or not A.QualityPrice(row.key,at,quote.complete) then job.summary.unpriced=job.summary.unpriced+1
            elseif item.vendor>price then
                local ageLimit=A.QualitySettings().maxAgeHours
                job.expires=math.min(job.expires,at+(ageLimit>0 and ageLimit*3600 or A.HISTORY_SECONDS)+1)
                job.rows[#job.rows+1]={key=row.key,name=item.name,link=item.link,item=item,quantity=1,
                    supply=quote.quantity or row.quantity or 0,price=price,vendor=item.vendor,profit=item.vendor-price,
                    maximum=item.vendor-1,seen=at,starting=quote.starting or quote.mayBeBid,savedEstimate=true,workflow="vendorBargain"}
            end
        end
    end
    if job.index<=#source then return end
    A.backgroundWorked=true
    if not A.PreloadSort(job,allowed,function(a,b)if a.profit==b.profit then return A.Key(a.key)<A.Key(b.key) end;return a.profit>b.profit end) then return end
    job.retrySource=nil;A.vendorBargainCache=job;A.vendorBargainJob=nil
end
function A.ValidateVendorPurchase(p)
    if not p.vendorBargain and not (p.row and p.row.vendorBargain) then return true end
    local row=p.row or p
    local item=bargainItem(row)
    local quantity=p.quantity or row.quantity
    if not item or not quantity or quantity<=0 or not p.total or p.total>=item.vendor*quantity or A.IsProtected(row.key) then
        return false,"This buyout no longer has a verified vendor profit. Check listings again."
    end
    row.vendor=item.vendor
    return true
end
function A.VendorPurchaseText(p)
    local row=p.row or p
    if not row.vendorBargain or not row.vendor then return "" end
    local quantity=p.quantity or row.quantity
    return "\nVendor total: "..A.MoneyText(row.vendor*quantity)
        .." | Profit: "..A.MoneyText(row.vendor*quantity-p.total,"profit")
        .."\nCollect from mail, then sell to a vendor."
end
function A.OpenVendorBargain(row)
    if not row or row.workflow~="vendorBargain" or not M:Ready() then return end
    M:Search(row.key,function(result,reason)
        if not result then M:Status(reason or "Live buyouts unavailable.");return end
        local item=bargainItem(row)
        if not item or item.vendor<=0 then M:Status("Vendor value is unavailable. No purchase prepared.");return end
        local rows={}
        for _,live in ipairs(result.rows) do
            local total=live.commodity and live.price or live.total
            local quantity=live.commodity and 1 or live.quantity
            if not live.own and (live.available or 0)>0 and total and quantity and total<item.vendor*quantity then
                live.vendorBargain,live.vendor=true,item.vendor;rows[#rows+1]=live
            end
        end
        M.result,M.rows,M.view,M.selected=result,rows,"offers",nil
        A.OpenSuite("Shopping")
        A.suite.buyQty:SetText("1")
        -- Item stacks can have fractional unit prices: validate their whole
        -- buyout against vendor value rather than rounding away a real margin.
        A.suite.maximum:SetText(string.format("%.4f",result.commodity and (item.vendor-1)/10000 or 0))
        M:Status(#rows>0 and ("Vendor bargains: "..#rows.." live buyout rows. Review a purchase, collect it from mail, then sell to a vendor.")
            or "No live buyouts below vendor value remain for this item.")
        A.RefreshSuite()
    end)
end
