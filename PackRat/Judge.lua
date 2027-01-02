-- Pack Rat's own answer on gear: what you gain and lose against what you wear,
-- weighed for your class and talents. A loss is never hidden behind one number.
local _, ns = ...
local Items = ns.Items
local Judge = {}
ns.Judge = Judge

local WEAPON, ARMOR = 2, 4
local MOST_STATS, PER_ROW = 8, 2
local TRADE_AT = 0.5 -- losses worth more than this share of the gains make it your choice

---------------------------------------------------------------- what matters to whom
-- Points per point of a stat, roughly. melee / ranged: a point of weapon damage per second.
local WEIGHTS = {
    tank = { sta = 1, armor = 0.06, str = 0.6, agi = 0.5, spi = 0.05, atkpwr = 0.2, hitPct = 9, critPct = 4, expPct = 7,
        dodgePct = 10, parryPct = 10, blockPct = 6, block = 0.35, defrtng = 1.2, healthrgn = 0.6, melee = 2, ranged = 0.2 },
    paladinTank = { sta = 1, armor = 0.06, str = 0.6, agi = 0.4, int = 0.35, spi = 0.05, atkpwr = 0.2, splpwr = 0.45, spldmg = 0.45,
        manargn = 0.6, hitPct = 9, critPct = 4, expPct = 7, dodgePct = 10, parryPct = 10, blockPct = 6, block = 0.35, defrtng = 1.2,
        healthrgn = 0.6, melee = 2 },
    bear = { sta = 1, armor = 0.12, agi = 0.8, str = 0.6, int = 0.05, spi = 0.05, atkpwr = 0.25, feratkpwr = 0.25, hitPct = 8, critPct = 6,
        dodgePct = 10, defrtng = 1.2, healthrgn = 0.6 },
    feral = { str = 1.1, agi = 1, sta = 0.7, int = 0.2, spi = 0.1, atkpwr = 0.5, feratkpwr = 0.5, critPct = 12, hitPct = 10, armor = 0.02,
        healthrgn = 0.3 },
    melee = { str = 1, agi = 0.7, sta = 0.6, spi = 0.05, atkpwr = 0.5, critPct = 14, hitPct = 14, expPct = 10, armor = 0.01,
        healthrgn = 0.3, melee = 6, ranged = 0.3 },
    ret = { str = 1, sta = 0.6, agi = 0.5, int = 0.35, spi = 0.1, atkpwr = 0.45, splpwr = 0.3, spldmg = 0.3, manargn = 0.6, critPct = 11,
        hitPct = 11, expPct = 8, armor = 0.01, melee = 5 },
    rogue = { agi = 1, str = 0.55, sta = 0.6, atkpwr = 0.5, critPct = 14, hitPct = 14, expPct = 10, armor = 0.01, healthrgn = 0.3,
        melee = 5, ranged = 0.3 },
    hunter = { agi = 1, sta = 0.5, int = 0.35, spi = 0.1, str = 0.1, atkpwr = 0.4, rgdatkpwr = 0.4, manargn = 0.6, critPct = 14,
        hitPct = 13, armor = 0.01, melee = 0.5, ranged = 5 },
    enhance = { str = 1, agi = 0.8, sta = 0.6, int = 0.4, spi = 0.1, atkpwr = 0.5, splpwr = 0.3, spldmg = 0.3, manargn = 0.5,
        critPct = 12, hitPct = 11, armor = 0.01, melee = 5 },
    healer = { int = 1, spi = 0.8, sta = 0.5, splheal = 0.55, splpwr = 0.55, spldmg = 0.1, manargn = 2.5, critPct = 8, armor = 0.005,
        ranged = 0.2 },
    caster = { int = 0.7, sta = 0.6, spi = 0.2, splpwr = 1, spldmg = 1, hitPct = 12, critPct = 9, manargn = 1, armor = 0.005,
        ranged = 0.8 },
}
-- The role of each tree, in the game's order, and without talents yet.
local TREES = { WARRIOR = { "melee", "melee", "tank" }, PALADIN = { "healer", "paladinTank", "ret" }, HUNTER = { "hunter", "hunter", "hunter" },
    ROGUE = { "rogue", "rogue", "rogue" }, PRIEST = { "healer", "healer", "caster" }, SHAMAN = { "caster", "enhance", "healer" },
    MAGE = { "caster", "caster", "caster" }, WARLOCK = { "caster", "caster", "caster" }, DRUID = { "caster", "feral", "healer" } }
local USUAL = { WARRIOR = "melee", PALADIN = "ret", HUNTER = "hunter", ROGUE = "rogue", PRIEST = "caster", SHAMAN = "enhance",
    MAGE = "caster", WARLOCK = "caster", DRUID = "feral" }
-- What you asked to be judged as, where your class can do it.
local ASKED = {
    tank = { WARRIOR = "tank", PALADIN = "paladinTank", DRUID = "bear" },
    healer = { PALADIN = "healer", PRIEST = "healer", SHAMAN = "healer", DRUID = "healer" },
    damage = { WARRIOR = "melee", PALADIN = "ret", HUNTER = "hunter", ROGUE = "rogue", PRIEST = "caster", SHAMAN = "enhance",
        MAGE = "caster", WARLOCK = "caster", DRUID = "feral" },
    spells = { PRIEST = "caster", SHAMAN = "caster", DRUID = "caster", MAGE = "caster", WARLOCK = "caster" },
}
local NAMES = { tank = "tanking", paladinTank = "tanking", bear = "tanking", feral = "cat and bear", melee = "melee damage",
    ret = "melee damage", rogue = "melee damage", hunter = "ranged damage", enhance = "melee damage", healer = "healing", caster = "spell damage" }
local function isTank(role) return role == "tank" or role == "paladinTank" or role == "bear" end

-- What to weigh: { role, name (the tree), weights, talents }. other: for your second
-- spec, when you have one and it is another job.
local STATS = { str = "strength", agi = "agility", sta = "stamina", int = "intellect", spi = "spirit", armor = "armor" }
local function build(role, name, mine)
    local weights = {}
    for key, value in pairs(WEIGHTS[role]) do weights[key] = value end
    -- A talent that builds on a stat makes it worth more.
    for _, talent in ipairs(mine and mine.taken or {}) do
        for key, word in pairs(STATS) do
            if weights[key] and ns.Why.BuildsOn(talent.text, word) then weights[key] = weights[key] * 1.15 end
        end
    end
    local _, race = UnitRace("player")
    if race == "Human" and weights.spi then weights.spi = weights.spi * 1.1 end -- The Human Spirit
    return { role = role, name = name or NAMES[role], weights = weights, talents = mine }
end

function Judge.Me()
    local _, class = UnitClass("player")
    local mine = ns.Why.Talents()
    local asked = ASKED[ns.Get("judgeAs")]
    local role = asked and asked[class]
    local me
    if role then me = build(role, nil, mine)
    else
        role = mine and mine.main and TREES[class] and TREES[class][mine.main]
        me = build(role or USUAL[class] or "melee", role and mine.name or nil, mine)
    end
    me.sure = role ~= nil -- from your talents or your own choice, not a guess
    return me
end

local function other(me)
    local _, class = UnitClass("player")
    local choice = ns.Get("offSpec")
    local role, name, mine
    if choice == "auto" then
        mine = ns.Get("judgeAs") == "auto" and ns.Why.Second() or nil
        if not mine or not mine.main then return nil end
        role = TREES[class] and TREES[class][mine.main]
        name = mine.name
    else
        role = ASKED[choice] and ASKED[choice][class] -- "none" has no entry
    end
    if not role or role == me.role then return nil end
    local alt = build(role, name, mine or me.talents)
    alt.sure = true
    return alt
end

-- Your second spec, when it is another job; else nil.
function Judge.Alt() return other(Judge.Me()) end

---------------------------------------------------------------- scoring
local function placeOf(link) return (select(4, C_Item.GetItemInfoInstant(link))) end
local function weight(me, key, place, offHand)
    if key ~= "dps" then return me.weights[key] or 0 end
    if (place or ""):find("RANGED") then return me.weights.ranged or 0 end
    return (me.weights.melee or 0) * (offHand and 0.5 or 1)
end
local function score(me, link)
    local total, place = 0, placeOf(link)
    for key, value in pairs(ns.Why.Stats(link)) do total = total + value * weight(me, key, place) end
    return total
end

---------------------------------------------------------------- what only the text says
-- Effects I can't weigh, a set it belongs to, and a profession it asks for.
local function reads(link)
    local data = C_TooltipInfo and C_TooltipInfo.GetHyperlink and C_TooltipInfo.GetHyperlink(link)
    local out = {}
    for _, line in ipairs(data and data.lines or {}) do
        local text = line.leftText
        if text and not ns.Hidden(text) then
            local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            text = plain:lower()
            if text:find("^use:") or text:find("chance on", 1, true) or text:find("chance when", 1, true)
                or text:find(" for %d+ sec") or text:find(" for %d+ min") then
                out.effect = true
                out.effects = out.effects or {}
                out.effects[#out.effects + 1] = plain
            end
            if text:find("^set:") or text:find("^%(%d+%) set:") then out.set = true end
            local trade, at = text:match("^requires (.-) %((%d+)%)$")
            if trade then out.trade, out.at = trade, tonumber(at) end
        end
    end
    return out
end

local LINES = { 129, 164, 165, 171, 182, 185, 186, 197, 202, 333, 356, 393, 755 }
local function skillIn(name)
    for _, line in ipairs(LINES) do
        local have, called = ns.Recipes.Skill(line)
        if have and called and called:lower() == name then return have end
    end
end

---------------------------------------------------------------- does it suit you
-- The heaviest armor each class wears (1 cloth to 4 plate), below level 40 and from there on.
local HEAVIEST = { WARRIOR = { 3, 4 }, PALADIN = { 3, 4 }, HUNTER = { 2, 3 }, SHAMAN = { 2, 3 }, ROGUE = { 2, 2 }, DRUID = { 2, 2 },
    MAGE = { 1, 1 }, PRIEST = { 1, 1 }, WARLOCK = { 1, 1 } }
local BODY = { INVTYPE_HEAD = true, INVTYPE_SHOULDER = true, INVTYPE_CHEST = true, INVTYPE_ROBE = true, INVTYPE_WAIST = true,
    INVTYPE_LEGS = true, INVTYPE_FEET = true, INVTYPE_WRIST = true, INVTYPE_HAND = true } -- cloaks are cloth for everyone
local SPELL_STATS = { "int", "spi", "splpwr", "spldmg", "splheal", "manargn" }
-- The heaviest armor your class wears now, or nil when unknown.
function Judge.Heaviest()
    local _, mine = UnitClass("player")
    return HEAVIEST[mine] and HEAVIEST[mine][(UnitLevel("player") or 1) >= 40 and 2 or 1]
end

local function lighter(me, id, link)
    local _, _, _, place, _, class, subclass = C_Item.GetItemInfoInstant(id)
    local _, mine = UnitClass("player")
    local most = HEAVIEST[mine] and HEAVIEST[mine][(UnitLevel("player") or 1) >= 40 and 2 or 1]
    -- Healers and casters do wear lighter things, for their spells.
    if me.role == "healer" or me.role == "caster" then
        local stats = ns.Why.Stats(link)
        for _, key in ipairs(SPELL_STATS) do if stats[key] then return false end end
    end
    return most and class == ARMOR and BODY[place] and subclass >= 1 and subclass < most or false
end

-- Talents for one kind of weapon.
local WEAPONS = { [0] = "axe", [1] = "axe", [4] = "mace", [5] = "mace", [6] = "polearm", [7] = "sword", [8] = "sword", [10] = "sta[fv]", [15] = "dagger" }
local function talentFor(me, link)
    local _, _, _, _, _, class, subclass = C_Item.GetItemInfoInstant(link)
    local word = class == WEAPON and WEAPONS[subclass]
    for _, talent in ipairs(word and me.talents and me.talents.taken or {}) do
        if talent.text:find("%f[%a]" .. word) then return talent.name end
    end
end

local function nameOf(link) return link and link:match("%[(.-)%]") or "what you wear" end

---------------------------------------------------------------- the verdict
-- How it compares with what it would replace, for one job. kind: "equip", "trade" or "no".
local function weigh(me, link, id)
    local change, old, offHand = ns.Why.Compare(link, function(worn) return score(me, worn) end)
    if not change then return nil end
    local place = placeOf(link)
    local out = { gains = {}, losses = {}, notes = {}, gain = 0, me = me }
    local good, bad = 0, 0
    for i, key in ipairs(ns.Why.ORDER) do
        local value = change[key]
        if value and math.abs(value) >= 0.05 then
            local worth = math.abs(value) * weight(me, key, place, offHand)
            local entry = { key = key, value = value, worth = worth, order = i }
            if value > 0 then out.gains[#out.gains + 1] = entry good = good + worth
            else out.losses[#out.losses + 1] = entry bad = bad + worth end
        end
    end
    local net = good - bad
    out.gain = net
    out.kind = (net <= 0.5 and "no") or (bad > good * TRADE_AT and "trade") or "equip"
    local function doubt(note)
        if out.kind == "equip" then out.kind = "trade" end
        out.notes[#out.notes + 1] = note
    end
    local new = reads(link)
    local worn
    out.replaces, out.newEffects, out.oldEffects = {}, new.effects, {}
    for i = 1, old.n or #old do
        if old[i] then
            local its = reads(old[i])
            out.replaces[#out.replaces + 1] = old[i]
            for _, e in ipairs(its.effects or {}) do out.oldEffects[#out.oldEffects + 1] = e end
            worn = worn or {}
            worn.effect, worn.set = worn.effect or its.effect, worn.set or its.set
            local talent = talentFor(me, old[i])
            if talent and talentFor(me, link) ~= talent and out.kind ~= "no" then doubt("your talent " .. talent .. " is for the one you wear") end
        end
    end
    if worn and worn.effect then doubt("yours has a special effect I can't weigh")
    elseif new.effect then doubt("its special effect isn't counted") end
    if worn and worn.set and out.kind ~= "no" then doubt("you'd break up a set") end
    if isTank(me.role) then
        if place == "INVTYPE_2HWEAPON" and old[2] and placeOf(old[2]) == "INVTYPE_SHIELD" then
            out.kind = "no"
            out.notes[#out.notes + 1] = "you'd have to put your shield away"
        elseif (change.armor or 0) < 0 and (change.sta or 0) < 0 and not ns.Get("upgradeLighter") then
            out.kind = "no"
            out.notes[#out.notes + 1] = "a tank shouldn't give up both armor and stamina"
        elseif (change.sta or 0) < 0 and out.kind == "equip" then
            out.kind = "trade"
        end
    end
    if place == "INVTYPE_SHIELD" and me.sure and (me.role == "ret" or me.role == "melee") then
        out.kind, out.gain = "no", math.min(out.gain, 0)
        out.notes[#out.notes + 1] = "a damage spec wants a two-handed weapon or a second weapon, not a shield"
    end
    if not ns.Get("upgradeLighter") and lighter(me, id, link) then
        out.kind = "no" -- but it still beats an empty slot
        if #out.replaces > 0 then out.notes[#out.notes + 1] = "it's lighter armor than you can wear" end
    end
    -- Hardly better, but it costs you nothing: still worth putting on.
    if out.kind == "no" and #out.gains > 0 and #out.losses == 0 and #out.notes == 0 then out.small, out.empty = true, #out.replaces == 0 end
    return out
end

-- Gear with no stats, only a Use or Equip effect (most trinkets): nothing to
-- score, so lay the effects side by side with what you wear in that slot.
local EFFECT_SLOTS = { INVTYPE_TRINKET = { 13, 14 }, INVTYPE_FINGER = { 11, 12 }, INVTYPE_NECK = { 2 }, INVTYPE_CLOAK = { 15 } }
function Judge.EffectOnly(link, id)
    local slots = EFFECT_SLOTS[placeOf(link)]
    local new = reads(link)
    if not slots or not new.effects then return nil end
    local me = Judge.Me()
    local out = { kind = "trade", gains = {}, losses = {}, gain = 0, me = me, spec = me.name, effectOnly = true,
        replaces = {}, newEffects = new.effects, oldEffects = {}, notes = {} }
    for _, slot in ipairs(slots) do
        local worn = GetInventoryItemLink("player", slot)
        if worn then
            if C_Item.GetItemInfoInstant(worn) == id then return nil end -- already wearing one
            out.replaces[#out.replaces + 1] = worn
            for _, e in ipairs(reads(worn).effects or {}) do out.oldEffects[#out.oldEffects + 1] = nameOf(worn) .. ": " .. e end
        end
    end
    if #out.replaces < #slots then
        out.kind = "equip"
        out.notes[1] = "you have an empty slot for it"
    else
        out.either = #out.replaces > 1
        out.notes[1] = "it has no stats, only an effect, so compare the effects to pick"
    end
    return out
end

-- answer, sure. answer: { kind, gains, losses, notes, later, why, off, spec }; nil when
-- it can't be told. sure: false while an item is still loading.
function Judge.Of(link, id)
    local _, _, _, place, _, class = C_Item.GetItemInfoInstant(id)
    if class ~= WEAPON and class ~= ARMOR or place == "INVTYPE_TABARD" or place == "INVTYPE_BODY" then return nil, true end
    if not C_Item.GetItemInfo(id) then return nil, false end
    if not next(ns.Why.Stats(link)) then return Judge.EffectOnly(link, id), true end
    local level, needs = UnitLevel("player") or 1, select(5, C_Item.GetItemInfo(id)) or 0
    local text = reads(link)
    local have = text.trade and skillIn(text.trade)
    local trade = text.trade and text.trade:gsub("^%l", string.upper)
    local blocked = trade and (not have and "only for " .. trade or have < text.at and ("needs %s %d, you have %d"):format(trade, text.at, have))
    local canUse = C_PlayerInfo and C_PlayerInfo.CanUseItem
    if canUse and needs <= level and not blocked and not canUse(id) then return { kind = "cant" }, true end
    if blocked and not have then return { kind = "cant", why = blocked }, true end
    local me = Judge.Me()
    local out = weigh(me, link, id)
    if not out then return nil, true end
    out.spec = me.name
    if out.kind == "no" then
        local second = other(me)
        local alt = second and weigh(second, link, id)
        if alt and alt.kind == "equip" then
            out = alt
            out.off, out.spec = true, second.name
        end
    end
    if (out.kind ~= "no" or out.small) and needs > level then out.later, out.why = true, "for level " .. needs
    elseif out.kind ~= "no" and blocked then out.later, out.why = true, blocked end
    return out, true
end

-- Everything worn, scored the same way, to see how big a step is.
function Judge.Total()
    local me, total = Judge.Me(), 0
    for slot = 1, 18 do
        local worn = slot ~= 4 and GetInventoryItemLink("player", slot)
        if worn then total = total + score(me, worn) end
    end
    return total > 0 and total or nil
end

---------------------------------------------------------------- in words
function Judge.Headline(up)
    local job = up.spec and " for " .. up.spec or ""
    if up.kind == "cant" then return "You can't use it", up.why or "your character isn't allowed to", "hint" end
    if up.small then return up.later and "Keep for later" or "Equip it", up.later and up.why or up.empty and "you have nothing in that slot" or "a little better, and you lose nothing", "keep" end
    if up.kind == "no" then return "Don't equip it", (up.gain < -0.5 and "worse" or "no better") .. job, "go" end
    if up.later then return "Keep for later", up.why, "keep" end
    if up.off then return "Keep for your other spec", "better" .. job, "keep" end
    if up.kind == "trade" then return "Your choice", "a trade-off" .. job, "hint" end
    return "Equip it", "better" .. job, "keep"
end

local function stats(rows, title, entries, sign)
    table.sort(entries, function(a, b)
        if a.worth ~= b.worth then return a.worth > b.worth end
        return a.order < b.order
    end)
    local out = {}
    for _, entry in ipairs(entries) do
        if #out < MOST_STATS then out[#out + 1] = sign .. ns.Why.Number(entry.key, entry.value) .. " " .. ns.Why.NAMES[entry.key] end
    end
    for i = 1, #out, PER_ROW do
        rows[#rows + 1] = { i == 1 and title or " ", table.concat(out, ", ", i, math.min(i + PER_ROW - 1, #out)) }
    end
end

-- What a stat does for each kind of job, in a few words.
local MATTERS = {
    tank = { sta = "more health to survive big hits", armor = "less damage from physical hits", dodgePct = "dodge more attacks",
        parryPct = "parry more attacks", blockPct = "block more often", block = "more damage stopped by each block",
        defrtng = "fewer crushing and critical hits, more of everything avoided", str = "more threat and bigger blocks",
        agi = "a little dodge and armor", hitPct = "fewer misses, so steadier threat", int = "more mana to keep tanking",
        splpwr = "more threat from Holy damage", spldmg = "more threat from Holy damage", manargn = "mana back while tanking",
        expPct = "fewer dodged and parried attacks", critPct = "a bit more threat", healthrgn = "health back between pulls" },
    healer = { int = "a bigger mana pool", spi = "mana back between casts", splheal = "bigger heals", splpwr = "bigger heals",
        manargn = "mana back while you heal", critPct = "more critical heals", sta = "more health to survive" },
    caster = { splpwr = "bigger spells", spldmg = "bigger spells", int = "a bigger mana pool", hitPct = "fewer resisted spells",
        critPct = "more critical spells", sta = "more health to survive", spi = "mana back between fights" },
    melee = { str = "more attack power", agi = "more crit and dodge", atkpwr = "more damage", critPct = "more critical hits",
        hitPct = "fewer misses", dps = "more damage on every swing", sta = "more health to survive", expPct = "fewer dodged attacks" },
}
MATTERS.paladinTank, MATTERS.bear = MATTERS.tank, MATTERS.tank
MATTERS.ret, MATTERS.rogue, MATTERS.feral, MATTERS.enhance = MATTERS.melee, MATTERS.melee, MATTERS.melee, MATTERS.melee
MATTERS.hunter = { agi = "more ranged attack power and crit", rgdatkpwr = "more ranged damage", atkpwr = "more damage",
    critPct = "more critical hits", hitPct = "fewer misses", dps = "more damage per shot", int = "a bigger mana pool", sta = "more health" }

local function short(text, most)
    most = most or 90
    return #text > most and text:sub(1, most - 3):gsub("%s+%S*$", "") .. "..." or text
end

-- Why: what it replaces, all you gain and lose and why it matters, effects, and who it was judged for.
function Judge.Why(up)
    local rows = {}
    if not up.gains then return rows end
    if up.replaces and #up.replaces > 0 then
        local names = {}
        for _, link in ipairs(up.replaces) do names[#names + 1] = nameOf(link) end
        rows[#rows + 1] = { up.either and "Replaces one of" or "Replaces", table.concat(names, up.either and " or " or " and ") }
    end
    stats(rows, "You gain", up.gains, "+")
    stats(rows, "You lose", up.losses, "")
    local total = Judge.Total()
    if total and up.gain and math.abs(up.gain) >= 0.05 then
        local pct = up.gain / total * 100
        rows[#rows + 1] = { "Overall", ("about %s%.1f%% %s for %s"):format(pct >= 0 and "+" or "", pct, pct >= 0 and "stronger" or "weaker", up.spec or "you"),
            pct >= 0 and "keep" or "go" }
    end
    local matters = MATTERS[up.me.role] or {}
    local said = 0
    for _, entry in ipairs(up.gains) do
        local why = matters[entry.key]
        if why and said < 3 then
            said = said + 1
            rows[#rows + 1] = { said == 1 and "Why it helps" or " ", ("%s: %s"):format(ns.Why.NAMES[entry.key], why) }
        end
    end
    local hurts = 0
    for _, entry in ipairs(up.losses) do
        local why = matters[entry.key]
        if why and hurts < 2 then
            hurts = hurts + 1
            rows[#rows + 1] = { hurts == 1 and "What it costs" or " ", ("less %s: %s"):format(ns.Why.NAMES[entry.key], why), "go" }
        end
    end
    for _, e in ipairs(up.newEffects or {}) do rows[#rows + 1] = { "Its effect: " .. short(e) } end
    for _, e in ipairs(up.oldEffects or {}) do rows[#rows + 1] = { (up.either and "Yours now: " or "You'd give up: ") .. short(e, up.either and 110 or 90) } end
    for i, note in ipairs(up.notes) do rows[#rows + 1] = { i == 1 and "Careful" or " ", note, "hint" } end
    local mine = up.me.talents
    local used = 0
    for _, entry in ipairs(up.gains) do
        local word = STATS[entry.key]
        for _, talent in ipairs(word and mine and not up.off and mine.taken or {}) do
            if used < 2 and ns.Why.BuildsOn(talent.text, word) then
                used = used + 1
                rows[#rows + 1] = { used == 1 and "Talents that boost it" or " ", ("%s %d/%d (%s)"):format(talent.name, talent.ranks, talent.max, ns.Why.NAMES[entry.key]) }
                break
            end
        end
    end
    local class = UnitClass("player")
    local race = UnitRace("player")
    local job = mine and mine.name and not up.off and ns.Get("judgeAs") == "auto" and mine.name .. " " .. mine.points or up.spec
    rows[#rows + 1] = { "Judged for", ("%s %s, %s"):format(race or "", class or "", job or ""):gsub("^ ", ""), "hint" }
    return rows
end
