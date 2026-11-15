-- Current-character auction stock. One owned-auction query, never one per recipe.
local _,A=...
local M,P=A.Market,A.Profession
local MAX_AGE=48*60*60
local function snapshot()
    local stock=A.db.inventory and A.db.inventory[M.scope]
    return stock and stock.auctions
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
        P:SaveStock("auctions",counts)
    end
    local stock=A.db.inventory[M.scope]
    stock.auctions={counts=counts,listings=listings,at=at,partial=partial}
    A.uiRevision=(A.uiRevision or 0)+1
end
function P:CaptureAuctions()
    local api=C_AuctionHouse or {}
    if not A.ahOpen or not api.GetNumOwnedAuctions or not api.GetOwnedAuctionInfo
        or api.HasFullOwnedAuctionResults and not api.HasFullOwnedAuctionResults() then return end
    local listings,now,ignored={},time(),cancelled()
    for i=1,api.GetNumOwnedAuctions()do
        local r=api.GetOwnedAuctionInfo(i)
        -- An incomplete row is not proof that old auctions disappeared.
        if not r or not r.itemKey or not r.auctionID then return end
        if not ignored[r.auctionID] and (not r.status or r.status==0) and (r.quantity or 0)>0
            and (r.timeLeftSeconds==nil or r.timeLeftSeconds>0) then
            listings[r.auctionID]={key=A.Key(r.itemKey),quantity=r.quantity,
                expires=now+math.min(MAX_AGE,r.timeLeftSeconds or MAX_AGE)}
        end
    end
    save(listings,now)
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
        if s then A.db.inventory[M.scope].auctions=nil end
        return
    end
    local now=time()
    local valid=s and s.at<=now and now-s.at<MAX_AGE and s.listings
    local listings=valid and s.listings or {}
    -- Upsert: a native owned-auction update can precede the posting receipt.
    listings[id]={key=A.Key(p.row.key),quantity=p.quantity,
        expires=now+(({12,24,48})[p.duration] or 48)*3600}
    save(listings,valid and s.at or now,not valid or s.partial)
end
function A.CraftAuctionCount(row)
    local key=row and row.recipe and row.recipe.key or row and row.key
    local s,now=snapshot(),time()
    if not key or not key.itemID or not s or type(s.at)~="number" or s.at>now or now-s.at>=MAX_AGE then return 0 end
    local cache=M.craftAuctionStock
    if not cache or cache.source~=s or now>=cache.expires then
        cache={source=s,counts={},expires=s.at+MAX_AGE};M.craftAuctionStock=cache
        if s.listings then
            for _,r in pairs(s.listings)do
                if r.expires>now then
                    local id=tonumber(r.key:match("^(%d+):"))
                    if id then cache.counts[id]=(cache.counts[id] or 0)+r.quantity end
                    cache.expires=math.min(cache.expires,r.expires)
                end
            end
        else
            -- Older saves have exact-key counts but no per-auction expiry.
            for k,n in pairs(s.counts or {})do
                local id=tonumber(k:match("^(%d+):"))
                if id then cache.counts[id]=(cache.counts[id] or 0)+n end
            end
        end
    end
    return cache.counts[key.itemID] or 0,s
end
function A.CraftAuctionLabel(row,name)
    if A.CraftAuctionCount(row)>0 then
        return "|TInterface\\GossipFrame\\AuctioneerGossipIcon:14:14:0:0|t "..name
    end
    return name
end
function A.AppendCraftAuctionTooltip(tooltip,row)
    local n,s=A.CraftAuctionCount(row)
    if n<=0 then return end
    tooltip:AddDoubleLine("Listed on AH (this character)",(s.partial and "At least " or "")..n,1,.82,.35,1,.82,.35)
    tooltip:AddLine("Last checked "..A.PriceAge(s.at)..". Saved listings may have sold since then.",.65,.7,.75,true)
end
