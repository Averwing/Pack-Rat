-- Group loot rolls: the open ones, who picked what, and how they ended.
local _, ns = ...
local Items = ns.Items
local Rolls = { active = {} }
ns.Rolls = Rolls

local KEEP = 60          -- results remembered
local LINGER = 8         -- seconds a bar stays to show the winner
local NO_WINNER = 10     -- seconds to wait for a result after a roll closes
local TYPE_NAME = { [0] = "Pass", "Need", "Greed", "Disenchant", "Transmog" }
-- Enum.EncounterLootDropRollState; 4 means the player has not picked yet.
local STATE_NAME = { [0] = "Need", "Need", "Transmog", "Greed", nil, "Pass" }
Rolls.TYPE_NAME = TYPE_NAME

Rolls.SOUNDS = {
    { "none", "No sound" },
    { "dice", "Dice", "UI_BONUS_LOOT_ROLL_START", 31579 },
    { "ready", "Ready check", "READY_CHECK", 8960 },
    { "whisper", "Whisper", "TELL_MESSAGE", 3081 },
    { "toast", "Loot toast", "UI_EPICLOOT_TOAST", 31578 },
    { "coins", "Coins", "LOOT_WINDOW_COIN_SOUND", 120 },
    { "ping", "Map ping", "MAP_PING", 3175 },
}

local lastSound = -10
function Rolls.PlaySound(always)
    if not always and GetTime() - lastSound < 1 then return end -- rolls come in groups
    lastSound = GetTime()
    for _, sound in ipairs(Rolls.SOUNDS) do
        if sound[1] == ns.Get("rollSound") and sound[4] then
            PlaySound(SOUNDKIT and SOUNDKIT[sound[3]] or sound[4], "SFX")
        end
    end
end

---------------------------------------------------------------- results
-- One roll can be reported more than once: by our bar (bar), by the group loot
-- history (drop) and by "you won" (won). Reports about the same item within
-- five minutes are joined, but never two of the same kind: those are two rolls.
local function joins(old, new)
    if old.drop and new.drop then return old.drop == new.drop end
    if old.link ~= new.link or time() - old.time > 300 then return false end
    if (old.bar and new.bar) or (old.won and new.won) then return false end
    return not (old.winner and new.winner and old.winner ~= new.winner)
end

local shownAt = setmetatable({}, { __mode = "k" }) -- when a result came in, by ns.Clock

local function addResult(new)
    if not new.link then return end
    local list = ns.db.rolls
    for _, old in ipairs(list) do
        if joins(old, new) then
            local known = old.winner
            for key, value in pairs(new) do old[key] = value end
            if old.winner and not known then ns.Fire("PACKRAT_WON", old) end
            ns.Fire("PACKRAT_RESULTS")
            return
        end
    end
    new.time = time()
    new.icon = new.icon or Items.Info(Items.IDFromLink(new.link)).icon
    shownAt[new] = ns.Clock()
    table.insert(list, 1, new)
    list[KEEP + 1] = nil
    if new.winner then ns.Fire("PACKRAT_WON", new) end
    ns.Fire("PACKRAT_RESULTS")
end

-- Results recent enough for the pocket.
function Rolls.Recent(limit)
    local out = {}
    for _, result in ipairs(ns.db.rolls) do
        local at = shownAt[result]
        if #out >= limit or not at or ns.Clock() - at > ns.Get("lootSeconds") then break end
        out[#out + 1] = result
    end
    return out
end

function Rolls.Name(name, class)
    local color = class and C_ClassColor and C_ClassColor.GetClassColor(class)
    return color and color:WrapTextInColorCode(name) or name
end

function Rolls.Mine(result) return result.own or result.won or result.winner == UnitName("player") end

function Rolls.Describe(result)
    if result.winner then
        local text = Rolls.Name(result.winner, result.class)
        if result.choice then
            text = text .. " (" .. result.choice .. (result.roll and " " .. result.roll or "") .. ")"
        end
        return text
    end
    if result.allPassed then return "everyone passed" end
    return result.mine and "you chose " .. result.mine or "no result seen"
end

---------------------------------------------------------------- open rolls
local claimed = {} -- drop key -> roll

local function find(rollID)
    for i, roll in ipairs(Rolls.active) do
        if roll.id == rollID then return roll, i end
    end
end

local function itemOf(roll) return Items.IDFromLink(roll.link) end

-- The oldest roll of an item that has no result yet.
local function waitingRoll(itemID)
    for _, roll in ipairs(Rolls.active) do
        if not roll.result and not roll.preview and itemOf(roll) == itemID then return roll end
    end
end

local function settle(roll, result)
    if roll.result then return end
    result.bar, result.link, result.icon = true, roll.link, roll.icon
    result.mine = result.mine or roll.choice
    result.drop = result.drop or roll.drop
    roll.result, roll.open, roll.removeAt = result, false, GetTime() + LINGER
    if not roll.preview then addResult(result) end
end

local function remove(roll)
    local _, i = find(roll.id)
    if i then table.remove(Rolls.active, i) end
end

local function dropKey(encounterID, info, listID)
    -- Encounter numbers repeat on a later run; the start time does not.
    return encounterID .. ":" .. listID .. ":" .. tostring(info.startTime or 0)
end

-- A drop from the group loot history as { players, winner, ... }
local function readDrop(encounterID, listID)
    local info = C_LootHistory.GetSortedInfoForDrop(encounterID, listID)
    if not info or not info.itemHyperlink or ns.Hidden(info.itemHyperlink) then return nil end
    local drop = { link = info.itemHyperlink, players = {}, key = dropKey(encounterID, info, listID),
        startTime = info.startTime or 0, allPassed = info.allPassed or nil,
        encounterID = encounterID, listID = listID }
    for _, player in ipairs(info.rollInfos or {}) do
        if player.playerName and not ns.Hidden(player.playerName) then
            local choice = STATE_NAME[player.state]
            drop.players[#drop.players + 1] = { name = player.playerName, class = player.playerClass,
                choice = choice, roll = player.roll, me = player.isSelf or nil }
            if player.isSelf then drop.mine = choice end
            if player.isWinner then
                drop.winner, drop.class, drop.choice, drop.roll = player.playerName, player.playerClass, choice, player.roll
                drop.own = player.isSelf or nil
            end
        end
    end
    local winner = info.winner
    if winner and not drop.winner and not ns.Hidden(winner.playerName) then
        drop.winner, drop.class = winner.playerName, winner.playerClass
        drop.choice, drop.roll = STATE_NAME[winner.state], winner.roll
    end
    return drop
end

local function useDrop(roll, drop)
    claimed[drop.key] = roll
    roll.drop, roll.where = drop.key, { drop.encounterID, drop.listID }
    roll.players = drop.players
    roll.choice = drop.mine or roll.choice
end

local function resultOf(drop)
    if not (drop.winner or drop.allPassed) then return nil end
    return { link = drop.link, drop = drop.key, players = drop.players, mine = drop.mine, allPassed = drop.allPassed,
        winner = drop.winner, class = drop.class, choice = drop.choice, roll = drop.roll, own = drop.own }
end

-- Matches open rolls with the newest unclaimed drop of the same item.
local function match()
    if not (C_LootHistory and C_LootHistory.GetAllEncounterInfos) then return end
    local open = {}
    for _, roll in ipairs(Rolls.active) do
        if not roll.drop and not roll.result and not roll.preview then open[#open + 1] = roll end
    end
    if #open == 0 then return end
    local drops = {}
    for _, encounter in ipairs(C_LootHistory.GetAllEncounterInfos() or {}) do
        for _, info in ipairs(C_LootHistory.GetSortedDropsForEncounter(encounter.encounterID) or {}) do
            local listID = info.lootListID or info.lootListKey -- Forever uses the second name
            local drop = listID and readDrop(encounter.encounterID, listID)
            if drop and not claimed[drop.key] then drops[#drops + 1] = drop end
        end
    end
    table.sort(drops, function(a, b) return a.startTime > b.startTime end)
    for i = #open, 1, -1 do
        for n, drop in ipairs(drops) do
            if Items.IDFromLink(drop.link) == itemOf(open[i]) then
                useDrop(open[i], drop)
                table.remove(drops, n)
                break
            end
        end
    end
end

local function dropChanged(encounterID, listID)
    if not (C_LootHistory and C_LootHistory.GetSortedInfoForDrop) then return end
    match()
    local drop = listID and readDrop(encounterID, listID)
    if drop then
        local roll = claimed[drop.key]
        local result = resultOf(drop)
        if roll then useDrop(roll, drop) end
        if roll and result and find(roll.id) then settle(roll, result)
        elseif result then addResult(result) end
    end
    ns.Fire("PACKRAT_ROLLS")
end
ns.On("LOOT_HISTORY_UPDATE_DROP", dropChanged)
ns.On("LOOT_HISTORY_UPDATE_ENCOUNTER", function() match() ns.Fire("PACKRAT_ROLLS") end)

local function start(rollID, duration, handle)
    if not ns.Get("rolls") or find(rollID) then return end
    local icon, name, count, quality, bop, need, greed, disenchant, whyNeed, whyGreed, whyDisenchant, _, transmog =
        GetLootRollItemInfo(rollID)
    if not name then return end
    local left = GetLootRollTimeLeft(rollID) or duration or 0
    table.insert(Rolls.active, {
        id = rollID, icon = icon, name = name, count = count or 1, quality = quality, bop = bop, open = true,
        handle = handle, link = GetLootRollItemLink(rollID),
        can = { [1] = need, [2] = greed, [3] = disenchant, [4] = transmog, [0] = true },
        why = { whyNeed, whyGreed, whyDisenchant },
        ends = GetTime() + left / 1000, duration = math.max(duration or left, 1) / 1000,
    })
    match()
    Rolls.PlaySound()
    ns.Fire("PACKRAT_ROLLS")
end

-- The game asks for confirmation itself when an item would bind.
function Rolls.Choose(rollID, rollType)
    local roll = find(rollID)
    if not roll or not roll.open then return end
    if roll.preview then
        settle(roll, { winner = "Mira", class = "PRIEST", choice = "Need", roll = 87 })
    else
        roll.sent = TYPE_NAME[rollType]
        RollOnLoot(rollID, rollType)
    end
    ns.Fire("PACKRAT_ROLLS")
end

local function close(roll)
    if not roll or not roll.open then return end
    roll.open = false
    -- Closed right after a click: that pick went through.
    if roll.sent then roll.choice, roll.sent = roll.choice or roll.sent, nil end
    roll.giveUp = math.max(roll.ends, GetTime()) + NO_WINNER
end

-- Called while bars show: removes finished ones.
function Rolls.Expire()
    local now, any = GetTime(), false
    for i = #Rolls.active, 1, -1 do
        local roll = Rolls.active[i]
        if roll.open and now > roll.ends + 1 then close(roll) any = true end
        if roll.result then
            if now > roll.removeAt then remove(roll) any = true end
        elseif not roll.open and now > (roll.giveUp or 0) then
            if not roll.preview then addResult({ bar = true, link = roll.link, icon = roll.icon, mine = roll.choice }) end
            remove(roll)
            any = true
        end
    end
    if any then ns.Fire("PACKRAT_ROLLS") end
end

ns.On("START_LOOT_ROLL", start)
ns.On("CANCEL_LOOT_ROLL", function(rollID) close(find(rollID)) ns.Fire("PACKRAT_ROLLS") end)
for _, event in ipairs({ "CONFIRM_LOOT_ROLL", "CONFIRM_DISENCHANT_ROLL" }) do
    -- Nothing is sent until the game's own question is answered.
    ns.On(event, function(rollID)
        local roll = find(rollID)
        if roll then roll.sent = nil ns.Fire("PACKRAT_ROLLS") end
    end)
end
ns.On("CANCEL_ALL_LOOT_ROLLS", function()
    for i = #Rolls.active, 1, -1 do
        if not Rolls.active[i].result then table.remove(Rolls.active, i) end
    end
    ns.Fire("PACKRAT_ROLLS")
end)
ns.On("LOOT_ROLLS_COMPLETE", function(handle)
    for _, roll in ipairs(Rolls.active) do
        if handle and roll.handle == handle and not roll.result then
            close(roll)
            roll.giveUp = GetTime() + 5
        end
    end
    ns.Fire("PACKRAT_ROLLS")
end)
ns.On("LOOT_ITEM_ROLL_WON", function(link, _, rollType, number)
    if type(link) ~= "string" or ns.Hidden(link) then return end
    local _, class = UnitClass("player")
    local result = { won = true, link = link, winner = UnitName("player"), class = class,
        choice = TYPE_NAME[rollType], roll = number }
    local roll = waitingRoll(Items.IDFromLink(link))
    if roll then settle(roll, result) else addResult(result) end
    ns.Fire("PACKRAT_ROLLS")
end)
ns.On("PLAYER_LOGIN", function()
    if hooksecurefunc and ConfirmLootRoll then
        hooksecurefunc("ConfirmLootRoll", function(rollID, rollType)
            local roll = find(rollID)
            if roll then roll.sent = TYPE_NAME[rollType] end
        end)
    end
    if not GetActiveLootRollIDs then return end -- rolls still open after a /reload
    for _, rollID in ipairs(GetActiveLootRollIDs() or {}) do start(rollID, GetLootRollTimeLeft(rollID)) end
end)

---------------------------------------------------------------- chat lines
-- Loot from ordinary monsters is not in the history: "Bob won: [Item]" is the
-- only word on who got it. The pattern comes from the client's own sentence.
local function pattern(sentence)
    if not sentence then return nil end
    local order, plain = {}, 0
    sentence = sentence:gsub("%%(%d?)%$?([sd])", function(position)
        plain = plain + 1
        order[plain] = tonumber(position) or plain
        return "\1"
    end)
    sentence = sentence:gsub("[%(%)%.%+%-%*%?%[%]%^%$%%]", "%%%0"):gsub("\1", "(.+)")
    return "^" .. sentence .. "$", order
end

local function read(text, sentence)
    local form, order = pattern(sentence)
    local found = form and { text:match(form) } or {}
    if #found == 0 then return nil end
    local out = {}
    for i, value in ipairs(found) do out[order[i]] = value end
    return out
end
Rolls.ReadSentence = read

ns.On("CHAT_MSG_LOOT", function(text)
    if #Rolls.active == 0 or ns.Hidden(text) or type(text) ~= "string" then return end
    local link, result
    local got = read(text, LOOT_ROLL_YOU_WON)
    if got then
        local _, class = UnitClass("player")
        link, result = got[1], { winner = UnitName("player"), class = class }
    else
        got = read(text, LOOT_ROLL_ALL_PASSED)
        if got then link, result = got[1], { allPassed = true }
        else
            got = read(text, LOOT_ROLL_WON)
            if got then link, result = got[2], { winner = got[1] } end
        end
    end
    local roll = result and waitingRoll(Items.IDFromLink(link))
    if not roll then return end
    -- The history, when there is one, also knows the numbers.
    local drop = roll.where and readDrop(roll.where[1], roll.where[2])
    settle(roll, drop and resultOf(drop) or result)
    ns.Fire("PACKRAT_ROLLS")
end)

---------------------------------------------------------------- picks
-- { Need = { players }, ..., waiting = { players } }
function Rolls.Picks(players)
    local out = { waiting = {} }
    for _, player in ipairs(players or {}) do
        local list = player.choice or "waiting"
        out[list] = out[list] or {}
        table.insert(out[list], player)
    end
    for _, list in pairs(out) do
        table.sort(list, function(a, b)
            if (a.roll or 0) ~= (b.roll or 0) then return (a.roll or 0) > (b.roll or 0) end
            return a.name < b.name
        end)
    end
    return out
end

function Rolls.Preview(stay) -- stay: until EndPreview, without the sound
    local time = stay and 3600 or 30
    local names = { { name = "Mira", class = "PRIEST", choice = "Need" }, { name = "Tolk", class = "HUNTER" } }
    for i, id in ipairs({ 5191, 6318 }) do
        local info = Items.Info(id)
        if not find(-i) then
            table.insert(Rolls.active, { id = -i, preview = true, open = true, icon = info.icon or 134400,
                name = info.name or "Example item", count = 1, quality = 5 - i, bop = i == 1, players = names, why = {},
                can = { [0] = true, true, true, i == 1 }, ends = GetTime() + time, duration = time })
        end
    end
    if not stay then Rolls.PlaySound() end
    ns.Fire("PACKRAT_ROLLS")
end
function Rolls.EndPreview()
    for i = #Rolls.active, 1, -1 do
        if Rolls.active[i].preview then table.remove(Rolls.active, i) end
    end
    ns.Fire("PACKRAT_ROLLS")
end
