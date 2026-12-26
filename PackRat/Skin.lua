-- The look: a pack rat's hideout of scrap wood, twine and collected junk.
local ADDON, ns = ...
local Items = ns.Items
local W = {}
ns.W = W
local PATH = "Interface\\AddOns\\" .. ADDON .. "\\"

-- name = x, y, width, height in the picture, then size on screen. The picture is
-- Textures/Page.tga (1024 x 1024), or Textures/Clutter.tga (512 x 512) where it says 512.
local R = {
    box = { 206, 836, 60, 60, 30, 30 },
    chest = { 752, 604, 88, 88, 44, 44 },
    coins = { 844, 604, 88, 88, 44, 44 },
    dagger = { 488, 604, 128, 208, 64, 104 },
    few = { 490, 936, 80, 80, 40, 40 },
    full = { 406, 936, 80, 80, 40, 40 },
    ink = { 488, 832, 200, 96, 100, 48 },
    lens = { 334, 836, 60, 60, 30, 30 },
    line = { 2, 936, 400, 20, 200, 10 },
    loop = { 620, 736, 240, 96, 120, 48 },
    mini = { 620, 604, 128, 128, 64, 64 },
    off = { 2, 836, 200, 96, 100, 48 },
    page = { 0, 0, 598, 598, 520, 520 },
    plain = { 692, 832, 200, 96, 100, 48 },
    scrap = { 2, 604, 480, 224, 240, 112 },
    tall = { 604, 0, 312, 593, 240, 456 },
    tick = { 270, 836, 60, 60, 30, 30 },
    x = { 864, 736, 60, 60, 30, 30 },
    acorn = { 146, 268, 64, 80, 32, 40, 512 },
    blue = { 2, 268, 64, 64, 32, 32, 512 },
    candle = { 2, 2, 96, 156, 48, 78, 512 },
    cap = { 70, 268, 72, 60, 36, 30, 512 },
    cheese = { 282, 2, 160, 116, 80, 58, 512 },
    key = { 102, 2, 68, 144, 34, 72, 512 },
    matches = { 206, 164, 152, 96, 76, 48, 512 },
    pile = { 2, 164, 200, 92, 100, 46, 512 },
    red = { 362, 164, 64, 64, 32, 32, 512 },
    price = { 94, 356, 88, 88, 44, 44, 512 },
    vault = { 2, 356, 88, 88, 44, 44, 512 },
    spool = { 174, 2, 104, 120, 52, 60, 512 },
}
W.CREAM, W.GOLD, W.AMBER = { 0.95, 0.89, 0.76 }, { 1, 0.84, 0.48 }, { 0.96, 0.7, 0.34 }
W.FADED = { 0.71, 0.61, 0.48 }

local function smooth(t)
    if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false) t:SetTexelSnappingBias(0) end
    return t
end
W.Smooth = smooth

function W.Art(t, key)
    local r = R[key]
    local size = r[7] or 1024
    t:SetTexture(PATH .. "Textures\\" .. (r[7] and "Clutter" or "Page"))
    t:SetTexCoord(r[1] / size, (r[1] + r[3]) / size, r[2] / size, (r[2] + r[4]) / size)
    return smooth(t)
end

function W.Put(parent, key, layer, width, height)
    local t = W.Art(parent:CreateTexture(nil, layer or "ARTWORK"), key)
    t:SetSize(width or R[key][5], height or width or R[key][6])
    return t
end

-- Textures/Rolls.tga, eight cells: what to pick, the winner's crown, a soft
-- light, and a color that fades away to the right.
local ROLLS = { need = 0, greed = 1, disenchant = 2, transmog = 3, pass = 4, crown = 5, light = 6, fade = 7 }
function W.RollArt(parent, key, layer, width, height)
    local t = smooth(parent:CreateTexture(nil, layer or "ARTWORK"))
    function t:Look(name)
        local x, y = ROLLS[name] % 4 / 4, math.floor(ROLLS[name] / 4) / 2
        self:SetTexCoord(x + 0.002, x + 0.248, y + 0.004, y + 0.496)
    end
    t:SetTexture(PATH .. "Textures\\Rolls")
    t:Look(key)
    t:SetSize(width, height or width)
    return t
end

-- A quiet dark sheet with a thin edge.
function W.Sheet(f)
    for i, look in ipairs({ { 0, 0, 0, 0, 0.55 }, { 1, 0.45, 0.34, 0.2, 0.8 }, { 2, 0.075, 0.06, 0.05, 0.94 } }) do
        local t = f:CreateTexture(nil, "BACKGROUND", nil, i)
        t:SetPoint("TOPLEFT", look[1], -look[1])
        t:SetPoint("BOTTOMRIGHT", -look[1], look[1])
        t:SetColorTexture(look[2], look[3], look[4], look[5])
    end
end

-- A frame drawn from nine pieces, so its corners keep their shape at any size.
-- out: how far the wood reaches past the frame. fine: corners drawn at
-- this part of their real size, for small frames.
function W.Nine(f, key, cap, out, fine)
    out, fine = out or 0, fine or 1
    local pieces = {}
    for row = 1, 3 do
        for col = 1, 3 do
            local t = smooth(f:CreateTexture(nil, "BACKGROUND"))
            t:SetTexture(PATH .. "Textures\\Page")
            local x1 = col == 1 and -out or col == 2 and cap - out or out - cap
            local x2 = col == 1 and cap - out or col == 2 and out - cap or out
            local y1 = row == 1 and out or row == 2 and out - cap or cap - out
            local y2 = row == 1 and out - cap or row == 2 and cap - out or -out
            t:SetPoint("TOPLEFT", f, (row == 3 and "BOTTOM" or "TOP") .. (col == 3 and "RIGHT" or "LEFT"), x1, y1)
            t:SetPoint("BOTTOMRIGHT", f, (row == 1 and "TOP" or "BOTTOM") .. (col == 1 and "LEFT" or "RIGHT"), x2, y2)
            pieces[#pieces + 1] = t
        end
    end
    local skin = {}
    function skin:Look(name)
        local q = R[name]
        local c = cap / fine * q[3] / q[5]
        local xs = { q[1], q[1] + c, q[1] + q[3] - c, q[1] + q[3] }
        local ys = { q[2], q[2] + c, q[2] + q[4] - c, q[2] + q[4] }
        for i, t in ipairs(pieces) do
            local col, row = (i - 1) % 3 + 1, math.floor((i - 1) / 3) + 1
            t:SetTexCoord(xs[col] / 1024, xs[col + 1] / 1024, ys[row] / 1024, ys[row + 1] / 1024)
        end
    end
    function skin:Fade(alpha) for _, t in ipairs(pieces) do t:SetAlpha(alpha) end end
    skin:Look(key)
    return skin
end

---------------------------------------------------------------- colors
-- A few of the game's text colors, like its darker blue and purple, are hard to
-- read on dark wood. Those get lighter; the rest stay as they are.
local LEAST = 0.45
function W.Readable(r, g, b)
    local light = 0.3 * r + 0.59 * g + 0.11 * b
    if light >= LEAST then return r, g, b end
    local k = (LEAST - light) / (1 - light)
    return r + (1 - r) * k, g + (1 - g) * k, b + (1 - b) * k
end

local lit = {}
local function code(r, g, b) return ("|cff%02x%02x%02x"):format(r * 255 + 0.5, g * 255 + 0.5, b * 255 + 0.5) end
local function litCode(hex)
    if not lit[hex] then
        lit[hex] = code(W.Readable(tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255,
            tonumber(hex:sub(5, 6), 16) / 255))
    end
    return lit[hex]
end
function W.Lit(text)
    if type(text) ~= "string" or issecretvalue and issecretvalue(text) or not text:find("|c", 1, true) then return text end
    text = text:gsub("|c[fF][fF](%x%x%x%x%x%x)", litCode)
    return (text:gsub("|cnIQ(%d+):", function(quality) return code(W.Readable(Items.Color(tonumber(quality)))) end))
end

---------------------------------------------------------------- lettering
-- Headings have their own lettering, for the alphabets it has. The rest is the
-- game's own font, which stays easy to read when small.
local CARVED = not ({ ruRU = true, koKR = true, zhCN = true, zhTW = true })[GetLocale()]
function W.SetFont(o, size, heading)
    if heading and CARVED then o:SetFont(PATH .. "Fonts\\Heading.ttf", size, "") end
    -- Ask afterwards: a button's font object does not say whether it worked.
    if not (heading and CARVED) or not o:GetFont() then o:SetFont(STANDARD_TEXT_FONT, size, "") end
    o:SetShadowColor(0, 0, 0, 1)
    o:SetShadowOffset(1, -1)
end

local KINDS = {
    title = { 25, W.GOLD, true },
    head = { 18, W.GOLD, true },
    label = { 12, W.AMBER },
    big = { 13, W.CREAM },
    text = { 12, W.CREAM },
    faint = { 11, W.FADED },
}
function W.Text(parent, kind)
    local look = KINDS[kind or "text"]
    local t = parent:CreateFontString(nil, "OVERLAY")
    W.SetFont(t, look[1], look[3])
    t:SetJustifyH("LEFT")
    t:SetWordWrap(false)
    local setText, setColor = t.SetText, t.SetTextColor
    setColor(t, look[2][1], look[2][2], look[2][3])
    function t:SetText(text) setText(self, W.Lit(text)) end
    function t:SetTextColor(r, g, b) setColor(self, W.Readable(r, g, b)) end
    return t
end

local fonts, made = {}, 0
function W.Font(size, color)
    local id = size .. ":" .. table.concat(color, ":")
    if not fonts[id] then
        made = made + 1
        local o = CreateFont("PackRatFont" .. made)
        W.SetFont(o, size)
        o:SetTextColor(color[1], color[2], color[3])
        fonts[id] = o
    end
    return fonts[id]
end

---------------------------------------------------------------- sheets and controls
-- "page": a window. "tall": a list beside it. "scrap" (the default): small things.
local SHEETS = { page = { 44, 23 }, tall = { 40, 21 }, scrap = { 12, 8, 0.6 } }
function W.Panel(name, parent, kind)
    local f = CreateFrame("Frame", name, parent or UIParent)
    kind = kind or "scrap"
    f.board = W.Nine(f, kind, unpack(SHEETS[kind]))
    return f
end

local function base(parent, text, width, height, onClick, size, color, template)
    local b = CreateFrame("Button", nil, parent, template)
    b:SetSize(width, height)
    b:SetNormalFontObject(W.Font(size, color))
    b:SetHighlightFontObject(W.Font(size, W.GOLD))
    b:SetDisabledFontObject(W.Font(size, color))
    local glow = b:CreateTexture(nil, "HIGHLIGHT")
    glow:SetPoint("TOPLEFT", 2, -2)
    glow:SetPoint("BOTTOMRIGHT", -2, 2)
    glow:SetColorTexture(1, 0.8, 0.4, 0.25)
    b:SetText(text)
    if onClick then b:SetScript("OnClick", onClick) end
    return b
end

-- When it can't be used it is only a dashed outline.
function W.Button(parent, text, width, onClick, template)
    local b = base(parent, text, width, 21, onClick, 12, W.CREAM, template)
    b:SetDisabledFontObject(W.Font(12, W.FADED))
    local skin = W.Nine(b, "plain", 6, 0, 0.6)
    b:SetScript("OnDisable", function() skin:Look("off") end)
    b:SetScript("OnEnable", function() skin:Look("plain") end)
    return b
end

-- A word to choose. The chosen one can't be clicked again and has twine around it.
function W.Tab(parent, text, width, onClick)
    local b = base(parent, text, width, 24, onClick, 13, W.CREAM)
    b.loop = W.Put(b, "loop", "ARTWORK", width + 6, 30)
    b.loop:SetPoint("CENTER")
    b.loop:Hide()
    b:SetDisabledFontObject(W.Font(13, W.GOLD))
    b:SetScript("OnDisable", function(self) self.loop:Show() end)
    b:SetScript("OnEnable", function(self) self.loop:Hide() end)
    return b
end

function W.Check(parent, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(22, 22)
    b.box = W.Put(b, "box", "ARTWORK", 22)
    b.box:SetPoint("CENTER")
    b:SetScript("OnClick", function(self) self:Tick(not self.on) onClick(self.on) end)
    function b:Tick(on)
        self.on = on and true or false
        W.Art(self.box, self.on and "tick" or "box")
    end
    return b
end

function W.Close(frame)
    local b = CreateFrame("Button", nil, frame)
    b:SetSize(24, 24)
    b:SetPoint("TOPRIGHT", -4, -4)
    W.Put(b, "x", "ARTWORK", 20):SetPoint("CENTER")
    local glow = W.Put(b, "x", "HIGHLIGHT", 20)
    glow:SetPoint("CENTER")
    glow:SetBlendMode("ADD")
    b:SetScript("OnClick", function() frame:Hide() end)
    return b
end

-- A line to write on, with a word in it while it is empty.
function W.Search(name, parent, width, hint)
    local e = CreateFrame("EditBox", name, parent)
    e:SetSize(width, 22)
    e:SetFontObject(W.Font(12, W.CREAM))
    e:SetTextInsets(20, 4, 0, 0)
    e:SetAutoFocus(false)
    W.Put(e, "lens", "ARTWORK", 15):SetPoint("LEFT", 1, 0)
    local line = W.Put(e, "line", "ARTWORK", width, 7)
    line:SetPoint("TOP", e, "BOTTOM", 0, 5)
    local word = W.Text(e, "text")
    word:SetPoint("LEFT", 21, 0)
    word:SetText(hint or "Search")
    word:SetAlpha(0.6)
    e:SetScript("OnTextChanged", function(self) word:SetShown(self:GetText() == "") end)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return e
end

-- A view on something longer, with a bit of wood to drag beside it.
function W.Scroll(name, parent)
    local s = CreateFrame("ScrollFrame", name, parent)
    local bar = CreateFrame("Slider", nil, parent)
    bar:SetPoint("TOPLEFT", s, "TOPRIGHT", 5, 0)
    bar:SetPoint("BOTTOMLEFT", s, "BOTTOMRIGHT", 5, 0)
    bar:SetWidth(12)
    bar:SetOrientation("VERTICAL")
    bar:SetMinMaxValues(0, 0)
    bar:SetValue(0)
    local track = bar:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("TOP")
    track:SetPoint("BOTTOM")
    track:SetWidth(2)
    track:SetColorTexture(0, 0, 0, 0.5)
    bar:SetThumbTexture(W.Put(bar, "ink", "ARTWORK", 10, 44))
    bar:SetScript("OnValueChanged", function(_, value) s:SetVerticalScroll(value) end)
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(_, delta) bar:SetValue(bar:GetValue() - delta * 60) end)
    function s:Fit(height)
        local over = math.max(0, height - self:GetHeight())
        bar:SetMinMaxValues(0, over)
        bar:SetValue(math.min(bar:GetValue(), over))
        bar:SetShown(over > 0)
    end
    s.bar = bar
    return s
end

---------------------------------------------------------------- junk
-- Things he has dragged home, on and around the wood. They are only pictures.
-- list: { name, corner of the frame, x, y, scale, angle in degrees }
function W.Junk(frame, list)
    local layer = CreateFrame("Frame", nil, frame)
    layer:SetAllPoints()
    layer:SetFrameLevel(frame:GetFrameLevel() + 6)
    for _, thing in ipairs(list) do
        local name, corner, x, y, scale, angle = unpack(thing)
        local t = W.Put(layer, name, "ARTWORK", R[name][5] * scale, R[name][6] * scale)
        t:SetPoint("CENTER", frame, corner, x, y)
        if angle then t:SetRotation(math.rad(angle)) end
    end
    return layer
end
