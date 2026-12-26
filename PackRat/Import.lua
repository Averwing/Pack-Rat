-- Copies what LootPocket, ForeverBank and ForeverQuestItems have saved. Their
-- data is only there while they are turned on.
local _, ns = ...

local function copyPlace(from)
    if type(from) ~= "table" or type(from.bags) ~= "table" then return nil end
    local out = { time = from.time, list = {}, size = 0, used = 0 }
    for _, bag in ipairs(from.bags) do
        local new = { id = bag.id, size = bag.size, items = {}, used = 0 }
        for slot, item in pairs(bag.slots or {}) do
            local id = item and (item.id or ns.Items.IDFromLink(item.link))
            if id then
                new.items[slot] = { id = id, count = item.count or 1, quality = item.quality, link = item.link }
                new.used = new.used + 1
            end
        end
        out.list[#out.list + 1] = new
        out.size, out.used = out.size + new.size, out.used + new.used
    end
    return #out.list > 0 and out or nil
end

local function newer(old, new) return new and (not old or (new.time or 0) > (old.time or 0)) and new or old end

local function import()
    local characters, keeps, hidden = 0, 0, 0
    if type(ForeverBankDB) == "table" then
        for guid, from in pairs(ForeverBankDB.roster or {}) do
            if type(from) == "table" then
                characters = characters + 1
                local char = ns.db.roster[guid] or {}
                ns.db.roster[guid] = char
                for new, old in pairs({ name = "name", class = "class", level = "level", faction = "faction",
                    hardcore = "hardcore", money = "gold", time = "time", fav = "fav", hidden = "hidden" }) do
                    if char[new] == nil then char[new] = from[old] end
                end
                char.bags = newer(char.bags, copyPlace(from.bags))
                char.bank = newer(char.bank, copyPlace(from.bank))
                char.locked = char.locked or {}
                for slot, state in pairs(from.slots or {}) do
                    if state == "LOCKED" then char.locked[slot] = true end
                end
            end
        end
    end
    if type(ForeverBankDB) == "table" and tonumber(ForeverBankDB.valueTier) then
        ns.Set("valueTier", math.max(0, math.min(4, ForeverBankDB.valueTier - 1)))
    end
    if type(LootPocketDB) == "table" then
        for id, on in pairs(LootPocketDB.keep or {}) do
            if on then ns.db.keep[id] = true keeps = keeps + 1 end
        end
    end
    if type(ForeverQuestItemsDB) == "table" then
        for id in pairs(ForeverQuestItemsDB.blacklistItems or {}) do ns.db.hiddenItems[id] = true hidden = hidden + 1 end
        for id in pairs(ForeverQuestItemsDB.blacklistQuests or {}) do ns.db.hiddenQuests[id] = true hidden = hidden + 1 end
    end
    if characters + keeps + hidden == 0 then
        ns.Print("nothing to copy. The old addons must be turned on while you do this.")
        return
    end
    ns.Storage.Changed()
    ns.Fire("PACKRAT_KEEP")
    ns.Print(("copied %d characters, %d kept items and %d hidden quests or items. You can turn the old addons off now.")
        :format(characters, keeps, hidden))
end

ns.Command("import", "copy saved data from LootPocket, ForeverBank and ForeverQuestItems", import)
