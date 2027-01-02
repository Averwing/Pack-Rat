-- What things are worth: vendor prices, and auction prices from Auctionator, or from
-- Pack Rat's own look at the auction house for those without it.
local _, ns = ...
local Items = ns.Items
local Prices = {}
ns.Prices = Prices

local WEAPON, ARMOR = 2, 4
local BIND_QUEST = 4
local FRESH_DAYS = 60        -- older auction prices say nothing
local ROUGH_DAYS = 7         -- after this they are a rough estimate

local asked, versions = {}, nil
local function fresh() asked, versions = {}, nil ns.Fire("PACKRAT_KEEP") end
ns.On("AUCTION_HOUSE_CLOSED", fresh)
ns.On("PACKRAT_SETTING", function(key) if key == "ownPrices" then fresh() end end)

local function installed() return Auctionator ~= nil and Auctionator.API ~= nil and Auctionator.API.v1 ~= nil end
Prices.Installed = installed
-- Who scans: Auctionator, unless the player gave that job to Stash.
local function hasAuctionator() return installed() and not ns.Get("ownPrices") end
Prices.HasAuctionator = hasAuctionator

---------------------------------------------------------------- prices of our own
-- Each auction house has its own: { time, list = { [item, or item:suffix] = price * 1000 + day },
-- usual = { [the same] = price * 1000 + number of days it was seen on } }. "usual" is a running average
-- over the days, only for what was seen on more than one.
local DAY, DAYS, KEEP_DAYS = 86400, 1000, 60
local function today() return math.floor(time() / DAY) end
local function market()
    local rules = C_GameRules and C_GameRules.IsGameRuleActive
    local place = UnitFactionGroup("player") or "?"
    if RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled() and rules and Enum.GameRule then
        for _, rule in ipairs({ "PvPRuleset", "RPRuleset", "HardcoreRuleset" }) do
            if Enum.GameRule[rule] and rules(Enum.GameRule[rule]) then place = place .. " " .. rule end
        end
        return place
    end
    return (GetNormalizedRealmName and GetNormalizedRealmName() or GetRealmName and GetRealmName() or "") .. " " .. place
end
local function own(create)
    ns.db.auctions = ns.db.auctions or {}
    local name = market()
    if create and not ns.db.auctions[name] then ns.db.auctions[name] = { list = {} } end
    return ns.db.auctions[name]
end
local function keyOf(what)
    if type(what) == "number" then return what end
    local id, suffix = what:match("item:(%d+):[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d*)")
    id = tonumber(id or what:match("item:(%d+)"))
    suffix = tonumber(suffix)
    return id and suffix and suffix ~= 0 and id .. ":" .. suffix or id
end
-- Whose prices count: until Stash has looked for himself, Auctionator's stay in use.
local function theirs() return installed() and (not ns.Get("ownPrices") or not own()) end
-- What it usually goes for, and on how many days it was seen; nil when only once.
function Prices.Usual(what)
    local mine = not theirs() and ns.db and own()
    local packed = mine and mine.usual and mine.usual[keyOf(what) or 0]
    if packed then return math.floor(packed / DAYS), packed % DAYS end
end
local function ownPrice(method, what)
    local mine = own()
    local packed = mine and mine.list[keyOf(what) or 0]
    if not packed then return nil end
    if method:find("Age") then return (today() - packed) % DAYS end
    if not method:find("GetAuctionPrice") then return nil end
    local price, usual, seen = math.floor(packed / DAYS), Prices.Usual(what)
    -- One overpriced auction, or an old price: what it usually goes for says more.
    if usual and (seen >= 3 and price > usual * 2 or (today() - packed) % DAYS > ROUGH_DAYS) then return usual end
    return price
end

-- First only what you and your other characters have, which takes a few seconds, then everything
-- on the Buy page, page after page. tell("start" | "progress", part | "mine" | "done" | "failed" | "stopped" | "busy"):
-- "mine" when the prices of your own things are in and the rest follows.
local scan, check
local SLOW, AT_ONCE, MOST = 8, 50, 400 -- seconds to wait for one answer, items in one search, items to ask for
local GEAR = { [WEAPON] = true, [ARMOR] = true }

-- The game's own list would add and draw every page as well, which makes the scan stutter.
local PAGES = { "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" }
local hushed
local LOTS = 30 -- so many of one thing listed are worth remembering
local function hush(on)
    local list = AuctionHouseFrame and AuctionHouseFrame.BrowseResultsFrame
    if not list or not list.UnregisterEvent or (hushed or false) == on then return end
    hushed = on
    for _, event in ipairs(PAGES) do if on then list:UnregisterEvent(event) else list:RegisterEvent(event) end end
end
local function save()
    local mine, day = own(true), today()
    mine.usual = mine.usual or {}
    for key, price in pairs(scan.found) do
        local before = mine.list[key]
        if before and (before - day) % DAYS ~= 0 then -- once a day
            local packed = mine.usual[key]
            local usual, seen = packed and math.floor(packed / DAYS) or math.floor(before / DAYS), packed and packed % DAYS or 1
            seen = math.min(seen + 1, 999)
            local step = seen > 2 and math.min(price, usual * 2) or price -- one silly price does not count in full
            mine.usual[key] = math.floor(usual + (step - usual) / math.min(seen, 5) + 0.5) * DAYS + seen
        end
        mine.list[key] = price * DAYS + day % DAYS
        local many = scan.many and scan.many[key] or 0
        mine.many = mine.many or {}
        mine.many[key] = many >= LOTS and many or nil
    end
    return mine, day
end
local function finish(word)
    local tell = scan.tell
    scan = nil
    hush(false)
    fresh()
    tell(word)
end
-- Cut short: what was read so far still counts.
local function cut(word)
    if not scan then return end
    save()
    finish(word)
end

local send
-- Something else to ask the server, when it is ready for it.
local function when(fn)
    if not C_AuctionHouse.IsThrottledMessageSystemReady() then scan.waiting = fn return end
    scan.waiting, scan.turn = nil, scan.turn + 1
    local mine, turn = scan, scan.turn
    C_Timer.After(SLOW, function() ns.Safe(function()
        if scan ~= mine or scan.turn ~= turn or scan.waiting then return end
        if scan.whole then cut("failed") else send() end -- no answer: on to the next
    end) end)
    fn()
end
local function search(fn) -- a new search, whose first page comes as "updated"
    scan.first, scan.asking = true, true
    fn()
    scan.asking = false
end
function send()
    local some = table.remove(scan.mine)
    if some then
        when(function() search(function() C_AuctionHouse.SearchForItemKeys(some, {}) end) end)
        return
    end
    if scan.only then save() finish("done") return end -- a few things, not a full look
    if scan.asked then
        save().time = time()
        fresh()
        scan.tell("mine")
    end
    scan.whole, scan.n = true, 0
    when(function() search(function() C_AuctionHouse.SendBrowseQuery({ searchString = "", sorts = {}, filters = {}, itemClassFilters = {} }) end) end)
end
local function nextPage()
    if not C_AuctionHouse.HasFullBrowseResults() then when(C_AuctionHouse.RequestMoreBrowseResults)
    elseif not scan.whole then send()
    else
        local mine, day = save()
        for key, packed in pairs(mine.list) do if (day - packed) % DAYS > KEEP_DAYS then mine.list[key], mine.usual[key], (mine.many or {})[key] = nil, nil, nil end end
        mine.time, mine.count, mine.full = time(), scan.n, time()
        finish("done")
    end
end
local function take(results)
    scan.turn = scan.turn + 1
    for _, result in ipairs(results or {}) do
        local key, price = result.itemKey, result.minPrice or 0
        if key and price > 0 and (result.totalQuantity or 0) > 0 then
            local name = (key.itemSuffix or 0) ~= 0 and key.itemID .. ":" .. key.itemSuffix or key.itemID
            scan.n = scan.n + 1
            if not scan.found[name] or price < scan.found[name] then scan.found[name] = price end
            scan.many = scan.many or {}
            scan.many[name] = math.max(scan.many[name] or 0, result.totalQuantity or 0)
        end
    end
    if scan.whole then
        local before = own() and own().count
        scan.tell("progress", before and before > 0 and math.min(0.95, scan.n / before) or nil)
    end
    nextPage()
end
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function() if scan and scan.first then scan.first = false take(C_AuctionHouse.GetBrowseResults()) end end)
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", function(results) if scan and not scan.first and scan.turn > 0 then take(results) end end)
ns.On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function() if scan and scan.waiting then when(scan.waiting) end end)
ns.On("AUCTION_HOUSE_BROWSE_FAILURE", function() cut("failed") end)
ns.On("AUCTION_HOUSE_CLOSED", function() cut("failed") end)

-- What to ask for first: everything in your bags that can be sold, enchanting materials, and
-- what all your characters keep, gear apart (its kind of name is only known in your bags).
local function myThings()
    local keys, seen = {}, {}
    local function add(key)
        local name = key and key.itemID .. ":" .. (key.itemSuffix or 0) .. ":" .. (key.itemLevel or 0)
        if name and not seen[name] and #keys < MOST then seen[name] = true keys[#keys + 1] = key end
    end
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and not info.isBound and info.quality ~= 0 then add(C_AuctionHouse.GetItemKeyFromItem(ItemLocation:CreateFromBagAndSlot(bag, slot))) end
        end
    end
    local function id(item)
        if not seen[item] then seen[item] = true add(C_AuctionHouse.MakeItemKey(item)) end
    end
    ns.Enchant.EachMaterial(id)
    for owner, char in pairs(ns.db.roster) do
        if ns.Storage.MySide(owner) or owner == ns.Storage.Me() then
            for _, place in ipairs({ "bags", "bank" }) do
                for _, bag in ipairs(char[place] and char[place].list or {}) do
                    for _, held in pairs(bag.items) do
                        if not held.bound and held.quality ~= 0 and not GEAR[select(6, C_Item.GetItemInfoInstant(held.id))] then id(held.id) end
                    end
                end
            end
        end
    end
    local lots = {}
    for n = #keys, 1, -1 do -- the first ones are asked for last to first: bags come first
        local lot = math.ceil(n / AT_ONCE)
        lots[lot] = lots[lot] or {}
        table.insert(lots[lot], keys[n])
    end
    local turned = {}
    for n = #lots, 1, -1 do turned[#turned + 1] = lots[n] end
    return turned
end

-- A search of the player's own comes first.
local watched
local function watch()
    if watched == C_AuctionHouse then return end
    watched = C_AuctionHouse
    for _, name in ipairs({ "SendBrowseQuery", "SearchForItemKeys", "SearchForFavorites" }) do
        if C_AuctionHouse[name] then hooksecurefunc(C_AuctionHouse, name, function() if scan and not scan.asking then cut("stopped") end end) end
    end
end
local function ownScan(tell)
    if scan and scan.only then cut("stopped") end
    if scan then return end
    if check or not C_AuctionHouse.IsThrottledMessageSystemReady() then tell("busy") return end
    watch()
    local ok, mine = pcall(myThings)
    mine = ok and C_AuctionHouse.SearchForItemKeys and mine or {}
    scan = { tell = tell, found = {}, n = 0, turn = 0, mine = mine, asked = #mine > 0 }
    hush(true)
    tell("start")
    send()
end

-- Your own auctions against the cheapest of other players, one search per kind of item.
-- tell("start" | "progress", part | "none" | "done", result | "failed" | "busy")
local function same(a, b)
    return a and b and a.itemID == b.itemID and (a.itemLevel or 0) == (b.itemLevel or 0) and (a.itemSuffix or 0) == (b.itemSuffix or 0)
end
local step
local function ask()
    if not C_AuctionHouse.IsThrottledMessageSystemReady() then check.waiting = true return end
    check.waiting, check.asked = false, check.asked + 1
    local sort = Enum.AuctionHouseSortOrder
    C_AuctionHouse.SendSearchQuery(check.list[check.at].key, { { sortOrder = sort.Buyout, reverseSort = false }, { sortOrder = sort.Price, reverseSort = false } }, false)
    local mine, turn = check, check.asked
    C_Timer.After(SLOW, function() ns.Safe(function() if check == mine and mine.asked == turn then mine.skipped = mine.skipped + 1 step() end end) end)
end
function step()
    check.at = check.at + 1
    if check.at > #check.list then
        local done = check
        check = nil
        table.sort(done.under, function(a, b) return a.name < b.name end)
        done.tell("done", { under = done.under, kinds = #done.list - done.skipped, skipped = done.skipped })
        return
    end
    check.tell("progress", (check.at - 1) / #check.list)
    ask()
end
-- mine: { { price, count } }, cheapest: of somebody else.
local function weigh(entry, mine, cheapest)
    local count, yours = 0, nil
    for _, m in ipairs(mine) do
        if cheapest and m[1] > cheapest then count, yours = count + m[2], math.max(yours or 0, m[1]) end
    end
    if count > 0 then
        check.under[#check.under + 1] = { id = entry.key.itemID, link = entry.link, name = Items.Info(entry.key.itemID).name or "?", count = count, yours = yours, cheapest = cheapest }
    end
end
local function current() return check and check.asked > 0 and not check.waiting and check.list[check.at] or nil end
ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(id)
    local entry = current()
    if not entry or entry.key.itemID ~= id then return end
    local mine, cheapest, seen = {}, nil, 0
    for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(id) do
        local r = C_AuctionHouse.GetCommoditySearchResultInfo(id, i)
        if r then
            local own = r.containsOwnerItem and r.numOwnerItems or 0
            if own > 0 then mine[#mine + 1] = { r.unitPrice, own } seen = seen + own end
            if r.quantity > own and not r.containsAccountItem and (not cheapest or r.unitPrice < cheapest) then cheapest = r.unitPrice end
        end
    end
    -- Not among the first results: everything the game showed is cheaper.
    if seen == 0 and cheapest then
        check.under[#check.under + 1] = { id = id, link = entry.link, name = Items.Info(id).name or "?", count = entry.count, cheapest = cheapest }
    else weigh(entry, mine, cheapest) end
    step()
end)
ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(key)
    local entry = current()
    if not entry or not same(entry.key, key) then return end
    local cheapest
    for i = 1, C_AuctionHouse.GetNumItemSearchResults(key) do
        local r = C_AuctionHouse.GetItemSearchResultInfo(key, i)
        if r and not r.containsOwnerItem and not r.containsAccountItem and (r.buyoutAmount or 0) > 0 and (not cheapest or r.buyoutAmount < cheapest) then cheapest = r.buyoutAmount end
    end
    weigh(entry, entry.mine, cheapest)
    step()
end)
ns.On("OWNED_AUCTIONS_UPDATED", function()
    if not check or check.list then return end
    local list = {}
    for i = 1, C_AuctionHouse.GetNumOwnedAuctions() do
        local a = C_AuctionHouse.GetOwnedAuctionInfo(i)
        if a and a.status == Enum.AuctionStatus.Active and (a.buyoutAmount or 0) > 0 then
            local entry
            for _, e in ipairs(list) do if same(e.key, a.itemKey) then entry = e end end
            if not entry then entry = { key = a.itemKey, link = a.itemLink, mine = {}, count = 0 } list[#list + 1] = entry end
            entry.mine[#entry.mine + 1] = { a.buyoutAmount, a.quantity }
            entry.count = entry.count + a.quantity
        end
    end
    if #list == 0 then local tell = check.tell check = nil tell("none") return end
    check.list, check.at = list, 0
    step()
end)
ns.On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function() if check and check.waiting then ask() end end)
ns.On("AUCTION_HOUSE_CLOSED", function() if check then local tell = check.tell check = nil tell("failed") end end)
-- Auctionator has a tab of its own for this: stay out of its way until the player switches.
function Prices.CanCheck() return C_AuctionHouse ~= nil and not hasAuctionator() end
function Prices.Undercuts(tell)
    if check or not Prices.CanCheck() then return end
    if scan and scan.only then cut("stopped") end
    if scan or not C_AuctionHouse.IsThrottledMessageSystemReady() then tell("busy") return end
    check = { tell = tell, under = {}, asked = 0, skipped = 0 }
    tell("start")
    local mine = check
    C_AuctionHouse.QueryOwnedAuctions({})
    C_Timer.After(SLOW, function() ns.Safe(function() if check == mine and not mine.list then check = nil tell("failed") end end) end)
end

-- Auctionator does it for those who have it, with the same button code as its own.
local listener
local function theirScan(tell)
    local A = Auctionator
    local whole = A.Config.Get(A.Config.Options.REPLICATE_SCAN)
    local worker = whole and A.State.FullScanFrameRef or not whole and A.State.IncrementalScanFrameRef
    if not worker then tell("busy") return end
    if whole and not worker:CanInitiate() then tell("wait", math.max(1, math.ceil(15 - (time() - (A.SavedState.TimeOfLastReplicateScan or 0)) / 60))) return end
    worker:InitiateScan()
end
-- Hears of every scan of Auctionator, also of those it starts itself.
function Prices.Listen(tell)
    if listener or not installed() then return end
    local ok = pcall(function()
        local A, all, says = Auctionator, {}, {}
        for _, kind in ipairs({ A.FullScan and A.FullScan.Events, A.IncrementalScan and A.IncrementalScan.Events }) do
            for name, word in pairs({ ScanStart = "start", ScanProgress = "progress", ScanComplete = "done", ScanFailed = "failed" }) do
                if kind[name] then all[#all + 1] = kind[name] says[kind[name]] = word end
            end
        end
        local ears = { ReceiveEvent = function(_, event, part) if ns.Get("ownPrices") then return end ns.Safe(tell, says[event], type(part) == "number" and part or nil) end }
        A.EventBus:Register(ears, all)
        listener = ears
    end)
    if ok and Auctionator.API.v1.RegisterForDBUpdate then pcall(Auctionator.API.v1.RegisterForDBUpdate, "PackRat", ns.Debounce(0.5, fresh)) end
end
function Prices.Scan(tell)
    if hasAuctionator() then
        if not pcall(theirScan, tell) then tell("busy") end
    elseif C_AuctionHouse then ownScan(tell) end
end
-- Just these items, by number, and nothing else: done(word) when the answers are in.
-- False when that can't be asked right now.
local live = {} -- id -> the cheapest seen just now, while the auction house is open
function Prices.Check(ids, done)
    if scan or check or not Prices.CanCheck() or not C_AuctionHouse.SearchForItemKeys or not C_AuctionHouse.IsThrottledMessageSystemReady() then return false end
    watch()
    local lots = {}
    for i, id in ipairs(ids) do
        local lot = math.ceil(i / AT_ONCE)
        lots[lot] = lots[lot] or {}
        table.insert(lots[lot], C_AuctionHouse.MakeItemKey(id))
    end
    local mine
    mine = { only = true, found = {}, n = 0, turn = 0, mine = lots, asked = true, tell = function(word)
        for key, price in pairs(mine.found) do live[key] = price end
        done(word)
    end }
    scan = mine
    hush(true)
    send()
    return true
end
-- What it costs to buy one: the price just seen, else the one on record.
function Prices.Buying(id)
    return live[id] or Prices.HasAuctions() and Prices.AuctionID(id) or nil
end
ns.On("AUCTION_HOUSE_CLOSED", function() live = {} end)

-- When the prices were last brought up to date, or nil.
function Prices.Scanned()
    if hasAuctionator() then
        local state = Auctionator.SavedState
        local a, b = state and state.TimeOfLastBrowseScan, state and state.TimeOfLastReplicateScan
        return a and b and math.max(a, b) or a or b
    end
    local mine = own()
    return mine and mine.time
end

local function auctionator(method, link)
    if not theirs() then return link and ns.db and ownPrice(method, link) or nil end
    local api = Auctionator.API.v1
    if not (api[method] and link) then return nil end
    local key = method .. link
    if asked[key] == nil then
        local ok, value = pcall(api[method], "PackRat", link)
        if not ok then return nil end -- not ready yet: ask again later
        asked[key] = tonumber(value) or false
    end
    return asked[key] or nil
end

function Prices.HasAuctions() return installed() or own() ~= nil end

-- One item's auction price, if it was seen in the last `days` days.
---------------------------------------------------------------- will it take it?
-- A price is no proof the auction house takes an item. What the game said last
-- time you were there counts; until then, holiday things and the like that no
-- vendor buys are left alone.
local REFUSED = { [21213] = true } -- Preserved Holly
local TRADED = { [3] = true, [6] = true, [7] = true, [9] = true } -- gems, ammo, materials and recipes may have no vendor price
local REFUSALS = 2 -- visits in a row
function Prices.Sellable(id)
    if not id then return true end
    if REFUSED[id] then return false end
    -- canAuction: true, or how often the game refused it. One no can be a passing thing, and
    -- someone else's auction of it, seen by Stash, proves it is traded.
    local said = ns.db.canAuction and ns.db.canAuction[id]
    if said == true then return true end
    local mine = not theirs() and own()
    local packed = mine and mine.list[id]
    if packed and (today() - packed) % DAYS <= ROUGH_DAYS then return true end
    if said == REFUSALS then return false end
    local item = Items.Info(id)
    -- Waylaid Crates, empty or full, are traded though no vendor buys them.
    if ns.Quests.IsCrate(id) or ns.Quests.IsFull(id) then return true end
    return not (item.price == 0 and not TRADED[item.class or -1])
end

-- Asks the game about everything in your bags. Only while the auction house is open.
local function askGame()
    if not (C_AuctionHouse and C_AuctionHouse.IsSellItemValid and ItemLocation) then return end
    local said, any = {}, false
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID and not info.isBound and not info.isLocked and info.quality ~= 0 then
                local ok, valid = pcall(C_AuctionHouse.IsSellItemValid, ItemLocation:CreateFromBagAndSlot(bag, slot), false)
                if ok and type(valid) == "boolean" then
                    said[info.itemID] = said[info.itemID] or valid
                    any = any or valid
                end
            end
        end
    end
    if not any then return end -- nothing at all taken: the game was not ready to say
    ns.db.canAuction = ns.db.canAuction or {}
    local changed = false
    for id, valid in pairs(said) do
        local class = Items.Info(id).class
        -- Worn or damaged gear is refused for now, not for good.
        if valid or (class ~= 2 and class ~= 4) then
            local before = ns.db.canAuction[id]
            -- What it took once, it takes.
            local now = (valid or before == true) and true or math.min((tonumber(before) or 0) + 1, REFUSALS)
            if before ~= now then changed = true end
            ns.db.canAuction[id] = now
        end
    end
    if changed then ns.Fire("PACKRAT_STORAGE") end
end
ns.On("AUCTION_HOUSE_SHOW", function() C_Timer.After(0.6, function() ns.Safe(askGame) end) end)

function Prices.Auction(link, days)
    if not Prices.Sellable(tonumber(tostring(link):match("item:(%d+)"))) then return nil end
    local price = auctionator("GetAuctionPriceByItemLink", link)
    local age = price and auctionator("GetAuctionAgeByItemLink", link)
    if price and price > 0 and age and age <= (days or FRESH_DAYS) then return price end
end

-- Nobody had one listed when the whole auction house was last read, this week: when that was.
-- nil when there is a price, or when it is not known.
function Prices.Missing(link)
    if not link or Prices.Auction(link) or not Prices.Sellable(tonumber(tostring(link):match("item:(%d+)"))) then return nil end
    local mine, when = not theirs() and own() or nil, nil
    if mine then when = mine.full or mine.count and mine.time else when = theirs() and Prices.Scanned() end
    return when and time() - when <= ROUGH_DAYS * DAY and when or nil
end
-- The cheapest of the other versions of it ("of the Bear", "of the Owl"), and how many versions have a price.
function Prices.Versions(link)
    local mine, id = not theirs() and own() or nil, tonumber(tostring(link):match("item:(%d+)"))
    if not mine or not id then return nil end
    if not versions then
        versions = {}
        for key, packed in pairs(mine.list) do
            local base = type(key) == "string" and tonumber(key:match("^(%d+):"))
            if base and (today() - packed) % DAYS <= ROUGH_DAYS then
                local v, price = versions[base], math.floor(packed / DAYS)
                if v then v[1], v[2] = math.min(v[1], price), v[2] + 1 else versions[base] = { price, 1 } end
            end
        end
    end
    local v = versions[id]
    if v then return v[1], v[2] end
end
-- So many listed already that yours may not sell: how many; else nil.
function Prices.Crowd(link, count)
    local mine, key = not theirs() and own() or nil, keyOf(link or 0)
    local many, packed = mine and mine.many and mine.many[key or 0], mine and mine.list[key or 0]
    if not many or not packed or (today() - packed) % DAYS > 2 then return nil end
    local stack = Items.Info(tonumber(tostring(key):match("^(%d+)")) or 0).stack or 1
    local each = math.floor(packed / DAYS)
    if stack <= 1 then return many end
    if each <= 2 and many >= stack * 20 or many >= stack * 100 and many >= 10 * (count or 1) then return many end
end

-- The same by item number, for things you do not have in front of you.
function Prices.AuctionID(id, days)
    if not Prices.Sellable(id) then return nil end
    local price, age = auctionator("GetAuctionPriceByItemID", id), auctionator("GetAuctionAgeByItemID", id)
    if price and price > 0 and (not age or age <= (days or FRESH_DAYS)) then return price end
end

-- The worth of one item for ranking. Bound and gray items only sell to vendors.
function Prices.Each(id, link, quality, bound)
    local vendor = Items.Info(id).price or 0
    if ns.Get("auctionPrices") and quality ~= 0 and not bound then
        return math.max(vendor, Prices.Auction(link) or 0)
    end
    return vendor
end

-- A faction auction house keeps 5% of a sale. The deposit for a day is 60% of
-- what a vendor pays, and is lost when nothing sells.
local CUT, DEPOSIT = 0.05, 0.6

-- Is it worth the walk, and the deposit if nobody buys it? gain: over what a vendor pays.
function Prices.BeatsVendor(gain, vendor) return gain >= ns.Get("auctionGain") and gain > vendor * DEPOSIT end
function Prices.Deposit(vendor) return math.floor(vendor * DEPOSIT) end

-- For a stack worth auctioning: what it brings after the cut, what a vendor
-- pays, and how many days old the price is. The extra must be worth the
-- trouble, and must cover the deposit if it has to be put up a second time.
function Prices.WorthAuction(info)
    if not ns.Get("auctionHint") or info.isBound or info.quality == 0 then return nil end
    local item = Items.Info(info.itemID)
    if not item.price or item.bind == BIND_QUEST then return nil end
    local each = Prices.Auction(info.hyperlink)
    if not each then return nil end
    local count = info.stackCount or 1
    local brings, vendor = math.floor(each * count * (1 - CUT)), item.price * count
    -- Small stacks count together with the rest of it in your bags.
    local all = math.max(count, (ns.Storage.Mine(info.itemID)))
    local gain = brings - vendor
    if not Prices.BeatsVendor(gain / count * all, vendor / count * all) then return nil end
    return brings, vendor, auctionator("GetAuctionAgeByItemLink", info.hyperlink) or 0
end

function Prices.AfterCut(copper) return math.floor(copper * (1 - CUT)) end

-- True when a vendor pays about as much as the auction house.
function Prices.VendorIsFine(info)
    if not ns.Get("vendorHint") or info.isBound or info.quality == 0 then return false end
    local vendor = Items.Info(info.itemID).price
    if not vendor or vendor <= 0 then return false end
    local auction = Prices.Auction(info.hyperlink)
    return auction ~= nil and auction <= vendor * (1 + ns.Get("vendorMargin") / 100)
end

function Prices.CanDisenchant()
    local check = C_SpellBook and C_SpellBook.ContainsAnyDisenchantSpell
    return check and check() or false
end
-- Auctionator's own idea of the materials, for what Pack Rat has no numbers for.
function Prices.AuctionatorDisenchant(link)
    local worth = auctionator("GetDisenchantPriceByItemLink", link)
    return worth and worth > 0 and worth or nil
end

-- True for gear worth clearly more as enchanting materials, when one of your
-- characters can do it. Second: all the amounts.
function Prices.Disenchant(info, inSet)
    if not ns.Get("disenchantHint") or inSet or Items.IsKept(info.itemID) then return false end
    local quality = info.quality or 0
    if quality < 2 or quality > 4 then return false end
    local item = Items.Info(info.itemID)
    if item.class ~= WEAPON and item.class ~= ARMOR or not item.price then return false end
    local best = ns.Enchant.Best(info.itemID, info.hyperlink, quality, info.isBound)
    return best ~= nil and best.best == "disenchant", best
end
