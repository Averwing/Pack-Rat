-- A silent mark when the bags are full: on the game's backpack button, on the
-- pocket and on our minimap button. The button is built so that addons that gather
-- minimap buttons leave it alone; should one take it anyway, or should it be
-- hidden, the mark sits on the minimap itself.
local _, ns = ...
local Items, W = ns.Items, ns.W

local marks = {}
local loose -- the one on the minimap itself
local function markOn(button, size, corner, x, y)
    if not button or marks[button] then return marks[button] end
    local m = CreateFrame("Frame", nil, button)
    m:SetSize(size, size)
    m:SetPoint("CENTER", button, corner, x, y)
    m:SetFrameLevel(button:GetFrameLevel() + 10)
    m.art = W.Put(m, "full", "OVERLAY", size)
    m.art:SetPoint("CENTER")
    m.number = m:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    m.number:SetPoint("CENTER", 0, 0)
    m:Hide()
    marks[button] = m
    return m
end

-- Is our minimap button out of sight, or somewhere else than on the minimap?
local function buttonGone()
    local b = ns.MiniButton
    return not b or b:GetParent() ~= ns.MiniHolder or not b:IsShown()
end

-- Where our button would be. It is not a button and has no name, so the
-- gathering addons leave it alone.
local function placeLoose()
    local angle, radius = math.rad(ns.Get("minimapAngle")), Minimap:GetWidth() / 2 + 4
    loose:ClearAllPoints()
    loose:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function refresh()
    if not ns.db then return end
    local backpack = markOn(MainMenuBarBackpackButton, 24, "TOPRIGHT", -6, -6)
    markOn(PackRatPocket, 20, "TOPLEFT", 0, 0)
    markOn(ns.MiniButton, 18, "TOPRIGHT", -4, -4)
    loose = markOn(Minimap, 24, "CENTER", 0, 0)
    if ns.MiniButton then loose:SetFrameStrata(ns.MiniButton:GetFrameStrata()) end -- above quest markers
    placeLoose()
    -- Turned off by the player: only when there is no bag icon to see either.
    local wanted = buttonGone() and (ns.Get("minimap") or not (backpack and MainMenuBarBackpackButton:IsVisible()))
    local mode = ns.Get("fullMark")
    local free, total = Items.FreeSlots()
    local known = mode ~= "off" and total > 0 -- right after login the bags are not there yet
    local full = known and free == 0
    local few = known and not full and mode == "nearly" and free <= ns.Get("cleanupFree")
    for _, m in pairs(marks) do
        m:SetShown((full or few) and (m ~= loose or wanted))
        if full or few then
            W.Art(m.art, full and "full" or "few")
            m.number:SetText(few and free or "")
        end
    end
end

local soon = ns.Debounce(0.1, refresh)
for _, event in ipairs({ "PACKRAT_READY", "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "PACKRAT_SETTING" }) do ns.On(event, soon) end

-- The gathering addons take the button some time after login.
ns.On("PACKRAT_READY", function()
    C_Timer.After(0, function()
        local b = ns.MiniButton
        if not b then return end
        hooksecurefunc(b, "SetParent", soon)
        b:HookScript("OnShow", soon)
        b:HookScript("OnHide", soon)
    end)
end)
