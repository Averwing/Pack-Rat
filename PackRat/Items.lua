-- Item facts and what the character is carrying.
local _, ns = ...
local Items = {}
ns.Items = Items

local QUALITY_FALLBACK = { r = 1, g = 1, b = 1 }

function Items.Color(quality)
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality or 1] or QUALITY_FALLBACK
    return c.r, c.g, c.b
end

function Items.IDFromLink(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

-- { name, quality, stack, price, icon, class, subclass }; name, stack and
-- price are nil until the client has loaded the item.
local cache = {}
function Items.Info(id)
    if not id then return {} end
    if cache[id] then return cache[id] end
    local _, _, _, _, icon, class, subclass = C_Item.GetItemInfoInstant(id)
    local name, _, quality, level, reqLevel, _, _, stack, _, _, price, _, _, bind, _, _, reagent = C_Item.GetItemInfo(id)
    local info = {
        name = name, quality = quality, stack = stack, price = price,
        icon = icon, class = class, subclass = subclass, bind = bind, reagent = reagent,
        level = level, reqLevel = reqLevel,
    }
    if name then cache[id] = info
    else
        if not ns.unknown[id] then
            ns.wanted[id] = true
            if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
        end
    end
    return info
end

-- Keys: many (Dark Keeper Key) are filed under "miscellaneous", so the name
-- counts too, in the game's own language.
local KEY, MISC, QUEST = 13, 15, 12
function Items.IsKey(id)
    local item = Items.Info(id)
    if item.class == KEY then return true end
    if item.class ~= MISC and item.class ~= QUEST or not item.name then return false end
    local word = C_Item.GetItemClassInfo and C_Item.GetItemClassInfo(KEY)
    word = word and word ~= "" and word:lower() or "key"
    return (" " .. item.name:lower() .. " "):find("[%s%-]" .. word:gsub("%p", "%%%0") .. "[%s%p]") ~= nil
end

-- Money with coin icons.
function Items.Money(copper)
    copper = math.floor(copper or 0)
    if GetMoneyString then return GetMoneyString(copper, true) end
    return Items.ShortMoney(copper)
end

-- Money that fits on a bag slot: "148g", "1.2g", "45s", "80c".
function Items.ShortMoney(copper)
    if copper >= 100000 then return ("|cffffd700%dg|r"):format(copper / 10000 + 0.5) end
    if copper >= 10000 then return ("|cffffd700%.1fg|r"):format(copper / 10000) end
    if copper >= 1000 then return ("|cffc7c7cf%ds|r"):format(copper / 100 + 0.5) end
    if copper >= 100 then
        local silver, rest = math.floor(copper / 100), copper % 100
        return ("|cffc7c7cf%ds|r"):format(silver) .. (rest > 0 and ("|cffeda55f%d|r"):format(rest) or "")
    end
    return ("|cffeda55f%dc|r"):format(copper)
end

---------------------------------------------------------------- containers
local function byName(prefix, first, last, out, seen)
    for i = first, last do
        local id = Enum.BagIndex[prefix .. i]
        if id and not seen[id] then
            seen[id] = true
            out[#out + 1] = id
        end
    end
end

-- Container ids holding the character's bank. The names depend on the client.
local bankIDs
function Items.BankContainers()
    if bankIDs then return bankIDs end
    local out, seen = {}, {}
    if Enum.BagIndex.Bank then
        out[1] = Enum.BagIndex.Bank
        seen[out[1]] = true
    end
    byName("BankBag_", 1, 12, out, seen)
    byName("CharacterBankTab_", 1, 12, out, seen)
    bankIDs = out
    return out
end

local bagIDs
function Items.BagContainers()
    if bagIDs then return bagIDs end
    local isBank = {}
    for _, id in ipairs(Items.BankContainers()) do isBank[id] = true end
    bagIDs = {}
    for id = 0, NUM_BAG_SLOTS or 4 do bagIDs[#bagIDs + 1] = id end
    local reagent = Enum.BagIndex.ReagentBag
    if reagent and not isBank[reagent] and reagent > bagIDs[#bagIDs] then
        bagIDs[#bagIDs + 1] = reagent
    end
    return bagIDs
end

function Items.Slots(bag) return C_Container.GetContainerNumSlots(bag) or 0 end

-- Bags that take any item (not quivers, herb bags, the reagent bag...).
function Items.IsGeneral(bag)
    if bag == Enum.BagIndex.ReagentBag then return false end
    local _, family = C_Container.GetContainerNumFreeSlots(bag)
    if (family or 0) ~= 0 then return false end
    -- Quivers can report family 0 on this client: look at the bag itself.
    if bag ~= 0 and C_Container.ContainerIDToInventoryID then
        local fine, slot = pcall(C_Container.ContainerIDToInventoryID, bag) -- not every bank container has one
        local worn = fine and slot and GetInventoryItemID("player", slot)
        local item = worn and Items.Info(worn)
        -- Quivers, and bags of a special kind (soul, herb, enchanting...).
        if item and (item.class == 11 or item.class == 1 and (item.subclass or 0) ~= 0) then return false end
    end
    return true
end

function Items.FreeSlots()
    local free, total = 0, 0
    for _, bag in ipairs(Items.BagContainers()) do
        if Items.Slots(bag) > 0 and Items.IsGeneral(bag) then
            free = free + (C_Container.GetContainerNumFreeSlots(bag) or 0)
            total = total + Items.Slots(bag)
        end
    end
    return free, total
end

-- Calls fn(bag, slot, info) for every filled slot of the character's bags.
-- fn returning true stops the walk.
function Items.EachBagItem(fn)
    for _, bag in ipairs(Items.BagContainers()) do
        for slot = 1, Items.Slots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID and fn(bag, slot, info) then return end
        end
    end
end

-- Where every item is: one walk through all slots answers every question asked in
-- the same frame. What it says is checked, and looked up again if it moved.
local function finder(containers)
    local places, readAt
    local function look()
        places, readAt = {}, GetTime()
        for _, bag in ipairs(containers()) do
            for slot = 1, Items.Slots(bag) do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                local id = info and info.itemID
                if id and not places[id] then places[id] = { bag, slot } end
            end
        end
    end
    local function forget() places = nil end
    for _, event in ipairs({ "BAG_UPDATE", "BAG_UPDATE_DELAYED", "PLAYERBANKSLOTS_CHANGED", "PACKRAT_BANK" }) do ns.On(event, forget) end
    return function(id)
        if not places or readAt ~= GetTime() then look() end
        local place = places[id]
        if not place then return nil end
        local info = C_Container.GetContainerItemInfo(place[1], place[2])
        if not info or info.itemID ~= id then
            look()
            place = places[id]
            if not place then return nil end
        end
        return place[1], place[2]
    end
end
Items.Find = finder(Items.BagContainers)
-- The same for the bank, which can only be read while it is open.
local inBank = finder(Items.BankContainers)
function Items.FindInBank(id)
    if ns.Storage.bankOpen then return inBank(id) end
end

function Items.IsKept(id) return ns.db.keep[id] == true end

function Items.ToggleKeep(id)
    ns.db.keep[id] = not ns.db.keep[id] or nil
    local name = Items.Info(id).name or ("item " .. id)
    ns.Print(name .. (ns.db.keep[id] and " will be kept: never suggested or auto-sold."
        or " is no longer on the keep list."))
    ns.Fire("PACKRAT_KEEP")
end

ns.Command("keep", "keep an item: /packrat keep [link or item ID]", function(text)
    local id = Items.IDFromLink(text) or tonumber(text)
    if id then Items.ToggleKeep(id) else ns.Print("link an item or type its ID after /packrat keep.") end
end)
