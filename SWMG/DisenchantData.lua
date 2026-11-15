local _, A = ...

-- Classic baseline, NOT a verified Forever loot table. Values are expected
-- quantities per disenchant; chance is the probability of that material outcome.
-- Use Overrides.lua for observed Forever exceptions.
A.Materials = {
    [10940] = "Strange Dust", [11083] = "Soul Dust",
    [11137] = "Vision Dust", [11176] = "Dream Dust", [16204] = "Illusion Dust",
    [10938] = "Lesser Magic Essence", [10939] = "Greater Magic Essence",
    [10998] = "Lesser Astral Essence", [11082] = "Greater Astral Essence",
    [11134] = "Lesser Mystic Essence", [11135] = "Greater Mystic Essence",
    [11174] = "Lesser Nether Essence", [11175] = "Greater Nether Essence",
    [16202] = "Lesser Eternal Essence", [16203] = "Greater Eternal Essence",
    [10978] = "Small Glimmering Shard", [11084] = "Large Glimmering Shard",
    [11138] = "Small Glowing Shard", [11139] = "Large Glowing Shard",
    [11177] = "Small Radiant Shard", [11178] = "Large Radiant Shard",
    [14343] = "Small Brilliant Shard", [14344] = "Large Brilliant Shard",
    [20725] = "Nexus Crystal",
}

-- upper iLvl, dust ID, mean dust, armor essence, weapon essence, mean essence,
-- shard ID, armor dust chance, armor essence chance, shard chance.
local greens = {
    {15, 10940, 1.5, 10938, 10938, 1.5, nil,   .80, .20, 0},
    {20, 10940, 2.5, 10939, 10939, 1.5, 10978, .75, .20, .05},
    {25, 10940, 5.0, 10998, 10939, 1.5, 10978, .75, .15, .10},
    {30, 11083, 1.5, 11082, 10939, 1.5, 11084, .75, .20, .05},
    {35, 11083, 3.5, 11134, 11134, 1.5, 11138, .75, .20, .05},
    {40, 11137, 1.5, 11135, 11135, 1.5, 11139, .75, .20, .05},
    {45, 11137, 3.5, 11174, 11174, 1.5, 11177, .80, .15, .05},
    {50, 11176, 1.5, 11175, 11175, 1.5, 11178, .75, .20, .05},
    {55, 11176, 3.5, 16202, 16202, 1.5, 14343, .75, .20, .05},
    {60, 16204, 1.5, 16203, 16203, 1.5, 14344, .75, .20, .05},
    {65, 16204, 3.5, 16203, 16203, 2.5, 14344, .75, .20, .05},
}
local rare = {
    {25, 10978}, {30, 11084}, {35, 11138}, {40, 11139},
    {45, 11177}, {50, 11178}, {55, 14343}, {80, 14344},
}
local slots = {
    INVTYPE_HEAD = true, INVTYPE_NECK = true, INVTYPE_SHOULDER = true,
    INVTYPE_CHEST = true, INVTYPE_ROBE = true, INVTYPE_WAIST = true,
    INVTYPE_LEGS = true, INVTYPE_FEET = true, INVTYPE_WRIST = true,
    INVTYPE_HAND = true, INVTYPE_FINGER = true, INVTYPE_TRINKET = true,
    INVTYPE_CLOAK = true, INVTYPE_WEAPON = true, INVTYPE_2HWEAPON = true,
    INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true,
    INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true, INVTYPE_RANGED = true,
    INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true,
}

function A.GetBaseYields(item)
    if A.ExcludedItems[item.id] then return nil, "excluded" end
    if A.ItemYields[item.id] then return A.ItemYields[item.id], "Custom yield" end
    if not slots[item.equipLoc] or (item.classID ~= 2 and item.classID ~= 4)
        or (item.expansionID or 0) ~= 0
        or (item.classID == 2 and item.subclassID == 20)
        or (item.classID == 4 and item.subclassID == 5) then
        return nil, "unsupported"
    end
    local level = item.level
    if not level or level < 5 then return nil, "unsupported" end
    if item.quality == 2 and level <= 65 then
        for _, b in ipairs(greens) do
            if level <= b[1] then
                local weapon = item.classID == 2
                local result = {
                    {id = b[2], expected = b[3] * (weapon and b[9] or b[8]), chance = weapon and b[9] or b[8]},
                    {id = weapon and b[5] or b[4], expected = b[6] * (weapon and b[8] or b[9]), chance = weapon and b[8] or b[9]},
                }
                if b[7] then result[#result + 1] = {id = b[7], expected = b[10], chance = b[10]} end
                return result, "Classic estimate"
            end
        end
    elseif item.quality == 3 and level <= 80 then
        for _, b in ipairs(rare) do
            if level <= b[1] then
                if level >= 56 then
                    return {{id = b[2], expected = .99, chance = .99}, {id = 20725, expected = .01, chance = .01}}, "Classic estimate"
                end
                return {{id = b[2], expected = 1, chance = 1}}, "Classic estimate"
            end
        end
    elseif item.quality == 4 and level >= 40 and level <= 80 then
        if level <= 45 then return {{id = 11177, expected = 3, chance = 1}}, "Classic estimate" end
        if level <= 50 then return {{id = 11178, expected = 3, chance = 1}}, "Classic estimate" end
        if level <= 55 then return {{id = 14343, expected = 3, chance = 1}}, "Classic estimate" end
        return {{id = 20725, expected = level <= 60 and 1 or 1.5, chance = 1}}, "Classic estimate"
    end
    return nil, "unsupported"
end
