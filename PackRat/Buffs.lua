-- Is a buff worth keeping for you? Scrolls, elixirs, flasks and buff food are
-- weighed the same way gear is, by what your spec gets from the stat.
local _, ns = ...

local Buffs = {}
ns.Buffs = Buffs

local CONSUMABLE = 0
-- words in the item's text, the weight they stand for, and how to say it
local STATS = {
    { "agility", "agi", "agility" }, { "strength", "str", "strength" }, { "stamina", "sta", "stamina" },
    { "intellect", "int", "intellect" }, { "spirit", "spi", "spirit" }, { "armor", "armor", "armor" },
    { "attack power", "atkpwr", "attack power" }, { "healing done", "heal", "healing" },
    { "spell power", "splpwr", "spell power" }, { "spell damage", "spldmg", "spell damage" },
    { "magical spells", "spldmg", "spell damage" }, { "mana every 5", "manargn", "mana over time" },
    { "mana per 5", "manargn", "mana over time" }, { "defense", "defrtng", "defense" },
    { "health every 5", "healthrgn", "health over time" },
}
-- weight needed to be good, and to be a little help
local NEEDS = { armor = { 0.05, 0.05 }, atkpwr = { 0.4, 0.15 }, defrtng = { 1, 0.5 }, splpwr = { 0.4, 0.25 }, spldmg = { 0.4, 0.25 } }
local TANK = { tank = true, paladinTank = true, bear = true }

local function useText(id)
    local data = C_TooltipInfo and C_TooltipInfo.GetHyperlink and C_TooltipInfo.GetHyperlink("item:" .. id)
    local start = ITEM_SPELL_TRIGGER_ONUSE or "Use:"
    for _, line in ipairs(data and data.lines or {}) do
        local left = line.leftText
        if left and not ns.Hidden(left) and left:sub(1, #start) == start then return left:sub(#start + 1):lower() end
    end
end

local found = {} -- id -> list of stats, or false
local function stats(id)
    if found[id] ~= nil then return found[id] end
    local item = ns.Items.Info(id)
    if not item.name then return false end
    if item.class ~= CONSUMABLE then found[id] = false return false end
    local text = useText(id)
    if not text then return false end
    -- Food and potions that give health or mana back are always worth carrying.
    if text:find("restores") or text:find("heals ") or not text:find("increase") and not text:find("well fed") then
        found[id] = false
        return false
    end
    local list = {}
    for _, stat in ipairs(STATS) do
        if text:find(stat[1], 1, true) then list[#list + 1] = stat end
    end
    found[id] = #list > 0 and list or false
    return found[id]
end

local function level(me, key)
    if key == "heal" then return me.role == "healer" and 2 or 0 end
    local weight, need = me.weights[key] or 0, NEEDS[key] or { 0.5, 0.25 }
    if key == "armor" and not TANK[me.role] then return 0 end
    return weight >= need[1] and 2 or weight >= need[2] and 1 or 0
end

local function best(me, list)
    local top, word = -1, list[1][3]
    for _, stat in ipairs(list) do
        local got = level(me, stat[2])
        if got > top then top, word = got, stat[3] end
    end
    return top, word
end

-- "good", "some", "other" (your second spec) or "none", and the stat; nil for
-- anything that isn't a stat buff.
function Buffs.Of(id)
    local list = stats(id)
    if not list or ns.Items.IsKept(id) then return nil end
    local me = ns.Judge.Me()
    local got, word = best(me, list)
    if got == 2 then return "good", word, me.name end
    if got == 1 then return "some", word, me.name end
    local alt = ns.Judge.Alt()
    if alt then
        local second, other = best(alt, list)
        if second == 2 then return "other", other, alt.name end
    end
    return "none", word, me.name
end
