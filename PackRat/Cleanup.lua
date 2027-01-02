-- Suggests what to drop when bags are filling up, and sells gray items.
local _, ns = ...
local Items = ns.Items
local Cleanup = { merchant = false }
ns.Cleanup = Cleanup

-- Item classes that are never suggested: containers, projectiles, quivers,
-- quest items, keys.
local NEVER = { [1] = true, [6] = true, [11] = true, [12] = true, [13] = true }
local CONSUMABLE, WEAPON, TRADE_GOODS = 0, 2, 7
local FISHING_POLE = 20

-- Profession tools: sold for coppers, missed at once.
local TOOLS = {}
for _, id in ipairs({ 2901, 5956, 6219, 7005, 6218, 6339, 11130, 11145, 16207, 10498, 9149, 4471 }) do
    TOOLS[id] = true
end

-- Spell reagents (Light Feather...) are filed under "miscellaneous, reagent".
local MISC, MISC_REAGENT, PROFESSION, RECIPE, ARMOR, REAGENT = 15, 1, 19, 9, 4, 5

-- Plain food, drink and potions. Food: its text has just two numbers, how much it restores and in
-- how many seconds. Food that also makes you well fed has more, and stays.
local FOOD_SECONDS = { [18] = true, [21] = true, [24] = true, [27] = true, [30] = true }
local FAR_BELOW = 20 -- levels
local POTION = 1
-- Bandages have no level of their own: about when each one stops healing enough.
local BANDAGES = { [1251] = 1, [2581] = 8, [3530] = 15, [3531] = 20, [6450] = 28, [6451] = 35, [8544] = 42, [8545] = 48, [14529] = 52, [14530] = 58 }
local plain = {}
local function plainFood(id)
    if plain[id] ~= nil then return plain[id] end
    local item = Items.Info(id)
    if item.class ~= CONSUMABLE or item.subclass ~= 5 and item.subclass ~= 0 and item.subclass ~= POTION then plain[id] = false return false end
    local data = C_TooltipInfo and C_TooltipInfo.GetHyperlink and C_TooltipInfo.GetHyperlink("item:" .. id)
    if not item.name or not data or not data.lines or #data.lines < 2 then return false end -- still loading
    local start = ITEM_SPELL_TRIGGER_ONUSE or "Use:"
    for _, line in ipairs(data.lines) do
        local text = line.leftText
        if text and not ns.Hidden(text) and text:sub(1, #start) == start then
            local numbers = {}
            text = text:gsub("%s*%b()%s*$", "") -- "(2 Min Cooldown)"
            for n in text:gsub("(%d)[,%.](%d%d%d)", "%1%2"):gmatch("%d+") do numbers[#numbers + 1] = tonumber(n) end
            plain[id] = #numbers == 2 and FOOD_SECONDS[numbers[2]] or false
            if item.subclass == POTION then -- "Restores 455 to 585 health.", and nothing else
                local low = text:lower()
                plain[id] = #numbers == 2 and numbers[2] > numbers[1]
                    and (low:find((HEALTH or "Health"):lower(), 1, true) or low:find((MANA or "Mana"):lower(), 1, true)) and true or false
            end
            return plain[id]
        end
    end
    return false
end
-- The level it was made for, when you have long outgrown it. A hunter's pet eats anything.
local function outgrown(id)
    local item = Items.Info(id)
    if item.class ~= CONSUMABLE or not ns.Get("oldFood") or item.subclass ~= POTION and not BANDAGES[id] and select(2, UnitClass("player")) == "HUNTER" then return nil end
    local made = BANDAGES[id] or math.max(1, item.reqLevel or 0)
    return made <= (UnitLevel("player") or 1) - FAR_BELOW and (BANDAGES[id] or plainFood(id)) and made or nil
end

-- Arrows, bullets and scopes are only for who can shoot: hunters, warriors and rogues.
local PROJECTILE, ENGINEERING = 6, 202
local SHOOTS = { HUNTER = true, WARRIOR = true, ROGUE = true }
local SCOPES = { [4405] = true, [4406] = true, [4407] = true, [10546] = true, [10548] = true, [18283] = true }
local SHOT = { [2] = "bows or crossbows", [3] = "guns" } -- by the kind of ammo
local function shotWith(id) return SCOPES[id] and "bows or guns" or SHOT[Items.Info(id).subclass] or "it" end
local function strayAmmo(id)
    return (SCOPES[id] or Items.Info(id).class == PROJECTILE) and not SHOOTS[select(2, UnitClass("player")) or ""]
end
-- The best of your other characters on this realm and side that passes the test.
local function alt(test)
    local me, best = ns.Storage.Me(), nil
    local realm = me and me:match("^Player%-(%d+)%-")
    for who, char in pairs(ns.db.roster or {}) do
        local level = char.level or 0
        if who ~= me and level > 0 and not char.hidden and who:match("^Player%-(%d+)%-") == realm and ns.Storage.MySide(who)
            then
            local fits = test(char, level) -- true, or how well
            local score = fits and (fits == true and level or fits)
            if score and (not best or score > best.score) then best = { who = who, level = level, char = char, score = score } end
        end
    end
    return best
end
-- A hunter it is good for: now or within 3 levels, and not outgrown.
local function hunterFor(id)
    local need = Items.Info(id).reqLevel or 0
    return alt(function(char, level) return char.class == "HUNTER" and need <= level + 3 and (SCOPES[id] or level <= need + 12) end)
end

-- Dynamite, bombs and gadgets that only an engineer can use: { need = skill, damage = average or nil }.
local gadgets, WEAK = {}, 3 -- weak: less damage than three times your level
local function gadget(id)
    if gadgets[id] ~= nil then return gadgets[id] end
    local item = Items.Info(id)
    if not item.name then return nil end
    if item.class ~= CONSUMABLE and not (item.class == TRADE_GOODS and (item.subclass == 2 or item.subclass == 3)) then gadgets[id] = false return false end
    local data = C_TooltipInfo and C_TooltipInfo.GetHyperlink and C_TooltipInfo.GetHyperlink("item:" .. id)
    if not data or not data.lines or #data.lines < 2 then return nil end -- still loading
    local _, mine = ns.Recipes.Skill(ENGINEERING)
    local need, damage
    for _, line in ipairs(data.lines) do
        local text = line.leftText
        if text and not ns.Hidden(text) then
            if text:find("Engineering", 1, true) or mine and text:find(mine, 1, true) then need = need or tonumber(text:match("%((%d+)%)%s*$")) end
            local low, high = text:gsub("(%d)[,%.](%d%d%d)", "%1%2"):match("(%d+) to (%d+)[^%d]-damage")
            if low then damage = damage or (low + high) / 2 end
        end
    end
    gadgets[id] = need and { need = need, damage = damage } or false
    return gadgets[id]
end
local function strong(g, level) return not g.damage or g.damage >= WEAK * level end
-- Nothing for you: you lack the skill, or it is too weak by now.
local function spent(id)
    if strayAmmo(id) then return true end
    local g = gadget(id)
    if not g then return false end
    return (ns.Recipes.Skill(ENGINEERING) or 0) < g.need or not strong(g, UnitLevel("player") or 1)
end
local function engineerFor(id)
    local g = gadget(id)
    return g and alt(function(char, level) return char.skills and (char.skills[ENGINEERING] or 0) >= g.need and strong(g, level) end) or nil
end
local function forAlt(id) if strayAmmo(id) then return hunterFor(id) end return engineerFor(id) end

local function protected(item, id)
    local class, sub = item.class, item.subclass
    if ns.Get("keepTools") and (TOOLS[id] or class == PROFESSION or class == WEAPON and sub == FISHING_POLE) then return true end
    if ns.Get("keepSpellReagents") and class == MISC and sub == MISC_REAGENT then return true end
    if ns.Get("keepConsumables") and class == CONSUMABLE and not outgrown(id) and not ns.Quests.OtherClass(id) and not spent(id) then return true end
    if ns.Get("keepTradeGoods") and not spent(id) and (class == TRADE_GOODS or class == REAGENT or item.reagent) then return true end
    if ns.Get("keepRecipes") and class == RECIPE then return true end
    return ns.Get("keepEquipment") and (class == WEAPON or class == ARMOR)
end

-- Food, potions, bandages, explosives and spell reagents are there to be used:
-- no word about selling, auctioning or tossing them. Gray ones are just junk.
-- Keys open something, so they stay too.
local EXPLOSIVES, DEVICES = 2, 3
local function forUse(id)
    local item = Items.Info(id)
    local class, sub = item.class, item.subclass
    if Items.IsKey(id) or ns.Quests.Guarded(id) then return true end
    if ns.Recipes.Stone(id) then return true end -- your own weapon stones
    if ns.Recipes.ForRaid(id) then return true end
    if item.quality == 0 or outgrown(id) or ns.Quests.IsCrate(id) or ns.Quests.OtherClass(id) or spent(id) then return false end
    if ns.Get("keepSpellReagents") and class == MISC and sub == MISC_REAGENT then return true end
    return ns.Get("keepConsumables")
        and (class == CONSUMABLE or class == TRADE_GOODS and (sub == EXPLOSIVES or sub == DEVICES)) or false
end

-- Part of one of your equipment sets? Second: the names of those sets.
local function inSet(bag, slot)
    local check = C_Container.GetContainerItemEquipmentSetInfo
    if not check then return false end
    local member, names = check(bag, slot)
    return member or false, names
end

function Cleanup.InSet(bag, slot) return (inSet(bag, slot)) end

-- A quest item whose quests are all done has no use left, even though no
-- vendor may want it. Things you can wear or use otherwise do not count.
local QUEST, LEFTOVER_QUALITY = 12, 2
local function leftover(item, info, isQuestItem)
    -- Some quest items (Roughshod Pike) are filed under "consumable, other".
    local odd = item.class == CONSUMABLE and item.subclass == 8 and item.price == 0
    if not ns.Get("dropFinished") or not (item.class == QUEST or odd or isQuestItem and item.class == MISC) then return false end
    if (info.quality or 1) > LEFTOVER_QUALITY or C_Item.IsEquippableItem(info.itemID) then return false end
    return not Items.IsKey(info.itemID) and ns.Quests.Verdict(info.itemID) == "finished"
end

-- A recipe to learn, now or when the skill is high enough, by you or another character of yours.
local function toLearn(id, link)
    local recipe = ns.Recipes.Of(id, link)
    return recipe and recipe.state ~= "known" and recipe or nil
end

-- Left over from finished quests, and no vendor takes it. Never blue or better
-- (Bindings of the Windseeker), pets, mounts or things to wear.
local function useless(id)
    local item = Items.Info(id)
    if not item.name or (item.price or 0) > 0 or (item.quality or 1) > LEFTOVER_QUALITY then return false end
    if item.class ~= QUEST and item.class ~= MISC and not (item.class == CONSUMABLE and item.subclass == 8) then return false end
    if item.class == MISC and (item.subclass == 2 or item.subclass == 5) then return false end
    return not Items.IsKept(id) and not Items.IsKey(id) and not C_Item.IsEquippableItem(id) and not ns.db.hiddenItems[id]
        and ns.Quests.Verdict(id) == "finished"
end
Cleanup.Useless = useless
-- The rows with what it summons behind them.
local function withSummons(id, rows)
    for _, row in ipairs(ns.Quests.Summons(id) or {}) do rows[#rows + 1] = row end
    return rows
end

-- For this many of it, the better of the auction house and a vendor: what to do, the
-- words for it, its kind, and the same for what comes second.
local words = {} -- item -> "keep", "use", "sell", "auction" or false, see KeepWord
local NONE = "none were listed at your last scan, so it may not sell"
-- Is the auction house full of it already?
local function crowdRow(rows, link, count)
    local many = ns.Prices.Crowd(link, count)
    if many then rows[#rows + 1] = { "Lots listed already", ("%s, yours may not sell"):format(BreakUpLargeNumbers and BreakUpLargeNumbers(many) or many), "hint" } end
    return rows
end
local function bestSale(id, info, count)
    local link = info and info.hyperlink or "item:" .. id
    local item = Items.Info(id)
    local bound = info and info.isBound or item.bind == 1 or item.bind == 4
    local pays = (item.price or 0) * count
    local can = not bound and ns.Get("auctionHint") and ns.Prices.Sellable(id)
    local each = can and (ns.Prices.Auction(link) or ns.Prices.AuctionID(id))
    local brings = each and ns.Prices.AfterCut(each * count)
    if brings and brings > 0 and (pays == 0 or ns.Prices.BeatsVendor(brings - pays, pays)) then
        return "auction", "about " .. Items.ShortMoney(brings) .. (brings < ns.Get("auctionGain") and ", not much" or " after the cut"), "auction",
            { "A vendor pays", pays > 0 and Items.ShortMoney(pays) .. ", less" or "nothing, no vendor buys it" }
    elseif brings and pays > 0 then
        return "vendor", "for " .. Items.ShortMoney(pays), "go", { "Why not auction it", brings > pays and "it brings hardly more" or "it pays no more" }
    elseif can and ns.Prices.Missing(link) then
        if pays > 0 and (item.quality or 1) < 3 then return "vendor", "for " .. Items.ShortMoney(pays), "go", { "Why not auction it", NONE } end
        return "auction", "nobody has one listed, so you set the price", "auction", { "A vendor pays", pays > 0 and Items.ShortMoney(pays) or "nothing, no vendor buys it" }
    elseif can and ns.Prices.HasAuctions() then
        return "check", "no price seen yet", "hint", { "A vendor pays", pays > 0 and Items.ShortMoney(pays) .. " if it doesn't sell" or "nothing, no vendor buys it" }
    elseif pays > 0 then return "vendor", "for " .. Items.ShortMoney(pays), "go" end
end
local DO = { auction = "Auction it", vendor = "Sell it to a vendor", check = "Check the auction house first" }
local WILL = { auction = "auction, %s", vendor = "vendor, %s", check = "check the auction house first" }

-- Made by your own Engineering: is there any point in making more?
local function moreRow(rows, id)
    local me = ns.db.roster and ns.db.roster[ns.Storage.Me() or ""]
    for _, recipe in ipairs(me and me.books and me.books[ENGINEERING] or {}) do
        if recipe.out == id and recipe.diff then
            rows[#rows + 1] = { "Make more?", recipe.diff >= 3 and "no, it gives no more skill points" or "yes, it still levels Engineering" }
            break
        end
    end
    return rows
end
local function held(id, info)
    local bags, bank = ns.Storage.Mine(id)
    return math.max(info and info.stackCount or 1, bags + bank)
end

-- Ammo, scopes and gadgets that are nothing for you: a character of yours who can use it
-- first, then whichever pays more.
local function spentRows(id, info)
    if not spent(id) or Items.IsKept(id) then return nil end
    local item, rows, count = Items.Info(id), {}, held(id, info)
    local bound = info and info.isBound or item.bind == 1 or item.bind == 4
    local other = not bound and forAlt(id)
    local stray = strayAmmo(id)
    if other then
        rows[1] = { "Mail it to " .. ns.Storage.ColoredName(other.who), stray and ("your level %d hunter can use it"):format(other.level)
            or ("level %d, Engineering %d"):format(other.level, other.char.skills[ENGINEERING]), "hint" }
    end
    local what, words, kind, second = bestSale(id, info, count)
    if what then
        local text = DO[what]
        if other then text = "Or " .. text:sub(1, 1):lower() .. text:sub(2) end
        rows[#rows + 1] = { text .. (what ~= "check" and count > 1 and " (" .. count .. ")" or ""), words, kind }
        if second then rows[#rows + 1] = second end
        if what == "auction" then crowdRow(rows, "item:" .. id, count) end
    elseif not other then
        rows[1] = { "No use to you", "no vendor buys it, toss it if you need the room", "hint" }
    end
    local me = (UnitClass("player") or "character"):lower()
    if stray then rows[#rows + 1] = { "Why", ("your %s can't use %s"):format(me, shotWith(id)) }
    else
        local g, have = gadget(id), ns.Recipes.Skill(ENGINEERING)
        rows[#rows + 1] = { "Why", (have or 0) < g.need and ("it needs Engineering %d, %s"):format(g.need, have and "yours is " .. have or "your " .. me .. " has none")
            or ("about %d damage is too weak at level %d"):format(g.damage, UnitLevel("player") or 1) }
    end
    return moreRow(rows, id)
end

-- Gadgets you can use: keep some, and what to do with the others.
local SOME = 10
local function gadgetRows(id, info)
    local g = gadget(id)
    if not g or spent(id) then return nil end
    local count = held(id, info)
    local over = count > SOME
    local rows = { { over and "Keep " .. SOME .. " of them" or "Keep to use", g.damage and ("about %d damage, good at your level"):format(g.damage) or "you have the skill for it", "keep" } }
    local what, words, _, second = bestSale(id, info, over and count - SOME or count)
    if what then
        rows[2] = { over and ("The other %d"):format(count - SOME) or "If you don't want it", WILL[what]:format(words) }
        if second then rows[3] = second end
    end
    return moreRow(rows, id)
end

-- What to do with something you have no use for: rows, with the mark for its slot. why: what it is.
local function decide(id, info, why)
    local item, count = Items.Info(id), held(id, info)
    local bound = info and info.isBound or item.bind == 1 or item.bind == 4
    local pays, many = (item.price or 0) * count, count > 1 and " (" .. count .. ")" or ""
    local plain = (item.class == WEAPON or item.class == ARMOR) and (item.quality or 1) < 2
    local open = not bound and not plain and ns.Get("auctionHint") and ns.Prices.Sellable(id)
    if open and not ns.Prices.HasAuctions() then
        return { { DO.check, "no prices yet, a scan there tells me", "hint" }, { "Why", why }, { "A vendor pays", pays > 0 and Items.ShortMoney(pays) .. " if it doesn't sell" or "nothing, no vendor buys it" } }
    end
    local what, words, kind, second
    if open then what, words, kind, second = bestSale(id, info, count)
    elseif pays > 0 then what, words, kind = "vendor", "for " .. Items.ShortMoney(pays), "go" end
    if not what then return { { "Keep for now", why, "hint" }, { "Need the space?", "no vendor buys it, so it can only be tossed" } } end
    local rows = { { DO[what] .. (what ~= "check" and many or ""), words, kind }, { "Why", bound and why .. ", and it's soulbound" or why } }
    if second then rows[#rows + 1] = second end
    if what == "auction" then crowdRow(rows, info and info.hyperlink or "item:" .. id, count) end
    rows.mark = what == "vendor" and "sell" or what == "auction" and "auction" or nil
    return rows
end

-- Bags, quivers and pouches that are nothing for the ones you wear: a place in your bank,
-- a character of yours with a smaller one, or else a sale.
local HOLDS = { [2] = { 182, "herbs" }, [3] = { 333, "enchanting materials" }, [4] = { 202, "engineering parts" }, [6] = { 186, "ore and stones" }, [7] = { 165, "leather" } }
-- The smallest bag in these places that this one could replace; 0 for an empty place.
local function room(slots, size)
    local least
    for _, place in ipairs(slots or {}) do
        local worn = place.link and Items.Info(tonumber(tostring(place.link):match("item:(%d+)")) or 0)
        local n = not place.link and 0 or worn.class == 1 and worn.subclass == 0 and (place.size or 0) > 0 and place.size or nil
        if place.bought and place.container ~= Enum.BagIndex.ReagentBag and n and n < size then least = math.min(least or n, n) end
    end
    return least
end
local function spareBag(id, info)
    local item = Items.Info(id)
    if item.class ~= 1 and item.class ~= 11 or not item.name or item.quality == 0 or Items.IsKept(id) or ns.db.hiddenItems[id] then return nil end
    local bound = info and info.isBound or item.bind == 1 or item.bind == 4
    local size, needs = ns.Spotted.BagSize(id) or 0, item.reqLevel or 0
    local _, class = UnitClass("player")
    local function send(other, why)
        local rows = { { "Mail it to " .. ns.Storage.ColoredName(other.who), why, "keep" } }
        local what, words = bestSale(id, info, held(id, info))
        if what then rows[2] = { "Or " .. DO[what]:sub(1, 1):lower() .. DO[what]:sub(2), words } end
        rows.mark = "keep"
        return rows
    end
    if item.class == 11 or item.subclass == 1 then
        local owner, holds = item.class == 11 and "HUNTER" or "WARLOCK", item.class == 11 and "ammo" or "soul shards"
        if class == owner then
            return { { "Keep it if it's bigger", ("%d slots, only for %s"):format(size, holds), "hint" }, (item.price or 0) > 0 and { "If you don't want it", "a vendor pays " .. Items.ShortMoney(item.price) } or nil }
        end
        local other = not bound and alt(function(char, level) return char.class == owner and needs <= level + 3 end)
        if other then return send(other, ("your %s can use it for %s"):format(owner:lower(), holds)) end
        return decide(id, info, ("only %ss use it, for %s"):format(owner:lower(), holds))
    elseif item.subclass ~= 0 then
        local trade = HOLDS[item.subclass]
        if trade and ns.Recipes.Skill(trade[1]) then
            return { { "Keep it if you need the room", ("%d slots, only for %s"):format(size, trade[2]), "hint" }, (item.price or 0) > 0 and { "If you don't want it", "a vendor pays " .. Items.ShortMoney(item.price) } or nil }
        end
        local other = trade and not bound and alt(function(char) return char.skills and char.skills[trade[1]] end)
        if other then return send(other, "it holds their " .. trade[2]) end
        return decide(id, info, trade and "it only holds " .. trade[2] or "it only holds one kind of thing")
    end
    if size == 0 then return nil end
    local me = ns.Storage.Char()
    local bank = me and me.bank and not me.bank.doubt and room(me.bank.slots, size)
    if bank then
        local rows = { { "Use it in your bank", bank == 0 and "you have an empty bag slot there" or ("it's bigger than the %d slot bag there"):format(bank), "keep" } }
        local what, words = bestSale(id, info, held(id, info))
        if what then rows[2] = { "Or " .. DO[what]:sub(1, 1):lower() .. DO[what]:sub(2), words } end
        rows.mark = "keep"
        return rows
    end
    local other = not bound and alt(function(char, level)
        local least = needs <= level and char.bags and room(char.bags.slots, size)
        return least and 1000 - least
    end)
    if other then
        local least = 1000 - other.score
        return send(other, least == 0 and ("%d slots, they have an empty bag slot"):format(size) or ("%d slots, their smallest has %d"):format(size, least))
    end
    return decide(id, info, ("%d slots, none of your bags are smaller"):format(size))
end

local function suggestible(bag, slot, info)
    local id = info.itemID
    if spent(id) and forAlt(id) then return false end -- someone of yours can use it
    local item = Items.Info(id)
    local questInfo = C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemQuestInfo(bag, slot)
    local isQuestItem = questInfo and (questInfo.isQuestItem or questInfo.questID) and true or false
    if item.price and not Items.IsKept(id) and not info.isLocked and leftover(item, info, isQuestItem) then
        return true, true
    end
    if ns.Quests.FillsMine(id) or forUse(id) or ns.Upgrades.Of(info) or toLearn(id, info.hyperlink) or ns.Quests.IsLibram(id) or ns.Recipes.Wanted(id, info.stackCount or 1) or ns.Quests.Reputation(id) then return false end
    local quality = info.quality or item.quality
    if not quality or quality > ns.Get("cleanupMaxQuality") then return false end
    if Items.IsKept(id) or NEVER[item.class] and not strayAmmo(id) or info.isLocked then return false end
    if isQuestItem then return false end
    -- Items no vendor wants (Hearthstone, special items) are not trash.
    if not item.price or (item.price == 0 and quality > 0) then return false end
    if quality > 0 and protected(item, id) then return false end
    if inSet(bag, slot) or ns.Prices.Disenchant(info, false) then return false end
    if ns.Get("keepQuest") and ns.Quests.IsNeeded(id) then return false end
    return true
end

-- A bag with fewer slots than every bag you wear: its size and that of your smallest.
local PLAIN_BAG, SMALL_QUALITY = 0, 2
local function smallBag(id)
    local item = Items.Info(id)
    if item.class ~= 1 or item.subclass ~= PLAIN_BAG or (item.quality or 9) > SMALL_QUALITY or Items.IsKept(id) or ns.db.hiddenItems[id] then return nil end
    local size, least = ns.Spotted.BagSize(id), ns.Spotted.Smallest()
    if size and least and least > 0 and size < least then return size, least end
end

-- A bag with more slots than one you wear: its size, that bag's size and name (nil for
-- an empty place), and how many of your bags it could replace.
local function biggerBag(id)
    local item = Items.Info(id)
    if item.class ~= 1 or item.subclass ~= PLAIN_BAG or ns.db.hiddenItems[id] then return nil end
    if (item.reqLevel or 0) > (UnitLevel("player") or 1) then return nil end
    local size = ns.Spotted.BagSize(id)
    if not size then return nil end
    local least, which, places = nil, nil, 0
    for bag = 1, NUM_BAG_SLOTS or 4 do
        local n = Items.Slots(bag)
        if (n == 0 or Items.IsGeneral(bag)) and n < size then
            places = places + 1
            if not least or n < least then least, which = n, bag end
        end
    end
    if not least then return nil end
    local name
    if least > 0 and C_Container.ContainerIDToInventoryID then
        local fine, slot = pcall(C_Container.ContainerIDToInventoryID, which)
        local worn = fine and slot and GetInventoryItemID("player", slot)
        name = worn and Items.Info(worn).name
    end
    return size, least, name, places
end
local function bagRows(id)
    local size, least, name, places = biggerBag(id)
    if not size then return nil end
    local rows
    if least == 0 then rows = { { "Keep and equip it", "you have an empty place for a bag", "keep" }, { "You gain", size .. " slots" } }
    else
        rows = { { "Keep and equip it", "swap it with your " .. (name or least .. " slot bag"), "keep" },
            { "You gain", ("%d slots, from %d to %d"):format(size - least, least, size) },
            { "How", "drop it on that bag's place, empty the old one first if you must" } }
    end
    local bags, bank = ns.Storage.Mine(id)
    if bags + bank > places then rows[#rows + 1] = { "You have " .. bags + bank, places == 1 and "one is enough, the rest can go" or ("%d are enough, the rest can go"):format(places) } end
    return rows
end

-- What an auction of this stack brings, if it is worth it and yours to sell.
-- taken: how many of it are already spoken for by other stacks.
local function auctionable(bag, slot, info, taken)
    local id = info.itemID
    if Items.Info(id).class == PROJECTILE and not strayAmmo(id) or spent(id) and forAlt(id) then return nil end -- you or another of yours can use it
    if ns.Quests.FillsMine(id) or forUse(id) or ns.Upgrades.Of(info) or toLearn(id, info.hyperlink) or ns.Quests.IsLibram(id) or ns.Recipes.Wanted(id, info.stackCount or 1, taken) or ns.Quests.Reputation(id) then return nil end
    if (Items.Info(id).class == 1 or Items.Info(id).class == 11) and not biggerBag(id) then
        local spare = spareBag(id, info)
        if spare and spare.mark ~= "auction" then return nil end
    end
    if ns.Quests.CanFill(id) or Items.IsKept(id) or inSet(bag, slot) or not ns.Quests.Spare(id, (info.stackCount or 1) + (taken or 0)) then return nil end
    return ns.Prices.WorthAuction(info)
end

-- Rows for the tooltip, { left, right, kind }. lead: "Auction it" or "Or auction it".
local function auctionRows(rows, lead, info, brings, vendor, age, brief)
    local count = info.stackCount or 1
    if not brief then
        rows[#rows + 1] = { lead .. (count > 1 and " (" .. count .. ")" or ""), ("about %s after the cut"):format(Items.ShortMoney(brings)), "auction" }
    end
    if vendor > 0 then rows[#rows + 1] = { "A vendor pays", Items.ShortMoney(vendor) } end
    if age > 7 then rows[#rows + 1] = { "Rough estimate", ("from %d days ago"):format(age) }
    elseif age >= 2 then rows[#rows + 1] = { "Price seen", ("%d days ago"):format(age) } end
    local usual, seen = ns.Prices.Usual(info.hyperlink or info.itemID or 0)
    if usual and seen >= 3 then rows[#rows + 1] = { "It usually goes for", Items.ShortMoney(usual) .. (count > 1 and " each" or "") } end
    return crowdRow(rows, info.hyperlink or info.itemID, count)
end

-- "Keep" is only half an answer: where it should go if you don't want it.
local function unwanted(rows, id, info)
    if not rows or not info or Items.IsKept(id) then return rows end
    local count = math.max(info.stackCount or 1, (ns.Storage.Mine(id)))
    local item = Items.Info(id)
    local pays = (item.price or 0) * count
    local lead, at, add = "If you don't want it", 2, {}
    local tradable = ns.Get("auctionHint") and not info.isBound and (info.quality or 0) > 0 and item.bind ~= 1 and item.bind ~= 4
    local each = tradable and ns.Prices.Auction(info.hyperlink)
    local brings = each and ns.Prices.AfterCut(each * count)
    if brings and ns.Prices.BeatsVendor(brings - pays, pays) then
        add = { { lead, "auction it, about " .. Items.ShortMoney(brings), "auction" } }
        if pays > 0 then add[2] = { "A vendor pays", Items.ShortMoney(pays) } end
    elseif tradable and not each and ns.Prices.Missing(info.hyperlink) then
        add = { pays > 0 and { lead, "vendor it for " .. Items.ShortMoney(pays), "go" } or { lead, "try the auction house, you set the price", "auction" },
            { "At auction", "none were listed at your last scan" } }
    elseif tradable and not each and ns.Prices.HasAuctions() and ns.Prices.Sellable(id) then
        add = { { lead, "check the auction house first", "hint" },
            { "To get its price", ns.Prices.HasAuctionator() and "run an Auctionator scan there" or "open it and Stash checks prices" } }
        if pays > 0 then add[3] = { "A vendor pays", Items.ShortMoney(pays) } end
    elseif pays > 0 then
        add = { { lead, "vendor it for " .. Items.ShortMoney(pays), "go" } }
    end
    for i, row in ipairs(add) do table.insert(rows, at + i - 1, row) end
    return rows
end

-- Every stack that may go: leftovers of finished quests, then the cheapest;
-- what is worth auctioning comes last. Kept until something changes.
local ranked, marks, places, auctions
local sells = {} -- every slot with something for a vendor
local function rank()
    if ranked then return ranked end
    ranked, marks, places, auctions, sells = {}, {}, {}, {}, {}
    local taken, worn = {}, {}
    Items.EachBagItem(function(bag, slot, info)
        -- Every bag gets its marks; only room in the ordinary ones is worth tossing for.
        do
            local general = Items.IsGeneral(bag)
            local up = not inSet(bag, slot) and ns.Upgrades.Of(info)
            local may, done
            if general then may, done = suggestible(bag, slot, info) end
            local count = info.stackCount or 1
            local brings, vendor
            -- Bags you could wear yourself stay, as many as you have use for.
            local _, _, _, places = biggerBag(info.itemID)
            if places then worn[info.itemID] = (worn[info.itemID] or 0) + 1 end
            if not (places and worn[info.itemID] <= places) and not ns.Prices.Disenchant(info, inSet(bag, slot)) then
                brings, vendor = auctionable(bag, slot, info, taken[info.itemID])
            end
            if brings then
                taken[info.itemID] = (taken[info.itemID] or 0) + count
                auctions[#auctions + 1] = { bag = bag, slot = slot, id = info.itemID, count = count, value = brings,
                    gain = brings - vendor }
                marks[bag * 1000 + slot] = "auction"
            end
            if may then
                ranked[#ranked + 1] = { bag = bag, slot = slot, id = info.itemID, count = count, done = done or false,
                    auction = brings ~= nil, value = brings or ns.Prices.Each(info.itemID, info.hyperlink, info.quality, info.isBound) * count }
            elseif inSet(bag, slot) then marks[bag * 1000 + slot] = "set"
            elseif up then marks[bag * 1000 + slot] = up.guess and "maybe" or (up.later or up.off) and "keep" or up.kind == "trade" and "maybe" or "equip"
            elseif ns.Quests.Reputation(info.itemID) then marks[bag * 1000 + slot] = "rep"
            elseif not brings and ns.Prices.Disenchant(info, inSet(bag, slot)) then
                marks[bag * 1000 + slot] = "disenchant"
            end
        end
    end)
    table.sort(auctions, function(a, b)
        if a.gain ~= b.gain then return a.gain > b.gain end
        if a.bag ~= b.bag then return a.bag < b.bag end
        return a.slot < b.slot
    end)
    table.sort(ranked, function(a, b)
        if a.auction ~= b.auction then return b.auction end
        if a.done ~= b.done then return a.done end
        if a.value ~= b.value then return a.value < b.value end
        if a.bag ~= b.bag then return a.bag < b.bag end
        return a.slot < b.slot
    end)
    for _, entry in ipairs(ranked) do
        if not entry.auction then sells[entry.bag * 1000 + entry.slot] = true end
    end
    for i = 1, math.min(#ranked, ns.Get("markCount")) do
        if not ranked[i].auction then
            local key = ranked[i].bag * 1000 + ranked[i].slot
            marks[key], places[key] = i == 1 and "best" or "drop", i
        end
    end
    return ranked
end

for _, event in ipairs({ "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED", "PACKRAT_SETTING", "PACKRAT_KEEP",
    "PACKRAT_STORAGE", "PACKRAT_BANK", "PACKRAT_GEAR", "EQUIPMENT_SETS_CHANGED", "UPDATE_FACTION", "PACKRAT_QUESTS", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "SKILL_LINES_CHANGED", "PLAYER_LEVEL_UP" }) do
    ns.On(event, function() ranked = nil end)
end

function Cleanup.Candidates(limit)
    local out = {}
    for i, entry in ipairs(rank()) do
        if i > limit then break end
        out[i] = entry
    end
    return out
end

-- While there is room, things a vendor pays for are to sell, not to toss.
function Cleanup.Room() return ns.Get("sellFirst") and Items.FreeSlots() > ns.Get("cleanupFree") end
local function vendorPays(id, count) return (Items.Info(id).price or 0) * (count or 1) end

-- Things nobody of yours needs, that a vendor should have although the auction house
-- pays a little more: "sell" and why; "ask" when its auction price is not known.
local SOLD = { [WEAPON] = true, [ARMOR] = true, [TRADE_GOODS] = true, [REAGENT] = true, [3] = true, [RECIPE] = true }
local function plainSale(id, info)
    local item = Items.Info(id)
    if not item.name or not SOLD[item.class or 0] or info.isBound or item.bind == 1 or item.bind == 4 or (info.quality or 0) < 1 or (item.price or 0) <= 0 then return nil end
    if Items.IsKept(id) or forUse(id) or ns.db.hiddenItems[id] or ns.Recipes.Wanted(id, info.stackCount or 1) or not ns.Quests.Spare(id, info.stackCount or 1) then return nil end
    if TOOLS[id] or ns.Quests.FillsMine(id) or item.class == WEAPON and item.subclass == FISHING_POLE or ns.Upgrades.Of(info) or toLearn(id, info.hyperlink) or ns.Prices.Disenchant(info, false) then return nil end
    local each = ns.Prices.Auction(info.hyperlink)
    local count = math.max(info.stackCount or 1, (ns.Storage.Mine(id)))
    if not each then
        if item.class ~= WEAPON and item.class ~= ARMOR or (info.quality or 0) < 2 or not ns.Prices.HasAuctions() then return nil end
        if not ns.Prices.Missing(info.hyperlink) then return "ask" end
        -- Nobody has this one listed: what other versions of it go for decides. Without any, only
        -- something rare is worth the deposit.
        local other, kinds = ns.Prices.Versions(info.hyperlink)
        if other then
            local brings, vendor = ns.Prices.AfterCut(other), item.price
            if ns.Prices.BeatsVendor(brings - vendor, vendor) then return "try", ("%d other %s listed from %s"):format(kinds, kinds == 1 and "version" or "versions", Items.ShortMoney(other)), brings end
            return "sell", ("none listed, and others like it sell for only %s"):format(Items.ShortMoney(other))
        end
        if (info.quality or 0) >= 3 then return "try", "nobody has one listed, so you set the price" end
        return "sell", NONE
    end
    local vendor, brings = item.price * count, ns.Prices.AfterCut(each * count)
    local gain = brings - vendor
    if ns.Prices.BeatsVendor(gain, vendor) then return nil end
    if gain <= 0 then return "sell", "it pays no more after the cut" end
    if gain < ns.Get("auctionGain") then return "sell", ("only %s more, not worth the trouble"):format(Items.ShortMoney(gain)) end
    return "sell", ("%s more if it sells, but you can lose the %s deposit"):format(Items.ShortMoney(gain), Items.ShortMoney(ns.Prices.Deposit(vendor)))
end

-- Worth a try at the auction house though nobody has one listed: true, and about what it brings if known.
function Cleanup.Try(id, info)
    local sale, _, brings = plainSale(id, info)
    if sale == "try" then return true, brings end
    if sale or words[id] ~= "auction" or ns.Prices.WorthAuction(info) then return false end
    local each = ns.Prices.Auction(info.hyperlink) or ns.Prices.AuctionID(id)
    return true, each and ns.Prices.AfterCut(each * (info.stackCount or 1)) or nil
end

-- What to take to a vendor, the most money first; and all of it together.
function Cleanup.Sells()
    local out, total = {}, 0
    for _, entry in ipairs(rank()) do
        local pays = not entry.auction and vendorPays(entry.id, entry.count) or 0
        if pays > 0 then
            out[#out + 1] = { bag = entry.bag, slot = entry.slot, id = entry.id, count = entry.count, done = entry.done, pays = pays }
            total = total + pays
        end
    end
    table.sort(out, function(a, b)
        if a.pays ~= b.pays then return a.pays > b.pays end
        return a.bag * 1000 + a.slot < b.bag * 1000 + b.slot
    end)
    return out, total
end

-- What to toss: the same, without what is worth auctioning.
-- done: true for quest leftovers only, false for trash only, nil for both.
function Cleanup.Toss(limit, done)
    local out = {}
    for _, entry in ipairs(rank()) do
        if #out >= limit or entry.auction then break end
        if done == nil or entry.done == done then out[#out + 1] = entry end
    end
    return out
end

-- The stacks worth auctioning, the most extra gold first; and all of it.
function Cleanup.Auctions(limit)
    rank()
    local all, by, total = {}, {}, 0
    for _, entry in ipairs(auctions) do
        total = total + entry.value
        -- Stacks of the same thing are one thing.
        local same = (Items.Info(entry.id).stack or 1) > 1 and by[entry.id]
        if same then same.count, same.value, same.gain = same.count + entry.count, same.value + entry.value, same.gain + entry.gain
        else
            local copy = {}
            for k, v in pairs(entry) do copy[k] = v end
            by[entry.id] = copy
            all[#all + 1] = copy
        end
    end
    table.sort(all, function(a, b)
        if a.gain ~= b.gain then return a.gain > b.gain end
        if a.bag ~= b.bag then return a.bag < b.bag end
        return a.slot < b.slot
    end)
    local out = {}
    for i = 1, math.min(limit, #all) do out[i] = all[i] end
    return out, total, #all
end

local function marksShow()
    local mode = ns.Get("markMode")
    local free = Items.FreeSlots()
    return mode == "always" or mode == "nearlyFull" and free <= ns.Get("cleanupFree")
        or mode == "looting" and Cleanup.looting and free == 0
end

-- Does the item's own text say what using it does?
local function saysUse(id)
    local data = C_TooltipInfo and C_TooltipInfo.GetHyperlink and C_TooltipInfo.GetHyperlink("item:" .. id)
    local start = ITEM_SPELL_TRIGGER_ONUSE or "Use:"
    if not data or not data.lines then return true end
    for _, line in ipairs(data.lines) do
        local text = line.leftText
        if text and not ns.Hidden(text) and text:sub(1, #start) == start and #text > #start + 1 then return true end
    end
    return false
end

-- The last word on things nothing else was said about.
local PETS, MOUNTS, HEARTHSTONE = 2, 5, 6948
local function lastWord(id, item, inBank)
    if ns.db.hiddenItems[id] or id == HEARTHSTONE then return nil end
    if item.class == QUEST and not ns.Quests.Known(id) then
        local from = ns.Quests.DroppedBy(id)
        local usable = C_Item.GetItemSpell and C_Item.GetItemSpell(id)
        local rows = { { "Keep for now", usable and (saysUse(id) and "no quest wants it, but you can use it: see the green text"
            or "you can use it, but the game doesn't say where") or "no quest I know asks for it", "hint" } }
        if from then rows[2], rows[3] = { "It comes from", from }, { "Tip", "what it's for is often close by" } end
        return rows
    end
    local recipe = ns.Recipes.Of(id)
    if recipe then return ns.Recipes.Text(recipe) end
    if ns.Quests.Summons(id) and ns.Quests.Verdict(id) ~= "finished" then
        return withSummons(id, { { "Keep for now", "it helps to summon a boss", "hint" } })
    end
    local pending = ns.Quests.ready and ns.Quests.Pending(id)
    if pending then return { { "Keep for now", "goes with " .. pending .. ", not done yet", "hint" } } end
    local price = item.price or 0
    if item.quality == 0 then
        return inBank and price > 0 and { { "Sell it", "junk, a vendor pays " .. Items.ShortMoney(price), "go" } } or nil
    end
    -- Things with a use of their own (Hearthstone, toys) speak for themselves.
    local spell = C_Item.GetItemSpell and C_Item.GetItemSpell(id)
    if spell and item.class == MISC and item.bind == 1 and price == 0 and item.subclass ~= PETS
        and item.subclass ~= MOUNTS and not forUse(id) and not ns.Quests.Known(id) then
        return { { "Keep for now", saysUse(id) and "it still has a use, see the green text" or "you can use it, but the game doesn't say what for", "hint" } }
    end
    if item.class == MISC and item.name and not spell and not forUse(id) and item.subclass ~= PETS and item.subclass ~= MOUNTS then
        return ns.Quests.Oddity(id, price)
    end
end

-- What the tooltip says about an item in your bags or your bank: a list of rows,
-- { left, right, kind }, or nil. A closed bank can't be read, so then it is only
-- what can be said from the item itself. kind: "keep", "go", "auction", "hint", "title" or nil.
local function advise(id)
    local bag, slot = Items.Find(id)
    local inBank = false
    if not bag then
        bag, slot = Items.FindInBank(id)
        local _, stored = ns.Storage.Mine(id)
        inBank = bag ~= nil or stored > 0
        -- Not yours: what it is for can still be said.
        if not inBank then return ns.Quests.Purpose(id) or Items.IsKey(id) and ns.Quests.Key(id) or nil end
    end
    if Items.IsKept(id) then return { { "Keep", "on your keep list", "keep" } } end
    local holiday = not ns.db.hiddenItems[id] and ns.Quests.Holiday(id)
    if holiday then return holiday end
    local verdict, quest = ns.Quests.Verdict(id)
    if ns.db.hiddenItems[id] and verdict then return nil end -- the player wants no quest text here
    local secret = not verdict and not ns.db.hiddenItems[id] and ns.Quests.Secret(id)
    if secret then return secret end
    local purpose = ns.Quests.Purpose(id)
    if purpose then return purpose end
    local bigger = bagRows(id)
    if bigger then return bigger end
    local spare = not ns.db.hiddenItems[id] and not verdict and spareBag(id, bag and C_Container.GetContainerItemInfo(bag, slot))
    if spare then return spare end
    local libram = ns.Quests.Libram(id)
    if libram then
        local brings, vendor, age
        if bag then brings, vendor, age = ns.Prices.WorthAuction(C_Container.GetContainerItemInfo(bag, slot)) end
        return brings and auctionRows(libram, "Or auction it", C_Container.GetContainerItemInfo(bag, slot), brings, vendor, age) or libram
    end
    if verdict == "finished" and ns.Quests.BookState(id) == "spare" then
        return { { "Get rid of it", "you already handed in this book", "go" } }
    end
    if not bag then
        if useless(id) then return withSummons(id, { { "Get rid of it", "you finished " .. quest, "go" } }) end
        if verdict == "needed" then return ns.Quests.Clue(id) or ns.Quests.Book(id) or ns.Quests.Parts(id, withSummons(id, { { "Keep", "needed for " .. quest, "keep" } })) end
        if Items.IsKey(id) then return ns.Quests.Key(id) end
        return not verdict and (spentRows(id) or gadgetRows(id) or lastWord(id, Items.Info(id), true)) or nil
    end
    local info, item = C_Container.GetContainerItemInfo(bag, slot), Items.Info(id)
    local member, sets = inSet(bag, slot)
    if member then
        return { { "Keep", type(sets) == "string" and sets ~= "" and "part of your set " .. sets or "part of an equipment set", "keep" } }
    end
    local recipe = toLearn(id, info.hyperlink)
    if recipe and verdict ~= "needed" then
        local rows = ns.Recipes.Text(recipe)
        local brings, vendor, age = ns.Prices.WorthAuction(info)
        if brings then auctionRows(rows, "Or auction it", info, brings, vendor, age) end
        return rows
    end
    local up = ns.Upgrades.Of(info)
    if up then
        local brings, vendor, age = ns.Prices.WorthAuction(info)
        local rows = ns.Upgrades.Text(up, info.hyperlink)
        if brings and (up.later or up.off or up.guess or up.kind == "trade") then auctionRows(rows, "Or auction it", info, brings, vendor, age)
        elseif up.kind == "trade" and not up.later and not up.off then
            local price = (item.price or 0) > 0 and "a vendor pays " .. Items.ShortMoney(item.price) or "no vendor buys it"
            rows[#rows + 1] = { "If you pass on it", info.isBound and price .. ", it's soulbound" or price }
        elseif brings then
            rows[#rows + 1] = { "Equip or auction?", nil, "title" }
            local before, after = ns.Upgrades.Choice(up, info, brings)
            for _, row in ipairs(before) do rows[#rows + 1] = row end
            auctionRows(rows, nil, info, brings, vendor, age, true)
            for _, row in ipairs(after) do rows[#rows + 1] = row end
        end
        return rows
    end
    if verdict ~= "needed" and Items.IsKey(id) then return ns.Quests.Key(id) end
    local rep = verdict ~= "needed" and ns.Quests.Reputation(id)
    if rep then
        local bags, bank = ns.Storage.Mine(id)
        local rows = ns.Quests.ReputationText(rep, bags + bank)
        if not forUse(id) then
            local brings, vendor, age = ns.Prices.WorthAuction(info)
            if brings then auctionRows(rows, "Or auction it", info, brings, vendor, age) end
        end
        return rows
    end
    if verdict == "needed" then
        local clue = ns.Quests.Clue(id) or ns.Quests.Book(id)
        if clue then return clue end
        local spare, blocker = ns.Quests.Spare(id, info.stackCount or 1)
        local brings, vendor, age
        if not forUse(id) then brings, vendor, age = ns.Prices.WorthAuction(info) end
        if brings and spare then
            local rows = auctionRows({}, "Auction it", info, brings, vendor, age)
            rows[#rows + 1] = { "You keep enough", "for " .. quest, "keep" }
            return rows
        end
        local rows = ns.Quests.Parts(id, withSummons(id, { { "Keep", "needed for " .. quest, "keep" } }))
        -- A quest for another day: the choice is yours.
        if brings and blocker == "later" then auctionRows(rows, "Or auction it", info, brings, vendor, age) end
        return rows
    end
    local crate, takes = ns.Quests.FillsMine(id)
    if crate then
        local rows = { { "Keep for your crate", ("%d of them fill it"):format(takes), "keep" } }
        local brings, vendor, age = ns.Prices.WorthAuction(info)
        return brings and auctionRows(rows, "Or auction it", info, brings, vendor, age) or rows
    end
    local nothing = spentRows(id, info)
    if nothing then return nothing end
    local stones = ns.Recipes.StoneRows(id)
    if stones then return stones[1][3] == "keep" and unwanted(stones, id, info) or stones end
    local crafts = ns.Recipes.UseRows(id)
    local raid = not crafts and ns.Recipes.ForRaid(id)
    if raid then return unwanted({ { "Keep for raids", "makes " .. raid, "keep" } }, id, info) end
    if crafts then
        local brings, vendor, age = ns.Prices.WorthAuction(info)
        local more, enough, total = ns.Recipes.Surplus(id), ns.Recipes.Enough(id)
        if more > 0 then
            crafts[#crafts + 1] = { "More than enough", ("you have %d, %d will do"):format(total, enough), "hint" }
            local each = brings and brings / (info.stackCount or 1) or vendorPays(id)
            crafts[#crafts + 1] = { (brings and "Auction " or "Sell ") .. more .. " of them", "about " .. Items.ShortMoney(math.floor(each * more)), brings and "auction" or "go" }
            return crafts
        end
        return brings and auctionRows(crafts, "Or auction it", info, brings, vendor, age) or crafts
    end
    local own = gadgetRows(id, info)
    if own then return own end
    local fits, stat, spec = ns.Buffs.Of(id)
    local keep = fits == "good" and { "Keep", ("%s helps your %s"):format(stat, spec), "keep" }
        or fits == "some" and { "Keep if you like", ("%s is a small help for %s"):format(stat, spec), "keep" }
        or fits == "other" and { "Keep for your other spec", ("%s helps %s"):format(stat, spec), "keep" }
    if keep then return unwanted({ keep }, id, info) end
    if fits == "none" then
        local why = { "Why", ("%s does little for %s"):format(stat, spec) }
        local count = math.max(info.stackCount or 1, (ns.Storage.Mine(id)))
        local brings, vendor, age = ns.Prices.WorthAuction(info)
        if brings then
            local rows = auctionRows({}, "Auction it", info, brings, vendor, age)
            rows[#rows + 1] = why
            return rows
        end
        if vendorPays(id) > 0 then
            local rows = { { "Sell it to a vendor" .. (count > 1 and " (" .. count .. ")" or ""), "for " .. Items.ShortMoney(vendorPays(id, count)), "go" }, why }
            if not info.isBound and (info.quality or 0) > 0 and ns.Get("auctionHint") and ns.Prices.HasAuctions() and ns.Prices.Sellable(id) and not ns.Prices.Auction(info.hyperlink) then
                rows[3] = ns.Prices.Missing(info.hyperlink) and { "Why not auction it", NONE } or { "Or auction it", "no price yet, check the auction house" }
            end
            return rows
        end
        return { { "Get rid of it", why[2], "go" } }
    end
    local better, amounts = ns.Prices.Disenchant(info, false)
    if better then
        local worth = amounts.disenchant and "about " .. Items.ShortMoney(amounts.disenchant) .. " in materials" or "for the materials"
        local rows = { amounts.who == "me" and { "Disenchant it", worth, "hint" }
            or { "Send it to " .. ns.Storage.ColoredName(amounts.who), "to disenchant, " .. worth, "hint" } }
        local likely = ns.Enchant.LikelyText(amounts.likely)
        if likely then rows[2] = { "You'll likely get", likely } end
        local user = amounts.learn and amounts.user
        if user and not user.me and amounts.who == "me" then rows[#rows + 1] = { "Then send them to", ("%s, to level Enchanting %d"):format(user.name, user.have) }
        elseif user and amounts.save then rows[#rows + 1] = { "Save the materials", ("for %s Enchanting: %d now, needs %d"):format(user.me and "your" or user.name .. "'s", user.have, user.limit or 0) }
        elseif user then rows[#rows + 1] = { "Good for leveling", ("%s Enchanting %d can use it"):format(user.me and "your" or user.name .. "'s", user.have) } end
        if amounts.auction then rows[#rows + 1] = { "At auction", "about " .. Items.ShortMoney(amounts.auction) } end
        rows[#rows + 1] = { "A vendor pays", Items.ShortMoney(amounts.vendor) }
        return rows
    end
    local brings, vendor, age = auctionable(bag, slot, info)
    if brings then
        local all = (ns.Storage.Mine(id))
        if all > (info.stackCount or 1) and ns.Quests.Spare(id, all) then -- every stack in your bags
            local n = all / (info.stackCount or 1)
            return auctionRows({}, "Auction it", { stackCount = all, hyperlink = info.hyperlink, itemID = id }, math.floor(brings * n), math.floor(vendor * n), age)
        end
        return auctionRows({}, "Auction it", info, brings, vendor, age)
    end
    local place, entry
    for i, candidate in ipairs(rank()) do
        if candidate.id == id then place, entry = i, candidate break end
    end
    if verdict == "finished" and (entry or useless(id) or (item.price or 0) > 0 and not forUse(id)) then
        return withSummons(id, { { (item.price or 0) > 0 and "Sell it" or "Get rid of it", "you finished " .. quest, "go" } })
    end
    if place then
        local pays = vendorPays(id, entry.count)
        local rows
        if pays > 0 and Cleanup.Room() then
            rows = { { "Sell it to a vendor", "for " .. Items.ShortMoney(pays), "go" } }
        else
            rows = { place == 1 and { "Toss this first", "worth " .. Items.ShortMoney(entry.value), "go" }
                or { "Number " .. place .. " to toss", "worth " .. Items.ShortMoney(entry.value), "hint" } }
            if pays > 0 then rows[2] = { "Or sell it to a vendor", "for " .. Items.ShortMoney(pays) } end
        end
        -- Why not the auction house.
        local each = pays > 0 and not info.isBound and ns.Prices.Auction(info.hyperlink)
        if each then
            local brings = ns.Prices.AfterCut(each * entry.count)
            rows[#rows + 1] = { "At auction", brings > pays and "about " .. Items.ShortMoney(brings) .. ", hardly more" or "it pays no more" }
        end
        return rows
    end
    if (outgrown(id) or ns.Quests.OtherClass(id) or smallBag(id)) and vendorPays(id) > 0 then
        return { { "Sell it to a vendor", "for " .. Items.ShortMoney(vendorPays(id, info.stackCount)), "go" } }
    end
    local sale, why, brings = plainSale(id, info)
    if sale == "sell" then
        local all = math.max(info.stackCount or 1, (ns.Storage.Mine(id)))
        return { { "Sell it to a vendor" .. (all > 1 and " (" .. all .. ")" or ""), "for " .. Items.ShortMoney(vendorPays(id, all)), "go" }, { "Why not auction it", why } }
    elseif sale == "try" then
        local rows = { { "Auction it", brings and "about " .. Items.ShortMoney(brings) .. ", going by others like it" or "ask for a good bit more than a vendor pays", "auction" },
            { "Why", why }, { "A vendor pays", Items.ShortMoney(vendorPays(id)) } }
        rows.try = true
        return rows
    elseif sale == "ask" then
        -- No auction price yet: still a clear next step, and how to get the price.
        local pays = Items.ShortMoney(vendorPays(id))
        local how = ns.Prices.HasAuctionator() and "open the auction house and run an Auctionator scan"
            or "open the auction house and Stash checks prices for you"
        return { { "Check the auction house first", "gear like this often sells for more", "hint" },
            { "A vendor pays", pays .. " if it doesn't sell" },
            { "To get its price", how } }
    end
    if not forUse(id) and ns.Prices.VendorIsFine(info) then return { { "Sell to a vendor", "auctions pay no more", "hint" } } end
    return lastWord(id, item, inBank)
end

-- How long an item still exists ("6 days"), from its own tooltip; nil for what stays.
local lasting = {} -- items that are known to stay
local conjured = {} -- made by a mage or warlock: gone 15 minutes after logging out
local function timeLeft(bag, slot, id)
    if lasting[id] then return nil end
    local data = C_TooltipInfo and C_TooltipInfo.GetBagItem and C_TooltipInfo.GetBagItem(bag, slot)
    local start = (ITEM_DURATION_DAYS or "Duration: %d"):match("^(.-)%s*%%") or "Duration:"
    if start == "" then return nil end
    for _, line in ipairs(data and data.lines or {}) do
        local text = line.leftText
        if text and not ns.Hidden(text) and text == (ITEM_CONJURED or "Conjured Item") then conjured[id] = true end
        if text and not ns.Hidden(text) and text:sub(1, #start) == start and text:find("%d") then
            return (text:sub(#start + 1):gsub("^[%s:]+", ""))
        end
    end
    if data and data.lines and #data.lines > 1 and Items.Info(id).name then lasting[id] = true end
end

-- What a thing to use does for you, from its own text: how much of your health or
-- mana it gives back, how long it lasts, and when it is best used.
local KINDS = { FOOD = 5, ELIXIR = 2, FLASK = 3, SCROLL = 4, COATING = 6, BANDAGE = 7, BOMB = 2, DEVICE = 3 }
local function shareOf(amount, what)
    local all
    if what == "mana" then all = UnitPowerMax and UnitPowerMax("player", 0) else all = UnitHealthMax and UnitHealthMax("player") end
    if type(all) ~= "number" or ns.Hidden(all) then return amount .. " " .. what end
    if all <= 0 then return what == "mana" and "mana, which you don't have" or amount .. " " .. what end
    local percent = math.floor(amount / all * 100 + 0.5)
    if percent >= 95 then return "all of your " .. what end
    return ("%d %s, %d%% of yours"):format(amount, what, math.max(1, percent))
end
local function lasts(text)
    local n, unit = text:match("for (%d+) (%a+)%.?$")
    if not n then n, unit = text:match("for (%d+) (%a+)") end
    if not n then n, unit = text:match("lasts (%d+) (%a+)") end
    if not n then return nil end
    return unit:find("^h") and n .. (n == "1" and " hour" or " hours") or unit:find("^m") and n .. " min" or unit:find("^s") and n .. " sec" or nil
end
local function useRows(id, item)
    local data = C_TooltipInfo and C_TooltipInfo.GetHyperlink and C_TooltipInfo.GetHyperlink("item:" .. id)
    local start, text = ITEM_SPELL_TRIGGER_ONUSE or "Use:", nil
    for _, line in ipairs(data and data.lines or {}) do
        local left = line.leftText
        if left and not ns.Hidden(left) and left:sub(1, #start) == start and #left > #start + 1 then text = left:sub(#start + 1) break end
    end
    local sub = item.class == CONSUMABLE and item.subclass
    if item.class == MISC then return { { "Keep", "some of your spells use it up", "keep" } } end
    if not text then return { { "Yours to use", "but the game doesn't say what it does", "keep" } } end
    text = text:lower():gsub("(%d)[,%.](%d%d%d)", "%1%2"):gsub("%s*%b()%s*$", ""):gsub("^%s+", "")
    local gives = {}
    local percent, seconds = text:match("(%d+)%% of your health and mana per second for (%d+)")
    if percent then
        local all = math.min(100, percent * seconds)
        gives[1] = (all == 100 and "all" or all .. "%") .. " of your health and mana"
    elseif text:find("restores") or text:find("heals") then
        local low, high, what = text:match("(%d+) to (%d+) (%a+)")
        if low and (what == "health" or what == "mana") then gives[1] = shareOf(math.floor((low + high) / 2), what) end
        if not low then
            local health, mana = text:match("restores (%d+) health"), text:match("restores (%d+) mana") or text:match("and (%d+) mana")
            health = health or text:match("heals (%d+) damage")
            if health then gives[1] = shareOf(tonumber(health), "health") end
            if mana and (tonumber(mana) or 0) > 20 then gives[#gives + 1] = shareOf(tonumber(mana), "mana") end
        end
    end
    local fed, time = text:find("well fed", 1, true), lasts(text)
    local rows, eat = {}, sub == KINDS.FOOD or text:find("remain seated", 1, true)
    for i, what in ipairs(gives) do rows[i] = { i == 1 and "It gives back" or "   and", what, i == 1 and "keep" or nil } end
    local function add(left, right) rows[#rows + 1] = { left, right, #rows == 0 and "keep" or nil } end
    if eat then
        if fed then add("Extra", "makes you well fed, see the green text") add("Best used", "before a boss or a long fight")
        else add("Best used", "between fights, sitting down") end
    elseif sub == KINDS.BANDAGE then add("Best used", "when nothing hits you, a hit stops it")
    elseif #gives > 0 then add("Best used", "in a fight, when you run low")
    elseif item.class == TRADE_GOODS and sub == false and item.subclass == KINDS.BOMB then add("Best used", "thrown at a group of enemies")
    elseif text:find("teleport") or text:find("returns you") then add("Good for", "getting around quickly")
    elseif text:find("teaches you") or text:find("learn") then add("Use it once", "you learn something new from it")
    elseif text:find("invulnerab") or text:find("immun") or text:find("absorb") then add("Good for", "taking less damage") add("Best used", "just before the big hit")
    elseif text:find("run speed") or text:find("movement speed") then add("Good for", "getting away, or getting there")
    elseif text:find("invisib") or text:find("stealth") then add("Good for", "sneaking past enemies")
    elseif text:find("summon") or text:find("calls ") then add("Good for", "calling something to your side")
    elseif sub == KINDS.FLASK then add("Good for", "raids, a strong buff") add("Best used", "before a boss")
    elseif sub == KINDS.ELIXIR or sub == KINDS.SCROLL or text:find("increase") then add("Good for", "a buff, see the green text") add("Best used", "before a dungeon, a boss or a hard quest")
    elseif sub == KINDS.COATING or text:find("weapon") and text:find("sharpen") then add("Good for", "making your gear better for a while")
    elseif text:find("open") or text:find("contain") then add("Open it", "to see what's inside")
    elseif text:find("damage") then add("Good for", "hurting enemies")
    elseif text:find("costume") or text:find("transform") or text:find("firework") or text:find("drunk") or text:find("alcohol") then add("Good for", "a bit of fun")
    else add("Yours to use", "it does what the green text says") end
    if time and #gives == 0 then add("It lasts", time) end
    return rows
end

-- When there is no advice: at least what kind of thing it is, so that nothing is
-- left without a word. These rows are marked "basic" and get no mark on the slot.
local BAG, AMMO, GEMS, QUIVER = 1, 6, 3, 11
local function mine(id)
    local bag, slot = Items.Find(id)
    if not bag then bag, slot = Items.FindInBank(id) end
    return bag and C_Container.GetContainerItemInfo(bag, slot)
end
local function based(rows) rows.basic = true return rows end
local function basics(id)
    local item = Items.Info(id)
    if not item.name or not ns.Get("tipBasics") or ns.db.hiddenItems[id] or not ns.Quests.ready then return nil end
    local class = item.class
    local price = (item.price or 0) > 0 and "a vendor pays " .. Items.ShortMoney(item.price) .. ((item.stack or 1) > 1 and " each" or "") or "no vendor buys it"
    local row
    if id == HEARTHSTONE then row = { "Keep", "it takes you home", "keep" }
    elseif item.quality == 0 then
        if (item.price or 0) <= 0 then return { { "Toss it", "junk, and no vendor buys it", "go" }, basic = true } end
        return { { "Sell it to a vendor", "for " .. Items.ShortMoney(vendorPays(id, held(id))), "go" }, { "Why", "it's junk" }, basic = true }
    elseif ns.Quests.OtherClass(id) then return based(decide(id, mine(id), "it isn't for your class"))
    elseif class == QUEST and ns.Quests.Again(id) then
        local rows = ns.Quests.Again(id)
        rows.basic = true
        return rows
    elseif class == CONSUMABLE or forUse(id) then
        local rows = useRows(id, item)
        rows.basic = true
        return rows
    elseif class == WEAPON or class == ARMOR then
        local bag, slot = Items.Find(id)
        if not bag then bag, slot = Items.FindInBank(id) end
        local info = bag and C_Container.GetContainerItemInfo(bag, slot)
        local _, _, _, place = C_Item.GetItemInfoInstant(id)
        if place == "INVTYPE_TABARD" or place == "INVTYPE_BODY" then
            return { { "Keep it if you like the look", "it does nothing else", "hint" }, { "If you don't want it", price }, basic = true }
        end
        -- Good gear that is bound can have a use I can't see: your call, and no mark.
        if (item.quality or 1) >= 3 and (info and info.isBound or item.bind == 1) then
            return { { "Sell it if you need the space", price, "hint" }, { "Why", "no upgrade that I can see, and it's soulbound" }, basic = true }
        end
        local rows = based(decide(id, info, "no upgrade that I can see"))
        rows.none = true
        return rows
    elseif class == TRADE_GOODS or class == REAGENT or class == GEMS then
        return based(decide(id, mine(id), "a crafting material you don't need"))
    elseif class == RECIPE then return based(decide(id, mine(id), "a recipe for none of your professions"))
    elseif class == BAG or class == QUIVER then return based(spareBag(id, mine(id)) or decide(id, mine(id), "a spare bag"))
    elseif class == AMMO then row = { "Keep", "ammo for you to shoot", "keep" }
    elseif class == MISC and item.subclass == PETS then row = { "Keep", "a pet, yours to call", "keep" }
    elseif class == MISC and item.subclass == MOUNTS then row = { "Keep", "a mount, yours to ride", "keep" }
    elseif class == QUEST then row = { "Keep for now", "a quest item, nothing to do with it yet", "hint" }
    elseif C_Item.GetItemSpell and C_Item.GetItemSpell(id) then return { { "Keep for now", "you can use it, see the green text", "hint" }, { "If you don't want it", price }, basic = true }
    else
        local rows = based(decide(id, mine(id), "I know no use for it"))
        rows.mark = nil -- not sure enough for that
        return rows
    end
    return { row, basic = true }
end

-- Your other characters on this realm and side who could wear a piece of gear
-- that isn't bound: "Name (level 32)", or nil. Not when it needs 5 or more
-- levels above theirs, or they have outgrown it by 5.
local HEAVIEST = { WARRIOR = { 3, 4 }, PALADIN = { 3, 4 }, HUNTER = { 2, 3 }, SHAMAN = { 2, 3 }, ROGUE = { 2, 2 }, DRUID = { 2, 2 },
    MAGE = { 1, 1 }, PRIEST = { 1, 1 }, WARLOCK = { 1, 1 } }
local BODY = { INVTYPE_HEAD = true, INVTYPE_SHOULDER = true, INVTYPE_CHEST = true, INVTYPE_ROBE = true, INVTYPE_WAIST = true,
    INVTYPE_LEGS = true, INVTYPE_FEET = true, INVTYPE_WRIST = true, INVTYPE_HAND = true }
local function set(...) local t = {} for _, v in ipairs({ ... }) do t[v] = true end return t end
local ARMS = { -- weapon kinds each class can train
    WARRIOR = set(0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18), PALADIN = set(0, 1, 4, 5, 6, 7, 8),
    HUNTER = set(0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18), ROGUE = set(2, 3, 4, 7, 13, 15, 16, 18),
    PRIEST = set(4, 10, 15, 19), MAGE = set(7, 10, 15, 19), WARLOCK = set(7, 10, 15, 19),
    DRUID = set(4, 5, 10, 13, 15), SHAMAN = set(0, 1, 4, 5, 10, 13, 15) }
local SHIELD, RELICS = 6, { [7] = "PALADIN", [8] = "DRUID", [9] = "SHAMAN" }
local GAP, ALTS_SHOWN = 5, 3
local function realmOf(guid) return guid and guid:match("^Player%-(%d+)%-") end
local function wears(class, level, place, kind, subclass)
    if kind == WEAPON then return ARMS[class] and ARMS[class][subclass] or false end
    if subclass == SHIELD then return class == "WARRIOR" or class == "PALADIN" or class == "SHAMAN" end
    if RELICS[subclass] then return RELICS[subclass] == class end
    if BODY[place] and subclass >= 1 and subclass <= 4 then
        local most = HEAVIEST[class] and HEAVIEST[class][level >= 40 and 2 or 1]
        return most ~= nil and subclass <= most
    end
    return true
end
local function altsFor(id, info)
    if not info or info.isBound then return nil end
    local _, _, _, place, _, kind, subclass = C_Item.GetItemInfoInstant(id)
    if kind ~= WEAPON and kind ~= ARMOR or place == "INVTYPE_TABARD" or place == "INVTYPE_BODY" then return nil end
    local item = Items.Info(id)
    if item.bind == 1 then return nil end
    local need = item.reqLevel or 0
    local ilvl = select(4, C_Item.GetItemInfo(id)) or 0
    local me = ns.Storage.Me()
    local realm, found = realmOf(me), {}
    for who, char in pairs(ns.db.roster or {}) do
        local level = char.level or 0
        if who ~= me and char.class and level > 0 and not char.hidden and realmOf(who) == realm and ns.Storage.MySide(who)
            and need < level + GAP and (ilvl == 0 or ilvl > level - GAP) and wears(char.class, level, place, kind, subclass) then
            found[#found + 1] = { who = who, level = level, now = need <= level }
        end
    end
    if #found == 0 then return nil end
    table.sort(found, function(a, b) if a.now ~= b.now then return a.now end return a.level > b.level end)
    local names = {}
    for i = 1, math.min(#found, ALTS_SHOWN) do
        local f = found[i]
        names[#names + 1] = ("%s (%s)"):format(ns.Storage.ColoredName(f.who), f.now and "level " .. f.level or "at level " .. need)
    end
    if #found > ALTS_SHOWN then names[#names + 1] = ("+%d more"):format(#found - ALTS_SHOWN) end
    return table.concat(names, ", ")
end

-- What the tooltip says about an item of yours: the advice, or else the basics,
-- and how long it lasts when it does not last.
function Cleanup.Advice(id)
    local rows = advise(id)
    local bag, slot = Items.Find(id)
    if not bag then bag, slot = Items.FindInBank(id) end
    if not rows and not bag then return nil end
    local left = bag and timeLeft(bag, slot, id)
    if left and (not rows or rows[1][2]:find("still has a use", 1, true)) then
        return { { "Use it up", "it is gone in " .. left, "hint" }, basic = true }
    end
    -- What it does, also when the advice is about something else (a quest, an auction).
    if rows and not rows.basic and Items.Info(id).class == CONSUMABLE and forUse(id) and not ns.Quests.Purpose(id) and not Items.IsKept(id) then
        local use = useRows(id, Items.Info(id))
        if use[1][1] ~= "Yours to use" then for _, row in ipairs(use) do rows[#rows + 1] = { row[1], row[2] } end end
    end
    if conjured[id] and not ns.db.hiddenItems[id] then
        local warning = { "Use it or lose it", "gone after 15 min logged out", "go" }
        if rows then rows[#rows + 1] = warning else return { warning, basic = true } end
    end
    rows = rows or basics(id)
    -- Why it is only good for selling: its quest, or that nothing uses it.
    if rows and ns.Get("tipQuests") and rows[1][3] ~= "keep" and not ns.Quests.OtherClass(id) and not ns.Quests.Purpose(id) then
        local note, told = ns.Quests.Note(id), false
        for _, row in ipairs(rows) do told = told or type(row[2]) == "string" and (row[2]:find("you finished", 1, true) or row[2]:find("quest", 1, true)) end
        local item = Items.Info(id)
        if note and not told then rows[#rows + 1] = { "Only for the quest", note }
        elseif not note and not told and ns.Quests.ready and item.class == MISC and item.quality == 1 and (item.price or 0) > 0
            and not ns.Quests.Known(id) and not (C_Item.GetItemSpell and C_Item.GetItemSpell(id)) then
            rows[#rows + 1] = { "Any use?", "none that I know of" }
        end
    end
    -- Gear that is no upgrade says so, with all you'd lose by putting it on.
    local class = rows and bag and Items.Info(id).class
    if (class == WEAPON or class == ARMOR) and rows[1][3] ~= "keep" and not Items.IsKept(id) and not inSet(bag, slot) then
        local against = ns.Upgrades.Against(C_Container.GetContainerItemInfo(bag, slot))
        if against then
            if rows.none then table.remove(rows, 2) end -- said better below
            for i, row in ipairs(against) do table.insert(rows, i, row) end
        end
    end
    -- Gear one of your other characters could wear: worth a stamp instead of a sale.
    if rows and bag and ns.Get("altGear") then
        local who = altsFor(id, C_Container.GetContainerItemInfo(bag, slot))
        if who then rows[#rows + 1] = { rows[1][3] == "keep" and "Also fits" or "Or mail it to", who, "keep" } end
    end
    local made = rows and rows[1][3] ~= "keep" and not conjured[id] and outgrown(id)
    if made then rows[#rows + 1] = { "Too weak for you now", ("made for level %d"):format(made) } end
    local class, forQuest = ns.Quests.OtherClass(id)
    if rows and class then rows[#rows + 1] = { "Only for " .. class, "for their quest " .. forQuest } end
    local trade, past, early = nil, nil, nil
    if rows and rows[1][3] ~= "keep" then trade, past, early = ns.Recipes.Others(id) end
    if trade then rows[#rows + 1] = { "Used for", early and trade .. ", too far off at " .. early or past and trade .. ", you're past it at " .. past or trade .. ", nobody of yours needs it" } end
    local split = rows and rows[1][3] ~= "keep" and ns.Enchant.SplitTip(id)
    if split then rows[#rows + 1] = split end
    local gear = Items.Info(id)
    if rows and bag and rows[1][3] ~= "keep" and (gear.class == WEAPON or gear.class == ARMOR) and ns.Upgrades.TooFar(gear.reqLevel) then
        rows[#rows + 1] = { "Why not keep it", ("it's for level %d, you are %d"):format(gear.reqLevel, UnitLevel("player") or 1) }
    end
    -- Gear that is better sold: what disenchanting would have given.
    if rows and bag and rows[1][3] ~= "keep" and rows[1][1]:sub(1, 7) ~= "Disench" and rows[1][1]:sub(1, 7) ~= "Send it" and ns.Get("disenchantHint") then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        local _, amounts = ns.Prices.Disenchant(info, false)
        if amounts and amounts.disenchant then
            local worth, likely = Items.ShortMoney(amounts.disenchant), ns.Enchant.LikelyText(amounts.likely)
            if amounts.unsure then rows[#rows + 1] = { "Disenchanted", "about " .. worth .. " in materials" }
            else rows[#rows + 1] = { "Why not disenchant it", ("materials bring about %s, %s %s"):format(worth, amounts.how, Items.ShortMoney(amounts.sale)) } end
            if likely then rows[#rows + 1] = { "You'd likely get", likely } end
            -- Are the materials worth having for someone's Enchanting? If not, what is better.
            local money, user = Items.ShortMoney, amounts.user
            local better = rows.try and "the auction house" or ("%s, for %s"):format(amounts.how, money(amounts.sale))
            if user then
                rows[#rows + 1] = { "For " .. (user.me and "your" or user.name .. "'s") .. " Enchanting", user.when == "later" and ("you could save them for skill %d"):format(user.limit or 0) or "they would help it level", "hint" }
                if amounts.left then rows[#rows + 1] = { "But better", "sell it and buy them, you keep " .. money(amounts.left), "keep" } end
            else
                local no = ns.Enchant.NoUse(amounts.likely)
                if amounts.plenty then
                    rows[#rows + 1] = { "Worth saving?", ("no, you have %d %s already"):format(amounts.plenty, Items.Info(amounts.likely[1]).name or "of them") }
                    rows[#rows + 1] = { "Better choice", better, "keep" }
                elseif no and no.from then
                    rows[#rows + 1] = { "Worth saving?", ("not yet, they're for Enchanting %d and %s %d"):format(no.from, no.name and no.name .. " has" or "you have", no.have) }
                    rows[#rows + 1] = { "Better", "sell it" .. (amounts.cost and ", and buy the materials later for about " .. money(amounts.cost) or ""), "keep" }
                elseif no then
                    rows[#rows + 1] = { "Worth saving?", ("no, too low for %s Enchanting %d"):format(no.name and no.name .. "'s" or "your", no.have) }
                    rows[#rows + 1] = { "Better choice", better, "keep" }
                end
            end
        end
    end
    -- What your own recipes make of it.
    local kind = rows and Items.Info(id).class
    if kind == TRADE_GOODS or kind == REAGENT or kind == GEMS then
        for _, row in ipairs(ns.Recipes.MakesRows(id)) do rows[#rows + 1] = row end
    end
    local size, least = smallBag(id)
    if rows and size and rows[1][3] ~= "keep" and not (rows[2] and rows[2][1] == "Why") then rows[#rows + 1] = { "Too small for you", ("%d slots, your smallest bag has %d"):format(size, least) } end
    if rows and left then rows[#rows + 1] = { "It is gone in", left, "hint" } end
    return rows
end

-- What to take out of the open bank: { { id, count, kind, why } }, kind being
-- "learn", "toss", "sell" (to a vendor), "auction" or "disenchant". The same advice as in
-- the tooltips. nil while items are still loading.
local TIPS = { ["Learn it"] = "learn", ["Get rid"] = "toss", ["Sell"] = "sell", ["Auction"] = "auction", ["Disench"] = "disenchant", ["Send it"] = "send", ["Fill it"] = "fill", ["Hand it in"] = "hand", ["Open it"] = "open" }
local TIP_ORDER = { learn = 1, hand = 2, fill = 3, open = 4, toss = 5, sell = 6, auction = 7, disenchant = 8, send = 9 }
function Cleanup.BankTips()
    if not ns.Storage.bankOpen then return nil end
    local out, byID = {}, {}
    for _, bag in ipairs(Items.BankContainers()) do
        for slot = 1, Items.Slots(bag) do
            ns.Breathe()
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local id = info and info.itemID
            if id and not Items.Info(id).name then return nil end
            if id and byID[id] then byID[id].count = byID[id].count + (info.stackCount or 1)
            elseif id and byID[id] == nil then
                byID[id] = false
                -- Something you carry too is judged by what is in the bags.
                local rows = not Items.Find(id) and Cleanup.Advice(id)
                for start, kind in pairs(rows and rows[1] and not rows.basic and TIPS or {}) do
                    if rows[1][1]:sub(1, #start) == start then
                        local brings = kind == "auction" and ns.Prices.WorthAuction(info)
                        byID[id] = { id = id, count = info.stackCount or 1, kind = kind, why = rows[1][2],
                            each = brings and brings / (info.stackCount or 1) }
                        out[#out + 1] = byID[id]
                    end
                end
                -- A material you keep, but far more of it than you need.
                local more = byID[id] == false and not Items.IsKept(id) and not ns.Quests.IsNeeded(id) and ns.Recipes.Surplus(id) or 0
                if more > 0 and not Items.Find(id) then
                    local brings = ns.Prices.WorthAuction(info)
                    if brings or vendorPays(id) > 0 then
                        byID[id] = { id = id, count = info.stackCount or 1, most = more, kind = brings and "auction" or "sell", why = "more than you need",
                            each = brings and brings / (info.stackCount or 1) }
                        out[#out + 1] = byID[id]
                    end
                end
            end
        end
    end
    -- All of it together, not just the first stack.
    for _, tip in ipairs(out) do
        if tip.most then tip.count = math.min(tip.count, tip.most) end
        if tip.each then tip.why = ("about %s after the cut"):format(Items.ShortMoney(math.floor(tip.each * tip.count))) end
    end
    table.sort(out, function(a, b)
        if a.kind ~= b.kind then return TIP_ORDER[a.kind] < TIP_ORDER[b.kind] end
        return Items.Info(a.id).name < Items.Info(b.id).name
    end)
    return out
end

-- Does the check mark for "keep" belong on it? Only on quest items, books and
-- oddities: gear, materials and food have marks of their own, unless the game
-- itself calls the item in that slot a quest item.
local OTHER = 8 -- "consumable, other" holds quest items too
for _, event in ipairs({ "PACKRAT_QUESTS", "PACKRAT_STORAGE", "PACKRAT_SETTING", "PACKRAT_KEEP", "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED",
    "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "PLAYER_LEVEL_UP" }) do ns.On(event, function() words = {} end) end
function Cleanup.KeepWord(id, bag, slot)
    if not ns.Get("keepWord") or not Items.IsKept(id) and ns.Quests.ToyState(id) then return false end
    local info = bag and C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemQuestInfo(bag, slot)
    if info and (info.isQuestItem or info.questID) and not ns.db.hiddenItems[id] then return ns.Quests.Verdict(id) ~= "finished" end
    if words[id] == nil then
        local item = Items.Info(id)
        local rows = not Items.IsKey(id) and Cleanup.Advice(id)
        if rows and rows[1] and rows[1][1] == "Use it up" then words[id] = "use"
        -- Everything to hold on to: your keep list, keys, tools, the Hearthstone,
        -- food and potions, and whatever the advice says to keep. Never junk.
        elseif item.name and item.quality ~= 0 and not useless(id) and (Items.IsKept(id) or Items.IsKey(id) or id == HEARTHSTONE
            or TOOLS[id] or item.class == PROFESSION or item.class == WEAPON and item.subclass == FISHING_POLE
            or forUse(id) and ns.Buffs.Of(id) ~= "none" or rows and rows[1] and (rows[1][3] == "keep" or not rows.basic and rows[1][1]:find("^Keep"))) then words[id] = "keep"
        elseif item.name then words[id] = rows and not Items.IsKept(id) and rows.mark or false end
    end
    return words[id] == "keep"
end
-- The word USE belongs on things to use before they are gone.
function Cleanup.UseWord(id)
    if ns.Get("keepWord") and not Items.IsKept(id) and ns.Quests.ToyState(id) == "new" then return true end
    Cleanup.KeepWord(id)
    return words[id] == "use"
end

-- "learn" (a recipe), "set" (part of an equipment set), "equip", "maybe" (a guess), "keep" (gear for later), "rep", "disenchant",
-- "auction", "best", "drop", "sell" or nil for one bag slot; and for things to
-- toss their place on that list.
local FIRST = { auction = true, equip = true, maybe = true, set = true } -- these say more than QUEST
function Cleanup.Mark(bag, slot, info)
    rank()
    local book = not Items.IsKept(info.itemID) and ns.Quests.BookState(info.itemID)
    if book then return book == "need" and "keep" or "spare" end
    if not Items.IsKept(info.itemID) and marks[bag * 1000 + slot] ~= "auction" and biggerBag(info.itemID) then return "equip" end
    local recipe = toLearn(info.itemID, info.hyperlink)
    if recipe then return recipe.state == "learn" and "learn" or "keep" end
    if ns.Buffs.Of(info.itemID) == "none" and not ns.Quests.Progress(info.itemID) then
        if ns.Prices.WorthAuction(info) then return "auction" end
        if vendorPays(info.itemID) > 0 then return "sell" end
    end
    local mark = marks[bag * 1000 + slot]
    if not FIRST[mark or ""] then
        local progress = ns.Quests.Progress(info.itemID)
        if progress then return progress == "quest" and "quest" or "keep" end
    end
    if mark and mark ~= "best" and mark ~= "drop" then return mark end
    if (mark or sells[bag * 1000 + slot]) and vendorPays(info.itemID) > 0 and Cleanup.Room() then
        return (mark or ns.Get("vendorHint")) and "sell" or nil
    end
    if ns.Get("vendorHint") and smallBag(info.itemID) and not spareBag(info.itemID, info) and vendorPays(info.itemID) > 0 then return "sell" end
    if mark == "best" and (ns.Get("markBest") or marksShow()) then return mark, 1 end
    if mark == "drop" and marksShow() then return mark, places[bag * 1000 + slot] end
    if Cleanup.KeepWord(info.itemID, bag, slot) then return "keep" end
    if Cleanup.UseWord(info.itemID) then return "use" end
    if useless(info.itemID) then return "spare" end
    local sale = plainSale(info.itemID, info)
    if sale == "sell" and ns.Get("vendorHint") and not useless(info.itemID) then return "sell" end
    if sale == "try" and ns.Get("auctionHint") then return "auction" end
    if not Items.IsKept(info.itemID) and not ns.Quests.FillsMine(info.itemID) and not forUse(info.itemID) and not ns.Recipes.Wanted(info.itemID, info.stackCount or 1)
        and ns.Quests.Verdict(info.itemID) ~= "needed" and ns.Prices.VendorIsFine(info) then return "sell" end
    -- The same as the tooltip says.
    local word = words[info.itemID]
    if word == "sell" and ns.Get("vendorHint") or word == "auction" and ns.Get("auctionHint") then return word end
end

function Cleanup.Visible()
    if not ns.Get("cleanup") or Items.FreeSlots() > ns.Get("cleanupFree") then return {} end
    return Cleanup.Toss(ns.Get("cleanupRows"))
end

-- What a vendor pays for everything up to a quality, and how many stacks
-- have no price yet.
function Cleanup.BagValue(maxQuality)
    local total, unknown = 0, 0
    Items.EachBagItem(function(_, _, info)
        if (info.quality or 1) <= maxQuality and not info.hasNoValue then
            local price = Items.Info(info.itemID).price
            if price then total = total + price * (info.stackCount or 1) else unknown = unknown + 1 end
        end
    end)
    return total, unknown
end

---------------------------------------------------------------- vendor
local function nextJunk(tried)
    local bagID, slotID, value, id
    Items.EachBagItem(function(bag, slot, info)
        local price = Items.Info(info.itemID).price
        if info.quality == 0 and not info.isLocked and not info.hasNoValue and price and price > 0
            and not Items.IsKept(info.itemID) and not inSet(bag, slot) and not Items.IsKey(info.itemID)
            and not ns.Upgrades.Of(info) and not tried[bag .. ":" .. slot] then
            bagID, slotID, value, id = bag, slot, price * (info.stackCount or 1), info.itemID
            return true
        end
    end)
    return bagID, slotID, value, id
end

-- One item at a time (the server drops sales that come too fast). The vendor
-- window is checked again before each one, because the same call would use
-- the item if no vendor were open.
local selling = false
local function sellJunk()
    if selling then return end
    selling = true
    local tried, count = {}, 0
    local startMoney = GetMoney()
    local function step()
        local bag, slot
        if Cleanup.merchant and ns.Get("sellJunk") then bag, slot = nextJunk(tried) end
        if not bag then
            selling = false
            if count > 0 then
                C_Timer.After(0.5, function()
                    ns.Print(("sold %d gray item%s for %s."):format(count, count == 1 and "" or "s",
                        Items.Money(math.max(0, GetMoney() - startMoney))))
                end)
            end
            return
        end
        tried[bag .. ":" .. slot] = true
        count = count + 1
        C_Container.UseContainerItem(bag, slot)
        C_Timer.After(0.2, function()
            if not ns.Safe(step) then selling = false end
        end)
    end
    if not ns.Safe(step) then selling = false end
end

ns.On("MERCHANT_SHOW", function()
    Cleanup.merchant = true
    C_Timer.After(0.3, function() ns.Safe(sellJunk) end)
end)
ns.On("MERCHANT_CLOSED", function() Cleanup.merchant = false end)
