-- Lets you drag the game's bag windows by their title, and puts the reagent
-- bag where you want it beside the combined bag.
local _, ns = ...
local BagWindows = {}
ns.BagWindows = BagWindows

local TARGETS = { combined = "ContainerFrameCombinedBags", backpack = "ContainerFrame1", bar = "BagsBar" }
BagWindows.DOCKS = {
    { "game", "Where the game puts it" },
    { "leftBottom", "Left, at the bottom", "BOTTOMRIGHT", "BOTTOMLEFT", -12, 0 },
    { "leftTop", "Left, at the top", "TOPRIGHT", "TOPLEFT", -12, 0 },
    { "rightBottom", "Right, at the bottom", "BOTTOMLEFT", "BOTTOMRIGHT", 12, 0 },
    { "rightTop", "Right, at the top", "TOPLEFT", "TOPRIGHT", 12, 0 },
    { "aboveLeft", "Above, left side", "BOTTOMLEFT", "TOPLEFT", 0, 12 },
    { "aboveRight", "Above, right side", "BOTTOMRIGHT", "TOPRIGHT", 0, 12 },
    { "belowLeft", "Below, left side", "TOPLEFT", "BOTTOMLEFT", 0, -12 },
    { "belowRight", "Below, right side", "TOPRIGHT", "BOTTOMRIGHT", 0, -12 },
}

local waiting = false -- work the game blocked during combat

local function blocked(frame)
    if not InCombatLockdown() then return false end
    waiting = true
    return not frame.IsProtected or frame:IsProtected()
end

local function saved(key) return ns.db.points["bag:" .. key] end

-- The game scales its bags to fit, so positions are kept in screen units.
local function place(key, frame)
    local point = saved(key)
    if not point or not frame:IsShown() or blocked(frame) then return end
    local scale = frame:GetScale()
    frame:ClearAllPoints()
    frame:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", point[1] / scale, point[2] / scale)
end

local function dock()
    local combined, reagent = ContainerFrameCombinedBags, nil
    if not (combined and combined:IsShown()) then return end
    for _, frame in ipairs(ns.BagFrames.All()) do
        if frame ~= combined and frame:IsShown() and frame.GetBagID and frame:GetBagID() == Enum.BagIndex.ReagentBag then
            reagent = frame
        end
    end
    if not reagent or blocked(reagent) then return end
    for _, choice in ipairs(BagWindows.DOCKS) do
        if choice[1] == ns.Get("reagentDock") and choice[3] then
            reagent:ClearAllPoints()
            reagent:SetPoint(choice[3], combined, choice[4], choice[5], choice[6])
        end
    end
end

local applying = false
local function apply()
    if applying or not ns.db then return end
    applying = true
    if ns.Get("moveBags") then
        for key, name in pairs(TARGETS) do
            if _G[name] then ns.Safe(place, key, _G[name]) end
        end
    end
    ns.Safe(dock)
    applying = false
end

local function relayout()
    if InCombatLockdown() then waiting = true return end
    if UpdateContainerFrameAnchors then UpdateContainerFrameAnchors() else apply() end
end

-- The title is covered by a button that opens the bag menu: drag that one.
local function handleOf(key, frame)
    if key == "bar" then return frame end
    for _, child in ipairs({ frame:GetChildren() }) do
        if child.routeToSibling == "PortraitButton" then return child end
    end
    if frame.TitleContainer then frame.TitleContainer:EnableMouse(true) end
    return frame.TitleContainer
end

local armed = {}
local function arm()
    for key, name in pairs(TARGETS) do
        local frame = _G[name]
        local handle = frame and not armed[key] and not InCombatLockdown() and handleOf(key, frame)
        if handle then
            armed[key] = true
            frame:SetMovable(true)
            frame:SetClampedToScreen(true)
            handle:RegisterForDrag("LeftButton")
            local moving = false
            handle:HookScript("OnDragStart", function()
                if not ns.Get("moveBags") or blocked(frame) then return end
                moving = true
                frame:StartMoving()
            end)
            handle:HookScript("OnDragStop", function()
                if not moving or blocked(frame) then return end
                moving = false
                frame:StopMovingOrSizing()
                local scale = frame:GetScale()
                if frame:GetRight() then
                    ns.db.points["bag:" .. key] = { frame:GetRight() * scale, frame:GetBottom() * scale }
                end
                apply()
            end)
        end
    end
end

function BagWindows.Reset()
    for key in pairs(TARGETS) do ns.db.points["bag:" .. key] = nil end
    relayout()
end

ns.On("PLAYER_LOGIN", function()
    arm()
    if UpdateContainerFrameAnchors then hooksecurefunc("UpdateContainerFrameAnchors", apply) end
    if ContainerFrame_GenerateFrame then hooksecurefunc("ContainerFrame_GenerateFrame", function() arm() apply() end) end
end)
ns.On("PLAYER_ENTERING_WORLD", function() arm() apply() end)
ns.On("PLAYER_REGEN_ENABLED", function()
    if waiting then waiting = false arm() relayout() end
end)
ns.On("PACKRAT_SETTING", function(key) if key == "reagentDock" or key == "moveBags" then relayout() end end)
