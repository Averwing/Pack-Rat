-- Stash's button bag: keeps the minimap buttons of other addons together. Hover
-- the rat on the minimap and they come out. The rat itself, with its warning for
-- full bags, always stays on the minimap.
local _, ns = ...
local W, Items = ns.W, ns.Items
local MiniBag = {}
ns.MiniBag = MiniBag

local CELL, NAMED, PAD, FOOT = 32, 140, 8, 22
local drawer
local held = {}   -- [button] = where it came from: { parent, points, strata, level, scale, alpha }
local hooked, since = {}, {} -- [button] = how often its addon took it back lately, and from when on
local working = false -- our own moves must not set off the hooks

---------------------------------------------------------------- which ones
-- Other addons that do the same. Only one can.
local RIVALS = { "MBB", "MinimapButtonButton", "MinimapButtonBag", "HidingBar" }
local function rival()
    for _, name in ipairs(RIVALS) do if C_AddOns.IsAddOnLoaded(name) then return name end end
end
local LIB = "^LibDBIcon10_"
-- Goes by the name: a minimap button calls itself one. Herb pins, quest markers
-- and what belongs to the game stay where they are.
local function wanted(b)
    if b == ns.MiniHolder or b:IsForbidden() or b:IsProtected() then return false end
    local name = b:GetName()
    if type(name) ~= "string" or ns.db.miniOut[name] or not b:IsObjectType("Button") then return false end
    if name:find(LIB) then return true end
    local low = name:lower()
    if not low:find("minimap") or not (low:find("button") or low:find("icon")) then return false end
    if low:find("%d$") or low:find("pin") or low:find("node") or low:find("zoom") then return false end
    return not issecurevariable(name) -- made by an addon, not by the game
end
-- The addon's own title when its name fits one, else the button's name made readable.
local titles = {}
local function title(name)
    if titles[name] then return titles[name] end
    local base = name:gsub(LIB, ""):gsub("_?[Mm]ini[Mm]ap_?", ""):gsub("_?[Bb]utton$", ""):gsub("_?[Ii]con$", "")
    local ok, text = pcall(C_AddOns.GetAddOnMetadata, base, "Title")
    text = ok and type(text) == "string" and text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|[TA].-|[ta]", ""):gsub("|r", ""):gsub("^%s+", ""):gsub("%s+$", "") or ""
    if text == "" then text = base:gsub("_", " "):gsub("(%l)(%u)", "%1 %2") end
    titles[name] = text ~= "" and text or name
    return titles[name]
end

---------------------------------------------------------------- the drawer
-- How big a button looks: its largest picture. The game's round border fills
-- only part of its picture.
local BORDER, RING = 136430, 0.62
local function looks(b)
    local most = 0
    for _, r in ipairs({ b:GetRegions() }) do
        if r:IsObjectType("Texture") and r:IsShown() and r:GetDrawLayer() ~= "HIGHLIGHT" then
            local file = r:GetTexture()
            local ring = file == BORDER or type(file) == "string" and file:lower():find("trackingborder", 1, true)
            most = math.max(most, math.max(r:GetWidth(), r:GetHeight()) * (ring and RING or 1))
        end
    end
    if most < 16 then most = math.max(b:GetWidth(), b:GetHeight()) end
    return math.min(64, math.max(18, most))
end

local ICON = 25 -- every button looks this big
local labels = {}
local moving, moveTo -- the button being dragged, and its new place in the row
local shape = {}      -- how the last layout was cut: list, columns, rows, wide, names
-- The line at the bottom: the button under the mouse, else the free bag slots.
local function foot(name)
    if name then drawer.foot:SetText("|cfff2e3c2" .. name .. "|r") return end
    local news = ns.Spotted and ns.Spotted.Unseen() or 0
    if news > 0 then drawer.foot:SetText(("|cffffd24dClick the rat: %d for you|r"):format(news)) return end
    local free, total = Items.FreeSlots()
    drawer.foot:SetText(total > 0 and (free == 0 and "|cffff5a4dBags full|r" or free .. " bag slots free") or "")
end
local function layout()
    if not drawer then return end
    local list = {}
    for b in pairs(held) do if b:IsShown() then list[#list + 1] = b end end
    -- In the order they were dragged to; new ones come after that, by name.
    local place = {}
    for i, name in ipairs(ns.db.miniOrder) do place[name] = i end
    table.sort(list, function(a, b)
        local p, q = place[a:GetName()] or math.huge, place[b:GetName()] or math.huge
        if p ~= q then return p < q end
        local x, y = title(a:GetName()):lower(), title(b:GetName()):lower()
        if x ~= y then return x < y end
        return a:GetName() < b:GetName()
    end)
    if moving then
        for i, b in ipairs(list) do if b == moving then table.remove(list, i) break end end
        moveTo = math.min(math.max(moveTo, 1), #list + 1)
        table.insert(list, moveTo, moving)
    end
    local names = ns.Get("miniNames")
    local wide = names and NAMED or CELL
    local columns = names and (#list > 24 and 4 or #list > 10 and 3 or 2) or #list > 21 and 8 or #list > 10 and 7 or 5
    local rows = math.max(1, math.ceil(#list / columns))
    drawer.glow:Hide()
    shape = { list = list, columns = columns, rows = rows, wide = wide, names = names }
    working = true
    for i, b in ipairs(list) do
        -- Icons read along the row, names down the column.
        local col, row = (i - 1) % columns, math.floor((i - 1) / columns)
        if names then col, row = math.floor((i - 1) / rows), (i - 1) % rows end
        local x, y = PAD + col * wide, PAD + row * CELL
        local scale = ICON / looks(b)
        b:SetScale(scale)
        b:SetAlpha(b == moving and 0.45 or 1)
        b:ClearAllPoints()
        b:SetPoint("CENTER", drawer, "TOPLEFT", (x + CELL / 2) / scale, -(y + CELL / 2) / scale)
        -- The whole cell can be clicked, with its name.
        local side = math.min(0, (b:GetWidth() - CELL / scale) / 2)
        b:SetHitRectInsets(side, side - (wide - CELL) / scale, side, side)
        held[b].x, held[b].y = x, y
        if names then
            labels[i] = labels[i] or W.Text(drawer, "faint")
            labels[i]:ClearAllPoints()
            labels[i]:SetPoint("LEFT", drawer, "TOPLEFT", x + CELL + 2, -(y + CELL / 2))
            labels[i]:SetWidth(wide - CELL - 6)
            labels[i]:SetJustifyH("LEFT")
            labels[i]:SetWordWrap(false)
            labels[i]:SetText(title(b:GetName()))
            labels[i]:Show()
        end
    end
    working = false
    for i = names and #list + 1 or 1, #labels do labels[i]:Hide() end
    drawer.glow:SetSize(wide, CELL)
    drawer:SetSize(PAD * 2 + columns * wide, PAD + rows * CELL + FOOT)
    drawer.empty:SetShown(#list == 0)
    foot()
end
local layoutSoon = ns.Debounce(0, layout)

-- Dragging a button inside the bag gives it another place; the others make room.
local function follow()
    local scale = drawer:GetEffectiveScale()
    local x, y = GetCursorPosition()
    x, y = x / scale - (drawer:GetLeft() or 0) - PAD, (drawer:GetTop() or 0) - y / scale - PAD
    local col = math.min(shape.columns - 1, math.max(0, math.floor(x / shape.wide)))
    local row = math.min(shape.rows - 1, math.max(0, math.floor(y / CELL)))
    local at = math.min(#shape.list, shape.names and col * shape.rows + row + 1 or row * shape.columns + col + 1)
    if at ~= moveTo then moveTo = at layout() end
end
local function dragStart(b)
    if not held[b] then return end
    moving, moveTo = b, 1
    for i, other in ipairs(shape.list) do if other == b then moveTo = i end end
    GameTooltip:Hide()
    layout()
end
local function dragStop()
    if not moving then return end
    local order, seen = {}, {}
    for _, b in ipairs(shape.list) do order[#order + 1] = b:GetName() seen[b:GetName()] = true end
    -- What is not here right now keeps its place at the end.
    for _, name in ipairs(ns.db.miniOrder) do if not seen[name] then order[#order + 1] = name end end
    ns.db.miniOrder, moving = order, nil
    layout()
end

local gather
local gatherSoon = ns.Debounce(0.5, function() gather() end)
local function hook(b)
    if hooked[b] then return end
    hooked[b] = 0
    hooksecurefunc(b, "SetPoint", function() if held[b] and not working then layoutSoon() end end)
    -- Its addon puts it back on the minimap now and then: take it in again, but
    -- never fight over it.
    hooksecurefunc(b, "SetParent", function()
        if working or not held[b] then return end
        local from = held[b]
        held[b] = nil
        b:SetScale(from.scale)
        b:SetFrameStrata(from.strata)
        b:SetFrameLevel(from.level)
        b:SetFixedFrameStrata(from.fixed and true or false)
        b:SetFixedFrameLevel(from.still and true or false)
        b:SetHitRectInsets(unpack(from.insets, 1, 4))
        b:SetScript("OnDragStart", from.start)
        b:SetScript("OnDragStop", from.stop)
        b:RegisterForDrag("LeftButton")
        if moving == b then moving = nil end
        local now = GetTime()
        if now - (since[b] or -99) > 20 then since[b], hooked[b] = now, 0 end
        hooked[b] = hooked[b] + 1
        if hooked[b] <= 5 then gatherSoon() end
        layoutSoon()
    end)
    b:HookScript("OnEnter", function()
        local at = held[b]
        if not at or not at.x then return end
        drawer.glow:ClearAllPoints()
        drawer.glow:SetPoint("TOPLEFT", at.x, -at.y)
        drawer.glow:Show()
        foot(title(b:GetName()))
    end)
    b:HookScript("OnLeave", function() if drawer then drawer.glow:Hide() foot() end end)
    b:HookScript("OnShow", layoutSoon)
    b:HookScript("OnHide", layoutSoon)
end
local function takeIn(b)
    local from = { parent = b:GetParent(), strata = b:GetFrameStrata(), level = b:GetFrameLevel(), scale = b:GetScale(), alpha = b:GetAlpha(), points = {},
        fixed = b:HasFixedFrameStrata(), still = b:HasFixedFrameLevel(), insets = { b:GetHitRectInsets() },
        start = b:GetScript("OnDragStart"), stop = b:GetScript("OnDragStop") }
    for i = 1, b:GetNumPoints() do from.points[i] = { b:GetPoint(i) } end
    hook(b)
    working = true
    -- Whatever goes wrong in here, the bag goes on listening afterwards.
    local fine = ns.Safe(function()
        -- LibDBIcon nails its buttons to a layer that would be behind the bag.
        b:SetFixedFrameStrata(false)
        b:SetFixedFrameLevel(false)
        b:SetParent(drawer)
        b:SetFrameStrata("DIALOG")
        b:SetFrameLevel(drawer:GetFrameLevel() + 5)
        -- In here a drag sorts the buttons, instead of moving it around the minimap.
        b:SetScript("OnDragStart", dragStart)
        b:SetScript("OnDragStop", dragStop)
        b:RegisterForDrag("LeftButton")
    end)
    working = false
    if fine then held[b] = from end
end
local function giveBack(b)
    local from = held[b]
    held[b] = nil
    working = true
    ns.Safe(function()
    b:SetParent(from.parent)
    b:SetFrameStrata(from.strata)
    b:SetFrameLevel(from.level)
    b:SetFixedFrameStrata(from.fixed and true or false)
    b:SetFixedFrameLevel(from.still and true or false)
    b:SetHitRectInsets(unpack(from.insets, 1, 4))
    b:SetScale(from.scale)
    b:SetAlpha(from.alpha)
    b:ClearAllPoints()
    for _, point in ipairs(from.points) do b:SetPoint(unpack(point, 1, 5)) end
    b:SetScript("OnDragStart", from.start)
    b:SetScript("OnDragStop", from.stop)
    b:RegisterForDrag("LeftButton")
    end)
    working = false
end

local function chooser(self)
    local names = {}
    for b in pairs(held) do names[b:GetName()] = true end
    for name in pairs(ns.db.miniOut) do if _G[name] then names[name] = true end end
    local list = {}
    for name in pairs(names) do list[#list + 1] = name end
    table.sort(list, function(a, b) return title(a):lower() < title(b):lower() end)
    local items = { { text = "Show their names", checked = function() return ns.Get("miniNames") end,
        func = function() ns.Set("miniNames", not ns.Get("miniNames")) end }, { text = "Sort by name again", checked = function() return #ns.db.miniOrder == 0 end,
            func = function() ns.db.miniOrder = {} layoutSoon() end }, { divider = true }, { title = "Which buttons go in here?" } }
    for _, name in ipairs(list) do
        items[#items + 1] = { text = title(name), checked = function() return not ns.db.miniOut[name] end, func = function()
            ns.db.miniOut[name] = not ns.db.miniOut[name] or nil
            gather()
        end }
    end
    W.Menu(self, items)
end

local function build()
    -- Small and quiet: a dark sheet with a thin edge. It is only open for a moment.
    drawer = CreateFrame("Frame", "PackRatButtonBag", UIParent)
    drawer:SetFrameStrata("DIALOG")
    drawer:SetClampedToScreen(true)
    drawer:EnableMouse(true)
    drawer:Hide()
    drawer.reach = { -12, 12 }
    local function sheet(layer, inset, r, g, b, a)
        local t = drawer:CreateTexture(nil, "BACKGROUND", nil, layer)
        t:SetPoint("TOPLEFT", inset, -inset)
        t:SetPoint("BOTTOMRIGHT", -inset, inset)
        t:SetColorTexture(r, g, b, a)
        return t
    end
    sheet(1, 0, 0, 0, 0, 0.55)              -- a dark line around it
    sheet(2, 1, 0.45, 0.34, 0.2, 0.75)      -- the edge
    sheet(3, 2, 0.075, 0.06, 0.05, 0.96)    -- the sheet
    local line = drawer:CreateTexture(nil, "BORDER")
    line:SetColorTexture(0.45, 0.34, 0.2, 0.4)
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT", PAD, FOOT - 2)
    line:SetPoint("BOTTOMRIGHT", -PAD, FOOT - 2)
    drawer.foot = W.Text(drawer, "faint")
    drawer.foot:SetPoint("BOTTOMLEFT", PAD + 2, 5)
    drawer.foot:SetPoint("RIGHT", drawer, "RIGHT", -74, 0)
    drawer.foot:SetJustifyH("LEFT")
    drawer.foot:SetWordWrap(false)
    -- Three dots: what goes in here, and whether it shows names.
    local choose = CreateFrame("Button", nil, drawer)
    choose:SetSize(20, FOOT - 2)
    choose:SetPoint("BOTTOMRIGHT", -4, 0)
    local dots = {}
    for i = 1, 3 do
        dots[i] = choose:CreateTexture(nil, "ARTWORK")
        dots[i]:SetSize(2.5, 2.5)
        dots[i]:SetPoint("CENTER", (i - 2) * 5, 0)
        dots[i]:SetColorTexture(0.71, 0.61, 0.48)
    end
    choose:SetScript("OnEnter", function() for _, d in ipairs(dots) do d:SetColorTexture(1, 0.84, 0.48) end foot("Choose, or drag to sort") end)
    choose:SetScript("OnLeave", function() for _, d in ipairs(dots) do d:SetColorTexture(0.71, 0.61, 0.48) end foot() end)
    choose:SetScript("OnClick", function(self) ns.Safe(chooser, self) end)
    -- Pack Rat's window has a button of its own, so a click on the rat opens nothing.
    local bank = W.Button(drawer, "Bank", 44, function()
        drawer:Hide()
        if ns.Spotted and ns.Spotted.Unseen() > 0 then ns.Spotted.Open() else ns.ShowWindow("bank") end
    end)
    bank:SetPoint("BOTTOMRIGHT", -26, 1)
    bank:SetScript("OnEnter", function() foot("Bank, characters and rolls") end)
    bank:SetScript("OnLeave", function() foot() end)
    drawer.bank = bank
    drawer.glow = drawer:CreateTexture(nil, "BORDER")
    drawer.glow:SetColorTexture(1, 0.8, 0.45, 0.12)
    drawer.glow:Hide()
    drawer.empty = W.Text(drawer, "faint")
    drawer.empty:SetPoint("CENTER", 0, 8)
    drawer.empty:SetText("Nothing in here yet")
    local away = 0
    local seen = 1 -- fades in
    drawer:SetScript("OnShow", function(self) away, seen = 0, 0 self:SetAlpha(0) end)

    drawer:SetScript("OnHide", function() dragStop() end)
    drawer:SetScript("OnUpdate", function(self, elapsed)
        if seen < 1 then seen = math.min(1, seen + elapsed * 8) self:SetAlpha(seen) end
        if moving then away = 0 follow() return end
        -- A menu of one of the buttons would close along with it.
        local menu = Menu and Menu.GetManager and Menu.GetManager():GetOpenMenu() or DropDownList1 and DropDownList1:IsShown()
        if menu or self:IsMouseOver(12, -12, self.reach[1], self.reach[2]) or ns.MiniButton:IsMouseOver(6, -6, -6, 6) then away = 0 return end
        away = away + elapsed
        if away > 0.35 then self:Hide() end
    end)
end

---------------------------------------------------------------- on and off
function MiniBag.Active() return ns.db and ns.Get("miniBag") and ns.Get("minimap") and not rival() or false end

function gather()
    if not ns.db or not ns.MiniButton then return end
    local on = MiniBag.Active()
    if on and not drawer then build() end
    for b in pairs(held) do if not on or ns.db.miniOut[b:GetName()] then giveBack(b) end end
    if on then
        for _, parent in ipairs({ Minimap, MinimapBackdrop }) do
            for _, b in ipairs({ parent:GetChildren() }) do if not held[b] and wanted(b) then takeIn(b) end end
        end
        layout()
    elseif drawer then drawer:Hide() end
end

-- The rat is hovered: true when the bag is open.
function MiniBag.Open()
    if not MiniBag.Active() then return false end
    gather()
    local b = ns.MiniButton
    local x, y = b:GetCenter()
    local scale = b:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local right, up = (x or 0) * scale > UIParent:GetWidth() / 2, (y or 0) * scale > UIParent:GetHeight() / 2
    drawer:ClearAllPoints()
    -- Beside the rat, level with it: its top edge in the upper half of the screen, else its bottom edge.
    -- When the rat sits on top of the minimap it moves over a bit, to leave the map free.
    local edge, shift = up and "TOP" or "BOTTOM", 3
    local mine, map = right and b:GetLeft() or b:GetRight(), right and Minimap:GetLeft() or Minimap:GetRight()
    if mine and map then
        local over = (mine * scale - map * Minimap:GetEffectiveScale() / UIParent:GetEffectiveScale()) * (right and 1 or -1)
        if over > 0 and over < 90 then shift = over + 3 end
    end
    drawer.reach = { right and -12 or -shift - 12, right and shift + 12 or 12 }
    drawer:SetPoint(edge .. (right and "RIGHT" or "LEFT"), b, edge .. (right and "LEFT" or "RIGHT"), right and -shift or shift, 0)
    drawer:Show()
    return true
end
function MiniBag.Close() if drawer then drawer:Hide() end end

-- Asked once, because it moves things that belong to other addons.
local function ask(count)
    local other = rival()
    StaticPopupDialogs.PACKRAT_BUTTONS = StaticPopupDialogs.PACKRAT_BUTTONS or {
        text = "%s", button1 = YES, button2 = NO, timeout = 0, whileDead = true, hideOnEscape = true,
        OnAccept = function(_, name)
            ns.Safe(function()
                ns.Set("miniAsked", true)
                ns.Set("miniBag", true)
                if name then
                    C_AddOns.DisableAddOn(name)
                    W.AskReload(name .. " is turned off. Stash can take the buttons after a reload.")
                end
            end)
        end,
        OnCancel = function(_, _, reason)
            if reason == "clicked" then ns.Safe(function() ns.Set("miniAsked", true) ns.Set("miniBag", false) end) end
        end,
    }
    local text = "Should Stash keep your minimap buttons in his bag? Hover the rat on the minimap and they come out."
    if other then text = text .. "\n\n" .. other .. " does that now. It gets turned off, and the game has to reload."
    elseif count then text = text .. "\n\nHe found " .. count .. "." end
    StaticPopup_Show("PACKRAT_BUTTONS", text, nil, other)
end
local function offer()
    if ns.Get("miniAsked") or ns.Get("miniBag") or not ns.Get("minimap") then return end
    if InCombatLockdown() or ns.Welcome.First() then C_Timer.After(20, function() ns.Safe(offer) end) return end
    local count = 0
    for _, b in ipairs({ Minimap:GetChildren() }) do if wanted(b) and b:IsShown() then count = count + 1 end end
    if rival() or count >= 3 then ask(count) end
end

ns.On("PLAYER_LOGIN", function()
    -- Some addons make their button late.
    for _, after in ipairs({ 1, 4, 10, 25 }) do C_Timer.After(after, function() ns.Safe(gather) end) end
    C_Timer.After(12, function() ns.Safe(offer) end)
end)
ns.On("ADDON_LOADED", function() if MiniBag.Active() then gatherSoon() end end)
ns.On("PACKRAT_SETTING", function(key, value)
    if key == "miniNames" then layoutSoon() return end
    if key ~= "miniBag" and key ~= "minimap" then return end
    -- Turned on in the options while another addon does it.
    if key == "miniBag" and value and rival() and ns.Get("miniAsked") then ask() end
    gather()
end)
ns.On("BAG_UPDATE_DELAYED", function() if drawer and drawer:IsShown() then layoutSoon() end end)
ns.Command("buttons", "keep the minimap buttons of other addons in Stash's bag, or let them out again", function()
    ns.Set("miniAsked", true)
    ns.Set("miniBag", not ns.Get("miniBag"))
    ns.Print(ns.Get("miniBag") and (rival() and "turn off " .. rival() .. " first." or "hover the rat on the minimap to see your buttons.") or "your minimap buttons are back on the minimap.")
end)
