-- The best gear you can get now: dungeon and raid bosses and quest rewards, with
-- where each comes from. The places are from QuestieDB, the stats from the game,
-- and Judge.lua weighs them against what you wear. Original to Pack Rat.
local _, ns = ...
local W = ns.W
local Best = {}
ns.BestGear = Best

local DUNGEONS = { [2437] = "Ragefire Chasm", [1581] = "The Deadmines", [718] = "Wailing Caverns", [209] = "Shadowfang Keep",
    [717] = "The Stockade", [719] = "Blackfathom Deeps", [721] = "Gnomeregan", [491] = "Razorfen Kraul", [796] = "Scarlet Monastery",
    [722] = "Razorfen Downs", [1337] = "Uldaman", [1176] = "Zul'Farrak", [2100] = "Maraudon", [1477] = "Sunken Temple",
    [1584] = "Blackrock Depths", [1583] = "Blackrock Spire", [2557] = "Dire Maul", [2017] = "Stratholme", [2057] = "Scholomance",
    [2159] = "Onyxia's Lair", [2717] = "Molten Core", [2677] = "Blackwing Lair", [1977] = "Zul'Gurub", [3429] = "Ruins of Ahn'Qiraj",
    [3428] = "Temple of Ahn'Qiraj", [3456] = "Naxxramas" }

local WEAPON, ARMOR = 2, 4
-- Places on the body, in the order they are listed.
local SLOTS = { { "Head", "INVTYPE_HEAD" }, { "Neck", "INVTYPE_NECK" }, { "Shoulders", "INVTYPE_SHOULDER" }, { "Back", "INVTYPE_CLOAK" },
    { "Chest", "INVTYPE_CHEST", "INVTYPE_ROBE" }, { "Wrists", "INVTYPE_WRIST" }, { "Hands", "INVTYPE_HAND" }, { "Waist", "INVTYPE_WAIST" },
    { "Legs", "INVTYPE_LEGS" }, { "Feet", "INVTYPE_FEET" }, { "Ring", "INVTYPE_FINGER" }, { "Trinket", "INVTYPE_TRINKET" },
    { "One-hand and main hand", "INVTYPE_WEAPON", "INVTYPE_WEAPONMAINHAND" }, { "Two-hand", "INVTYPE_2HWEAPON" },
    { "Off hand and shield", "INVTYPE_SHIELD", "INVTYPE_HOLDABLE", "INVTYPE_WEAPONOFFHAND" },
    { "Ranged", "INVTYPE_RANGED", "INVTYPE_RANGEDRIGHT", "INVTYPE_THROWN" } }
local SLOT_OF = {}
for i, slot in ipairs(SLOTS) do
    for n = 2, #slot do SLOT_OF[slot[n]] = i end
end

local PER_SLOT, SHOWN, BELOW = 24, 3, 8 -- looked at, listed, item levels under your level
local STEP, AT_ONCE, PATIENCE = 0.2, 2, 8 -- item info is asked for slowly: seconds, items, seconds

local function database() return ns.Quests.Database and ns.Quests.Database() end

---------------------------------------------------------------- where it comes from
-- "Boss, Dungeon" for a named drop. An item many creatures drop is a world drop: nil.
local function boss(db, id)
    local drops = db.Item.npcDrops(id)
    if not drops or #drops == 0 or #drops > 3 then return nil end
    local zone = db.Npc.zoneID(drops[1])
    local name = DUNGEONS[zone] and db.Npc.name(drops[1])
    return name and name .. ", " .. DUNGEONS[zone] or nil
end
-- A quest you can still do that gives it.
local function quest(db, id)
    for _, q in ipairs(db.Item.questRewards(id) or {}) do
        local name = ns.Quests.Reward(q)
        if name then return "Quest: " .. name end
    end
end

-- For a tooltip: the label and the place, or nil.
function Best.From(id)
    local db = database()
    if not db then return nil end
    local _, _, _, _, _, class = C_Item.GetItemInfoInstant(id)
    if class ~= WEAPON and class ~= ARMOR then return nil end
    local drop = boss(db, id)
    if drop then return "Drops from", drop end
    local reward = quest(db, id)
    if reward then return "Reward from", (reward:gsub("^Quest: ", "")) end
end

---------------------------------------------------------------- the search
local state -- { done, waiting = queue, asked, found = { [slot] = list }, total, left }
local ticker

local function gather()
    local db = database()
    local level = UnitLevel("player") or 1
    local lists = {}
    for _, id in ipairs(db.Item.GetAllIds()) do
        local class = db.Item.class(id)
        if (class == WEAPON or class == ARMOR) and (db.Item.requiredLevel(id) or 0) <= level and (db.Item.itemLevel(id) or 0) >= level - BELOW then
            local _, _, _, place = C_Item.GetItemInfoInstant(id)
            local slot = SLOT_OF[place or ""]
            local from = slot and (boss(db, id) or quest(db, id))
            if from then
                lists[slot] = lists[slot] or {}
                table.insert(lists[slot], { id = id, from = from, level = db.Item.itemLevel(id) })
            end
        end
        ns.Breathe()
    end
    local queue = {}
    for slot, list in pairs(lists) do
        table.sort(list, function(a, b)
            if a.level ~= b.level then return a.level > b.level end
            return a.id < b.id
        end)
        for i = 1, math.min(#list, PER_SLOT) do
            list[i].slot = slot
            queue[#queue + 1] = list[i]
        end
    end
    table.sort(queue, function(a, b)
        if a.slot ~= b.slot then return a.slot < b.slot end
        return a.level > b.level
    end)
    return queue
end

local function redraw() if ns.Viewing and ns.Viewing() == "gear" then ns.DrawWindow() end end

local function stop()
    if ticker then ticker:Cancel() ticker = nil end
end

local function judge(entry)
    local name, link = C_Item.GetItemInfo(entry.id)
    if not name or not link then return false end
    local up, sure = ns.Judge.Of(link, entry.id)
    if not sure then return false end
    if up and (up.kind == "equip" or up.kind == "trade") and not up.off and not up.later then
        entry.name, entry.link, entry.up = name, link, up
        local list = state.found[entry.slot] or {}
        state.found[entry.slot] = list
        list[#list + 1] = entry
        table.sort(list, function(a, b)
            if a.up.gain ~= b.up.gain then return a.up.gain > b.up.gain end
            return a.id < b.id
        end)
    end
    return true
end

-- One step: look at what has arrived, ask for a few more.
local function step()
    if ns.Viewing() ~= "gear" then stop() return end -- only while you are looking
    local asked, changed = 0, false
    for i = #state.asked, 1, -1 do
        local entry = state.asked[i]
        if judge(entry) or GetTime() - entry.since > PATIENCE then
            table.remove(state.asked, i)
            state.left, changed = state.left - 1, true
        end
    end
    while state.next <= #state.queue and asked < AT_ONCE and #state.asked < 12 do
        local entry = state.queue[state.next]
        state.next = state.next + 1
        if judge(entry) then state.left, changed = state.left - 1, true
        else
            entry.since = GetTime()
            state.asked[#state.asked + 1] = entry
            C_Item.RequestLoadItemDataByID(entry.id)
            asked = asked + 1
        end
    end
    if state.left <= 0 then state.done = true stop() end
    if changed or state.done then redraw() end
end

local function run()
    if not state.queue or state.done or ticker then return end
    ticker = C_Timer.NewTicker(STEP, function() if not ns.Safe(step) then stop() end end)
end

local function search()
    local mine = { found = {}, asked = {} }
    state = mine
    ns.Slowly("bestGear", function()
        local queue = gather()
        if state ~= mine then return end
        mine.queue, mine.next, mine.left, mine.done = queue, 1, #queue, #queue == 0
        run()
        redraw()
    end)
end
function Best.State() return state end

local function forget() stop() state = nil redraw() end
ns.On("PACKRAT_GEAR", forget)

---------------------------------------------------------------- the page
local ROW, HEAD = 34, 20
local page, rows, heads = nil, {}, {}

local function rowAt(i)
    local row = rows[i]
    if row then return row end
    row = CreateFrame("Button", nil, page)
    row:SetHeight(ROW - 2)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(28, 28)
    row.icon:SetPoint("LEFT", 2, 0)
    row.name = W.Text(row)
    row.name:SetPoint("TOPLEFT", 38, -2)
    row.from = W.Text(row, "faint")
    row.from:SetPoint("BOTTOMLEFT", 38, 2)
    row.says = W.Text(row, "label")
    row.says:SetPoint("RIGHT", -6, 0)
    row.name:SetPoint("RIGHT", row.says, "LEFT", -8, 0)
    row.from:SetPoint("RIGHT", row.says, "LEFT", -8, 0)
    for _, text in ipairs({ row.name, row.from }) do
        text:SetJustifyH("LEFT")
        text:SetWordWrap(false)
    end
    row:SetScript("OnEnter", function(self)
        W.Tooltip(self, self.entry.link, self.entry.id)
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("From", self.entry.from, 0.71, 0.66, 0.58, 1, 1, 1)
        for _, why in ipairs(ns.Judge.Why(self.entry.up)) do
            GameTooltip:AddDoubleLine(why[1], why[2], 0.71, 0.66, 0.58, 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnClick", function(self) if HandleModifiedItemClick then HandleModifiedItemClick(self.entry.link) end end)
    rows[i] = row
    return row
end

function Best.Hide() if page then page:Hide() end end

-- Draws into the window's list. Returns its height and what to say in the middle.
function Best.Draw(parent, width, text)
    if not page then page = CreateFrame("Frame", nil, parent) end
    page:ClearAllPoints()
    page:SetPoint("TOPLEFT")
    page:SetSize(width, 1)
    page:Show()
    for _, row in ipairs(rows) do row:Hide() end
    for _, head in ipairs(heads) do head:Hide() end
    if not database() then return 1, "Best gear needs the QuestieDB addon (it comes with Questie)." end
    if not state then search() end
    run()
    local y, used, titles = 0, 0, 0
    for slot, info in ipairs(SLOTS) do
        local shown = {}
        for _, entry in ipairs(state.found[slot] or {}) do
            if #shown < SHOWN and (text == "" or (entry.name .. " " .. entry.from .. " " .. info[1]):lower():find(text, 1, true)) then shown[#shown + 1] = entry end
        end
        if #shown > 0 then
            titles = titles + 1
            local head = heads[titles] or W.Text(page, "big")
            heads[titles] = head
            head:ClearAllPoints()
            head:SetPoint("TOPLEFT", 2, -y - 2)
            head:SetText(info[1])
            head:Show()
            y = y + HEAD
            for _, entry in ipairs(shown) do
                used = used + 1
                local row = rowAt(used)
                row.entry = entry
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", 0, -y)
                row:SetPoint("RIGHT", page, "RIGHT", 0, 0)
                row.icon:SetTexture(select(5, C_Item.GetItemInfoInstant(entry.id)))
                row.name:SetText(entry.link)
                row.from:SetText(entry.from)
                row.says:SetText(entry.up.kind == "equip" and "Better" or "Trade-off")
                row:Show()
                y = y + ROW
            end
            y = y + 4
        end
    end
    page:SetHeight(math.max(y, 1))
    if used > 0 then return y end
    return 1, not state.done and "Looking through dungeons and quests..." or text ~= "" and "Nothing by that name."
        or "Nothing from a dungeon or a quest beats what you wear."
end

-- For the line under the list.
function Best.Status()
    if not state or not state.queue then return "Looking..." end
    if not state.done then return ("Looking... %d of %d"):format(#state.queue - state.left, #state.queue) end
    return "Bosses and quest rewards only, no crafted or world drops."
end

ns.Command("best", "the best gear you can get now, and where", function() ns.ShowWindow("gear") end)
