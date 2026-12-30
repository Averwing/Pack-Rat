-- What the guild needs for a raid night: the supplies, and what has to be farmed
-- to make them. Counts what is in the guild bank, or on this character without a guild.
local _, ns = ...
local Items, Storage, Guild = ns.Items, ns.Storage, ns.Guild
local Raids = {}
ns.Raids = Raids

Raids.LIST = {
    { "barrow", "Barrow Deeps", 10, "hyjal" },
    { "hyjal", "Hyjal Summit", 20, "hyjal" },
    { "onyxia", "Onyxia's Lair", 40, "onyxia" },
}
function Raids.Current()
    for _, raid in ipairs(Raids.LIST) do if raid[1] == ns.Get("raidPick") then return raid end end
    return Raids.LIST[2]
end

---------------------------------------------------------------- what a raid uses
-- Reagents as in the game since the hotfix of December 11, 2026. spell: where it is
-- known, the game is asked for the recipe, so a later hotfix is noticed.
local LOTUS, DREAM, SILVER, GROMS, ICECAP, PLAGUE, SANSAM, SUN = 13468, 13463, 13465, 8846, 13467, 13466, 13464, 8838
local BLIND, TEARS, PURPLE, OIL, EEL, FIRE, THORIUM = 8839, 8836, 8831, 13423, 13422, 7068, 10620
local DEATH, DEMON, MARE, CRYSTAL, IMBUED = 248822, 248821, 248823, 8925, 18256

-- For one raider, on average, for a night of about two hours.
local SUPPLIES = {
    { id = 274273, who = "casters and hunters who need hit", hyjal = 0.2, spell = 1293559, { DEATH, 1 }, { DEMON, 12 }, { SANSAM, 9 }, { IMBUED, 1 } },
    { id = 274274, who = "healers and hunters", hyjal = 0.25, spell = 1293560, { DEATH, 1 }, { DEMON, 18 }, { SILVER, 6 }, { IMBUED, 1 } },
    { id = 274275, who = "melee", hyjal = 0.2, spell = 1293561, { DEATH, 1 }, { MARE, 12 }, { DREAM, 9 }, { IMBUED, 1 } },
    { id = 274276, who = "healers and casters", hyjal = 0.25, spell = 1293562, { DEATH, 1 }, { MARE, 18 }, { ICECAP, 6 }, { IMBUED, 1 } },
    { id = 13510, who = "tanks and melee", hyjal = 0.1, onyxia = 0.45, spell = 17635, { LOTUS, 1 }, { GROMS, 20 }, { OIL, 6 }, { CRYSTAL, 1 } },
    { id = 13512, who = "casters", onyxia = 0.3, spell = 17637, { LOTUS, 1 }, { DREAM, 20 }, { SILVER, 6 }, { CRYSTAL, 1 } },
    { id = 13511, who = "healers", onyxia = 0.2, spell = 17636, { LOTUS, 1 }, { DREAM, 20 }, { ICECAP, 6 }, { CRYSTAL, 1 } },
    { id = 13513, who = "tanks, against her fire", onyxia = 0.05, spell = 17638, { LOTUS, 1 }, { ICECAP, 20 }, { SILVER, 6 }, { CRYSTAL, 1 } },
    { id = 13457, who = "everyone, against her fire", onyxia = 2, spell = 17574, { FIRE, 1 }, { DREAM, 1 }, { CRYSTAL, 1 } },
    { id = 13452, who = "hunters, rogues and other melee", hyjal = 0.7, onyxia = 0.7, spell = 17571, { SILVER, 2 }, { PLAGUE, 2 }, { CRYSTAL, 1 } },
    { id = 250351, who = "melee with strength", hyjal = 0.4, onyxia = 0.4, { GROMS, 2 }, { BLIND, 1 }, { CRYSTAL, 1 } },
    { id = 13454, who = "casters", hyjal = 0.6, onyxia = 0.6, spell = 17573, { DREAM, 2 }, { SILVER, 1 }, { CRYSTAL, 1 } },
    { id = 250333, who = "healers", hyjal = 0.4, onyxia = 0.4, { TEARS, 2 }, { PURPLE, 1 }, { CRYSTAL, 1 } },
    { id = 250341, who = "healers", hyjal = 0.4, onyxia = 0.4, { BLIND, 2 }, { TEARS, 1 }, { CRYSTAL, 1 } },
    { id = 250329, who = "tanks", hyjal = 0.2, onyxia = 0.2, { SANSAM, 2 }, { SUN, 2 }, { CRYSTAL, 1 } },
    { id = 13444, who = "healers and casters", hyjal = 2, onyxia = 2, spell = 17580, { DREAM, 2 }, { ICECAP, 1 }, { CRYSTAL, 1 } },
    { id = 13455, who = "tanks", hyjal = 0.5, onyxia = 0.5, spell = 17570, { OIL, 3 }, { THORIUM, 1 }, { CRYSTAL, 1 } },
    { id = 250943, who = "melee and hunters", hyjal = 1.2, onyxia = 1.2, { PLAGUE, 2 }, { BLIND, 2 }, { CRYSTAL, 1 } },
    { id = 250937, who = "casters", hyjal = 0.9, onyxia = 0.9, { DREAM, 2 }, { SILVER, 1 }, { CRYSTAL, 1 } },
}
Raids.SUPPLIES = SUPPLIES

-- Where to get it. The herb zones have the most known spots, best first.
local WHERE = {
    [LOTUS] = "Herb, rare: Burning Steppes, Winterspring, Eastern Plaguelands, Silithus",
    [DREAM] = "Herb: Azshara, Eastern Plaguelands, Un'Goro Crater",
    [SILVER] = "Herb: Winterspring, Un'Goro Crater, Azshara",
    [GROMS] = "Herb: Felwood, Blasted Lands, Desolace",
    [ICECAP] = "Herb: Winterspring",
    [PLAGUE] = "Herb: Eastern Plaguelands, Felwood, Western Plaguelands",
    [SANSAM] = "Herb: Un'Goro Crater, Azshara, Eastern Plaguelands",
    [SUN] = "Herb: Azshara, the Hinterlands, Feralas",
    [BLIND] = "Herb: Swamp of Sorrows, Un'Goro Crater",
    [TEARS] = "Herb: Western Plaguelands, Eastern Plaguelands, Felwood",
    [PURPLE] = "Herb: Azshara, the Hinterlands, Tanaris",
    [DEATH] = "Bonus from picking herbs in Mount Hyjal",
    [DEMON] = "Herb: Mount Hyjal",
    [MARE] = "Herb: Mount Hyjal",
    [EEL] = "Fishing: the coasts of Tanaris, Azshara and Feralas",
    [FIRE] = "From fire elementals, like in Un'Goro Crater",
    [THORIUM] = "Mining: Burning Steppes, Eastern Plaguelands, Winterspring",
    [CRYSTAL] = "Sold by vendors with alchemy supplies",
    [IMBUED] = "Sold by vendors with alchemy supplies",
}
local BOUGHT = { [CRYSTAL] = true, [IMBUED] = true }

-- { { id, amount }, ... }: from the game when it knows, else from the list above.
local recipes = {}
local function reagents(supply)
    if recipes[supply.id] then return recipes[supply.id] end
    local ask = supply.spell and C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic
    local ok, recipe = pcall(ask or function() end, supply.spell, false)
    local list = {}
    if ok and type(recipe) == "table" and recipe.outputItemID == supply.id and recipe.quantityMin == 1 then
        for _, slot in ipairs(recipe.reagentSlotSchematics or {}) do
            local id = slot.reagents and slot.reagents[1] and slot.reagents[1].itemID
            if not id or not WHERE[id] and id ~= OIL or (slot.quantityRequired or 0) < 1 then list = {} break end
            list[#list + 1] = { id, slot.quantityRequired }
        end
    end
    if #list == 0 then return supply end
    recipes[supply.id] = list
    return list
end

Raids.Reagents = reagents

---------------------------------------------------------------- the plan
Raids.GROUPS = {
    { "farm", "Farm this", "still missing for the supplies below" },
    { "buy", "Buy this", "from a vendor" },
    { "supplies", "Supplies for the raid", "one night, about two hours" },
    { "enough", "Enough of this", "no need to farm it now" },
}

-- { farm, buy, supplies, enough } with entries { id, count, goal, why, right },
-- how many are still loading, and whether the guild bank was counted.
function Raids.Plan()
    local raid = Raids.Current()
    local record = IsInGuild() and Guild.Record() or nil
    local function mine(id) local bags, bank = Storage.Mine(id) return bags + bank end
    local function have(id) if IsInGuild() then return Guild.Count(id) end return mine(id) end
    local out, loading, need, order = { farm = {}, buy = {}, supplies = {}, enough = {} }, 0, {}, {}
    local function want(id, n)
        if not need[id] then need[id] = 0 order[#order + 1] = id end
        need[id] = need[id] + n
    end
    local function add(group, entry)
        if not Items.Info(entry.id).name then loading = loading + 1 return end
        entry.link = "item:" .. entry.id
        entry.missing = math.max(0, entry.goal - entry.count)
        entry.right = entry.missing > 0 and entry.missing .. (group == "supplies" and " to make" or " to go") or "done"
        table.insert(out[group], entry)
    end
    for _, supply in ipairs(SUPPLIES) do
        if supply[raid[4]] then
            local goal = math.ceil(supply[raid[4]] * raid[3] - 0.001)
            local count, parts = have(supply.id), {}
            for _, reagent in ipairs(reagents(supply)) do
                if count < goal then want(reagent[1], reagent[2] * (goal - count)) end
                if not BOUGHT[reagent[1]] then parts[#parts + 1] = reagent[2] .. " " .. (Items.Info(reagent[1]).name or "?") end
            end
            add("supplies", { id = supply.id, count = count, goal = goal, why = "For " .. supply.who .. ". " .. table.concat(parts, ", ") })
        end
    end
    -- Oil is pressed from eels, two from each.
    if need[OIL] then
        local short = need[OIL] - have(OIL)
        need[OIL] = nil
        if short > 0 then want(EEL, math.ceil(short / 2)) end
    end
    for _, id in ipairs(order) do
        if need[id] then
            local count, own = have(id), IsInGuild() and mine(id) or 0
            add(count >= need[id] and "enough" or BOUGHT[id] and "buy" or "farm",
                { id = id, count = count, goal = need[id], why = (own > 0 and ("You have %d. "):format(own) or "") .. (WHERE[id] or "") })
        end
    end
    for name, list in pairs(out) do
        if name ~= "supplies" then
            table.sort(list, function(a, b)
                local x, y = a.id == LOTUS or a.id == DEATH, b.id == LOTUS or b.id == DEATH
                if x ~= y then return x end -- the rare ones hold up every flask
                if a.missing ~= b.missing then return a.missing > b.missing end
                return a.id < b.id
            end)
        end
    end
    return out, loading, not IsInGuild() or record ~= nil
end

---------------------------------------------------------------- your own part
local HERBALISM, MINING, FISHING, ALCHEMY = 182, 186, 356, 171
-- The profession it takes, and how much of it. What is not here anyone can get.
local TAKES = {
    [LOTUS] = { HERBALISM, 300 }, [DEATH] = { HERBALISM, 300 }, [DEMON] = { HERBALISM, 300 }, [MARE] = { HERBALISM, 300 },
    [ICECAP] = { HERBALISM, 290 }, [PLAGUE] = { HERBALISM, 285 }, [SILVER] = { HERBALISM, 280 }, [DREAM] = { HERBALISM, 270 },
    [SANSAM] = { HERBALISM, 260 }, [GROMS] = { HERBALISM, 250 }, [BLIND] = { HERBALISM, 235 }, [SUN] = { HERBALISM, 230 },
    [TEARS] = { HERBALISM, 220 }, [PURPLE] = { HERBALISM, 210 }, [THORIUM] = { MINING, 245 }, [EEL] = { FISHING, 1 },
}
-- What one raider brings for a night: { item, how many, only in this kind of raid }.
local MONGOOSE, GRIZZLY, MANA, WARD = 13452, 250351, 13444, 13457
local BRINGS = {
    tank = { { 13510, 1 }, { 250329, 2 }, { 13455, 5 } },
    melee = { { 274275, 1, "hyjal" }, { 13510, 1, "onyxia" }, { GRIZZLY, 2 }, { 250943, 3 } },
    hunter = { { 274274, 1, "hyjal" }, { 13510, 1, "onyxia" }, { MONGOOSE, 2 }, { 250943, 3 }, { MANA, 3 } },
    caster = { { 274273, 1, "hyjal" }, { 13512, 1, "onyxia" }, { 13454, 2 }, { 250937, 3 }, { MANA, 4 } },
    healer = { { 274276, 1, "hyjal" }, { 13511, 1, "onyxia" }, { 250333, 2 }, { 250341, 2 }, { MANA, 4 } },
}
-- What each class can do in a raid. DPS is told apart by class and talents.
local CAN = { WARRIOR = { "tank", "dps" }, PALADIN = { "tank", "dps", "healer" }, HUNTER = { "dps" }, ROGUE = { "dps" }, MAGE = { "dps" }, WARLOCK = { "dps" },
    PRIEST = { "dps", "healer" }, SHAMAN = { "dps", "healer" }, DRUID = { "tank", "dps", "healer" } }
local NAMES = { tank = "Tank", dps = "DPS", healer = "Healer" }
local ONLY = { ROGUE = "melee", HUNTER = "hunter", MAGE = "caster", WARLOCK = "caster", PRIEST = "caster", WARRIOR = "melee", PALADIN = "melee" }
local BY_TREE = { protection = "tank", holy = "healer", discipline = "healer", restoration = "healer", retribution = "melee", arms = "melee",
    fury = "melee", enhancement = "melee", feral = "melee", balance = "caster", elemental = "caster", shadow = "caster" }
local USUAL = { PALADIN = "healer", PRIEST = "healer", SHAMAN = "healer", DRUID = "healer" }

-- The choices of this class: { { "tank", "Tank" }, ... }
function Raids.Roles()
    local _, class = UnitClass("player")
    local out = {}
    for _, role in ipairs(CAN[class] or { "tank", "dps", "healer" }) do out[#out + 1] = { role, NAMES[role] } end
    return out
end
-- What you picked for this character; nil goes by the talents.
function Raids.Picked()
    local char = Storage.Char()
    for _, role in ipairs(Raids.Roles()) do if char and char.raidRole == role[1] then return role[1] end end
end
function Raids.Pick(role)
    local char = Storage.Char()
    if char then char.raidRole = role end
    ns.Fire("PACKRAT_SETTING", "raidRole", role)
end
-- What it comes down to for the supplies (tank, melee, hunter, caster, healer), and its name.
function Raids.Role()
    local _, class = UnitClass("player")
    local function by(name)
        name = type(name) == "string" and name:lower() or ""
        for tree, role in pairs(BY_TREE) do if name:find(tree, 1, true) then return role end end
    end
    local mine = ns.Why.Talents and ns.Why.Talents()
    local api = ForeverLevelingBiS_API
    local ok, spec = pcall(api and api.GetSpec or function() end)
    local talents = by(mine and mine.name) or by(ok and spec)
    local fights = talents ~= "tank" and talents ~= "healer" and talents or ONLY[class] or "melee"
    local picked = Raids.Picked()
    local role
    if picked then role = picked == "dps" and fights or picked
    elseif #Raids.Roles() == 1 then role = fights
    else role = talents or USUAL[class] or fights end
    return role, NAMES[role] or NAMES.dps
end

Raids.MINE = {
    { "bring", "Bring for yourself", "one raid night, about two hours" },
    { "farm", "You can farm this", "still missing, with your professions" },
    { "make", "You can make this", "if you know the recipe" },
    { "later", "Not yet", "your skill is too low" },
    { "ready", "You have this", "ready to go" },
}
-- For this character only: what it can gather and brew of what the guild still
-- needs, and what it should bring itself. Without a guild it gathers for itself.
function Raids.Mine()
    local raid, kind = Raids.Current(), Raids.Current()[4]
    local all, loading, counted = Raids.Plan()
    local out, known = { farm = {}, make = {}, bring = {}, later = {}, ready = {} }, {}
    local Skill = ns.Recipes.Skill
    local function own(id) local bags, bank = Storage.Mine(id) return bags + bank end
    local function rank(line)
        if known[line] == nil then
            local have, name = Skill(line)
            known[line] = have and { have, name } or false
        end
        return known[line]
    end
    local role = Raids.Role()
    local _, class = UnitClass("player")
    local list = {}
    for _, item in ipairs(BRINGS[role]) do
        if not item[3] or item[3] == kind then
            list[#list + 1] = { item[1] == GRIZZLY and class == "ROGUE" and MONGOOSE or item[1], item[2] }
        end
    end
    if class == "PALADIN" and (role == "tank" or role == "melee") then list[#list + 1] = { MANA, 3 } end
    if kind == "onyxia" then list[#list + 1] = { WARD, 2 } end
    local bySupply = {}
    for _, supply in ipairs(SUPPLIES) do bySupply[supply.id] = supply end
    local need, order = {}, {}
    for _, item in ipairs(list) do
        local id, goal, count = item[1], item[2], own(item[1])
        if Items.Info(id).name then
            local parts = {}
            for _, r in ipairs(reagents(bySupply[id])) do
                if not BOUGHT[r[1]] then parts[#parts + 1] = r[2] .. " " .. (Items.Info(r[1]).name or "?") end
                if count < goal then
                    if not need[r[1]] then need[r[1]] = 0 order[#order + 1] = r[1] end
                    need[r[1]] = need[r[1]] + r[2] * (goal - count)
                end
            end
            local stored = IsInGuild() and Guild.Count(id) or 0
            local missing = math.max(0, goal - count)
            table.insert(missing > 0 and out.bring or out.ready, { id = id, link = "item:" .. id, count = count, goal = goal, missing = missing, own = true,
                right = missing > 0 and missing .. " to get" or "done",
                why = (missing > 0 and stored > 0 and ("The guild bank has %d. "):format(stored) or "") .. "Made from " .. table.concat(parts, ", ") })
        else loading = loading + 1 end
    end
    local source = all.farm
    if not IsInGuild() then
        source = {}
        if need[OIL] then
            local short = math.ceil(math.max(0, need[OIL] - own(OIL)) / 2)
            if short > 0 then
                if not need[EEL] then order[#order + 1] = EEL end
                need[EEL] = short
            end
        end
        for _, id in ipairs(order) do
            local count = own(id)
            if id ~= OIL and not BOUGHT[id] and count < need[id] and Items.Info(id).name then
                source[#source + 1] = { id = id, link = "item:" .. id, count = count, goal = need[id], missing = need[id] - count,
                    right = need[id] - count .. " to go", why = WHERE[id] or "" }
            end
        end
    end
    for _, entry in ipairs(source) do
        local takes = TAKES[entry.id]
        local have = takes and rank(takes[1])
        if not takes or have and have[1] >= takes[2] then table.insert(out.farm, entry)
        elseif have then
            local copy = {}
            for k, v in pairs(entry) do copy[k] = v end
            copy.why = ("Needs %s %d, you have %d. %s"):format(have[2] or "skill", takes[2], have[1], entry.why)
            table.insert(out.later, copy)
        end
    end
    if IsInGuild() and rank(ALCHEMY) then
        for _, entry in ipairs(all.supplies) do if entry.missing > 0 then table.insert(out.make, entry) end end
    end
    -- "Herbalism 300, Alchemy 285"
    local skills = {}
    for _, line in ipairs({ HERBALISM, MINING, FISHING, ALCHEMY }) do
        local have = rank(line)
        if have then skills[#skills + 1] = (have[2] or "?") .. " " .. have[1] end
    end
    return out, loading, counted, table.concat(skills, ", ")
end

-- One line for the chat: what to farm first.
function Raids.Say()
    local plan = Raids.Plan()
    local parts = {}
    for i = 1, math.min(5, #plan.farm) do parts[i] = plan.farm[i].missing .. " " .. Items.Info(plan.farm[i].id).name end
    return Raids.Current()[2] .. (#parts > 0 and ": we still need " .. table.concat(parts, ", ") or ": we have everything we need") .. "."
end
ns.Command("raids", "see what to farm for the next raid", function() ns.ShowWindow("raids") end)
