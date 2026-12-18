-- Reads game data into an isolated table. No writeback and no game connection.
local T, path = ...
local sandbox, loader = {}, assert(loadfile(path))
setfenv(loader, sandbox); loader()
local A, M = T.A, T.M
T.reset(); time = os.time
A.BuiltinRecipes = T.builtinRecipes
A.db = A.DecodeSavedData(assert(sandbox.ForeverDisenchantDB, 'SavedVariables table not found'))
-- Replay the upgraded snapshot, not just the original data. Compare every
-- stored scalar, metadata key, packed block and shared table before loading.
do
    local old=A.db
    local encoded=A.EncodeSavedData(old)
    local restored=A.DecodeSavedData(encoded)
    local seen,fields={},0
    local function compare(a,b)
        if type(a)~="table" then assert(a==b,"Saved field changed");fields=fields+1;return end
        if seen[a] then assert(seen[a]==b,"Shared saved reference changed");return end
        assert(type(b)=="table","Saved table missing");seen[a]=b
        for k,v in pairs(a) do compare(v,b[k]) end
        for k in pairs(b) do assert(a[k]~=nil,"Unexpected restored field") end
    end
    compare(old,restored)
    print(string.format("UPGRADE REPLAY: format %d, %d fields verified, %.2f MiB",encoded._swmgStorage,fields,encoded.bytes/1048576))
    A.db=restored
end
do
    local store=A.db.deItemCache
    if store and store.items and store.format~=2 and store.interface==select(4,GetBuildInfo()) then
        local before=A.EncodeSavedData({deItemCache=store}).bytes
        local originals,count={},0
        for token,row in pairs(store.items) do originals[token]=row;count=count+1 end
        while store.format~=2 do A.CompactDECacheWork(A.WorkBudget(1000,3)) end
        for token,old in pairs(originals) do
            if old.item and old.at>=time()-A.HISTORY_SECONDS and old.at<=time()+60 then
                local restored=assert(A.SavedDEItem(A.KeyFromHistoryToken(token)))
                for field,value in pairs(old.item) do assert(restored[field]==value,'DE metadata mismatch: '..field) end
                assert(store.items[token][1]==old.at,'DE cache timestamp changed')
            end
        end
        local after=A.EncodeSavedData({deItemCache=store}).bytes
        print(string.format('DE cache replay: %d entries, %.2f to %.2f MiB (%.1f%% smaller)',count,before/1048576,after/1048576,100*(1-after/before)))
    end
end
local chosen, stamp
for scope, archive in pairs(A.db.scanArchive or {}) do
    for _, record in ipairs(archive.scans or {}) do
        local at = record.meta.completedAt or record.meta.startedAt or 0
        if record.interface == select(4, GetBuildInfo()) and at >= time() - A.HISTORY_SECONDS and (not stamp or at > stamp) then
            chosen, stamp = scope, at
        end
    end
end
assert(chosen, 'No retained compatible scan in this file')
if A.CharacterIdentity(chosen) then
    local region,realm,faction,guid=chosen:match("^([^/]+)/([^/]*)/([^/]+)/([^/]+)$")
    chosen=A.ResolveCharacterScope(region,realm,faction,guid,select(4,GetBuildInfo()))
end
M.scope, M.history = chosen, (A.db.history or {})[chosen] or {}
A.features, A.options, A.suite, A.window = nil, nil, nil, nil
A.InitFeatures(); A.archiveIndex, A.recoveredArchives, A.linkKeyIndex = nil, nil, nil
A.archiveRevision, A.historyRevision, A.lastHistoryPrune = 0, 0, nil
A.offers, A.prices, A.marketSnapshot, A.rows, A.snapshot = {}, {}, {}, {}, nil
local count = #T.calls()
local oldRestored = A.LoadScan()
A.offers, A.prices, A.marketSnapshot, A.rows, A.snapshot = {}, {}, {}, {}, nil
assert(A.UseLatestDEScan(), 'Saved-scan restoration failed')
for _ = 1, 20000 do
    A.BackgroundTick()
    if not A.HistoryPending() and not A.loadJob and not A.dePreviewJob and not A.deJob and not A.storageJob and #(A.storageQueue or {}) == 0 then break end
end
assert(not A.HistoryPending() and not A.loadJob and not A.dePreviewJob and not A.deJob, 'Background restoration did not finish')
assert(#T.calls() == count, 'Restoration unexpectedly queried the AH')
local loaded, offers, rows = A.snapshot.archiveID, #A.offers, #A.rows
assert(A.UseLatestDEScan()); assert(A.snapshot.archiveID == loaded and #A.offers == offers and #A.rows == rows)
assert(#T.calls() == count, 'Reopening DE unexpectedly queried the AH')
local materials = 0; for _ in pairs(A.prices) do materials = materials + 1 end
local changes=A.HomeScanChanges()
for _=1,20000 do
    if changes.ready then break end
    A.HomeScanWork(A.WorkBudget(500,2))
end
assert(changes.ready and #T.calls()==count,'Offline Home scan comparison did not finish locally')
print(string.format('READ-ONLY SAVED-DATA REPLAY: old complete-only load=%s; saved scans=%d; loaded=%s; offers=%d; materials=%d; filtered DE deals=%d; AH requests=0',
    tostring(oldRestored), #A.ScanLog(), A.snapshot.complete and 'Complete' or 'Partial', offers, materials, rows))
