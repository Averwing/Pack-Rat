-- /waypoint: spots of your own on the world map and minimap, and the arrow and map
-- path lead you there, with flights, boats, zeppelins and the tower climb.
--
-- Shared with Long Overdue. While PackRat_Waypoints exists, Long Overdue keeps no
-- waypoints, draws no waypoint pins and sends every /waypoint here. Both use the same
-- slash key, so there is only one /waypoint. Never call LongOverdue_Waypoints from here:
-- it passes every call back to Pack Rat.
local _, ns = ...
local Waypoints = {}
ns.Waypoints = Waypoints

local KEY, COMMAND = "PACKRAT_WAYPOINT", "/waypoint"
local ARRIVE, AWAY = 10, 25 -- yards: reached it, and far enough away to count as setting off
local MOST = 50
local list = {}   -- { id, map, x, y (0 to 100), name, from, away, spot }, in the order added
local active      -- the one the arrow was sent to
local nextId = 0
local ready = false
local waiting = {} -- calls that came before the saved settings were loaded

---------------------------------------------------------------- saving, per character
local function saved()
    local me = ns.Storage and ns.Storage.Me()
    if not (ns.db and me) then return nil end
    ns.db.waypoints = type(ns.db.waypoints) == "table" and ns.db.waypoints or {}
    ns.db.waypoints[me] = type(ns.db.waypoints[me]) == "table" and ns.db.waypoints[me] or {}
    return ns.db.waypoints[me]
end

local function save()
    local out = saved()
    if not out then return end
    wipe(out)
    for _, w in ipairs(list) do
        out[#out + 1] = { w.map, w.x, w.y, w.name, w.from, on = (w == active) or nil }
    end
end

---------------------------------------------------------------- where things are
local function zoneName(map)
    local info = map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    return info and info.name or ("map #" .. tostring(map))
end

local function spotOf(w)
    if not w.spot then
        local zone = zoneName(w.map)
        w.spot = { map = w.map, x = w.x, y = w.y, name = w.name, zone = zone, waypoint = w.id,
            label = ("%s: %s (%.1f, %.1f)"):format(w.name, zone, w.x, w.y) }
    end
    return w.spot
end

-- Yards from you, or nil on another continent or when the game won't say.
local function distance(w)
    local land, north, west = ns.MapPath.World(w.map, w.x / 100, w.y / 100)
    local here, n2, w2 = ns.MapPath.Standing()
    if not land or not here or land ~= here then return nil end
    return math.sqrt((north - n2) ^ 2 + (west - w2) ^ 2)
end

local function describe(w)
    return ("%s, %s %.1f, %.1f"):format(w.name, zoneName(w.map), w.x, w.y)
end

local function index(w)
    for i, item in ipairs(list) do if item == w then return i end end
end

local function byId(id)
    for _, w in ipairs(list) do if w.id == id then return w end end
end

---------------------------------------------------------------- zones by name
local zones
local function allZones()
    if zones then return zones end
    zones = {}
    local kids = C_Map.GetMapChildrenInfo and C_Map.GetMapChildrenInfo(947, nil, true)
    local ZONE = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
    local CONTINENT = Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2
    for _, info in ipairs(kids or {}) do
        -- zones (cities are zones too) and continents; not dungeons or small inside maps
        if info.mapID and info.name and (info.mapType == ZONE or info.mapType == CONTINENT) then
            local name = info.name:lower()
            if not zones[name] then zones[name] = info.mapID end
        end
    end
    return zones
end

local function findZone(text)
    local want = strtrim(text):lower()
    if want == "" then return nil end
    local all = allZones()
    if all[want] then return all[want] end
    local found
    for name, map in pairs(all) do
        if name:sub(1, #want) == want then
            if found and found ~= map then return nil, "more than one zone starts with \"" .. strtrim(text) .. "\"" end
            found = map
        end
    end
    if not found then return nil, "I don't know a zone called \"" .. strtrim(text) .. "\"" end
    return found
end

-- "61.4 22.4", "61.4, 22.4 Name", "Tirisfal Glades 61.4 22.4 Name", "#1420 61.4 22.4".
-- Returns map, x, y (0 to 100), name, or nil and what's wrong.
local function parse(text)
    local map, why
    local id, rest = text:match("^#(%d+)%s+(.*)$")
    if id then
        map = tonumber(id)
        if not (C_Map.GetMapInfo and C_Map.GetMapInfo(map)) then return nil, "there's no map #" .. id end
        text = rest
    end
    local zone, x, y, name = text:match("^(.-)%s*(%d+%.?%d*)%s*[,%s]%s*(%d+%.?%d*)%s*(.*)$")
    x, y = tonumber(x), tonumber(y)
    if not x or not y then return nil, "type the spot as two numbers, like " .. COMMAND .. " 61.4 22.4" end
    if x > 100 or y > 100 then return nil, "map coordinates go from 0 to 100" end
    zone = strtrim(zone or "")
    if not map then
        if zone ~= "" then
            map, why = findZone(zone)
            if not map then return nil, why end
        else
            map = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
            if not map then return nil, "the game won't say which map you're on, so add the zone name" end
        end
    elseif zone ~= "" then
        name = strtrim(zone .. " " .. (name or ""))
    end
    name = strtrim(name or "")
    if name == "" then name = nil end
    return map, x, y, name
end

---------------------------------------------------------------- keeping the list
local refresh -- redraws the pins

local function remember(map, x, y, name, from)
    if #list >= MOST then return nil, "you have " .. MOST .. " waypoints already. " .. COMMAND .. " clear removes them" end
    if not ns.MapPath.World(map, x / 100, y / 100) then return nil, "the game can't place that spot in the world" end
    nextId = nextId + 1
    local w = { id = nextId, map = map, x = x, y = y, name = name or ("Waypoint " .. (#list + 1)), from = from }
    local yards = distance(w)
    w.away = not yards or yards > AWAY
    list[#list + 1] = w
    return w
end

local function go(w, quiet)
    active = w
    ns.Places.Lead(spotOf(w))
    save()
    refresh()
    if not quiet then
        ns.Print("Guiding you to " .. describe(w) .. ".")
        local legs = ns.MapPath.Journey and ns.MapPath.Journey(spotOf(w))
        local words = legs and ns.MapPath.Directions and ns.MapPath.Directions(legs)
        if type(words) == "string" and words ~= "" then ns.Print((words:gsub("^%l", string.upper):gsub("[^%.]$", "%0."))) end
    end
end

local function stopIfGuiding(w)
    if active == w then
        active = nil
        local tracked = ns.Places.Tracked()
        if tracked and tracked.waypoint == w.id then ns.Places.Stop() end
    end
end

local function forget(w)
    local i = index(w)
    if not i then return false end
    table.remove(list, i)
    stopIfGuiding(w)
    local offered = ns.Places.Offered and ns.Places.Offered()
    if offered and offered.waypoint == w.id then ns.Places.Stop() end
    save()
    refresh()
    return true
end

local function clearAll()
    local count = #list
    if active then stopIfGuiding(active) end
    wipe(list)
    local offered = ns.Places.Offered and ns.Places.Offered()
    if offered and offered.waypoint then ns.Places.Stop() end
    save()
    refresh()
    return count
end

-- The one to suggest next: the closest in your zone, then on this continent, then the newest.
local function closest()
    local mine = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local best, bestYards, here, hereYards
    for _, w in ipairs(list) do
        local yards = distance(w)
        if yards and (not bestYards or yards < bestYards) then best, bestYards = w, yards end
        if w.map == mine and (not hereYards or (yards or 1e9) < hereYards) then here, hereYards = w, yards or 1e9 end
    end
    return here or best or list[#list]
end

---------------------------------------------------------------- pins
local mapPins, miniPins = {}, {}
local ICON = "Interface\\AddOns\\PackRat\\Textures\\Icon"

local function canvas()
    return WorldMapFrame and WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child
end

local function pinFor(pool, parent, i, size)
    local pin = pool[i]
    if not pin then
        pin = CreateFrame("Frame", nil, parent)
        pin:SetSize(size, size)
        pin.art = pin:CreateTexture(nil, "OVERLAY")
        pin.art:SetAllPoints()
        pin.art:SetTexture(ICON)
        pin:EnableMouse(true)
        pin:SetScript("OnEnter", function(self)
            local w = self.w
            if not w then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(w.name)
            GameTooltip:AddLine(("%s %.1f, %.1f"):format(zoneName(w.map), w.x, w.y), 1, 1, 1)
            local yards = distance(w)
            if yards then GameTooltip:AddLine(("%d yards"):format(yards + 0.5), 1, 1, 1) end
            GameTooltip:AddLine(active == w and "The arrow points here." or "Click to be guided here.", 0.7, 0.7, 0.7)
            GameTooltip:AddLine("Right-click to remove it.", 0.7, 0.7, 0.7)
            GameTooltip:Show()
        end)
        pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
        pin:SetScript("OnMouseUp", function(self, which)
            GameTooltip:Hide()
            local w = self.w
            if not (w and index(w)) then return end
            if which == "RightButton" then
                forget(w)
                ns.Print("Removed " .. w.name .. ".")
            else ns.Safe(go, w) end
        end)
        pool[i] = pin
    end
    return pin
end

local function drawMap()
    local child = canvas()
    local used = 0
    if child and WorldMapFrame:IsShown() then
        local shown = WorldMapFrame:GetMapID()
        local scale = WorldMapFrame.GetCanvasScale and WorldMapFrame:GetCanvasScale() or 1
        for _, w in ipairs(list) do
            -- The one the arrow points at already has Pack Rat's own mark.
            if w ~= active or not ns.Places.Tracked() then
                local x, y
                if shown == w.map and not ns.MapPath.Stitched() then x, y = w.x / 100, w.y / 100
                else
                    local ox, oy, beyond = ns.MapPath.OnMap(shown, spotOf(w))
                    if not beyond then x, y = ox, oy end
                end
                if x and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
                    used = used + 1
                    local pin = pinFor(mapPins, child, used, 24)
                    pin.w = w
                    pin:SetFrameStrata("TOOLTIP")
                    pin:SetFrameLevel(ns.MapPath.Level(8990, 10))
                    pin:SetScale(1 / (scale > 0 and scale or 1))
                    pin:ClearAllPoints()
                    pin:SetPoint("CENTER", child, "TOPLEFT", child:GetWidth() * x / pin:GetScale(), -child:GetHeight() * y / pin:GetScale())
                    pin:Show()
                end
            end
        end
    end
    for i = used + 1, #mapPins do mapPins[i]:Hide() mapPins[i].w = nil end
end

local function drawMini()
    local used = 0
    local radius = Minimap and C_Minimap and C_Minimap.GetViewRadius and C_Minimap.GetViewRadius()
    if ns.Hidden(radius) then radius = nil end
    local here, north, west = ns.MapPath.Standing()
    if #list > 0 and radius and radius > 0 and here then
        local facing = 0
        if GetCVarBool and GetCVarBool("rotateMinimap") then facing = ns.Facing() end
        if facing then
            local cos, sin = math.cos(facing), math.sin(facing)
            local half = Minimap:GetWidth() / 2
            local square = GetMinimapShape and GetMinimapShape() == "SQUARE"
            for _, w in ipairs(list) do
                local land, n, wst = ns.MapPath.World(w.map, w.x / 100, w.y / 100)
                if land == here then
                    local up, right = n - north, west - wst
                    local x, y = (right * cos + up * sin) / radius, (up * cos - right * sin) / radius
                    -- Past the edge: held at the rim, so you can see which way.
                    local far = square and math.max(math.abs(x), math.abs(y)) or math.sqrt(x * x + y * y)
                    if far > 1 then x, y = x / far, y / far end
                    used = used + 1
                    local pin = pinFor(miniPins, Minimap, used, 14)
                    pin.w = w
                    pin:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 5)
                    pin:SetAlpha(far > 1 and 0.6 or 1)
                    pin:ClearAllPoints()
                    pin:SetPoint("CENTER", Minimap, "CENTER", x * half, y * half)
                    pin:Show()
                end
            end
        end
    end
    for i = used + 1, #miniPins do miniPins[i]:Hide() miniPins[i].w = nil end
end

refresh = function()
    ns.Safe(drawMap)
    ns.Safe(drawMini)
end

---------------------------------------------------------------- the command
local HELP = {
    COMMAND .. " 61.4 22.4  puts a waypoint on your current map",
    COMMAND .. " Tirisfal Glades 61.4 22.4 Cage  in another zone, with a name",
    COMMAND .. " #1420 61.4 22.4  by map number",
    COMMAND .. " list  shows your waypoints",
    COMMAND .. " go 2  points the arrow at waypoint 2",
    COMMAND .. " remove 2  removes waypoint 2",
    COMMAND .. " clear  removes them all",
}

local function pick(rest)
    local n = tonumber(rest)
    local w = n and list[n]
    if not w then ns.Print(#list == 0 and "You have no waypoints." or ("Pick a number from 1 to " .. #list .. ". " .. COMMAND .. " list shows them.")) end
    return w
end

local function command(text)
    text = strtrim(text or "")
    local word, rest = text:match("^(%S*)%s*(.-)$")
    word = (word or ""):lower()
    if text == "" or word == "help" then
        for _, line in ipairs(HELP) do ns.Print(line) end
    elseif word == "list" then
        if #list == 0 then ns.Print("You have no waypoints.") return end
        for i, w in ipairs(list) do
            local yards = distance(w)
            local tracked = ns.Places.Tracked()
            ns.Print(("%d. %s%s%s"):format(i, describe(w), yards and (", %d yards"):format(yards + 0.5) or "",
                (w == active and tracked and tracked.waypoint == w.id) and " (the arrow points here)" or ""))
        end
    elseif word == "clear" then
        local count = clearAll()
        ns.Print(count == 1 and "Removed your waypoint." or ("Removed %d waypoints."):format(count))
    elseif word == "remove" or word == "delete" or word == "del" then
        local w = pick(rest)
        if w then forget(w) ns.Print("Removed " .. w.name .. ".") end
    elseif word == "go" then
        local w = pick(rest)
        if w then go(w) end
    else
        local map, x, y, name = parse(text)
        if not map then ns.Print("Can't add that waypoint: " .. x .. ".") return end
        local w, why = remember(map, x, y, name, "Pack Rat")
        if not w then ns.Print("Can't add that waypoint: " .. why .. ".") return end
        go(w)
    end
end

---------------------------------------------------------------- for other add-ons
local function add(map, x, y, title, from, quiet)
    map, x, y = tonumber(map), tonumber(x), tonumber(y)
    if not map or not x or not y or x < 0 or x > 1 or y < 0 or y > 1 or not (C_Map.GetMapInfo and C_Map.GetMapInfo(map)) then
        return nil, "bad spot"
    end
    title = type(title) == "string" and title ~= "" and title:sub(1, 60) or nil
    local w, why = remember(map, x * 100, y * 100, title, type(from) == "string" and from or nil)
    if not w then return nil, why end
    if quiet then save() refresh() else go(w) end
    return w.id
end

-- Created as the files load, so Long Overdue finds it whenever it looks.
PackRat_Waypoints = {
    version = 1,
    Add = function(map, x, y, title, from, quiet)
        if not ready then
            waiting[#waiting + 1] = { map, x, y, title, from, quiet }
            nextId = nextId + 1 -- an id to hand back now; the real one comes once loaded
            return nextId
        end
        local ok, id, why = pcall(add, map, x, y, title, from, quiet)
        if ok then return id, why end
        return nil, "error"
    end,
    Remove = function(id)
        local w = byId(id)
        return w and forget(w) or false
    end,
    Clear = function() return clearAll() end,
    List = function()
        local out = {}
        for _, w in ipairs(list) do out[#out + 1] = { id = w.id, map = w.map, x = w.x / 100, y = w.y / 100, title = w.name } end
        return out
    end,
    Command = function(text) ns.Safe(command, text) end,
}

---------------------------------------------------------------- start up
-- Another add-on's command that is also /waypoint, if there is one.
local function takenBy()
    for key in pairs(SlashCmdList) do
        if key ~= KEY then
            for i = 1, 20 do
                local word = _G["SLASH_" .. key .. i]
                if type(word) == "string" and word:lower() == COMMAND then return key end
            end
        end
    end
end

local function load()
    local back
    for _, rec in ipairs(saved() or {}) do
        if type(rec) == "table" and tonumber(rec[1]) and tonumber(rec[2]) and tonumber(rec[3]) then
            local w = remember(tonumber(rec[1]), tonumber(rec[2]), tonumber(rec[3]), rec[4], rec[5])
            if w and rec.on then back = w end
        end
    end
    ready = true
    for _, call in ipairs(waiting) do pcall(add, unpack(call, 1, 6)) end
    wipe(waiting)
    save()
    -- After a reload the arrow carries on to the one it was pointing at.
    if back and not ns.Places.Tracked() then go(back, true) else refresh() end
end

ns.On("PLAYER_LOGIN", function()
    local other = takenBy()
    if other then
        ns.Print(COMMAND .. " belongs to another add-on, so Pack Rat's waypoints can't use it.")
    else
        if not _G["SLASH_" .. KEY .. "1"] then _G["SLASH_" .. KEY .. "1"] = COMMAND end
        -- Long Overdue's handler may be here already. Both send the command to Pack Rat.
        if not SlashCmdList[KEY] then SlashCmdList[KEY] = function(text) PackRat_Waypoints.Command(text) end end
    end
    -- The map and the player's position settle a moment after login.
    C_Timer.After(1, function() ns.Safe(load) end)
    C_Timer.NewTicker(0.5, function()
        if not ready then return end
        ns.Safe(drawMini)
        if not active then return end
        local tracked = ns.Places.Tracked()
        -- You closed the arrow or picked something else: the waypoint stays, unguided.
        if not (tracked and tracked.waypoint == active.id) then
            active = nil
            save()
            refresh()
            return
        end
        local yards = distance(active)
        if not yards then return end
        if yards > AWAY then active.away = true end
        if yards <= ARRIVE and active.away then
            local done = active
            ns.Print("You reached " .. done.name .. ".")
            forget(done)
            local after = closest()
            if after then
                ns.Print("Next, if you like: " .. describe(after) .. ".")
                ns.Places.Offer(spotOf(after), "You reached " .. done.name .. ". This could be next.",
                    function() if index(after) then go(after) end end)
            end
        end
    end)
    if WorldMapFrame and WorldMapFrame.HookScript then
        local since = 0
        local watch = CreateFrame("Frame", nil, WorldMapFrame)
        watch:SetScript("OnUpdate", function(_, elapsed)
            since = since + (elapsed or 0)
            if since < 0.2 then return end
            since = 0
            if #list > 0 or #mapPins > 0 then ns.Safe(drawMap) end
        end)
        if hooksecurefunc and WorldMapFrame.OnMapChanged then hooksecurefunc(WorldMapFrame, "OnMapChanged", function() ns.Safe(drawMap) end) end
    end
end)
