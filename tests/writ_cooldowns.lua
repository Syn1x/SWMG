local T=...
local A,M,P,F,test,eq,check=T.A,T.M,T.A.Profession,T.scan,T.test,T.eq,T.check
local catalogue,quests,levelAPI,dateAPI,legacy=A.Writs,C_QuestLog,UnitLevel,C_DateAndTime,GetQuestResetTime
local done,level,apiCalls
local function settle()
    for _=1,1000 do A.BackgroundTick();A.RefreshProfessions();if not P.writJob then return end end
    error('Writ cooldown view did not settle')
end
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.options.conservative=false
    done,level,apiCalls={[901]=true},32,0
    UnitLevel=function()return level end
    C_QuestLog={IsQuestFlaggedCompleted=function(id)return done[id]==true end,IsOnQuest=function()return false end}
    C_DateAndTime={GetSecondsUntilDailyReset=function()apiCalls=apiCalls+1;return 3600 end};GetQuestResetTime=nil
    A.Writs={
        {id=501,quest=901,itemID=101,name='Completed Potion',quantity=1,rep=175,minLevel=10,profession='Alchemy',tier='Journeyman'},
        {id=502,quest=902,itemID=102,name='Locked Potion',quantity=1,rep=225,minLevel=99,profession='Alchemy',tier='Expert'},
        {id=503,quest=903,itemID=103,name='Available Potion',quantity=1,rep=300,minLevel=10,profession='Alchemy',tier='Artisan'}}
    for _,id in ipairs({501,502,503,101,102,103})do T.setupItem(id,1,7,1);M:Remember(T.key(id),'Item '..id,100,20)end
    A.OpenProfessions('Writs');settle();return A.professionPanel
end
local function locked(v)
    v.options.scripts.OnClick();T.choose('Show completed / locked writs');settle();return v
end
local function select(v,id)for _,r in ipairs(v.data)do if r.writ.id==id then v.selected=r;A.RefreshProfessions();return r end end;error('Missing writ')end
test('completed and locked writs are exclusive to their own view through the Options toggle',function()
    local v=reset();eq(#v.data,1);eq(v.data[1].writ.id,503)
    locked(v);eq(#v.data,2);for _,r in ipairs(v.data)do check(not r.eligible and r.writ.id~=503)end
    eq(v.batchHeading:GetText(),'Status');check(v.count:GetText():find('completed / locked',1,true))
    select(v,501);check(not v.writBuy.check.enabled and not v.writBuy.buy.enabled)
    check(v.writBuy.prices.status:GetText():find('Already completed on this character',1,true))
    v.options.scripts.OnClick();T.choose('Only available writs');settle();eq(#v.data,1);eq(v.data[1].writ.id,503)
    eq(#T.calls(),0)
end)
test('daily resets do not unlock one-time writs or trigger price work',function()
    local v=locked(reset());local rows=v.data
    T.event('DAILY_QUESTS_RESET');A.RefreshProfessions();settle();eq(v.data,rows)
    T.advance(86401);A.RefreshProfessions();settle();eq(#v.data,2);eq(apiCalls,0)
    select(v,501);check(not v.writBuy.buy.enabled)
    eq(#T.calls(),0)
end)
test('level locks show a level requirement rather than a misleading daily countdown',function()
    local v=locked(reset());select(v,502)
    check(v.writBuy.prices.status:GetText():find('level 99',1,true))
    for _,b in ipairs(v.rows)do if b.data and b.data.writ.id==502 then eq(T.plain(b.batch:GetText()),'Lvl 99')end end
    level=99;T.event('PLAYER_LEVEL_UP',99);A.RefreshProfessions();settle();eq(#v.data,1);eq(v.data[1].writ.id,501)
    eq(#T.calls(),0)
end)
test('newly completed writs cannot linger in a reused available cache or a prepared purchase',function()
    local v=reset();local row=select(v,503);check(P:WritPurchaseRecipe(row))
    done[903]=true;T.event('QUEST_TURNED_IN',903);A.RefreshProfessions()
    eq(#v.data,0);eq(P:WritPurchaseRecipe(row),nil);settle();eq(#v.data,0)
    locked(v);eq(#v.data,3);eq(#T.calls(),0)
end)
test('an observed turn-in survives a missing client flag and is scoped to the character',function()
    local v=reset();local row=select(v,503);local state=P:State()
    T.event('QUEST_TURNED_IN',999);eq(state.completedWrits[999],nil)
    T.event('QUEST_TURNED_IN',903);eq(state.completedWrits[903],true)
    C_QuestLog.IsQuestFlaggedCompleted=nil
    A.RefreshProfessions();settle();eq(#v.data,0);eq(P:WritPurchaseRecipe(row),nil)
    local original=M.scope
    M.scope=original.."-other";check(P:WritPurchaseRecipe(row));eq(P:State().completedWrits,nil)
    M.scope=original;eq(P:WritPurchaseRecipe(row),nil);eq(P:State(),state)
end)
A.Writs,C_QuestLog,UnitLevel,C_DateAndTime,GetQuestResetTime=catalogue,quests,levelAPI,dateAPI,legacy
T.reset()
