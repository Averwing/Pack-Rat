-- The Horde zeppelin towers. A dock is one spot on top of a tower, and the game gives
-- add-ons no height, so an arrow aimed at the dock points into the tower's foot. Pack Rat
-- learns the way up when you ride (the walk before the zeppelin leaves, and the walk off
-- after landing), shares it, and leads you along it. Same keys and layout as Long Overdue.
local _, ns = ...
local Towers = {}
ns.Towers = Towers

-- [key] = dock position and the side of the top its zeppelin leaves from.
local DOCKS = {
    ["Orgrimmar>Undercity"] = { map = 1411, x = 51.0, y = 13.9, side = "south side", place = "Orgrimmar" },
    ["Orgrimmar>Grom'gol"] = { map = 1411, x = 50.5, y = 12.7, side = "north side", place = "Orgrimmar" },
    ["Undercity>Orgrimmar"] = { map = 1420, x = 60.6, y = 58.9, side = "west side", place = "Undercity" },
    ["Undercity>Grom'gol"] = { map = 1420, x = 61.9, y = 58.9, side = "east side", place = "Undercity" },
    ["Grom'gol>Orgrimmar"] = { map = 1434, x = 31.2, y = 30.4, side = "side over the water", place = "Grom'gol" },
    ["Grom'gol>Undercity"] = { map = 1434, x = 31.5, y = 29.1, side = "landward side", place = "Grom'gol" },
}
local MOST, LEAST, APART = 16, 3, 6 -- points in a way up, and yards between them
local REACH_EXTRA = 15                -- yards beyond the farthest dock that still count as the tower
local HEARD_RANGE = 150               -- yards from its dock a heard point may be

local function other(key) local a, b = key:match("^(.-)>(.+)$") return b .. ">" .. a end

---------------------------------------------------------------- where things are
local where -- [key] = { continent, north, west, mid = { north, west }, reach }
local function docks()
    if where then return where end
    local found, byPlace = {}, {}
    for key, d in pairs(DOCKS) do
        if not ns.MapPath then return nil end
        local land, north, west = ns.MapPath.World(d.map, d.x / 100, d.y / 100)
        if not land or not north or not west then return nil end -- the map isn't ready yet; try again later
        found[key] = { continent = land, north = north, west = west, side = d.side, place = d.place }
        byPlace[d.place] = byPlace[d.place] or {}
        table.insert(byPlace[d.place], found[key])
    end
    for _, list in pairs(byPlace) do
        local n, w = 0, 0
        for _, one in ipairs(list) do n, w = n + one.north, w + one.west end
        n, w = n / #list, w / #list
        local far = 0
        for _, one in ipairs(list) do far = math.max(far, math.sqrt((one.north - n) ^ 2 + (one.west - w) ^ 2)) end
        for _, one in ipairs(list) do one.mid, one.reach = { n, w }, far + REACH_EXTRA end
    end
    where = found
    return where
end
function Towers.Dock(key) local all = docks() return all and all[key] end
function Towers.IsTower(key) return DOCKS[key] ~= nil end

local function apart(an, aw, bn, bw) return math.sqrt((an - bn) ^ 2 + (aw - bw) ^ 2) end

-- Within the tower's reach?
function Towers.Inside(key, continent, north, west)
    local d = Towers.Dock(key)
    return d and d.continent == continent and apart(d.mid[1], d.mid[2], north, west) <= d.reach or false
end

---------------------------------------------------------------- what is known
local function valid(t, key)
    if type(t) ~= "table" then return nil end
    local way = t[key]
    if type(way) ~= "table" or #way < 1 + LEAST * 2 or (#way - 1) % 2 ~= 0 then return nil end
    return way
end
-- The way up for a key, bottom first: { continent, north, west, ... }. Your own first,
-- then Long Overdue's own, then what was heard.
function Towers.Way(key)
    local lo = type(LongOverdueDB) == "table" and LongOverdueDB or nil
    return valid(ns.db and ns.db.towers, key) or valid(lo and lo.towers, key)
        or valid(ns.db and ns.db.heardTowers, key) or valid(lo and lo.heardTowers, key)
end
local function own(key) return valid(ns.db and ns.db.towers, key) or valid(type(LongOverdueDB) == "table" and LongOverdueDB.towers, key) end

-- As a list of { north, west }, bottom first.
function Towers.Points(key)
    local way = Towers.Way(key)
    if not way then return nil end
    local list = {}
    for i = 2, #way - 1, 2 do list[#list + 1] = { way[i], way[i + 1] } end
    return list, way[1]
end

local function save(key, continent, list)
    if #list < LEAST or not ns.db then return end
    -- Thin it out: at least APART yards between points, at most MOST, keeping both ends.
    local kept = { list[1] }
    for i = 2, #list do
        local last = kept[#kept]
        if apart(last[1], last[2], list[i][1], list[i][2]) >= APART then kept[#kept + 1] = list[i] end
    end
    if apart(kept[#kept][1], kept[#kept][2], list[#list][1], list[#list][2]) > 0 then kept[#kept] = list[#list] end
    while #kept > MOST do table.remove(kept, math.floor(#kept / 2) + 1) end
    if #kept < LEAST then return end
    local way = { continent }
    for _, p in ipairs(kept) do way[#way + 1], way[#way + 2] = math.floor(p[1] + 0.5), math.floor(p[2] + 0.5) end
    ns.db.towers = type(ns.db.towers) == "table" and ns.db.towers or {}
    ns.db.towers[key] = way
end

---------------------------------------------------------------- noticing rides
-- On a boat or zeppelin your own speed is 0 while your position moves.
local walked = {}  -- your recent steps near a tower: { key's place, list }
local ride         -- { from = key, at = time }
local landed       -- { key, continent, list, at }
local was          -- the look before
function Towers.Riding() return ride ~= nil end
-- The dock the zeppelin you're on is going to, while you're aboard.
function Towers.RidingTo()
    if not ride then return nil end
    local to = other(ride.from)
    local d = DOCKS[to]
    return d and { map = d.map, x = d.x, y = d.y, name = d.place, key = to }
end

local function placeAt(continent, north, west)
    local all = docks()
    for key, d in pairs(all or {}) do
        if d.continent == continent and apart(d.mid[1], d.mid[2], north, west) <= d.reach then return d.place, key end
    end
end

local function nearestDock(continent, north, west, within, place)
    local best, near
    for key, d in pairs(docks() or {}) do
        if d.continent == continent and (not place or d.place == place) then
            local far = apart(d.north, d.west, north, west)
            if far <= within and (not near or far < near) then best, near = key, far end
        end
    end
    return best
end

function Towers.Watch()
    if not ns.db or not UnitPosition then return end
    local learn = ns.Get("trailLearn") -- riding is noticed either way; ways up are only kept when learning
    local north, west, _, continent = UnitPosition("player")
    if ns.Hidden(north) or ns.Hidden(west) or ns.Hidden(continent) or not north then was = nil return end
    local speed = GetUnitSpeed and GetUnitSpeed("player")
    if ns.Hidden(speed) then return end
    local now = GetTime()
    local moved = was and was.continent == continent and apart(was.north, was.west, north, west) or 0
    local still = (speed or 0) <= 0
    local carried = still and moved > 2 and was and now - was.at < 2
    was = { continent = continent, north = north, west = west, at = now }

    if ride then
        -- Off at the other end: walking within 60 yards of where it goes, 20 seconds on.
        local to = other(ride.from)
        local d = Towers.Dock(to)
        if not still and d and d.continent == continent and apart(d.north, d.west, north, west) <= 60 and now - ride.at >= 20 then
            landed = { key = to, continent = continent, list = { { north, west } }, at = now }
            ride = nil
        -- Never left: still walking where you boarded, long after it should have gone.
        elseif not still and now - ride.at > 30 and Towers.Dock(ride.from).continent == continent
            and apart(Towers.Dock(ride.from).north, Towers.Dock(ride.from).west, north, west) <= 40 then ride = nil
        elseif now - ride.at > 600 then ride = nil end
        return
    end
    if carried then
        local from = nearestDock(continent, north, west, 40)
        if from then
            local steps = walked.place == DOCKS[from].place and walked.list or {}
            -- The way up: from where you came within the tower's reach to where you stood on board.
            if learn and #steps >= LEAST then save(from, continent, steps) end
            ride, walked, landed = { from = from, at = now }, {}, nil
        end
        return
    end
    if landed then
        -- The way off, until you leave the tower: saved reversed, as the way up.
        if not Towers.Inside(landed.key, continent, north, west) or now - landed.at > 90 then
            local list = {}
            for i = #landed.list, 1, -1 do list[#list + 1] = landed.list[i] end
            if learn and not own(landed.key) then save(landed.key, landed.continent, list) end
            landed = nil
        elseif not still then
            local last = landed.list[#landed.list]
            if apart(last[1], last[2], north, west) >= 2 then landed.list[#landed.list + 1] = { north, west } end
        end
        return
    end
    local place = placeAt(continent, north, west)
    if not place then walked = {} return end
    if walked.place ~= place then walked = { place = place, list = {} } end
    local list = walked.list
    local last = list[#list]
    if not still and (not last or apart(last[1], last[2], north, west) >= 2) then
        list[#list + 1] = { north, west }
        if #list > 200 then table.remove(list, 1) end
    end
end

local since, ticker = 0, CreateFrame("Frame")
ticker:SetScript("OnUpdate", function(_, elapsed)
    since = since + (elapsed or 0)
    if since < 0.5 then return end
    since = 0
    if ns.db then ns.Safe(Towers.Watch) end
end)

---------------------------------------------------------------- the arrow at the tower
local progress = {} -- [key] = the point of the way up you have reached

-- How far up the way you are, moving on only upwards so the dots and arrow never turn back.
local function reached(key, list, north, west)
    local at = progress[key]
    if not at then
        local near
        for _, p in ipairs(list) do
            local far = apart(p[1], p[2], north, west)
            if not near or far < near then near = far end
        end
        for i, p in ipairs(list) do -- from the ground you're at the bottom: the lowest that fits
            if apart(p[1], p[2], north, west) <= near + 4 then at = i break end
        end
    else
        local best, near = at, apart(list[at][1], list[at][2], north, west)
        for i = at + 1, math.min(at + 4, #list) do
            local far = apart(list[i][1], list[i][2], north, west)
            if far < near then best, near = i, far end
        end
        at = best
    end
    progress[key] = at
    return at
end

-- The part of the way up still ahead of you: all of it from outside the tower.
function Towers.Ahead(key, continent, north, west)
    local list, land = Towers.Points(key)
    if not list or land ~= continent or not Towers.Inside(key, continent, north, west) then return list, land end
    local out = {}
    for i = reached(key, list, north, west) + 1, #list do out[#out + 1] = list[i] end
    return out, land
end

-- Is this spot at the foot of (or on) any zeppelin tower?
function Towers.AtFoot(continent, north, west)
    return placeAt(continent, north, west) ~= nil
end

-- Where to point while heading for a tower dock: north, west and words; or nil, words for text only.
function Towers.Guide(key, continent, north, west)
    local d = Towers.Dock(key)
    if not d or d.continent ~= continent then return nil end
    local to = key:match(">(.+)$")
    local list = Towers.Points(key)
    if apart(d.mid[1], d.mid[2], north, west) > d.reach then
        progress[key] = nil
        if list then return list[1][1], list[1][2], "Head for the zeppelin tower. I know the way up." end
        return d.north, d.west, "Head for the zeppelin tower."
    end
    if list then
        local at = reached(key, list, north, west)
        local last = list[#list]
        if at >= #list - 1 and apart(last[1], last[2], north, west) <= 6 then
            return nil, nil, ("Wait here for the zeppelin to %s."):format(to)
        end
        local nxt = list[math.min(at + 1, #list)]
        return nxt[1], nxt[2], ("Up the tower to the zeppelin to %s, on the %s."):format(to, d.side)
    end
    if apart(d.north, d.west, north, west) > 15 then return d.north, d.west, ("Go up the tower. The zeppelin to %s leaves from the %s."):format(to, d.side) end
    return nil, nil, ("Go up the tower. The zeppelin to %s leaves from the %s."):format(to, d.side)
end

---------------------------------------------------------------- passing it on
-- "Z;continent;From>To;north,west north,west ..."
local turnAt = 0
function Towers.Message()
    local mine = {}
    for key in pairs(DOCKS) do
        local way = valid(ns.db and ns.db.towers, key)
        if way then mine[#mine + 1] = { key, way } end
    end
    if #mine == 0 then return nil end
    table.sort(mine, function(a, b) return a[1] < b[1] end)
    turnAt = turnAt % #mine + 1
    local key, way = mine[turnAt][1], mine[turnAt][2]
    local parts = {}
    for i = 2, #way - 1, 2 do parts[#parts + 1] = way[i] .. "," .. way[i + 1] end
    local text = ("Z;%d;%s;%s"):format(way[1], key, table.concat(parts, " "))
    if #text > 255 then return nil end
    return text
end

local heardAt = {}
function Towers.Heard(text, sender)
    if #tostring(text) > 255 then return false end
    local continent, key, body = tostring(text):match("^Z;(%d+);([^;]+);([%d%-, ]+)$")
    continent = tonumber(continent)
    if (continent ~= 0 and continent ~= 1) or not DOCKS[key] then return false end
    local now = GetTime()
    if heardAt[sender or "?"] and now - heardAt[sender or "?"] < 10 then return false end
    heardAt[sender or "?"] = now
    if own(key) then return false end -- never over a way you learned yourself
    local d = Towers.Dock(key)
    if not d or d.continent ~= continent then return false end
    local way = { continent }
    for n, w in body:gmatch("(%-?%d+),(%-?%d+)") do
        n, w = tonumber(n), tonumber(w)
        if apart(d.north, d.west, n, w) > HEARD_RANGE then return false end
        way[#way + 1], way[#way + 2] = n, w
    end
    local points = (#way - 1) / 2
    if points < LEAST or points > MOST then return false end
    ns.db.heardTowers = type(ns.db.heardTowers) == "table" and ns.db.heardTowers or {}
    ns.db.heardTowers[key] = way
    return true
end

function Towers.Forget()
    if ns.db then ns.db.towers, ns.db.heardTowers = {}, {} end
    walked, ride, landed, progress = {}, nil, nil, {}
end
