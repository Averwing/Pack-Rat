-- Leveling tips on the Best gear tab: where to quest, which dungeons fit, and
-- the gear you can wear in a few levels. All worked out from Questie's database.
local _, ns = ...
local Leveling = {}
ns.Leveling = Leveling

local AHEAD = 5 -- levels looked ahead for gear
local ZONES, GEAR = 3, 8
-- Capital cities: full of errands, not places to level.
local CITIES = { [1519] = true, [1537] = true, [1657] = true, [1637] = true, [1638] = true, [1497] = true }
-- { place, from level, to level, side }. Classic's ranges; Forever may differ.
local RANGES = {
    { 2437, 13, 18, "Horde" }, { 718, 17, 24 }, { 1581, 17, 26 }, { 209, 22, 30 }, { 719, 24, 32 }, { 717, 24, 32, "Alliance" },
    { 721, 29, 38 }, { 491, 29, 38 }, { 796, 34, 45 }, { 722, 37, 46 }, { 1337, 41, 51 }, { 1176, 44, 54 }, { 2100, 46, 55 },
    { 1477, 50, 60 }, { 1584, 52, 60 }, { 1583, 55, 60 }, { 2557, 55, 60 }, { 2057, 58, 60 }, { 2017, 58, 60 },
}

local state -- for the level it was worked out at
local page, lines, heads = nil, {}, {}

local function redraw() if ns.Viewing and ns.Viewing() == "gear" then ns.DrawWindow() end end
local function zoneName(zone) return ns.Places.ZoneName(zone) or ns.BestGear.Dungeons[zone] end

---------------------------------------------------------------- quests
local function ready(db, id, faction)
    if not ns.Quests.Reward(id) or ns.Quests.IsRepeatable(id) or ns.Quests.IsClutter(id) then return false end
    local side = ns.Quests.Side(id)
    if side and side ~= faction then return false end
    if C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(id) then return false end
    local done = C_QuestLog.IsQuestFlaggedCompleted
    for _, before in ipairs(db.Quest.Get(id, "preQuestGroup") or {}) do
        if not done(math.abs(before)) then return false end
    end
    local one = db.Quest.Get(id, "preQuestSingle")
    if one and #one > 0 then
        for _, before in ipairs(one) do if done(before) then return true end end
        return false
    end
    return true
end

local function readQuests(mine)
    local db, level = ns.Quests.Database(), mine.level
    local faction = UnitFactionGroup("player")
    local zones, dungeon = {}, {}
    for _, id in ipairs(db.Quest.GetAllIds()) do
        local zone = db.Quest.Get(id, "zoneOrSort") or 0
        local at = db.Quest.Get(id, "questLevel") or 0
        if zone > 0 and ready(db, id, faction) then
            if ns.BestGear.Dungeons[zone] then dungeon[zone] = (dungeon[zone] or 0) + 1
            elseif not CITIES[zone] and at >= level - 3 and at <= level + 2 then
                local z = zones[zone]
                if not z then z = { zone = zone, quests = {}, low = at, high = at } zones[zone] = z end
                z.quests[#z.quests + 1] = id
                z.low, z.high = math.min(z.low, at), math.max(z.high, at)
            end
        end
        ns.Breathe()
    end
    local list = {}
    for _, z in pairs(zones) do list[#list + 1] = z end
    table.sort(list, function(a, b)
        if #a.quests ~= #b.quests then return #a.quests > #b.quests end
        return a.zone < b.zone
    end)
    -- Who to see first: the one with the most of them.
    local out = {}
    for i = 1, math.min(#list, ZONES) do
        local z, givers, best = list[i], {}, nil
        for _, id in ipairs(z.quests) do
            local at = ns.Places.Giver(id)
            if at and at.zone == z.zone then
                local key = at.name
                givers[key] = givers[key] or { at = at, n = 0 }
                givers[key].n = givers[key].n + 1
                local g = givers[key]
                if not best or g.n > best.n or (g.n == best.n and key < best.at.name) then best = g end
            end
            ns.Breathe()
        end
        z.start = best and best.at
        out[#out + 1] = z
    end
    return out, dungeon
end

---------------------------------------------------------------- gear coming up
local function readGear(mine)
    local db, level, best = ns.Quests.Database(), mine.level, ns.BestGear
    local slots = {}
    for _, id in ipairs(db.Item.GetAllIds()) do
        local class = db.Item.class(id)
        local needs = db.Item.requiredLevel(id) or 0
        if (class == 2 or class == 4) and needs > level and needs <= level + AHEAD then
            local _, _, _, equip, _, _, subclass = C_Item.GetItemInfoInstant(id)
            local slot = best.SlotOf[equip or ""]
            if slot and best.Wearable(class, subclass) then
                local from = best.Source(db, id)
                if from then
                    slots[slot] = slots[slot] or {}
                    table.insert(slots[slot], { id = id, from = from, needs = needs, slot = slot, worth = db.Item.itemLevel(id) or 0 })
                end
            end
        end
        ns.Breathe()
    end
    local queue = {}
    for _, list in pairs(slots) do
        table.sort(list, function(a, b)
            if a.worth ~= b.worth then return a.worth > b.worth end
            return a.id < b.id
        end)
        for i = 1, math.min(#list, 3) do queue[#queue + 1] = list[i] end
    end
    table.sort(queue, function(a, b) return a.id < b.id end)
    return queue
end

local function judge(entry)
    local name, link = C_Item.GetItemInfo(entry.id)
    if not name or not link then return false end
    local up, sure = ns.Judge.Of(link, entry.id)
    if not sure then return false end
    if up and (up.kind == "equip" or up.kind == "trade") and not up.off and not up.effectOnly then
        entry.name, entry.link, entry.gain = name, link, up.gain
        state.gear[#state.gear + 1] = entry
    end
    return true
end

-- A few items at a time, so the game is never asked for too many at once.
local function look(mine)
    if state ~= mine or ns.Viewing() ~= "gear" then mine.looking = false return end
    local asked, changed = 0, false
    for i = #mine.waiting, 1, -1 do
        local entry = mine.waiting[i]
        if judge(entry) or GetTime() - entry.since > 8 then table.remove(mine.waiting, i) changed = true end
    end
    while mine.next <= #mine.queue and asked < 3 and #mine.waiting < 9 do
        local entry = mine.queue[mine.next]
        mine.next = mine.next + 1
        if judge(entry) then changed = true
        else
            entry.since = GetTime()
            mine.waiting[#mine.waiting + 1] = entry
            C_Item.RequestLoadItemDataByID(entry.id)
            asked = asked + 1
        end
    end
    local going = mine.next <= #mine.queue or #mine.waiting > 0
    mine.looking = going
    if going then C_Timer.After(0.35, function() ns.Safe(look, mine) end) end
    if changed then redraw() end
end

local function search(level)
    local mine = { level = level, gear = {}, waiting = {}, next = 1 }
    state = mine
    ns.Slowly("leveling", function()
        local zones, dungeon = readQuests(mine)
        local queue = readGear(mine)
        if state ~= mine then return end
        mine.zones, mine.dungeon, mine.queue = zones, dungeon, queue
        redraw()
    end)
end

function Leveling.State() return state end
local function forget() state = nil redraw() end
for _, event in ipairs({ "PLAYER_LEVEL_UP", "QUEST_TURNED_IN", "PACKRAT_GEAR" }) do ns.On(event, forget) end

---------------------------------------------------------------- what to say
-- { { title, { { text, note, at, link } } } }
function Leveling.Sections(who)
    local me = ns.Storage.Me()
    local mine = who == me
    local char = not mine and ns.Storage.Char(who) or nil
    local level = mine and (UnitLevel("player") or 1) or char and char.level or 1
    local faction = mine and UnitFactionGroup("player") or char and char.faction
    if mine and ns.Quests.Database() and (not state or state.level ~= level) then search(level) end
    local out = {}
    local function section(title) local s = { title, {} } out[#out + 1] = s return s[2] end

    local quests = section("Where to quest at level " .. level)
    if not mine then quests[1] = { text = "Log in with this character to see its zones." }
    elseif not ns.Quests.Database() then quests[1] = { text = "Needs the QuestieDB addon (it comes with Questie)." }
    elseif not state.zones then quests[1] = { text = "Looking..." }
    else
        for _, z in ipairs(state.zones) do
            quests[#quests + 1] = {
                text = ("%s: %d quest%s to pick up, level %s"):format(zoneName(z.zone) or "Unknown place", #z.quests, #z.quests == 1 and "" or "s",
                    z.low == z.high and z.low or z.low .. " to " .. z.high),
                note = z.start and "Start with " .. ns.Places.Line(z.start), at = z.start }
        end
        if #quests == 0 then quests[1] = { text = "Nothing new at your level. Try a dungeon." } end
    end

    local dungeons = section("Dungeons")
    for _, range in ipairs(RANGES) do
        local zone, low, high, side = range[1], range[2], range[3], range[4]
        if (not side or side == faction) and level >= low - 2 and level <= high then
            local count = mine and state and state.dungeon and state.dungeon[zone]
            local note = level < low and "Soon: from level " .. low or "Good now"
            if count then note = note .. (". %d quest%s for it to pick up first."):format(count, count == 1 and "" or "s") end
            local name = ns.BestGear.Dungeons[zone]
            dungeons[#dungeons + 1] = { text = ("%s (%d to %d)"):format(name, low, high), note = note, at = { name = "Way in", zone = zone } }
        end
    end
    if #dungeons == 0 then
        dungeons[1] = { text = level >= 60 and "You're at the top level." or "None yet. The first opens up in the low teens." }
    end

    if mine and state and state.queue then
        local gear = section("Gear in the next " .. AHEAD .. " levels")
        local list = {}
        for _, entry in ipairs(state.gear) do list[#list + 1] = entry end
        table.sort(list, function(a, b)
            if a.needs ~= b.needs then return a.needs < b.needs end
            if a.gain ~= b.gain then return a.gain > b.gain end
            return a.id < b.id
        end)
        for i = 1, math.min(#list, GEAR) do
            local e = list[i]
            gear[#gear + 1] = { text = ("Level %d: %s"):format(e.needs, e.link), note = ns.BestGear.SlotName(e.slot) .. ". " .. e.from, link = e.link, entry = e }
        end
        if #gear == 0 then
            gear[1] = { text = (state.next <= #state.queue or #state.waiting > 0) and "Looking..." or "Nothing better coming up soon." }
        end
        if not state.looking and (state.next <= #state.queue or #state.waiting > 0) then state.looking = true look(state) end
    end
    return out
end

---------------------------------------------------------------- the page
local function lineAt(i)
    local line = lines[i]
    if line then return line end
    local W = ns.W
    line = CreateFrame("Button", nil, page)
    line:SetHeight(32)
    line.text = W.Text(line, "text")
    line.text:SetPoint("TOPLEFT", 6, -2)
    line.text:SetPoint("RIGHT", -4, 0)
    line.note = W.Text(line, "faint")
    line.note:SetPoint("TOPLEFT", 6, -17)
    line.note:SetPoint("RIGHT", -4, 0)
    line:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    line:SetScript("OnEnter", function(self)
        local data = self.data
        if not (data.link or data.at) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if data.link then GameTooltip:SetHyperlink(data.link)
        else
            GameTooltip:AddLine(data.text)
            GameTooltip:AddLine("Click: show on map. Right-click: show me the way.", 0.6, 0.6, 0.6)
        end
        GameTooltip:Show()
    end)
    line:SetScript("OnLeave", function() GameTooltip:Hide() end)
    line:SetScript("OnClick", function(self, button)
        local data = self.data
        local at = data.at
        if data.entry then
            if IsModifiedClick and IsModifiedClick() then
                if HandleModifiedItemClick then HandleModifiedItemClick(data.link) end
                return
            end
            at = ns.BestGear.Where(data.entry)
        end
        if not at then return end
        if button == "RightButton" then ns.Places.Track(at) else ns.Places.Show(at) end
    end)
    lines[i] = line
    return line
end

function Leveling.Hide() if page then page:Hide() end end

-- Draws under the Best gear buttons. Returns how far down it got.
function Leveling.Draw(parent, width, top, who)
    local W = ns.W
    if not page then page = CreateFrame("Frame", nil, parent) end
    page:ClearAllPoints()
    page:SetPoint("TOPLEFT", 0, -top)
    page:SetSize(width, 1)
    page:Show()
    for _, line in ipairs(lines) do line:Hide() end
    for _, head in ipairs(heads) do head:Hide() end
    local y, used = 0, 0
    for n, section in ipairs(Leveling.Sections(who)) do
        local head = heads[n] or W.Text(page, "big")
        heads[n] = head
        head:ClearAllPoints()
        head:SetPoint("TOPLEFT", 2, -y - 2)
        head:SetText(section[1])
        head:Show()
        y = y + 22
        for _, data in ipairs(section[2]) do
            used = used + 1
            local line = lineAt(used)
            line.data = data
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", 0, -y)
            line:SetPoint("RIGHT", page, "RIGHT", 0, 0)
            line.text:SetText(data.text)
            line.note:SetText(data.note or "")
            line:Show()
            y = y + (data.note and 34 or 20)
            line:SetHeight(data.note and 32 or 18)
        end
        y = y + 6
    end
    page:SetHeight(math.max(y, 1))
    return top + y
end
