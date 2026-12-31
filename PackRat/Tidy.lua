-- Sorts the bags, leaving locked slots alone, and the bank. Quest items go
-- together at the front.
local _, ns = ...
local Items = ns.Items
local Tidy = {}
ns.Tidy = Tidy

-- A few moves at a time, never faster than PER_SECOND: the server disconnects
-- a player who sends it too much at once.
local AT_ONCE, STEP, GIVE_UP = 6, 0.1, 6 -- moves on their way, seconds, seconds without any change
local PER_SECOND, MOST, LONGEST = 14, 400, 90 -- moves in any second, moves and seconds in one sort
local SETTLE = 2 -- seconds until a move that shows no effect is tried again
local SPARE = 3 -- moves that may wait up for the next step, so the pace stays even

local function locks()
    local char = ns.Storage.Char()
    if not char then return {} end
    char.locked = char.locked or {}
    return char.locked
end
function Tidy.IsLocked(bag, slot) return locks()[bag .. ":" .. slot] == true end
function Tidy.ToggleLock(bag, slot)
    local key = bag .. ":" .. slot
    locks()[key] = not locks()[key] or nil
    ns.Fire("PACKRAT_LOCKS")
end
function Tidy.SetLock(bag, slot, on)
    locks()[bag .. ":" .. slot] = on or nil
    ns.Fire("PACKRAT_LOCKS")
end
-- Locked slots that exist in the bags worn now.
function Tidy.CountLocks()
    local n = 0
    for key in pairs(locks()) do
        local bag, slot = key:match("^(%-?%d+):(%d+)$")
        if bag and tonumber(slot) <= Items.Slots(tonumber(bag)) then n = n + 1 end
    end
    return n
end
function Tidy.ClearLocks()
    for key in pairs(locks()) do locks()[key] = nil end
    ns.Fire("PACKRAT_LOCKS")
end

-- Bags the player told the game to leave out of sorting.
local function ignored(bag)
    if bag == 0 then
        return C_Container.GetBackpackAutosortDisabled and C_Container.GetBackpackAutosortDisabled() or false
    end
    local flag = Enum.BagSlotFlags and Enum.BagSlotFlags.DisableAutoSort
    return flag and C_Container.GetBagSlotFlag and C_Container.GetBagSlotFlag(bag, flag) or false
end

-- The same for the bags in the bank.
local function ignoredInBank(bag)
    local flag, kind = Enum.BagSlotFlags and Enum.BagSlotFlags.DisableAutoSort, Enum.BankType and Enum.BankType.Character
    if not (flag and kind and C_Bank and C_Bank.FetchPurchasedBankTabData) then return false end
    for _, tab in ipairs(C_Bank.FetchPurchasedBankTabData(kind) or {}) do
        if tab.ID == bag then return bit.band(tab.depositFlags or 0, flag) ~= 0 end
    end
    return false
end

-- What the game marks as a quest item, and what a quest in your log asks for.
local QUEST = 12
-- 2: a quest that is ready to turn in, those come first; 1: any other quest item.
-- Second: which quest it is, 0 when unknown.
local function forQuest(bag, slot, id)
    local info = C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemQuestInfo(bag, slot)
    local group = ns.Quests.Group(id) or info and info.questID or 0
    if ns.Quests.Progress(id) == "ready" then return 2, group end
    return (info and (info.isQuestItem or info.questID) or Items.Info(id).class == QUEST or ns.Quests.InLog(id)) and 1 or false, group
end

-- Crafting materials, for the end of the bank. Explosives and gadgets are not.
local REAGENT_CLASS, GEM_CLASS, TRADE_CLASS, EXPLOSIVES, DEVICES = 5, 3, 7, 2, 3
function Tidy.IsReagent(id)
    local item = Items.Info(id)
    if item.class == TRADE_CLASS then return item.subclass ~= EXPLOSIVES and item.subclass ~= DEVICES end
    return item.class == REAGENT_CLASS or item.class == GEM_CLASS
end

-- The slots of moves on their way, { [slot] = { id, count, time } }: what was in them.
-- The game locks items, but an empty slot does not tell that something is coming.
local sent = {}
local function onItsWay(key, id, count)
    local was = sent[key]
    if not was then return false end
    if was[1] ~= id or was[2] ~= count or GetTime() - was[3] > SETTLE then sent[key] = nil return false end
    return true
end

-- What a bag takes when it is not for everything: the reagent bag, quivers and
-- ammo pouches, herb bags, soul bags and the like. nil: nothing we know of.
local QUIVER, PROJECTILE, CONTAINER = 11, 6, 1
local function takes(bag)
    if bag == Enum.BagIndex.ReagentBag then return function(_, item) return item.reagent == true end end
    local _, family = C_Container.GetContainerNumFreeSlots(bag)
    local fine, slot
    if C_Container.ContainerIDToInventoryID then fine, slot = pcall(C_Container.ContainerIDToInventoryID, bag) end
    local worn = fine and slot and GetInventoryItemID("player", slot)
    local holder = worn and Items.Info(worn)
    -- Arrows go in quivers, bullets in ammo pouches: the two share their numbers.
    if holder and holder.class == QUIVER then
        return function(_, item) return item.class == PROJECTILE and item.subclass == holder.subclass end
    end
    if not C_Item.GetItemFamily then return nil end
    -- A special bag the game reports as ordinary says itself what it holds.
    if (family or 0) == 0 and holder and holder.class == CONTAINER and (holder.subclass or 0) ~= 0 then
        family = C_Item.GetItemFamily(worn)
    end
    if (family or 0) == 0 then return nil end
    return function(id, item)
        if item.class == CONTAINER or item.class == QUIVER then return false end -- a bag says what it holds itself
        return bit.band(C_Item.GetItemFamily(id) or 0, family) ~= 0
    end
end

-- Slots that may be sorted, in order. Second: how many of them are still moving.
-- Third: the bags that only take some things, each with its own slots.
-- Whether an item is for a quest, asked once for each sort, not on every step.
local questOf, groupOf = {}, {}
local function read(bank)
    local slots, special, quest, group, place, busy = {}, {}, questOf, groupOf, 0, 0
    local together = ns.Get("sortQuests")
    for _, bag in ipairs(bank and Items.BankContainers() or Items.BagContainers()) do
        local skip = bank and ignoredInBank or ignored
        local size = Items.Slots(bag)
        local general = size > 0 and Items.IsGeneral(bag)
        local only = size > 0 and not general and takes(bag) or nil
        if not (general or only) or skip(bag) then place = place + size
        else
            local into = slots
            if only then
                into = {}
                special[#special + 1] = { takes = only, slots = into }
            end
            for slot = 1, size do
                place = place + 1 -- counted through the whole bank, for its pages
                local info = C_Container.GetContainerItemInfo(bag, slot)
                local id = info and info.itemID
                local waiting = onItsWay(bag .. ":" .. slot, id, info and info.stackCount or 0)
                local moving = waiting or info and info.isLocked or false
                if moving then busy = busy + 1 end
                if id and together and quest[id] == nil then quest[id], group[id] = forQuest(bag, slot, id) end
                if bank or not Tidy.IsLocked(bag, slot) then
                    into[#into + 1] = { bag = bag, slot = slot, id = id, quest = id and quest[id] or false, group = id and group[id] or 0, place = place, moving = moving,
                        last = bank and into == slots and id and not quest[id] and ns.Get("sortReagents") and Tidy.IsReagent(id) or false,
                        count = info and info.stackCount or 0, quality = info and info.quality }
                end
            end
        end
    end
    return slots, busy, special
end

-- Hearthstone first, then quest items. Then best quality first by kind and name, or the other
-- way round: cheapest first.
local HEARTHSTONE = 6948
local function order(a, b)
    if a.id == b.id then return false end
    if a.id == HEARTHSTONE or b.id == HEARTHSTONE then return a.id == HEARTHSTONE end
    local m, n = a.quest and (a.quest == true and 1 or a.quest) or 0, b.quest and (b.quest == true and 1 or b.quest) or 0
    if m ~= n then return m > n end
    -- One quest's things side by side, those of no known quest after them.
    if m > 0 then
        local g, h = a.group or 0, b.group or 0
        if g ~= h then
            if g == 0 or h == 0 then return h == 0 end
            return g < h
        end
    end
    local x, y = Items.Info(a.id), Items.Info(b.id)
    local qx, qy = a.quality or 1, b.quality or 1
    if ns.Get("sortCheapFirst") then
        if qx ~= qy then return qx < qy end
        if (x.price or 0) ~= (y.price or 0) then return (x.price or 0) < (y.price or 0) end
    end
    if qx ~= qy then return qx > qy end
    if (x.class or 99) ~= (y.class or 99) then return (x.class or 99) < (y.class or 99) end
    if (x.subclass or 99) ~= (y.subclass or 99) then return (x.subclass or 99) < (y.subclass or 99) end
    if (x.name or "") ~= (y.name or "") then return (x.name or "") < (y.name or "") end
    return a.id < b.id
end

-- Which item belongs in which slot: { [index] = entry }. Reagents fill the last
-- bags, and as many bags before them as they need; the rest starts at the front.
-- pageSize: how many slots the bank window shows at once.
local function layout(slots, pageSize)
    local front, back, target = {}, {}, {}
    for _, s in ipairs(slots) do
        if s.id then table.insert(s.last and back or front, s) end
    end
    table.sort(front, order)
    table.sort(back, order)
    for i, s in ipairs(front) do target[i] = s end
    if #back > 0 then
        local start = #slots
        while start > 1 and (#slots - start + 1 < #back or slots[start - 1].bag == slots[start].bag) do start = start - 1 end
        -- On the last page alone, when they fit there.
        local lastPage = pageSize and slots[#slots].place and math.floor((slots[#slots].place - 1) / pageSize) * pageSize
        if lastPage and lastPage > 0 then
            for i = start, #slots do
                if slots[i].place > lastPage then
                    if #slots - i + 1 >= #back then start = i end
                    break
                end
            end
        end
        start = math.max(start, #front + 1) -- a full bank has no room for a gap
        for i, s in ipairs(back) do target[start + i - 1] = s end
    end
    return target
end
Tidy.Layout = layout

-- What belongs in a bag of its own goes there: onto a stack of the same, else
-- into a free slot. Quest items stay up front. tries: moves the game turned down.
local function stash(slots, special, limit, tries)
    local moves, used = {}, {}
    for _, s in ipairs(slots) do
        local item = s.id and not s.moving and not s.quest and Items.Info(s.id)
        local key = item and s.bag .. ":" .. s.slot .. ":" .. s.id .. "x" .. s.count
        if item and (tries[key] or 0) < 2 then
            for _, group in ipairs(special) do
                if group.takes(s.id, item) then
                    local to
                    for _, d in ipairs(group.slots) do
                        if not used[d] and not d.moving then
                            if d.id == s.id and d.count < (item.stack or 1) then to = d break end
                            if not d.id and not to then to = d end
                        end
                    end
                    if to then
                        used[to] = true
                        tries[key] = (tries[key] or 0) + 1
                        moves[#moves + 1] = { s, to }
                        break
                    end
                end
            end
            if #moves >= limit then break end
        end
    end
    return moves
end

-- Herbs and reagents a quest asks for come out of their own bag, to lie with
-- that quest's other things. Without a free slot they stay where they are.
local function pull(slots, special, moves, limit)
    local used = {}
    for _, group in ipairs(special) do
        for _, s in ipairs(group.slots) do
            if #moves >= limit then return end
            if s.id and s.quest and not s.moving then
                local to
                for _, d in ipairs(slots) do
                    if not used[d] and not d.moving then
                        if d.id == s.id and d.count < (Items.Info(s.id).stack or 1) then to = d break end
                        if not d.id and not to then to = d end
                    end
                end
                if to then
                    used[to] = true
                    moves[#moves + 1] = { s, to }
                end
            end
        end
    end
end

-- Unfinished stacks of the same item, put together.
local function fill(slots, moves, limit)
    local partial = {}
    for _, s in ipairs(slots) do
        local stack = s.id and Items.Info(s.id).stack
        if stack and s.count < stack and not s.moving then
            local other = partial[s.id]
            if other then
                moves[#moves + 1] = { s, other }
                partial[s.id] = nil
            else
                partial[s.id] = s
            end
            if #moves >= limit then return end
        end
    end
end

-- Puts things in order. Only the item matters, so two stacks of the same item
-- are never swapped.
local function arrange(slots, moves, limit, pageSize)
    if #moves >= limit then return end
    local want, now, used = layout(slots, pageSize), {}, {}
    for i, s in ipairs(slots) do
        now[i] = s.id
        if s.moving then used[i] = true end
    end
    for i = 1, #slots do
        local id = want[i] and want[i].id
        if id and now[i] ~= id and not used[i] then
            -- One that is not in its own place yet; best, one whose place wants
            -- what lies here, so that one move puts two things right.
            local from
            for j = #slots, 1, -1 do
                if now[j] == id and not used[j] and not (want[j] and want[j].id == id) then
                    from = from or j
                    if want[j] and want[j].id == now[i] then from = j break end
                end
            end
            if from then
                moves[#moves + 1] = { slots[from], slots[i] }
                now[i], now[from] = now[from], now[i]
                used[i], used[from] = true, true
            end
            if #moves >= limit then break end
        end
    end
end

-- The next moves as { from, to } pairs that do not touch the same slot twice, nor
-- one that is still moving. Second: true when the next ones have to wait for these.
function Tidy.Plan(slots, limit, pageSize, special, tries)
    special = special or {}
    local moves = stash(slots, special, limit, tries or {})
    if #moves > 0 then return moves, true end
    pull(slots, special, moves, limit)
    if #moves > 0 then return moves, true end
    -- Then fill up unfinished stacks.
    fill(slots, moves, limit)
    for _, group in ipairs(special) do fill(group.slots, moves, limit) end
    if #moves > 0 then return moves, true end
    arrange(slots, moves, limit, pageSize)
    for _, group in ipairs(special) do arrange(group.slots, moves, limit) end
    return moves
end

local running
local recent = {} -- when the last moves were sent; kept between sorts, so clicking again is no faster
function Tidy.Stop(message)
    if running then
        running:Cancel()
        running = nil
        ns.Hold(false) -- now everything else may look at the bags again
        ns.Fire("PACKRAT_SORTING", false)
    end
    if message then ns.Print(message) end
end

-- own: always with our own order, even where the game's sort would do.
function Tidy.Start(own, bank)
    if running then Tidy.Stop("stopped sorting.") return end
    if InCombatLockdown() then ns.Print("sorting works after combat.") return end
    if GetCursorInfo() or SpellIsTargeting and SpellIsTargeting() then
        ns.Print("put down what is on your cursor first.")
        return
    end
    if bank and not ns.Storage.bankOpen then ns.Print("open your bank first.") return end
    -- Nothing locked and no order of our own chosen: the game's sort is faster.
    if not own and not bank and not ns.Get("sortQuests") and Tidy.CountLocks() == 0 and not ns.Get("sortCheapFirst") and C_Container.SortBags then
        C_Container.SortBags()
        return
    end
    sent, questOf, groupOf = {}, {}, {}
    -- Already in order: say so and leave the marks alone, or they blink for nothing.
    local slots, busy, special = read(bank)
    local panel = bank and BankFrame and BankFrame.BankPanel
    local pageSize = panel and panel.GetMaximumTotalSlotsPerPage and panel:GetMaximumTotalSlotsPerPage()
    if busy == 0 and #Tidy.Plan(slots, 1, pageSize, special, {}) == 0 then
        ns.Print(bank and "bank sorted." or "bags sorted.")
        return
    end
    local last, changedAt = nil, GetTime()
    local tries, moved, startedAt = {}, 0, GetTime()
    -- An even pace: a little allowance every step, instead of a burst and then a wait.
    local credit, creditAt = SPARE, GetTime()
    local function step()
        if bank and not ns.Storage.bankOpen then Tidy.Stop("stopped sorting: the bank is closed.") return end
        if InCombatLockdown() then Tidy.Stop("stopped sorting: combat started.") return end
        if GetCursorInfo() or SpellIsTargeting and SpellIsTargeting() then
            Tidy.Stop("stopped sorting: you picked something up.")
            return
        end
        local slots, busy, special = read(bank)
        local parts = {}
        for i, s in ipairs(slots) do parts[i] = (s.id or 0) .. "x" .. s.count end
        for _, group in ipairs(special) do
            for _, s in ipairs(group.slots) do parts[#parts + 1] = (s.id or 0) .. "x" .. s.count end
        end
        local signature = table.concat(parts, ",")
        if signature ~= last then last, changedAt = signature, GetTime()
        elseif GetTime() - changedAt > GIVE_UP then Tidy.Stop("stopped sorting: the game is not moving items.") return end
        -- Items that keep changing places would otherwise be moved for ever.
        if moved >= MOST or GetTime() - startedAt > LONGEST then Tidy.Stop("stopped sorting: it was taking too long.") return end
        while recent[1] and GetTime() - recent[1] >= 1 do table.remove(recent, 1) end
        local now = GetTime()
        credit, creditAt = math.min(SPARE, credit + (now - creditAt) * PER_SECOND), now
        -- Moves still on their way are left out of the plan, so new ones need not wait for them.
        local room = math.min(AT_ONCE - math.floor(busy / 2), PER_SECOND - #recent, math.floor(credit))
        if room <= 0 then return end
        local panel = bank and BankFrame and BankFrame.BankPanel
        local moves = Tidy.Plan(slots, room, panel and panel.GetMaximumTotalSlotsPerPage and panel:GetMaximumTotalSlotsPerPage(), special, tries)
        if #moves == 0 then
            if busy == 0 then Tidy.Stop(bank and "bank sorted." or "bags sorted.") end
            return
        end
        for i, move in ipairs(moves) do
            if i > room then break end
            credit = credit - 1
            moved = moved + 1
            recent[#recent + 1] = GetTime()
            for _, s in ipairs(move) do sent[s.bag .. ":" .. s.slot] = { s.id, s.count, GetTime() } end
            C_Container.PickupContainerItem(move[1].bag, move[1].slot)
            C_Container.PickupContainerItem(move[2].bag, move[2].slot)
            if GetCursorInfo() then ClearCursor() end
        end
    end
    ns.Hold(true)
    ns.Fire("PACKRAT_SORTING", true)
    running = C_Timer.NewTicker(STEP, function()
        if not ns.Safe(step) then Tidy.Stop() end
    end)
    if not ns.Safe(step) then Tidy.Stop() end -- the first moves at once
end

ns.Command("sort", "sort your bags around locked slots (again to stop)", function() Tidy.Start() end)
ns.Command("sortbank", "sort your bank while it is open (again to stop)", function() Tidy.Start(nil, true) end)
function Tidy.Running() return running ~= nil end
