-- A warning when you run low on potions, food and other supplies you keep a stock of,
-- with where to get more: your bank, your own profession, an alt's, or the auction house.
local _, ns = ...
local Low = {}
ns.Low = Low

local CONSUMABLE = 0
local MIN_STOCK = 3 -- only things you carried at least this many of count as a stock

-- Low means a fifth of the most you have carried, and at least one.
local function limit(peak) return math.max(1, math.floor(peak * 0.2)) end

local function store()
    if not ns.db or not ns.Storage then return nil end
    local me = ns.Storage.Me()
    if not me then return nil end
    ns.db.lowStock = ns.db.lowStock or {}
    local s = ns.db.lowStock[me]
    if not s then s = { peak = {}, warned = {} } ns.db.lowStock[me] = s end
    return s
end

-- While selling, banking, mailing or trading, the bags empty on purpose.
local function busy()
    for _, name in ipairs({ "MerchantFrame", "BankFrame", "MailFrame", "TradeFrame", "GuildBankFrame", "AuctionFrame", "AuctionHouseFrame", "SendMailFrame" }) do
        local f = _G[name]
        if f and f.IsShown and f:IsShown() then return true end
    end
    return false
end

local function watched(id)
    local item = ns.Items.Info(id)
    if not item or item.class ~= CONSUMABLE or (item.quality or 1) < 1 then return false end
    if ns.Quests and ns.Quests.Purpose and ns.Quests.Purpose(id) then return false end
    return true
end

-- Who can make it, you first: { who, trade, me }.
local function makers(id)
    local me, out = ns.Storage.Me(), {}
    for who, char in pairs(ns.db.roster or {}) do
        local trade = char.crafts and char.crafts[id]
        if trade and (who == me or (ns.Get("altCrafts") and ns.Storage.MySide(who))) then
            out[#out + 1] = { who = who, trade = trade, me = who == me }
        end
    end
    table.sort(out, function(a, b)
        if a.me ~= b.me then return a.me end
        return a.who < b.who
    end)
    return out
end

local function warn(id, left)
    local name = ns.Items.Info(id).name or ("item " .. id)
    local all = C_Item.GetItemCount and C_Item.GetItemCount(id, true) or GetItemCount and GetItemCount(id, true) or left
    local bank = math.max(0, (all or left) - left)
    local text = left == 0 and ("You're out of %s."):format(name) or ("You're running low on %s: %d left."):format(name, left)
    local who = makers(id)[1]
    if bank > 0 then text = text .. (" You have %d more in your bank."):format(bank)
    elseif who and who.me then text = text .. (" Make some more on this character with %s."):format(who.trade)
    elseif who then text = text .. (" Make some more on %s with %s."):format(ns.Storage.ColoredName(who.who), who.trade)
    else text = text .. " Pick some up at the auction house or a vendor." end
    ns.Print(text)
    if UIErrorsFrame and UIErrorsFrame.AddMessage then
        UIErrorsFrame:AddMessage(left == 0 and ("Out of %s"):format(name) or ("Low on %s: %d left"):format(name, left), 1, 0.82, 0)
    end
end

local last -- counts from the scan before, nil until the first one
local function scan()
    if not ns.db or not ns.Get("lowWarn") then return end
    local s = store()
    if not s then return end
    local counts = {}
    for _, bag in ipairs(ns.Items.BagContainers()) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then counts[info.itemID] = (counts[info.itemID] or 0) + (info.stackCount or 1) end
        end
    end
    for id, n in pairs(counts) do
        if watched(id) then
            if n > (s.peak[id] or 0) then s.peak[id] = n end
            if n > limit(s.peak[id]) then s.warned[id] = nil end
        end
    end
    local quiet = busy()
    for id, peak in pairs(s.peak) do
        local n = counts[id] or 0
        if peak >= MIN_STOCK and n <= limit(peak) and not s.warned[id] and last and (last[id] or 0) > n and not quiet then
            s.warned[id] = true
            warn(id, n)
        end
    end
    last = counts
end
local scanSoon = ns.Debounce(0.5, function() ns.Safe(scan) end)
ns.On("BAG_UPDATE_DELAYED", scanSoon)
ns.On("PLAYER_ENTERING_WORLD", scanSoon)

-- What this character can make, read when a profession window opens, so alts are known too.
local function readCrafts()
    if not (ns.db and GetNumTradeSkills and GetTradeSkillItemLink and GetTradeSkillInfo) then return end
    local char = ns.Storage.Char()
    local trade = GetTradeSkillLine and GetTradeSkillLine()
    if not char or not trade or trade == "UNKNOWN" then return end
    char.crafts = char.crafts or {}
    for i = 1, GetNumTradeSkills() or 0 do
        local _, kind = GetTradeSkillInfo(i)
        if kind ~= "header" then
            local link = GetTradeSkillItemLink(i)
            local id = link and ns.Items.IDFromLink(link)
            if id then char.crafts[id] = trade end
        end
    end
end
ns.On("TRADE_SKILL_SHOW", function() ns.Safe(readCrafts) end)
ns.On("TRADE_SKILL_UPDATE", function() ns.Safe(readCrafts) end)

-- Forget the stocks, so warnings start fresh.
function Low.Forget()
    if ns.db then ns.db.lowStock = {} end
    last = nil
end
