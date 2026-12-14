local T = ...
local A, M, test, eq, check = T.A, T.M, T.test, T.eq, T.check
local key, setup, archive = T.key, T.setupItem, T.archivePrice
local function reset()
    T.reset(); M.history = {}; A.db.history = {[M.scope] = M.history}
    A.linkKeyIndex, A.lastAuctionCache = nil, nil
    setup(2447, 1, 7, 1); setup(101, 2, 4, 10)
end
local function fields(lines)
    local result = {}
    for _, line in ipairs(lines) do result[T.plain(line[1])] = T.plain(line[2]) end
    return result
end
local function tooltip(modern, run)
    local oldTip, oldProcessor, oldInstalled = GameTooltip, TooltipDataProcessor, A.tooltipInstalled
    local tip, callback = T.widget(), nil
    tip.lines = {}
    tip.GetItem = function(self) return 'Item', self.link end
    tip.AddLine = function(self, ...) self.lines[#self.lines + 1] = {...} end
    tip.AddDoubleLine = tip.AddLine
    tip.SetBagItem = function(self) self.scripts.OnTooltipSetItem(self) end
    GameTooltip, A.tooltipInstalled = tip, nil
    Enum.TooltipDataType = {Item = 0}
    TooltipDataProcessor = modern and {AddTooltipPostCall = function(_, fn) callback = fn end} or nil
    A.InstallTooltips()
    local function show(getter, args, link)
        tip.scripts.OnTooltipCleared(tip); tip.lines = {}; tip.link = link or 'item:2447'
        tip.processingInfo = {getterName = getter, getterArgs = args}
        if modern then callback(tip, {id = A.ItemID(tip.link)}) end
        return fields(tip.lines)
    end
    local ok, err = pcall(run, tip, show, callback)
    GameTooltip, TooltipDataProcessor, A.tooltipInstalled = oldTip, oldProcessor, oldInstalled
    T.bag(nil)
    if not ok then error(err) end
end
test('AH stack totals multiply the unrounded saved unit quote without fee deductions', function()
    reset(); archive(1000 / 3, {key = key(2447)})
    local f = fields(A.EstimateLines({key = key(2447), link = 'item:2447', quantity = 3}))
    eq(f['AH last unit price'], A.PlainMoney(1000 / 3)); eq(f['AH last stack price (3)'], A.PlainMoney(1000))
    check(not f['DE estimate / item']); eq(#T.calls(), 0)
end)
test('unknown quantities and one-item hovers keep compact per-item prices', function()
    reset(); archive(1234, {key = key(2447)})
    for _, count in ipairs({1, 0, -1, 1.5, '20', math.huge, 0/0}) do
        local lines = A.EstimateLines({key = key(2447), quantity = count})
        eq(#lines, 2); eq(lines[1][2], A.Money(1234))
    end
    eq(#A.EstimateLines({key = key(2447)}), 2)
end)
test('missing, ambiguous and catalogue quotes never produce fabricated AH stack totals', function()
    reset()
    eq(#A.AuctionTooltipLines({key = key(2447), quantity = 20}), 1)
    archive(nil, {key = key(2447), checked = false, browsePrice = 9000, complete = false})
    local lines = A.AuctionTooltipLines({key = key(2447), quantity = 20})
    eq(#lines, 2); eq(lines[1][1], 'AH catalogue starting price'); eq(lines[1][2], 'From ' .. A.Money(9000))
    archive(1000, {key = key(2447)})
    eq(#A.AuctionTooltipLines({key = key(2447), quantity = 20, ambiguous = true}), 1)
end)
test('AH tooltip shows a fresh catalogue price ahead of an older verified quote',function()
    reset();archive(50100,{key=key(2447)});T.advance(1)
    archive(nil,{key=key(2447),checked=false,browsePrice=4500,complete=true})
    local lines=A.AuctionTooltipLines({key=key(2447),quantity=20})
    eq(lines[1][1],'AH catalogue starting price');eq(lines[1][2],'From '..A.Money(4500));eq(#lines,2)
    T.advance(1);M:Remember(key(2447),'Herb',6000,20)
    lines=A.AuctionTooltipLines({key=key(2447),quantity=20})
    eq(lines[1][1],'AH last unit price');eq(lines[1][2],A.Money(6000));eq(lines[2][2],A.Money(120000))
    eq(#T.calls(),0)
end)
test('modern bag tooltips use the hovered stack and reset for smaller stacks, links and other items', function()
    reset(); archive(1234, {key = key(2447)}); archive(900, {key = key(101)})
    tooltip(true, function(tip, show, callback)
        T.bag({hyperlink = 'item:2447', stackCount = 20})
        local f = show('GetBagItem', {0, 1})
        eq(f['AH last stack price (20)'], A.PlainMoney(24680)); eq(#tip.lines, 5)
        callback(tip, {id = 2447}); eq(#tip.lines, 5)
        T.bag({hyperlink = 'item:2447', stackCount = 5})
        f = show('GetBagItem', {0, 1}); eq(f['AH last stack price (5)'], A.PlainMoney(6170)); check(not f['AH last stack price (20)'])
        f = show('GetHyperlink', {'item:2447'}); eq(#tip.lines, 4); check(not tip.faValueQuantity)
        T.bag({hyperlink = 'item:101', stackCount = 1})
        f = show('GetBagItem', {0, 1}, 'item:101'); eq(#tip.lines, 5); eq(f['AH last unit price'], A.PlainMoney(900))
        check(f['DE estimate / item']); check(not f['DE estimate / stack (20)']); eq(#T.calls(), 0)
    end)
end)
test('modern hover quantity requires matching item identity and readable container data', function()
    reset(); archive(1234, {key = key(2447)})
    tooltip(true, function(tip, show)
        T.bag({hyperlink = 'item:101', stackCount = 20})
        show('GetBagItem', {0, 1}); eq(#tip.lines, 4)
        T.bag(nil); show('GetBagItem', {0, 1}); eq(#tip.lines, 4)
        show('GetUnimplementedItem', {0, 1}); eq(#tip.lines, 4)
    end)
end)
test('inventory and mail tooltips read their specific stack quantity', function()
    reset(); archive(200, {key = key(2447)})
    local oldLink, oldCount, oldMailLink, oldMailInfo = GetInventoryItemLink, GetInventoryItemCount, GetInboxItemLink, GetInboxItem
    GetInventoryItemLink = function(unit, slot) eq(unit, 'player'); eq(slot, 40); return 'item:2447' end
    GetInventoryItemCount = function() return 12 end
    GetInboxItemLink = function(index, attachment) eq(index, 2); eq(attachment, 1); return 'item:2447' end
    GetInboxItem = function() return 'Herb', 2447, 1234, 7 end
    local ok, err = pcall(function()
        tooltip(true, function(tip, show)
            eq(show('GetInventoryItem', {'player', 40})['AH last stack price (12)'], A.PlainMoney(2400))
            eq(show('GetInboxItem', {2})['AH last stack price (7)'], A.PlainMoney(1400))
            eq(#T.calls(), 0)
        end)
    end)
    GetInventoryItemLink, GetInventoryItemCount, GetInboxItemLink, GetInboxItem = oldLink, oldCount, oldMailLink, oldMailInfo
    if not ok then error(err) end
end)
test('legacy bag setter adds AH and DE stack totals after the item event without duplicate sections', function()
    reset(); archive(1000, {key = key(101)})
    tooltip(false, function(tip, show)
        T.bag({hyperlink = 'item:101', stackCount = 3})
        show(nil, nil, 'item:101'); tip:SetBagItem(0, 1)
        local f = fields(tip.lines); eq(#tip.lines, 7)
        eq(f['AH last stack price (3)'], A.PlainMoney(3000))
        local value = A.CompareItem({key = key(101), link = 'item:101'})
        eq(f['DE estimate / stack (3)'], A.PlainMoney(math.floor(value.grossDE * 3 * .95 * .9)))
        tip:SetBagItem(0, 1); eq(#tip.lines, 7)
        T.bag({hyperlink = 'item:101', stackCount = 1})
        show(nil, nil, 'item:101'); tip:SetBagItem(0, 1); eq(#tip.lines, 5)
        eq(#T.calls(), 0)
    end)
end)
test('a pattern and its crafted gear show independent saved AH prices without duplicating a preview', function()
    reset(); A.BuiltinRecipes=T.builtinRecipes
    setup(14513,4,9,1);setup(14152,4,4,62)
    archive(140000,{key=key(14513)})
    local gear=key(14152);gear.itemLevel=62
    archive(830000,{key=gear})
    tooltip(true,function(tip,show,callback)
        local f=show("GetHyperlink",{"item:14513"},"item:14513")
        eq(f["Pattern (AH)"],A.PlainMoney(140000));eq(f["Crafted item (AH)"],A.PlainMoney(830000))
        check(not f["AH last unit price"]);check(not f["DE estimate / item"])
        local count=#tip.lines
        callback(tip,{id=14513});eq(#tip.lines,count)
        tip.link="item:14152";tip.processingInfo=nil
        callback(tip,{id=14152});eq(#tip.lines,count)
        f=show("GetHyperlink",{"item:14152"},"item:14152")
        eq(f["AH last unit price"],A.PlainMoney(830000));check(not f["Pattern (AH)"])
        eq(#T.calls(),0)
    end)
end)
test('bag and hyperlink source identities override the result preview only for a matching plan',function()
    reset();A.BuiltinRecipes=T.builtinRecipes
    archive(10010,{key=key(22389)});archive(90123,{key=key(22383)})
    tooltip(true,function(tip,show,callback)
        T.bag({hyperlink="item:22389",stackCount=3})
        local f=show("GetBagItem",{0,1},"item:22383")
        eq(f["Plans (AH)"],A.PlainMoney(10010));eq(f["Plans stack (3)"],A.PlainMoney(30030))
        eq(f["Crafted item (AH)"],A.PlainMoney(90123))
        f=show("GetHyperlink",{"item:22389"},"item:22383")
        eq(f["Plans (AH)"],A.PlainMoney(10010));check(not f["Plans stack (3)"])
        tip.scripts.OnTooltipCleared(tip);tip.lines={};tip.processingInfo=nil
        callback(tip,{id=22389})
        eq(fields(tip.lines)["Plans (AH)"],A.PlainMoney(10010))
        f=show("GetBagItem",{0,1},"item:2447")
        check(not f["Plans (AH)"]);check(not f["Crafted item (AH)"])
        eq(#T.calls(),0)
    end)
end)
test('a cold scroll with no quote never borrows its product price and legacy stack callbacks do not double it',function()
    reset();A.BuiltinRecipes=T.builtinRecipes
    archive(nil,{key=key(13510),checked=false,browsePrice=43210})
    tooltip(false,function(tip,show)
        T.bag({hyperlink="item:13519",stackCount=2})
        show(nil,nil,"item:13519");tip:SetBagItem(0,1)
        local f=fields(tip.lines)
        eq(f["Recipe (AH)"],"No recorded price")
        eq(f["Crafted item (AH)"],"From "..A.PlainMoney(43210))
        eq(#tip.lines,4);check(not f["Recipe stack (2)"])
        T.advance(2);M:Remember(key(13519),"Recipe",8300,2)
        show(nil,nil,"item:13519");tip:SetBagItem(0,1);tip:SetBagItem(0,1)
        f=fields(tip.lines);eq(f["Recipe (AH)"],A.PlainMoney(8300))
        eq(f["Recipe stack (2)"],A.PlainMoney(16600));eq(#tip.lines,6)
        eq(#T.calls(),0)
    end)
end)
test('missing or ambiguous outputs are not priced as the recipe and services have no product line',function()
    reset()
    A.BuiltinRecipes={Test={{ri=50001,i=50002,rn="Pattern: Test"},{ri=50003,rn="Formula: Service"},
        {ri=50004,i=40001},{ri=50004,i=40002},{ri=50005,i=50005}}}
    archive(12345,{key=key(50001)})
    local f=fields(A.EstimateLines({key=key(50001)}))
    eq(f["Pattern (AH)"],A.PlainMoney(12345));eq(f["Crafted item (AH)"],"No recorded price")
    local a,b=key(50002),key(50002);a.itemLevel=10;b.itemLevel=20
    M:Remember(a,"Gear",1300,1);M:Remember(b,"Gear",2000,1)
    f=fields(A.EstimateLines({key=key(50001)}))
    eq(f["Crafted item (AH)"],"Exact variant not identified")
    for _,id in ipairs({50003,50004,50005}) do check(not A.Profession:RecipeItemOutput(id)) end
    eq(#T.calls(),0)
end)
test('Learn Recipes and Favor row hovers use the actual scroll once even if GetItem returns its output',function()
    reset();A.OpenSuite("Crafting");A.BuiltinRecipes=T.builtinRecipes
    archive(34210,{key=key(14513)});archive(84210,{key=key(14152)})
    local display=A.suite.rows[1]
    local original=display.data
    tooltip(true,function(tip,show)
        tip.SetHyperlink=function(self,link)
            eq(link,"item:14513")
            show("GetHyperlink",{link},"item:14152")
        end
        for _,favor in ipairs({false,true}) do
            display.data={learnItemID=14513,favorMeta=favor,key=key(14152),link="item:14152"}
            display.scripts.OnEnter(display)
            local f=fields(tip.lines)
            eq(f["Pattern (AH)"],A.PlainMoney(34210));eq(f["Crafted item (AH)"],A.PlainMoney(84210))
            eq(#tip.lines,5);eq(tip.faValueSignature,A.Key(key(14513)))
        end
    end)
    display.data=original
end)
test('the compact tooltip index agrees with every bundled scroll with an item output',function()
    reset();A.BuiltinRecipes=T.builtinRecipes
    local count=0
    for _,list in pairs(T.builtinRecipes) do
        for _,raw in ipairs(list) do
            local r=A.Profession:DecodeDERecipe(raw)
            if r and r.i and r.ri and r.i~=r.ri then
                eq(A.Profession:RecipeItemOutput(r.ri),r.i)
                count=count+1
            end
        end
    end
    check(count>1000);eq(#T.calls(),0)
end)
test('disabled tooltips suppress both unit and stack prices', function()
    reset(); archive(1000, {key = key(2447)}); A.options.tooltips = false
    tooltip(true, function(tip, show)
        T.bag({hyperlink = 'item:2447', stackCount = 20})
        show('GetBagItem', {0, 1}); eq(#tip.lines, 0)
    end)
end)
