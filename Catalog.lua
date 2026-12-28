-- Original EasyRestock catalog. IDs describe familiar vendor staples; no
-- third-party addon data/code is included. All buy eligibility, prices and
-- level requirements are read from the current client, never from this list.
local _, ER = ...
local C = {}
ER.Catalog = C

local function set(values)
    local result = {}
    for _, id in ipairs(values) do result[id] = true end
    return result
end

C.food = set({
    -- Bread, meat, fish, cheese and fruit from the original world.
    4540, 4541, 4542, 4544, 4601, 8950,
    117, 2287, 3770, 3771, 4599, 8952,
    787, 4592, 4593, 4594, 21552, 8957,
    2070, 414, 422, 1707, 3927, 8932,
    4536, 4537, 4538, 4539, 4602, 8953,
})
C.water = set({159, 1179, 1205, 1708, 1645, 8766})
C.arrows = set({2512, 2515, 3030, 11285})
C.bullets = set({2516, 2519, 3033, 11284})

-- Explicit class targets (opt-in quantities by default). Level thresholds
-- are cautious suggestions for the original class abilities, not assertions
-- that the spell is learned. The merchant must still sell a usable item.
C.class = {
    MAGE = {
        {id=17031, name="Rune of Teleportation", level=20},
        {id=17032, name="Rune of Portals", level=40},
        {id=17020, name="Arcane Powder", level=56},
    },
    PRIEST = {
        {id=17028, name="Holy Candle", level=48},
        {id=17029, name="Sacred Candle", level=60},
    },
    DRUID = {
        {id=17034, name="Maple Seed", level=20},
        {id=17035, name="Stranglethorn Seed", level=30},
        {id=17036, name="Ashwood Seed", level=40},
        {id=17037, name="Hornbeam Seed", level=50},
        {id=17038, name="Ironwood Seed", level=60},
        {id=17021, name="Wild Berries", level=50},
        {id=17026, name="Wild Thornroot", level=60},
    },
    PALADIN = {
        {id=17033, name="Symbol of Divinity", level=30},
        {id=21177, name="Symbol of Kings", level=60},
    },
    SHAMAN = {{id=17030, name="Ankh", level=30}},
    ROGUE = {
        {id=5140, name="Flash Powder", level=22},
        {id=2928, name="Dust of Decay", level=20},
        {id=2930, name="Essence of Pain", level=20},
        {id=5173, name="Deathweed", level=20},
        {id=8923, name="Essence of Agony", level=20},
        {id=8924, name="Dust of Deterioration", level=20},
        {id=3371, name="Empty Vial", level=20},
        {id=3372, name="Leaded Vial", level=20},
        {id=8925, name="Crystal Vial", level=20},
    },
    WARLOCK = {
        {id=5565, name="Infernal Stone", level=50},
        {id=16583, name="Demonic Figurine", level=60},
    },
}

function C.AmmoCategory(id, classID, subclassID)
    if classID == 6 and subclassID == 2 then return "arrows" end
    if classID == 6 and subclassID == 3 then return "bullets" end
    -- Some client builds do not classify legacy ammunition consistently.
    if classID == 6 and C.arrows[id] then return "arrows" end
    if classID == 6 and C.bullets[id] then return "bullets" end
end

function C.Category(id, classID, subclassID)
    if classID == 0 and C.food[id] then return "food" end
    if classID == 0 and C.water[id] then return "water" end
    return C.AmmoCategory(id, classID, subclassID)
end

function C.Defaults(class)
    return {
        version=1, auto=false, cap=10000, reserve=0, ammoMode="auto", theme="teal",
        targets={food=20, water=(class == "WARRIOR" or class == "ROGUE") and 0 or 20,
            ammo=class == "HUNTER" and 200 or 0},
        reagents={}, custom={},
    }
end

function C.OwnReagent(class, id)
    for _, entry in ipairs(C.class[class] or {}) do
        if entry.id == id then return entry end
    end
end

C.maxTarget = 10000
C.maxCap = 100000000 -- 10,000 gold
C.maxCustom = 30
return C
