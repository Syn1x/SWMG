-- Current-character auction stock. One owned-auction query, never one per recipe.
local _,A=...
local M,P=A.Market,A.Profession
local MAX_AGE=48*60*60
local function snapshot(field)
    local stock=A.db.inventory and A.db.inventory[M.scope]
    return stock and stock[field or A.AuctionStockKey()]
end
local function cancelled()
    local cache=M.cancelledStock
    if not cache or cache.db~=A.db or cache.scope~=M.scope then
        cache={db=A.db,scope=M.scope,ids={}};M.cancelledStock=cache
    end
    return cache.ids
end
local function sameCounts(a,b)
    for k,n in pairs(a or {})do if b[k]~=n then return false end end
    for k,n in pairs(b)do if (a or {})[k]~=n then return false end end
    return true
end
local function save(listings,at,partial)
    local counts,now={},time()
    for _,r in pairs(listings)do
        if r.expires>now then counts[r.key]=(counts[r.key] or 0)+r.quantity end
    end
    local old=snapshot()
    if not old or not sameCounts(old.counts,counts) then
        P:SaveStock(A.AuctionStockKey(),counts)
    end
    local stock=A.db.inventory[M.scope]
    stock[A.AuctionStockKey()]={counts=counts,listings=listings,at=at,partial=partial,soldOrder=old and old.soldOrder,
        pendingMail=old and old.pendingMail}
    A.uiRevision=(A.uiRevision or 0)+1
end
-- Posting records preserve the exact unit ask, even if Forever returns a
-- whole-stack buyout in one owned result and a unit buyout in another.
local function postedAuction(id)
    local posts = A.FeatureState().posts
    local cache = M.postedPriceIndex
    if not cache or cache.source ~= posts or cache.count > #posts or posts[cache.count] ~= cache.last then
        cache = {source=posts, count=0, byID={}}
        M.postedPriceIndex = cache
    end
    for i = cache.count + 1, #posts do
        local post = posts[i]
        if post.auctionID and post.price and post.price > 0 and post.key then cache.byID[post.auctionID] = post end
    end
    cache.count, cache.last = #posts, posts[#posts]
    return cache.byID[id]
end
function A.PostedAuctionUnitPrice(id, key)
    local post=postedAuction(id)
    if post and A.Key(post.key) == key then return post.price end
end
-- An owned-results event can still contain rows from the other house.
-- Trust confirmed posts for matching IDs. Legacy and external posts have
-- no house tag and follow the auctioneer returning the result.
function A.AuctionBelongsHere(row)
    local post=postedAuction(row.auctionID)
    return not post or post.neutral==nil or not row.itemKey or A.Key(post.key)~=A.Key(row.itemKey)
        or post.neutral==(M.neutralScope~=nil)
end

-- One auction ID can have multiple sold portions alongside its active remainder.
function A.SoldPortionKey(row, occurrences)
    local signature=table.concat({row.auctionID,A.Key(row.itemKey),row.quantity or 0,row.buyoutAmount or 0},"/")
    local index=(occurrences[signature] or 0)+1
    occurrences[signature]=index
    return signature.."/"..index,index
end

-- Sold rows normally report the amount for the sold portion. Some Forever
-- commodity rows expose a unit buyout instead. Only expand a matching post.
local function soldAmount(row)
    local amount=row.buyoutAmount
    if (row.bidAmount or 0)>0 and (row.bidder or not amount or amount<=0) then return row.bidAmount end
    if not amount or amount<=0 then return end
    if (row.quantity or 0)>1 and A.PostedAuctionUnitPrice(row.auctionID,A.Key(row.itemKey))==amount then
        return amount*row.quantity
    end
    return amount
end

function P:CaptureAuctions()
    local api=C_AuctionHouse or {}
    if not A.ahOpen or not api.GetNumOwnedAuctions or not api.GetOwnedAuctionInfo
        or api.HasFullOwnedAuctionResults and not api.HasFullOwnedAuctionResults() then return end
    local listings,now,ignored={},time(),cancelled()
    local previous=snapshot()
    local previousOrder=previous and previous.soldOrder
    local sales,occurrences,allTimed={},{},true
    local pendingMail={at=now,buckets={}}
    for i=1,api.GetNumOwnedAuctions()do
        local r=api.GetOwnedAuctionInfo(i)
        -- An incomplete row is not proof that old auctions disappeared.
        if not r or not r.itemKey or not r.auctionID then return end
        local here=A.AuctionBelongsHere(r)
        if here and r.status==1 then
            local key=A.SoldPortionKey(r,occurrences)
            if not r.timeLeftSeconds or r.timeLeftSeconds>0 then
                -- Equal delivery times share a bucket. Retain only this owned
                -- snapshot, independent of auction IDs and the sales ledger.
                local due=r.timeLeftSeconds and now+r.timeLeftSeconds or 0
                local bucket=pendingMail.buckets[due] or {gross=0,sales={}}
                local amount=soldAmount(r)
                A.ObserveSoldPortion(postedAuction(r.auctionID),key,r,amount,now)
                if amount then bucket.gross=bucket.gross+amount else bucket.unknown=true end
                bucket.sales[#bucket.sales+1]={key=M.CopyKey(r.itemKey),quantity=r.quantity,gross=amount}
                pendingMail.buckets[due]=bucket
            end
            allTimed=allTimed and r.timeLeftSeconds~=nil
            sales[#sales+1]={key=key,previous=previousOrder and previousOrder[key] or math.huge,
                remaining=r.timeLeftSeconds or -1,index=i}
        elseif here and not ignored[r.auctionID] and (not r.status or r.status==0) and (r.quantity or 0)>0
            and (r.timeLeftSeconds==nil or r.timeLeftSeconds>0) then
            local key = A.Key(r.itemKey)
            local unit
            local buyout = r.buyoutAmount
            if buyout and buyout > 0 then
                local old = previous and previous.listings and previous.listings[r.auctionID]
                unit = old and old.key == key and old.unitPrice or A.PostedAuctionUnitPrice(r.auctionID,key)
                if not unit then
                    unit = r.quantity == 1 and buyout or M:OwnedUnitPrice({key=r.itemKey,total=buyout,quantity=r.quantity})
                end
            elseif r.bidAmount and r.bidAmount > 0 then
                unit = r.bidAmount / r.quantity
            end
            listings[r.auctionID]={key=key,quantity=r.quantity,unitPrice=unit,
                expires=now+math.min(MAX_AGE,r.timeLeftSeconds or MAX_AGE)}
        end
    end
    -- Rank oldest to newest. When any payout timer is missing, keep prior
    -- observations in order and use the available timers within the new batch.
    table.sort(sales,function(a,b)
        if (allTimed or a.previous==b.previous) and a.remaining~=b.remaining then return a.remaining<b.remaining end
        if a.previous~=b.previous then return a.previous<b.previous end
        return a.index>b.index
    end)
    local soldOrder={}
    for rank,sale in ipairs(sales) do soldOrder[sale.key]=rank end
    save(listings,now)
    M.liveAuctionInventory=A.db.inventory[M.scope]
    local current=snapshot()
    current.soldOrder=#sales>0 and soldOrder or nil
    current.pendingMail=pendingMail
    if M.ownedDirty then M.ownedDirty.sellingChecked=true end
end
function A.ForgetAuctionStock(id)
    cancelled()[id]=true
    local s=snapshot()
    if s and s.listings and s.listings[id] then
        s.listings[id]=nil;save(s.listings,s.at,s.partial)
    end
end
function A.RecordPostedAuction(p,id)
    local s=snapshot()
    if type(id)~="number" or id<=0 or not p.row or not p.row.key then
        -- Without a server ID the receipt cannot be merged safely with owned results.
        if s then s.partial=true; M.craftAuctionStock,M.neutralAuctionStock=nil,nil; A.uiRevision=(A.uiRevision or 0)+1 end
        return
    end
    local now=time()
    local valid=s and s.at<=now and now-s.at<MAX_AGE and s.listings
    local listings=valid and s.listings or {}
    -- Upsert: a native owned-auction update can precede the posting receipt.
    listings[id]={key=A.Key(p.row.key),quantity=p.quantity,unitPrice=p.price,
        expires=now+(({2,8,24})[p.duration] or 24)*3600}
    save(listings,valid and s.at or now,not valid or s.partial)
end
local function auctionSummary(field)
    field=field or A.AuctionStockKey()
    local s,now=snapshot(field),time()
    if not s or type(s.at)~="number" or s.at>now or now-s.at>=MAX_AGE then return end
    local slot=field=="neutralAuctions" and "neutralAuctionStock" or "craftAuctionStock"
    local cache=M[slot]
    if not cache or cache.source~=s or now>=cache.expires then
        cache={source=s,counts={},exact={},gross=0,priced=0,unknown=0,expires=s.at+MAX_AGE};M[slot]=cache
        if s.listings then
            for auctionID,r in pairs(s.listings)do
                if r.expires>now then
                    cache.exact[r.key]=(cache.exact[r.key] or 0)+r.quantity
                    local id=tonumber(r.key:match("^(%d+):"))
                    if id then cache.counts[id]=(cache.counts[id] or 0)+r.quantity end
                    cache.expires=math.min(cache.expires,r.expires)
                    local unit = r.unitPrice or A.PostedAuctionUnitPrice(auctionID,r.key)
                    if unit then
                        cache.gross=cache.gross+unit*r.quantity
                        cache.priced=cache.priced+1
                    else cache.unknown=cache.unknown+1 end
                end
            end
        else
            -- Older saves have exact-key counts but no per-auction expiry.
            cache.exact=s.counts or {}
            for k,n in pairs(s.counts or {})do
                local id=tonumber(k:match("^(%d+):"))
                if id then cache.counts[id]=(cache.counts[id] or 0)+n end
            end
        end
    end
    return cache
end
-- Use exact auction keys so different suffixes or gear levels don't inherit
-- each other's listings. The other house is always a saved observation.
local factionCoin="|TInterface\\MoneyFrame\\UI-GoldIcon:14:14:0:0|t |cff"..A.CoinColors.g
local neutralCoin="|TInterface\\MoneyFrame\\UI-SilverIcon:14:14:0:0|t |cff"..A.CoinColors.s
local function stockTag(field,token,coin)
    local summary=auctionSummary(field)
    local n=summary and summary.exact[token]
    if not n or n<=0 then return "" end
    local live=field==A.AuctionStockKey() and A.ahOpen and M.liveAuctionInventory==A.db.inventory[M.scope]
    return coin..(live and "" or "~")..n.."|r  "
end
function A.SellingHouseLabel(row,name)
    local token=A.Key(row.key)
    return stockTag("auctions",token,factionCoin)..stockTag("neutralAuctions",token,neutralCoin)..name
end
function A.CraftAuctionCount(row)
    local key=row and row.recipe and row.recipe.key or row and row.key
    if not key or not key.itemID then return 0 end
    local cache=auctionSummary()
    if cache then return cache.counts[key.itemID] or 0,cache.source end
    return 0
end

function A.RememberOwnedUnitPrice(row)
    local s=snapshot()
    local listed=s and s.listings and s.listings[row.auctionID]
    if listed and row.price and listed.key==A.Key(row.key) and listed.quantity==row.quantity and listed.unitPrice~=row.price then
        listed.unitPrice=row.price
        M.craftAuctionStock,M.neutralAuctionStock=nil,nil
        A.uiRevision=(A.uiRevision or 0)+1
    end
end

local separator="   |   "
function A.ListedAuctionsText()
    local summary=auctionSummary()
    if not summary or not summary.source.listings then
        return A.ahOpen and "Listed value pending" or "Visit the AH for listed value"
    end
    local saved=not A.ahOpen or M.liveAuctionInventory~=A.db.inventory[M.scope]
    local partial=summary.source.partial or summary.unknown>0
    if summary.unknown>0 and summary.priced==0 then return "Listed value unverified  |  Auctions > Check undercuts",nil,true,summary.expires end
    if partial and summary.priced==0 then return "Listed value pending",nil,true,summary.expires end
    local title=saved and "Last listed" or "Listed"
    if partial then title=title.." (known)" end
    local afterFee=math.floor(summary.gross*(100-A.db.settings.cut)/100)
    return title.."  "..A.MoneyText(summary.gross)..separator.."Est. after fee  "..A.MoneyText(afterFee),afterFee,partial,summary.expires
end
-- Redraws reuse the subtotal until a delivery is due or the AH supplies
-- another complete owned list. A post or a cancellation cannot add a payout.
local pendingCache
local function pendingSummary()
    local s,now=snapshot(),time()
    local pending=s and s.pendingMail
    if not pending or now<pending.at or now-pending.at>=MAX_AGE then
        pendingCache=nil
        return
    end
    local live=A.ahOpen and M.liveAuctionInventory==A.db.inventory[M.scope]
    if not pendingCache or pendingCache.source~=pending or now>=pendingCache.expires or now<pendingCache.at then
        local gross,unknown,expires=0,false,pending.at+MAX_AGE
        for due,bucket in pairs(pending.buckets) do
            if due==0 and now>=pending.at+3600 then
                -- An untimed sale can no longer be confirmed from this snapshot.
                unknown=true
            elseif due==0 or due>now then
                gross=gross+bucket.gross
                unknown=unknown or bucket.unknown
                expires=math.min(expires,due==0 and pending.at+3600 or due)
            end
        end
        pendingCache={source=pending,at=now,expires=expires,gross=gross,unknown=unknown}
    end
    return pendingCache,live
end

local function netMail(gross)
    return math.floor(gross*(100-A.db.settings.cut)/100)
end

function A.PendingAuctionMailText()
    local summary,live=pendingSummary()
    if not summary then return "Est. gold on the way  "..A.MoneyText(nil) end
    local title=live and "Est. gold on the way" or "Last est. gold on the way"
    if summary.unknown then
        if summary.gross==0 then return title.."  "..A.MoneyText(nil),nil,true,summary.expires end
        title=title.." (known)"
    end
    local afterFee=netMail(summary.gross)
    return title.."  "..A.MoneyText(afterFee),afterFee,summary.unknown,summary.expires
end

-- Build the detailed view only on hover. Reuse it until a payout expires,
-- the fee changes or the server supplies a new complete snapshot.
function A.AuctionMailSchedule()
    local summary,live=pendingSummary()
    if not summary then return end
    if summary.schedule and summary.schedule.cut==A.db.settings.cut then return summary.schedule,live end
    local pending=summary.source
    local schedule={rows={},cut=A.db.settings.cut,at=pending.at,unknown=summary.unknown}
    local times={}
    for due in pairs(pending.buckets) do
        if due>summary.at then times[#times+1]=due end
    end
    table.sort(times)
    schedule.timed=#times>0
    if pending.buckets[0] and summary.at<pending.at+3600 then
        times[#times+1]=0
        schedule.untimed=true
    end
    local gross,net,partial=0,0,false
    for _,due in ipairs(times) do
        local bucket=pending.buckets[due]
        -- Older saves have one combined amount per delivery second.
        for _,sale in ipairs(bucket.sales or {bucket}) do
            local amount=sale.gross
            local before=net
            gross=gross+(amount or 0)
            net=netMail(gross)
            partial=partial or not amount or sale.unknown or false
            -- Round the running total so the rows add up to Gold on the way.
            schedule.rows[#schedule.rows+1]={due=due,key=sale.key,quantity=sale.quantity,
                net=amount and amount>0 and net-before or nil,unknown=sale.unknown,
                through=net,partial=partial}
        end
    end
    summary.schedule=schedule
    return schedule,live
end

function A.RefreshAuctionTotals(f)
    local listed,listedNet,listedPartial,listedDue=A.ListedAuctionsText()
    local mail,mailNet,mailPartial,mailDue=A.PendingAuctionMailText()
    if listedNet==nil then
        local missing=A.MoneyText(nil)
        listed="Listed  "..missing..separator.."Est. after fee  "..missing
    end
    local total=(listedNet or 0)+(mailNet or 0)
    local title="Total"
    if listedNet==nil or mailNet==nil or listedPartial or mailPartial then
        if total>0 then title="Total (known)" else total=nil end
    end
    A.UpdateText(f.auctionTotals,listed..separator..mail..separator..title.."  "..A.MoneyText(total))
    if f.auctionTotals:IsTruncated() then
        local compact=f.auctionTotals:GetText():gsub("   |   "," | "):gsub("Est%. after fee","Net")
            :gsub("Last est%. gold on the way","Last incoming"):gsub("Est%. gold on the way","Incoming")
            :gsub(" %(known%)","+")
        A.UpdateText(f.auctionTotals,compact)
    end
    if f.auctionETA and f.auctionETA.panel and f.auctionETA.panel:IsShown() then f.auctionETA.panel:Refresh() end
    f.auctionTotalsDue=listedDue and mailDue and math.min(listedDue,mailDue) or listedDue or mailDue
end


function A.CraftAuctionLabel(row,name)
    local quantity, stock = A.CraftAuctionCount(row)
    if quantity == 0 then return name end
    local suffix = stock.partial and "+" or ""
    return "|TInterface\\GossipFrame\\AuctioneerGossipIcon:14:14:0:0|t "..quantity..suffix.."  "..name
end
function A.AppendCraftAuctionTooltip(tooltip,row)
    local n,s=A.CraftAuctionCount(row)
    if n<=0 then return end
    tooltip:AddDoubleLine(M.neutralScope and "Listed on NH (this character)" or "Listed on AH (this character)",(s.partial and "At least " or "")..n,1,.82,.35,1,.82,.35)
    tooltip:AddLine("Last checked "..A.PriceAge(s.at)..". Saved listings may have sold since then.",.65,.7,.75,true)
end
