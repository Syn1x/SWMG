-- Restore learned recipes without opening or changing the profession UI.
-- Only positive client knowledge can promote a catalogue recipe to learned.
local _,A=...
local P=A.Profession
local function spellID(r)
    return type(r)=="table" and (tonumber(r.spellID) or tonumber(r.id) or tonumber(tostring(r.id):match("enchant:(%d+)")))
end
local function knows(id,info)
    if type(info)=="table" and info.learned==true then return true end
    local api=C_SpellBook or {}
    return P.Call(api.IsSpellKnown,id)==true or P.Call(IsPlayerSpell,id)==true or P.Call(IsSpellKnown,id)==true
end
function P:QueueKnownRecipes(refreshSkills)
    local state=self:State()
    local old=self.knownRecipeSync
    if old and old.state==state and old.scope==A.Market.scope then
        old.refreshSkills=old.refreshSkills or refreshSkills;return
    end
    local now=GetTime()
    self.knownRecipeSync={state=state,scope=A.Market.scope,source=self:DERecipeSource(),
        due=now+.75,deadline=now+30,phase=1,seen={},pass=1,refreshSkills=refreshSkills}
    A.uiRevision=(A.uiRevision or 0)+1
end
local function nextRecipe(job)
    if job.phase<=2 then
        local rows=job.phase==1 and job.state.recipes or job.state.recipeBook
        local k,r=next(rows or {},job.cursor);job.cursor=k
        if k then return spellID(r),r.profession,r end
        job.phase,job.cursor=job.phase+1,nil
        return
    end
    if not job.source then job.finished=true;return end
    if not job.profession then
        job.profession=next(job.source)
        if not job.profession then job.finished=true;return end
    end
    local rows=job.source[job.profession]
    if type(rows)=="table" then
        local k,raw=next(rows,job.cursor);job.cursor=k
        if k then
            local id=type(raw)=="table" and raw.s or type(raw)=="string" and tonumber(raw:match("^(%d+)\t"))
            return id,job.profession,nil,raw
        end
    end
    job.profession,job.cursor=next(job.source,job.profession),nil
    if not job.profession then job.finished=true end
end
local function accept(job,id,profession,stored,raw)
    if not P.Whole(id,1,10000000) or not profession or job.seen[id] then return end
    job.seen[id]=true
    if stored and stored.ownerVerified and (stored.service or stored.key and stored.itemID and stored.reagents and #stored.reagents>0 and not stored.incomplete) then return end
    local api=C_TradeSkillUI or {}
    local info=P.Call(api.GetRecipeInfo,id)
    if not knows(id,info) then return end
    -- Prefer exact client ingredients; otherwise reuse a saved recipe or the
    -- same built-in catalogue already used by unlearned-recipe planning.
    local recipe=type(info)=="table" and info.learned and A.ReadClientRecipe(id,info)
    if not recipe and stored and (stored.service or stored.itemID and stored.key and stored.reagents and #stored.reagents>0 and not stored.incomplete) then
        recipe={};for k,v in pairs(stored)do recipe[k]=v end
    end
    if not recipe and raw then recipe=P:CatalogueRecipe(P:DecodeDERecipe(raw),profession) end
    if not recipe then job.seen[id]=nil;return end
    recipe.profession,recipe.ownerVerified,recipe.learned,recipe.at=profession,true,true,time()
    local identity=P.Call(api.GetProfessionInfoByRecipeID,id)
    local name,professionID=A.CraftProfessionIdentity(identity)
    if name==profession then recipe.professionID=professionID end
    recipe.key=recipe.key or A.BasicKey(recipe.itemID or 0)
    if recipe.itemID then
        recipe.incomplete=recipe.incomplete or not recipe.reagents or #recipe.reagents==0
        job.state.recipes[tostring(recipe.id)]=recipe
    else recipe.service=true end
    P:Observe(recipe,recipe.clientInfo);recipe.clientInfo=nil
    job.changed=true
end
function P:KnownRecipesTick()
    local job=self.knownRecipeSync
    if not job or GetTime()<job.due then return end
    if job.state~=self:State() or job.scope~=A.Market.scope or GetTime()>job.deadline then
        self.knownRecipeSync=nil;A.uiRevision=(A.uiRevision or 0)+1;return
    end
    if self.importJob or self.recipeSync and self.recipeSync.due or not A.CanReadOwnRecipes()
        or InCombatLockdown() then return end
    if job.refreshSkills then A.RefreshCraftingSkills();job.refreshSkills=nil end
    local budget=A.WorkBudget(48,1)
    while not job.finished and budget() do
        local id,profession,stored,raw=nextRecipe(job)
        accept(job,id,profession,stored,raw)
    end
    if job.changed then
        job.changed=nil;A.recipeRevision=(A.recipeRevision or 0)+1;A.craftCache=nil;self:Changed()
    end
    if job.finished then
        if job.pass==1 then
            -- One later pass catches login data which arrived after the first.
            job.pass,job.phase,job.cursor,job.profession,job.finished,job.seen=2,1,nil,nil,nil,{}
            job.due=GetTime()+3
        else self.knownRecipeSync=nil;A.uiRevision=(A.uiRevision or 0)+1 end
    end
end
