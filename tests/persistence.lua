local T=...
local A,test,eq,check=T.A,T.test,T.eq,T.check
local function equal(a,b)
    if type(a)~="table" then eq(b,a);return end
    check(type(b)=="table")
    for k,v in pairs(a)do equal(v,b[k])end
    for k in pairs(b)do check(a[k]~=nil,"Unexpected field")end
end
local function wrapper(text)return {_swmgStorage=1,bytes=#text,chunks={text}}end
test("price storage retains distinct scopes, nil prices, fractional units and legacy fields",function()
    local points,other={},{}
    for i=1,500 do
        local p={at=1700000000+i,price=i/7,quantity=i,source="List refresh",commodity=i>100,
            marketAt=1700000000,marketScope=i>250 and "neutral" or "main",marketID=2,basis="unit"}
        if i%13==0 then p.price=nil;p.quantity=0 end
        if i==500 then p.dailyRolled=true end
        points[i]=p;other[i]={at=i,quantity=1,price=i,newField="preserved"}
    end
    local db={history={a={item={points=points}},b={item={points=other}}}}
    local compact=A.EncodeSavedData(db)
    eq(compact._swmgStorage,4);eq(db.history.a.item.points,points);eq(#points,500)
    equal(db,A.DecodeSavedData(compact))
    local copy=A.DecodeSavedData(compact)
    copy.history.a.item.points[501]={at=1800000000,price=16,quantity=2}
    equal(copy,A.DecodeSavedData(A.EncodeSavedData(copy)))
    local busted=A.DecodeSavedData({_swmgStorage=3,bytes=compact.bytes,chunks=compact.chunks})
    busted.history.a.item.points.runs[1].rows="invalid;"
    local invalid=A.EncodeSavedData(busted);invalid._swmgStorage=4
    check(not pcall(A.DecodeSavedData,invalid))
end)
test("large live histories compact without deleting observations or touching aliases",function()
    local points={}
    for i=1,3000 do points[i]={at=1700000000+i,price=120,quantity=i,source="List refresh",basis="unit",marketID=6,marketAt=1699000000,marketScope="a"} end
    local data={a={p={points=points}}}
    local compact=A.EncodeSavedData({history=data})
    check(compact.bytes<A.EncodeSavedData({original=data}).bytes*.6)
    equal(data,A.DecodeSavedData(compact).history)
    points[2]=points[1]
    local copy=A.DecodeSavedData(A.EncodeSavedData({history=data})).history.a.p.points
    eq(copy[1],copy[2])
end)
test("persistence round trips all supported values and unknown fields without executing strings",function()
    local db={settings={minimum=0,cut=5},text="]; error('not code'); [\n\000\255",truth=true,lie=false,
        huge=9007199254740991,fraction=1/3,negative=-1/7,empty={},sparse={[2]="two",[95000]="last",[false]="false key"}}
    equal(db,A.DecodeSavedData(A.EncodeSavedData(db)))
end)
test("persistence preserves shared table references",function()
    local child={price=99};local db={first=child,second=child}
    local copy=A.DecodeSavedData(A.EncodeSavedData(db));eq(copy.first,copy.second);eq(copy.first.price,99)
end)
test("packed archive dictionaries round trip boundary IDs, shared references and wider pools",function()
    for _,largest in ipairs({262143,262144,16777216,2147483647}) do
        local values={}
        for i=1,96 do values[i]=(i%2==0) and largest or i end
        local db={ref=values,scanArchive={owner={scans={{packed={schema=3,values=values}}}}}}
        local out=A.EncodeSavedData(db);eq(out._swmgStorage,3)
        for _=1,2 do
            local restored=A.DecodeSavedData(out);equal(db,restored)
            eq(restored.ref,restored.scanArchive.owner.scans[1].packed.values)
            out=A.EncodeSavedData(restored)
        end
    end
    for _,text in ipairs({"v1;4:3###","v2;4:3##$","v1;4:3##!","v1;4:4##$","v1;5:3##$x"}) do
        check(not pcall(A.DecodeSavedData,{_swmgStorage=3,bytes=#text,chunks={text}}),text)
    end
end)
test("persistence retains strings across chunk boundaries",function()
    local db={text=string.rep("abc\000xyz\n",20000)}
    local saved=A.EncodeSavedData(db);check(#saved.chunks>3)
    for _,chunk in ipairs(saved.chunks)do check(#chunk<=32768)end
    equal(db,A.DecodeSavedData(saved))
end)
test("persistence exceeds the Lua literal constant limit without losing any values",function()
    local rows={};local literal={"return {"}
    for i=1,70000 do rows[i]={name="unique_"..i,price=i};literal[#literal+1]=string.format("{name=%q,price=%d},",rows[i].name,i)end
    literal[#literal+1]="}"
    local old=loadstring(table.concat(literal));check(not old,"Fixture must reproduce Lua constant overflow")
    local saved=A.EncodeSavedData({rows=rows});literal={"return {_swmgStorage=2,bytes="..saved.bytes..",chunks={"}
    for _,chunk in ipairs(saved.chunks)do literal[#literal+1]=string.format("%q,",chunk)end
    literal[#literal+1]="}}"
    local load=assert(loadstring(table.concat(literal)));local copy=A.DecodeSavedData(load())
    eq(#copy.rows,70000);for i=1,70000 do eq(copy.rows[i].name,rows[i].name);eq(copy.rows[i].price,i)end
end)
test("persistence accepts existing legacy saves and new installs",function()
    local old={scans={data="retained"}};eq(A.DecodeSavedData(old),old);check(next(A.DecodeSavedData(nil))==nil)
end)
test("persistence rejects truncated missing or oversized chunks",function()
    local db=A.EncodeSavedData({x=string.rep("test",20000)})
    db.chunks[2]=nil;check(not pcall(A.DecodeSavedData,db))
    check(not pcall(A.DecodeSavedData,{_swmgStorage=1,bytes=1,chunks={"xx"}}))
    check(not pcall(A.DecodeSavedData,{_swmgStorage=1,bytes=40000,chunks={string.rep("x",40000)}}))
end)
test("persistence rejects unsupported versions malformed tokens and invalid references",function()
    check(not pcall(A.DecodeSavedData,{_swmgStorage=3,bytes=1,chunks={"t"}}))
    for _,text in ipairs({"t","txe","ts2:xe","ts1:ar4;e","ts1:an1;tail","ts1:an1;s1:an2;e","tnnan;s1:xe","s1:x"})do
        check(not pcall(A.DecodeSavedData,wrapper(text)),text)
    end
end)
test("persistence refuses invalid numbers and executable values before replacing a save",function()
    for _,value in ipairs({math.huge,-math.huge,function()end})do check(not pcall(A.EncodeSavedData,{x=value}))end
    check(not pcall(A.EncodeSavedData,{x=0/0}))
end)
test("persistence bounds recursive data",function()
    local root={};local t=root;for _=1,150 do t.child={};t=t.child end
    check(not pcall(A.EncodeSavedData,root))
    check(not pcall(A.DecodeSavedData,wrapper(string.rep("ts1:x",150).."te"..string.rep("e",150))))
end)
test("unreadable payload pauses addon events and preserves the original saved snapshot",function()
    T.reset();local global,db,print=ForeverDisenchantDB,A.db,A.Print;local messages={}
    local bad=wrapper("tbroken");ForeverDisenchantDB=bad;A.Print=function(s)messages[#messages+1]=s end
    T.event("ADDON_LOADED","SWMG");check(A.persistenceBlocked);eq(ForeverDisenchantDB,bad);eq(A.db,db)
    local calls=#T.calls();T.event("PLAYER_LOGIN");T.event("PLAYER_LOGOUT");A.eventFrame.scripts.OnUpdate(A.eventFrame,1)
    eq(#T.calls(),calls);eq(ForeverDisenchantDB,bad);check(#messages==1)
    A.persistenceBlocked=nil;ForeverDisenchantDB,A.db,A.Print=global,db,print
end)
test("successful logout stores a compact snapshot without replacing runtime references",function()
    T.reset();local global=ForeverDisenchantDB;local db=A.db
    db.customPersistence={price=154,known=true}
    T.event("PLAYER_LOGOUT");eq(ForeverDisenchantDB._swmgStorage,2);eq(A.db,db)
    local copy=A.DecodeSavedData(ForeverDisenchantDB);eq(copy.customPersistence.price,154)
    db.customPersistence=nil;ForeverDisenchantDB=global
end)
test("failed encoding keeps the previous readable snapshot and live data",function()
    T.reset();local global,db,print=ForeverDisenchantDB,A.db,A.Print
    local old=A.EncodeSavedData({old=true});ForeverDisenchantDB=old;A.db={bad=function()end};A.Print=function()end
    check(not A.PersistSavedData());eq(ForeverDisenchantDB,old);check(A.db.bad)
    ForeverDisenchantDB,A.db,A.Print=global,db,print
end)
test("encoded data restores before normal addon initialization",function()
    T.reset();local global,db=ForeverDisenchantDB,A.db
    local copied=A.DecodeSavedData(A.EncodeSavedData(db));copied.persistenceMarker="restored"
    ForeverDisenchantDB=A.EncodeSavedData(copied);T.event("ADDON_LOADED","SWMG")
    eq(A.db.persistenceMarker,"restored");eq(ForeverDisenchantDB._swmgStorage,2);check(A.db.settings)
    A.db=db;ForeverDisenchantDB=global;T.reset()
end)

test("compact persistence validates array and dictionary references and reads legacy version one",function()
    local function compact(text)return {_swmgStorage=2,bytes=#text,chunks={text}}end
    for _,text in ipairs({"a0;","a-1;","a3;n1;","tS3:abce","tq1;n1;e","a1;q0;","a1;r2;"})do
        check(not pcall(A.DecodeSavedData,compact(text)),text)
    end
    local old=A.DecodeSavedData({_swmgStorage=1,bytes=9,chunks={"ts1:xn7;e"}})
    eq(old.x,7)
end)
