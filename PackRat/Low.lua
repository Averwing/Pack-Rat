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

-- Conjured things vanish when you log out, so there's no stock of them to keep.
local madeByMagic = {}
local function conjured(id, name)
    if madeByMagic[id] ~= nil then return madeByMagic[id] end
    local mark = ITEM_CONJURED or "Conjured Item"
    local data = C_TooltipInfo and C_TooltipInfo.GetItemByID and C_TooltipInfo.GetItemByID(id)
    for _, line in ipairs(data and data.lines or {}) do
        local text = line.leftText
        if text and not ns.Hidden(text) and text == mark then madeByMagic[id] = true return true end
    end
    if name and name:find("^Conjured ") then madeByMagic[id] = true return true end
    if data and data.lines and #data.lines > 1 and name then madeByMagic[id] = false end
    return false
end

local function watched(id)
    local item = ns.Items.Info(id)
    if not item or item.class ~= CONSUMABLE or (item.quality or 1) < 1 then return false end
    if conjured(id, item.name) then return false end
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
        if peak >= MIN_STOCK and n <= limit(peak) and not s.warned[id] and last and (last[id] or 0) > n and not quiet and watched(id) then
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
    local T = C_TradeSkillUI
    if not (ns.db and T and T.GetRecipeInfo and T.GetRecipeSchematic and T.GetBaseProfessionInfo) then return end
    -- Someone else's window says nothing about what you can make.
    if T.IsTradeSkillLinked and T.IsTradeSkillLinked() or T.IsTradeSkillGuild and T.IsTradeSkillGuild()
        or T.IsTradeSkillGuildMember and T.IsTradeSkillGuildMember() or T.IsNPCCrafting and T.IsNPCCrafting() then return end
    local char = ns.Storage.Char()
    local base = T.GetBaseProfessionInfo()
    local trade = base and base.professionName
    if not char or not trade or trade == "" then return end
    local ids = T.GetAllRecipeIDs and T.GetAllRecipeIDs() or T.GetFilteredRecipeIDs and T.GetFilteredRecipeIDs() or {}
    for _, recipe in ipairs(ids) do
        ns.Breathe()
        local info = T.GetRecipeInfo(recipe)
        if info and info.learned then
            local fine, plan = pcall(T.GetRecipeSchematic, recipe, false)
            local made = fine and plan and plan.outputItemID
            if made then
                char.crafts = char.crafts or {}
                char.crafts[made] = trade
            end
        end
    end
end
local craftsSoon = ns.Debounce(1.5, function() ns.Slowly("crafts", readCrafts) end)
for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "NEW_RECIPE_LEARNED" }) do ns.On(event, craftsSoon) end

---------------------------------------------------------------- Stash's reminder at login
local SHOWN = 3
local note

local function bags()
    local counts = {}
    for _, bag in ipairs(ns.Items.BagContainers()) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then counts[info.itemID] = (counts[info.itemID] or 0) + (info.stackCount or 1) end
        end
    end
    return counts
end

-- Where to get more, in a few words.
local function from(id, left)
    local all = C_Item.GetItemCount and C_Item.GetItemCount(id, true) or left
    if (all or left) > left then return "in your bank" end
    local who = makers(id)[1]
    if who and who.me then return "make it with " .. who.trade end
    if who then return ns.Storage.ColoredName(who.who) .. " can make it" end
    return "auction house or vendor"
end

local function card(low, lines)
    if not (ns.Get("mascot") and ns.Mascot and ns.W) then return end
    local W = ns.W
    if not note then
        note = CreateFrame("Button", nil, UIParent)
        note:SetSize(360, 78)
        note:SetPoint("TOP", 0, -140)
        note:SetFrameStrata("HIGH")
        note:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        local back = note:CreateTexture(nil, "BACKGROUND")
        back:SetAllPoints()
        back:SetColorTexture(0.075, 0.06, 0.05, 0.94)
        note.pet = ns.Mascot.Sit(note, 62)
        note.pet:SetPoint("LEFT", 4, 1)
        note.title = W.Text(note, "label")
        note.title:SetPoint("TOPLEFT", 74, -8)
        note.title:SetText("Stash: time to restock!")
        note.rows = {}
        for i = 1, SHOWN do
            local row = W.Text(note, "faint")
            row:SetPoint("TOPLEFT", 74, -12 - 15 * i)
            row:SetWidth(278)
            row:SetJustifyH("LEFT")
            row:SetWordWrap(false)
            note.rows[i] = row
        end
        note:SetScript("OnClick", function(self, button)
            -- Right-click: you don't keep these any more.
            if button == "RightButton" then
                local s = store()
                if s then for _, id in ipairs(self.ids) do s.peak[id], s.warned[id] = nil, nil end end
                ns.Print("Stash won't remind you about those again, until you carry " .. MIN_STOCK .. " or more.")
            end
            self:Hide()
        end)
        note:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine("Click: close")
            GameTooltip:AddLine("Right-click: stop reminding me about these", 0.7, 0.7, 0.7)
            GameTooltip:Show()
        end)
        note:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    note.ids = {}
    for i = 1, SHOWN do
        note.rows[i]:SetText(lines[i] or "")
        if low[i] then note.ids[#note.ids + 1] = low[i].id end
    end
    note:Show()
    C_Timer.After(30, function() if note:IsShown() and not (note.IsMouseOver and note:IsMouseOver()) then note:Hide() end end)
end

function Low.Login()
    if not ns.db or not ns.Get("lowWarn") then return end
    local s = store()
    if not s then return end
    local counts, low = bags(), {}
    for id, peak in pairs(s.peak) do
        local n = counts[id] or 0
        if peak >= MIN_STOCK and n <= limit(peak) and watched(id) then low[#low + 1] = { id = id, n = n } end
    end
    if #low == 0 then return end
    table.sort(low, function(a, b)
        if a.n ~= b.n then return a.n < b.n end
        return a.id < b.id
    end)
    local lines, said = {}, {}
    for i = 1, math.min(#low, SHOWN) do
        local id, n = low[i].id, low[i].n
        local name = ns.Items.Info(id).name or ("item " .. id)
        lines[i] = ("%s (%s): %s"):format(name, n == 0 and "out" or (n .. " left"), from(id, n))
        said[i] = lines[i]
        s.warned[id] = true
    end
    local more = #low - #said
    ns.Print("Stash checked your bags. Restock: " .. table.concat(said, "; ") .. (more > 0 and ("; and %d more."):format(more) or "."))
    card(low, lines)
end

local greeted
ns.On("PLAYER_ENTERING_WORLD", function()
    if greeted then return end
    greeted = true
    C_Timer.After(10, function() ns.Safe(Low.Login) end) -- bags and names settle first
end)

-- Forget the stocks, so warnings start fresh.
function Low.Forget()
    if ns.db then ns.db.lowStock = {} end
    last = nil
end
