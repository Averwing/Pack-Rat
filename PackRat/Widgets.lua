-- Building blocks shared by the windows.
local _, ns = ...
local Items = ns.Items
local W = ns.W

local BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1,
}

-- Drag to move; the position is saved under key. A frame that grows upward is
-- remembered by its bottom edge.
local movers = {}
function W.Movable(frame, handle, key, default, options)
    options = options or {}
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    local function up() return options.growsUp and options.growsUp() end
    function frame:Place()
        local saved = ns.db.points[key]
        self:ClearAllPoints()
        if saved then self:SetPoint(up() and "BOTTOMLEFT" or "TOPLEFT", UIParent, "BOTTOMLEFT", saved[1], up() and saved[3] or saved[2])
        else self:SetPoint(unpack(default)) end
    end
    local function stop()
        frame:StopMovingOrSizing()
        local left, top, bottom = frame:GetLeft(), frame:GetTop(), frame:GetBottom()
        if not left then return end
        ns.db.points[key] = { left, top, bottom }
        frame:Place()
    end
    handle:SetScript("OnDragStart", function()
        if not options.mayMove or options.mayMove() then frame:StartMoving() end
    end)
    handle:SetScript("OnDragStop", stop)
    frame.StopDrag = stop
    -- Follows the mouse until the button is let go. For buttons that may hide or
    -- change while dragging: those never hear that the drag has ended.
    local watch
    function frame.DragAlong()
        if options.mayMove and not options.mayMove() then
            if options.locked then ns.Print(options.locked) end
            return
        end
        GameTooltip:Hide()
        frame:StartMoving()
        watch = watch or CreateFrame("Frame")
        watch:SetScript("OnUpdate", function()
            if IsMouseButtonDown("LeftButton") then return end
            watch:SetScript("OnUpdate", nil)
            stop()
        end)
    end
    movers[#movers + 1] = { frame = frame, key = key, label = options.label, stop = stop, below = options.below,
        hide = options.hide, off = options.off or false, hideText = options.hideText }
end

function W.ResetPositions()
    ns.db.points = {}
    for _, mover in ipairs(movers) do mover.frame:Place() end
end

-- To move things: a blue box over each labelled frame, to drag it by. Comes up
-- in the game's Edit Mode, or with W.MoveMode.
local moving, boxes = false, nil
local function boxMenu(mover)
    local items = { { title = mover.label } }
    if mover.hide then items[#items + 1] = { text = mover.hideText, func = function() ns.Set(mover.hide, mover.off) boxes(true) end } end
    items[#items + 1] = { text = "Put it back where it was at first", func = function() ns.db.points[mover.key] = nil mover.frame:Place() end }
    items[#items + 1] = { text = "All options", func = function() W.MoveMode(false) ns.OpenOptions() end }
    W.Menu(mover.box, items)
end
function boxes(on)
    for _, mover in ipairs(movers) do
        if mover.label then
            local on = on and (not mover.hide or ns.Get(mover.hide) ~= mover.off) or false
            if not mover.box and on then
                local box = CreateFrame("Frame", nil, mover.frame, "BackdropTemplate")
                box:SetBackdrop(BACKDROP)
                box:SetPoint("TOPLEFT")
                box:SetPoint("BOTTOMRIGHT", 0, -(mover.below or 0))
                box:SetFrameStrata("FULLSCREEN") -- above party frames and the like
                box:SetBackdropColor(0.08, 0.28, 0.62, 0.78)
                box:SetBackdropBorderColor(0.45, 0.75, 1)
                box:EnableMouse(true)
                box:RegisterForDrag("LeftButton")
                box:SetScript("OnDragStart", function() mover.frame:StartMoving() end)
                box:SetScript("OnDragStop", mover.stop)
                box:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then ns.Safe(boxMenu, mover) end end)
                box:SetScript("OnEnter", function() W.Hint(box, mover.label, "Drag to move. Right-click for more.") end)
                box:SetScript("OnLeave", function() GameTooltip:Hide() end)
                local text = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
                text:SetPoint("CENTER")
                text:SetText(mover.label)
                mover.box = box
            end
            if mover.box then mover.box:SetShown(on) end
        end
    end
    ns.Fire("PACKRAT_EDIT", on)
end

local bar
function W.MoveMode(on)
    if on == moving then return end
    moving = on
    if on then
        if SettingsPanel and SettingsPanel:IsShown() and not InCombatLockdown() then HideUIPanel(SettingsPanel) end
        if not bar then
            bar = W.Panel("PackRatMoveBar")
            bar:SetSize(330, 66)
            bar:SetPoint("TOP", 0, -40)
            bar:SetFrameStrata("FULLSCREEN")
            local text = W.Text(bar, "big")
            text:SetPoint("TOP", 0, -10)
            text:SetText("Drag the blue boxes where you want them")
            W.Button(bar, "Done", 90, function() W.MoveMode(false) end):SetPoint("BOTTOM", 0, 8)
            bar:SetScript("OnHide", function() W.MoveMode(false) end) -- Escape
            tinsert(UISpecialFrames, "PackRatMoveBar")
        end
        bar:Show()
    elseif bar then bar:Hide() end
    boxes(on)
end
ns.Command("move", "move the pocket and the roll bars", function() W.MoveMode(not moving) end)
ns.On("PACKRAT_READY", function()
    if not EventRegistry then return end
    EventRegistry:RegisterCallback("EditMode.Enter", function() W.MoveMode(false) ns.Safe(boxes, true) end, W)
    EventRegistry:RegisterCallback("EditMode.Exit", function() ns.Safe(boxes, false) end, W)
end)

-- A soft golden edge that breathes, around something to look at.
function W.Glow(parent, thick)
    local g = CreateFrame("Frame", nil, parent)
    g:SetAllPoints()
    g:SetFrameLevel(parent:GetFrameLevel() + 6)
    g:EnableMouse(false)
    local width = thick or 3
    local wash = g:CreateTexture(nil, "ARTWORK") -- a warm light over the picture
    wash:SetAllPoints()
    wash:SetColorTexture(1, 0.8, 0.25, 0.2)
    for ring = 0, 1 do
        local out = ring * width
        local function edge(from, to, x1, y1, x2, y2, tall)
            local t = g:CreateTexture(nil, "OVERLAY")
            t:SetColorTexture(1, 0.82, 0.3, ring == 0 and 1 or 0.55)
            t:SetPoint(from, x1, y1)
            t:SetPoint(to, x2, y2)
            if tall then t:SetWidth(width) else t:SetHeight(width) end
        end
        edge("TOPLEFT", "TOPRIGHT", -out, out, out, out)
        edge("BOTTOMLEFT", "BOTTOMRIGHT", -out, -out, out, -out)
        edge("TOPLEFT", "BOTTOMLEFT", -out, out, -out, -out, true)
        edge("TOPRIGHT", "BOTTOMRIGHT", out, out, out, -out, true)
    end
    -- His magnifying glass stays put while the edge breathes.
    local lens = CreateFrame("Frame", nil, parent)
    lens:SetSize(26, 26)
    lens:SetPoint("TOPLEFT", -9, 9)
    lens:SetFrameLevel(parent:GetFrameLevel() + 7)
    -- a dark one behind it, so it stands out on any picture
    local shade = W.Put(lens, "lens", "ARTWORK", 30)
    shade:SetPoint("CENTER")
    shade:SetVertexColor(0, 0, 0)
    W.Put(lens, "lens", "OVERLAY", 26):SetPoint("CENTER")
    lens:Hide()
    g:SetScript("OnShow", function() lens:Show() end)
    g:SetScript("OnHide", function() lens:Hide() end)
    g:SetScript("OnUpdate", function(self) self:SetAlpha(0.65 + 0.35 * math.abs(math.sin(GetTime() * 2.2))) end)
    g:Hide()
    return g
end

-- A square item icon with a count and a quality border.
function W.Icon(parent, size)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(size, size)
    b:SetBackdrop(BACKDROP)
    b:SetBackdropColor(0, 0, 0, 0.45)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    function b:SetItem(icon, count, quality)
        self.icon:SetTexture(icon)
        self.count:SetText(count and count > 1 and count or "")
        if quality and quality ~= 1 then
            local r, g, bl = Items.Color(quality)
            self:SetBackdropBorderColor(r, g, bl, 1)
        else
            self:SetBackdropBorderColor(0.42, 0.28, 0.16, 1)
        end
    end
    return b
end

-- A colored frame with a soft glow inside, for quest items: yellow like the
-- game's own, light blue for repeatable quests.
local HUES = { quest = { 1, 0.82, 0.1 }, ["repeat"] = { 0.35, 0.8, 1 } }
function W.Hue(parent, layer)
    local parts = {}
    local function part(a, b, thick, inset, alpha)
        local t = parent:CreateTexture(nil, layer or "OVERLAY")
        t:SetPoint(a, a:find("LEFT") and inset or -inset, a:find("TOP") and -inset or inset)
        t:SetPoint(b, b:find("LEFT") and inset or -inset, b:find("TOP") and -inset or inset)
        if a:sub(1, 3) == b:sub(1, 3) then t:SetHeight(thick) else t:SetWidth(thick) end
        t.strength = alpha
        parts[#parts + 1] = t
    end
    for ring, look in ipairs({ { 2, 0, 1 }, { 2, 2, 0.45 }, { 2, 4, 0.2 } }) do
        local thick, inset, alpha = look[1], look[2], look[3]
        part("TOPLEFT", "TOPRIGHT", thick, inset, alpha)
        part("BOTTOMLEFT", "BOTTOMRIGHT", thick, inset, alpha)
        part("TOPLEFT", "BOTTOMLEFT", thick, inset, alpha)
        part("TOPRIGHT", "BOTTOMRIGHT", thick, inset, alpha)
    end
    local hue = {}
    function hue:Set(kind)
        local color = HUES[kind]
        for _, t in ipairs(parts) do
            t:SetShown(color ~= nil)
            if color then t:SetColorTexture(color[1], color[2], color[3], t.strength) end
        end
    end
    return hue
end

function W.Tooltip(owner, link, id)
    GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
    if link then GameTooltip:SetHyperlink(link) else GameTooltip:SetItemByID(id) end
end

-- Puts an item link in the chat box when Shift is held.
function W.TryLink(link)
    if not (link and IsShiftKeyDown()) then return false end
    if ChatFrameUtil and ChatFrameUtil.InsertLink then ChatFrameUtil.InsertLink(link)
    elseif ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
    return true
end

---------------------------------------------------------------- text size
-- Text made with W.Sized follows the "text size" option.
local sized = setmetatable({}, { __mode = "k" })
function W.TextScale() return ns.Get("textSize") / 100 end
function W.Sized(text)
    local path, size, flags = text:GetFont()
    if path and size then
        sized[text] = { path, size, flags or "" }
        text:SetFont(path, size * W.TextScale(), flags or "")
    end
    return text
end
ns.On("PACKRAT_SETTING", function(key)
    if key ~= "textSize" then return end
    for text, font in pairs(sized) do text:SetFont(font[1], font[2] * W.TextScale(), font[3]) end
end)

---------------------------------------------------------------- menus
-- items: { title } | { divider = true } | { text, func, checked = fn or nil }
function W.Menu(owner, items)
    MenuUtil.CreateContextMenu(owner, function(_, root)
        for _, item in ipairs(items) do
            if item.title then root:CreateTitle(item.title)
            elseif item.divider then root:CreateDivider()
            elseif item.checked then
                root:CreateRadio(item.text, item.checked, function()
                    ns.Safe(item.func)
                    return MenuResponse.Refresh
                end)
            else
                root:CreateButton(item.text, function() ns.Safe(item.func) end)
            end
        end
    end)
end

-- Menu lines for the choices { { value, text }, ... } of one setting.
function W.Choices(key, choices, items)
    items = items or {}
    for _, choice in ipairs(choices) do
        items[#items + 1] = { text = choice[2], checked = function() return ns.Get(key) == choice[1] end,
            func = function() ns.Set(key, choice[1]) end }
    end
    return items
end

function W.Ask(question, yes)
    StaticPopupDialogs.PACKRAT_ASK = StaticPopupDialogs.PACKRAT_ASK or {
        text = "%s", button1 = YES, button2 = NO, timeout = 0, whileDead = true, hideOnEscape = true,
        OnAccept = function(_, action) ns.Safe(action) end,
    }
    StaticPopup_Show("PACKRAT_ASK", question, nil, yes)
end

-- Only a secure button may reload the game. before() runs first. A window with one in it
-- can't change in combat, so it closes when combat starts.
function W.ReloadButton(window, text, width, before)
    local b = W.Button(window, text, width, nil, "SecureActionButtonTemplate")
    b:RegisterForClicks("LeftButtonUp")
    b:SetAttribute("useOnKeyDown", false)
    b:SetAttribute("type", "macro")
    b:SetAttribute("macrotext", "/reload")
    b:SetScript("PreClick", function() ns.Safe(before) end)
    b:SetScript("PostClick", function() C_Timer.After(2, function() ns.Print("type /reload to finish.") end) end)
    ns.On("PLAYER_REGEN_DISABLED", function() window:Hide() end)
    return b
end
local again
function W.AskReload(text)
    if InCombatLockdown() then ns.Print(text .. " Type /reload after combat.") return end
    if not again then
        again = W.Panel("PackRatReload")
        again:SetSize(360, 84)
        again:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
        again:SetFrameStrata("DIALOG")
        again:EnableMouse(true)
        again.text = W.Text(again, "big")
        again.text:SetPoint("TOPLEFT", 18, -16)
        again.text:SetWidth(324)
        again.text:SetWordWrap(true)
        W.ReloadButton(again, "Reload", 90, function() end):SetPoint("BOTTOMRIGHT", -94, 14)
        W.Button(again, "Later", 70, function() again:Hide() end):SetPoint("BOTTOMRIGHT", -16, 14)
    end
    again.text:SetText(text)
    again:Show()
end

-- Asks for a whole number.
function W.AskNumber(question, value, yes)
    local function box(popup) return popup.GetEditBox and popup:GetEditBox() or popup.EditBox or popup.editBox end
    local function done(popup, action)
        local n = tonumber(box(popup):GetText())
        if n then ns.Safe(action, n) end
    end
    StaticPopupDialogs.PACKRAT_NUMBER = StaticPopupDialogs.PACKRAT_NUMBER or {
        text = "%s", button1 = OKAY, button2 = CANCEL, timeout = 0, whileDead = true, hideOnEscape = true, hasEditBox = true, maxLetters = 5,
        OnAccept = done,
        EditBoxOnEnterPressed = function(self) local popup = self:GetParent() done(popup, popup.data) popup:Hide() end,
        EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
    }
    local popup = StaticPopup_Show("PACKRAT_NUMBER", question, nil, yes)
    if popup then
        local edit = box(popup)
        edit:SetText(value or "")
        edit:HighlightText()
        edit:SetFocus()
    end
end

function W.Hint(owner, title, ...)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(title)
    for _, line in ipairs({ ... }) do GameTooltip:AddLine(line, 1, 1, 1, true) end
    GameTooltip:Show()
end

-- The modifier click that toggles "always keep".
W.KEEP_CLICKS = { { "off", "Off" }, { "altLeft", "Alt + left click" }, { "altRight", "Alt + right click" },
    { "ctrlLeft", "Ctrl + left click" }, { "ctrlRight", "Ctrl + right click" } }
function W.IsKeepClick(button)
    local want = ns.Get("keepClick")
    if want == "off" or IsShiftKeyDown() then return false end
    if (want:find("alt") ~= nil) ~= IsAltKeyDown() or (want:find("ctrl") ~= nil) ~= IsControlKeyDown() then return false end
    return want:find("Left") and button == "LeftButton" or want:find("Right") and button == "RightButton" or false
end
