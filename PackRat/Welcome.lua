-- The first time: a window that explains what Pack Rat does, three pages long.
-- It comes up once, also for those who had Pack Rat before there was one.
local _, ns = ...
local W = ns.W
local Welcome = {}
ns.Welcome = Welcome

local WAIT = 6 -- seconds after logging in

local RED, GREEN, GOLD = { 1, 0.45, 0.38 }, { 0.45, 1, 0.45 }, { 1, 0.82, 0 }
-- title, what Stash says and does, and { word, its color, what it means }.
local PAGES = {
    { "Words on your items", "bags", "Hi, I'm Stash! I look after your bags. Here is what I write on your items.", {
        { "EQUIP", GREEN, "Better than what you wear. Hover the item to see why." },
        { "TOSS", RED, "Get rid of this first when your bags fill up." },
        { "SELL", GOLD, "Sell it to a vendor. The auction house pays about the same." },
        { "AH", { 0.45, 0.75, 1 }, "Worth more on the auction house." },
        { "DE", { 0.8, 0.55, 1 }, "Worth more disenchanted." },
        { "USE", { 1, 0.65, 0.2 }, "Something to use or open. LEARN is a recipe for you." },
        { "REP", { 0.45, 1, 0.6 }, "Hand it in for reputation." },
        { "Check", GREEN, "Keep it: for a quest, a later level or an equipment set." },
    }, "Hover any item for the reason. Hold Shift to see everything I know about it." },
    { "Where to find things", "find", "Lost something? I know which of your characters has it.", {
        { "Pocket", nil, "New loot, gold and loot rolls. It shows up when there is something new. Drag it by its title." },
        { "Chest", nil, "Beside the search box of your bags. Shows your bank and those of your other characters, wherever you are. Open each bank once so I can remember it." },
        { "Price tag", nil, "Beside the chest. Turns prices and words on your bags on or off." },
        { "Sort", nil, "Right-click a bag's sort button to lock slots. Those stay where they are." },
        { "Find", nil, "Type /packrat find to search all your characters." },
        { "/packrat", nil, "Opens the main window: bank, guild bank, rolls and raids. The rat on your minimap does too." },
    }, "Quest advice needs QuestieDB, which comes with Questie." },
    { "Selling with Stash", "bank", "Come see me at the auction house. I'm the one with the stall!", {
        { "Scan", nil, "Stash stands on top of the auction house. Click Scan beside him to update the prices. The What to sell tab lists what to put up, for how much, and what to just vendor." },
        { "Your scan", nil, "He looks up your own items first, so you don't have to wait for the rest. If you have Auctionator, he uses its scan until you switch to his." },
        { "Undercuts", nil, "Checks if somebody sells cheaper than your own auctions. Shows when Stash does the scanning." },
        { "Disenchant", nil, "In the main window: which gear of all your characters to disenchant, auction or sell." },
        { "Crafting", nil, "Hover a material to see which of your characters can use it." },
    }, "Everything can be changed or turned off in Options.", stall = true },
}
Welcome.PAGES = PAGES

local frame, pet
local at = 1
local function draw()
    local page = PAGES[at]
    frame.title:SetText(page[1])
    frame.count:SetText(at .. " of " .. #PAGES)
    frame.stall:SetShown(page.stall and ns.Get("mascot") or false)
    local y = page.stall and -128 or -60
    for n, row in ipairs(frame.rows) do
        local line = page[4][n]
        row.word:SetShown(line ~= nil)
        row.text:SetShown(line ~= nil)
        if line then
            row.word:ClearAllPoints()
            row.word:SetPoint("TOPLEFT", 28, y)
            row.word:SetText(line[1])
            row.word:SetTextColor(unpack(line[2] or W.GOLD))
            row.text:ClearAllPoints()
            row.text:SetPoint("TOPLEFT", 122, y)
            row.text:SetText(line[3])
            y = y - math.max(16, row.text:GetStringHeight()) - 12
        end
    end
    frame.foot:SetText(page[5])
    frame.back:SetEnabled(at > 1)
    frame.next:SetText(at < #PAGES and "Next" or "Got it")
    pet:Say(page[2], page[3])
end

local function create()
    frame = W.Panel("PackRatWelcome", nil, "page")
    frame:SetSize(520, 440)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:EnableMouse(true)
    frame:Hide()
    W.Movable(frame, frame, "welcome", { "CENTER", UIParent, "CENTER", 0, 40 })
    frame:Place()
    frame:SetClampRectInsets(0, 0, 0, -76)
    tinsert(UISpecialFrames, "PackRatWelcome") -- Escape closes it
    frame.title = W.Text(frame, "title")
    frame.title:SetPoint("TOPLEFT", 14, -8)
    W.Put(frame, "line", "ARTWORK", 200, 8):SetPoint("TOPLEFT", 10, -36)
    frame.count = W.Text(frame, "faint")
    frame.count:SetPoint("TOPRIGHT", -40, -16)
    W.Close(frame)
    frame.stall = CreateFrame("Frame", nil, frame)
    frame.stall:SetSize(112, 112)
    frame.stall:SetPoint("TOPRIGHT", -110, -18)
    frame.stall.art = ns.Mascot.Sit(frame.stall, 112)
    frame.stall.art:SetPoint("CENTER")
    frame.stall.art:Pose("stall")
    frame.rows = {}
    local most = 0
    for _, page in ipairs(PAGES) do most = math.max(most, #page[4]) end
    for n = 1, most do
        local word, text = W.Text(frame, "big"), W.Text(frame, "big")
        text:SetWidth(366)
        text:SetWordWrap(true)
        text:SetJustifyV("TOP")
        frame.rows[n] = { word = word, text = text }
    end
    frame.foot = W.Text(frame, "label")
    frame.foot:SetPoint("BOTTOMLEFT", 28, 50)
    frame.foot:SetWidth(464)
    frame.foot:SetWordWrap(true)
    frame.foot:SetJustifyH("LEFT")
    frame.next = W.Button(frame, "Next", 90, function()
        if at == #PAGES then frame:Hide() return end
        at = at + 1
        ns.Safe(draw)
    end)
    frame.next:SetPoint("BOTTOMRIGHT", -22, 20)
    frame.back = W.Button(frame, "Back", 70, function() at = math.max(1, at - 1) ns.Safe(draw) end)
    frame.back:SetPoint("RIGHT", frame.next, "LEFT", -4, 0)
    local options = W.Button(frame, "Options", 70, function() if not InCombatLockdown() then frame:Hide() end ns.OpenOptions() end)
    options:SetPoint("BOTTOMLEFT", 26, 20)
    pet = ns.Mascot.Stand(frame)
    pet:SetSize(480, 90)
    pet.scrap:SetWidth(400)
    pet.line:SetWidth(370)
    pet:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", -14, -12)
end

function Welcome.Show()
    if not ns.db then return end
    if not frame then create() end
    at = 1
    ns.Set("welcomed", true)
    frame:SetScale(ns.Get("windowScale") / 100)
    frame:Show()
    frame:Raise()
    draw()
end
---------------------------------------------------------------- instead of another auction addon
-- What Stash does better than the one that was found, and what goes away with it.
-- Only Auctionator is compared by name: how it works was read in its own files.
local BETTER = {
    Auctionator = {
        { "Quicker", GREEN, "I look up your own items first, in seconds. Auctionator has to read the whole auction house before you get any new prices." },
        { "Safer", GREEN, "Close the window early and I keep what I read. Auctionator throws an unfinished scan away." },
        { "Advice", GREEN, "Auctionator shows you prices. I tell you what to do with them: keep, auction, sell or disenchant, with your quests and other characters in mind." },
        { "Undercuts", GOLD, "The same: one click tells you if somebody is cheaper than you, as its Cancelling tab does." },
        { "You lose", RED, "Its Shopping, Selling and Cancelling tabs. You buy, sell and cancel on the game's own tabs." },
    },
    other = {
        { "Quick", GREEN, "I look up your own items first, in seconds, and the rest while you look around." },
        { "Advice", GREEN, "I tell you what to do with the prices: keep, auction, sell or disenchant, with your quests and other characters in mind." },
        { "Undercuts", GREEN, "One click tells you if somebody is cheaper than you." },
        { "One less", GREEN, "Prices, bags and banks in one addon, instead of two." },
        { "You lose", RED, "Everything else %s does, such as its own windows for buying and selling. You use the game's own tabs instead." },
    },
    gear = {
        { "Clearer", GREEN, "I list every stat you gain and every stat you lose. When it's a bad swap I say: don't equip it." },
        { "Yours", GREEN, "I go by your talents, professions, race and faction, and show what I judged you as." },
        { "Careful", GREEN, "When it's a real trade-off I call it your choice, instead of picking for you." },
        { "One answer", GREEN, "Bags, slot marks and sell advice all agree with each other." },
        { "Best gear", GOLD, "My Best gear tab covers bosses, quests, crafted gear, vendors and world drops. My picks may not always match those of %s." },
    },
}
local trade
function Welcome.Replace(name, title, yes, gear, many, no)
    if not trade then
        local f = W.Panel("PackRatReplace", nil, "page")
        trade = f
        f:SetSize(500, 430)
        f:SetFrameStrata("DIALOG")
        f:SetToplevel(true)
        f:EnableMouse(true)
        f:Hide()
        W.Movable(f, f, "replace", { "CENTER", UIParent, "CENTER", 0, 40 })
        f:Place()
        tinsert(UISpecialFrames, "PackRatReplace") -- Escape keeps the other one
        f.title = W.Text(f, "title")
        f.title:SetPoint("TOPLEFT", 128, -22)
        W.Close(f)
        f.ask = W.Text(f, "big")
        f.ask:SetPoint("TOPLEFT", 128, -56)
        f.ask:SetWidth(330)
        f.ask:SetWordWrap(true)
        f.stall = ns.Mascot.Sit(f, 104)
        f.stall:SetPoint("TOPLEFT", 16, -4)
        f.stall:Pose("stall")
        f.rows = {}
        for n = 1, #BETTER.Auctionator do
            local word, text = W.Text(f, "big"), W.Text(f, "big")
            text:SetWidth(358)
            text:SetWordWrap(true)
            text:SetJustifyV("TOP")
            f.rows[n] = { word = word, text = text }
        end
        f.foot = W.Text(f, "label")
        f.foot:SetPoint("BOTTOMLEFT", 24, 48)
        f.foot:SetWidth(452)
        f.foot:SetWordWrap(true)
        f.foot:SetJustifyH("LEFT")
        f.no = W.Button(f, "No, keep it", 110, function() if f.said then ns.Safe(f.said) end f:Hide() end)
        f.no:SetPoint("BOTTOMRIGHT", -22, 18)
        f.yes = W.ReloadButton(f, "Yes, replace it", 130, function() f.go() end)
        f.yes:SetPoint("RIGHT", f.no, "LEFT", -4, 0)
    end
    local f = trade
    f.go, f.said = yes, no
    many = (many or 1) > 1
    f.title:SetText(many and "I found other gear addons" or "I found " .. title)
    f.ask:SetText(gear and (many and title .. " judge gear too! Do you want me to replace them?" or "Hey, that judges gear too! Do you want me to replace it?") or "Hey, that's an auction scanner! Do you want me to replace it?")
    f:SetScale(ns.Get("windowScale") / 100)
    f:Show()
    f:Raise()
    local y = -116
    for n, line in ipairs(gear and BETTER.gear or BETTER[name] or BETTER.other) do
        local row = f.rows[n]
        row.word:ClearAllPoints()
        row.word:SetPoint("TOPLEFT", 24, y)
        row.word:SetText(line[1])
        row.word:SetTextColor(unpack(line[2]))
        row.text:ClearAllPoints()
        row.text:SetPoint("TOPLEFT", 112, y)
        row.text:SetText((line[3]:gsub("%%s", function() return title end)))
        y = y - math.max(16, row.text:GetStringHeight()) - 10
    end
    f.foot:SetText("Yes turns " .. title .. " off and reloads the game. Your AddOns list turns " .. (many and "them" or "it") .. " back on.")
    f.yes:SetText(many and "Yes, replace them" or "Yes, replace it")
    f.no:SetText(many and "No, keep them" or "No, keep it")
    f:SetHeight(math.max(430, 100 - y + f.foot:GetStringHeight())) -- room for every line
end

-- Pack Rat's other questions wait until this is read.
function Welcome.First() return not ns.Get("welcomed") or frame ~= nil and frame:IsShown() end

local function first()
    if ns.Get("welcomed") then return end
    if InCombatLockdown() or IsInInstance() then C_Timer.After(20, function() ns.Safe(first) end) return end
    Welcome.Show()
end
ns.On("PLAYER_LOGIN", function() C_Timer.After(WAIT, function() ns.Safe(first) end) end)
ns.On("PACKRAT_SETTING", function(key) if key == "mascot" and frame and frame:IsShown() then ns.Safe(draw) end end)
ns.Command("welcome", "show the explanation again", Welcome.Show)
