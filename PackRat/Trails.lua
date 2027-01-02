-- Routes learned by travelling. Every step your characters take is remembered as a
-- small square and the squares next to it, saved between games, and passed on to other
-- Pack Rats: guild, group and close by. Group members' steps and Long Overdue's
-- routes are learned too. No names are kept. Directions follow what has been learned.
local _, ns = ...
local Trails = {}
ns.Trails = Trails

ns.defaults.trailLearn, ns.defaults.trailShare = true, true

local CELL = 40                  -- yards
local MOST = 80000               -- squares kept
local SHARED_MOST = 60000        -- ... of which other players may fill this many, so yours always fit
local DIRS = { { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 1 }, { -1, 0 }, { -1, -1 }, { 0, -1 }, { 1, -1 } }
local PREFIX = "PackRatWay"

local cells                      -- how many squares are saved
local fresh = {}                 -- steps of your own not yet passed on
local theirs = {}                -- the same, for players who only have Long Overdue
local sharing = false            -- true while squares from another player are taken in
local owed = 0                   -- messages of older routes still owed to someone who asked

local function store(continent, make)
    if not ns.db then return nil end
    if type(ns.db.trails) ~= "table" then ns.db.trails = {} end
    if make and type(ns.db.trails[continent]) ~= "table" then ns.db.trails[continent] = {} end
    return ns.db.trails[continent]
end

function Trails.Count()
    if not cells then
        cells = 0
        for _, land in pairs(ns.db and ns.db.trails or {}) do
            for _ in pairs(land) do cells = cells + 1 end
        end
    end
    return cells
end

local function cell(north, west) return math.floor(north / CELL), math.floor(west / CELL) end
local function key(x, y) return (x + 1000) * 2000 + (y + 1000) end
local function unkey(k) return math.floor(k / 2000) - 1000, k % 2000 - 1000 end
local function has(mask, i) return math.floor(mask / 2 ^ (i - 1)) % 2 == 1 end

local function mark(land, k, i)
    local mask = land[k]
    if not mask then
        if Trails.Count() >= (sharing and SHARED_MOST or MOST) then return false end
        cells, mask = cells + 1, 0
    end
    if has(mask, i) then return false end
    land[k] = mask + 2 ^ (i - 1)
    return true
end

-- The step from one square in direction i, and back again. True when it is news.
local function join(continent, k, i)
    local land = store(continent, true)
    if not land then return false end
    local x, y = unkey(k)
    local new = mark(land, k, i)
    local back = mark(land, key(x + DIRS[i][1], y + DIRS[i][2]), (i + 3) % 8 + 1)
    return new or back
end

---------------------------------------------------------------- learning
local walkers = {} -- where you and each group member were a moment ago

-- One look at one walker. Only legs and mounts count: not flights, boats (you stand
-- still on them), ghosts or dungeons. Only your own steps are passed on.
local function walker(unit)
    local was = walkers[unit]
    walkers[unit] = nil
    -- The game can hide these in a fight, and a hidden value can't be tested.
    local function no(value) return ns.Hidden(value) or value end
    if (UnitExists and not UnitExists(unit)) or (UnitOnTaxi and no(UnitOnTaxi(unit)))
        or (UnitIsDeadOrGhost and no(UnitIsDeadOrGhost(unit))) then return end
    local speed = GetUnitSpeed and GetUnitSpeed(unit)
    if ns.Hidden(speed) or (speed and speed <= 0) then return end
    if not UnitPosition then return end
    local north, west, _, continent = UnitPosition(unit)
    if ns.Hidden(north) or ns.Hidden(west) or not north or not west then return end
    local x, y = cell(north, west)
    local now = GetTime()
    if was and was.continent == continent and now - was.at < 5 and (x ~= was.x or y ~= was.y) then
        local dx, dy = x - was.x, y - was.y
        for i, d in ipairs(DIRS) do
            if d[1] == dx and d[2] == dy and join(continent, key(was.x, was.y), i) and unit == "player" then
                fresh[#fresh + 1] = { continent = continent, k = key(was.x, was.y), at = now }
                if #fresh > 2000 then table.remove(fresh, 1) end
                theirs[#theirs + 1] = { continent = continent, x = was.x, y = was.y, tx = x, ty = y, at = now }
                if #theirs > 200 then table.remove(theirs, 1) end
            end
        end
    end
    walkers[unit] = { continent = continent, x = x, y = y, at = now }
end

function Trails.Sample()
    if not ns.Get("trailLearn") or (IsInInstance and IsInInstance()) then walkers = {} return end
    -- Walking about on a boat or zeppelin deck isn't ground.
    if ns.Towers and ns.Towers.Riding() then walkers = {} return end
    walker("player")
    if IsInGroup and IsInGroup() then
        local raid = IsInRaid and IsInRaid()
        for i = 1, raid and 40 or 4 do
            local unit = (raid and "raid" or "party") .. i
            if not (raid and UnitIsUnit and UnitIsUnit(unit, "player")) then walker(unit) end
        end
    end
end

ns.Every(0.5, function() if ns.db then Trails.Sample() end end)

---------------------------------------------------------------- Long Overdue
-- Long Overdue, the sister add-on, learns routes too. Pack Rat reads them (and changes
-- nothing there): its squares are the same size, filed as square -> the squares next to it.
local function lower(v) return v > 0 and 1 or v < 0 and -1 or 0 end
-- A link may skip a square: walk it one square at a time.
local function link(continent, x, y, tx, ty)
    local learned = 0
    if math.abs(tx - x) > 3 or math.abs(ty - y) > 3 or math.abs(x) >= 990 or math.abs(y) >= 990 then return 0 end
    while x ~= tx or y ~= ty do
        local dx, dy = lower(tx - x), lower(ty - y)
        for i, d in ipairs(DIRS) do
            if d[1] == dx and d[2] == dy and join(continent, key(x, y), i) then learned = learned + 1 end
        end
        x, y = x + dx, y + dy
    end
    return learned
end
function Trails.Borrow()
    local theirs = type(LongOverdueDB) == "table" and LongOverdueDB.trails
    if not ns.Get("trailLearn") or type(theirs) ~= "table" then return 0 end
    local learned = 0
    for continent, land in pairs(theirs) do
        if type(continent) == "number" and type(land) == "table" then
            for from, links in pairs(land) do
                local x = math.floor(from / 100000 + 0.5)
                local y = from - x * 100000
                for to in pairs(type(links) == "table" and links or {}) do
                    local tx = math.floor(to / 100000 + 0.5)
                    local ty = to - tx * 100000
                    learned = learned + link(continent, x, y, tx, ty)
                end
            end
        end
    end
    return learned
end

---------------------------------------------------------------- Pay Dirt
-- Pay Dirt (1.0.5 and later) hands over the trails players really walked:
-- { continent = 1, { north, west }, { north, west }, ... } in yards. They are only read,
-- and count as other players' ground. Without Pay Dirt, or with an older one, nothing happens.
-- Pay Dirt leaves out points on straight stretches, so the line between two points was
-- walked too. Not over a longer gap: that can be a flight or a hearthstone.
local MOST_POINTS = 50000 -- looked at in one go, so a huge list can't hold up the game
local STRAIGHT = 400      -- yards
local function yards(v) return type(v) == "number" and not ns.Hidden(v) and v == v and v end
function Trails.BorrowPayDirt()
    local api = rawget(_G, "PayDirtAPI")
    if not ns.db or not ns.Get("trailLearn") or type(api) ~= "table" or type(api.WalkedTrails) ~= "function" then return 0 end
    -- A mistake over there must not stop anything here.
    local fine, list = pcall(api.WalkedTrails)
    if not fine or type(list) ~= "table" then return 0 end
    local learned, looked = 0, 0
    sharing = true
    for _, trail in ipairs(list) do
        local continent = type(trail) == "table" and trail.continent
        if (continent == 0 or continent == 1) and looked < MOST_POINTS then
            local pn, pw
            for _, point in ipairs(trail) do
                local north = type(point) == "table" and yards(point[1])
                local west = type(point) == "table" and yards(point[2])
                looked = looked + 1
                if looked > MOST_POINTS then break end
                if north and west then
                    local far = pn and math.sqrt((north - pn) ^ 2 + (west - pw) ^ 2)
                    if far and far <= STRAIGHT then
                        local steps = math.max(1, math.ceil(far / (CELL / 2)))
                        local x, y = cell(pn, pw)
                        for i = 1, steps do
                            local nx, ny = cell(pn + (north - pn) * i / steps, pw + (west - pw) * i / steps)
                            learned = learned + link(continent, x, y, nx, ny)
                            x, y = nx, ny
                        end
                        looked = looked + steps - 1
                    end
                    pn, pw = north, west
                else
                    pn, pw = nil, nil
                end
            end
        end
    end
    sharing = false
    return learned
end

---------------------------------------------------------------- finding the way
local function push(heap, item)
    heap[#heap + 1] = item
    local i = #heap
    while i > 1 do
        local up = math.floor(i / 2)
        if heap[up].f <= heap[i].f then break end
        heap[up], heap[i], i = heap[i], heap[up], up
    end
end
local function pop(heap)
    local top, tail = heap[1], table.remove(heap)
    if #heap > 0 then
        heap[1] = tail
        local i = 1
        while true do
            local a, b, best = i * 2, i * 2 + 1, i
            if heap[a] and heap[a].f < heap[best].f then best = a end
            if heap[b] and heap[b].f < heap[best].f then best = b end
            if best == i then break end
            heap[i], heap[best], i = heap[best], heap[i], best
        end
    end
    return top
end

-- The learned square nearest to a spot, at most `reach` squares away.
local function nearest(land, x, y, reach)
    local best, near
    for dx = -reach, reach do
        for dy = -reach, reach do
            local k, far = key(x + dx, y + dy), dx * dx + dy * dy
            if land[k] and (not near or far < near) then best, near = k, far end
        end
    end
    return best
end

local function search(land, start, gx, gy)
    local function left(k) local x, y = unkey(k) return math.sqrt((x - gx) ^ 2 + (y - gy) ^ 2) end
    local heap, cost, from, done = {}, { [start] = 0 }, {}, {}
    local best, short, looked = start, left(start), 0
    push(heap, { k = start, f = short })
    while heap[1] and looked < 30000 do -- room for a long way round
        local k = pop(heap).k
        if not done[k] then
            done[k], looked = true, looked + 1
            local h = left(k)
            if h < short then best, short = k, h end
            if h < 0.5 then break end
            local x, y = unkey(k)
            local mask = land[k] or 0
            for i, d in ipairs(DIRS) do
                if has(mask, i) then
                    local to = key(x + d[1], y + d[2])
                    local total = cost[k] + (i % 2 == 0 and 1.414 or 1)
                    if not cost[to] or total < cost[to] then
                        cost[to], from[to] = total, k
                        push(heap, { k = to, f = total + left(to) })
                    end
                end
            end
        end
    end
    local path = { best }
    while from[path[1]] do table.insert(path, 1, from[path[1]]) end
    return path, cost[best], short, left(start)
end

local kept = {}
local round, turnAt = {}, 0
-- The turns of the learned way from one spot to another: { { north, west }, ... },
-- or nil when nothing learned helps.
function Trails.Route(continent, north, west, toNorth, toWest)
    local land = store(continent)
    if not land then return nil end
    local x, y = cell(north, west)
    local gx, gy = cell(toNorth, toWest)
    local name = table.concat({ continent, x, y, gx, gy }, ":")
    local now = GetTime()
    local had = kept[name]
    if had and now - had.at < 10 then return had.route end
    local route
    local start = nearest(land, x, y, 4)
    if start then
        local path, length, short, was = search(land, start, gx, gy)
        local straight = math.sqrt((x - gx) ^ 2 + (y - gy) ^ 2)
        -- Worth it when it gets there, or clearly closer. The way round a mountain is long.
        if #path > 2 and (short <= 3 or was - short >= 5) and length + short <= straight * 6 + 15 then
            route = { arrives = short <= 3 }
            for i, k in ipairs(path) do
                local px, py = unkey(k)
                local turn = i == 1 or i == #path
                if not turn then
                    local ax, ay = unkey(path[i - 1])
                    local bx, by = unkey(path[i + 1])
                    turn = px - ax ~= bx - px or py - ay ~= by - py
                end
                if turn then route[#route + 1] = { (px + 0.5) * CELL, (py + 0.5) * CELL } end
            end
        end
    end
    local many = 0
    for _ in pairs(kept) do many = many + 1 end
    if many >= 12 then kept = {} end
    kept[name] = { at = now, route = route }
    return route
end

-- For Ear Licker, to lead you to a customer or helper: the learned way, as { { north, west }, ... }
-- in yards, or nil. A fresh list each time, so nothing of ours can be changed by accident.
PackRatAPI = PackRatAPI or {}
function PackRatAPI.WalkPath(continent, north, west, toNorth, toWest)
    if not ns.db then return nil end
    local list = {}
    for i, turn in ipairs(Trails.Route(continent, north, west, toNorth, toWest) or {}) do list[i] = { turn[1], turn[2] } end
    return #list > 1 and list or nil
end

-- Someone asked what Pack Rats know (see Learned): a few messages of older routes.
function Trails.Asked() owed = 6 end

function Trails.Forget()
    if ns.db then ns.db.trails = {} end
    cells, fresh, theirs, kept, round, turnAt = 0, {}, {}, {}, {}, 0
end

---------------------------------------------------------------- passing it on
-- Everything known is passed round a bit at a time. The list is made afresh when used up.
local function old()
    if turnAt >= #round then
        round, turnAt = {}, 0
        for continent, land in pairs(ns.db and ns.db.trails or {}) do
            for k in pairs(land) do round[#round + 1] = { continent, k } end
        end
    end
    turnAt = turnAt + 1
    local item = round[turnAt]
    if not item then return nil end
    return item[1], item[2], (store(item[1]) or {})[item[2]]
end

-- One message: "1;continent;square.steps,square.steps,..."
function Trails.Message()
    local continent, parts, size = nil, {}, 0
    local now = GetTime()
    -- Your own new steps wait two minutes, so nobody can follow you with them.
    while fresh[1] and now - fresh[1].at > 120 and size < 220 do
        local step = fresh[1]
        if continent and step.continent ~= continent then break end
        continent = step.continent
        local land = store(continent)
        if land and land[step.k] then
            parts[#parts + 1] = step.k .. "." .. land[step.k]
            size = size + #parts[#parts] + 1
        end
        table.remove(fresh, 1)
    end
    -- Older routes only for a Pack Rat that asked.
    if #parts == 0 and owed > 0 then
        owed = owed - 1
        for _ = 1, 18 do
            local land, k, mask = old()
            if not land then break end
            if continent and land ~= continent then turnAt = turnAt - 1 break end
            if mask then
                continent = land
                parts[#parts + 1] = k .. "." .. mask
            end
        end
    end
    if #parts == 0 then return nil end
    return ("1;%d;%s"):format(continent, table.concat(parts, ","))
end

-- What someone else sent. Everything is checked before it is believed.
-- Only from a player who hasn't just sent some, and only for the two continents or
-- ground you have walked yourself.
local heardFrom = {}
local function welcome(continent, sender)
    if continent ~= 0 and continent ~= 1 and not store(continent) then return false end
    local now = GetTime()
    if heardFrom[sender or "?"] and now - heardFrom[sender or "?"] < 10 then return false end
    heardFrom[sender or "?"] = now
    return true
end
function Trails.Heard(text, sender)
    local continent, list = tostring(text):match("^1;(%d+);([%d%.,]+)$")
    continent = tonumber(continent)
    if not continent or #text > 255 or not welcome(continent, sender) then return 0 end
    sharing = true
    local learned = 0
    for k, mask in list:gmatch("(%d+)%.(%d+)") do
        k, mask = tonumber(k), tonumber(mask)
        if k >= 2000 and k < 3998000 and mask >= 1 and mask <= 255 then
            for i = 1, 8 do
                if has(mask, i) and join(continent, k, i) then learned = learned + 1 end
            end
        end
    end
    sharing = false
    return learned
end

---------------------------------------------------------------- with Long Overdue players
-- Long Overdue's own message, heard and spoken (by yell, to those close by), so routes
-- travel between the two add-ons even when a player has only one of them.
-- "T;continent;x,y x,y x,y|x,y x,y": squares in the order walked, "|" is a break.
local THEIRS, MOST_SQUARES = "LOTRAIL", 24
local heardAt = {}

function Trails.HearLongOverdue(text, sender)
    local continent, body = tostring(text):match("^T;(%d+);([%d%-, |]+)$")
    continent = tonumber(continent)
    if (continent ~= 0 and continent ~= 1) or #text > 255 then return 0 end
    local now = GetTime()
    if heardAt[sender or "?"] and now - heardAt[sender or "?"] < 10 then return 0 end
    heardAt[sender or "?"] = now
    local learned, taken = 0, 0
    sharing = true
    for run in body:gmatch("[^|]+") do
        local px, py
        for x, y in run:gmatch("(%-?%d+),(%-?%d+)") do
            x, y, taken = tonumber(x), tonumber(y), taken + 1
            if taken > MOST_SQUARES then sharing = false return learned end
            if px then learned = learned + link(continent, px, py, x, y) end
            px, py = x, y
        end
    end
    sharing = false
    return learned
end

-- Your own steps in their words; nil when there are none that have waited two minutes.
function Trails.LongOverdueMessage()
    local runs, run, continent, count = {}, nil, nil, 0
    local now = GetTime()
    while theirs[1] and now - theirs[1].at > 120 and count < MOST_SQUARES - 1 do
        local step = theirs[1]
        if step.continent ~= 0 and step.continent ~= 1 then
            table.remove(theirs, 1)
        elseif continent and step.continent ~= continent then
            break
        else
            continent = step.continent
            if not run or run.x ~= step.x or run.y ~= step.y then
                run = { step.x .. "," .. step.y }
                runs[#runs + 1], count = run, count + 1
            end
            run[#run + 1] = step.tx .. "," .. step.ty
            run.x, run.y, count = step.tx, step.ty, count + 1
            table.remove(theirs, 1)
        end
    end
    if #runs == 0 then return nil end
    for i, one in ipairs(runs) do runs[i] = table.concat(one, " ") end
    return ("T;%d;%s"):format(continent, table.concat(runs, "|"))
end

local turn = 0
function Trails.Send()
    if not ns.Get("trailShare") or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    if (IsInInstance and IsInInstance()) or (InCombatLockdown and InCombatLockdown())
        or (C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown()) then return end
    -- With Long Overdue installed it does its own telling.
    if type(LongOverdueDB) ~= "table" then
        local words = Trails.LongOverdueMessage()
        if words then
            pcall(C_ChatInfo.SendAddonMessage, THEIRS, words, "YELL")
            -- Steps are already two minutes old, so the guild can have them too.
            if IsInGuild and IsInGuild() then pcall(C_ChatInfo.SendAddonMessage, THEIRS, words, "GUILD") end
        end
    end
    local channels = {}
    if IsInGuild and IsInGuild() then channels[#channels + 1] = "GUILD" end
    if IsInGroup and IsInGroup() then channels[#channels + 1] = (IsInRaid and IsInRaid()) and "RAID" or "PARTY" end
    channels[#channels + 1] = "YELL" -- other Pack Rats close by, no group needed
    -- Now and then a zeppelin tower's way up instead, as Long Overdue does.
    local message = owed > 0 and ns.Get("trailLearn") and math.random(15) == 1 and ns.Towers and ns.Towers.Message() or nil
    message = message or Trails.Message()
    if not message then return end
    turn = turn % #channels + 1
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, message, channels[turn])
end

local function again()
    C_Timer.After(15 + math.random() * 5, function()
        ns.Safe(Trails.Send)
        again()
    end)
end

ns.On("PLAYER_LOGIN", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
        C_ChatInfo.RegisterAddonMessagePrefix("LOTRAIL")
    end
    again()
    -- What Long Overdue and Pay Dirt have learned, now and every few minutes.
    local function borrow()
        ns.Safe(Trails.Borrow)
        ns.Safe(Trails.BorrowPayDirt)
        C_Timer.After(300, borrow)
    end
    C_Timer.After(10, borrow)
end)

ns.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
    if ns.Hidden(prefix) or ns.Hidden(text) then return end
    if prefix == "LOTRAIL" and (channel == "YELL" or channel == "GUILD") and ns.Get("trailShare") and ns.Get("trailLearn") then
        sender = not ns.Hidden(sender) and sender or nil
        if sender and sender:match("^[^%-]+") == (UnitName and UnitName("player")) then return end
        Trails.HearLongOverdue(text, sender)
        return
    end
    if prefix ~= PREFIX or not ns.Get("trailShare") then return end
    if channel ~= "GUILD" and channel ~= "PARTY" and channel ~= "RAID" and channel ~= "YELL" then return end
    if tostring(text):sub(1, 2) == "Z;" then
        if not ns.Get("trailLearn") or not ns.Towers then return end
        sender = not ns.Hidden(sender) and sender or nil
        if sender and sender:match("^[^%-]+") == (UnitName and UnitName("player")) then return end
        ns.Towers.Heard(text, sender)
        return
    end
    sender = not ns.Hidden(sender) and sender or nil
    if sender and sender:match("^[^%-]+") == (UnitName and UnitName("player")) then return end
    Trails.Heard(text, sender)
end)
