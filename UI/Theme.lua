-- ForeverTrading: the look and the basic pieces every window uses. The styles (Settings > General): dark (an exchange
-- terminal at night), light (the same by day), classic (the game's own look) and the holidays' (UI/Festive.lua: a garland
-- over each window) - by season unless you choose: the style of the day's holiday (Season.lua), else dark.
local ADDON, FT = ...

local UI = {}
FT.UI = UI

UI.C = {
    bg0 = { 0.043, 0.051, 0.063 },   -- window
    bg1 = { 0.071, 0.082, 0.102 },   -- panels
    bg2 = { 0.098, 0.114, 0.141 },   -- raised: inputs, rows on hover
    bg3 = { 0.137, 0.157, 0.192 },   -- pressed, selected
    line = { 0.157, 0.180, 0.220 },  -- borders and grid
    text = { 0.918, 0.925, 0.937 },
    muted = { 0.600, 0.635, 0.690 },
    dim = { 0.455, 0.490, 0.545 },
    up = { 0.055, 0.796, 0.506 },
    down = { 0.965, 0.275, 0.365 },
    accent = { 0.941, 0.725, 0.043 },
    blue = { 0.231, 0.510, 0.965 },
    purple = { 0.655, 0.545, 0.980 },
    black = { 0, 0, 0 },
    -- a row under the mouse, a chosen row (with its alpha: UI.SEL_A)
    hl = { 0.098, 0.114, 0.141 },
    sel = { 0.941, 0.725, 0.043 },
}
local C = UI.C
UI.SEL_A = 0.07

-- the other styles: the same names, other colours
local THEMES = {
    light = {
        bg0 = { 0.925, 0.933, 0.945 }, bg1 = { 1, 1, 1 }, bg2 = { 0.906, 0.918, 0.933 }, bg3 = { 0.827, 0.843, 0.867 },
        line = { 0.765, 0.784, 0.816 }, text = { 0.098, 0.114, 0.137 }, muted = { 0.337, 0.373, 0.427 },
        dim = { 0.494, 0.529, 0.584 }, up = { 0.012, 0.580, 0.380 }, down = { 0.780, 0.165, 0.267 },
        hl = { 0.800, 0.820, 0.855 }, sel = { 0.984, 0.851, 0.490 },
        accent = { 0.780, 0.565, 0.0 }, blue = { 0.145, 0.388, 0.922 }, purple = { 0.486, 0.227, 0.929 },
    },
    classic = {
        hl = { 0.135, 0.118, 0.095 }, sel = { 1.0, 0.820, 0.0 },
        bg0 = { 0.035, 0.032, 0.030 }, bg1 = { 0.075, 0.068, 0.060 }, bg2 = { 0.135, 0.118, 0.095 },
        bg3 = { 0.200, 0.170, 0.125 }, line = { 0.420, 0.345, 0.205 }, text = { 1.0, 0.953, 0.855 },
        muted = { 0.800, 0.725, 0.560 }, dim = { 0.560, 0.505, 0.400 }, up = { 0.118, 1.0, 0.118 },
        down = { 1.0, 0.200, 0.200 }, accent = { 1.0, 0.820, 0.0 }, blue = { 0.400, 0.620, 1.0 },
        purple = { 0.640, 0.210, 0.930 },
    },
}
-- dark: the colours above
THEMES.dark = {}
for k, v in pairs(C) do THEMES.dark[k] = v end
UI.THEMES = THEMES
UI.theme = "dark"
UI.INSET = 1 -- how far the window's content keeps from its edge

-- The style of the day when none is chosen (Settings: By season): the holiday's, else dark
function UI.SeasonTheme()
    local key = FT.Season and FT.Season.On()
    return key and THEMES[key] and key or "dark"
end

-- a choice in Settings -> the style it is now (one this version doesn't know: dark)
function UI.ThemeOf(choice)
    if choice == nil or choice == "auto" then return UI.SeasonTheme() end
    return THEMES[choice] and choice or "dark"
end

-- the height of a control when none is given
UI.H, UI.HS = 24, 20
function UI.ControlH(h)
    return h or UI.H
end

-- A faint tint (a chosen row, a badge, a tinted button) shows on a dark background; on white it is gone: the light
-- style makes it stronger
function UI.Alpha(a)
    if UI.theme == "light" and a and a > 0 and a < 0.35 then return math.min(0.4, a * 2.2) end
    return a
end

local function Hex(c)
    return string.format("%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

UI.Hex = Hex

-- when the saved settings are known, before any window is built
function UI.ApplyTheme()
    local name = UI.ThemeOf(FT.S and FT.S.theme)
    for k, v in pairs(THEMES[name]) do C[k] = v end
    UI.theme = name
    UI.INSET = (name == "classic") and 4 or 1
    -- the chosen row: a faint gold on dark, a solid light gold on white
    UI.SEL_A = (name == "light") and 1 or 0.07
    -- the colours of coloured text follow
    for k in pairs(FT.HEX) do
        if C[k] then FT.HEX[k] = Hex(C[k]) end
    end
end
FT.On("FT_DB_READY", function() UI.ApplyTheme() end)
-- the calendar was read, today's holiday is another than thought: its style, while nothing is drawn yet (else after the
-- next reload)
FT.On("FT_SEASON", function()
    if not UI.drawn and UI.ThemeOf(FT.S.theme) ~= UI.theme then UI.ApplyTheme() end
end)

function UI.RGB(name)
    local c = C[name] or C.text
    return c[1], c[2], c[3]
end

---------------------------------------------------------------------------
-- Font and text size (Settings > General). Three fonts: the game's narrow Arial, its standard one (Friz Quadrata), our
-- own Sofia Sans Condensed Medium (media/, SIL Open Font License: SofiaSansCondensed-OFL.txt). Until one is chosen the
-- narrow Arial; the standard one in the classic style, and in a client whose items need its letters (Chinese, Korean).
---------------------------------------------------------------------------
UI.FONTS = { "arial", "game", "sofia" }
local EASTERN = { zhCN = true, zhTW = true, koKR = true }

local function FontFile(key)
    if key == "sofia" then return FT.MEDIA .. "SofiaSansCondensed-Medium.ttf" end
    if key == "arial" then return "Fonts\\ARIALN.TTF" end
    -- the standard one of a client in another language hasn't the Russian letters: they are in a file of their own
    local client = GetLocale()
    if FT.Lang() == "ru" and client ~= "ruRU" and not EASTERN[client] then return "Fonts\\FRIZQT___CYR.TTF" end
    return STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end
UI.FontFile = FontFile

-- the font a choice in Settings stands for (none, or one this version doesn't know: by the style and the client)
function UI.FontOf(choice)
    for _, key in ipairs(UI.FONTS) do
        if key == choice then return key end
    end
    return (UI.theme == "classic" or EASTERN[GetLocale()]) and "game" or "arial"
end

UI.FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
UI.fontKey = "game"

-- The files of the fonts. The game writes in its narrow Arial and in its standard font itself: those are there. Any other
-- it reads when a line asks for it that is really to be drawn: one on a frame that is shown, with a size and a place (under
-- the screen will do). For a hidden line, or one without a place, it reads nothing and goes on saying no; and what is laid
-- out in a font in the first frame it is drawn stays blank until it says something else. All this in the first session after
-- the game was started: it keeps the file for the later ones, so that a /reload shows nothing wrong. (The owner's game on
-- 2026-12-22 and 23; measured on Forever by GoldCap's author; ElvUI and TradeSkillMaster do the same as we here.)
-- So every such file has a line of its own under the screen, from the moment it is asked for and for good; none of our
-- texts is written in it before that line has been drawn.
local SAMPLE = "Ag \208\150\209\137 0123"
local files, below = {}, nil -- path -> { line, asked, next, taken, frames, ready, fns }
local dark, gone = true, nil -- the loading screen: nothing is drawn behind it; when it went
FT.On("LOADING_SCREEN_ENABLED", function() dark = true end)
FT.On("LOADING_SCREEN_DISABLED", function() dark, gone = false, gone or GetTime() end)
FT.On("FT_READY", function() C_Timer.After(3, function() dark = false end) end) -- (should its end not be told)

local function TheGames(path) return path == "Fonts\\ARIALN.TTF" or path == STANDARD_TEXT_FONT end

-- how it went, the last times: for a report (/ft debug)
local function LogFont(text)
    if not FT.db then return end
    local log = FT.db.fontLog or {}
    FT.db.fontLog = log
    log[#log + 1] = date("%m-%d %H:%M:%S ") .. text
    while #log > 10 do table.remove(log, 1) end
end

local function AskAgain(path, f, now)
    local age = now - f.asked
    f.next = now + (age < 10 and 0.1 or age < 120 and 1 or 10)
    local ok, res = pcall(f.line.SetFont, f.line, path, 12, "")
    if ok and res ~= false and f.line:GetFont() then
        f.line:SetText(SAMPLE)
        f.taken, f.frames = now, 0
        f.ready = TheGames(path)
    elseif age > 60 and not f.late then
        f.late = true
        LogFont(path:match("[^\\]*$") .. ": not read in a minute")
    end
end

local function Look()
    local now, come, left = GetTime(), {}, false
    for path, f in pairs(files) do
        if not f.ready then
            if f.taken then
                -- drawn once - and twice, to be sure
                if not dark then f.frames = f.frames + 1 end
                if f.frames > 2 then
                    f.ready = true
                    LogFont(string.format("%s: read after %.1f s, the loading screen gone after %s, drawn after %.1f s", path:match("[^\\]*$"),
                        f.taken - f.asked, gone and string.format("%.1f s", gone - f.asked) or "?", now - f.asked))
                end
            elseif now >= f.next then
                AskAgain(path, f, now)
            end
        end
        if not f.ready then left = true elseif #f.fns > 0 then come[#come + 1] = f end
    end
    if not left then below:SetScript("OnUpdate", nil) end
    for _, f in ipairs(come) do
        local fns = f.fns
        f.fns = {}
        for _, fn in ipairs(fns) do fn() end
    end
end

-- is a font there to write in; asked for from now on when it isn't. fn: called when it has come (not when it is there)
local function There(path, fn)
    local f = files[path]
    if not f then
        if not below then
            below = CreateFrame("Frame")
            below:SetSize(100, 100)
            below:SetPoint("TOP", UIParent, "BOTTOM", 0, -500)
        end
        f = { line = below:CreateFontString(nil, "OVERLAY"), asked = GetTime(), fns = {} }
        f.line:SetAllPoints()
        files[path] = f
        AskAgain(path, f, f.asked)
    end
    if f.ready then return true end
    if fn then f.fns[#f.fns + 1] = fn end
    below:SetScript("OnUpdate", Look)
    return false
end
function UI.AskFont(key) return There(FontFile(key)) end

-- the letters of the game's own titles (Morpheus - the file with the Russian ones, every client has it): the New Year's card
local TITLES = "Fonts\\MORPHEUS_CYR.TTF"
local titlesAsked = false
local function Titles()
    if There(TITLES) then return true end
    if not titlesAsked then
        titlesAsked = true
        There(TITLES, function() FT.Fire("FT_FONT") end)
    end
    return false
end
-- asked for as soon as the settings are known, long before the first window
FT.On("FT_DB_READY", function()
    UI.AskFont(UI.FontOf(FT.S.font))
    if FT.Card and FT.Card.Holidays() then Titles() end
end)

-- every text of ours and its size, as the code has it: for a font that loads late
local texts = setmetatable({}, { __mode = "k" })
function UI.TextSize(size) return size + (tonumber(FT.S and FT.S.textUp) or 0) end

-- the font on a text (a font string, an input), as big as the text size (Settings) makes it
local fitted = setmetatable({}, { __mode = "k" }) -- (made smaller: UI.Fit)
function UI.SetFont(fs, size)
    texts[fs], fitted[fs] = size, nil
    fs:SetFont(UI.FONT, UI.TextSize(size), "")
end

-- how wide a line of text is, however little room it has
function UI.WidthOf(fs)
    return fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth() or 0
end

-- a line of text that has to fit a width: its letters smaller, one by one, until it does (down to `least`, 8 when not
-- said) - the game's font is wider, the bigger text sizes are too; called again when the text or the room changes.
-- whole: only when all of it fits then - a sentence too long for that stays as big as it is, cut short
function UI.Fit(fs, width, least, whole)
    if not width or width <= 0 then return end
    local full = UI.TextSize(texts[fs] or 12)
    local function Size(n)
        if (fitted[fs] or full) ~= n then fs:SetFont(UI.FONT, n, "") end
        fitted[fs] = n
    end
    local function Fits()
        return UI.WidthOf(fs) <= width
    end
    Size(full)
    for n = full - 1, least or 8, -1 do
        if Fits() then return end
        Size(n)
    end
    if whole and not Fits() then Size(full) end
end

-- a text in letters `less` units smaller than its own (0: its own again), whatever room it has
function UI.Smaller(fs, less)
    local full = UI.TextSize(texts[fs] or 12)
    local n = math.max(8, full - less)
    if (fitted[fs] or full) ~= n then fs:SetFont(UI.FONT, n, "") end
    fitted[fs] = n
end

-- the same for a few texts beside each other, in letters of one size: smaller until none takes more than `lines` in `width`
function UI.FitLines(list, width, lines, least)
    local full = UI.TextSize(texts[list[1]] or 12)
    for n = full, least or 8, -1 do
        local all = true
        for _, fs in ipairs(list) do
            fs:SetWidth(width)
            if (fitted[fs] or full) ~= n then fs:SetFont(UI.FONT, n, "") end
            fitted[fs] = n
            all = all and fs:GetStringHeight() <= n * (lines + 0.6)
        end
        if all then return end
    end
end

-- the letters of the game's own titles on a text, for a card: no bigger than fits `width`, down to `least`. Until they are
-- there (FT_FONT says when), or in a client that doesn't take them: the font of the others. Returns their size
function UI.SetTitleFont(fs, size, width, least)
    local n = UI.TextSize(size)
    local function Put()
        local ok, res = pcall(fs.SetFont, fs, TITLES, n, "")
        return ok and res ~= false and fs:GetFont() ~= nil
    end
    if not Titles() or not Put() then
        UI.SetFont(fs, size)
        UI.Fit(fs, width, least)
        return select(2, fs:GetFont())
    end
    texts[fs], fitted[fs] = nil, nil -- (a font of the others that loads late isn't for it)
    while width and n > (least or 8) and fs:GetStringWidth() > width do
        n = n - 1
        Put()
    end
    return n
end

-- what a line says, written once more: drawn anew
local function Again(fs)
    if fs:GetObjectType() ~= "FontString" then return end
    local text = fs:GetText()
    if type(text) == "string" and text ~= "" then
        fs:SetText("")
        fs:SetText(text)
    end
end

-- a font of the three on one text, to see it; up: how much bigger, else as the setting has it. Until the game has read it
-- (or when it doesn't take it) the text is in the font of the others - never in one that isn't there: it would be blank
local tried = setmetatable({}, { __mode = "k" }) -- text -> the font it is to have
function UI.TryFont(fs, key, size, up)
    tried[fs] = key
    local function Put()
        if tried[fs] ~= key then return end
        fs:SetFont(FontFile(key), up and size + up or UI.TextSize(size), "")
        Again(fs)
    end
    if There(FontFile(key), Put) then Put() else UI.SetFont(fs, size) end
end

local function Use(key)
    UI.FONT, UI.fontKey = FontFile(key), key
    for fs, size in pairs(texts) do
        UI.SetFont(fs, size)
        Again(fs)
    end
end

function UI.ResolveFont()
    if UI.fontResolved then return end
    UI.fontResolved = true
    local want = UI.FontOf(FT.S and FT.S.font)
    local function Come() -- read a little late: put on, what is on the screen laid out anew
        Use(want)
        FT.Fire("FT_FONT")
    end
    if There(FontFile(want), Come) then return Use(want) end
    for _, key in ipairs({ "arial", "game" }) do
        if There(FontFile(key)) then return Use(key) end
    end
end

---------------------------------------------------------------------------
-- Primitives
---------------------------------------------------------------------------
function UI.Tex(parent, layer, color, alpha, sub)
    UI.drawn = true -- something has the style's colours now: it stays until the next reload
    local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub)
    local c = type(color) == "table" and color or C[color or "bg1"]
    t:SetColorTexture(c[1], c[2], c[3], UI.Alpha(alpha or 1))
    return t
end

function UI.SetTexColor(tex, color, alpha)
    local c = type(color) == "table" and color or C[color] or C.text
    if tex.isRound then
        tex:SetColor(c, alpha)
    elseif tex.tinted then
        tex:SetVertexColor(c[1], c[2], c[3], UI.Alpha(alpha or 1))
    else
        tex:SetColorTexture(c[1], c[2], c[3], UI.Alpha(alpha or 1))
    end
end

---------------------------------------------------------------------------
-- Whole pixels. The game puts each edge of a texture on a pixel of the screen, each by itself. A line a unit thick
-- comes out a pixel thick in one place and two in another; lying on half pixels (a box 7 tall in the middle of a button
-- 24 tall) both its edges now and then come to the same pixel - a side of the button was gone, another one with each
-- size of the window. So: a line is a whole number of pixels thick (UI.Thin), a window stands on whole pixels
-- (UI.Settle).
---------------------------------------------------------------------------
local OVER = 0.005 -- a line is this much thicker (pixels): more than the game's numbers are off, too little to see
local HAIR = 0.16  -- a window stands this far past a whole pixel: what lies on halves in it goes all one way (of all
                   -- such shifts the one that keeps the most things off the half at the usual screens and scales)

-- a pixel of the screen, in a frame's units
function UI.Px(frame)
    local h = GetPhysicalScreenSize and select(2, GetPhysicalScreenSize())
    local s = frame:GetEffectiveScale()
    if not (h and h > 0 and s and s > 0) then return 1 end
    return 768 / h / s
end

-- so many units (1 when not said) as whole pixels, at least one, in a frame's units
function UI.Thickness(frame, units)
    local px = UI.Px(frame)
    return (math.max(1, math.floor((units or 1) / px + 0.5)) + OVER) * px
end

-- a line (a texture) that thick; side: "h" lying, "w" standing. It stays so when the scale changes (UI.FitPixels)
local thin = setmetatable({}, { __mode = "k" })
local function Fit1(t, how)
    local v = UI.Thickness(t:GetParent(), how.units)
    if how.side == "h" then t:SetHeight(v) else t:SetWidth(v) end
end
function UI.Thin(t, side, units)
    local how = thin[t] or {}
    how.side, how.units = side, units
    thin[t] = how
    Fit1(t, how)
    return t
end

-- a window onto whole pixels: after it was placed, let go of, or got another size
local settled = setmetatable({}, { __mode = "k" })
function UI.Settle(win)
    settled[win] = true
    local point, rel, relPoint, x, y = win:GetPoint(1)
    local left, bottom = win:GetLeft(), win:GetBottom()
    if not (point and left and bottom) then return end
    local px = UI.Px(win)
    -- where its anchor puts it: the game may be keeping it on the screen, somewhere else
    local kept = win.IsClampedToScreen and win:IsClampedToScreen()
    if kept then win:SetClampedToScreen(false) end
    local ax, ay = win:GetLeft(), win:GetBottom()
    local tx, ty = (math.floor(left / px + 0.5) + HAIR) * px, (math.floor(bottom / px + 0.5) + HAIR) * px
    win:SetPoint(point, rel, relPoint, (x or 0) + tx - ax, (y or 0) + ty - ay)
    if not kept then return end
    win:SetClampedToScreen(true)
    -- at the right or the top edge that is past the screen: a pixel back
    local backX = win:GetLeft() < tx - px * 0.01 and px or 0
    local backY = win:GetBottom() < ty - px * 0.01 and px or 0
    if backX + backY > 0 then
        win:SetPoint(point, rel, relPoint, (x or 0) + tx - ax - backX, (y or 0) + ty - ay - backY)
    end
end

-- another scale or screen: the lines and the windows again
function UI.FitPixels()
    for t, how in pairs(thin) do Fit1(t, how) end
    for win in pairs(settled) do UI.Settle(win) end
end
for _, event in ipairs({ "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED" }) do
    FT.On(event, function() FT.Debounce("pixels", 0.1, UI.FitPixels) end)
end

-- a window's scale
function UI.Scale(win, scale)
    if math.abs(win:GetScale() - scale) < 0.0001 then return end
    win:SetScale(scale)
    UI.FitPixels()
end

---------------------------------------------------------------------------
-- Slightly rounded corners (in the classic style too: its windows and panels keep the game's edges, the rounded
-- fill hides under them). A rounded rectangle is its
-- rounded corners - quarters of a disc (media\round.tga) - and up to three bands between them; a rounded border
-- is quarters of a ring (media\ringN.tga: 1 wide at radius N) and four lines. The radius shrinks to fit a small
-- rectangle. corners: "all" (the default), "top", "bottom", "left", "right", "none" (square).
---------------------------------------------------------------------------
UI.RADIUS = 3
local WHITE = "Interface\\Buttons\\WHITE8X8"
local DISC = FT.MEDIA .. "round.tga"
local QUARTER = {
    TOPLEFT = { 0, 0.5, 0, 0.5 }, TOPRIGHT = { 0.5, 1, 0, 0.5 },
    BOTTOMLEFT = { 0, 0.5, 0.5, 1 }, BOTTOMRIGHT = { 0.5, 1, 0.5, 1 },
}
local CORNERS = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }
local SETS = {
    all = { TOPLEFT = true, TOPRIGHT = true, BOTTOMLEFT = true, BOTTOMRIGHT = true },
    top = { TOPLEFT = true, TOPRIGHT = true }, bottom = { BOTTOMLEFT = true, BOTTOMRIGHT = true },
    left = { TOPLEFT = true, BOTTOMLEFT = true }, right = { TOPRIGHT = true, BOTTOMRIGHT = true },
}

function UI.Rounded()
    return UI.RADIUS > 0
end

local function Ring(r)
    if r <= 1 then return DISC end
    return FT.MEDIA .. "ring" .. math.min(r, 6) .. ".tga"
end

-- the radius of a rectangle w x h with these corners rounded (two rounded corners on a side share it)
local function Fit(set, w, h, want)
    local r = want or UI.RADIUS
    local cols = ((set.TOPLEFT or set.BOTTOMLEFT) and 1 or 0) + ((set.TOPRIGHT or set.BOTTOMRIGHT) and 1 or 0)
    local rows = ((set.TOPLEFT or set.TOPRIGHT) and 1 or 0) + ((set.BOTTOMLEFT or set.BOTTOMRIGHT) and 1 or 0)
    if w and w > 0 and cols > 0 then r = math.min(r, math.floor(w / cols)) end
    if h and h > 0 and rows > 0 then r = math.min(r, math.floor(h / rows)) end
    return math.max(0, r)
end

-- a rounded rectangle: used like a texture (points, shown, colour through UI.SetTexColor)
local Round = {}
Round.__index = Round

function Round:Layout()
    local b, s = self.base, self.set
    local r = Fit(s, b:GetWidth(), b:GetHeight(), self.want)
    if r == self.r then return end
    self.r = r
    local tl, tr = s.TOPLEFT and r or 0, s.TOPRIGHT and r or 0
    local bl, br = s.BOTTOMLEFT and r or 0, s.BOTTOMRIGHT and r or 0
    local top, bottom = math.max(tl, tr), math.max(bl, br)
    for _, t in pairs(self.corners) do
        if r > 0 then t:SetSize(r, r) end
        self.vis[t] = r > 0
    end
    self.top:ClearAllPoints()
    self.top:SetPoint("TOPLEFT", b, "TOPLEFT", tl, 0)
    self.top:SetPoint("BOTTOMRIGHT", b, "TOPRIGHT", -tr, -top)
    self.vis[self.top] = top > 0
    self.bottom:ClearAllPoints()
    self.bottom:SetPoint("TOPLEFT", b, "BOTTOMLEFT", bl, bottom)
    self.bottom:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -br, 0)
    self.vis[self.bottom] = bottom > 0
    self.mid:ClearAllPoints()
    self.mid:SetPoint("TOPLEFT", b, "TOPLEFT", 0, -top)
    self.mid:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, bottom)
    self:SetShown(self.shown)
end

-- its place changed: laid out now, and again once the game has placed it
function Round:Relayout()
    self.r = nil
    self:Layout()
    C_Timer.After(0, function()
        self.r = nil
        self:Layout()
    end)
end

function Round:SetColor(color, alpha)
    local c = type(color) == "table" and color or C[color] or C.text
    alpha = UI.Alpha(alpha or 1)
    for _, t in ipairs(self.parts) do t:SetVertexColor(c[1], c[2], c[3], alpha) end
end
function Round:SetColorTexture(r, g, b, a) self:SetColor({ r, g, b }, a) end
function Round:SetVertexColor(r, g, b, a) self:SetColor({ r, g, b }, a) end
-- (never an explicit nil to the game: SetAllPoints(nil) is the whole screen, not the parent)
function Round:SetAllPoints(rel)
    self.base:SetAllPoints(rel or self.parent)
    self:Relayout()
end
function Round:SetPoint(...)
    self.base:SetPoint(...)
    self:Relayout()
end
function Round:ClearAllPoints() self.base:ClearAllPoints() end
function Round:SetSize(w, h)
    self.base:SetSize(w, h)
    self:Relayout()
end
function Round:SetWidth(w)
    self.base:SetWidth(w)
    self:Relayout()
end
function Round:SetHeight(h)
    self.base:SetHeight(h)
    self:Relayout()
end
function Round:GetWidth() return self.base:GetWidth() end
function Round:GetHeight() return self.base:GetHeight() end
function Round:SetShown(on)
    self.shown = on and true or false
    for _, t in ipairs(self.parts) do t:SetShown(self.shown and self.vis[t] ~= false) end
end
function Round:Show() self:SetShown(true) end
function Round:Hide() self:SetShown(false) end
function Round:IsShown() return self.shown end
function Round:IsVisible() return self.shown and self.base:IsVisible() end
function Round:SetAlpha(a)
    for _, t in ipairs(self.parts) do t:SetAlpha(a) end
end
function Round:SetDrawLayer(layer, sub)
    self.base:SetDrawLayer(layer, sub)
    for _, t in ipairs(self.parts) do t:SetDrawLayer(layer, sub) end
end

-- like UI.Tex, slightly rounded (radius: `radius`, else UI.RADIUS); square in the classic style or with "none"
function UI.RoundTex(parent, layer, color, alpha, sub, corners, radius)
    local set = SETS[corners or "all"]
    if not (UI.Rounded() and set) then return UI.Tex(parent, layer, color, alpha, sub) end
    UI.drawn = true
    local o = setmetatable({ isRound = true, parent = parent, set = set, want = radius, parts = {}, corners = {},
        vis = {}, shown = true }, Round)
    layer = layer or "ARTWORK"
    -- the rectangle itself: where the pieces go (never drawn)
    o.base = parent:CreateTexture(nil, layer, nil, sub)
    o.base:SetColorTexture(0, 0, 0, 0)
    local function Piece(file)
        local t = parent:CreateTexture(nil, layer, nil, sub)
        t:SetTexture(file)
        o.parts[#o.parts + 1] = t
        return t
    end
    for _, key in ipairs(CORNERS) do
        if set[key] then
            local t = Piece(DISC)
            t:SetTexCoord(unpack(QUARTER[key]))
            t:SetPoint(key, o.base, key)
            o.corners[key] = t
        end
    end
    o.top, o.bottom, o.mid = Piece(WHITE), Piece(WHITE), Piece(WHITE)
    o:SetColor(color or "bg1", alpha)
    -- the frame it fills changes size: the radius follows
    if parent.HookScript then parent:HookScript("OnSizeChanged", function() o:Layout() end) end
    return o
end

-- a small round dot (a status light)
function UI.Dot(parent, size, color, alpha, layer)
    local t = parent:CreateTexture(nil, layer or "ARTWORK")
    t:SetTexture(DISC)
    t:SetSize(size or 7, size or 7)
    t.tinted = true
    UI.SetTexColor(t, color or "dim", alpha)
    return t
end

-- vertical or horizontal fade from (color, a1) to (color, a2)
function UI.Gradient(tex, orientation, color, a1, a2, color2)
    local c1 = type(color) == "table" and color or C[color]
    local c2 = color2 and (type(color2) == "table" and color2 or C[color2]) or c1
    tex:SetColorTexture(1, 1, 1, 1)
    if CreateColor and tex.SetGradient then
        local ok = pcall(tex.SetGradient, tex, orientation, CreateColor(c1[1], c1[2], c1[3], a1),
            CreateColor(c2[1], c2[2], c2[3], a2))
        if ok then return end
    end
    if tex.SetGradientAlpha then
        local ok = pcall(tex.SetGradientAlpha, tex, orientation, c1[1], c1[2], c1[3], a1, c2[1], c2[2], c2[3], a2)
        if ok then return end
    end
    tex:SetColorTexture(c1[1], c1[2], c1[3], (a1 + a2) / 2)
end

function UI.Fill(frame, color, alpha, corners, radius)
    local t = UI.RoundTex(frame, "BACKGROUND", color, alpha, -8, corners, radius)
    t:SetAllPoints()
    frame.bg = t
    return t
end

-- 1px border, slightly rounded (see UI.RoundTex; "none": square)
function UI.Border(frame, color, alpha, corners, radius)
    local set = SETS[corners or "all"]
    if UI.Rounded() and set then
        local lines, rings, all = {}, {}, {}
        for i = 1, 4 do
            lines[i] = frame:CreateTexture(nil, "BORDER")
            lines[i]:SetTexture(WHITE)
            UI.Thin(lines[i], i <= 2 and "h" or "w")
            all[#all + 1] = lines[i]
        end
        for _, key in ipairs(CORNERS) do
            if set[key] then
                rings[key] = frame:CreateTexture(nil, "BORDER")
                all[#all + 1] = rings[key]
            end
        end
        local lastR
        local function Layout()
            local r = Fit(set, frame:GetWidth(), frame:GetHeight(), radius)
            if r == lastR then return end
            lastR = r
            local tl, tr = set.TOPLEFT and r or 0, set.TOPRIGHT and r or 0
            local bl, br = set.BOTTOMLEFT and r or 0, set.BOTTOMRIGHT and r or 0
            local top, bottom, left, right = lines[1], lines[2], lines[3], lines[4]
            top:ClearAllPoints(); top:SetPoint("TOPLEFT", tl, 0); top:SetPoint("TOPRIGHT", -tr, 0)
            bottom:ClearAllPoints(); bottom:SetPoint("BOTTOMLEFT", bl, 0); bottom:SetPoint("BOTTOMRIGHT", -br, 0)
            left:ClearAllPoints(); left:SetPoint("TOPLEFT", 0, -tl); left:SetPoint("BOTTOMLEFT", 0, bl)
            right:ClearAllPoints(); right:SetPoint("TOPRIGHT", 0, -tr); right:SetPoint("BOTTOMRIGHT", 0, br)
            for key, t in pairs(rings) do
                t:SetTexture(Ring(r))
                t:SetTexCoord(unpack(QUARTER[key]))
                t:ClearAllPoints()
                t:SetPoint(key)
                if r > 0 then t:SetSize(r, r) end
                t:SetShown(r > 0)
            end
        end
        frame.border = all
        function frame:SetBorderColor(c, a)
            local cc = type(c) == "table" and c or C[c] or C.line
            a = UI.Alpha(a or 1)
            for _, t in ipairs(all) do t:SetVertexColor(cc[1], cc[2], cc[3], a) end
        end
        frame:SetBorderColor(color or "line", alpha or 1)
        Layout()
        if frame.HookScript then frame:HookScript("OnSizeChanged", Layout) end
        C_Timer.After(0, function()
            lastR = nil
            Layout()
        end)
        return all
    end
    local b = {}
    for i = 1, 4 do b[i] = UI.Tex(frame, "BORDER", color or "line", alpha or 1) end
    b[1]:SetPoint("TOPLEFT"); b[1]:SetPoint("TOPRIGHT")
    b[2]:SetPoint("BOTTOMLEFT"); b[2]:SetPoint("BOTTOMRIGHT")
    b[3]:SetPoint("TOPLEFT"); b[3]:SetPoint("BOTTOMLEFT")
    b[4]:SetPoint("TOPRIGHT"); b[4]:SetPoint("BOTTOMRIGHT")
    for i = 1, 4 do UI.Thin(b[i], i <= 2 and "h" or "w") end
    frame.border = b
    function frame:SetBorderColor(c, a)
        for i = 1, 4 do UI.SetTexColor(b[i], c, a) end
    end
    return b
end

-- the edge of the game's tooltips, for the classic style
local CLASSIC_EDGE = { edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 } }

-- frame with the classic style's edge; false when the style or the client doesn't do it
function UI.ClassicEdge(f, color, edge)
    if UI.theme ~= "classic" or not f.SetBackdrop then return false end
    f:SetBackdrop(edge or CLASSIC_EDGE)
    local c = type(color) == "table" and color or C[color or "line"]
    f:SetBackdropBorderColor(c[1], c[2], c[3], 1)
    function f:SetBorderColor(col, a)
        local cc = type(col) == "table" and col or C[col] or C.line
        self:SetBackdropBorderColor(cc[1], cc[2], cc[3], a or 1)
    end
    return true
end

-- a template that can carry the classic style's edge
function UI.EdgeTemplate()
    return (UI.theme == "classic" and BackdropTemplateMixin) and "BackdropTemplate" or nil
end

-- a filled frame with a border (border false: none), slightly rounded
function UI.Panel(parent, color, border)
    local f = CreateFrame("Frame", nil, parent, border ~= false and UI.EdgeTemplate() or nil)
    UI.Fill(f, color or "bg1")
    if border ~= false then
        if UI.ClassicEdge(f, border or "line") then
            -- the fill inside the edge
            f.bg:ClearAllPoints()
            f.bg:SetPoint("TOPLEFT", 3, -3)
            f.bg:SetPoint("BOTTOMRIGHT", -3, 3)
        else
            UI.Border(f, border or "line")
        end
    end
    return f
end

-- horizontal / vertical 1px line
function UI.HLine(parent, color, alpha)
    return UI.Thin(UI.Tex(parent, "BORDER", color or "line", alpha or 1), "h")
end

function UI.VLine(parent, color, alpha)
    return UI.Thin(UI.Tex(parent, "BORDER", color or "line", alpha or 1), "w")
end

function UI.Text(parent, size, color, justify, layer)
    UI.drawn = true
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    UI.SetFont(fs, size or 12)
    local c = type(color) == "table" and color or C[color or "text"]
    fs:SetTextColor(c[1], c[2], c[3], 1)
    fs:SetJustifyH(justify or "LEFT")
    fs:SetJustifyV("MIDDLE")
    fs:SetShadowColor(0, 0, 0, 0.6)
    -- a dark shadow only reads well on a dark background
    if UI.theme == "light" then fs:SetShadowOffset(0, 0) else fs:SetShadowOffset(1, -1) end
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

function UI.SetTextColor(fs, color)
    local c = type(color) == "table" and color or C[color] or C.text
    fs:SetTextColor(c[1], c[2], c[3], 1)
end

-- item icon with a thin dark frame and the inner 8% of the art (the game's icons have a border baked in)
function UI.Icon(parent, size)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size, size)
    local bg = UI.Tex(f, "BACKGROUND", "black", 0.6)
    bg:SetAllPoints()
    f.tex = f:CreateTexture(nil, "ARTWORK")
    f.tex:SetPoint("TOPLEFT", 1, -1)
    f.tex:SetPoint("BOTTOMRIGHT", -1, 1)
    f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    function f:SetItem(itemID)
        local _, _, icon = FT.Item(itemID)
        self.tex:SetTexture(icon or 134400)
    end
    function f:SetIcon(icon)
        self.tex:SetTexture(icon or 134400)
    end
    return f
end

-- a line between two points of a frame (CreateLine where the client has it, else a dotted trail)
function UI.NewLine(parent, layer)
    if parent.CreateLine then
        local l = parent:CreateLine(nil, layer or "ARTWORK")
        l.isLine = true
        l.owner = parent
        return l
    end
    return { parent = parent, dots = {}, layer = layer, isLine = false }
end

function UI.PlaceLine(l, x1, y1, x2, y2, thickness, color, alpha)
    local c = type(color) == "table" and color or C[color] or C.text
    if l.isLine then
        l:SetStartPoint("BOTTOMLEFT", l.owner, x1, y1)
        l:SetEndPoint("BOTTOMLEFT", l.owner, x2, y2)
        l:SetThickness(thickness or 1)
        l:SetColorTexture(c[1], c[2], c[3], alpha or 1)
        l:Show()
        return
    end
    local dx, dy = x2 - x1, y2 - y1
    local len = math.sqrt(dx * dx + dy * dy)
    local n = math.max(1, math.floor(len / 2))
    for i = 1, n do
        local d = l.dots[i]
        if not d then
            d = l.parent:CreateTexture(nil, l.layer or "ARTWORK")
            l.dots[i] = d
        end
        d:SetColorTexture(c[1], c[2], c[3], alpha or 1)
        d:SetSize(thickness or 1, thickness or 1)
        d:ClearAllPoints()
        d:SetPoint("CENTER", l.parent, "BOTTOMLEFT", x1 + dx * i / n, y1 + dy * i / n)
        d:Show()
    end
    for i = n + 1, #l.dots do l.dots[i]:Hide() end
end

function UI.HideLine(l)
    if l.isLine then
        l:Hide()
    else
        for _, d in ipairs(l.dots) do d:Hide() end
    end
end

-- a small chevron of two lines ("down", "up", "right", "left")
function UI.Chevron(parent, size, color)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size or 8, size or 8)
    f.a, f.b = UI.NewLine(f, "OVERLAY"), UI.NewLine(f, "OVERLAY")
    function f:SetDir(dir, c)
        local s = self:GetWidth()
        local h = s / 2
        c = c or color or "muted"
        if dir == "up" then
            UI.PlaceLine(self.a, 0, h * 0.5, h, h * 1.5, 1.5, c)
            UI.PlaceLine(self.b, h, h * 1.5, s, h * 0.5, 1.5, c)
        elseif dir == "right" then
            UI.PlaceLine(self.a, h * 0.5, s, h * 1.5, h, 1.5, c)
            UI.PlaceLine(self.b, h * 1.5, h, h * 0.5, 0, 1.5, c)
        elseif dir == "left" then
            UI.PlaceLine(self.a, h * 1.5, s, h * 0.5, h, 1.5, c)
            UI.PlaceLine(self.b, h * 0.5, h, h * 1.5, 0, 1.5, c)
        else
            UI.PlaceLine(self.a, 0, h * 1.5, h, h * 0.5, 1.5, c)
            UI.PlaceLine(self.b, h, h * 0.5, s, h * 1.5, 1.5, c)
        end
    end
    f:SetDir("down")
    return f
end

-- a gear drawn with lines (Settings), in the style's colours: a ring and eight teeth
function UI.Gear(parent, size, color)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size, size)
    f.lines = {}
    function f:SetColor(c, alpha)
        local s = self:GetWidth()
        local cx, cy = s / 2, s / 2
        local ring, tip = s * 0.27, s * 0.47
        local i = 0
        local function Line(x1, y1, x2, y2, w)
            i = i + 1
            local l = self.lines[i]
            if not l then
                l = UI.NewLine(self, "OVERLAY")
                self.lines[i] = l
            end
            UI.PlaceLine(l, x1, y1, x2, y2, w, c, alpha or 1)
        end
        local n = 18
        for k = 0, n - 1 do
            local a1, a2 = k / n * 2 * math.pi, (k + 1) / n * 2 * math.pi
            Line(cx + ring * math.cos(a1), cy + ring * math.sin(a1), cx + ring * math.cos(a2), cy + ring * math.sin(a2), s * 0.13)
        end
        for k = 0, 7 do
            local a = (k + 0.5) / 8 * 2 * math.pi
            Line(cx + ring * math.cos(a), cy + ring * math.sin(a), cx + tip * math.cos(a), cy + tip * math.sin(a), s * 0.17)
        end
    end
    f:SetColor(color or "muted")
    return f
end

-- pool of textures / font strings / lines that a widget redraws often
function UI.Pool(owner, make)
    local pool = { items = {}, used = 0 }
    function pool:Get()
        self.used = self.used + 1
        local it = self.items[self.used]
        if not it then
            it = make(owner)
            self.items[self.used] = it
        end
        return it
    end
    function pool:Reset()
        self.used = 0
    end
    function pool:HideRest()
        for i = self.used + 1, #self.items do
            local it = self.items[i]
            if it.isLine == false then UI.HideLine(it) else it:Hide() end
        end
    end
    return pool
end

---------------------------------------------------------------------------
-- The holidays' styles hang a garland over each window (UI/Festive.lua; these stand in for it in the other styles, and
-- until the game is started again after the update that brought that file)
---------------------------------------------------------------------------
-- what stands above a window: all of it, and its ledge alone
function UI.CorniceRoom() return 0, 0 end
-- the cornice of a window (nil: none)
function UI.Cornice() return nil end
-- what a picture wears (nil: nothing)
function UI.Hat() return nil end
