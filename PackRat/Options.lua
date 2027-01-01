-- The options page in the game's AddOns settings.
local _, ns = ...
local W = ns.W
local QUALITY = { [0] = "gray", "white", "green", "blue", "purple" }

-- { key, label }                          a checkbox
-- { key, label, min, max, step, names }   a number
-- { key, label, choices = { {value, text} } }
-- { button = text, func, tip }
local PAGES = {
    { "Pocket", {
        { "pocket", "Show the pocket on screen" },
        { "pocketStyle", "Look", choices = { { "list", "List with names" }, { "icons", "Icons only" } } },
        { "pocketFlow", "Icons go", choices = { { "vertical", "Up and down" }, { "horizontal", "Sideways" } } },
        { "pocketGrow", "Grows", choices = { { "down", "Down" }, { "up", "Up" } } },
        { "pocketIdle", "When nothing is new", choices = { { "hidden", "Disappear" }, { "faint", "Turn faint" }, { "visible", "Stay on screen" } } },
        { "pocketScale", "Size (%)", 50, 200, 10 },
        { button = "Move it", func = function() W.MoveMode(true) end },
        { "pocketLocked", "Lock its position" },
        { "lootShow", "Show new items" },
        { "lootRows", "New items shown", 1, 15, 1 },
        { "lootSeconds", "Seconds things stay", 5, 300, 5 },
        { "lootMinQuality", "Lowest quality shown", 0, 4, 1, QUALITY },
        { "lootEquipOnly", "Only items you can equip" },
        { "lootVendor", "Include things you buy" },
        { "showMoney", "Show money gained" },
        { "showCurrency", "Show currency gained" },
        { "showReputation", "Show reputation gained" },
    } },
    { "Rolls", {
        { "rolls", "Keep track of loot rolls" },
        { "askNeed", "Ask to Need things that are better for you" },
        { "rollBars", "Roll window", choices = { { false, "The game's own" }, { true, "Pack Rat's bars" } } },
        { "rollBanner", "Banner for the winner", choices = ns.RollBanner.CHOICES },
        { button = "Move them", func = function() W.MoveMode(true) end },
        { "rollSound", "Sound for a new roll", choices = ns.Rolls.SOUNDS },
        { button = "Show an example", func = function() ns.Rolls.Preview() ns.RollBanner.Example() end },
    } },
    { "Bag slots", {
        { "slotValues", "Show prices and marks on bag slots" },
        { "slotUnit", "Price shown", choices = { { false, "Whole stack" }, { true, "One item" } } },
        { "searchButtons", "Bank and prices buttons beside the bag search box" },
        { "slotStrip", "Show the strip above the bags" },
        { "fullMark", "Mark on your bag icon", choices = { { "off", "Never" }, { "full", "When bags are full" },
            { "nearly", "Also when nearly full" } } },
        { "upgradeHint", "EQUIP bar: better than what you wear" },
        { "judgeAs", "Judge gear as", choices = { { "auto", "My talents" }, { "tank", "Tank" }, { "healer", "Healer" },
            { "damage", "Damage" }, { "spells", "Spell damage" } } },
        { "offSpec", "My second spec", choices = { { "auto", "Ask the game" }, { "none", "I have none" }, { "tank", "Tank" },
            { "healer", "Healer" }, { "damage", "Damage" }, { "spells", "Spell damage" } } },
        { "upgradeLighter", "... also lighter armor, or what makes a tank softer" },
        { "upgradeAhead", "Keep better gear for up to this many levels ahead", 0, 20, 1 },
        { "upgradeWhy", "Say what you gain and lose on gear" },
        { "learnHint", "LEARN on recipes for your professions" },
        { "hearthTimer", "Hearthstone timer, in bags and on your action bar" },
        { "questWord", "QUEST on items for quests in your log, a check when it's done" },
        { "keepWord", "Check mark on everything to keep" },
        { "repeatHue", "Light blue frame: for a repeatable quest" },
        { "storedHue", "... also on reagents in the bank and reagent bag" },
        { "repHint", "REP tag: hand in for reputation" },
        { "lowWarn", "Warn when you run low on potions, food and other supplies" },
        { "guildNews", "Say what's new when you open the guild bank" },
        { "vendorHint", "SELL tag: a vendor pays about as much as auctions" },
        { "vendorMargin", "Auction may pay this much more (%)", 5, 25, 5 },
        { "disenchantHint", "DE tag: worth more disenchanted" },
        { "altCrafts", "Advice also thinks of your other characters' professions" },
        { "altGear", "Gear tooltips name your other characters who could wear it" },
        { "ownPrices", "Auction prices from", choices = { { false, "Auctionator, if you have it" }, { true, "Stash's own scan" } } },
        { "auctionHint", "AH tag and advice: worth auctioning" },
        { "auctionGain", "Least it must bring over a vendor", choices = { { 100, "1 silver" }, { 500, "5 silver" },
            { 1000, "10 silver" }, { 2500, "25 silver" }, { 5000, "50 silver" }, { 10000, "1 gold" } } },
        { "auctionPrices", "Rank items by auction price" },
        { "lootCoins", "Full bags: mark loot worth swapping for" },
        { "moveBags", "Drag bag windows by their title" },
        { "reagentDock", "Reagent bag", choices = ns.BagWindows.DOCKS },
        { button = "Reset bag windows", func = function() ns.BagWindows.Reset() end },
    } },
    { "Cleanup", {
        { "cleanup", "Suggest what to drop in the pocket" },
        { "cleanupFree", "Bags are nearly full at", 0, 20, 1 },
        { "cleanupRows", "Suggestions shown", 1, 10, 1 },
        { "sellFirst", "Say SELL, not TOSS, while your bags have room" },
        { "markMode", "TOSS bar on the next items", choices = ns.BagFrames.MARK_MODES },
        { "markCount", "Items with a TOSS bar", 1, 20, 1 },
        { "markBest", "Always show TOSS on the best item" },
        { "dropFinished", "Suggest leftovers of finished quests" },
        { "cleanupMaxQuality", "Highest quality suggested", 0, 2, 1, QUALITY },
        { "keepClick", "Always keep an item", choices = W.KEEP_CLICKS },
        { "keepQuest", "Never suggest items for your quests" },
        { "keepConsumables", "No sell or toss advice for food, potions..." },
        { "keepMine", "Keep materials for your own professions" },
        { "matStacks", "Stacks to keep of each, all characters together (0: all)", 0, 20, 1 },
        { "keepTradeGoods", "Never suggest crafting materials" },
        { "oldFood", "... but do say when food, potions and bandages got too weak for your level" },
        { "keepSpellReagents", "No sell or toss advice for spell reagents" },
        { "keepTools", "Never suggest profession tools" },
        { "keepRecipes", "Never suggest recipes" },
        { "keepEquipment", "Never suggest weapons and armor" },
        { "sellJunk", "Sell gray items at vendors" },
    } },
    { "Bank and sorting", {
        { "columns", "Columns", 9, 24, 1 },
        { "windowScale", "Window size (%)", 50, 200, 10 },
        { "textSize", "Text size (%)", 80, 150, 5 },
        { "showRoster", "Show the character list" },
        { "ownBags", "Your own page: show your bags too" },
        { "minimap", "Show the minimap button" },
        { "miniBag", "Keep other addons' minimap buttons in it" },
        { "mascot", "Show Stash, the pack rat" },
        { "holidays", "Stash dresses up on holidays" },
        { "spotted", "Tell me what's useful to me in the banks" },
        { "broom", "Sort button: right-click locks slots" },
        { "sortQuests", "Sort quest items to the front, finished ones first" },
        { "bankPages", "Bank: name the side tabs (Main bank, Reagents)" },
        { "sortReagents", "Bank: sort reagents into the last bags" },
        { "guildMarks", "Guild bank: show marks on the items" },
        { "guildShortLog", "Guild bank: short version of the logs" },
        { "guildGoal", "Guild bank: show the goal to the next tab" },
        { "guildShare", "Guild bank: share with your guild's Pack Rats" },
        { "sortCheapFirst", "Sort order", choices = { { false, "Best first" }, { true, "Cheapest first" } } },
        { "lockMarks", "Show marks on locked slots" },
        { "lockSize", "Mark size", 4, 16, 2 },
        { button = "Lock slots", func = function() ns.BagFrames.SetLocking(true) end },
        { button = "Unlock all", func = function() ns.BagFrames.AskUnlock() end },
        { button = "Forget this bank", func = function()
            W.Ask("Forget the saved bank of this character?", function()
                local char = ns.Storage.Char()
                if char then char.bank = nil ns.Storage.Changed() end
            end)
        end },
    } },
    { "Tooltips", {
        { "tipAdvice", "Say what to keep, sell or get rid of" },
        { "questSets", "Colored border around each quest's set of items" },
        { "rewardHint", "Quest rewards and loot rolls: marks like your bags" },
        { "tipBasics", "... and a word about everything else" },
        { "tipOwned", "Show who owns an item" },
        { "tipGuildAge", "Show how long it has been in the guild bank" },
        { "tipGuild", "Show how many the guild bank has" },
        { "tipMode", "Characters listed", choices = { { "all", "Everyone" }, { "top", "Top 3" }, { "total", "Only the total" }, { "me", "Just me" } } },
        { "tipLines", "Most characters listed", 3, 30, 1 },
        { "tipQuests", "Show quests that use an item" },
        { "tipCompleted", "Include completed quests" },
        { "tipClutter", "Include endless hand-ins (cloth, marks...)" },
        { button = "Explain Pack Rat", func = function() ns.Welcome.Show() end },
    } },
}

PAGES[#PAGES + 1] = { "Routes", {
    { "trailLearn", "Learn routes and departure times as you play" },
    { "trailShare", "Share routes and departures (guild, group, nearby)" },
    { "mapPins", "Guide me to the game's map pin (not used with another navigation add-on)" },
    { "dockTimer", "Timer for the next zeppelin, boat or tram (Long Overdue's comes first)" },
    { "itemLearn", "Learn where new items come from" },
    { "itemShare", "Share that with other Pack Rats (guild, group, nearby)" },
    { "itemTell", "Say in chat when new item data arrives" },
    { "updateTell", "Say when another player has a newer Pack Rat" },
    { button = "Forget routes", func = function()
        W.Ask("Forget every route Pack Rat has learned? Long Overdue's are read again.", function()
            ns.Trails.Forget()
            ns.Paths.Forget()
            ns.Flights.Forget()
        end)
    end },
} }

local refresh = {}
local function refreshAll() for _, fn in ipairs(refresh) do fn() end end

local function label(parent, anchor, text)
    local t = W.Text(parent, "big")
    t:SetPoint("LEFT", anchor, "RIGHT", 6, 0)
    t:SetText(text)
end

local function checkbox(parent, x, y, option)
    local box = W.Check(parent, function(on) ns.Set(option[1], on) end)
    box:SetPoint("TOPLEFT", x + 1, y - 1)
    label(parent, box, option[2])
    refresh[#refresh + 1] = function() box:Tick(ns.Get(option[1])) end
end

local function number(parent, x, y, option)
    local key, low, high, by, names = option[1], option[3], option[4], option[5], option[6]
    local value = W.Text(parent, "label")
    local function change(delta) ns.Set(key, math.min(high, math.max(low, ns.Get(key) + delta))) end
    local less = W.Button(parent, "-", 22, function() change(-by) end)
    less:SetPoint("TOPLEFT", x + 2, y - 2)
    value:SetPoint("LEFT", less, "RIGHT", 2, 0)
    value:SetWidth(46)
    value:SetJustifyH("CENTER")
    local more = W.Button(parent, "+", 22, function() change(by) end)
    more:SetPoint("LEFT", value, "RIGHT", 2, 0)
    label(parent, more, option[2])
    refresh[#refresh + 1] = function() value:SetText(names and names[ns.Get(key)] or ns.Get(key)) end
end

local function choice(parent, x, y, option)
    local button = W.Button(parent, "", 170, function(self) W.Menu(self, W.Choices(option[1], option.choices)) end)
    button:SetPoint("TOPLEFT", x + 2, y - 2)
    label(parent, button, option[2])
    refresh[#refresh + 1] = function()
        for _, c in ipairs(option.choices) do if c[1] == ns.Get(option[1]) then button:SetText(c[2]) end end
    end
end

local category
ns.On("PACKRAT_READY", function()
    local panel = CreateFrame("Frame")
    panel:Hide()
    W.Nine(panel, "scrap", 14, 6, 0.7)
    local title = W.Text(panel, "title")
    title:SetPoint("TOPLEFT", 14, -8)
    title:SetText("Pack Rat")
    local pages, tabs, previous = {}, {}, nil
    local function show(i)
        for n, page in ipairs(pages) do page:SetShown(n == i) tabs[n]:SetEnabled(n ~= i) end
    end
    for i, page in ipairs(PAGES) do
        local body = CreateFrame("Frame", nil, panel)
        body:SetPoint("TOPLEFT", 0, -74)
        body:SetPoint("BOTTOMRIGHT")
        pages[i] = body
        local tab = W.Tab(panel, page[1], i == 5 and 126 or 78, function() show(i) end)
        if previous then tab:SetPoint("LEFT", previous, "RIGHT", 3, 0) else tab:SetPoint("TOPLEFT", 14, -42) end
        tabs[i], previous = tab, tab
        for n, option in ipairs(page[2]) do
            local x, y = 14, -(n - 1) * 27
            if option.button then W.Button(body, option.button, 140, option.func):SetPoint("TOPLEFT", x + 2, y - 2)
            elseif option.choices then choice(body, x, y, option)
            elseif option[3] then number(body, x, y, option)
            else checkbox(body, x, y, option) end
        end
    end
    show(1)
    panel:SetScript("OnShow", refreshAll)
    category = Settings.RegisterCanvasLayoutCategory(panel, "Pack Rat")
    Settings.RegisterAddOnCategory(category)
end)

ns.On("PACKRAT_SETTING", function(key)
    refreshAll()
    if key == "rollSound" then ns.Rolls.PlaySound(true) end
end)

function ns.OpenOptions()
    if InCombatLockdown() then ns.Print("options can be opened after combat.") return end
    Settings.OpenToCategory(category:GetID())
end
ns.Command("options", "open the options", ns.OpenOptions)
