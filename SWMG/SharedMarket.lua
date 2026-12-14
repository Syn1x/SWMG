local _, A = ...
local M=A.Market
function A.MarketGroup(scope)
    scope=A.db and A.db.marketAliases and A.db.marketAliases[scope] or scope
    if type(scope)~="string" or scope:find("?",1,true) then return end
    local region,realm,faction,guid=scope:match("^([^/]+)/([^/]+)/([^/]+)/([^/]+)$")
    if not region or not guid then return end
    realm=realm:gsub("@build%-%d+$","")
    return region.."/"..realm.."/"..faction
end
function A.SameMarketScope(scope)
    if scope == M.scope then return true end
    local group = A.MarketGroup(M.scope)
    return group and group == A.MarketGroup(scope) or false
end
function A.CharacterLabel(scope)
    local state=A.db.features and A.db.features[scope]
    return state and state.characterName or scope and scope:match("([^/]+)$") or "Unknown character"
end
function A.ScanIdentity(record)
    -- Keep local numeric selections compatible with existing saved UI state.
    if not record.ownerScope or record.ownerScope==M.scope then return record.id end
    return record.ownerScope.."#"..record.id
end
function A.SharedArchive()
    local own=A.InitScanArchive();if not own then return end
    local interface = select(4, GetBuildInfo())
    local cached = A.sharedArchive
    local valid = cached and cached.db == A.db and cached.scope == M.scope
        and cached.interface == interface and cached.revision == A.archiveRevision
    local members = 0
    for scope, archive in pairs(A.db.scanArchive) do
        if A.SameMarketScope(scope) then
            members = members + 1
            local entry = valid and cached.sources[scope]
            if not entry or entry.archive ~= archive or entry.scans ~= archive.scans or entry.count ~= #archive.scans then
                valid = false
            end
        end
    end
    -- Older clients may have an alt's snapshot before it has an archive.
    for scope in pairs(A.db.scans or {}) do
        if not A.db.scanArchive[scope] and A.SameMarketScope(scope) then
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
    local view = {db = A.db, scope = M.scope, revision = A.archiveRevision, interface = interface,
        members = members, sources = {}, scans = {}}
    local sources = {}
    for scope in pairs(A.db.scanArchive) do
        if A.SameMarketScope(scope) then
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
    local interface=select(4,GetBuildInfo())
    local cache=A.liveHistorySourceCache
    local valid=cache and cache.scope==M.scope and cache.own==M.history and cache.interface==interface
    local count=0
    -- Validate membership without allocating per-character tables every frame.
    -- Quotes remain live references; replacing a history or changing client/
    -- realm/faction eligibility immediately rebuilds the source list.
    for scope,h in pairs(A.db.history or {})do
        local state=A.db.features and A.db.features[scope]
        local version=A.db.historyInterfaces and A.db.historyInterfaces[scope] or state and state.interface
        if scope~=M.scope and A.SameMarketScope(scope) and version==interface then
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
        if scope~=M.scope and A.SameMarketScope(scope) and version==interface then members[scope]=h;add(scope,h) end
    end
    table.sort(result,function(a,b)return a.scope<b.scope end)
    -- At equal timestamps the current character's live check wins ties.
    add(M.scope,M.history)
    A.liveHistorySourceCache={scope=M.scope,own=M.history,interface=interface,count=count,members=members,rows=result}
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
