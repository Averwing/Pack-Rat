-- "Hey, I spotted a recipe you can learn!" Stash looks through the guild bank and
-- your own bank for what this character can use, and says so once in a small note.
local _, ns = ...
local Items, Storage, Guild, W = ns.Items, ns.Storage, ns.Guild, ns.W
local Spotted = {}
ns.Spotted = Spotted

local CONTAINER, PLAIN_BAG = 1, 0
local DAY = 86400
local AGAIN, SUPPLY_AGAIN, STAYS, MAX_LEVEL = 30 * DAY, 3 * DAY, 12, 60 -- until he mentions a thing again, seconds a note stays

-- In the order of how much it matters. say: his line; %s is the item.
local KINDS = {
    recipe = { order = 1, say = "Hey, I spotted a recipe you can learn!", why = "you can learn it" },
    equip = { order = 2, say = "Hey, this looks better than what you wear!", why = "better than what you wear" },
    bag = { order = 3, say = "Hey, there's a bigger bag in there!", why = "bigger than your smallest bag" },
    quest = { order = 4, say = "Hey, one of your quests needs this!", why = "for a quest in your log" },
    crate = { order = 5, say = "Hey, you can fill a crate for the guild!", why = "you have what fills it" },
    supply = { order = 6, say = "Hey, you could use this for the raid!", why = "raid supplies for your role" },
}

local SHORT = { recipe = "You can learn it", equip = "An upgrade", bag = "A bigger bag", quest = "For your quest", crate = "A crate you can fill", supply = "For the raid" }

---------------------------------------------------------------- what is of use
-- How many slots a bag has, from its own tooltip ("16 Slot Bag"); nil while loading.
local sizes = {}
local function bagSize(id)
    if sizes[id] ~= nil then return sizes[id] or nil end
    local data = C_TooltipInfo and C_TooltipInfo.GetHyperlink and C_TooltipInfo.GetHyperlink("item:" .. id)
    if not data or not data.lines or #data.lines < 2 then return nil end
    -- "%d Slot %s" in the language of the game
    local pattern = "^" .. (CONTAINER_SLOTS or "%d Slot %s"):gsub("%%%d?%$?s", "\1"):gsub("%%%d?%$?d", "\2"):gsub("[%(%)%.%+%-%*%?%[%]%^%$%%]", "%%%0")
        :gsub("\1", ".+"):gsub("\2", "(%%d+)")
    for _, line in ipairs(data.lines) do
        local text = line.leftText
        local n = text and not ns.Hidden(text) and tonumber(text:match(pattern))
        if n then sizes[id] = n return n end
    end
    sizes[id] = false
end
-- Your smallest bag; 0 with an empty place for one.
local function smallest()
    local least
    for bag = 1, NUM_BAG_SLOTS or 4 do
        local n = Items.Slots(bag)
        if n == 0 or Items.IsGeneral(bag) then least = math.min(least or n, n) end
    end
    return least
end

Spotted.BagSize, Spotted.Smallest = bagSize, smallest

local function kindOf(id, link, inGuild, supplies, least)
    local item = Items.Info(id)
    if not item.name or ns.db.hiddenItems[id] then return nil end
    local recipe = ns.Recipes.Of(id, link)
    if recipe and recipe.state == "learn" then return "recipe" end
    local up = ns.Upgrades.Of({ itemID = id, hyperlink = link })
    if up and not up.guess and not up.later and not up.off and up.kind == "equip" then return "equip" end
    if item.class == CONTAINER and item.subclass == PLAIN_BAG and least then
        local size = bagSize(id)
        if size and size > least then return "bag", ("%d slots, your smallest has %d"):format(size, least) end
    end
    if not inGuild then return nil end -- what your own bank is for, you know
    local bags, bank = Storage.Mine(id)
    if bags + bank == 0 and ns.Quests.ready and ns.Quests.InLog(id) then return "quest" end
    if ns.Quests.CanFill(id) then return "crate", ns.Quests.FillWith(id) end
    if supplies[id] then return "supply" end
end

-- Everything of use right now: { { id, link, kind, why, place = "guild" | "bank", where } }.
-- Looks at a few items each frame, then calls done(list).
local found, at = {}, {} -- at["guild" .. id] = the same, for the glow on the slots
local scan = 0
local function look(done)
    scan = scan + 1
    local this, todo, seen, supplies = scan, {}, {}, {}
    local record = IsInGuild() and Guild.Record()
    for n = 1, 8 do
        local tab = record and record.tabs[n]
        if tab and Guild.MayView(n) then
            local where = tab.name ~= "" and tab.name or "Tab " .. n
            for _, item in pairs(tab.items) do
                local link = item.link or "item:" .. item.id
                if not seen[link] then seen[link] = true todo[#todo + 1] = { item.id, link, "guild", where, n } end
            end
        end
    end
    local char = Storage.Char()
    for _, bag in ipairs(char and char.bank and char.bank.list or {}) do
        for _, item in pairs(bag.items) do
            local link = item.link or "item:" .. item.id
            if not seen["b" .. link] then seen["b" .. link] = true todo[#todo + 1] = { item.id, link, "bank" } end
        end
    end
    if record and (UnitLevel("player") or 1) >= MAX_LEVEL then
        for _, entry in ipairs((ns.Raids.Mine()).bring) do supplies[entry.id] = true end
    end
    local least, out, from = smallest(), {}, 1
    local function some()
        if this ~= scan then return end
        for i = from, math.min(from + 24, #todo) do
            local id, link, place, where, tab = unpack(todo[i], 1, 5)
            local kind, why = kindOf(id, link, place == "guild", supplies, least)
            if kind then out[#out + 1] = { id = id, link = link, kind = kind, why = why or KINDS[kind].why, place = place, where = where, tab = tab } end
        end
        from = from + 25
        if from <= #todo then C_Timer.After(0, function() ns.Safe(some) end) return end
        table.sort(out, function(a, b)
            if a.kind ~= b.kind then return KINDS[a.kind].order < KINDS[b.kind].order end
            local x, y = Items.Info(a.id), Items.Info(b.id)
            if (x.quality or 1) ~= (y.quality or 1) then return (x.quality or 1) > (y.quality or 1) end
            if x.name ~= y.name then return x.name < y.name end
            return a.place > b.place
        end)
        found, at = out, {}
        for _, thing in ipairs(out) do at[thing.place .. thing.id] = thing end
        ns.Fire("PACKRAT_SPOTTED")
        done(out)
    end
    some()
end
function Spotted.List() return found end
-- Is this one of them? place: "guild" or "bank".
function Spotted.Is(id, place) return ns.Get("spotted") and at[place .. id] or nil end

---------------------------------------------------------------- the note
local note
local WIDE = 360
local current, left = nil, 0
local function lines(tip, list)
    for i, thing in ipairs(list or current) do
        if i > 8 then tip:AddLine("  and " .. #(list or current) - 8 .. " more", 0.6, 0.6, 0.6) break end
        local r, g, b = Items.Color(Items.Info(thing.id).quality)
        tip:AddDoubleLine(Items.Info(thing.id).name or "?", (thing.place == "bank" and "Your bank: " or "") .. thing.why, r, g, b, 0.8, 0.8, 0.8)
    end
end
-- What you have not looked at yet: the magnifying glass on the rat's button.
local unseen, badge = {}, nil
function Spotted.Unseen() return ns.Get("spotted") and #unseen or 0 end
local function paintBadge()
    local b = ns.MiniButton
    if not b then return end
    if not badge then
        badge = CreateFrame("Frame", nil, b)
        badge:SetSize(20, 20)
        badge:SetPoint("CENTER", b, "BOTTOMRIGHT", -3, 5)
        badge:SetFrameLevel(b:GetFrameLevel() + 11)
        badge.art = W.Put(badge, "lens", "OVERLAY", 20)
        badge.art:SetPoint("CENTER")
        badge:SetScript("OnUpdate", function(self) self:SetAlpha(0.65 + 0.35 * math.abs(math.sin(GetTime() * 2.2))) end)
    end
    badge:SetShown(Spotted.Unseen() > 0)
end
local function seen(place)
    for i = #unseen, 1, -1 do if not place or unseen[i].place == place then table.remove(unseen, i) end end
    paintBadge()
end
Spotted.Seen = seen
-- To the first thing on the list.
function Spotted.Open()
    local first = unseen[1]
    if not first then return end
    seen()
    if note then note:Hide() end
    ns.ShowWindow(first.place, nil, first.place == "bank" and first.id or nil) -- on the guild page they all glow
end

local function build()
    note = CreateFrame("Button", "PackRatNote", UIParent)
    note:SetSize(WIDE, 66)
    note:SetFrameStrata("HIGH")
    note:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    note:Hide()
    W.Movable(note, note, "note", { "TOP", UIParent, "TOP", 0, -150 }, { label = "Stash's notes" })
    note:Place()
    for i, look in ipairs({ { 0, 0, 0, 0, 0.55 }, { 1, 0.45, 0.34, 0.2, 0.75 }, { 2, 0.075, 0.06, 0.05, 0.94 } }) do
        local t = note:CreateTexture(nil, "BACKGROUND", nil, i)
        t:SetPoint("TOPLEFT", look[1], -look[1])
        t:SetPoint("BOTTOMRIGHT", -look[1], look[1])
        t:SetColorTexture(look[2], look[3], look[4], look[5])
    end
    note.pet = ns.Mascot.Sit(note, 62)
    note.pet:SetPoint("LEFT", 4, 1)
    note.icon = note:CreateTexture(nil, "ARTWORK")
    note.icon:SetSize(30, 30)
    note.icon:SetPoint("BOTTOMLEFT", 70, 9)
    note.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local function text(x, y, kind)
        local t = W.Text(note, kind)
        t:SetPoint("TOPLEFT", x, y)
        t:SetWidth(WIDE - x - 32)
        t:SetJustifyH("LEFT")
        t:SetWordWrap(false)
        return t
    end
    note.say = text(70, -9, "label")
    note.item = text(107, -27)
    note.where = text(107, -42, "faint")
    note:SetScript("OnEnter", function(self)
        left = STAYS
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Stash spotted this for you")
        lines(GameTooltip)
        GameTooltip:AddLine("Click: show me", 0.6, 0.6, 0.6)
        GameTooltip:AddLine("Right-click: thanks, got it", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    note:SetScript("OnLeave", function() GameTooltip:Hide() end)
    note:SetScript("OnClick", function(self, button)
        self:Hide()
        GameTooltip:Hide()
        seen()
        if button ~= "RightButton" then ns.ShowWindow(current[1].place, nil, current[1].place == "bank" and current[1].id or nil) end
    end)
    local close = W.Close(note)
    close:SetPoint("TOPRIGHT", -3, -3)
    close:SetFrameLevel(note:GetFrameLevel() + 5)
    close:SetScript("OnClick", function() note:Hide() GameTooltip:Hide() seen() end)
    note:SetScript("OnUpdate", function(self, elapsed)
        if self:IsMouseOver() then return end
        left = left - elapsed
        self:SetAlpha(math.min(1, math.max(0, left)))
        if left <= 0 then self:Hide() end
    end)
end
local function show(list, just)
    if not note then build() end
    current, left = list, STAYS
    local first = list[1]
    note.say:SetText(just and "Hey, someone just put in something for you!" or KINDS[first.kind].say)
    note.icon:SetTexture(Items.Info(first.id).icon)
    local r, g, b = Items.Color(Items.Info(first.id).quality)
    note.item:SetText(Items.Info(first.id).name or "?")
    note.item:SetTextColor(r, g, b)
    note.where:SetText((first.place == "bank" and "In your bank" or (just and SHORT[first.kind] .. ", in " or "Guild bank: ") .. (first.where or "?")) .. (#list > 1 and "   +" .. #list - 1 .. " more" or ""))
    note.pet:Pose("find")
    note:SetAlpha(1)
    note:Show()
end

---------------------------------------------------------------- when he speaks up
local function quiet() return InCombatLockdown() or (IsInInstance and IsInInstance()) or false end
local started, waiting = false, false
-- The guild bank is on the screen, the game's or ours: there he points at things.
local function looking()
    return GuildBankFrame and GuildBankFrame:IsVisible() or ns.Viewing and ns.Viewing() == "guild" or false
end
local function check()
    if not started or not ns.Get("spotted") or not Storage.Char() then return end
    look(function(list)
        if #list == 0 then return end
        local char, now = Storage.Char(), Guild.Now()
        char.spotted = char.spotted or {}
        local told = char.spotted
        for key, when in pairs(told) do
            if when < 1e6 then when = when * DAY told[key] = when end -- 1.0.5 before its release counted days
            if now - when > AGAIN then told[key] = nil end
        end
        local news, just = {}, {}
        for _, thing in ipairs(list) do
            local key = thing.place .. thing.id
            local came, new = nil, false
            if thing.place == "guild" then came, new = Guild.Latest(thing.id) end
            local when = told[key]
            if not when or came and came > when + 60 and (thing.kind ~= "supply" or now - when > SUPPLY_AGAIN) then
                news[#news + 1] = thing
                if new then just[#just + 1] = thing end
            end
        end
        if #news == 0 then return end
        -- He points at what is in front of you, no need for a note as well.
        local here = looking()
        local rest = {}
        for _, thing in ipairs(#just > 0 and just or news) do if not (here and thing.place == "guild") then rest[#rest + 1] = thing end end
        for _, thing in ipairs(news) do
            if thing.place == "guild" and not here then
                for i = #unseen, 1, -1 do if unseen[i].place == thing.place and unseen[i].id == thing.id then table.remove(unseen, i) end end
                table.insert(unseen, 1, thing)
            end
        end
        paintBadge()
        if #rest > 0 and quiet() then waiting = true return end
        for _, thing in ipairs(news) do told[thing.place .. thing.id] = now end
        if #rest > 0 then show(rest, #just > 0) end
    end)
end
local soon = ns.Debounce(2.5, check)
for _, event in ipairs({ "PACKRAT_GUILD", "PACKRAT_BANK", "PACKRAT_QUESTS", "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED", "QUEST_ACCEPTED" }) do ns.On(event, soon) end
for _, event in ipairs({ "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD" }) do ns.On(event, function() if waiting then waiting = false soon() end end) end
ns.On("PLAYER_LOGIN", function() C_Timer.After(45, function() started = true soon() end) end)
ns.On("PACKRAT_SETTING", function(key, value) if key ~= "spotted" then return end
    if not value and note then note:Hide() end
    paintBadge()
    ns.Fire("PACKRAT_SPOTTED")
end)
ns.On("GUILDBANKFRAME_OPENED", function() seen("guild") end)

---------------------------------------------------------------- at the game's guild bank
-- A line beside Stash on top of the window. Click it to go to the right tab.
local sign
local function atGuildBank()
    local bank = GuildBankFrame
    if not bank or not ns.db then return end
    local list = {}
    for _, thing in ipairs(ns.Get("spotted") and found or {}) do if thing.place == "guild" then list[#list + 1] = thing end end
    if not sign then
        if #list == 0 then return end
        sign = CreateFrame("Button", nil, bank)
        sign:SetHeight(26)
        sign:SetPoint("BOTTOMLEFT", bank, "TOPLEFT", 112, 12)
        sign:SetFrameLevel(bank:GetFrameLevel() + 20)
        for i, look in ipairs({ { 0, 0, 0, 0, 0.55 }, { 1, 0.45, 0.34, 0.2, 0.9 }, { 2, 0.075, 0.06, 0.05, 0.95 } }) do
            local t = sign:CreateTexture(nil, "BACKGROUND", nil, i)
            t:SetPoint("TOPLEFT", look[1], -look[1])
            t:SetPoint("BOTTOMRIGHT", -look[1], look[1])
            t:SetColorTexture(look[2], look[3], look[4], look[5])
        end
        sign.text = W.Text(sign, "label")
        sign.text:SetPoint("LEFT", 10, 0)
        sign:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
            GameTooltip:AddLine("Stash spotted this for you")
            lines(GameTooltip, self.list)
            GameTooltip:AddLine("Click: open the right tab", 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
        sign:SetScript("OnLeave", function() GameTooltip:Hide() end)
        sign:SetScript("OnClick", function(self)
            -- Each click goes on to the next tab with something in it.
            local now, nextTab, firstTab = GetCurrentGuildBankTab(), nil, nil
            for _, thing in ipairs(self.list) do
                if thing.tab and thing.tab ~= now then
                    if thing.tab > now and (not nextTab or thing.tab < nextTab) then nextTab = thing.tab end
                    if not firstTab or thing.tab < firstTab then firstTab = thing.tab end
                end
            end
            local tabs = GuildBankFrame and GuildBankFrame.BankTabs
            local tab = tabs and tabs[nextTab or firstTab or 0]
            if tab and tab.OnClick then tab:OnClick("LeftButton") end
        end)
    end
    sign.list = list
    sign:SetShown(#list > 0)
    if #list == 0 then return end
    local first = list[1]
    sign.text:SetText(("%s: %s, in \"%s\"%s"):format(SHORT[first.kind], Items.Info(first.id).name or "?", first.where or "?", #list > 1 and "  +" .. #list - 1 .. " more" or ""))
    sign:SetWidth(sign.text:GetStringWidth() + 20)
end
ns.On("PACKRAT_SPOTTED", function() ns.Safe(atGuildBank) end)
ns.On("GUILDBANKFRAME_OPENED", function() C_Timer.After(0.2, function() ns.Safe(atGuildBank) end) end)

-- For his board on the guild bank page; nil when there is nothing.
function Spotted.Line()
    if not ns.Get("spotted") then return nil end
    local first, more = nil, 0
    for _, thing in ipairs(found) do if thing.place == "guild" then if first then more = more + 1 else first = thing end end end
    if not first then return nil end
    local name = Items.Info(first.id).name or "something"
    local line = "I spotted " .. name .. " for you" .. (more > 0 and (", and %d more."):format(more) or ".")
    return #line < 76 and line or ("I spotted %d things for you in here."):format(more + 1)
end

ns.Command("spotted", "list what Stash spotted for you in the guild bank and your bank", function()
    look(function(list)
        ns.Print(#list == 0 and "nothing in there for you right now." or "Stash spotted this for you:")
        for _, thing in ipairs(list) do
            print(("  %s - %s (%s)"):format(select(2, C_Item.GetItemInfo(thing.link)) or Items.Info(thing.id).name or "?", thing.why,
                thing.place == "bank" and "your bank" or "guild bank, " .. (thing.where or "?")))
        end
    end)
end)
