local _,A=...
local M,AH=A.Market,C_AuctionHouse
local FRESH=30
local VISIBLE_LEVELS=10
local MAX_UNITS=100000
local modes={{text="Leave one at each price",value=1},{text="Leave two at each price",value=2},{text="Buy all within cap",value=0}}

-- Count at most one owned unit toward the reserve. Leave two always keeps
-- at least one competing unit, even when several units belong to us.
local function competingReserve(reserve,hasOwned)
    return math.max(0,reserve-(hasOwned and 1 or 0))
end
local function selectedReserve(saved)
    if saved.reserve==0 or saved.reserve==1 or saved.reserve==2 then return saved.reserve end
    return saved.buyAll==true and 0 or 1
end
local function modeText(reserve)
    return modes[reserve==0 and 3 or reserve].text
end

-- Search results are sorted by unit price. Keep the smallest indivisible lot
-- at each price. Grouped individual auctions have a one-unit lot size.
local function priceLevels(result)
    local levels={}
    local tier
    for _,row in ipairs(result.rows) do
        if result.commodity or row.auctionID and not A.PurchasedAuctionHidden(row) then
            if not tier or tier.price~=row.price then
                tier={price=row.price,units=0,listed=0}
                levels[#levels+1]=tier
            end
            local units=A.ListingSupply(row)
            tier.listed=tier.listed+(row.listedQuantity or row.quantity)
            tier.units=tier.units+units
            if result.commodity and units<row.quantity or not result.commodity and row.own then tier.hasOwned=true end
            if units>0 and not tier.first then tier.first=row end
            if units>0 and not result.commodity and not row.own then
                if not tier.reserve or row.quantity<tier.reserve.quantity then
                    tier.buy=tier.buy or tier.reserve
                    tier.reserve=row
                elseif not tier.buy then tier.buy=row end
                if units>row.quantity then tier.buy=tier.buy or row end
            end
        end
    end
    return levels
end
-- WoW fills a commodity order cheapest first. Both its preview and its
-- live checks price the same prefix of the available stock.
local function fillTiers(tiers,cap,maximum,reserve,countSupply)
    local quantity,total,available,last,reservePrice=0,0,0,nil,nil
    for _,tier in ipairs(tiers) do
        if tier.price>cap then break end
        available=available+tier.units
        if tier.units>0 and not reservePrice then
            local canTake=tier.units
            local keep=reserve==2 and 2 or competingReserve(reserve or 0,tier.hasOwned)
            if keep>0 then
                canTake=canTake-keep
                reservePrice=tier.price
            end
            local take=math.min(canTake,maximum-quantity)
            if take>0 then
                quantity,total,last=quantity+take,total+take*tier.price,tier
                if quantity==maximum and not countSupply then break end
            end
        end
    end
    return quantity,total,last,available,reservePrice
end
function A.SniperPlan(result,cap,reserve,maximum)
    if reserve==true then reserve=0 else reserve=reserve or 1 end
    result.sniperLevels=result.sniperLevels or priceLevels(result)
    local plan={available=0,quantity=0,total=0,tiers=result.sniperLevels,maximum=maximum,reserveUnits=0}
    local canBuy=cap and cap>0 and cap<=1e12
    if canBuy and result.commodity then
        local last
        plan.quantity,plan.total,last,plan.available,plan.reservePrice=fillTiers(plan.tiers,cap,maximum or MAX_UNITS,reserve,true)
        plan.row=last and last.first
        if last and plan.reservePrice==last.price then plan.reserveUnits=reserve==2 and 2 or competingReserve(reserve,last.hasOwned) end
        return plan
    end
    for _,tier in ipairs(plan.tiers) do
        if canBuy and tier.price>cap then break end
        if tier.units>0 then
            plan.available=plan.available+tier.units
            if canBuy and not plan.row then
                local row=reserve==0 and tier.first or tier.buy
                if reserve==2 then
                    local surplus=tier.units-competingReserve(reserve,tier.hasOwned)
                    if not row or row.quantity>surplus then row=tier.reserve end
                    if row and row.quantity>surplus then row=nil end
                end
                if row then plan.row,plan.quantity,plan.total=row,row.quantity,row.total end
            end
        end
    end
    return plan
end

-- With positive whole-copper prices, a quote can put all but one copper
-- from each other unit into its most expensive unit.
function A.SniperMaxQuotedUnit(total,quantity)
    return total-(quantity-1)
end
local function buyCommodityPlan(s,plan)
    local budget=A.Option("budget")
    local cash=math.min(GetMoney(),budget>0 and math.max(0,budget-(A.budgetSpent or 0)) or math.huge)
    local n,cost=0,0
    local firstUnits,firstPrice
    local maximum=math.min(plan.quantity,MAX_UNITS)
    for _,tier in ipairs(plan.tiers) do
        if n>=maximum or tier.price>s.cap then break end
        local take=math.min(tier.units,maximum-n,math.floor((cash-cost)/tier.price))
        if take>0 then
            if not firstUnits then firstUnits,firstPrice=take,tier.price end
            n,cost=n+take,cost+take*tier.price
        end
        if take<tier.units then break end
    end
    -- A mixed-price aggregate can hide a unit above the cap. In that case,
    -- request the entire cheapest tier that one matching quote can verify.
    if firstUnits and n>firstUnits and A.SniperMaxQuotedUnit(cost,n)>s.cap then
        n,cost=firstUnits,firstUnits*firstPrice
    end
    if n<1 or not A.BudgetAllows(cost) then
        local why="This purchase exceeds your gold or remaining shopping budget."
        if s.lastSkip~=why then
            A.LogSniperActivity(s,"warning",GetMoney()<plan.total and "Insufficient gold" or "Budget reached",why,plan.quantity,plan.total)
            s.lastSkip=why
        end
        M:Status(why);return
    end
    if n<plan.quantity then
        plan=A.SniperPlan(s.result,s.cap,s.reserve,n)
        s.plan=plan
    end
    M:Buy(plan.row,n,s.cap,cost,nil,nil,nil,s)
end

local function target(v)
    return (v.item:GetText() or ""):match("^%s*(.-)%s*$")
end
local function settings()
    local state=A.FeatureState()
    state.sniper=state.sniper or {}
    return state.sniper
end
local function postPresetKey(v)
    local text=target(v)
    local key=A.BaseKeyForLink(text)
    return key and A.Key(key) or text:lower()
end
local function active(s)
    local f=A.suite
    return s and f and f.tab=="Sniper" and f.sniper and f.sniper.request==s and A.FrameVisible(f) and A.ahOpen
        and s.scope==M.scope and target(f.sniper)==s.text and f.sniper.cap:GetCopper()==s.cap
        and s.reserve==selectedReserve(settings())
end
local function fresh(s)
    return active(s) and s.result and not s.used and s.result.serial==M.serial
        and GetTime()-s.at<=FRESH
end
function A.SniperPreviewFresh(v) return v and fresh(v.request) or false end
local function buyPlan(s,q)
    local quantity,total=q.quantity,q.total
    if s.result.commodity then
        return buyCommodityPlan(s,q)
    end
    -- Confirm validates the exact auction ID and the visible reserve.
    if GetMoney()<total or not A.BudgetAllows(total) then
        local why="This purchase exceeds your gold or remaining shopping budget."
        if s.lastSkip~=why then
            A.LogSniperActivity(s,"warning",GetMoney()<total and "Insufficient gold" or "Budget reached",why,quantity,total)
            s.lastSkip=why
        end
        M:Status(why);return
    end
    local previousCall=M.lastTradeCall
    M:Buy(q.row,quantity,s.cap,total,nil,nil,nil,s)
    if not s.used and M.lastTradeCall==previousCall and M.status and s.lastSkip~=M.status then
        s.lastSkip=M.status
        A.LogSniperActivity(s,"warning","Buy not sent",M.status,quantity,total)
        A.RefreshSniperActivity(A.suite.sniper.activityLog)
    end
end
function A.BuyDetectedSniperStack(s)
    if not s.buyOnMatchUntil or not s.result or M.ownQuery then return end
    local untilTime=s.buyOnMatchUntil
    s.buyOnMatchUntil=nil
    if GetTime()>untilTime or not fresh(s) or not s.plan.row or not M:Ready() then return end
    buyPlan(s,s.plan)
    return true
end
function A.MarkSniperRefresh(s,event,key,name)
    if not active(s) then return end
    key=key or s.result and s.result.commodity and s.result.key
    if not key then return end
    s.errorRefresh={key=key,name=name or s.result and s.result.name or s.text,event=event,at=GetTime()}
    s.used,s.blockedBuy=true,nil
    s.buyOnMatchUntil=nil
    return true
end
local function rechecking(v)
    local job=M.job
    return job and job.sniperRecheckUntil and job.sniperRequest==v.request and not M.pending
end
local function stopRecheck(v)
    if rechecking(v) then
        M:Stop("Listing check stopped.")
    end
end
local function priceSummary(s)
    local result,plan=s.result,s.plan
    if not result.competitor then return "No buyouts from other sellers are currently listed." end
    if s.cap==0 then return "Enter a maximum per unit to buy from these listings." end
    if plan.available==0 then return "Lowest live buyout is "..A.Money(result.competitor).." per unit, above your maximum." end
    if plan.row then return "Live prices ready." end
    if s.reserve==2 then return result.commodity and "Keeping two other sellers' units at this price." or "Keeping two at each price." end
    if not result.commodity then return "Holding one auction at each price. Whole stacks cannot be split." end
    if plan.available>1 then return "Keeping one at the lowest price ("..A.Money(plan.reservePrice).."). To buy through it into higher stacks, choose Buy all within cap." end
    return "One unit left in place."
end
local function stockThrough(plan,limit)
    local units=0
    for _,tier in ipairs(plan.tiers) do
        if tier.price>limit then break end
        units=units+tier.units
    end
    return units
end
local function readListings(v,s,key)
    if not active(s) then return end
    v.choices=nil;v.key=M.CopyKey(key);v.keyText=s.text;v.keyScope=M.scope
    M:Search(key,function(result,why)
        if not active(s) then return end
        if not result then
            local message=(why or "Listings unavailable")..". Click Refresh / Buy to retry."
            M:Status(s.failedBuy and s.failedBuy.reason.."\n"..message or message)
            return
        end
        local recovered=s.errorRefresh
        s.errorRefresh=nil
        s.result=result;s.at=GetTime();s.plan=A.SniperPlan(result,s.cap,s.reserve)
        v.display=s
        local failure=s.failedBuy
        local status=priceSummary(s)
        if failure then
            local now=stockThrough(s.plan,failure.limit)
            local comparison=string.format("Refreshed stock at or below %s: %d before, %d now.",A.Money(failure.limit),failure.before,now)
            A.LogSniperActivity(s,"warning",now==0 and "No stock at that price" or "Stock rechecked",comparison,failure.quantity,failure.total)
            status=(recovered and status or failure.reason).."\n"..comparison
        end
        A.SniperMatchSeen(s)
        if not A.BuyDetectedSniperStack(s) then M:Status(status) end
    end,false,true,nil,{sniperRequest=s,quoteRecheck=s.errorRefresh~=nil})
end
function A.SniperCheck(buyOnMatch)
    local f=A.suite
    if not f or f.tab~="Sniper" or not M:Ready() then return false end
    local v=f.sniper;local text,cap=target(v),v.cap:GetCopper()
    if text=="" then M:Status("Enter an item name, link or ID to check its listings.");return false end
    if not cap or cap>1e12 then M:Status("Enter a valid gold, silver and copper amount, or clear the fields to view prices.");return false end
    local saved=settings()
    local previous=v.request
    local repeatCheck=active(previous)
    local failedBuy=repeatCheck and (previous.rejectedBuy or not previous.result and previous.failedBuy)
    local recovery=repeatCheck and previous.errorRefresh or nil
    if failedBuy and not recovery and not AH.IsThrottledMessageSystemReady() then
        local message="The auction house is busy. Click Refresh / Buy to retry."
        if M.status~=message then M:Status(message) end
        return false
    end
    local s={text=text,cap=cap,scope=M.scope,reserve=selectedReserve(saved),repeatCheck=repeatCheck,
        failedBuy=failedBuy,errorRefresh=recovery,buyOnMatchUntil=buyOnMatch==true and GetTime()+FRESH or nil,
        lastMatch=repeatCheck and not previous.used and previous.lastMatch}
    v.request=s;v.choices=nil
    saved.text,saved.cap=text,cap
    if recovery then readListings(v,s,recovery.key);return true end
    if v.keyText==text and v.keyScope==M.scope and v.key then readListings(v,s,v.key);return true end
    local id=tonumber(text) or A.ItemID(text)
    local query=text
    if id then
        if id<1 or id>2147483647 or id~=math.floor(id) then M:Status("Enter a valid item ID.");return false end
        local key=A.BasicKey(id)
        local info=AH.GetItemKeyInfo(key)
        if info and info.isCommodity then readListings(v,s,key);return true end
        query=C_Item.GetItemInfo(A.ItemID(text) and text or id)
        if not query then A.RequestItemData(id);M:Status("Loading item name. Refresh again in a moment.");return false end
    end
    -- Resolve names from a live browse even on a new install. Never trade a
    -- partial text match or silently choose between multiple gear variants.
    M:Begin("browse",function(rows,why)
        if not active(s) then return end
        if not rows then M:Status((why or "Item search failed")..". Click Refresh / Buy to retry.");return end
        local choices,seen={},{}
        local linkedKey=A.ItemID(text) and A.BaseKeyForLink(text)
        for _,r in ipairs(rows) do
            if (not id or r.key.itemID==id) and (not linkedKey or linkedKey.itemSuffix==(r.key.itemSuffix or 0))
                and (id or (r.name or ""):lower()==query:lower()) and not seen[A.Key(r.key)] then
                local k=M.CopyKey(r.key);seen[A.Key(k)]=true
                choices[#choices+1]={value=k,text=(r.name or query).."  ("..A.Key(k)..")"}
            end
        end
        if #choices==1 then readListings(v,s,choices[1].value)
        elseif #choices==0 then M:Status("No exact live match. Check the spelling or enter the item ID.")
        else
            s.buyOnMatchUntil=nil;v.choices=choices;M:Status("Choose the exact item variant before checking its listings.")
        end
    end)
    M.job.sniperRequest=s
    M.job.interactive=true
    M:Queue("SendBrowseQuery",{searchString=query,sorts={},filters={},itemClassFilters={}})
    M:StartRead("Finding "..query.." on the auction house.")
    return true
end

-- Verify the complete native result, including out-of-order rows. If a row
-- changes, normalize the rows already read instead of querying them again.
local function currentCommodityBook(s)
    local old=s.result
    local count,full,missing=A.SearchResultState(old.key,true)
    if not full or missing then return end
    if count~=old.nativeCount or #old.rows~=count then
        return M:ReadListingBook(old.key,true,old.name,count)
    end
    local rows,changed={},false
    for i=1,count do
        local row=A.ReadSearchListing(old.key,i,true)
        if not row then return end
        rows[i]=row
        if not changed then
            local before=old.rows[i]
            changed=row.unitPrice~=before.price or row.quantity~=before.quantity
                or (row.auctionID~=0 and row.auctionID or nil)~=before.auctionID or row.itemLink~=before.link
            if not changed then
                local units,own=A.CompetingSearchQuantity(row,true,row.quantity)
                changed=units~=before.available or (own or false)~=(before.own or false)
                    or row.numOwnerItems~=before.ownerQuantity
            end
        end
    end
    if changed then return M:ReadListingBook(old.key,true,old.name,count,nil,rows) end
    return old
end
local function liveItemQuantity(s,quantity,total)
    local key=s.result.key
    local count,full,missing=A.SearchResultState(key,false)
    if not full or missing then return nil,nil,"Complete live listings are unavailable." end
    local available,found,sawAuction,hasOwned=0,false,false,false
    local buyPrice=s.plan.row.price
    local seen={}
    for i=1,count do
        local row=A.ReadSearchListing(key,i,false)
        if not row then return nil,nil,"The live listing book changed during validation." end
        local price,lot,listed=A.SearchListingAmounts(row,false)
        local auctionID=row.auctionID
        if auctionID and auctionID<=0 then auctionID=nil end
        if auctionID==s.plan.row.auctionID then sawAuction=true end
        if auctionID and price==buyPrice and not seen[auctionID] and not A.PurchasedAuctionHidden(row) then
            seen[auctionID]=true
            local units,own=A.CompetingSearchQuantity(row,false,listed or lot)
            hasOwned=hasOwned or own
            available=available+units
            if units>0 and auctionID==s.plan.row.auctionID and row.buyoutAmount==total and lot==quantity then found=true end
            if found and available>=quantity+competingReserve(s.reserve,s.reserve==2 and hasOwned) then return quantity,total end
        end
    end
    if not sawAuction then return nil,nil,"The selected auction ID is no longer listed.","Listing unavailable" end
    return nil,nil,"The auction price, quantity or required reserve changed."
end
-- Use the client's complete item-specific results. A quote contains a total,
-- not individual price tiers. Never manufacture a listing from that total.
function A.SniperOrderCurrent(p)
    local s=p.sniperOrder
    return active(s) and s.used and s.result.serial==M.serial and (p.kind~="commodity" or s.cap==p.limit)
end
function A.SyncSniperQuoteListings(p)
    local s=p.sniperOrder
    if not A.SniperOrderCurrent(p) then return end
    local book=currentCommodityBook(s)
    if not book then return end
    if book~=s.result or s.plan.maximum then s.result,s.plan=book,A.SniperPlan(book,s.cap,s.reserve) end
    local quantity,total,last=fillTiers(s.plan.tiers,math.huge,p.quantity)
    return s.plan,quantity,total,last
end
local function reconcileQuote(p)
    local plan,n,total,last=A.SyncSniperQuoteListings(p)
    if not plan then return false,"Current listings for this item are incomplete. Refresh list to check again.","Listings unavailable" end
    if n<p.quantity then
        p.sniperComparison=n.." listed  ·  "..p.quantity.." requested"
        return false,"The current listings have only "..n.." competing units for the quoted quantity of "..p.quantity..".","Insufficient listed stock",plan
    end
    if n==1 and p.unit~=p.total then
        return false,"WoW returned different unit and total prices for one item.","Inconsistent quote",plan
    end
    if last.price>p.limit then
        local above=n-plan.available
        p.sniperComparison=above.." above cap  ·  Highest "..A.Money(last.price)
        return false,plan.available.." of "..n.." units are listed within your "..A.Money(p.limit).." cap. The highest unit needed is "..A.Money(last.price)..".","Fill exceeds unit cap",plan
    end
    if plan.quantity<n then
        p.sniperComparison=plan.quantity.." eligible  ·  "..n.." quoted"
        return false,"Filling this quote would consume the reserve at "..A.Money(plan.reservePrice)..".","Reserve protected",plan
    end
    -- A single visible price level can verify the whole order. For mixed
    -- or repriced fills the quote must independently prove the per-unit cap.
    local exactTier=total==p.total and last.price==p.unit and total==n*p.unit
    if not exactTier and (p.unit~=math.ceil(p.total/n) or A.SniperMaxQuotedUnit(p.total,n)>p.limit) then
        p.sniperComparison="Listed "..A.Money(total).."  ·  Quote "..A.Money(p.total)
        return false,"WoW's quote does not verify every unit within your cap.","Unverified unit prices",plan
    end
    return true,nil,nil,plan
end
function A.SniperQuoteCurrent(p)
    local s=p.sniperOrder
    if not A.SniperOrderCurrent(p) then
        return false,"The listing check or Sniper settings changed."
    end
    local quantity=p.quantity or p.row.quantity
    if p.kind=="commodity" then return reconcileQuote(p) end
    local n,total,why,title=liveItemQuantity(s,quantity,p.total)
    if n==quantity and total==p.total then return true end
    return false,why or "The available quantity or price changed before the purchase.",title or "Listings changed"
end

-- A quote reserves stock but cannot spend gold. When the first native row
-- covers the displayed order, send the quote before walking the entire book.
-- Confirm still checks every relevant tier, including out-of-order prices.
local function firstTierCovers(s,quantity,total)
    local key=s.result.key
    local count,full,missing=A.SearchResultState(key,true)
    if not full or missing or count<1 then return false end
    local row=A.ReadSearchListing(key,1,true)
    local price=s.plan.row.price
    if not row or row.unitPrice~=price or total~=quantity*price or not row.quantity then return false end
    local units=A.CompetingSearchQuantity(row,true,row.quantity)
    return quantity<=units-(s.reserve==2 and 2 or competingReserve(s.reserve,row.quantity>units))
end
function A.SniperClick(buyOnMatch)
    local v=A.suite.sniper;local s=v.request
    if M.pending then return end
    if s and M.job and M.job.sniperRequest==s then
        if buyOnMatch and not s.result and not s.buyOnMatchUntil then s.buyOnMatchUntil=GetTime()+FRESH end
        return
    end
    if not M:Ready() then return end
    if v.choices and active(s) then
        A.ChoiceMenu(A.suite,v.action,v.choices,nil,function(key)readListings(v,s,key)end,"SWMGSniperVariants",
            function()return active(s) and not M:Busy() and not A.Scanner:Busy()end)
        return
    end
    local q=fresh(s) and s.plan
    if q and s.result.commodity and s.cap and s.cap>0 and (not q.row or not firstTierCovers(s,q.quantity,q.total)) then
        local book=currentCommodityBook(s)
        if book and book~=s.result then
            s.result,s.plan=book,A.SniperPlan(book,s.cap,s.reserve,q.row and q.quantity)
        end
        if q.row and (not book or not s.plan.row) then
            local reserved=book and s.plan.available>0
            local why=not book and "Complete live listings are unavailable." or priceSummary(s)
            A.LogSniperActivity(s,"warning",reserved and "Reserve protected" or book and "No stock at that price" or "Listings changed",why)
        end
        q=book and s.plan
    end
    if not q or not q.row then
        A.SniperCheck(buyOnMatch)
        return
    end
    A.SniperMatchSeen(s)
    s.blockedBuy=nil
    buyPlan(s,q)
end
function A.SniperPurchaseRejected(order,reason,limit,quantity,total)
    if active(order) then order.rejectedBuy={reason=reason,limit=limit,before=stockThrough(order.plan,limit),quantity=quantity,total=total} end
end
local function postingRow(v)
    local text=target(v)
    local resolved=v.keyText==text and v.keyScope==M.scope and v.key
    local linkKey=A.BaseKeyForLink(text)
    local itemID=tonumber(text) or (linkKey and linkKey.itemID)
    local name=text:lower()
    -- Read on the button click so a moved, sold or newly looted stack is
    -- resolved using the same sellable bag groups as the Selling page.
    M:ReadBags(true)
    local match
    for _,row in ipairs(M.bags) do
        local exact
        if resolved then exact=A.Key(row.key)==A.Key(resolved)
        elseif itemID then exact=row.itemID==itemID and (not linkKey or row.key.itemSuffix==linkKey.itemSuffix)
        else exact=row.name and row.name:lower()==name end
        if exact then
            if match then return nil,"Several bag variants match. Select the exact copy in Selling." end
            match=row
        end
    end
    return match,"No sellable copy of "..text.." was found in your bags."
end
function A.SniperPostOne()
    local f=A.suite
    if not f or f.tab~="Sniper" or not A.FrameVisible(f) then return end
    if M.pending and M.pending.source=="Sniper" and A.ContinueInlinePost() then return end
    stopRecheck(f.sniper)
    if not M:Ready() then return end
    local v=f.sniper
    local text,price=target(v),v.postPrice:GetCopper()
    if text=="" or not price or price<1 or price>1e12 then M:Status("Enter an item and a positive posting price.");return end
    if v.choices then M:Status("Choose the exact item variant before posting.");return end
    local row,why=postingRow(v)
    if not row then M:Status(why);return end
    local post=M:PreparePost(row,1,price,A.DefaultPostDuration(),true,"Sniper")
    if not post then return end
    v.key,v.keyText,v.keyScope=M.CopyKey(row.key),text,M.scope
    post.sniperTarget=text
    M:Confirm()
end
function A.SniperPostCompleted(post)
    local f=A.suite
    if not f or f.tab~="Sniper" or not A.FrameVisible(f) or target(f.sniper)~=post.sniperTarget then return end
    f.sniper.receipt:SetText("Last post: 1 x "..A.ItemLabel(post.row).." at "..A.Money(post.price))
end
local function levelCells(tier,s,readyPrice)
    local cap,reservePrice=s.cap,s.plan.reservePrice
    local above=cap and cap>0 and tier.price>cap
    local money=above and (tier.price<1 and "<1c" or A.PlainMoney(tier.price)) or A.UnitAskText(tier.price)
    local qty=tostring(tier.units)
    if tier.listed>tier.units then qty=qty.." / "..tier.listed end
    if above then return "|cff85888c"..money.."|r","|cff85888c"..qty.."|r","|cff85888cAbove cap|r" end
    if not cap or cap<=0 or tier.units==0 then return money,qty,tier.units==0 and "Yours" or "" end
    if s.overCapQuantity and s.plan.row and tier.price<=s.plan.row.price then return money,qty,"Listing estimate" end
    if s.reserve==0 then
        local included=readyPrice and (tier.price==readyPrice or s.result.commodity and tier.price<readyPrice)
        return money,qty,A.ProfitText(included and "In next buy" or "Within cap",tier.units)
    end
    if reservePrice and tier.price>reservePrice then
        return money,qty,"Blocked by "..A.Money(reservePrice).." reserve"
    end
    local keep=s.result.commodity and s.reserve==2 and 2 or competingReserve(s.reserve,tier.hasOwned)
    if not s.result.commodity and s.reserve==1 and tier.reserve then keep=tier.reserve.quantity end
    local surplus=tier.units-keep
    if surplus<=0 then return money,qty,"Keep "..keep end
    local status=tostring(surplus).." surplus"
    if readyPrice and (tier.price==readyPrice or s.result.commodity and tier.price<readyPrice) then status=status.." · Next buy" end
    return money,qty,A.ProfitText(status,surplus)
end
local function refreshLevels(v,s,q,readyPrice)
    local disputed=s and s.overCapQuantity
    if v.levelPlan==(q or false) and v.levelPrice==readyPrice and v.levelDispute==disputed then return end
    v.levelPlan,v.levelPrice,v.levelDispute=q or false,readyPrice,disputed
    for i,row in ipairs(v.levelRows) do
        local tier=q and q.tiers[i]
        row:SetShown(tier~=nil)
        if tier then
            local price,quantity,note=levelCells(tier,s,readyPrice)
            A.UpdateText(row.price,price);A.UpdateText(row.quantity,quantity);A.UpdateText(row.note,note)
        end
    end
    A.UpdateText(v.moreLevels,q and #q.tiers>VISIBLE_LEVELS and ("+"..(#q.tiers-VISIBLE_LEVELS).." higher price tiers") or "")
end
local function purchaseTooltip(row)
    local e=row.entry
    if not e then return end
    GameTooltip:SetOwner(row,"ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(e.link or ("item:"..e.key.itemID))
    GameTooltip:AddLine(date("%m/%d %H:%M",e.seen).."   |   Qty "..e.quantity.."   |   Paid "..A.Money(e.total),1,1,1,true)
    GameTooltip:AddLine("Average paid per item: "..A.UnitAskText(e.price),1,1,1)
    GameTooltip:Show()
end
-- Work from competing supply in the full book. For a confirmed fill,
-- subtract only stock whose price and quantity reconcile to the receipt.
local function goingPrice(tiers,fill)
    local left=fill and fill.quantity or 0
    local remaining=fill and {} or nil
    local stock,paid=0,0
    for i,tier in ipairs(tiers) do
        local units=tier.units
        if left>0 and (not fill.price or tier.price==fill.price) then
            local taken=math.min(left,units)
            units=units-taken;left=left-taken
            paid=paid+taken*tier.price
            remaining[i]=units
        end
        stock=stock+units
    end
    if fill and (left>0 or math.floor(paid+.5)~=fill.total) then return nil,true end
    if stock==0 then return end
    -- Price the cheapest tier close to the lower tenth of available units.
    -- In a small market, one cheap copy needs at least two others as support.
    local rank=math.max(stock>=3 and 2 or 1,math.floor(stock/10)+1)
    local count,reference=0,nil
    for i,tier in ipairs(tiers) do
        count=count+(remaining and remaining[i] or tier.units)
        if count>=rank then reference=tier.price;break end
    end
    for i,tier in ipairs(tiers) do
        if (remaining and remaining[i] or tier.units)>0 and not A.IsLowPriceGap(tier.price,reference) then
            return tier.price
        end
    end
end
local function refreshResale(v,s)
    local text=target(v)
    local result=s and s.scope==M.scope and s.text==text and s.result
    local key=result and result.key or v.keyText==text and v.keyScope==M.scope and v.key
    local totals,cut=v.purchaseLog.totals,A.db.settings.cut
    if v.resaleKey==key and v.resaleBook==result and v.resaleTotals==totals and v.resaleCut==cut
        and (not result or result.resaleChecked) then return end
    v.resaleKey,v.resaleBook,v.resaleTotals,v.resaleCut=key,result,totals,cut
    if not key then
        A.UpdateText(v.resale,"Check an item to see its estimated resale profit.")
        return
    end
    local token=A.Key(key)
    local quantity,spent,missing=0,0,false
    for _,byItem in ipairs(totals) do
        local sums=byItem[token]
        if sums then quantity=quantity+sums.quantity;spent=spent+sums.paid;missing=missing or sums.missing end
    end
    if result and not result.resaleChecked then
        result.resalePrice,result.resaleNeedsCheck=goingPrice(s.plan.tiers,result.resaleFill)
        result.resaleChecked=true
    end
    local price=result and result.resalePrice
    local profit=quantity==0 and 0 or price and not missing and math.floor(price*quantity*(100-cut)/100)-spent
    local value=profit and A.MoneyText(profit,"profit") or "--"
    local summary="Est. profit if all resold  "..value.."   |   "..(result and result.name or text).." × "..quantity.." bought   |   Spent  "..(missing and "unknown" or A.Money(spent))
    local detail
    if price then
        detail="Going price  "..A.UnitAskText(price).." each   ·   Listings checked "..date("%H:%M:%S",result.seen).."   ·   After "..cut.."% AH cut"
    elseif result and not result.resaleNeedsCheck then
        detail="No competing buyout in the checked listings."
    else
        detail="Refresh listings for a current resale price."
    end
    A.UpdateText(v.resale,summary.."\n"..detail)
end
local function drawPurchases(log)
    local entries,offset=log.entries,log.offset
    log.empty:SetShown(#entries==0)
    local last=math.min(offset+#log.rows,#entries)
    A.UpdateText(log.range,#entries>#log.rows and string.format("%d–%d of %d",offset+1,last,#entries) or "")
    for i,row in ipairs(log.rows) do
        local e=entries[offset+i]
        local updateTooltip=e and row.entry~=e and GameTooltip:IsOwned(row)
        row.entry=e
        row:SetShown(e~=nil)
        if e then
            A.SetItemIcon(row.icon,e)
            A.UpdateText(row.itemName,A.ItemLabel(e))
            A.UpdateText(row.quantity,tostring(e.quantity))
            A.UpdateText(row.unitPaid,A.UnitAskText(e.price))
            A.UpdateText(row.paid,A.Money(e.total))
            A.UpdateText(row.stamp,date("%H:%M",e.seen))
            if updateTooltip then purchaseTooltip(row) end
        end
    end
end
local function refreshPurchases(log)
    local state=A.FeatureState()
    local minute=math.floor(time()/60)
    if log.scope==M.scope and log.ledger==state.ledger and log.sessionID==state.sniperSession and log.revision==A.ledgerRevision and log.minute==minute
        and log.itemRevision==A.itemDataRevision and log.nameRevision==A.itemNameRevision then return end
    local entries,totals=A.RecentTradeRows("Sniper")
    if log.scope~=M.scope or log.sessionID~=state.sniperSession then log.offset=0 end
    if log.offset>0 and log.entries~=entries then
        local previous=log.entries[log.offset+1]
        for i,e in ipairs(entries) do
            if previous and previous.entry==e.entry then log.offset=i-1;break end
        end
    end
    log.entries,log.totals=entries,totals
    log.offset=math.max(0,math.min(log.offset,#entries-#log.rows))
    drawPurchases(log)
    log.scope,log.ledger,log.revision,log.minute=M.scope,state.ledger,A.ledgerRevision,minute
    log.sessionID=state.sniperSession
    log.itemRevision,log.nameRevision=A.itemDataRevision,A.itemNameRevision
end
local function buildPurchaseLog(log,label,width)
    log.rows,log.entries,log.offset={},{},0
    label(log,"Sniper purchases",76,0,width-152,20):SetJustifyH("CENTER")
    log.range=label(log,"",width-76,0,76,20);log.range:SetJustifyH("RIGHT")
    local columns={
        {field="quantity",title="Qty",x=93,width=42},
        {field="unitPaid",title="Per item",x=138,width=73},
        {field="paid",title="Paid",x=214,width=78},
        {field="stamp",title="Time",x=295,width=width-295},
    }
    local function cells(parent,y,headers)
        for _,col in ipairs(columns) do
            local cell=label(parent,headers and col.title or "",col.x,y,col.width,18)
            cell:SetJustifyH("CENTER");cell:SetWordWrap(false)
            if not headers then parent[col.field]=cell end
        end
    end
    label(log,"Item",0,-26,columns[1].x-3,18)
    cells(log,-26,true)
    log.empty=label(log,"Confirmed Sniper buys appear here.",0,-53,width,24)
    local function scroll(_,delta)
        local offset=math.max(0,math.min(log.offset-delta,#log.entries-#log.rows))
        if offset~=log.offset then log.offset=offset;drawPurchases(log) end
    end
    local function hideTooltip(row)
        if GameTooltip:IsOwned(row) then GameTooltip:Hide() end
    end
    for i=1,8 do
        local row=CreateFrame("Frame",nil,log)
        row:SetPoint("TOPLEFT",0,-46-(i-1)*21);row:SetSize(width,20)
        row.icon=A.CreateItemIcon(row,16)
        row.itemName=label(row,"",22,-2,columns[1].x-25,18);row.itemName:SetWordWrap(false)
        cells(row,-2,false)
        row:EnableMouse(true);row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel",scroll);row:SetScript("OnEnter",purchaseTooltip);row:SetScript("OnLeave",hideTooltip)
        row:SetScript("OnHide",hideTooltip)
        log.rows[i]=row
    end
    log:EnableMouseWheel(true)
    log:SetScript("OnMouseWheel",scroll)
    return log
end
function A.RefreshSniperControls(v,busy,feedback)
    if not v then return end
    local request=v.request
    local s=request and request.result and request or v.display
    local q=s and s.plan
    local current=s==request and fresh(request)
    local ready=q and q.row and current
    local editable=not busy or rechecking(v)==true
    v.mode:SetText(modeText(selectedReserve(settings())))
    v.mode:SetEnabled(editable)
    v.item:SetEnabled(editable);for _,box in ipairs(v.cap.fields) do box:SetEnabled(editable) end
    for _,box in ipairs(v.postPrice.fields) do box:SetEnabled(editable) end
    local atAuction=A.ahOpen and not InCombatLockdown()
    local hasItem=target(v)~=""
    local postPrice=v.postPrice:GetCopper()
    local priced=postPrice and postPrice>0 and postPrice<=1e12
    local continuing=M.pending and M.pending.source=="Sniper" and M.pending.state=="serverReview"
    v.post:SetEnabled(atAuction and (continuing or editable and hasItem and priced and not v.choices))
    v.post:SetText(continuing and "Complete posting" or priced and ("Post 1 at "..A.Money(postPrice)) or "Post 1")
    local ownRead=request and M.job and M.job.sniperRequest==request
    v.action:SetEnabled((not busy or ownRead) and atAuction and hasItem)
    local order=M.pending and M.pending.sniperOrder and M.pending
    local waiting=order and (order.state=="waiting" and "Waiting for purchase receipt" or "Waiting for price quote")
    local buyText
    if ready then
        buyText=s.result.commodity and ("Buy "..q.quantity.." · up to "..A.Money(s.cap).." each")
            or ("Buy "..q.quantity.." for "..A.Money(q.total))
    end
    v.action:SetText(waiting or ownRead and "Checking listings..." or busy and "Waiting for auction house"
        or v.choices and "Choose variant" or buyText or request and request.errorRefresh and ("Refresh "..request.errorRefresh.name) or "Refresh / Buy")
    if not busy and q and s==request and not s.used and active(s) and not fresh(s)
        and (not feedback or feedback==priceSummary(s)) then
        feedback="Last checked prices are out of date. Refresh listings for current stock."
    end
    if request and request.failedBuy and M.job and M.job.sniperRequest==request then
        feedback=request.failedBuy.reason.."\nRefreshing "..(request.text or "item").." listings..."
    end
    A.UpdateText(v.feedback,feedback or (not A.ahOpen and "Open the auction house to check live prices."
        or "Enter an item and refresh to see its live prices."))
    local summary="Refresh to see live listings."
    if q and s.overCapQuantity then
        summary=s.overCapQuantity.." x "..(s.result.name or s.text).." quoted above cap"
    elseif q then
        summary=(s.result.name or s.text).."  |  "..q.available..((s.cap or 0)==0 and " units listed by other sellers" or " units within cap")
        if not current then summary="Last check: "..summary end
    end
    A.UpdateText(v.summary,summary)
    refreshLevels(v,s,q,ready and q.row.price)
    refreshPurchases(v.purchaseLog)
    refreshResale(v,s)
    A.RefreshSniperActivity(v.activityLog)
end
function A.BuildSniper(f,label,button,input)
    local p=f.panels.Sniper;local saved=settings()
    local v={};f.sniper=v
    local left,width,gap=24,332,18
    local middle=left+width+gap
    local right=middle+width+gap
    local function panel(x)
        local frame=CreateFrame("Frame",nil,p)
        frame:SetPoint("TOPLEFT",p,"TOPLEFT",x,-278)
        frame:SetSize(width,220)
        return frame
    end
    label(p,"Sniper (experimental)",24,-67,700,30)
    label(p,"Item name, link or ID",left,-116,width)
    v.item=input(p,left,-142,width,saved.text or "");v.item:SetMaxLetters(255)
    label(p,"Maximum per unit to buy",middle,-116,240)
    v.cap=A.CreateCoinInput(p,middle,-142,saved.cap)
    label(p,"Post one at",right,-116,260)
    v.postPrice=A.CreateCoinInput(p,right,-142,saved.postPrices and saved.postPrices[postPresetKey(v)])
    local function invalidate()
        v.request=nil;v.choices=nil
        if f.tab=="Sniper" then f.inlineStatus=nil;A.RefreshSuite() end
    end
    v.item:SetScript("OnTextChanged",function()
        stopRecheck(v)
        v.key,v.keyText,v.display=nil,nil,nil
        local prices=settings().postPrices
        v.restoringPrice=true
        v.postPrice:SetCopper(prices and prices[postPresetKey(v)])
        v.restoringPrice=nil
        invalidate()
    end)
    v.item:SetScript("OnEnterPressed",function(box)box:ClearFocus();A.SniperCheck()end)
    local function updatePlan()
        stopRecheck(v)
        if v.request then v.request.blockedBuy,v.request.buyOnMatchUntil=nil,nil end
        local s,cap=v.display,v.cap:GetCopper()
        if s and s.scope==M.scope and s.text==target(v) and not M.pending then
            local valid=cap and cap<=1e12
            s.cap=valid and cap or nil
            s.reserve=selectedReserve(settings())
            s.plan=A.SniperPlan(s.result,s.cap,s.reserve)
            if not valid then
                M:Status("Enter a valid maximum per unit to buy.")
                return
            end
            settings().cap=cap
            if fresh(s) then A.SniperMatchSeen(s) end
            M:Status(fresh(s) and priceSummary(s) or "Last checked prices. Refresh listings for a new buyout quote.")
            return
        end
        invalidate()
    end
    v.cap.changed=updatePlan
    v.postPrice.changed=function()
        if v.restoringPrice then return end
        local price,key=v.postPrice:GetCopper(),postPresetKey(v)
        if key~="" and price and price<=1e12 then
            local state=settings()
            state.postPrices=state.postPrices or {}
            state.postPrices[key]=price>0 and price or nil
        end
        if f.tab=="Sniper" then A.RefreshSuite() end
    end
    v.action=button(p,"Refresh / Buy",left,-187,width,function(_,mouseButton,down)
        if mouseButton=="LeftButton" and down then A.SniperClick(true) end
    end)
    v.action:RegisterForClicks("LeftButtonDown")
    v.action:HookScript("OnLeave",function()
        if v.request then v.request.buyOnMatchUntil=nil end
    end)
    local function canChangeMode()
        return f.tab=="Sniper" and A.FrameVisible(f) and not M.pending and (not M:Busy() or rechecking(v)) and not A.Scanner:Busy()
    end
    v.mode=button(p,modeText(selectedReserve(saved)),middle,-187,260,function()
        A.ChoiceMenu(p,v.mode,modes,selectedReserve(settings()),function(reserve)
            local state=settings()
            state.reserve,state.buyAll=reserve,nil
            updatePlan()
        end,"SWMGSniperBuyMode",canChangeMode)
    end)
    A.MarkDropdown(v.mode)
    v.post=button(p,"Post 1",right,-187,260,A.SniperPostOne)
    v.feedback=label(p,"",24,-226,990,53)
    local book=panel(left)
    v.summary=label(book,"Refresh to see live listings.",0,0,width,20)
    v.summary:SetJustifyH("CENTER");v.summary:SetWordWrap(false)
    label(book,"Unit price",0,-26,88,18)
    label(book,"Available",92,-26,66,18)
    label(book,"Status",162,-26,width-162,18)
    v.levelRows={}
    for i=1,VISIBLE_LEVELS do
        local row=CreateFrame("Frame",nil,book)
        row:SetPoint("TOPLEFT",0,-46-(i-1)*16);row:SetSize(width,16)
        row.price=label(row,"",0,0,88,16)
        row.quantity=label(row,"",92,0,66,16)
        row.note=label(row,"",162,0,width-162,16)
        row:Hide();v.levelRows[i]=row
    end
    v.moreLevels=label(book,"",0,-207,width,16)
    v.purchaseLog=buildPurchaseLog(panel(middle),label,width)
    v.activityLog=A.BuildSniperActivity(panel(right),label,width)
    v.receipt=label(p,"",24,-502,980,25)
    v.resale=label(p,"",left,-529,right+width-left-140,48)
    v.resetSession=button(p,"Reset session",right+width-124,-534,124,function()
        A.ResetSniperSession()
        A.RefreshSuite()
    end)
    p:HookScript("OnHide",function()
        if M.pending and M.pending.sniperOrder and M.pending.state~="waiting" then M:ClearTrade() end
        v.request=nil;v.choices=nil;v.display=nil
        v.levelPlan,v.resaleBook,v.resaleKey,v.resaleTotals=nil,nil,nil,nil
        if M.job and M.job.sniperRequest then M:Stop("Sniper check stopped.") end
    end)
end
