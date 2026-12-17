local _, A = ...
local roles = {ah="value", de="value", muted="muted", missing="warning"}
-- Read the specific stack represented by the tooltip, never total owned stock
-- or the item's maximum stack size. The same readers work with modern getter
-- metadata and classic tooltip setter hooks.
local stackReaders = {
    GetBagItem = function(bag, slot)
        if C_Container and C_Container.GetContainerItemInfo then
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info then return info.hyperlink, info.stackCount end
        elseif GetContainerItemInfo then
            local _, count, _, _, _, _, link = GetContainerItemInfo(bag, slot)
            return link, count
        end
    end,
    GetInventoryItem = function(unit, slot)
        return GetInventoryItemLink(unit, slot), GetInventoryItemCount(unit, slot)
    end,
    GetGuildBankItem = function(tab, slot)
        return GetGuildBankItemLink(tab, slot), select(2, GetGuildBankItemInfo(tab, slot))
    end,
    GetInboxItem = function(index, attachment)
        return GetInboxItemLink(index, attachment or 1), select(4, GetInboxItem(index, attachment or 1))
    end,
    GetSendMailItem = function(index)
        return GetSendMailItemLink(index), select(4, GetSendMailItem(index))
    end,
    GetMerchantItem = function(index)
        local info = C_MerchantFrame and C_MerchantFrame.GetItemInfo and C_MerchantFrame.GetItemInfo(index)
        local count = info and info.stackCount or (GetMerchantItemInfo and select(4, GetMerchantItemInfo(index)))
        return GetMerchantItemLink(index), count
    end,
    GetBuybackItem = function(index)
        return GetBuybackItemLink(index), select(4, GetBuybackItemInfo(index))
    end,
    GetTradePlayerItem = function(index)
        return GetTradePlayerItemLink(index), select(3, GetTradePlayerItemInfo(index))
    end,
    GetTradeTargetItem = function(index)
        return GetTradeTargetItemLink(index), select(3, GetTradeTargetItemInfo(index))
    end,
    GetLootItem = function(slot)
        return GetLootSlotLink(slot), select(3, GetLootSlotInfo(slot))
    end,
    GetLootRollItem = function(id)
        return GetLootRollItemLink(id), select(3, GetLootRollItemInfo(id))
    end,
    GetAuctionItem = function(view, index)
        return GetAuctionItemLink(view, index), select(3, GetAuctionItemInfo(view, index))
    end,
}
local function tooltipSource(getter, args)
    if type(getter) ~= "string" or type(args) ~= "table" then return end
    if getter=="GetHyperlink" or getter=="GetItemByID" then
        if not issecretvalue or not issecretvalue(args[1]) then return args[1] end
        return
    end
    if not stackReaders[getter] then return end
    local ok, link, count = pcall(stackReaders[getter], unpack(args))
    if not ok or (issecretvalue and issecretvalue(link)) or type(link) ~= "string" then return end
    return link,A.TooltipQuantity(count)
end
function A.AppendValueTooltip(tooltip, row)
    if not A.db or not A.Option("tooltips") or not tooltip or not row or not row.key then return end
    if A.Market.neutralScope then return A.WithFactionPrices(A.AppendValueTooltip,tooltip,row) end
    -- A nested result preview belongs to the same pattern tooltip.
    if tooltip.faRecipeOutput==row.key.itemID and tooltip.faValueSignature then return end
    local signature = A.Key(row.key)
    local repeated = tooltip.faValueSignature == signature
    local quantity = A.TooltipQuantity(row.quantity)
    -- Classic setters and addon rows can provide the quantity after the generic
    -- item callback. Add only the missing stack lines, without a second header.
    if repeated and not tooltip.faValueNoItem and (tooltip.faValueQuantity or not quantity or quantity <= 1) then return end
    row.item = row.item or A.ReadItem(row.link, row.key.itemID)
    -- AH history is already keyed independently of client item metadata.
    -- DE details can arrive later; cold metadata must not hide saved prices.
    local output=A.Profession:RecipeItemOutput(row.key.itemID)
    if not row.item and not output then
        local history=A.LastAuctionPrice(row.key)
        if not history.unit and not history.starting then return end
    end
    local metadataArrived=repeated and tooltip.faValueNoItem and row.item
    local addStack=quantity and quantity>1 and not tooltip.faValueQuantity
    if repeated and not metadataArrived and not addStack then return end
    if not repeated then
        tooltip.faValueSignature, tooltip.faValueQuantity = signature, nil
        tooltip.faRecipeOutput=output
        tooltip.faProfessionAdded = nil
        tooltip:AddLine(" ")
        tooltip:AddLine("Shadow Wizard Money Gang", .30, .85, 1)
    end
    for _, line in ipairs(A.EstimateLines(row)) do
        if not repeated or metadataArrived and line[1]:sub(1,3)=="DE " or addStack and line[4] == "stack" then
            local role = roles[line[3]] or "muted"
            tooltip:AddDoubleLine(A.ValueText(line[1],role,true), A.ValueText(line[2],role,true), 1,1,1,1,1,1)
            if line[4] == "stack" then tooltip.faValueQuantity = quantity end
        end
    end
    tooltip.faValueNoItem=not row.item
    if A.Profession then A.Profession:AppendTooltip(tooltip, row) end
    tooltip:Show()
end
function A.InstallTooltips()
    if A.tooltipInstalled then return end
    local function append(tooltip, data, getter, args)
        if not A.db or not A.Option("tooltips") or tooltip.faValueBusy then return end
        if tooltip.IsForbidden and tooltip:IsForbidden() then return end
        if A.Market.neutralScope then return A.WithFactionPrices(append,tooltip,data,getter,args) end
        local info = data and (tooltip.processingInfo or tooltip.info)
        if info then
            if info.excludeLines or info.append then return end
            getter, args = info.getterName, info.getterArgs
        end
        tooltip.faValueBusy = true
        local ok, link = pcall(function() local _, itemLink = tooltip:GetItem(); return itemLink end)
        if not ok then link = nil end
        if issecretvalue and issecretvalue(link) then link = nil end
        local source,count=tooltipSource(getter,args)
        local sourceID=A.ItemID(source)
        local dataID
        if data and (not issecretvalue or not issecretvalue(data.id)) then dataID=data.id end
        local id=A.ItemID(link) or dataID
        -- GetItem may refer to the crafted preview. Only override it when
        -- the originating recipe explicitly maps to that exact product.
        if sourceID and (not id or A.Profession:RecipeItemOutput(sourceID)==id) then
            id,link=sourceID,type(source)=="string" and source or nil
        elseif dataID and A.Profession:RecipeItemOutput(dataID)==id then
            id,link=dataID,nil
        end
        if type(id) == "number" then
            local key, ambiguous = A.KeyForLink(link or id, true)
            if key then
                if count then
                    local sourceKey=A.KeyForLink(source,true)
                    if not sourceKey or A.Key(sourceKey)~=A.Key(key) then count=nil end
                end
                A.AppendValueTooltip(tooltip, {key = key, link = link, ambiguous = ambiguous,
                    quantity = count})
            end
        end
        tooltip.faValueBusy = nil
    end
    local modern = TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType
    if modern then TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, append) end
    local hooked = false
    for _, name in ipairs({"GameTooltip", "ItemRefTooltip", "ShoppingTooltip1", "ShoppingTooltip2"}) do
        local tooltip = _G[name]
        if tooltip and tooltip.HookScript then
            pcall(tooltip.HookScript, tooltip, "OnTooltipCleared", function(self)
                self.faValueSignature, self.faValueQuantity, self.faRecipeOutput = nil, nil, nil
                self.faProfessionAdded = nil
            end)
            if not modern then
                local ok = pcall(tooltip.HookScript, tooltip, "OnTooltipSetItem", append)
                hooked = hooked or ok
                if hooksecurefunc then
                    for getterName in pairs(stackReaders) do
                        local source = getterName
                        local setter = source:gsub("^Get", "Set")
                        if type(tooltip[setter]) == "function" then
                            pcall(hooksecurefunc, tooltip, setter, function(self, ...)
                                append(self, nil, source, {...})
                            end)
                        end
                    end
                end
            end
        end
    end
    A.tooltipInstalled = modern or hooked
end
