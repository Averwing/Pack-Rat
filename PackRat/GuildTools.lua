-- Help for officers and the guild leader: what in the guild bank is trash, what
-- to sell, what to keep and why, and a sort for the tab that is open.
local _, ns = ...
local Items, Prices, Guild = ns.Items, ns.Prices, ns.Guild
local Tools = {}
ns.GuildTools = Tools

-- Asked anew every time: a promotion or demotion counts at once.
function Tools.Allowed()
    if not IsInGuild() then return false end
    if IsGuildLeader and IsGuildLeader() then return true end
    return C_GuildInfo and C_GuildInfo.IsGuildOfficer and C_GuildInfo.IsGuildOfficer() or false
end

---------------------------------------------------------------- what to do with an item
-- In the order of the list.
Tools.GROUPS = {
    { "crate", "Crates", "fill them and hand them in for reputation" },
    { "trash", "Trash", "sell to a vendor or throw away" },
    { "sell", "Sell on the auction house", "gold for the guild" },
    { "disenchant", "Disenchant", "into enchanting materials" },
    { "give", "Give away", "to members who can use it" },
    { "look", "Decide yourself", "Pack Rat can't tell" },
    { "keep", "Keep", "useful for the guild" },
}
-- Where a kind of item goes in a sorted tab: what is kept in front, trash last.
local RANK = { crate = 0.5, keep = 1, give = 2, look = 3, disenchant = 4, sell = 5, trash = 6 }

local CONSUMABLE, WEAPON, GEM, ARMOR, REAGENT, TRADE, RECIPE, QUEST = 0, 2, 3, 4, 5, 7, 9, 12
local HIGH, MATERIAL = 45, 40  -- from this level on something is of use at 60
local WORTH_IT = 5000          -- an auction should bring at least 50 silver

local function money(n) return Items.ShortMoney(n) end

-- The group, the reason, and what the lot is worth. nil while the item loads.
function Tools.Judge(id, link, count, marks)
    local item = Items.Info(id)
    if not item.name then return nil end
    local mark = marks and marks[id]
    if mark and mark.v == "k" then return "keep", (mark.by or "An officer") .. " marked it to keep" end
    if mark and mark.v == "t" then return "trash", (mark.by or "An officer") .. " marked it as trash" end

    if ns.Quests.IsFull(id) then return "crate", (count > 1 and count .. " are full: " or "it's full: ") .. "give it to someone to hand in" end
    if ns.Quests.IsCrate(id) then
        local fills, best, lack = ns.Quests.CrateStock(id, count)
        local what = ("%d %s"):format(best[2], Items.Info(best[1]).name or "...")
        if fills >= count then return "crate", count > 1 and "the bank has enough to fill them all" or "the bank has what fills it: " .. what end
        if fills > 0 then return "crate", ("the bank has enough to fill %d of %d"):format(fills, count) end
        return "crate", ("still needs %d of %s"):format(lack, what)
    end

    local class, quality, vendor = item.class, item.quality or 1, item.price or 0
    local level = math.max(item.reqLevel or 0, 0)
    if level == 0 then level = item.level or 0 end
    local full = link and select(2, C_Item.GetItemInfo(link)) or link
    local each = item.bind ~= 1 and item.bind ~= 4 and quality > 0 and Prices.Auction(full)
    local brings = each and math.floor(each * 0.95) or 0
    local sells = brings * count >= WORTH_IT and brings > vendor * 1.5
    local auction = sells and "about " .. money(brings * count) .. " at auction"

    if quality == 0 then return "trash", vendor > 0 and "gray, only a vendor wants it (" .. money(vendor * count) .. ")" or "gray and worth nothing" end
    if quality >= 4 then return "keep", "epic: the guild should decide who gets it" .. (auction and ", " .. auction or "") end

    local faction = ns.Quests.HandIn(id)
    if faction and class ~= CONSUMABLE then return "keep", "can be handed in for reputation" .. (faction ~= "" and " with " .. faction or "") end

    if class == CONSUMABLE or class == TRADE and (item.subclass == 2 or item.subclass == 3) then
        if level >= HIGH then return "keep", "supplies for dungeons and raids" end
        if sells then return "sell", "too low for level 60, " .. auction end
        return "give", ("for lower levels (level %d)"):format(level)
    end
    if class == RECIPE then
        if sells then return "sell", "a recipe, " .. auction .. ". Ask your crafters first" end
        return "give", "a recipe: ask who can learn it"
    end
    if class == WEAPON or class == ARMOR then
        if quality == 1 then return "trash", "white gear" .. (vendor > 0 and ", a vendor pays " .. money(vendor * count) or "") end
        if sells then return "sell", (quality == 3 and "rare gear, " or "green gear, ") .. auction end
        if quality == 3 and level >= 55 then return "keep", "rare gear for a fresh level 60" end
        return "disenchant", "green or rare gear that doesn't sell for much"
    end
    if class == TRADE or class == REAGENT or class == GEM then
        if (item.level or 0) >= MATERIAL then return "keep", "crafting material for level 60" .. (auction and ", " .. auction or "") end
        if sells then return "sell", "low-level material, " .. auction end
        return "give", "low-level material, for members leveling a profession"
    end
    local use = ns.Quests.UseOf(id)
    if use then return "look", use end
    if class == QUEST or ns.Quests.Known(id) and ns.Quests.ready then
        return "look", ns.Quests.Known(id) and "a quest uses it: hover it to see which" or "a quest item, but no quest is known for it"
    end
    if sells then return "sell", auction end
    if vendor > 0 and quality == 1 then return "look", "a vendor pays " .. money(vendor * count) end
    return "look", "no price known for it"
end

-- What to say in guild chat about a crate that can't be filled yet.
function Tools.AskCrate(id)
    local fills, best, lack = ns.Quests.CrateStock(id, 1)
    if not best then return nil end
    local name = Items.Info(id).name or "a crate"
    if fills > 0 then return ("The guild bank has %s and %d %s to fill it. Who hands it in?"):format(name, best[2], Items.Info(best[1]).name or "?") end
    return ("%s in the guild bank still needs %d %s. Who can bring some?"):format(name, lack, Items.Info(best[1]).name or "?")
end

local SHORT = { grow = "piling up", steady = "not moving", swing = "comes and goes", shrink = "going down" }

-- The whole guild bank by group: { [group] = { entries, slots = n } }, how many
-- slots stacking would free, and how many items are still loading.
function Tools.Report()
    local record = Guild.Record()
    local groups, byKey, stacks, loading = {}, {}, {}, 0
    for _, group in ipairs(Tools.GROUPS) do groups[group[1]] = { slots = 0 } end
    for n = 1, 8 do
        local tab = record and record.tabs[n]
        for slot = 1, tab and Guild.MayView(n) and 98 or 0 do
            local item = tab.items[slot]
            if item then
                local key = item.link or item.id
                local entry = byKey[key]
                if not entry then
                    entry = { id = item.id, link = item.link, count = 0, slots = 0, tabs = {} }
                    byKey[key] = entry
                end
                entry.count, entry.slots = entry.count + item.count, entry.slots + 1
                local name = tab.name ~= "" and tab.name or "Tab " .. n
                if entry.tabs[#entry.tabs] ~= name then entry.tabs[#entry.tabs + 1] = name end
            end
        end
    end
    local merge = 0
    for _, entry in pairs(byKey) do
        local group, why = Tools.Judge(entry.id, entry.link, entry.count, record.marks)
        if group then
            local age, _, days = Guild.Age(entry.id)
            local filler = group ~= "crate" and group ~= "trash" and ns.Quests.Fills(entry.id)
            if filler and Guild.Count(filler[1].crate) > 0 then why = "fills a crate in the bank, " .. why end
            entry.why = why .. (days and days > 0 and ". There for " .. age or "")
            local trend = Guild.Trend(entry.id)
            if trend and SHORT[trend.state] then entry.why = entry.why .. ", " .. SHORT[trend.state] end
            table.insert(groups[group], entry)
            groups[group].slots = groups[group].slots + entry.slots
            local stack = Items.Info(entry.id).stack or 1
            entry.spare = math.max(0, entry.slots - math.ceil(entry.count / stack))
            merge = merge + entry.spare
        else
            loading = loading + 1
        end
    end
    for _, list in pairs(groups) do
        table.sort(list, function(a, b)
            if a.slots ~= b.slots then return a.slots > b.slots end
            local x, y = Items.Info(a.id).name, Items.Info(b.id).name
            if x ~= y then return x < y end
            return (a.link or "") < (b.link or "")
        end)
    end
    return groups, merge, loading
end

---------------------------------------------------------------- stock levels
-- What the count of each item did lately, and how many the guild wants to keep.
Tools.STOCK = {
    { "low", "Running low", "below the stock level you set" },
    { "over", "More than you need", "above the stock level you set" },
    { "grow", "Piling up", "more goes in than comes out" },
    { "steady", "Not moving", "nobody puts it in or takes it out" },
    { "swing", "Comes and goes", "about as much goes in as comes out" },
    { "shrink", "Going down", "it gets used" },
    { "new", "Too early to say", "needs a week of counting" },
}

function Tools.Level(id)
    local levels = (Guild.Record() or {}).levels
    return levels and levels[id] and levels[id].n > 0 and levels[id].n or nil
end

-- The group, what happened, and the stock level Pack Rat would suggest.
function Tools.Stock(id, count)
    local t, level = Guild.Trend(id), Tools.Level(id)
    local group, says, keep = t and t.state or "new", nil, nil
    local function days(n) return n == 1 and "1 day" or n .. " days" end
    if not t or group == "new" then says = "Still counting"
    elseif group == "steady" then
        says = "Not touched for " .. days(t.still) .. (t.still >= t.span and " or more" or "")
    else
        says = group == "swing" and ("Between %d and %d in %s"):format(t.low, t.high, days(t.span))
            or ("From %d to %d in %s"):format(t.first, t.now, days(t.span))
        if group ~= "swing" and (t.low < math.min(t.first, t.now) or t.high > math.max(t.first, t.now)) then
            says = says .. (", between %d and %d"):format(t.low, t.high)
        end
        if t.down > 0 then says = says .. (", about %d used a week"):format(math.max(1, math.floor(t.down / t.span * 7 + 0.5))) end
    end
    if t and group ~= "new" and (Items.Info(id).stack or 1) > 1 then keep = t.keep end
    if level then
        group = count < level and "low" or count > level and "over" or group
        says = (count < level and ("%d short of %d"):format(level - count, level) or count > level and ("%d more than the %d to keep"):format(count - level, level)
            or "Right at the stock level of " .. level) .. ". " .. says
    elseif keep then says = says .. ". Keep about " .. keep end
    return group, says, keep, level
end

-- The guild bank by what the counts do, one entry for each item.
function Tools.StockReport()
    local record, groups, byID, loading = Guild.Record(), {}, {}, 0
    for _, group in ipairs(Tools.STOCK) do groups[group[1]] = { slots = 0 } end
    for n = 1, 8 do
        local tab = record and record.tabs[n]
        if tab and Guild.MayView(n) then
            local name = tab.name ~= "" and tab.name or "Tab " .. n
            for _, item in pairs(tab.items) do
                local entry = byID[item.id] or { id = item.id, link = item.link, count = 0, slots = 0, spare = 0, tabs = {} }
                byID[item.id] = entry
                entry.count, entry.slots = entry.count + item.count, entry.slots + 1
                if entry.tabs[#entry.tabs] ~= name then entry.tabs[#entry.tabs + 1] = name end
            end
        end
    end
    -- What should be there and is all gone matters most.
    for id, level in pairs(record and record.levels or {}) do
        if level.n > 0 and not byID[id] then byID[id] = { id = id, link = "item:" .. id, count = 0, slots = 0, spare = 0, tabs = { "none left" } } end
    end
    for id, entry in pairs(byID) do
        if Items.Info(id).name then
            local group
            group, entry.why, entry.keep, entry.level = Tools.Stock(id, entry.count)
            table.insert(groups[group], entry)
            groups[group].slots = groups[group].slots + entry.slots
        else loading = loading + 1 end
    end
    for _, list in pairs(groups) do
        table.sort(list, function(a, b)
            if a.slots ~= b.slots then return a.slots > b.slots end
            local x, y = Items.Info(a.id).name, Items.Info(b.id).name
            if x ~= y then return x < y end
            return a.id < b.id
        end)
    end
    return groups, loading
end

-- levels[itemID] = { n = how many to keep, 0 for none, by, at }, shared like the marks.
local function putLevel(id, n, at, by)
    local record = Guild.Record(true)
    if not record or not id or id < 1 or id > 9999999 or not n or n < 0 or n > 99999 or not at or at > Guild.Now() + 120 then return end
    record.levels = record.levels or {}
    local old = record.levels[id]
    if old and old.at >= at then return end
    record.levels[id] = { n = n, by = by, at = at }
    return true
end
function Tools.SetLevel(id, n)
    if not Tools.Allowed() then return end
    n = math.floor(math.min(99999, math.max(0, n)))
    local old = ((Guild.Record() or {}).levels or {})[id]
    local at = math.max(Guild.Now(), old and old.at + 1 or 0)
    if putLevel(id, n, at, UnitName("player")) then
        if ns.Get("guildShare") then Guild.Send("L;" .. Guild.Pack(id) .. "." .. Guild.Pack(n) .. "." .. Guild.Pack(at), "OFFICER") end
        ns.Fire("PACKRAT_GUILD")
    end
end
function Tools.AskLevel(id)
    ns.W.AskNumber(("How many \"%s\" should the guild bank keep? 0 for no stock level."):format(Items.Info(id).name or "?"),
        Tools.Level(id), function(n) Tools.SetLevel(id, n) end)
end

-- The same by item: { [link] = { group, reason } }, for the marks on the slots.
local verdicts
for _, event in ipairs({ "PACKRAT_GUILD", "GET_ITEM_INFO_RECEIVED", "AUCTION_HOUSE_CLOSED" }) do ns.On(event, function() verdicts = nil end) end
function Tools.Verdict(key)
    if not Tools.Allowed() then return nil end
    if not verdicts then
        verdicts = {}
        for group, list in pairs((Tools.Report())) do
            for _, entry in ipairs(list) do verdicts[entry.link or entry.id] = { group, entry.why } end
        end
    end
    return verdicts[key]
end

---------------------------------------------------------------- decisions, shared among officers
-- marks[itemID] = { v = "k" keep | "t" trash | "a" let Pack Rat decide, by, at }.
-- They travel in the officer channel, which only officers can read.
local function put(id, v, at, by)
    local record = Guild.Record(true)
    if not record or v ~= "k" and v ~= "t" and v ~= "a" or not id or id < 1 or id > 9999999 or not at or at > Guild.Now() + 120 then return end
    record.marks = record.marks or {}
    local old = record.marks[id]
    if old and old.at >= at then return end
    record.marks[id] = { v = v, by = by, at = at }
    return true
end

function Tools.Mark(id, v)
    if not Tools.Allowed() then return end
    local at = Guild.Now()
    local old = (Guild.Record() or {}).marks
    old = old and old[id]
    if old and old.at >= at then at = old.at + 1 end
    if put(id, v, at, UnitName("player")) then
        if ns.Get("guildShare") then Guild.Send("M;" .. Guild.Pack(id) .. "." .. v .. "." .. Guild.Pack(at), "OFFICER") end
        ns.Fire("PACKRAT_GUILD")
    end
end

local heardMarks, heardLevels = 0, 0
function Tools.OnMessage(sender, text)
    if not Tools.Allowed() then return end
    if text:sub(1, 2) == "M;" then
        heardMarks = GetTime()
        local news = false
        for id, v, at in text:sub(3):gmatch("(%w+)%.(%a)%.(%w+)") do news = put(Guild.Unpack(id), v, Guild.Unpack(at), sender) or news end
        if news then ns.Fire("PACKRAT_GUILD") end
    elseif text:sub(1, 2) == "L;" then
        heardLevels = GetTime()
        local news = false
        for id, n, at in text:sub(3):gmatch("(%w+)%.(%w+)%.(%w+)") do news = putLevel(Guild.Unpack(id), Guild.Unpack(n), Guild.Unpack(at), sender) or news end
        if news then ns.Fire("PACKRAT_GUILD") end
    elseif text == "W" and ns.Get("guildShare") then
        local asked = GetTime()
        C_Timer.After(2 + math.random() * 6, function()
            ns.Safe(function()
                local record = Guild.Record()
                if not record then return end
                local function tell(kind, list, field)
                    local line = ""
                    for id, entry in pairs(list or {}) do
                        local value = entry[field]
                        local part = Guild.Pack(id) .. "." .. (field == "n" and Guild.Pack(value) or value) .. "." .. Guild.Pack(entry.at)
                        if #line + #part > 200 then Guild.Send(kind .. line, "OFFICER") line = "" end
                        line = line .. (line == "" and "" or ",") .. part
                    end
                    if line ~= "" then Guild.Send(kind .. line, "OFFICER") end
                end
                if heardMarks <= asked then tell("M;", record.marks, "v") end
                if heardLevels <= asked then tell("L;", record.levels, "n") end
            end)
        end)
    end
end
ns.On("PLAYER_LOGIN", function()
    C_Timer.After(35 + math.random() * 10, function()
        ns.Safe(function() if Tools.Allowed() and ns.Get("guildShare") then Guild.Send("W", "OFFICER") end end)
    end)
end)

---------------------------------------------------------------- sorting the open tab
local STEP, STUCK, MOST = 0.7, 14, 500
local running
function Tools.Running() return running ~= nil end
function Tools.Stop(why)
    if running then running:Cancel() running = nil ns.Fire("PACKRAT_GUILD") end
    if why then ns.Print(why) end
end

-- The next move as from, to; nil when the tab is in order.
function Tools.NextMove(slots, marks)
    local partial = {}
    for slot = 1, 98 do
        local s = slots[slot]
        local stack = s and Items.Info(s.id).stack
        if stack and s.count < stack then
            if partial[s.key] then return slot, partial[s.key] end
            partial[s.key] = slot
        end
    end
    local want = {}
    for slot = 1, 98 do if slots[slot] then want[#want + 1] = slots[slot] end end
    for _, s in ipairs(want) do s.rank = RANK[Tools.Judge(s.id, s.key, s.count, marks) or "look"] end
    table.sort(want, function(a, b)
        if a.key == b.key then return false end
        local x, y = Items.Info(a.id), Items.Info(b.id)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if (x.class or 99) ~= (y.class or 99) then return (x.class or 99) < (y.class or 99) end
        if (x.subclass or 99) ~= (y.subclass or 99) then return (x.subclass or 99) < (y.subclass or 99) end
        if (x.quality or 1) ~= (y.quality or 1) then return (x.quality or 1) > (y.quality or 1) end
        if (x.name or "") ~= (y.name or "") then return (x.name or "") < (y.name or "") end
        return a.key < b.key
    end)
    for i, s in ipairs(want) do
        if not slots[i] or slots[i].key ~= s.key then
            for j = 98, i + 1, -1 do if slots[j] and slots[j].key == s.key then return j, i end end
        end
    end
end

local function read(tab)
    local slots = {}
    for slot = 1, 98 do
        local link = GetGuildBankItemLink(tab, slot)
        local id = link and Items.IDFromLink(link)
        if id then
            local _, count, locked = GetGuildBankItemInfo(tab, slot)
            if locked or not Items.Info(id).name then return nil end
            slots[slot] = { id = id, count = count and count > 0 and count or 1, key = link:match("item:[%-%d:]+") }
        end
    end
    return slots
end

local function start(tab)
    local last, same, steps = nil, 0, 0
    local function step()
        if not Guild.IsOpen() then Tools.Stop("stopped sorting: the guild bank is closed.") return end
        if not Tools.Allowed() then Tools.Stop("stopped sorting.") return end
        if GetCursorInfo() then Tools.Stop("stopped sorting: you picked something up.") return end
        steps = steps + 1
        local slots = read(tab)
        local parts = {}
        for slot = 1, slots and 98 or 0 do parts[slot] = slots[slot] and slots[slot].key .. "x" .. slots[slot].count or "" end
        local now = slots and table.concat(parts, ",") or last
        same, last = now == last and same + 1 or 0, now
        if same > STUCK or steps > MOST then Tools.Stop("stopped sorting: the guild bank isn't moving items. Your rank may not be allowed to.") return end
        if not slots then return end
        local from, to = Tools.NextMove(slots, (Guild.Record() or {}).marks)
        if not from then Tools.Stop("guild bank tab sorted.") return end
        PickupGuildBankItem(tab, from)
        PickupGuildBankItem(tab, to)
        if GetCursorInfo() then ClearCursor() end
    end
    running = C_Timer.NewTicker(STEP, function() if not ns.Safe(step) then Tools.Stop() end end)
    ns.Fire("PACKRAT_GUILD")
end

function Tools.Sort()
    if running then Tools.Stop("stopped sorting.") return end
    if not Tools.Allowed() then return end
    if not Guild.IsOpen() then ns.Print("open the guild bank first, on the tab you want to sort.") return end
    local tab = GetCurrentGuildBankTab()
    local name, _, viewable, _, withdrawals = GetGuildBankTabInfo(tab)
    if not viewable then return end
    if withdrawals == 0 then ns.Print("your rank may not move items in this tab.") return end
    ns.W.Ask(("Sort the guild bank tab \"%s\"? What to keep goes to the front and trash to the back. Everyone in the guild sees the new order. It takes up to a minute."):format(
        name and name ~= "" and name or "Tab " .. tab), function() if not running and Guild.IsOpen() then start(tab) end end)
end

---------------------------------------------------------------- the right tab, by its label
-- What the guild leader wrote on a tab says what belongs there. A label can name
-- kinds of items, a quality, or both ("Rare Recipes"). Labels Pack Rat can't
-- read are left alone.
local KINDS = {
    { { "recipe", "recipes", "pattern", "patterns", "plans", "schematic", "schematics", "formula", "formulas" }, { [RECIPE] = true }, "recipes" },
    { { "gem", "gems", "jewels" }, { [GEM] = true }, "gems" },
    { { "bag", "bags" }, { [1] = true, [11] = true }, "bags" },
    { { "consumable", "consumables", "potion", "potions", "flask", "flasks", "elixirs", "food" }, { [CONSUMABLE] = true }, "food and potions" },
    { { "mats", "material", "materials", "reagent", "reagents", "crafting", "trade", "herbs", "ore", "cloth", "leather" },
        { [TRADE] = true, [REAGENT] = true, [GEM] = true }, "crafting materials" },
    { { "gear", "armor", "weapon", "weapons", "equipment" }, { [WEAPON] = true, [ARMOR] = true }, "gear" },
}
local QUALITIES = {
    { { "epic", "epics", "purple" }, 4, 9, "epic items" },
    { { "rare", "rares", "blue", "blues" }, 3, 9, "blue items and better" },
    { { "quality", "uncommon", "green", "greens" }, 2, 9, "green items and better" },
    { { "junk", "trash", "gray", "grey", "vendor" }, 0, 0, "gray items" },
    { { "common", "white", "whites", "basic", "normal" }, 0, 1, "gray and white items" },
}
local function has(label, list)
    for _, word in ipairs(list) do if label:find(" " .. word .. " ", 1, true) then return true end end
end
function Tools.Label(name)
    local label = " " .. (name or ""):lower():gsub("%A", " ") .. " "
    local rule, says = { score = 0 }, {}
    for _, q in ipairs(QUALITIES) do
        if has(label, q[1]) then
            rule.low, rule.high, rule.score = q[2], q[3], 1
            says[1] = q[4]
            break
        end
    end
    for _, kind in ipairs(KINDS) do
        if has(label, kind[1]) then
            rule.classes = rule.classes or {}
            for class in pairs(kind[2]) do rule.classes[class] = true end
            says[#says + 1] = kind[3]
        end
    end
    if rule.classes then rule.score = rule.score + 2 end
    rule.says = table.concat(says, ", ")
    return rule.score > 0 and rule or nil
end
local function fits(rule, item)
    local quality = item.quality or 1
    return (not rule.low or quality >= rule.low and quality <= rule.high) and (not rule.classes or rule.classes[item.class] == true)
end

-- { [tab] = { name, rule, left } } of the tabs this rank may put things in. left:
-- how many stacks may still be taken out today.
local function labels()
    local out, count = {}, 0
    for n = 1, GetNumGuildBankTabs() do
        local name, _, viewable, deposit, limit, today = GetGuildBankTabInfo(n)
        local rule = viewable and Tools.Label(name)
        if rule then
            -- The game only knows what is left today for the tab on screen.
            local left = n == GetCurrentGuildBankTab() and today or limit or 0
            out[n] = { name = name, rule = rule, deposit = deposit, left = left < 0 and math.huge or left }
            count = count + 1
        end
    end
    return out, count
end

-- The tab an item belongs in; the one it is in when no label asks for it.
local function home(id, now, tabs)
    local item, best, score = Items.Info(id), now, 0
    for n = 1, 8 do
        local tab = tabs[n]
        if tab and fits(tab.rule, item) and (tab.rule.score > score or tab.rule.score == score and n == now) then best, score = n, tab.rule.score end
    end
    return best
end
Tools.Home = home

-- What stands in the wrong tab: { { from, slot, to, id, key } }; nil while loading.
function Tools.Misplaced(tabs)
    local out, all = {}, {}
    for n = 1, 8 do
        if tabs[n] then
            all[n] = read(n)
            if not all[n] then return nil end
            for slot = 1, 98 do
                local s = all[n][slot]
                local to = s and home(s.id, n, tabs)
                if s and to ~= n then out[#out + 1] = { from = n, slot = slot, to = to, id = s.id, key = s.key } end
            end
        end
    end
    return out, all
end

local ASK_AGAIN, GIVE_UP = 2, 10
local function carry(tabs)
    local done, busy, waited = 0, nil, 0
    local function finish(why)
        local rest = Tools.Misplaced(tabs)
        Tools.Stop(("%d %s moved to the right tab.%s%s"):format(done, done == 1 and "stack" or "stacks", why and " " .. why or "",
            rest and #rest > 0 and " Still in the wrong tab: " .. #rest .. "." or ""))
    end
    local function step()
        if not Guild.IsOpen() then Tools.Stop(done .. " moved, then the guild bank was closed.") return end
        if not Tools.Allowed() then Tools.Stop("stopped sorting.") return end
        if GetCursorInfo() then Tools.Stop("stopped sorting: you picked something up.") return end
        waited = waited + STEP
        local list, all = Tools.Misplaced(tabs)
        if busy then
            local from, to = list and all[busy.from][busy.slot], list and all[busy.to][busy.place]
            if list and to and to.key == busy.key and not (from and from.key == busy.key) then
                done, tabs[busy.from].left, busy = done + 1, tabs[busy.from].left - 1, nil
            else
                if waited > GIVE_UP then finish("The guild bank stopped moving items. Your rank may have reached its limit for today.") return end
                if waited > busy.ask then
                    busy.ask = busy.ask + ASK_AGAIN
                    QueryGuildBankTab(busy.asked == busy.to and busy.from or busy.to)
                    busy.asked = busy.asked == busy.to and busy.from or busy.to
                end
                return
            end
        end
        if not list then
            if waited > GIVE_UP then finish("Some items don't load.") end
            return
        end
        if #list == 0 then finish() return end
        local full, spent
        for _, move in ipairs(list) do
            if tabs[move.from].left < 1 then spent = true
            elseif not tabs[move.to].deposit then full = tabs[move.to].name
            else
                for place = 1, 98 do
                    if not all[move.to][place] then
                        busy, waited = move, 0
                        busy.place, busy.ask = place, ASK_AGAIN
                        PickupGuildBankItem(move.from, move.slot)
                        PickupGuildBankItem(move.to, place)
                        if GetCursorInfo() then ClearCursor() end
                        return
                    end
                end
                full = tabs[move.to].name
            end
        end
        finish(spent and "Your rank can't take out more stacks today." or full and ("\"%s\" is full, or your rank may not put items in it."):format(full))
    end
    running = C_Timer.NewTicker(STEP, function() if not ns.Safe(step) then Tools.Stop() end end)
    ns.Fire("PACKRAT_GUILD")
end

local function ready()
    if running then Tools.Stop("stopped sorting.") return false end
    if not Tools.Allowed() then return false end
    if not Guild.IsOpen() then ns.Print("open the guild bank first.") return false end
    return true
end

-- By label: asks first, and says what the rank allows.
function Tools.SortByLabel()
    if not ready() then return end
    local tabs, count = labels()
    if count < 2 then ns.Print("needs at least two tabs with a label it can read, like \"Common Items\" and \"Quality Items\".") return end
    local list = Tools.Misplaced(tabs)
    if not list then ns.Print("the guild bank is still loading. Try again in a moment.") return end
    if #list == 0 then ns.Print("every item is in the tab its label asks for.") return end
    local to, most, can = {}, {}, 0
    for _, move in ipairs(list) do
        to[move.to] = (to[move.to] or 0) + 1
        most[move.from] = (most[move.from] or 0) + 1
    end
    for n, amount in pairs(most) do can = can + math.min(amount, tabs[n].left) end
    local parts = {}
    for n = 1, 8 do if to[n] then parts[#parts + 1] = ("%d to \"%s\""):format(to[n], tabs[n].name) end end
    if can < 1 then ns.Print("your rank can't take out more stacks today. In the wrong tab: " .. #list .. ".") return end
    ns.W.Ask(("Move items to the tab their label asks for? %s. %sEveryone in the guild sees this, also in the log."):format(table.concat(parts, ", "),
        can < #list and ("Your rank can take out %d stacks today, so the rest stays where it is. "):format(can) or "Each one may count as a stack taken out. "),
        function() if not running and Guild.IsOpen() and Tools.Allowed() then carry(tabs) end end)
end

-- Only tells, in the chat.
function Tools.Preview()
    if not ready() then return end
    local tabs = labels()
    for n = 1, 8 do if tabs[n] then ns.Print(("\"%s\" is for %s."):format(tabs[n].name, tabs[n].rule.says)) end end
    local list = Tools.Misplaced(tabs)
    if not list then ns.Print("the guild bank is still loading. Try again in a moment.") return end
    if not next(tabs) then ns.Print("no tab has a label it can read, like \"Common Items\" or \"Quality Items\".") return end
    ns.Print(#list == 0 and "every item is in the right tab." or #list .. " in the wrong tab:")
    for i, move in ipairs(list) do
        if i > 25 then print("  and " .. #list - 25 .. " more") break end
        print(("  %s -> %s"):format(select(2, C_Item.GetItemInfo(move.key)) or Items.Info(move.id).name, tabs[move.to].name))
    end
end

function Tools.Menu(owner)
    if running then Tools.Stop("stopped sorting.") return end
    if not Tools.Allowed() then return end
    ns.W.Menu(owner, {
        { title = "Sort the guild bank" },
        { text = "Put items in the right tab", func = Tools.SortByLabel },
        { text = "Tidy the open tab", func = Tools.Sort },
        { divider = true },
        { text = "Only show what is in the wrong tab", func = Tools.Preview },
    })
end

---------------------------------------------------------------- on the game's guild bank window
-- How far the guild is on the way to its next tab: money, price; nil when the
-- price is not known or every tab is bought.
function Tools.Goal()
    local cost = GetGuildBankTabCost and GetGuildBankTabCost()
    if not cost or cost <= 0 or GetNumGuildBankTabs() >= (MAX_BUY_GUILDBANK_TABS or 6) then return nil end
    return GetGuildBankMoney() or 0, cost
end
local function gold(copper)
    local whole = tostring(math.floor(copper / 10000))
    repeat local n whole, n = whole:gsub("^(%d+)(%d%d%d)", "%1,%2") until n == 0
    return whole .. "g"
end
Tools.Gold = gold

local button, goal
local function dressWindow()
    local bank, W = GuildBankFrame, ns.W
    if not bank or not ns.db then return end
    if not button then
        button = W.Button(bank, "Sort", 50, function(self) Tools.Menu(self) end)
        button:SetPoint("TOPRIGHT", bank, "TOPRIGHT", -156, -35) -- left of the search box
        button:SetFrameLevel(bank:GetFrameLevel() + 20)
        button:HookScript("OnEnter", function(self)
            W.Hint(self, "Sort the guild bank", "Puts items in the tab their label asks for, or tidies the open tab.", "Only officers and the guild leader see this button.")
        end)
        button:HookScript("OnLeave", function() GameTooltip:Hide() end)
        goal = CreateFrame("Frame", nil, bank)
        goal:SetSize(250, 42)
        goal:SetPoint("TOPRIGHT", bank, "BOTTOMRIGHT", -4, -2)
        goal:EnableMouse(true)
        W.Panel(nil, goal):SetAllPoints()
        local top = CreateFrame("Frame", nil, goal)
        top:SetAllPoints()
        top:SetFrameLevel(goal:GetFrameLevel() + 3)
        goal.title = W.Text(top, "label")
        goal.title:SetPoint("TOP", 0, -6)
        goal.title:SetText("Goal to next guild bank tab")
        goal.back = top:CreateTexture(nil, "BACKGROUND")
        goal.back:SetPoint("BOTTOMLEFT", 10, 8)
        goal.back:SetSize(230, 11)
        goal.back:SetColorTexture(0.05, 0.03, 0.02, 0.9)
        goal.bar = top:CreateTexture(nil, "ARTWORK")
        goal.bar:SetPoint("BOTTOMLEFT", 10, 8)
        goal.bar:SetHeight(11)
        goal.count = top:CreateFontString(nil, "OVERLAY")
        goal.count:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
        goal.count:SetTextColor(1, 1, 1)
        goal.count:SetPoint("CENTER", goal.back, "CENTER", 0, 0)
        goal:SetScript("OnEnter", function(self)
            local have, cost = Tools.Goal()
            if not have then return end
            W.Hint(self, "Goal to next guild bank tab", "In the guild bank: " .. Items.Money(have), "The next tab costs: " .. Items.Money(cost),
                have >= cost and "Enough! The guild leader can buy it." or "Still needed: " .. Items.Money(cost - have))
        end)
        goal:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    button:SetShown(Tools.Allowed())
    button:SetText(running and "Stop" or "Sort")
    local have, cost = Tools.Goal()
    goal:SetShown(have ~= nil and ns.Get("guildGoal"))
    if have then
        local part = math.min(1, have / cost)
        goal.bar:SetShown(part > 0)
        goal.bar:SetWidth(math.max(1, 230 * part))
        if part < 1 then goal.bar:SetColorTexture(0.4, 0.13, 0.52) else goal.bar:SetColorTexture(0.1, 0.4, 0.12) end
        goal.count:SetText(part < 1 and ("%s / %s  (%d%%)"):format(gold(have), gold(cost), math.floor(part * 100)) or gold(cost) .. " reached!")
    end
end
local dressSoon = ns.Debounce(0.1, dressWindow)
for _, event in ipairs({ "PACKRAT_GUILD", "PACKRAT_SETTING", "GUILDBANK_UPDATE_MONEY", "GUILDBANK_UPDATE_TABS", "PLAYER_GUILD_UPDATE" }) do ns.On(event, dressSoon) end
