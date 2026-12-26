-- Finds items in the saved bags and banks of all characters.
local _, ns = ...
local Items, Storage, W = ns.Items, ns.Storage, ns.W
local Find = {}
ns.Find = Find

local ROWS, ROW = 14, 20
local FILTERS = {
    who = { { "all", "All characters" }, { "me", "This character" }, { "fav", "Favorites" }, { "side", "My faction" } },
    where = { { "both", "Bags and bank" }, { "bags", "Bags only" }, { "bank", "Bank only" } },
    type = { { "any", "Any type" }, { "gear", "Equipment", { 2, 4 } }, { "use", "Consumables", { 0 } },
        { "trade", "Trade goods", { 7, 5 } }, { "recipe", "Recipes", { 9 } }, { "quest", "Quest items", { 12 } },
        { "bag", "Bags", { 1, 11 } } },
    quality = { { -1, "Any quality" }, { 0, "Gray only" }, { 1, "White and up" }, { 2, "Green and up" },
        { 3, "Blue and up" }, { 4, "Purple and up" } },
    count = { { 1, "Any amount" }, { 5, "5 or more" }, { 20, "20 or more" }, { 100, "100 or more" }, { 500, "500 or more" } },
    worth = { { 0, "Any value" }, { 1000, "Worth 10s+" }, { 10000, "Worth 1g+" }, { 100000, "Worth 10g+" } },
    sort = { { "name", "Sort: name" }, { "count", "Sort: amount" }, { "worth", "Sort: value" } },
}
local READY_MADE = {
    { name = "Trade goods", filters = { type = "trade" } },
    { name = "Consumables", filters = { type = "use" } },
    { name = "Blue equipment and better", filters = { type = "gear", quality = 3 } },
    { name = "Quest items", filters = { type = "quest" } },
    { name = "Most valuable at a vendor", filters = { worth = 10000, sort = "worth" } },
}

local function blank(from)
    local f = {}
    for key, choices in pairs(FILTERS) do f[key] = choices[1][1] end
    for key, value in pairs(from or {}) do f[key] = value end
    return f
end
local function choiceOf(key, value)
    for _, choice in ipairs(FILTERS[key]) do if choice[1] == value then return choice end end
    return FILTERS[key][1]
end

---------------------------------------------------------------- searching
-- "rune bolt" both words; "copper, tin" either; "\"linen cloth\"" the whole
-- name; a number or an item link: that item.
local function parse(text)
    local id = Items.IDFromLink(text) or tonumber(text:match("^%s*[iI]?[dD]?:?%s*(%d+)%s*$"))
    if id then return { id = id } end
    local any = {}
    for part in (text:lower() .. ","):gmatch("(.-),") do
        local exact = part:match('^%s*"(.+)"%s*$')
        if exact then any[#any + 1] = { exact = exact }
        else
            local words = {}
            for word in part:gmatch("%S+") do words[#words + 1] = word end
            if #words > 0 then any[#any + 1] = words end
        end
    end
    return { any = any }
end

-- 1 is the best match; nil is none.
local function match(query, item)
    if query.id then return query.id == item.id and 1 or nil end
    if #query.any == 0 then return 3 end
    local best
    for _, words in ipairs(query.any) do
        local rank
        if words.exact then
            rank = item.lower == words.exact and 1 or nil
        else
            rank = item.lower == table.concat(words, " ") and 1 or item.lower:find(words[1], 1, true) == 1 and 2 or 3
            for _, word in ipairs(words) do
                if not item.lower:find(word, 1, true) then rank = nil break end
            end
        end
        if rank and (not best or rank < best) then best = rank end
    end
    return best
end

local function covers(id, char, f)
    if f.who == "me" then return id == Storage.Me() end
    if f.who == "fav" then return char.fav == true end
    if f.who == "side" then return Storage.MySide(id) end
    return true
end

-- Every item, grouped by its full name: "of the Bear" and "of the Boar" are
-- different things with the same ID.
local function collect(f)
    local byKey, noBank = {}, {}
    for id, char in pairs(ns.db.roster) do
        if covers(id, char, f) then
            if not char.bank and f.where ~= "bags" then noBank[#noBank + 1] = char.name or "?" end
            for _, place in ipairs({ "bags", "bank" }) do
                local wanted = f.where == "both" or f.where == place
                for _, bag in ipairs(wanted and char[place] and char[place].list or {}) do
                    for _, slot in pairs(bag.items) do
                        local name = slot.link and slot.link:match("%[(.-)%]") or Items.Info(slot.id).name or "Item " .. slot.id
                        name = name:gsub("|A.-|a", ""):gsub("%s+$", "")
                        local key = slot.id .. name
                        local item = byKey[key]
                        if not item then
                            item = { key = key, id = slot.id, name = name, lower = name:lower(), link = slot.link,
                                quality = slot.quality, total = 0, who = {} }
                            byKey[key] = item
                        end
                        local holder = item.who[id]
                        if not holder then holder = { id = id, bags = 0, bank = 0 } item.who[id] = holder end
                        holder[place] = holder[place] + slot.count
                        item.total = item.total + slot.count
                    end
                end
            end
        end
    end
    table.sort(noBank)
    return byKey, noBank
end

function Find.Search(text, filters)
    local f, query = blank(filters), parse(text or "")
    local items, noBank = collect(f)
    local classes
    if choiceOf("type", f.type)[3] then
        classes = {}
        for _, class in ipairs(choiceOf("type", f.type)[3]) do classes[class] = true end
    end
    local out, kinds, unpriced = {}, {}, 0
    for _, item in pairs(items) do
        local rank = match(query, item)
        local quality = item.quality or 1
        if f.quality == 0 and quality ~= 0 or f.quality > 0 and quality < f.quality or item.total < f.count then rank = nil end
        if rank and classes then
            local _, _, kind, _, _, class = C_Item.GetItemInfoInstant(item.id)
            if not classes[class] then rank = nil
            else
                if kind and kind ~= "" then kinds[kind] = true end
                if f.kind and kind ~= f.kind then rank = nil end
            end
        end
        if rank then
            item.rank = rank
            local price = Items.Info(item.id).price
            item.worth = price and price * item.total
            if not price and (f.worth > 0 or f.sort == "worth") then unpriced = unpriced + 1 end
            if f.worth == 0 or (item.worth or 0) >= f.worth then
                item.holders = {}
                for _, holder in pairs(item.who) do item.holders[#item.holders + 1] = holder end
                table.sort(item.holders, function(a, b)
                    local x, y = a.bags + a.bank, b.bags + b.bank
                    if x ~= y then return x > y end
                    return a.id < b.id
                end)
                out[#out + 1] = item
            end
        end
    end
    table.sort(out, function(a, b)
        if f.sort == "count" and a.total ~= b.total then return a.total > b.total end
        if f.sort == "worth" and (a.worth or -1) ~= (b.worth or -1) then return (a.worth or -1) > (b.worth or -1) end
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.lower ~= b.lower then return a.lower < b.lower end
        return a.key < b.key
    end)
    local kindList = {}
    for kind in pairs(kinds) do kindList[#kindList + 1] = kind end
    table.sort(kindList)
    return out, { noBank = noBank, unpriced = unpriced, kinds = kindList }
end

---------------------------------------------------------------- window
local frame, box, list, note, foot, warn, pet
local rows, buttons = {}, {}
local filters, open, offset = blank(), {}, 0
local results, extra = {}, { noBank = {}, kinds = {}, unpriced = 0 }

local function rowClick(row)
    local line = row.line
    if not line or W.TryLink(line.item.link) then return end
    if line.holder then
        ns.ShowWindow("bank", line.holder.id, line.item.id)
    else
        open[line.item.key] = not line.open
        Find.Draw()
    end
end

local function rowEnter(row)
    local line = row.line
    if not line then return end
    if line.holder then
        local char = Storage.Char(line.holder.id)
        W.Hint(row, Storage.ColoredName(line.holder.id), "Bags last checked " .. Storage.When(char.bags and char.bags.time)
            .. ", bank " .. Storage.When(char.bank and char.bank.time) .. ".", "Click to see it there.")
    else
        W.Tooltip(row, line.item.link, line.item.id)
        if line.item.worth then GameTooltip:AddDoubleLine("Vendor value of all", Items.Money(line.item.worth)) end
        GameTooltip:Show()
    end
end

local function makeRow(i)
    local row = CreateFrame("Button", nil, list)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
    row:SetPoint("RIGHT")
    row:SetHeight(ROW - 1)
    row.back = row:CreateTexture(nil, "BACKGROUND")
    row.back:SetAllPoints()
    row.back:SetColorTexture(1, 0.76, 0.36, 0.07)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", 3, 0)
    row.name = W.Sized(W.Text(row))
    row.name:SetPoint("LEFT", 24, 0)
    row.name:SetPoint("RIGHT", -190, 0)
    for n, key in ipairs({ "total", "bank", "bags" }) do
        row[key] = W.Sized(W.Text(row))
        row[key]:SetPoint("RIGHT", -6 - (n - 1) * 60, 0)
        row[key]:SetJustifyH("RIGHT")
    end
    row:SetScript("OnClick", function(self) ns.Safe(rowClick, self) end)
    row:SetScript("OnEnter", function(self) ns.Safe(rowEnter, self) end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rows[i] = row
    return row
end

function Find.Draw()
    local flat = {}
    for _, item in ipairs(results) do
        local isOpen = open[item.key]
        if isOpen == nil then isOpen = #results <= 3 end
        flat[#flat + 1] = { item = item, open = isOpen }
        for _, holder in ipairs(isOpen and item.holders or {}) do flat[#flat + 1] = { item = item, holder = holder } end
    end
    offset = math.max(0, math.min(offset, #flat - ROWS))
    for i = 1, ROWS do
        local row, line = rows[i] or makeRow(i), flat[i + offset]
        row.line = line
        row:SetShown(line ~= nil)
        if line then
            local holder, bags, bank = line.holder, 0, 0
            row.back:SetShown(not holder)
            row.icon:SetShown(not holder)
            if holder then
                bags, bank = holder.bags, holder.bank
                row.name:SetText("     " .. Storage.ColoredName(holder.id))
                row.name:SetTextColor(1, 1, 1)
            else
                for _, h in ipairs(line.item.holders) do bags, bank = bags + h.bags, bank + h.bank end
                row.icon:SetTexture(Items.Info(line.item.id).icon)
                row.name:SetText((line.open and "- " or "+ ") .. line.item.name)
                row.name:SetTextColor(Items.Color(line.item.quality))
            end
            row.bags:SetText(bags)
            row.bank:SetText(bank)
            row.total:SetText(bags + bank)
        end
    end
    note:SetText(#results == 0 and "Nothing found in the bags and banks seen so far." or "")
    foot:SetText(#results .. (#results == 1 and " item" or " items")
        .. (#flat > ROWS and ("   lines %d to %d of %d"):format(offset + 1, math.min(#flat, offset + ROWS), #flat) or ""))
    local warnings = {}
    if #extra.noBank > 0 then
        warnings[1] = "Bank not seen: " .. table.concat(extra.noBank, ", ", 1, math.min(3, #extra.noBank))
            .. (#extra.noBank > 3 and " +" .. #extra.noBank - 3 or "")
    end
    if extra.unpriced > 0 then warnings[#warnings + 1] = extra.unpriced .. " without a price yet" end
    warn:SetText(table.concat(warnings, ".  "))
    pet:Say(#results == 0 and "quest" or "find", #results == 0 and "Not a crumb of it. Try a shorter word?"
        or #results == 1 and "Found it! Click the line to go there." or "I know I left it somewhere. One of these?")
    for key, button in pairs(buttons) do
        button:SetText(key == "type" and filters.kind or choiceOf(key, filters[key])[2])
    end
end

local function run()
    if not (frame and frame:IsShown()) then return end
    results, extra = Find.Search(box:GetText(), filters)
    Find.Draw()
end
local runSoon = ns.Debounce(0.15, run)

local function setFilter(key, value)
    filters[key] = value
    if key == "type" then filters.kind = nil end
    offset = 0
    run()
end

local function filterMenu(owner, key)
    local items = {}
    for _, choice in ipairs(FILTERS[key]) do
        items[#items + 1] = { text = choice[2], checked = function() return filters[key] == choice[1] end,
            func = function() setFilter(key, choice[1]) end }
    end
    if key == "type" and #extra.kinds > 1 then
        items[#items + 1] = { title = choiceOf("type", filters.type)[2] }
        for _, kind in ipairs(extra.kinds) do
            items[#items + 1] = { text = kind, checked = function() return filters.kind == kind end,
                func = function() filters.kind = filters.kind ~= kind and kind or nil run() end }
        end
    end
    W.Menu(owner, items)
end

local function use(saved)
    filters, offset = blank(saved.filters), 0
    box:SetText(saved.text or "")
    run()
end

local function savedMenu(owner)
    local items = { { title = "Ready-made" } }
    for _, saved in ipairs(READY_MADE) do items[#items + 1] = { text = saved.name, func = function() use(saved) end } end
    if #ns.db.searches > 0 then items[#items + 1] = { title = "Yours" } end
    for i, saved in ipairs(ns.db.searches) do
        items[#items + 1] = { text = saved.name, func = function()
            if IsShiftKeyDown() then table.remove(ns.db.searches, i) else use(saved) end
        end }
    end
    items[#items + 1] = { divider = true }
    items[#items + 1] = { text = "Save this search", func = function()
        local parts, keep = {}, {}
        if box:GetText() ~= "" then parts[1] = box:GetText() end
        for key, value in pairs(filters) do
            keep[key] = value
            if key == "kind" then parts[#parts + 1] = value
            elseif value ~= FILTERS[key][1][1] and key ~= "sort" then parts[#parts + 1] = choiceOf(key, value)[2] end
        end
        if #parts > 0 then table.insert(ns.db.searches, { name = table.concat(parts, ", "), text = box:GetText(), filters = keep }) end
    end }
    items[#items + 1] = { text = "Clear everything", func = function() use({}) end }
    if #ns.db.searches > 0 then items[#items + 1] = { title = "Shift-click one of yours to delete it" } end
    W.Menu(owner, items)
end

local function create()
    frame = W.Panel("PackRatFind", nil, "page")
    frame:SetSize(474, 446)
    frame:SetFrameStrata("MEDIUM")
    frame:SetToplevel(true)
    frame:EnableMouse(true)
    frame:EnableMouseWheel(true)
    frame:Hide()
    W.Movable(frame, frame, "find", { "CENTER", UIParent, "CENTER", 0, 0 })
    frame:Place()
    tinsert(UISpecialFrames, "PackRatFind")
    frame:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta * 3 Find.Draw() end)
    local title = W.Text(frame, "title")
    title:SetPoint("TOPLEFT", 14, -8)
    title:SetText("Find items on all characters")
    W.Close(frame)
    W.Junk(frame, { { "candle", "TOPRIGHT", -70, 45, 0.8 }, { "matches", "TOPRIGHT", -126, 31, 0.75, -4 },
        { "pile", "BOTTOMRIGHT", -60, 3, 0.9 }, { "red", "BOTTOMRIGHT", -124, -12, 0.75, 15 } })
    pet = ns.Mascot.Stand(frame)
    pet:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", -14, -12)

    box = W.Search("PackRatFindBox", frame, 330, "What are you looking for?")
    box:SetPoint("TOPLEFT", 14, -40)
    box:SetMaxLetters(255)
    box:HookScript("OnTextChanged", function() offset = 0 runSoon() end)
    box:HookScript("OnEnterPressed", function(self) self:ClearFocus() end)
    local saved = W.Button(frame, "Saved", 90, function(self) ns.Safe(savedMenu, self) end)
    saved:SetPoint("TOPRIGHT", -14, -40)
    for i, key in ipairs({ "who", "where", "type", "sort", "quality", "count", "worth" }) do
        local column, line = (i - 1) % 4, math.floor((i - 1) / 4)
        local b = W.Button(frame, "", 110, function(self) ns.Safe(filterMenu, self, key) end)
        b:SetPoint("TOPLEFT", 14 + column * 112, -70 - line * 24)
        buttons[key] = b
    end
    list = CreateFrame("Frame", nil, frame)
    list:SetPoint("TOPLEFT", 14, -138)
    list:SetPoint("BOTTOMRIGHT", -12, 26)
    for n, label in ipairs({ "Total", "Bank", "Bags" }) do
        local text = W.Text(frame, "label")
        text:SetPoint("BOTTOMRIGHT", list, "TOPRIGHT", -6 - (n - 1) * 60, 2)
        text:SetText(label)
    end
    note = W.Text(frame, "big")
    note:SetPoint("CENTER", list, "CENTER")
    foot = W.Text(frame)
    foot:SetPoint("BOTTOMLEFT", 14, 20)
    warn = W.Text(frame, "faint")
    warn:SetPoint("BOTTOMLEFT", 14, 5)
    warn:SetPoint("RIGHT", -12, 0)
    frame:SetScript("OnShow", function() ns.Safe(run) end)

    -- Shift-clicking an item while the box is active searches for it.
    local function linked(link)
        if frame:IsShown() and box:HasFocus() and Items.IDFromLink(link) then box:SetText(Items.IDFromLink(link)) end
    end
    if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", linked)
    elseif ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", linked) end
end

function ns.OpenFind(text)
    if not ns.db then return end
    if not frame then create() end
    frame:SetScale(ns.Get("windowScale") / 100)
    if text and text ~= "" then box:SetText(text) end
    if frame:IsShown() then run() else frame:Show() end
    if box:GetText() == "" then box:SetFocus() end
end

for _, event in ipairs({ "PACKRAT_STORAGE", "GET_ITEM_INFO_RECEIVED" }) do ns.On(event, runSoon) end
ns.Command("find", "find an item on any character: /packrat find [name]", function(text) ns.OpenFind(text) end)
