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

-- The pool needs a canonical token to intern metadata. Round-trip validation
-- only needs equality, so compare the decoded fields directly on each row.
local function sameValue(original, decoded)
    if original == decoded then return true end
    if type(original) ~= "table" or type(decoded) ~= "table" then return false end
    for field, value in pairs(original) do
        if not sameValue(value, decoded[field]) then return false end
    end
    for field in pairs(decoded) do
        if original[field] == nil then return false end
    end
    return true
end
-- Verified immutable blocks use a bounded LRU. Keeping a few blocks from each
-- scan avoids repeated decompression when adjacent recipes share reagents.
local BLOCK = 64
local blockCache
local function blockRows(s,index)
    if not blockCache or blockCache.db~=A.db then
        blockCache={db=A.db,blocks={},count=0,bytes=0}
    end
    local c=blockCache;local block=math.floor((index-1)/BLOCK)+1
    -- Cache immutable encoded content, not its owning scan. Appending a scan
    -- cannot invalidate these rows, and expired scans are not held by the LRU.
    local encoded=assert(s.blocks[block],"Missing saved scan block")
    local entry=c.blocks[encoded]
    if not entry then
        local raw=encoded:sub(2)
        if encoded:sub(1,1)=="z" then
            raw=assert(A.Deflate:DecodeForPrint(raw),"Invalid saved scan block")
            raw=assert(A.Deflate:DecompressZlib(raw),"Damaged saved scan block")
        else assert(encoded:sub(1,1)=="r","Unsupported saved scan block") end
        local rows={};for row in raw:gmatch("([^\n]*)\n")do rows[#rows+1]=row end
        assert(#rows==math.min(BLOCK,s.count-(block-1)*BLOCK),"Incomplete saved scan block")
        entry={encoded=encoded,rows=rows,bytes=#raw};c.blocks[encoded]=entry
        c.count,c.bytes=c.count+1,c.bytes+#raw
    elseif entry == c.last then
        -- Sequential reads usually stay in the same immutable block.
        assert(#entry.rows==math.min(BLOCK,s.count-(block-1)*BLOCK),"Incomplete saved scan block")
        return entry.rows[(index-1)%BLOCK+1]
    else
        if entry.previous then entry.previous.next=entry.next else c.first=entry.next end
        if entry.next then entry.next.previous=entry.previous else c.last=entry.previous end
    end
    entry.previous,entry.next=c.last,nil
    if c.last then c.last.next=entry else c.first=entry end;c.last=entry
    while c.count>128 or c.bytes>2*1024*1024 and c.count>1 do
        local old=c.first;c.first=old.next;c.first.previous=nil
        c.blocks[old.encoded]=nil
        c.count,c.bytes=c.count-1,c.bytes-old.bytes
    end
    assert(#entry.rows==math.min(BLOCK,s.count-(block-1)*BLOCK),"Incomplete saved scan block")
    return entry.rows[(index-1)%BLOCK+1]
end
local pooled = {key = true, item = true, name = true, link = true}
function A.ArchiveCount(record, section)
    local p = record.packed
    return p and p.schema==3 and p[section].count or #(p and p[section].rows or record[section] or {})
end
-- An older save can build its item locator without decoding prices, equipment
-- metadata or any of the other fields in each row.
local keyColumns=setmetatable({},{__mode="k"})
function A.ArchiveMarketKey(record,index)
    local p=record.packed
    if not p then return record.market[index].key end
    local s=p.market
    local column=keyColumns[s]
    if not column then
        for i,field in ipairs(s.columns) do if field=="key" then column=i;break end end
        assert(column,"Missing market item key");keyColumns[s]=column
    end
    local cells=p.schema==3 and blockRows(s,index) or s.rows[index]
    if p.schema~=2 and p.schema~=3 then return p.values[cells[column]] end
    local start=1
    for i=2,column do start=cells:find(";",start,true)+1 end
    local stop=cells:find(";",start,true)
    local localID=tonumber(cells:sub(start+1,stop-1))
    return A.db.archivePool.values[p.values[localID]]
end
function A.ArchiveRow(record, section, index)
    local p = record.packed
    if not p then return (record[section] or {})[index] end
    local s = p[section]; if p.schema==3 and index>s.count then return end
    local cells = p.schema==3 and blockRows(s,index) or s.rows[index]; if not cells then return end
    local row = {}
    if p.schema == 2 or p.schema == 3 then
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
    if record.packed and record.packed.schema == 3 or record.meta.status == "Running" then return end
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
                    local id=p and (p.schema==2 or p.schema==3) and p.values[job.value]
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
            if record.packed and record.packed.schema==3 or record.meta.status=="Running" then A.storageQueued[record]=nil;return end
            job={record=record,db=A.db,original=record.packed,section="market",index=1,intern={},fields={market={},offers={}},
                poolState=poolState(),packed={schema=2,values={},market={columns={},rows={}},offers={columns={},rows={}}}}
            if record.packed and record.packed.schema==2 then
                job.packed=record.packed;job.phase="compress"
            end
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
    if job.phase~="compress" and not indexPool(job.poolState,budget) then return end
    if job.record.packed~=job.original or job.record.meta.status=="Running" then fail(job);return end
    if job.phase=="compress" then
        if not budget() then return end
        A.backgroundWorked=true
        local p=job.packed
        if not job.compressed then
            job.compressed={schema=3,values=p.values,market={columns=p.market.columns,count=#p.market.rows,blocks={}},
                offers={columns=p.offers.columns,count=#p.offers.rows,blocks={}}}
            job.section,job.index="market",1
        end
        local s=job.section;local source=p[s].rows;local target=job.compressed[s]
        if job.index>#source then
            if s=="market" then job.section,job.index="offers",1
            else
                job.record.packed=job.compressed;job.record.market,job.record.offers=nil,nil
                A.storageQueued[job.record],A.storageJob=nil,nil
            end
            return
        end
        local raw=table.concat(source,"\n",job.index,math.min(#source,job.index+BLOCK-1)).."\n"
        local encoded="r"..raw
        if #raw<=16384 then
            local ok,z=pcall(A.Deflate.CompressZlib,A.Deflate,raw,{level=1})
            if not ok or A.Deflate:DecompressZlib(z)~=raw then fail(job);return end
            local printable=A.Deflate:EncodeForPrint(z)
            if A.Deflate:DecodeForPrint(printable)~=z then fail(job);return end
            if #printable<#raw then encoded="z"..printable end
        end
        target.blocks[#target.blocks+1]=encoded;job.index=job.index+BLOCK
        return -- At most one bounded compression block per background slice.
    end
    while budget() do
        A.backgroundWorked=true
        local s,p=job.section,job.packed
        local row=A.ArchiveRow(job.record,s,job.index)
        if not row then
            if s=="market" then job.section,job.index="offers",1
            else
                -- Original stays authoritative until every encoded row passed
                -- an exact field-by-field identity comparison.
                job.phase="compress"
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
            if not ok or not sameValue(row, decoded) then fail(job);return end
            job.index=job.index+1
        end
    end
end
