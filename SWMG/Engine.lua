local _, A = ...

A.Defaults = {minProfit = 2500, minROI = 10, haircut = 10, cut = 5, maxBuyout = 0}

function A.Key(key)
    return (key.itemID or 0) .. ":" .. (key.itemLevel or 0) .. ":" ..
        (key.itemSuffix or 0) .. ":" .. (key.battlePetSpeciesID or 0)
end

function A.ReadItem(link, id, deferRequest)
    local name, itemLink, quality, level, requiredLevel, _, _, maxStack, equipLoc, icon, vendor,
        classID, subclassID, bindType, expansionID = C_Item.GetItemInfo(link or id)
    if not name then
        if not deferRequest then A.RequestItemData(id) end
        return nil
    end
    return {id = id, link = link or itemLink, name = name, quality = quality,
        level = level, requiredLevel = requiredLevel, equipLoc = equipLoc, icon = icon, vendor = vendor or 0,
        classID = classID, subclassID = subclassID, bindType = bindType,
        expansionID = expansionID, maxStack = maxStack}
end

function A.MaterialSet()
    local result = {}
    for id in pairs(A.Materials) do result[id] = true end
    for _, yields in pairs(A.ItemYields) do
        for _, output in ipairs(yields) do result[output.id] = true end
    end
    return result
end

function A.AddPrice(prices, id, unitPrice, quantity)
    if not unitPrice or unitPrice <= 0 or not quantity or quantity <= 0 then return end
    local entry = prices[id]
    if not entry then
        prices[id] = {price = unitPrice, quantity = quantity}
    else
        entry.price = math.min(entry.price, unitPrice)
        entry.quantity = entry.quantity + quantity
    end
end

function A.Value(item, prices, caps, strictHistory)
    local yields, source = A.GetYields(item)
    if not yields then return nil, source end
    local gross, breakdown, historyPending = 0, {}, false
    for _, output in ipairs(yields) do
        local price = prices[output.id] and prices[output.id].price
        -- A cap can lower a fresh price; it never supplies an absent price.
        if not price or price <= 0 then return nil, "unpriced" end
        local marketPrice = price
        if A.ConservativePrice then
            local pending;price,pending=A.ConservativePrice(output.id,price,not strictHistory)
            historyPending=historyPending or pending
        end
        if not price then return nil, "history-loading" end
        if caps and caps[output.id] then price = math.min(price, caps[output.id]) end
        gross = gross + output.expected * price
        -- Expected quantity alone cannot establish a drop probability. Old
        -- custom overrides remain valid, with an explicitly unknown chance.
        local chance = output.chance
        if type(chance) ~= "number" or chance ~= chance or chance <= 0 or chance > 1
            or chance > output.expected + .000000001 then chance = nil end
        breakdown[#breakdown + 1] = {id = output.id, expected = output.expected, price = price,
            marketPrice = marketPrice, capped = price < marketPrice, chance = chance,
            average = chance and output.expected / chance or nil, value = output.expected * price}
    end
    return gross, source, breakdown, historyPending
end

-- Keep percentages in the numerator until the final divide. For example,
-- floor(90 * (1 - 30/100)) can otherwise lose one copper. Only apply a
-- buffer where requested. Settled invoices always use the actual fee.
function A.AdjustedValue(gross,cut,buffer)
    if not buffer or buffer==0 then return gross*(100-cut)/100 end
    return gross*(100-cut)*(100-buffer)/10000
end
function A.NetProceeds(gross,cut,buffer)
    return math.floor(A.AdjustedValue(gross,cut,buffer))
end

function A.Evaluate(listing, prices, settings, caps, values)
    if not listing.buyout or listing.buyout <= 0 or not listing.quantity
        or listing.quantity < 1 or listing.owned then return nil, "not-buyable" end
    listing.item.key = listing.key
    local item, token, cached = listing.item
    if values then
        token = table.concat({A.Key(listing.key), item.id, item.level or 0, item.quality or 0,
            item.classID or 0, item.subclassID or 0, item.equipLoc or "", item.expansionID or 0}, ":")
        cached = values[token]
    end
    local gross, source, breakdown, historyPending
    if cached then gross, source, breakdown, historyPending = cached[1], cached[2], cached[3], cached[4]
    else
        gross, source, breakdown, historyPending = A.Value(item, prices, caps)
        if values then values[token] = {gross, source, breakdown, historyPending} end
    end
    if not gross then return nil, source end
    local grossTotal = gross * listing.quantity
    local afterFee = A.AdjustedValue(grossTotal,settings.cut)
    local unroundedNet = A.AdjustedValue(grossTotal,settings.cut,settings.haircut)
    local net = math.floor(unroundedNet)
    local profit = net - listing.buyout
    return {item = listing.item, key = listing.key, auctionID = listing.auctionID,
        quantity = listing.quantity, buyout = listing.buyout, gross = gross * listing.quantity,
        net = net, profit = profit, roi = profit / listing.buyout * 100,
        source = source, breakdown = breakdown, historyPending=historyPending, seenAt = listing.seenAt, snapshotOnly = listing.snapshotOnly,
        ownershipUnknown = listing.ownershipUnknown, savedEstimate = listing.savedEstimate, cut = settings.cut, haircut = settings.haircut,
        fee = grossTotal - afterFee, buffer = afterFee - unroundedNet, rounding = unroundedNet - net}
end

function A.Passes(row, settings)
    return row.profit > 0 and row.profit >= settings.minProfit
        and row.roi >= settings.minROI
        and (settings.maxBuyout == 0 or row.buyout <= settings.maxBuyout)
end

function A.DERowOrder(field)
    field = field or "profit"
    return function(a, b)
        if a[field] ~= b[field] then return a[field] > b[field] end
        if a.buyout ~= b.buyout then return a.buyout < b.buyout end
        return (a.auctionID or 0) < (b.auctionID or 0)
    end
end
function A.SortRows(rows, field)
    table.sort(rows, A.DERowOrder(field))
end

function A.PlainMoney(copper)
    copper = math.floor((copper or 0) + .5)
    local sign = copper < 0 and "-" or ""
    copper = math.abs(copper)
    local gold = math.floor(copper / 10000)
    local silver = math.floor(copper / 100) % 100
    local small = copper % 100
    if gold > 0 then return string.format("%s%dg %02ds %02dc", sign, gold, silver, small) end
    return string.format("%s%ds %02dc", sign, silver, small)
end


-- Denomination colors are shared by displays and editable coin fields.
A.CoinColors={g="e2bd68",s="c2c7d0",c="c58c63"}
local coinRGB={}
for unit,hex in pairs(A.CoinColors)do
    coinRGB[unit]={tonumber(hex:sub(1,2),16)/255,tonumber(hex:sub(3,4),16)/255,tonumber(hex:sub(5,6),16)/255,1}
end
function A.CoinRGB(unit)return unpack(coinRGB[unit])end
-- Only pass formatted currency, never arbitrary status text (seconds use s too).
function A.ColorMoney(text)
    return (text:gsub("(%d+%.?%d*)([gsc])",function(amount,unit)
        return "|cff"..A.CoinColors[unit]..amount..unit.."|r"
    end))
end
function A.Money(copper)return A.ColorMoney(A.PlainMoney(copper))end
function A.UnitAskText(copper)
    if not copper then return "--" end
    if copper > 0 and copper < 1 then return A.ColorMoney("<1c") end
    return A.Money(copper)
end
