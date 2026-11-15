local _, A = ...
local function copy(v)
    if type(v) ~= "table" then return v end
    local r = {}; for k, x in pairs(v) do r[k] = copy(x) end; return r
end
-- Canonical, lossless identity, including fields unknown to this addon version.
local function identity(v)
    if type(v) == "string" then return "s" .. #v .. ":" .. v end
    if type(v) == "number" then return "n" .. string.format("%.17g", v) .. ";" end
    if type(v) ~= "table" then return tostring(v) .. ";" end
    local fields = {}; for k, x in pairs(v) do fields[#fields + 1] = identity(k) .. "=" .. identity(x) end
    table.sort(fields); return "{" .. table.concat(fields) .. "}"
end
A.StorageIdentity = identity
local pooled = {key = true, item = true, name = true, link = true}
function A.ArchiveCount(record, section)
    local p = record.packed
    return #(p and p[section].rows or record[section] or {})
end
function A.ArchiveRow(record, section, index)
    local p = record.packed
    if not p then return (record[section] or {})[index] end
    local s = p[section]; local cells = s.rows[index]; if not cells then return end
    local row = {}
    if p.schema == 2 then
        local pool = A.db.archivePool
        local column = 0
        -- Typed scalars, never executable Lua. Metadata references go through
        -- a per-scan directory into the account-wide immutable value pool.
        for token in cells:gmatch("([^;]*);") do
            column = column + 1
            if token ~= "" then
                local value
                if token == "t" then value = true
                elseif token == "f" then value = false
                elseif token:sub(1,1) == "@" then
                    value = pool and pool.values[p.values[tonumber(token:sub(2))]]
                    assert(value ~= nil, "Saved scan metadata reference missing")
                else value = assert(tonumber(token), "Invalid saved scan number") end
                row[s.columns[column]] = value
            end
        end
    else
        -- Existing per-scan pooled records remain readable during migration.
        for i, field in ipairs(s.columns) do
            local value = cells[i]
            if value ~= nil then row[field] = pooled[field] and p.values[value] or value end
        end
    end
    return row
end
function A.RequestStorageCleanup()
    if A.db and A.db.archivePool then A.storageCleanupNeeded = true end
end
function A.QueueStorage(record)
    if record.packed and record.packed.schema ~= 1 or record.meta.status == "Running" then return end
    A.storageQueue = A.storageQueue or {}; A.storageQueued = A.storageQueued or setmetatable({}, {__mode = "k"})
    if not A.storageQueued[record] then A.storageQueued[record] = true; A.storageQueue[#A.storageQueue + 1] = record end
end
local function poolState()
    local pool = A.db.archivePool
    if not pool then pool = {schema=1, nextID=1, values={}}; A.db.archivePool = pool end
    local state = A.storagePoolState
    if not state or state.db ~= A.db or state.pool ~= pool then
        state = {db=A.db, pool=pool, intern={}, cursor=nil}; A.storagePoolState=state
    end
    return state
end
local function indexPool(state, budget)
    while not state.ready and budget() do
        A.backgroundWorked = true
        local id, value = next(state.pool.values, state.cursor); state.cursor=id
        if not id then state.ready=true
        else
            state.intern[identity(value)] = id
            state.pool.nextID = math.max(state.pool.nextID or 1, id+1)
        end
    end
    return state.ready
end
local function intern(job, value)
    local state=job.poolState
    local token=identity(value); local id=state.intern[token]
    if not id then
        id=state.pool.nextID; state.pool.nextID=id+1
        -- Additions are safe before commit: reload keeps the old scan, and
        -- bounded cleanup removes entries if nothing committed uses them.
        state.pool.values[id]=copy(value); state.intern[token]=id
    end
    local localID=job.intern[id]
    if not localID then localID=#job.packed.values+1; job.packed.values[localID]=id; job.intern[id]=localID end
    return "@" .. localID
end
local function fail(job)
    A.Print("Scan compaction verification failed; original scan retained.")
    A.storageQueued[job.record], A.storageJob = nil, nil
    A.RequestStorageCleanup()
end
local function cleanup(job, budget)
    -- Scans may finish or expire between slices. Restart before deleting
    -- anything whenever ownership changes; never renumber live IDs.
    if job.revision ~= (A.archiveRevision or 0) or #(A.storageQueue or {})>0 then
        A.storageJob=nil; A.storageCleanupNeeded=true; return
    end
    while budget() do
        A.backgroundWorked=true
        if job.phase == "mark" then
            if not job.archive then
                local scope,archive=next(A.db.scanArchive or {},job.scope);job.scope=scope
                if not scope then job.phase="sweep"
                else job.archive=archive;job.record=1;job.value=1 end
            else
                local record=job.archive.scans[job.record]
                if not record then job.archive=nil
                else
                    local p=record.packed
                    local id=p and p.schema==2 and p.values[job.value]
                    if id then job.used[id]=true;job.value=job.value+1
                    else job.record=job.record+1;job.value=1 end
                end
            end
        else
            local id=next(job.pool.values,job.cursor)
            if not id then
                A.storageJob,A.storageCleanupNeeded,A.storagePoolState=nil,nil,nil
                return
            end
            job.cursor=id
            if not job.used[id] then job.pool.values[id]=nil end
        end
    end
end
function A.StorageWork(budget)
    local job=A.storageJob
    if job and job.db~=A.db then
        A.storageJob,A.storageQueue,A.storageQueued,A.storagePoolState,A.storageCleanupNeeded=nil,nil,nil,nil,nil
        return
    end
    if not job then
        local record=A.storageQueue and table.remove(A.storageQueue,1)
        if record then
            if record.packed and record.packed.schema~=1 or record.meta.status=="Running" then A.storageQueued[record]=nil;return end
            job={record=record,db=A.db,original=record.packed,section="market",index=1,intern={},fields={market={},offers={}},
                poolState=poolState(),packed={schema=2,values={},market={columns={},rows={}},offers={columns={},rows={}}}}
            A.storageJob=job;A.RequestStorageCleanup()
        elseif A.storageCleanupNeeded and A.db.archivePool then
            -- Sweep may be interrupted by a newly queued scan; its next
            -- intern index must not retain IDs that cleanup has removed.
            A.storagePoolState=nil
            job={kind="cleanup",db=A.db,pool=A.db.archivePool,revision=A.archiveRevision or 0,phase="mark",used={}}
            A.storageJob=job
        else A.storageCleanupNeeded=nil;return end
    end
    if job.kind=="cleanup" then cleanup(job,budget);return end
    if not indexPool(job.poolState,budget) then return end
    if job.record.packed~=job.original or job.record.meta.status=="Running" then fail(job);return end
    while budget() do
        A.backgroundWorked=true
        local s,p=job.section,job.packed
        local row=A.ArchiveRow(job.record,s,job.index)
        if not row then
            if s=="market" then job.section,job.index="offers",1
            else
                -- Original stays authoritative until every encoded row passed
                -- an exact field-by-field identity comparison.
                job.record.packed=p;job.record.market,job.record.offers=nil,nil
                A.storageQueued[job.record],A.storageJob=nil,nil
                return
            end
        else
            local cells={}
            for field,value in pairs(row) do
                local column=job.fields[s][field]
                if not column then column=#p[s].columns+1;p[s].columns[column]=field;job.fields[s][field]=column end
                local kind=type(value)
                if kind=="number" then cells[column]=string.format("%.17g",value)
                elseif kind=="boolean" then cells[column]=value and "t" or "f"
                else cells[column]=intern(job,value) end
            end
            for i=1,#p[s].columns do if not cells[i] then cells[i]="" end end
            p[s].rows[job.index]=table.concat(cells,";")..";"
            local ok,decoded=pcall(A.ArchiveRow,{packed=p},s,job.index)
            if not ok or identity(decoded)~=identity(row) then fail(job);return end
            job.index=job.index+1
        end
    end
end
