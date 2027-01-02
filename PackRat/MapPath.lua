-- The way there: boats, zeppelins and flights, the dotted line across the world map,
-- and the arrow. The same look as Long Overdue, its sister add-on.
local _, ns = ...
local Way = {}
ns.MapPath = Way

---------------------------------------------------------------- the arrow
-- Green when you face it, amber to the side, red behind you.
function Way.Color(turn)
    local off = math.abs((turn + math.pi) % (2 * math.pi) - math.pi)
    if off < 0.45 then return 0.35, 0.95, 0.5 end
    if off < 1.75 then return 1, 0.76, 0.25 end
    return 1, 0.36, 0.28
end

-- One of 64 pictures of the arrow. turn: how far left of straight ahead, in radians.
function Way.Arrow(texture, turn)
    local step = math.floor(turn / (2 * math.pi) * 64 + 0.5) % 64
    local x, y = step % 8 * 128, math.floor(step / 8) * 128
    texture:SetTexture("Interface\\AddOns\\PackRat\\Textures\\Arrow")
    texture:SetTexCoord(x / 1024, (x + 128) / 1024, y / 1024, (y + 128) / 1024)
    texture:SetVertexColor(Way.Color(turn))
end

---------------------------------------------------------------- places
-- Where that is in yards: the continent, how far north, how far west. x and y from 0 to 1.
function Way.World(map, x, y)
    if not (C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    local ok, land, at = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
    if not ok or not at then return nil end
    local north, west = at:GetXY()
    return land, north, west
end

function Way.Standing()
    local map = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local at = map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
    if at then
        local x, y = at:GetXY()
        if not ns.Hidden(x) and not ns.Hidden(y) then
            local land, north, west = Way.World(map, x, y)
            if land then return land, north, west, map end
        end
    end
    -- Crossing into another zone the map can be silent for a moment; the world position isn't.
    if not UnitPosition then return nil end
    local north, west, _, land = UnitPosition("player")
    if ns.Hidden(north) or ns.Hidden(west) or ns.Hidden(land) or not north or not west then return nil end
    return land, north, west, map
end

---------------------------------------------------------------- boats, zeppelins, flights
-- Docks are map positions from Forever's client data, as published by players.
local DOCKS = {
    org_uc = { map = 1411, x = 51.0, y = 13.9, name = "Orgrimmar" },
    org_gg = { map = 1411, x = 50.5, y = 12.7, name = "Orgrimmar" },
    uc_org = { map = 1420, x = 60.6, y = 58.9, name = "Undercity" },
    uc_gg = { map = 1420, x = 61.9, y = 58.9, name = "Undercity" },
    gg_org = { map = 1434, x = 31.2, y = 30.4, name = "Grom'gol" },
    gg_uc = { map = 1434, x = 31.5, y = 29.1, name = "Grom'gol" },
    steamwheedle = { map = 1446, x = 68.6, y = 23.0, name = "Steamwheedle Port" },
    powderfuse = { map = 2548, x = 80.6, y = 54.6, name = "Powderfuse Port" },
    ratchet = { map = 1413, x = 63.8, y = 38.8, name = "Ratchet" },
    booty = { map = 1434, x = 25.7, y = 73.1, name = "Booty Bay" },
    menethil_t = { map = 1437, x = 4.7, y = 63.8, name = "Menethil Harbor" },
    theramore = { map = 1445, x = 71.7, y = 56.7, name = "Theramore" },
    menethil_n = { map = 1437, x = 4.5, y = 56.7, name = "Menethil Harbor" },
    southshore = { map = 1424, x = 50.7, y = 70.4, name = "Southshore" },
    auber_loop = { map = 1439, x = 32.3, y = 44.1, name = "Auberdine" },
    auber_sw = { map = 1439, x = 30.5, y = 40.9, name = "Auberdine" },
    stormwind = { map = 1453, x = 21.8, y = 56.8, name = "Stormwind Harbor" },
    auber_teld = { map = 1439, x = 33.3, y = 39.8, name = "Auberdine" },
    ruttheran = { map = 1438, x = 54.8, y = 97.2, name = "Rut'theran Village" },
    -- The Skyborne's two skydocks, on Zephras Isle, and where their skyboats land.
    valanaar_e = { map = 2521, x = 65.8, y = 83.8, name = "Valanaar" },
    valanaar_w = { map = 2521, x = 57.7, y = 81.0, name = "Valanaar" },
    dalaran = { map = 1416, x = 12.8, y = 51.2, name = "Dalaran" },
    skywatcher = { map = 1412, x = 34.3, y = 26.1, name = "Skywatcher Plateau" },
}
-- from, to, kind, which side may ride (both when not said), one way only, whose dock it is
local LINES = {
    { "org_uc", "uc_org", "zeppelin", "Horde" },
    { "org_gg", "gg_org", "zeppelin", "Horde" },
    { "uc_gg", "gg_uc", "zeppelin", "Horde" },
    { "ratchet", "booty", "boat" },
    { "steamwheedle", "powderfuse", "boat" },
    { "menethil_t", "theramore", "boat", "Alliance" },
    { "auber_sw", "stormwind", "boat", "Alliance" },
    { "auber_teld", "ruttheran", "boat", "Alliance" },
    -- One boat going round: Menethil, Southshore, Auberdine.
    { "menethil_n", "southshore", "boat", "Alliance", true },
    { "southshore", "auber_loop", "boat", "Alliance", true },
    { "auber_loop", "menethil_n", "boat", "Alliance", true },
    { "menethil_n", "auber_loop", "boat", "Alliance", true },
    { "southshore", "menethil_n", "boat", "Alliance", true },
    { "auber_loop", "southshore", "boat", "Alliance", true },
    -- Anyone may ride either skyboat, but each lands in one side's country.
    { "valanaar_e", "dalaran", "skyboat", nil, nil, "Alliance" },
    { "valanaar_w", "skywatcher", "skyboat", nil, nil, "Horde" },
}
local RIDE = 2000 -- what waiting and riding is worth, in yards of travel
local STRANGE = 3000 -- extra for a skyboat to the other side's country
local FLY, FLY_SPEED = 900, 0.4 -- the fuss of taking off, then this much of a yard per yard
-- Flight masters: map, x, y, who may use it, name. From foreverwowmap.com.
local MASTERS = {
    { 1425, 11.1, 46.1, "A", "Aerie Peak" },
    { 1434, 27.5, 77.7, "A", "Booty Bay" },
    { 1434, 26.8, 77, "H", "Booty Bay" },
    { 1422, 42.9, 85, "A", "Chillwind Camp" },
    { 1431, 77.6, 44.4, "A", "Darkshire" },
    { 2548, 60.6, 81.6, "A", "Farholde Keep" },
    { 1428, 65.6, 24.2, "H", "Flame Crest" },
    { 1434, 32.5, 29.3, "H", "Grom'gol" },
    { 1417, 73.1, 32.6, "H", "Hammerfall" },
    { 1455, 55.9, 47.9, "A", "Ironforge" },
    { 1418, 4.1, 44.9, "H", "Kargath" },
    { 1433, 25.3, 59, "A", "Lakeshire" },
    { 1423, 71.7, 49.6, "A", "Light's Hope Chapel" },
    { 1423, 70.4, 47.6, "H", "Light's Hope Chapel" },
    { 1437, 9.5, 59.7, "A", "Menethil Harbor" },
    { 1428, 84.4, 68.3, "A", "Morgan's Vigil" },
    { 1419, 65.5, 24.4, "A", "Nethergarde Keep" },
    { 1417, 45.8, 46.1, "A", "Refuge Pointe" },
    { 1425, 81.7, 81.9, "H", "Revantusk Village" },
    { 2548, 59.6, 45.1, "H", "Rog'mar" },
    { 1436, 56.6, 52.7, "A", "Sentinel Hill" },
    { 1424, 49.4, 52.1, "A", "Southshore" },
    { 1435, 46.1, 54.7, "H", "Stonard" },
    { 1453, 71.6, 72.3, "A", "Stormwind" },
    { 1424, 60.2, 18.8, "H", "Tarren Mill" },
    { 1421, 45.6, 42.4, "H", "The Sepulcher" },
    { 1432, 33.9, 50.8, "A", "Thelsamar" },
    { 1427, 37.9, 30.4, "A", "Thorium Point" },
    { 1427, 34.8, 30.6, "H", "Thorium Point" },
    { 1458, 63.1, 48.3, "H", "Undercity" },
    { 1440, 34.5, 48, "A", "Astranaar" },
    { 1439, 36.4, 45.6, "A", "Auberdine" },
    { 1448, 34.4, 53.9, "H", "Bloodvenom Post" },
    { 1445, 35.6, 31.8, "H", "Brackenwall Village" },
    { 1444, 75.4, 44.3, "H", "Camp Mojache" },
    { 1413, 44.5, 59.1, "H", "Camp Taurajo" },
    { 1451, 50.7, 34.6, "A", "Cenarion Hold" },
    { 1451, 48.8, 36.7, "H", "Cenarion Hold" },
    { 1413, 51.5, 30.4, "H", "Crossroads" },
    { 1452, 62.3, 36.6, "A", "Everlook" },
    { 1452, 60.5, 36.3, "H", "Everlook" },
    { 1444, 30.3, 43.3, "A", "Feathermoon" },
    { 1441, 45, 49.1, "H", "Freewind Post" },
    { 1446, 51, 29.3, "A", "Gadgetzan" },
    { 1446, 51.6, 25.5, "H", "Gadgetzan" },
    { 1449, 45.3, 6, "B", "Marshal's Refuge" },
    { 1450, 47.9, 67.1, "A", "Moonglade" },
    { 1450, 32.2, 66.3, "H", "Moonglade" },
    { 1443, 64.7, 10.4, "A", "Nijel's Point" },
    { 1454, 45.3, 63.7, "H", "Orgrimmar" },
    { 1413, 63.1, 37.1, "B", "Ratchet" },
    { 1438, 58.4, 93.9, "A", "Rut'theran Village" },
    { 1443, 21.6, 74, "H", "Shadowprey Village" },
    { 1440, 73.3, 61.7, "H", "Splintertree Post" },
    { 1442, 36.5, 7.2, "A", "Stonetalon Peak" },
    { 2482, 68.6, 44.1, "B", "Summit of Eternity" },
    { 1442, 45.2, 59.9, "H", "Sun Rock Retreat" },
    { 2482, 55.1, 82.5, "B", "Tainted Foothills" },
    { 1448, 62.5, 24.2, "A", "Talonbranch Glade" },
    { 1447, 11.9, 77.5, "A", "Talrendis Point" },
    { 1444, 89.5, 45.9, "A", "Thalanaar" },
    { 1445, 67.5, 51.2, "A", "Theramore" },
    { 1456, 46.7, 49.9, "H", "Thunder Bluff" },
    { 1447, 22, 49.7, "H", "Valormok" },
    { 1440, 12.2, 33.8, "H", "Zoram'gar Outpost" },
}

-- No way off on foot: Teldrassil and Darnassus, and Zephras Isle.
local ISLAND = { [1438] = "teldrassil", [1457] = "teldrassil", [2521] = "zephras" }
-- Zephras Isle may count as a land of its own; then that number will do, map or no map.
local function landOf(map, land)
    local isle = ISLAND[map]
    if isle == "zephras" and land ~= 0 and land ~= 1 then return land end
    return isle or land
end

-- The game only says which flight points you have while a flight master's map is open.
local function myFlights(make)
    local id = ns.Storage and ns.Storage.Me()
    if not id or not ns.db then return nil end
    ns.db.taxi = ns.db.taxi or {}
    if make then ns.db.taxi[id] = ns.db.taxi[id] or {} end
    return ns.db.taxi[id]
end

local journeys = setmetatable({}, { __mode = "k" })

-- Flying is only worth suggesting when it saves enough, and not to someone walking on by.
local START, KEEP = 0.8, 0.95 -- of the cost of walking: to suggest a flight, and to drop it
local PAST, NEARER = 300, 150 -- yards beyond the flight master, and yards gained, that say no
local memory = {}             -- per destination, until a flight map is opened

local function remember(spot)
    local key = ("%s:%.1f:%.1f"):format(tostring(spot.map), spot.x or 0, spot.y or 0)
    memory[key] = memory[key] or {}
    return memory[key]
end

local function apart(a, north, west) return math.sqrt((a.north - north) ^ 2 + (a.west - west) ^ 2) end

-- Walking away from the flight master that was suggested, towards where you're going.
local function walkedBy(m, north, west, direct)
    if not (m.dock and direct) then return end
    local now, far = GetTime(), apart(m.dock, north, west)
    local jumped = not m.last or now - m.last.at > 15 or apart(m.last, north, west) > 300 -- hearth, loading
    m.last = { north = north, west = west, at = now }
    if jumped or far < m.closest then m.closest, m.direct = far, direct
    elseif far - m.closest >= PAST and m.direct - direct >= NEARER then m.off = true end
end

local function flightsOnly(legs)
    for _, leg in ipairs(legs or {}) do
        if leg.kind ~= "flight" then return false end
    end
    return legs ~= nil
end

ns.On("TAXIMAP_OPENED", function()
    wipe(memory) -- flights are worth another look
    wipe(journeys)
    local known = myFlights(true)
    if not known then return end
    -- Newer clients list the flight master's map this way.
    if C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and GetTaxiMapID then
        local ok, nodes = pcall(C_TaxiMap.GetAllTaxiNodes, GetTaxiMapID())
        for _, node in ipairs(ok and type(nodes) == "table" and nodes or {}) do
            if node.name and (node.state == 0 or node.state == 1) then known[node.name] = true end
        end
    end
    for i = 1, NumTaxiNodes and TaxiNodeName and TaxiNodeGetType and NumTaxiNodes() or 0 do
        local kind, name = TaxiNodeGetType(i), TaxiNodeName(i)
        if name and (kind == "CURRENT" or kind == "REACHABLE") then known[name] = true end
    end
    wipe(journeys)
end)

-- The flight points you have: what Pack Rat saw, and what Long Overdue saw on this character.
local function knownFlights()
    local known = {}
    for name in pairs(myFlights() or {}) do known[name] = true end
    local other = type(LongOverdueCharDB) == "table" and LongOverdueCharDB.taxi
    for name in pairs(type(other) == "table" and other or {}) do known[name] = true end
    return known
end
function Way.KnowsFlights() return next(knownFlights()) ~= nil end

-- Until a flight master's map has been seen, all of your side's are taken as yours.
local function flightPoints()
    local points, known = {}, knownFlights()
    local have
    if next(known) then
        have = {}
        for name in pairs(known) do have[name:match("^[^,]+") or name] = true end
    end
    local side = UnitFactionGroup("player") == "Horde" and "H" or "A"
    for _, m in ipairs(MASTERS) do
        if (m[4] == "B" or m[4] == side) and (not have or have[m[5]]) then
            points[#points + 1] = { map = m[1], x = m[2], y = m[3], name = m[5] }
        end
    end
    return points
end

local function walk(a, b)
    if a.land ~= b.land then return nil end
    return math.sqrt((a.north - b.north) ^ 2 + (a.west - b.west) ^ 2)
end

local function place(loc)
    local land, north, west = Way.World(loc.map, loc.x / 100, loc.y / 100)
    if land then
        return { land = landOf(loc.map, land), continent = land, north = north, west = west }
    end
end

-- The flight master of that name on your side.
function Way.Master(name)
    local side = UnitFactionGroup("player") == "Horde" and "H" or "A"
    for _, m in ipairs(MASTERS) do
        if m[5] == name and (m[4] == "B" or m[4] == side) then return { map = m[1], x = m[2], y = m[3], name = name } end
    end
end

-- Take off and landing change the answer at once.
function Way.Refresh() wipe(journeys) end
-- The docks and the lines between them, for the departure timer.
Way.Docks, Way.Lines = DOCKS, LINES

-- The cheapest rides from where you stand to the spot: { { dock, to, kind }, ... }, nil on foot.
local function plan(spot)
    local land, north, west, map = Way.Standing()
    local goal = place(spot)
    -- In the air, or aboard a zeppelin, the way on starts where you will get off.
    local landing = ns.Flights and ns.Flights.Landing() or ns.Towers and ns.Towers.RidingTo()
    if landing then
        local down = place(landing)
        if down then land, north, west, map = down.continent, down.north, down.west, landing.map end
    end
    if not land or not goal then return nil end
    local start = { land = landOf(map, land), north = north, west = west }

    local side = UnitFactionGroup("player")
    local places, docks, rides = {}, {}, {}
    for _, line in ipairs(LINES) do
        local a, b, kind, who, oneWay = line[1], line[2], line[3], line[4], line[5]
        if not who or who == side then
            for _, key in ipairs({ a, b }) do
                if not places[key] then places[key], docks[key] = place(DOCKS[key]), DOCKS[key] end
            end
            if places[a] and places[b] then
                local price = line[6] and line[6] ~= side and RIDE + STRANGE or RIDE
                rides[#rides + 1] = { from = a, to = b, kind = kind, price = price }
                if not oneWay then rides[#rides + 1] = { from = b, to = a, kind = kind, price = price } end
            end
        end
    end
    local flights = flightPoints()
    for i, point in ipairs(flights) do docks["taxi" .. i], places["taxi" .. i] = point, place(point) end
    for i = 1, #flights do
        for j = 1, #flights do
            local a, b = places["taxi" .. i], places["taxi" .. j]
            local far = i ~= j and a and b and walk(a, b)
            if far then rides[#rides + 1] = { from = "taxi" .. i, to = "taxi" .. j, kind = "flight", price = FLY + far * FLY_SPEED } end
        end
    end

    local direct = walk(start, goal)
    local flying = landing or (ns.Flights and ns.Flights.Flying())
    local m = remember(spot)
    if not flying then walkedBy(m, start.north, start.west, direct) end

    local function search(noFlight)
    local best, legs = direct, nil
    local cost, path, seen = {}, {}, {}
    local function board(here, spent, soFar)
        local flown = soFar[#soFar] and soFar[#soFar].kind == "flight" -- one flight goes all the way
        for _, ride in ipairs(rides) do
            local flight = ride.kind == "flight"
            local far = not (flight and (flown or noFlight)) and places[ride.from] and walk(here, places[ride.from])
            local total = far and spent + far + ride.price
            -- A flight master farther from the goal than you are is a step the wrong way.
            local out = total and flight and direct and walk(places[ride.from], goal)
            if out and out > direct then total = total + out - direct end
            if total and (not cost[ride.to] or total < cost[ride.to]) then
                cost[ride.to] = total
                local list = {}
                for i, leg in ipairs(soFar) do list[i] = leg end
                list[#list + 1] = { dock = docks[ride.from], to = docks[ride.to], kind = ride.kind }
                path[ride.to] = list
            end
        end
    end
    board(start, 0, {})
    while true do
        local at
        for key, value in pairs(cost) do
            if not seen[key] and (not at or value < cost[at]) then at = key end
        end
        if not at then break end
        seen[at] = true
        local far = walk(places[at], goal)
        if far and (not best or cost[at] + far < best) then best, legs = cost[at] + far, path[at] end
        board(places[at], cost[at], path[at])
    end
    return legs, best
    end

    local legs, best = search(m.off)
    local using = false
    if direct and flightsOnly(legs) then
        if best > direct * (m.using and not flying and KEEP or START) then legs = search(true)
        else using = true end
    end
    if not flying then
        m.using = using
        local dock = using and legs[1].dock
        if dock and m.name ~= dock.name then -- watch how you go from here
            local at = place(dock)
            m.name, m.dock = dock.name, at
            m.closest, m.direct = apart(at, start.north, start.west), direct
            m.last = { north = start.north, west = start.west, at = GetTime() }
        end
    end
    return legs
end

-- Asked many times a second, so an answer is kept for a second.
function Way.Journey(spot)
    local now = GetTime()
    local kept = journeys[spot]
    if kept and now - kept.at < 1 then return kept.legs end
    local legs = plan(spot)
    journeys[spot] = { at = now, legs = legs }
    return legs
end

-- "Take the zeppelin from Orgrimmar to Undercity, then ..."
function Way.Directions(legs)
    local parts = {}
    for i, leg in ipairs(legs) do
        if leg.kind == "flight" then
            parts[i] = ("fly from %s to %s"):format(leg.dock.name, leg.to.name)
        else
            parts[i] = ("take the %s from %s to %s"):format(leg.kind, leg.dock.name, leg.to.name)
        end
    end
    local text = table.concat(parts, ", then ")
    return (text:gsub("^%l", string.upper)) .. "."
end

---------------------------------------------------------------- the line on the map
local DOT = "Interface\\AddOns\\PackRat\\Textures\\Dot" -- a crisp circle with a dark edge
-- Walking is evenly spaced green dots. A ride is one smooth arch: blue by boat, purple by
-- zeppelin, orange by flight path. size and gap are in screen pixels.
local STYLE = {
    guess = { color = { 0.8, 0.8, 0.8 }, alpha = 0.7, size = 8, gap = 18 },
    walk = { color = { 0.35, 1, 0.4 }, size = 10, gap = 14 },
    boat = { color = { 0.3, 0.7, 1 }, size = 3.5, gap = 3, word = "Boat to " },
    zeppelin = { color = { 0.82, 0.5, 1 }, size = 3.5, gap = 3, word = "Zeppelin to " },
    skyboat = { color = { 0.45, 0.9, 0.95 }, size = 3.5, gap = 3, word = "Skyboat to " },
    flight = { color = { 1, 0.6, 0.15 }, size = 3.5, gap = 3, word = "Fly to " },
}
local PIECES = 40 -- straight pieces in one arch
local layer
local dots, rims, lines, names = {}, {}, {}, {}
Way.drawn = 0 -- dots on the map now
Way.arched = 0 -- pieces of arches on the map now

-- The game may not say where a spot falls when it is off a zone's map. A map is a flat
-- square of the world, so two of its corners are enough to work it out.
local function reckon(mapID, point)
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
    if not info or (info.mapType or 0) < 2 then return nil end -- not the world map
    local land, n0, w0 = Way.World(mapID, 0, 0)
    local other, n1, w1 = Way.World(mapID, 1, 1)
    if land ~= point[1] or other ~= land or n0 == n1 or w0 == w1 then return nil end
    return (point[3] - w0) / (w1 - w0), (point[2] - n0) / (n1 - n0)
end

-- With OpenMap the world map shows the zones around this one too, so places can fall past
-- the edge of the zone's own map. Asked every time: it may load late, or not be installed.
function Way.Stitched()
    local api = rawget(_G, "OpenMapAPI")
    return api and api.IsStitched and api.CanvasFromWorldPos and api.IsStitched() and true or false
end

-- The frame level for something on the map: OpenMap's artwork must not cover it.
function Way.Level(level, above)
    if Way.Stitched() and OpenMapAPI.ArtTopLevel then
        local top = OpenMapAPI.ArtTopLevel()
        if type(top) == "number" then level = math.min(9999, math.max(level, top + above)) end
    end
    return level
end

local function onMap(mapID, point)
    if Way.Stitched() then return OpenMapAPI.CanvasFromWorldPos(point[1], point[2], point[3]) end
    if not (C_Map.GetMapPosFromWorldPos and CreateVector2D) then return reckon(mapID, point) end
    local ok, found, at = pcall(C_Map.GetMapPosFromWorldPos, point[1], CreateVector2D(point[2], point[3]), mapID)
    if ok and found == mapID and at then return at:GetXY() end
    return reckon(mapID, point)
end

-- Where a spot falls on another map than its own, as 0 to 1. A spot beyond the edge is
-- held at the edge, on the side it lies (third result true). Nil on another continent.
function Way.OnMap(mapID, spot)
    local goal = place(spot)
    if not goal then return nil end
    local x, y = onMap(mapID, { goal.continent, goal.north, goal.west })
    if not x then return nil end
    if Way.Stitched() then return x, y, false end -- the map goes on past the edge
    local dx, dy = x - 0.5, y - 0.5
    local far = math.max(math.abs(dx), math.abs(dy))
    if far <= 0.5 then return x, y, false end
    return 0.5 + dx * 0.46 / far, 0.5 + dy * 0.46 / far, true
end

-- The points along the way: { continent, north, west }, with .ride where you board.
-- Walking stretches follow the routes that have been learned.
local last -- where you were last seen: the game can fall silent for a moment, say in a fight
local function points(spot)
    local land, north, west = Way.Standing()
    if land then last = { land, north, west, GetTime() }
    elseif last and GetTime() - last[4] < 30 then land, north, west = last[1], last[2], last[3] end
    local goal = place(spot)
    if not land or not goal then return nil end
    local list = { { land, north, west } }
    local landing = ns.Flights and ns.Flights.Landing()
    local down = landing and place(landing)
    if down then -- the rest of the flight you're on
        list[1].fly = true
        for _, p in ipairs(ns.Flights.Ahead()) do list[#list + 1] = { p[1], p[2], p[3], fly = true } end
        list[#list + 1] = { down.continent, down.north, down.west }
    end
    local aboard = not down and ns.Towers and ns.Towers.RidingTo()
    local dock = aboard and place(aboard)
    if dock then -- the rest of the ride first, never back to where you boarded
        list[1].ride = { kind = "zeppelin", to = aboard }
        list[#list + 1] = { dock.continent, dock.north, dock.west }
        local way, on = ns.Towers.Points(aboard.key)
        if way and on == dock.continent then
            list[#list].tower = true
            for i = #way, 1, -1 do list[#list + 1] = { on, way[i][1], way[i][2], tower = i > 1 or nil, towerBottom = i == 1 or nil } end
        end
    end
    for n, leg in ipairs(Way.Journey(spot) or {}) do
        local a, b = place(leg.dock), place(leg.to)
        if a and b then
            local flight = leg.kind == "flight" and ns.Flights
            -- A zeppelin tower: walk its known way up, and down the other end.
            local up = leg.kind == "zeppelin" and ns.Towers and leg.dock.name .. ">" .. leg.to.name
            local down = up and leg.to.name .. ">" .. leg.dock.name
            if up and ns.Towers.IsTower(up) then
                local prev = list[#list]
                if n == 1 and prev and ns.Towers.Inside(up, prev[1], prev[2], prev[3]) then prev.tower = true end
                local way, land
                if n == 1 and not dock and prev then way, land = ns.Towers.Ahead(up, prev[1], prev[2], prev[3])
                else way, land = ns.Towers.Points(up) end
                for _, p in ipairs(land == a.continent and way or {}) do list[#list + 1] = { a.continent, p[1], p[2], tower = true } end
            end
            list[#list + 1] = { a.continent, a.north, a.west, ride = leg, fly = flight and true or nil }
            for _, p in ipairs(flight and ns.Flights.Track(leg.dock.name, leg.to.name) or {}) do
                list[#list + 1] = { p[1], p[2], p[3], fly = true }
            end
            list[#list + 1] = { b.continent, b.north, b.west }
            if down and ns.Towers.IsTower(down) then
                local way, land = ns.Towers.Points(down)
                if land == b.continent and way then
                    list[#list].tower = true
                    for i = #way, 1, -1 do list[#list + 1] = { b.continent, way[i][1], way[i][2], tower = i > 1 or nil, towerBottom = i == 1 or nil } end
                end
            end
        end
    end
    list[#list + 1] = { goal.continent, goal.north, goal.west }
    local full = {}
    for i, point in ipairs(list) do
        full[#full + 1] = point
        local to = list[i + 1]
        local walking = to and not point.ride and not point.fly and point[1] == to[1]
            and not (point.tower and (to.tower or to.ride or to.towerBottom))
        -- A walking way round hills and walls comes first; learned routes otherwise.
        local path = walking and ns.Paths and ns.Paths.Walk(point[1], point[2], point[3], to[2], to[3])
        if path then
            for j = 1, #path - 1 do
                -- Not round and round the foot of a zeppelin tower: straight on from there.
                if ns.Towers and ns.Towers.AtFoot(point[1], path[j][1], path[j][2]) then break end
                full[#full + 1] = { point[1], path[j][1], path[j][2] }
            end
        elseif walking and ns.Trails then
            local route = ns.Trails.Route(point[1], point[2], point[3], to[2], to[3])
            local from = #full
            for _, turn in ipairs(route or {}) do
                if ns.Towers and ns.Towers.AtFoot(point[1], turn[1], turn[2]) then break end
                full[#full + 1] = { point[1], turn[1], turn[2] }
            end
            -- Where nobody has walked, the dots show the direction only: mark them so.
            local n, w = to[2] - point[2], to[3] - point[3]
            if n * n + w * w > 60 * 60 then
                if not route then full[from].guess = true
                elseif not route.arrives then full[#full].guess = true end
            end
        end
    end
    return full
end

-- The space between dots on the map. It only halves or doubles as you zoom, so the dots
-- already there stay put instead of sliding about.
function Way.Gap(pixels, scale) return pixels / 2 ^ math.floor(math.log(scale) / math.log(2) + 0.5) end

-- Draws the way to the spot on the shown world map; nil clears it.
function Way.Draw(spot)
    local used, strokes, labels = 0, 0, 0
    local canvas = WorldMapFrame and WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child
    if not canvas then return end
    local shown = spot and not (WorldMapFrame.IsShown and not WorldMapFrame:IsShown())
    local list = shown and points(spot)
    local width, height = canvas:GetWidth(), canvas:GetHeight()
    if list and width and height and width > 0 then
        if not layer then
            layer = CreateFrame("Frame", nil, canvas)
            layer:SetAllPoints()
        end
        -- High up, or map artwork laid over the canvas hides it. Just under Long Overdue's
        -- line (8000), and under the mark you are looking for (9000).
        layer:SetFrameLevel(Way.Level(7990, 10))
        local mapID = WorldMapFrame:GetMapID()
        local scale = WorldMapFrame.GetCanvasScale and WorldMapFrame:GetCanvasScale() or 1
        if not scale or scale <= 0 then scale = 1 end

        local function put(x, y, color, size, alpha)
            used = used + 1
            local dot = dots[used]
            if not dot then
                dot = layer:CreateTexture(nil, "OVERLAY")
                dot:SetTexture(DOT)
                dots[used] = dot
            end
            dot:SetVertexColor(color[1], color[2], color[3], alpha or 1)
            dot:SetSize(size / scale, size / scale)
            dot:ClearAllPoints()
            dot:SetPoint("CENTER", canvas, "TOPLEFT", x, -y)
            dot:Show()
        end
        local stitched = Way.Stitched()
        local most = stitched and 1500 or 700 -- dots; a way across several zones needs more
        local function inside(x, y) return stitched or x >= 0 and x <= width and y >= 0 and y <= height end
        -- A dark line underneath, the colour on top.
        local function stroke(x1, y1, x2, y2, style)
            strokes = strokes + 1
            local line, rim = lines[strokes], rims[strokes]
            if not line then
                rim = layer:CreateLine(nil, "BORDER")
                line = layer:CreateLine(nil, "ARTWORK")
                lines[strokes], rims[strokes] = line, rim
            end
            rim:SetColorTexture(0.05, 0.04, 0.02, 0.9)
            line:SetColorTexture(style.color[1], style.color[2], style.color[3])
            for part, thick in pairs({ [line] = style.size, [rim] = style.size + 3 }) do
                -- Never thinner than one unit, or the game may not draw it close up.
                part:SetThickness(math.max(1, thick / scale))
                part:SetStartPoint("TOPLEFT", canvas, x1, -y1)
                part:SetEndPoint("TOPLEFT", canvas, x2, -y2)
                part:Show()
            end
        end

        local carry = 0 -- so the dots stay evenly spaced round the corners
        for i = 1, #list - 1 do
            local a, b = list[i], list[i + 1]
            local x1, y1 = onMap(mapID, a)
            local x2, y2 = onMap(mapID, b)
            local off -- a ride whose far end is on the other continent leaves the map that way
            if a.ride and (x1 == nil) ~= (x2 == nil) then
                -- Seen on the world map; failing that, Kalimdor lies west of the other.
                local ax, ay = onMap(947, a)
                local bx, by = onMap(947, b)
                local ux, uy = b[1] == 1 and -1 or 1, 0
                if ax and bx then ux, uy = (bx - ax) * width, (by - ay) * height end
                local far = math.sqrt(ux * ux + uy * uy)
                if far > 0 then ux, uy = ux / far, uy / far else ux, uy = 1, 0 end
                if x1 then x2, y2 = x1 + ux * 0.7, y1 + uy * 0.7 * width / height
                else x1, y1 = x2 - ux * 0.7, y2 - uy * 0.7 * width / height end
                off = true
            end
            if x1 and x2 then
                local px, py = x1 * width, y1 * height
                local dx, dy = x2 * width - px, y2 * height - py
                local long = math.sqrt(dx * dx + dy * dy)
                local style = STYLE[a.fly and "flight" or a.ride and a.ride.kind or a.guess and "guess" or "walk"]
                -- A boat or zeppelin arches over the map, always bulging upwards. Walking goes
                -- straight, and a flight follows its own line.
                local bx, by = 0, 0
                local riding = a.ride or a.fly
                if a.ride and not a.fly and long > 0 then
                    local side = dx >= 0 and 1 or -1
                    local bulge = off and 0.1 or 0.22 -- flatter when leaving, so it stays in view
                    bx, by = side * dy / long * long * bulge, -side * dx / long * long * bulge
                end
                local function at(t)
                    return px + dx * t + bx * 4 * t * (1 - t), py + dy * t + by * 4 * t * (1 - t)
                end
                if riding and layer.CreateLine then
                    local pieces = a.fly and math.max(1, math.min(PIECES, math.ceil(long * PIECES / width))) or PIECES
                    local ax, ay = at(0)
                    for piece = 1, pieces do
                        local x, y = at(piece / pieces)
                        if inside(ax, ay) and inside(x, y) then stroke(ax, ay, x, y, style) end
                        ax, ay = x, y
                    end
                    carry = 0
                else
                    local gap, reach = Way.Gap(style.gap, scale), riding and long * 1.1 or long
                    local d = riding and 0 or carry
                    while d <= reach and used < most do
                        local x, y = at(long > 0 and d / reach or 0)
                        if inside(x, y) then put(x, y, style.color, riding and 10 or style.size, style.alpha) end
                        d = d + gap
                    end
                    carry = riding and 0 or d - long
                end
                -- Name the ride at the dock where you board it.
                if a.ride and inside(px, py) then
                    labels = labels + 1
                    local name = names[labels]
                    if not name then
                        name = CreateFrame("Frame", nil, layer)
                        name:SetSize(1, 1)
                        name.text = name:CreateFontString(nil, "OVERLAY", "GameFontNormal")
                        if STANDARD_TEXT_FONT then name.text:SetFont(STANDARD_TEXT_FONT, 13, "OUTLINE") end
                        name.text:SetPoint("BOTTOM", name, "CENTER", 0, 6)
                        names[labels] = name
                    end
                    name:SetScale(1 / scale)
                    name:ClearAllPoints()
                    name:SetPoint("CENTER", canvas, "TOPLEFT", px * scale, -py * scale)
                    name.text:SetTextColor(style.color[1], style.color[2], style.color[3])
                    name.text:SetText(style.word .. a.ride.to.name)
                    name:Show()
                end
            end
        end
    end
    for i = used + 1, #dots do dots[i]:Hide() end
    for i = strokes + 1, #lines do
        lines[i]:Hide()
        rims[i]:Hide()
    end
    for i = labels + 1, #names do names[i]:Hide() end
    Way.drawn, Way.arched = used, strokes
end

---------------------------------------------------------------- the path on the minimap
-- The same way as on the world map: dots to walk, lines to ride or fly, cut off at the edge.
local EDGE = 0.92 -- of the minimap's radius
local mini = { dots = {}, lines = {} }
Way.miniDots, Way.miniLines = 0, 0
Way.Points = points

-- The part of a piece inside the minimap, as fractions of the way along it.
local function clip(x1, y1, x2, y2, square)
    local dx, dy = x2 - x1, y2 - y1
    local from, to = 0, 1
    if square then
        for _, side in ipairs({ { -dx, x1 + EDGE }, { dx, EDGE - x1 }, { -dy, y1 + EDGE }, { dy, EDGE - y1 } }) do
            local p, q = side[1], side[2]
            if p == 0 then
                if q < 0 then return nil end
            elseif p < 0 then from = math.max(from, q / p)
            else to = math.min(to, q / p) end
        end
    else
        local a, b, c = dx * dx + dy * dy, 2 * (x1 * dx + y1 * dy), x1 * x1 + y1 * y1 - EDGE * EDGE
        local root = b * b - 4 * a * c
        if a == 0 or root <= 0 then return nil end
        root = math.sqrt(root)
        from, to = math.max(0, (-b - root) / (2 * a)), math.min(1, (-b + root) / (2 * a))
    end
    if from < to then return from, to end
end

-- list from Way.Points, or nil to clear. facing: only when the minimap turns with you.
function Way.DrawMini(list, facing)
    local used, drawn = 0, 0
    local continent, north, west
    if list then continent, north, west = Way.Standing() end
    local radius = list and C_Minimap and C_Minimap.GetViewRadius and C_Minimap.GetViewRadius()
    if ns.Hidden(radius) then radius = nil end
    if continent and radius and radius > 0 and Minimap and Minimap.GetWidth then
        if not mini.frame then
            mini.frame = CreateFrame("Frame", nil, Minimap)
            mini.frame:SetAllPoints()
        end
        mini.frame:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 2)
        local half = Minimap:GetWidth() / 2
        local square = GetMinimapShape and GetMinimapShape() == "SQUARE"
        local cos, sin = math.cos(facing or 0), math.sin(facing or 0)
        -- Where a spot falls: 0,0 is you, 1 is the edge of the minimap.
        local function off(p)
            local up, right = p[2] - north, west - p[3]
            return (right * cos + up * sin) / radius, (up * cos - right * sin) / radius
        end
        local carry = 0
        local first = list[1]
        -- You have moved since the way was worked out, so it starts where you are now.
        local a = { continent, north, west, ride = first.ride, fly = first.fly, guess = first.guess }
        for i = 2, #list do
            local b = list[i]
            if a[1] == continent and b[1] == continent then
                local x1, y1 = off(a)
                local x2, y2 = off(b)
                local from, to = clip(x1, y1, x2, y2, square)
                local style = STYLE[a.fly and "flight" or a.ride and a.ride.kind or a.guess and "guess" or "walk"]
                local dx, dy = (x2 - x1) * half, (y2 - y1) * half
                local long = math.sqrt(dx * dx + dy * dy)
                if a.ride or a.fly then
                    if from and mini.frame.CreateLine then
                        drawn = drawn + 1
                        local line = mini.lines[drawn]
                        if not line then
                            line = mini.frame:CreateLine(nil, "ARTWORK")
                            mini.lines[drawn] = line
                        end
                        line:SetColorTexture(style.color[1], style.color[2], style.color[3])
                        line:SetThickness(2.5)
                        line:SetStartPoint("CENTER", Minimap, (x1 + (x2 - x1) * from) * half, (y1 + (y2 - y1) * from) * half)
                        line:SetEndPoint("CENTER", Minimap, (x1 + (x2 - x1) * to) * half, (y1 + (y2 - y1) * to) * half)
                        line:Show()
                    end
                    carry = 0
                elseif long > 0 then
                    local gap = 9
                    if from then
                        local d = carry + math.ceil(math.max(0, from * long - carry) / gap) * gap
                        while d <= to * long and used < 80 do
                            used = used + 1
                            local dot = mini.dots[used]
                            if not dot then
                                dot = mini.frame:CreateTexture(nil, "OVERLAY")
                                dot:SetTexture(DOT)
                                mini.dots[used] = dot
                            end
                            dot:SetVertexColor(style.color[1], style.color[2], style.color[3], style.alpha or 1)
                            dot:SetSize(6, 6)
                            dot:ClearAllPoints()
                            dot:SetPoint("CENTER", Minimap, "CENTER", (x1 + (x2 - x1) * d / long) * half,
                                (y1 + (y2 - y1) * d / long) * half)
                            dot:Show()
                            d = d + gap
                        end
                    end
                    carry = (carry - long) % gap
                end
            end
            a = b
        end
    end
    for i = used + 1, #mini.dots do mini.dots[i]:Hide() end
    for i = drawn + 1, #mini.lines do mini.lines[i]:Hide() end
    Way.miniDots, Way.miniLines = used, drawn
end
