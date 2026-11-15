local _,A=...
-- WoW compiles SavedVariables as a single Lua function. A large literal table
-- can exceed its constant limit even when the on-disk file is otherwise valid.
-- Save typed data in bounded strings; never evaluate stored text as Lua code.
local CHUNK,MAX_BYTES,MAX_DEPTH=32768,512*1024*1024,128
local function integer(n) return type(n)=="number" and n==math.floor(n) and n>=0 end
function A.EncodeSavedData(db)
    assert(type(db)=="table","Saved database must be a table")
    local chunks,parts,size,total,seen,nextID={},{},0,0,{},0
    local function flush()
        if size>0 then chunks[#chunks+1]=table.concat(parts);parts,size={},0 end
    end
    local function put(text)
        total=total+#text;assert(total<=MAX_BYTES,"Saved database is too large")
        local from=1
        while from<=#text do
            local amount=math.min(CHUNK-size,#text-from+1)
            parts[#parts+1]=text:sub(from,from+amount-1);size=size+amount;from=from+amount
            if size==CHUNK then flush() end
        end
    end
    local function write(value,depth)
        assert(depth<=MAX_DEPTH,"Saved database is too deeply nested")
        local kind=type(value)
        if kind=="string" then put("s"..#value..":");put(value)
        elseif kind=="number" then
            assert(value==value and value~=math.huge and value~=-math.huge,"Invalid saved number")
            put("n"..string.format("%.17g",value)..";")
        elseif kind=="boolean" then put(value and "y" or "n;")
        elseif kind=="table" then
            if seen[value] then put("r"..seen[value]..";");return end
            nextID=nextID+1;seen[value]=nextID;put("t")
            for k,v in pairs(value)do
                assert(type(k)=="string" or type(k)=="number" or type(k)=="boolean","Invalid saved key")
                write(k,depth+1);write(v,depth+1)
            end
            put("e")
        else error("Unsupported saved type: "..kind) end
    end
    write(db,0);flush()
    return {_swmgStorage=1,bytes=total,chunks=chunks}
end
function A.DecodeSavedData(saved)
    if saved==nil then return {} end
    assert(type(saved)=="table","Invalid saved database")
    if saved._swmgStorage==nil then return saved end
    assert(saved._swmgStorage==1,"Unsupported saved database version")
    assert(integer(saved.bytes) and saved.bytes>0 and saved.bytes<=MAX_BYTES,"Invalid saved size")
    assert(type(saved.chunks)=="table","Missing saved chunks")
    local total,count=0,0
    for i,chunk in pairs(saved.chunks)do
        assert(integer(i) and i>=1 and type(chunk)=="string" and #chunk>0 and #chunk<=CHUNK,"Invalid saved chunk")
        total,count=total+#chunk,count+1
    end
    assert(total==saved.bytes and count==#saved.chunks,"Incomplete saved data")
    local text=table.concat(saved.chunks)
    assert(#text==total,"Missing saved chunk")
    local pos,refs=1,{}
    local function numberUntil(delimiter)
        local stop=text:find(delimiter,pos,true)
        assert(stop and stop-pos<=32,"Invalid saved number")
        local token=text:sub(pos,stop-1);pos=stop+1
        return tonumber(token),token
    end
    local function read(depth)
        assert(depth<=MAX_DEPTH,"Saved database is too deeply nested")
        local tag=text:sub(pos,pos);pos=pos+1
        if tag=="s" then
            local length=numberUntil(":")
            assert(integer(length) and length<=#text-pos+1,"Truncated saved string")
            local value=text:sub(pos,pos+length-1);pos=pos+length;return value
        elseif tag=="n" then
            local value,token=numberUntil(";")
            if token=="" then return false end
            assert(value and value==value and value~=math.huge and value~=-math.huge,"Invalid saved number")
            return value
        elseif tag=="y" then return true
        elseif tag=="r" then
            local id=numberUntil(";")
            assert(integer(id) and id>=1 and refs[id],"Invalid saved reference")
            return refs[id]
        elseif tag=="t" then
            local value={};refs[#refs+1]=value
            while text:sub(pos,pos)~="e" do
                assert(pos<=#text,"Unterminated saved table")
                local key=read(depth+1)
                assert(type(key)=="string" or type(key)=="number" or type(key)=="boolean","Invalid saved key")
                assert(value[key]==nil,"Duplicate saved key")
                value[key]=read(depth+1)
            end
            pos=pos+1;return value
        end
        error("Invalid saved token")
    end
    local db=read(0)
    assert(type(db)=="table" and pos==#text+1,"Invalid saved database ending")
    return db
end
function A.RestoreSavedData()
    local ok,db=pcall(A.DecodeSavedData,ForeverDisenchantDB)
    if not ok then
        A.persistenceBlocked=true
        A.Print("Saved data could not be read. SWMG is paused to preserve it; please keep SWMG.lua and its .bak backup.")
        return false
    end
    A.db=db;return true
end
function A.PersistSavedData()
    if A.persistenceBlocked or not A.db then return false end
    local ok,saved=pcall(A.EncodeSavedData,A.db)
    if not ok then
        -- Keep the last readable snapshot rather than replacing it with a
        -- partial payload. Runtime data remains available in A.db.
        A.Print("Could not save the latest SWMG data; the previous saved snapshot was kept.")
        return false
    end
    ForeverDisenchantDB=saved;return true
end
