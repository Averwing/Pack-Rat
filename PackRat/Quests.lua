-- Which quests use an item. Data comes from QuestieDB when it is installed.
local ADDON, ns = ...
local Quests = { ready = false }
ns.Quests = Quests

local db            -- QuestieDB's library, nil without it
local function get(id, key) return db and db.Quest.Get(id, key) end
local hyjal = {}    -- quests on Mount Hyjal, for the potion that gets you there
local HYJAL = 616
local CHICKEN = { [96601] = true } -- CLUCK!
local index = {}    -- itemID -> { { quest = id, use = "objective" | "source" | "starts" } }
local KIND_ORDER = { objective = 1, source = 2, given = 3, starts = 4, clue = 5 }

-- Items that only point to a quest. The quest data does not tie them together.
local CLUES = {
    [221314] = { quest = 82062, rows = { -- Wanted Notice: Ever After
        { "Keep", "a clue to a hidden quest", "keep" },
        { "Talk to", "Rugged Traveler" },
        { "Where", "Blackrock Depths" },
        { "Look", "under the bridge, east of the Ring of Law" },
        { "Hurry", "he leaves about 5 minutes after you enter" },
    } },
}

local function connect()
    if GetLibQuestieDB then return (GetLibQuestieDB(6, ADDON)) end
    return _G.LibQuestieDB -- before QuestieDB 1.1.12
end

local function link(itemID, quest, use)
    if type(itemID) ~= "number" then return end
    local list = index[itemID]
    if not list then list = {} index[itemID] = list end
    for _, entry in ipairs(list) do
        if entry.quest == quest then return end
    end
    list[#list + 1] = { quest = quest, use = use }
end

-- Library books are handed in one by one to these: Owen Thadd, Garion Wendell,
-- Jennea Cannon and Oran Snakewrithe.
local LIBRARIANS = { [211022] = true, [211033] = true, [5497] = true, [7825] = true }
local books = {} -- [quest] = the book
local byFaction = {} -- factionID -> { quest, ... } that give it reputation
local function indexQuest(id)
    for _, reward in ipairs(get(id, "reputationReward") or {}) do
        if type(reward) == "table" and reward[1] and (reward[2] or 0) > 0 then
            local list = byFaction[reward[1]] or {}
            byFaction[reward[1]] = list
            list[#list + 1] = id
        end
    end
    local objectives = get(id, "objectives") or {}
    local only = objectives[3]
    if only and #only == 1 and not objectives[1] and not objectives[2] and (get(id, "requiredClasses") or 0) == 0 then
        for _, who in ipairs((get(id, "finishedBy") or {})[1] or {}) do
            if LIBRARIANS[who] then books[id] = only[1][1] end
        end
    end
    for _, item in ipairs(objectives[3] or {}) do link(item[1], id, "objective") end
    for _, item in ipairs(get(id, "requiredSourceItems") or {}) do link(item, id, "source") end
    for _, spell in ipairs(objectives[6] or {}) do link(spell[3], id, "source") end
    local given = get(id, "sourceItemId") or 0 -- handed to you with the quest
    if given > 0 then link(given, id, "given") end
    local starters = get(id, "startedBy")
    for _, item in ipairs(starters and starters[3] or {}) do link(item, id, "starts") end
    if get(id, "zoneOrSort") == HYJAL and not CHICKEN[id] then hyjal[#hyjal + 1] = id end
end

-- What each quest gives: the data only says it from the item's side.
local rewardsOf, rewardsReady = {}, false
local function readRewards()
    if not (db and db.Item and db.Item.GetAllIds) then return end
    local ids, at = db.Item.GetAllIds(), 1
    local function work()
        local stop = debugprofilestop() + 4
        repeat
            local id = ids[at]
            if not id then rewardsReady = true return end
            for _, quest in ipairs(db.Item.Get(id, "questRewards") or {}) do
                rewardsOf[quest] = rewardsOf[quest] or {}
                table.insert(rewardsOf[quest], id)
            end
            at = at + 1
        until debugprofilestop() > stop
        C_Timer.After(0, function() ns.Safe(work) end)
    end
    work()
end

-- A few milliseconds of work per frame, so logging in does not stutter.
function Quests.Build()
    db = connect()
    if not (db and db.Quest and db.Quest.GetAllIds) then
        db = nil
        ns.Print("quest info on items needs the QuestieDB addon (it comes with Questie).")
        return
    end
    for item, clue in pairs(CLUES) do
        if get(clue.quest, "name") then link(item, clue.quest, "clue") end
    end
    local ids, at = db.Quest.GetAllIds(), 1
    local function work()
        local stop = debugprofilestop() + 4
        repeat
            local id = ids[at]
            if not id then
                Quests.ready = true
                ns.Fire("PACKRAT_QUESTS")
                C_Timer.After(0, function() ns.Safe(readRewards) end)
                return
            end
            indexQuest(id)
            at = at + 1
        until debugprofilestop() > stop
        C_Timer.After(0, function() ns.Safe(work) end)
    end
    work()
end
ns.On("PLAYER_LOGIN", function()
    -- The first look at who drops what is slow: have it behind the loading screen.
    pcall(function() local early = connect() return early and early.Item.Get(9241, "npcDrops") end)
    C_Timer.After(3, function() ns.Safe(Quests.Build) end)
end)

---------------------------------------------------------------- eligibility
local function hasBit(mask, value) return mask % (value * 2) >= value end

-- Race bits per faction: the original eight, then Forever's Skyborne.
local FACTION_BITS = {
    Alliance = { 1, 4, 8, 64, 2 ^ 32 },
    Horde = { 2, 16, 32, 128, 2 ^ 33 },
}

local function eligible(id)
    local races = get(id, "requiredRaces") or 0
    if races > 0 then
        local _, _, raceID = UnitRace("player")
        if raceID and raceID <= 8 then
            if not hasBit(races, 2 ^ (raceID - 1)) then return false end
        else
            local bits, any = FACTION_BITS[UnitFactionGroup("player") or ""], false
            for _, value in ipairs(bits or {}) do any = any or hasBit(races, value) end
            if bits and not any then return false end
        end
    end
    local classes = get(id, "requiredClasses") or 0
    if classes > 0 then
        local _, _, classID = UnitClass("player")
        if classID and not hasBit(classes, 2 ^ (classID - 1)) then return false end
    end
    return true
end

function Quests.Database() return db end
-- The name of a quest you can still do at your level, for what it gives you.
function Quests.Reward(id)
    if not db or not eligible(id) or C_QuestLog.IsQuestFlaggedCompleted(id) then return nil end
    if (get(id, "requiredLevel") or 0) > (UnitLevel("player") or 1) then return nil end
    return get(id, "name")
end

-- "Alliance" or "Horde" when only that side can do the quest, else nil. Some quests
-- have no races listed; then it is the side of everyone who hands them out.
local sides = {}
function Quests.Side(id)
    if not db then return nil end
    if sides[id] == nil then
        local races, side = get(id, "requiredRaces") or 0, false
        if races > 0 then
            local can = {}
            for name, bits in pairs(FACTION_BITS) do
                for _, value in ipairs(bits) do if hasBit(races, value) then can[name] = true end end
            end
            side = can.Alliance and not can.Horde and "Alliance" or can.Horde and not can.Alliance and "Horde" or false
        else
            local givers = get(id, "startedBy") or {}
            local seen
            for _, who in ipairs(not givers[2] and not givers[3] and givers[1] or {}) do
                local ok, friend = pcall(db.Npc and db.Npc.Get or error, who, "friendlyToFaction")
                local one = ok and (friend == "A" and "Alliance" or friend == "H" and "Horde") or "both"
                if seen and seen ~= one then one = "both" end
                seen = one
            end
            side = seen ~= "both" and seen or false
        end
        sides[id] = side
    end
    return sides[id] or nil
end
-- The name with its side behind it: "Westfall Stew (Alliance)".
local function sided(id, name)
    local side = Quests.Side(id)
    return side and name .. " (" .. side .. ")" or name
end

local REPEATABLE, DAILY, WEEKLY = 1, 4096, 32768
local function repeatable(id)
    local flags = get(id, "questFlags") or 0
    return hasBit(get(id, "specialFlags") or 0, REPEATABLE) or hasBit(flags, DAILY) or hasBit(flags, WEEKLY)
end

-- Endless hand-ins that would bury the useful quests: the Ahn'Qiraj war
-- effort, cloth donations, battleground marks and Naxxramas armor sets.
local WAR_EFFORT, NAXXRAMAS = -365, 3456
local CLOTH = { [2592] = true, [4306] = true, [4338] = true, [14047] = true }
local MARKS = { [20558] = true, [20559] = true, [20560] = true }
local CAPITALS = { [1519] = true, [1537] = true, [1657] = true, [1637] = true, [1638] = true, [1497] = true }
local clutterCache = {}
local function clutter(id)
    if clutterCache[id] ~= nil then return clutterCache[id] end
    local zone, result = get(id, "zoneOrSort") or 0, false
    local objectives = get(id, "objectives") or {}
    local items = objectives[3] or {}
    if zone == WAR_EFFORT then
        result = true
    elseif zone == NAXXRAMAS and #items >= 3 then
        result = true
    else
        for _, item in ipairs(items) do
            if MARKS[item[1]] then result = true end
        end
        -- A donation asks for one kind of cloth in a capital city.
        if #items == 1 and CLOTH[items[1][1]] and CAPITALS[zone] then result = true end
    end
    clutterCache[id] = result
    return result
end
Quests.IsClutter = clutter
Quests.IsRepeatable = repeatable

---------------------------------------------------------------- quest log
-- item name -> { [quest] = amount } for the quests in the log. The game names
-- the items but does not give their IDs.
local wanted = {}
local titles = {}

local function objectiveItem(text)
    return text:match("^%s*(.-)%s*:%s*%d+%s*/%s*%d+") or text:match("^%s*%d+%s*/%s*%d+%s+(.-)%s*$")
end

local function readLog()
    wanted = {}
    for i = 1, C_QuestLog.GetNumQuestLogEntries() or 0 do
        local info = C_QuestLog.GetInfo(i)
        local id = info and not info.isHeader and info.questID
        if id and id > 0 then
            titles[id] = info.title
            for _, objective in ipairs(C_QuestLog.GetQuestObjectives(id) or {}) do
                local name = objective.type == "item" and objective.text and objectiveItem(objective.text)
                if name then
                    wanted[name] = wanted[name] or {}
                    wanted[name][id] = objective.numRequired or 0
                end
            end
        end
    end
end
Quests.Refresh = readLog
local readLogSoon = ns.Debounce(0.2, function() readLog() ns.Fire("PACKRAT_QUESTS") end)
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_REMOVED",
    "QUEST_TURNED_IN" }) do ns.On(event, readLogSoon) end

-- An item an active quest asks for, but QuestieDB does not know about: keep
-- the link for later, per language.
local function learn(itemID)
    local name = ns.Items.Info(itemID).name
    for id in pairs(name and wanted[name] or {}) do
        local known = false
        for _, entry in ipairs(index[itemID] or {}) do known = known or entry.quest == id end
        if not known then
            link(itemID, id, "objective")
            local learned = ns.db.learned
            local language = GetLocale()
            learned[language] = learned[language] or {}
            learned[language][itemID] = learned[language][itemID] or {}
            learned[language][itemID][id] = titles[id] or true
        end
    end
end

ns.On("PACKRAT_READY", function()
    for itemID, quests in pairs(ns.db.learned[GetLocale()] or {}) do
        for id, title in pairs(quests) do
            link(itemID, id, "objective")
            if type(title) == "string" then titles[id] = title end
        end
    end
end)

---------------------------------------------------------------- amounts
-- The log is exact and is remembered. Otherwise the quest's own text often
-- says it: "Bring 8 Goretusk Livers to...".
local NUMBERS = { a = 1, an = 1, one = 1, two = 2, three = 3, four = 4, five = 5, six = 6, seven = 7,
    eight = 8, nine = 9, ten = 10, twelve = 12, fifteen = 15, twenty = 20 }

local function amountInText(id, name)
    local text = get(id, "objectivesText")
    if type(text) == "table" then text = table.concat(text, " ") end
    if type(text) ~= "string" then return nil end
    text, name = text:lower(), name:lower()
    local from = 1
    while true do
        local at = text:find(name, from, true)
        if not at then return nil end
        local word = text:sub(1, at - 1):match("([%w]+)%s+$")
        local amount = word and (tonumber(word) or NUMBERS[word])
        if amount then return amount end
        from = at + #name
    end
end

local function needed(id, itemID)
    local name = ns.Items.Info(itemID).name
    local now = name and wanted[name] and wanted[name][id]
    if now and now > 0 then
        ns.db.needed[id] = ns.db.needed[id] or {}
        ns.db.needed[id][itemID] = now
    end
    return ns.db.needed[id] and ns.db.needed[id][itemID] or books[id] and 1 or name and amountInText(id, name)
        or ns.Items.Info(itemID).stack == 1 and 1 or nil
end

---------------------------------------------------------------- places
-- Profession and class quests have no zone: use where they are handed in.
local places = {}
local function place(id)
    if places[id] then return places[id] end
    local zone = get(id, "zoneOrSort") or 0
    local name = zone > 0 and C_Map.GetAreaInfo(zone) or nil
    if not name and db then
        local finishers, found = get(id, "finishedBy") or {}, {}
        for kind, entity in ipairs({ db.Npc, db.Object }) do
            for _, who in ipairs(finishers[kind] or {}) do
                local area = entity.Get(who, "zoneID") or 0
                if area <= 0 then area = next(entity.Get(who, "spawns") or {}) or 0 end
                local areaName = area > 0 and C_Map.GetAreaInfo(area)
                if areaName and not found[areaName] then
                    found[areaName] = true
                    found[#found + 1] = areaName
                end
            end
        end
        if #found > 0 then name = "hand in: " .. table.concat(found, ", ") end
    end
    places[id] = name
    return name
end

-- A hand-in that only an item can start (a Craftsman's Writ) is out of reach
-- while you do not have that item.
local function locked(id)
    local by = get(id, "startedBy") or {}
    if not by[3] or #by[3] == 0 or by[1] and #by[1] > 0 or by[2] and #by[2] > 0 or C_QuestLog.IsOnQuest(id) then return false end
    for _, item in ipairs(by[3]) do
        local bags, bank = ns.Storage.Mine(item)
        if bags + bank > 0 then return false end
    end
    return true
end

-- An order (Craftsman's Writ) you don't have: no reason to keep what it asks for.
local ORDER_FIRST, ORDER_LAST = 264011, 264400
local function strangeOrder(id)
    local item = ((get(id, "startedBy") or {})[3] or {})[1]
    return item and item >= ORDER_FIRST and item <= ORDER_LAST and locked(id) or false
end

---------------------------------------------------------------- lookups
-- Quests this character can use the item for, active ones first.
function Quests.For(itemID)
    local out = {}
    if ns.db.hiddenItems[itemID] then return out end
    learn(itemID)
    for _, entry in ipairs(index[itemID] or {}) do
        local id = entry.quest
        local onQuest = C_QuestLog.IsOnQuest(id)
        if not ns.db.hiddenQuests[id] and (onQuest or eligible(id)) and (ns.Get("tipClutter") or not clutter(id)) then
            local again = repeatable(id)
            local before = C_QuestLog.IsQuestFlaggedCompleted(id)
            local done = not onQuest and not again and before
            if not done or ns.Get("tipCompleted") then
                out[#out + 1] = {
                    id = id, use = entry.use,
                    name = get(id, "name") or titles[id] or ("Quest " .. id), side = Quests.Side(id),
                    level = get(id, "requiredLevel") or 0,
                    zone = place(id),
                    active = onQuest and true or false,
                    complete = onQuest and C_QuestLog.IsComplete(id) or false,
                    failed = onQuest and C_QuestLog.IsFailed(id) or false,
                    done = done, repeatable = again, before = before, locked = entry.use ~= "starts" and (again and locked(id) or strangeOrder(id)),
                    needed = entry.use ~= "starts" and entry.use ~= "clue" and needed(id, itemID) or nil,
                }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.active ~= b.active then return a.active end
        if a.done ~= b.done then return not a.done end
        if a.use ~= b.use then return KIND_ORDER[a.use] < KIND_ORDER[b.use] end
        if a.level ~= b.level then return a.level < b.level end
        return a.id < b.id
    end)
    return out
end

-- True while a quest this character is on, or can take soon, uses the item.
function Quests.IsNeeded(itemID)
    learn(itemID)
    local limit = (UnitLevel("player") or 1) + 5
    for _, entry in ipairs(index[itemID] or {}) do
        local id = entry.quest
        if C_QuestLog.IsOnQuest(id) then return true end
        if entry.use ~= "given" and not repeatable(id) and not strangeOrder(id) and not clutter(id) and not ns.db.hiddenQuests[id]
            and (get(id, "requiredLevel") or 0) <= limit
            and not C_QuestLog.IsQuestFlaggedCompleted(id) and eligible(id) then
            return true
        end
    end
    return false
end

-- May this many go without touching what this character's quests need, now or
-- later? When not, "log" or "later" says whether a quest in the log needs them.
function Quests.Spare(itemID, count)
    learn(itemID)
    local reserved, unknown, blocker = 0, false, nil
    for _, entry in ipairs(index[itemID] or {}) do
        local id = entry.quest
        local onQuest = C_QuestLog.IsOnQuest(id)
        if onQuest or not ns.db.hiddenQuests[id] and entry.use ~= "given" and not clutter(id) and not repeatable(id) and not strangeOrder(id)
            and not C_QuestLog.IsQuestFlaggedCompleted(id) and eligible(id) then
            local single = entry.use == "starts" or entry.use == "given" or entry.use == "clue"
            local amount = single and 1 or needed(id, itemID)
            if amount then reserved = reserved + amount else unknown = true end
            blocker = (onQuest or blocker == "log") and "log" or "later"
        end
    end
    if not blocker then return true end
    local bags, bank = ns.Storage.Mine(itemID)
    if not unknown and bags + bank - count >= reserved then return true end
    return false, blocker
end

-- What the item's quests say about it: "needed" or "finished", with the quest's
-- name, or nil when they do not settle it. Finished means that every quest
-- known to use the item is behind this character.
function Quests.Verdict(itemID)
    if not Quests.ready then return nil end
    learn(itemID)
    local finished, open
    for _, entry in ipairs(index[itemID] or {}) do
        local id = entry.quest
        local name = sided(id, get(id, "name") or titles[id] or ("quest " .. id))
        if C_QuestLog.IsOnQuest(id) then return "needed", name end
        if not clutter(id) and not ns.db.hiddenQuests[id] and not strangeOrder(id) then
            if repeatable(id) then
                if eligible(id) then open = open or "repeat" end
            elseif C_QuestLog.IsQuestFlaggedCompleted(id) then finished = finished or name
            -- Taking the quest again would hand out a new one, but the quest is
            -- not behind you either: no advice.
            elseif entry.use == "given" then if eligible(id) then open = open or "given" end
            elseif eligible(id) then return "needed", name end
        end
    end
    if finished and not open then return "finished", finished end
end

---------------------------------------------------------------- is it worth farming
-- How much a reward does for you: 3 an upgrade, 2 your call, 1 off-spec, 0 nothing.
local function weigh(answer)
    if answer.kind == "cant" then return 0, "you can't use it" end
    if answer.kind == "no" then return 0, "not an upgrade" end
    if answer.off then return 1, "only for your off-spec" end
    if answer.later then return 3, "an upgrade for later" end
    if answer.kind == "trade" then return 2, "a trade-off" end
    return 3, "an upgrade for you"
end

-- For something your unfinished quests ask for: whether their gear rewards help you.
-- Returns { [quest] = { name, says, score } }, the best of them with left (how many
-- you still need, when known), and false while a reward is still loading.
function Quests.Worth(itemID)
    if not rewardsReady then return {}, nil, true end
    local out, top, sure = {}, nil, true
    for _, quest in ipairs(Quests.For(itemID)) do
        if (quest.use == "objective" or quest.use == "source") and not quest.done and not quest.repeatable and not quest.locked then
            local best
            for _, reward in ipairs(rewardsOf[quest.id] or {}) do
                local answer, known = ns.Judge.Of("item:" .. reward, reward)
                if not known then sure = false
                elseif answer then
                    local score, says = weigh(answer)
                    if not best or score > best.score then
                        best = { score = score, says = says, name = ns.Items.Info(reward).name or ("item " .. reward) }
                    end
                end
            end
            if best then
                local bags, bank = ns.Storage.Mine(itemID)
                best.left = quest.needed and math.max(0, quest.needed - bags - bank)
                out[quest.id] = best
                -- One you still need things for beats one you're stocked for.
                if not top or best.score > top.score or best.score == top.score and top.left == 0 and best.left ~= 0 then top = best end
            end
        end
    end
    return out, top, sure
end

---------------------------------------------------------------- reputation
local EXALTED_END = 42999
local STEPS = { { -6000, 2 }, { -3000, 3 }, { 0, 4 }, { 3000, 5 }, { 9000, 6 }, { 21000, 7 }, { 42000, 8 } }
local function standing(value)
    local n = 1
    for _, step in ipairs(STEPS) do if value >= step[1] then n = step[2] end end
    return _G["FACTION_STANDING_LABEL" .. n] or ({ "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored",
        "Revered", "Exalted" })[n]
end

-- Who takes it, and where: "Name", "Zone 38.8, 28.5". Your own faction's first.
local function whereTo(id, key)
    local side = UnitFactionGroup("player") == "Horde" and "H" or "A"
    for kind, entity in ipairs({ db.Npc, db.Object }) do
        local list, others = {}, {}
        for _, who in ipairs((get(id, key or "finishedBy") or {})[kind] or {}) do
            local ok, friend = pcall(entity.Get, who, "friendlyToFaction")
            table.insert((not ok or type(friend) ~= "string" or friend:find(side)) and list or others, who)
        end
        for _, who in ipairs(others) do list[#list + 1] = who end
        for _, who in ipairs(list) do
            local name = entity.Get(who, "name")
            for area, spots in pairs(entity.Get(who, "spawns") or {}) do
                local zone, spot = area > 0 and C_Map.GetAreaInfo(area), spots[1]
                if name and zone then
                    return name, zone .. (spot and spot[1] and spot[1] > 0 and (" %.1f, %.1f"):format(spot[1], spot[2]) or "")
                end
            end
            if name then return name end
        end
    end
end

-- The best repeatable hand-in for reputation this item is good for:
-- { name, amount, faction, where, standing, ends, starts, after, more }, or nil
-- when it no longer gives any. starts: the standing it begins at, if not there
-- yet. after: a quest that has to be done first. more: it wants other items too.
function Quests.Reputation(itemID)
    if not (Quests.ready and db and ns.Get("repHint")) or ns.db.hiddenItems[itemID] then return nil end
    local best
    for _, entry in ipairs(index[itemID] or {}) do
        local id = entry.quest
        local reward = (get(id, "reputationReward") or {})[1]
        if entry.use == "objective" and reward and (reward[2] or 0) > 0 and repeatable(id) and not clutter(id)
            and not ns.db.hiddenQuests[id] and eligible(id) and not locked(id) then
            local data = C_Reputation and C_Reputation.GetFactionDataByID and C_Reputation.GetFactionDataByID(reward[1])
            local now = data and data.currentStanding
            local low, high = get(id, "requiredMinRep"), get(id, "requiredMaxRep")
            low = low and low[1] == reward[1] and low[2] or nil
            high = high and high[1] == reward[1] and high[2] or nil
            if not now or now < (high or EXALTED_END - 999) then
                local after
                for _, before in ipairs(get(id, "preQuestSingle") or {}) do
                    if C_QuestLog.IsQuestFlaggedCompleted(before) then after = nil break end
                    after = after or get(before, "name") and sided(before, get(before, "name"))
                end
                local items = (get(id, "objectives") or {})[3] or {}
                local found = { quest = id, name = get(id, "name"), amount = reward[2], faction = data and data.name or "reputation", factionID = reward[1],
                    now = now and standing(now), ends = high and standing(high), starts = now and low and now < low and standing(low) or nil,
                    after = after, more = #items > 1, each = needed(id, itemID) }
                -- One that can be handed in now beats a later one, then the most reputation.
                local function worth(x) return (x.starts and 0 or 4000) + (x.after and 0 or 2000) + (x.more and 0 or 1000) + math.min(x.amount, 999) end
                if not best or worth(found) > worth(best) then best = found end
            end
        end
    end
    if best then best.who, best.where = whereTo(best.quest) end
    return best
end

-- Rows for the tooltip, { left, right, kind }. have: how many are in the bags and the bank.
function Quests.ReputationText(rep, have)
    local each = rep.each and rep.each > 0 and rep.each or nil
    local rows = { { "Keep for reputation", ("+%d %s"):format(rep.amount, rep.faction), "keep" } }
    local function row(left, right) rows[#rows + 1] = { left, right } end
    row("For every", each and each .. " you hand in" or "hand-in")
    if rep.more then row("Also needed", "other items") end
    if each and not rep.more and have >= each and not rep.starts then
        row("You have enough for", ("+%d"):format(math.floor(have / each) * rep.amount))
    end
    if rep.who then row("Hand in to", rep.who) end
    if rep.where then row("Where", rep.where) end
    if rep.now then row("Your standing", rep.now) end
    if rep.starts then row("Works from", rep.starts) end
    if rep.ends then row("Works until", rep.ends) end
    if rep.after then row("First finish", rep.after) end
    -- Can't hand it in right now: say where else the reputation comes from.
    if rep.factionID and (rep.starts or rep.after or (each and have < each)) then
        for _, more in ipairs(Quests.MoreRep(rep.factionID, rep.quest)) do rows[#rows + 1] = more end
    end
    return rows
end

-- Other ways to the same faction's reputation, for when a hand-in is out of
-- reach. Quests you can take now come first, with who gives them and where.
-- Where none are open, a tip for the factions that are mostly a grind.
local GRIND = {
    [59] = "hand in Dark Iron Ore, Fiery Cores or Lava Cores in Blackrock Depths; kill Molten Core mobs",
    [576] = "kill Deadwood furbolgs in Felwood or Winterfall furbolgs in Winterspring",
    [529] = "kill undead in the Plaguelands, Stratholme and Scholomance",
    [609] = "kill Twilight cultists in Silithus",
    [749] = "kill elementals in Molten Core",
    [270] = "kill mobs in Zul'Gurub",
    [349] = "kill Syndicate in Alterac Mountains",
    [910] = "kill mobs in Ahn'Qiraj",
}
local SHOWN_MORE = 2
local moreCache = {}
local function clearMore() moreCache = {} end
for _, event in ipairs({ "UPDATE_FACTION", "QUEST_TURNED_IN", "QUEST_ACCEPTED", "PLAYER_LEVEL_UP" }) do ns.On(event, clearMore) end

local function preDone(id)
    local single, group = get(id, "preQuestSingle"), get(id, "preQuestGroup")
    if single and #single > 0 then
        local any = false
        for _, other in ipairs(single) do any = any or C_QuestLog.IsQuestFlaggedCompleted(other) end
        if not any then return false end
    end
    for _, other in ipairs(group or {}) do
        if not C_QuestLog.IsQuestFlaggedCompleted(math.abs(other)) then return false end
    end
    for _, other in ipairs(get(id, "exclusiveTo") or {}) do
        if C_QuestLog.IsQuestFlaggedCompleted(other) or C_QuestLog.IsOnQuest(other) then return false end
    end
    return true
end

local function standingOK(id)
    for _, key in ipairs({ "requiredMinRep", "requiredMaxRep" }) do
        local need = get(id, key)
        if type(need) == "table" and need[1] and need[2] then
            local data = C_Reputation and C_Reputation.GetFactionDataByID and C_Reputation.GetFactionDataByID(need[1])
            local now = data and data.currentStanding or 0
            if key == "requiredMinRep" and now < need[2] then return false end
            if key == "requiredMaxRep" and now >= need[2] then return false end
        end
    end
    return true
end

function Quests.MoreRep(factionID, skip)
    if moreCache[factionID] then return moreCache[factionID] end
    local level, open = UnitLevel("player") or 1, {}
    for _, id in ipairs(byFaction[factionID] or {}) do
        local again = repeatable(id)
        if id ~= skip and eligible(id) and not ns.db.hiddenQuests[id] and not clutter(id) and not locked(id)
            and (again or not C_QuestLog.IsQuestFlaggedCompleted(id))
            and (get(id, "requiredLevel") or 0) <= level and standingOK(id) and preDone(id) then
            local amount = 0
            for _, reward in ipairs(get(id, "reputationReward") or {}) do
                if reward[1] == factionID then amount = reward[2] or 0 end
            end
            open[#open + 1] = { id = id, again = again, amount = amount, active = C_QuestLog.IsOnQuest(id) }
        end
    end
    -- In your log first, then ones you do once (most reputation first), then repeatable ones.
    table.sort(open, function(a, b)
        if a.active ~= b.active then return a.active end
        if a.again ~= b.again then return not a.again end
        if a.amount ~= b.amount then return a.amount > b.amount end
        return a.id < b.id
    end)
    local rows = {}
    local function row(left, right, kind) rows[#rows + 1] = { left, right, kind } end
    if #open > 0 then
        row("More reputation from", #open > SHOWN_MORE and ("%d quests"):format(#open) or "these quests", "keep")
        for i = 1, math.min(#open, SHOWN_MORE) do
            local q = open[i]
            local name = get(q.id, "name") or ("Quest " .. q.id)
            row(sided(q.id, name), q.active and "in your log" or ("+%d%s"):format(q.amount, q.again and ", repeatable" or ""))
            local who, where
            if q.active then who, where = whereTo(q.id) else who, where = whereTo(q.id, "startedBy") end
            if who then row(q.active and "  Hand in to" or "  Get it from", who) end
            if where then row("  Where", where) end
        end
    elseif GRIND[factionID] then
        row("Stuck? Try", GRIND[factionID], "keep")
    else
        row("Stuck?", "no open quests for it right now")
    end
    moreCache[factionID] = rows
    return rows
end

-- Does a quest in your log use the item?
function Quests.InLog(itemID)
    for _, entry in ipairs(index[itemID] or {}) do
        if C_QuestLog.IsOnQuest(entry.quest) then return true end
    end
    return false
end

-- For the word on its slot: "quest" while a quest in your log that uses the item
-- is not done, "ready" when all of those can be turned in, else nil.
function Quests.Progress(itemID)
    if not Quests.ready or not ns.Get("questWord") or ns.db.hiddenItems[itemID] then return nil end
    local state
    for _, entry in ipairs(index[itemID] or {}) do
        local id = entry.quest
        if C_QuestLog.IsOnQuest(id) and not ns.db.hiddenQuests[id] and not (C_QuestLog.IsFailed and C_QuestLog.IsFailed(id)) then
            if not C_QuestLog.IsComplete(id) then return "quest" end
            state = "ready"
        end
    end
    return state
end

-- The quest in your log that an item is sorted with, so that one quest's things
-- lie side by side. One you still work on counts before one that is done.
function Quests.Group(itemID)
    local best, bestDone
    for _, entry in ipairs(index[itemID] or {}) do
        local id = entry.quest
        if C_QuestLog.IsOnQuest(id) and not ns.db.hiddenQuests[id] then
            local complete = C_QuestLog.IsComplete(id) and true or false
            if not best or (bestDone and not complete) or (bestDone == complete and id < best) then best, bestDone = id, complete end
        end
    end
    return best
end

-- A set: a quest in your log that asks for two or more different things. Its
-- items get a border of one color, a color for each quest.
local asks = {} -- [quest] = how many different items it asks for
local hues, nextHue = {}, 0
local HUES = { { 0.72, 0.35, 1 }, { 0.2, 0.85, 1 }, { 1, 0.45, 0.75 }, { 0.55, 1, 0.3 }, { 1, 0.55, 0.15 }, { 1, 1, 1 } }
ns.On("PACKRAT_QUESTS", function() asks = {} end)
ns.On("QUEST_ACCEPTED", function() asks = {} end)
local function howMany(quest)
    if not asks[quest] then
        local n = 0
        for _, list in pairs(index) do
            for _, entry in ipairs(list) do
                if entry.quest == quest and entry.use == "objective" then n = n + 1 break end
            end
        end
        asks[quest] = n
    end
    return asks[quest]
end
-- quest, its name and color, when the item is part of a set; else nil.
function Quests.Set(itemID)
    if not ns.Get("questSets") or ns.db.hiddenItems[itemID] then return nil end
    learn(itemID)
    local quest = Quests.Group(itemID)
    if not quest or howMany(quest) < 2 then return nil end
    if not hues[quest] then nextHue = nextHue % #HUES + 1 hues[quest] = HUES[nextHue] end
    return quest, get(quest, "name") or titles[quest] or C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(quest) or ("Quest " .. quest), hues[quest]
end

-- How the slot of an item is framed: "quest" for quest items and what a quest in
-- your log asks for, "repeat" for what a repeatable quest takes, else nil.
-- Crafting materials would light up everywhere for quests hardly anyone does,
-- so they need a quest you know or reputation you can still earn.
local QUEST_CLASS, MATERIAL_CLASS = 12, 7
local kinds = {}
for _, event in ipairs({ "PACKRAT_QUESTS", "PACKRAT_STORAGE", "PACKRAT_SETTING", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "PLAYER_LEVEL_UP", "UPDATE_FACTION" }) do
    ns.On(event, function() kinds = {} end)
end
function Quests.Kind(itemID)
    if not Quests.ready then return nil end
    if kinds[itemID] ~= nil then return kinds[itemID] or nil end
    local kind = false
    local material = ns.Items.Info(itemID).class == MATERIAL_CLASS and not Quests.Reputation(itemID)
    if not ns.db.hiddenItems[itemID] then
        for _, entry in ipairs(index[itemID] or {}) do
            local id = entry.quest
            if C_QuestLog.IsOnQuest(id) then kind = repeatable(id) and kind ~= "quest" and "repeat" or "quest"
            elseif entry.use ~= "given" and kind ~= "quest" and not clutter(id) and not ns.db.hiddenQuests[id]
                and eligible(id) and not locked(id) and repeatable(id)
                and (not material or C_QuestLog.IsQuestFlaggedCompleted(id)) then kind = "repeat" end
            if kind == "quest" then break end
        end
        if not kind and ns.Items.Info(itemID).class == QUEST_CLASS then kind = "quest" end
    end
    kinds[itemID] = kind
    return kind or nil
end

-- The same for an item that is stored away. Crafting materials in the bank or in
-- a bag of their own are where they belong, so only a quest in your log lights
-- them up there.
function Quests.StoredKind(itemID)
    local kind = Quests.Kind(itemID)
    if kind == "repeat" and not ns.Get("storedHue") and ns.Tidy.IsReagent(itemID) and not Quests.InLog(itemID) then return nil end
    return kind
end

-- Handed out with a quest that is still ahead of this character: its name.
function Quests.Pending(itemID)
    for _, entry in ipairs(index[itemID] or {}) do
        local id = entry.quest
        if entry.use == "given" and not ns.db.hiddenQuests[id] and eligible(id) and not C_QuestLog.IsQuestFlaggedCompleted(id) then
            return sided(id, get(id, "name") or titles[id] or ("quest " .. id))
        end
    end
end

-- Parts of small secrets that are not quests: what to do with them.
local PAGES = {}
for id = 260348, 260358 do PAGES[id] = id ~= 260355 or nil end -- Barely Legible Journal Entry
-- The four echoes, in the order they are used in the Scarlet Monastery Library.
local BANNER = 278030
local ECHOES = {
    { 215425, "Swamp Echo", "Swamp of Sorrows 16.8, 53.8", "the warrior, 1st from the door" },
    { 215427, "Arathi Echo", "Arathi Highlands 62.2, 54.4", "the mage, 3rd from the door" },
    { 215428, "Theramore Echo", "Dustwallow Marsh 63.7, 42.4", "the paladin, 4th from the door" },
    { 215426, "Graveyard Echo", "Scarlet Monastery Graveyard, far left corner", "the priest, 2nd from the door" },
}
local function have(id)
    local bags, bank = ns.Storage.Mine(id)
    return bags + bank > 0
end
function Quests.Secret(itemID)
    if PAGES[itemID] then
        return { { "Keep", "a page for Evenshade's Journal", "keep" }, { "Use it at", "the book beside Mordent Evenshade" },
            { "Where", "Shen'dralas 35.1, 46.3" }, { "It takes", "7 pages" }, { "Reward", "only the story, as far as is known" } }
    end
    for turn, echo in ipairs(ECHOES) do
        if echo[1] == itemID then
            if have(BANNER) then return { { "You may not need it", "you already have the Scarlet Banner", "hint" } } end
            local rows = { { "Keep", "for the Scarlet Banner, a secret", "keep" }, { "Use it in", "Scarlet Monastery Library" },
                { "At the statue of", echo[4] }, { "Turn", turn .. " of 4" } }
            local missing = 0
            for _, other in ipairs(ECHOES) do
                if not have(other[1]) then
                    missing = missing + 1
                    rows[#rows + 1] = { "Still missing: " .. other[2], other[3], "hint" }
                end
            end
            if missing == 0 then rows[#rows + 1] = { "You have all four", "ready to go", "keep" } end
            rows[#rows + 1] = { "Reward", "a banner for your campfire" }
            return rows
        end
    end
end

-- "need" for a library book that is still to be handed in, "spare" for a copy of
-- one that was, or that is in the bank while another is in the bags; else nil.
function Quests.BookState(itemID, inBank)
    if not Quests.ready then return nil end
    for _, entry in ipairs(index[itemID] or {}) do
        local id = entry.quest
        if books[id] == itemID and eligible(id) and not ns.db.hiddenQuests[id] and not ns.db.hiddenItems[itemID] then
            if C_QuestLog.IsQuestFlaggedCompleted(id) or inBank and ns.Items.Find(itemID) then return "spare" end
            return "need"
        end
    end
end

-- A library book that is still to be handed in, as rows for the tooltip.
local REWARDS_AT = { 10, 20, 25, 35 }
function Quests.Book(itemID)
    for _, entry in ipairs(index[itemID] or {}) do
        local id = entry.quest
        if books[id] == itemID and not C_QuestLog.IsQuestFlaggedCompleted(id) and eligible(id) and not ns.db.hiddenQuests[id] then
            local rows, done = { { "Keep", "a library book to hand in", "keep" } }, 0
            local who, where = whereTo(id)
            if who then rows[#rows + 1] = { "Hand in to", who } end
            if where then rows[#rows + 1] = { "Where", where } end
            for quest in pairs(books) do if C_QuestLog.IsQuestFlaggedCompleted(quest) then done = done + 1 end end
            rows[#rows + 1] = { "Books handed in", tostring(done) }
            for _, at in ipairs(REWARDS_AT) do
                if done < at then rows[#rows + 1] = { "Next gear reward", ("at %d books, %d to go"):format(at, at - done) } break end
            end
            return rows
        end
    end
end

-- Things that call a boss, together with something else: what for and where.
local PILE = "Urok's Tribute Pile, Lower Blackrock Spire"
local SUMMONS = {
    [12533] = { { "Used for", "summoning Urok Doomhowl" }, { "Together with", "Omokk's Head" }, { "Where", PILE } },
    [12534] = { { "Used for", "summoning Urok Doomhowl" }, { "Together with", "a Roughshod Pike" }, { "Where", PILE } },
}
function Quests.Summons(itemID) return SUMMONS[itemID] end

-- Winter Veil things that are only good for a while: what they do, how to get more.
local MORE = { "Get more", "/kiss a Winter Reveler in an inn, once an hour" }
local HOLIDAY = {
    [21212] = { { "Use it up", "turns your mount into a reindeer", "hint" }, MORE },
    [21213] = { { "Use it up", "turns your mount into a reindeer", "hint" } },
    [21519] = { { "Use it up", "gives a friend +20 Spirit", "hint" }, { "How", "target the friend, then use it" },
        { "Best before", "Winter Veil ends" }, MORE },
}
function Quests.Holiday(itemID)
    local rows = {}
    for i, row in ipairs(HOLIDAY[itemID] or {}) do rows[i] = row end
    return rows[1] and rows or nil
end

-- Souvenirs that everyone wonders about: they do nothing, as far as is known.
local PUZZLES = { [271745] = true } -- Bloody Map
-- What to say about an odd item that no quest asks for, as rows for the tooltip.
-- price: what a vendor pays for it.
function Quests.Oddity(itemID, price)
    if not Quests.ready or Quests.Known(itemID) and not PUZZLES[itemID] then return nil end
    local ok, from = pcall(function() return db.Item.Get(itemID, "questRewards") end)
    local id = ok and type(from) == "table" and from[1] or nil
    local name = id and get(id, "name")
    local once = name and #from == 1 and not repeatable(id)
    local rows = { { "Keep for now", PUZZLES[itemID] and "nobody has found its use yet" or "no quest I know uses it", "hint" } }
    if name then rows[#rows + 1] = { "You got it from", sided(id, name) } end
    if once then rows[#rows + 1] = { "Can you get another?", "no, that quest is done only once" } end
    if price > 0 then rows[#rows + 1] = { "A vendor pays", ns.Items.ShortMoney(price) } end
    rows[#rows + 1] = { "Need the space?", once and "it does nothing so far, so it's your call" or "nothing known needs it, so it's your call" }
    return rows
end

-- Where an item that is only a clue leads, as rows for the tooltip.
function Quests.Clue(itemID) return CLUES[itemID] and CLUES[itemID].rows end

-- Librams for Mathredis Firestar: nothing to learn, but traded for an enchant on a
-- head or leg piece. What each one gives.
local LIBRAMS = { [11732] = "+150 mana", [11733] = "+100 health", [11734] = "+125 armor", [11736] = "+20 Fire Resistance", [11737] = "+8 to one stat" }
local LIBRAM_GOLD = 30
local LIBRAM_PARTS = { [11567] = 4, [11564] = 4 } -- Crystal Spire, Crystal Ward: how many, where it is known
function Quests.IsLibram(itemID) return LIBRAMS[itemID] ~= nil and not ns.db.hiddenItems[itemID] end
function Quests.Libram(itemID)
    if not Quests.IsLibram(itemID) then return nil end
    local rows = { { "Keep to trade in", LIBRAMS[itemID] .. " on head or legs", "keep" } }
    for _, entry in ipairs(Quests.ready and db and index[itemID] or {}) do
        local parts = entry.use == "objective" and (get(entry.quest, "objectives") or {})[3]
        if parts then
            local who, where = whereTo(entry.quest)
            if who then rows[#rows + 1] = { "Hand in to", who } end
            if where then rows[#rows + 1] = { "Where", where } end
            local title = "Bring along"
            for _, part in ipairs(parts) do
                local id = part[1]
                if id ~= itemID then
                    local bags, bank = ns.Storage.Mine(id)
                    rows[#rows + 1] = { title, (LIBRAM_PARTS[id] and LIBRAM_PARTS[id] .. " " or "") .. (ns.Items.Info(id).name or "...") .. (bags + bank > 0 and ", you have " .. bags + bank or "") }
                    title = " "
                end
            end
            break
        end
    end
    rows[#rows + 1] = { " ", LIBRAM_GOLD .. " gold" }
    return rows
end

-- The faction a repeatable hand-in of the item gives reputation with, for anyone
-- in the guild; "" when its name is not known. nil when there is none.
function Quests.HandIn(itemID)
    for _, entry in ipairs(Quests.ready and index[itemID] or {}) do
        local reward = entry.use == "objective" and (get(entry.quest, "reputationReward") or {})[1]
        if reward and (reward[2] or 0) > 0 and repeatable(entry.quest) and not clutter(entry.quest) then
            local data = C_Reputation and C_Reputation.GetFactionDataByID and C_Reputation.GetFactionDataByID(reward[1])
            return data and data.name or ""
        end
    end
end

-- False when no quest at all is known to use the item.
function Quests.Known(itemID) return not Quests.ready or #(index[itemID] or {}) > 0 end

-- For an item whose quests are not on the tooltip: which quest it was for, and why
-- this character does not need it. nil when there is nothing to say.
function Quests.Note(itemID)
    if not Quests.ready or ns.db.hiddenItems[itemID] or #Quests.For(itemID) > 0 then return nil end
    local mine = UnitFactionGroup("player")
    local best, rank, count = nil, 0, 0
    for _, entry in ipairs(index[itemID] or {}) do
        local id = entry.quest
        if not clutter(id) and not ns.db.hiddenQuests[id] then
            local side, done = Quests.Side(id), C_QuestLog.IsQuestFlaggedCompleted(id)
            local name = sided(id, get(id, "name") or titles[id] or ("quest " .. id))
            local worth = done and 3 or side and side ~= mine and 2 or 1
            count = count + 1
            if worth > rank then
                rank, best = worth, name .. (done and ", done" or worth == 1 and not eligible(id) and ", not for your race or class" or "")
            end
        end
    end
    return best and best .. (count > 1 and (" and %d more"):format(count - 1) or "")
end

---------------------------------------------------------------- what is it for?
-- Things the game says little about. Sources: guides for Forever, December 2026.
local function mine(id) local bags, bank = ns.Storage.Mine(id) return bags + bank end
local function done(id) return C_QuestLog.IsQuestFlaggedCompleted(id) end
local function horde() return UnitFactionGroup("player") == "Horde" end
local function itemName(id) return ns.Items.Info(id).name or "..." end
local function low(level) return (UnitLevel("player") or 1) > level end

-- The trade camp near the Crossroads or in Redridge: crates and writs.
local function camp()
    if horde() then return "Dokimi", "west of the Crossroads, Barrens 50.0, 29.2" end
    return "Marcy Baker", "Redridge Mountains 9.6, 71.0"
end
-- The camp's own quests, one after the other: a first delivery, 3 crates, then 3 writs.
local function firstBonus(rows, writ)
    local first, hired, special = 98247, 100360, 100362
    if horde() then first, hired, special = 98248, 100361, 100363 end
    if not done(first) then rows[#rows + 1] = { "Your first one", "also gives 2,000 reputation and 50 Favor", "hint" }
    elseif not done(hired) then
        if not writ then rows[#rows + 1] = { "Quest: You're Hired!", "3 full crates give 3,000 reputation and 25 Favor more", "hint" } end
    elseif writ and not done(special) then rows[#rows + 1] = { "Quest: Special Deliveries", "3 writs give 4,000 reputation and 30 Favor more", "hint" } end
end

local FULL_FIRST, FULL_LAST = 248765, 248779 -- crates that are filled and sealed
function Quests.IsFull(itemID) return itemID >= FULL_FIRST and itemID <= FULL_LAST end
-- Waylaid Crates: Merchant's Favor, then what fills it. One of these is enough.
local CRATES = {
    [248682] = { 5, { 2447, 20 }, { 765, 20 }, { 2449, 10 }, { 785, 10 }, { 2450, 10 } }, -- Apprentice Herbs
    [248683] = { 5, { 2770, 20 }, { 2771, 20 } }, -- Apprentice Ore
    [248684] = { 5, { 2589, 40 }, { 2318, 20 } }, -- Apprentice Textiles
    [248685] = { 5, { 10940, 20 }, { 10939, 4 }, { 10978, 6 }, { 11084, 2 } }, -- Apprentice Curiosities
    [248686] = { 10, { 3820, 10 }, { 2453, 10 }, { 3355, 10 }, { 3369, 10 }, { 3356, 10 } }, -- Journeyman Herbs
    [248687] = { 10, { 2775, 10 }, { 2772, 20 } }, -- Journeyman Ore
    [248688] = { 10, { 2592, 20 }, { 4306, 40 }, { 2319, 20 } }, -- Journeyman Textiles
    [248689] = { 10, { 11083, 20 }, { 11082, 4 }, { 11138, 6 }, { 11139, 2 } }, -- Journeyman Curiosities
    [248690] = { 15, { 3357, 20 }, { 3818, 10 }, { 3821, 10 }, { 3358, 10 } }, -- Earthly Expert Herbs
    [248691] = { 15, { 3819, 10 }, { 4625, 10 }, { 8831, 20 }, { 8836, 10 } }, -- Flowering Expert Herbs
    [248692] = { 15, { 2776, 10 }, { 3858, 20 } }, -- Expert Ore
    [248693] = { 15, { 4338, 40 }, { 4234, 20 } }, -- Expert Textiles
    [248694] = { 15, { 11137, 20 }, { 11135, 4 }, { 11177, 6 }, { 11178, 2 } }, -- Expert Curiosities
    [248695] = { 20, { 13464, 10 }, { 8838, 20 }, { 8839, 10 }, { 8845, 10 }, { 8846, 10 } }, -- Earthly Artisan Herbs
    [248696] = { 20, { 13463, 20 }, { 13465, 20 }, { 13466, 20 }, { 13467, 20 } }, -- Flowering Artisan Herbs
    [248697] = { 20, { 7911, 10 }, { 10620, 20 }, { 11370, 20 } }, -- Artisan Ore
    [248698] = { 20, { 14047, 40 }, { 4304, 20 }, { 8170, 20 } }, -- Artisan Textiles
    [248699] = { 20, { 11176, 20 }, { 11175, 4 }, { 14343, 6 }, { 14344, 2 } }, -- Artisan Curiosities
    [248702] = { 10, { 4231, 2 }, { 2996, 20 } }, -- Apprentice Fabrics
    [248703] = { 10, { 2840, 20 }, { 3576, 20 }, { 2841, 10 } }, -- Apprentice Ingots
    [248704] = { 10, { 4359, 16 }, { 4361, 16 }, { 4363, 4 } }, -- Apprentice Parts
    [248705] = { 20, { 2997, 6 }, { 4305, 10 }, { 4233, 2 } }, -- Journeyman Fabrics
    [248706] = { 20, { 2842, 10 }, { 3575, 20 } }, -- Journeyman Ingots
    [248707] = { 20, { 4371, 8 }, { 4375, 7 }, { 4382, 4 }, { 10558, 45 } }, -- Journeyman Parts
    [248708] = { 30, { 4339, 8 }, { 4236, 2 } }, -- Expert Fabrics
    [248709] = { 30, { 3860, 20 }, { 3859, 15 }, { 3577, 10 } }, -- Expert Ingots
    [248710] = { 30, { 4387, 8 }, { 10559, 5 }, { 10560, 12 }, { 10561, 5 } }, -- Expert Parts
    [248711] = { 40, { 14048, 8 }, { 8172, 2 } }, -- Artisan Fabrics
    [248712] = { 40, { 11371, 2 }, { 6037, 10 }, { 12359, 20 } }, -- Artisan Ingots
    [248713] = { 40, { 15994, 5 }, { 18631, 5 }, { 16000, 2 } }, -- Artisan Parts
}
function Quests.IsCrate(itemID) return CRATES[itemID] ~= nil and not ns.db.hiddenItems[itemID] end
local function bundle(part) return part[2] .. " " .. itemName(part[1]) end
-- The bundle you already own, else nil.
local function owned(crate)
    for i = 2, #crate do if mine(crate[i][1]) >= crate[i][2] then return crate[i] end end
end
-- You have enough of it for a crate of yours: which one, and how many it takes.
function Quests.FillsMine(itemID)
    for _, one in ipairs(Quests.Fills(itemID) or {}) do
        if not one.guild and mine(itemID) >= one.need then return one.crate, one.need end
    end
end
function Quests.FillWith(itemID) return "you have " .. bundle(owned(CRATES[itemID])) end
function Quests.CanFill(itemID) return Quests.IsCrate(itemID) and owned(CRATES[itemID]) ~= nil end

-- Filling them together: what you, your other characters and the guild bank have of each bundle.
-- { part, need, me, alts, guild, who }, the one that lacks the least first.
local function supplies(crate)
    local out = {}
    local inGuild = IsInGuild()
    for i = 2, #crate do
        local id, need = crate[i][1], crate[i][2]
        local s = { part = crate[i], id = id, need = need, me = mine(id), alts = 0, guild = inGuild and ns.Guild.Count(id) or 0 }
        for who, held in pairs(ns.Storage.Owned(id) or {}) do
            local n = who ~= ns.Storage.Me() and ns.Storage.MySide(who) and held.bags + held.bank or 0
            if n > 0 then
                s.alts = s.alts + n
                if not s.most or n > s.most then s.who, s.most = who, n end
            end
        end
        s.share = math.min(1, (s.me + s.alts + s.guild) / need)
        s.mine = math.min(1, (s.me + s.alts) / need)
        out[#out + 1] = s
    end
    table.sort(out, function(a, b)
        if a.mine ~= b.mine then return a.mine > b.mine end
        if a.share ~= b.share then return a.share > b.share end
        return a.id < b.id
    end)
    return out
end
-- Where the best bundle can come from, as rows. Nothing when you have none of it anywhere.
local function together(crate, rows)
    local s = supplies(crate)[1]
    if not s or s.me >= s.need or s.share == 0 then return end
    local left, from = s.need - s.me, {}
    if s.me > 0 then from[1] = "you " .. s.me end
    if s.alts > 0 then
        from[#from + 1] = (s.most == s.alts and ns.Storage.ColoredName(s.who) or "your others") .. " " .. s.alts
        left = left - s.alts
    end
    if left > 0 and s.guild > 0 then
        from[#from + 1] = "guild bank " .. s.guild
        left = left - s.guild
    end
    rows[#rows + 1] = { left <= 0 and "Fill it together" or "You're close with", bundle(s.part), left <= 0 and "keep" or "hint" }
    rows[#rows + 1] = { "   " .. (left > 0 and left .. " short" or "Get it from"), table.concat(from, ", ") }
end

-- For the guild bank. How many of `count` crates its own stock fills; the bundle it is closest
-- to; and how many of that are missing for one.
function Quests.CrateStock(itemID, count)
    local crate = CRATES[itemID]
    if not crate then return nil end
    local fills, best, lack = 0, nil, nil
    for i = 2, #crate do
        local part = crate[i]
        local have = ns.Guild.Count(part[1])
        fills = fills + math.floor(have / part[2])
        local missing = math.max(0, part[2] - have)
        if not best or missing / part[2] < lack / best[2] then best, lack = part, missing end
    end
    return math.min(fills, count or 1), best, lack, crate[1]
end
-- A crate in the guild bank, for everyone who hovers it.
function Quests.GuildCrate(itemID)
    if Quests.IsFull(itemID) then return Quests.Purpose(itemID) end
    if not Quests.IsCrate(itemID) then return nil end
    local crate = CRATES[itemID]
    local rows, have = {}, owned(crate)
    if have then rows[1] = { "You can fill it", "you have " .. bundle(have), "keep" }
    else
        local fills, best, lack = Quests.CrateStock(itemID, 1)
        if fills > 0 then rows[1] = { "The guild bank can fill it", bundle(best), "keep" }
        else
            rows[1] = { "It takes", bundle(best), "hint" }
            rows[2] = { "In the guild bank", ("%d, %d short"):format(best[2] - lack, lack) }
            local bring = math.min(lack, mine(best[1]))
            if bring > 0 then rows[3] = { "You could bring", bring .. " " .. itemName(best[1]), "keep" } end
        end
    end
    local who, where = camp()
    rows[#rows + 1] = { "Full, it earns", crate[1] .. " Merchant's Favor for who hands it in" }
    rows[#rows + 1] = { "Hand it in to", who .. ", " .. where }
    return rows
end
-- Which crates a material fills: yours, or one in the guild bank. { { crate, need, guild } }
local fillers
for _, event in ipairs({ "PACKRAT_STORAGE", "PACKRAT_GUILD", "BAG_UPDATE_DELAYED", "PLAYER_GUILD_UPDATE" }) do ns.On(event, function() fillers = nil end) end
function Quests.Fills(itemID)
    if not fillers then
        fillers = {}
        local inGuild = IsInGuild()
        for id, crate in pairs(CRATES) do
            local yours = mine(id) > 0
            if not ns.db.hiddenItems[id] and (yours or inGuild and ns.Guild.Count(id) > 0) then
                for i = 2, #crate do
                    local item = crate[i][1]
                    fillers[item] = fillers[item] or {}
                    table.insert(fillers[item], { crate = id, need = crate[i][2], guild = not yours })
                end
            end
        end
        for _, list in pairs(fillers) do table.sort(list, function(a, b) if a.guild ~= b.guild then return b.guild end return a.crate < b.crate end) end
    end
    return fillers[itemID]
end
function Quests.Crate(itemID)
    local crate = CRATES[itemID]
    if not Quests.IsCrate(itemID) then return nil end
    local rows, have, count = {}, owned(crate), math.max(1, mine(itemID))
    local brings = ns.Prices.WorthAuction({ itemID = itemID, hyperlink = "item:" .. itemID, stackCount = count, quality = 1 })
    local sale = brings and ("about %s after the cut"):format(ns.Items.ShortMoney(brings))
    local cheap, cost
    for i = 2, #crate do
        local each = ns.Prices.AuctionID(crate[i][1])
        if each and (not cost or each * crate[i][2] < cost) then cheap, cost = crate[i], each * crate[i][2] end
    end
    if have then
        rows[1] = { "Fill it", "you have " .. bundle(have), "keep" }
        if sale then rows[2] = { "Or auction it empty", sale, "auction" } end
    elseif sale then rows[1] = { "Auction it" .. (count > 1 and " (" .. count .. ")" or ""), sale, "auction" }
    else rows[1] = { "Keep to fill", "it's hardly worth anything empty", "hint" } end
    if cheap then rows[#rows + 1] = { "Cheapest to fill", ("%s, about %s"):format(bundle(cheap), ns.Items.ShortMoney(cost)) }
    elseif not have and supplies(crate)[1].share == 0 then
        for i = 2, #crate do rows[#rows + 1] = { i == 2 and "Fill it with" or "   or", bundle(crate[i]) } end
    end
    if not have then together(crate, rows) end
    local who, where = camp()
    rows[#rows + 1] = { "Full, it earns", crate[1] .. " Merchant's Favor" }
    rows[#rows + 1] = { "Hand it in to", who }
    rows[#rows + 1] = { "Where", where }
    firstBonus(rows)
    return rows
end

-- Sealed writs: a random order inside. Reputation, gold, and the level it needs.
local SEALED = { [262887] = {}, [248206] = {}, [262888] = { "175 reputation, up to 1g", 10 },
    [262889] = { "225 reputation, up to 2g 50s", 20 }, [262890] = { "300 reputation, up to 6g", 35 } }
local WRIT_FIRST, WRIT_LAST = ORDER_FIRST, ORDER_LAST -- the orders themselves
local ORDERS = { { 94004, 94004 }, { 94212, 94400 } } -- and their quests
local function ordersDone(level)
    local n, all = 0, 0
    for _, range in ipairs(ORDERS) do
        for id = range[1], range[2] do
            local by = get(id, "startedBy")
            local item = by and by[3] and by[3][1]
            if item and item >= WRIT_FIRST and item <= WRIT_LAST and get(id, "requiredLevel") == level then
                all = all + 1
                if done(id) then n = n + 1 end
            end
        end
    end
    return n, all
end
local function sealedWrit(itemID)
    local writ = SEALED[itemID]
    local rows = { { "Open it", "right-click: there's one random order inside", "keep" },
        { "Then", "buy or make what it asks for" }, { "Bring it to", "the customer, marked on your map" } }
    if writ[1] then rows[#rows + 1] = { "It pays", writ[1] } end
    if Quests.talking and (writ[2] == 20 or writ[2] == 35) then
        if (UnitLevel("player") or 1) < writ[2] then rows[#rows + 1] = { "Wait until", "level " .. writ[2], "hint" } end
        local n, all = ordersDone(writ[2])
        if all > 0 then rows[#rows + 1] = { "Orders you did", ("%d of %d"):format(n, all) } end
    end
    rows[#rows + 1] = { "Good to know", "each order counts once, a double is for the auction house" }
    firstBonus(rows, true)
    return rows
end
local function openWrit(itemID)
    for _, entry in ipairs(index[itemID] or {}) do
        local id = entry.quest
        if ((get(id, "startedBy") or {})[3] or {})[1] == itemID then
            if done(id) then
                local brings = ns.Prices.WorthAuction({ itemID = itemID, hyperlink = "item:" .. itemID, stackCount = mine(itemID), quality = 1 })
                return { brings and { "Auction it", ("about %s after the cut"):format(ns.Items.ShortMoney(brings)), "auction" }
                    or { "Get rid of it", "you did this order already", "go" }, brings and { "Why", "you did this order already" } or nil }
            end
            local rows = { { "Keep", "an order to deliver", "keep" } }
            for _, part in ipairs((get(id, "objectives") or {})[3] or {}) do
                if part[1] ~= itemID then rows[#rows + 1] = { "Bring", itemName(part[1]) .. ", you have " .. mine(part[1]) } end
            end
            local who, where = whereTo(id)
            if who then rows[#rows + 1] = { "Customer", who } end
            if where then rows[#rows + 1] = { "Where", where } end
            return rows
        end
    end
end

-- The Dawn Waker, a long secret. What each part is for.
local TEARS, STAR, MOTE, RING = 282431, 282548, 282547, 264908
local GLOBE, TOME, HILT, BLADE = 282337, 282404, 282315, 276188
local WAKER = {
    [GLOBE] = true,
    [282699] = "show it to Mordent Evenshade, Shen'dralas 35.0, 46.5",
    [TOME] = "for the spirit at the Zoram Strand and Mordent Evenshade",
    [282406] = "opens Narassin's Strongbox, Tower of Althalaxx, Darkshore",
    [272313] = "bring it to Ealaane Nimbuswalker, Zephras Isle 65.9, 74.4",
    [HILT] = "gets the Arcanum of Binding in Dire Maul",
    [BLADE] = "needed at the very end, on Zephras Isle",
    [TEARS] = "20 of them cleanse the Befouled Water Globe",
    [STAR] = "helps to cleanse the Befouled Water Globe",
    [MOTE] = "helps to cleanse the Befouled Water Globe",
}
local function waker(itemID)
    local rows = { { "Keep", "part of a big secret, the Dawn Waker", "keep" } }
    if itemID ~= GLOBE then rows[2] = { "Its part", WAKER[itemID] }
    else
        rows[2] = { "What to do", "use it at the Shrine of Coalescence" }
        rows[3] = { "Where", "Mount Hyjal 72.7, 37.2" }
        rows[4] = { "But first", "see Mordent Evenshade, Shen'dralas 35.0, 46.5" }
        for _, part in ipairs({ { STAR, 1, "Ruins of Isildien, Feralas, with 4 players" }, { MOTE, 1, "chest under water, Azshara 66.0, 54.1" },
            { TEARS, 20, "ghosts of Lake Kel'Theril, Winterspring" } }) do
            local have = mine(part[1])
            rows[#rows + 1] = { ("%s %d / %d"):format(itemName(part[1]), math.min(have, part[2]), part[2]),
                have >= part[2] and "you have it" or part[3], have >= part[2] and "keep" or "hint" }
        end
        local missing = {}
        for _, id in ipairs({ RING, TOME, HILT, BLADE }) do if mine(id) == 0 then missing[#missing + 1] = itemName(id) end end
        for i, name in ipairs(missing) do rows[#rows + 1] = { i == 1 and "Not in your bags or bank" or " ", name } end
    end
    rows[#rows + 1] = { "Reward", "the weapon Eluvi'tor and a wisp pet" }
    return rows
end

-- A few quests to pick up on Mount Hyjal, the lowest first.
local function ready(id)
    if done(id) or C_QuestLog.IsOnQuest(id) or ns.db.hiddenQuests[id] or repeatable(id) or not eligible(id) then return false end
    if (get(id, "requiredLevel") or 0) > (UnitLevel("player") or 1) or get(id, "requiredMinRep") then return false end
    for _, other in ipairs(get(id, "exclusiveTo") or {}) do if done(other) or C_QuestLog.IsOnQuest(other) then return false end end
    local single, group = get(id, "preQuestSingle"), get(id, "preQuestGroup")
    if single and #single > 0 then
        local any = false
        for _, other in ipairs(single) do any = any or done(other) end
        if not any then return false end
    end
    for _, other in ipairs(group or {}) do if not done(math.abs(other)) then return false end end
    return ((get(id, "startedBy") or {})[1] or {})[1] ~= nil
end
local HYJAL_SHOWN, GROWN_UP = 3, 50 -- quests, level to take them 
local function hyjalQuests(rows)
    if not Quests.ready or not Quests.talking then return end
    local open, active = {}, 0
    for _, id in ipairs(hyjal) do
        if C_QuestLog.IsOnQuest(id) then active = active + 1 elseif (get(id, "requiredLevel") or 0) >= GROWN_UP and ready(id) then open[#open + 1] = id end
    end
    table.sort(open, function(a, b)
        local x, y = get(a, "questLevel") or 0, get(b, "questLevel") or 0
        if x ~= y then return x < y end
        return a < b
    end)
    if active > 0 then rows[#rows + 1] = { "In your log for Hyjal", active .. (active == 1 and " quest" or " quests"), "hint" } end
    rows[#rows + 1] = { "Quests to pick up there", #open > 0 and tostring(#open) or "none for you right now", "hint" }
    for i = 1, math.min(#open, HYJAL_SHOWN) do
        local who, where = whereTo(open[i], "startedBy")
        rows[#rows + 1] = { "   " .. (get(open[i], "name") or "?"), (who or "") .. (where and where:match(" [%d%.]+, [%d%.]+$") or "") }
    end
end
local FUR, FEATHER = "5 Chillwind Chimaera Fur", "5 Winterspring Owl Feathers"
local function shroud()
    local rows = { { "Keep", "it gets you past the elites to Mount Hyjal", "keep" },
        { "Where", "Darkwhisper Gorge, south Winterspring" }, { "Drink it", "at the entrance, 59.9, 73.8, not in a fight" },
        { "Careful", "it hides you, but don't walk right next to them" } }
    hyjalQuests(rows)
    rows[#rows + 1] = { "After that", "fly there: Bluebell, Hyjal 55.0, 82.8" }
    rows[#rows + 1] = { "Get more from", "Evie Whirlbrew, Everlook 60.8, 37.8" }
    rows[#rows + 1] = { "She wants", FUR }
    rows[#rows + 1] = { " ", FEATHER }
    return rows
end

-- Keys and calls for a boss that belong to no quest. top: the level from which its loot is old.
local GAHZ = 2770
local USES = {
    [9240] = { top = 56, { "Keep for now", "it calls the boss Gahz'rilla", "hint" }, { "How", "hit the gong by the pool" }, { "Where", "Zul'Farrak, Tanaris" }, quest = GAHZ,
        { "What for", "its scale buys the Carrot on a Stick" }, { "Get another", "yes, with a new Sacred Mallet" } },
    [9241] = { top = 56, { "Keep for now", "it becomes the Mallet of Zul'Farrak", "hint" }, { "How", "use it at the altar on top of Jintha'Alor" }, { "Where", "The Hinterlands" },
        { "What for", "the mallet calls Gahz'rilla in Zul'Farrak" }, quest = GAHZ },
    [275989] = { top = 36, { "Keep for now", "it calls a secret boss, Lyn the Ignored", "hint" }, { "How", "use it in the ritual circle in the sewers" },
        { "Where", "City of Dalaran, Alterac Mountains" } },
    [276561] = { top = 36, { "Keep for now", "it becomes the Tome of Dalaran", "hint" }, { "How", "use it at the Leyline Focus" }, { "Where", "Ambermill, Silverpine 63.4, 64.3" },
        { "What for", "the tome calls a secret boss in the City of Dalaran" } },
    [7740] = { top = 52, { "Keep for now", "half of the Staff of Prehistoria", "hint" }, { "Together with", "The Shaft of Tsol, from Revelosh" }, { "What for", "it wakes the boss Ironaya" }, { "Where", "Uldaman, the Map Chamber" } },
    [7741] = { top = 52, { "Keep for now", "half of the Staff of Prehistoria", "hint" }, { "Together with", "the Gni'kiv Medallion, from Baelog's chest" }, { "What for", "it wakes the boss Ironaya" }, { "Where", "Uldaman, the Map Chamber" } },
    [7733] = { top = 52, { "Keep for now", "it wakes the boss Ironaya", "hint" }, { "Where", "Uldaman, the Map Chamber" } },
    [13523] = { { "Keep for now", "it calls the boss Kirtonos the Herald", "hint" }, { "How", "use it on the Brazier of the Herald" }, { "Where", "Scholomance" } },
    [19931] = { { "Keep", "it calls a boss", "keep" }, { "How", "use it on the Brazier of Madness" }, { "Where", "Edge of Madness, Zul'Gurub" } },
    [19974] = { { "Keep", "it calls the boss Gahz'ranka", "keep" }, { "How", "fish with it, it takes a lot of Fishing" }, { "Where", "Zul'Gurub" } },
}
-- In a few words, for the guild bank.
function Quests.UseOf(itemID) return USES[itemID] and USES[itemID][1][2] end
local function uses(itemID)
    local entry, rows = USES[itemID], {}
    for i, row in ipairs(entry) do rows[i] = row end
    if entry.quest then
        local name = sided(entry.quest, get(entry.quest, "name") or "Gahz'rilla")
        rows[#rows + 1] = { "Its quest", name .. (done(entry.quest) and ", done" or C_QuestLog.IsOnQuest(entry.quest) and ", in your log" or ", not done yet"),
            not done(entry.quest) and "hint" or nil }
    end
    if entry.top and low(entry.top) and (not entry.quest or done(entry.quest)) then
        rows[#rows + 1] = { "Need the space?", "you've outgrown that dungeon's loot, so it can go" }
    end
    return rows
end

-- Keys: what they open, where, a note, and the level from which that place is old.
local BRD, DM, STRAT, SM, ZF = "Blackrock Depths", "Dire Maul North", "Stratholme", "Scarlet Monastery", "Zul'Farrak"
local AGAIN, ONCE = "as often as you like", "once, then the key is gone"
local BOX = "all of them together call Postmaster Malown"
local KEYS = {
    [11197] = { "the Dark Coffer", "the Black Vault, " .. BRD, ONCE }, [11078] = { "a Relic Coffer, there are 12", "the Black Vault, " .. BRD, ONCE },
    [11115] = { "the Secret Safe", "the Black Vault, " .. BRD, ONCE }, [11000] = { "the Shadowforge doors, a shortcut", BRD, AGAIN },
    [11140] = { "the prison cells", "Detention Block, " .. BRD, AGAIN }, [11602] = { "the back door of the bar", "the Grim Guzzler, " .. BRD, ONCE },
    [7146] = { "the Armory and the Cathedral", SM .. ", also doors in " .. STRAT, AGAIN }, [6893] = { "the back door", "Gnomeregan", AGAIN, 50 },
    [13704] = { "the front door, for your whole group", "Scholomance", AGAIN }, [13873] = { "the Viewing Room", "Scholomance", ONCE },
    [12382] = { "the back door to the undead side", STRAT, AGAIN }, [18249] = { "the doors to the west and north wings", "Dire Maul", AGAIN },
    [13302] = { "the postbox at Market Row", STRAT, BOX }, [13303] = { "the postbox at Crusaders' Square", STRAT, BOX },
    [13304] = { "the postbox at Festival Lane", STRAT, BOX }, [13305] = { "the postbox at Elders' Square", STRAT, BOX },
    [13306] = { "the postbox at King's Square", STRAT, BOX }, [13307] = { "the postbox by Ezra Grimm's shop", STRAT, BOX },
    [18250] = { "the shackles of Knot Thimblejack", DM, ONCE }, [18266] = { "the courtyard door", DM, ONCE },
    [18268] = { "the inner door to the king", DM, ONCE }, [245675] = { "the inner door to the king", DM, ONCE },
    [5396] = { "the gate to Loch Modan", "Searing Gorge", AGAIN }, [21761] = { "a Scarab Coffer", "Ahn'Qiraj", ONCE }, [21762] = { "a Large Scarab Coffer", "Ahn'Qiraj", ONCE },
    [277507] = { "the sewer gate, for your whole group", "City of Dalaran, Alterac Mountains", AGAIN }, [8444] = { "the troll cages on the stairs", ZF, ONCE, 56 },
    [5397] = { "nothing, it's powder for the cannon", "the last door in the Deadmines", nil, 30 },
    [10460] = { "nothing, it puts out the eternal flames", "Sunken Temple, to call the Avatar of Hakkar" },
    [5020] = { "a Kolkar Booty chest", "Kolkar camps, The Barrens", ONCE, 25 }, [7923] = { "the tower door", "Defias tower, Westfall" },
    [15869] = { "locks up to 25", "any lock like that", ONCE }, [15870] = { "locks up to 125", "any lock like that", ONCE },
    [15871] = { "locks up to 200", "any lock like that", ONCE }, [15872] = { "locks up to 300", "any lock like that", ONCE },
}
-- Does the item's own tooltip have a "Use:" line?
local function usable(id)
    if not (C_Item.GetItemSpell and C_Item.GetItemSpell(id)) then return false end
    local data = C_TooltipInfo and C_TooltipInfo.GetHyperlink and C_TooltipInfo.GetHyperlink("item:" .. id)
    local start = ITEM_SPELL_TRIGGER_ONUSE or "Use:"
    for _, line in ipairs(data and data.lines or {}) do
        local text = line.leftText
        if text and not ns.Hidden(text) and text:sub(1, #start) == start then return true end
    end
    return false
end
function Quests.Key(itemID)
    local key = KEYS[itemID]
    if key then
        local rows = { { key[1]:find("^nothing") and "Keep" or "Keep, it opens", (key[1]:gsub("^nothing, ", "")), "keep" }, { "Where", key[2] } }
        if key[3] then rows[3] = { key[3] == BOX and "Good to know" or "It works", key[3] } end
        if key[4] and low(key[4]) then rows[#rows + 1] = { "Need the space?", "you've outgrown that place, so it can go" } end
        return rows
    end
    -- The game files tools among the keys too: those say themselves what they do.
    if usable(itemID) then
        local rows = { { "Keep for now", "you can use it: see the green text", "hint" } }
        local reward = db and db.Item.questRewards(itemID)
        local name = reward and get(reward[1], "name")
        if name then rows[2] = { "Reward from", name } end
        return rows
    end
    local rows = { { "Keep for now", "a key, but I don't know yet what it opens", "hint" } }
    local from = Quests.DroppedBy(itemID)
    if from then rows[2] = { "It comes from", from } rows[3] = { "Tip", "what it opens is often close by" } end
    return rows
end

-- Toys: "new" when using it adds it to your Toy Box, "known" when it is in there already.
function Quests.ToyState(itemID)
    if not (C_ToyBox and C_ToyBox.GetToyInfo) or ns.db.hiddenItems[itemID] or C_ToyBox.GetToyInfo(itemID) ~= itemID then return nil end
    return PlayerHasToy and PlayerHasToy(itemID) and "known" or "new"
end
local function toy(itemID, state)
    local bag, slot = ns.Items.Find(itemID)
    if not bag then bag, slot = ns.Items.FindInBank(itemID) end
    local info = bag and C_Container.GetContainerItemInfo(bag, slot)
    local brings = info and ns.Prices.WorthAuction(info)
    local sale = brings and ("about %s after the cut"):format(ns.Items.ShortMoney(brings))
    if state == "new" then
        return { { "Use it", "it goes into your Toy Box and frees the slot", "hint" }, sale and { "Or auction it", sale, "auction" } or nil }
    end
    local price = ns.Items.Info(itemID).price or 0
    return { sale and { "Auction it", sale, "auction" } or price > 0 and { "Sell it", "a vendor pays " .. ns.Items.ShortMoney(price), "go" }
        or { "Get rid of it", "it's only a double", "go" }, { "Why", "this toy is already in your Toy Box" } }
end

-- Runed rods: a better one also does the work of the ones before it. The skill for each,
-- the metal rod it is made from, and what else goes in.
local RODS = {
    { 6218, 1 },
    { 6339, 100, { 6338, 1 }, { 10940, 3 }, { 10938, 4 }, { 1210, 1 } },
    { 11130, 150, { 11128, 1 }, { 5500, 1 }, { 11082, 1 }, { 11083, 1 } },
    { 11145, 200, { 11144, 1 }, { 7971, 1 }, { 11135, 1 }, { 11137, 1 } },
    { 16207, 290, { 16206, 1 }, { 13926, 1 }, { 16204, 10 }, { 16203, 4 }, { 14343, 4 }, { 14344, 2 } },
}
local ENCHANTING = 333
local function rod(itemID)
    local at, best = 1, 0
    for i, one in ipairs(RODS) do
        if one[1] == itemID then at = i end
        if mine(one[1]) > 0 then best = i end
    end
    local have = ns.Recipes.Skill(ENCHANTING)
    local price = ns.Items.Info(itemID).price or 0
    if not have then return { { "Not for you", "only enchanters use it", "hint" }, price > 0 and { "A vendor pays", ns.Items.ShortMoney(price) } or nil } end
    if best > at then
        return { { "You can sell it", "your " .. itemName(RODS[best][1]) .. " does its work too", "go" },
            { "To be sure", "try one old enchant with the new rod first" }, price > 0 and { "A vendor pays", ns.Items.ShortMoney(price) } or nil }
    end
    local rows = { { "Keep", "your best rod, your enchants need it", "keep" } }
    local after = RODS[at + 1]
    if after then
        rows[2] = { "The next one", itemName(after[1]) .. (have < after[2] and ", from Enchanting " .. after[2] .. ", you have " .. have or ", you can make it now"), have >= after[2] and "hint" or nil }
        for i = 3, #after do
            local part = after[i]
            local n = mine(part[1])
            rows[#rows + 1] = { i == 3 and "It takes" or " ", ("%d %s, you have %d"):format(part[2], itemName(part[1]), n), n >= part[2] and "keep" or nil }
        end
        rows[#rows + 1] = { "Then", "you can sell this one" }
    end
    return rows
end

-- The Eggscilloscope, the reward from Egg Freezing: only Egg Collection still wants it.
local EGGS, EGG_COLLECTION = 12144, 4735
local function eggTool()
    if done(EGG_COLLECTION) then
        return { { "It can go", "you've done Egg Collection, the last quest for it", "go" }, { "What it does", "freezes eggs in the Rookery, Upper Blackrock Spire" } }
    end
    return { { "Keep", "for the quest Egg Collection" .. (C_QuestLog.IsOnQuest(EGG_COLLECTION) and ", in your log" or ", not done yet"), "keep" },
        { "How", "freeze a Rookery Egg, then use the Collectronic Module on it" }, { "Where", "the Rookery, Upper Blackrock Spire" },
        { "Get it from", "Tinkee Steamboil, Burning Steppes" } }
end

-- Everything above in one place: rows for the tooltip, or nil.
local ALWAYS = { [281234] = shroud }
for id in pairs(WAKER) do ALWAYS[id] = waker end
for id in pairs(SEALED) do ALWAYS[id] = sealedWrit end
for id in pairs(USES) do ALWAYS[id] = uses end
ALWAYS[EGGS] = eggTool
for id in pairs(CRATES) do ALWAYS[id] = Quests.Crate end
for _, one in ipairs(RODS) do ALWAYS[one[1]] = rod end
-- Never to be sold or tossed without a thought.
function Quests.Guarded(itemID) return (WAKER[itemID] or USES[itemID] or itemID == EGGS and not done(EGG_COLLECTION) or itemID == 281234 or Quests.ToyState(itemID) == "new") and not ns.db.hiddenItems[itemID] or false end
function Quests.Purpose(itemID)
    if not itemID or ns.db.hiddenItems[itemID] then return nil end
    if ALWAYS[itemID] then return ALWAYS[itemID](itemID) end
    if Quests.IsFull(itemID) then
        local who, where = camp()
        local rows = { { "Hand it in", "this crate is full", "keep" }, { "To", who }, { "Where", where } }
        firstBonus(rows)
        return rows
    end
    if itemID >= WRIT_FIRST and itemID <= WRIT_LAST and Quests.ready then return openWrit(itemID) end
    if KEYS[itemID] and not ns.Items.IsKey(itemID) then return Quests.Key(itemID) end
    local state = Quests.ToyState(itemID)
    if state then return toy(itemID, state) end
end

-- Consumables that only quests of other classes ask for (Cresting Charm): which class, which quest.
function Quests.OtherClass(itemID)
    local item = ns.Items.Info(itemID)
    if not Quests.ready or item.class ~= 0 or item.subclass ~= 8 or ns.db.hiddenItems[itemID] then return nil end
    local name, mask
    local _, _, me = UnitClass("player")
    for _, entry in ipairs(index[itemID] or {}) do
        local classes = get(entry.quest, "requiredClasses") or 0
        if classes == 0 or not me or hasBit(classes, 2 ^ (me - 1)) then return nil end
        if not name or entry.use == "objective" then name, mask = get(entry.quest, "name"), classes end
    end
    if not name then return nil end
    for i = 1, 11 do
        if hasBit(mask, 2 ^ (i - 1)) then
            local class = GetClassInfo and GetClassInfo(i)
            return class and class .. "s" or "another class", name
        end
    end
    return "another class", name
end

-- Who drops it, when it is only a few; else nil.
local function droppedBy(itemID)
    if not Quests.talking then return nil end -- slow to look up: only for a tooltip, not for the marks
    local ok, list = pcall(function() return db.Item.Get(itemID, "npcDrops") end)
    if not ok or type(list) ~= "table" or #list == 0 or #list > 6 then return nil end
    local names = {}
    for i, who in ipairs(list) do names[i] = db.Npc.Get(who, "name") end
    if #names > 2 then return names[1] .. " and a few others" end
    return names[1] and table.concat(names, " or ") or nil
end
Quests.DroppedBy = function(itemID) return db and droppedBy(itemID) end

-- What else the quest wants, and where to go with it: rows to put under "Keep".
local WHY = { [4742] = { { "What for", "the ring that opens Upper Blackrock Spire" }, { "After this", "forge it with Emberstrife, Dustwallow Marsh" } },
    [4743] = { { "What for", "the ring that opens Upper Blackrock Spire" } } }
local MAX_PARTS = 6
function Quests.Parts(itemID, rows)
    if not (Quests.ready and db) or not Quests.talking then return rows end
    local best
    for _, entry in ipairs(index[itemID] or {}) do
        local id = entry.quest
        if C_QuestLog.IsOnQuest(id) then best = id break end
        if not best and not strangeOrder(id) and not clutter(id) and not ns.db.hiddenQuests[id] and not repeatable(id) and entry.use ~= "given" and not done(id) and eligible(id) then best = id end
    end
    if not best then return rows end
    for _, row in ipairs(WHY[best] or {}) do rows[#rows + 1] = row end
    if not C_QuestLog.IsOnQuest(best) then
        local who, where = whereTo(best, "startedBy")
        if who then rows[#rows + 1] = { "Get the quest from", who } end
        if where then rows[#rows + 1] = { "Where", where } end
    else
        local who, where = whereTo(best)
        if who then rows[#rows + 1] = { "Hand in to", who } end
        if where then rows[#rows + 1] = { "Where", where } end
    end
    local shown = 0
    for _, part in ipairs((get(best, "objectives") or {})[3] or {}) do
        local id = part[1]
        if id ~= itemID and shown < MAX_PARTS then
            shown = shown + 1
            local have, want = mine(id), needed(best, id)
            local enough = have >= (want or 1)
            rows[#rows + 1] = { (shown == 1 and "Also needed: " or "   and: ") .. itemName(id),
                (want and want > 1 or have > 0) and ("you have %d%s"):format(have, want and " of " .. want or "")
                or droppedBy(id) and "from " .. droppedBy(id) or "you have none", enough and "keep" or "hint" }
        end
    end
    return rows
end

-- An item that only repeatable quests take (Black Diamond): what it is good for.
function Quests.Again(itemID)
    if not Quests.ready then return nil end
    local list, librams = {}, {}
    for _, entry in ipairs(index[itemID] or {}) do
        local id = entry.quest
        if entry.use ~= "starts" and not clutter(id) and not ns.db.hiddenQuests[id] and eligible(id) then
            if not repeatable(id) then return nil end
            list[#list + 1] = id
            for _, part in ipairs((get(id, "objectives") or {})[3] or {}) do
                if LIBRAMS[part[1]] then librams.any = true if mine(part[1]) > 0 then librams[#librams + 1] = itemName(part[1]) end end
            end
        end
    end
    if #list == 0 then return nil end
    local rows = {}
    if librams.any then
        rows[1] = librams[1] and { "Keep one", "to trade in your " .. librams[1], "keep" } or { "Not needed now", "it's for trading in librams, you have none", "hint" }
        rows[2] = { "What for", "a libram and this give an enchant" }
        local who, where = whereTo(list[1])
        if who then rows[#rows + 1] = { "Hand in to", who } end
        if where then rows[#rows + 1] = { "Where", where } end
    else
        rows[1] = { "Good for", "a repeatable quest, " .. (get(list[1], "name") or "?") .. (#list > 1 and (" and %d more"):format(#list - 1) or ""), "hint" }
    end
    local each, count = ns.Prices.AuctionID(itemID), mine(itemID)
    if each and count > (librams[1] and 1 or 0) then
        rows[#rows + 1] = { librams[1] and "The rest" or "Need the space?", ("auctions pay about %s each"):format(ns.Items.ShortMoney(each)) }
    end
    return rows
end

---------------------------------------------------------------- commands
local function toggle(list, id, what)
    list[id] = not list[id] or nil
    ns.Print(what .. (list[id] and " is hidden from tooltips." or " is shown again."))
end

ns.Command("hidequest", "hide or show a quest in tooltips: /packrat hidequest [quest ID]", function(text)
    local id = tonumber(text)
    if not id then ns.Print("type the quest ID. Hold Shift over an item to see quest IDs.") return end
    toggle(ns.db.hiddenQuests, id, get(id, "name") or titles[id] or ("quest " .. id))
end)
ns.Command("hideitem", "hide or show quest lines on an item: /packrat hideitem [link or ID]", function(text)
    local id = ns.Items.IDFromLink(text) or tonumber(text)
    if not id then ns.Print("link an item or type its ID.") return end
    toggle(ns.db.hiddenItems, id, ns.Items.Info(id).name or ("item " .. id))
end)
ns.Command("hidden", "list the quests and items you have hidden", function()
    local any = false
    for id in pairs(ns.db.hiddenQuests) do any = true ns.Print("quest " .. id .. ": " .. (get(id, "name") or titles[id] or "?")) end
    for id in pairs(ns.db.hiddenItems) do any = true ns.Print("item " .. id .. ": " .. (ns.Items.Info(id).name or "?")) end
    if not any then ns.Print("nothing is hidden.") end
end)
ns.Command("quests", "list every quest that uses an item: /packrat quests [link or ID]", function(text)
    local id = ns.Items.IDFromLink(text) or tonumber(text)
    if not id then ns.Print("link an item or type its ID.") return end
    readLog()
    local list = index[id] or {}
    ns.Print((ns.Items.Info(id).name or ("item " .. id)) .. ": " .. #list .. " known quests")
    for _, entry in ipairs(list) do
        local quest, why = entry.quest, "shown"
        if ns.db.hiddenItems[id] or ns.db.hiddenQuests[quest] then why = "hidden by you"
        elseif not eligible(quest) then why = "not for your race or class"
        elseif clutter(quest) and not ns.Get("tipClutter") then why = "endless hand-in"
        elseif C_QuestLog.IsQuestFlaggedCompleted(quest) then why = "completed" end
        print(("  %d %s (%s) - %s"):format(quest, sided(quest, get(quest, "name") or titles[quest] or "?"), place(quest) or "zone unknown", why))
    end
end)

---------------------------------------------------------------- what to buy
-- QuestieDB files profession quests under these sorts; the numbers are skill lines.
local SORTS = { [-24] = 182, [-101] = 356, [-121] = 164, [-181] = 171, [-182] = 165, [-201] = 202, [-264] = 197, [-304] = 185, [-324] = 129 }
local craft = {} -- quest -> { line, skill needed }, or false
local function profession(id)
    if craft[id] == nil then
        local need = get(id, "requiredSkill")
        local line = need and need[1] or SORTS[get(id, "zoneOrSort") or 0]
        craft[id] = line and line > 0 and { line, need and need[2] or 0 } or false
    end
    return craft[id]
end

-- Items you can buy that a quest still wants: for the quests in your log, and for quests of
-- your professions that you have not picked up. { mine, later }, each a list of
-- { id, need, quests = { names }, trade, skill }, or nil while quests are still being read.
function Quests.Shopping()
    if not Quests.ready then return nil end
    local out, rows = { mine = {}, later = {} }, {}
    local function add(list, itemID, quest, amount, trade, skill)
        local key = (list == out.mine and "m" or "l") .. itemID
        local row = rows[key]
        if not row then
            row = { id = itemID, need = 0, quests = {}, trade = trade, skill = skill }
            rows[key] = row
            list[#list + 1] = row
        end
        local name = get(quest, "name") or "?"
        -- The same quest can be listed twice, once per branch or side.
        for _, have in ipairs(row.quests) do if have == name then return end end
        row.need = row.need + (amount or 1)
        row.unsure = row.unsure or not amount or nil
        row.quests[#row.quests + 1] = name
    end
    local level = UnitLevel("player") or 1
    for itemID, entries in pairs(index) do
        ns.Breathe()
        for _, entry in ipairs(entries) do
            local id = entry.quest
            if entry.use == "objective" and not ns.db.hiddenItems[itemID] and not ns.db.hiddenQuests[id] then
                local amount = needed(id, itemID)
                if C_QuestLog.IsOnQuest(id) then
                    if not C_QuestLog.IsComplete(id) then add(out.mine, itemID, id, amount) end
                else
                    local job = profession(id)
                    local have, trade = nil, nil
                    if job then have, trade = ns.Recipes.Skill(job[1]) end
                    if have and not C_QuestLog.IsQuestFlaggedCompleted(id) and eligible(id) and not clutter(id) and not repeatable(id)
                        and not strangeOrder(id) and (get(id, "requiredLevel") or 0) <= level + 5 then
                        add(out.later, itemID, id, amount, trade, job[2])
                    end
                end
            end
        end
    end
    return out
end
