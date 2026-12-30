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
    if #parts == 0 then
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

local since, ticker = 0, CreateFrame("Frame")
ticker:SetScript("OnUpdate", function(_, elapsed)
    since = since + (elapsed or 0)
    if since < 23 then return end
    since = 0
    if ns.db then ns.Safe(Learned.Send) end
end)

ns.On("PLAYER_LOGIN", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
end)

ns.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
    if ns.Hidden(prefix) or ns.Hidden(text) or prefix ~= PREFIX then return end
    if not (ns.Get("itemShare") and ns.Get("itemLearn")) then return end
    if channel ~= "GUILD" and channel ~= "PARTY" and channel ~= "RAID" and channel ~= "YELL" then return end
    sender = not ns.Hidden(sender) and sender or nil
    if sender and sender:match("^[^%-]+") == (UnitName and UnitName("player")) then return end
    Learned.Heard(text, sender)
end)

function Learned.Forget()
    if ns.db then ns.db.finds, ns.db.tries, ns.db.theirTries = {}, nil, nil end
    fresh, round, heardAt, heardNew = {}, {}, {}, {}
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

function Learned.HeardVersion(text)
    if not newer(text) then return false end
    if ns.db and (number(ns.db.newest) or 0) < number(text) then ns.db.newest = text end
    sayNewer(text)
    return true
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

local waited, clock = 240, CreateFrame("Frame") -- first one after a minute, then every five
clock:SetScript("OnUpdate", function(_, elapsed)
    waited = waited + (elapsed or 0)
    if waited < 300 then return end
    waited = 0
    if ns.db then ns.Safe(Learned.SendVersion) end
end)

ns.On("PLAYER_LOGIN", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(VERSION) end
    C_Timer.After(12, function() if ns.db and ns.db.newest then sayNewer(ns.db.newest) end end)
end)

ns.On("CHAT_MSG_ADDON", function(prefix, text)
    if ns.Hidden(prefix) or ns.Hidden(text) or prefix ~= VERSION then return end
    Learned.HeardVersion(text)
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

-- Percent and the number of loots behind it; percent is nil until there are enough.
function Learned.Rate(id)
    if not ns.db then return nil, 0 end
    local own = ns.db.tries and ns.db.tries[id]
    local tries, hits = own and own[1] or 0, own and own[2] or 0
    for _, t in pairs(ns.db.theirTries and ns.db.theirTries[id] or {}) do tries, hits = tries + t[1], hits + t[2] end
    if tries < ENOUGH then return nil, tries end
    return math.floor(hits * 100 / tries + 0.5), tries
end

local turns, going = 0, {}
local function me()
    ns.db.rateId = ns.db.rateId or math.random(100000, 999999999)
    return ns.db.rateId
end
function Learned.RateMessage()
    if not ns.db or not ns.db.tries then return nil end
    if #going == 0 then for id in pairs(ns.db.tries) do going[#going + 1] = id end end
    local parts, size = {}, 14
    while #going > 0 do
        local id = going[#going]
        local t = ns.db.tries[id]
        local one = t and ("%d,%d,%d"):format(id, t[1], t[2])
        if one and size + #one + 1 > 250 then break end
        if one then parts[#parts + 1], size = one, size + #one + 1 end
        going[#going] = nil
    end
    return #parts > 0 and ("1;%d;"):format(me()) .. table.concat(parts, ";") or nil
end

-- Their totals replace what they said before, so nothing is counted twice.
function Learned.HeardRate(text)
    if not ns.db or #tostring(text) > 255 then return 0 end
    local who, rest = tostring(text):match("^1;(%d+);(.+)$")
    who = tonumber(who)
    if not who or who == me() then return 0 end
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

local passed, timer = 0, CreateFrame("Frame")
timer:SetScript("OnUpdate", function(_, elapsed)
    passed = passed + (elapsed or 0)
    if passed < 47 then return end
    passed = 0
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

ns.On("CHAT_MSG_ADDON", function(prefix, text, channel)
    if ns.Hidden(prefix) or ns.Hidden(text) or prefix ~= RATE then return end
    if not (ns.Get("itemShare") and ns.Get("itemLearn")) then return end
    if channel == "GUILD" or channel == "PARTY" or channel == "RAID" or channel == "YELL" then Learned.HeardRate(text) end
end)
