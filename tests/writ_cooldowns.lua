local T=...
local A,M,P,F,test,eq,check=T.A,T.M,T.A.Profession,T.scan,T.test,T.eq,T.check
local catalogue,quests,levelAPI,dateAPI,legacy=A.Writs,C_QuestLog,UnitLevel,C_DateAndTime,GetQuestResetTime
local done,level,deadline,apiCalls
local function settle()
    for _=1,1000 do A.BackgroundTick();A.RefreshProfessions();if not P.writJob then return end end
    error('Writ cooldown view did not settle')
end
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.options.conservative=false
    done,level,deadline,apiCalls={[901]=true},32,GetTime()+3605,0
    UnitLevel=function()return level end
    C_QuestLog={IsQuestFlaggedCompleted=function(id)return done[id]==true end,IsOnQuest=function()return false end}
    C_DateAndTime={GetSecondsUntilDailyReset=function()apiCalls=apiCalls+1;return math.max(0,deadline-GetTime())end};GetQuestResetTime=nil
    A.Writs={
        {id=501,quest=901,itemID=101,name='Completed Potion',quantity=1,rep=75,minLevel=10,profession='Alchemy',tier='Journeyman'},
        {id=502,quest=902,itemID=102,name='Locked Potion',quantity=1,rep=125,minLevel=99,profession='Alchemy',tier='Expert'},
        {id=503,quest=903,itemID=103,name='Available Potion',quantity=1,rep=200,minLevel=10,profession='Alchemy',tier='Artisan'}}
    for _,id in ipairs({501,502,503,101,102,103})do T.setupItem(id,1,7,1);M:Remember(T.key(id),'Item '..id,100,20)end
    A.OpenProfessions('Writs');settle();return A.professionPanel
end
local function locked(v)
    v.options.scripts.OnClick();T.choose('Show completed / locked writs');settle();return v
end
local function select(v,id)for _,r in ipairs(v.data)do if r.writ.id==id then v.selected=r;A.RefreshProfessions();return r end end;error('Missing writ')end
test('completed and locked writs are exclusive to their own view through the Options toggle',function()
    local v=reset();eq(#v.data,1);eq(v.data[1].writ.id,503);check(not v.writCooldown:IsShown())
    locked(v);eq(#v.data,2);for _,r in ipairs(v.data)do check(not r.eligible and r.writ.id~=503)end
    eq(v.batchHeading:GetText(),'Available in');check(v.count:GetText():find('completed / locked',1,true))
    select(v,501);check(not v.writBuy.check.enabled and not v.writBuy.buy.enabled)
    v.options.scripts.OnClick();T.choose('Only available today');settle();eq(#v.data,1);eq(v.data[1].writ.id,503)
    eq(v.batchHeading:GetText(),'Status');check(not v.writCooldown:IsShown());eq(#T.calls(),0)
end)
test('writ countdowns tick without rebuilding cached prices or querying the auction house',function()
    local v=locked(reset());select(v,501);local rows=v.data;local quote=P.WritQuote;local n=0
    P.WritQuote=function(...)n=n+1;return quote(...)end
    eq(apiCalls,1);check(v.writCooldown:GetText():find('1:00:05',1,true))
    for _=1,5 do T.advance(1);A.WritCountdownTick()end
    eq(v.data,rows);eq(n,0);eq(apiCalls,1);eq(#T.calls(),0)
    check(v.writCooldown:GetText():find('1:00:00',1,true));check(v.writBuy.prices.status:GetText():find('1:00:00',1,true))
    for _,b in ipairs(v.rows)do if b.data and b.data.done then eq(T.plain(b.batch:GetText()),'1:00:00')end end
    P.WritQuote=quote
end)
test('writ timers use legacy reset fallback and reject invalid startup values without inventing a reset',function()
    local v=locked(reset());local values={-1,0/0,math.huge,time(),'3600'}
    for _,value in ipairs(values)do
        C_DateAndTime={GetSecondsUntilDailyReset=function()return value end};GetQuestResetTime=function()return 125 end;P.writReset=nil
        eq(P:WritResetSeconds(),125)
        GetQuestResetTime=function()return time()end;P.writReset=nil;eq(P:WritResetSeconds(),nil)
    end
    C_DateAndTime={GetSecondsUntilDailyReset=function()error('Unavailable')end};GetQuestResetTime=nil;P.writReset=nil
    A.WritCountdownTick();check(v.writCooldown:GetText():find('Reset unknown',1,true));eq(#T.calls(),0)
end)
test('daily reset moves completed writs back to available while level locks stay excluded',function()
    local v=locked(reset());done[901]=false;T.event('DAILY_QUESTS_RESET');A.RefreshProfessions();settle()
    eq(#v.data,1);eq(v.data[1].writ.id,502)
    v.options.scripts.OnClick();T.choose('Only available today');settle();eq(#v.data,2)
    for _,r in ipairs(v.data)do check(r.eligible and r.writ.id~=502)end
    eq(#T.calls(),0)
end)
test('a reset boundary refreshes completion even when the reset event has not arrived',function()
    local v=reset();deadline=GetTime()+2;P.writReset=nil;A.WritCountdownTick();local revision=A.writQuestRevision
    T.advance(3);done[901]=false;deadline=GetTime()+86400;A.WritCountdownTick()
    check(A.writQuestRevision>revision);A.RefreshProfessions();settle();eq(#v.data,2)
    locked(v);eq(#v.data,1);eq(v.data[1].writ.id,502);eq(#T.calls(),0)
end)
test('timer expiry alone never overrides the servers completed flag',function()
    local v=locked(reset());deadline=GetTime()+2;P.writReset=nil;A.WritCountdownTick();T.advance(3);A.WritCountdownTick();A.RefreshProfessions();settle()
    eq(#v.data,2);select(v,501);check(v.writBuy.prices.status:GetText():find('Waiting for the server',1,true))
    check(v.writCooldown:GetText():find('Resetting...',1,true));check(not v.writBuy.check.enabled)
    v.options.scripts.OnClick();T.choose('Only available today');settle();eq(#v.data,1);eq(v.data[1].writ.id,503)
    eq(#T.calls(),0)
end)
test('level locks show a level requirement rather than a misleading daily countdown',function()
    local v=locked(reset());select(v,502)
    check(v.writBuy.prices.status:GetText():find('level 99',1,true));check(v.writBuy.prices.status:GetText():find('does not unlock',1,true))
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
test('writ countdowns pause offscreen and never write an assumed cooldown into saved data',function()
    local v=locked(reset());local before=apiCalls;A.OpenProfessions('Recipes');check(not v.writCooldown:IsShown())
    T.advance(31);for _=1,20 do A.WritCountdownTick()end;eq(apiCalls,before)
    A.OpenProfessions('Writs');settle();check(apiCalls>before);check(v.writCooldown:IsShown())
    eq(P:State().writReset,nil);eq(#T.calls(),0)
end)
A.Writs,C_QuestLog,UnitLevel,C_DateAndTime,GetQuestResetTime=catalogue,quests,levelAPI,dateAPI,legacy
T.reset()
