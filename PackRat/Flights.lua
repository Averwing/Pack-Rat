-- Flights: which flight masters a flight passes, and the real line it takes, recorded while
-- you ride. Long Overdue reads PackRatDB.flights["From>To"] = { continent, north1, west1, ... }.
local _, ns = ...
local Flights = {}
ns.Flights = Flights

local EVERY = 60     -- yards between saved positions
local ARRIVED = 250  -- this near the flight master counts as getting there

local function open(value) if ns.Hidden(value) then return nil end return value end
local function short(name)
    name = open(name)
    return type(name) == "string" and name:match("^[^,]+") or nil
end
local function node(i) return TaxiNodeName and short(TaxiNodeName(i)) end
local function nodeType(i) return TaxiNodeGetType and open(TaxiNodeGetType(i)) end
local function count() return NumTaxiNodes and open(NumTaxiNodes()) or 0 end

---------------------------------------------------------------- the flight map
local here -- the master whose map was last open

-- The stops on each flight from the master you're talking to.
function Flights.Learn()
    for i = 1, count() do
        if nodeType(i) == "CURRENT" then here = node(i) end
    end
    if not (ns.db and GetNumRoutes and TaxiGetNodeSlot) then return end
    for i = 1, count() do
        if nodeType(i) == "REACHABLE" then
            local stops = {}
            for leg = 1, open(GetNumRoutes(i)) or 0 do
                local from, to = open(TaxiGetNodeSlot(i, leg, true)), open(TaxiGetNodeSlot(i, leg, false))
                if leg == 1 and from then stops[1] = node(from) end
                if to then stops[#stops + 1] = node(to) end
            end
            if #stops > 1 then
                ns.db.hops = ns.db.hops or {}
                ns.db.hops[stops[1] .. ">" .. stops[#stops]] = stops
            end
        end
    end
end
ns.On("TAXIMAP_OPENED", function() ns.Safe(Flights.Learn) end)

---------------------------------------------------------------- in the air
local taking, air -- the flight just chosen, and the one you're on

function Flights.Took(slot)
    local from = here
    for i = 1, count() do
        if nodeType(i) == "CURRENT" then from = node(i) end
    end
    local to = node(slot)
    if from and to then taking = { from = from, to = to, at = GetTime() } end
end

function Flights.Hook()
    if hooksecurefunc and TakeTaxiNode then
        pcall(hooksecurefunc, "TakeTaxiNode", function(slot) ns.Safe(Flights.Took, slot) end)
    end
end
Flights.Hook()

function Flights.Flying()
    return UnitOnTaxi and open(UnitOnTaxi("player")) and true or false
end

-- The flight master you're flying to, when Pack Rat saw you pick it.
function Flights.Landing()
    return air and Flights.Flying() and ns.MapPath.Master(air.to) or nil
end

local function position()
    if not UnitPosition then return nil end
    local north, west, _, continent = UnitPosition("player")
    if ns.Hidden(north) or ns.Hidden(west) or ns.Hidden(continent) or not north or not west then return nil end
    return continent, north, west
end

local function add(track, north, west, apart)
    local n = #track
    if n == 1 or (track[n - 1] - north) ^ 2 + (track[n] - west) ^ 2 >= apart * apart then
        track[n + 1], track[n + 2] = math.floor(north + 0.5), math.floor(west + 0.5)
    end
end

-- Looked at twice a second: take off, the way there, and landing.
function Flights.Watch()
    if Flights.Flying() then
        if not air and taking and GetTime() - taking.at < 30 then
            air, taking = { from = taking.from, to = taking.to, track = {} }, nil
            ns.MapPath.Refresh()
        end
        local continent, north, west = position()
        if air and continent then
            if not air.track[1] then air.track[1] = continent end
            if air.track[1] == continent then add(air.track, north, west, EVERY) end
        end
    elseif air then
        -- Only a flight that reached where it was going is kept.
        local master = ns.MapPath.Master(air.to)
        local land, n, w
        if master then land, n, w = ns.MapPath.World(master.map, master.x / 100, master.y / 100) end
        local continent, north, west = position()
        if land and continent == land and air.track[1] == land and ns.db and ns.Get("trailLearn")
            and (n - north) ^ 2 + (w - west) ^ 2 < ARRIVED * ARRIVED then
            add(air.track, north, west, 10)
            if #air.track >= 5 then
                ns.db.flights = ns.db.flights or {}
                ns.db.flights[air.from .. ">" .. air.to] = air.track
            end
        end
        air = nil
        ns.MapPath.Refresh()
    end
end

local ticker, since = CreateFrame("Frame"), 0
ticker:SetScript("OnUpdate", function(_, elapsed)
    since = since + (elapsed or 0)
    if since < 0.5 then return end
    since = 0
    if ns.db then ns.Safe(Flights.Watch) end
end)

---------------------------------------------------------------- the line a flight takes
local function theirs(key)
    local t = type(LongOverdueDB) == "table" and LongOverdueDB[key]
    return type(t) == "table" and t or {}
end

-- A flight someone recorded, this way round or the other: { { continent, north, west }, ... }.
local function recorded(from, to)
    local key, back = from .. ">" .. to, to .. ">" .. from
    local mine, other = ns.db and ns.db.flights or {}, theirs("flights")
    local track, reverse = mine[key] or other[key], false
    if not track then track, reverse = mine[back] or other[back], true end
    if type(track) ~= "table" or #track < 5 then return nil end
    local spots = {}
    for i = 2, #track - 1, 2 do
        local spot = { track[1], track[i], track[i + 1] }
        if reverse then table.insert(spots, 1, spot) else spots[#spots + 1] = spot end
    end
    return spots
end

-- A smooth curve through a handful of spots.
function Flights.Curve(spots)
    if #spots < 3 then return spots end
    local out = {}
    for i = 1, #spots - 1 do
        local a, b, c, d = spots[i - 1] or spots[i], spots[i], spots[i + 1], spots[i + 2] or spots[i + 1]
        for step = 0, 7 do
            local t = step / 8
            local function at(k)
                return 0.5 * (2 * b[k] + (c[k] - a[k]) * t + (2 * a[k] - 5 * b[k] + 4 * c[k] - d[k]) * t * t
                    + (3 * b[k] - a[k] - 3 * c[k] + d[k]) * t * t * t)
            end
            out[#out + 1] = { b[1], at(2), at(3) }
        end
    end
    out[#out + 1] = spots[#spots]
    return out
end

local function stops(from, to)
    local mine, other = ns.db and ns.db.hops or {}, theirs("hops")
    local key, back = from .. ">" .. to, to .. ">" .. from
    if mine[key] or other[key] then return mine[key] or other[key] end
    local list = mine[back] or other[back]
    if not list then return { from, to } end
    local turned = {}
    for i = #list, 1, -1 do turned[#turned + 1] = list[i] end
    return turned
end

-- The way a flight goes: the recorded line, or else a curve through the masters it passes.
function Flights.Track(from, to)
    local known = recorded(from, to)
    if known then return known end
    local spots = {}
    for _, name in ipairs(stops(from, to)) do
        local master = ns.MapPath.Master(name)
        if master then
            local land, north, west = ns.MapPath.World(master.map, master.x / 100, master.y / 100)
            if land then spots[#spots + 1] = { land, north, west } end
        end
    end
    return Flights.Curve(spots)
end

-- What is left of the flight you're on.
function Flights.Ahead()
    local ahead = {}
    if not Flights.Landing() then return ahead end
    local continent, north, west = position()
    if not continent then return ahead end
    local track, nearest, best = Flights.Track(air.from, air.to), 0, nil
    for i, p in ipairs(track) do
        local d = (p[2] - north) ^ 2 + (p[3] - west) ^ 2
        if not best or d < best then nearest, best = i, d end
    end
    for i = nearest + 1, #track do ahead[#ahead + 1] = { track[i][1], track[i][2], track[i][3] } end
    return ahead
end

function Flights.Forget()
    if ns.db then ns.db.flights, ns.db.hops = nil, nil end
end
