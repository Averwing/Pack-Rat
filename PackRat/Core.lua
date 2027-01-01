-- Pack Rat: shared plumbing. Events, saved settings, slash commands.
local ADDON, ns = ...

BINDING_HEADER_PACKRAT = "Pack Rat"
BINDING_NAME_PACKRAT_TOGGLE = "Open or close Pack Rat"

ns.defaults = {
    -- Pocket
    pocket = true,
    pocketStyle = "list",        -- "list" | "icons"
    pocketFlow = "vertical",     -- icons only: "vertical" | "horizontal"
    pocketGrow = "down",         -- "down" | "up"
    pocketIdle = "hidden",       -- with nothing new: "visible" | "faint" | "hidden"
    pocketScale = 80,
    pocketLocked = false,
    lootShow = true,
    lootRows = 4,
    lootSeconds = 15,
    lootMinQuality = 0,
    lootEquipOnly = false,
    lootVendor = true,
    showMoney = true,
    showCurrency = true,
    showReputation = true,
    -- Rolls
    rolls = true,
    rollBars = false,            -- the game has its own window
    rollBanner = "off",          -- "off" | "mine" | "all": a banner for who won
    rollSound = "dice",
    askNeed = true,              -- ask before rolling Need on a clear upgrade
    -- Bag slots
    slotValues = true,
    slotUnit = false,
    searchButtons = true,        -- bank and prices buttons beside the search box
    slotStrip = true,
    fullMark = "full",           -- "off" | "full" | "nearly"
    valueTier = 0,
    vendorHint = true,
    vendorMargin = 10,
    disenchantHint = true,
    ownPrices = false,           -- Stash scans the auction house, even when Auctionator is there
    upgradeAhead = 5,            -- keep better gear only when it is this many levels away at most
    altCrafts = true,            -- advice also thinks of what your other characters craft
    altGear = true,              -- gear tooltips name your other characters who could wear it
    auctionPrices = false,
    upgradeWhy = true,           -- and say which stats and talents make it better
    questSets = true,
    rewardHint = true,
    gearOrder = "ease", gearShow = "all",           -- mark which quest reward to take
    upgradeHint = true,          -- mark gear that is better than what is worn
    judgeAs = "auto",            -- gear: what your talents say, or tank, healer, damage, spells
    offSpec = "auto",            -- second spec: ask the game, none, or what you say
    updateTell = true,           -- say when another player has a newer Pack Rat
    upgradeLighter = false,      -- also cloth for a leather wearer, leather for a plate wearer...
    repeatHue = true,            -- light blue frame on items for repeatable quests
    storedHue = false,           -- ... also on crafting materials in the bank and in their own bags
    repHint = true,              -- mark things to hand in for reputation
    lowWarn = true,              -- warn when potions, food and other supplies run low
    guildNews = true,            -- say what's new when you open the guild bank
    auctionHint = true,          -- say when something is worth auctioning
    auctionGain = 500,           -- ... for at least this much more than a vendor
    keepWord = true,             -- a check mark on quest items and oddities, in bags and bank
    learnHint = true,            -- mark recipes this character can learn
    lootCoins = true,
    -- Cleanup
    cleanup = true,
    sellFirst = true,            -- with room in the bags: sell it, instead of toss it
    markMode = "always",         -- "off" | "looting" | "nearlyFull" | "always"
    markCount = 3,
    markBest = true,             -- the best item to drop is always marked
    dropFinished = true,         -- suggest leftovers of finished quests
    cleanupFree = 4,
    cleanupRows = 4,
    cleanupMaxQuality = 1,
    keepClick = "altLeft",
    keepQuest = true,
    keepConsumables = true,
    questWord = true,            -- QUEST on what a quest in the log needs, a check mark once it is done
    oldFood = true,              -- food, drink and potions far below your level may go
    hearthTimer = true,          -- minutes until the Hearthstone is ready, on its slot
    keepTradeGoods = false,
    keepMine = true,             -- materials your own professions still use
    keepSpellReagents = true,
    keepTools = true,
    keepRecipes = true,
    keepEquipment = false,
    sellJunk = true,
    -- Sorting and locks
    broom = true,
    sortCheapFirst = false,
    bankPages = true,            -- name the side tabs of the bank window by what is on them
    sortReagents = true,         -- crafting materials in the last bags of the bank
    guildShortLog = true,        -- the guild bank logs, added up
    guildMarks = true,           -- marks on the slots of the guild bank window
    guildGoal = true,            -- under the guild bank: how far it is to the next tab
    guildShare = true,           -- pass the guild bank on to guildmates who have Pack Rat
    raidPick = "hyjal",          -- the raid on the raids page
    tipGuild = true,
    tipGuildAge = true,          -- how long it has been in the guild bank, and who put it in
    sortQuests = true,           -- quest items together at the front, in bags and bank
    lockMarks = true,
    lockSize = 8,
    -- Bag windows
    moveBags = true,
    reagentDock = "leftBottom",
    -- Bank window
    columns = 12,
    windowScale = 100,
    textSize = 100,
    mascot = true,
    holidays = true, -- he dresses up for them
    showRoster = true,
    ownBags = false,             -- your own page in the window has your bags too
    rosterSort = "name",
    rosterMeFirst = true,
    rosterMySide = false,
    rosterHidden = false,
    -- Tooltips
    tipOwned = true,
    tipMode = "all",             -- "all" | "top" | "total" | "me"
    tipLines = 10,
    tipQuests = true,
    tipAdvice = true,
    tipBasics = true,            -- a word about things there is no advice for
    tipCompleted = false,
    tipClutter = false,
    -- Other
    minimap = true,
    minimapAngle = 205,
    miniBag = false,             -- keep the minimap buttons of other addons in Stash's bag
    miniAsked = false,
    matStacks = 3,               -- keep at most this many stacks of a crafting material; 0: no limit
    scannerAsked = false,
    welcomed = false,            -- the explanation at the start was shown
    spotted = true,              -- Stash says what he spots for you in the guild bank and your bank
    miniNames = false,           -- names beside the buttons in it
}

function ns.Print(...)
    print("|cffd9a441Pack Rat:|r", ...)
end

-- Errors go to the normal error handler (so BugSack sees them) without
-- stopping the other listeners.
-- The game's xpcall passes arguments on; plain Lua 5.1 does not, and then a closure is needed.
local PASSES = select(2, xpcall(function(a) return a end, function() end, 7)) == 7
function ns.Safe(fn, ...)
    if PASSES then return xpcall(fn, geterrorhandler(), ...) end
    local n = select("#", ...)
    if n == 0 then return xpcall(fn, geterrorhandler()) end
    local args = { ... }
    return xpcall(function() return fn(unpack(args, 1, n)) end, geterrorhandler())
end

-- Some values are hidden from addons in combat on this client.
function ns.Hidden(value)
    return issecretvalue ~= nil and issecretvalue(value) or false
end

-- Which way you face, or nil when the game won't say.
function ns.Facing()
    local facing = GetPlayerFacing and GetPlayerFacing()
    if ns.Hidden(facing) then return nil end
    return facing
end

---------------------------------------------------------------- events
local listeners = {}
local frame = CreateFrame("Frame")

function ns.On(event, fn)
    if not listeners[event] then
        listeners[event] = {}
        -- An event this client does not have raises an error; ignore it.
        if not event:find("^PACKRAT_") then pcall(frame.RegisterEvent, frame, event) end
    end
    table.insert(listeners[event], fn)
end

function ns.Fire(event, ...)
    for _, fn in ipairs(listeners[event] or {}) do ns.Safe(fn, ...) end
end

-- Item names come in one by one, often hundreds that other addons asked for.
-- Only the ones Pack Rat waits for count, and they are passed on together.
ns.wanted = {}
ns.unknown = {} -- ids the server has no data for
local arrived
local function passOn()
    local ids = arrived
    arrived = nil
    ns.Fire("GET_ITEM_INFO_RECEIVED", ids)
end
-- While the bags are being sorted nobody needs to think about them after every
-- move: they hear of it once, at the end.
local HELD = { BAG_UPDATE_DELAYED = true }
local holding, missed = false, {}
function ns.Hold(on)
    holding = on
    if on then missed = {} return end
    for event in pairs(missed) do ns.Fire(event) end
    missed = {}
end
function ns.Holding() return holding end
frame:SetScript("OnEvent", function(_, event, ...)
    if holding and HELD[event] then missed[event] = true return end
    if event ~= "GET_ITEM_INFO_RECEIVED" then ns.Fire(event, ...) return end
    ns.Fire("PACKRAT_ANY_ITEM")
    local id, success = ...
    if not id or not ns.wanted[id] then return end
    ns.wanted[id] = nil
    -- An item the server does not know: asking again would repaint everything, for ever.
    if success == false then ns.unknown[id] = true return end
    if not arrived then
        arrived = {}
        C_Timer.After(0.4, passOn)
    end
    arrived[id] = true
end)

-- Long work in small pieces, a few milliseconds of every frame, so that nothing
-- stutters. fn calls ns.Breathe() between its steps. A new call with the same key
-- takes the place of the one still running.
local SLICE = 3 -- milliseconds
local jobs, sliceEnds = {}, 0
function ns.Breathe()
    if coroutine.running() and debugprofilestop() >= sliceEnds then coroutine.yield() end
end
function ns.Slowly(key, fn)
    local job = coroutine.create(fn)
    jobs[key] = job
    local function step()
        if jobs[key] ~= job then return end
        sliceEnds = debugprofilestop() + SLICE
        local fine, problem = coroutine.resume(job)
        if not fine then geterrorhandler()(problem) end
        if coroutine.status(job) == "dead" then
            if jobs[key] == job then jobs[key] = nil end
        else C_Timer.After(0, step) end
    end
    step()
end

-- Work that comes round every few seconds, all on one clock instead of a frame each.
-- first: seconds before the first time (default: every).
local every, clock = {}, nil
function ns.Every(seconds, fn, first)
    every[#every + 1] = { seconds = seconds, left = first or seconds, fn = fn }
    if clock then return end
    clock = CreateFrame("Frame")
    clock:SetScript("OnUpdate", function(_, elapsed)
        for _, job in ipairs(every) do
            job.left = job.left - (elapsed or 0)
            if job.left <= 0 then
                job.left = job.seconds
                ns.Safe(job.fn)
            end
        end
    end)
end

-- A clock that stands still while the mouse is over the pocket, so nothing
-- fades away while you look at it.
local lost, heldAt = 0, nil
function ns.Clock() return (heldAt or GetTime()) - lost end
function ns.HoldClock(hold)
    if hold and not heldAt then heldAt = GetTime()
    elseif not hold and heldAt then
        lost, heldAt = lost + GetTime() - heldAt, nil
    end
end

-- Runs fn once, shortly after the last of a burst of calls.
function ns.Debounce(delay, fn)
    local waiting = false
    return function()
        if waiting then return end
        waiting = true
        C_Timer.After(delay, function()
            waiting = false
            ns.Safe(fn)
        end)
    end
end

---------------------------------------------------------------- settings
function ns.Get(key)
    local saved = ns.db and ns.db.settings[key]
    if saved == nil then return ns.defaults[key] end
    return saved
end

function ns.Set(key, value)
    ns.db.settings[key] = value
    ns.Fire("PACKRAT_SETTING", key, value)
end

local function subtable(parent, key)
    if type(parent[key]) ~= "table" then parent[key] = {} end
    return parent[key]
end

ns.On("ADDON_LOADED", function(name)
    if name ~= ADDON then return end
    if type(PackRatDB) ~= "table" then PackRatDB = {} end
    ns.db = PackRatDB
    local settings = subtable(ns.db, "settings")
    for key, value in pairs(ns.defaults) do
        if type(settings[key]) ~= type(value) then settings[key] = nil end
    end
    ns.db.chars = nil              -- 0.1.0 filed characters by name, which can repeat
    subtable(ns.db, "roster")      -- saved bags, bank and gold per character GUID
    subtable(ns.db, "keep")        -- itemID -> true: never suggest or sell
    subtable(ns.db, "rolls")       -- finished loot rolls, newest first
    subtable(ns.db, "hiddenQuests")
    subtable(ns.db, "hiddenItems")
    subtable(ns.db, "miniOrder")   -- their order in it, as dragged
    subtable(ns.db, "miniOut")     -- minimap buttons that stay out of Stash's bag
    subtable(ns.db, "learned")     -- language -> itemID -> questID -> quest name
    subtable(ns.db, "searches")    -- saved searches of the item finder
    subtable(ns.db, "needed")      -- questID -> itemID -> amount
    subtable(ns.db, "points")      -- window positions
    -- 0.8.0 moved the pocket to the left of the screen: let go of the old place once.
    if not ns.db.pocketLeft then ns.db.points.pocket, ns.db.pocketLeft = nil, true end
    ns.Fire("PACKRAT_READY")
end)

local REPLACES = { "LootPocket", "ForeverBank", "ForeverQuestItems" }

ns.On("PLAYER_LOGIN", function()
    local loaded = {}
    for _, name in ipairs(REPLACES) do
        if C_AddOns.IsAddOnLoaded(name) then loaded[#loaded + 1] = name end
    end
    if #loaded > 0 then
        ns.Print("type /packrat import to copy what " .. table.concat(loaded, ", ")
            .. " saved. Then turn " .. (#loaded == 1 and "it" or "them") .. " off in your AddOns list.")
    end
end)

---------------------------------------------------------------- commands
local commands = {}
function ns.Command(name, help, fn) commands[name] = { help = help, fn = fn } end

SLASH_PACKRAT1 = "/packrat"
SLASH_PACKRAT2 = "/prat"
SlashCmdList.PACKRAT = function(text)
    local name, rest = (text or ""):match("^%s*(%S*)%s*(.-)%s*$")
    name = name:lower()
    if name == "" then PackRat_Toggle() return end
    if name == "search" then name = "find" end
    if commands[name] then commands[name].fn(rest) return end
    ns.Print("commands:")
    print("  /packrat - open or close the window")
    local names = {}
    for key in pairs(commands) do names[#names + 1] = key end
    table.sort(names)
    for _, key in ipairs(names) do print("  /packrat " .. key .. " - " .. commands[key].help) end
end
