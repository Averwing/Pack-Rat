-- The guild bank: remembered when anyone in the guild with Pack Rat opens it,
-- and passed on to the others through hidden guild messages.
local _, ns = ...
local Items, Storage = ns.Items, ns.Storage
local Guild = {}
ns.Guild = Guild

local PREFIX, SLOTS, MAX_TABS = "PackRat", 98, 8
local CHUNK = 200            -- bytes of content per message; the game allows 255 in all
local PACE, RETRY = 1.2, 6   -- seconds between messages, and after the game says "too fast"
local AGAIN = 300            -- the same content is not sent again within this time

---------------------------------------------------------------- the record
local function now() return GetServerTime and GetServerTime() or time() end

Guild.Now = now

-- The guild of the character you play: { name, money, tabs = { [n] = { name,
-- icon, time, by, used, data, items = { [slot] = { id, count, link } } } } }
function Guild.Record(make)
    if not IsInGuild() then return nil end
    local name, _, _, realm = GetGuildInfo("player")
    if not name or ns.Hidden(name) then return nil end
    local key = ("%s-%s-%s"):format(name, realm or GetRealmName() or "", UnitFactionGroup("player") or "")
    ns.db.guilds = ns.db.guilds or {}
    if not ns.db.guilds[key] and make then ns.db.guilds[key] = { tabs = {} } end
    local record = ns.db.guilds[key]
    if record then record.name = name end
    return record, name
end

-- False only when the game says that your rank may not look into the tab.
local function mayView(tab)
    local name, _, viewable = GetGuildBankTabInfo(tab)
    return not (name and name ~= "" and viewable == false)
end
Guild.MayView = mayView

-- How many of an item the guild bank holds, as far as you may see.
function Guild.Count(itemID)
    local record, n = Guild.Record(), 0
    for tab, saved in pairs(record and record.tabs or {}) do
        if mayView(tab) then
            for _, item in pairs(saved.items) do if item.id == itemID then n = n + item.count end end
        end
    end
    return n
end

---------------------------------------------------------------- how long things have been there
-- record.ages[itemID] = lots, oldest first: { t = when, n = how many, by = who,
-- unsure = true when it was there before anyone counted }. Two sources: what
-- changes between two looks into the bank, and the bank's own log, which only
-- goes back 25 entries for each tab.
local JUST = 1800 -- what was not there half an hour ago has just been put in
local AWAY = 900 -- an item that is back within 15 minutes was only moved
local function sum(lots) local n = 0 for _, lot in ipairs(lots or {}) do n = n + lot.n end return n end
local function add(lots, lot)
    local last = lots[#lots]
    if last and last.t == lot.t and last.by == lot.by and (last.unsure or false) == (lot.unsure or false) then last.n = last.n + lot.n
    else lots[#lots + 1] = lot end
end
-- Takes n from the oldest lots and returns them.
local function take(lots, n)
    local out = {}
    while n > 0 and lots[1] do
        local lot = lots[1]
        local part = math.min(n, lot.n)
        out[#out + 1] = { t = lot.t, n = part, by = lot.by, unsure = lot.unsure }
        lot.n, n = lot.n - part, n - part
        if lot.n < 1 then table.remove(lots, 1) end
    end
    return out
end
local function byTime(a, b) return a.t < b.t end

local function totals(record)
    local out = {}
    for _, tab in pairs(record.tabs) do
        for _, item in pairs(tab.items) do out[item.id] = (out[item.id] or 0) + item.count end
    end
    return out
end

-- How many of each item there were at the end of each day, noted only when it
-- changed: record.hist[itemID] = { [day] = count }. record.since: the first day.
local DAY, KEEP = 86400, 60
local function dayOf(t) return math.floor(t / DAY) end
local function noteDay(record, when, fresh)
    local today, there = dayOf(when), totals(record)
    -- A tab nobody could see before would look like a flood of new things.
    if fresh and record.since and record.since < today then record.hist, record.since = nil, nil end
    record.hist, record.since = record.hist or {}, record.since or today
    for id in pairs(record.hist) do there[id] = there[id] or 0 end
    for id, count in pairs(there) do
        local days = record.hist[id] or {}
        local last, at
        for day, n in pairs(days) do if day <= today and (not at or day > at) then last, at = n, day end end
        if last ~= count then days[today] = count end
        -- Forget what is long past, but not where it left off.
        local old
        for day in pairs(days) do if day < today - KEEP and (not old or day > old) then old = day end end
        if old then
            days[today - KEEP] = days[today - KEEP] or days[old]
            for day in pairs(days) do if day < today - KEEP then days[day] = nil end end
        end
        local only = next(days)
        record.hist[id] = not (only and next(days, only) == nil and days[only] == 0) and next(days) and days or nil
    end
    record.since = math.max(record.since, today - KEEP)
end

-- The log also tells how many there were before Pack Rat started counting, as
-- far back as it reaches in every tab.
local function backfill(record, log, oldest)
    if not record.hist then return end
    local from = 0
    for n, tab in pairs(record.tabs) do
        if oldest[n] then from = math.max(from, oldest[n]) elseif next(tab.items) then return end
    end
    if from == 0 then return end
    from = math.max(dayOf(from) + 1, dayOf(now()) - KEEP)
    if from >= record.since then return end
    local moves, count = {}, totals(record)
    for _, entry in ipairs(log) do
        local sign = entry.kind == "deposit" and 1 or entry.kind == "withdraw" and -1
        if sign then
            local day = dayOf(entry.t)
            moves[entry.id] = moves[entry.id] or {}
            moves[entry.id][day] = (moves[entry.id][day] or 0) + sign * entry.n
            count[entry.id] = count[entry.id] or 0
        end
    end
    for id, n in pairs(count) do
        local days = record.hist[id] or {}
        for day = dayOf(now()), from, -1 do
            local change = moves[id] and moves[id][day]
            if change and day <= record.since then days[day] = n end
            if day == from then days[day] = n end
            n = math.max(0, n - (change or 0))
        end
        record.hist[id] = days
    end
    record.since = from
end

-- How the count of an item went in the last 30 days; nil when nothing is known.
-- state: new (too early to say), steady, grow, shrink, swing.
function Guild.Trend(itemID, count)
    local record = Guild.Record()
    local hist = record and record.hist and record.hist[itemID]
    if not hist then return nil end
    local today = dayOf(now())
    local from = math.max(record.since, today - 30)
    local days, before = {}, nil
    for day in pairs(hist) do
        if day > from then days[#days + 1] = day elseif not before or day > before then before = day end
    end
    table.sort(days)
    local first = before and hist[before] or 0
    local t = { first = first, low = first, high = first, up = 0, down = 0, span = today - from, moved = before or from }
    local last, arrived = first, first > 0 and from or nil
    for _, day in ipairs(days) do
        local n = hist[day]
        if n > last then t.up = t.up + n - last elseif n < last then t.down = t.down + last - n end
        if n ~= last then t.moved = day end
        if n > 0 then arrived = arrived or day end
        t.low, t.high, last = math.min(t.low, n), math.max(t.high, n), n
    end
    t.now, t.still = last, today - math.max(t.moved, from)
    local net, much = last - first, math.max(1, 0.1 * math.max(first, last))
    if today - (arrived or today) < 7 then t.state = "new"
    elseif t.up + t.down == 0 or t.still >= 14 then t.state = "steady"
    elseif net >= much then t.state = "grow"
    elseif -net >= much then t.state = "shrink"
    else t.state = "swing" end
    -- Two weeks of what gets taken out is a good stock.
    if t.down > 0 and t.span >= 7 then
        local n = math.ceil(t.down / t.span * 14)
        t.keep = n > 10 and math.ceil(n / 5) * 5 or n
    end
    return t
end

-- After a look at the bank. fresh: a tab was seen for the first time, so nobody
-- knows how long its things have been there.
-- gap: seconds since the look before this one, when known.
function Guild.Track(record, when, fresh, gap)
    noteDay(record, when, fresh)
    local first = not record.ages
    record.ages, record.away = record.ages or {}, record.away or {}
    local ages, away, there = record.ages, record.away, totals(record)
    for id, lots in pairs(ages) do
        local less = sum(lots) - (there[id] or 0)
        if less > 0 then
            away[id] = away[id] or { lots = {} }
            -- the last thing taken out is the likeliest to come back
            for i, lot in ipairs(take(lots, less)) do table.insert(away[id].lots, i, lot) end
            away[id].at = when
            if #lots == 0 then ages[id] = nil end
        end
    end
    for id, count in pairs(there) do
        local lots = ages[id] or {}
        local more = count - sum(lots)
        if more > 0 then
            local back = away[id]
            if back and when - back.at <= AWAY then
                for _, lot in ipairs(take(back.lots, more)) do more = more - lot.n lots[#lots + 1] = lot end
                if #back.lots == 0 then away[id] = nil end
                table.sort(lots, byTime)
            end
            if more > 0 then add(lots, { t = when, n = more, unsure = (first or fresh) and true or nil,
                just = gap and gap <= JUST or nil }) end
            ages[id] = lots
        end
    end
    for id, back in pairs(away) do if when - back.at > AWAY then away[id] = nil end end
end

-- What the bank's own log knows. log: { { tab, kind, by, id, n, t } }.
function Guild.TrackLog(record, log)
    if not record.ages then return end
    local puts, moved, oldest = {}, {}, {}
    for _, entry in ipairs(log) do
        oldest[entry.tab] = math.min(oldest[entry.tab] or entry.t, entry.t)
        if entry.kind == "move" then moved[entry.id] = true
        elseif entry.kind == "deposit" then
            puts[entry.id] = puts[entry.id] or {}
            table.insert(puts[entry.id], entry)
        end
    end
    backfill(record, log, oldest)
    -- Something the log does not mention is older than the log of its tab.
    local before = {}
    for n, tab in pairs(record.tabs) do
        for _, item in pairs(tab.items) do
            if oldest[n] then before[item.id] = math.max(before[item.id] or 0, oldest[n]) else before[item.id] = math.huge end
        end
    end
    for id, lots in pairs(record.ages) do
        local left, out = sum(lots), {}
        table.sort(puts[id] or {}, function(a, b) return a.t > b.t end)
        for _, entry in ipairs(puts[id] or {}) do
            local n = math.min(left, entry.n)
            if n < 1 then break end
            out[#out + 1] = { t = entry.t, n = n, by = entry.by }
            left = left - n
        end
        for _, lot in ipairs(take(lots, left)) do
            if not moved[id] and before[id] and before[id] < lot.t then lot.t, lot.unsure = before[id], true end
            out[#out + 1] = lot
        end
        table.sort(out, byTime)
        record.ages[id] = out
    end
end

-- The newest lot of an item: when it came, whether it was just put in, or nil when
-- it was there all along.
function Guild.Latest(itemID)
    local record = Guild.Record()
    local lots = record and record.ages and record.ages[itemID]
    local lot = lots and lots[#lots]
    if not lot or lot.unsure then return nil end
    return lot.t, lot.just and now() - lot.t <= JUST or false
end

-- "3 days", who put it in, and whether there are later ones too; nil when unknown.
function Guild.Age(itemID)
    local record = Guild.Record()
    local lots = record and record.ages and record.ages[itemID]
    local lot = lots and lots[1]
    if not lot then return nil end
    local days = math.max(0, math.floor((now() - lot.t) / 86400))
    if lot.unsure and days == 0 then return "not known yet, counting from today" end
    local text = days == 0 and "less than a day" or days == 1 and "1 day" or days < 14 and days .. " days"
        or days < 60 and math.floor(days / 7) .. " weeks" or math.floor(days / 30) .. " months"
    return (lot.unsure and "more than " or #lots > 1 and days > 0 and "up to " or "") .. text, lot.by, days
end

---------------------------------------------------------------- packing
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function pack(n)
    if n < 0 then return "-" .. pack(-n) end
    local out = ""
    repeat
        local d = n % 36
        out = DIGITS:sub(d + 1, d + 1) .. out
        n = (n - d) / 36
    until n == 0
    return out
end
-- The sign is read apart: tonumber() turns negative numbers in base 36 into nonsense.
local function unpack36(s)
    local sign, digits = (s or ""):match("^(%-?)(%w+)$")
    local n = digits and #digits <= 9 and tonumber(digits, 36)
    return n and (sign == "-" and -n or n) or nil
end

Guild.Pack, Guild.Unpack = pack, unpack36

-- Letters outside plain ASCII and our own separators travel as %XX.
local function escape(s) return (s:gsub("[^%w ]", function(c) return ("%%%02x"):format(c:byte()) end)) end
local function unescape(s) return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end

local function encode(tab)
    local out = {}
    for slot = 1, SLOTS do
        local item = tab.items[slot]
        if item then
            -- Random suffixes ("of the Bear") are the seventh number after the id.
            local suffix = item.link and tonumber((item.link:match("item:%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d+)"))) or 0
            out[#out + 1] = pack(slot) .. "." .. pack(item.id) .. "." .. pack(item.count) .. (suffix ~= 0 and "." .. pack(suffix) or "")
        end
    end
    return escape(tab.name or "") .. "/" .. escape(tostring(tab.icon or "")) .. "/" .. table.concat(out, ",")
end

-- Everything that comes from someone else is checked before it is believed.
local function decode(data)
    local name, icon, list = data:match("^([^/]*)/([^/]*)/([^/]*)$")
    if not name then return nil end
    local tab = { name = unescape(name):gsub("|", ""):sub(1, 40), items = {}, used = 0 }
    icon = unescape(icon)
    tab.icon = tonumber(icon) or icon:match("^[%w\\/_%-%. ]+$")
    for entry in list:gmatch("[^,]+") do
        local slot, id, count, suffix = strsplit(".", entry)
        slot, id, count, suffix = unpack36(slot), unpack36(id), unpack36(count), suffix and unpack36(suffix) or 0
        if not (slot and id and count and suffix) or slot < 1 or slot > SLOTS or id < 1 or id > 9999999 or count < 1 or count > 100000 or math.abs(suffix) > 100000
            or tab.items[slot] then return nil end
        tab.items[slot] = { id = id, count = count, link = ("item:%d::::::%s"):format(id, suffix ~= 0 and suffix or "") }
        tab.used = tab.used + 1
    end
    return tab
end
Guild.Encode, Guild.Decode = encode, decode

---------------------------------------------------------------- sending
local queue, sending, sent = {}, false, {}
local heard = {} -- [tab] = the newest time someone sent for it

local function pump()
    local message = queue[1]
    if not message or not IsInGuild() then queue, sending = {}, false return end
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, message.text, message.channel)
    local codes = Enum.SendAddonMessageResult or {}
    local busy = ok and result ~= nil and (result == codes.AddonMessageThrottle or result == codes.ChannelThrottle or result == codes.AddOnMessageLockdown)
    if not busy then table.remove(queue, 1) end
    C_Timer.After(busy and RETRY or PACE, function() ns.Safe(pump) end)
end
local function send(message, channel)
    queue[#queue + 1] = { text = message, channel = channel or "GUILD" }
    if not sending then sending = true C_Timer.After(0, function() ns.Safe(pump) end) end
end

Guild.Send = send

local function sendTab(n, tab)
    if not ns.Get("guildShare") or (ns.db.guildPrivate or {})[n] then return end
    local last = sent[n]
    if last and last.data == tab.data and now() - last.at < AGAIN then return end
    sent[n] = { data = tab.data, at = now() }
    local parts = math.max(1, math.ceil(#tab.data / CHUNK))
    for part = 1, parts do
        send(("T;%d;%s;%d;%d;%s"):format(n, pack(tab.time), part, parts, tab.data:sub((part - 1) * CHUNK + 1, part * CHUNK)))
    end
end

-- The guild's gold and what the next tab costs (0 when all are bought).
local goldSent, goldHeard = {}, 0
local function sendGold(again)
    local record = Guild.Record()
    if not ns.Get("guildShare") or not record or not record.money or not record.goldAt then return end
    local line = pack(record.money) .. ";" .. pack(record.cost or 0)
    if not again and goldSent.line == line and now() - goldSent.at < AGAIN then return end
    goldSent = { line = line, at = now() }
    send("G;" .. pack(record.goldAt) .. ";" .. line)
end
local function onGold(text)
    local at, money, cost = text:match("^G;(%w+);(%w+);(%w+)$")
    at, money, cost = at and unpack36(at), money and unpack36(money), cost and unpack36(cost)
    if not (at and money and cost) or at > now() + 120 or money > 1e13 or cost > 1e13 then return end
    goldHeard = math.max(goldHeard, at)
    local record = Guild.Record(true)
    if not record or (record.goldAt or 0) >= at then return end
    record.goldAt, record.money, record.cost = at, money, cost > 0 and cost or nil
    ns.Fire("PACKRAT_GUILD")
end

-- "Who has something newer than this?"
local asked
function Guild.Ask()
    if not ns.Get("guildShare") or not IsInGuild() or asked and GetTime() - asked < AGAIN then return end
    asked = GetTime()
    local have, record = {}, Guild.Record()
    for n, tab in pairs(record and record.tabs or {}) do have[#have + 1] = n .. "=" .. pack(tab.time) end
    send("Q;" .. table.concat(have, ","))
end

---------------------------------------------------------------- receiving
local incoming = {}

local function store(n, tab, at, by)
    local record = Guild.Record(true)
    if not record then return end
    local old = record.tabs[n]
    if old and old.time >= at then return end
    tab.time, tab.by = at, by
    tab.data = encode(tab)
    record.tabs[n] = tab
    Guild.Track(record, tab.time or now(), not old and tab.used ~= 0 and next(tab.items) ~= nil, old and at - old.time)
    ns.Fire("PACKRAT_GUILD")
end

local function onTab(sender, text)
    local n, at, part, parts, chunk = text:match("^T;(%d+);(%w+);(%d+);(%d+);(.*)$")
    n, at, part, parts = tonumber(n), unpack36(at), tonumber(part), tonumber(parts)
    if not (n and at and part and parts) or n < 1 or n > MAX_TABS or parts > 40 or part < 1 or part > parts then return end
    if at > now() + 120 then return end -- a clock that is wrong would block all later news
    heard[n] = math.max(heard[n] or 0, at)
    local key = sender .. n
    local box = incoming[key]
    if not box or box.at ~= at or box.parts ~= parts then box = { at = at, parts = parts, got = 0 } incoming[key] = box end
    if not box[part] then box[part], box.got = chunk, box.got + 1 end
    if box.got < parts then return end
    incoming[key] = nil
    if not mayView(n) then return end
    local tab = decode(table.concat(box, "", 1, parts))
    if tab then store(n, tab, at, sender) end
end

-- Someone asks. Whoever is quickest answers; the others hear it and keep quiet.
local function onQuestion(text)
    local record = Guild.Record()
    if not record or not ns.Get("guildShare") then return end
    local theirs = {}
    for n, at in text:sub(3):gmatch("(%d+)=(%w+)") do theirs[tonumber(n)] = unpack36(at) end
    if record.goldAt then
        C_Timer.After(2 + math.random() * 8, function() ns.Safe(function() if goldHeard < record.goldAt then sendGold(true) goldHeard = record.goldAt end end) end)
    end
    for n, tab in pairs(record.tabs) do
        if tab.time > (theirs[n] or 0) + 60 then
            C_Timer.After(2 + math.random() * 8, function()
                ns.Safe(function()
                    if (heard[n] or 0) < tab.time and record.tabs[n] == tab then
                        sent[n] = nil
                        sendTab(n, tab)
                        heard[n] = tab.time
                    end
                end)
            end)
        end
    end
end

ns.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
    if ns.Hidden(prefix) or prefix ~= PREFIX or ns.Hidden(text) or ns.Hidden(channel)
        or channel ~= "GUILD" and channel ~= "OFFICER" then return end
    sender = not ns.Hidden(sender) and sender or "?"
    local short = Ambiguate and Ambiguate(sender, "guild") or sender
    if short == UnitName("player") then return end
    if channel == "OFFICER" then ns.GuildTools.OnMessage(short, text)
    elseif text:sub(1, 2) == "G;" then onGold(text)
    elseif text:sub(1, 2) == "T;" then onTab(short, text) elseif text:sub(1, 2) == "Q;" then onQuestion(text) end
end)

---------------------------------------------------------------- what's new since your visit
-- record.mine[tab] = { [itemID] = count } as you last saw it. Kept apart from the tabs,
-- which other members' Pack Rats can bring up to date while you're away.
local function tally(tab)
    local out = {}
    for _, item in pairs(tab.items) do out[item.id] = (out[item.id] or 0) + item.count end
    return out
end

-- What there's more of now, over the tabs read today that you have seen before, so
-- moving something from one tab to another isn't news.
function Guild.News(record, read)
    local had, has = {}, {}
    for n in pairs(read) do
        local before, tab = record.mine and record.mine[n], record.tabs[n]
        if before and tab then
            for id, count in pairs(before) do had[id] = (had[id] or 0) + count end
            for id, count in pairs(tally(tab)) do has[id] = (has[id] or 0) + count end
        end
    end
    local news = {}
    for id, count in pairs(has) do
        if count > (had[id] or 0) then news[#news + 1] = { id = id, n = count - (had[id] or 0) } end
    end
    table.sort(news, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.id < b.id
    end)
    return news
end

local function announce(news)
    if #news == 0 or not ns.Get("guildNews") then return end
    local lines = {}
    for i = 1, math.min(#news, 3) do
        local item = Items.Info(news[i].id)
        lines[i] = ("%s x%d"):format(item and item.name or ("item " .. news[i].id), news[i].n)
    end
    local more = #news - #lines
    ns.Print("new in the guild bank: " .. table.concat(lines, ", ") .. (more > 0 and (", and %d more."):format(more) or "."))
    if more > 0 then lines[3] = ("%s, and %d more"):format(lines[3], more) end
    ns.Low.Card("Stash: new in the guild bank!", lines)
end

local function remember(record, read, unsure)
    record.mine = record.mine or {}
    for n in pairs(read) do
        if record.tabs[n] and not unsure[n] then record.mine[n] = tally(record.tabs[n]) end
    end
end

---------------------------------------------------------------- looking into the bank
local open, loaded, waiting, scan = false, {}, nil, 0
local looked = false -- you've been told what's new, so from here on it counts as seen

function Guild.IsOpen() return open end

local function readTab(n)
    local name, icon = GetGuildBankTabInfo(n)
    local tab = { name = name or "", icon = icon, items = {}, used = 0 }
    for slot = 1, SLOTS do
        local link = GetGuildBankItemLink(n, slot)
        local id = link and Items.IDFromLink(link)
        if id then
            local _, count = GetGuildBankItemInfo(n, slot)
            tab.items[slot] = { id = id, count = count and count > 0 and count or 1, link = link:match("item:[%-%d:]+") }
            tab.used = tab.used + 1
        end
    end
    return tab
end

local suspect = {} -- [tab] = { data, since }: a read that lost many items at once
local SETTLE = 3
local saveSoon, recheck

-- A tab comes in bit by bit, so many items gone at once is most likely one that
-- is only half loaded. It has to stay that way for a while to be believed.
local function believable(n, tab, old)
    if not old or old.used - tab.used <= 3 then suspect[n] = nil return true end
    local seen = suspect[n]
    if not seen or seen.data ~= tab.data then
        suspect[n] = { data = tab.data, since = GetTime() }
        recheck(n)
        C_Timer.After(SETTLE + 0.3, function() if open then saveSoon() end end)
        return false
    end
    if GetTime() - seen.since < SETTLE then return false end
    suspect[n] = nil
    return true
end

local function save()
    local record = open and Guild.Record(true)
    if not record then return end
    record.money = GetGuildBankMoney and GetGuildBankMoney() or record.money
    record.cost = select(2, ns.GuildTools.Goal())
    if record.money then record.goldAt = now() end
    local fresh = false
    local me = UnitName("player")
    for n in pairs(loaded) do
        local tab, old = readTab(n), record.tabs[n]
        tab.data = encode(tab)
        -- An empty tab may only be one whose items are still on the way.
        if (tab.used > 0 or not old or old.used == 0 or GetTime() - loaded[n] > 1.4) and believable(n, tab, old) then
            tab.time, tab.by = now(), me
            fresh = fresh or not old and tab.used > 0
            record.tabs[n] = tab
        end
    end
    -- Tabs that no longer exist.
    local count = GetNumGuildBankTabs()
    if count > 0 then for n in pairs(record.tabs) do if n > count then record.tabs[n] = nil end end end
    Guild.Track(record, now(), fresh, record.savedAt and now() - record.savedAt)
    record.savedAt = now()
    if looked then remember(record, loaded, suspect) end
    ns.Fire("PACKRAT_GUILD")
end
saveSoon = ns.Debounce(0.2, function() ns.Safe(save) end)

local function share()
    local record = Guild.Record()
    for n in pairs(loaded) do if record and record.tabs[n] and not suspect[n] then sendTab(n, record.tabs[n]) end end
    sendGold()
end

-- The game draws its window only when the server answers, so items it still had
-- to look up stay away as empty slots. Asking for the tab once more makes the
-- game draw it again; a few times at most.
local retry = { tab = 0, times = 0 }
local function shownTab()
    local bank = GuildBankFrame
    if not open or not bank or not bank:IsVisible() or bank.mode ~= "bank" then return nil end
    return GetCurrentGuildBankTab and GetCurrentGuildBankTab() or nil, bank
end
function recheck(n)
    local tab = shownTab()
    if not tab or tab ~= n or waiting or ns.GuildTools.Running() then return end
    if retry.tab ~= tab then retry = { tab = tab, times = 0 } end
    if retry.times >= 3 then return end
    retry.times = retry.times + 1
    QueryGuildBankTab(tab)
end
local function lookForHoles()
    local tab, bank = shownTab()
    if not tab or not bank.Columns then return end
    for slot = 1, SLOTS do
        local column = bank.Columns[math.ceil(slot / 14)]
        local button = column and column.Buttons and column.Buttons[(slot - 1) % 14 + 1]
        local icon = button and (button.icon or button.Icon)
        if icon and not icon:IsShown() and GetGuildBankItemLink(tab, slot) then return recheck(tab) end
    end
end
local holesSoon = ns.Debounce(0.6, lookForHoles)
ns.On("PACKRAT_ANY_ITEM", function() if open then holesSoon() end end)

-- The log of every tab, one after the other, once the tabs are read.
local function askLogs(n, this)
    if not open or this ~= scan or n > GetNumGuildBankTabs() or not QueryGuildBankLog then return end
    if mayView(n) then QueryGuildBankLog(n) end
    C_Timer.After(1, function() ns.Safe(askLogs, n + 1, this) end)
end
local function readLogs()
    local record = open and Guild.Record()
    if not record or not GetGuildBankTransaction then return end
    local log = {}
    for n = 1, GetNumGuildBankTabs() do
        for i = 1, mayView(n) and GetNumGuildBankTransactions(n) or 0 do
            local kind, by, link, count, _, _, year, month, day, hour = GetGuildBankTransaction(n, i)
            local id = link and Items.IDFromLink(link)
            if id and not ns.Hidden(by) then
                local hours = (((year or 0) * 365 + (month or 0) * 30 + (day or 0)) * 24) + (hour or 0)
                log[#log + 1] = { tab = n, kind = kind, by = by, id = id, n = count or 1, t = now() - hours * 3600 }
            end
        end
    end
    if #log > 0 then Guild.TrackLog(record, log) ns.Fire("PACKRAT_GUILD") end
end
ns.On("GUILDBANKLOG_UPDATE", ns.Debounce(0.5, readLogs))

-- Asks the server for one tab after the other. A tab counts once its answer came.
local function nextTab(n, this)
    if not open or this ~= scan then return end
    waiting = nil
    if n > GetNumGuildBankTabs() then
        C_Timer.After(1.5, function() ns.Safe(function() if open and this == scan then
            save()
            local record = Guild.Record()
            if record and not looked then
                announce(Guild.News(record, loaded))
                remember(record, loaded, suspect)
                looked = true
            end
            share() askLogs(1, this)
        end end) end)
        return
    end
    if loaded[n] then nextTab(n + 1, this) return end -- the game asked for it itself
    if mayView(n) then
        waiting = n
        QueryGuildBankTab(n)
        C_Timer.After(1.5, function()
            ns.Safe(function()
                if waiting == n and this == scan and open then
                    if readTab(n).used > 0 then loaded[n] = GetTime() end -- it was there already
                    nextTab(n + 1, this)
                end
            end)
        end)
    else
        nextTab(n + 1, this)
    end
end

local function opened()
    if open then return end
    open, loaded, scan = true, {}, scan + 1
    looked = false
    suspect, retry = {}, { tab = 0, times = 0 }
    local this = scan
    -- The game is loading the tab on screen: it goes first.
    C_Timer.After(1.5, function() ns.Safe(nextTab, 1, this) end)
    ns.Fire("PACKRAT_GUILD")
end
local function closed()
    if not open then return end
    share() -- what changed while it was open; it was saved at every change
    open, waiting, suspect = false, nil, {}
    ns.Low.HideCard()
    ns.Fire("PACKRAT_GUILD")
end
ns.On("GUILDBANKFRAME_OPENED", opened)
ns.On("GUILDBANKFRAME_CLOSED", closed)
local KIND = Enum.PlayerInteractionType and Enum.PlayerInteractionType.GuildBanker
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind) if KIND and kind == KIND then opened() end end)
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind) if KIND and kind == KIND then closed() end end)
-- Someone put gold in or took it out, or bought a tab.
local goldSoon = ns.Debounce(1, function()
    local record = open and Guild.Record()
    if not record or not GetGuildBankMoney then return end
    record.money, record.cost, record.goldAt = GetGuildBankMoney(), select(2, ns.GuildTools.Goal()), now()
    sendGold()
    ns.Fire("PACKRAT_GUILD")
end)
for _, event in ipairs({ "GUILDBANK_UPDATE_MONEY", "GUILDBANK_UPDATE_TABS" }) do ns.On(event, function() if open then goldSoon() end end) end

ns.On("GUILDBANKBAGSLOTS_CHANGED", function()
    if not open then return end
    if waiting then
        local n, this = waiting, scan
        loaded[n], waiting = GetTime(), nil
        C_Timer.After(0.8, function() ns.Safe(nextTab, n + 1, this) end)
    else
        local tab = shownTab()
        if tab then loaded[tab] = loaded[tab] or GetTime() end
    end
    saveSoon()
    holesSoon()
end)

ns.On("PLAYER_LOGIN", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
    C_Timer.After(20 + math.random() * 10, function() ns.Safe(Guild.Ask) end)
end)

---------------------------------------------------------------- commands
ns.Command("guild", "show the guild bank", function() ns.ShowWindow("guild") end)
ns.Command("guildtab", "stop or start sharing one guild bank tab: /packrat guildtab 3", function(text)
    local n = tonumber(text)
    if not n or n < 1 or n > MAX_TABS then ns.Print("which tab? For example: /packrat guildtab 3") return end
    ns.db.guildPrivate = ns.db.guildPrivate or {}
    ns.db.guildPrivate[n] = not ns.db.guildPrivate[n] or nil
    ns.Print(("guild bank tab %d is %s with your guild."):format(n, ns.db.guildPrivate[n] and "no longer shared" or "shared"))
end)
