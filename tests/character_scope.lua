local T=...
local A,M,eq,check=T.A,T.M,T.eq,T.check
T.test("realm availability reconciles receipts, post links, recipes and distinct scan owners exactly once",function()
    local previous,previousScope,previousHistory,features=A.db,M.scope,M.history,A.features
    local guid="Player-12-ABCD"
    local named="1/Realm/Alliance/"..guid
    local blank="1//Alliance/"..guid
    local alt="1//Alliance/Player-12-ABCDE"
    local other="1/Old/Horde/"..guid
    local incompatible="1/Old/Alliance/"..guid
    local function state(id,price)
        return {interface=16001,ledger={{id=1,at=time(),kind="Purchase",cash=-price}},
            posts={{ledgerID=1,at=time(),price=price}},recipes={[id]={id=id,ownerVerified=true}},
            recipeBook={[id]={id=id}},mailSeen={{at=time()}},nextLedgerID=2}
    end
    local function archive()
        return {migrated=true,nextID=2,scans={{id=1,interface=16001,meta={complete=true,status="Complete",completedAt=time()}}}}
    end
    local db={features={[named]=state("A",4),[blank]=state("B",9),[alt]=state("C",1),[other]=state("D",1),[incompatible]=state("E",1)},
        inventory={[named]={interface=16001,bags={at=2,counts={x=1}}},[blank]={interface=16001,bags={at=7,counts={x=2}}}},
        history={[named]={},[blank]={}},scanArchive={[named]=archive(),[blank]=archive()}}
    db.features[incompatible].interface=999
    A.db=db
    local function resolve(realm)return A.ResolveCharacterScope("1",realm,"Alliance",guid,16001) end
    eq(A.ResolveCharacterScope("1","","Alliance","?",16001),nil)
    M.scope=resolve("");eq(M.scope,named);eq(resolve("Realm"),named)
    local s=db.features[named];eq(#s.ledger,2);eq(#s.posts,2);eq(#s.mailSeen,2)
    check(s.recipes.A and s.recipes.B and s.recipeBook.A and s.recipeBook.B)
    check(db.features[alt] and db.features[other] and db.features[incompatible]);eq(db.features[blank],nil)
    local byID={};for _,e in ipairs(s.ledger) do check(not byID[e.id]);byID[e.id]=e end
    for _,post in ipairs(s.posts) do eq(byID[post.ledgerID].cash,-post.price) end
    eq(db.inventory[named].bags.counts.x,2);eq(db.inventory[blank],nil);eq(db.historyInterfaces[blank],16001)
    check(A.SameMarketScope(blank));check(not A.SameMarketScope(alt))
    eq(db.scanArchive[named].scans[1].id,1);eq(db.scanArchive[blank].scans[1].id,1)
    local again=A.DecodeSavedData(A.EncodeSavedData(db));A.db=again
    eq(resolve(""),named);eq(#again.features[named].ledger,2);eq(again.marketAliases[blank],named)
    A.db={};local provisional=resolve("");check(not provisional:find("//",1,true))
    A.db.features={[provisional]=state("B",1)};eq(resolve("Realm"),named);check(A.db.features[named].recipes.B)
    A.db,M.scope,M.history,A.features=previous,previousScope,previousHistory,features
end)
T.test("login waits for the player GUID before assigning the saved character",function()
    local oldGUID,oldRealm,global=UnitGUID,GetRealmName,ForeverDisenchantDB
    local db,scope,history,features,logged=A.db,M.scope,M.history,A.features,A.walletLoggedIn
    UnitGUID=function()return nil end
    GetRealmName=function()return "" end
    ForeverDisenchantDB={}
    T.event("ADDON_LOADED","SWMG");T.event("PLAYER_LOGIN")
    eq(M.scope,nil);check(A.retryCharacterAt);eq(next(A.db.features or {}),nil)
    T.event("BAG_UPDATE_DELAYED");eq(next(A.db.inventory or {}),nil)
    UnitGUID=function()return "Player-12-ABCD" end
    GetRealmName=function()return "Realm" end
    T.advance(1);A.eventFrame.scripts.OnUpdate(A.eventFrame,.1)
    eq(M.scope,"1/Realm/Alliance/Player-12-ABCD");eq(A.retryCharacterAt,nil)
    eq(next(A.db.features),M.scope);eq(next(A.db.features,M.scope),nil)
    UnitGUID,GetRealmName,ForeverDisenchantDB=oldGUID,oldRealm,global
    A.db,M.scope,M.history,A.features,A.walletLoggedIn=db,scope,history,features,logged
    T.reset()
end)
