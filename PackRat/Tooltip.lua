-- Extra lines on item tooltips: who owns it, and which quests use it.
local _, ns = ...
local MAX_QUESTS = 4

-- Everything Pack Rat adds stands together under its own name, in two columns.
-- "headed" is set while one tooltip is filled.
local headed
local ICON = "|TInterface\\AddOns\\PackRat\\Textures\\Icon:14:14|t "

-- A dark box with a thin frame behind Pack Rat's lines, so they stand apart and read clearly.
local function panel(tip)
    if tip.PackRatPanel then return tip.PackRatPanel end
    local bg = tip:CreateTexture(nil, "ARTWORK", nil, -8)
    bg:SetColorTexture(0.02, 0.02, 0.03, 0.92)
    local edges = {}
    for i, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local edge = tip:CreateTexture(nil, "ARTWORK", nil, -7)
        edge:SetColorTexture(0.62, 0.62, 0.66, 0.55)
        if i < 3 then edge:SetHeight(1) else edge:SetWidth(1) end
        edge:SetPoint(side[1], bg, side[1])
        edge:SetPoint(side[2], bg, side[2])
        edges[i] = edge
    end
    function bg:Shown(on)
        self:SetShown(on)
        for _, edge in ipairs(edges) do edge:SetShown(on) end
    end
    bg:Shown(false)
    tip.PackRatPanel = bg
    if tip.HookScript then
        local function gone(self) if self.PackRatPanel then self.PackRatPanel:Shown(false) end end
        tip:HookScript("OnTooltipCleared", gone)
        tip:HookScript("OnHide", gone)
    end
    return bg
end

local function showPanel(tip, line)
    local name = tip.GetName and tip:GetName()
    local text = name and _G[name .. "TextLeft" .. line]
    if not text then return end
    local bg = panel(tip)
    bg:ClearAllPoints()
    bg:SetPoint("TOPLEFT", text, "TOPLEFT", -6, 4)
    bg:SetPoint("BOTTOMRIGHT", tip, "BOTTOMRIGHT", -4, 4)
    bg:Shown(true)
end

local function head(tip)
    if headed then return end
    headed = true
    tip:AddLine(" ")
    tip:AddLine(ICON .. "Pack Rat", 1, 0.84, 0.48)
    showPanel(tip, tip:NumLines())
end
local function row(tip, left, right, r, g, b, r2, g2, b2)
    head(tip)
    if right then tip:AddDoubleLine(left, right, r, g, b, r2 or r, g2 or g, b2 or b) else tip:AddLine(left, r, g, b, true) end
end

local function addOwned(tip, id)
    local byChar = ns.Storage.Owned(id)
    if not byChar then return end
    local all = IsShiftKeyDown()
    local mode, me = all and "all" or ns.Get("tipMode"), ns.Storage.Me()
    local list, total = {}, 0
    for who, n in pairs(byChar) do
        list[#list + 1] = { who = who, bags = n.bags, bank = n.bank, n = n.bags + n.bank }
        total = total + n.bags + n.bank
    end
    table.sort(list, function(a, b)
        if (a.who == me) ~= (b.who == me) then return a.who == me end
        if a.n ~= b.n then return a.n > b.n end
        return a.who < b.who
    end)
    local limit = all and 30 or mode == "top" and 3 or mode == "total" and 0 or mode == "me" and 1 or ns.Get("tipLines")
    if mode == "me" and list[1].who ~= me then return end
    for i = 1, math.min(#list, limit) do
        local entry, parts = list[i], {}
        if entry.bags > 0 then parts[#parts + 1] = "bags " .. entry.bags end
        if entry.bank > 0 then
            local bank = ns.Storage.Char(entry.who).bank
            parts[#parts + 1] = "bank " .. entry.bank .. (bank and bank.doubt and "?" or "")
        end
        row(tip, ns.Storage.ColoredName(entry.who), table.concat(parts, ", "), 1, 1, 1, 0.92, 0.92, 0.92)
    end
    if mode == "me" then return end
    if #list > limit and limit > 0 then row(tip, (#list - limit) .. " more (hold Shift)", nil, 0.78, 0.78, 0.8) end
    if #list > 1 or mode == "total" then row(tip, "Total owned", total, 0.85, 0.64, 0.25, 1, 1, 1) end
end

local USE = { clue = "", objective = "", source = "used for ", given = "given for ", starts = "starts " }

local function status(quest)
    if quest.failed then return "failed", 1, 0.3, 0.3 end
    if quest.complete then return "ready to turn in", 0.3, 1, 0.3 end
    if quest.active then return "in your log", 1, 0.82, 0 end
    if quest.done then return "completed", 0.72, 0.72, 0.74 end
    if quest.level > (UnitLevel("player") or 1) then return "from level " .. quest.level, 1, 0.4, 0.3 end
    if quest.locked then return "you need its starting item", 0.78, 0.78, 0.8 end
    if quest.repeatable then return quest.before and "repeatable, done before" or "repeatable", 0.4, 0.7, 1 end
    return "not done", 0.92, 0.92, 0.92
end

local SIDE = { Alliance = "|cff5fa8ff", Horde = "|cffff6050" }
local WORTH = { [0] = { 0.78, 0.78, 0.8 }, [1] = { 1, 0.6, 0.2 }, [2] = { 1, 0.82, 0 }, [3] = { 0.3, 1, 0.3 } }
local function addQuests(tip, id)
    local all = IsShiftKeyDown()
    local quests = {}
    for _, quest in ipairs(ns.Quests.For(id)) do
        if all or not quest.locked then quests[#quests + 1] = quest end
    end
    local limit = all and 15 or MAX_QUESTS
    local bags, bank = ns.Storage.Mine(id)
    -- Many repeatable quests of one place (the librams) are one line.
    local alike = not all and #quests > 2
    for _, quest in ipairs(quests) do
        alike = alike and quest.repeatable and not quest.active and quest.zone == quests[1].zone
    end
    if alike then
        row(tip, "|cffffd100!|r " .. #quests .. " quests" .. (quests[1].zone and " in " .. quests[1].zone or ""), "repeatable (hold Shift)", 1, 1, 1, 0.4, 0.7, 1)
        return
    end
    local worth, top, sure = ns.Quests.Worth(id)
    for i, quest in ipairs(quests) do
        if i > limit then
            row(tip, ("%d more quests%s"):format(#quests - limit, all and "" or " (hold Shift)"), nil, 0.78, 0.78, 0.8)
            break
        end
        local name = USE[quest.use] .. quest.name .. (quest.side and " " .. SIDE[quest.side] .. "(" .. quest.side .. ")|r" or "") .. (all and " #" .. quest.id or "")
        local text, r, g, b = status(quest)
        row(tip, "|cffffd100!|r " .. name, text, 1, 1, 1, r, g, b)
        local have
        if quest.use ~= "starts" and quest.use ~= "given" and quest.use ~= "clue" and not quest.done then
            local color = quest.needed and bags >= quest.needed and "ff4dff4d" or "ffffffff"
            have = quest.needed and ("have |c%s%d / %d|r"):format(color, bags, quest.needed) or ("have %d"):format(bags)
            if bank > 0 then have = have .. (" (+%d in bank)"):format(bank) end
        end
        if quest.zone or have then row(tip, "   " .. (quest.zone or ""), have, 0.78, 0.78, 0.8) end
        local reward = worth[quest.id]
        if reward then
            local color = WORTH[reward.score]
            row(tip, "   Reward: " .. reward.name, reward.says, 0.78, 0.78, 0.8, color[1], color[2], color[3])
        end
    end
    if top and sure then
        local says
        if top.score < 2 then says = "no, these rewards won't help you"
        elseif top.left == 0 then says = "no, you have enough"
        else says = (top.score == 3 and "yes" or "your call") .. (top.left and (", %d more"):format(top.left) or "") end
        local color = WORTH[top.left == 0 and 0 or top.score]
        row(tip, "Farm it?", says, 1, 0.84, 0.48, color[1], color[2], color[3])
    end
end

local ADVICE = { keep = { 0.3, 1, 0.3 }, go = { 1, 0.35, 0.3 }, hint = { 1, 0.82, 0 }, auction = { 0.4, 0.75, 1 }, title = { 1, 0.84, 0.48 } }

-- Keep it, sell it or get rid of it: for things in your bags.
local function addAdvice(tip, id)
    ns.Quests.talking = true -- all the details, please
    local fine, rows = pcall(function() return ns.BagFrames.GuildAdvice(tip, id) or ns.Cleanup.Advice(id) or {} end)
    ns.Quests.talking = false
    if not fine then error(rows, 0) end
    for _, line in ipairs(rows) do
        local c = ADVICE[line[3]]
        if c then row(tip, line[1], line[2], c[1], c[2], c[3])
        else row(tip, line[1], line[2], 0.86, 0.83, 0.76, 1, 1, 1) end
    end
end

-- Gear you don't have yet, like loot in a dungeon guide or another addon's list:
-- is it an upgrade for you, and why, or what you'd lose by wearing it.
local function addGear(tip, id, link, other)
    if not link or not ns.Upgrades then return end
    if ns.Items.Find(id) or (ns.Items.FindInBank and ns.Items.FindInBank(id)) then return end
    local info = { itemID = id, hyperlink = link }
    local up = ns.Upgrades.Of(info)
    local rows = up and ns.Upgrades.Text(up) or ns.Upgrades.Against(info)
    -- Another reward is the one to take.
    if other and up and rows and rows[1] then rows[1] = { "Not the best pick", "better than what you wear, but see above", "hint" } end
    for _, line in ipairs(rows or {}) do
        local c = ADVICE[line[3]]
        if c then row(tip, line[1], line[2], c[1], c[2], c[3])
        else row(tip, line[1], line[2], 0.86, 0.83, 0.76, 1, 1, 1) end
    end
end

local function decorate(tip, data)
    if tip ~= GameTooltip and tip ~= ItemRefTooltip and tip ~= ShoppingTooltip1 and tip ~= ShoppingTooltip2
        and tip ~= ItemRefShoppingTooltip1 and tip ~= ItemRefShoppingTooltip2 then return end
    local id = data and data.id
    if not ns.db or not id or ns.Hidden(id) then return end
    headed = false
    local reward, other
    if tip.GetOwner then reward, other = ns.QuestReward.Says(tip:GetOwner()) end
    if reward then row(tip, reward, nil, 1, 0.82, 0)
    else
        local link = data.hyperlink or (tip.GetItem and select(2, tip:GetItem()))
        local says = ns.QuestReward.Line(link, id)
        if says then row(tip, says, nil, 1, 0.82, 0) end
    end
    if ns.BestGear.IsTop(id) then row(tip, "|T" .. ns.BestGear.STAR .. ":14|t Best in slot", "for your level", 1, 0.82, 0, 0.92, 0.92, 0.92)
    elseif ns.Recipes.Needed(id, data.hyperlink) then row(tip, "|T" .. ns.BestGear.STAR .. ":14|t You don't have this pattern", nil, 1, 0.82, 0) end
    local quest, name, color = ns.Quests.Set(id)
    if quest then row(tip, "Quest set: " .. name, nil, color[1], color[2], color[3]) end
    if ns.Get("tipOwned") then addOwned(tip, id) end
    local guild = ns.Get("tipGuild") and ns.Guild.Count(id) or 0
    if guild > 0 then row(tip, "Guild bank", guild, 0.25, 1, 0.25, 0.92, 0.92, 0.92) end
    if guild > 0 and ns.Get("tipGuildAge") then
        local age, by = ns.Guild.Age(id)
        if age then row(tip, "   There for", age, 0.78, 0.78, 0.92, 0.92, 0.92, 0.8) end
        if by then row(tip, "   Put in by", by, 0.78, 0.78, 0.92, 0.92, 0.92, 0.8) end
        if ns.GuildTools.Allowed() then
            local group, says, _, level = ns.GuildTools.Stock(id, guild)
            for _, g in ipairs(ns.GuildTools.STOCK) do
                if g[1] == group and (group ~= "new" or level) then row(tip, "   " .. g[2], says, 1, 0.82, 0, 0.92, 0.92, 0.92) end
            end
        end
    end
    if ns.Get("tipQuests") then addQuests(tip, id) end
    -- Where to get a material yourself.
    if ns.BuyList.GroundAt then
        local where, more = ns.BuyList.GroundAt(id)
        if where then row(tip, where, nil, 0.86, 0.83, 0.76) end
        if more then row(tip, "   " .. more, nil, 0.66, 0.64, 0.6) end
    end
    local says, place = ns.BestGear.From(id)
    if place then row(tip, says, place, 0.86, 0.83, 0.76, 1, 1, 1) end
    if ns.Get("tipAdvice") then
        addAdvice(tip, id)
        local compare = tip == ShoppingTooltip1 or tip == ShoppingTooltip2 or tip == ItemRefShoppingTooltip1 or tip == ItemRefShoppingTooltip2
        if not compare then
            local link = data.hyperlink or (tip.GetItem and select(2, tip:GetItem()))
            ns.Safe(addGear, tip, id, link, other)
        end
        local crates = ns.Quests.Fills(id)
        if crates then
            local first = crates[1]
            row(tip, first.guild and "Fills a guild bank crate" or "Fills your crate", ("%s, it takes %d"):format((ns.Items.Info(first.crate).name or "..."):gsub("^[^:]+:%s*", ""), first.need), 0.3, 1, 0.3)
        end
    end
end

TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip, data)
    ns.Safe(decorate, tip, data)
end)

-- Pressing Shift over an item shows the full lists.
ns.On("MODIFIER_STATE_CHANGED", function(key)
    if (key == "LSHIFT" or key == "RSHIFT") and GameTooltip:IsShown() and GameTooltip.RefreshData
        and GameTooltip.GetItem and GameTooltip:GetItem() then GameTooltip:RefreshData() end
end)
