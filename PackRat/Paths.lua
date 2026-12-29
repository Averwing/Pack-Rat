-- Walking ways round walls and hills. Shortest Path Forever is asked through the calls it
-- offers other add-ons; without it, the walking network in OpenXP's data add-on is read and
-- searched. Nothing of theirs is copied or passed on, and their journeys are left alone.
-- Ways found are saved between games.
local _, ns = ...

local Paths = {}
ns.Paths = Paths

local OWNER, NEAR, KEEP = "PackRat", 50, 40
local failed, busy, last = {}, nil, nil
local graph, graphMap

local function saved()
    if not ns.db then return {} end
    if type(ns.db.ways) ~= "table" then ns.db.ways = {} end
    return ns.db.ways
end

local function api()
    local theirs = rawget(_G, "ShortestPathForever")
    local calls = type(theirs) == "table" and theirs.API
    return calls and calls.WalkPath and calls or nil
end

-- Their places are a map and two fractions of it.
local function placeOf(continent, north, west)
    if not (C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
    local ok, map, at = pcall(C_Map.GetMapPosFromWorldPos, continent, CreateVector2D(north, west))
    if not ok or not map or not at then return nil end
    local x, y = at:GetXY()
    if x < 0 or x > 1 or y < 0 or y > 1 then return nil end
    return { map = map, x = x, y = y }
end

-- The part of a way still ahead of someone standing at north, west; nil if they are off it.
local function ahead(line, north, west)
    local best, from = NEAR * NEAR, nil
    for i = 1, #line - 1 do
        local a, b = line[i], line[i + 1]
        local dn, dw = b[1] - a[1], b[2] - a[2]
        local long = dn * dn + dw * dw
        local t = long > 0 and ((north - a[1]) * dn + (west - a[2]) * dw) / long or 0
        t = math.max(0, math.min(1, t))
        local off = (a[1] + dn * t - north) ^ 2 + (a[2] + dw * t - west) ^ 2
        if off <= best then best, from = off, i + 1 end
    end
    if not from then return nil end
    local rest = {}
    for i = from, #line do rest[#rest + 1] = line[i] end
    return rest
end

local function keep(continent, toNorth, toWest, line, version)
    local routes = saved()
    table.insert(routes, 1, { continent = continent, north = toNorth, west = toWest, line = line, version = version })
    routes[KEEP + 1] = nil
end

---------------------------------------------------------------- OpenXP's walking network
local function network()
    local data = rawget(_G, "OpenXP_Nav")
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded
    if not data and loaded and loaded("OpenXP") and C_AddOns.LoadAddOn then
        pcall(C_AddOns.LoadAddOn, "OpenXP_Nav")
        data = rawget(_G, "OpenXP_Nav")
    end
    return type(data) == "table" and data.Unpack and data.packed and data or nil
end

-- One zone is kept unpacked at a time: they are big.
local function unpack(data, map)
    if graphMap == map then return graph end
    local packed = data.packed[map]
    if not packed then return nil end
    local ok, g = pcall(data.Unpack, packed)
    graph, graphMap = ok and type(g) == "table" and not g.grid and g or nil, map
    return graph
end

-- Its points are in world yards: x north, y west.
local function nearest(g, north, west)
    local best, at = 60 * 60, nil
    for i = 1, g.n do
        local d = (g.x[i] - north) ^ 2 + (g.y[i] - west) ^ 2
        if d < best then best, at = d, i end
    end
    return at
end

local function push(heap, score, node, value)
    local i = #heap + 1
    while i > 1 and score[heap[math.floor(i / 2)]] > value do
        heap[i] = heap[math.floor(i / 2)]
        i = math.floor(i / 2)
    end
    heap[i], score[node] = node, value
end

local function pop(heap, score)
    local top, last = heap[1], table.remove(heap)
    local n, i = #heap, 1
    if n > 0 then
        while i * 2 <= n do
            local child = i * 2
            if child < n and score[heap[child + 1]] < score[heap[child]] then child = child + 1 end
            if score[heap[child]] >= score[last] then break end
            heap[i] = heap[child]
            i = child
        end
        heap[i] = last
    end
    return top
end

-- The quickest way through the network (A*; links carry seconds at 7 yards a second).
local function search(g, start, goal)
    local function left(i) return math.sqrt((g.x[i] - g.x[goal]) ^ 2 + (g.y[i] - g.y[goal]) ^ 2) / 7 end
    local cost, from, done, heap, score = { [start] = 0 }, {}, {}, {}, {}
    local looked = 0
    push(heap, score, start, left(start))
    while heap[1] and looked < 30000 do
        local node = pop(heap, score)
        if node == goal then
            local line = {}
            while node do
                table.insert(line, 1, { g.x[node], g.y[node] })
                node = from[node]
            end
            return line
        end
        if not done[node] then
            done[node], looked = true, looked + 1
            local links = g.links[node]
            for i = 1, #links, 2 do
                local other, total = links[i], cost[node] + links[i + 1]
                if not done[other] and (not cost[other] or total < cost[other]) then
                    cost[other], from[other] = total, node
                    push(heap, score, other, total + left(other))
                end
            end
        end
    end
end

-- A way within one zone, when both ends are on its network.
local function fromNetwork(continent, north, west, toNorth, toWest)
    if InCombatLockdown and InCombatLockdown() then return nil, true end
    local data = network()
    if not data then return nil end
    local here, there = placeOf(continent, north, west), placeOf(continent, toNorth, toWest)
    local mine = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local tried = {}
    for _, map in pairs({ here and here.map, there and there.map, mine }) do
        local land = not tried[map] and ns.MapPath.World(map, 0.5, 0.5)
        tried[map] = true
        local g = land == continent and unpack(data, map)
        local start = g and nearest(g, north, west)
        local goal = start and nearest(g, toNorth, toWest)
        local line = goal and search(g, start, goal)
        if line then
            table.insert(line, 1, { north, west })
            line[#line + 1] = { toNorth, toWest }
            return line
        end
    end
end

---------------------------------------------------------------- Shortest Path
local function ask(key, continent, north, west, toNorth, toWest)
    local calls = api()
    local now = GetTime()
    if not calls or (busy and now - busy < 60) or now - (failed[key] or -100) < 30 then return end
    local start, goal = placeOf(continent, north, west), placeOf(continent, toNorth, toWest)
    if not start or not goal then return end
    busy = now
    local ok, cancel, why = pcall(calls.WalkPath, OWNER, start, goal, function(path, reason)
        busy, last = nil, nil
        local line = { { north, west } }
        for _, point in ipairs(path and path.waypoints or {}) do
            local land, n, w = ns.MapPath.World(point.map, point.x, point.y)
            if land == continent then line[#line + 1] = { n, w } end
        end
        if #line < 2 then
            failed[key], last = GetTime(), reason or "no way"
            return
        end
        keep(continent, toNorth, toWest, line, calls.NavVersion and calls.NavVersion())
    end)
    if not ok or not cancel then
        busy, last = nil, not ok and "error" or why
        -- In a fight or still loading passes by itself; anything else waits a while.
        if not ok or (why ~= "combat" and why ~= "loading") then failed[key] = now end
    end
end

-- The turns from one spot to another, { { north, west }, ... }, once Shortest Path has
-- worked them out, or from OpenXP's network. Nil while thinking or when neither has a way.
function Paths.Walk(continent, north, west, toNorth, toWest)
    local calls = api()
    local version = calls and calls.NavVersion and calls.NavVersion()
    for _, route in ipairs(saved()) do
        -- A way saved from older walking data is worked out again.
        local fresh = not version or not route.version or route.version == version
        if fresh and route.continent == continent and math.abs(route.north - toNorth) < 5 and math.abs(route.west - toWest) < 5 then
            local rest = ahead(route.line, north, west)
            if rest then return rest end
        end
    end
    local key = ("%d:%d:%d:%d:%d"):format(continent, north / 40, west / 40, toNorth, toWest)
    ask(key, continent, north, west, toNorth, toWest)
    -- Without Shortest Path, or where it has no way, search OpenXP's network.
    local lost = ("x%d:%d:%d"):format(continent, toNorth, toWest) -- searching is dear: not every step
    if (not calls or failed[key]) and GetTime() - (failed[lost] or -100) >= 30 then
        local line, later = fromNetwork(continent, north, west, toNorth, toWest)
        if line then
            keep(continent, toNorth, toWest, line)
            return ahead(line, north, west)
        end
        if not later then failed[lost] = GetTime() end
    end
    return nil
end

-- Why a stretch has no walking way, for the direction panel.
function Paths.Why()
    if not api() and not rawget(_G, "OpenXP_Nav") then return "Shortest Path isn't running." end
    if InCombatLockdown and InCombatLockdown() then return "It looks again after the fight." end
    if busy then return "Still working the way out." end
    if last then return "Shortest Path found none here (" .. tostring(last) .. ")." end
    return "No walking way found from here."
end

function Paths.Forget()
    failed, busy, last, graph, graphMap = {}, nil, nil, nil, nil
    if ns.db then ns.db.ways = {} end
end
