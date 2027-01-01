-- A tab of the auction house, next to Buy, Sell and Auctions: what Stash would sell and for how
-- much on the left, what is better taken to a vendor on the right. A click puts an item on the
-- game's Sell tab.
local _, ns = ...
local W, Items, Prices = ns.W, ns.Items, ns.Prices
local SellList = {}
ns.SellList = SellList

local WIDE, ROW, HEAD = 364, 38, 24 -- of a column
local LABEL = "What to sell"
local page, sum, hint, tab
local columns = {} -- left and right: { scroll, content, empty, rows, heads }
local found, under = nil, nil
local RED = { 1, 0.45, 0.38 }

---------------------------------------------------------------- what to sell
local function name(id) return Items.Info(id).name or "..." end
-- What a vendor pays for one, and the price of one at the auction house if it is known.
local function compare(id, link, each) return Items.Info(id).price or 0, each or Prices.Auction(link) end
-- Why an auction is a bad idea, or nil; what a vendor pays for all; and what an auction brings.
local function warning(id, link, count, each)
    local vendor, price = compare(id, link, each)
    if vendor <= 0 or not price then return nil end
    vendor = vendor * count
    local brings = Prices.AfterCut(price * count)
    if Prices.BeatsVendor(brings - vendor, vendor) then return nil end
    if brings <= vendor then return ("Auction too low: %s"):format(Items.ShortMoney(brings)), vendor, brings end
    return ("An auction pays only %s more"):format(Items.ShortMoney(brings - vendor)), vendor, brings
end
SellList.Warning = warning

local function look()
    local auction, vendor, bank, dust, send, total = {}, {}, {}, {}, {}, 0
    local by = {}
    local function put(list, id, link, count, bag, slot, value, bound)
        local item = Items.Info(id)
        local key = (item.stack or 1) > 1 and id or link or id
        local entry = by[key] and by[key].list == list and by[key]
        if entry then entry.count, entry.value = entry.count + count, entry.value + value return end
        entry = { id = id, link = link, count = count, bag = bag, slot = slot, value = value, list = list, bound = bound }
        by[key] = entry
        list[#list + 1] = entry
    end
    for _, e in ipairs((ns.Cleanup.Auctions(200))) do
        local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
        if info and info.itemID == e.id then put(auction, e.id, info.hyperlink, e.count, e.bag, e.slot, e.value) total = total + e.value end
    end
    Items.EachBagItem(function(bag, slot, info)
        ns.Breathe()
        local mark = ns.Cleanup.Mark(bag, slot, info)
        if mark == "disenchant" then
            local _, best = Prices.Disenchant(info, false)
            if best then
                put(best.who == "me" and dust or send, info.itemID, info.hyperlink, info.stackCount or 1, bag, slot, best.disenchant or 0)
                by[info.hyperlink or info.itemID].best = best
            end
        elseif mark == "keep" then
            local recipe = ns.Recipes.Of(info.itemID, info.hyperlink)
            if recipe and recipe.state == "alt" and recipe.others[1].now then
                put(send, info.itemID, info.hyperlink, info.stackCount or 1, bag, slot, 0)
                by[(Items.Info(info.itemID).stack or 1) > 1 and info.itemID or info.hyperlink or info.itemID].recipe = recipe
            end
        elseif mark == "auction" and ns.Cleanup.Try(info.itemID, info) then
            local _, brings = ns.Cleanup.Try(info.itemID, info)
            put(auction, info.itemID, info.hyperlink, info.stackCount or 1, bag, slot, brings or 0)
            total = total + (brings or 0)
        elseif mark == "sell" then
            put(vendor, info.itemID, info.hyperlink, info.stackCount or 1, bag, slot, (Items.Info(info.itemID).price or 0) * (info.stackCount or 1), info.isBound)
        end
    end)
    local me, gone = ns.Storage.Char(), {}
    for _, bag in ipairs(me and me.bank and me.bank.list or {}) do
        for _, held in pairs(bag.items) do
            ns.Breathe()
            local info = held.link and not held.bound and { itemID = held.id, hyperlink = held.link, stackCount = held.count, quality = held.quality }
            local brings = info and not Items.Find(held.id) and Prices.WorthAuction(info)
            local count = held.count or 1
            if brings and ns.Recipes.Surplus(held.id) - (gone[held.id] or 0) >= count and not Items.IsKept(held.id) and not ns.Quests.IsNeeded(held.id) then
                gone[held.id] = (gone[held.id] or 0) + count
                put(bank, held.id, held.link, count, nil, nil, brings)
            elseif brings then
                local advice = ns.Cleanup.Advice(held.id)
                if advice and advice[1] and advice[1][1]:find("^Auction") then put(bank, held.id, held.link, held.count or 1, nil, nil, brings) end
            end
        end
    end
    for _, list in ipairs({ auction, vendor, bank, dust, send }) do
        table.sort(list, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.id < b.id end)
    end
    return { auction = auction, vendor = vendor, bank = bank, dust = dust, send = send, total = total }
end

---------------------------------------------------------------- the list
local function each(entry, copper) return Items.ShortMoney(copper) .. (entry.count > 1 and " each" or "") end
local GROUPS = {
    { "under", "Others are cheaper", function(e)
        return Items.ShortMoney(e.cheapest), e.yours and "Yours costs " .. Items.ShortMoney(e.yours) or "Yours costs more" end },
    { "auction", "Put up for auction", function(e)
        local vendor, price = compare(e.id, e.link)
        local many = Prices.Crowd(e.link, e.count)
        if many then return Items.ShortMoney(e.value), "Lots listed already, may not sell" end
        if not price then return e.value > 0 and Items.ShortMoney(e.value) or "?", ("None listed now, vendor %s"):format(Items.ShortMoney(vendor * e.count)) end
        return Items.ShortMoney(e.value), ("Price %s, vendor %s"):format(each(e, price), Items.ShortMoney(vendor * e.count)) end },
    { "bank", "Also, from your bank", function(e)
        local vendor, price = compare(e.id, e.link)
        return Items.ShortMoney(e.value), ("Price %s, vendor %s"):format(price and each(e, price) or "?", Items.ShortMoney(vendor * e.count)) end },
    { "send", "Send to your other characters", function(e)
        if e.recipe then return "", ("%s can learn it"):format(e.recipe.others[1].name) end
        return e.value > 0 and Items.ShortMoney(e.value) or "", ("%s, to disenchant"):format(ns.Storage.ColoredName(e.best.who)) end, { 0.55, 0.85, 1 } },
    { "dust", "Better disenchanted", function(e)
        local user = e.best and e.best.learn and e.best.user
        return e.value > 0 and Items.ShortMoney(e.value) or "", user and ((e.best.save and "Save them for " or "Good for ") .. "%s Enchanting %d"):format(user.me and "your" or user.name .. "'s", user.have)
            or "Materials are worth more than a sale" end, { 0.8, 0.55, 1 } },
    { "vendor", "Best to just vendor", function(e)
        return Items.ShortMoney(e.value), (warning(e.id, e.link, e.count)) or (e.bound or not Prices.Sellable(e.id)) and "Can't be auctioned" or Prices.Missing(e.link) and "None listed at your last scan" or not Prices.Auction(e.link) and "No auction price seen" or "Not worth an auction" end, RED },
}

-- To the Sell tab, the same way as a right-click on it in your bags.
local function sell(entry)
    if entry and entry.cheapest and AuctionHouseFrameDisplayMode then AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Auctions) return end
    if not entry or not entry.bag or not found then return end
    if entry.list == found.vendor then ns.Print(("best to sell %s to a vendor. %s."):format(entry.link or name(entry.id), (warning(entry.id, entry.link, entry.count)) or "It isn't worth an auction")) return end
    if entry.list == found.send then ns.Print(("send %s to %s, by mail."):format(entry.link or name(entry.id), entry.recipe and entry.recipe.others[1].name or ns.Storage.ColoredName(entry.best.who))) return end
    if entry.list == found.dust then ns.Print(("better disenchant %s than sell it."):format(entry.link or name(entry.id))) return end
    local info = C_Container.GetContainerItemInfo(entry.bag, entry.slot)
    local house = AuctionHouseFrame
    if not info or info.itemID ~= entry.id or info.isLocked or not house or not house:IsShown() then return end
    house:SetPostItem(ItemLocation:CreateFromBagAndSlot(entry.bag, entry.slot))
end

local function makeRow(content)
    local b = CreateFrame("Button", nil, content)
    b:SetSize(WIDE - 24, ROW - 4)
    b.icon = W.Icon(b, 30)
    b.icon:SetPoint("LEFT", 0, 0)
    b.icon:EnableMouse(false)
    b.price = W.Text(b, "big")
    b.price:SetPoint("TOPRIGHT", -4, -2)
    b.name = W.Text(b, "big")
    b.name:SetPoint("TOPLEFT", 37, -2)
    b.name:SetPoint("RIGHT", b.price, "LEFT", -6, 0)
    b.why = W.Text(b, "faint")
    b.why:SetPoint("BOTTOMLEFT", 37, 2)
    b.why:SetPoint("RIGHT", -4, 0)
    local glow = b:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()
    glow:SetColorTexture(1, 0.82, 0.4, 0.12)
    b:RegisterForClicks("LeftButtonUp")
    b:SetScript("OnClick", function(self) ns.Safe(sell, self.entry) end)
    b:SetScript("OnEnter", function(self) ns.Safe(function() W.Tooltip(self, self.entry.link, self.entry.id) end) end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local function fill(column, groups, nothing)
    local content, rows, heads = column.content, column.rows, column.heads
    local y, n, h = 0, 0, 0
    for _, group in ipairs(groups) do
        local list = group[1] == "under" and under or found and found[group[1]] or {}
        if #list > 0 then
            h = h + 1
            heads[h] = heads[h] or W.Text(content, "label")
            heads[h]:ClearAllPoints()
            heads[h]:SetPoint("TOPLEFT", 0, -y - 5)
            heads[h]:SetText(group[2])
            heads[h]:SetTextColor(unpack(group[4] or W.AMBER))
            heads[h]:Show()
            y = y + HEAD
            for _, entry in ipairs(list) do
                n = n + 1
                rows[n] = rows[n] or makeRow(content)
                local b, item = rows[n], Items.Info(entry.id)
                b.entry = entry
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", 0, -y)
                b.icon:SetItem(item.icon, entry.count, item.quality)
                b.name:SetText(name(entry.id))
                b.name:SetTextColor(Items.Color(item.quality))
                local price, why = group[3](entry)
                b.price:SetText(price)
                b.why:SetText(why)
                b:Show()
                y = y + ROW
            end
            y = y + 6
        end
    end
    for i = n + 1, #rows do rows[i]:Hide() end
    for i = h + 1, #heads do heads[i]:Hide() end
    content:SetHeight(math.max(1, y))
    column.scroll:Fit(y)
    column.empty:SetText(n > 0 and "" or not found and "Looking through your bags..." or nothing)
end
local function draw()
    if not page or not page:IsShown() then return end
    fill(columns[1], { GROUPS[1], GROUPS[2], GROUPS[3] }, not Prices.HasAuctions() and "No prices yet.\nClick Scan beside Stash." or "Nothing worth auctioning right now.")
    fill(columns[2], { GROUPS[4], GROUPS[5], GROUPS[6] }, "Nothing for a vendor.")
    local vendor = 0
    for _, entry in ipairs(found and found.vendor or {}) do vendor = vendor + entry.value end
    sum:SetText(found and ("Auctions: about %s      Vendor: %s"):format(Items.ShortMoney(found.total), Items.ShortMoney(vendor))
        .. (Prices.Scanned() and "      |cff888888Prices from " .. (ns.Storage.When(Prices.Scanned()):gsub("^on ", "")) .. "|r" or "") or "")
end
local lookSoon = ns.Debounce(0.3, function()
    if not page or not page:IsShown() then return end
    ns.Slowly("sells", function()
        found = look()
        draw()
    end)
end)

---------------------------------------------------------------- the tab
local function makePage(house)
    page = CreateFrame("Frame", "PackRatSellPage", house)
    page:SetPoint("TOPLEFT", 5, -64)
    page:SetPoint("BOTTOMRIGHT", -5, 30)
    page:Hide()
    -- In the game's own look, like the pages beside it.
    for n = 1, 2 do
        local box = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
        box:SetPoint("TOPLEFT", n == 1 and 0 or 396, 0)
        box:SetPoint("BOTTOMRIGHT", page, n == 1 and "BOTTOMLEFT" or "BOTTOMRIGHT", n == 1 and 393 or 0, 0)
        local dark = box:CreateTexture(nil, "BORDER")
        dark:SetPoint("TOPLEFT", 3, -3)
        dark:SetPoint("BOTTOMRIGHT", -3, 3)
        dark:SetColorTexture(0.05, 0.045, 0.04, 0.72)
        local scroll = W.Scroll("PackRatSellScroll" .. n, box)
        scroll:SetPoint("TOPLEFT", 10, -6)
        scroll:SetPoint("BOTTOMRIGHT", -22, 8)
        local content = CreateFrame("Frame", nil, scroll)
        content:SetSize(WIDE - 20, 1)
        scroll:SetScrollChild(content)
        local empty = W.Text(box, "big")
        empty:SetPoint("CENTER")
        empty:SetJustifyH("CENTER")
        columns[n] = { scroll = scroll, content = content, empty = empty, rows = {}, heads = {} }
    end
    sum = W.Text(page, "big")
    sum:SetPoint("BOTTOMLEFT", page, "TOPLEFT", 70, 9)
    hint = W.Text(page, "faint")
    hint:SetPoint("BOTTOMRIGHT", page, "TOPRIGHT", -8, 9)
    hint:SetText("Click an item to put it on the Sell tab.")
    page:SetScript("OnShow", function() draw() lookSoon() end)
end
local back -- brings the tab to the front

-- Pack Rat's own tabs on the auction house, this one and What to buy.
local own, watching = {}, false
local function hideOwn()
    for _, one in ipairs(own) do
        one.page:Hide()
        PanelTemplates_DeselectTab(one.tab)
    end
end
-- Returns what brings the tab to the front. Other addons with tabs here share a small
-- library for it. Where it is, it gives the tab its place beside theirs.
function SellList.AddTab(house, key, shows, label, buttonName)
    local shared = LibStub and LibStub("LibAHTab-1-0", true)
    if shared and shared.CreateTab then
        shared:CreateTab(key, shows, label, label)
        return function() shared:SetSelected(key) end, shared:GetButton(key)
    end
    local holder = CreateFrame("Frame", nil, house) -- so that the game does not count it as its own
    holder:SetSize(1, 1)
    holder:SetPoint("TOPLEFT", own[#own] and own[#own].tab or house.Tabs[#house.Tabs], "TOPRIGHT", 3, 0)
    local button = CreateFrame("Button", buttonName, holder, "AuctionHouseFrameTabTemplate")
    button:SetPoint("TOPLEFT")
    button:SetText(label)
    PanelTemplates_TabResize(button, 20, nil, 70)
    PanelTemplates_DeselectTab(button)
    own[#own + 1] = { page = shows, tab = button }
    local function open()
        house:SetDisplayMode({}) -- nothing of the game's own
        house.displayMode = nil
        for _, other in ipairs(house.Tabs) do PanelTemplates_DeselectTab(other) end
        hideOwn()
        PanelTemplates_SelectTab(button)
        house:SetTitle(label)
        shows:Show()
    end
    button:SetScript("OnClick", function()
        open()
        PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841)
    end)
    if not watching then
        watching = true
        hooksecurefunc(house, "SetDisplayMode", function(_, mode)
            if mode and #mode > 0 then hideOwn() end
        end)
    end
    return open, button
end
local function makeTab(house)
    if tab or not house.Tabs or not house.SetDisplayMode then return end
    makePage(house)
    back, tab = SellList.AddTab(house, "PackRat", page, LABEL, "PackRatSellTab")
    if ns.BuyList then ns.BuyList.MakeTab(house) end
end

---------------------------------------------------------------- a word on what is on the Sell tab
-- posting: the item that is there. Its price now, from the game's own list, counts most.
local posting, hooked
local function judge(price)
    if not posting then return end
    local text, vendor, brings = warning(posting.id, posting.link, posting.count, price)
    if text then
        ns.Mascot.AtAuction("drop", ("Best to just vendor %s, prices are too low. A vendor pays %s, an auction about %s."):format(name(posting.id),
            Items.ShortMoney(vendor), Items.ShortMoney(brings)))
        posting.warned = true
    elseif posting.warned then
        posting.warned = false
        ns.Mascot.AtAuction("bags", name(posting.id) .. " is worth an auction after all.")
    end
end
local function posted(_, where)
    posting = nil
    if not where or not where:IsValid() then return end
    local id, link = C_Item.GetItemID(where), C_Item.GetItemLink(where)
    if not id or not link then return end
    posting = { id = id, link = link, count = math.max(1, (ns.Storage.Mine(id))) }
    judge()
end
local function lowest(count, get, field)
    local best
    for i = 1, math.min(count, 50) do
        local r = get(i)
        local price = r and not r.containsOwnerItem and r[field] or 0
        if price > 0 and (not best or price < best) then best = price end
    end
    return best
end
ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(id)
    if not posting or posting.id ~= id then return end
    local best = lowest(C_AuctionHouse.GetNumCommoditySearchResults(id), function(i) return C_AuctionHouse.GetCommoditySearchResultInfo(id, i) end, "unitPrice")
    if best then judge(best) end
end)
ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(key)
    if not posting or not key or posting.id ~= key.itemID then return end
    local best = lowest(C_AuctionHouse.GetNumItemSearchResults(key), function(i) return C_AuctionHouse.GetItemSearchResultInfo(key, i) end, "buyoutAmount")
    if best then judge(best) end
end)

---------------------------------------------------------------- when
-- What the undercut check found, or nil.
function SellList.Under(list) under = list draw() end
ns.On("AUCTION_HOUSE_SHOW", function()
    C_Timer.After(0.2, function() ns.Safe(function()
        if AuctionHouseFrame then makeTab(AuctionHouseFrame) end
        if not hooked and AuctionHouseFrame and AuctionHouseFrame.SetPostItem then
            hooked = true
            hooksecurefunc(AuctionHouseFrame, "SetPostItem", function(...) ns.Safe(posted, ...) end)
        end
    end) end)
end)
-- Something went up: back to the list for the next one.
ns.On("AUCTION_HOUSE_AUCTION_CREATED", function()
    posting = nil
    C_Timer.After(0.2, function() ns.Safe(function()
        if back and AuctionHouseFrame and AuctionHouseFrame:IsShown() then back() end
    end) end)
end)
ns.On("AUCTION_HOUSE_CLOSED", function()
    under, found, posting = nil, nil, nil
end)
for _, event in ipairs({ "BAG_UPDATE_DELAYED", "PACKRAT_KEEP", "PACKRAT_STORAGE", "PACKRAT_SETTING", "GET_ITEM_INFO_RECEIVED" }) do ns.On(event, lookSoon) end
