local _, A = ...
local M = A.Market

function A.SearchResultState(key,commodity)
    local api=C_AuctionHouse
    local count,full
    if commodity then
        count,full=api.GetNumCommoditySearchResults(key.itemID),api.HasFullCommoditySearchResults(key.itemID)
    else
        count,full=api.GetNumItemSearchResults(key),api.HasFullItemSearchResults(key)
    end
    local missing=type(count)~="number" or count<0 or count>=math.huge or count~=math.floor(count)
        or api.HasSearchResults and not api.HasSearchResults(key) or not full and count==0
    return count,full,missing
end

local function valid(n,minimum,maximum)
    return type(n)=="number" and n>=minimum and n<=maximum
end
local function whole(n,minimum,maximum)
    return valid(n,minimum,maximum) and n==math.floor(n)
end
-- Auction results can be incomplete while a page changes. Do not let a
-- malformed count create stock or a missing unit price replace a good quote.
function A.ValidSearchListing(row,commodity)
    if type(row)~="table" or not whole(row.quantity,0,1e12) then return false end
    if row.auctionID~=nil and not whole(row.auctionID,0,2^64) then return false end
    if row.quantity==0 then return true end
    if row.owners~=nil and type(row.owners)~="table" then return false end
    if row.totalNumberOfOwners~=nil and not whole(row.totalNumberOfOwners,0,1e12) then return false end
    if row.numOwnerItems~=nil and type(row.numOwnerItems)~="number" then return false end
    if commodity then
        return valid(row.unitPrice,1,1e14)
    end
    return (row.buyoutAmount==nil or valid(row.buyoutAmount,0,1e14))
        and (row.bidAmount==nil or valid(row.bidAmount,0,1e14))
end
function A.ReadSearchListing(key,index,commodity)
    local row
    if commodity then row=C_AuctionHouse.GetCommoditySearchResultInfo(key.itemID,index)
    else row=C_AuctionHouse.GetItemSearchResultInfo(key,index) end
    if A.ValidSearchListing(row,commodity) then return row end
end

function A.FirstListingObservation(seen,auctionID,index)
    -- Auction IDs are positive. An anonymous row still needs its own key
    -- so that retrying a cold item cannot count its stock twice.
    local key=auctionID and auctionID>0 and auctionID or -index
    if seen[key] then return false end
    seen[key]=true
    return true
end

function A.ShoppingLevelTotal(row)
    return row.price * (row.listedQuantity or row.quantity)
end

function A.ListingSupply(row)
    if row.listedQuantity and not row.own and (row.available or 0)>0 then return row.listedQuantity end
    return row.available or 0
end
function A.CompetingSearchQuantity(row,commodity,lot)
    local own=row.containsOwnerItem or row.containsAccountItem or (row.owners and row.owners[1]=="player")
    if commodity then
        local mine=row.numOwnerItems
        -- Keep total stock for auction-position estimates, but an invalid
        -- owner count cannot establish how much is available to purchase.
        if mine~=nil and not whole(mine,0,row.quantity) then return 0,own end
        -- An explicit zero is authoritative even if the owner flag lingers.
        if own and mine==nil then return 0,true end
        return math.max(0,row.quantity-(mine or 0)),own
    end
    return own and 0 or lot,own
end

-- Modern item-search rows group matching individual auctions and expose one
-- auction ID. Legacy exact-stack rows and replicate records have other shapes.
function A.SearchListingAmounts(row,commodity)
    if commodity then return row.unitPrice,row.quantity end
    if row.totalNumberOfOwners~=nil or row.itemKey and type(row.owners)=="table" then
        return row.buyoutAmount,1,row.quantity
    end
    if row.quantity>0 and row.buyoutAmount then return row.buyoutAmount/row.quantity,row.quantity end
    return nil,row.quantity
end

-- The old depth format contains competing units only. Keep that distinction
-- visible for old saves; a catalogue's total stock cannot reconstruct tiers.
function M:ShoppingDepth(key)
    local now, token, interface = time(), A.Key(key), select(4, GetBuildInfo())
    local book, owner
    local field=self.neutralScope and "neutralDepth" or "depth"
    for scope, state in pairs(A.db.features or {}) do
        local candidate = state[field] and state[field][token]
        local ownerScope=self.neutralScope and A.NeutralPriceScope(scope) or scope
        if candidate and (scope == self.scope or state.interface == interface and A.SameMarketScope(ownerScope,A.PriceScope()))
            and type(candidate.at) == "number" and candidate.at >= now - A.HISTORY_SECONDS and candidate.at <= now
            and type(candidate.levels) == "table" then
            if not book or candidate.at > book.at or candidate.at == book.at and
                (scope == self.scope or owner ~= self.scope and scope < owner) then
                book, owner = candidate, scope
            end
        end
    end
    return book,owner
end

-- A unit valuation can be fractional. The prices attached to an auction
-- are whole copper amounts and must be read independently of that valuation.
function A.ObserveListingPrices(quote,bid,buyout)
    if type(bid)=="number" and bid>0 and bid<1e14 and bid==math.floor(bid) then
        quote.listingBid=math.min(quote.listingBid or bid,bid)
    end
    if type(buyout)=="number" and buyout>0 and buyout<1e14 and buyout==math.floor(buyout) then
        quote.listingBuyout=math.min(quote.listingBuyout or buyout,buyout)
    end
end

function M:SavedListingResult(row)
    local key=self.CopyKey(row.key)
    local result={key=key,name=row.name,link=row.link,rows={},savedOnly=true,findItemKey=row.findItemKey}
    local book,owner=self:ShoppingDepth(key)
    if not book then return result end
    result.listingBuyout,result.listingBid=A.SavedListingBuyout(book),book.listingBid
    if owner ~= self.scope then result.sourceCharacter = A.CharacterLabel(owner) end
    result.seen,result.commodity,result.buyableOnly=book.at,book.commodity,book.ownLevels==nil
    result.individualListings=book.individualListings
    local byPrice={}
    local function add(levels,owned)
        for _,level in ipairs(levels) do
            local price,quantity=level.price,level.quantity
            if type(price)=="number" and price>0 and price<1e14 and type(quantity)=="number" and quantity>0 and quantity<1e12 then
                local tier=byPrice[price]
                if not tier then
                    tier={key=key,name=row.name,link=row.link,price=price,quantity=0,available=0,seen=book.at,commodity=book.commodity,savedTier=true}
                    byPrice[price]=tier;result.rows[#result.rows+1]=tier
                end
                tier.quantity=tier.quantity+quantity
                if result.sourceCharacter then tier.available=nil
                elseif not owned then tier.available=tier.available+quantity end
            end
        end
    end
    add(book.levels,false)
    if type(book.ownLevels)=="table" then add(book.ownLevels,true) end
    table.sort(result.rows,function(a,b)return a.price<b.price end)
    return result
end

-- A profession can supply a scroll ID without the item level used by the AH.
-- Discover its live key once. Further refreshes can use the exact search result.
function M:SearchShoppingTarget(target,callback,refresh)
    local context={listingTarget=target,viewRefresh=refresh}
    if not target.findItemKey then return self:Search(target.key,callback,false,true,nil,context) end
    if not self:Ready() then return end
    local id=target.key.itemID
    local name=C_Item.GetItemInfo(id) or target.name
    if not name or name=="Recipe item "..id then
        A.RequestItemData(id)
        callback(nil,"Loading the recipe name. Use Refresh list to retry.")
        return
    end
    self:Begin("listBrowse",function(rows,reason)
        if not rows then callback(nil,reason);return end
        if self.result~=target or not A.suite or A.suite.tab~="Shopping" or self.view~="offers" then
            if refresh then callback(nil,"Left the listing view") end
            return
        end
        local key
        for _,row in ipairs(rows) do
            if row.key.itemID==id then
                if key and A.Key(key)~=A.Key(row.key) then
                    callback(nil,"Multiple variants are listed. Search the recipe name in Shopping to choose one.");return
                end
                key=row.key
            end
        end
        if key then
            self:Search(key,callback,false,true,nil,context)
        else
            callback({key=target.key,name=target.name,rows={},listingUnits=0,seen=time(),findItemKey=true})
        end
    end,target.key)
    local job=self.job
    job.interactive,job.listingTarget,job.viewRefresh=true,target,refresh
    self:Queue("SendBrowseQuery",{searchString=name,sorts={},filters={},itemClassFilters={}})
    self:StartRead("Finding listings for "..name.."...")
    return job
end

-- Only itemize equipment. Scrolls, commodities and legacy whole-stack
-- listings still use the existing price-level controls.
local function gearListings(result,rows)
    if result.commodity or not result.key or #rows==0 then return false end
    local info=C_AuctionHouse.GetItemKeyInfo(result.key)
    if not (info and info.isEquipment) then
        local id=result.key.itemID
        local class=C_Item.GetItemInfoInstant and select(6,C_Item.GetItemInfoInstant(id))
        if not class then class=select(12,C_Item.GetItemInfo(id)) end
        if class~=2 and class~=4 then return false end
    end
    local units=0
    for _,offer in ipairs(rows) do
        local n=offer.listedQuantity or 1
        -- Never split a real stack or allocate an unbounded list for bad data.
        if offer.quantity~=1 or n<1 or n~=math.floor(n) or units+n>100000 then return false end
        units=units+n
    end
    return true
end

local function sellerName(name)
    if name=="player" then return "You" end
    return type(name)=="string" and name~="" and name or "Unknown"
end

-- Build seller totals only for the expanded price. These are display rows,
-- never auction targets. A server row can pool stock across several owners.
local function sellerRows(offers,price)
    local rows,bySeller={},{}
    local player=UnitName("player")
    local realm=GetNormalizedRealmName and GetNormalizedRealmName()
    local fullName=player and realm and (player.."-"..realm)
    local function add(name,units,shared)
        if units<=0 then return end
        local entry=bySeller[name]
        if not entry then
            entry={sellerDetail=true,name=name,price=price,quantity=0,parts={},shared=shared}
            rows[#rows+1]=entry
            bySeller[name]=entry
        end
        entry.quantity=entry.quantity+units
        entry.parts[#entry.parts+1]=units
    end
    for _,offer in ipairs(offers) do
        if offer.price==price then
            local units=offer.listedQuantity or offer.quantity
            local mine=offer.ownerQuantity or 0
            local names,seen={},{}
            for _,owner in ipairs(offer.sellers or {}) do
                if type(owner)=="string" and owner~="" and not seen[owner] then
                    seen[owner]=true
                    names[#names+1]=sellerName(owner)
                end
            end
            local count=math.max(offer.sellerCount or 0,#names)
            if mine>0 and mine<=units then
                add("You",mine)
                units=units-mine
                -- The client can report our count even when it omits our name.
                for i,name in ipairs(names) do
                    if name=="You" or name==player or name==fullName then
                        table.remove(names,i)
                        break
                    end
                end
                count=math.max(#names,count-1)
            elseif offer.ownerItem and count<=1 and (not offer.commodity or offer.available==0) then
                names,count={"You"},1
            end
            if units>0 then
                if count==units and #names>0 then
                    -- Exactly one unit per owner is the only unambiguous split.
                    for _,name in ipairs(names) do add(name,1) end
                    add("Seller unavailable",units-#names)
                elseif #names==0 then
                    add("Seller unavailable",units)
                elseif count==1 then
                    add(names[1],units)
                else
                    table.sort(names)
                    local more=count-#names
                    add(table.concat(names,", ")..(more>0 and (" +"..more.." more") or ""),units,true)
                end
            end
        end
    end
    table.sort(rows,function(a,b)
        if a.quantity~=b.quantity then return a.quantity>b.quantity end
        return a.name<b.name
    end)
    return rows
end

local function livePriceGroups(f)
    local result=f.tab=="Shopping" and M.view=="offers" and A.ahOpen and M.result
    local groups=result and not result.savedOnly and not result.stackPrice and result.priceGroups
    if groups and not groups.gear and groups.source==M.rows then return groups end
end

function A.ToggleShoppingSellers(f,tier)
    local groups=livePriceGroups(f)
    if not groups or not tier or groups.tiers[groups.byPrice[tier.price]]~=tier then return end
    local old=groups.expansion
    groups.expansion=nil
    if not old or old.tier~=tier then
        for index,row in ipairs(f.data) do
            if row==tier then
                -- Keep the clicked price in view when folding a group above it.
                if old and old.index<index then f.offset=math.max(0,f.offset-#old.details) end
                f.offset=math.max(f.offset,index+1-A.SuitePageSize(f))
                groups.expansion={tier=tier,index=index,details=sellerRows(groups.source,tier.price)}
                break
            end
        end
    end
    A.RefreshSuite()
end

-- Sort only the real tiers. Keep the expansion beside its price when sorting
-- changes, and let a replacement result discard it along with the old sellers.
function A.ShoppingDisplayRows(f)
    local groups=livePriceGroups(f)
    if not groups then return f.data end
    local open=groups.expansion
    if not open then return f.data,true end
    if open.sorted~=f.data then
        local rows={}
        for i,tier in ipairs(f.data) do
            rows[#rows+1]=tier
            if tier==open.tier then
                open.index=i
                for _,detail in ipairs(open.details) do rows[#rows+1]=detail end
            end
        end
        open.sorted,open.rows=f.data,rows
    end
    return open.rows,true,open.tier
end

-- A pooled result may report several sellers but only one actionable ID.
-- Keep that ID on the original offer. A display copy never invents an ID
-- or promises that WoW will sell the copy from a particular player.
local function gearRows(rows)
    local items={}
    for _,offer in ipairs(rows) do
        local count=offer.listedQuantity or 1
        local sellers=offer.sellers or {}
        local owners=offer.sellerCount
        for i=1,count do
            local row=offer
            if count>1 then
                row={gearOffer=offer,key=offer.key,name=offer.name,link=offer.link,quantity=1,
                    price=offer.price,total=offer.total,available=offer.available,own=offer.own,
                    seen=offer.seen,serial=offer.serial}
            end
            row.gearIndex=#items+1
            row.seller=sellerName(sellers[owners==1 and 1 or i])
            if count==1 and offer.ownerItem then row.seller="You" end
            row.gearStatus=offer.own and "Own stock" or not offer.auctionID and "No ID"
                or count>1 and "Grouped" or "Listed"
            items[#items+1]=row
        end
    end
    return {source=rows,count=#rows,tiers=items,gear=true}
end

-- Project just the visible offers. Keep the exact server rows/auction IDs in
-- the transaction engine, including when Deals opened a filtered subset.
local function groupPrices(rows,individualListings)
    local byPrice,tiers={},{}
    for _,offer in ipairs(rows) do
        local index=byPrice[offer.price]
        local tier=tiers[index]
        if not tier then
            tiers[#tiers+1]=offer;byPrice[offer.price]=#tiers
        else
            if not tier.priceLevel then
                local first=tier
                tier={key=first.key,name=first.name,link=first.link,price=first.price,commodity=first.commodity,
                    quantity=first.quantity,available=first.available or 0,seen=first.seen,serial=first.serial,
                    vendorBargain=first.vendorBargain,vendor=first.vendor,priceLevel=true}
                if individualListings and first.listedQuantity and offer.listedQuantity then
                    tier.listedQuantity=first.listedQuantity
                    tier.nextAuction=not first.own and first or nil
                elseif not tier.commodity then tier.stacks={first} end
                tiers[index]=tier
            end
            tier.quantity=tier.quantity+offer.quantity
            tier.available=tier.available+(offer.available or 0)
            tier.own=tier.available==0
            if tier.listedQuantity then
                tier.listedQuantity=tier.listedQuantity+(offer.listedQuantity or offer.quantity)
                if not tier.nextAuction and not offer.own then tier.nextAuction=offer end
            end
            if tier.stacks then tier.stacks[#tier.stacks+1]=offer end
        end
    end
    return {source=rows,count=#rows,tiers=tiers,byPrice=byPrice}
end

function M:ShoppingListingRows()
    local result,rows=self.result,self.rows
    if not result or result.savedOnly then return rows end
    local groups=result.priceGroups
    if not groups or groups.source~=rows or groups.count~=#rows then
        groups=gearListings(result,rows) and gearRows(rows) or groupPrices(rows,result.individualListings)
        result.priceGroups=groups
    end
    local f=A.suite
    if groups.gear then
        result.stackPrice=nil
        -- Refresh can return the underlying server offer as the selection.
        local selected=f.selected
        if selected and groups.tiers[selected.gearIndex]~=selected then
            f.selected=nil
            for _,item in ipairs(groups.tiers) do
                if item.gearOffer==selected then f.selected=item;break end
            end
        end
        return groups.tiers
    end
    local tier=groups.tiers[groups.byPrice[result.stackPrice]]
    if tier and tier.stacks then
        if f.selected and f.selected.price~=tier.price then f.selected=nil end
        return tier.stacks
    end
    result.stackPrice=nil
    if f.selected then
        local visible=groups.tiers[groups.byPrice[f.selected.price]]
        -- A refresh can select a raw auction which is now inside a collapsed
        -- price level. An invisible stack must never become the Buy target.
        if visible~=f.selected then
            f.selected=visible and ((visible.commodity and f.selected.commodity) or
                (visible.listedQuantity and f.selected.listedQuantity)) and visible or nil
        end
    end
    return groups.tiers
end

function M:BuyShoppingSelection(row,quantity,maximum)
    if not row or row.savedTier or row.stacks or not self.result or self.result.savedOnly then
        self:Status("Select a live listing before buying.");return
    end
    if not quantity or quantity<1 or quantity>100000 or quantity~=math.floor(quantity) then
        self:Status("Enter a whole buy quantity between 1 and 100000.");return
    end
    if row.commodity then self:Buy(row,quantity,maximum);return end
    local auction=row.gearOffer or row.nextAuction or row
    if row.gearIndex then
        local groups=self.result.priceGroups
        if not groups or groups.tiers[row.gearIndex]~=row or not auction.auctionID
            or not self.result.byID or self.result.byID[auction.auctionID]~=auction or A.PurchasedAuctionHidden(auction) then
            self:Status("Select a current auction before buying.");return
        end
    end
    if auction.quantity~=1 then
        if quantity~=auction.quantity then self:Status("This auction sells a whole stack of "..auction.quantity..". Enter that quantity to buy it.");return end
        self:Buy(auction,quantity,maximum);return
    end
    local order=self.result.shoppingOrder
    if order and quantity~=order.remaining then order=nil;self.result.shoppingOrder=nil end
    if not order and quantity>1 then
        order={requested=quantity,remaining=quantity,limit=auction.price,vendor=auction.vendorBargain and auction.vendor}
    end
    if order then
        if maximum>0 then order.limit=math.min(maximum,order.limit) end
        if auction.price>order.limit then self:Status("This auction exceeds the order's price limit.");return end
        maximum=order.limit
    end
    self:Buy(auction,1,maximum,nil,nil,nil,order)
end
