-- What Pack Rat learns about new items: gear and items its databases have no place for,
-- noted as you loot, shop and take quests, and passed round between Pack Rats. Only
-- creatures, chests, sellers and quest givers are named, never players.
local _, ns = ...
local Learned = {}
ns.Learned = Learned

ns.defaults.itemLearn = true
ns.defaults.itemShare = true
ns.defaults.itemTell = true

local PREFIX = "PackRatItem"
local MOST, WAIT = 3000, 120 -- items kept; seconds before your own finds are passed on
local KINDS = { d = "Seen to drop from", s = "Seen sold by", q = "Seen as a reward from", r = "Seen rolled for in" }
local fresh, round, turn = {}, {}, 0

local function store()
    if not ns.db then return nil end
    if type(ns.db.finds) ~= "table" then
        ns.db.finds = {}
        -- A test build kept finds among the quest names you taught ("learned"): move them.
        for id, e in pairs(ns.db.learned or {}) do
            if type(id) == "number" and type(e) == "table" and e.kind and e.map then
                ns.db.finds[id], ns.db.learned[id] = e, nil
            end
        end
    end
    return ns.db.finds
end

local function database() return ns.Quests.Database and ns.Quests.Database() end

local function count()
    local n = 0
    for _ in pairs(store() or {}) do n = n + 1 end
    return n
end
Learned.Count = count

-- A name from the game or from another player: nothing that could colour or link.
local function clean(name)
    name = tostring(name or ""):gsub("[|;,%c]", "")
    return name:sub(1, 40)
end

-- New to Pack Rat: not in the database at all, or gear it knows no place for.
function Learned.IsNew(id)
    local db = database()
    if not db then return false end
    local _, _, _, _, _, class = C_Item.GetItemInfoInstant(id)
    if not class then return false end
    local quality = select(3, C_Item.GetItemInfo(id))
    if quality and quality < 2 then return false end
    if (" " .. (ns.RandomGear or "") .. " "):find("%f[%d]" .. id .. "%f[%D]") then return false end
    if not db.Item.class(id) then return true end
    if class ~= 2 and class ~= 4 then return false end
    return not ns.BestGear.Known(db, id)
end

-- Keeps one find. Your own word is taken over another player's.
function Learned.Note(id, kind, name, map, x, y, mine)
    local list = store()
    if not list or not KINDS[kind] or not map then return false end
    local had = list[id]
    if had and had.mine and not mine then return false end
    if not had and count() >= MOST then return false end
    name = clean(name)
    if had and had.kind == kind and had.name == name and had.map == map then
        had.mine = had.mine or mine
        return false
    end
    -- A roll says only the place: keep what is known to drop it.
    if had and kind == "r" and had.kind ~= "r" then return false end
    list[id] = { kind = kind, name = name, map = map, x = x, y = y, mine = mine or nil }
    if mine then fresh[#fresh + 1] = { id = id, at = GetTime() } end
    ns.Fire("PACKRAT_LEARNED", id)
    return true
end

---------------------------------------------------------------- what is known
local function mapName(map)
    local info = map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    return info and info.name
end

-- Label, "who, where", and the kind; nil when nothing was learned.
function Learned.From(id)
    local e = store() and store()[id]
    if not e then return nil end
    local zone = mapName(e.map)
    local text = e.name ~= "" and (zone and e.name .. ", " .. zone or e.name) or zone
    if not text then return nil end
    return KINDS[e.kind], text, e.kind
end

-- A place for the map.
function Learned.Where(id)
    local e = store() and store()[id]
    if not e then return nil end
    local name = e.name ~= "" and e.name or mapName(e.map)
    return name and { name = name, map = e.map, x = e.x, y = e.y } or nil
end

function Learned.Ids()
    local ids = {}
    for id in pairs(store() or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    return ids
end

---------------------------------------------------------------- noticing
local function idOf(link)
    if not link or ns.Hidden(link) then return nil end
    return tonumber(tostring(link):match("item:(%d+)"))
end

local function here()
    local map = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if not map then return nil end
    local at = C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
    if not at then return map end
    local x, y = at:GetXY()
    return map, math.floor(x * 1000 + 0.5) / 10, math.floor(y * 1000 + 0.5) / 10
end

local function note(link, kind, name)
    local id = idOf(link)
    if not id or not ns.Get("itemLearn") or not Learned.IsNew(id) then return end
    local map, x, y = here()
    Learned.Note(id, kind, name, map, x, y, true)
end

-- The name of a creature or chest from its GUID; a player's is never taken.
local function creature(guid, unit)
    if ns.Hidden(guid) or not guid then return "" end
    local what = guid:match("^(%a+)%-")
    if what == "GameObject" then return "Chest" end
    if what ~= "Creature" and what ~= "Vehicle" then return nil end
    local name
    local tguid = UnitGUID and UnitGUID(unit)
    if not ns.Hidden(tguid) and tguid == guid then
        local n = UnitName(unit)
        if not ns.Hidden(n) then name = n end
    end
    if not name then
        local db, id = database(), tonumber((select(6, strsplit("-", guid))))
        name = db and id and db.Npc.name(id) or nil
    end
    if ns.Hidden(name) or not name then return "" end
    return name
end

-- The seller or quest giver; nil for a player (a shared quest), who is never named.
local function speaker()
    local guid = UnitGUID and UnitGUID("npc")
    if ns.Hidden(guid) or not guid then return nil end
    local what = guid:match("^(%a+)%-")
    if what ~= "Creature" and what ~= "Vehicle" and what ~= "GameObject" then return nil end
    local name = UnitName("npc")
    if ns.Hidden(name) or not name then return nil end
    return name
end

ns.On("LOOT_OPENED", function()
    if not GetNumLootItems then return end
    for slot = 1, GetNumLootItems() do
        local guid = GetLootSourceInfo and GetLootSourceInfo(slot)
        local name = creature(guid, "target")
        if guid and name then note(GetLootSlotLink(slot), "d", name) end
    end
end)

ns.On("MERCHANT_SHOW", function()
    if not GetMerchantNumItems then return end
    local who = speaker()
    if not who then return end
    for i = 1, GetMerchantNumItems() do note(GetMerchantItemLink(i), "s", who) end
end)

local function rewards()
    if not GetQuestItemLink then return end
    local who = speaker()
    if not who then return end
    for _, kind in ipairs({ "choice", "reward" }) do
        local many = kind == "choice" and GetNumQuestChoices or GetNumQuestRewards
        for i = 1, many and many() or 0 do note(GetQuestItemLink(kind, i), "q", who) end
    end
end
ns.On("QUEST_DETAIL", rewards)
ns.On("QUEST_COMPLETE", rewards)

ns.On("START_LOOT_ROLL", function(roll)
    if GetLootRollItemLink then note(GetLootRollItemLink(roll), "r", "") end
end)

---------------------------------------------------------------- passing it on
local function words(id, e)
    return ("%d,%s,%d,%s,%s,%s"):format(id, e.kind, e.map, e.x or "", e.y or "", e.name)
end

-- The next few finds: your new ones first (after two minutes), then everything known in turn.
function Learned.Message()
    local list = store()
    if not list then return nil end
    local parts, size, now = {}, 2, GetTime()
    local function add(id)
        local e = list[id]
        if not e then return true end
        local one = words(id, e)
        if size + #one + 1 > 250 then return false end
        parts[#parts + 1], size = one, size + #one + 1
        return true
    end
    while fresh[1] and now - fresh[1].at > WAIT and add(fresh[1].id) do table.remove(fresh, 1) end
    -- What was known before is only passed on when another Pack Rat asks for it.
    if #parts == 0 and Learned.owed > 0 then
        Learned.owed = Learned.owed - 1
        local recent = {}
        for _, f in ipairs(fresh) do recent[f.id] = true end
        if #round == 0 then round = Learned.Ids() end
        while #round > 0 and #parts < 6 do
            local id = round[#round]
            if not recent[id] and not add(id) then break end
            round[#round] = nil
        end
    end
    return #parts > 0 and "1;" .. table.concat(parts, ";") or nil
end

---------------------------------------------------------------- saying so
local SOON, APART = 60, 600 -- seconds to gather a few together, and between two messages
local heardNew, waiting, said = {}, false, nil

local function say()
    waiting = false
    local n = 0
    for _ in pairs(heardNew) do n = n + 1 end
    heardNew = {}
    if n == 0 or not ns.Get("itemTell") then return end
    said = GetTime()
    ns.Print(("new data on %d item%s from another player. Tooltips show it now; gear moves to its category in Best gear within a few minutes. |cff999999(Options, Routes turns this message off)|r")
        :format(n, n == 1 and "" or "s"))
end

local function tell(id)
    heardNew[id] = true
    if waiting then return end
    waiting = true
    C_Timer.After(math.max(SOON, said and said + APART - GetTime() or 0), function() ns.Safe(say) end)
end

local heardAt = {}
function Learned.Heard(text, sender)
    if #tostring(text) > 255 or text:sub(1, 2) ~= "1;" then return 0 end
    local now = GetTime()
    if heardAt[sender or "?"] and now - heardAt[sender or "?"] < 10 then return 0 end
    heardAt[sender or "?"] = now
    local learned = 0
    for one in text:sub(3):gmatch("[^;]+") do
        local id, kind, map, x, y, name = one:match("^(%d+),([dsqr]),(%d+),([%d%.]*),([%d%.]*),([^,]*)$")
        id, map, x, y = tonumber(id), tonumber(map), tonumber(x), tonumber(y)
        if x and (x > 100 or not y) or y and y > 100 then x, y = nil, nil end
        -- Only real items on real maps.
        if id and id < 10000000 and C_Item.GetItemInfoInstant(id) and mapName(map) then
            if Learned.Note(id, kind, name, map, x, y, false) then
                learned = learned + 1
                tell(id)
            end
        end
    end
    return learned
end

function Learned.Send()
    if not ns.Get("itemShare") or not ns.Get("itemLearn") or InCombatLockdown() or (IsInInstance and IsInInstance())
        or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    local channels = {}
    if IsInGuild and IsInGuild() then channels[#channels + 1] = "GUILD" end
    if IsInGroup and IsInGroup() then channels[#channels + 1] = IsInRaid and IsInRaid() and "RAID" or "PARTY" end
    channels[#channels + 1] = "YELL"
    local text = Learned.Message()
    if not text then return end
    turn = turn % #channels + 1
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, text, channels[turn])
end

ns.Every(23, function() if ns.db then Learned.Send() end end)

---------------------------------------------------------------- asking
-- A Pack Rat that has just logged in asks once what the others know. Each answers with a
-- few messages, and only once in ten minutes, however many ask.
local ASK, ANSWERS, QUIET = "?", 6, 600
Learned.owed, Learned.rateOwed, Learned.groundOwed = 0, 0, 0
local answeredAt
function Learned.Asked()
    if answeredAt and GetTime() - answeredAt < QUIET then return false end
    answeredAt = GetTime()
    Learned.owed, Learned.rateOwed, Learned.groundOwed = ANSWERS, 1, 1
    if ns.Trails and ns.Trails.Asked then ns.Trails.Asked() end
    return true
end
function Learned.Ask()
    if not ns.Get("itemShare") or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) or InCombatLockdown() then return end
    if IsInGuild and IsInGuild() then pcall(C_ChatInfo.SendAddonMessage, PREFIX, ASK, "GUILD") end
    if IsInGroup and IsInGroup() then pcall(C_ChatInfo.SendAddonMessage, PREFIX, ASK, IsInRaid and IsInRaid() and "RAID" or "PARTY") end
end
ns.On("PLAYER_LOGIN", function() C_Timer.After(60, function() ns.Safe(Learned.Ask) end) end)

ns.On("PLAYER_LOGIN", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
end)

ns.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
    if ns.Hidden(prefix) or ns.Hidden(text) or prefix ~= PREFIX then return end
    if not (ns.Get("itemShare") and ns.Get("itemLearn")) then return end
    if channel ~= "GUILD" and channel ~= "PARTY" and channel ~= "RAID" and channel ~= "YELL" then return end
    sender = not ns.Hidden(sender) and sender or nil
    if sender and sender:match("^[^%-]+") == (UnitName and UnitName("player")) then return end
    if text == ASK then Learned.Asked() return end
    Learned.Heard(text, sender)
end)

function Learned.Forget()
    if ns.db then ns.db.finds, ns.db.tries, ns.db.theirTries = {}, nil, nil end
    fresh, round, heardAt, heardNew = {}, {}, {}, {}
    Learned.sent = {}
    if ns.db then ns.db.grounds, ns.db.theirGrounds = nil, nil end
    Learned.groundSent = {}
    ns.Fire("PACKRAT_LEARNED")
end

---------------------------------------------------------------- a newer Pack Rat
-- An add-on can't ask CurseForge, so Pack Rats tell each other their version.
local VERSION = "PackRatVer"
local told, round = false, 0

local function number(text)
    local a, b, c = tostring(text):match("^(%d%d?)%.(%d%d?)%.(%d%d?)$")
    return a and tonumber(a) * 10000 + tonumber(b) * 100 + tonumber(c) or nil
end

local function own()
    local read = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    return read and read("PackRat", "Version")
end

local function newer(text)
    local theirs, ours = number(text), number(own())
    return theirs and ours and theirs > ours
end

local function sayNewer(text)
    if told or not ns.Get("updateTell") or not newer(text) then return end
    told = true
    ns.Print(("Pack Rat %s is out, you have %s. Update it in the CurseForge app."):format(text, own()))
end

-- One player's word is not enough: anyone could send any number. Two different ones are.
local claims, WEEK = {}, 7 * 86400
function Learned.HeardVersion(text, sender)
    if not newer(text) then return false end
    local who = claims[text]
    if not who then
        local n = 0
        for _ in pairs(claims) do n = n + 1 end
        if n >= 20 then claims = {} end
        who = {}
        claims[text] = who
    end
    who[sender or "?"] = true
    local n = 0
    for _ in pairs(who) do n = n + 1 end
    if n < 2 then return false end
    if ns.db and (number(ns.db.newest) or 0) < number(text) then ns.db.newest, ns.db.newestAt = text, time() end
    sayNewer(text)
    return true
end

-- What was heard before: only while it is newer than this copy and less than a week old.
function Learned.Remembered()
    if not ns.db or not ns.db.newest then return nil end
    if not newer(ns.db.newest) or not ns.db.newestAt or time() - ns.db.newestAt > WEEK then
        ns.db.newest, ns.db.newestAt = nil, nil
        return nil
    end
    return ns.db.newest
end

function Learned.SendVersion()
    local mine = own()
    if not mine or InCombatLockdown() or (IsInInstance and IsInInstance())
        or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    local channels = {}
    if IsInGuild and IsInGuild() then channels[#channels + 1] = "GUILD" end
    if IsInGroup and IsInGroup() then channels[#channels + 1] = IsInRaid and IsInRaid() and "RAID" or "PARTY" end
    channels[#channels + 1] = "YELL"
    round = round % #channels + 1
    pcall(C_ChatInfo.SendAddonMessage, VERSION, mine, channels[round])
end

ns.Every(1800, function() if ns.db then Learned.SendVersion() end end, 60) -- after a minute, then each half hour

ns.On("PLAYER_LOGIN", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(VERSION) end
    C_Timer.After(12, function() local known = Learned.Remembered() if known then sayNewer(known) end end)
end)

ns.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
    if ns.Hidden(prefix) or ns.Hidden(text) or prefix ~= VERSION then return end
    sender = not ns.Hidden(sender) and sender or nil
    if not sender or sender:match("^[^%-]+") == (UnitName and UnitName("player")) then return end
    Learned.HeardVersion(text, sender)
end)

---------------------------------------------------------------- how often things drop
-- Counted from your own looting, for what your quests ask for, and added to what other Pack
-- Rats have counted. Each install has a number of its own for this, never a name.
local RATE, ENOUGH, SENDERS, ITEMS = "PackRatDrop", 20, 100, 500
local looked, wanted, wantedAt = {}, nil, nil

local function wants()
    if wanted and GetTime() - wantedAt < 30 then return wanted end
    local found, db = ns.Quests.Shopping and ns.Quests.Shopping(), database()
    if not found or not db then return {} end
    wanted, wantedAt = {}, GetTime()
    for key, rows in pairs(found) do
        for _, row in ipairs(rows) do
            local quest = select(6, C_Item.GetItemInfoInstant(row.id)) == 12
            local bags, bank = ns.Storage.Mine(row.id)
            -- A quest item only drops while you are on the quest and still short of it.
            if not quest or key == "mine" and (row.unsure or bags + bank < row.need) then
                local from = {}
                for _, npc in ipairs(db.Item.npcDrops(row.id) or {}) do from[npc] = true end
                wanted[row.id] = from
            end
        end
    end
    return wanted
end

-- One look into the loot window: every creature in it is counted once.
function Learned.Counted()
    if not ns.db or not ns.Get("itemLearn") or not GetNumLootItems or not GetLootSourceInfo then return end
    local inside = {} -- corpse -> { item = true }
    for slot = 1, GetNumLootItems() do
        local item = idOf(GetLootSlotLink(slot))
        local sources = { GetLootSourceInfo(slot) }
        for i = 1, #sources, 2 do
            local guid = sources[i]
            if not ns.Hidden(guid) and type(guid) == "string" and guid:match("^Creature%-") and not looked[guid] then
                inside[guid] = inside[guid] or {}
                if item then inside[guid][item] = true end
            end
        end
    end
    if not next(inside) then return end
    local list = wants()
    local changed = false
    for guid, items in pairs(inside) do
        looked[guid] = true
        local npc = tonumber((select(6, strsplit("-", guid))))
        for item, from in pairs(list) do
            if npc and from[npc] then
                ns.db.tries = ns.db.tries or {}
                local t = ns.db.tries[item] or { 0, 0 }
                t[1], t[2] = t[1] + 1, t[2] + (items[item] and 1 or 0)
                ns.db.tries[item], changed = t, true
            end
        end
    end
    if changed then ns.Fire("PACKRAT_LEARNED") end
end
ns.On("LOOT_OPENED", function() Learned.Counted() end)

-- Percent, the number of loots behind it and how many Pack Rats counted them (you
-- included); percent is nil until there are enough. Nobody's count weighs more than CAP
-- loots, and with three or more who counted, one far from the others is left out.
local CAP, ODD = 200, 25
function Learned.Rate(id)
    if not ns.db then return nil, 0, 0 end
    local counts = {}
    local own = ns.db.tries and ns.db.tries[id]
    if own and own[1] > 0 then counts[#counts + 1] = { own[1], own[2], mine = true } end
    for _, t in pairs(ns.db.theirTries and ns.db.theirTries[id] or {}) do
        if t[1] > 0 then counts[#counts + 1] = { t[1], t[2] } end
    end
    for _, c in ipairs(counts) do
        if c[1] > CAP then c[1], c[2] = CAP, c[2] * CAP / c[1] end
        c.rate = c[2] * 100 / c[1]
    end
    -- What to hold the others against: your own count when it is big enough, else the middle one.
    local middle
    if own and own[1] >= ENOUGH then middle = counts[1].rate
    elseif #counts >= 3 then
        local rates = {}
        for i, c in ipairs(counts) do rates[i] = c.rate end
        table.sort(rates)
        middle = #rates % 2 == 1 and rates[(#rates + 1) / 2] or (rates[#rates / 2] + rates[#rates / 2 + 1]) / 2
    end
    if middle then
        for i = #counts, 1, -1 do
            if not counts[i].mine and math.abs(counts[i].rate - middle) > ODD then table.remove(counts, i) end
        end
    end
    local tries, hits = 0, 0
    for _, c in ipairs(counts) do tries, hits = tries + c[1], hits + c[2] end
    tries = math.floor(tries + 0.5)
    if tries < ENOUGH then return nil, tries, #counts end
    return math.floor(hits * 100 / tries + 0.5), tries, #counts
end

local turns, going = 0, {}
local function me()
    ns.db.rateId = ns.db.rateId or math.random(100000, 999999999)
    return ns.db.rateId
end
-- Counts that changed since they were last sent; all of them only when someone asked.
Learned.sent = {}
function Learned.RateMessage()
    if not ns.db or not ns.db.tries then return nil end
    if #going == 0 then
        local all = Learned.rateOwed > 0
        if all then Learned.rateOwed = Learned.rateOwed - 1 end
        for id, t in pairs(ns.db.tries) do
            if all or Learned.sent[id] ~= t[1] then going[#going + 1] = id end
        end
        table.sort(going)
    end
    local parts, size = {}, 14
    while #going > 0 do
        local id = going[#going]
        local t = ns.db.tries[id]
        local one = t and ("%d,%d,%d"):format(id, t[1], t[2])
        if one and size + #one + 1 > 250 then break end
        if one then parts[#parts + 1], size, Learned.sent[id] = one, size + #one + 1, t[1] end
        going[#going] = nil
    end
    return #parts > 0 and ("1;%d;"):format(me()) .. table.concat(parts, ";") or nil
end

-- Everyone picks a number of their own, so one player could pose as many. Each sender is
-- held to the first number heard from them, and to one message of a kind in ten seconds.
local numberOf, lastFrom = {}, {}
local function honest(sender, who, kind)
    if not sender then return true end
    numberOf[sender] = numberOf[sender] or who
    if numberOf[sender] ~= who then return false end
    local key, now = kind .. sender, GetTime()
    if lastFrom[key] and now - lastFrom[key] < 10 then return false end
    lastFrom[key] = now
    return true
end

-- Their totals replace what they said before, so nothing is counted twice.
function Learned.HeardRate(text, sender)
    if not ns.db or #tostring(text) > 255 then return 0 end
    local who, rest = tostring(text):match("^1;(%d+);(.+)$")
    who = tonumber(who)
    if not who or who == me() or not honest(sender, who, "r") then return 0 end
    local all, taken = ns.db.theirTries or {}, 0
    ns.db.theirTries = all
    for one in rest:gmatch("[^;]+") do
        local id, tries, hits = one:match("^(%d+),(%d+),(%d+)$")
        id, tries, hits = tonumber(id), tonumber(tries), tonumber(hits)
        if id and id < 10000000 and tries <= 100000 and hits <= tries and C_Item.GetItemInfoInstant(id) then
            local known = all[id]
            if not known then
                local n = 0
                for _ in pairs(all) do n = n + 1 end
                if n < ITEMS then known = {} all[id] = known end
            end
            if known then
                local n = 0
                for _ in pairs(known) do n = n + 1 end
                if known[who] or n < SENDERS then known[who], taken = { tries, hits }, taken + 1 end
            end
        end
    end
    if taken > 0 then ns.Fire("PACKRAT_LEARNED") end
    return taken
end

ns.Every(47, function()
    if not ns.db or not ns.Get("itemShare") or not ns.Get("itemLearn") or InCombatLockdown() or (IsInInstance and IsInInstance())
        or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    ns.Safe(function()
        local channels = {}
        if IsInGuild and IsInGuild() then channels[#channels + 1] = "GUILD" end
        if IsInGroup and IsInGroup() then channels[#channels + 1] = IsInRaid and IsInRaid() and "RAID" or "PARTY" end
        channels[#channels + 1] = "YELL"
        local text = Learned.RateMessage()
        if not text then return end
        turns = turns % #channels + 1
        pcall(C_ChatInfo.SendAddonMessage, RATE, text, channels[turns])
    end)
end)

ns.On("PLAYER_LOGIN", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(RATE) end
end)

ns.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
    if ns.Hidden(prefix) or ns.Hidden(text) or prefix ~= RATE or ns.Hidden(sender) or not sender then return end
    if not (ns.Get("itemShare") and ns.Get("itemLearn")) then return end
    if channel == "GUILD" or channel == "PARTY" or channel == "RAID" or channel == "YELL" then Learned.HeardRate(text, sender) end
end)

---------------------------------------------------------------- where leather, cloth and fish come from
-- QuestieDB has no places for these, so they are counted: the zone, each time a creature
-- or a cast gives one. Only zones, never a spot, and passed on like the drop rates.
local GROUND, FINDS, HEAVIEST, ZONES = "PackRatGround", 10, 50, 8
local counted = {} -- corpse and item -> true

-- The zone or dungeon you are in, not the cave or floor.
local function zoneMap()
    local map = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    for _ = 1, 4 do
        local info = map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
        if not info then return nil end
        if info.mapType == 3 or info.mapType == 4 then return map end
        if (info.mapType or 0) < 3 then return nil end
        map = info.parentMapID
    end
end

function Learned.Ground()
    if not ns.db or not ns.Get("itemLearn") or not GetNumLootItems then return end
    local map, changed
    local fishing = IsFishingLoot and IsFishingLoot() or false
    for slot = 1, GetNumLootItems() do
        local item = idOf(GetLootSlotLink(slot))
        local kind = item and ns.BuyList.Learns(item)
        local guid = kind and GetLootSourceInfo and GetLootSourceInfo(slot)
        if kind and not ns.Hidden(guid) and type(guid) == "string" and not counted[guid .. item]
            and (kind == "fish" and fishing or kind ~= "fish" and not fishing and guid:match("^Creature%-")) then
            map = map or zoneMap()
            if not map then return end
            counted[guid .. item] = true
            ns.db.grounds = ns.db.grounds or {}
            local at = ns.db.grounds[item] or {}
            ns.db.grounds[item] = at
            at[map], changed = (at[map] or 0) + 1, true
        end
    end
    if changed then ns.Fire("PACKRAT_LEARNED") end
end
ns.On("LOOT_OPENED", function() Learned.Ground() end)

-- "Best zone, next, third" and the number of finds behind it; nil until there are enough.
-- Yours count in full; another player's no more than HEAVIEST, spread as they found them.
function Learned.Grounds(id)
    if not ns.db then return nil, 0 end
    local names, order, all = {}, {}, 0
    local function add(map, n)
        local name = mapName(map)
        if not name then return end
        if not names[name] then names[name] = { name = name, n = 0 } order[#order + 1] = names[name] end
        names[name].n, all = names[name].n + n, all + n
    end
    for map, n in pairs(ns.db.grounds and ns.db.grounds[id] or {}) do add(map, n) end
    for _, at in pairs(ns.db.theirGrounds and ns.db.theirGrounds[id] or {}) do
        local sum = 0
        for _, n in pairs(at) do sum = sum + n end
        for map, n in pairs(at) do add(map, sum > HEAVIEST and n * HEAVIEST / sum or n) end
    end
    all = math.floor(all + 0.5)
    if all < FINDS then return nil, all end
    table.sort(order, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.name < b.name end)
    local out = {}
    for i = 1, math.min(3, #order) do out[i] = order[i].name end
    return table.concat(out, ", "), all
end

-- "1;number;item,map,count;...": only what changed at least two minutes ago, or everything
-- when someone asked.
Learned.groundSent = {}
local groundQueue, firstSeen = {}, {}
function Learned.GroundMessage()
    if not ns.db or not ns.db.grounds then return nil end
    if #groundQueue == 0 then
        local all, now = Learned.groundOwed > 0, GetTime()
        if all then Learned.groundOwed = Learned.groundOwed - 1 end
        for id, at in pairs(ns.db.grounds) do
            for map, n in pairs(at) do
                local key = id .. "," .. map
                if all then groundQueue[#groundQueue + 1] = key
                elseif Learned.groundSent[key] ~= n then
                    firstSeen[key] = firstSeen[key] or now
                    if now - firstSeen[key] >= WAIT then groundQueue[#groundQueue + 1] = key end
                end
            end
        end
        table.sort(groundQueue)
    end
    local parts, size = {}, 14
    while #groundQueue > 0 do
        local key = groundQueue[#groundQueue]
        local id, map = key:match("^(%d+),(%d+)$")
        local n = (ns.db.grounds[tonumber(id)] or {})[tonumber(map)]
        local one = n and key .. "," .. math.min(n, 99999)
        if one and size + #one + 1 > 250 then break end
        if one then parts[#parts + 1], size, Learned.groundSent[key], firstSeen[key] = one, size + #one + 1, n, nil end
        groundQueue[#groundQueue] = nil
    end
    return #parts > 0 and ("1;%d;"):format(me()) .. table.concat(parts, ";") or nil
end

function Learned.HeardGround(text, sender)
    if not ns.db or #tostring(text) > 255 then return 0 end
    local who, rest = tostring(text):match("^1;(%d+);(.+)$")
    who = tonumber(who)
    if not who or who == me() or not honest(sender, who, "g") then return 0 end
    local all, taken = ns.db.theirGrounds or {}, 0
    for one in rest:gmatch("[^;]+") do
        local id, map, n = one:match("^(%d+),(%d+),(%d+)$")
        id, map, n = tonumber(id), tonumber(map), tonumber(n)
        local info = map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
        -- Only the few items this is for, and only real zones and dungeons.
        if id and n > 0 and n <= 99999 and ns.BuyList.Learns(id) and info and (info.mapType == 3 or info.mapType == 4) then
            local known = all[id] or {}
            local at, people, zones = known[who], 0, 0
            for _ in pairs(known) do people = people + 1 end
            for _ in pairs(at or {}) do zones = zones + 1 end
            if (at or people < SENDERS) and (at and at[map] or zones < ZONES) then
                at = at or {}
                all[id], known[who], at[map], taken = known, at, n, taken + 1
            end
        end
    end
    if taken > 0 then ns.db.theirGrounds = all ns.Fire("PACKRAT_LEARNED") end
    return taken
end

local groundTurn = 0
ns.Every(53, function()
    if not ns.db or not ns.Get("itemShare") or not ns.Get("itemLearn") or InCombatLockdown() or (IsInInstance and IsInInstance())
        or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    local channels = {}
    if IsInGuild and IsInGuild() then channels[#channels + 1] = "GUILD" end
    if IsInGroup and IsInGroup() then channels[#channels + 1] = IsInRaid and IsInRaid() and "RAID" or "PARTY" end
    channels[#channels + 1] = "YELL"
    local text = Learned.GroundMessage()
    if not text then return end
    groundTurn = groundTurn % #channels + 1
    pcall(C_ChatInfo.SendAddonMessage, GROUND, text, channels[groundTurn])
end)
ns.On("PLAYER_LOGIN", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(GROUND) end
end)
ns.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
    if ns.Hidden(prefix) or ns.Hidden(text) or prefix ~= GROUND or ns.Hidden(sender) or not sender then return end
    if not (ns.Get("itemShare") and ns.Get("itemLearn")) then return end
    if channel == "GUILD" or channel == "PARTY" or channel == "RAID" or channel == "YELL" then Learned.HeardGround(text, sender) end
end)
