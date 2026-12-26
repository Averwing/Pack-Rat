-- A banner that says who won a loot roll. Off until somebody asks for it.
local _, ns = ...
local Items, W = ns.Items, ns.W
local Banner = {}
ns.RollBanner = Banner
Banner.CHOICES = { { "off", "No banner" }, { "mine", "When I win" }, { "all", "Whoever wins" } }

local WIDTH, HEIGHT = 340, 68
local STAYS, HURRY = 6, 2.5 -- seconds; the second when more are waiting
local IN, OUT = 0.25, 0.6
local banner, current, age, still
local queue = {}

local function fill()
    local mine = ns.Rolls.Mine(current)
    local item = Items.Info(Items.IDFromLink(current.link))
    local r, g, b = W.Readable(Items.Color(item.quality))
    banner.head:SetText(mine and "You won!" or ns.Rolls.Name(current.winner, current.class) .. " won!")
    banner.item:SetItem(current.icon or item.icon, 1, item.quality)
    banner.name:SetText(current.name or item.name or "")
    banner.name:SetTextColor(r, g, b)
    if mine then banner.tint:SetVertexColor(1, 0.78, 0.25) else banner.tint:SetVertexColor(r, g, b) end
    banner.tint:SetAlpha(mine and 0.45 or 0.3)
    for _, line in ipairs(banner.lines) do
        if mine then line:SetColorTexture(1, 0.82, 0.35, 0.9) else line:SetColorTexture(r, g, b, 0.75) end
    end
    banner.crown:SetShown(mine and true or false)
    banner.choice:SetShown(current.choice ~= nil)
    if current.choice then banner.choice:Look(current.choice:lower()) end
    banner.roll:SetText(current.roll or "")
    banner.pet:Pose("rolls")
end

local function place()
    local come = math.min(1, age / IN)
    local left = (#queue > 0 and HURRY or STAYS) - age
    banner:SetAlpha(still and 1 or math.max(0, math.min(come, left / OUT, 1)))
    banner.inside:SetPoint("TOPLEFT", 0, still and 0 or (1 - come) ^ 2 * 14)
    return left > 0 or still
end

local function nextOne()
    current = table.remove(queue, 1)
    if not current then banner:Hide() return end
    age = 0
    fill()
    place()
    banner:Show()
end

local function menu(owner)
    local items = W.Choices("rollBanner", Banner.CHOICES, { { title = "Who won" } })
    items[#items + 1] = { divider = true }
    items[#items + 1] = { text = "Move...", func = function() W.MoveMode(true) end }
    W.Menu(owner, items)
end

local function build()
    banner = CreateFrame("Button", "PackRatBanner", UIParent)
    banner:SetSize(WIDTH, HEIGHT)
    banner:SetFrameStrata("HIGH")
    banner:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    banner:Hide()
    W.Movable(banner, banner, "banner", { "TOP", UIParent, "TOP", 0, -76 }, {
        label = "Who won", hide = "rollBanner", off = "off", hideText = "No banner" })
    banner:SetScript("OnDragStart", function() banner.DragAlong() end)
    banner:SetScript("OnDragStop", nil)
    banner:Place()
    local inside = CreateFrame("Frame", nil, banner) -- slides in; the banner itself stays put
    inside:SetSize(WIDTH, HEIGHT)
    inside:SetPoint("TOPLEFT")
    banner.inside = inside
    W.Sheet(inside)
    banner.tint = W.RollArt(inside, "fade", "BORDER", WIDTH - 4, HEIGHT - 4)
    banner.tint:SetPoint("TOPLEFT", 2, -2)
    banner.lines = {}
    for i, side in ipairs({ "TOP", "BOTTOM" }) do
        local line = inside:CreateTexture(nil, "ARTWORK")
        line:SetPoint(side .. "LEFT", 1, 0)
        line:SetPoint(side .. "RIGHT", -1, 0)
        line:SetHeight(2)
        banner.lines[i] = line
    end
    banner.pet = ns.Mascot.Sit(inside, 62)
    banner.pet:SetPoint("LEFT", 5, 1)
    banner.item = W.Icon(inside, 40)
    banner.item:SetPoint("LEFT", 74, 0)
    banner.item:EnableMouse(false)
    local front = CreateFrame("Frame", nil, banner.item)
    front:SetAllPoints()
    banner.crown = W.RollArt(front, "crown", "OVERLAY", 26)
    banner.crown:SetPoint("CENTER", front, "TOP", 0, 2)
    banner.head = W.Text(inside, "head")
    banner.head:SetPoint("TOPLEFT", 124, -13)
    banner.head:SetPoint("RIGHT", inside, "RIGHT", -72, 0)
    banner.name = W.Text(inside, "big")
    banner.name:SetPoint("TOPLEFT", 124, -38)
    banner.name:SetPoint("RIGHT", inside, "RIGHT", -72, 0)
    banner.choice = W.RollArt(inside, "need", "ARTWORK", 26)
    banner.choice:SetPoint("CENTER", inside, "RIGHT", -36, 12)
    banner.roll = W.Text(inside, "head")
    banner.roll:SetPoint("CENTER", inside, "RIGHT", -36, -14)
    banner:SetScript("OnUpdate", function(self, elapsed)
        if self:IsMouseOver() and age > IN then age = math.min(age, IN + 0.1) end -- waits while you look
        age = age + elapsed
        if not place() then nextOne() end
    end)
    banner:SetScript("OnEnter", function(self)
        if not current or current.example then return end
        W.Tooltip(self, current.link)
        for _, player in ipairs(current.players or {}) do
            GameTooltip:AddDoubleLine(ns.Rolls.Name(player.name, player.class),
                (player.choice or "-") .. (player.roll and " " .. player.roll or ""))
        end
        GameTooltip:Show()
    end)
    banner:SetScript("OnLeave", function() GameTooltip:Hide() end)
    banner:SetScript("OnClick", function(self, button)
        if button == "RightButton" then ns.Safe(menu, self) return end
        if W.TryLink(not current.example and current.link) then return end
        GameTooltip:Hide()
        nextOne()
    end)
end

local function show(result)
    if not banner then build() end
    if #queue >= 5 then table.remove(queue, 1) end
    queue[#queue + 1] = result
    if not banner:IsShown() then nextOne() end
end

ns.On("PACKRAT_WON", function(result)
    -- A moment later the numbers are in, too.
    C_Timer.After(0.5, function()
        local who = ns.Get("rollBanner")
        if who == "all" or who == "mine" and ns.Rolls.Mine(result) then ns.Safe(show, result) end
    end)
end)
ns.On("PACKRAT_RESULTS", function() if banner and banner:IsShown() and current then ns.Safe(fill) end end)

local function examples()
    return { example = true, link = "item:6318", winner = "Mira", class = "PRIEST", choice = "Greed", roll = 64 },
        { example = true, link = "item:5191", own = true, winner = UnitName("player"), choice = "Need", roll = 87 }
end
function Banner.Example()
    local other, mine = examples()
    show(other)
    show(mine)
end
-- While moving things it stays up.
ns.On("PACKRAT_EDIT", function(on)
    still = on and ns.Get("rollBanner") ~= "off"
    if still then
        queue = {}
        if banner then banner:Hide() end
        show((select(2, examples())))
    elseif banner and current and current.example then
        queue = {}
        banner:Hide()
    end
end)
