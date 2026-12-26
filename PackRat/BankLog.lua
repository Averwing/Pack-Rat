-- A short version of the guild bank's log and money log, on the game's own pages:
-- by day and by person, what they put in beside what they took out, with the
-- same things added up. A button switches back to the game's list.
local _, ns = ...
local Items, W = ns.Items, ns.W
local Log = {}
ns.BankLog = Log

local WIDTH, HEIGHT = 700, 308
local ROW, HEAD = 18, 24
local NAME, IN, OUT = 8, 170, 430 -- where the columns start
local WIDE = 250
local GREEN, RED = "|cff66dd66", "|cffff7766"

---------------------------------------------------------------- reading
-- Only the age is known: hours for the last day, days before that.
local function age(year, month, day, hour)
    year, month, day, hour = year or 0, month or 0, day or 0, hour or 0
    local days = year * 365 + month * 30 + day
    local label = year > 0 and (year == 1 and "1 year ago" or year .. " years ago") or month > 0 and (month == 1 and "1 month ago" or month .. " months ago")
        or day > 0 and (day == 1 and "1 day ago" or day .. " days ago") or "Last 24 hours"
    local ago = days > 0 and label or hour > 0 and (hour == 1 and "1 hour ago" or hour .. " hours ago") or "less than an hour ago"
    return days * 24 + hour, label, ago
end

-- { { label, people = { { name, cells = { [key] = { ... } }, order, lines } } } }, newest first.
local function groups(entries)
    table.sort(entries, function(a, b)
        if a.hours ~= b.hours then return a.hours < b.hours end
        return a.i > b.i
    end)
    local out, days = {}, {}
    for _, e in ipairs(entries) do
        local day = days[e.label]
        if not day then
            day = { label = e.label, people = {}, byName = {} }
            days[e.label], out[#out + 1] = day, day
        end
        local who = day.byName[e.name]
        if not who then
            who = { name = e.name, cells = {}, order = {}, lines = {} }
            day.byName[e.name], day.people[#day.people + 1] = who, who
        end
        who.lines[#who.lines + 1] = e
        if e.key then
            local cell = who.cells[e.key]
            if not cell then
                cell = { n = 0, entry = e }
                who.cells[e.key], who.order[#who.order + 1] = cell, cell
            end
            cell.n = cell.n + e.n
        end
    end
    return out
end

local function person(name) return name and not ns.Hidden(name) and name ~= "" and name or UNKNOWN or "Unknown" end

function Log.Items(tab)
    local entries = {}
    for i = 1, GetNumGuildBankTransactions(tab) or 0 do
        local kind, name, link, count, from, to, year, month, day, hour = GetGuildBankTransaction(tab, i)
        local hours, label, ago = age(year, month, day, hour)
        if link and not ns.Hidden(link) then
            local item = link:match("%[(.-)%]") or Items.Info(Items.IDFromLink(link)).name or "?"
            count = count or 1
            if count < 1 then count = 1 end
            local e = { i = i, name = person(name), hours = hours, label = label, ago = ago, link = link, item = item, count = count }
            if kind == "deposit" then e.key, e.n, e.did = item, count, "put in"
            elseif kind == "withdraw" then e.key, e.n, e.did = item, -count, "took out"
            else e.did, e.moved = "moved", from ~= to end -- only from one place to another
            entries[#entries + 1] = e
        end
    end
    return groups(entries)
end

local PURPOSE = { repair = "for repairs", withdrawForTab = "for a bank tab", buyTab = "for a bank tab", buyRename = "for a new guild name",
    refundRename = "back for the guild name", depositSummary = "from guild rewards" }
local GIVES = { deposit = true, depositSummary = true, refundRename = true }
-- Second and third: everything put in, everything taken out.
function Log.Money()
    local entries, put, took = {}, 0, 0
    for i = 1, GetNumGuildBankMoneyTransactions() or 0 do
        local kind, name, amount, year, month, day, hour = GetGuildBankMoneyTransaction(i)
        local hours, label, ago = age(year, month, day, hour)
        amount = amount or 0
        if amount > 0 and kind then
            local gives = GIVES[kind]
            if gives then put = put + amount else took = took + amount end
            entries[#entries + 1] = { i = i, name = kind == "depositSummary" and "The guild" or person(name), hours = hours, label = label, ago = ago,
                money = true, purpose = PURPOSE[kind], key = (gives and "+" or "-") .. (PURPOSE[kind] or ""), n = gives and amount or -amount,
                did = gives and "put in" or "took out" }
        end
    end
    return groups(entries), put, took
end

---------------------------------------------------------------- the page
local page, switch, body, scroll, foot
local rows, heads = {}, {}

local function cellTip(self)
    if self.link then W.Tooltip(self, self.link) GameTooltip:Show() end
end
local function makeCell(row, x)
    local c = CreateFrame("Button", nil, row)
    c:SetSize(WIDE, ROW)
    c:SetPoint("LEFT", x, 0)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(15, 15)
    c.icon:SetPoint("LEFT")
    c.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    c.label = W.Text(c)
    c:SetScript("OnEnter", cellTip)
    c:SetScript("OnLeave", function() GameTooltip:Hide() end)
    c:SetScript("OnClick", function(self) W.TryLink(self.link) end)
    function c:Fill(cell)
        self:SetShown(cell ~= nil)
        if not cell then return end
        local e = cell.entry
        self.link = e and e.link or nil
        self.icon:SetShown(self.link ~= nil)
        self.label:ClearAllPoints()
        self.label:SetPoint("LEFT", self.link and 20 or 0, 0)
        self.label:SetPoint("RIGHT")
        if cell.words then self.label:SetText("|cff9d8a6c" .. cell.words .. "|r") return end
        local color, n = cell.n > 0 and GREEN or RED, math.abs(cell.n)
        if e.money then
            self.label:SetText(Items.Money(n) .. (e.purpose and "  |cff9d8a6c" .. e.purpose .. "|r" or ""))
        else
            local item = Items.Info(Items.IDFromLink(e.link))
            self.icon:SetTexture(item.icon or 134400)
            local r, g, b = W.Readable(Items.Color(item.quality))
            self.label:SetText(("%s%d|r  |cff%02x%02x%02x%s|r"):format(color, n, r * 255, g * 255, b * 255, e.item))
        end
    end
    return c
end

local MOST = 20 -- lines in the tooltip
local function nameTip(self)
    local who = self.who
    if not who then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(who.name)
    for i, e in ipairs(who.lines) do
        if i > MOST then GameTooltip:AddLine("and " .. #who.lines - MOST .. " more", 0.6, 0.6, 0.6) break end
        GameTooltip:AddDoubleLine(e.did .. " " .. (e.money and Items.Money(math.abs(e.n)) .. (e.purpose and " " .. e.purpose or "")
            or e.count .. " " .. e.item), e.ago, 1, 1, 1, 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end
local function rowAt(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Frame", nil, body)
    row:SetSize(WIDTH - 24, ROW)
    row.shade = row:CreateTexture(nil, "BACKGROUND")
    row.shade:SetAllPoints()
    row.shade:SetColorTexture(1, 0.9, 0.7, 0.05)
    row.who = CreateFrame("Button", nil, row)
    row.who:SetSize(IN - NAME - 8, ROW)
    row.who:SetPoint("LEFT", NAME, 0)
    row.who.label = W.Text(row.who, "label")
    row.who.label:SetPoint("LEFT")
    row.who.label:SetPoint("RIGHT")
    row.who:SetScript("OnEnter", nameTip)
    row.who:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.put, row.took = makeCell(row, IN), makeCell(row, OUT)
    rows[i] = row
    return row
end
local function headAt(i)
    if heads[i] then return heads[i] end
    local h = CreateFrame("Frame", nil, body)
    h:SetSize(WIDTH - 24, HEAD)
    h.label = W.Text(h, "big")
    h.label:SetPoint("BOTTOMLEFT", NAME, 4)
    h.label:SetTextColor(unpack(W.GOLD))
    local line = h:CreateTexture(nil, "ARTWORK")
    line:SetPoint("BOTTOMLEFT", 4, 1)
    line:SetPoint("BOTTOMRIGHT", -4, 1)
    line:SetHeight(1)
    line:SetColorTexture(0.45, 0.34, 0.2, 0.8)
    heads[i] = h
    return h
end

local function build(bank)
    switch = W.Button(bank.Log, "", 130, function() ns.Set("guildShortLog", not ns.Get("guildShortLog")) end)
    switch:SetPoint("TOPLEFT", 24, -37)
    page = CreateFrame("Frame", "PackRatBankLog", bank.Log)
    page:SetSize(WIDTH + 14, HEIGHT)
    page:SetPoint("TOPLEFT", 22, -62)
    page:SetFrameLevel(bank.Log:GetFrameLevel() + 20)
    page:EnableMouse(true) -- the game's list is under it
    local back = page:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0.06, 0.045, 0.04, 1)
    for _, column in ipairs({ { NAME, "Who" }, { IN, GREEN .. "Put in|r" }, { OUT, RED .. "Took out|r" } }) do
        local t = W.Text(page, "label")
        t:SetPoint("TOPLEFT", column[1] + 4, -5)
        t:SetText(column[2])
    end
    foot = W.Text(page, "faint")
    foot:SetPoint("BOTTOMLEFT", NAME + 4, 5)
    scroll = W.Scroll("PackRatBankLogScroll", page)
    scroll:SetPoint("TOPLEFT", 4, -22)
    scroll:SetPoint("BOTTOMRIGHT", -20, 22)
    body = CreateFrame("Frame", nil, scroll)
    body:SetSize(WIDTH - 24, 10)
    scroll:SetScrollChild(body)
end

local shownFor
local function draw()
    local bank = GuildBankFrame
    if not ns.db or not bank or not bank.Log or not bank.Log:IsVisible() then return end
    if bank.mode ~= "log" and bank.mode ~= "moneylog" then return end
    if not page then build(bank) end
    local short = ns.Get("guildShortLog")
    switch:SetText(short and "Show every line" or "Show it short")
    page:SetShown(short and true or false)
    if not short then return end
    local money = bank.mode == "moneylog"
    local list, put, took
    if money then list, put, took = Log.Money() else list = Log.Items(GetCurrentGuildBankTab()) end
    local y, r, h = 0, 0, 0
    for _, day in ipairs(list) do
        h = h + 1
        local head = headAt(h)
        head:SetPoint("TOPLEFT", 0, -y)
        head.label:SetText(day.label)
        head:Show()
        y = y + HEAD
        for p, who in ipairs(day.people) do
            local ins, outs = {}, {}
            for _, cell in ipairs(who.order) do
                if cell.n > 0 then ins[#ins + 1] = cell elseif cell.n < 0 then outs[#outs + 1] = cell end
            end
            if #ins + #outs == 0 then ins[1] = { words = #who.order > 0 and "put in and took out the same" or "only moved things around" } end
            for i = 1, math.max(#ins, #outs) do
                r = r + 1
                local row = rowAt(r)
                row:SetPoint("TOPLEFT", 0, -y)
                row.shade:SetShown(p % 2 == 0)
                row.who.who = who
                row.who.label:SetText(i == 1 and who.name or "")
                row.put:Fill(ins[i])
                row.took:Fill(outs[i])
                row:Show()
                y = y + ROW
            end
        end
    end
    for i = r + 1, #rows do rows[i]:Hide() end
    for i = h + 1, #heads do heads[i]:Hide() end
    body:SetHeight(math.max(10, y))
    scroll:Fit(y)
    local which = money and "money" or GetCurrentGuildBankTab()
    if which ~= shownFor then shownFor = which scroll.bar:SetValue(0) end
    if #list == 0 then foot:SetText("Nothing in this log yet.")
    elseif money then foot:SetText("Together:  " .. GREEN .. "in|r " .. Items.Money(put) .. "   " .. RED .. "out|r " .. Items.Money(took)
        .. "     Point at a name for every line.")
    else foot:SetText("The same items are added up. Point at a name for every line.") end
end
Log.Draw = draw
local soon = ns.Debounce(0.05, draw)

local hooked
local function hook()
    if hooked or not GuildBankFrame or not GuildBankFrame.Log then return end
    hooked = true
    for _, name in ipairs({ "GuildBankFrame_UpdateLog", "GuildBankFrame_UpdateMoneyLog" }) do
        if _G[name] then hooksecurefunc(name, soon) end
    end
    GuildBankFrame.Log:HookScript("OnShow", soon)
    if GuildBankFrame.Update then hooksecurefunc(GuildBankFrame, "Update", soon) end
end
ns.On("GUILDBANKFRAME_OPENED", function() C_Timer.After(0.1, function() ns.Safe(hook) soon() end) end)
for _, event in ipairs({ "GUILDBANKLOG_UPDATE", "GET_ITEM_INFO_RECEIVED" }) do ns.On(event, soon) end
ns.On("PACKRAT_SETTING", function(key) if key == "guildShortLog" then draw() end end)
