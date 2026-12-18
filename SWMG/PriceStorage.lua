local _,A=...
-- Schema 4 wraps the existing bounded, typed serializer. Live quote arrays
-- repeat the same source, scope and scan identifiers thousands of times.
-- Store these once per run and keep every observation in its original order.
local encode,decode=A.EncodeSavedData,A.DecodeSavedData
local fields={at=true,price=true,quantity=true,source=true,basis=true,commodity=true,
    dailyRolled=true,marketID=true,marketAt=true,marketScope=true}
local function copy(t)
    local out={}
    for k,v in pairs(t) do out[k]=v end
    return out
end
local function validNumber(n)
    return type(n)=="number" and n>=0 and n<1e15
end
local function sameSource(a,b)
    return a.marketID==b.marketID and a.marketAt==b.marketAt and a.marketScope==b.marketScope
        and a.source==b.source and a.basis==b.basis and a.commodity==b.commodity
        and a.dailyRolled==b.dailyRolled
end
local function pack(points)
    if type(points)~="table" or #points<8 then return end
    local count=0
    for i in pairs(points) do
        if type(i)~="number" or i<1 or i>#points or i~=math.floor(i) then return end
        count=count+1
    end
    if count~=#points then return end
    local groups,group,rows,seen={},nil,nil,{}
    for i=1,count do
        local p=points[i]
        -- Leave legacy shapes, aliases and unknown extension fields intact.
        if type(p)~="table" or seen[p] or not validNumber(p.at) or not validNumber(p.quantity)
            or p.price~=nil and not validNumber(p.price) then return end
        seen[p]=true
        for field in pairs(p) do if not fields[field] then return end end
        if not group or not sameSource(p,group) then
            if group then group.rows=table.concat(rows) end
            group={source=p.source,basis=p.basis,commodity=p.commodity,dailyRolled=p.dailyRolled,
                marketScope=p.marketScope,marketID=p.marketID,marketAt=p.marketAt}
            groups[#groups+1]=group
            rows={}
        end
        rows[#rows+1]=p.price and string.format("%.17g,%.17g,%.17g;",p.at,p.quantity,p.price)
            or string.format("%.17g,%.17g,;",p.at,p.quantity)
    end
    if #groups>count/2 then return end
    group.rows=table.concat(rows)
    return {runs=groups,count=count}
end
local function expand(points)
    local result={}
    for _,g in ipairs(points.runs) do
        local pos=1
        while pos<=#g.rows do
            local start,stop,a,q,p=g.rows:find("^([^,;]+),([^,;]+),([^,;]*);",pos)
            assert(start==pos and stop,"Damaged price history row")
            local at,quantity,price=tonumber(a),tonumber(q),tonumber(p)
            assert(validNumber(at) and validNumber(quantity) and (p=="" or validNumber(price)),"Invalid saved quote")
            result[#result+1]={at=at,quantity=quantity,price=price,source=g.source,basis=g.basis,
                commodity=g.commodity,dailyRolled=g.dailyRolled,marketScope=g.marketScope,marketID=g.marketID,marketAt=g.marketAt}
            pos=stop+1
        end
    end
    assert(#result==points.count and #result>=8,"Incomplete price history")
    return result
end
function A.EncodeSavedData(db)
    if type(db)~="table" or type(db.history)~="table" then return encode(db) end
    local snapshot
    for scope,history in pairs(db.history) do
        local view
        if type(history)=="table" then
            for key,h in pairs(history) do
                -- An unfamiliar legacy field must never be mistaken for a
                -- format-4 price series when another item is compressed.
                if type(h)=="table" and type(h.points)=="table" and h.points.runs~=nil then return encode(db) end
                local compact=type(h)=="table" and pack(h.points)
                if compact then
                    if not snapshot then snapshot=copy(db);snapshot.history=copy(db.history) end
                    if not view then view=copy(history);snapshot.history[scope]=view end
                    local row=copy(h);row.points=compact;view[key]=row
                end
            end
        end
    end
    local saved=encode(snapshot or db)
    if snapshot then saved._swmgStorage=4 end
    return saved
end
function A.DecodeSavedData(saved)
    if type(saved)~="table" or saved._swmgStorage~=4 then return decode(saved) end
    local db=decode({_swmgStorage=3,bytes=saved.bytes,chunks=saved.chunks})
    for _,history in pairs(db.history) do
        if type(history)=="table" then
            for _,h in pairs(history) do
                if type(h)=="table" and type(h.points)=="table" and h.points.runs then
                    h.points=expand(h.points)
                end
            end
        end
    end
    return db
end
