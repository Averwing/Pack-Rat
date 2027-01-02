-- Quest rewards get the same marks on their icons as items in your bags: EQUIP on the one
-- to take, SELL on gear that is no better, and what a vendor pays.
local _, ns = ...
local Items = ns.Items
local QuestReward = {}
ns.QuestReward = QuestReward

local WEAPON, ARMOR = 2, 4
local marks = {} -- [reward button] = our overlay on its icon
local rollMarks = {} -- the same on the icons of the roll windows
local SPARE = 20 -- copper a level: what a small step up may cost
local NOTHING = "This shows no benefit towards your class and spec."
local function offSpec(spec) return ("Good for your off-spec, %s. Not for the spec you play."):format(spec or "your second tree") end

local function clear()
    for _, mark in pairs(marks) do mark:Hide() end
end

-- The reward buttons on show: { button, kind = "choice" | "reward", index }.
local function rewards()
    local out = {}
    for _, button in ipairs(QuestInfoRewardsFrame and QuestInfoRewardsFrame.RewardButtons or {}) do
        local kind = button.type
        if (kind == "choice" or kind == "reward") and button:IsShown() then
            out[#out + 1] = { button = button, kind = kind, index = button:GetID() }
        end
    end
    return out
end

-- Marks what each reward is good for; false while an item is still loading. Of the
-- choices only one is marked: the best upgrade, or else what a vendor pays most for.
local function judge(list)
    local best, rich, little, choices, dearest = nil, nil, nil, 0, 0
    for _, entry in ipairs(list) do
        local link = GetQuestItemLink(entry.kind, entry.index)
        local id = link and Items.IDFromLink(link)
        if not id or not C_Item.GetItemInfo(id) then return false end
        local _, _, amount = GetQuestItemInfo(entry.kind, entry.index)
        entry.count = math.max(amount or 1, 1)
        entry.price = (select(11, C_Item.GetItemInfo(id)) or 0) * entry.count
        local _, _, _, _, _, class = C_Item.GetItemInfoInstant(id)
        entry.gear = class == WEAPON or class == ARMOR
        local word, later
        entry.off, entry.small, entry.instead, entry.mark = nil, nil, nil, nil
        entry.name = link:match("%[(.-)%]")
        if entry.kind == "choice" then dearest = math.max(dearest, entry.price) end
        if class == WEAPON or class == ARMOR then
            local answer, sure = ns.Judge.Of(link, id)
            if not sure then return false end
            if answer and answer.off then
                entry.off = offSpec(answer.spec)
            elseif answer and (answer.kind == "equip" or answer.kind == "trade") then
                later = answer.later
                if not later then word = answer.kind == "equip" and "equip" or "maybe" end
                entry.gain = answer.gain or 0
            elseif answer and answer.small then
                later, entry.small, entry.gain = answer.later, answer, answer.gain or 0
                if entry.kind == "reward" and not later then word = "equip" end
            end
        end
        if entry.off then
            entry.mark = "offspec"
        elseif later then
            entry.mark = "keep"
        elseif entry.kind == "reward" then
            -- You get these whatever you pick, so each has its own mark.
            entry.mark = word or ((class == WEAPON or class == ARMOR) and entry.price > 0 and "sell") or nil
        else
            choices = choices + 1
            if word then
                local rank = (word == "equip" and 1000000 or 0) + entry.gain
                if not best or rank > best.rank then best = { entry = entry, word = word, rank = rank } end
            else
                if entry.small and (not little or entry.small.empty and not little.small.empty or entry.small.empty == little.small.empty and entry.gain > little.gain) then little = entry end
                if entry.price > 0 and (not rich or entry.price > rich.price) then rich = entry end
            end
        end
    end
    -- A small step up wins unless another one is worth real money.
    if not best and little and (not rich or rich.price - little.price <= SPARE * (UnitLevel("player") or 1)) then best = { entry = little, word = "equip" } end
    if best then best.entry.mark = best.word
    elseif rich then rich.mark = "sell"; rich.most = choices > 0 and rich.price >= dearest and #list > 1 end
    -- The others say which one to take.
    local pick = best and best.entry or rich
    for _, entry in ipairs(list) do
        if pick and entry ~= pick and entry.kind == "choice" and not entry.mark then
            local gain = pick.small and pick.small.gains[1]
            entry.instead = ("Take %s instead: %s."):format(pick.name or "the other one",
                gain and ("+%s %s, %s"):format(ns.Why.Number(gain.key, gain.value), ns.Why.NAMES[gain.key], pick.small.empty and "and you have nothing in that slot" or "the bigger step up")
                or best and (pick.mark == "maybe" and "it may be an upgrade" or "it's better for you") or "it sells for more")
        end
    end
    return true
end

-- The words for a marked reward, with the amount.
local function words(entry)
    local money = entry.price > 0 and Items.Money(entry.price)
    if entry.mark == "sell" then
        local says = (entry.most and "Sell it: a vendor pays %s, the most here." or "Sell it: a vendor pays %s."):format(money)
        if entry.gear then says = says .. " " .. NOTHING end
        return says
    end
    local says = entry.off
        or entry.mark == "equip" and entry.small and (entry.small.empty and "Equip it: you have nothing in that slot." or "Equip it: a little better, and you lose nothing.")
        or entry.mark == "equip" and "Equip it: better than what you wear."
        or entry.mark == "maybe" and "Equip it? Better in some ways, worse in others."
        or entry.mark == "keep" and "Keep it: an upgrade for later."
    says = says or entry.instead
    if says and money then says = says .. " A vendor pays " .. money .. "." end
    return says or nil
end

-- What to say on the tooltip of a reward we marked.
function QuestReward.Says(owner)
    local mark = owner and marks[owner]
    if mark and mark:IsShown() then return mark.says, mark.other end
end

local function overlayFor(button, marks)
    local mark = marks[button]
    if mark then return mark end
    local icon = rawget(button, "Icon") or (button.GetName and button:GetName() and _G[button:GetName() .. "IconTexture"]) or button
    mark = CreateFrame("Frame", nil, button)
    mark:SetAllPoints(icon)
    mark:SetFrameLevel((button.GetFrameLevel and button:GetFrameLevel() or 1) + 4)
    mark:EnableMouse(false)
    mark.value = mark:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    mark.value:SetPoint("TOPLEFT", 1, -2)
    marks[button] = mark
    return mark
end

-- The best-in-slot star on the reward pictures, whether or not the other marks are on.
local function starRewards()
    local open = QuestFrame and QuestFrame:IsShown()
    for _, button in ipairs(QuestInfoRewardsFrame and QuestInfoRewardsFrame.RewardButtons or {}) do
        local kind = button.type
        local link = open and (kind == "choice" or kind == "reward") and button:IsShown() and GetQuestItemLink(kind, button:GetID())
        local icon = rawget(button, "Icon") or (button.GetName and button:GetName() and _G[button:GetName() .. "IconTexture"]) or button
        ns.BestGear.Mark(button, icon, link and Items.IDFromLink(link) or nil)
    end
end

local function update(tries)
    clear()
    ns.Safe(starRewards)
    if not (QuestFrame and QuestFrame:IsShown()) then return end
    if not ns.Get("rewardHint") then
        if tries > 0 then C_Timer.After(0.3, function() ns.Safe(update, tries - 1) end) end
        return
    end
    local list = rewards()
    if not judge(list) then
        if tries > 0 then C_Timer.After(0.3, function() ns.Safe(update, tries - 1) end) end
        return
    end
    for _, entry in ipairs(list) do
        local mark = overlayFor(entry.button, marks)
        local priced = entry.price > 0 and ns.Get("slotValues") and (entry.mark == "sell" or entry.kind == "reward")
        mark.value:SetText(priced and Items.ShortMoney(entry.price) or "")
        mark.says, mark.other = words(entry), entry.instead ~= nil
        ns.BagFrames.Stamp(mark, entry.mark, entry.count)
        mark:Show()
    end
end

---------------------------------------------------------------- loot rolls
-- What a piece of gear is to you: mark, words, vendor price. sure: false while loading.
local function verdict(link, rolling)
    local id = link and not ns.Hidden(link) and Items.IDFromLink(link)
    if not id then return nil, nil, 0, true end
    local answer, sure = ns.Judge.Of(link, id)
    if not sure or not answer then return nil, nil, 0, sure end
    local price = select(11, C_Item.GetItemInfo(id)) or 0
    if answer.off then return "offspec", offSpec(answer.spec), price, true, answer.spec end
    if answer.small then return answer.later and "keep" or "equip", nil, price, true end
    if answer.kind == "no" or answer.kind == "cant" then
        local says = NOTHING
        if rolling and price > 0 then says = ("If you win it, sell it: a vendor pays %s. "):format(Items.Money(price)) .. says end
        return price > 0 and "sell" or nil, says, price, true
    end
    if answer.later then return "keep", nil, price, true end
    return answer.kind == "equip" and "equip" or "maybe", nil, price, true
end

-- A thing to farm for a quest reward: its best reward, or nil.
local function farm(id)
    if not (ns.Quests and ns.Quests.Worth) then return nil, true end
    local _, top, sure = ns.Quests.Worth(id)
    return top, sure
end

-- One short line for a roll bar, so the choice is quick: text, sure.
function QuestReward.RollAdvice(link)
    local id = link and not ns.Hidden(link) and Items.IDFromLink(link)
    if not id then return nil, true end
    local answer, sure = ns.Judge.Of(link, id)
    if not sure then return nil, false end
    if not answer then
        local top, known = farm(id)
        if not known then return nil, false end
        if top and top.left ~= 0 and top.score == 3 then return "|cff4dff4dNeed: for " .. top.name .. "|r", true end
        if top and top.left ~= 0 and top.score == 2 then return "|cffffd100Your call: for " .. top.name .. "|r", true end
        if not top and ns.Quests and ns.Quests.Verdict and ns.Quests.Verdict(id) == "finished" then
            return "|cffb0b0b0Pass: you've done that quest|r", true
        end
    end
    local price = select(11, C_Item.GetItemInfo(id)) or 0
    local sells = price > 0 and (", sells " .. Items.ShortMoney(price)) or ""
    if not answer then return price > 0 and ("|cffb0b0b0Greed: sells " .. Items.ShortMoney(price) .. "|r") or nil, true end
    if answer.kind == "cant" then return "|cffb0b0b0Greed: you can't use it" .. sells .. "|r", true end
    if answer.small then return "|cffb0b0b0Greed: hardly an upgrade" .. sells .. "|r", true end
    if answer.kind == "no" then return "|cffb0b0b0Greed: no upgrade" .. sells .. "|r", true end
    if answer.off then return ("|cffff9933Off-spec (%s): ask the group|r"):format(answer.spec or "second tree"), true end
    if answer.later then return "|cff66ccffNeed for later: " .. (answer.why or "not yet") .. "|r", true end
    local total = ns.Judge.Total()
    local pct = total and answer.gain and answer.gain / total * 100
    local how = pct and pct >= 0.05 and (" +%.1f%%"):format(pct) or ""
    if answer.kind == "trade" then return "|cffffd100Your call: trade-off" .. how .. "|r", true end
    return "|cff4dff4dNeed: upgrade" .. how .. " for " .. (answer.spec or "you") .. "|r", true
end

-- One word for the roll: NEED when it's an upgrade or a quest of yours takes it for one,
-- PASS when the quests that take it are behind you, GREED when you don't really need it.
-- nil for a trade-off and the like, and for things that are nobody's quest and not gear.
local WORD = { NEED = { 0.3, 1, 0.3 }, GREED = { 1, 0.82, 0 }, PASS = { 0.75, 0.75, 0.75 } }
function QuestReward.RollWord(link)
    local id = link and not ns.Hidden(link) and Items.IDFromLink(link)
    if not id then return nil, true end
    local answer, sure = ns.Judge.Of(link, id)
    if not sure then return nil, false end
    if answer then
        if answer.kind == "no" or answer.kind == "cant" or answer.off then return "GREED", true end
        if answer.kind == "equip" and not answer.later then return "NEED", true end
        return nil, true
    end
    local top, known = farm(id)
    if not known then return nil, false end
    if top then
        if top.left == 0 or top.score < 2 then return "GREED", true end
        return top.score == 3 and "NEED" or nil, true
    end
    if ns.Quests and ns.Quests.Verdict and ns.Quests.Verdict(id) == "finished" then return "PASS", true end
    return nil, true
end

-- The mark on a roll window's icon.
function QuestReward.StampRoll(icon, link, tries)
    ns.BestGear.Mark(icon, icon, link and Items.IDFromLink(link))
    if rollMarks[icon] then rollMarks[icon]:Hide() end
    if not ns.Get("rewardHint") or not link then return end
    local word, known = QuestReward.RollWord(link)
    local kind, _, _, sure = verdict(link, true)
    if not known or not word and not sure then
        if (tries or 6) > 0 then C_Timer.After(0.5, function() ns.Safe(QuestReward.StampRoll, icon, link, (tries or 6) - 1) end) end
        return
    end
    if not word and not kind then return end
    local mark = overlayFor(icon, rollMarks)
    mark.value:ClearAllPoints()
    if word then
        mark.value:SetPoint("BOTTOM", 0, 2)
        mark.value:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
        mark.value:SetTextColor(WORD[word][1], WORD[word][2], WORD[word][3])
    else
        mark.value:SetPoint("TOPLEFT", 1, -2)
    end
    mark.value:SetText(word or "")
    ns.BagFrames.Stamp(mark, not word and kind or nil, 1)
    mark:Show()
end

-- In a dungeon or raid, Need on something for your off-spec asks first.
-- The question, or nil; false while the item is loading.
function QuestReward.NeedCheck(link)
    local inside, kind = IsInInstance()
    if not inside or kind ~= "party" and kind ~= "raid" then return nil end
    local mark, _, _, sure, spec = verdict(link, true)
    if not sure then return false end
    if mark ~= "offspec" then return nil end
    return ("That is for your off-spec (%s), not the spec you play. Need it anyway?"):format(spec or "your second tree")
end

-- Over the game's own Need button: our own button, so the click asks before it rolls.
local guards = {}
local function guard(i, f, link, tries)
    local need = rawget(f, "NeedButton") or _G["GroupLootFrame" .. i .. "RollButton"]
    if not need then return end
    local g = guards[need]
    if g then g:Hide() end
    if not link or ns.Get("rollBars") or (need.IsEnabled and not need:IsEnabled()) then return end
    local question = QuestReward.NeedCheck(link)
    if question == false and tries > 0 then
        C_Timer.After(0.5, function() ns.Safe(guard, i, f, f:IsShown() and f.rollID and GetLootRollItemLink(f.rollID) or nil, tries - 1) end)
    end
    if not question then return end
    if not g then
        g = CreateFrame("Button", nil, need)
        g:SetAllPoints(need)
        g:SetScript("OnClick", function(self)
            local rollID = self.rollID
            ns.W.Ask(self.question, function() ns.Rolls.Choose(rollID, 1) end)
        end)
        g:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine("Off-spec: asks before you Need.", 1, 0.55, 0)
            GameTooltip:Show()
        end)
        g:SetScript("OnLeave", function() GameTooltip:Hide() end)
        guards[need] = g
    end
    g:SetFrameLevel((need.GetFrameLevel and need:GetFrameLevel() or 1) + 5)
    g.rollID, g.question = f.rollID, question
    g:Show()
end

local hooked = {}
local function gameRolls()
    for i = 1, 4 do
        local f = _G["GroupLootFrame" .. i]
        if f then
            if not hooked[f] and f.HookScript then
                hooked[f] = true
                f:HookScript("OnShow", function() C_Timer.After(0, function() ns.Safe(gameRolls) end) end)
            end
            local link = f:IsShown() and f.rollID and GetLootRollItemLink(f.rollID) or nil
            QuestReward.StampRoll(rawget(f, "IconFrame") or f, link)
            guard(i, f, link, 6)
        end
    end
end
for _, event in ipairs({ "START_LOOT_ROLL", "CANCEL_LOOT_ROLL" }) do
    ns.On(event, function()
        ns.Safe(gameRolls)
        C_Timer.After(0.3, function() ns.Safe(gameRolls) end)
    end)
end

-- The line for any gear tooltip: nothing in it for you, or good for your off-spec.
-- Not for what you wear.
function QuestReward.Line(link, id)
    if not ns.Get("upgradeHint") or not link or not id or (C_Item.IsEquippedItem and C_Item.IsEquippedItem(id)) then return nil end
    local rolling = false
    for _, roll in ipairs(ns.Rolls.active) do
        rolling = rolling or roll.open and roll.link and Items.IDFromLink(roll.link) == id or false
    end
    local kind, says = verdict(link, rolling)
    -- Your own bags already say which spec it is for.
    if kind == "offspec" and Items.Find(id) then return nil end
    return says
end

local function soon() C_Timer.After(0.1, function() ns.Safe(update, 8) end) end
for _, event in ipairs({ "QUEST_DETAIL", "QUEST_COMPLETE", "QUEST_ITEM_UPDATE" }) do ns.On(event, soon) end
ns.On("QUEST_FINISHED", clear)
ns.On("PACKRAT_SETTING", function(key) if key == "rewardHint" or key == "slotValues" then soon() end end)
-- The quest log shows rewards in the same buttons: the marks must not stay on those.
ns.On("PLAYER_LOGIN", function()
    if hooksecurefunc and QuestInfo_Display then hooksecurefunc("QuestInfo_Display", soon) end
end)
