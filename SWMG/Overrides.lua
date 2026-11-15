local _, A = ...

-- Add Forever-specific item yields here. Expected = probability * mean quantity.
-- An override asserts that the item CAN be disenchanted. It replaces the entire
-- baseline for that item ID (including all its suffixes). Do not use this for
-- items whose suffixes have different yields. Reload the UI after editing.
A.ItemYields = {
    -- [123456] = {
    --     {id = 10940, expected = 1.125}, -- 75% chance of 1-2 dust
    --     {id = 10938, expected = 0.300}, -- 20% chance of 1-2 essence
    --     {id = 10978, expected = 0.050}, -- 5% chance of 1 shard
    -- },
}

A.ExcludedItems = {
    -- Enchanting-crafted wands are not assumed disenchantable.
    [11287] = true, [11288] = true, [11289] = true, [11290] = true,
    -- [123456] = true,
}
