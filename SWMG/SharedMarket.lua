local _, A = ...
local M=A.Market
-- Only price data follows the auctioneer. Character settings, transactions,
-- professions and bag inventory always belong to the player's original scope.
function A.PriceScope()
    return M.neutralScope or M.scope
end
function A.NeutralPriceScope(scope)
    if not scope then return end
    return (scope:gsub("^([^/]+/[^/]+)/[^/]+/", "%1/Neutral/", 1))
end
function A.MarketDepth(state)
    state=state or A.FeatureState()
    if not M.neutralScope then return state.depth end
    state.neutralDepth=state.neutralDepth or {}
    return state.neutralDepth
end
function A.AuctionStockKey()
    return M.neutralScope and "neutralAuctions" or "auctions"
end

-- Prefer the actual interaction unit. A player's selected target can remain
-- an unrelated NPC throughout a visit, so never infer a market from it.
local neutralNPCs={
    [8661]=true, [9857]=true, -- Gadgetzan, Everlook
    [9858]=true, [15677]=true, [15681]=true, -- Booty Bay
    [258878]=true, -- Auctioneer Quickcoin
}
local neutralTowns={["Booty Bay"]=true, Gadgetzan=true, Everlook=true}
local neutralSpots={
    [1446]={.52,.28},[1452]={.61,.38},[1434]={.27,.76},
    [1433]={.097,.72},[1413]={.499,.295},
}
function A.DetectNeutralHouse()
    local guid=UnitGUID and UnitGUID("npc")
    local id=type(guid)=="string" and tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
    if neutralNPCs[id] then return true end
    local name=UnitName and UnitName("npc")
    if name=="Auctioneer Quickcoin" or name=="Auctioneer Beardo" or name=="Auctioneer Grizzlin"
        or name=="Auctioneer Graves" or name=="Auctioneer O'reely" or name=="Auctioneer Kresky" then return true end
    if neutralTowns[GetSubZoneText and GetSubZoneText()] or neutralTowns[GetMinimapZoneText and GetMinimapZoneText()]
        or neutralTowns[GetZoneText and GetZoneText()] or neutralTowns[GetRealZoneText and GetRealZoneText()] then return true end
    -- Localized clients and the rotating Commerce Authority camps. Restrict
    -- coordinate fallbacks to the town/camp, never the whole parent zone.
    local map=C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local spot=neutralSpots[map]
    if spot and C_Map.GetPlayerMapPosition then
        local point=C_Map.GetPlayerMapPosition(map,"player")
        if point then
            local x,y=point.x,point.y
            if point.GetXY then x,y=point:GetXY() end
            if x and y and math.abs(x-spot[1])<.025 and math.abs(y-spot[2])<.025 then return true end
        end
    end
    return false
end

-- Keep the faction indexes hot for bag/link tooltips during a neutral visit.
-- Exchange references only. No copying, re-decoding or swapping SavedVariables.
local priceFields={"archiveIndex","sharedArchive","liveHistorySourceCache","savedMarketIndex",
    "priceStatsCache","lastAuctionCache","materialQuoteCache","linkKeySource","linkKeyIndex",
    "snapshot","marketSnapshot","prices","offers","rows","loadJob","loadedScanCache"}
local function exchangePrices(other)
    for _,field in ipairs(priceFields) do A[field],other[field]=other[field],A[field] end
    M.history,other.history=other.history,M.history
    M.neutralScope,other.neutralScope=other.neutralScope,M.neutralScope
end
function A.WithFactionPrices(fn,...)
    if not M.neutralScope then return fn(...) end
    local other=M.factionPrices
    exchangePrices(other)
    local ok,value,source,pending=pcall(fn,...)
    exchangePrices(other)
    if not ok then error(value,0) end
    return value,source,pending
end

-- An immediate visit after login can interrupt the faction index. Keep
-- servicing cold tooltip lookups in short slices while the neutral AH is open.
local function finishFactionLookup()
    local budget=A.WorkBudget(256,.6)
    A.SavedMarketWork(budget)
    A.HistoryQuoteWork(budget)
    A.HistoryWork(budget)
end
function A.FactionLookupTick()
    local view=M.factionPrices
    if not view or M.pending or M:Busy() or A.Scanner:Busy() then return end
    if view.savedMarketIndex and not view.savedMarketIndex.ready or view.archiveIndex and not view.archiveIndex.ready then
        A.WithFactionPrices(finishFactionLookup)
    end
end

local function clearHouseViews()
    -- Drop old quotes and selections before any new actions can be submitted.
    M.serial=M.serial+1
    M.rows,M.owned,M.bags={},{},{}
    M.result,M.sellResult,M.view,M.savedBrowse,M.savedPriceJob,M.selected=nil,nil,nil,nil,nil,nil
    M.shoppingBack,M.shoppingOrigin,M.lastInteractiveKey,M.liveAuctionInventory=nil,nil,nil,nil
    M.ownedDirty=A.ahOpen and {db=A.db,scope=M.scope} or nil
    M.status=nil
    A.pageMemory,A.sellSelection,A.dePurchase,A.selected,A.offset=nil,nil,nil,nil,0
    A.StopCraftMaterialOrder()
    A.craftMaterialOrder,A.craftCandidateReport,A.tradeProgress,A.listRefreshStatus=nil,nil,nil,nil
    A.HideItemHistory(true)
    local f=A.suite
    if f then
        f.selected,f.offset,f.restorePlace,f.restoreSelection,f.pendingDEPlace=nil,0,nil,nil,nil
        f.historyRows,f.inlineStatus,f.undercutCheck=nil,nil,nil
        if f.sniper then f.sniper.request,f.sniper.choices,f.sniper.key=nil,nil,nil end
        if f.sellPrice then f.sellPrice:SetCopper(nil) end
    end
    local panel=A.professionPanel
    if panel then panel.selected,panel.offset,panel.restorePlace=nil,0,nil end
    -- A normal price refresh keeps the old results visible while rebuilding.
    -- Across houses that would briefly show values belonging to another market.
    for _,field in ipairs({"craftCache","craftCatalogueJob","craftCatalogueCache","homeCache","homeJob",
        "homeScanPair","homeScanChanges","homeScanJob","dealCache","dealJob","pendingDealAlerts",
        "vendorBargainCache","vendorBargainJob","vendorFlipCache","vendorFlipJob","tabPreload",
        "dePreviewCache","dePreviewJob","dePreviewWarm","dePreloadedPreview","deCache","deJob","deTop",
        "scanViewCache","scanViewJob","historyOverviewJob","insightJob","insightCache"}) do A[field]=nil end
    for _,field in ipairs({"firstAidCache","firstAidJob","craftDECache","craftDEJob","crateCache","crateJob",
        "writCache","writJob","crateOrder","writOrder"}) do A.Profession[field]=nil end
    A.marketEstimateRevision=(A.marketEstimateRevision or 0)+1
    A.depthRevision=(A.depthRevision or 0)+1
    A.uiRevision=(A.uiRevision or 0)+1
    A.deValuationDirty=true
end

function A.SelectAuctionHouse(neutral)
    if (M.neutralScope~=nil)==neutral then M.deferredHouse=nil;return true end
    if not M.scope or M.pending or M:Busy() or A.Scanner:Busy() or A.cancelUndercutBatch then return false end
    M.deferredHouse=nil
    local old=M.factionPrices
    if neutral then
        local scope=A.NeutralPriceScope(M.scope)
        if scope==M.scope then return false end
        A.db.history[scope]=A.db.history[scope] or {}
        A.db.historyInterfaces[scope]=select(4,GetBuildInfo())
        M.factionPrices={neutralScope=scope,history=A.db.history[scope],marketSnapshot={},prices={},offers={},rows={},
            cancelled=M.cancelledStock,purchased=M.purchasedAuctions}
        M.cancelledStock,M.purchasedAuctions=M.neutralCancelled,M.neutralPurchased
        exchangePrices(M.factionPrices)
    else
        M.neutralCancelled,M.neutralPurchased=M.cancelledStock,M.purchasedAuctions
        M.cancelledStock,M.purchasedAuctions=old.cancelled,old.purchased
        exchangePrices(old)
        M.factionPrices=nil
    end
    clearHouseViews()
    if neutral then A.UseLatestMarketScan() end
    A.status=neutral and "Neutral auction house (NH)" or "Faction auction house (AH)"
    if A.FrameVisible(A.suite) and A.suite.tab then A.SelectSuiteTab(A.suite.tab) end
    return true
end

-- A posting receipt can arrive after closing the AH. Let the original house
-- finish it before switching back, even on a rapid close/reopen.
function A.VisitAuctionHouse(neutral)
    if not A.SelectAuctionHouse(neutral) then M.deferredHouse=neutral end
end
function A.MarketGroup(scope)
    scope=A.db and A.db.marketAliases and A.db.marketAliases[scope] or scope
    if type(scope)~="string" or scope:find("?",1,true) then return end
    local region,realm,faction,guid=scope:match("^([^/]+)/([^/]+)/([^/]+)/([^/]+)$")
    if not region or not guid then return end
    realm=realm:gsub("@build%-%d+$","")
    return region.."/"..realm.."/"..faction
end
function A.SameMarketScope(scope,current)
    current=current or M.scope
    if scope == current then return true end
    local group = A.MarketGroup(current)
    return group and group == A.MarketGroup(scope) or false
end
function A.CharacterLabel(scope)
    local state=A.db.features and A.db.features[scope]
    return state and state.characterName or scope and scope:match("([^/]+)$") or "Unknown character"
end
function A.ScanIdentity(record)
    -- Keep local numeric selections compatible with existing saved UI state.
    if not record.ownerScope or record.ownerScope==A.PriceScope() then return record.id end
    return record.ownerScope.."#"..record.id
end
function A.SharedArchive()
    local own=A.InitScanArchive();if not own then return end
    local current=A.PriceScope()
    local interface = select(4, GetBuildInfo())
    local cached = A.sharedArchive
    local valid = cached and cached.db == A.db and cached.scope == current
        and cached.interface == interface and cached.revision == A.archiveRevision
    local members = 0
    for scope, archive in pairs(A.db.scanArchive) do
        if A.SameMarketScope(scope,current) then
            members = members + 1
            local entry = valid and cached.sources[scope]
            if not entry or entry.archive ~= archive or entry.scans ~= archive.scans or entry.count ~= #archive.scans then
                valid = false
            end
        end
    end
    -- Older clients may have an alt's snapshot before it has an archive.
    for scope in pairs(A.db.scans or {}) do
        if not A.db.scanArchive[scope] and A.SameMarketScope(scope,current) then
            A.InitScanArchive(scope)
            members = members + 1
            valid = false
        end
    end
    if members == 1 then
        A.sharedArchive = nil
        return own
    end
    if valid and cached.members == members then return cached end
    local view = {db = A.db, scope = current, revision = A.archiveRevision, interface = interface,
        members = members, sources = {}, scans = {}}
    local sources = {}
    for scope in pairs(A.db.scanArchive) do
        if A.SameMarketScope(scope,current) then
            local archive = A.InitScanArchive(scope)
            view.sources[scope] = {archive = archive, scans = archive.scans, count = #archive.scans}
            sources[#sources + 1] = archive
        end
    end
    local seen = {}
    for _,source in ipairs(sources)do for _,record in ipairs(source.scans)do
        if not seen[record] and record.interface==interface and record.meta.status~="Running" then
            seen[record]=true;view.scans[#view.scans+1]=record
        end
    end end
    table.sort(view.scans,function(a,b)
        local x,y=a.meta.completedAt or a.meta.startedAt or 0,b.meta.completedAt or b.meta.startedAt or 0
        if x~=y then return x<y end
        if a.ownerScope~=b.ownerScope then return (a.ownerScope or "")<(b.ownerScope or "") end
        return a.id<b.id
    end)
    A.sharedArchive=view;return view
end
function A.LiveHistorySources()
    local current=A.PriceScope()
    local interface=select(4,GetBuildInfo())
    local cache=A.liveHistorySourceCache
    local valid=cache and cache.scope==current and cache.own==M.history and cache.interface==interface
    local count=0
    -- Validate membership without allocating per-character tables every frame.
    -- Quotes remain live references; replacing a history or changing client/
    -- realm/faction eligibility immediately rebuilds the source list.
    for scope,h in pairs(A.db.history or {})do
        local state=A.db.features and A.db.features[scope]
        local version=A.db.historyInterfaces and A.db.historyInterfaces[scope] or state and state.interface
        if scope~=current and A.SameMarketScope(scope,current) and version==interface then
            count=count+1
            if not cache or cache.members[scope]~=h then valid=false end
        end
    end
    if valid and cache.count==count then return cache.rows end
    local result,seen={},{}
    local members={}
    local function add(scope,h)
        if h and not seen[h] then result[#result+1]={scope=scope,history=h};seen[h]=true end
    end
    for scope,h in pairs(A.db.history or {})do
        local state=A.db.features and A.db.features[scope]
        local version=A.db.historyInterfaces and A.db.historyInterfaces[scope] or state and state.interface
        if scope~=current and A.SameMarketScope(scope,current) and version==interface then members[scope]=h;add(scope,h) end
    end
    table.sort(result,function(a,b)return a.scope<b.scope end)
    -- At equal timestamps the current character's live check wins ties.
    add(current,M.history)
    A.liveHistorySourceCache={scope=current,own=M.history,interface=interface,count=count,members=members,rows=result}
    return result
end
function A.OnLiveQuote(key)
    local c=A.archiveIndex;if not c then return end
    c.liveRows=c.liveRows or {};c.liveKeys=c.liveKeys or {}
    c.liveRows[A.Key(key)]=true
    c.expires=math.min(c.expires or math.huge,time()+A.HISTORY_SECONDS+1)
    local k=key.itemID..":"..(key.itemSuffix or 0);local old=c.liveKeys[k]
    if old==nil then c.liveKeys[k]=M.CopyKey(key)
    elseif old~=false and A.Key(old)~=A.Key(key)then c.liveKeys[k]=false end
end
