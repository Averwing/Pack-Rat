-- Is a piece of gear in the bags better than what is worn? Judge.lua weighs it for
-- your class and talents. Only when an item's stats can't be read is it a guess
-- from the item level, and says so.
local _, ns = ...
local Items = ns.Items
local Upgrades = {}
ns.Upgrades = Upgrades

local WEAPON, ARMOR = 2, 4
local GUESS_LEVELS = 3 -- a guess wants the item to be this many levels higher

local cache = {}
local function forget() cache = {} ns.Fire("PACKRAT_GEAR") end
local forgetSoon = ns.Debounce(0.3, forget)
for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_ENTERING_WORLD", "TRAIT_CONFIG_UPDATED",
    "ACTIVE_COMBAT_CONFIG_CHANGED", "PLAYER_TALENT_UPDATE", "SKILL_LINES_CHANGED" }) do
    ns.On(event, forgetSoon)
end
-- What was asked before its item was loaded is asked again.
local early = {}
ns.On("GET_ITEM_INFO_RECEIVED", function()
    if not next(early) then return end
    early = {}
    forgetSoon()
end)

---------------------------------------------------------------- a guess
local SLOTS = { INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 },
    INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 },
    INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 } }

local function itemLevel(link)
    local ask = C_Item.GetDetailedItemLevelInfo
    local level = ask and ask(link) or select(4, C_Item.GetItemInfo(link))
    local id = not level and Items.IDFromLink(link)
    if id then ns.wanted[id], early[id] = true, true end
    return level
end

local function guess(link, id)
    local canUse = C_PlayerInfo and C_PlayerInfo.CanUseItem
    if canUse and not canUse(id) then return nil end
    local _, _, _, place, _, class, subclass = C_Item.GetItemInfoInstant(id)
    local level = itemLevel(link)
    if not SLOTS[place] or not level then return nil end
    local lowest
    for _, slot in ipairs(SLOTS[place]) do
        local worn = GetInventoryItemLink("player", slot)
        if not worn then return nil end -- an empty slot can have a reason, like a two-hander
        local _, _, _, _, _, wornClass, wornSubclass = C_Item.GetItemInfoInstant(worn)
        -- Another kind of armor or weapon is seldom what this character wants.
        if wornClass ~= class or wornSubclass ~= subclass then return nil end
        local wornLevel = itemLevel(worn)
        if not wornLevel then return nil end
        lowest = math.min(lowest or wornLevel, wornLevel)
    end
    return level >= lowest + GUESS_LEVELS and { guess = true, level = level, worn = lowest } or nil
end

ns.On("PACKRAT_SETTING", function(key) if key == "upgradeLighter" or key == "judgeAs" or key == "offSpec" then forget() end end)

---------------------------------------------------------------- the answer
-- For an item in the bags: Judge.lua's answer when it is an upgrade (kind "equip" or
-- "trade", later, off) or { guess, level, worn } when its stats can't be read; else nil.
-- Gear for many levels from now is only in the way.
function Upgrades.TooFar(needs, level)
    return (needs or 0) > (level or UnitLevel("player") or 1) + ns.Get("upgradeAhead")
end
local function judge(info)
    local link, id = info.hyperlink, info.itemID
    if not link then return nil end
    local item = Items.Info(id)
    if item.class ~= WEAPON and item.class ~= ARMOR then return nil end
    if cache[link] == nil then
        local answer, sure = ns.Judge.Of(link, id)
        if not sure then ns.wanted[id], early[id] = true, true return nil end
        cache[link] = answer or guess(link, id) or false
    end
    return cache[link] or nil
end

function Upgrades.Of(info)
    if not ns.Get("upgradeHint") or Upgrades.TooFar(Items.Info(info.itemID).reqLevel) then return nil end
    local up = judge(info)
    -- Hardly better: to wear when it is yours anyway, else its price decides.
    if up and up.small then
        local item = Items.Info(info.itemID)
        if not info.isBound and item.bind ~= 1 and (item.quality or 1) > 1 then return nil end
        return setmetatable({ kind = "equip" }, { __index = up })
    end
    return up and (up.guess or up.kind == "equip" or up.kind == "trade") and up or nil
end

-- For gear that is no upgrade: the rows that say so, with all you would lose.
function Upgrades.Against(info)
    if not ns.Get("upgradeHint") then return nil end
    local up = judge(info)
    if not up or up.kind ~= "no" and up.kind ~= "cant" then return nil end
    local rows = Upgrades.Text(up)
    if up.small then rows[1] = { "You could wear it", up.empty and "you have nothing in that slot" or "a little better for now", "hint" } end
    return rows
end

local function headline(up)
    if up.guess then return "Maybe an upgrade", ("item level %d, you wear %d"):format(up.level, up.worn), "hint" end
    return ns.Judge.Headline(up)
end

-- The advice, then the reasons: a list of rows, { left, right, kind }.
function Upgrades.Text(up)
    local rows = { { headline(up) } }
    if not up.guess and ns.Get("upgradeWhy") then
        for _, row in ipairs(ns.Judge.Why(up)) do rows[#rows + 1] = row end
    end
    return rows
end

---------------------------------------------------------------- equip or auction
local ON_EQUIP, OLD_LEVELS = 2, 8
-- Rows that put both choices next to each other, for an upgrade worth
-- auctioning, and the rows that come after the prices. brings: what the
-- auction house would leave you.
function Upgrades.Choice(up, info, brings)
    local rows, after = {}, {}
    local item, money = Items.Info(info.itemID), math.max(GetMoney() or 0, 1)
    local total = up.kind == "equip" and not up.off and not up.later and ns.Judge.Total()
    local share, wealth = total and up.gain / total, brings / money
    local needs, level = select(5, C_Item.GetItemInfo(info.hyperlink)), UnitLevel("player") or 1
    local old = type(needs) == "number" and needs > 1 and level - needs >= OLD_LEVELS
    if old then rows[#rows + 1] = { "Made for level " .. needs, "you are " .. level .. ", so it may not last" } end
    rows[#rows + 1] = { "Auction it", ("about %s, %s"):format(Items.ShortMoney(brings), wealth >= 1 and "more than all your gold"
        or ("%d%% of your gold"):format(math.max(1, wealth * 100 + 0.5))), "auction" }
    if item.bind == ON_EQUIP and not info.isBound then after[1] = { "Once you equip it", "you can't auction it anymore" } end
    if share then
        local pick, why
        if share >= 0.03 then pick, why = "Equip it", "a big step up"
        elseif share < 0.01 then
            if wealth >= 0.1 then pick, why = "Auction it", "small step up, good gold" else pick, why = "Equip it", "the gold is small change" end
        elseif wealth >= 0.5 then pick, why = "Auction it", "fair step up, a lot of gold"
        elseif wealth < 0.15 then pick, why = "Equip it", "fair step up, little gold"
        elseif old then pick, why = "Auction it", "good gold, and you'll likely replace it"
        else pick, why = "Close call", "both are worth it" end
        after[#after + 1] = { "Stash's pick", pick .. ": " .. why, "hint" }
    end
    return rows, after
end

---------------------------------------------------------------- recipes
-- Recipes for a profession this character has: may it be learned now, later or
-- is it known already? The game says so in the recipe's own tooltip.
local Recipes = {}
ns.Recipes = Recipes
local RECIPE_CLASS = 9
-- Kind of recipe -> the profession's skill line.
local LINES = { 165, 197, 202, 164, 185, 171, 129, 333, 356, 755 }
local learnable = {}
for _, event in ipairs({ "SKILL_LINES_CHANGED", "NEW_RECIPE_LEARNED", "BAG_UPDATE_DELAYED", "PLAYER_LEVEL_UP", "PACKRAT_SETTING", "PACKRAT_STORAGE" }) do
    ns.On(event, function() learnable = {} end)
end

-- Skill and name of a profession, or nil without it.
local skills = {}
ns.On("SKILL_LINES_CHANGED", function() skills = {} end)
local function readSkill(line)
    if C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID then
        local ok, info = pcall(C_SkillInfo.GetSkillLineInfoByID, line)
        if ok and info and (info.rank or 0) > 0 then return info.rank, info.name end
    end
    if GetProfessions and GetProfessionInfo then
        for _, index in pairs({ GetProfessions() }) do
            local name, _, rank, _, _, _, id = GetProfessionInfo(index)
            if id == line and (rank or 0) > 0 then return rank, name end
        end
    end
end

local function skill(line)
    if not skills[line] then skills[line] = { readSkill(line) } end
    return skills[line][1], skills[line][2]
end
Recipes.Skill = skill

---------------------------------------------------------------- materials of your own
-- Who works with a material, by its kind; and for the common ones between which skills
-- it is worth having. Skills are about right: enough to say keep it or let it go.
local BLACKSMITH, LEATHER, ALCHEMY, COOK, MINER, TAILOR, ENGINEER, ENCHANT, JEWEL, FIRST_AID = 164, 165, 171, 185, 186, 197, 202, 333, 755, 129
local TRADE = { [TAILOR] = "Tailoring", [LEATHER] = "Leatherworking", [BLACKSMITH] = "Blacksmithing", [ENGINEER] = "Engineering", [MINER] = "Mining",
    [JEWEL] = "Jewelcrafting", [ALCHEMY] = "Alchemy", [ENCHANT] = "Enchanting", [FIRST_AID] = "First Aid", [COOK] = "Cooking" }
Recipes.TRADE = TRADE
local METAL = { BLACKSMITH, ENGINEER, JEWEL }
local KIND_OF = { [1] = { ENGINEER }, [5] = { TAILOR }, [6] = { LEATHER }, [7] = METAL, [8] = { COOK }, [9] = { ALCHEMY },
    [10] = { BLACKSMITH, LEATHER, TAILOR, ENGINEER, ALCHEMY, ENCHANT }, [12] = { ENCHANT } } -- by subclass
local TOP = 301 -- still in use at the highest skill
local RANGES = {}
for line, list in pairs({
    [ENCHANT] = {
        [247786] = { 1, 20 }, [10940] = { 1, 130 }, [11083] = { 130, 205 }, [11137] = { 180, 250 }, [11176] = { 250, TOP }, [16204] = { 275, TOP }, -- dusts
        [10938] = { 1, 130 }, [10939] = { 1, 130 }, [10998] = { 100, 180 }, [11082] = { 130, 180 }, [11134] = { 155, 225 }, [11135] = { 180, 225 },
        [11174] = { 205, 280 }, [11175] = { 225, 280 }, [16202] = { 250, TOP }, [16203] = { 275, TOP }, -- essences
        [10978] = { 1, 150 }, [11084] = { 100, 180 }, [11138] = { 155, 215 }, [11139] = { 180, 230 }, [11177] = { 215, 270 }, [11178] = { 230, 290 },
        [14343] = { 250, TOP }, [14344] = { 265, TOP }, [20725] = { 290, TOP } }, -- shards
    [FIRST_AID] = { [2589] = { 1, 100 }, [2592] = { 80, 185 }, [4306] = { 150, 240 }, [4338] = { 210, 300 }, [14047] = { 260, TOP } },
    [TAILOR] = { [2589] = { 1, 105 }, [2592] = { 75, 150 }, [4306] = { 125, 225 }, [4338] = { 175, 280 }, [14047] = { 250, TOP }, [10285] = { 210, 290 },
        [14227] = { 260, TOP }, [2320] = { 1, 110 }, [2321] = { 75, 175 }, [4291] = { 125, 225 }, [8343] = { 190, 290 }, [14341] = { 250, TOP }, -- threads
        [2324] = { 1, 150 }, [2604] = { 70, 200 }, [2605] = { 70, 200 }, [6260] = { 70, 200 }, [4340] = { 125, 230 }, [4341] = { 125, 240 }, [4342] = { 125, 240 },
        [6261] = { 125, 250 }, [2325] = { 140, 290 }, [10290] = { 200, 260 }, [3182] = { 125, 210 }, [4337] = { 150, 245 }, [14256] = { 250, TOP }, [14342] = { 250, TOP } },
    [LEATHER] = { [2934] = { 1, 50 }, [2320] = { 1, 110 }, [2321] = { 75, 175 }, [4291] = { 145, 230 }, [8343] = { 195, 290 }, [14341] = { 250, TOP }, [2325] = { 95, 290 }, [2318] = { 1, 110 }, [2319] = { 95, 170 }, [4234] = { 145, 230 }, [4304] = { 195, 285 }, [8170] = { 250, TOP },
        [783] = { 30, 120 }, [4232] = { 95, 170 }, [4235] = { 145, 230 }, [8169] = { 195, 280 }, [8171] = { 250, TOP } },
    [BLACKSMITH] = { [2770] = { 1, 110 }, [2840] = { 1, 110 }, [2771] = { 65, 200 }, [3576] = { 65, 200 }, [2841] = { 90, 200 }, [2772] = { 140, 235 }, [3575] = { 140, 215 },
        [3859] = { 160, 240 }, [3858] = { 190, 285 }, [3860] = { 190, 285 }, [10620] = { 250, TOP }, [12359] = { 250, TOP },
        [2835] = { 1, 65 }, [2836] = { 65, 130 }, [2838] = { 125, 205 }, [7912] = { 200, 265 }, [12365] = { 250, TOP } },
    [ENGINEER] = { [2770] = { 1, 110 }, [2840] = { 1, 110 }, [2771] = { 65, 180 }, [3576] = { 65, 180 }, [2841] = { 90, 180 }, [2772] = { 140, 215 }, [3575] = { 140, 215 },
        [3859] = { 160, 240 }, [3858] = { 175, 270 }, [3860] = { 175, 270 }, [10620] = { 250, TOP }, [12359] = { 250, TOP },
        [2835] = { 1, 75 }, [2836] = { 65, 145 }, [2838] = { 125, 205 }, [7912] = { 175, 255 }, [12365] = { 245, TOP } },
}) do
    for id, range in pairs(list) do
        RANGES[id] = RANGES[id] or {}
        RANGES[id][line] = range
    end
end
for id in pairs({ [3577] = 1, [6037] = 1, [2842] = 1, [2775] = 1, [2776] = 1, [7911] = 1, [11370] = 1, [11371] = 1, [12360] = 1, [12655] = 1 }) do RANGES[id] = {} end -- metals by level
local METALS = { [3577] = true, [6037] = true, [2842] = true, [2775] = true, [2776] = true, [7911] = true, [11370] = true, [11371] = true, [12360] = true, [12655] = true }

-- What each character can do, kept for the others: { [skill line] = skill }.
local KEEP_LINES = { BLACKSMITH, LEATHER, ALCHEMY, COOK, MINER, TAILOR, ENGINEER, ENCHANT, JEWEL, FIRST_AID, 182, 356, 393 } -- and herbalism, fishing, skinning
local ready = false -- the game knows the skills a moment after logging in
local function saveSkills()
    local char = ready and ns.Storage.Char()
    if not char then return end
    local list, any = {}, false
    for _, line in ipairs(KEEP_LINES) do
        local have = skill(line)
        if have then list[line], any = have, true end
    end
    local old = char.skills or {}
    local same = true
    for _, line in ipairs(KEEP_LINES) do same = same and old[line] == list[line] end
    char.skills = any and list or nil
    if not same then ns.Fire("PACKRAT_STORAGE") end
end
local saveSkillsSoon = ns.Debounce(1, saveSkills)
ns.On("SKILL_LINES_CHANGED", saveSkillsSoon)
ns.On("PLAYER_LOGIN", function() C_Timer.After(8, function() ready, skills = true, {} ns.Safe(saveSkills) end) end)

-- What your recipes really use, read when you open a profession window: for each
-- material how many of the recipes you know take it; below zero when all of them are gray.
local parts = {} -- recipe -> its materials, which never change
local made = {} -- recipe -> { what it makes, how many of each material }, the same
local GRAY = 3
local function readRecipes()
    local T, char = C_TradeSkillUI, ns.Storage.Char()
    if not char or not T or not T.GetRecipeInfo or not T.GetRecipeSchematic or not T.GetBaseProfessionInfo then return end
    if T.IsTradeSkillLinked and T.IsTradeSkillLinked() or T.IsTradeSkillGuild and T.IsTradeSkillGuild()
        or T.IsTradeSkillGuildMember and T.IsTradeSkillGuildMember() or T.IsNPCCrafting and T.IsNPCCrafting() then return end
    local base = T.GetBaseProfessionInfo()
    local line = base and base.professionID
    if not line or not TRADE[line] then return end
    local ids = T.GetAllRecipeIDs and T.GetAllRecipeIDs() or T.GetFilteredRecipeIDs and T.GetFilteredRecipeIDs() or {}
    local good, gray, known, names = {}, {}, 0, {}
    local book = {}
    for _, id in ipairs(ids) do
        ns.Breathe()
        local info = T.GetRecipeInfo(id)
        if info and info.learned then
            known = known + 1
            if info.name then names[info.name] = true end
            if not parts[id] then
                local fine, recipe = pcall(T.GetRecipeSchematic, id, false)
                local list, need = {}, {}
                for _, slot in ipairs(fine and recipe and recipe.reagentSlotSchematics or {}) do
                    for _, reagent in ipairs(slot.reagents or {}) do
                        if reagent.itemID then list[#list + 1] = reagent.itemID need[reagent.itemID] = slot.quantityRequired or 1 end
                    end
                end
                if #list > 0 then parts[id] = list made[id] = { recipe.outputItemID, need } end
            end
            local into = info.relativeDifficulty == GRAY and gray or good
            for _, item in ipairs(parts[id] or {}) do into[item] = (into[item] or 0) + 1 end
            local m = made[id]
            if m then book[#book + 1] = { name = info.name, out = m[1], need = m[2], diff = info.relativeDifficulty } end
        end
    end
    if known == 0 then return end
    char.books = char.books or {}
    local sig = {}
    for _, r in ipairs(book) do sig[#sig + 1] = (r.name or "") .. ":" .. tostring(r.diff) end
    sig = table.concat(sig, ",")
    char.bookSig = char.bookSig or {}
    local fresh = char.bookSig[line] ~= sig
    char.books[line], char.bookSig[line] = book, sig
    char.bookRank = char.bookRank or {}
    char.bookRank[line] = skill(line) -- the colours of the recipes hold for this skill
    if fresh then ns.Fire("PACKRAT_STORAGE") end
    char.learned = char.learned or {}
    char.learned[line] = names -- so that your other characters don't keep these for this one
    for item, n in pairs(gray) do good[item] = good[item] and good[item] + n or -n end
    char.uses = char.uses or {}
    local old, same = char.uses[line] or {}, true
    for item, n in pairs(good) do same = same and old[item] == n end
    for item in pairs(old) do same = same and good[item] ~= nil end
    char.uses[line] = good
    if not same then ns.Fire("PACKRAT_STORAGE") end
end
local readSoon = ns.Debounce(1, function() ns.Slowly("recipes", readRecipes) end)
for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "NEW_RECIPE_LEARNED" }) do ns.On(event, readSoon) end

-- Is a material still of use at this skill? "now", "later" or nil. Second: until, or from which skill.
local PER_LEVEL, BEHIND, AHEAD = 6, 60, 75
-- Every Engineering recipe a material goes into, also those not learned yet: { { skill, item, name, schematic } }.
local goesInto
local function engineering(id)
    if not goesInto then
        goesInto = {}
        for _, recipe in ipairs(ns.EngineerMakes or {}) do
            for i = 5, #recipe do
                goesInto[recipe[i]] = goesInto[recipe[i]] or {}
                table.insert(goesInto[recipe[i]], recipe)
            end
        end
    end
    return goesInto[id]
end
local GIVES, HIGH = 45, 225 -- about how long a recipe gives points; from here most need a schematic
-- What an engineer with this skill could still learn or level with. Recipes that need a
-- schematic don't count before HIGH: you may never find it.
local function ahead(id, have, char)
    local learned = char and char.learned and char.learned[ENGINEER]
    local now, later, list = nil, nil, {}
    for _, recipe in ipairs(engineering(id) or {}) do
        local from = recipe[1]
        if (not recipe[4] or have >= HIGH) and not (learned and learned[recipe[3]]) then
            if from <= have and have < math.min(from + GIVES, TOP) then now = math.max(now or 0, from + GIVES) list[#list + 1] = recipe
            elseif from > have and from <= have + AHEAD then later = math.min(later or TOP, from) list[#list + 1] = recipe end
        end
    end
    if now then return "now", math.min(now, TOP), list end
    if later then return "later", later, list end
    return nil, nil, list
end
local function fits(id, line, have, char)
    local known = char and char.uses and char.uses[line] and char.uses[line][id]
    if line == ENGINEER and not (known and known > 0) and engineering(id) then
        local when, limit = ahead(id, have, char)
        if when then return when, limit end
        if not (RANGES[id] and RANGES[id][line]) then return nil end
    end
    if known then
        if known < 0 then return nil end
        return "now", nil, known
    end
    local range = RANGES[id] and RANGES[id][line]
    if range then
        if have >= range[2] then return nil end
        if have < range[1] then return have + AHEAD >= range[1] and "later" or nil, range[1] end
        return "now", range[2]
    end
    local level = (Items.Info(id).level or 0) * PER_LEVEL
    if level < have - BEHIND then return nil end
    if level > have + 2 * AHEAD and have < 225 then return nil end
    if level > have + AHEAD and have < 225 then return "later" end
    return "now"
end

local function linesFor(id)
    local item = Items.Info(id)
    local lines = {}
    -- A recipe of yours says so: that beats every list.
    for who, char in pairs(ns.db.roster) do
        if who == ns.Storage.Me() or ns.Storage.MySide(who) then
            for line, uses in pairs(char.uses or {}) do if uses[id] then lines[line] = true end end
        end
    end
    for _, line in ipairs(RANGES[id] and next(RANGES[id]) and KEEP_LINES or {}) do if RANGES[id][line] then lines[line] = true end end
    if not next(lines) then
        for _, line in ipairs(METALS[id] and METAL or item.class == 7 and KIND_OF[item.subclass or 0] or {}) do lines[line] = true end
    end
    if engineering(id) then lines[ENGINEER] = true end
    local out = {}
    for _, line in ipairs(KEEP_LINES) do if lines[line] then out[#out + 1] = line end end
    return out[1] and out or nil
end

-- Everyone who can use a material: { { me, id, name, line, trade, have, when, limit } }. You first,
-- then who can use it now, the highest skill first. Kept until a skill or a setting changes.
local users = {}
for _, event in ipairs({ "SKILL_LINES_CHANGED", "PACKRAT_STORAGE", "PACKRAT_SETTING", "PLAYER_LEVEL_UP" }) do ns.On(event, function() users = {} end) end
function Recipes.Users(id)
    if users[id] then return users[id] end
    local out = {}
    local lines = linesFor(id)
    if not lines then users[id] = out return out end
    if not Items.Info(id).name then return out end
    for _, line in ipairs(lines) do
        local have, name = skill(line)
        local when, limit, known
        if have then when, limit, known = fits(id, line, have, ns.Storage.Char()) end
        if when then out[#out + 1] = { me = true, name = "You", line = line, trade = name or TRADE[line], have = have, when = when, limit = limit, known = known } end
    end
    if ns.Get("altCrafts") then
        for who, char in pairs(ns.db.roster) do
            if who ~= ns.Storage.Me() and char.skills and ns.Storage.MySide(who) then
                for _, line in ipairs(lines) do
                    local have = char.skills[line]
                    local when, limit, known
                    if have then when, limit, known = fits(id, line, have, char) end
                    if when then out[#out + 1] = { id = who, name = ns.Storage.ColoredName(who), line = line, trade = TRADE[line], have = have, when = when, limit = limit, known = known } end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if (a.me or false) ~= (b.me or false) then return a.me or false end
        if a.when ~= b.when then return a.when == "now" end
        if (a.line == MINER) ~= (b.line == MINER) then return b.line == MINER end -- what it is made into says more
        if (a.known ~= nil) ~= (b.known ~= nil) then return a.known ~= nil end
        if a.have ~= b.have then return a.have > b.have end
        if a.name ~= b.name then return a.name < b.name end
        return a.line < b.line
    end)
    users[id] = out
    return out
end

-- Name and skill of your own profession that works with it, or nil.
function Recipes.Mine(id)
    if not ns.Get("keepMine") then return nil end
    local first = Recipes.Users(id)[1]
    if first and first.me then return first.trade, first.have, first end
end
-- How many of a material are enough: a few stacks to level with, one when it is only for later.
-- Second: how many you have. What lies with your other characters only counts when you don't
-- level with it yourself: their ore doesn't make your bolts. nil without a limit or a user.
function Recipes.Enough(id)
    local limit, first = ns.Get("matStacks"), Recipes.Users(id)[1]
    if limit == 0 or not first then return nil end
    local now, total = false, 0
    for _, user in ipairs(Recipes.Users(id)) do now = now or user.when == "now" end
    local own = first.me and first.when == "now"
    for who, held in pairs(ns.Storage.Owned(id) or {}) do
        if who == ns.Storage.Me() or not own and ns.Storage.MySide(who) then total = total + (held.bags or 0) + (held.bank or 0) end
    end
    return (now and limit or 1) * math.max(Items.Info(id).stack or 1, 1), total
end
function Recipes.Surplus(id)
    local enough, total = Recipes.Enough(id)
    return enough and math.max(0, total - enough) or 0
end
-- Does anyone of yours still want it? count: a stack that could go when there is more than
-- enough; taken: how many others of it go already.
function Recipes.Wanted(id, count, taken)
    if not ns.Get("keepMine") or not Recipes.Users(id)[1] then return false end
    return not count or Recipes.Surplus(id) - (taken or 0) < count
end

-- What it is for, when nobody of yours can use it: "Tailoring", else nil. Second: someone
-- of yours has that profession, but is past it.
function Recipes.Others(id)
    if Recipes.Users(id)[1] then return nil end
    local names, past, early = {}, nil, nil
    for _, line in ipairs(linesFor(id) or {}) do
        local have, name = skill(line)
        if have then
            local range = RANGES[id] and RANGES[id][line]
            local soon = range and have < range[1] or not range and (Items.Info(id).level or 0) * PER_LEVEL > have
            if line == ENGINEER and not range and engineering(id) then
                soon = false
                for _, recipe in ipairs(engineering(id)) do soon = soon or recipe[1] > have end
            end
            if soon then early = (name or TRADE[line]) .. " " .. have else past = (name or TRADE[line]) .. " " .. have end
        end
        if line ~= JEWEL and #names < 3 then names[#names + 1] = TRADE[line] end
    end
    return names[1] and table.concat(names, ", ") or nil, past, early
end

-- Stone a blacksmith turns into his own weapon stone: { raw stone, skill, level, damage, sharp, blunt }.
local STONES = {
    { 2835, 1, 1, 2, "Rough Sharpening Stone", "Rough Weightstone" },
    { 2836, 65, 5, 3, "Coarse Sharpening Stone", "Coarse Weightstone" },
    { 2838, 125, 15, 4, "Heavy Sharpening Stone", "Heavy Weightstone" },
    { 7912, 200, 25, 6, "Solid Sharpening Stone", "Solid Weightstone" },
    { 12365, 250, 35, 8, "Dense Sharpening Stone", "Dense Weightstone" },
}
local SHARP, BLUNT = { [0] = true, [1] = true, [6] = true, [7] = true, [8] = true, [15] = true }, { [4] = true, [5] = true, [10] = true, [13] = true }
-- Which of the two fits what you hold.
local function held()
    local sharp, blunt
    for _, slot in ipairs({ 16, 17 }) do
        local id = GetInventoryItemID and GetInventoryItemID("player", slot)
        if id then
            local _, _, _, _, _, class, sub = C_Item.GetItemInfoInstant(id)
            if class == 2 then sharp, blunt = sharp or SHARP[sub], blunt or BLUNT[sub] end
        end
    end
    return sharp, blunt
end
-- The best weapon stone you can make and use, when this is the stone for it; else nil.
function Recipes.Stone(id)
    local have = ns.Get("keepMine") and skill(BLACKSMITH)
    if not have then return nil end
    local level, best = UnitLevel("player") or 1, nil
    for _, stone in ipairs(STONES) do
        if have >= stone[2] and level >= stone[3] then best = stone end
    end
    return best and best[1] == id and best or nil
end
function Recipes.StoneRows(id)
    local stone = Recipes.Stone(id)
    if not stone then return nil end
    local sharp, blunt = held()
    local name = sharp and not blunt and stone[5] or blunt and not sharp and stone[6] or stone[5]
    local rows = { { "Keep, make your own", name, "keep" } }
    if not sharp and not blunt then rows[#rows + 1] = { "For a mace or staff", stone[6] }
    elseif sharp and blunt then rows[#rows + 1] = { "For your blunt weapon", stone[6] } end
    rows[#rows + 1] = { "What it does", ("+%d weapon damage for 30 minutes"):format(stone[4]) }
    local top = stone == STONES[#STONES]
    if (UnitLevel("player") or 1) < 60 then rows[#rows + 1] = { "Leveling", "worth using on quests and dungeons" } end
    if top then
        rows[#rows + 1] = { "Raids", "good and cheap to use" }
        rows[#rows + 1] = { "Better for raids", "Elemental Sharpening Stone, +2% crit" }
        rows[#rows + 1] = { " ", "needs Blacksmithing 300 and its plan from Molten Core" }
    else rows[#rows + 1] = { "Raids", "too weak, a higher stone comes later" } end
    return rows
end

---------------------------------------------------------------- what your own recipes make of a material
local FIRST_AID_LINE, EXPLOSIVE = 129, 2
local ELIXIR, FLASK, POTION, FOOD, BANDAGE = 2, 3, 1, 5, 7
local RAID_LEVEL, MADE_SHOWN = 35, 2
-- What the thing made says it does, in one short line; second: whether it feeds you well.
local function effect(out)
    local data = C_TooltipInfo and C_TooltipInfo.GetHyperlink and C_TooltipInfo.GetHyperlink("item:" .. out)
    local start = ITEM_SPELL_TRIGGER_ONUSE or "Use:"
    for _, line in ipairs(data and data.lines or {}) do
        local text = line.leftText
        if text and not ns.Hidden(text) and text:sub(1, #start) == start then
            local gain = text:match("[Ww]ell [Ff]ed and gain (.-)%.")
            if gain then return "well fed: " .. gain, true end
            text = text:sub(#start + 1):gsub("^%s+", ""):gsub("%.%s.*$", ""):gsub("%.$", "")
            if #text > 52 then text = text:sub(1, 52):gsub("%s+%S*$", "") .. "..." end
            return text, false
        end
    end
end
local function about(recipe)
    local out = recipe.out
    if not out then return { does = "an enchant or a change to gear" } end
    local item = Items.Info(out)
    local does, fed = effect(out)
    local class, sub, level = item.class, item.subclass, item.reqLevel or 0
    local raid = false
    if class == 0 then
        raid = (sub == ELIXIR or sub == FLASK or sub == POTION) and level >= RAID_LEVEL or sub == FOOD and fed and level >= RAID_LEVEL
        for _, stone in ipairs(STONES) do
            if level >= RAID_LEVEL and (recipe.name == stone[5] or recipe.name == stone[6]) then raid = true end
        end
    elseif class == 7 and sub == EXPLOSIVE then raid = level >= RAID_LEVEL or (item.level or 0) >= 45
    elseif not does and (class == 2 or class == 4) then does = level > 0 and "gear for level " .. level or "gear"
    elseif not does and class == 1 then does = "a bag" end
    return { does = does or "", raid = raid and true or false }
end
-- Your recipes that take this material, the ones worth most to you first.
local known = {}
for _, event in ipairs({ "SKILL_LINES_CHANGED", "PACKRAT_STORAGE", "PACKRAT_SETTING", "PLAYER_LEVEL_UP", "GET_ITEM_INFO_RECEIVED" }) do ns.On(event, function() known = {} end) end
local function recipesFor(id)
    if known[id] then return known[id] end
    local char, list = ns.Storage.Char(), {}
    if not char or not ns.Get("keepMine") then return list end
    known[id] = list
    for line, book in pairs(char.books or {}) do
        local have = skill(line)
        for _, recipe in ipairs(have and book or {}) do
            if recipe.need[id] and recipe.out ~= id then
                local what = about(recipe)
                what.recipe, what.line = recipe, line
                list[#list + 1] = what
            end
        end
    end
    table.sort(list, function(a, b)
        if (a.raid or false) ~= (b.raid or false) then return a.raid or false end
        local x, y = a.recipe.diff or 3, b.recipe.diff or 3
        if x ~= y then return x < y end
        return (a.recipe.name or "") < (b.recipe.name or "")
    end)
    return list
end
-- Raid things you can't make yet, but soon: { profession, from skill, what it becomes }.
local SOON = { [7067] = { BLACKSMITH, 250, "Elemental Sharpening Stone" } }
local function soon(id)
    local want = SOON[id]
    local have = want and ns.Get("keepMine") and skill(want[1])
    return have and have >= want[2] and want or nil
end
-- A material to hold on to for a raid: the name of what it makes, else nil.
function Recipes.ForRaid(id)
    local first = recipesFor(id)[1]
    if first and first.raid then return first.recipe.name end
    local want = soon(id)
    return want and want[3] or nil
end
local WORTH = { [0] = "gives skill-ups", [1] = "often gives skill-ups", [2] = "rarely gives skill-ups", [3] = "no more skill-ups" }
-- Ore becomes a bar first: what the bar makes is what you want to know.
local BARS = { [2770] = { 2840, "Copper Bar" }, [2771] = { 3576, "Tin Bar" }, [2775] = { 2842, "Silver Bar" }, [2772] = { 3575, "Iron Bar" },
    [2776] = { 3577, "Gold Bar" }, [3858] = { 3860, "Mithril Bar" }, [7911] = { 6037, "Truesilver Bar" }, [10620] = { 12359, "Thorium Bar" } }
function Recipes.MakesRows(id)
    local bar = BARS[id]
    if bar and ns.Get("keepMine") and skill(MINER) and (skill(ENGINEER) or skill(BLACKSMITH)) then
        local rows = Recipes.MakesRows(bar[1])
        table.insert(rows, 1, { "Smelt it first", bar[2] .. ", at a forge" })
        return rows
    end
    local rows, list, stone = {}, {}, Recipes.Stone(id)
    for _, what in ipairs(recipesFor(id)) do -- the weapon stone is told about already
        if not stone or what.recipe.name ~= stone[5] and what.recipe.name ~= stone[6] then list[#list + 1] = what end
    end
    for i = 1, math.min(#list, MADE_SHOWN) do
        local what = list[i]
        local need = what.recipe.need[id]
        rows[#rows + 1] = { ("Makes %s%s"):format(what.recipe.name or "something", need > 1 and " (" .. need .. " each)" or ""), what.does }
        local skills = WORTH[what.recipe.diff or 3] or ""
        rows[#rows + 1] = { "   ", what.raid and skills .. ", good for raids" or skills }
    end
    if #list > MADE_SHOWN then rows[#rows + 1] = { "   ", ("and %d more of your recipes"):format(#list - MADE_SHOWN) } end
    -- Engineering you have not learned yet.
    local have = ns.Get("keepMine") and skill(ENGINEER)
    if have and engineering(id) then
        local _, _, coming = ahead(id, have, ns.Storage.Char())
        for i = 1, math.min(#coming, 3) do
            rows[#rows + 1] = { i == 1 and "You could still make" or "   ", ("%s, %s %d"):format(coming[i][3], coming[i][1] > have and "from Engineering" or "Engineering", coming[i][1]) }
        end
        if #coming > 3 then rows[#rows + 1] = { "   ", ("and %d more"):format(#coming - 3) } end
    end
    local want = soon(id)
    if want and not (list[1] and list[1].recipe.name == want[3]) then
        rows[#rows + 1] = { "For raids", "goes into " .. want[3] .. " at 300" }
    end
    -- A profession of yours works with it, but has not been looked at yet.
    if not recipesFor(id)[1] then
        local char = ns.Storage.Char()
        for _, line in ipairs(ns.Get("keepMine") and linesFor(id) or {}) do
            local have, name = skill(line)
            if have and line ~= MINER and char and not (char.books and char.books[line]) then
                rows[#rows + 1] = { "What it makes", ("open your %s window once"):format(name or TRADE[line]) }
                break
            end
        end
    end
    return rows
end

-- What a cooking material turns into: { dish, how many it takes, skill to make, no skill-ups from, what it gives }.
local DISHES = { [12205] = { "Spider Sausage", 2, 200, 280, "+15 Stamina for 15 min, +5% XP from kills" } }
function Recipes.DishRows(id, rows)
    local dish, have = DISHES[id], skill(COOK)
    local char = ns.Storage.Char()
    if not dish or not have or char and char.books and char.books[COOK] then return rows end
    local function add(left, right) rows[#rows + 1] = { left, right } end
    add("Cooks into", ("%s (%d for one)"):format(dish[1], dish[2]))
    add("What it does", dish[5])
    if have < dish[3] then add("Cooking skill", ("you can make it at %d"):format(dish[3]))
    else add("Cooking skill", have < dish[4] and ("still gives skill-ups until %d"):format(dish[4]) or "no more skill-ups for you") end
    add("Leveling", (UnitLevel("player") or 1) < 60 and "good, for the 5% XP" or "you're 60, the XP is no use")
    add("Raids", "a small buff, use stronger food if you have it")
    return rows
end

-- The advice for a material someone of yours can use, as rows; nil when nobody can.
local MAX_USERS = 5
function Recipes.UseRows(id)
    local list = ns.Get("keepMine") and Recipes.Users(id) or {}
    local first = list[1]
    if not first then return nil end
    local function about(user)
        if user.known then return ", " .. user.known .. (user.known == 1 and " recipe uses it" or " recipes use it") end
        if not user.limit then return user.when == "later" and ", for later" or "" end
        if user.when == "later" then return ", from about " .. user.limit end
        return user.limit < TOP and ", good until about " .. user.limit or ""
    end
    local rows
    if first.me then rows = { { "Keep for " .. first.trade, "your skill is " .. first.have .. about(first), "keep" } }
    else rows = { { "Send it to " .. first.name, first.trade .. " " .. first.have .. about(first), "hint" } } end
    if #list > 1 then
        for i = 2, math.min(#list, MAX_USERS) do
            rows[#rows + 1] = { i == 2 and "Can use it too" or " ", ("%s, %s %d%s"):format(list[i].name, list[i].trade, list[i].have, list[i].when == "later" and ", later" or "") }
        end
        if #list > MAX_USERS then rows[#rows + 1] = { " ", ("and %d more"):format(#list - MAX_USERS) } end
    end
    return first.me and first.line == COOK and Recipes.DishRows(id, rows) or rows
end

---------------------------------------------------------------- enchanting: what gear turns into
-- By item level: dust, how much on average and the range; essence, how much; shard; and
-- the chance of dust, essence and shard from green armor (a weapon swaps the first two).
local Enchant = {}
ns.Enchant = Enchant
local INTO = {
    { 10940, 1.5, "1-2", 10938, 1.5, "1-2", nil, 0.80, 0.20, 0 }, { 10940, 2.5, "2-3", 10939, 1.5, "1-2", 10978, 0.75, 0.20, 0.05 },
    { 10940, 5, "4-6", 10998, 1.5, "1-2", 10978, 0.75, 0.15, 0.10 }, { 11083, 1.5, "1-2", 11082, 1.5, "1-2", 11084, 0.75, 0.20, 0.05 },
    { 11083, 3.5, "2-5", 11134, 1.5, "1-2", 11138, 0.75, 0.20, 0.05 }, { 11137, 1.5, "1-2", 11135, 1.5, "1-2", 11139, 0.75, 0.20, 0.05 },
    { 11137, 3.5, "2-5", 11174, 1.5, "1-2", 11177, 0.75, 0.20, 0.05 }, { 11176, 1.5, "1-2", 11175, 1.5, "1-2", 11178, 0.75, 0.20, 0.05 },
    { 11176, 3.5, "2-5", 16202, 1.5, "1-2", 14343, 0.75, 0.20, 0.05 }, { 16204, 1.5, "1-2", 16203, 1.5, "1-2", 14344, 0.75, 0.20, 0.05 },
    { 16204, 3.5, "2-5", 16203, 2, "1-3", 14344, 0.75, 0.20, 0.05 },
}
local WEAPON_CLASS, ARMOR_CLASS, GREEN, BLUE, EPIC = 2, 4, 2, 3, 4
local function bracket(item)
    local level = item.level or 0
    if level < 5 then return nil end
    return INTO[level <= 15 and 1 or math.min(#INTO, math.ceil((level - 15) / 5) + 1)]
end
function Enchant.EachMaterial(fn)
    for _, into in ipairs(INTO) do
        for _, at in ipairs({ 1, 4, 7 }) do if into[at] then fn(into[at]) end end
    end
end
-- What the materials of one piece are worth, and what you will most likely get.
function Enchant.Yield(id, link, quality)
    local item = Items.Info(id)
    if item.class ~= WEAPON_CLASS and item.class ~= ARMOR_CLASS then return nil end
    quality = quality or item.quality or 0
    if quality < GREEN or quality > EPIC then return nil end
    local into, worth, likely = bracket(item), nil, nil
    if into and quality == BLUE and into[7] then
        local shard = ns.Prices.AuctionID(into[7])
        worth, likely = shard, { into[7], "1" }
    elseif into and quality == GREEN then
        local dust, essence, shard = ns.Prices.AuctionID(into[1]), ns.Prices.AuctionID(into[4]), into[7] and ns.Prices.AuctionID(into[7])
        local weapon = item.class == WEAPON_CLASS
        local d, e = weapon and into[9] or into[8], weapon and into[8] or into[9]
        likely = weapon and { into[4], into[6] } or { into[1], into[3] }
        if dust and essence then worth = math.floor(d * into[2] * dust + e * into[5] * essence + into[10] * (shard or 0)) end
    end
    return worth or ns.Prices.AuctionatorDisenchant(link), likely
end

-- Who of yours can disenchant: "me", the id of another character, or nil. In Forever
-- any enchanter can disenchant everything, so the skill does not matter.
function Enchant.Who(bound, owner)
    owner = owner or ns.Storage.Me()
    local me = ns.Storage.Me()
    local mine = skill(ENCHANT) or ns.Prices.CanDisenchant()
    if bound then
        if owner == me then return mine and "me" or nil end
        local char = ns.Storage.Char(owner)
        return char and char.skills and char.skills[ENCHANT] and owner or nil
    end
    if mine then return "me" end
    if not ns.Get("altCrafts") then return nil end
    local best, most
    for who, char in pairs(ns.db.roster) do
        local have = char.skills and char.skills[ENCHANT]
        if who ~= me and have and ns.Storage.MySide(who) and (not most or have > most) then best, most = who, have end
    end
    return best
end

-- The best thing to do with one piece of gear, by price: "disenchant", "auction" or
-- "vendor"; nil when a price is missing that could change it. All three amounts are what you keep.
local GAIN = 1.1 -- disenchanting must beat selling by a tenth
-- Who of yours levels Enchanting with a material: "now", or "later" when that is not far off. Or nil.
local function levelsWith(id, when)
    if not id or not ns.Get("keepMine") then return nil end
    for _, user in ipairs(Recipes.Users(id)) do if user.line == ENCHANT and user.when == when then return user end end
end
-- Dust and essence of one piece: whoever can level with either.
local function levelsWithAny(item, likely)
    local into = bracket(item)
    for _, when in ipairs({ "now", "later" }) do
        local user = levelsWith(likely and likely[1], when)
            or into and (item.quality or 0) == GREEN and (levelsWith(into[1], when) or levelsWith(into[4], when))
        if user then return user end
    end
end
-- When nobody can use them, now or soon: the enchanter of yours who is closest, as
-- { name, have, from } when the materials are too high, { name, have, past } when too low.
function Enchant.NoUse(likely)
    local range = likely and RANGES[likely[1]] and RANGES[likely[1]][ENCHANT]
    if not range then return nil end
    local best
    local function look(name, have)
        if not have then return end
        local early = have < range[1]
        -- Somebody who may still get there says more than somebody who is past it.
        if not best or early and (best.past or have > best.have) then best = { name = name, have = have, from = early and range[1] or nil, past = not early and range[2] or nil } end
    end
    look(nil, (skill(ENCHANT)))
    if ns.Get("altCrafts") then
        for who, char in pairs(ns.db.roster) do
            if who ~= ns.Storage.Me() and char.skills and ns.Storage.MySide(who) then look(ns.Storage.ColoredName(who), char.skills[ENCHANT]) end
        end
    end
    return best
end
-- For them the materials are worth what they cost to buy, and a bit more for the trouble saved.
-- cost: nil when it is not known. Then only cheap gear is worth it.
local MORE, LITTLE, CHEAP = 1.5, 500, 2500
local SOON = 25 -- skill points: closer than that is worth saving for
local function worthLearning(sale, cost)
    if not cost then return sale <= CHEAP end
    return sale <= math.max(cost * MORE, cost + LITTLE)
end
function Enchant.Best(id, link, quality, bound, owner)
    local item = Items.Info(id)
    local out = { vendor = item.price or 0 }
    if not item.name or not item.price then return nil end
    bound = bound or item.bind == 1 or item.bind == 4
    local worth, likely = Enchant.Yield(id, link, quality)
    local user = levelsWithAny(item, likely)
    out.who = (user or worth and worth > 0) and Enchant.Who(bound, owner) or nil
    out.likely, out.bound = likely, bound
    if out.who and worth then out.disenchant = ns.Prices.AfterCut(worth) end
    local auction = not bound and ns.Prices.Auction(link)
    if auction then out.auction = ns.Prices.AfterCut(auction) end
    out.unsure = not bound and not auction -- nobody knows what it sells for
    -- An auction that isn't worth its deposit is no option, so it is not what disenchanting has to beat.
    local good = out.auction and ns.Prices.BeatsVendor(out.auction - out.vendor, out.vendor)
    local sale = good and out.auction or out.vendor
    out.sale, out.how = sale, good and "an auction" or "a vendor"
    out.user = out.who and user or nil
    out.cost = worth
    local soon = out.user and out.user.when == "later"
    -- Not another pile in the bank: only for soon, and only when there is not a stack of it yet.
    if soon and ((out.user.limit or 999) - out.user.have > SOON or Recipes.Surplus(likely[1]) > 0 or (select(2, Recipes.Enough(likely[1])) or 0) >= (Items.Info(likely[1]).stack or 20)) then
        soon, out.user, out.later = nil, nil, out.user
    elseif out.user and Recipes.Surplus(likely[1]) > 0 then out.user, out.plenty = nil, select(2, Recipes.Enough(likely[1])) end
    if out.user and (soon and worth and sale <= worth or not soon and worthLearning(sale, worth)) then
        out.best, out.learn, out.save = "disenchant", true, soon or nil
        if out.who ~= "me" and out.user.id and not bound then out.who = out.user.id end -- straight to whoever levels with it
    elseif out.disenchant and not out.unsure and out.disenchant > sale * GAIN then out.best = "disenchant"
    elseif good then out.best = "auction"
    elseif not out.unsure and out.vendor > 0 then out.best = "vendor" end
    if out.user and not out.learn and worth and sale > worth then out.left = sale - worth end -- sell it and buy them
    return out
end
function Enchant.LikelyText(likely) return likely and likely[2] .. " " .. (Items.Info(likely[1]).name or "...") or nil end

-- Three lesser essences make a greater one, and the other way around: which sells for more?
local PAIRS = { { 10938, 10939 }, { 10998, 11082 }, { 11134, 11135 }, { 11174, 11175 }, { 16202, 16203 } }
local ESSENCE = {}
for _, pair in ipairs(PAIRS) do ESSENCE[pair[1]], ESSENCE[pair[2]] = { pair, false }, { pair, true } end
function Enchant.SplitTip(id)
    local entry = ESSENCE[id]
    if not entry then return nil end
    local lesser, greater = ns.Prices.AuctionID(entry[1][1]), ns.Prices.AuctionID(entry[1][2])
    if not lesser or not greater then return nil end
    if entry[2] and lesser * 3 > greater * GAIN then return { "Before you sell", ("split it into 3 lesser ones, that's %s more"):format(Items.ShortMoney(ns.Prices.AfterCut(lesser * 3 - greater))) } end
    if not entry[2] and greater > lesser * 3 * GAIN then return { "Before you sell", ("turn 3 into a greater one, that's %s more"):format(Items.ShortMoney(ns.Prices.AfterCut(greater - lesser * 3))) } end
end

-- All gear in the bags and banks of all your characters, by what to do with it: { disenchant, auction,
-- vendor } with entries { id, link, count, owner, place, best }, the most money first; and how many
-- pieces are still loading or have no price. Nothing you wear, keep, or would wear is in it.
function Enchant.Everywhere()
    local out, loading, unknown = { disenchant = {}, auction = {}, vendor = {} }, 0, 0
    local me = ns.Storage.Me()
    for owner, char in pairs(ns.db.roster) do
        if owner == me or ns.Storage.MySide(owner) then
            for _, place in ipairs({ "bags", "bank" }) do
                for _, bag in ipairs(char[place] and char[place].list or {}) do
                    for slot, held in pairs(bag.items) do
                        ns.Breathe()
                        local quality = held.quality or 0
                        if quality >= GREEN and quality <= BLUE and held.link and not Items.IsKept(held.id) then
                            local _, _, _, _, _, class = C_Item.GetItemInfoInstant(held.id)
                            local item = (class == WEAPON_CLASS or class == ARMOR_CLASS) and Items.Info(held.id)
                            if item and not item.name then loading = loading + 1
                            elseif item and not ns.Quests.IsNeeded(held.id)
                                and not (owner == me and (ns.Upgrades.Of({ itemID = held.id, hyperlink = held.link, quality = quality, isBound = held.bound })
                                    or place == "bags" and ns.Cleanup.InSet(bag.id, slot))) then
                                local best = Enchant.Best(held.id, held.link, quality, held.bound, owner)
                                if best and best.best then
                                    local list = out[best.best]
                                    list[#list + 1] = { id = held.id, link = held.link, count = held.count, owner = owner, place = place, best = best,
                                        later = (item.reqLevel or 0) > (char.level or 60) and not ns.Upgrades.TooFar(item.reqLevel, char.level) and item.reqLevel or nil }
                                elseif best then unknown = unknown + 1 end
                            end
                        end
                    end
                end
            end
        end
    end
    for kind, list in pairs(out) do
        table.sort(list, function(a, b)
            local x, y = a.best[kind] or 0, b.best[kind] or 0
            if x ~= y then return x > y end
            if a.id ~= b.id then return a.id < b.id end
            return a.owner < b.owner
        end)
    end
    return out, loading, unknown
end

-- The lines of a recipe's tooltip, cleaned: { text, red, own }. What it makes is
-- described in between, with demands of its own; those lines are not "own". The
-- game puts them before "Use: Teaches you..." or after it. Second: where that line is.
local function sortLines(lines, id)
    local out, use, product = {}, nil, nil
    local kinds = Enum.TooltipDataLineType or {}
    local makes = (Items.Info(id).name or ""):match("[:\239\188\154]%s*([^:]+)$")
    for i, row in ipairs(lines) do
        local text = row.leftText
        text = text and not ns.Hidden(text) and text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", ""):gsub("%s+$", "") or ""
        local r, g, b = 1, 1, 1
        if row.leftColor and row.leftColor.GetRGB then r, g, b = row.leftColor:GetRGB() end
        out[i] = { text = text, red = r > 0.9 and g < 0.3 and b < 0.3, own = i > 1 }
        local start = ITEM_SPELL_TRIGGER_ONUSE or "Use:"
        if i > 1 and not use and (row.type and (row.type == kinds.ItemSpellTriggerLearn or row.type == kinds.ItemSpellTriggerOnUse) or text:sub(1, #start) == start) then use = i
        elseif i > 1 and not product and makes and text == makes then product = i end
    end
    if use then
        local from, to = product or use + 1, #out
        if product and product < use then to = use - 1 end
        for i = from, to do out[i].own = false end
        out[use].own = false
    end
    return out, use, product
end

-- For a class of yours? mine, file: its name here, and the game's own word for it.
local function forClass(lines, known, mine, file)
    local start = (ITEM_CLASSES_ALLOWED or "Classes: %s"):match("^(.-)%s*%%") or ""
    if start == "" then return true end
    local plain = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[file]
    for _, line in ipairs(lines) do
        if (line.own or not known) and line.text:sub(1, #start) == start then
            return mine ~= nil and line.text:find(mine, 1, true) ~= nil or plain ~= nil and line.text:find(plain, 1, true) ~= nil
        end
    end
    return true
end

-- Your other characters with the profession who don't know the recipe yet: who can learn it
-- now first, then the highest skill. { { name, have, now, sure } }
local function others(id, line, need, lines, product)
    local out = {}
    if not ns.Get("altCrafts") or not line or Items.Info(id).bind == 1 then return out end
    local makes = (Items.Info(id).name or ""):match("[:\239\188\154]%s*([^:]+)$")
    for who, char in pairs(ns.db.roster) do
        local have = who ~= ns.Storage.Me() and char.skills and ns.Storage.MySide(who) and char.skills[line]
        local learned = char.learned and char.learned[line]
        if have and not (learned and makes and learned[makes]) and forClass(lines, product, nil, char.class) then
            out[#out + 1] = { name = ns.Storage.ColoredName(who), have = have, now = have >= (need or 1), sure = learned ~= nil }
        end
    end
    table.sort(out, function(a, b)
        if a.now ~= b.now then return a.now end
        if a.have ~= b.have then return a.have > b.have end
        return a.name < b.name
    end)
    return out
end

-- { state = "learn" | "later" | "known" | "alt", name, have, need, why, others }; "alt": not for you, but
-- for another character of yours. nil for what is no recipe or for nobody of yours.
function Recipes.Of(id, link)
    if not ns.Get("learnHint") or not id or Items.Info(id).class ~= RECIPE_CLASS then return nil end
    if learnable[id] ~= nil then return learnable[id] or nil end
    local line = LINES[Items.Info(id).subclass or 0]
    local have, name = nil, nil
    if line then have, name = skill(line) end
    local data = C_TooltipInfo and C_TooltipInfo.GetHyperlink and C_TooltipInfo.GetHyperlink(link or "item:" .. id)
    if not data or not data.lines or #data.lines < 2 or not Items.Info(id).name then ns.wanted[id] = true return nil end -- still loading
    local lines, use, product = sortLines(data.lines, id)
    local called = name or line and TRADE[line]
    local function needs(text) return called and text:find(called, 1, true) and tonumber(text:match("%((%d+)%)")) end
    local need
    for _, own in ipairs({ true, false }) do -- the recipe's own demand; or else any, when what it makes can't be told apart
        for _, row in ipairs(lines) do
            if row.own == own and (own or not product) and not need then need = needs(row.text) end
        end
    end
    -- "Classes: Druid": a book for somebody else.
    local mine, file = UnitClass("player")
    local answer = (have or not line) and forClass(lines, product, mine, file)
        and (line or not (C_PlayerInfo and C_PlayerInfo.CanUseItem and C_PlayerInfo.CanUseItem(id) == false))
        and { state = "learn", name = name, have = have, need = need } or false
    if answer then
        -- However far off: it is for a profession you have, and you may not find it again.
        if need and need > have then answer.state = "later" end
        for _, row in ipairs(lines) do
            if ITEM_SPELL_KNOWN and row.text == ITEM_SPELL_KNOWN then answer.state = "known" break end
            if row.own and row.red and not needs(row.text) then
                answer.state = "later"
                answer.why = answer.why or row.text
            end
        end
        -- A book for no profession in particular: only when nothing stands in the way.
        -- And only when using it does something: some are for a quest, like the Libram of Resilience.
        if not line and (answer.state == "later" or use == nil) then answer = false end
    end
    local list = others(id, line, need, lines, product)
    if list[1] then
        if not answer or answer.state == "known" then answer = { state = "alt", known = answer and true or nil, name = TRADE[line], need = need } end
        answer.others = list
    end
    learnable[id] = answer
    return answer or nil
end

-- A pattern, recipe or blueprint for a profession of yours that you don't know yet,
-- whether you can learn it now or only later: the answer from Recipes.Of, or nil.
function Recipes.Needed(id, link)
    local recipe = Recipes.Of(id, link)
    if not recipe or recipe.state ~= "learn" and recipe.state ~= "later" then return nil end
    local item = Items.Info(id)
    if LINES[item.subclass or 0] or not (item.name or ""):find("^Blueprint") then return recipe end
    -- A blueprint the game files under no profession: only its tooltip says whose it is.
    local data = C_TooltipInfo and C_TooltipInfo.GetHyperlink and C_TooltipInfo.GetHyperlink(link or "item:" .. id)
    local first, second = GetProfessions()
    for _, index in pairs({ first, second }) do
        local name = GetProfessionInfo(index)
        for _, line in ipairs(data and data.lines or {}) do
            if name and line.leftText and line.leftText:find(name, 1, true) then return recipe end
        end
    end
    return nil
end

-- Rows for the tooltip, or nil.
function Recipes.Text(recipe)
    if not recipe then return nil end
    if recipe.state == "alt" then
        local rows, unsure = {}, false
        for n, other in ipairs(recipe.others) do
            if n > 3 then break end
            local text = other.now and ("can learn it, %s %d"):format(recipe.name, other.have) or ("needs %s %d, has %d"):format(recipe.name, recipe.need, other.have)
            rows[n] = { (n > 1 and "Also " or other.now and "Send it to " or "Keep for ") .. other.name, text, "keep" }
            unsure = unsure or not other.sure
        end
        if recipe.known then rows[#rows + 1] = { "You know it already", nil, "hint" } end
        if unsure then rows[#rows + 1] = { "Not sure they know it?", "open their profession window once", "hint" } end
        return rows
    end
    if recipe.state == "learn" then
        return { { "Learn it", recipe.name and ("you have %s %d"):format(recipe.name, recipe.have) or "you can use it now", "keep" } }
    end
    if recipe.state == "later" then
        if recipe.need and recipe.need > recipe.have then
            local rows = { { "Keep to learn later", ("needs %s %d, you have %d"):format(recipe.name, recipe.need, recipe.have), "keep" } }
            local other = recipe.others and recipe.others[1]
            if other and other.now then rows[2] = { "Or send it to", ("%s, %s %d"):format(other.name, recipe.name, other.have) } end
            return rows
        end
        return { { "Can't learn it yet", recipe.why, "hint" } }
    end
    return { { "Already learned", "you know this recipe", "hint" } }
end
