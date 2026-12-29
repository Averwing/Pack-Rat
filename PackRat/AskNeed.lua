-- When a loot roll is up for something better than what you wear, Stash asks if he
-- should click Need for you. Nothing is rolled unless you say yes.
local _, ns = ...
local W = ns.W
local Items = ns.Items
local Ask = {}
ns.AskNeed = Ask

local MOST = 3 -- stats named in the reason
local waiting = {} -- rolls to ask about, oldest first: { id, link, reason }
local frame

local function find(rollID)
    for i, roll in ipairs(waiting) do
        if roll.id == rollID then return roll, i end
    end
end

local function named(entries, sign)
    local list = {}
    for _, entry in ipairs(entries or {}) do list[#list + 1] = entry end
    table.sort(list, function(a, b)
        if a.worth ~= b.worth then return a.worth > b.worth end
        return a.order < b.order
    end)
    local out = {}
    for i = 1, math.min(MOST, #list) do
        out[i] = sign .. ns.Why.Number(list[i].key, list[i].value) .. " " .. ns.Why.NAMES[list[i].key]
    end
    return table.concat(out, ", ")
end

function Ask.Reason(answer)
    local text = "It's better than what you wear" .. (answer.spec and " for " .. answer.spec or "") .. ": "
        .. named(answer.gains, "+") .. "."
    local lost = named(answer.losses, "-")
    if lost ~= "" then text = text .. " You give up a little: " .. lost .. "." end
    return text
end

local show

local function done(rollID)
    local _, i = find(rollID)
    if not i then return end
    table.remove(waiting, i)
    if i == 1 then show() end
end

local function yes()
    local roll = waiting[1]
    if not roll then return end
    if not roll.preview then
        local tracked
        for _, open in ipairs(ns.Rolls.active) do
            if open.id == roll.id and open.open then tracked = true end
        end
        if tracked then ns.Rolls.Choose(roll.id, 1) else RollOnLoot(roll.id, 1) end
    end
    done(roll.id)
end

local function create()
    frame = W.Panel("PackRatAskNeed", nil, "page")
    frame:SetSize(430, 190)
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:EnableMouse(true)
    frame:Hide()
    W.Movable(frame, frame, "askneed", { "CENTER", UIParent, "CENTER", 0, 170 })
    frame:Place()
    frame.title = W.Text(frame, "title")
    frame.title:SetPoint("TOPLEFT", 104, -12)
    frame.title:SetText("Want me to Need this?")
    W.Close(frame)
    frame.stash = ns.Mascot.Sit(frame, 84)
    frame.stash:SetPoint("TOPLEFT", 12, -10)
    frame.item = W.Text(frame, "big")
    frame.item:SetPoint("TOPLEFT", 104, -46)
    frame.item:SetWidth(306)
    frame.item:SetJustifyH("LEFT")
    frame.reason = W.Text(frame, "label")
    frame.reason:SetPoint("TOPLEFT", 104, -70)
    frame.reason:SetWidth(306)
    frame.reason:SetWordWrap(true)
    frame.reason:SetJustifyH("LEFT")
    -- The item's own tooltip, on its name.
    local hover = CreateFrame("Frame", nil, frame)
    hover:SetAllPoints(frame.item)
    hover:EnableMouse(true)
    hover:SetScript("OnEnter", function(self)
        if not waiting[1] then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(waiting[1].link)
        GameTooltip:Show()
    end)
    hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    frame.no = W.Button(frame, "No thanks", 100, function() if waiting[1] then done(waiting[1].id) end end)
    frame.no:SetPoint("BOTTOMRIGHT", -18, 16)
    frame.yes = W.Button(frame, "Yes, Need it", 110, yes)
    frame.yes:SetPoint("RIGHT", frame.no, "LEFT", -4, 0)
end

show = function()
    local roll = waiting[1]
    if not roll then if frame then frame:Hide() end return end
    if not frame then create() end
    frame.item:SetText(roll.link)
    frame.reason:SetText(roll.reason)
    frame.stash:Pose("find")
    frame:SetScale(ns.Get("windowScale") / 100)
    frame:SetHeight(math.max(160, 122 + frame.reason:GetStringHeight()))
    frame:Show()
    frame:Raise()
end

local function add(roll)
    if find(roll.id) then return end
    waiting[#waiting + 1] = roll
    if #waiting == 1 then show() end
end

-- tries: an item that is still loading is looked at again, a few times.
local function look(rollID, tries)
    if not ns.Get("askNeed") then return end
    local name, _, _, _, canNeed = select(2, GetLootRollItemInfo(rollID))
    local link = GetLootRollItemLink(rollID)
    if not name or not canNeed or not link or ns.Hidden(link) then return end
    local id = Items.IDFromLink(link)
    if not id then return end
    local answer, sure = ns.Judge.Of(link, id)
    if not sure then
        if tries > 0 then C_Timer.After(0.5, function() ns.Safe(look, rollID, tries - 1) end) end
        return
    end
    -- Only a clear upgrade you can put on now, for your own spec, that you don't have yet.
    if not answer or answer.kind ~= "equip" or answer.off or answer.later then return end
    if (C_Item.GetItemCount(id) or 0) > 0 then return end
    add({ id = rollID, link = link, reason = Ask.Reason(answer) })
end

ns.On("START_LOOT_ROLL", function(rollID) C_Timer.After(0.2, function() ns.Safe(look, rollID, 6) end) end)
ns.On("CANCEL_LOOT_ROLL", done) -- you picked, or the roll ran out
ns.On("CANCEL_ALL_LOOT_ROLLS", function()
    waiting = {}
    show()
end)

ns.Command("need", "show an example of the Need question", function()
    add({ id = -100, preview = true, link = "[Example Sword]",
        reason = "It's better than what you wear: +5 Strength, +3 Stamina. (An example: nothing is rolled.)" })
end)
