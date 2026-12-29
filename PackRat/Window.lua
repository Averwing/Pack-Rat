-- The main window: bags and bank of any character, past loot rolls, and a list
-- of all characters beside it.
local ADDON, ns = ...
local Items, Storage, W = ns.Items, ns.Storage, ns.W
local SIZE, GAP, HEAD = 37, 4, 20
local LIST_ROWS, LIST_HEIGHT = 10, 38
local STALE = 14 * 86400
local EVERYONE = "everyone"

local frame, content, search, who, info, note, tidy, slotRow, roster, scroll, pet
local tabs, icons, lines, heads, slotIcons = {}, {}, {}, {}, {}
local view, character, lit = "bank", nil, nil -- lit: the only item left bright
local reveal, litY -- the next drawing starts at the top, or at the lit item

local function mine() return character == Storage.Me() end

-- A character's page has their bags and their bank. Your own bags are a key
-- press away, so your own page is only the bank.
local function withBags(id)
    if id ~= Storage.Me() or ns.Get("ownBags") then return true end
    return lit ~= nil and (Storage.Mine(lit)) > 0 -- finding your own item shows where it is
end

local function nameOf(item)
    return (Items.Info(item.id).name or item.link and item.link:match("%[(.-)%]") or ""):lower()
end
local function matches(item, text)
    if lit then return item.id == lit end
    return text == "" or nameOf(item):find(text, 1, true) ~= nil
end

local function pooled(pool, i, make)
    pool[i] = pool[i] or make()
    pool[i]:ClearAllPoints()
    pool[i]:Show()
    return pool[i]
end

---------------------------------------------------------------- slots
local function iconEnter(b)
    if b.item then W.Tooltip(b, b.item.link, b.item.id) GameTooltip:Show() end
end

local function makeIcon()
    local b = W.Icon(content, SIZE)
    b.hue = W.Hue(b, "ARTWORK")
    b.lock = b:CreateTexture(nil, "OVERLAY")
    b.lock:SetSize(8, 8)
    b.lock:SetPoint("BOTTOMLEFT", 2, 2)
    b.lock:SetColorTexture(0.95, 0.25, 0.2)
    b:SetScript("OnEnter", function(self) ns.Safe(iconEnter, self) end)
    b:SetScript("OnClick", function(self) if self.item then W.TryLink(self.item.link) end end)
    return b
end

-- What Stash spotted for you in the guild bank glows. place: "guild" or nil.
local function glow(b, item, place)
    local on = item and place and ns.Spotted and ns.Spotted.Is(item.id, place) and true or false
    if on and not b.glow then b.glow = W.Glow(b) end
    if b.glow then b.glow:SetShown(on) end
end

-- stored: in a bank, or in a bag that only takes some things.
-- own: it is yours, so it gets the marks your bags have.
local function fill(b, item, stored, own, bag, slot)
    if ns.BagFrames and ns.BagFrames.MarkWindow then ns.BagFrames.MarkWindow(b, own and item or nil, bag, slot) end
    if item then b:SetItem(Items.Info(item.id).icon, item.count, item.quality) else b:SetItem(nil) end
    glow(b) -- only the guild bank page glows
    b.hue:Set(item and (stored and ns.Quests.StoredKind or ns.Quests.Kind)(item.id) or nil)
end

-- The kind of a bag that only takes some things ("Quiver", "Soul Bag"), in the
-- game's own words; nil for an ordinary bag.
local CONTAINER, QUIVER = 1, 11
local NAMES = { [CONTAINER] = { "Soul Bag", "Herb Bag", "Enchanting Bag", "Engineering Bag", "Gem Bag", "Mining Bag",
    "Leatherworking Bag", "Inscription Bag" }, [QUIVER] = { [2] = "Quiver", [3] = "Ammo Pouch" } }
local function specialName(place, id)
    for _, slot in ipairs(place.slots or {}) do
        local bagID = slot.container == id and slot.link and Items.IDFromLink(slot.link)
        local item = bagID and Items.Info(bagID)
        if item and (item.class == QUIVER or item.class == CONTAINER and (item.subclass or 0) > 0) then
            return C_Item.GetItemSubClassInfo and C_Item.GetItemSubClassInfo(item.class, item.subclass)
                or NAMES[item.class][item.subclass] or item.name
        end
    end
    return id == Enum.BagIndex.ReagentBag and "Reagent Bag" or nil
end

-- kind: "bags" or "bank". y, used, headed: how far the page is filled already.
local function drawPlace(place, kind, text, columns, y, used, headed)
    local function head(words)
        headed = headed + 1
        local label = pooled(heads, headed, function() return W.Sized(W.Text(content, "label")) end)
        label:SetPoint("TOPLEFT", 0, -y - 2)
        label:SetText(words)
    end
    if not place then
        head(kind == "bags" and "Bags   |cffff9933not seen yet. Log in once with this character.|r"
            or "Bank   |cffff9933not seen yet. Visit a banker once with this character.|r")
        return y + HEAD + 8, used, headed
    end
    -- All ordinary bags are one big bag, like the game shows them. Quivers, soul
    -- bags and the like only take one kind of thing, so they stand on their own.
    local main, special = { size = 0, used = 0, name = kind == "bank" and "Bank" or "Bags" }, {}
    for _, bag in ipairs(place.list) do
        local name = specialName(place, bag.id)
        local part = main
        if name then
            part = { size = 0, used = 0, name = name }
            special[#special + 1] = part
        end
        part[#part + 1] = bag
        part.size, part.used = part.size + bag.size, part.used + bag.used
    end
    table.insert(special, 1, main)
    for _, part in ipairs(special) do
        head(("%s   %d / %d"):format(part.name, part.used, part.size))
        local n = 0
        for _, bag in ipairs(part) do
            for slot = 1, bag.size do
                local item = bag.items[slot]
                used, n = used + 1, n + 1
                local b = pooled(icons, used, makeIcon)
                b.item, b.bag = item, bag.id
                local top = y + HEAD + math.floor((n - 1) / columns) * (SIZE + GAP)
                b:SetPoint("TOPLEFT", (n - 1) % columns * (SIZE + GAP), -top)
                fill(b, item, kind == "bank" or part ~= main, mine(), bag.id, slot)
                if lit and item and item.id == lit then litY = litY or top - HEAD end
                b.dim = not ((text == "" and not lit) or item and matches(item, text))
                b:SetAlpha(b.dim and 0.2 or 1)
                b.lock:SetShown(kind == "bags" and mine() and ns.Tidy.IsLocked(bag.id, slot))
            end
        end
        y = y + HEAD + math.ceil(n / columns) * (SIZE + GAP) + 4
    end
    return y, used, headed
end

-- The banks of all characters under each other, without empty slots.
local function drawEveryone(text, columns)
    local used, y, gold, seen = 0, 0, 0, 0
    for n, id in ipairs(Storage.Characters()) do
        local char = Storage.Char(id)
        local place = char.bank
        gold = gold + (char.money or 0)
        local head = pooled(heads, n, function() return W.Sized(W.Text(content, "label")) end)
        head:SetPoint("TOPLEFT", 0, -y - 2)
        local count = 0
        if place then
            seen = seen + 1
            for _, bag in ipairs(place.list) do
                for slot = 1, bag.size do
                    local item = bag.items[slot]
                    if item and matches(item, text) then
                        used, count = used + 1, count + 1
                        local b = pooled(icons, used, makeIcon)
                        b.item, b.bag, b.dim = item, nil, false
                        b:SetPoint("TOPLEFT", (count - 1) % columns * (SIZE + GAP),
                            -y - HEAD - math.floor((count - 1) / columns) * (SIZE + GAP))
                        fill(b, item, true, id == Storage.Me(), bag.id, slot)
                        b:SetAlpha(1)
                        b.lock:Hide()
                    end
                end
            end
        end
        head:SetText(Storage.ColoredName(id) .. "   " .. (place and ("%d / %d used   |cff888888last checked %s|r"):format(place.used,
            place.size, Storage.When(place.time)) or "|cffff9933not seen yet|r"))
        y = y + HEAD + math.ceil(count / columns) * (SIZE + GAP) + 8
    end
    info:SetText(("%d %s   %s"):format(seen, seen == 1 and "bank" or "banks", Items.Money(gold)))
    return y
end

-- How far the guild's gold is on the way to the next bank tab, like the game's
-- experience bar: a trough in 20 parts that fills up.
local goalBar
local PARTS = 20
local function drawGoal(have, cost)
    if not goalBar then
        goalBar = CreateFrame("Frame", nil, frame)
        goalBar:SetPoint("BOTTOMLEFT", 13, 7)
        goalBar:SetHeight(20)
        goalBar:EnableMouse(true)
        local function flat(layer, sub, inset, r, g, b, a)
            local t = goalBar:CreateTexture(nil, layer, nil, sub)
            t:SetPoint("TOPLEFT", inset, -inset)
            t:SetPoint("BOTTOMRIGHT", -inset, inset)
            t:SetColorTexture(r, g, b, a)
        end
        flat("BACKGROUND", 1, 0, 0.62, 0.47, 0.24, 0.95) -- the edge
        flat("BACKGROUND", 2, 1, 0.05, 0.03, 0.02, 1)    -- the trough
        goalBar.fill = goalBar:CreateTexture(nil, "BORDER")
        goalBar.fill:SetPoint("BOTTOMLEFT", 1, 1)
        goalBar.shine = goalBar:CreateTexture(nil, "ARTWORK")
        goalBar.shine:SetPoint("TOPLEFT", goalBar.fill, "TOPLEFT")
        goalBar.shine:SetPoint("BOTTOMRIGHT", goalBar.fill, "RIGHT", 0, 1)
        goalBar.shine:SetColorTexture(1, 1, 1, 0.1)
        goalBar.ticks = {}
        for i = 1, PARTS - 1 do
            goalBar.ticks[i] = goalBar:CreateTexture(nil, "ARTWORK", nil, 1)
            goalBar.ticks[i]:SetSize(1, 18)
            goalBar.ticks[i]:SetColorTexture(0, 0, 0, 0.45)
        end
        goalBar.text = goalBar:CreateFontString(nil, "OVERLAY")
        goalBar.text:SetFont(STANDARD_TEXT_FONT, 13, "OUTLINE")
        goalBar.text:SetTextColor(1, 1, 1)
        goalBar.text:SetPoint("CENTER", 0, 0)
        goalBar:SetScript("OnEnter", function(self)
            local short = self.cost - self.have
            W.Hint(self, "Goal to next guild bank tab", "Guild gold: " .. Items.Money(self.have), "The next tab costs: " .. Items.Money(self.cost),
                short > 0 and "Still needed: " .. Items.Money(short) or "Enough! The guild leader can buy it.")
        end)
        goalBar:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    -- Up to the acorn and the pile of gold in the corner.
    local width = frame:GetWidth() - 13 - 206
    local part = math.min(1, math.max(0, have / cost))
    goalBar.have, goalBar.cost = have, cost
    goalBar:SetWidth(width)
    goalBar.fill:SetShown(part > 0)
    goalBar.shine:SetShown(part > 0)
    goalBar.fill:SetSize(math.max(1, (width - 2) * part), 18)
    if part < 1 then goalBar.fill:SetColorTexture(0.4, 0.13, 0.52) else goalBar.fill:SetColorTexture(0.1, 0.4, 0.12) end
    local Gold = ns.GuildTools.Gold
    goalBar.text:SetText(part < 1 and ("Next tab: %s / %s  (%d%%)"):format(Gold(have), Gold(cost), math.floor(part * 100)) or "Next tab: " .. Gold(cost) .. " reached!")
    -- No lines behind the words.
    local clear = goalBar.text:GetStringWidth() / 2 + 6
    for i, tick in ipairs(goalBar.ticks) do
        local x = 1 + (width - 2) * i / PARTS
        tick:ClearAllPoints()
        tick:SetPoint("LEFT", goalBar, "LEFT", x, 0)
        tick:SetShown(math.abs(x - width / 2) > clear)
    end
    goalBar:Show()
end

-- The guild bank, tab by tab, without empty slots. Returns nil when unknown.
local function drawGuild(text, columns)
    local record = ns.Guild.Record()
    local used, y, headed = 0, 0, 0
    for n = 1, 8 do
        local tab = record and record.tabs[n]
        if tab and ns.Guild.MayView(n) then
            headed = headed + 1
            local label = pooled(heads, headed, function() return W.Sized(W.Text(content, "label")) end)
            label:SetPoint("TOPLEFT", 0, -y - 2)
            label:SetText(("%s   %d / 98   |cff888888last updated by %s|r"):format(tab.name ~= "" and tab.name or "Tab " .. n, tab.used,
                tab.by or "?"))
            local count = 0
            for slot = 1, 98 do
                local item = tab.items[slot]
                if item and matches(item, text) then
                    used, count = used + 1, count + 1
                    local b = pooled(icons, used, makeIcon)
                    b.item, b.bag, b.dim = item, nil, false
                    b:SetPoint("TOPLEFT", (count - 1) % columns * (SIZE + GAP), -y - HEAD - math.floor((count - 1) / columns) * (SIZE + GAP))
                    fill(b, item, true, true)
                    glow(b, item, "guild")
                    -- Opening the page goes to the first thing that glows, if it is further down.
                    if not litY and b.glow and b.glow:IsShown() then
                        local at = y + math.floor((count - 1) / columns) * (SIZE + GAP)
                        if at > 280 then litY = at - 60 end
                    end
                    b:SetAlpha(1)
                    b.lock:Hide()
                end
            end
            y = y + HEAD + math.ceil(count / columns) * (SIZE + GAP) + 8
        end
    end
    if headed == 0 then return nil end
    if record.money and record.cost and record.cost > 0 then drawGoal(record.money, record.cost)
    else info:SetText(record.money and "Guild gold: " .. Items.Money(record.money) or "") end
    return y, record
end

-- Gear of all your characters by what pays most: disenchant, auction or vendor.
local dusting, dustBar = false, nil -- the page is open; its button
local dust -- what is on it, worked out in small pieces
local TOOL_ROW = 36
local toolRows = {}
local makeToolRow
local DUST_GROUPS = { { "disenchant", "Disenchant", "worth more, or good for leveling" }, { "auction", "Auction house", "more than its materials" }, { "vendor", "Vendor", "not worth more anywhere else" } }
local function dustAsk()
    ns.Slowly("dust", function()
        local found, loading, unknown = ns.Enchant.Everywhere()
        dust = { found = found, loading = loading, unknown = unknown }
        if frame:IsShown() and dusting then ns.DrawWindow() end
    end)
end
local dustSoon = ns.Debounce(0.3, function() if frame and frame:IsShown() and dusting then dustAsk() end end)
for _, event in ipairs({ "PACKRAT_STORAGE", "PACKRAT_SETTING", "PACKRAT_KEEP", "GET_ITEM_INFO_RECEIVED", "AUCTION_HOUSE_CLOSED" }) do ns.On(event, dustSoon) end
local function dustWhy(kind, entry)
    local best, me, words = entry.best, Storage.Me(), {}
    local money = Items.ShortMoney
    if kind == "disenchant" then
        words[1] = best.who == me and "" or (best.who == "me" and (entry.owner == me and "Disenchant it here" or "Mail it here to disenchant")
            or best.who == entry.owner and "Disenchant it there" or "Mail it to " .. Storage.ColoredName(best.who))
        words[2] = best.disenchant and "materials " .. money(best.disenchant) or "for the materials"
        if best.learn then words[1] = words[1] .. (words[1] ~= "" and ", " or "") .. "to level Enchanting" end
    end
    if best.auction then words[#words + 1] = "auction " .. money(best.auction) end
    words[#words + 1] = "vendor " .. money(best.vendor)
    if kind ~= "disenchant" and best.disenchant then words[#words + 1] = "materials " .. money(best.disenchant) end
    if entry.later then words[#words + 1] = "|cffff9933soon, at level " .. entry.later .. "|r" end
    return table.concat(words, "   ")
end
local function drawDust(text)
    if not dust then
        dustAsk()
        if not dust then note:SetText("Looking through everyone's bags...") return 1 end
    end
    local y, shown, headed, total = 0, 0, 0, 0
    for _, group in ipairs(DUST_GROUPS) do
        local list, sum = {}, 0
        for _, entry in ipairs(dust.found[group[1]]) do
            if matches(entry, text) then list[#list + 1] = entry sum = sum + (entry.best[group[1]] or 0) * entry.count end
        end
        if #list > 0 then
            headed, total = headed + 1, total + sum
            local head = pooled(heads, headed, function() return W.Sized(W.Text(content, "label")) end)
            head:SetPoint("TOPLEFT", 0, -y - 2)
            head:SetText(("%s   |cff888888%s, about %s|r"):format(group[2], group[3], Items.ShortMoney(sum)))
            y = y + HEAD
            for _, entry in ipairs(list) do
                shown = shown + 1
                local b = pooled(toolRows, shown, makeToolRow)
                entry.own, entry.goal, entry.why = true, 1, dustWhy(group[1], entry)
                b.entry = entry
                b:SetPoint("TOPLEFT", 0, -y)
                b:SetWidth(content:GetWidth())
                local item = Items.Info(entry.id)
                b.icon:SetItem(item.icon, entry.count, item.quality)
                b.name:SetText(item.name)
                b.name:SetTextColor(Items.Color(item.quality))
                b.where:SetText(Storage.ColoredName(entry.owner) .. (entry.place == "bags" and ", bags" or ", bank"))
                b.why:SetText(entry.why)
                y = y + TOOL_ROW
            end
            y = y + 8
        end
    end
    info:SetText((shown > 0 and ("Together about %s   "):format(Items.Money(total)) or "")
        .. (dust.unknown > 0 and ("|cff888888%d without a known auction price|r"):format(dust.unknown) or ""))
    if shown == 0 then
        note:SetText(dust.loading > 0 and "Looking through everyone's bags..." or not ns.Prices.HasAuctions() and "No auction prices yet.\nOpen the auction house and click Scan beside Stash."
            or text ~= "" and "Nothing here by that name." or "No gear to disenchant or sell on any character.")
    end
    return y
end
local function drawDustBar()
    local on = view == "bank"
    if not dustBar and on then
        dustBar = W.Button(frame, "Disenchant", 84, function() dusting = not dusting lit, reveal = nil, true dust = nil ns.DrawWindow() end)
        dustBar:SetPoint("LEFT", search, "RIGHT", 8, 0)
        dustBar:HookScript("OnEnter", function(self) W.Hint(self, "Disenchant, auction or sell?",
            "The green and blue gear of all your characters, sorted by what pays most. Look before you act: something may be meant for a character to wear later.",
            "Log in once with each character, so Pack Rat knows who can disenchant.") end)
        dustBar:HookScript("OnLeave", function() GameTooltip:Hide() end)
    end
    if dustBar then
        dustBar:SetShown(on)
        dustBar:SetText(dusting and "Back" or "Disenchant")
    end
end
ns.Command("disenchant", "see what gear of all your characters to disenchant, auction or sell", function()
    ns.ShowWindow("bank")
    dusting, dust = true, nil
    ns.DrawWindow()
end)

-- For officers and the guild leader: one row per item, by what to do with it.
local toolBar
local sorting = false -- the officer page is open
local stock = false   -- and shows the stock levels
local function toolMenu(b)
    local entry, Tools = b.entry, ns.GuildTools
    if entry.goal then
        if entry.own or not IsInGuild() or not Tools.Allowed() then return end
        W.Menu(b, {
            { title = "Stock level for the guild bank" },
            { text = ("Keep %d (one raid night)"):format(entry.goal), func = function() Tools.SetLevel(entry.id, entry.goal) end },
            { text = "Type a number...", func = function() Tools.AskLevel(entry.id) end },
        })
        return
    end
    if stock then
        local stack = Items.Info(entry.id).stack or 1
        local items = { { title = "Keep how many " .. (Items.Info(entry.id).name or "?") .. "?" } }
        local function offer(n, text) items[#items + 1] = { text = text, func = function() Tools.SetLevel(entry.id, n) end } end
        if entry.keep then offer(entry.keep, ("Keep %d (two weeks of use)"):format(entry.keep)) end
        if stack > 1 then for _, n in ipairs({ 1, 2, 5 }) do offer(n * stack, ("Keep %d (%d %s)"):format(n * stack, n, n == 1 and "stack" or "stacks")) end end
        items[#items + 1] = { text = "Type a number...", func = function() Tools.AskLevel(entry.id) end }
        if entry.level then offer(0, "No stock level") end
        W.Menu(b, items)
        return
    end
    local items = { { title = Items.Info(entry.id).name or "?" } }
    if ns.Quests.IsCrate(entry.id) then
        items[2] = { text = "Ask the guild about it...", func = function()
            local line = Tools.AskCrate(entry.id)
            W.Ask("Say this in guild chat?\n\n" .. line, function()
                if IsInGuild() then (C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage)(line, "GUILD") end
            end)
        end }
        items[3] = { divider = true }
    end
    items[#items + 1] = { text = "Always keep", func = function() Tools.Mark(entry.id, "k") end }
    items[#items + 1] = { text = "Mark as trash", func = function() Tools.Mark(entry.id, "t") end }
    items[#items + 1] = { text = "Let Pack Rat decide", func = function() Tools.Mark(entry.id, "a") end }
    W.Menu(b, items)
end
function makeToolRow()
    local b = CreateFrame("Button", nil, content)
    b:SetHeight(TOOL_ROW - 4)
    b.icon = W.Icon(b, 30)
    b.icon:SetPoint("LEFT", 0, 0)
    b.icon:EnableMouse(false)
    b.name = W.Text(b)
    b.name:SetPoint("TOPLEFT", 38, -2)
    b.name:SetWordWrap(false)
    b.where = W.Text(b, "faint")
    b.where:SetPoint("TOPRIGHT", -4, -3)
    b.name:SetPoint("RIGHT", b.where, "LEFT", -8, 0)
    b.why = W.Text(b, "faint")
    b.why:SetPoint("BOTTOMLEFT", 38, 2)
    b.why:SetPoint("RIGHT", -4, 0)
    b.why:SetWordWrap(false)
    local glow = b:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()
    glow:SetColorTexture(1, 0.76, 0.36, 0.1)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnEnter", function(self) ns.Safe(function()
        W.Tooltip(self, self.entry.link, self.entry.id)
        if self.entry.goal then
            GameTooltip:AddLine(self.entry.why, 1, 1, 1, true)
            if view == "raids" and not self.entry.own and IsInGuild() and ns.GuildTools.Allowed() then GameTooltip:AddLine("Click to set how many the guild bank should keep.", 1, 0.82, 0, true) end
            GameTooltip:Show()
            return
        end
        GameTooltip:AddLine(stock and "Click to set how many to keep. Other officers see it too." or "Click to decide yourself. Other officers see it too.", 1, 0.82, 0, true)
        GameTooltip:Show()
    end) end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnClick", function(self) if not W.TryLink(self.entry.link) then ns.Safe(toolMenu, self) end end)
    return b
end
local function drawTools(text)
    local groups, merge, loading
    if stock then groups, loading = ns.GuildTools.StockReport() else groups, merge, loading = ns.GuildTools.Report() end
    local n, headed, y = 0, 0, 0
    for _, group in ipairs(stock and ns.GuildTools.STOCK or ns.GuildTools.GROUPS) do
        local list, first = groups[group[1]], true
        for _, entry in ipairs(list) do
            if matches(entry, text) then
                if first then
                    first, headed = false, headed + 1
                    local label = pooled(heads, headed, function() return W.Sized(W.Text(content, "label")) end)
                    label:SetPoint("TOPLEFT", 0, -y - 2)
                    label:SetText(("%s   %d %s   |cff888888%s|r"):format(group[2], list.slots, list.slots == 1 and "slot" or "slots", group[3]))
                    y = y + HEAD
                end
                n = n + 1
                local b, item = pooled(toolRows, n, makeToolRow), Items.Info(entry.id)
                b.entry = entry
                b:SetPoint("TOPLEFT", 0, -y)
                b:SetPoint("RIGHT", content, "RIGHT", 0, 0)
                b.icon:SetItem(item.icon, entry.count, item.quality)
                b.name:SetText(item.name .. ((entry.count > 1 or stock) and " x" .. entry.count .. (stock and entry.level and " of " .. entry.level or "") or ""))
                b.name:SetTextColor(Items.Color(item.quality))
                b.where:SetText(table.concat(entry.tabs, ", "))
                b.why:SetText(entry.why .. (entry.spare > 0 and (". Stacking frees %d %s"):format(entry.spare, entry.spare == 1 and "slot" or "slots") or ""))
                y = y + TOOL_ROW
            end
        end
        if not first then y = y + 8 end
    end
    if loading > 0 then C_Timer.After(1, function() if frame:IsShown() and view == "guild" and sorting then ns.DrawWindow() end end) end
    info:SetText((stock and ("%d running low, %d piling up, %d not moving"):format(#groups.low, #groups.grow, #groups.steady)
        or ("%d slots are trash, stacking frees %d more"):format(groups.trash and groups.trash.slots or 0, merge or 0)) .. (loading > 0 and "   loading..." or ""))
    return y
end
local function drawToolBar(record)
    local allowed = view == "guild" and ns.GuildTools.Allowed()
    if not allowed then
        sorting = false
        if toolBar then toolBar:Hide() end
        return
    end
    if not toolBar then
        toolBar = CreateFrame("Frame", nil, frame)
        toolBar:SetPoint("BOTTOMLEFT", 14, 29)
        toolBar:SetSize(400, 28)
        toolBar.open = W.Button(toolBar, "Officer tools", 104, function() sorting = not sorting reveal = true ns.DrawWindow() end)
        toolBar.open:SetPoint("LEFT", 0, 0)
        toolBar.sort = W.Button(toolBar, "Sort...", 104, function(self) ns.GuildTools.Menu(self) end)
        toolBar.sort:SetPoint("LEFT", toolBar.open, "RIGHT", 6, 0)
        toolBar.stock = W.Button(toolBar, "Stock levels", 104, function() stock = not stock reveal = true ns.DrawWindow() end)
        toolBar.stock:SetPoint("LEFT", toolBar.sort, "RIGHT", 6, 0)
        toolBar.note = W.Text(toolBar, "faint")
        toolBar.note:SetPoint("LEFT", toolBar.sort, "RIGHT", 10, 0)
        toolBar.note:SetText("Members don't see this.")
    end
    toolBar:Show()
    toolBar.open:SetText(sorting and "Back to items" or "Officer tools")
    toolBar.stock:SetShown(sorting)
    toolBar.stock:SetText(stock and "What to do" or "Stock levels")
    toolBar.note:SetShown(not sorting)
    toolBar.sort:SetText(ns.GuildTools.Running() and "Stop sorting" or "Sort...")
    toolBar.sort:SetEnabled(ns.Guild.IsOpen())
    return sorting and record ~= nil
end

-- What to farm for the next raid. Everyone sees this page.
local raidBar
local wholeRaid = false -- officers: everything the guild needs, not only your own part
local function drawRaidBar()
    if view ~= "raids" then
        if raidBar then raidBar:Hide() end
        return
    end
    if not raidBar then
        raidBar = CreateFrame("Frame", nil, frame)
        raidBar:SetPoint("BOTTOMLEFT", 14, 29)
        raidBar:SetSize(400, 28)
        raidBar.pick = W.Button(raidBar, "", 124, function(self)
            local items = { { title = "Which raid?" } }
            for _, raid in ipairs(ns.Raids.LIST) do
                items[#items + 1] = { text = ("%s (%d players)"):format(raid[2], raid[3]), checked = function() return ns.Get("raidPick") == raid[1] end,
                    func = function() reveal = true ns.Set("raidPick", raid[1]) end }
            end
            W.Menu(self, items)
        end)
        raidBar.pick:SetPoint("LEFT", 0, 0)
        raidBar.tell = W.Button(raidBar, "Tell the guild", 104, function()
            local line = ns.Raids.Say()
            W.Ask("Say this in guild chat?\n\n" .. line, function()
                if IsInGuild() then (C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage)(line, "GUILD") end
            end)
        end)
        raidBar.tell:SetPoint("LEFT", raidBar.pick, "RIGHT", 6, 0)
        raidBar.role = W.Button(raidBar, "", 104, function(self)
            local items = { { title = "What do you do in a raid?" },
                { text = "Go by my talents", checked = function() return ns.Raids.Picked() == nil end, func = function() ns.Raids.Pick(nil) end } }
            for _, role in ipairs(ns.Raids.Roles()) do
                items[#items + 1] = { text = role[2], checked = function() return ns.Raids.Picked() == role[1] end,
                    func = function() ns.Raids.Pick(role[1]) end }
            end
            W.Menu(self, items)
        end)
        raidBar.role:SetPoint("LEFT", raidBar.pick, "RIGHT", 6, 0)
        raidBar.whole = W.Button(raidBar, "", 120, function() wholeRaid = not wholeRaid reveal = true ns.DrawWindow() end)
        raidBar.whole:SetPoint("LEFT", raidBar.role, "RIGHT", 6, 0)
    end
    raidBar:Show()
    raidBar.pick:SetText(ns.Raids.Current()[2] .. "...")
    -- What the whole guild needs is for officers and the guild leader.
    local officer = ns.GuildTools.Allowed()
    if not officer then wholeRaid = false end
    raidBar.tell:SetShown(wholeRaid)
    -- Hunters, rogues, mages and warlocks have nothing to choose.
    local choice = #ns.Raids.Roles() > 1
    raidBar.role:SetShown(not wholeRaid and choice)
    raidBar.role:SetText("Role: " .. select(2, ns.Raids.Role()))
    raidBar.whole:ClearAllPoints()
    raidBar.whole:SetPoint("LEFT", (wholeRaid or choice) and raidBar.role or raidBar.pick, "RIGHT", 6, 0)
    raidBar.whole:SetShown(officer)
    raidBar.whole:SetText(wholeRaid and "Only my part" or "Whole guild")
end
local function drawRaids(text)
    local plan, loading, counted, skills
    if wholeRaid then plan, loading, counted = ns.Raids.Plan() else plan, loading, counted, skills = ns.Raids.Mine() end
    local n, headed, y = 0, 0, 0
    for _, group in ipairs(wholeRaid and ns.Raids.GROUPS or ns.Raids.MINE) do
        local first = true
        for _, entry in ipairs(plan[group[1]]) do
            if matches(entry, text) then
                if first then
                    first, headed = false, headed + 1
                    local label = pooled(heads, headed, function() return W.Sized(W.Text(content, "label")) end)
                    label:SetPoint("TOPLEFT", 0, -y - 2)
                    label:SetText(("%s   |cff888888%s|r"):format(group[2], group[3]))
                    y = y + HEAD
                end
                n = n + 1
                local b, item = pooled(toolRows, n, makeToolRow), Items.Info(entry.id)
                b.entry = entry
                b:SetPoint("TOPLEFT", 0, -y)
                b:SetPoint("RIGHT", content, "RIGHT", 0, 0)
                b.icon:SetItem(item.icon, entry.count, item.quality)
                b.name:SetText(("%s   %d of %d"):format(item.name, entry.count, entry.goal))
                b.name:SetTextColor(Items.Color(item.quality))
                b.where:SetText(entry.missing > 0 and "|cffffd100" .. entry.right .. "|r" or "|cff4dff4d" .. entry.right .. "|r")
                b.why:SetText(entry.why)
                y = y + TOOL_ROW
            end
        end
        if not first then y = y + 8 end
    end
    if loading > 0 then C_Timer.After(1, function() if frame:IsShown() and view == "raids" then ns.DrawWindow() end end) end
    info:SetText((skills and (skills ~= "" and "You have " .. skills or "No gathering profession on this character")
        or not IsInGuild() and "Counts your own bags and bank" or counted and "Counts the guild bank tabs you can see"
        or "Nobody has opened the guild bank yet, so it counts as empty") .. (loading > 0 and "   loading..." or ""))
    return y
end

local function drawRolls(text)
    local n = 0
    for _, result in ipairs(ns.db.rolls) do
        if matches({ id = Items.IDFromLink(result.link), link = result.link }, text) then
            n = n + 1
            local line = pooled(lines, n, function() return W.Sized(W.Text(content)) end)
            line:SetPoint("TOPLEFT", 0, -(n - 1) * 18 * W.TextScale())
            line:SetWidth(content:GetWidth())
            line:SetText(("|cff888888%s|r  %s  %s"):format(date("%d %b", result.time), result.link,
                ns.Rolls.Describe(result)))
        end
    end
    return n * 18 * W.TextScale(), n
end

-- The bags themselves, along the bottom: which are bought and what is in them.
local function drawSlots(place, bank)
    local slots = view ~= "rolls" and view ~= "raids" and view ~= "gear" and place and place.slots or {}
    local bought = 0
    for i, slot in ipairs(slots) do
        local b = pooled(slotIcons, i, function()
            local icon = W.Icon(slotRow, 28)
            icon:SetScript("OnEnter", function(self)
                local s = self.slot
                if s.link then W.Tooltip(self, s.link) GameTooltip:AddLine((s.size or 0) .. " slots", 1, 1, 1) GameTooltip:Show()
                else W.Hint(self, s.bought and "No bag in this slot" or "Not bought yet") end
                for _, item in ipairs(icons) do
                    if item:IsShown() then item:SetAlpha(item.bag == s.container and 1 or 0.2) end
                end
            end)
            icon:SetScript("OnLeave", function()
                GameTooltip:Hide()
                for _, item in ipairs(icons) do item:SetAlpha(item.dim and 0.2 or 1) end
            end)
            icon:SetScript("OnClick", function(self) W.TryLink(self.slot.link) end)
            return icon
        end)
        b.slot = slot
        if slot.bought then bought = bought + 1 end
        b:SetPoint("LEFT", (i - 1) * 32, 0)
        b:SetItem(slot.link and Items.Info(Items.IDFromLink(slot.link)).icon, slot.size)
        if slot.bought then b:SetBackdropColor(0, 0, 0, 0.45) else b:SetBackdropColor(0.56, 0.1, 0.04, 0.45) end
    end
    for i = #slots + 1, #slotIcons do slotIcons[i]:Hide() end
    slotRow.note:SetText(bank and #slots > 0 and bought .. " of " .. #slots .. " bought" or "")
    slotRow.note:ClearAllPoints()
    slotRow.note:SetPoint("LEFT", #slots * 32 + 6, 0)
end

---------------------------------------------------------------- characters
local offset = 0

local function charTip(self)
    local char = Storage.Char(self.id)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine(Storage.ColoredName(self.id))
    GameTooltip:AddLine(("Level %s%s%s"):format(char.level or "?", char.faction and ", " .. char.faction or "",
        char.hardcore and ", Hardcore" or ""), 0.8, 0.8, 0.8)
    GameTooltip:AddDoubleLine("Gold", Items.Money(char.money), 1, 0.82, 0, 1, 1, 1)
    for _, place in ipairs({ "bags", "bank" }) do
        local s = char[place]
        GameTooltip:AddDoubleLine(place == "bags" and "Bags" or "Bank",
            s and ("%d of %d used, last checked %s"):format(s.used, s.size, Storage.When(s.time)) or "never checked", 1, 0.82, 0, 1, 1, 1)
    end
    if char.bank and char.bank.doubt then GameTooltip:AddLine(Storage.DOUBT[char.bank.doubt], 1, 0.6, 0.2, true) end
    if self.id ~= Storage.Me() then GameTooltip:AddDoubleLine("Last logged in", Storage.LoggedIn(self.id), 1, 0.82, 0, 1, 1, 1) end
    GameTooltip:AddLine("Right-click: favorite, hide or forget", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function charMenu(row)
    local id, char = row.id, Storage.Char(row.id)
    W.Menu(row, {
        { title = char.name or "?" },
        { text = withBags(id) and "Show bags and bank" or "Show bank", func = function() ns.ShowWindow("bank", id) end },
        { text = char.fav and "Remove from favorites" or "Favorite", func = function() char.fav = not char.fav or nil Storage.Changed() end },
        { text = char.hidden and "Stop hiding" or "Hide in this list", func = function() char.hidden = not char.hidden or nil Storage.Changed() end },
        { text = "|cffff6060Forget...|r", func = function()
            W.Ask("Forget " .. (char.name or "this character") .. "? What Pack Rat saved about their bags, bank and gold is removed.",
                function() Storage.Forget(id) end)
        end },
    })
end

local function rosterMenu(owner)
    local items = { { title = "Sort by" } }
    W.Choices("rosterSort", { { "name", "Name" }, { "gold", "Gold" }, { "bags", "Free bag space" },
        { "bank", "Free bank space" }, { "time", "Last played" } }, items)
    items[#items + 1] = { divider = true }
    for _, option in ipairs({ { "This character first", "rosterMeFirst" }, { "Your own page: show your bags too", "ownBags" }, { "Only my faction and ruleset", "rosterMySide" },
        { "Show hidden characters", "rosterHidden" } }) do
        items[#items + 1] = { text = option[1], checked = function() return ns.Get(option[2]) end,
            func = function() ns.Set(option[2], not ns.Get(option[2])) end }
    end
    W.Menu(owner, items)
end

local function buildRoster()
    roster = W.Panel("PackRatCharacters", frame, "tall")
    roster:SetSize(214, 500) -- as tall as the window, so their edges line up
    roster:SetPoint("TOPRIGHT", frame, "TOPLEFT", -42, 0)
    -- A safety pin holds the list to the window.
    W.Put(roster, "dagger", "OVERLAY", 40, 65):SetPoint("TOPRIGHT", 38, 26)
    W.Junk(roster, { { "matches", "TOPLEFT", 36, 28, 0.75, 4 }, { "red", "BOTTOMRIGHT", -22, -11, 0.8, 20 },
        { "blue", "BOTTOMRIGHT", -46, -13, 0.62 } })
    roster:EnableMouse(true)
    roster:EnableMouseWheel(true)
    roster:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta ns.DrawWindow() end)
    local title = W.Text(roster, "head")
    title:SetPoint("TOPLEFT", 10, -10)
    title:SetText("Characters")
    local sort = W.Button(roster, "Sort", 50, function(self) ns.Safe(rosterMenu, self) end)
    sort:SetPoint("TOPRIGHT", -16, -8)
    roster.total = W.Text(roster)
    roster.total:SetPoint("BOTTOMLEFT", 10, 26)
    roster.free = W.Text(roster, "faint")
    roster.free:SetPoint("BOTTOMLEFT", 10, 8)
    local all = CreateFrame("Button", nil, roster)
    all:SetSize(198, 24)
    all:SetPoint("TOPLEFT", 8, -33)
    all.back = all:CreateTexture(nil, "BACKGROUND")
    all.back:SetAllPoints()
    local allText = W.Text(all, "big")
    allText:SetPoint("LEFT", 6, 0)
    allText:SetText("Everyone")
    all:SetScript("OnClick", function() ns.ShowWindow("bank", EVERYONE) end)
    all:SetScript("OnEnter", function(self) W.Hint(self, "Everyone", "All characters together in one list.") end)
    all:SetScript("OnLeave", function() GameTooltip:Hide() end)
    roster.all = all
    roster.rows = {}
    for i = 1, LIST_ROWS do
        local row = CreateFrame("Button", nil, roster)
        row:SetSize(198, LIST_HEIGHT - 2)
        row:SetPoint("TOPLEFT", 8, -59 - (i - 1) * LIST_HEIGHT)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.back = row:CreateTexture(nil, "BACKGROUND")
        row.back:SetAllPoints()
        row.name = W.Sized(W.Text(row, "big"))
        row.name:SetPoint("TOPLEFT", 6, -1)
        row.gold = W.Sized(W.Text(row))
        row.gold:SetPoint("TOPRIGHT", -6, -2)
        row.info = W.Sized(W.Text(row, "faint"))
        row.info:SetPoint("BOTTOMLEFT", 6, 1)
        row:SetScript("OnClick", function(self, button)
            if button == "RightButton" then ns.Safe(charMenu, self)
            else ns.ShowWindow(view == "gear" and "gear" or "bank", self.id) end
        end)
        row:SetScript("OnEnter", function(self) ns.Safe(charTip, self) end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        roster.rows[i] = row
    end
end

local function drawRoster()
    roster:SetShown(ns.Get("showRoster"))
    if not ns.Get("showRoster") then return end
    local ids = Storage.Characters()
    offset = math.max(0, math.min(offset, #ids - LIST_ROWS))
    local gold, bags, bank, unseen = 0, 0, 0, 0
    for _, id in ipairs(ids) do
        local char = Storage.Char(id)
        gold = gold + (char.money or 0)
        bags = bags + (Storage.Free(char.bags) or 0)
        bank = bank + (Storage.Free(char.bank) or 0)
        if not char.bank then unseen = unseen + 1 end
    end
    roster.all.back:SetColorTexture(1, 0.76, 0.36, character == EVERYONE and 0.24 or 0.06)
    for i, row in ipairs(roster.rows) do
        local id = ids[i + offset]
        row:SetShown(id ~= nil)
        if id then
            local char = Storage.Char(id)
            row.id = id
            row.back:SetColorTexture(1, 0.76, 0.36, id == character and 0.24 or 0.06)
            row.name:SetText((char.fav and "|cffffd100*|r " or "") .. Storage.ColoredName(id))
            row.gold:SetText(char.money and Items.ShortMoney(char.money) or "?")
            local bankFree = Storage.Free(char.bank)
            local worry = char.bank and (char.bank.doubt or time() - (char.bank.time or 0) > STALE)
            row.info:SetText(("Lvl %s   bags: %s free   bank: %s"):format(char.level or "?", Storage.Free(char.bags) or "?",
                not bankFree and "|cffff9933not seen|r" or worry and "|cffff9933" .. bankFree .. " free?|r" or bankFree .. " free"))
            row:SetAlpha(char.hidden and 0.5 or 1)
        end
    end
    roster.total:SetText("Together: " .. Items.Money(gold))
    roster.free:SetText(("Free slots: %d in bags, %d in banks%s"):format(bags, bank, unseen > 0 and "?" or ""))
end

---------------------------------------------------------------- drawing
local function draw()
    if not (frame and frame:IsShown()) then return end
    if character ~= EVERYONE and not Storage.Char(character) then character = Storage.Me() end
    local char = Storage.Char(character)
    local both = char and withBags(character)
    local guild = view == "guild"
    if guild then char, both = nil, nil end
    local place = char and (char.bank or both and char.bags or nil)
    litY = nil
    local columns = ns.Get("columns")
    local width = columns * (SIZE + GAP) + 44
    frame:SetSize(math.max(width, 520), 500)
    frame:SetScale(ns.Get("windowScale") / 100)
    content:SetWidth(math.max(width, 520) - 46)
    local text = search:GetText():lower()
    for _, pool in ipairs({ icons, lines, heads, toolRows }) do
        for _, region in ipairs(pool) do region:Hide() end
    end
    for name, tab in pairs(tabs) do tab:SetEnabled(name ~= view) end
    tidy:SetShown(view == "bank" and mine() and (both or Storage.bankOpen) or false)
    note:SetText("")
    info:SetText("")
    if goalBar then goalBar:Hide() end
    if ns.Spotted and (view == "guild" or view == "bank") then ns.Spotted.Seen(view) end

    local height = 1
    if view ~= "guild" then drawToolBar() end
    drawRaidBar()
    drawDustBar()
    if view ~= "gear" then ns.BestGear.Hide() end
    if view == "bank" and dusting then
        char, both, place = nil, nil, nil
        who:SetText("Gear of all your characters")
        tidy:Hide()
        height = drawDust(text)
    elseif view == "raids" then
        local raid = ns.Raids.Current()
        who:SetText((wholeRaid and "The guild needs: %s" or "Your part: %s"):format(raid[2]))
        height = drawRaids(text)
        ns.Guild.Ask()
    elseif view == "gear" then
        local whose = character ~= EVERYONE and character or Storage.Me()
        who:SetText("Best gear for " .. Storage.ColoredName(whose))
        local says
        height, says = ns.BestGear.Draw(content, math.max(width, 520) - 46, text, whose)
        note:SetText(says or "")
        info:SetText(ns.BestGear.Status())
    elseif view == "rolls" then
        who:SetText("Loot rolls")
        local count
        height, count = drawRolls(text)
        if count == 0 then note:SetText("No loot rolls yet.") end
    elseif guild then
        local record, name = ns.Guild.Record()
        who:SetText(name or "Guild bank")
        local shown
        if drawToolBar(record) then height, shown = drawTools(text), record
        else height, shown = drawGuild(text, math.max(columns, 9)) end
        height, guild = height or 1, shown
        if not shown then
            note:SetText(not IsInGuild() and "This character is not in a guild."
                or "Nobody with Pack Rat has opened the guild bank yet.\nWhen someone in your guild does, it shows up here.")
        end
        ns.Guild.Ask()
    elseif character == EVERYONE then
        who:SetText("Everyone's banks")
        height = drawEveryone(text, math.max(columns, 9))
    else
        who:SetText(Storage.ColoredName(character))
        local wide, used, headed = math.max(columns, 9), 0, 0
        if both then
            height, used, headed = drawPlace(char.bags, "bags", text, wide, 0, used, headed)
            height = drawPlace(char.bank, "bank", text, wide, height + 6, used, headed)
            local function free(saved) return saved and ("%d of %d"):format(saved.size - saved.used, saved.size) or "?" end
            info:SetText(("Free: bags %s, bank %s   %s"):format(free(char.bags), free(char.bank), Items.Money(char.money)))
        elseif place then
            height = drawPlace(place, "bank", text, wide, 0, used, headed)
            info:SetText(("%d of %d slots free   %s   %s%s"):format(place.size - place.used, place.size, Items.Money(char.money),
                Storage.bankOpen and "|cff4dff4dnow|r" or "", place.doubt and "  |cffff9933not certain|r" or ""))
        else
            note:SetText("Visit a banker once with this character to save its bank.")
        end
    end
    drawSlots(place, char and place == char.bank)
    drawRoster()
    content:SetHeight(math.max(height, 1))
    scroll:Fit(math.max(height, 1))
    if reveal then scroll.bar:SetValue(litY or 0) reveal = nil end
    -- He stands under the list and the window, as wide as both.
    pet:ClearAllPoints()
    local left = ns.Get("showRoster") and 256 or 0
    pet:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", -left, 0)
    pet:Plank(frame:GetWidth() + left)
    pet:Say(ns.Mascot.Remark(view, character == EVERYONE, view == "guild" and guild or place, mine(), character))
end
ns.DrawWindow = draw
-- The page that is on the screen, or nil.
function ns.Viewing() return frame and frame:IsShown() and view or nil end

local function create()
    frame = W.Panel("PackRatWindow", nil, "page")
    frame:SetSize(520, 500)
    frame:SetFrameStrata("MEDIUM")
    frame:SetToplevel(true)
    frame:EnableMouse(true)
    frame:Hide()
    W.Movable(frame, frame, "window", { "CENTER", UIParent, "CENTER", 60, 40 })
    frame:Place()
    tinsert(UISpecialFrames, "PackRatWindow") -- Escape closes it

    local title = W.Text(frame, "title")
    title:SetPoint("TOPLEFT", 14, -8)
    title:SetText("Pack Rat")
    W.Put(frame, "line", "ARTWORK", 112, 7):SetPoint("TOPLEFT", 10, -34)
    W.Close(frame)
    W.Junk(frame, { { "candle", "TOPRIGHT", -78, 45, 0.8 }, { "cap", "TOPRIGHT", -118, 25, 0.7, -8 },
        { "spool", "TOPRIGHT", -150, 33, 0.62 }, { "cheese", "BOTTOMRIGHT", -36, 11, 0.95 },
        { "pile", "BOTTOMRIGHT", -120, 5, 0.95 }, { "acorn", "BOTTOMRIGHT", -184, 1, 0.75, 24 } })

    local previous
    for _, tab in ipairs({ { "bank", "Bank", 58 }, { "guild", "Guild bank", 86 }, { "rolls", "Rolls", 58 }, { "gear", "Best gear", 76 }, ns.Raids and { "raids", "Raids", 58 } or nil }) do
        local b = W.Tab(frame, tab[2], tab[3], function()
            lit, view = nil, tab[1]
            draw()
        end)
        if previous then b:SetPoint("LEFT", previous, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", 126, -14) end
        tabs[tab[1]], previous = b, b
    end
    local options = W.Button(frame, "Options", 62, function() ns.OpenOptions() end)
    options:SetPoint("TOPRIGHT", -14, -46)
    local find = W.Button(frame, "Find", 46, function() ns.OpenFind(search:GetText()) end)
    find:SetPoint("RIGHT", options, "LEFT", -3, 0)
    tidy = W.Button(frame, "Sort", 46, function() ns.Tidy.Start(nil, Storage.bankOpen or nil) end)
    tidy:SetPoint("RIGHT", find, "LEFT", -3, 0)

    local list = W.Button(frame, "Characters", 84, function() ns.Set("showRoster", not ns.Get("showRoster")) end)
    list:SetPoint("TOPLEFT", 12, -46)
    who = W.Text(frame, "big")
    who:SetPoint("LEFT", list, "RIGHT", 8, 0)
    who:SetPoint("RIGHT", tidy, "LEFT", -6, 0)

    search = W.Search("PackRatSearch", frame, 200, "Search")
    search:SetPoint("TOPLEFT", 14, -72)
    search:HookScript("OnTextChanged", function(_, typed) if typed then lit = nil end end)
    search:HookScript("OnTextChanged", ns.Debounce(0.15, draw))
    search:HookScript("OnEnterPressed", function(self) self:ClearFocus() ns.OpenFind(self:GetText()) end)

    -- The version, straight from the addon's own file.
    local read = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    local number = read and read(ADDON, "Version")
    local version = W.Text(frame, "faint")
    version:SetPoint("TOPRIGHT", -16, -77)
    version:SetText(number and "Version " .. number or "")

    scroll = W.Scroll("PackRatScroll", frame)
    scroll:SetPoint("TOPLEFT", 14, -102)
    scroll:SetPoint("BOTTOMRIGHT", -30, 62)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(480, 1)
    scroll:SetScrollChild(content)
    note = W.Text(frame, "big")
    note:SetPoint("CENTER", scroll, "CENTER")
    slotRow = CreateFrame("Frame", nil, frame)
    slotRow:SetPoint("BOTTOMLEFT", 14, 29)
    slotRow:SetSize(400, 30)
    slotRow.note = W.Text(slotRow, "faint")
    info = W.Sized(W.Text(frame))
    info:SetPoint("BOTTOMLEFT", 14, 10)
    buildRoster()
    pet = ns.Mascot.Stand(frame)
    frame:SetClampRectInsets(0, 0, 0, -76) -- most of him stays on the screen too

    frame:SetScript("OnShow", function() ns.Safe(draw) end)
    frame:SetScript("OnHide", function() lit = nil end)
end

-- Opens the window. item: show only this item bright.
function ns.ShowWindow(place, id, item)
    if not ns.db then return end
    if not frame then create() end
    dusting = false
    view, character, lit, reveal = place or view, id or Storage.Me(), item, true
    if item then search:SetText("") end
    if frame:IsShown() then draw() else ns.Mascot.Fresh() frame:Show() end
end

-- The bank button: opens the bank, or closes the window if it shows one.
function ns.ToggleBank()
    if frame and frame:IsShown() and view == "bank" then frame:Hide() else ns.ShowWindow("bank") end
end

function PackRat_Toggle()
    if not ns.db then return end
    if frame and frame:IsShown() then frame:Hide() else ns.ShowWindow(nil, character) end
end

local soon = ns.Debounce(0.1, draw)
for _, event in ipairs({ "PACKRAT_SPOTTED", "PACKRAT_GUILD", "PLAYER_GUILD_UPDATE", "GUILDTABARD_UPDATE", "PACKRAT_STORAGE", "PACKRAT_BANK", "PACKRAT_RESULTS", "PACKRAT_SETTING", "PACKRAT_LOCKS",
    "GET_ITEM_INFO_RECEIVED" }) do ns.On(event, soon) end
ns.Command("bank", "open the window on your bank", function() ns.ShowWindow("bank") end)
ns.Command("banks", "see the banks of all your characters together", function() ns.ShowWindow("bank", EVERYONE) end)
ns.Command("reset", "put all windows back where they started", function()
    W.ResetPositions()
    ns.BagWindows.Reset()
    ns.Print("windows are back in their first places.")
end)

---------------------------------------------------------------- minimap button
ns.On("PACKRAT_READY", function()
    -- No names and a frame of its own in between: addons that gather minimap
    -- buttons (MBB, Leatrix Plus) go by the name of what sits on the minimap, and
    -- the warning on this one has to stay in sight.
    local holder = CreateFrame("Frame", nil, Minimap)
    holder:SetAllPoints()
    local b = CreateFrame("Button", nil, holder)
    ns.MiniButton, ns.MiniHolder = b, holder
    b:SetSize(31, 31)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    W.Put(b, "mini", "ARTWORK", 34):SetPoint("CENTER")
    local glow = W.Put(b, "mini", "HIGHLIGHT", 34)
    glow:SetPoint("CENTER")
    glow:SetBlendMode("ADD")
    glow:SetAlpha(0.35)

    -- One layer above the minimap: quest markers and herb pins sit on the
    -- minimap's own layer, Questie's thousands of levels up.
    local ABOVE = { BACKGROUND = "MEDIUM", LOW = "MEDIUM", MEDIUM = "HIGH", HIGH = "DIALOG" }
    local function position()
        b:SetFixedFrameStrata(false)
        b:SetFrameStrata(ABOVE[Minimap:GetFrameStrata()] or "HIGH")
        b:SetFixedFrameStrata(true)
        b:SetFrameLevel(50)
        local angle = math.rad(ns.Get("minimapAngle"))
        local radius = Minimap:GetWidth() / 2 + 8
        b:ClearAllPoints()
        b:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
        b:SetShown(ns.Get("minimap"))
    end
    b:SetScript("OnDragStart", function(self)
        if ns.MiniBag then ns.MiniBag.Close() end
        self:SetScript("OnUpdate", function()
            local x, y = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            local cx, cy = Minimap:GetCenter()
            ns.db.settings.minimapAngle = math.deg(math.atan2(y / scale - cy, x / scale - cx)) % 360
            position()
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" then ns.OpenOptions()
        elseif ns.MiniBag and ns.MiniBag.Active() then ns.MiniBag.Open() -- the bank has its own button in there
        elseif ns.Spotted and ns.Spotted.Unseen() > 0 then ns.Spotted.Open()
        else PackRat_Toggle() end
    end)
    b:SetScript("OnEnter", function(self)
        if ns.MiniBag and ns.MiniBag.Open() then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Pack Rat")
        local free, total = Items.FreeSlots()
        if total and total > 0 then
            if free == 0 then GameTooltip:AddLine("Your bags are full!", 1, 0.35, 0.3)
            else GameTooltip:AddLine(("%d of %d bag slots free"):format(free, total), 0.6, 1, 0.6) end
        end
        local news = ns.Spotted and ns.Spotted.Unseen() or 0
        if news > 0 then GameTooltip:AddLine(("Click: see the %s Stash spotted for you"):format(news == 1 and "thing" or news .. " things"), 1, 0.82, 0.3)
        else GameTooltip:AddLine("Click: bank, characters and rolls", 1, 1, 1) end
        GameTooltip:AddLine("Right-click: options", 1, 1, 1)
        GameTooltip:AddLine("Drag: move it around the minimap", 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns.On("PACKRAT_SETTING", function(key) if key == "minimap" then position() end end)
    position()
    -- Another addon may move the minimap to another layer while logging in.
    ns.On("PLAYER_ENTERING_WORLD", function() C_Timer.After(5, function() ns.Safe(position) end) end)
end)
