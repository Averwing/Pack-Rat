-- Bars with Need / Greed / Pass buttons for the open loot rolls.
local _, ns = ...
local Items, W = ns.Items, ns.W
local WIDTH, HEIGHT, GAP = 340, 54, 6
local CHOICES = { { 1, "need" }, { 2, "greed" }, { 3, "disenchant" }, { 4, "transmog" }, { 0, "pass" } }

local anchor, handle
local bars = {}

local function addPicks(picks, choice)
    for _, player in ipairs(picks[choice] or {}) do
        GameTooltip:AddDoubleLine(ns.Rolls.Name(player.name, player.class), player.roll or "", 1, 1, 1, 1, 1, 1)
    end
end

-- Everybody's picks, under the item's own tooltip.
local function allPicks(roll)
    local picks = ns.Rolls.Picks(roll.players)
    for _, choice in ipairs({ "Need", "Greed", "Disenchant", "Transmog", "Pass", "waiting" }) do
        if picks[choice] and #picks[choice] > 0 then
            GameTooltip:AddLine(choice == "waiting" and "Still picking" or choice)
            addPicks(picks, choice)
        end
    end
end

local function buttonTip(b, bar)
    local roll = bar.roll
    if not roll then return end
    local choice = ns.Rolls.TYPE_NAME[b.type]
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:AddLine(choice)
    if not roll.can[b.type] then
        local why = roll.why[b.type] and _G["LOOT_ROLL_INELIGIBLE_REASON" .. roll.why[b.type]]
        GameTooltip:AddLine(why or "Not possible for this item.", 1, 0.3, 0.3, true)
    end
    addPicks(ns.Rolls.Picks(roll.players), choice)
    GameTooltip:Show()
end

local function handleMenu(owner)
    W.Menu(owner, {
        { title = "Loot rolls" },
        { text = "Move...", func = function() W.MoveMode(true) end },
        { text = "Use the game's own roll window instead", func = function()
            ns.Set("rollBars", false)
            ns.Print("roll bars are off. Turn them on again in the options, under Rolls.")
        end },
    })
end

local function pick(b, bar)
    local roll = bar.roll
    if not roll then return end
    local question = b.type == 1 and not roll.preview and ns.QuestReward.NeedCheck(roll.link)
    if question then
        local id = roll.id
        W.Ask(question, function() ns.Rolls.Choose(id, 1) end)
        return
    end
    ns.Rolls.Choose(roll.id, b.type)
end

-- What to pick: a picture, with how many picked it in its corner.
local function makeChoice(bar, choice)
    local b = CreateFrame("Button", nil, bar)
    b:SetSize(28, 28)
    b.type = choice[1]
    b.light = W.RollArt(b, "light", "BACKGROUND", 46)
    b.light:SetPoint("CENTER")
    b.art = W.RollArt(b, choice[2], "ARTWORK", 27)
    b.art:SetPoint("CENTER")
    local glow = W.RollArt(b, "light", "HIGHLIGHT", 42)
    glow:SetPoint("CENTER")
    glow:SetVertexColor(1, 0.85, 0.5)
    glow:SetAlpha(0.45)
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    b.count:SetPoint("BOTTOMRIGHT", 3, -2)
    b:SetMotionScriptsWhileDisabled(true)
    b:SetScript("OnClick", function(self) ns.Safe(pick, self, bar) end)
    b:SetScript("OnEnter", function(self) ns.Safe(buttonTip, self, bar) end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local function makeBar(i)
    local bar = CreateFrame("Frame", nil, anchor)
    bar:SetSize(WIDTH, HEIGHT)
    bar:SetPoint("TOPLEFT", 0, -(i - 1) * (HEIGHT + GAP) - 18)
    W.Sheet(bar)
    -- The item's color, soft from the left.
    bar.tint = W.RollArt(bar, "fade", "BORDER", 230, HEIGHT - 4)
    bar.tint:SetPoint("TOPLEFT", 2, -2)
    -- Drag any bar to move them all.
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() anchor.DragAlong() end)
    bar:SetScript("OnMouseUp", function(self, button) if button == "RightButton" then ns.Safe(handleMenu, self) end end)
    bar.item = W.Icon(bar, 42)
    bar.item:SetPoint("TOPLEFT", 5, -5)
    bar.item:SetScript("OnEnter", function(self)
        local roll = bar.roll
        if not roll then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        if roll.preview then GameTooltip:AddLine(roll.name)
        elseif roll.open then GameTooltip:SetLootRollItem(roll.id)
        else GameTooltip:SetHyperlink(roll.link) end
        allPicks(roll)
        GameTooltip:Show()
    end)
    bar.item:SetScript("OnClick", function() W.TryLink(bar.roll and bar.roll.link) end)
    bar.time = W.Text(bar, "faint")
    bar.time:SetPoint("TOPRIGHT", -8, -8)
    bar.name = W.Text(bar, "big")
    bar.name:SetPoint("TOPLEFT", 55, -7)
    bar.name:SetPoint("RIGHT", bar, "RIGHT", -40, 0)
    bar.buttons = {}
    for _, choice in ipairs(CHOICES) do bar.buttons[#bar.buttons + 1] = makeChoice(bar, choice) end
    bar.crown = W.RollArt(bar, "crown", "ARTWORK", 24)
    bar.crown:SetPoint("BOTTOMRIGHT", -9, 8)
    bar.status = W.Text(bar)
    bar.timer = CreateFrame("StatusBar", nil, bar)
    bar.timer:SetPoint("BOTTOMLEFT", 2, 2)
    bar.timer:SetPoint("BOTTOMRIGHT", -2, 2)
    bar.timer:SetHeight(3)
    bar.timer:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bars[i] = bar
    return bar
end

-- The game's own roll windows, made invisible while a bar covers the roll.
local function coverGameWindows()
    for i = 1, 4 do
        local f = _G["GroupLootFrame" .. i]
        if f then
            local covered = false
            for _, roll in ipairs(ns.Rolls.active) do covered = covered or roll.id == f.rollID end
            covered = covered and ns.Get("rollBars") or false
            if covered or f.packRatCovered then
                f.packRatCovered = covered
                f:SetAlpha(covered and 0 or 1)
                f:EnableMouse(not covered)
                for _, child in ipairs({ f:GetChildren() }) do
                    if child:IsObjectType("Button") then child:EnableMouse(not covered) end
                end
            end
        end
    end
end

local function tick()
    ns.Rolls.Expire()
    local now = GetTime()
    for _, bar in ipairs(bars) do
        if bar:IsShown() and bar.roll then
            local left = bar.roll.result and 0 or math.max(0, bar.roll.ends - now)
            local hurry = left <= 10 and bar.roll.open
            bar.timer:SetValue(left / bar.roll.duration)
            if hurry then bar.timer:SetStatusBarColor(1, 0.3, 0.2) else bar.timer:SetStatusBarColor(unpack(bar.color)) end
            bar.time:SetText(left > 0 and bar.roll.duration < 3600 and ("%s%ds"):format(hurry and "|cffff6655" or "", left) or "")
        end
    end
end

local function draw()
    local active, some = {}, #ns.Rolls.active > 0
    for _, roll in ipairs(ns.Rolls.active) do
        if roll.preview or ns.Get("rollBars") then active[#active + 1] = roll end
    end
    for i, roll in ipairs(active) do
        local bar = bars[i] or makeBar(i)
        bar.roll = roll
        bar.item:SetItem(roll.icon, roll.count, roll.quality)
        ns.QuestReward.StampRoll(bar.item, not roll.preview and roll.link or nil)
        bar.name:SetText(roll.name)
        bar.color = { W.Readable(Items.Color(roll.quality)) }
        bar.name:SetTextColor(unpack(bar.color))
        bar.tint:SetVertexColor(unpack(bar.color))
        bar.tint:SetAlpha(0.3)
        bar.timer:SetMinMaxValues(0, 1)
        local picks = ns.Rolls.Picks(roll.players)
        local mine = roll.sent or roll.choice
        local x = -8
        for n = #bar.buttons, 1, -1 do -- from the right: Pass is always in the same place
            local b = bar.buttons[n]
            local can = roll.can[b.type]
            -- Need, Greed and Pass always show; the rest only when offered.
            local show = roll.open and (can or b.type == 1 or b.type == 2)
            b:SetShown(show and true or false)
            if show then
                local this = mine == ns.Rolls.TYPE_NAME[b.type]
                local count = #(picks[ns.Rolls.TYPE_NAME[b.type]] or {})
                b.count:SetText(count > 0 and count or "")
                b:SetEnabled(can and true or false)
                b.art:SetDesaturated(not can)
                b:SetAlpha(not can and 0.3 or mine and not this and 0.45 or 1)
                b.light:SetVertexColor(1, 0.8, 0.35)
                b.light:SetShown(this)
                b:ClearAllPoints()
                b:SetPoint("BOTTOMRIGHT", x, 7)
                x = x - 34
            end
        end
        local status
        if roll.result then
            status = ns.Rolls.Mine(roll.result) and "|cffffd24dYou won!|r" or roll.result.winner
                and ns.Rolls.Name(roll.result.winner, roll.result.class) .. " won"
                .. (roll.result.choice and ": " .. roll.result.choice .. (roll.result.roll and " " .. roll.result.roll or "") or "")
                or ns.Rolls.Describe(roll.result)
        elseif not roll.open then
            local names = {}
            for i, player in ipairs(picks.waiting) do
                if i <= 2 then names[i] = ns.Rolls.Name(player.name, player.class) end
            end
            status = #names > 0 and "Waiting for " .. table.concat(names, ", ")
                .. (#picks.waiting > 2 and " +" .. #picks.waiting - 2 or "") or "Waiting for the result"
        elseif mine then status = "You: " .. mine
        else
            local advice, sure = nil, true
            if not roll.preview and roll.link and ns.QuestReward.RollAdvice then advice, sure = ns.QuestReward.RollAdvice(roll.link) end
            if not sure and (roll.adviceTries or 0) < 6 then
                roll.adviceTries = (roll.adviceTries or 0) + 1
                C_Timer.After(0.5, function() ns.Safe(draw) end)
            end
            if advice then status = advice .. (roll.bop and " |cffff9966(BoP)|r" or "")
            elseif roll.bop then status = "|cffff9966Binds to you|r"
            else status = "" end
        end
        bar.crown:SetShown(roll.result and roll.result.winner and true or false)
        bar.status:ClearAllPoints()
        bar.status:SetPoint("BOTTOMLEFT", 55, 13)
        bar.status:SetPoint("RIGHT", bar, "RIGHT", roll.open and x or -40, 0)
        bar.status:SetText(status)
        bar:Show()
    end
    for i = #active + 1, #bars do bars[i].roll = nil bars[i]:Hide() end
    handle:SetShown(#active > 0)
    anchor:SetShown(some) -- it also keeps the time
    tick()
    coverGameWindows()
end

ns.On("PACKRAT_READY", function()
    anchor = CreateFrame("Frame", "PackRatRolls", UIParent)
    anchor:SetSize(WIDTH, 16)
    anchor:SetFrameStrata("HIGH")
    handle = CreateFrame("Frame", nil, anchor)
    handle:SetScript("OnMouseUp", function(self, button) if button == "RightButton" then ns.Safe(handleMenu, self) end end)
    handle:SetAllPoints()
    local text = handle:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall") -- not on the wood
    text:SetPoint("LEFT", 2, 0)
    text:SetText("Loot rolls (drag to move, right-click for more)")
    W.Movable(anchor, handle, "rolls", { "TOP", UIParent, "TOP", 0, -180 }, {
        label = "Loot rolls", below = 2 * (HEIGHT + GAP), hide = "rollBars", hideText = "Use the game's own roll window instead" })
    anchor:Place()
    anchor:Hide()
    local since = 0
    anchor:SetScript("OnUpdate", function(_, elapsed)
        since = since + elapsed
        if since < 0.1 then return end
        since = 0
        ns.Safe(tick)
    end)
    ns.On("PACKRAT_ROLLS", draw)
    ns.On("PACKRAT_SETTING", function(key) if key == "rollBars" then draw() end end)
    -- The game opens its window after ours has heard about the roll.
    ns.On("START_LOOT_ROLL", function() C_Timer.After(0, function() ns.Safe(coverGameWindows) end) end)
end)
