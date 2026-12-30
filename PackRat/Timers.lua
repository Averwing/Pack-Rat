-- When the next zeppelin, boat or tram leaves, under the minimap while you're near a dock.
-- The game doesn't say, so departures are noted with the server's clock (your own rides,
-- your click, and what nearby players share) and the beat between them is worked out.
-- Long Overdue has the same timer: with it installed, Pack Rat keeps learning but leaves
-- showing and sending to it. Same dock keys and messages: "D;<dock>;<server time>" on LOTRAIL.
local _, ns = ...
local Timers = {}
ns.Timers = Timers
ns.defaults.dockTimer = true

local SHORTEST, LONGEST = 150, 660 -- seconds between departures from one dock
local SLACK, KEEP = 8, 20          -- seconds off the beat that still fit; departures kept
local NEAR, BOARD = 250, 40        -- yards: the timer shows, and a departure counts
local TRAM_MAP = 369               -- the Deeprun Tram, where the game hides where you are
local CITY = { [1453] = "tram_sw", [1455] = "tram_if" }
local PREFIX = "LOTRAIL"

local function theirs()
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
    if loaded and loaded("LongOverdue") then return true end
    return rawget(_G, "LongOverdueDB") ~= nil
end
local function learning() return ns.db and ns.Get("trailLearn") end
local function showing() return ns.db and ns.Get("dockTimer") and not theirs() end

local function known(key)
    return key == "tram_sw" or key == "tram_if" or ns.MapPath.Docks[key] ~= nil
end

---------------------------------------------------------------- the beat
-- The longest time between departures that puts every one of them on it, or nil.
local function beat(times)
    local last, gap = times[#times], nil
    for i = 2, #times do
        local one = times[i] - times[i - 1]
        if one >= SHORTEST - SLACK and (not gap or one < gap) then gap = one end
    end
    if not gap then return nil end
    for rounds = 1, math.floor((gap + SLACK) / SHORTEST) do
        local try = gap / rounds
        if try <= LONGEST + SLACK then
            local fits, top, bottom = true, 0, 0
            for i = 1, #times - 1 do
                local since = last - times[i]
                local n = math.floor(since / try + 0.5)
                if n < 1 or math.abs(since - n * try) > SLACK then fits = false break end
                top, bottom = top + since * n, bottom + n * n
            end
            if fits and bottom > 0 then return top / bottom end
        end
    end
end

-- Seconds until the next one leaves, and whether three sightings or more agree.
function Timers.Next(key)
    local times = ns.db and ns.db.departs and ns.db.departs[key]
    local last = times and times[#times]
    local now = GetServerTime()
    if not last or now - last > 6 * 3600 then return nil end
    ns.db.beats = ns.db.beats or {}
    local round, sure = beat(times), nil
    if round and #times >= 3 then ns.db.beats[key], sure = round, true
    elseif ns.db.beats[key] then round, sure = ns.db.beats[key], true
    elseif round and last - times[1] > 900 then round = nil end -- two far apart could mean anything
    if not round then return nil end
    return round - (now - last) % round, sure or false
end

function Timers.Note(key, at)
    if not (ns.db and known(key)) then return false end
    ns.db.departs = ns.db.departs or {}
    local times = ns.db.departs[key] or {}
    for _, t in ipairs(times) do
        if math.abs(t - at) < 60 then return false end -- already noted
    end
    ns.db.departs[key] = times
    times[#times + 1] = at
    table.sort(times)
    while #times > KEEP or times[#times] - times[1] > 86400 do table.remove(times, 1) end
    return true
end

---------------------------------------------------------------- sharing
local function send(text, channel)
    if theirs() or not ns.Get("trailShare") or InCombatLockdown() then return end -- Long Overdue sends its own
    if C_ChatInfo and C_ChatInfo.SendAddonMessage then pcall(C_ChatInfo.SendAddonMessage, PREFIX, text, channel) end
end

-- To those close by at once, and to the guild two minutes later so nobody can follow you by it.
function Timers.Saw(key)
    local now = GetServerTime()
    if not Timers.Note(key, now) then return end
    local text = "D;" .. key .. ";" .. now
    send(text, "YELL")
    if IsInGuild and IsInGuild() then C_Timer.After(120, function() send(text, "GUILD") end) end
end

local heardAt = {}
function Timers.Heard(text, sender)
    local key, at = tostring(text):match("^D;([%a_]+);(%d+)$")
    at = tonumber(at)
    if not key or not known(key) or at > GetServerTime() + 10 or GetServerTime() - at > 600 then return false end
    sender = sender or "?"
    if heardAt[sender] and GetTime() - heardAt[sender] < 10 then return false end
    heardAt[sender] = GetTime()
    return Timers.Note(key, at)
end

ns.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
    if ns.Hidden(prefix) or ns.Hidden(text) or prefix ~= PREFIX then return end
    if (channel ~= "YELL" and channel ~= "GUILD") or not (learning() and ns.Get("trailShare")) then return end
    sender = not ns.Hidden(sender) and sender or nil
    if sender and sender:match("^[^%-]+") == (UnitName and UnitName("player")) then return end
    Timers.Heard(text, sender)
end)
ns.On("PLAYER_LOGIN", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
end)

---------------------------------------------------------------- the docks near you
local city
local function near(reach)
    local instance = GetInstanceInfo and select(8, GetInstanceInfo())
    if instance == TRAM_MAP then return { { key = city or "tram_sw", kind = "tram" } } end
    local map = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    city = CITY[map] or city
    local land, north, west = ns.MapPath.Standing()
    local found, seen = {}, {}
    if not land then return found end
    local side = UnitFactionGroup("player")
    for _, line in ipairs(ns.MapPath.Lines) do
        local a, b, kind, who, oneWay = line[1], line[2], line[3], line[4], line[5]
        if not who or who == side then
            for _, pair in ipairs(oneWay and { { a, b } } or { { a, b }, { b, a } }) do
                local key, to = pair[1], ns.MapPath.Docks[pair[2]]
                local d = ns.MapPath.Docks[key]
                local there, n, w = ns.MapPath.World(d.map, d.x / 100, d.y / 100)
                local far = there == land and math.sqrt((n - north) ^ 2 + (w - west) ^ 2)
                if far and far <= reach and not seen[key] then
                    seen[key] = true
                    found[#found + 1] = { key = key, kind = kind, far = far, to = to.name }
                end
            end
        end
    end
    table.sort(found, function(x, y) return x.far < y.far end)
    found[3], found[4], found[5] = nil, nil, nil -- a tower has two zeppelins
    return found
end

-- Aboard: you move while the game says your own speed is nought. A departure is standing at
-- rest by a dock and then being carried off; arriving on board is never counted as one.
local was, rest, aboard
function Timers.Watch()
    if not learning() or not UnitPosition then return end
    local north, west, _, land = UnitPosition("player")
    local speed = GetUnitSpeed and GetUnitSpeed("player")
    if ns.Hidden(north) or ns.Hidden(west) or ns.Hidden(speed) or not north then was, rest = nil, nil return end
    local now = GetTime()
    local still = (speed or 0) <= 0
    local moved = was and was.land == land and math.sqrt((north - was.north) ^ 2 + (west - was.west) ^ 2)
    local carried = still and moved and moved > 2 and now - was.at < 2.5 and not (UnitOnTaxi and UnitOnTaxi("player"))
    was = { land = land, north = north, west = west, at = now }
    if not still then rest, aboard = nil, nil
    elseif carried then
        aboard = true
        if rest then Timers.Saw(rest) end
        rest = nil
    elseif moved and moved <= 0.5 then
        local dock = near(BOARD)[1]
        rest, aboard = dock and dock.key, nil
    end
end

---------------------------------------------------------------- on screen
function Timers.Lines()
    if not showing() or aboard or (ns.Towers and ns.Towers.Riding())
        or (ns.Flights and ns.Flights.Flying()) then return {}, {} end
    local docks, lines = near(NEAR), {}
    for i, dock in ipairs(docks) do
        local what = dock.to and (dock.kind .. " to " .. dock.to) or dock.kind
        local left, sure = Timers.Next(dock.key)
        if left then
            lines[i] = ("Next %s: %s%d:%02d"):format(what, sure and "" or "about ", math.floor(left / 60), math.floor(left % 60))
        else
            lines[i] = "Next " .. what .. ": still learning"
        end
    end
    return lines, docks
end

-- One button a line, so each dock can be taught on its own.
local box, rows, shown = nil, {}, nil
local function row(i)
    local b = CreateFrame("Button", nil, box)
    b:SetPoint("TOP", box, "TOP", 0, -15 * (i - 1))
    b.text = ns.W.Text(b, "text")
    b.text:SetPoint("CENTER")
    b:RegisterForClicks("LeftButtonUp")
    -- For what can't be seen (the tram, or a ship you aren't on): click as it leaves.
    b:SetScript("OnClick", function()
        if shown and shown[i] then ns.Safe(Timers.Saw, shown[i].key) Timers.Update() end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Pack Rat")
        GameTooltip:AddLine("Click a line as that one leaves, to teach its timer.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

-- Stand still on a platform and a sign says where this one goes. The closest platform wins,
-- so the two of a tower don't get mixed up. The game doesn't say how high up you are, so it
-- waits until you've stopped: climbing a tower doesn't bring it up.
-- A zeppelin dock is up a tower, so it has to be closer: from 45 yards the hills and the
-- foot of the tower would bring it up.
local ON, ZEPPELIN, STILL, LASTS = 45, 22, 1.5, 10 -- yards, yards, seconds, seconds
local sign
local stood, at, here, up -- since when you've stood, where, which dock, since when the sign's up
local function moving()
    if not UnitPosition then return true end
    local north, west = UnitPosition("player")
    local speed = GetUnitSpeed and GetUnitSpeed("player")
    if ns.Hidden(north) or ns.Hidden(west) or ns.Hidden(speed) or not north then at = nil return true end
    -- The position too: a ship carries you while your own speed is nought.
    local moved = (speed or 0) > 0 or not at or math.abs(north - at[1]) > 0.5 or math.abs(west - at[2]) > 0.5
    at = { north, west }
    return moved
end

function Timers.Sign()
    if moving() then stood, here, up = nil, nil, nil end
    stood = stood or GetTime()
    local dock
    if showing() and not aboard and not (ns.Towers and ns.Towers.Riding())
        and not (ns.Flights and ns.Flights.Flying()) and GetTime() - stood >= STILL then
        if here == nil then -- you haven't moved since, so once is enough
            here = false
            for _, found in ipairs(near(ON)) do
                if found.far <= (found.kind == "zeppelin" and ZEPPELIN or ON) then
                    here = found.to and found or false
                    break
                end
            end
        end
        dock = here
    end
    if dock then up = up or GetTime() end
    if not dock or GetTime() - up >= LASTS then
        if sign then sign:Hide() end
        return
    end
    if not sign then
        sign = CreateFrame("Frame", "PackRatPlatform", UIParent)
        sign:SetFrameStrata("HIGH")
        sign:SetPoint("TOP", UIParent, "TOP", 0, -150)
        ns.W.Sheet(sign)
        ns.W.Movable(sign, sign, "platform", { "TOP", UIParent, "TOP", 0, -150 }, { label = "Platform sign" })
        sign:Place() -- where you last left it
        sign:SetScript("OnHide", sign.StopMovingOrSizing) -- it may go while you're dragging
        sign.name = ns.W.Text(sign, "big")
        sign.name:SetPoint("TOP", 0, -14)
        sign.when = ns.W.Text(sign, "text")
        sign.when:SetPoint("TOP", sign.name, "BOTTOM", 0, -8)
    end
    local left, sure = Timers.Next(dock.key)
    sign.name:SetText(dock.kind:gsub("^%l", string.upper) .. " to " .. dock.to)
    sign.when:SetText(left and ("Leaves in %s%d:%02d"):format(sure and "" or "about ", math.floor(left / 60), math.floor(left % 60))
        or "Departure time: still learning")
    sign:SetSize(math.ceil(math.max(sign.name:GetStringWidth() or 0, sign.when:GetStringWidth() or 0, 180)) + 48, 72)
    sign:Show()
end

function Timers.Update()
    local lines, docks = Timers.Lines()
    shown = docks
    if #lines == 0 then
        if box then box:Hide() end
        return
    end
    if not box then
        if not Minimap then return end
        box = CreateFrame("Frame", "PackRatTimer", UIParent)
        box:SetPoint("TOP", Minimap, "BOTTOM", 0, -26) -- under where coordinates usually sit
        box:SetClampedToScreen(true) -- a minimap in the corner would push the words off
    end
    local widest = 0
    for i = 1, math.max(#lines, #rows) do
        rows[i] = rows[i] or row(i)
        if lines[i] then
            rows[i].text:SetText(lines[i])
            local width = math.ceil(rows[i].text:GetStringWidth() or 0) + 8
            rows[i]:SetSize(width, 15)
            widest = math.max(widest, width)
            rows[i]:Show()
        else
            rows[i]:Hide()
        end
    end
    box:SetSize(math.max(widest, 1), 15 * #lines)
    box:Show()
end

local ticker, since, updated, looked = CreateFrame("Frame"), 0, 0, 0
ticker:SetScript("OnUpdate", function(_, elapsed)
    since = since + (elapsed or 0)
    updated = updated + (elapsed or 0)
    looked = looked + (elapsed or 0)
    -- Often, so the sign goes as soon as you move.
    if looked >= 0.2 and ns.db then looked = 0 ns.Safe(Timers.Sign) end
    if since < 0.5 then return end
    since = 0
    if not ns.db then return end
    ns.Safe(Timers.Watch)
    if updated >= 1 then updated = 0 ns.Safe(Timers.Update) end
end)
