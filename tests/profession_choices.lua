local T=...
local A,M,P,test,eq,check=T.A,T.M,T.A.Profession,T.test,T.eq,T.check
local function reset()
    T.reset();T.bag(nil);A.Mailbox.job=nil;P.craftRun,P.importJob=nil,nil
    A.BuiltinRecipes={
        Alchemy={{s=7001,i=101,n='Test elixir',r={{201,1}}}},
        Tailoring={{s=7002,i=102,n='Test vest',q=2,r={{201,2}}}},
        ['First Aid']={{s=7003,i=103,n='Test bandage',r={{201,1}}}},
    }
    P:Changed();A.OpenSuite('Crafting')
    local s=A.FeatureState();s.filters.craftAccess='This character';s.filters.craftProfession='Alchemy'
    s.filters.crafting='no matching recipe';s.filters.craftFavoritesOnly=true
    A.RefreshSuite();return A.suite,s
end
local function choices()
    local out={};check(A.actionMenu)
    for _,r in ipairs(A.actionMenu.rows)do if r:IsShown()then
        check(not out[r:GetText()],'Duplicate profession '..r:GetText());out[r:GetText()]=r
    end end
    return out
end
test('Crafting profession choices stay complete with empty learned and favorite-filtered results',function()
    local f,s=reset();f.craftProfession.scripts.OnClick();local c=choices()
    for _,name in ipairs({'All professions','Alchemy','Tailoring','First Aid'})do check(c[name],'Missing '..name)end
    check(c.Alchemy.entry.selected);eq(s.filters.craftAccess,'This character')
    eq(s.filters.crafting,'no matching recipe');check(s.filters.craftFavoritesOnly);eq(#T.calls(),0)
end)
test('Crafting and First Aid show the same professions and preserve recipe-access filters',function()
    local f,s=reset();f.craftProfession.scripts.OnClick();local before=choices();T.choose('First Aid')
    local v=A.professionPanel;eq(v.page,'First Aid');v.firstAid.profession.scripts.OnClick();local after=choices()
    for name in pairs(before)do check(after[name],'Missing First Aid choice '..name)end
    for name in pairs(after)do check(before[name],'Unexpected First Aid choice '..name)end
    T.choose('Tailoring');eq(f.tab,'Crafting');eq(s.filters.craftProfession,'Tailoring');eq(s.filters.craftAccess,'This character')
    f.craftProfession.scripts.OnClick();check(choices().Alchemy);T.choose('All professions')
    eq(s.filters.craftProfession,nil);eq(s.filters.craftAccess,'This character');eq(#T.calls(),0)
end)
test('opening profession menus never advances recipe analysis or decodes packed recipes',function()
    local f=reset();local craft=A.CraftingRows;local decode=P.DecodeDERecipe
    A.CraftingRows=function()error('Dropdown must not analyze recipes')end
    P.DecodeDERecipe=function()error('Dropdown must not decode recipes')end
    local job=A.craftCatalogueJob;f.craftProfession.scripts.OnClick();check(choices().Tailoring);eq(A.craftCatalogueJob,job)
    A.CloseActionMenu();A.CraftingRows=craft;P.DecodeDERecipe=decode;eq(#T.calls(),0)
end)
test('profession choices retain imported and selected names when the bundled catalogue is unavailable',function()
    local f,s=reset();A.BuiltinRecipes=nil;P:State().professionInfo.Alchemy={rank=225}
    s.filters.craftProfession='Custom crafting';f.craftProfession.scripts.OnClick();local c=choices()
    check(c.Alchemy);check(c['Custom crafting'] and c['Custom crafting'].entry.selected);check(c['First Aid'])
    eq(#T.calls(),0)
end)
test('learning and Favor profession choices remain available while results are preparing',function()
    local f,s=reset();s.filters.craftDiscover=true;s.filters.craftFavor=false
    f.craftProfession.scripts.OnClick();local c=choices();check(c['Choose profession']);check(c.Tailoring)
    A.CloseActionMenu();s.filters.craftFavor=true;s.filters.craftFavorProfession='Tailoring'
    local vendors=A.FavorVendors;A.FavorVendors={Alchemy={Alliance={}},Tailoring={Alliance={}}}
    f.craftProfession.scripts.OnClick();c=choices();check(c.Alchemy);check(c.Tailoring.entry.selected);check(not c['First Aid'])
    A.FavorVendors=vendors;A.CloseActionMenu();eq(#T.calls(),0)
end)
test('profession selection ignores stale clicks during a pending transaction',function()
    local f,s=reset();f.craftProfession.scripts.OnClick();local r=choices().Tailoring;check(r)
    M.pending={state='waiting'};r.scripts.OnClick(r);eq(s.filters.craftProfession,'Alchemy')
    M.pending=nil;A.CloseActionMenu();eq(#T.calls(),0)
end)
A.CloseActionMenu()
