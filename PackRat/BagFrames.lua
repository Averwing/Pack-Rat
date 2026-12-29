-- Additions to the game's own bag windows: prices, marks, stars and locks on
-- the slots, a small strip of buttons, and the sort button.
local _, ns = ...
local Items, W = ns.Items, ns.W
local BagFrames = { locking = false }
ns.BagFrames = BagFrames

local COLORS = { quest = { 1, 1, 0.62 }, sell = { 1, 0.82, 0 }, auction = { 0.45, 0.75, 1 }, rep = { 0.45, 1, 0.6 }, disenchant = { 0.8, 0.55, 1 }, give = { 1, 0.9, 0.7 }, use = { 1, 0.65, 0.2 } }
-- Words on the slots: a bar for things to toss and to put on, a small tag for the rest.
local WORDS = { quest = "QUEST", sell = "SELL", auction = "AH", disenchant = "DE", rep = "REP", give = "GIVE", use = "USE" }
local CHECKED = { keep = true, set = true, spare = true } -- a mark in the corner instead of a word
local BARS = { best = "TOSS", drop = "TOSS", equip = "EQUIP", learn = "LEARN", maybe = "EQUIP?", offspec = "OFFSPEC" }
local TIERS = { [0] = "Gray", "White", "Green", "Blue", "Purple" }

local function frames()
    local out = {}
    if ContainerFrameCombinedBags then out[1] = ContainerFrameCombinedBags end
    for i = 1, 13 do
        local f = _G["ContainerFrame" .. i]
        if f then out[#out + 1] = f end
    end
    return out
end
BagFrames.All = frames

-- fn(button, bag, slot, frame) for every slot of the open bags.
local function eachButton(fn)
    for _, f in ipairs(frames()) do
        if f:IsShown() and f.EnumerateValidItems then
            for _, button in f:EnumerateValidItems() do
                local bag, slot = button:GetBagID(), button:GetID()
                if bag and slot then fn(button, bag, slot, f) end
            end
        end
    end
end

---------------------------------------------------------------- slot overlays
local overlays = setmetatable({}, { __mode = "k" }) -- game button -> our overlay
local painting -- while dragging in lock mode: true locks, false unlocks

local function lockGroup(overlay, whole, on)
    local top = overlay:GetTop()
    eachButton(function(button, bag, slot, f)
        local other = overlays[button]
        if other and (whole and bag == overlay.bag
            or not whole and f == overlay.frame and top and other:GetTop() and math.abs(other:GetTop() - top) < 4) then
            ns.Tidy.SetLock(bag, slot, on)
        end
    end)
end

local function overlayMouseDown(self, button)
    local on = button ~= "RightButton" and not ns.Tidy.IsLocked(self.bag, self.slot)
    if IsShiftKeyDown() or IsControlKeyDown() then
        lockGroup(self, IsControlKeyDown(), on)
        return
    end
    painting = on
    ns.Tidy.SetLock(self.bag, self.slot, on)
end

local function overlayEnter(self)
    if painting ~= nil and (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton")) then
        ns.Tidy.SetLock(self.bag, self.slot, painting)
    end
    W.Hint(self, ns.Tidy.IsLocked(self.bag, self.slot) and "Locked" or "Not locked",
        "Click or drag to lock and unlock. Shift: the row. Ctrl: the whole bag.")
end

-- What label() below writes on.
local function addMarks(o)
    o.mark = o:CreateTexture(nil, "ARTWORK")
    o.word = o:CreateFontString(nil, "OVERLAY")
    o.word:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
    o.word:SetPoint("CENTER", o.mark, "CENTER", 0, 0)
    o.edges = {}
    for i, edge in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local t = o:CreateTexture(nil, "ARTWORK")
        t:SetPoint(edge[1])
        t:SetPoint(edge[2])
        if i <= 2 then t:SetHeight(2) else t:SetWidth(2) end
        t:SetColorTexture(1, 0.15, 0.1)
        o.edges[i] = t
    end
end

-- The border of a quest's set, just outside the slot.
local SIDES = { { "TOPLEFT", "TOPRIGHT", -2, 2, 2, 2 }, { "BOTTOMLEFT", "BOTTOMRIGHT", -2, -2, 2, -2 },
    { "TOPLEFT", "BOTTOMLEFT", -2, 2, -2, -2 }, { "TOPRIGHT", "BOTTOMRIGHT", 2, 2, 2, -2 } }
function ns.BagFrames.SetBorder(o, color)
    if not o.set then
        if not color then return end
        o.set = {}
        for i, side in ipairs(SIDES) do
            local t = o:CreateTexture(nil, "OVERLAY")
            t:SetPoint(side[1], side[3], side[4])
            t:SetPoint(side[2], side[5], side[6])
            if i <= 2 then t:SetHeight(2) else t:SetWidth(2) end
            o.set[i] = t
        end
    end
    for _, t in ipairs(o.set) do
        if color then t:SetColorTexture(color[1], color[2], color[3]) end
        t:SetShown(color ~= nil)
    end
end

local function overlayFor(button)
    local o = overlays[button]
    if o then return o end
    o = CreateFrame("Frame", nil, button)
    o:SetAllPoints()
    o:SetFrameLevel(button:GetFrameLevel() + 4)
    o:EnableMouse(false)
    o.value = o:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    o.value:SetPoint("TOPLEFT", 1, -2)
    o.star = o:CreateTexture(nil, "OVERLAY")
    o.star:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1")
    o.star:SetSize(13, 13)
    o.star:SetPoint("TOPRIGHT", -1, -1)
    addMarks(o)
    o.hue = W.Hue(o, "BORDER")
    o.lock = o:CreateTexture(nil, "OVERLAY")
    o.lock:SetPoint("BOTTOMLEFT", 2, 2)
    o.lock:SetColorTexture(0.95, 0.25, 0.2, 1)
    o.tint = o:CreateTexture(nil, "BACKGROUND")
    o.tint:SetAllPoints()
    o:SetScript("OnMouseDown", overlayMouseDown)
    o:SetScript("OnMouseUp", function() painting = nil end)
    o:SetScript("OnEnter", overlayEnter)
    o:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:HookScript("OnClick", function(self, mouse)
        if BagFrames.locking or not W.IsKeepClick(mouse) then return end
        local info = C_Container.GetContainerItemInfo(self:GetBagID(), self:GetID())
        if info and info.itemID then Items.ToggleKeep(info.itemID) end
    end)
    overlays[button] = o
    return o
end

-- A green check mark in the bottom right corner, or the left one when the number
-- of items is there: this stays with you. A red cross: a copy you do not need.
local CHECK, CROSS = "Interface\\RaidFrame\\ReadyCheck-Ready", "Interface\\RaidFrame\\ReadyCheck-NotReady"
local CROSS_ATLAS = "UI-LFG-DeclineMark" -- what the game itself uses
local function placeCheck(check, count)
    check:ClearAllPoints()
    if (count or 1) > 1 then check:SetPoint("BOTTOMLEFT", 1, 1) else check:SetPoint("BOTTOMRIGHT", -1, 1) end
end
local function newCheck(parent)
    local check = parent:CreateTexture(nil, "OVERLAY")
    check:SetTexture(CHECK)
    check:SetSize(15, 15)
    return check
end

-- The mark on a slot. What to keep gets the check mark. Gear to put on gets a
-- green bar along the bottom and a green edge, things to toss the same in red,
-- the first of them the brightest, and recipes to learn in purple. The others get a small word in the bottom
-- right corner, or the left one on a stack. All of it stays clear of the number of items.
-- The slot's own stack number, made smaller on a big stack that shares the bottom
-- line with a word, so both fit side by side; back to its usual size otherwise.
local function fitCount(o, small)
    local b = o.GetParent and o:GetParent()
    if not b then return end
    local name = b.GetName and b:GetName()
    local c = b.Count or b.count or (name and _G[name .. "Count"])
    if not (c and c.GetFont and c.SetFont) then return end
    if not c.packratFont then
        local font, size, flags = c:GetFont()
        if not font then return end
        c.packratFont = { font, size, flags }
    end
    local f = c.packratFont
    local size = small and math.max(8, math.floor(f[2] * 0.72 + 0.5)) or f[2]
    if c.packratSize ~= size then
        c:SetFont(f[1], size, f[3])
        c.packratSize = size
    end
end

local function label(o, kind, place, count)
    local bar, good = BARS[kind], kind == "equip" or kind == "maybe" or kind == "learn"
    local strong = kind == "equip" or kind == "learn" or place == 1
    local keep, many = CHECKED[kind] or false, (count or 1) > 1
    if keep and not o.check then o.check = newCheck(o) end
    if o.check then
        o.check:SetShown(keep)
        local atlas = kind == "spare" and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(CROSS_ATLAS)
        if atlas then o.check:SetAtlas(CROSS_ATLAS)
        else
            o.check:SetTexture(kind == "spare" and CROSS or CHECK)
            o.check:SetTexCoord(0, 1, 0, 1)
        end
        placeCheck(o.check, count)
    end
    o.mark:SetShown(kind ~= nil and not keep)
    o.word:SetText((not kind or keep) and "" or bar or WORDS[kind])
    for i, edge in ipairs(o.edges) do
        edge:SetShown(bar ~= nil)
        edge:SetAlpha(strong and 1 or 0.55)
        if kind == "learn" then edge:SetColorTexture(0.75, 0.45, 1) elseif kind == "offspec" then edge:SetColorTexture(1, 0.55, 0) elseif good then edge:SetColorTexture(0.2, 0.95, 0.3) else edge:SetColorTexture(1, 0.15, 0.1) end
    end
    local big = (count or 1) >= 100
    fitCount(o, big and kind ~= nil and not keep and not bar)
    if not kind or keep then return end
    local color = COLORS[kind]
    o.word:SetFont(STANDARD_TEXT_FONT, big and 7 or (many or kind == "offspec") and 8 or 9, "OUTLINE")
    o.mark:ClearAllPoints()
    if bar then
        o.mark:SetPoint("BOTTOMLEFT", 0, 0)
        o.mark:SetPoint("BOTTOMRIGHT", many and -14 or 0, 0)
        o.mark:SetHeight(11)
        if kind == "learn" then o.mark:SetColorTexture(0.35, 0.12, 0.6, 0.95)
        elseif kind == "offspec" then o.mark:SetColorTexture(0.7, 0.33, 0, 0.95)
        elseif good then o.mark:SetColorTexture(0.04, 0.42, 0.1, strong and 0.95 or 0.7)
        else o.mark:SetColorTexture(0.75, 0.05, 0.03, strong and 0.95 or 0.7) end
        o.word:SetTextColor(1, 1, 1)
    else
        -- The number of items has the right corner and the word the left one; on a
        -- stack of 100 or more the number is made smaller so the two still fit.
        if many then o.mark:SetPoint("BOTTOMLEFT", 1, 1) else o.mark:SetPoint("BOTTOMRIGHT", -1, 1) end
        o.mark:SetSize(#WORDS[kind] * (big and 4.2 or many and 4.8 or 5.5) + (big and 3 or 4), big and 9 or 10)
        o.mark:SetColorTexture(0.05, 0.03, 0.02, 0.85)
        o.word:SetTextColor(color[1], color[2], color[3])
    end
end

-- The same marks on an item shown somewhere else, such as a quest reward.
function ns.BagFrames.Stamp(o, kind, count)
    if not o.mark then addMarks(o) end
    label(o, kind, nil, count)
end

-- The minutes until the Hearthstone can be used again, in the middle of its slot.
local HEARTHSTONE = 6948
local hearths, ticking = {}, nil -- overlays with a Hearthstone in them
local function hearthLeft(bag, slot)
    local start, duration = C_Container.GetContainerItemCooldown(bag, slot)
    if not start or ns.Hidden(start) or ns.Hidden(duration) or start <= 0 or duration <= 2 then return 0 end -- 2: only the pause after any spell
    return math.max(0, start + duration - GetTime())
end
-- The same number on the action bar buttons that hold the Hearthstone.
local ACTION_BARS = { "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton", "MultiBarRightButton",
    "MultiBarLeftButton", "MultiBar5Button", "MultiBar6Button", "MultiBar7Button" }
local onBars, holders = {}, {} -- [button] = our number on it; kept here, never written on the game's button
local function holdsHearthstone(button)
    local slot = button.action
    if type(slot) ~= "number" or ns.Hidden(slot) then return false end
    local kind, id = GetActionInfo(slot)
    if ns.Hidden(kind) or ns.Hidden(id) then return false end
    if kind == "item" then return id == HEARTHSTONE end
    if kind ~= "macro" then return false end
    if id == HEARTHSTONE then return true end
    local _, link = GetMacroItem(id)
    return link ~= nil and link:find("item:" .. HEARTHSTONE .. "%f[%D]") ~= nil
end
local function bagCooldown()
    for bag = 0, 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID == HEARTHSTONE then return bag, slot end
        end
    end
end
local function words(left)
    return left <= 0 and "" or left > 90 and math.ceil(left / 60) .. "m" or math.ceil(left) .. "s"
end
local function hearthTick()
    local busy, on = false, ns.Get("hearthTimer")
    for o in pairs(hearths) do
        local left = on and hearthLeft(o.bag, o.slot) or 0
        o.timer:SetText(words(left))
        busy = busy or left > 0 and o:IsVisible()
    end
    if next(onBars) then
        -- The game can count down on its buttons itself; then ours would sit on top of it.
        local bag, slot = bagCooldown()
        local left = on and bag and GetCVar("countdownForCooldowns") ~= "1" and hearthLeft(bag, slot) or 0
        for button, holder in pairs(onBars) do
            holder.number:SetText(words(left))
            busy = busy or left > 0 and button:IsVisible()
        end
    end
    if busy and not ticking then ticking = C_Timer.NewTicker(1, function() ns.Safe(hearthTick) end)
    elseif not busy and ticking then ticking:Cancel() ticking = nil end
end
local function actionButtons(fn)
    local seen = {}
    local function visit(button)
        if button and not seen[button] then seen[button] = true fn(button) end
    end
    for _, bar in ipairs(ACTION_BARS) do
        for i = 1, 12 do visit(_G[bar .. i]) end
    end
    -- Bar add-ons that build their own buttons.
    local lib = LibStub and LibStub("LibActionButton-1.0", true)
    if lib and lib.GetAllButtons then
        for button in pairs(lib:GetAllButtons()) do
            if button._state_type == "action" then visit(button) end
        end
    end
end
local lookAtBars = ns.Debounce(0.2, function()
    actionButtons(function(button)
        local holder = holders[button]
        if holdsHearthstone(button) then
            if not holder then
                if InCombatLockdown() then return end -- made once the fight is over
                holder = CreateFrame("Frame", nil, button)
                holder:SetAllPoints()
                holder:SetFrameLevel(button:GetFrameLevel() + 5) -- above the cooldown's shade
                holder.number = holder:CreateFontString(nil, "OVERLAY")
                holder.number:SetFont(STANDARD_TEXT_FONT, 15, "OUTLINE")
                holder.number:SetTextColor(1, 0.9, 0.35)
                holder.number:SetPoint("CENTER", 0, 0)
                holders[button] = holder
            end
            onBars[button] = holder
        elseif holder then
            holder.number:SetText("")
            onBars[button] = nil
        end
    end)
    hearthTick()
end)
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED",
    "UPDATE_BONUS_ACTIONBAR", "UPDATE_MACROS", "PLAYER_REGEN_ENABLED" }) do
    ns.On(event, lookAtBars)
end
local function hearth(o, yes)
    if yes and not o.timer then
        o.timer = o:CreateFontString(nil, "OVERLAY")
        o.timer:SetFont(STANDARD_TEXT_FONT, 15, "OUTLINE")
        o.timer:SetTextColor(1, 0.9, 0.35)
        o.timer:SetPoint("CENTER", 0, 0)
    end
    if o.timer and not yes then o.timer:SetText("") end
    hearths[o] = yes or nil
    if yes then hearthTick() end
end
ns.On("BAG_UPDATE_COOLDOWN", function() if next(hearths) or next(onBars) then hearthTick() end end)

local function paint(button, bag, slot, f)
    local o = overlayFor(button)
    o.bag, o.slot, o.frame = bag, slot, f
    local info = C_Container.GetContainerItemInfo(bag, slot)
    local id = info and info.itemID
    local show = id and ns.Get("slotValues")
    local text = ""
    if show and not info.hasNoValue then
        local price = Items.Info(id).price
        if not price then text = "|cff808080...|r"
        elseif price > 0 then text = Items.ShortMoney(price * (ns.Get("slotUnit") and 1 or info.stackCount or 1)) end
    end
    hearth(o, id == HEARTHSTONE)
    o.value:SetText(text)
    local place
    o.kind = nil
    if show then o.kind, place = ns.Cleanup.Mark(bag, slot, info) end
    label(o, o.kind, place, info and info.stackCount)
    -- The game frames quest items itself, in yellow. A bar has its own edge.
    local hue = id and ns.Get("repeatHue") and not BARS[o.kind] and (bag <= (Enum.BagIndex.ReagentBag or 5) and ns.Quests.Kind or ns.Quests.StoredKind)(id)
    o.hue:Set(hue == "repeat" and hue or nil)
    local quest, _, color
    if id then quest, _, color = ns.Quests.Set(id) end
    BagFrames.SetBorder(o, quest and color or nil)
    o.kept = id and Items.IsKept(id) or false
    o.star:SetShown(o.kept)
    local locked = ns.Tidy.IsLocked(bag, slot)
    local size = ns.Get("lockSize")
    o.lock:SetSize(size, size)
    o.lock:SetShown(locked and (ns.Get("lockMarks") or BagFrames.locking))
    o.tint:SetShown(BagFrames.locking)
    o.tint:SetColorTexture(1, locked and 0.2 or 1, locked and 0.2 or 1, locked and 0.35 or 0.06)
    o:EnableMouse(BagFrames.locking)
end

---------------------------------------------------------------- the strip
local strip, valueText, toss, stripBank, stripEye, stripFind

local function valueTip(self)
    local tier = ns.Get("valueTier")
    local total, unknown = ns.Cleanup.BagValue(tier)
    W.Hint(self, "What a vendor pays", TIERS[tier] .. (tier > 0 and " and lower: " or " items: ") .. Items.Money(total),
        unknown > 0 and unknown .. " stacks have no price yet." or "Click: higher quality. Right-click: lower.")
end

-- What the auction house would pay, when that is more than the vendor.
local function auctionNote(entry)
    local info = C_Container.GetContainerItemInfo(entry.bag, entry.slot)
    if not info or info.itemID ~= entry.id or info.isBound or info.quality == 0 then return "" end
    local auction = ns.Prices.Auction(info.hyperlink)
    local vendor = Items.Info(entry.id).price or 0
    return auction and auction > vendor and "|cff999999AH|r " .. Items.ShortMoney(auction * entry.count) .. "   " or ""
end

local function addDrops(list)
    for _, entry in ipairs(list) do
        local item = Items.Info(entry.id)
        local vendor = (item.price or 0) * entry.count
        local _, quest = ns.Quests.Verdict(entry.id)
        GameTooltip:AddDoubleLine(("|T%s:16|t %s%s"):format(item.icon or 134400, item.name or "...",
            entry.count > 1 and " x" .. entry.count or ""),
            entry.done and "|cff999999" .. (quest or "") .. "|r" or auctionNote(entry) .. Items.ShortMoney(vendor), 1, 1, 1, 1, 1, 1)
    end
end

-- What to toss, in two groups. Returns whether there was anything.
local function addToss(limit)
    local done, trash = ns.Cleanup.Toss(limit, true), ns.Cleanup.Toss(limit, false)
    if #done > 0 then
        GameTooltip:AddLine("Quest done, not needed anymore", 0.45, 0.9, 0.45)
        addDrops(done)
    end
    if #trash > 0 then
        if #done > 0 then GameTooltip:AddLine(" ") end
        GameTooltip:AddLine("Trash, cheapest first", 1, 0.45, 0.35)
        addDrops(trash)
    end
    return #done + #trash > 0
end

-- With room in the bags: what to sell, if there is anything.
local function selling()
    if not ns.Cleanup.Room() then return nil end
    local list, total = ns.Cleanup.Sells()
    if #list > 0 then return list, total end
end

local SELL_ROWS = 8
local function dropTip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local list, total = selling()
    if list then
        GameTooltip:AddDoubleLine("What to sell to a vendor", Items.ShortMoney(total), 1, 0.82, 0, 1, 1, 1)
        for i, entry in ipairs(list) do
            if i > SELL_ROWS then GameTooltip:AddLine("and " .. #list - SELL_ROWS .. " more", 0.6, 0.6, 0.6) break end
            local item = Items.Info(entry.id)
            GameTooltip:AddDoubleLine(("|T%s:16|t %s%s"):format(item.icon or 134400, item.name or "...", entry.count > 1 and " x" .. entry.count or ""),
                Items.ShortMoney(entry.pays), 1, 1, 1, 1, 1, 1)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(ns.Cleanup.merchant and "Right-click: sell the first one."
            or ("When only %d slots are free, he says what to toss instead."):format(ns.Get("cleanupFree")), 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
        return
    end
    GameTooltip:AddLine("What to toss")
    if not addToss(5) then GameTooltip:AddLine("Nothing: everything here looks worth keeping.", 1, 1, 1, true)
    else
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(ns.Cleanup.merchant and "Right-click: sell the first one."
            or "Click: pick it up, then drop it outside your bags to destroy it.", 0.6, 0.6, 0.6, true)
    end
    GameTooltip:Show()
end

local function dropClick(self, mouse)
    local list = selling()
    if list and mouse ~= "RightButton" then return end -- nothing to destroy while there is room
    local entry = list and list[1] or ns.Cleanup.Toss(1)[1]
    local info = entry and C_Container.GetContainerItemInfo(entry.bag, entry.slot)
    if not info or info.itemID ~= entry.id then return end
    if mouse ~= "RightButton" then C_Container.PickupContainerItem(entry.bag, entry.slot)
    elseif ns.Cleanup.merchant then C_Container.UseContainerItem(entry.bag, entry.slot) end
end

local function eyeTip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Loot and prices")
    if addToss(4) then GameTooltip:AddLine(" ") end
    local auctions, all, count = ns.Cleanup.Auctions(5)
    if count > 0 then
        GameTooltip:AddDoubleLine("Worth auctioning", Items.ShortMoney(all), 0.4, 0.75, 1, 1, 1, 1)
        for _, entry in ipairs(auctions) do
            local item = Items.Info(entry.id)
            GameTooltip:AddDoubleLine(("|T%s:16|t %s%s"):format(item.icon or 134400, item.name or "...",
                entry.count > 1 and " x" .. entry.count or ""), Items.ShortMoney(entry.value), 1, 1, 1, 1, 1, 1)
        end
        if count > #auctions then GameTooltip:AddLine(("and %d more"):format(count - #auctions), 0.6, 0.6, 0.6) end
    end
    GameTooltip:AddDoubleLine("Gray items", Items.Money((ns.Cleanup.BagValue(0))), 0.6, 0.6, 0.6, 1, 1, 1)
    GameTooltip:AddLine("Click: " .. (ns.Get("slotValues") and "hide" or "show") .. " item values", 0.3, 1, 0.3)
    GameTooltip:AddLine("Right-click: choices", 0.3, 1, 0.3)
    GameTooltip:Show()
end

BagFrames.MARK_MODES = { { "off", "Never" }, { "looting", "While looting with full bags" },
    { "nearlyFull", "When bags are nearly full" }, { "always", "Always" } }

local function eyeMenu(owner)
    local items = { { title = "Price shown" } }
    W.Choices("slotUnit", { { false, "Whole stack" }, { true, "One item" } }, items)
    items[#items + 1] = { title = "Mark items to drop" }
    W.Choices("markMode", BagFrames.MARK_MODES, items)
    items[#items + 1] = { text = "All options", func = ns.OpenOptions }
    W.Menu(owner, items)
end

local function eyeClick(self, mouse)
    if mouse == "RightButton" then eyeMenu(self) return end
    ns.Set("slotValues", not ns.Get("slotValues"))
    eyeTip(self)
end

local function bankTip(self)
    W.Hint(self, "Bank", "Your bank as you last saw it, and the banks of all your characters.",
        "Right-click: options")
end

local function bankClick(_, mouse)
    if mouse == "RightButton" then ns.OpenOptions() else ns.ToggleBank() end
end

local function stripButton(text, width, click, tip)
    local b = W.Button(strip, text, width, function(self, mouse) ns.Safe(click, self, mouse) end)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnEnter", function(self) ns.Safe(tip, self) end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local function buildStrip()
    strip = W.Panel("PackRatBagStrip")
    strip:SetFrameStrata("HIGH")
    -- What to toss now, in words. The whole line can be clicked.
    toss = CreateFrame("Button", nil, strip)
    toss:SetHeight(22)
    toss:SetPoint("TOPLEFT", 4, -2)
    toss.title = W.Text(toss, "label")
    toss.title:SetPoint("LEFT", 2, 0)
    toss.title:SetText("Toss first:")
    toss.icon = toss:CreateTexture(nil, "ARTWORK")
    toss.icon:SetSize(18, 18)
    toss.icon:SetPoint("LEFT", toss.title, "RIGHT", 6, 0)
    toss.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    toss.name = W.Text(toss)
    toss.name:SetPoint("LEFT", toss.icon, "RIGHT", 5, 0)
    toss.why = W.Text(toss, "faint")
    toss.why:SetPoint("LEFT", toss.name, "RIGHT", 7, 0)
    local glow = toss:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()
    glow:SetColorTexture(1, 0.76, 0.36, 0.16)
    toss:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    toss:SetScript("OnEnter", function(self) ns.Safe(dropTip, self) end)
    toss:SetScript("OnLeave", function() GameTooltip:Hide() end)
    toss:SetScript("OnClick", function(self, mouse) ns.Safe(dropClick, self, mouse) end)
    stripBank = stripButton("Bank", 46, bankClick, bankTip)
    stripBank:SetPoint("BOTTOMLEFT", 4, 3)
    stripEye = stripButton("Prices", 52, eyeClick, eyeTip)
    stripEye:SetPoint("LEFT", stripBank, "RIGHT", 2, 0)
    stripFind = stripButton("Find item", 68, function() ns.OpenFind() end,
        function(self) W.Hint(self, "Find an item", "In the bags and banks of all your characters.") end)
    stripFind:SetPoint("BOTTOMRIGHT", -4, 3)
    local value = CreateFrame("Button", nil, strip)
    value:SetSize(74, 21)
    value:SetPoint("RIGHT", stripFind, "LEFT", -6, 0)
    strip.value = value
    value:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    valueText = W.Text(value)
    valueText:SetPoint("RIGHT")
    value:SetScript("OnClick", function(self, mouse)
        ns.Set("valueTier", math.max(0, math.min(4, ns.Get("valueTier") + (mouse == "RightButton" and -1 or 1))))
        ns.Safe(valueTip, self)
    end)
    value:SetScript("OnEnter", function(self) ns.Safe(valueTip, self) end)
    value:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- The two buttons in the empty corner left of the game's search box, under the
-- round picture. Only the combined bag has room there. While one of the old
-- addons is on, it has its own button there and we stay out of its way.
local BUTTON, ROW_Y = 23, -37
local rowBank, rowEye

local function rowButton(art, x, click, tip, bag)
    local b = CreateFrame("Button", nil, bag)
    b:SetSize(BUTTON, BUTTON)
    b.icon = W.Put(b, art, "ARTWORK", BUTTON)
    b.icon:SetPoint("CENTER")
    local glow = W.Put(b, art, "HIGHLIGHT", BUTTON)
    glow:SetPoint("CENTER")
    glow:SetBlendMode("ADD")
    glow:SetAlpha(0.4)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetFrameLevel(bag:GetFrameLevel() + 100)
    b:SetPoint("TOPLEFT", bag, "TOPLEFT", x, ROW_Y)
    b:SetScript("OnClick", function(self, mouse) ns.Safe(click, self, mouse) end)
    b:SetScript("OnEnter", function(self) ns.Safe(tip, self) end)
    return b
end

-- Returns true when the buttons are beside the search box.
local function placeRow()
    local box, bag = BagItemSearchBox, ContainerFrameCombinedBags
    local fits = box and bag and bag:IsShown() and box:GetParent() == bag
    local show = fits and ns.Get("searchButtons") and not C_AddOns.IsAddOnLoaded("ForeverBank")
        and not C_AddOns.IsAddOnLoaded("LootPocket") or false
    if show and not rowBank then
        rowBank = rowButton("vault", 11, bankClick, bankTip, bag)
        rowEye = rowButton("price", 11 + BUTTON + 2, eyeClick, eyeTip, bag)
    end
    if rowBank then
        rowBank:SetShown(show)
        rowEye:SetShown(show)
        rowEye.icon:SetDesaturated(not ns.Get("slotValues"))
    end
    return show
end

-- Above the backpack, or above the highest bag stacked on top of it.
local function placeStrip()
    local inRow = placeRow()
    local host = ContainerFrameCombinedBags and ContainerFrameCombinedBags:IsShown() and ContainerFrameCombinedBags
        or ContainerFrame1 and ContainerFrame1:IsShown() and ContainerFrame1 or nil
    if not host or not ns.Get("slotStrip") then
        if strip then strip:Hide() end
        return
    end
    if not strip then buildStrip() end
    local top = host
    for _, f in ipairs(frames()) do
        if f:IsShown() and f:GetTop() and top:GetTop() and f:GetTop() > top:GetTop()
            and math.abs((f:GetRight() or 0) - (host:GetRight() or 0)) < 20 then top = f end
    end
    -- One line as wide as the bag. With the bank and prices buttons in it, or a
    -- narrow bag, two lines.
    local wide = inRow and host:GetWidth() * host:GetEffectiveScale() / strip:GetEffectiveScale() or 0
    local one = wide >= 380
    stripBank:SetShown(not inRow)
    stripEye:SetShown(not inRow)
    strip:SetSize(one and wide - 8 or 280, one and 26 or 48)
    toss:SetWidth(one and wide - 8 - 160 or 272)
    strip:ClearAllPoints()
    strip:SetPoint("BOTTOMRIGHT", top, "TOPRIGHT", one and -4 or 0, 9)
    strip:Show()
    local list, together = selling()
    local best = list and list[1] or ns.Cleanup.Toss(1)[1]
    toss.title:SetText(list and "Sell:" or "Toss first:")
    toss.icon:SetShown(best ~= nil)
    if best then
        local item = Items.Info(best.id)
        toss.icon:SetTexture(item.icon)
        toss.name:SetText((item.name or "...") .. (best.count > 1 and " x" .. best.count or ""))
        toss.why:SetText(list and (#list > 1 and "+" .. #list - 1 .. " more, " or "") .. Items.ShortMoney(together) .. (#list > 1 and " in all" or "") or best.done and "quest done" or "worth " .. Items.ShortMoney(best.value))
        toss.name:SetTextColor(Items.Color(item.quality))
    else
        toss.name:SetText("nothing right now")
        toss.name:SetTextColor(0.71, 0.61, 0.48)
        toss.why:SetText("")
    end
    -- A long name is cut short, so the reason after it always fits.
    toss.name:SetWidth(0)
    local room = toss:GetWidth() - toss.title:GetStringWidth() - toss.why:GetStringWidth() - 42
    if toss.name:GetStringWidth() > room then toss.name:SetWidth(math.max(40, room)) end
    local tier = ns.Get("valueTier")
    local total, unknown = ns.Cleanup.BagValue(tier)
    local r, g, b = Items.Color(tier)
    valueText:SetText((tier == 0 and "Junk: " or TIERS[tier] .. ": ") .. Items.ShortMoney(total) .. (unknown > 0 and " ?" or ""))
    valueText:SetTextColor(r, g, b)
end

---------------------------------------------------------------- lock mode
local panel
local function buildLockPanel()
    panel = W.Panel("PackRatLockPanel")
    panel:SetSize(240, 118)
    panel:SetFrameStrata("DIALOG")
    W.Movable(panel, panel, "locks", { "CENTER", UIParent, "CENTER", 0, 120 })
    panel:Place()
    local title = W.Text(panel, "head")
    title:SetPoint("TOPLEFT", 10, -10)
    title:SetText("Lock bag slots")
    panel.count = W.Text(panel, "faint")
    panel.count:SetPoint("TOPRIGHT", -10, -12)
    local help = W.Text(panel)
    help:SetWordWrap(true)
    help:SetPoint("TOPLEFT", 10, -30)
    help:SetWidth(222)
    help:SetText("Click or drag over slots. Shift: a row. Ctrl: a bag. Sorting leaves locked slots alone.")
    local done = W.Button(panel, "Done", 60, function() BagFrames.SetLocking(false) end)
    done:SetPoint("BOTTOMRIGHT", -8, 8)
    local sort = W.Button(panel, "Sort", 60, function() BagFrames.SetLocking(false) ns.Tidy.Start() end)
    sort:SetPoint("RIGHT", done, "LEFT", -4, 0)
    local pet = ns.Mascot.Stand(panel)
    pet:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", -14, 0)
    pet:Say("lock", "What's locked stays put. Even I won't touch it.")
    local clear = W.Button(panel, "Unlock all", 80, function() BagFrames.AskUnlock() end)
    clear:SetPoint("BOTTOMLEFT", 8, 8)
end

function BagFrames.AskUnlock()
    local n = ns.Tidy.CountLocks()
    if n == 0 then ns.Print("no slots are locked.") return end
    W.Ask("Unlock all " .. n .. " locked slots on this character?", ns.Tidy.ClearLocks)
end

function BagFrames.SetLocking(on)
    if on and InCombatLockdown() then ns.Print("slots can be locked after combat.") return end
    BagFrames.locking = on
    painting = nil
    if on then
        if OpenAllBags then OpenAllBags() end
        if not panel then buildLockPanel() end
    end
    if panel then panel:SetShown(on) end
    BagFrames.Refresh()
end
ns.On("PLAYER_REGEN_DISABLED", function() if BagFrames.locking then BagFrames.SetLocking(false) end end)
ns.Command("lock", "lock bag slots so sorting leaves them alone", function() BagFrames.SetLocking(not BagFrames.locking) end)

---------------------------------------------------------------- the sort button
-- Left click sorts around locked slots, right click locks slots. The game's
-- own handler still runs when nothing is locked. If another addon takes the
-- button after us, it keeps it.
local broomTaken
local function takeBroom()
    local broom = BagItemAutoSortButton
    if broomTaken or not broom or not ns.Get("broom") then return end
    broomTaken = true
    local original = broom:GetScript("OnClick")
    broom:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    broom:SetScript("OnClick", function(self, mouse, ...)
        if ns.Get("broom") then
            if mouse == "RightButton" then BagFrames.SetLocking(not BagFrames.locking) return end
            if ns.Tidy.Running() or ns.Tidy.CountLocks() > 0 or ns.Get("sortCheapFirst") or ns.Get("sortQuests") then ns.Tidy.Start() return end
        elseif mouse == "RightButton" then return end
        if original then original(self, mouse, ...) end
    end)
    broom:HookScript("OnEnter", function()
        if not ns.Get("broom") then return end
        GameTooltip:AddLine("Right-click: lock slots", 0.85, 0.64, 0.25)
        GameTooltip:Show()
    end)
end

-- Light blue frames for repeatable quests, and the check mark, in the game's bank window.
local bankHues, bankChecks = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })
-- What a thing in the bank is marked with.
local function bankMark(id, link, bag, slot)
    local recipe = ns.Recipes.Of(id, link)
    local book = not Items.IsKept(id) and ns.Quests.BookState(id, true)
    local progress = ns.Quests.Progress(id)
    return book and (book == "need" and "keep" or "spare")
        or recipe and (recipe.state == "learn" and "learn" or (recipe.state == "later" or recipe.state == "alt") and "keep")
        or progress and (progress == "quest" and "quest" or "keep")
        or ns.Quests.Reputation(id) and "rep"
        or ns.Cleanup.KeepWord(id, bag, slot) and "keep"
        or ns.Cleanup.UseWord(id) and "use"
        or ns.Cleanup.Useless(id) and "spare" or nil
end
local function paintBank()
    local panel = BankFrame and BankFrame.BankPanel
    if not (panel and panel.EnumerateValidItems and panel:IsVisible()) or ns.Holding() then return end
    local buttons = {}
    for button in panel:EnumerateValidItems() do buttons[#buttons + 1] = button end
    for _, button in ipairs(buttons) do
        ns.Breathe()
        local bag, slot = button.GetBankTabID and button:GetBankTabID(), button.GetContainerSlotID and button:GetContainerSlotID()
        local info = bag and slot and C_Container.GetContainerItemInfo(bag, slot)
        local mark = info and info.itemID and bankMark(info.itemID, info.hyperlink, bag, slot)
        if mark and not bankChecks[button] then
            local holder = CreateFrame("Frame", nil, button)
            holder:SetAllPoints()
            holder:SetFrameLevel(button:GetFrameLevel() + 4)
            holder:EnableMouse(false)
            addMarks(holder)
            bankChecks[button] = holder
        end
        if bankChecks[button] then label(bankChecks[button], mark, nil, info and info.stackCount) end
        local kind = info and info.itemID and ns.Get("repeatHue") and ns.Quests.StoredKind(info.itemID)
        if kind == "repeat" or bankHues[button] then
            if not bankHues[button] then
                local holder = CreateFrame("Frame", nil, button)
                holder:SetAllPoints()
                holder:EnableMouse(false)
                bankHues[button] = W.Hue(holder, "BORDER")
            end
            bankHues[button]:Set(kind == "repeat" and kind or nil)
        end
    end
    for _, holder in pairs(bankChecks) do holder:SetAlpha(1) end
end
local paintBankSoon = ns.Debounce(0.05, function() ns.Slowly("bankpaint", paintBank) end)
for _, event in ipairs({ "PACKRAT_STORAGE", "PACKRAT_QUESTS", "PACKRAT_SETTING", "PACKRAT_KEEP", "GET_ITEM_INFO_RECEIVED", "QUEST_ACCEPTED", "QUEST_TURNED_IN",
    "SKILL_LINES_CHANGED", "NEW_RECIPE_LEARNED" }) do ns.On(event, paintBankSoon) end
local bankHooked
ns.On("PACKRAT_BANK", function()
    local panel = BankFrame and BankFrame.BankPanel
    if panel and not bankHooked then
        bankHooked = true
        for _, name in ipairs({ "GenerateItemSlotsForSelectedTab", "RefreshAllItemsForSelectedTab" }) do
            if panel[name] then hooksecurefunc(panel, name, paintBankSoon) end
        end
    end
    paintBankSoon()
end)

-- The same marks on the game's guild bank window. Officers and the guild leader
-- see what the guild should do with each item; everyone else what is of use to
-- themselves: recipes to learn, gear to put on, reputation, and what a quest in the log needs.
local GROUP_MARKS = { crate = "keep", keep = "keep", trash = "drop", sell = "auction", disenchant = "disenchant", give = "give" }
local guildSlots = setmetatable({}, { __mode = "k" }) -- game button -> our overlay
local guildGlows = setmetatable({}, { __mode = "k" }) -- and the glow around what Stash spotted for you
local function forMe(id, link)
    local up = ns.Upgrades.Of({ itemID = id, hyperlink = link })
    if up and not up.guess and not up.later and not up.off and up.kind == "equip" then return "equip", up end
    if ns.Quests.ready and ns.Quests.InLog(id) then return "keep" end
    if ns.Quests.Reputation(id) then return "rep" end
end
local function paintGuild()
    local bank = GuildBankFrame
    if not ns.db or not bank or not bank:IsVisible() or bank.mode ~= "bank" or not bank.Columns then return end
    local tab, show, officer = GetCurrentGuildBankTab(), ns.Get("guildMarks"), ns.GuildTools.Allowed()
    for slot = 1, 98 do
        local column = bank.Columns[math.ceil(slot / 14)]
        local button = column and column.Buttons and column.Buttons[(slot - 1) % 14 + 1]
        if button then
            local link = show and GetGuildBankItemLink(tab, slot)
            local id, kind, count, filtered = link and Items.IDFromLink(link), nil, nil, nil
            if id then
                local _
                _, count, _, filtered = GetGuildBankItemInfo(tab, slot)
                local recipe = ns.Recipes.Of(id, link)
                if recipe and recipe.state == "learn" then kind = "learn"
                elseif officer then
                    local verdict = ns.GuildTools.Verdict(link:match("item:[%-%d:]+"))
                    kind = verdict and GROUP_MARKS[verdict[1]]
                else
                    kind = forMe(id, link)
                    if kind == "keep" and ns.Get("questWord") then kind = ns.Quests.Progress(id) == "quest" and "quest" or nil end
                end
            end
            local o = guildSlots[button]
            if kind and not o then
                o = CreateFrame("Frame", nil, button)
                o:SetAllPoints()
                o:SetFrameLevel(button:GetFrameLevel() + 4)
                o:EnableMouse(false)
                addMarks(o)
                guildSlots[button] = o
            end
            if o then
                o.id, o.link = id, link or nil
                label(o, kind, nil, count)
                o:SetAlpha(filtered and 0.25 or 1)
            end
            local spot = id and ns.Spotted and ns.Spotted.Is(id, "guild")
            if spot and not guildGlows[button] then guildGlows[button] = W.Glow(button) end
            if guildGlows[button] then guildGlows[button]:SetShown(spot ~= nil and spot ~= false and not filtered) end
        end
    end
end
local paintGuildSoon = ns.Debounce(0.05, paintGuild)
for _, event in ipairs({ "PACKRAT_SPOTTED", "PACKRAT_SETTING", "PACKRAT_QUESTS", "PACKRAT_GEAR", "GET_ITEM_INFO_RECEIVED", "GUILDBANKBAGSLOTS_CHANGED", "QUEST_ACCEPTED",
    "QUEST_TURNED_IN", "UPDATE_FACTION", "INVENTORY_SEARCH_UPDATE", "PLAYER_GUILD_UPDATE", "SKILL_LINES_CHANGED", "NEW_RECIPE_LEARNED" }) do ns.On(event, paintGuildSoon) end
local guildHooked
ns.On("PACKRAT_GUILD", function()
    if GuildBankFrame and GuildBankFrame.Update and not guildHooked then
        guildHooked = true
        hooksecurefunc(GuildBankFrame, "Update", paintGuildSoon)
    end
    paintGuildSoon()
end)

-- The marks of your bags on a slot of Pack Rat's own window. item: nil to clear it.
local windowMarks = setmetatable({}, { __mode = "k" })
function BagFrames.MarkWindow(button, item, bag, slot)
    local kind
    if item and ns.Get("slotValues") then
        local fine, mark = pcall(bankMark, item.id, item.link, bag, slot)
        kind = fine and mark or nil
        if not kind and item.link and ns.Upgrades.Of({ itemID = item.id, hyperlink = item.link }) then
            local up = ns.Upgrades.Of({ itemID = item.id, hyperlink = item.link })
            kind = not up.guess and not up.later and not up.off and up.kind == "equip" and "equip" or nil
        end
    end
    local o = windowMarks[button]
    if kind and not o then
        o = CreateFrame("Frame", nil, button)
        o:SetAllPoints()
        o:SetFrameLevel(button:GetFrameLevel() + 4)
        o:EnableMouse(false)
        addMarks(o)
        windowMarks[button] = o
    end
    if o then label(o, kind, nil, item and item.count) end
end

-- Why a slot of the guild bank window is marked, as rows for the tooltip; nil for
-- any other tooltip.
local GROUP_WORDS = { crate = { "A crate for the guild", "keep" }, keep = { "Keep for the guild", "keep" }, trash = { "Trash", "go" }, sell = { "Sell it for the guild", "auction" },
    disenchant = { "Disenchant it", "hint" }, give = { "Give it away", "hint" }, look = { "Decide yourself", "hint" } }
function BagFrames.GuildAdvice(tip, id)
    local button = tip.GetOwner and tip:GetOwner()
    if not button or not ns.Get("guildMarks") or not ns.Guild.IsOpen() then return nil end
    local column = button.GetParent and button:GetParent()
    local ours = false
    for _, c in ipairs(GuildBankFrame and GuildBankFrame.Columns or {}) do ours = ours or c == column end
    if not ours then return nil end
    local link = GetGuildBankItemLink(GetCurrentGuildBankTab(), button:GetID())
    if not link or Items.IDFromLink(link) ~= id then return nil end
    local rows = {}
    local verdict = ns.GuildTools.Verdict(link:match("item:[%-%d:]+"))
    local words = verdict and GROUP_WORDS[verdict[1]]
    if words then rows[1] = { words[1], verdict[2], words[2] } end
    local kind, up = forMe(id, link)
    local more = kind == "equip" and ns.Upgrades.Text(up, link)
        or kind == "rep" and ns.Quests.ReputationText(ns.Quests.Reputation(id), select(1, ns.Storage.Mine(id)) + select(2, ns.Storage.Mine(id)))
        or kind == "keep" and { { "You need it", "for a quest in your log", "keep" } } or {}
    for _, row in ipairs(more) do rows[#rows + 1] = row end
    for _, row in ipairs(ns.Quests.GuildCrate(id) or {}) do rows[#rows + 1] = row end
    for _, row in ipairs(ns.Recipes.Text(ns.Recipes.Of(id, link)) or {}) do rows[#rows + 1] = row end
    return rows
end

-- The tabs on the side of the bank window are only called "Page 1" and "Page 2".
-- They get the name and the picture of what is on the page.
local REAGENT_ICON = "Interface\\Icons\\INV_Fabric_Silk_01"
local function pageName(number)
    local panel = BankFrame.BankPanel
    local size = panel.GetMaximumTotalSlotsPerPage and panel:GetMaximumTotalSlotsPerPage()
    if not size then return nil end
    local place, reagents, others, pages = 0, 0, 0, 1
    for _, bag in ipairs(Items.BankContainers()) do
        for slot = 1, Items.Slots(bag) do
            place = place + 1
            pages = math.ceil(place / size)
            local info = pages == number and C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then
                if ns.Tidy.IsReagent(info.itemID) then reagents = reagents + 1 else others = others + 1 end
            end
        end
    end
    if number > 1 and reagents > others then return "Reagents", true end
    return pages > 1 and number > 1 and "Main bank, page " .. number or "Main bank", false
end
local tabHooked = setmetatable({}, { __mode = "k" })
local function namePages()
    local pool = BankFrame and BankFrame.bankPageTabPool
    if not (pool and pool.EnumerateActive) or not ns.Get("bankPages") then return end
    for tab in pool:EnumerateActive() do
        if tab.pageNumber and tab.bankType == (Enum.BankType and Enum.BankType.Character) then
            local _, reagents = pageName(tab.pageNumber)
            if reagents and tab.Icon then tab.Icon:SetTexture(REAGENT_ICON) end
        end
        if not tabHooked[tab] then
            tabHooked[tab] = true
            tab:HookScript("OnEnter", function(self)
                if not ns.Get("bankPages") or not self.pageNumber or self.bankType ~= (Enum.BankType and Enum.BankType.Character) then return end
                local name = pageName(self.pageNumber)
                if name and GameTooltip:IsOwned(self) then GameTooltip:SetText(name) GameTooltip:Show() end
            end)
        end
    end
end
local namePagesSoon = ns.Debounce(0.1, namePages)
ns.On("PACKRAT_STORAGE", function() if ns.Storage.bankOpen then namePagesSoon() end end)
local pagesHooked
ns.On("PACKRAT_BANK", function(isOpen)
    if isOpen and BankFrame and BankFrame.RefreshPageTabs and not pagesHooked then
        pagesHooked = true
        hooksecurefunc(BankFrame, "RefreshPageTabs", function() ns.Safe(namePages) end)
    end
    if isOpen then namePagesSoon() end
end)

-- The sort button in the bank window, for your own bank (not the account's).
local bankTaken
local function takeBankSort()
    local panel = BankFrame and BankFrame.BankPanel
    local button = panel and panel.AutoSortButton
    if bankTaken or not button then return end
    bankTaken = true
    local original = button:GetScript("OnClick")
    button:SetScript("OnClick", function(self, ...)
        local kind = BankFrame.GetActiveBankType and BankFrame:GetActiveBankType()
        local own = not Enum.BankType or kind == nil or kind == Enum.BankType.Character
        if own and (ns.Tidy.Running() or ns.Get("sortQuests") or ns.Get("sortReagents") or ns.Get("sortCheapFirst")) then ns.Tidy.Start(nil, true) return end
        if original then original(self, ...) end
    end)
end
ns.On("PACKRAT_BANK", takeBankSort)

---------------------------------------------------------------- keeping up
-- What the search box greys out, our marks and prices grey out with it. Only
-- their strength changes, so nothing blinks while you type.
local function dimSearched()
    eachButton(function(button, bag, slot)
        local o = overlays[button]
        if o then
            local info = C_Container.GetContainerItemInfo(bag, slot)
            o:SetAlpha(info and info.isFiltered and 0.25 or 1)
        end
    end)
end
ns.On("INVENTORY_SEARCH_UPDATE", function() if ns.db and not ns.Holding() then dimSearched() end end)

local function refresh()
    if not ns.db or ns.Holding() then return end
    eachButton(paint)
    for _, o in pairs(overlays) do o:SetAlpha(1) end
    dimSearched()
    placeStrip()
    if panel and BagFrames.locking then panel.count:SetText(ns.Tidy.CountLocks() .. " locked") end
end
local soon = ns.Debounce(0.05, refresh)
BagFrames.Refresh = soon

-- The marks step aside while the items under them are moving.
ns.On("PACKRAT_SORTING", function(on)
    if on then
        for _, list in ipairs({ overlays, bankChecks, bankHues }) do
            for _, o in pairs(list) do if o.SetAlpha then o:SetAlpha(0) else o:Set(nil) end end
        end
    else
        soon()
        paintBankSoon()
    end
end)

local hooked = {}
local function hook()
    for _, f in ipairs(frames()) do
        if not hooked[f] then
            hooked[f] = true
            f:HookScript("OnShow", soon)
            f:HookScript("OnHide", soon)
            if f.UpdateItems then hooksecurefunc(f, "UpdateItems", soon) end
            if f.UpdateSearchBox then hooksecurefunc(f, "UpdateSearchBox", function() ns.Safe(placeRow) end) end
        end
    end
end

ns.On("PLAYER_LOGIN", function()
    hook()
    takeBroom()
    if UpdateContainerFrameAnchors then hooksecurefunc("UpdateContainerFrameAnchors", soon) end
end)
ns.On("PLAYER_ENTERING_WORLD", function() hook() soon() end) -- some bag frames are made late
for _, event in ipairs({ "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED", "PACKRAT_SETTING", "PACKRAT_KEEP",
    "PACKRAT_LOCKS", "PACKRAT_QUESTS", "PACKRAT_LOOTING", "PACKRAT_STORAGE", "PACKRAT_GEAR", "SKILL_LINES_CHANGED", "NEW_RECIPE_LEARNED", "EQUIPMENT_SETS_CHANGED", "UPDATE_FACTION" }) do ns.On(event, soon) end
ns.On("PACKRAT_SETTING", function(key) if key == "broom" then takeBroom() end end)

---------------------------------------------------------------- commands
ns.Command("prices", "show or hide prices and marks on your bag slots", function()
    ns.Set("slotValues", not ns.Get("slotValues"))
    ns.Print("prices on bag slots are " .. (ns.Get("slotValues") and "on." or "off."))
end)
ns.Command("drop", "list what to toss first", function()
    local list = ns.Cleanup.Toss(5)
    if #list == 0 then ns.Print("nothing in your bags looks worth dropping.") return end
    ns.Print("toss these first:")
    for i, entry in ipairs(list) do
        local info = C_Container.GetContainerItemInfo(entry.bag, entry.slot)
        print(("  %d. %s%s - %s"):format(i, info and info.hyperlink or Items.Info(entry.id).name or "?",
            entry.count > 1 and " x" .. entry.count or "", entry.done and "quest done" or Items.ShortMoney(entry.value)))
    end
end)
ns.Command("auction", "list what is worth taking to the auction house", function()
    if not ns.Prices.HasAuctions() then ns.Print("I don't know any auction prices yet. Open the auction house and click Scan beside Stash.") return end
    local list, total, count = ns.Cleanup.Auctions(10)
    if count == 0 then ns.Print("nothing in your bags is worth auctioning at the last prices seen.") return end
    ns.Print("worth auctioning, about " .. Items.ShortMoney(total) .. " after the cut:")
    for i, entry in ipairs(list) do
        local info = C_Container.GetContainerItemInfo(entry.bag, entry.slot)
        print(("  %d. %s%s - %s, %s more than a vendor"):format(i, info and info.hyperlink or Items.Info(entry.id).name or "?",
            entry.count > 1 and " x" .. entry.count or "", Items.ShortMoney(entry.value), Items.ShortMoney(entry.gain)))
    end
end)
