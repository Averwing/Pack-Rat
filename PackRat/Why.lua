-- What Judge.lua reads: your talents, the stats on an item, and what it would
-- take the place of.
local _, ns = ...
local Why = {}
ns.Why = Why

---------------------------------------------------------------- your talents
-- Forever has the three trees in one: every talent names the group (tree) it is in.
local mine, second
local function forget() mine, second = nil, nil end
for _, event in ipairs({ "TRAIT_CONFIG_UPDATED", "ACTIVE_COMBAT_CONFIG_CHANGED", "PLAYER_TALENT_UPDATE", "PLAYER_LEVEL_UP",
    "ACTIVE_TALENT_GROUP_CHANGED" }) do
    ns.On(event, forget)
end

local function configID()
    local spec = C_SpecializationInfo
    if spec and spec.GetCombatConfigIDForSpecGroup and spec.GetActiveSpecGroup then
        return spec.GetCombatConfigIDForSpecGroup(spec.GetActiveSpecGroup())
    end
    return C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_ClassTalents.GetActiveConfigID()
end

local function describe(config, node)
    local entry = node.activeEntry and node.activeEntry.entryID or node.entryIDs and node.entryIDs[1]
    local info = entry and C_Traits.GetEntryInfo(config, entry)
    local def = info and info.definitionID and C_Traits.GetDefinitionInfo(info.definitionID)
    if not def then return nil end
    local spell = def.spellID
    local name = def.overrideName or spell and C_Spell.GetSpellName(spell)
    local text = def.overrideDescription or spell and C_Spell.GetSpellDescription(spell)
    if spell and (not text or text == "") and C_Spell.RequestLoadSpellData then C_Spell.RequestLoadSpellData(spell) end
    return name, text
end

local function readTalents(wanted)
    local config = C_Traits and (wanted or configID())
    local info = config and C_Traits.GetConfigInfo(config)
    if not info or not info.treeIDs then return nil end
    local trees, byGroup, taken, total, complete = {}, {}, {}, 0, true
    for _, treeID in ipairs(info.treeIDs) do
        for _, group in ipairs(C_Traits.GetGroupDisplayInfoByTreeID and C_Traits.GetGroupDisplayInfoByTreeID(treeID) or {}) do
            local tree = { name = group.displayName, points = 0 }
            trees[#trees + 1] = tree
            byGroup[group.groupID] = tree
        end
        for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID)) do
            local node = C_Traits.GetNodeInfo(config, nodeID)
            local ranks = node and node.ranksPurchased or 0
            if ranks > 0 then
                total = total + ranks
                for _, group in ipairs(node.groupIDs or {}) do
                    if byGroup[group] then byGroup[group].points = byGroup[group].points + ranks break end
                end
                local name, text = describe(config, node)
                if name and text and text ~= "" then
                    taken[#taken + 1] = { name = name, text = text:lower(), ranks = ranks, max = node.maxRanks or ranks }
                else
                    complete = false
                end
            end
        end
    end
    if #trees == 0 or total == 0 then return nil end
    local best, second, points = 0, 0, {}
    local main
    for i, tree in ipairs(trees) do
        points[i] = tree.points
        if tree.points > best then best, second, main = tree.points, best, i
        elseif tree.points > second then second = tree.points end
    end
    local names = {}
    for i, tree in ipairs(trees) do names[i] = tree.name end
    return { main = best > second and main or nil, name = main and trees[main].name, trees = names,
        points = table.concat(points, "/"), taken = taken }, complete
end

-- The talents of your second build (Dual Specialization), or nil when you have none
-- or the game won't say. Spending points in a second tree is not a second spec.
function Why.Second()
    if second ~= nil then return second or nil end
    local spec = C_SpecializationInfo
    local count = spec and spec.GetNumSpecGroups and spec.GetNumSpecGroups()
        or GetNumSpecGroups and GetNumSpecGroups() or GetNumTalentGroups and GetNumTalentGroups()
    if (tonumber(count) or 1) < 2 or not (spec and spec.GetCombatConfigIDForSpecGroup and spec.GetActiveSpecGroup) then return nil end
    local ok, read = pcall(function()
        local config = spec.GetCombatConfigIDForSpecGroup(3 - spec.GetActiveSpecGroup())
        return config and readTalents(config)
    end)
    second = ok and read or false
    return second or nil
end

local function talents()
    if mine then return mine end
    local ok, read, complete = pcall(readTalents)
    if not ok or not read then return nil end
    if complete then mine = read end
    return read
end
Why.Talents = talents

-- A talent that builds on a stat says so: "Increases your total Stamina by 3%",
-- "damage equal to 30% of your Spirit".
local function buildsOn(text, word)
    for sentence in text:gmatch("[^%.\n]+") do
        local at = sentence:find(word, 1, true)
        if at and sentence:find("your", 1, true) and (sentence:find("increas", 1, true) or sentence:find("%% of your"))
            and not sentence:find("target", 1, true) and not sentence:find("enem", 1, true) and not sentence:find("ignor", 1, true) then
            return true
        end
    end
    return false
end

---------------------------------------------------------------- the stats on an item
local KEYS = {
    ITEM_MOD_STRENGTH_SHORT = "str", ITEM_MOD_AGILITY_SHORT = "agi", ITEM_MOD_STAMINA_SHORT = "sta",
    ITEM_MOD_INTELLECT_SHORT = "int", ITEM_MOD_SPIRIT_SHORT = "spi", RESISTANCE0_NAME = "armor",
    ITEM_MOD_ATTACK_POWER_SHORT = "atkpwr", ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "rgdatkpwr",
    ITEM_MOD_FERAL_ATTACK_POWER_SHORT = "feratkpwr", ITEM_MOD_SPELL_POWER_SHORT = "splpwr",
    ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "spldmg", ITEM_MOD_SPELL_HEALING_DONE_SHORT = "splheal",
    ITEM_MOD_MANA_REGENERATION_SHORT = "manargn", ITEM_MOD_POWER_REGEN0_SHORT = "manargn",
    ITEM_MOD_HEALTH_REGENERATION_SHORT = "healthrgn", ITEM_MOD_BLOCK_VALUE_SHORT = "block",
    ITEM_MOD_DAMAGE_PER_SECOND_SHORT = "dps",
}
local NAMES = { str = "Strength", agi = "Agility", sta = "Stamina", int = "Intellect", spi = "Spirit", armor = "Armor",
    atkpwr = "Attack Power", rgdatkpwr = "Ranged Attack Power", feratkpwr = "Feral Attack Power", splpwr = "Spell Power",
    spldmg = "Spell Damage", splheal = "Healing", manargn = "Mana per 5 sec", healthrgn = "Health per 5 sec",
    block = "Block Value", dps = "weapon DPS", critPct = "Crit", hitPct = "Hit", dodgePct = "Dodge", parryPct = "Parry",
    blockPct = "Block", expPct = "Expertise", defrtng = "Defense" }
local ORDER = { "dps", "str", "agi", "sta", "int", "spi", "armor", "atkpwr", "rgdatkpwr", "feratkpwr", "splpwr", "spldmg",
    "splheal", "critPct", "hitPct", "expPct", "dodgePct", "parryPct", "blockPct", "defrtng", "block", "manargn", "healthrgn" }
-- Percent stats and defense are read from the item's own text.
local PERCENT = { { "critical", "critPct" }, { "dodge", "dodgePct" }, { "parry", "parryPct" }, { "block", "blockPct" },
    { "expertise", "expPct" }, { "chance to hit", "hitPct" }, { "%% hit", "hitPct" } }

local function fromText(link, stats, plain)
    local data = C_TooltipInfo and C_TooltipInfo.GetHyperlink and C_TooltipInfo.GetHyperlink(link)
    local names = {}
    for key, name in pairs(NAMES) do names[name:lower()] = key end
    for _, line in ipairs(data and data.lines or {}) do
        local text = line.leftText
        if text and not ns.Hidden(text) then
            text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):lower()
            -- Not the bonuses of a set, or what it does only now and then.
            if not text:find("set:", 1, true) and not text:find("^%(%d") and not text:find("^use:") and not text:find(" for %d+ sec") then
                local percent = tonumber(text:match("([%d%.]+)%%"))
                if percent then
                    for _, pair in ipairs(PERCENT) do
                        if text:find(pair[1]) then stats[pair[2]] = (stats[pair[2]] or 0) + percent break end
                    end
                elseif text:find("defense", 1, true) and text:match("%d+") then
                    stats.defrtng = (stats.defrtng or 0) + tonumber(text:match("%d+"))
                elseif plain then
                    local n, name = text:match("^%+?(%d+) (.+)$")
                    if n and names[name] then stats[names[name]] = (stats[names[name]] or 0) + tonumber(n) end
                    local dps = text:match("%(([%d%.]+) damage per second%)")
                    if dps then stats.dps = tonumber(dps) end
                end
            end
        end
    end
end

local function statsOf(link)
    local stats, any = {}, false
    local ok, read = pcall(C_Item.GetItemStats or function() end, link)
    for name, value in pairs(ok and type(read) == "table" and read or {}) do
        local key = KEYS[name]
        if key and type(value) == "number" then stats[key] = (stats[key] or 0) + value any = true end
    end
    fromText(link, stats, not any)
    return stats
end

---------------------------------------------------------------- what it replaces
local ONE = { INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_CHEST = 5, INVTYPE_ROBE = 5, INVTYPE_WAIST = 6,
    INVTYPE_LEGS = 7, INVTYPE_FEET = 8, INVTYPE_WRIST = 9, INVTYPE_HAND = 10, INVTYPE_CLOAK = 15, INVTYPE_WEAPONMAINHAND = 16,
    INVTYPE_WEAPON = 16, INVTYPE_WEAPONOFFHAND = 17, INVTYPE_SHIELD = 17, INVTYPE_HOLDABLE = 17, INVTYPE_RANGED = 18, INVTYPE_RANGEDRIGHT = 18 }
local TWO = { INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 } }

local function placeOf(link) return (select(4, C_Item.GetItemInfoInstant(link))) end

-- The links it takes the place of (none for an empty slot), or nil if that is
-- not clear. Second: true when it goes in the off hand.
local function replaces(link, score)
    local place = placeOf(link)
    local main, off = GetInventoryItemLink("player", 16), GetInventoryItemLink("player", 17)
    if place == "INVTYPE_2HWEAPON" then
        return { main, off or nil, n = 2 }
    end
    local pair = TWO[place]
    if place == "INVTYPE_WEAPON" and off and placeOf(off) == "INVTYPE_WEAPON" then pair = { 16, 17 } end
    if pair then
        local a, b = GetInventoryItemLink("player", pair[1]), GetInventoryItemLink("player", pair[2])
        if not a or not b then return {} end
        if a == b then return { a } end
        local scoreA, scoreB = score(a), score(b)
        if scoreA <= scoreB then return { a } end
        return { b }, pair[2] == 17
    end
    local slot = ONE[place]
    if not slot then return nil end
    if slot == 17 and main and placeOf(main) == "INVTYPE_2HWEAPON" then return nil end -- both hands change
    return { GetInventoryItemLink("player", slot) }, slot == 17
end

-- What changes when you wear it, { [stat] = difference }, and what it takes the
-- place of; nil when that is not clear.
local function compare(link, score)
    local old, offHand = replaces(link, score)
    if not old then return nil end
    local change = statsOf(link)
    for i = 1, old.n or #old do
        if old[i] then
            for key, value in pairs(statsOf(old[i])) do
                -- The off hand's weapon damage is another matter than the main hand's.
                if not (old.n and i == 2 and key == "dps") then change[key] = (change[key] or 0) - value end
            end
        end
    end
    return change, old, offHand
end
Why.Stats, Why.Compare, Why.BuildsOn, Why.NAMES, Why.ORDER = statsOf, compare, buildsOn, NAMES, ORDER

function Why.Number(key, value)
    value = math.abs(value)
    if key:find("Pct$") then return ("%s%%"):format(("%.1f"):format(value):gsub("%.0$", "")) end
    if key == "dps" then return (("%.1f"):format(value):gsub("%.0$", "")) end
    return tostring(math.floor(value + 0.5))
end
