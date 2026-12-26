-- With full bags, a coin in the loot window marks loot worth more than the
-- cheapest thing it could replace.
local _, ns = ...
local Items = ns.Items
local coins = setmetatable({}, { __mode = "k" })
local worth = {} -- loot slot -> true
local open = false

-- Room without a free slot: an unfinished stack, or a bag made for the item.
local function fits(id, count, item)
    local family = C_Item.GetItemFamily and C_Item.GetItemFamily(id) or 0
    for _, bag in ipairs(Items.BagContainers()) do
        local free, bagFamily = C_Container.GetContainerNumFreeSlots(bag)
        if (free or 0) > 0 then
            if bag == Enum.BagIndex.ReagentBag then
                if item.reagent then return true end
            elseif (bagFamily or 0) ~= 0 and bit.band(family, bagFamily) ~= 0 then return true end
        end
    end
    local room = 0
    Items.EachBagItem(function(_, _, info)
        if info.itemID == id then room = room + (item.stack or 1) - (info.stackCount or 1) end
    end)
    return room >= count
end

local function weigh()
    worth = {}
    local free = Items.FreeSlots()
    if not ns.Get("lootCoins") or free > 0 then return end
    local list = {}
    for slot = 1, GetNumLootItems() do
        local link = GetLootSlotLink(slot)
        local id = Items.IDFromLink(link)
        if id then
            local _, _, count, _, quality, _, quest = GetLootSlotInfo(slot)
            local item = Items.Info(id)
            count = count or 1
            if not fits(id, count, item) then
                list[#list + 1] = { slot = slot, value = quest and math.huge
                    or ns.Prices.Each(id, link, quality, item.bind == 1) * count }
            end
        end
    end
    table.sort(list, function(a, b) return a.value > b.value end)
    -- The best loot takes the place of the cheapest stack, and so on.
    local drops = ns.Cleanup.Candidates(#list)
    for i, loot in ipairs(list) do
        if drops[i] and loot.value > drops[i].value then worth[loot.slot] = true end
    end
end

local function mark(row)
    local slot = row.GetSlotIndex and row:GetSlotIndex() or row.slot
    local show = open and slot and worth[slot] or false
    if show and not coins[row] then
        local coin = row:CreateTexture(nil, "OVERLAY")
        coin:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
        coin:SetSize(18, 18)
        coin:SetPoint("CENTER", row.Item or row, "TOPRIGHT", -4, -4)
        coins[row] = coin
    end
    if coins[row] then coins[row]:SetShown(show) end
end

local function refresh()
    if not open then return end
    weigh()
    local box = LootFrame and LootFrame.ScrollBox
    if box and box.ForEachFrame then box:ForEachFrame(mark) end
end

ns.On("LOOT_OPENED", function()
    open, ns.Cleanup.looting = true, true
    ns.Fire("PACKRAT_LOOTING")
    -- The rows are made a moment after the event.
    for _, delay in ipairs({ 0, 0.1, 0.4 }) do C_Timer.After(delay, function() ns.Safe(refresh) end) end
end)
ns.On("LOOT_CLOSED", function()
    open, ns.Cleanup.looting = false, false
    for _, coin in pairs(coins) do coin:Hide() end
    ns.Fire("PACKRAT_LOOTING")
end)
for _, event in ipairs({ "LOOT_SLOT_CLEARED", "LOOT_SLOT_CHANGED" }) do
    ns.On(event, function() C_Timer.After(0, function() ns.Safe(refresh) end) end)
end
