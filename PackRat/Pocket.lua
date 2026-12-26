-- The small on-screen list: free slots, new loot, gains, roll results and
-- what to drop. As rows with names, or as a strip of icons.
local _, ns = ...
local Items, W = ns.Items, ns.W
local Pocket = {}
ns.Pocket = Pocket

local WIDTH, ROW, HEAD, CELL = 220, 24, 20, 37
local frame, header, headText, freeText, pet
local rows, labels = {}, {}
local preview, hovered = false, false

---------------------------------------------------------------- mouse
local function location(row)
    local entry = row.entry
    if entry.bag then
        -- The item may have moved since the list was drawn.
        local info = C_Container.GetContainerItemInfo(entry.bag, entry.slot)
        if info and info.itemID == entry.id then return entry.bag, entry.slot end
        return nil
    end
    return Items.Find(entry.id)
end

local function rollTip(row)
    if row.entry.link then W.Tooltip(row, row.entry.link) end
    for _, player in ipairs(row.entry.players or {}) do
        GameTooltip:AddDoubleLine(ns.Rolls.Name(player.name, player.class),
            (player.choice or "-") .. (player.roll and " " .. player.roll or ""))
    end
    GameTooltip:Show()
end

local function showTip(row)
    local kind, entry = row.kind, row.entry
    if kind == "roll" then rollTip(row) return end
    if kind == "gain" then
        W.Hint(row, entry.text, "+" .. entry.gain .. (entry.note and "  " .. entry.note or ""))
        return
    end
    local bag, slot = location(row)
    if bag then
        GameTooltip:SetOwner(row, "ANCHOR_LEFT")
        GameTooltip:SetBagItem(bag, slot)
    else
        W.Tooltip(row, nil, entry.id)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(ns.Cleanup.merchant and "Click: pick up. Right-click: sell."
        or "Click: pick up. Right-click: use or equip.", 0.6, 0.6, 0.6)
    if ns.Get("keepClick") ~= "off" then
        for _, choice in ipairs(W.KEEP_CLICKS) do
            if choice[1] == ns.Get("keepClick") then
                GameTooltip:AddLine(choice[2] .. ": " .. (Items.IsKept(entry.id) and "stop keeping" or "always keep"), 0.6, 0.6, 0.6)
            end
        end
    end
    GameTooltip:Show()
end

local function click(row, button)
    if preview or row.kind == "gain" then return end
    if row.kind == "roll" then W.TryLink(row.entry.link) return end
    if W.IsKeepClick(button) then Items.ToggleKeep(row.entry.id) return end
    local bag, slot = location(row)
    if not bag then return end
    if W.TryLink(C_Container.GetContainerItemInfo(bag, slot).hyperlink) then return end
    if button == "RightButton" then
        -- Using an item goes through the secure button below.
        if ns.Cleanup.merchant then C_Container.UseContainerItem(bag, slot) end
    elseif not IsModifiedClick() then
        -- Dropping it on the ground brings up the game's own delete question.
        C_Container.PickupContainerItem(bag, slot)
    end
end

local function setHover(on)
    if hovered == on then return end
    hovered = on
    ns.HoldClock(on)
    Pocket.Soon()
end

local function leave()
    GameTooltip:Hide()
    C_Timer.After(0.05, function() if not frame:IsMouseOver() then setHover(false) end end)
end

-- Only a secure button may use an item. One is laid over the hovered row, at
-- the same place on the screen but not attached to it, so the pocket itself
-- stays free to change in combat. In combat the button is put away.
local user, covered
local function buildUser()
    user = CreateFrame("Button", "PackRatUseButton", UIParent, "SecureActionButtonTemplate, SecureHandlerStateTemplate")
    user:SetFrameStrata("DIALOG")
    user:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    user:RegisterForDrag("LeftButton")
    user:SetAttribute("useOnKeyDown", false)
    -- A click with a modifier key is never "use".
    for _, key in ipairs({ "alt-", "ctrl-", "shift-" }) do user:SetAttribute(key .. "type2", "") end
    user:SetAttribute("_onstate-combat", [[ if newstate == "fight" then self:Hide() end ]])
    RegisterStateDriver(user, "combat", "[combat] fight; peace")
    user:SetScript("PreClick", function() if covered then ns.Safe(Pocket.Cover, covered) end end)
    user:SetScript("PostClick", function(_, button) if covered then ns.Safe(click, covered, button) end end)
    user:SetScript("OnDragStart", function() frame.DragAlong() end)
    user:SetScript("OnLeave", function()
        if not InCombatLockdown() then user:Hide() end
        covered = nil
        leave()
    end)
    user:Hide()
end

local function cover(row)
    if InCombatLockdown() or preview or row.kind == "roll" or row.kind == "gain" then return end
    local left, bottom, width, height = row:GetRect()
    if not left then return end
    if not user then buildUser() end
    local scale = row:GetEffectiveScale() / UIParent:GetEffectiveScale()
    user:ClearAllPoints()
    user:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left * scale, bottom * scale)
    user:SetSize(width * scale, height * scale)
    local bag, slot = location(row)
    local use = bag and not ns.Cleanup.merchant and not ns.Storage.bankOpen
    user:SetAttribute("type2", use and "item" or nil)
    user:SetAttribute("item2", use and bag .. " " .. slot or nil)
    covered = row
    user:Show()
end
Pocket.Cover = cover

local function enter(row)
    setHover(true)
    ns.Safe(showTip, row)
    ns.Safe(cover, row)
end

---------------------------------------------------------------- rows
local function makeRow(i)
    local row = CreateFrame("Button", nil, frame)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.border = row:CreateTexture(nil, "BACKGROUND")
    row.border:SetPoint("TOPLEFT", row.icon, "TOPLEFT", -1, 1)
    row.border:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT", 1, -1)
    row.right = W.Text(row)
    row.right:SetJustifyH("RIGHT")
    row.left = W.Text(row)
    row.top = row:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    row.top:SetPoint("TOPLEFT", row.icon, "TOPLEFT", 1, -1)
    row.count = row:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    row.count:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT", -1, 1)
    local glow = row:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()
    glow:SetColorTexture(1, 0.76, 0.36, 0.16)
    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", function() frame.DragAlong() end)
    row:SetScript("OnEnter", enter)
    row:SetScript("OnLeave", function() if not covered then leave() end end)
    row:SetScript("OnClick", function(self, button) ns.Safe(click, self, button) end)
    rows[i] = row
    return row
end

-- What to drop is news when a slot goes while the bags are nearly full. After
-- that it goes away like everything else, unless the pocket stays on screen.
local lastFree, tightAt
local function dropsAreNews()
    if ns.Get("pocketIdle") ~= "hidden" or preview then return true end
    return tightAt ~= nil and ns.Clock() - tightAt <= ns.Get("lootSeconds")
end
local function watchSpace()
    local free, total = Items.FreeSlots()
    if total == 0 then return end
    if lastFree and free < lastFree and free <= ns.Get("cleanupFree") then tightAt = ns.Clock() end
    lastFree = free
end

-- What to show, as sections of { label, entries }.
local function sections()
    local out = {}
    local loot, gains, money = ns.Loot.Visible(), ns.Loot.VisibleGains(), ns.Loot.VisibleMoney()
    local drops = dropsAreNews() and ns.Cleanup.Visible() or {}
    if preview and #loot == 0 then
        local seen = {}
        Items.EachBagItem(function(bag, slot, info)
            if not seen[info.itemID] and #loot < ns.Get("lootRows") then
                seen[info.itemID] = true
                loot[#loot + 1] = { id = info.itemID, gain = 1 }
            end
        end)
        money = money or 12345
    end
    if #loot + #gains > 0 or money then
        local section = { label = "New" .. (money and "   +" .. Items.Money(money) or "") }
        for _, entry in ipairs(loot) do
            local item, count = Items.Info(entry.id), C_Item.GetItemCount(entry.id) or 0
            section[#section + 1] = { kind = "loot", entry = entry, icon = item.icon, quality = item.quality,
                left = item.name or "...", right = "|cff4dff4d+" .. entry.gain .. "|r" .. (count > entry.gain and "  " .. count or ""),
                top = "|cff4dff4d+" .. entry.gain .. "|r", count = count > 1 and count or "" }
        end
        for _, gain in ipairs(gains) do
            section[#section + 1] = { kind = "gain", entry = gain, icon = gain.icon or "Interface\\Icons\\INV_Misc_Note_01",
                left = gain.text, right = "|cff4dff4d+" .. gain.gain .. "|r" .. (gain.note and "  " .. gain.note or ""),
                top = "|cff4dff4d+" .. gain.gain .. "|r", count = "" }
        end
        out[#out + 1] = section
    end
    local results = ns.Get("rolls") and ns.Rolls.Recent(3) or {}
    if #results > 0 then
        local section = { label = "Rolls" }
        for _, result in ipairs(results) do
            local item = Items.Info(Items.IDFromLink(result.link))
            section[#section + 1] = { kind = "roll", entry = result, icon = result.icon or item.icon, quality = item.quality,
                left = item.name or "...", right = ns.Rolls.Describe(result), top = "", count = "" }
        end
        out[#out + 1] = section
    end
    if #drops > 0 then
        local section = { label = "Toss first" }
        for _, entry in ipairs(drops) do
            local item = Items.Info(entry.id)
            section[#section + 1] = { kind = "drop", entry = entry, icon = item.icon, quality = item.quality,
                left = (item.name or "...") .. (entry.count > 1 and " x" .. entry.count or ""),
                right = entry.done and "quest done" or Items.Money(entry.value), top = Items.ShortMoney(entry.value),
                count = entry.count > 1 and entry.count or "", red = true }
        end
        out[#out + 1] = section
    end
    return out
end

local function draw()
    if not frame then return end
    if not ns.Get("pocket") then if user and not InCombatLockdown() then user:Hide() end covered = nil frame:Hide() return end
    local list = sections()
    if #list == 0 and ns.Get("pocketIdle") == "hidden" and not preview then
        if covered and not InCombatLockdown() then user:Hide() covered = nil end
        frame:Hide()
        setHover(false)
        return
    end
    frame:Show()
    frame:SetScale(ns.Get("pocketScale") / 100)
    local icons, up = ns.Get("pocketStyle") == "icons", ns.Get("pocketGrow") == "up"
    local sideways = icons and ns.Get("pocketFlow") == "horizontal"
    local usedRows, usedLabels, along = 0, 0, HEAD + 2
    if sideways then along = 4 end

    -- Puts a region `along` pixels from the header, in the direction of growth.
    local function put(region, size, x)
        region:ClearAllPoints()
        if sideways then
            region:SetPoint(up and "BOTTOMLEFT" or "TOPLEFT", along, up and HEAD + 2 or -HEAD - 2)
        elseif up then region:SetPoint("BOTTOMLEFT", x, along)
        else region:SetPoint("TOPLEFT", x, -along) end
        along = along + size
        region:Show()
    end

    for n, section in ipairs(list) do
        if not icons and n > 1 then -- the name of the first goes in the title
            usedLabels = usedLabels + 1
            labels[usedLabels] = labels[usedLabels] or W.Text(frame, "label")
            labels[usedLabels]:SetText(section.label)
            put(labels[usedLabels], 16, 6)
        elseif icons and n > 1 then
            along = along + 6
        end
        for _, data in ipairs(section) do
            usedRows = usedRows + 1
            local row = rows[usedRows] or makeRow(usedRows)
            row.kind, row.entry = data.kind, data.entry
            row.icon:ClearAllPoints()
            row.left:ClearAllPoints()
            row.right:ClearAllPoints()
            if icons then
                row:SetSize(CELL, CELL)
                row.icon:SetPoint("CENTER")
                row.icon:SetSize(CELL - 3, CELL - 3)
            else
                row:SetSize(WIDTH - 8, ROW)
                row.icon:SetPoint("LEFT", 3, 0)
                row.icon:SetSize(ROW - 5, ROW - 5)
                row.right:SetPoint("RIGHT", -2, 0)
                row.left:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
                row.left:SetPoint("RIGHT", row.right, "LEFT", -5, 0)
            end
            row.icon:SetTexture(data.icon)
            local r, g, b = Items.Color(data.quality)
            if data.red then row.border:SetColorTexture(0.9, 0.15, 0.1) else row.border:SetColorTexture(r, g, b, 0.8) end
            row.left:SetText(icons and "" or data.left)
            row.left:SetTextColor(r, g, b)
            row.right:SetText(icons and "" or data.right)
            row.top:SetText(icons and data.top or "")
            row.count:SetText(icons and data.count or "")
            put(row, icons and CELL + 3 or ROW, 4)
        end
    end
    for i = usedRows + 1, #rows do rows[i]:Hide() end
    for i = usedLabels + 1, #labels do labels[i]:Hide() end

    if covered and not InCombatLockdown() then
        -- The hovered row may show another item now, or be gone.
        if covered:IsShown() then ns.Safe(cover, covered) else user:Hide() covered = nil end
    end

    local free = Items.FreeSlots()
    local low = free <= ns.Get("cleanupFree")
    local money = icons and ns.Loot.VisibleMoney()
    local room = ("%s%d|r %s%s"):format(low and "|cffff6655" or "|cffffffff", free,
        icons and (free == 1 and "slot" or "slots") or free == 1 and "bag slot free" or "bag slots free", money and "  +" .. Items.Money(money) or "")
    headText:SetText(icons and room or list[1] and list[1].label or "Pack Rat")
    freeText:SetText(icons and "" or room)
    local content = usedRows + usedLabels
    if sideways then
        frame:SetSize(math.max(along, 90), content > 0 and HEAD + CELL + 6 or HEAD)
    else
        frame:SetSize(icons and 90 or WIDTH, content > 0 and along + 2 or HEAD)
    end
    header:ClearAllPoints()
    header:SetPoint(up and "BOTTOMLEFT" or "TOPLEFT")
    header:SetPoint(up and "BOTTOMRIGHT" or "TOPRIGHT")

    -- When idle it can step back. A low count always stays readable.
    local quiet = not hovered and not preview and not low and #list == 0 and ns.Get("pocketIdle") == "faint"
    local paper = quiet and 0.35 or 1
    header:SetAlpha(paper)
    frame.board:Fade(paper)
    -- He naps on top until there is something to show or throw out.
    local busy = {}
    for _, section in ipairs(list) do busy[section.label:match("^%a+")] = true end
    pet:Pose(busy.New and "bags" or busy.Rolls and "rolls" or busy.Toss and "drop" or "sleep")
    pet:SetAlpha(paper)
end
Pocket.Draw = draw
Pocket.Soon = ns.Debounce(0.1, draw)

function Pocket.SetPreview(on)
    preview = on
    Pocket.Soon()
end

---------------------------------------------------------------- header
local function headerTip(self)
    local free, total = Items.FreeSlots()
    W.Hint(self, "Pack Rat", free .. " of " .. total .. " bag slots free",
        ns.Loot.session and "Money gained this session: " .. Items.Money(ns.Loot.session) or "Drag to move",
        "Click: bags and bank. Right-click: menu.")
end

local function toggleItem(text, key)
    return { text = text, checked = function() return ns.Get(key) end, func = function() ns.Set(key, not ns.Get(key)) end }
end

local function headerMenu(owner)
    W.Menu(owner, {
        { title = "Show in the pocket" },
        toggleItem("New loot", "lootShow"), toggleItem("Money", "showMoney"), toggleItem("Currency", "showCurrency"),
        toggleItem("Reputation", "showReputation"), toggleItem("Loot rolls", "rolls"), toggleItem("What to drop", "cleanup"),
        { divider = true },
        { text = "Move...", func = function() W.MoveMode(true) end },
        toggleItem("Lock position", "pocketLocked"),
        { text = "All options", func = ns.OpenOptions },
    })
end

ns.On("PACKRAT_READY", function()
    frame = W.Panel("PackRatPocket")
    frame:SetSize(WIDTH, HEAD)
    frame:SetFrameStrata("HIGH") -- above party frames, which would catch the mouse
    header = CreateFrame("Button", nil, frame)
    header:SetHeight(HEAD)
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT")
    header:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    headText = W.Text(header, "label")
    freeText = W.Text(header, "faint")
    freeText:SetPoint("RIGHT", -6, 0)
    headText:SetPoint("RIGHT", freeText, "LEFT", -6, 0)
    pet = ns.Mascot.Sit(frame, 34)
    pet:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", 2, -3)
    headText:SetPoint("LEFT", 6, 0)
    header:SetScript("OnClick", function(self, button)
        if button == "RightButton" then ns.Safe(headerMenu, self) else PackRat_Toggle() end
    end)
    header:SetScript("OnEnter", function(self) setHover(true) ns.Safe(headerTip, self) end)
    header:SetScript("OnLeave", leave)
    W.Movable(frame, header, "pocket", { "TOPLEFT", UIParent, "LEFT", 300, 130 }, {
        label = "New loot", hide = "pocket", hideText = "Don't show this list",
        mayMove = function() return not ns.Get("pocketLocked") end,
        locked = "the list is locked. Right-click its title to unlock it.",
        growsUp = function() return ns.Get("pocketGrow") == "up" end,
    })
    header:SetScript("OnDragStart", function() frame.DragAlong() end)
    header:SetScript("OnDragStop", nil)
    frame:Place()

    for _, event in ipairs({ "PACKRAT_LOOT", "PACKRAT_RESULTS", "PACKRAT_SETTING", "PACKRAT_KEEP",
        "PACKRAT_QUESTS", "BAG_UPDATE_DELAYED", "PLAYER_ENTERING_WORLD", "GET_ITEM_INFO_RECEIVED",
        "MERCHANT_SHOW", "MERCHANT_CLOSED" }) do ns.On(event, Pocket.Soon) end
    ns.On("PACKRAT_SETTING", function(key) if key == "pocketGrow" then frame:Place() end end)
    ns.On("PACKRAT_EDIT", function(on)
        Pocket.SetPreview(on)
        if on and ns.Get("rollBars") then ns.Rolls.Preview(true) else ns.Rolls.EndPreview() end
    end)
    for _, event in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_ENTERING_WORLD" }) do ns.On(event, watchSpace) end
    -- Old entries leave the list on their own. The game does not always say
    -- that the mouse has left, so look for ourselves.
    C_Timer.NewTicker(1, function()
        if hovered and not frame:IsMouseOver() and not (user and user:IsShown() and user:IsMouseOver()) then setHover(false) end
        if not hovered and frame:IsShown() then Pocket.Soon() end
    end)
end)

ns.Command("preview", "show an example of the pocket and the roll bars", function()
    Pocket.SetPreview(not preview)
    if preview then ns.Rolls.Preview() ns.RollBanner.Example() else ns.Rolls.EndPreview() end
end)
