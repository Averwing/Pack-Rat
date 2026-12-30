-- Class sets on the Best gear page: the dungeon sets (and their upgrades) and
-- the raid sets, with how to get every piece.
local _, ns = ...
local W = ns.W

local Sets = {}
ns.Sets = Sets

local ROW, HEAD = 34, 20
local page, rows, heads = nil, {}, {}
local tools
local picked = {} -- class and version chosen this session

local SLOT8 = { "Head", "Shoulders", "Chest", "Wrists", "Hands", "Waist", "Legs", "Feet" }
local SLOT6 = { "Head", "Shoulders", "Chest", "Hands", "Legs", "Feet" }
-- The upgrade quests, in the order they hand pieces out.
local STEPS = { "Saving the Best for Last", "Anthion's Parting Words", "Saving the Best for Last",
    "An Earnest Proposition", "Just Compensation", "Just Compensation", "Anthion's Parting Words", "Anthion's Parting Words" }
local TOKEN_WORDS = { "Helm", "Pauldrons", "Chestguard", "Gloves", "Leggings", "Boots" }
-- Raid tokens: who drops them, the hand-in quest, and what to bring along.
local TOKENS = {
    { "Onyxia, Onyxia's Lair", "The Eyes of the Spire", "Upper Blackrock Spire", "Eye of Blackhand and Eye of Drakkisath" },
    { "Kathris the Haunted, Hyjal Summit", "The Weight of the World", "Stratholme", "Mantle of the Grand Crusader and Shattered Pauldron of Rivendare" },
    { "The Wild King, Hyjal Summit", "Heart of Flesh, Heart of Stone", "The Shaper's Terrace", "Direhorn Matriarch's Heart and Stone Heart of the Watcher" },
    { "Ravus and Darlissa, The Barrow Deeps", "Blood Pact", "Dire Maul West", "Blood of Immol'thar" },
    { "Cache of the Warden after Sonya Darkhallow, The Barrow Deeps", "A Kingly Tribute", "Dire Maul North", "Crown Jewels of Eldre'Thalas" },
    { "Tracker Stillwind, Hyjal Summit", "The Path of Frost", "Scholomance", "Everfrost Sample and Gandling's Signet Ring" },
}

local function classEntry(class)
    for _, entry in ipairs(ns.SetData.classes) do
        if entry[1] == class then return entry end
    end
    return ns.SetData.classes[1]
end

local function mineClass()
    local _, class = UnitClass("player")
    return class
end

-- The version that fits how you are judged, unless you picked one.
local function versionOf(entry)
    local want = picked.version
    if not want then
        local me = entry[1] == mineClass() and ns.Judge.Me()
        want = me and me.role
    end
    for _, version in ipairs(entry) do
        if type(version) == "table" and version[1] == want then return version end
    end
    -- The usual one for the class: the first listed, but damage for a paladin.
    return entry[1] == "PALADIN" and entry[4] or entry[2]
end

local function versions(entry)
    local out = {}
    for _, version in ipairs(entry) do
        if type(version) == "table" then out[#out + 1] = version end
    end
    return out
end

local function className(class)
    return LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class] or class:sub(1, 1) .. class:sub(2):lower()
end

local function worn(id)
    for slot = 1, 19 do
        if GetInventoryItemID("player", slot) == id then return true end
    end
    return false
end

-- "Wearing", "In bags", "In bank" or nil. An item given by name alone can't be looked for.
local function owned(id)
    if type(id) ~= "number" then return nil end
    if worn(id) then return "Wearing" end
    local bags, bank = ns.Storage.Mine(id)
    if (bags or 0) > 0 then return "In bags" end
    if (bank or 0) > 0 then return "In bank" end
end

local function itemName(id, color)
    if type(id) ~= "number" then return "|cff" .. color .. id .. "|r" end
    local name, link = C_Item.GetItemInfo(id)
    if link then return link end
    if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
    return "|cff" .. color .. (name or "Loading...") .. "|r"
end

-- The sections to draw: { title, rows = { { slot, id, color, from, more, have } } }.
function Sets.List(kind, class)
    local entry = classEntry(class or picked.class or mineClass())
    local version = versionOf(entry)
    local out = {}
    local function section(title, set, color, slots, fill)
        local list, have = {}, 0
        for i, id in ipairs(set.items) do
            local row = { slot = slots[i], id = id, color = color, have = owned(id) }
            fill(row, i)
            if row.have then have = have + 1 end
            list[#list + 1] = row
        end
        out[#out + 1] = { title = ("%s, %s: %d of %d"):format(title, set.name, have, #list), rows = list }
    end
    if kind == "raid" then
        section("Tier 1", version.raid, "a335ee", SLOT6, function(row, i)
            local token, info = ns.SetData.tokens[entry.group], TOKENS[i]
            local word = "Corrupted " .. TOKEN_WORDS[i] .. " of the " .. entry.group
            row.from = "Token: " .. info[1]
            row.more = {
                { "1. Get", word }, { "From", info[1] },
                { "2. Take it to", "Loren Ravenlock, Mount Hyjal (68.6, 47.6)" },
                { "Quest", info[2] }, { "Dungeon", info[3] }, { "Bring", info[4] },
            }
            if i == 4 or i == 5 then row.more[#row.more + 1] = { "Door", "needs the Brooch of the Wardens" } end
            if not row.have and token and token[i] and owned(token[i]) then row.have = "Got token" end
        end)
    else
        section("Dungeon Set 1", entry.dungeon, "0070dd", SLOT8, function(row, i)
            row.from = entry.dungeon.from[i]
            row.more = { { "Drops", entry.dungeon.from[i] } }
        end)
        section("Dungeon Set 2 (.5)", version.upgrade, "a335ee", SLOT8, function(row, i)
            row.from = "Upgrade quest: " .. STEPS[i]
            row.more = {
                { "Start", "level 58: Deliana (Ironforge) or Mokvar (Orgrimmar)" },
                { "Quest", STEPS[i] },
                { "You need", "the " .. SLOT8[i]:lower() .. " piece of " .. entry.dungeon.name },
            }
        end)
    end
    return out, entry, version
end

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
        local info = self.info
        if type(info.id) == "number" then
            W.Tooltip(self, nil, info.id)
            GameTooltip:AddLine(" ")
        else
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText(info.id)
        end
        for _, line in ipairs(info.more) do
            GameTooltip:AddDoubleLine(line[1], line[2], 0.71, 0.66, 0.58, 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnClick", function(self)
        if type(self.info.id) == "number" and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick then
            local _, link = C_Item.GetItemInfo(self.info.id)
            if link then HandleModifiedItemClick(link) end
        end
    end)
    rows[i] = row
    return row
end

local function menu(owner, choices, now, pick)
    local items = {}
    for _, choice in ipairs(choices) do
        items[#items + 1] = { text = choice[2], checked = function() return now == choice[1] end, func = function()
            pick(choice[1])
            ns.DrawWindow()
        end }
    end
    W.Menu(owner, items)
end

-- The two buttons on the Best gear page, and the pickers once a set list is up.
function Sets.Toolbar(parent)
    if not tools then
        tools = {}
        tools.raid = W.Button(parent, "Raid sets", 96, function()
            Sets.kind = Sets.kind ~= "raid" and "raid" or nil
            ns.DrawWindow()
        end)
        tools.raid:SetPoint("TOPLEFT", 118, -2)
        tools.dungeon = W.Button(parent, "Dungeon sets", 112, function()
            Sets.kind = Sets.kind ~= "dungeon" and "dungeon" or nil
            ns.DrawWindow()
        end)
        tools.dungeon:SetPoint("TOPLEFT", 2, -2)
        tools.class = W.Button(parent, "", 116, function()
            local choices = {}
            for _, entry in ipairs(ns.SetData.classes) do choices[#choices + 1] = { entry[1], className(entry[1]) } end
            menu(tools.class, choices, picked.class or mineClass(), function(class)
                picked.class, picked.version = class, nil
            end)
        end)
        tools.class:SetPoint("TOPLEFT", 2, -30)
        tools.version = W.Button(parent, "", 150, function()
            local entry = classEntry(picked.class or mineClass())
            local choices = {}
            for _, version in ipairs(versions(entry)) do choices[#choices + 1] = { version[1], version[2] } end
            menu(tools.version, choices, versionOf(entry)[1], function(key) picked.version = key end)
        end)
        tools.version:SetPoint("LEFT", tools.class, "RIGHT", 4, 0)
        tools.back = W.Button(parent, "Back to gear", 100, function()
            Sets.kind = nil
            ns.DrawWindow()
        end)
        tools.back:SetPoint("TOPRIGHT", -2, -2)
    end
    tools.raid:Show()
    tools.dungeon:Show()
    -- The one you are looking at is lit up in gold.
    tools.dungeon:SetText(Sets.kind == "dungeon" and "|cffffd100Dungeon sets|r" or "Dungeon sets")
    tools.raid:SetText(Sets.kind == "raid" and "|cffffd100Raid sets|r" or "Raid sets")
    for _, b in ipairs({ tools.class, tools.version, tools.back }) do b:SetShown(Sets.kind ~= nil) end
    if Sets.kind then
        local entry = classEntry(picked.class or mineClass())
        tools.class:SetText(className(entry[1]))
        tools.version:SetText(versionOf(entry)[2])
    end
end

function Sets.HideToolbar()
    for _, b in pairs(tools or {}) do b:Hide() end
end

function Sets.Hide()
    for _, row in ipairs(rows) do row:Hide() end
    for _, head in ipairs(heads) do head:Hide() end
end

-- Draws the chosen sets from `top` down. Returns the height used.
function Sets.Draw(parent, width, top, text)
    page = parent
    Sets.Hide()
    local y, used = top, 0
    for n, section in ipairs((Sets.List(Sets.kind))) do
        local head = heads[n] or W.Text(page, "big")
        heads[n] = head
        head:ClearAllPoints()
        head:SetPoint("TOPLEFT", 2, -y - 2)
        head:SetText(section.title)
        head:Show()
        y = y + HEAD
        for _, info in ipairs(section.rows) do
            if text == "" or (tostring(info.id) .. " " .. itemName(info.id, info.color) .. " " .. info.slot .. " " .. info.from):lower():find(text, 1, true) then
                used = used + 1
                local row = rowAt(used)
                row.info = info
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", 0, -y)
                row:SetPoint("RIGHT", page, "RIGHT", 0, 0)
                row.icon:SetTexture(type(info.id) == "number" and select(5, C_Item.GetItemInfoInstant(info.id)) or 134400)
                row.name:SetText(itemName(info.id, info.color))
                row.from:SetText(info.slot .. ": " .. info.from)
                row.says:SetText(info.have or "")
                row:Show()
                y = y + ROW
            end
        end
        y = y + 4
    end
    return y
end

function Sets.Status()
    return Sets.kind == "raid" and "Only Tier 1 raid sets so far. Hover a piece for how to get it."
        or "Hover a piece for how to get it."
end
