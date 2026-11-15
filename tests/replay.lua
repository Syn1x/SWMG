-- Reads game data into an isolated table. No writeback and no game connection.
local T, path = ...
local sandbox, loader = {}, assert(loadfile(path))
setfenv(loader, sandbox); loader()
local A, M = T.A, T.M
T.reset(); time = os.time
A.BuiltinRecipes = T.builtinRecipes
A.db = A.DecodeSavedData(assert(sandbox.ForeverDisenchantDB, 'SavedVariables table not found'))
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
print(string.format('READ-ONLY SAVED-DATA REPLAY: old complete-only load=%s; saved scans=%d; loaded=%s; offers=%d; materials=%d; filtered DE deals=%d; AH requests=0',
    tostring(oldRestored), #A.ScanLog(), A.snapshot.complete and 'Complete' or 'Partial', offers, materials, rows))
