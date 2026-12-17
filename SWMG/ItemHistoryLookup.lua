local _, A = ...
local BLOCK = 1024

-- Three printable bytes per archived row. The fingerprint is only a locator:
-- always compare the complete item key, including suffix, level and pet species.
local function fingerprint(key,byBase)
    local n=(key.itemID or 0)*8191+(key.itemSuffix or 0)*131
    if not byBase then n=n+(key.itemLevel or 0)*313+(key.battlePetSpeciesID or 0)*17 end
    n=n%262144
    return string.char(35+math.floor(n/4096),35+math.floor(n/64)%64,35+n%64)
end
function A.AppendHistoryLocator(builder,key)
    if not builder then builder={parts={},blocks={},count=0} end
    local parts=builder.parts
    parts[#parts+1]=fingerprint(key,true)
    builder.count=builder.count+1
    if #parts==BLOCK then
        builder.blocks[#builder.blocks+1]=table.concat(parts)
        builder.parts={}
    end
    return builder
end
function A.PublishHistoryLocator(record,builder)
    if not builder or builder.count~=A.ArchiveCount(record,"market") then return end
    if #builder.parts>0 then builder.blocks[#builder.blocks+1]=table.concat(builder.parts) end
    record.itemLocator={count=builder.count,blocks=builder.blocks,byBase=true}
end
-- A nil token requests all exact variants with this item ID and suffix.
function A.LocateHistoryRows(record,key,token,visit,firstBlock,maxBlocks)
    local function match(row,i)
        local k=row and row.key
        if k and k.itemID==key.itemID and (k.itemSuffix or 0)==(key.itemSuffix or 0) and (not token or A.Key(k)==token) then visit(row,i) end
    end
    local count=A.ArchiveCount(record,"market")
    if count<=8 then
        for i=1,count do
            match(A.ArchiveRow(record,"market",i),i)
        end
        return true
    end
    local map=record.itemLocator
    if not map or map.count~=count or #map.blocks~=math.ceil(count/BLOCK) then return false end
    if not token and not map.byBase then return false end
    local needle=fingerprint(key,map.byBase)
    firstBlock=firstBlock or 1
    local lastBlock=maxBlocks and math.min(#map.blocks,firstBlock+maxBlocks-1) or #map.blocks
    for block=firstBlock,lastBlock do
        local bytes=map.blocks[block]
        local pos=1
        while true do
            local at=bytes:find(needle,pos,true)
            if not at then break end
            if (at-1)%3==0 then
                local index=(block-1)*BLOCK+(at-1)/3+1
                match(A.ArchiveRow(record,"market",index),index)
                pos=at+3
            else pos=at+1 end
        end
    end
    return true,lastBlock<#map.blocks and lastBlock+1 or nil
end

local function directoryKey()
    local scope=A.PriceScope()
    return (A.MarketGroup(scope) or scope).."/"..select(4,GetBuildInfo()).."/"..(GetLocale and GetLocale() or "enUS")
end
function A.SavedHistoryNames()
    return A.db.historySearchNames and A.db.historySearchNames[directoryKey()]
end
function A.PublishHistoryNames(names)
    A.db.historySearchNames=A.db.historySearchNames or {}
    A.db.historySearchNames[directoryKey()]=names
end
function A.KeyFromHistoryToken(token)
    local id,level,suffix,pet=token:match("^(%d+):(%d+):(%-?%d+):(%d+)$")
    if id then return {itemID=tonumber(id),itemLevel=tonumber(level),itemSuffix=tonumber(suffix),battlePetSpeciesID=tonumber(pet)} end
end
