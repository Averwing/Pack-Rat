-- Where a Best gear pick comes from: a mark on the world map, and the quests that lead to it.
local _, ns = ...
local Places = {}
ns.Places = Places

local LONGEST = 12 -- quests in a chain

local function db() return ns.Quests.Database() end
local function quest(id, key) return db() and db().Quest.Get(id, key) end
local function done(id) return C_QuestLog.IsQuestFlaggedCompleted(id) and true or false end

---------------------------------------------------------------- the chain
local function mine(id)
    local side = ns.Quests.Side(id)
    return not side or side == UnitFactionGroup("player")
end

-- Of several quests where one is enough: the one you did, else the first for your side.
local function either(list)
    for _, id in ipairs(list) do if done(id) then return id end end
    for _, id in ipairs(list) do if mine(id) then return id end end
end

-- Every quest up to and including this one, first step first: { id, name, done }.
function Places.Chain(questID)
    local out, seen = {}, {}
    local function add(id)
        if seen[id] or #out >= LONGEST then return end
        seen[id] = true
        local all, one = quest(id, "preQuestGroup"), quest(id, "preQuestSingle")
        for _, before in ipairs(all or {}) do add(math.abs(before)) end
        local pick = one and either(one)
        if pick then add(pick) end
        out[#out + 1] = { id = id, name = quest(id, "name") or "?", done = done(id) }
    end
    if db() then add(questID) end
    return out
end

---------------------------------------------------------------- where
local function firstSpawn(spawns)
    for zone, list in pairs(spawns or {}) do
        if list[1] then return zone, list[1][1], list[1][2] end
    end
end

-- { name, zone, x, y } of a creature or a thing in the world; x and y in percent, nil inside dungeons.
local function spot(kind, id)
    local from = db() and db()[kind]
    if not from then return nil end
    local ok, name = pcall(from.name, id)
    if not ok or not name then return nil end
    local zone, x, y = firstSpawn(from.spawns and from.spawns(id))
    zone = zone or from.zoneID and from.zoneID(id)
    if not zone or zone <= 0 then return nil end
    if x and x < 0 then x, y = nil, nil end
    return { name = name, zone = zone, x = x, y = y }
end

function Places.Npc(id) return spot("Npc", id) end
function Places.Object(id) return spot("Object", id) end

-- Who hands out a quest.
function Places.Giver(questID)
    local by = quest(questID, "startedBy")
    if not by then return nil end
    for _, id in ipairs(by[1] or {}) do
        local at = spot("Npc", id)
        if at then return at end
    end
    local object = by[2] and by[2][1]
    return object and spot("Object", object) or nil
end

-- The quest to go to now: the first of the chain that isn't done.
function Places.Next(questID)
    for _, step in ipairs(Places.Chain(questID)) do
        if not step.done then return step end
    end
end

function Places.ZoneName(zone) return zone and C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(zone) or nil end

function Places.Line(at)
    local zone = Places.ZoneName(at.zone)
    if not zone and at.map and C_Map.GetMapInfo then
        local info = C_Map.GetMapInfo(at.map)
        zone = info and info.name
    end
    local text = at.name .. (zone and ", " .. zone or "")
    if at.x then text = text .. (" (%d, %d)"):format(at.x + 0.5, at.y + 0.5) end
    return text
end

---------------------------------------------------------------- the map
-- Questie knows the map of every zone and where the dungeon doors are.
local function questie()
    local ok, zones = pcall(function() return QuestieLoader:ImportModule("ZoneDB") end)
    return ok and type(zones) == "table" and zones or nil
end

local maps
local function mapByName(name)
    if not maps then
        maps = {}
        for _, info in ipairs(C_Map.GetMapChildrenInfo and C_Map.GetMapChildrenInfo(947, 3, true) or {}) do
            maps[info.name] = maps[info.name] or info.mapID
        end
    end
    return name and maps[name]
end

local function mapOf(zone)
    local zones = questie()
    if zones and zones.GetUiMapIdByAreaId then
        local ok, map = pcall(zones.GetUiMapIdByAreaId, zones, zone)
        if ok and map then return map end
    end
    return mapByName(Places.ZoneName(zone))
end

-- Inside a dungeon: the way in.
local function door(zone)
    local zones = questie()
    if not (zones and zones.GetDungeonLocation) then return nil end
    local ok, list = pcall(zones.GetDungeonLocation, zones, zone)
    if ok and list and list[1] then return list[1][1], list[1][2], list[1][3] end
end

-- A mark is only there while you look at the map. Tracking keeps it, and shows the way.
local pin, button, marked, tracked, waypoint
local guide, place, stopTracking, makePin, line
local offer -- { spot, take } while a next place is only suggested

-- The game's own map mark too, where this client has one: only while tracking, and never
-- over a mark that someone else set (you, or another add-on such as Long Overdue).
local marking = false -- Pack Rat itself is setting or clearing the game's mark

local function ours()
    if not waypoint then return false end
    local point = C_Map.GetUserWaypoint and C_Map.GetUserWaypoint()
    if not point or not point.position then return not C_Map.GetUserWaypoint end
    local x, y = point.position:GetXY()
    return point.uiMapID == waypoint.map and math.abs(x * 100 - waypoint.x) < 0.1 and math.abs(y * 100 - waypoint.y) < 0.1
end

-- With another navigation add-on around, the game's own map mark is left to it: one of
-- the known ones installed, or any add-on seen setting the mark this session.
local NAVIGATORS = { "LongOverdue", "ShortestPathForever", "OpenXP_Nav", "TomTom", "ZygorGuidesViewer",
    "ZygorGuidesViewerClassic", "RXPGuides", "WaypointUI", "MapPinEnhanced", "AzerothPilotReloaded" }
local seenOther = false
local function otherGuide()
    if seenOther or type(LongOverdueDB) == "table" or TomTom ~= nil then return true end
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
    for _, name in ipairs(NAVIGATORS) do
        if loaded and loaded(name) then return true end
    end
    return false
end

local function gameMark(at)
    if at and (at.userPin or otherGuide()) then at = nil end
    if not (C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates) then return end
    pcall(function()
        if at then
            if C_Map.HasUserWaypoint and C_Map.HasUserWaypoint() and not ours() then return end
            if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(at.map) then return end
            marking = true
            C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(at.map, at.x / 100, at.y / 100))
            marking = false
            waypoint = at
            if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
        else
            marking = true
            if ours() then C_Map.ClearUserWaypoint() end
            marking = false
            waypoint = nil
        end
    end)
    marking = false
end

---------------------------------------------------------------- the way there
local function world(map, x, y) return ns.MapPath.World(map, x, y) end
local function standing() return ns.MapPath.Standing() end

local function continent(map)
    for _ = 1, 6 do
        local info = map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
        if not info then return nil end
        if info.mapType == 2 then return info.name end
        map = info.parentMapID
    end
end

-- { yards, turn, words }: how to get from where you stand to the spot. turn is
-- how far to the left of straight ahead, in radians; nil where the game won't say.
function Places.Way(at)
    local words = {}
    if at.inside then words[#words + 1] = "It is inside " .. at.inside .. ". This leads to the way in." end
    local zone = C_Map.GetMapInfo and C_Map.GetMapInfo(at.map)
    zone = zone and zone.name
    local land, north, west = world(at.map, at.x / 100, at.y / 100)
    local mine, myNorth, myWest = standing()
    local aboard = ns.Towers and ns.Towers.RidingTo()
    if aboard then -- on the zeppelin: no arrow, nothing pointing back
        words[#words + 1] = "On the zeppelin to " .. aboard.name .. ". I'll pick up when you land."
        local after = ns.MapPath.Journey(at)
        if after then words[#words + 1] = "After landing: " .. ns.MapPath.Directions(after) end
        return { words = table.concat(words, "\n") }
    end
    local landing = ns.Flights and ns.Flights.Landing()
    if landing then -- in the air: nothing to steer, only what comes after
        words[#words + 1] = "Flying to " .. landing.name .. "."
        local after = ns.MapPath.Journey(at)
        if after then words[#words + 1] = "After landing: " .. ns.MapPath.Directions(after) end
        return { words = table.concat(words, "\n") }
    end
    if not land or not mine then
        words[#words + 1] = zone and "Make your way to " .. zone .. "." or "Make your way there."
        return { words = table.concat(words, "\n") }
    end
    -- A boat, zeppelin or flight first: the arrow leads to where you board it.
    local legs = ns.MapPath.Journey(at)
    if legs then
        local leg = legs[1]
        words[#words + 1] = ns.MapPath.Directions(legs)
        local there, dn, dw = world(leg.dock.map, leg.dock.x / 100, leg.dock.y / 100)
        if there ~= mine then return { words = table.concat(words, "\n") } end
        local yards = math.sqrt((dn - myNorth) ^ 2 + (dw - myWest) ^ 2)
        local facing = ns.Facing()
        local turn = facing and yards >= 25 and math.atan2(dw - myWest, dn - myNorth) - facing or nil
        -- A zeppelin tower: the dock is on top, so lead the way up instead of into its foot.
        local key = leg.kind == "zeppelin" and leg.dock.name and leg.to.name and leg.dock.name .. ">" .. leg.to.name
        if key and ns.Towers and ns.Towers.IsTower(key) then
            local tn, tw, says = ns.Towers.Guide(key, mine, myNorth, myWest)
            if says then words[#words + 1] = says end
            if tn then
                turn = facing and math.atan2(tw - myWest, tn - myNorth) - facing or nil
            elseif says then
                turn = nil
            end
        end
        return { yards = yards, turn = turn, words = table.concat(words, "\n") }
    end
    if land ~= mine then
        words[#words + 1] = ("It is across the sea, in %s. Take a boat or zeppelin."):format(continent(at.map) or "another land")
        return { words = table.concat(words, "\n") }
    end
    local n, w = north - myNorth, west - myWest
    local yards = math.sqrt(n * n + w * w)
    local facing = ns.Facing()
    if yards > 1200 and not ns.MapPath.KnowsFlights() then
        words[#words + 1] = "Open a flight master's map once, so I only use your flights."
    end
    if yards < 25 then words[#words + 1] = "You're here." end
    -- Along a learned route the arrow points to the next turn, not through the hills.
    local path = yards > 40 and ns.Paths.Walk(mine, myNorth, myWest, north, west)
    local route = not path and yards > 80 and ns.Trails.Route(mine, myNorth, myWest, north, west)
    if path then
        for _, turn in ipairs(path) do
            local tn, tw = turn[1] - myNorth, turn[2] - myWest
            n, w = tn, tw
            if tn * tn + tw * tw >= 30 * 30 then break end
        end
        words[#words + 1] = "Following a walking way."
    elseif route then
        for _, turn in ipairs(route) do
            local tn, tw = turn[1] - myNorth, turn[2] - myWest
            if tn * tn + tw * tw >= 60 * 60 then
                n, w = tn, tw
                words[#words + 1] = "Following a learned route."
                break
            end
        end
    end
    if yards > 60 and not path and not (route and route.arrives) then
        words[#words + 1] = "No walked path all the way yet: go round hills and walls. " .. ns.Paths.Why()
    end
    return { yards = yards, turn = facing and yards >= 25 and math.atan2(w, n) - facing or nil, words = table.concat(words, "\n") }
end

-- "Zone (x, y)" of where you stand.
function Places.Here()
    local map = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local info = map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    if not info or not info.name then return nil end
    local at = C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
    if not at then return info.name end
    local x, y = at:GetXY()
    return ("%s (%d, %d)"):format(info.name, x * 100 + 0.5, y * 100 + 0.5)
end

-- "412 yards - Zone (x, y)" for the place you are heading to.
local function there(spot, yards)
    local text = spot.zone or ""
    if spot.x and not spot.inside then text = text .. (" (%d, %d)"):format(spot.x + 0.5, spot.y + 0.5) end
    if yards then text = ("%d yards"):format(yards + 0.5) .. (text ~= "" and " - " .. text or "") end
    return text
end

local function steer()
    if not tracked or not guide then return end
    local way = Places.Way(tracked)
    guide.far:SetText(there(tracked, way.yards))
    local here = Places.Here()
    guide.here:SetText(here and "You: " .. here or "")
    guide.words:SetText(way.words)
    if way.turn then
        ns.MapPath.Arrow(guide.arrow, way.turn)
        guide.arrow:Show()
    else guide.arrow:Hide() end
    local tall = tonumber(guide.words:GetStringHeight()) or 0
    guide:SetHeight(way.words ~= "" and math.max(128, 80 + tall) or 96)
end

local function makeGuide()
    local W = ns.W
    if not guide then
        guide = W.Panel("PackRatGuide")
        guide:SetSize(280, 96)
        guide:SetFrameStrata("MEDIUM")
        guide:SetScale(0.75) -- small on the screen
        W.Movable(guide, guide, "guide", { "TOP", UIParent, "TOP", 0, -150 }, { label = "Directions" })
        guide.arrow = guide:CreateTexture(nil, "OVERLAY")
        guide.arrow:SetSize(56, 56)
        guide.arrow:SetPoint("TOPLEFT", 3, -6)
        guide.name = W.Text(guide, "text")
        guide.name:SetPoint("TOPLEFT", 60, -12)
        guide.name:SetWidth(188)
        guide.name:SetJustifyH("LEFT")
        guide.name:SetWordWrap(false)
        guide.far = W.Text(guide, "text")
        guide.far:SetPoint("TOPLEFT", 60, -29)
        guide.far:SetWidth(208)
        guide.far:SetJustifyH("LEFT")
        guide.far:SetWordWrap(false)
        guide.here = W.Text(guide, "faint")
        guide.here:SetPoint("TOPLEFT", 60, -46)
        guide.here:SetWidth(208)
        guide.here:SetJustifyH("LEFT")
        guide.here:SetWordWrap(false)
        guide.words = W.Text(guide, "text")
        guide.words:SetPoint("TOPLEFT", 12, -66)
        guide.words:SetWidth(256)
        guide.words:SetJustifyH("LEFT")
        guide.words:SetWordWrap(true)
        -- Only the X closes it. Drag it to move it.
        guide.close = W.Close(guide)
        -- In the same place as Long Overdue's: on the top edge, at the right end.
        guide.close:ClearAllPoints()
        guide.close:SetPoint("CENTER", guide, "TOPRIGHT", -12, -1)
        guide.close:SetScript("OnClick", function() stopTracking() end)
        guide.go = W.Button(guide, "Guide me there", 140, function()
            local take = offer and offer.take
            if take then ns.Safe(take) end
        end)
        guide.go:SetPoint("BOTTOM", 0, 8)
        guide.go:Hide()
        local since = 0
        guide:SetScript("OnUpdate", function(_, elapsed)
            since = since + (elapsed or 0)
            if since < 0.1 then return end
            since = 0
            ns.Safe(steer)
        end)
    end
end

local function showGuide()
    makeGuide()
    offer = nil
    guide.go:Hide()
    guide:Place()
    guide.name:SetText(tracked.name or tracked.label)
    guide:SetShown(not Places.Covered())
    steer()
end

-- A suggestion for where to go next. Nothing leads there until you press the button.
function Places.Offer(spot, words, take)
    if tracked or not spot then return end
    makeGuide()
    offer = { spot = spot, take = take }
    guide:Place()
    guide.arrow:Hide()
    guide.name:SetText(spot.name or spot.label)
    guide.far:SetText(spot.zone or "")
    guide.here:SetText("")
    guide.words:SetText(words)
    guide:SetHeight(108 + (tonumber(guide.words:GetStringHeight()) or 0))
    guide.go:Show()
    guide:SetShown(not Places.Covered())
end
function Places.Offered() return offer and offer.spot end

-- Ear Licker's compass comes first: while it is up, this one steps out of sight. Only the
-- panel is hidden; where you are heading is kept, and so is the path on the world map.
function Places.Covered()
    local theirs = rawget(_G, "EarLickerFinder") -- may load after Pack Rat, or not at all
    return theirs and theirs.IsShown and theirs:IsShown() and true or false
end

-- Ear Licker draws its own path on the minimap to a customer or helper. One path at a time.
function Places.TheirPath()
    local theirs = rawget(_G, "EarLickerAPI")
    if type(theirs) ~= "table" or type(theirs.Guiding) ~= "function" then return false end
    local ok, guiding = pcall(theirs.Guiding)
    return ok and guiding and true or false
end

function Places.Cover()
    if not (tracked or offer) or not guide then return end
    local covered = Places.Covered()
    if covered and guide:IsShown() then
        guide:StopMovingOrSizing() -- in case you were dragging it
        guide:Hide()
    elseif not covered and not guide:IsShown() then
        guide:Show()
        steer()
    end
end
-- A clock of its own: the compass's own updates stop while it is hidden.
if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(0.25, function() ns.Safe(Places.Cover) end) end

local function track(at)
    tracked = at
    gameMark(at)
    showGuide()
    makePin()
    place()
end

function stopTracking()
    local was = tracked
    tracked, offer = nil, nil
    if was and was.placed then waypoint = was gameMark(nil) end
    if marked and marked.userPin then marked = nil end
    gameMark(nil)
    if guide then guide:Hide() end
    if not (WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown()) then marked = nil end
    if place then place() ns.Safe(line, true) end
end
Places.Stop = stopTracking
function Places.Tracked() return tracked end

---------------------------------------------------------------- the mark
local drawnAt, drawnFor = 0, nil
-- The dotted line follows you, so it is redrawn twice a second and whenever the map changes.
function line(force)
    local spot = tracked -- a path only to where you asked to go, not to a spot you only looked up
    local key = spot and table.concat({ tostring(spot), WorldMapFrame and WorldMapFrame:GetMapID() or "",
        WorldMapFrame and WorldMapFrame.GetCanvasScale and WorldMapFrame:GetCanvasScale() or "",
        WorldMapFrame and WorldMapFrame.IsShown and tostring(WorldMapFrame:IsShown()) or "" }, ":") or ""
    local now = GetTime()
    if not force and key == drawnFor and now - drawnAt < 0.5 then return end
    drawnAt, drawnFor = now, key
    ns.MapPath.Draw(spot)
end

-- The same way on the minimap while something is tracked. The way is worked out once a
-- second; the drawing follows you twenty times a second.
local mini, miniWait, miniAge, miniList, miniFor = CreateFrame("Frame"), 0, 0, nil, nil
function Places.Mini(elapsed)
    if not tracked then
        miniList, miniFor = nil, nil
        if ns.MapPath.miniDots + ns.MapPath.miniLines > 0 then ns.MapPath.DrawMini(nil) end
        return
    end
    if Places.TheirPath() then
        if ns.MapPath.miniDots + ns.MapPath.miniLines > 0 then ns.MapPath.DrawMini(nil) end
        return
    end
    miniAge = miniAge - elapsed
    if miniFor ~= tracked or miniAge <= 0 then
        miniFor, miniAge, miniList = tracked, 1, ns.MapPath.Points(tracked)
    end
    local facing
    if GetCVarBool and GetCVarBool("rotateMinimap") then
        facing = ns.Facing()
        if not facing then ns.MapPath.DrawMini(nil) return end
    end
    ns.MapPath.DrawMini(miniList, facing)
end
mini:SetScript("OnUpdate", function(_, elapsed)
    miniWait = miniWait + (elapsed or 0)
    if miniWait < 0.05 then return end
    local passed = miniWait
    miniWait = 0
    if ns.db then ns.Safe(Places.Mini, passed) end
end)

-- The map gives everything on it its own layer when it opens or resizes: take the top again.
local function onTop()
    pin:SetFrameStrata("TOOLTIP")
    pin:SetFrameLevel(ns.MapPath.Level(9000, 20)) -- and above OpenMap's artwork
end

function place()
    if not pin then return end
    local canvas = WorldMapFrame and WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child
    local x, y, beyond
    if marked and canvas then
        local shown = WorldMapFrame:GetMapID()
        if shown == marked.map and not ns.MapPath.Stitched() then x, y = marked.x / 100, marked.y / 100
        else x, y, beyond = ns.MapPath.OnMap(shown, marked) end
    end
    if marked then
        button:SetText("Track: show me the way")
        button:SetShown(tracked ~= marked)
    else button:Hide() end
    if not x then pin:Hide() return end
    pin.beyond = beyond
    onTop()
    local scale = WorldMapFrame.GetCanvasScale and WorldMapFrame:GetCanvasScale() or 1
    pin:SetScale(1 / (scale > 0 and scale or 1))
    pin:ClearAllPoints()
    pin:SetPoint("CENTER", canvas, "TOPLEFT", canvas:GetWidth() * x / pin:GetScale(), -canvas:GetHeight() * y / pin:GetScale())
    pin:Show()
end

local function toggle()
    if not marked then return end
    if tracked ~= marked then track(marked) end
end

function makePin()
    local W = ns.W
    local canvas = WorldMapFrame and WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child
    if pin or not canvas then return end
    pin = CreateFrame("Frame", nil, canvas)
    pin:SetSize(40, 40)
    onTop() -- above the icons other add-ons put on the map
    local glow = pin:CreateTexture(nil, "BACKGROUND")
    glow:SetTexture("Interface\\Cooldown\\star4")
    glow:SetBlendMode("ADD")
    glow:SetPoint("CENTER")
    glow:SetSize(100, 100)
    pin:EnableMouse(true)
    local art = pin:CreateTexture(nil, "OVERLAY")
    art:SetAllPoints()
    art:SetTexture("Interface\\AddOns\\PackRat\\Textures\\Icon")
    pin:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(marked and marked.label or "")
        if self.beyond then GameTooltip:AddLine("It is past the edge of this map, this way.", 1, 1, 1) end
        if tracked == marked then GameTooltip:AddLine("Close the directions with their X.", 0.7, 0.7, 0.7)
        else
            GameTooltip:AddLine("Click to track it.", 0.7, 0.7, 0.7)
            GameTooltip:AddLine("Right-click to take the mark away.", 0.7, 0.7, 0.7)
        end
        GameTooltip:Show()
    end)
    pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
    pin:SetScript("OnMouseUp", function(_, which)
        GameTooltip:Hide()
        if tracked == marked then return end -- only the X closes the directions
        if which == "RightButton" then
            marked = nil
            place()
            ns.Safe(line, true)
        else ns.Safe(toggle) end
    end)
    button = W.Button(WorldMapFrame, "", 190, function() toggle() end)
    button:SetPoint("TOP", 0, -34) -- under the map's title bar
    button:SetFrameStrata("DIALOG")
    button:SetFrameLevel(9001)
    button:Hide()
    -- The map settles its size after it opens: keep the mark on its spot.
    local since, zoomed = 0, nil
    local watch = CreateFrame("Frame", nil, WorldMapFrame)
    watch:SetScript("OnUpdate", function(_, elapsed)
        since = since + (elapsed or 0)
        -- Zooming redraws at once; otherwise ten times a second is plenty.
        local zoom = WorldMapFrame.GetCanvasScale and WorldMapFrame:GetCanvasScale()
        if not (marked or tracked) or (since < 0.1 and zoom == zoomed) then return end
        zoomed = zoom
        since = 0
        ns.Safe(place)
        ns.Safe(line)
    end)
    -- Closing the map takes the mark with it, unless you are tracking it.
    watch:SetScript("OnHide", function() marked = tracked ns.Safe(place) ns.Safe(line, true) end)
    if hooksecurefunc and WorldMapFrame.OnMapChanged then hooksecurefunc(WorldMapFrame, "OnMapChanged", function() ns.Safe(place) end) end
    if hooksecurefunc and WorldMapFrame.OnCanvasScaleChanged then hooksecurefunc(WorldMapFrame, "OnCanvasScaleChanged", function() ns.Safe(place) end) end
end

-- The spot on a world map: { map, x, y, label, inside }, or nil when there isn't one.
local function spotOnMap(at)
    local map, x, y, inside = nil, at.x, at.y, nil
    if at.map then map = at.map
    elseif x then map = mapOf(at.zone)
    else
        local zone, dx, dy = door(at.zone)
        if zone then map, x, y, inside = mapOf(zone), dx, dy, Places.ZoneName(at.zone) or "a dungeon" else map = mapOf(at.zone) end
    end
    return map and { map = map, x = x, y = y, label = Places.Line(at), inside = inside,
        name = at.name, zone = Places.ZoneName(at.zone)
            or at.map and C_Map.GetMapInfo and (C_Map.GetMapInfo(at.map) or {}).name }, map
end

---------------------------------------------------------------- the game's map pin
-- Off unless you ask for it: Pack Rat guides you to the game's own map pin when you
-- set one. With another navigation add-on around, the pin is left to it altogether.
ns.defaults.mapPins = false
local drop, catch

local function mapCanvas()
    return WorldMapFrame and WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child
end

function Places.Pin(map, x, y, placed)
    if not (map and x and y) or x < 0 or x > 1 or y < 0 or y > 1 then return end
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    local zone = info and info.name
    makePin()
    marked = { map = map, x = x * 100, y = y * 100, name = "Your pin", zone = zone, userPin = true, placed = placed,
        label = ("Your pin%s (%d, %d)"):format(zone and ": " .. zone or "", x * 100 + 0.5, y * 100 + 0.5) }
    track(marked)
    ns.Safe(line, true)
end

local function disarm()
    if catch then catch:Hide() end
    if drop then drop:SetText("Set a map pin") end
end

local function caught(which)
    disarm()
    local canvas = mapCanvas()
    if which ~= "LeftButton" or not canvas then return end
    local cx, cy = GetCursorPosition()
    local scale, left, top = canvas:GetEffectiveScale(), canvas:GetLeft(), canvas:GetTop()
    if not (cx and left and top and scale and scale > 0) then return end
    Places.Drop(WorldMapFrame:GetMapID(), (cx / scale - left) / canvas:GetWidth(), (top - cy / scale) / canvas:GetHeight())
end

-- Puts the game's own pin there, and guides you to it.
function Places.Drop(map, x, y)
    if otherGuide() or not (map and x and y) or x < 0 or x > 1 or y < 0 or y > 1 then return end
    local placed = false
    if C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates
        and (not C_Map.CanSetUserWaypointOnMap or C_Map.CanSetUserWaypointOnMap(map)) then
        marking = true
        placed = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(map, x, y))
        if placed and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
            pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
        end
        marking = false
    end
    Places.Pin(map, x, y, placed)
end

-- The add-on, other than this one and the game itself, that a call came from.
local function caller(stack)
    for name in tostring(stack or ""):gmatch("AddOns[/\\]+([^/\\]+)") do
        if name ~= "PackRat" and not name:find("^Blizzard_") then return name end
    end
end

-- The game's pin was set.
function Places.GameSet(point, stack)
    if marking then return end
    if caller(stack) then
        seenOther = true
        if drop then drop:Hide() end
        -- Another add-on's pin now: stop guiding to yours, and leave theirs be.
        if tracked and tracked.userPin then tracked.placed = false stopTracking() end
        return
    end
    if otherGuide() or not ns.Get("mapPins") or not (point and point.position) then return end
    local x, y = point.position:GetXY()
    Places.Pin(point.uiMapID, x, y)
end

-- The game's pin was taken away.
function Places.GameCleared()
    if marking or not (tracked and tracked.userPin) then return end
    tracked.placed = false
    stopTracking()
end

-- The button at the foot of the map: press it, then click the spot.
function Places.PinButton()
    if not mapCanvas() then return end
    if not drop then
        if not ns.Get("mapPins") or otherGuide() then return end
        drop = ns.W.Button(WorldMapFrame, "Set a map pin", 150, function()
            if catch:IsShown() then disarm() return end
            catch:Show()
            drop:SetText("Click the spot")
        end)
        drop:SetPoint("BOTTOMLEFT", WorldMapFrame.ScrollContainer, "BOTTOMLEFT", 8, 8)
        drop:SetFrameStrata("DIALOG")
        drop:SetFrameLevel(9001)
        catch = CreateFrame("Frame", nil, WorldMapFrame.ScrollContainer)
        catch:SetAllPoints(WorldMapFrame.ScrollContainer)
        catch:SetFrameStrata("DIALOG")
        catch:SetFrameLevel(9000)
        catch:EnableMouse(true)
        catch:SetScript("OnMouseUp", function(_, which) ns.Safe(caught, which) end)
        catch:Hide()
    end
    disarm()
    if ns.Get("mapPins") and not otherGuide() then drop:Show() else drop:Hide() end
end

local hooked
local function watchPin()
    if hooked or not (hooksecurefunc and C_Map and C_Map.SetUserWaypoint) then return end
    hooked = true
    hooksecurefunc(C_Map, "SetUserWaypoint", function(point) ns.Safe(Places.GameSet, point, debugstack and debugstack()) end)
    if C_Map.ClearUserWaypoint then hooksecurefunc(C_Map, "ClearUserWaypoint", function() ns.Safe(Places.GameCleared) end) end
end

local watching
local function watchMap()
    if watching or not (WorldMapFrame and WorldMapFrame.HookScript) then return end
    watching = true
    WorldMapFrame:HookScript("OnShow", function() ns.Safe(Places.PinButton) end)
    WorldMapFrame:HookScript("OnHide", disarm)
end
ns.On("PLAYER_LOGIN", watchMap)
ns.On("PLAYER_LOGIN", watchPin)
ns.On("ADDON_LOADED", watchMap)

-- Guides to a spot that is already on the map: { map, x, y (0 to 100), name, zone, label }.
function Places.Lead(spot)
    if not (spot and spot.map and spot.x) then return end
    makePin()
    marked = spot
    track(spot)
    ns.Safe(line, true)
end

-- Starts the arrow and directions straight away.
function Places.Track(at)
    local spot = at and spotOnMap(at)
    if not (spot and spot.x) then ns.Print("I don't know the way to that.") return end
    marked = spot
    track(spot)
end

-- Says where it is, and opens the map there with Pack Rat's mark.
function Places.Show(at)
    if not at then ns.Print("I don't know where that is on the map.") return end
    ns.Print(Places.Line(at) .. ".")
    if InCombatLockdown() then ns.Print("the map can be opened after combat.") return end
    local spot, map = spotOnMap(at)
    if not (map and OpenWorldMap) then return end
    OpenWorldMap(map)
    makePin()
    marked = spot and spot.x and spot or nil
    -- The same place as the one you track keeps saying so.
    if marked and tracked and tracked.map == marked.map and tracked.x == marked.x and tracked.y == marked.y then marked = tracked end
    place()
    ns.Safe(line, true)
end

-- A fight starting or ending can redraw the map over the path: draw it again at once.
local function again()
    ns.Safe(line, true)
    if C_Timer and C_Timer.After then C_Timer.After(0.3, function() ns.Safe(place) ns.Safe(line, true) end) end
end
ns.On("PLAYER_REGEN_DISABLED", again)
ns.On("PLAYER_REGEN_ENABLED", again)
