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
test('disabled tooltips suppress both unit and stack prices', function()
    reset(); archive(1000, {key = key(2447)}); A.options.tooltips = false
    tooltip(true, function(tip, show)
        T.bag({hyperlink = 'item:2447', stackCount = 20})
        show('GetBagItem', {0, 1}); eq(#tip.lines, 0)
    end)
end)
