-- Notices new items by comparing what the character carries before and after.
local _, ns = ...
local Items = ns.Items
local Loot = { recent = {} }
ns.Loot = Loot

local MAX = 30
local before        -- itemID -> count; nil means "take a new starting point"
local settled = false
local money

-- Worn gear is counted too, so taking a ring off is not "new loot".
local function carried()
    local counts = {}
    Items.EachBagItem(function(_, _, info)
        counts[info.itemID] = (counts[info.itemID] or 0) + (info.stackCount or 1)
    end)
    for slot = 1, 19 do
        local id = GetInventoryItemID("player", slot)
        if id then counts[id] = (counts[id] or 0) + 1 end
    end
    return counts
end

local function remember(id, gain)
    local entry
    for i, old in ipairs(Loot.recent) do
        if old.id == id then
            entry = table.remove(Loot.recent, i)
            break
        end
    end
    local now = ns.Clock()
    if not entry or now - entry.time > ns.Get("lootSeconds") then entry = { id = id, gain = 0 } end
    entry.gain, entry.time = entry.gain + gain, now
    table.insert(Loot.recent, 1, entry)
    Loot.recent[MAX + 1] = nil
end

local function compare()
    if not settled then return end
    local now = carried()
    -- Items taken out of a bank are not new.
    if before and not ns.Storage.bankOpen and not Loot.away
        and (ns.Get("lootVendor") or not ns.Cleanup.merchant) then
        local any = false
        for id, count in pairs(now) do
            if count > (before[id] or 0) then
                remember(id, count - (before[id] or 0))
                any = true
            end
        end
        if any then ns.Fire("PACKRAT_LOOT") end
    end
    before = now
end

ns.On("BAG_UPDATE_DELAYED", compare)
ns.On("PLAYER_EQUIPMENT_CHANGED", ns.Debounce(0.1, compare))
for _, event in ipairs({ "GUILDBANKFRAME_OPENED", "TRADE_SHOW" }) do ns.On(event, function() Loot.away = true end) end
for _, event in ipairs({ "GUILDBANKFRAME_CLOSED", "TRADE_CLOSED" }) do
    ns.On(event, function() C_Timer.After(0.5, function() Loot.away = false end) end)
end

-- Bags fill in over a moment after a loading screen.
ns.On("PLAYER_ENTERING_WORLD", function()
    settled = false
    C_Timer.After(2, function()
        if not before then before = carried() end
        settled = true
        compare()
    end)
    if not money then money = GetMoney() end
end)

ns.On("PLAYER_MONEY", function()
    local now = GetMoney()
    local gain = now - (money or now)
    money = now
    if gain <= 0 then return end
    Loot.session = (Loot.session or 0) + gain
    local time = ns.Clock()
    if not Loot.moneyTime or time - Loot.moneyTime > ns.Get("lootSeconds") then Loot.money = 0 end
    Loot.money, Loot.moneyTime = Loot.money + gain, time
    ns.Fire("PACKRAT_LOOT")
end)

---------------------------------------------------------------- currency and reputation
Loot.gains = {} -- newest first: { key, text, gain, icon, note, time }

local function addGain(key, gain, fields)
    local entry
    for i, old in ipairs(Loot.gains) do
        if old.key == key then entry = table.remove(Loot.gains, i) break end
    end
    local now = ns.Clock()
    if not entry or now - entry.time > ns.Get("lootSeconds") then entry = { key = key, gain = 0 } end
    for k, v in pairs(fields) do entry[k] = v end
    entry.gain, entry.time = entry.gain + gain, now
    table.insert(Loot.gains, 1, entry)
    Loot.gains[11] = nil
    ns.Fire("PACKRAT_LOOT")
end

ns.On("CURRENCY_DISPLAY_UPDATE", function(id, _, change)
    if not (ns.Get("showCurrency") and id and change and change > 0) then return end
    local info = C_CurrencyInfo.GetCurrencyInfo(id)
    if not info or not info.name or info.name == "" then return end
    local icon = info.iconFileID
    if not icon or icon == 0 then
        if id ~= 1792 then return end -- other currencies without an icon are internal
        icon = "Interface\\Icons\\PVPCurrency-Honor-" .. (UnitFactionGroup("player") == "Horde" and "Horde" or "Alliance")
    end
    local note, max = nil, info.maxQuantity or 0
    if max > 0 and info.quantity >= max then note = "|cffff4040full|r"
    elseif max > 0 and info.quantity >= max * 0.9 then note = ("|cffff9040%d / %d|r"):format(info.quantity, max) end
    addGain("currency" .. id, change, { text = info.name, icon = icon, note = note, currency = id })
end)

-- UPDATE_FACTION does not say what changed, so standings are compared.
local standings
local function readFactions()
    if not (C_Reputation and C_Reputation.GetNumFactions) then return end
    local seen, first = {}, standings == nil
    standings = standings or {}
    local function compare(f)
        if not f or not f.factionID or f.factionID <= 0 or not f.currentStanding or seen[f.factionID]
            or f.isHeader and not f.isHeaderWithRep then return end
        seen[f.factionID] = true
        local old = standings[f.factionID]
        standings[f.factionID] = { f.currentStanding, f.reaction }
        local gain = old and f.currentStanding - old[1] or 0
        if first or gain < 1 or not ns.Get("showReputation") then return end
        local name = _G["FACTION_STANDING_LABEL" .. (f.reaction or 0)] or ""
        addGain("faction" .. f.factionID, gain, { text = f.name, icon = false,
            note = f.reaction ~= old[2] and "|cff4dff4dnow " .. name .. "|r" or "|cff999999" .. name .. "|r" })
    end
    for i = 1, C_Reputation.GetNumFactions() or 0 do compare(C_Reputation.GetFactionDataByIndex(i)) end
    -- Factions under a header that was closed since.
    local known = {}
    for id in pairs(standings) do known[#known + 1] = id end
    for _, id in ipairs(known) do
        if not seen[id] then compare(C_Reputation.GetFactionDataByID(id)) end
    end
end
local readFactionsSoon = ns.Debounce(0.1, readFactions)
ns.On("PLAYER_ENTERING_WORLD", readFactionsSoon)
ns.On("UPDATE_FACTION", readFactionsSoon)

---------------------------------------------------------------- what shows now
local function fresh(time) return ns.Clock() - time <= ns.Get("lootSeconds") end

function Loot.Visible()
    local out = {}
    if not ns.Get("lootShow") then return out end
    for _, entry in ipairs(Loot.recent) do
        if #out >= ns.Get("lootRows") then break end
        if fresh(entry.time) and (Items.Info(entry.id).quality or 1) >= ns.Get("lootMinQuality")
            and (not ns.Get("lootEquipOnly") or C_Item.IsEquippableItem(entry.id)) then
            out[#out + 1] = entry
        end
    end
    return out
end

function Loot.VisibleMoney()
    if ns.Get("showMoney") and Loot.moneyTime and fresh(Loot.moneyTime) then return Loot.money end
end

function Loot.VisibleGains()
    local out = {}
    for _, gain in ipairs(Loot.gains) do
        if fresh(gain.time) and #out < 5 then out[#out + 1] = gain end
    end
    return out
end
