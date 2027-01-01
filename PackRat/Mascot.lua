-- Stash, the pack rat. He stands under the windows, on the pocket, and has
-- something to say about what is on the page.
local ADDON, ns = ...
local Items, W = ns.Items, ns.W
local Mascot = {}
ns.Mascot = Mascot

local SHEET, CELL = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\Mascots", 170
-- In the order they are drawn in Textures/Mascots.tga, 3 in a row.
local POSES = {}
for i, pose in ipairs({ "bank", "bags", "rolls", "everyone", "find", "drop", "lock", "quest", "sleep" }) do POSES[pose] = i - 1 end

local function crop(t, sheet, wide, row, i)
    local x, y = i % row * CELL, math.floor(i / row) * CELL
    t:SetTexture(sheet)
    t:SetTexCoord(x / wide, (x + CELL) / wide, y / wide, (y + CELL) / wide)
    W.Smooth(t)
end

-- In a guild he wears its tabard, whatever he is doing. Textures/GuildRat.tga has
-- three cells for each pose: him in a black tabard, and the light of the cloth and
-- of its trim, which are added in the guild's colors. The emblem is the game's.
local GUILD_SHEET = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\GuildRat"
local GUILD_POSES = {}
for i, pose in ipairs({ "bank", "bags", "rolls", "everyone", "find", "drop", "lock", "quest", "sleep", "guild" }) do GUILD_POSES[pose] = (i - 1) * 3 end
-- Middle and size of the emblems, in parts of the picture.
local function spot(x, y, size) return { (1 + 168 * (x + 8) / 216) / 170, (1 + 168 * (y + 8) / 216) / 170, size * 168 / 216 / 170 } end
local SPOTS = { bank = { spot(100, 115, 23) }, bags = { spot(99, 151, 29) }, rolls = { spot(88, 148, 36) },
    everyone = { spot(101, 89, 16), spot(57, 141, 13), spot(149, 141, 13) }, find = { spot(102, 149, 36) }, drop = { spot(86, 154, 36) },
    lock = {}, quest = {}, sleep = { spot(135, 112, 23) }, guild = { spot(101, 148, 38) } }
-- "stall": at his market stall, "guildstall": the same all in the guild's colors, for its leader and
-- officers. Textures/Stall.tga has cells of 256, 4 in a row: in his apron, then the three as above of each.
local STALL = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\Stall"
local STALLS = { stall = 1, guildstall = 4 }
SPOTS.stall = { { 0.489, 0.622, 0.082 } }
SPOTS.guildstall = { { 0.5, 0.812, 0.115 } }
local function stall(t, n)
    local x, y = n % 4 / 4, math.floor(n / 4) / 2
    t:SetTexture(STALL)
    t:SetTexCoord(x, x + 0.25, y, y + 0.5)
    W.Smooth(t)
end
local EMBLEMS, EMBLEM, IN_ROW = "Interface\\GuildFrame\\GuildEmblemsLG_01", 1 / 16, 16
local PLAIN, PLAIN_TRIM = { 0.62, 0.17, 0.11 }, { 0.9, 0.75, 0.4 } -- no tabard designed yet: the red of his scarf

-- On holidays he wears something for it and has other things to say, and the day after he is
-- himself again. Textures/Holiday.tga: cells of 128, 4 in a row, in this order.
local PARTY = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\Holiday"
local HATS = { newyear = 0, lunar = 1, love = 2, noble = 3, midsummer = 4, harvest = 5, hallow = 6, winter = 7 }
local LUNAR = { [2027] = { 2, 6 }, [2028] = { 1, 26 }, [2029] = { 2, 13 }, [2030] = { 2, 3 }, [2031] = { 1, 23 }, [2032] = { 2, 11 },
    [2033] = { 1, 31 }, [2034] = { 2, 19 }, [2035] = { 2, 8 }, [2036] = { 1, 28 }, [2037] = { 2, 15 }, [2038] = { 2, 4 } } -- Chinese New Year
local function easter(y)
    local a, b, c = y % 19, math.floor(y / 100), y % 100
    local h = (19 * a + b - math.floor(b / 4) - math.floor((b - math.floor((b + 8) / 25) + 1) / 3) + 15) % 30
    local l = (32 + 2 * (b % 4) + 2 * math.floor(c / 4) - h - c % 4) % 7
    local m = h + l - 7 * math.floor((a + 11 * h + 22 * l) / 451) + 114
    return math.floor(m / 31), m % 31 + 1
end
local function dayOfYear(y, month, day)
    if month > 2 then day = day - ((y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0)) and 1 or 2) end
    return day + math.floor((367 * month - 362) / 12)
end
-- The same days every year: first and last day, as month * 100 + day.
local FIXED = { { 1231, 1231, "newyear" }, { 101, 102, "newyear" }, { 211, 215, "love" }, { 621, 704, "midsummer" },
    { 922, 928, "harvest" }, { 1018, 1031, "hallow" }, { 1215, 1230, "winter" } }
-- Which holiday it is, if any, and the year it is about.
function Mascot.Holiday(now)
    if not ns.Get("holidays") then return end
    local d = date("*t", now or time())
    local function since(month, day) return dayOfYear(d.year, d.month, d.day) - dayOfYear(d.year, month, day) end
    local moon = LUNAR[d.year] and since(unpack(LUNAR[d.year]))
    if moon and math.abs(moon) <= 1 then return "lunar", d.year end -- Valentine's can be the same week
    for _, h in ipairs(FIXED) do
        local today = d.month * 100 + d.day
        if today >= h[1] and today <= h[2] then return h[3], d.month == 12 and h[3] == "newyear" and d.year + 1 or d.year end
    end
    if moon and moon >= -4 and moon <= 9 then return "lunar", d.year end
    local egg = since(easter(d.year))
    if egg >= -2 and egg <= 7 then return "noble", d.year end
end
-- How much lower he stands under a window, so that his hat leaves the words above him readable.
local TALL = { newyear = 34, lunar = 8, love = 20, noble = 30, midsummer = 24, harvest = 4, hallow = 28, winter = 10 }
-- Top of his head in the drawing of each pose, and how big the head is.
local HEADS = { bank = { 100, 12.4, 0.82 }, bags = { 98, 53.2, 0.84 }, rolls = { 86, 30, 1 }, find = { 100, 30, 1 }, drop = { 84, 36, 1 },
    lock = { 100, 30, 1 }, quest = { 100, 30, 1 }, sleep = { 72.7, 54.3, 0.78 }, guild = { 100, 30, 1 } }
local FAMILY = { { 100, 15.8, 0.66 }, { 56, 80, 0.6 }, { 148, 80, 0.6 } }
local function dress(suit, art, parent, pose)
    local hat = HATS[Mascot.Holiday() or ""]
    local heads = not hat and {} or pose == "everyone" and FAMILY or { HEADS[pose] or HEADS.bank }
    suit.hats, suit.worn = suit.hats or {}, #heads
    for n, head in ipairs(heads) do
        local t = suit.hats[n]
        if not t then
            t = parent:CreateTexture(nil, "OVERLAY", nil, 4)
            t:SetTexture(PARTY)
            W.Smooth(t)
            suit.hats[n] = t
        end
        local wide = art:GetWidth()
        local x, y, size -- in parts of the picture
        if STALLS[pose] then x, y, size = 0.489, 0.267, 0.3
        else x, y, size = (1 + 168 * (head[1] + 8) / 216) / 170, (1 + 168 * (head[2] + 8) / 216) / 170, head[3] * 120 * 168 / 216 / 170 end
        t:SetSize(wide * size, wide * size)
        t:ClearAllPoints()
        -- The head's top is 88 of 120 down in the picture of the hat.
        t:SetPoint("CENTER", art, "TOPLEFT", wide * x, -wide * (y - size * (88 / 120 - 0.5)))
        t:SetTexCoord(hat % 4 / 4, hat % 4 / 4 + 0.25, math.floor(hat / 4) / 2, math.floor(hat / 4) / 2 + 0.5)
        t:Show()
    end
    for n = #heads + 1, #suit.hats do suit.hats[n]:Hide() end
end

local suits = {} -- [picture of him] = { cloth, trim, emblems, pose, parent }
local function wear(art, parent, pose)
    local suit = suits[art]
    if not suit then
        suit = { emblems = {}, parent = parent }
        suits[art] = suit
    end
    local on = IsInGuild() and true or false
    if STALLS[pose] then pose = on and ns.GuildTools.Allowed() and "guildstall" or "stall" end
    suit.pose = pose
    suit.on = on
    dress(suit, art, parent, pose)
    if not on then
        if STALLS[pose] then stall(art, 0) else crop(art, SHEET, 512, 3, POSES[pose] or POSES.bank) end
        if suit.cloth then suit.cloth:Hide() suit.trim:Hide() end
        for _, emblem in ipairs(suit.emblems) do emblem:Hide() end
        return
    end
    if not suit.cloth then
        for n, part in ipairs({ "cloth", "trim" }) do
            local t = parent:CreateTexture(nil, "OVERLAY", nil, n)
            t:SetAllPoints(art)
            t:SetBlendMode("ADD")
            suit[part] = t
        end
    end
    local cell = GUILD_POSES[pose]
    for n, t in ipairs({ art, suit.cloth, suit.trim }) do
        if STALLS[pose] then stall(t, STALLS[pose] + n - 1) else crop(t, GUILD_SHEET, 1024, 6, cell + n - 1) end
    end
    local ok, tabard = pcall(function() return C_GuildInfo.GetGuildTabardInfo("player") end)
    tabard = ok and tabard and tabard.emblemFileID and tabard.backgroundColor and tabard or nil
    if tabard then
        suit.cloth:SetVertexColor(tabard.backgroundColor:GetRGB())
        suit.trim:SetVertexColor(tabard.borderColor:GetRGB())
    else
        suit.cloth:SetVertexColor(unpack(PLAIN))
        suit.trim:SetVertexColor(unpack(PLAIN_TRIM))
    end
    suit.cloth:Show()
    suit.trim:Show()
    local spots = tabard and SPOTS[pose] or {}
    for n, place in ipairs(spots) do
        local emblem = suit.emblems[n]
        if not emblem then
            emblem = parent:CreateTexture(nil, "OVERLAY", nil, 3)
            emblem:SetTexture(EMBLEMS)
            suit.emblems[n] = emblem
        end
        local size = art:GetWidth()
        emblem:SetSize(size * place[3], size * place[3] * 1.1)
        emblem:ClearAllPoints()
        emblem:SetPoint("CENTER", art, "TOPLEFT", size * place[1], -size * place[2])
        local style = tabard.emblemStyle or 0
        local x, y = style % IN_ROW * EMBLEM, math.floor(style / IN_ROW) * EMBLEM
        emblem:SetTexCoord(x, x + EMBLEM, y, y + EMBLEM)
        emblem:SetVertexColor(tabard.emblemColor:GetRGB())
        emblem:Show()
    end
    for n = #spots + 1, #suit.emblems do suit.emblems[n]:Hide() end
end
Mascot.Suits = suits
local function hideSuit(art, hide)
    local suit = suits[art]
    for n, hat in ipairs(suit and suit.hats or {}) do hat:SetShown(not hide and n <= suit.worn) end
    if not suit or not suit.on then return end
    suit.cloth:SetShown(not hide)
    suit.trim:SetShown(not hide)
    for n, emblem in ipairs(suit.emblems) do emblem:SetShown(not hide and n <= #(SPOTS[suit.pose] or {})) end
end
-- Joined or left a guild, or it has a new tabard.
local all = {}
local changeAll = ns.Debounce(0.2, function()
    for _, m in ipairs(all) do m:Duck() end
    for art, suit in pairs(suits) do
        wear(art, suit.parent, suit.pose)
        if not art:IsShown() then hideSuit(art, true) end
    end
end)
for _, event in ipairs({ "PLAYER_GUILD_UPDATE", "GUILDTABARD_UPDATE", "GUILD_RANKS_UPDATE" }) do ns.On(event, changeAll) end
-- Midnight can pass while you play.
local today
ns.Every(60, function()
    if not ns.db then return end
    local holiday = Mascot.Holiday() or false
    if today ~= nil and today ~= holiday then Mascot.Fresh() changeAll() end
    today = holiday
end)

-- With a board to speak from. Hangs from the given corner of a window.
function Mascot.Stand(parent)
    local m = CreateFrame("Frame", nil, parent)
    m:SetSize(300, 90)
    m.scrap = W.Panel(nil, m)
    m.scrap:SetPoint("TOPLEFT", 78, -18)
    m.scrap:SetSize(214, 52)
    m.scrap:SetFrameLevel(m:GetFrameLevel())
    local top = CreateFrame("Frame", nil, m) -- he stands in front of the board
    top:SetAllPoints()
    top:SetFrameLevel(m:GetFrameLevel() + 2)
    m.art = top:CreateTexture(nil, "OVERLAY")
    m.art:SetSize(98, 98)
    m.art:SetPoint("TOPLEFT", -8, 8)
    m.name = W.Text(top, "head")
    m.name:SetPoint("TOPLEFT", 96, -17)
    m.name:SetText("Stash")
    m.line = W.Text(top, "text")
    m.line:SetPoint("TOPLEFT", 96, -37)
    m.line:SetWidth(192)
    m.line:SetWordWrap(true)
    m.line:SetJustifyV("TOP")
    -- One long board, so that he fits under a whole window. The words stand
    -- behind his name.
    function m:Plank(width)
        self:SetWidth(width)
        self.scrap:ClearAllPoints()
        self.scrap:SetPoint("TOPLEFT", 78, -34)
        self.scrap:SetSize(width - 78, 36)
        self.name:ClearAllPoints()
        self.name:SetPoint("LEFT", self.scrap, "LEFT", 20, 0)
        self.line:ClearAllPoints()
        self.line:SetPoint("LEFT", self.name, "RIGHT", 12, 0)
        self.line:SetWidth(width - 180)
        self.line:SetJustifyV("MIDDLE")
    end
    -- He hangs under a window.
    function m:Under(window, x, y)
        self.under = { window, x, y }
        self:Duck()
    end
    function m:Duck()
        if not self.under then return end
        local window, x, y = unpack(self.under)
        self:ClearAllPoints()
        self:SetPoint("TOPLEFT", window, "BOTTOMLEFT", x, y - (TALL[Mascot.Holiday() or ""] or 0))
    end
    function m:Say(pose, line)
        self:Duck()
        self:SetShown(ns.Get("mascot"))
        wear(self.art, top, pose)
        self.pose = pose
        self.line:SetText(line)
    end
    all[#all + 1] = m
    return m
end

-- Just him, sitting on the edge of something small.
function Mascot.Sit(parent, size)
    local t = parent:CreateTexture(nil, "OVERLAY")
    t:SetSize(size, size)
    function t:Pose(pose)
        if self.pose ~= pose then wear(self, parent, pose) self.pose = pose end
        self:SetShown(ns.Get("mascot"))
        hideSuit(self, not ns.Get("mascot"))
    end
    return t
end

-- He also stands on top of the game's own guild bank window, in the same
-- tabard. Click him for Pack Rat's page about it.
local guard
local function onGuildBank()
    local bank = GuildBankFrame
    if not bank or not ns.db then return end
    if not guard then
        guard = CreateFrame("Button", nil, bank)
        guard:SetSize(80, 82)
        guard:SetScale(0.92) -- there is about 100 high above the window
        guard:SetPoint("BOTTOMLEFT", bank, "TOPLEFT", 22, -2)
        guard:SetFrameLevel(bank:GetFrameLevel() + 20)
        guard.art = guard:CreateTexture(nil, "OVERLAY")
        guard.art:SetSize(98, 98)
        guard.art:SetPoint("BOTTOM", 0, -9)
        guard:SetScript("OnClick", function() ns.ShowWindow("guild") end)
        guard:SetScript("OnEnter", function(self)
            W.Hint(self, "Stash", "Keeping an eye on the hoard. Everyone in the guild with Pack Rat sees what is here now.",
                "Click: open Pack Rat's guild bank page.")
        end)
        guard:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    guard:SetShown(ns.Get("mascot"))
    wear(guard.art, guard, "guild")
end
-- The game may still be loading its window at the first event.
local dressSoon = ns.Debounce(0.1, onGuildBank)
for _, event in ipairs({ "PACKRAT_GUILD", "PLAYER_GUILD_UPDATE", "GUILDTABARD_UPDATE" }) do ns.On(event, dressSoon) end

-- And on top of the game's own bank window, with what to sell and what to get rid
-- of. In a guild he wears its tabard, without one his usual scarf.
local banker, tips
local VERBS = { learn = "Learn", toss = "Get rid of", sell = "Sell", auction = "Auction", disenchant = "Disenchant", fill = "Fill", hand = "Hand in", open = "Open", send = "Send on" }
local HEADS = { learn = "Learn", toss = "Get rid of", sell = "Sell to a vendor", auction = "Take to the auction house", disenchant = "Disenchant",
    fill = "Fill, you have what it takes", hand = "Hand in", open = "Open", send = "Send to another character" }
local SHOWN = 6 -- of each kind, in the list
function Mascot.BankLine(list)
    if not list then return "Let me count what's in here..." end
    if #list == 0 then return Mascot.Tidy() end
    local first = list[1]
    local line = VERBS[first.kind] .. " " .. (Items.Info(first.id).name or "something") .. "."
    if #list == 1 then return line end
    return line .. (" And %d more, point at me."):format(#list - 1)
end
local function showTips(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:AddLine("Stash's advice for your bank")
    local kind, n, more = nil, 0, 0
    local function rest() if more > 0 then GameTooltip:AddLine("  and " .. more .. " more", 0.6, 0.6, 0.6) end end
    for _, tip in ipairs(tips or {}) do
        if tip.kind ~= kind then
            rest()
            kind, n, more = tip.kind, 0, 0
            GameTooltip:AddLine(HEADS[kind], 1, 0.82, 0.4)
        end
        n = n + 1
        if n > SHOWN then more = more + 1
        else
            local r, g, b = Items.Color(Items.Info(tip.id).quality)
            GameTooltip:AddDoubleLine("  " .. Items.Info(tip.id).name .. (tip.count > 1 and " x" .. tip.count or ""), tip.why or "", r, g, b, 0.8, 0.8, 0.8)
        end
    end
    rest()
    if not tips or #tips == 0 then GameTooltip:AddLine("Nothing to sell or get rid of.", 1, 1, 1) end
    GameTooltip:AddLine("Click: open Pack Rat's bank page.", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end
local function onBank()
    local bank = BankFrame
    if not ns.db or not ns.Storage.bankOpen or not bank or not bank.GetFrameLevel then return end
    if not banker then
        banker = Mascot.Stand(bank)
        banker:SetScale(0.92)
        banker:SetSize(410, 76)
        banker:SetPoint("BOTTOMLEFT", bank, "TOPLEFT", 66, 5)
        banker:SetFrameLevel(bank:GetFrameLevel() + 20)
        banker.scrap:SetSize(330, 52)
        banker.line:SetWidth(302)
        banker:EnableMouse(true)
        banker:SetScript("OnEnter", showTips)
        banker:SetScript("OnLeave", function() GameTooltip:Hide() end)
        banker:SetScript("OnMouseUp", function() ns.ShowWindow("bank") end)
    end
    if not banker.pose then banker:Say("bank", Mascot.BankLine(nil)) end
    ns.Slowly("banktips", function()
        tips = ns.Cleanup.BankTips()
        banker:Say(tips and #tips > 0 and "drop" or "bank", Mascot.BankLine(tips))
    end)
end
local bankSoon = ns.Debounce(0.2, onBank)
for _, event in ipairs({ "PACKRAT_BANK", "PACKRAT_STORAGE", "PACKRAT_QUESTS", "PACKRAT_KEEP", "PACKRAT_SETTING", "GET_ITEM_INFO_RECEIVED",
    "PLAYER_GUILD_UPDATE", "GUILDTABARD_UPDATE", "AUCTION_HOUSE_CLOSED" }) do ns.On(event, bankSoon) end

-- What he says when there is nothing to report. He picks another line for every
-- page and every time the window opens, and keeps to it while it is open.
local CHATTER = {
    raids = { "Raid night! Here's what we still need to gather.", "Bring herbs. I'll bring the snacks.", "A full pantry wins raids. Let's fill it." },
    rolls = { "Lucky or not, I wrote it all down.", "The dice and I are on good terms. Mostly.", "Need, greed or pass. I vote cheese." },
    guild = { "The guild's hoard! Whoever peeks last tells the rest of us.", "Sharing is caring. I still count every coin.",
        "One big nest for the whole guild." },
    everyone = { "The whole family's treasure, all in one book.", "Every nest you own, side by side.", "So many pockets, so little cheese." },
    bank = { "Everything is where you left it. I checked twice.", "Safe and sound, right down to the last button.",
        "No moths, no holes, no thieves. Just me.", "A tidy nest is a happy nest.", "I'd guard this with my tail.",
        "Not a crumb missing. Well, maybe one crumb." },
    alt = { "%s's nest. I keep my paws off it.", "I look after %s's things too.", "%s left this with me. Good choice.",
        "Need something from %s? Have a look." },
    tidy = { "Looks tidy! Nothing in here to sell or get rid of.", "Nothing to toss. My paws can rest.", "All good stuff in here. I'd keep it all." },
}
-- On a holiday he says these instead. First the greeting, which also goes before what he says about other things.
local PARTIES = {
    newyear = { "Happy New Year!", "Happy %d! New year, tidy bags.", "My resolution: keep less junk. Starting tomorrow.", "Happy New Year! May every roll be a 100.",
        "I counted down from ten. Then I counted your coins.", "New year, same cheese. Lovely.", "Happy New Year! Everything from last year is still here." },
    lunar = { "Happy Chinese New Year!", "Happy Chinese New Year! It's the year of the %s.", "The rat came first in the great race. Just saying.",
        "Red is lucky. So is a full bank.", "Lanterns up, bags tidy. Good luck to us all!", "May your bags be full and your repair bills small.",
        "Happy Lunar Festival! Honor the elders, mind the fireworks." },
    love = { "Happy Valentine's!", "Love is in the air. Or is that cheese?", "I love every single thing in here.", "Roses are nice. Have you tried hoarding?",
        "My heart's as full as your bank.", "I kept you something sweet. I ate it. Sorry." },
    noble = { "Happy Noblegarden!", "I hid the eggs. I forgot where.", "These ears are new. Do they suit me?", "Found an egg! No, that's a potion.",
        "Spring cleaning! I'll hold the chocolate.", "All my eggs in one bank." },
    midsummer = { "Happy Midsummer!", "My hat is on fire. It's meant to be.", "Dance round the fire, then sort your bags.", "Warm nights, full bags. Perfect.",
        "Mind the flames near the cloth, please.", "Honor the fire! From over there." },
    harvest = { "Happy harvest!", "A good harvest! The pantry's filling up.", "Apples, bread, cheese. Mostly cheese.", "We reap what we loot.",
        "Time to stock up for winter.", "Thank you for another year of good finds." },
    hallow = { "Happy Hallow's End!", "Boo! Did I scare you? I scared me.", "Trick or treat! I take cheese.", "The only thing haunting this bank is me.",
        "Something rustled in your bags. Oh, it was me.", "I'm a witch. I made the junk vanish. Almost." },
    winter = { "Merry Winter Veil!", "I checked the list twice. It's all here.", "Snow outside, treasure inside.", "I wrapped it all up, then unwrapped it again.",
        "Cookies for Greatfather Winter. I only had one.", "All I want is one more bag slot.", "Merry Winter Veil! No peeking at the presents." },
}
local ANIMALS = { [0] = "rat", "ox", "tiger", "rabbit", "dragon", "snake", "horse", "goat", "monkey", "rooster", "dog", "pig" }
Mascot.Parties = PARTIES
local function greeting()
    local lines = PARTIES[Mascot.Holiday() or ""]
    return lines and lines[1] .. " " or ""
end
local MERRY = { raids = true, rolls = true, guild = true, everyone = true, bank = true }
local picked, lastPick = {}, {}
function Mascot.Fresh() picked = {} end
local function chat(kind, key)
    local holiday, year = Mascot.Holiday()
    if holiday and MERRY[kind] then
        local lines = PARTIES[holiday]
        local pick = picked[kind .. holiday]
        if not pick then
            pick = math.random(2, #lines)
            if pick == lastPick[holiday] then pick = pick % #lines + 1 end
            pick = math.max(pick, 2)
            picked[kind .. holiday], lastPick[holiday] = pick, pick
        end
        return (lines[pick]:gsub("%%d", year):gsub("%%s", ANIMALS[(year - 4) % 12]))
    end
    key = kind .. (key or "")
    if not picked[key] then
        local n = #CHATTER[kind]
        local pick = math.random(n)
        if pick == lastPick[kind] then pick = pick % n + 1 end -- not the same twice in a row
        picked[key], lastPick[kind] = pick, pick
    end
    return CHATTER[kind][picked[key]]
end

function Mascot.Tidy() return greeting() .. chat("tidy") end

-- What he does and says on each page of the main window: first what is worth
-- knowing, else some chatter.
-- place: the saved bags or bank on the page, if there is one.
local CROWDED = 5 -- free slots
function Mascot.Remark(view, everyone, place, mine, who)
    if view == "rolls" then
        return "rolls", #ns.db.rolls == 0 and "No dice yet. Go hit something shiny." or chat("rolls")
    end
    if view == "guild" then
        if not IsInGuild() then return "sleep", "No guild, no guild bank. More cheese for me." end
        return "guild", place and (ns.Spotted and ns.Spotted.Line() or chat("guild")) or "Open the guild bank once, and I'll spread the word."
    end
    if view == "raids" then return "find", chat("raids") end
    if view == "gear" then return "find", "I sniffed around the dungeons. Here's what beats what you wear." end
    if everyone then return "everyone", chat("everyone") end
    if mine and not ns.Storage.bankOpen and Items.FreeSlots() <= ns.Get("cleanupFree") then
        local best = ns.Cleanup.Toss(1)[1]
        if best then return "drop", "Bags are filling up! I'd toss the " .. (Items.Info(best.id).name or "something") .. "." end
        return "drop", "Bags are filling up, and I can't part with any of it."
    end
    if not place then return "sleep", "Visit a banker once. Then I'll remember every bit of it." end
    if place.doubt then return "find", "Some of this was still loading. Look again at a banker." end
    if mine and ns.Storage.bankOpen then return "bank", "The vault's open! I'm counting as you go." end
    local free = ns.Storage.Free(place)
    if mine and free and free <= CROWDED then
        return "bank", free == 0 and "Your bank is full to the roof! Time to clear something out."
            or ("Only %d free %s left in your bank. It's getting cozy."):format(free, free == 1 and "slot" or "slots")
    end
    if not mine then
        local char = ns.Storage.Char(who)
        return "bags", greeting() .. (chat("alt", who):gsub("%%s", function() return char and char.name or "Someone" end))
    end
    return "bank", chat("bank")
end

ns.On("PACKRAT_SETTING", function(key)
    if key == "holidays" then Mascot.Fresh() changeAll() end
    if key == "mascot" then for _, m in ipairs(all) do m:SetShown(ns.Get("mascot")) end dressSoon() end
end)

---------------------------------------------------------------- the auction house
-- On top of the auction house he asks for today's prices, with a button to get them,
-- and then says what in your bags is worth putting up.
local crier, scanning, under
local FRESH, OLD = 12 * 3600, 7 * 86400 -- seconds a scan counts as new, and after which he asks for another
local function worthIt()
    local list, total, count = ns.Cleanup.Auctions(SHOWN)
    if count == 0 then return greeting() .. "Nothing in your bags is worth auctioning right now." end
    return ("%d %s in your bags %s worth auctioning, about %s. See the What to sell tab."):format(count, count == 1 and "thing" or "things", count == 1 and "is" or "are", Items.ShortMoney(total))
end
local function cry(pose, line)
    crier:Say(pose, line)
    crier.art:Hide() -- here he stands in his stall
    hideSuit(crier.art, true)
    crier.scan:SetEnabled(not scanning)
    crier.check:SetEnabled(not scanning)
    -- The second button makes him a wider board.
    local more = ns.Prices.CanCheck()
    crier.check:SetShown(more)
    crier:SetWidth(more and 700 or 600)
    crier.scrap:SetWidth(more and 620 or 520)
    crier.line:SetPoint("LEFT", crier.scrap, "LEFT", more and 196 or 96, 0)
end
-- Somebody else has a line for him, while he is not busy.
function Mascot.AtAuction(pose, line) if crier and not scanning and crier:IsVisible() then cry(pose, line) end end
local function greet()
    if scanning then return end
    local last = ns.Prices.Scanned()
    if not last then cry("find", "Can you update me with the current prices? Click Scan, it takes a moment.")
    elseif time() - last > OLD then cry("find", ("My prices are from %s, so I can only guess. Can you update me?"):format((ns.Storage.When(last):gsub("^on ", ""))))
    elseif time() - last > FRESH then cry("bags", worthIt() .. (" Going by my prices from %s."):format((ns.Storage.When(last):gsub("^on ", ""))))
    else cry("bags", worthIt()) end
end
local advice -- what he found out about your own things, while he reads the rest
local function tell(what, part)
    if not crier then return end
    if what == "start" then
        scanning, advice = true, nil
        cry("find", "On it! Your own things first, that's quick.")
    elseif what == "mine" then
        advice = worthIt()
        cry("bags", advice .. " I'm reading the rest now.")
    elseif what == "progress" and advice then
        cry("bags", advice .. (part and (" The rest: %d%%."):format(math.floor(part * 100)) or " I'm reading the rest now."))
    elseif what == "stopped" then
        scanning = false
        cry("bags", advice or "I stopped, so that you can search. Click Scan when you're done.")
    elseif what == "progress" then
        scanning = true
        cry("find", part and ("Reading prices... %d%%. Keep this window open."):format(math.floor(part * 100)) or "Reading prices... Keep this window open.")
    elseif what == "done" then
        scanning = false
        cry("bags", "Thanks, all up to date!")
        C_Timer.After(1.5, function() if not scanning and crier:IsVisible() then ns.Safe(function() cry("bags", "Thanks, all up to date! " .. worthIt()) end) end end)
    elseif what == "failed" then
        scanning = false
        cry("sleep", "I didn't get to the end of it. Shall we try again?")
    elseif what == "wait" then cry("bags", ("I just looked. The game lets me look again in %d min."):format(part))
    elseif what == "busy" then cry("find", "The auctioneer is busy. Try again in a moment.") end
end
local function tellUnder(what, part)
    if not crier then return end
    if what == "start" or what == "progress" then
        scanning = true
        cry("find", part and ("Comparing your auctions... %d%%. Keep this window open."):format(math.floor(part * 100)) or "Let me look at your auctions. Keep this window open.")
        return
    end
    scanning = false
    if what == "none" then under = nil cry("sleep", "You have nothing up for auction.")
    elseif what == "done" then
        under = part.under
        ns.SellList.Under(under)
        local missed = part.skipped > 0 and (" I got no answer for %d."):format(part.skipped) or ""
        if #under > 0 then cry("drop", ("Somebody is cheaper on %d of your auctioned items. Point at me to see which."):format(#under) .. missed)
        elseif part.kinds > 0 then cry("bags", "Nobody is cheaper than you." .. missed)
        else cry("sleep", "The auctioneer didn't answer. Try again in a moment.") end
    elseif what == "failed" then cry("sleep", "I didn't get to the end of it. Shall we try again?")
    else cry("find", "The auctioneer is busy. Try again in a moment.") end
end
-- Other addons that scan the auction house. Asked once whether Stash should replace the one
-- that is there. TradeSkillMaster is not among them: it does far more than he can.
local SCANNERS = { "Auctionator", "Auc-Advanced", "aux-addon", "AuctionFaster", "Auctipus", "AuctionLite" }
local function scanner()
    for _, name in ipairs(SCANNERS) do
        if C_AddOns.IsAddOnLoaded(name) then
            local ok, title = pcall(C_AddOns.GetAddOnMetadata, name, "Title")
            title = ok and type(title) == "string" and title:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|[TA].-|[ta]", ""):gsub("|r", ""):match("^%s*(.-)%s*$") or ""
            return name, title ~= "" and title or name
        end
    end
end
local function replace()
    local name, title = scanner()
    if not name then return false end
    ns.Welcome.Replace(name, title, function()
        ns.Set("ownPrices", true)
        C_AddOns.DisableAddOn(name)
    end)
    return true
end
local function offer()
    if ns.Get("scannerAsked") or not ns.Get("mascot") then return end
    if InCombatLockdown() or ns.Welcome.First() or not (crier and crier:IsVisible()) then return end
    if replace() then ns.Set("scannerAsked", true) end
end
ns.Command("replace", "let Stash replace your other auction addon", function()
    if InCombatLockdown() then ns.Print("not in combat.") return end
    if not replace() then ns.Print("no other auction addon found that Stash can replace.") end
end)
-- Addons that judge gear. Each is offered once; the window shows what you'd gain and lose.
local JUDGES = { "ForeverLevelingBiS", "LevelingBiSAdvisor", "Pawn" }
-- Every gear advisor that is on, so one Yes switches over from all of them.
local function judges()
    local names, titles = {}, {}
    for _, name in ipairs(JUDGES) do
        if C_AddOns.IsAddOnLoaded(name) then
            local ok, title = pcall(C_AddOns.GetAddOnMetadata, name, "Title")
            title = ok and type(title) == "string" and title:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|[TA].-|[ta]", ""):gsub("|r", ""):match("^%s*(.-)%s*$") or ""
            names[#names + 1], titles[#titles + 1] = name, title ~= "" and title or name
        end
    end
    return names, titles
end
-- Only Yes or No settles it. Closed any other way, it comes back at the next login or /reload.
local function replaceJudges()
    local names, titles = judges()
    if #names == 0 then return false end
    local last = table.remove(titles)
    local title = #titles > 0 and table.concat(titles, ", ") .. " and " .. last or last
    local function answered()
        ns.db.gearAnswered = ns.db.gearAnswered or {}
        for _, name in ipairs(names) do ns.db.gearAnswered[name] = true end
    end
    ns.Welcome.Replace(names[1], title, function()
        answered()
        for _, name in ipairs(names) do C_AddOns.DisableAddOn(name) end
    end, true, #names, answered)
    return true
end
local function offerJudge()
    local new
    for _, name in ipairs((judges())) do
        if not (ns.db.gearAnswered and ns.db.gearAnswered[name]) then new = true end
    end
    if not ns.Get("mascot") or not new then return end
    -- The auction question uses the same window: wait for it to close.
    if InCombatLockdown() or IsInInstance() or ns.Welcome.First() or (PackRatReplace and PackRatReplace:IsShown()) then
        C_Timer.After(30, function() ns.Safe(offerJudge) end)
        return
    end
    replaceJudges()
end
ns.On("PLAYER_LOGIN", function() C_Timer.After(20, function() ns.Safe(offerJudge) end) end)
-- The way back: gear advisors that are installed but off.
local function off()
    local names, titles = {}, {}
    for _, name in ipairs(JUDGES) do
        if C_AddOns.GetAddOnInfo and not C_AddOns.IsAddOnLoaded(name) then
            local found, title, _, _, reason = C_AddOns.GetAddOnInfo(name)
            if found and reason ~= "MISSING" then
                title = type(title) == "string" and title:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|[TA].-|[ta]", ""):gsub("|r", ""):match("^%s*(.-)%s*$") or ""
                names[#names + 1], titles[#titles + 1] = name, title ~= "" and title or name
            end
        end
    end
    return names, titles
end
ns.Gear = {}
-- What the button would do: "replace", "back", or nil with no other advisor installed.
function ns.Gear.Can()
    if #judges() > 0 then return "replace" end
    if #off() > 0 then return "back" end
end
function ns.Gear.Choose()
    if InCombatLockdown() then ns.Print("not in combat.") return end
    if replaceJudges() then return end
    local names, titles = off()
    if #names == 0 then ns.Print("no other gear advisor is installed. Pack Rat is judging your gear.") return end
    W.Ask("Turn " .. table.concat(titles, " and ") .. " back on? Pack Rat keeps giving you its own advice too.", function()
        for _, name in ipairs(names) do C_AddOns.EnableAddOn(name) end
        W.AskReload("Reload to finish turning " .. (#names > 1 and "them" or "it") .. " on.")
    end)
end
ns.Command("gear", "switch your other gear advisors off, or back on", ns.Gear.Choose)

local function crierTips(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    if under and #under > 0 then
        GameTooltip:AddLine("Others are cheaper")
        for n, entry in ipairs(under) do
            if n > 12 then GameTooltip:AddLine("  and " .. #under - 12 .. " more", 0.6, 0.6, 0.6) break end
            local r, g, b = Items.Color(Items.Info(entry.id).quality)
            GameTooltip:AddDoubleLine("  " .. entry.name .. (entry.count > 1 and " x" .. entry.count or ""),
                (entry.yours and "yours " .. Items.ShortMoney(entry.yours) .. ", " or "") .. "cheapest " .. Items.ShortMoney(entry.cheapest), r, g, b, 1, 0.6, 0.4)
        end
        GameTooltip:AddLine("Cancel them on the Auctions tab and sell again. You lose the deposit, so for a few copper it's better to wait.", 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine(" ")
    end
    GameTooltip:AddLine("Worth auctioning from your bags")
    local list, total, count = ns.Cleanup.Auctions(12)
    for _, entry in ipairs(list) do
        local item = Items.Info(entry.id)
        local r, g, b = Items.Color(item.quality)
        GameTooltip:AddDoubleLine("  " .. (item.name or "?") .. (entry.count > 1 and " x" .. entry.count or ""), "about " .. Items.ShortMoney(entry.value), r, g, b, 0.8, 0.8, 0.8)
    end
    if count == 0 then GameTooltip:AddLine("Nothing at the prices I know.", 1, 1, 1)
    else
        if count > #list then GameTooltip:AddLine("  and " .. count - #list .. " more", 0.6, 0.6, 0.6) end
        GameTooltip:AddDoubleLine("Together, after the cut", Items.ShortMoney(total), 1, 0.82, 0.4, 1, 1, 1)
    end
    GameTooltip:Show()
end
local function atAuctions()
    local house = AuctionHouseFrame
    if not house or not house.GetFrameLevel or not ns.db or not C_AuctionHouse then return end
    if not crier then
        crier = Mascot.Stand(house)
        crier:SetScale(0.92)
        crier:SetSize(600, 76)
        crier:SetPoint("BOTTOMLEFT", house, "TOPLEFT", 66, 5)
        crier:SetFrameLevel(house:GetFrameLevel() + 20)
        crier.scrap:SetSize(520, 52)
        local shop = CreateFrame("Frame", nil, crier)
        shop:SetSize(140, 140)
        shop:SetPoint("BOTTOMLEFT", crier, "BOTTOMLEFT", -56, -12)
        shop:SetFrameLevel(crier:GetFrameLevel() + 3)
        crier.stall = Mascot.Sit(shop, 140)
        crier.stall:SetPoint("CENTER")
        crier.stall:Pose("stall")
        crier.scan = W.Button(crier, "Scan", 64, function() ns.Prices.Scan(tell) end)
        crier.scan:SetPoint("TOPLEFT", 94, -39)
        crier.scan:SetFrameLevel(crier:GetFrameLevel() + 4)
        crier.scan:HookScript("OnEnter", function(self) W.Hint(self, "Scan", ns.Prices.HasAuctionator() and "Auctionator reads all prices, and I use them for my advice."
            or "I search for everything on the Buy page and remember the prices for my advice.") end)
        crier.scan:HookScript("OnLeave", function() GameTooltip:Hide() end)
        crier.check = W.Button(crier, "Undercuts", 92, function() ns.Prices.Undercuts(tellUnder) end)
        crier.check:SetPoint("LEFT", crier.scan, "RIGHT", 6, 0)
        crier.check:SetFrameLevel(crier:GetFrameLevel() + 4)
        crier.check:HookScript("OnEnter", function(self) W.Hint(self, "Undercuts", "I look whether somebody sells the same things cheaper than your own auctions.") end)
        crier.check:HookScript("OnLeave", function() GameTooltip:Hide() end)
        crier.line:ClearAllPoints()
        crier.line:SetWidth(404)
        crier.line:SetJustifyV("MIDDLE")
        crier:EnableMouse(true)
        crier:SetScript("OnEnter", crierTips)
        crier:SetScript("OnLeave", function() GameTooltip:Hide() end)
        ns.Prices.Listen(tell)
    end
    C_Timer.After(1.5, function() ns.Safe(offer) end)
    greet()
end
ns.On("AUCTION_HOUSE_SHOW", function() C_Timer.After(0.1, function() ns.Safe(atAuctions) end) end)
ns.On("AUCTION_HOUSE_CLOSED", function() scanning, under = false, nil end)
ns.On("PACKRAT_SETTING", function(key) if (key == "mascot" or key == "ownPrices") and crier then ns.Safe(greet) end end)
