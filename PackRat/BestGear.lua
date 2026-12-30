-- The best gear you can get now: from bosses, quests, professions, vendors and
-- other drops, with where each comes from. The places are from QuestieDB (what
-- professions make is in CraftedData.lua), the stats from the game, and Judge.lua
-- weighs them against what you wear.
local _, ns = ...
local W = ns.W
local Best = {}
ns.BestGear = Best

local DUNGEONS = { [2437] = "Ragefire Chasm", [1581] = "The Deadmines", [718] = "Wailing Caverns", [209] = "Shadowfang Keep",
    [717] = "The Stockade", [719] = "Blackfathom Deeps", [721] = "Gnomeregan", [491] = "Razorfen Kraul", [796] = "Scarlet Monastery",
    [722] = "Razorfen Downs", [1337] = "Uldaman", [1176] = "Zul'Farrak", [2100] = "Maraudon", [1477] = "Sunken Temple",
    [1584] = "Blackrock Depths", [1583] = "Blackrock Spire", [2557] = "Dire Maul", [2017] = "Stratholme", [2057] = "Scholomance",
    [2159] = "Onyxia's Lair", [2717] = "Molten Core", [2677] = "Blackwing Lair", [1977] = "Zul'Gurub", [3429] = "Ruins of Ahn'Qiraj",
    [3428] = "Temple of Ahn'Qiraj", [3456] = "Naxxramas" }

local WEAPON, ARMOR = 2, 4
-- Places on the body, in the order they are listed.
local SLOTS = { { "Head", "INVTYPE_HEAD" }, { "Neck", "INVTYPE_NECK" }, { "Shoulders", "INVTYPE_SHOULDER" }, { "Back", "INVTYPE_CLOAK" },
    { "Chest", "INVTYPE_CHEST", "INVTYPE_ROBE" }, { "Wrists", "INVTYPE_WRIST" }, { "Hands", "INVTYPE_HAND" }, { "Waist", "INVTYPE_WAIST" },
    { "Legs", "INVTYPE_LEGS" }, { "Feet", "INVTYPE_FEET" }, { "Ring", "INVTYPE_FINGER" }, { "Trinket", "INVTYPE_TRINKET" },
    { "One-hand and main hand", "INVTYPE_WEAPON", "INVTYPE_WEAPONMAINHAND" }, { "Two-hand", "INVTYPE_2HWEAPON" },
    { "Off hand and shield", "INVTYPE_SHIELD", "INVTYPE_HOLDABLE", "INVTYPE_WEAPONOFFHAND" },
    { "Ranged", "INVTYPE_RANGED", "INVTYPE_RANGEDRIGHT", "INVTYPE_THROWN" } }
local SLOT_OF = {}
for i, slot in ipairs(SLOTS) do
    for n = 2, #slot do SLOT_OF[slot[n]] = i end
end

local SHOWN, BELOW = 3, 8 -- listed, item levels under your level
local PER_SLOT = { 14, 10, 8, 16 } -- looked at in each slot, by kind of place; quests count apart
local STEP, AT_ONCE, PATIENCE = 0.2, 2, 8 -- item info is asked for slowly: seconds, items, seconds

local function database() return ns.Quests.Database and ns.Quests.Database() end

---------------------------------------------------------------- where it comes from
-- "Boss, Dungeon" for a named drop.
local function boss(db, id)
    local drops = db.Item.npcDrops(id)
    if not drops or #drops == 0 or #drops > 3 then return nil end
    local zone = db.Npc.zoneID(drops[1])
    local name = DUNGEONS[zone] and db.Npc.name(drops[1])
    return name and name .. ", " .. DUNGEONS[zone] or nil
end
-- A quest you can still do that gives it.
local function quest(db, id)
    for _, q in ipairs(db.Item.questRewards(id) or {}) do
        local name = ns.Quests.Reward(q)
        if name then return "Quest: " .. name end
    end
end

local function place(zone)
    if not zone or zone <= 0 then return nil end
    return DUNGEONS[zone] or C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(zone) or nil
end

-- { [item] = { line, skill } } of what professions make, read once.
local made, random
local function crafted(id)
    if not made then
        made = {}
        for line, list in pairs(ns.CraftedData or {}) do
            for item, skill in list:gmatch("(%d+):(%d+)") do made[tonumber(item)] = { line, tonumber(skill) } end
        end
    end
    return made[id]
end
local function isRandom(id)
    if not random then
        random = {}
        for item in (ns.RandomGear or ""):gmatch("%d+") do random[tonumber(item)] = true end
    end
    return random[id]
end

local TRADES = { [164] = "Blacksmithing", [165] = "Leatherworking", [171] = "Alchemy", [197] = "Tailoring", [202] = "Engineering", [333] = "Enchanting" }
local function making(id)
    local how = crafted(id)
    return how and TRADES[how[1]] .. " (" .. how[2] .. ")" or nil
end

-- Somebody of your side who sells it: "Name, Place".
local function vendor(db, id)
    local sellers = db.Item.vendors(id)
    if not sellers then return nil end
    local mine = UnitFactionGroup("player") == "Alliance" and "A" or "H"
    for _, who in ipairs(sellers) do
        local ok, friend = pcall(db.Npc.Get or error, who, "friendlyToFaction")
        if ok and type(friend) == "string" and friend:find(mine, 1, true) then
            local name, at = db.Npc.name(who), place(db.Npc.zoneID(who))
            if name then return at and name .. ", " .. at or name end
        end
    end
end

-- Everything else that drops it: rare creatures, a dungeon's smaller ones, chests, or anywhere.
local function world(db, id)
    local drops = db.Item.npcDrops(id)
    if drops and #drops > 0 then
        local zone = db.Npc.zoneID(drops[1])
        if #drops <= 3 then
            local name, at = db.Npc.name(drops[1]), place(zone)
            return name and (at and name .. ", " .. at or name) or nil
        end
        for i = 2, math.min(#drops, 6) do
            if db.Npc.zoneID(drops[i]) ~= zone then return "World drop" end
        end
        return place(zone) and "Many creatures, " .. place(zone) or "World drop"
    end
    local chests = db.Item.objectDrops and db.Item.objectDrops(id)
    if chests and #chests > 0 then
        local at = db.Object and db.Object.zoneID and place(db.Object.zoneID(chests[1]))
        return at and "Chest, " .. at or "Chest"
    end
end

-- Where to get it, and which kind of place: 1 boss or quest, 2 crafted, 3 vendor, 4 other drops.
local function source(db, id)
    local from = boss(db, id) or quest(db, id)
    if from then return from, 1 end
    from = making(id)
    if from then return "Crafted: " .. from, 2 end
    from = vendor(db, id)
    if from then return "Sold by " .. from, 3 end
    from = not isRandom(id) and world(db, id)
    if from then return from == "World drop" and from or "Drop: " .. from, 4 end
end

-- Whether the database alone knows a place for it.
function Best.Known(db, id) return source(db, id) ~= nil end

-- Learned from your own finds and other Pack Rats, where the database says nothing.
-- learned(id) is further down: it needs the dungeon and raid lists.
local learned

-- For a tooltip: the label and the place, or nil.
function Best.From(id)
    local db = database()
    if not db then return nil end
    local _, _, _, _, _, class = C_Item.GetItemInfoInstant(id)
    if class ~= WEAPON and class ~= ARMOR then
        if ns.Learned and not db.Item.class(id) then
            local label, text = ns.Learned.From(id)
            return label, text
        end
        return nil
    end
    local drop = boss(db, id)
    if drop then return "Drops from", drop end
    local reward = quest(db, id)
    if reward then return "Reward from", (reward:gsub("^Quest: ", "")) end
    local trade = making(id)
    if trade then return "Made with", trade end
    local seller = vendor(db, id)
    if seller then return "Sold by", seller end
    local other = not isRandom(id) and world(db, id)
    if other then return "Found", other end
    if ns.Learned then
        local label, text = ns.Learned.From(id)
        return label, text
    end
end

---------------------------------------------------------------- how hard it is
local RAIDS = { [2159] = true, [2717] = true, [2677] = true, [1977] = true, [3429] = true, [3428] = true, [3456] = true }
local TIERS = { "Easy to get", "A bit of work", "Dungeons", "Luck: random drops", "Raids" }
local SHORT = { "Easy", "Some work", "Dungeon", "Luck", "Raid" }

local function zoneTier(zone) return zone and (RAIDS[zone] and 5 or DUNGEONS[zone] and 3) or nil end
local function dropTier(db, item)
    local drops = db.Item.npcDrops(item)
    if drops and drops[1] then return zoneTier(db.Npc.zoneID(drops[1])) end
    local chests = db.Item.objectDrops and db.Item.objectDrops(item)
    if chests and chests[1] and db.Object and db.Object.zoneID then return zoneTier(db.Object.zoneID(chests[1])) end
end

-- A quest is as hard as the hardest thing on the way to it.
local function questTier(db, questID)
    local chain = ns.Places.Chain(questID)
    local tier = (db.Quest.Get(questID, "requiredMinRep") or #chain > 3) and 2 or 1
    for _, step in ipairs(chain) do
        local objectives = db.Quest.Get(step.id, "objectives") or {}
        tier = math.max(tier, zoneTier(db.Quest.Get(step.id, "zoneOrSort")) or 1)
        for _, item in ipairs(objectives[3] or {}) do tier = math.max(tier, dropTier(db, item[1]) or 1) end
        for _, item in ipairs(db.Quest.Get(step.id, "requiredSourceItems") or {}) do tier = math.max(tier, dropTier(db, item) or 1) end
        for _, npc in ipairs(objectives[1] or {}) do tier = math.max(tier, zoneTier(db.Npc.zoneID(npc[1])) or 1) end
    end
    return tier
end

local function questOf(db, id)
    for _, q in ipairs(db.Item.questRewards(id) or {}) do
        if ns.Quests.Reward(q) then return q end
    end
end

local function ease(entry)
    if entry.learned then return entry.kind == 3 and ((select(3, C_Item.GetItemInfo(entry.id)) or 1) >= 3 and 2 or 1) or entry.tier or 2 end
    local db = database()
    if entry.from:find("^Quest: ") then
        local q = questOf(db, entry.id)
        return q and questTier(db, q) or 2
    end
    if entry.kind == 2 then return 2 end
    if entry.kind == 3 then return (select(3, C_Item.GetItemInfo(entry.id)) or 1) >= 3 and 2 or 1 end
    if entry.from == "World drop" or entry.from:find("Many creatures", 1, true) then return 4 end
    return dropTier(db, entry.id) or 2
end
Best.Ease = ease

---------------------------------------------------------------- the search
local state -- { done, waiting = queue, asked, found = { [slot] = list }, total, left }
local ticker

-- Armor heavier than you can wear, and shields you cannot carry: not worth a look.
local SHIELD, SHIELDS = 6, { WARRIOR = true, PALADIN = true, SHAMAN = true }
local function wearable(class, subclass)
    if class ~= ARMOR or not subclass then return true end
    local _, mine = UnitClass("player")
    if subclass == SHIELD then return SHIELDS[mine] or false end
    local most = ns.Judge.Heaviest()
    return not most or subclass < 1 or subclass > 4 or subclass <= most
end

Best.Dungeons, Best.SlotOf, Best.Source, Best.Wearable = DUNGEONS, SLOT_OF, source, wearable
function Best.SlotName(n) return SLOTS[n][1] end

-- Whether the place something was seen is a dungeon (3) or a raid (5): by the map's name.
local function instanceTier(map)
    local info = map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    if not info then return nil end
    for tier, zones in pairs({ [5] = RAIDS, [3] = DUNGEONS }) do
        for area in pairs(zones) do
            if C_Map.GetAreaInfo and C_Map.GetAreaInfo(area) == info.name then return tier end
        end
    end
    return info.mapType == 4 and 3 or nil -- a dungeon map the lists don't have
end

-- Each find goes under its own heading: quest rewards with quests, sellers with vendors,
-- and what was seen inside a dungeon or raid with those.
function learned(id)
    if not ns.Learned then return nil end
    local label, text, kind = ns.Learned.From(id)
    if not label then return nil end
    if kind == "q" then return "Quest: reward from " .. text, 1, 2 end
    local from = label .. " " .. text
    if kind == "s" then return from, 3 end
    local where = ns.Learned.Where(id)
    return from, 4, where and instanceTier(where.map) or 2
end
Best.Learned = learned

local function gather()
    local db = database()
    local level = UnitLevel("player") or 1
    local lists = {}
    for _, id in ipairs(db.Item.GetAllIds()) do
        local class = db.Item.class(id)
        if (class == WEAPON or class == ARMOR) and (db.Item.requiredLevel(id) or 0) <= level and (db.Item.itemLevel(id) or 0) >= level - BELOW then
            local _, _, _, equip, _, _, subclass = C_Item.GetItemInfoInstant(id)
            local slot = SLOT_OF[equip or ""]
            local from, kind, tier
            local found
            if slot and wearable(class, subclass) then
                from, kind = source(db, id)
                if not from then from, kind, tier = learned(id) found = from and true end
            end
            if from then
                lists[slot] = lists[slot] or {}
                local bucket = kind
                if kind == 1 then bucket = from:find("^Quest: ") and "quest" or "boss" end
                lists[slot][bucket] = lists[slot][bucket] or {}
                table.insert(lists[slot][bucket], { id = id, from = from, kind = kind, level = db.Item.itemLevel(id), learned = found, tier = tier })
            end
        end
        ns.Breathe()
    end
    -- New items the database has never heard of.
    for _, id in ipairs(ns.Learned and ns.Learned.Ids() or {}) do
        if not db.Item.class(id) then
            local _, _, _, equip, _, class, subclass = C_Item.GetItemInfoInstant(id)
            local slot = SLOT_OF[equip or ""]
            local _, _, _, itemLevel, needs = C_Item.GetItemInfo(id)
            if not itemLevel then C_Item.RequestLoadItemDataByID(id) end
            local from, kind, tier = learned(id)
            if from and slot and wearable(class, subclass) and (needs or 0) <= level and (itemLevel or level) >= level - BELOW then
                lists[slot] = lists[slot] or {}
                lists[slot].new = lists[slot].new or {}
                table.insert(lists[slot].new, { id = id, from = from, kind = kind, level = itemLevel or level, learned = true, tier = tier })
            end
        end
    end
    local queue = {}
    for slot, kinds in pairs(lists) do
        for _, list in pairs(kinds) do
            table.sort(list, function(a, b)
                if a.level ~= b.level then return a.level > b.level end
                return a.id < b.id
            end)
            for i = 1, math.min(#list, PER_SLOT[list[1].kind]) do
                list[i].slot = slot
                queue[#queue + 1] = list[i]
            end
        end
    end
    -- Bosses and quests first, so the list fills with those while the rest is looked up.
    table.sort(queue, function(a, b)
        if a.kind ~= b.kind then return a.kind < b.kind end
        if a.slot ~= b.slot then return a.slot < b.slot end
        if a.level ~= b.level then return a.level > b.level end
        return a.id < b.id
    end)
    return queue
end

local function redraw() if ns.Viewing and ns.Viewing() == "gear" then ns.DrawWindow() end end

local function stop()
    if ticker then ticker:Cancel() ticker = nil end
end

local origin -- written further down
local function judge(entry)
    local name, link = C_Item.GetItemInfo(entry.id)
    if not name or not link then return false end
    -- What binds when made is only for those with the profession.
    if entry.kind == 2 and select(14, C_Item.GetItemInfo(entry.id)) == 1 and not ns.Recipes.Skill(crafted(entry.id)[1]) then return true end
    local up, sure = ns.Judge.Of(link, entry.id)
    if not sure then return false end
    if up and (up.kind == "equip" or up.kind == "trade") and not up.off and not up.later and not up.effectOnly then
        entry.name, entry.link, entry.up = name, link, up
        entry.verdict, entry.ease = up.kind, ease(entry)
        -- Worked out here, one at a time, so saving the list later costs nothing.
        entry.text, entry.place, entry.quest = Best.FromText(entry), Best.Where(entry), (origin(entry))
        local list = state.found[entry.slot] or {}
        state.found[entry.slot] = list
        list[#list + 1] = entry
        table.sort(list, function(a, b)
            if a.up.gain ~= b.up.gain then return a.up.gain > b.up.gain end
            return a.id < b.id
        end)
    end
    return true
end

-- One step: look at what has arrived, ask for a few more.
local function step()
    -- Only while you are looking, or once after login so your other characters can see it.
    if ns.Viewing() ~= "gear" and not state.quiet then stop() return end
    if state.quiet and InCombatLockdown() then return end
    local asked, changed = 0, false
    for i = #state.asked, 1, -1 do
        local entry = state.asked[i]
        if judge(entry) or GetTime() - entry.since > PATIENCE then
            table.remove(state.asked, i)
            state.left, changed = state.left - 1, true
        end
    end
    while state.next <= #state.queue and asked < AT_ONCE and #state.asked < 12 do
        local entry = state.queue[state.next]
        state.next = state.next + 1
        if judge(entry) then state.left, changed = state.left - 1, true
        else
            entry.since = GetTime()
            state.asked[#state.asked + 1] = entry
            C_Item.RequestLoadItemDataByID(entry.id)
            asked = asked + 1
        end
    end
    if state.left <= 0 then state.done = true stop() Best.Save() end
    if changed or state.done then redraw() end
end

local function run()
    if not state.queue or state.done or ticker then return end
    ticker = C_Timer.NewTicker(STEP, function() if not ns.Safe(step) then stop() end end)
end

local function search(quiet)
    local mine = { found = {}, asked = {}, quiet = quiet }
    state = mine
    ns.Slowly("bestGear", function()
        local queue = gather()
        if state ~= mine then return end
        mine.queue, mine.next, mine.left, mine.done = queue, 1, #queue, #queue == 0
        -- A quiet look that found nothing to check ran too early: look afresh when asked.
        if mine.done and mine.quiet then state = nil return end
        if mine.done then Best.Save() end
        run()
        redraw()
    end)
end
function Best.State() return state end

local looked, again
local function forget()
    stop()
    state = nil
    redraw()
    if again then again() end
end
ns.On("PACKRAT_GEAR", forget)

-- New word about a piece of gear: work the list out again, so it lands under its heading.
local anew = ns.Debounce(120, forget)
ns.On("PACKRAT_LEARNED", function(id)
    local class = id and select(6, C_Item.GetItemInfoInstant(id))
    if class == WEAPON or class == ARMOR then anew() end
end)

-- A quiet look, so the saved list for this character keeps up.
local function quietLook()
    ns.Safe(function()
        if not database() then return end
        if not state then search(true) end
        if not state then return end
        state.quiet = true
        run()
    end)
end

ns.On("PACKRAT_QUESTS", function()
    if looked then return end
    looked = true
    C_Timer.After(30, quietLook)
    again = ns.Debounce(60, quietLook)
end)

---------------------------------------------------------------- where it comes from
-- The quest behind a pick, or the creature, seller or chest.
function origin(entry)
    if entry.saved then return entry.quest, entry.where end
    if entry.learned then return nil, ns.Learned.Where(entry.id) end
    local db = database()
    if entry.from:find("^Quest: ") then
        for _, q in ipairs(db.Item.questRewards(entry.id) or {}) do
            if ns.Quests.Reward(q) then return q end
        end
    elseif entry.kind == 2 or entry.from == "World drop" then return nil
    elseif entry.from:find("^Sold by ") then
        local mine = UnitFactionGroup("player") == "Alliance" and "A" or "H"
        for _, who in ipairs(db.Item.vendors(entry.id) or {}) do
            local ok, friend = pcall(db.Npc.Get, who, "friendlyToFaction")
            if ok and type(friend) == "string" and friend:find(mine, 1, true) then return nil, ns.Places.Npc(who) end
        end
    else
        local drops = db.Item.npcDrops(entry.id)
        if drops and drops[1] then return nil, ns.Places.Npc(drops[1]) end
        local chests = db.Item.objectDrops and db.Item.objectDrops(entry.id)
        if chests and chests[1] then return nil, ns.Places.Object(chests[1]) end
    end
end

-- The line under a pick: a quest also names who gives it.
function Best.FromText(entry)
    if entry.saved then return entry.text or entry.from end
    if not entry.from:find("^Quest: ") then return entry.from end
    local questID = origin(entry)
    local giver = questID and ns.Places.Giver(questID)
    return giver and entry.from .. " (" .. giver.name .. ")" or entry.from
end

-- Where to go for it now.
function Best.Where(entry)
    if entry.saved then return entry.where end
    local questID, at = origin(entry)
    if not questID then return at end
    local step = ns.Places.Next(questID)
    return step and ns.Places.Giver(step.id) or ns.Places.Giver(questID)
end

local function standing(value)
    local word = value >= 42000 and "Exalted" or value >= 21000 and "Revered" or value >= 9000 and "Honored" or value >= 3000 and "Friendly"
    return word or nil
end

-- Tooltip lines: who, what to bring, and the chain.
local function about(entry)
    local questID, at = origin(entry)
    if questID then
        local db = database()
        local giver = ns.Places.Giver(questID)
        if giver then GameTooltip:AddDoubleLine("Start", ns.Places.Line(giver), 0.71, 0.66, 0.58, 1, 1, 1) end
        local text = db.Quest.Get(questID, "objectivesText")
        if text and text[1] then GameTooltip:AddLine(table.concat(text, " "), 0.9, 0.9, 0.9, true) end
        local rep = db.Quest.Get(questID, "requiredMinRep")
        if rep and rep[2] and standing(rep[2]) then
            local data = C_Reputation and C_Reputation.GetFactionDataByID and C_Reputation.GetFactionDataByID(rep[1])
            GameTooltip:AddDoubleLine("Needs", standing(rep[2]) .. " with " .. (data and data.name or "its faction"), 0.71, 0.66, 0.58, 1, 1, 1)
        end
        local chain = ns.Places.Chain(questID)
        if #chain > 1 then
            GameTooltip:AddLine("Quest chain", 1, 0.82, 0)
            for i, step in ipairs(chain) do
                GameTooltip:AddLine(("%d. %s%s"):format(i, step.name, step.done and not entry.saved and " (done)" or ""), step.done and not entry.saved and 0.45 or 1, 1, step.done and not entry.saved and 0.45 or 1)
            end
        end
        GameTooltip:AddLine("Click to show the next step on the map.", 0.45, 0.75, 1)
    elseif at then
        GameTooltip:AddLine("Click to show it on the map.", 0.45, 0.75, 1)
    end
end

---------------------------------------------------------------- saved for your other characters
local KEPT = 3 -- saved for each place on the body and each step of difficulty

local function whyOf(entry) return entry.why or entry.up and ns.Judge.Why(entry.up) or {} end

function Best.Save()
    local me = ns.Storage.Me()
    if not me or not state or not state.done then return end
    ns.db.bestGear = ns.db.bestGear or {}
    local list = {}
    for slot, found in pairs(state.found) do
        local count = {}
        for _, entry in ipairs(found) do
            count[entry.ease] = (count[entry.ease] or 0) + 1
            if count[entry.ease] <= KEPT then
                list[#list + 1] = { saved = true, slot = slot, id = entry.id, name = entry.name, link = entry.link, from = entry.from, kind = entry.kind,
                    verdict = entry.verdict, ease = entry.ease, gain = entry.up.gain, text = entry.text, where = entry.place,
                    quest = entry.quest, why = ns.Judge.Why(entry.up) }
            end
        end
    end
    ns.db.bestGear[me] = { level = UnitLevel("player") or 1, list = list }
end

-- The star on tooltips and rolls: the biggest clear upgrade for its place on the body.
-- Read from the saved list, so it's known right after login and while a new look runs.
Best.STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
function Best.IsTop(id)
    local me = ns.Storage.Me()
    local saved = me and ns.db and ns.db.bestGear and ns.db.bestGear[me]
    if not saved or not id then return false end
    local hidden = ns.db.gearHidden and ns.db.gearHidden[me] or {}
    local mine
    for _, entry in ipairs(saved.list) do
        if entry.id == id and entry.verdict == "equip" and not hidden[id] then mine = entry break end
    end
    if not mine then return false end
    -- What you wear and carry right now has the last word: the saved list may be older.
    local _, link = C_Item.GetItemInfo(id)
    local now, sure
    if link then now, sure = ns.Judge.Of(link, id) end
    if sure and now and (now.kind ~= "equip" or now.off or now.later) then return false end
    local least = now and now.gain or mine.gain
    local char = ns.Storage.Char()
    for _, place in ipairs({ "bags", "bank" }) do
        for _, bag in ipairs(char and char[place] and char[place].list or {}) do
            for _, item in pairs(bag.items) do
                local equip = item.id ~= id and select(4, C_Item.GetItemInfoInstant(item.id))
                if equip and SLOT_OF[equip] == mine.slot then
                    local own = ns.Judge.Of(item.link or "item:" .. item.id, item.id)
                    if own and own.kind == "equip" and not own.off and not own.later and (own.gain or 0) >= least then return false end
                end
            end
        end
    end
    for _, entry in ipairs(saved.list) do
        if entry.slot == mine.slot and entry.verdict == "equip" and entry.gain > mine.gain and not hidden[entry.id] then return false end
    end
    return true
end

-- Puts the star on the corner of an item's picture, or takes it off.
local stars = {} -- [picture] = our star
function Best.Mark(parent, icon, id, name)
    local on = id and Best.IsTop(id)
    if id and not on and ns.Recipes.Needed(id) then
        local bags, bank = ns.Storage.Mine(id)
        on = bags + bank == 0 -- a copy you already have is the one to learn
    end
    local star = stars[icon]
    if not on then
        if star then star:Hide() end
        return
    end
    if not star then
        star = CreateFrame("Frame", nil, parent)
        star:SetSize(18, 18)
        star:SetPoint("TOPRIGHT", icon, "TOPRIGHT", 7, 7)
        star:SetFrameLevel(parent:GetFrameLevel() + 6)
        local art = star:CreateTexture(nil, "OVERLAY")
        art:SetAllPoints()
        art:SetTexture(Best.STAR)
        stars[icon] = star
    end
    -- Where there's a name, right after its last letter; rows get reused, so place it each time.
    if name and name.GetStringWidth then
        local width, room = name:GetStringWidth() or 0, name:GetWidth() or 0
        star:ClearAllPoints()
        star:SetPoint("LEFT", name, "LEFT", (room > 0 and math.min(width, room) or width) + 3, 0)
    end
    star:Show()
end

-- Dungeon Journal shares nothing to hook, so its loot rows are looked over while it's open.
local function journal(frame)
    for _, child in ipairs({ frame:GetChildren() }) do
        if not (child.IsForbidden and child:IsForbidden()) then
            local item, icon = rawget(child, "item"), rawget(child, "icon")
            if icon and (item or stars[icon]) then Best.Mark(child, icon, type(item) == "table" and item[1] or nil, rawget(child, "name")) end
            journal(child)
        end
    end
end
Best.Journal = journal
ns.On("PLAYER_LOGIN", function()
    if not (C_AddOns and C_AddOns.IsAddOnLoaded("ForeverDungeonJournal")) then return end
    C_Timer.NewTicker(0.4, function()
        local frame = _G.ForeverDungeonJournalFrame
        if frame and frame:IsShown() then ns.Safe(journal, frame) end
    end)
end)

---------------------------------------------------------------- what you asked to see
local SHOW = { { "all", "Everything" }, { "noraid", "No raids" }, { "easy", "Easy things only" }, { "quest", "Quests" },
    { "dungeon", "Dungeons" }, { "raid", "Raids" }, { "crafted", "Crafted" }, { "vendor", "Vendors" }, { "drop", "World drops" } }
local onlySlot -- while you play: one place on the body, or nil for all

local function wanted(entry, show)
    if show == "noraid" then return entry.ease ~= 5
    elseif show == "easy" then return entry.ease <= 2
    elseif show == "quest" then return entry.from:find("^Quest: ") ~= nil
    elseif show == "dungeon" then return entry.ease == 3
    elseif show == "raid" then return entry.ease == 5
    elseif show == "crafted" then return entry.kind == 2
    elseif show == "vendor" then return entry.kind == 3
    elseif show == "drop" then return entry.kind == 4 end
    return true
end

local function hiddenFor(who)
    ns.db.gearHidden = ns.db.gearHidden or {}
    local list = ns.db.gearHidden[who or ""] or {}
    ns.db.gearHidden[who or ""] = list
    return list
end

local function choose(owner, list, now, pick)
    local items = {}
    for _, choice in ipairs(list) do
        items[#items + 1] = { text = choice[2], checked = function() return now() == choice[1] end, func = function() pick(choice[1]) end }
    end
    W.Menu(owner, items)
end

local function named(list, key)
    for _, choice in ipairs(list) do if choice[1] == key then return choice[2] end end
    return list[1][2]
end

local ORDER = { { "ease", "Easiest first" }, { "slot", "By slot" } }
local function slotChoices()
    local list = { { 0, "All slots" } }
    for i, info in ipairs(SLOTS) do list[#list + 1] = { i, info[1] } end
    return list
end

-- The picks to draw, in sections: { { title, entries } }.
local function sections(all, text, who)
    local show, hidden, fit = ns.Get("gearShow"), hiddenFor(who), {}
    for _, entry in ipairs(all) do
        if not hidden[entry.id] and wanted(entry, show) and (not onlySlot or entry.slot == onlySlot)
            and (text == "" or (entry.name .. " " .. entry.from .. " " .. SLOTS[entry.slot][1]):lower():find(text, 1, true)) then
            fit[#fit + 1] = entry
        end
    end
    table.sort(fit, function(a, b)
        if a.slot ~= b.slot then return a.slot < b.slot end
        if a.gain ~= b.gain then return a.gain > b.gain end
        return a.id < b.id
    end)
    local out, byEase = {}, ns.Get("gearOrder") ~= "slot"
    for n = 1, byEase and #TIERS or #SLOTS do
        local list, count = {}, {}
        for _, entry in ipairs(fit) do
            if (byEase and entry.ease or entry.slot) == n then
                count[entry.slot] = (count[entry.slot] or 0) + 1
                -- One place on the body gets more room when it is all you look at.
                if count[entry.slot] <= (onlySlot and 8 or byEase and 1 or SHOWN) then list[#list + 1] = entry end
            end
        end
        if #list > 0 then out[#out + 1] = { byEase and TIERS[n] or SLOTS[n][1], list } end
    end
    return out
end

---------------------------------------------------------------- the page
local ROW, HEAD = 34, 20
local page, rows, heads = nil, {}, {}

local function rowAt(i)
    local row = rows[i]
    if row then return row end
    row = CreateFrame("Button", nil, page)
    row:SetHeight(ROW - 2)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(28, 28)
    row.icon:SetPoint("LEFT", 2, 0)
    row.name = W.Text(row)
    row.name:SetPoint("TOPLEFT", 38, -2)
    row.from = W.Text(row, "faint")
    row.from:SetPoint("BOTTOMLEFT", 38, 2)
    row.says = W.Text(row, "label")
    row.says:SetPoint("RIGHT", -6, 0)
    row.name:SetPoint("RIGHT", row.says, "LEFT", -8, 0)
    row.from:SetPoint("RIGHT", row.says, "LEFT", -8, 0)
    for _, text in ipairs({ row.name, row.from }) do
        text:SetJustifyH("LEFT")
        text:SetWordWrap(false)
    end
    row:SetScript("OnEnter", function(self)
        W.Tooltip(self, self.entry.link, self.entry.id)
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("From", self.entry.from, 0.71, 0.66, 0.58, 1, 1, 1)
        for _, why in ipairs(whyOf(self.entry)) do
            GameTooltip:AddDoubleLine(why[1], why[2], 0.71, 0.66, 0.58, 1, 1, 1)
        end
        ns.Safe(about, self.entry)
        GameTooltip:AddLine("Right-click: track it, or hide it.", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            local entry, who = self.entry, page.who
            W.Menu(self, { { title = entry.name }, { text = "Track it: show me the way", func = function()
                ns.Places.Track(Best.Where(entry))
            end }, { text = "Not for me: hide it", func = function()
                hiddenFor(who)[entry.id] = true
                ns.DrawWindow()
            end } })
            return
        end
        -- Shift and Ctrl click still link and try on the item.
        if IsModifiedClick and IsModifiedClick() then
            if HandleModifiedItemClick then HandleModifiedItemClick(self.entry.link) end
            return
        end
        local at = Best.Where(self.entry)
        if at then ns.Places.Show(at) else ns.Print(self.entry.name .. ": " .. self.entry.from .. ". No single place to show.") end
    end)
    rows[i] = row
    return row
end

function Best.Hide() if page then page:Hide() end end

local leveling -- while you play: the tips page is up

local function toolbar(who)
    if not page.order then
        page.order = W.Button(page, "", 116, function()
            choose(page.order, ORDER, function() return ns.Get("gearOrder") end, function(key) ns.Set("gearOrder", key) end)
        end)
        page.order:SetPoint("TOPLEFT", 2, ns.Sets and -30 or -2)
        page.show = W.Button(page, "", 134, function()
            local items = {}
            for _, choice in ipairs(SHOW) do
                items[#items + 1] = { text = choice[2], checked = function() return ns.Get("gearShow") == choice[1] end,
                    func = function() ns.Set("gearShow", choice[1]) end }
            end
            items[#items + 1] = { divider = true }
            items[#items + 1] = { text = "Bring back what I hid", func = function()
                ns.db.gearHidden[page.who or ""] = {}
                ns.DrawWindow()
            end }
            W.Menu(page.show, items)
        end)
        page.show:SetPoint("LEFT", page.order, "RIGHT", 4, 0)
        page.slot = W.Button(page, "", 124, function()
            choose(page.slot, slotChoices(), function() return onlySlot or 0 end, function(n)
                onlySlot = n > 0 and n or nil
                ns.DrawWindow()
            end)
        end)
        page.slot:SetPoint("LEFT", page.show, "RIGHT", 4, 0)
        page.level = W.Button(page, "", 90, function()
            leveling = not leveling
            ns.DrawWindow()
        end)
        page.level:SetPoint("TOPRIGHT", -2, -2)
    end
    page.who = who
    page.order:SetText(named(ORDER, ns.Get("gearOrder")))
    page.show:SetText(named(SHOW, ns.Get("gearShow")))
    page.slot:SetText(onlySlot and SLOTS[onlySlot][1] or "All slots")
    page.level:SetText(leveling and "Back to gear" or "Leveling")
    for _, b in ipairs({ page.order, page.show, page.slot }) do b:SetShown(not leveling) end
end

-- Draws into the window's list: your own picks, or those saved by another of
-- your characters. Returns its height and what to say in the middle.
function Best.Draw(parent, width, text, who)
    local me = ns.Storage.Me()
    who = who or me
    local other = who ~= me and who or nil
    if not page then page = CreateFrame("Frame", nil, parent) end
    page:ClearAllPoints()
    page:SetPoint("TOPLEFT")
    page:SetSize(width, 1)
    page:Show()
    for _, row in ipairs(rows) do row:Hide() end
    for _, head in ipairs(heads) do head:Hide() end
    Best.other = other
    toolbar(who)
    local sets = ns.Sets
    if sets then
        if leveling then sets.kind = nil; sets.Hide(); sets.HideToolbar() else sets.Toolbar(page) end
        if sets.kind then
            for _, b in ipairs({ page.order, page.show, page.slot, page.level }) do b:Hide() end
            if page.gear then page.gear:Hide() end
            if ns.Leveling then ns.Leveling.Hide() end
            local height = sets.Draw(page, width, 58, text)
            page:SetHeight(height)
            return height
        end
        sets.Hide()
    end
    page.level:Show()
    if leveling and ns.Leveling then
        if page.gear then page.gear:Hide() end
        local height = ns.Leveling.Draw(page, width, 30, who)
        page:SetHeight(height)
        return height
    end
    if ns.Leveling then ns.Leveling.Hide() end
    local can, top = not other and ns.Gear and ns.Gear.Can(), 30
    if sets then top = 58 end -- the filters sit under the set buttons
    if can then
        if not page.gear then
            page.gear = W.Button(page, "", 230, function() ns.Gear.Choose() end)
            page.gear:SetPoint("TOPLEFT", 2, sets and -58 or -30)
        end
        page.gear:SetText(can == "back" and "Turn other gear add-ons back on" or "Switch other gear add-ons off")
        page.gear:Show()
        top = sets and 86 or 58
    elseif page.gear then page.gear:Hide() end
    local all = {}
    if other then
        local saved = ns.db.bestGear and ns.db.bestGear[other]
        if not saved then
            return top, "Play this character for a couple of minutes, and Pack Rat saves their list."
        end
        all = saved.list
    else
        if not database() then return top, "Best gear needs the QuestieDB addon (it comes with Questie)." end
        if not state then search() end
        run()
        for slot, found in pairs(state.found) do
            for _, entry in ipairs(found) do
                entry.slot, entry.gain = slot, entry.up.gain
                all[#all + 1] = entry
            end
        end
    end
    local y, used, titles = top, 0, 0
    for _, section in ipairs(sections(all, text, who)) do
        titles = titles + 1
        local head = heads[titles] or W.Text(page, "big")
        heads[titles] = head
        head:ClearAllPoints()
        head:SetPoint("TOPLEFT", 2, -y - 2)
        head:SetText(section[1])
        head:Show()
        y = y + HEAD
        for _, entry in ipairs(section[2]) do
            used = used + 1
            local row = rowAt(used)
            row.entry = entry
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -y)
            row:SetPoint("RIGHT", page, "RIGHT", 0, 0)
            row.icon:SetTexture(select(5, C_Item.GetItemInfoInstant(entry.id)))
            row.name:SetText(entry.link)
            row.from:SetText(Best.FromText(entry))
            local verdict = entry.verdict == "equip" and "Better" or "Trade-off"
            row.says:SetText(ns.Get("gearOrder") ~= "slot" and SLOTS[entry.slot][1] .. ", " .. verdict:lower() or SHORT[entry.ease] .. ", " .. verdict:lower())
            row:Show()
            y = y + ROW
        end
        y = y + 4
    end
    page:SetHeight(math.max(y, 1))
    if used > 0 then return y end
    return top, not other and not state.done and "Looking through everything you can get..." or "Nothing to show with these choices."
end

-- For the line under the list.
function Best.Status()
    if ns.Sets and ns.Sets.kind and not leveling then return ns.Sets.Status() end
    if leveling then return "Click: show on map. Right-click: show me the way." end
    if Best.other then
        local saved = ns.db.bestGear and ns.db.bestGear[Best.other]
        return saved and ("As it was when last played, at level %d."):format(saved.level) or "Not saved yet."
    end
    if not state or not state.queue then return "Looking..." end
    if not state.done then return ("Looking... %d of %d"):format(#state.queue - state.left, #state.queue) end
    return "Click: show on map. Right-click: track or hide."
end

ns.Command("best", "the best gear you can get now, and where", function() ns.ShowWindow("gear") end)
