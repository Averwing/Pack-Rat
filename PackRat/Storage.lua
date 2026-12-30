-- Remembers each character's bags, bank and gold. Characters are filed by GUID:
-- on Forever two characters can share a name, and realm names change.
local _, ns = ...
local Items = ns.Items
local Storage = { bankOpen = false }
ns.Storage = Storage

---------------------------------------------------------------- who am I
local myID
function Storage.Me()
    if not myID then
        local guid = UnitGUID("player")
        if guid and not ns.Hidden(guid) then myID = guid end
    end
    return myID
end

function Storage.Char(id) return ns.db.roster[id or Storage.Me() or ""] end

local function myRecord(leaving)
    local id = Storage.Me()
    if not id then return nil end
    local char = ns.db.roster[id]
    if not char then char = {} ns.db.roster[id] = char end
    local first, last = UnitName("player") -- Forever gives a first name and a surname
    if first and not ns.Hidden(first) then
        char.name = first .. (last and last ~= "" and " " .. last or "")
    end
    local _, class = UnitClass("player")
    char.class, char.level = class, UnitLevel("player")
    char.faction = UnitFactionGroup("player")
    char.hardcore = C_GameRules and C_GameRules.IsHardcoreActive and C_GameRules.IsHardcoreActive() or nil
    -- While logging out the game may answer 0, which would wipe what we know.
    local money = GetMoney()
    if not leaving or money > 0 then char.money, char.ownMoney = money, true end
    char.time = time()
    return char
end

-- Titan Panel's gold plugin knows what every character had when last played. For the
-- ones Pack Rat hasn't seen itself, take it from there, so nobody has to be logged in.
-- Titan files them as "Name@Realm"; its data is only read, never changed.
function Storage.GoldFromTitan()
    local players = type(TitanSettings) == "table" and TitanSettings.Players
    local me, realm = Storage.Me(), GetRealmName and GetRealmName()
    if type(players) ~= "table" or not me or not realm then return 0 end
    local home, changed = me:match("^Player%-(%d+)%-"), 0
    for id, char in pairs(ns.db.roster) do
        if id ~= me and not char.ownMoney and char.name and id:match("^Player%-(%d+)%-") == home then
            local found = players[char.name .. "@" .. realm]
            local money = found and found.Gold and tonumber(found.Gold.gold)
            local side = found and found.Info and found.Info.faction
            if money and (not side or not char.faction or side == char.faction)
                and (money > 0 or char.money == nil) and money ~= char.money then
                char.money, changed = money, changed + 1
            end
        end
    end
    if changed > 0 then Storage.Changed() end
    return changed
end

ns.On("PLAYER_ENTERING_WORLD", function()
    if C_Timer then C_Timer.After(5, function() ns.Safe(Storage.GoldFromTitan) end) end
end)

---------------------------------------------------------------- reading
-- { id, size, items = { [slot] = { id, count, quality, link } }, used } or nil
local function read(bag)
    local size = Items.Slots(bag)
    if size == 0 then return nil end
    local out = { id = bag, size = size, items = {}, used = 0 }
    for slot = 1, size do
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if info and info.itemID then
            out.used = out.used + 1
            out.items[slot] = { id = info.itemID, count = info.stackCount or 1,
                quality = info.quality, link = info.hyperlink, bound = info.isBound or nil }
        end
    end
    return out
end

local function totals(list)
    local size, used = 0, 0
    for _, bag in ipairs(list) do size, used = size + bag.size, used + bag.used end
    return size, used
end

local function wornBag(bag)
    if not C_Container.ContainerIDToInventoryID then return nil end
    return GetInventoryItemLink("player", C_Container.ContainerIDToInventoryID(bag))
end

-- The slots that hold bags: { bought, link, container }
local function equippedSlots()
    local out = {}
    for _, bag in ipairs(Items.BagContainers()) do
        if bag ~= 0 then
            local link = wornBag(bag)
            if link or bag ~= Enum.BagIndex.ReagentBag then
                out[#out + 1] = { bought = true, link = link, container = bag, size = Items.Slots(bag) }
            end
        end
    end
    return out
end

-- Forever keeps the bank's bags in one container: slot 1 is the bank itself,
-- the others are bag slots, bought one by one.
local function bankSlots()
    local kind = Enum.BankType and Enum.BankType.Character
    if not (C_Bank and C_Bank.FetchMaxNumBankTabs and kind) then return nil end
    local holder = Enum.BagIndex.Characterbanktab or Enum.BagIndex.CharacterBankTab
    local bought, out = C_Bank.FetchPurchasedBankTabData(kind) or {}, {}
    for slot = 2, C_Bank.FetchMaxNumBankTabs(kind) or 0 do
        local tab = bought[slot]
        local container = tab and tab.ID or Enum.BagIndex["CharacterBankTab_" .. slot]
        local entry = { bought = tab ~= nil, container = container }
        if tab then
            local info = holder and C_Container.GetContainerItemInfo(holder, slot)
            entry.link = info and info.hyperlink
            entry.size = container and Items.Slots(container) or 0
        end
        out[#out + 1] = entry
    end
    return out
end

---------------------------------------------------------------- saving
local owned

-- Only a real difference is passed on: everything else in Pack Rat thinks again
-- about every item when it hears of one.
local function sameBags(a, b)
    if not a or #a ~= #b then return false end
    for i, bag in ipairs(b) do
        local old = a[i]
        if old.id ~= bag.id or old.size ~= bag.size or old.used ~= bag.used then return false end
        for slot = 1, bag.size do
            local x, y = old.items[slot], bag.items[slot]
            if (x == nil) ~= (y == nil) or x and (x.id ~= y.id or x.count ~= y.count or x.link ~= y.link or x.quality ~= y.quality or x.bound ~= y.bound) then return false end
        end
    end
    return true
end
local function sameSlots(a, b)
    if not a or not b then return a == b end
    if #a ~= #b then return false end
    for i, x in ipairs(b) do
        if a[i].bought ~= x.bought or a[i].link ~= x.link or a[i].size ~= x.size or a[i].container ~= x.container then return false end
    end
    return true
end
local told
local function about(char) return table.concat({ char.name or "", char.level or "", char.money or "", char.faction or "", tostring(char.hardcore) }, ";") end

local function changed()
    owned = nil
    local me = ns.db.roster[Storage.Me() or ""]
    told = me and about(me)
    ns.Fire("PACKRAT_STORAGE")
end

local function saveBags()
    if ns.Holding() then return end -- sorting: once it is done
    local char = myRecord()
    if not char then return end
    local list = {}
    for _, bag in ipairs(Items.BagContainers()) do list[#list + 1] = read(bag) end
    if #list == 0 or list[1].id ~= 0 then return end -- bags are not loaded yet
    local size, used = totals(list)
    local ok, slots = pcall(equippedSlots)
    local old = char.bags
    char.bags = { time = time(), list = list, size = size, used = used, slots = ok and slots or nil }
    if old and told == about(char) and sameBags(old.list, list) and sameSlots(old.slots, char.bags.slots) then return end
    changed()
end
local saveBagsSoon = ns.Debounce(0.3, saveBags)

-- The bank answers only while it is open, so every change is read at once into
-- `live` and written from there, even if the window closes a moment later.
local live, isBank, visit, settled, unsaved = {}, {}, 0, false, false

local function saveBank(closing, late)
    local char = myRecord()
    if not char or not next(live) then return end
    local old = {}
    for _, bag in ipairs(char.bank and char.bank.list or {}) do old[bag.id] = bag end
    local list, doubt = {}, nil
    for _, id in ipairs(Items.BankContainers()) do
        local bag = live[id]
        -- Right after opening, items can still be on their way: an empty
        -- answer does not replace what is known until the bank has settled.
        if old[id] and old[id].used > 0 and not settled and (not bag or bag.used == 0) then
            if not closing then return end
            bag, doubt = old[id], "partial"
        end
        if bag then list[#list + 1] = bag end
    end
    if #list == 0 then return end
    local size, used = totals(list)
    local ok, slots = false, nil
    if not closing then ok, slots = pcall(bankSlots) end
    local before = char.bank
    char.bank = { time = doubt and char.bank.time or time(), list = list, size = size, used = used,
        slots = ok and slots or char.bank and char.bank.slots or nil, doubt = doubt }
    unsaved = false
    if not late and before and before.doubt == doubt and told == about(char) and sameBags(before.list, list) and sameSlots(before.slots, char.bank.slots) then return end
    changed()
end
local saveBankSoon = ns.Debounce(0.1, function() if Storage.bankOpen and not ns.Holding() then saveBank() end end)

-- Returns true when it is not what was read a moment ago (items came in late).
local function readBank()
    local late = false
    for _, id in ipairs(Items.BankContainers()) do
        local old, bag = live[id], read(id) or false
        if old ~= nil and (not old ~= not bag or bag and not sameBags({ old }, { bag })) then late = true end
        live[id] = bag
    end
    unsaved = true
    return late
end

local function bankOpened()
    if Storage.bankOpen then return end
    Storage.bankOpen, settled, live = true, false, {}
    visit = visit + 1
    local this = visit
    for _, id in ipairs(Items.BankContainers()) do isBank[id] = true end
    readBank()
    for _, delay in ipairs({ 0.2, 0.7, 1.6 }) do
        C_Timer.After(delay, function()
            if not Storage.bankOpen or this ~= visit then return end
            settled = delay > 1
            if not ns.Holding() then ns.Safe(function() saveBank(false, readBank()) end) end
        end)
    end
    ns.Fire("PACKRAT_BANK", true)
end

local function bankClosed()
    if not Storage.bankOpen then return end
    Storage.bankOpen = false
    if unsaved then ns.Safe(saveBank, true) end
    -- An item was still on the cursor: where it ends up is not known.
    local char = Storage.Char()
    if char and char.bank and GetCursorInfo() == "item" then char.bank.doubt = "moving" end
    saveBagsSoon()
    ns.Fire("PACKRAT_BANK", false)
end

ns.On("PACKRAT_SORTING", function(on)
    if on then return end
    saveBagsSoon()
    if Storage.bankOpen then readBank() saveBankSoon() end
end)
ns.On("BANKFRAME_OPENED", bankOpened)
ns.On("BANKFRAME_CLOSED", bankClosed)
ns.On("BAG_UPDATE", function(bag)
    if Storage.bankOpen and isBank[bag] then
        live[bag] = read(bag) or false
        unsaved = true
        saveBankSoon()
    end
end)
for _, event in ipairs({ "PLAYERBANKSLOTS_CHANGED", "PLAYERBANKBAGSLOTS_CHANGED", "BANK_TABS_CHANGED" }) do
    ns.On(event, function()
        if not Storage.bankOpen then return end
        readBank()
        saveBankSoon()
    end)
end
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "BAG_CONTAINER_UPDATE", "PLAYER_MONEY",
    "PLAYER_LEVEL_UP" }) do ns.On(event, saveBagsSoon) end
ns.On("PLAYER_LOGOUT", function()
    if Storage.bankOpen then bankClosed() end
    myRecord(true)
end)

Storage.DOUBT = {
    partial = "Part of this bank could not be read. The older contents are shown there.",
    moving = "An item was still being moved when the bank closed. Open it again to be sure.",
}

---------------------------------------------------------------- questions
local function buildOwned()
    owned = {}
    for id, char in pairs(ns.db.roster) do
        for _, place in ipairs({ "bags", "bank" }) do
            for _, bag in ipairs(char[place] and char[place].list or {}) do
                for _, item in pairs(bag.items) do
                    local byChar = owned[item.id]
                    if not byChar then byChar = {} owned[item.id] = byChar end
                    local n = byChar[id]
                    if not n then n = { bags = 0, bank = 0 } byChar[id] = n end
                    n[place] = n[place] + item.count
                end
            end
        end
    end
end

-- { [character] = { bags = n, bank = n } } or nil
function Storage.Owned(itemID)
    if not owned then buildOwned() end
    return owned[itemID]
end

function Storage.Mine(itemID)
    local mine = (Storage.Owned(itemID) or {})[Storage.Me() or ""]
    if not mine then return 0, 0 end
    return mine.bags, mine.bank
end

function Storage.Free(snapshot) return snapshot and snapshot.size - snapshot.used or nil end

-- Same faction and same hardcore rules as this character; unknown counts as no.
function Storage.MySide(id)
    local mine, char = Storage.Char(), Storage.Char(id)
    if char == mine then return true end
    return mine ~= nil and char.faction ~= nil and char.faction == mine.faction
        and (char.hardcore or false) == (mine.hardcore or false)
end

local SORT = {
    gold = function(c) return c.money end,
    bags = function(c) return Storage.Free(c.bags) end,
    bank = function(c) return Storage.Free(c.bank) end,
    time = function(c) return c.time end,
}

-- Character ids for the list: favorites first, then the chosen order.
function Storage.Characters(everyone)
    local ids, me = {}, Storage.Me()
    for id, char in pairs(ns.db.roster) do
        local out = not everyone and id ~= me
            and (char.hidden and not ns.Get("rosterHidden") or ns.Get("rosterMySide") and not Storage.MySide(id))
        if not out then ids[#ids + 1] = id end
    end
    local value = SORT[ns.Get("rosterSort")]
    table.sort(ids, function(a, b)
        local x, y = ns.db.roster[a], ns.db.roster[b]
        if ns.Get("rosterMeFirst") and (a == me) ~= (b == me) then return a == me end
        if (x.fav or false) ~= (y.fav or false) then return x.fav or false end
        if value then
            local m, n = value(x) or -1, value(y) or -1
            if m ~= n then return m > n end
        end
        if (x.name or "") ~= (y.name or "") then return (x.name or "") < (y.name or "") end
        return a < b
    end)
    return ids
end

function Storage.ColoredName(id)
    local char = Storage.Char(id)
    if not char then return "?" end
    local color = char.class and C_ClassColor and C_ClassColor.GetClassColor(char.class)
    return color and color:WrapTextInColorCode(char.name or "?") or char.name or "?"
end

-- "today", "yesterday", "on Dec 20": the day is enough, no clock.
function Storage.When(when)
    if not when then return "never" end
    if date("%Y%j", when) == date("%Y%j", time()) then return "today" end
    if date("%Y%j", when) == date("%Y%j", time() - 86400) then return "yesterday" end
    return "on " .. date("%b ", when) .. tonumber(date("%d", when)) .. (date("%Y", when) ~= date("%Y", time()) and date(", %Y", when) or "")
end
-- When a character last logged in; older records only know when they were played.
function Storage.LoggedIn(id)
    local char = Storage.Char(id)
    return Storage.When(char and (char.login or char.time))
end
ns.On("PLAYER_LOGIN", function() C_Timer.After(1, function() local char = myRecord() if char then char.login = time() end end) end)

function Storage.Ago(when)
    if not when then return "never" end
    local minutes = math.floor((time() - when) / 60)
    if minutes < 2 then return "just now" end
    if minutes < 60 then return minutes .. " min ago" end
    if minutes < 1440 then return math.floor(minutes / 60) .. " h ago" end
    local days = math.floor(minutes / 1440)
    return days == 1 and "yesterday" or days .. " days ago"
end

function Storage.Forget(id)
    ns.db.roster[id] = nil
    changed()
    if id == Storage.Me() then
        saveBags()
        if Storage.bankOpen then readBank() saveBank() end
    end
end

Storage.Changed = changed
