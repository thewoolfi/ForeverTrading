-- ForeverTrading: buttons at the bank (Sources/Bank.lua does it; Settings > General). Out of your bags into the bank what it already
-- has some of; and by the signals (issue #9, kernelplv; off until switched on): everything in your bags that says HOLD into the
-- bank, everything in the bank that says SELL into your bags.
-- In the game's bank window they stand in the free row beside its search box; with Bagnon's in its place, on the upper edge of that;
-- with another addon's, on the screen by themselves. Dragged, they stay where they were put; a right click brings them back. The
-- game's window stays as it is: a frame of ours on it, nothing written into it.
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local Bar = {}
FT.BankBar = Bar

local W, H, GAP = 118, 22, 4 -- a button as wide as W where there is room
local ROW = 244  -- in the game's window: from its portrait to its search box
local SHOWN = 12 -- items named in the tooltip
local bar        -- .put, .same (into the bank), .take (out of it), .buttons (from the left), .back (its own ground, away from the game's window)

-- what a button does in words: L is asked when it is shown. alone: its label when no other is there
local WORDS = {
    same = {
        label = "Similar: %d", idle = "Similar", alone = "Similar to the bank: %d",
        title = "Into the bank: all it already has", why = "The bank has some of these already; their signal and price don't matter here.",
        none = "Nothing in your bags is in the bank too.", unpriced = true,
        stays = "Stays in your bags: the ammunition you shoot, soul shards, quest items, what you brought to sell at the other auction house, what you took off to post again.",
    },
    ["in"] = {
        label = "To the bank: %d", idle = "To the bank",
        title = "Into the bank: all that says HOLD", why = "Its price is low now: better wait with it.",
        none = "Nothing in your bags says HOLD.",
        stays = "Stays in your bags: bound items, items you never sell, what you brought to sell at the other auction house, what you took off to post again.",
    },
    out = {
        label = "To the bags: %d", idle = "To the bags",
        title = "Out of the bank: all that says SELL", why = "Its price is high now: time to sell it.",
        none = "Nothing in the bank says SELL.",
        stays = "Stays in the bank: bound items and items you never sell.",
    },
}

---------------------------------------------------------------------------
-- The tooltip: what will be moved, before you click
---------------------------------------------------------------------------
local function Tip(b)
    local w = WORDS[b.way]
    GameTooltip:SetOwner(b, "ANCHOR_BOTTOMRIGHT", 0, -4)
    GameTooltip:AddLine(L[w.title], 1, 1, 1)
    local list = FT.Bank.List(b.way)
    local items = FT.Bank.ByItem(list)
    if #items == 0 then
        GameTooltip:AddLine(L[w.none], 0.75, 0.78, 0.82, true)
    else
        GameTooltip:AddLine(L[w.why], 0.75, 0.78, 0.82, true)
        GameTooltip:AddLine(" ")
        for i = 1, math.min(#items, SHOWN) do
            local x = items[i]
            local _, _, icon = FT.Item(x.key)
            GameTooltip:AddDoubleLine((icon and "|T" .. icon .. ":14:14:0:0:64:64:5:59:5:59|t " or "") .. FT.ItemText(x.key, 40),
                "x" .. FT.Num(x.count), 1, 1, 1, 0.92, 0.93, 0.94)
        end
        if #items > SHOWN then GameTooltip:AddLine(string.format(L["and %d more"], #items - SHOWN), 0.75, 0.78, 0.82) end
        local free = FT.Bank.Free(b.way)
        if free < #list then
            GameTooltip:AddLine(string.format(L["Free slots there: %d - not all of it may fit."], free), 0.95, 0.75, 0.3, true)
        end
    end
    GameTooltip:AddLine(" ")
    local at = w.unpriced and 0 or FT.Hist.MarketTime()
    if at > 0 and time() - at > 86400 then
        GameTooltip:AddLine(string.format(L["The prices are old (%s): scan the auction house, the signals may have changed."], FT.Ago(at)), 0.95, 0.75, 0.3, true)
    elseif at > 0 then
        GameTooltip:AddLine(string.format(L["Prices: %s"], FT.Ago(at)), 0.6, 0.62, 0.66)
    end
    GameTooltip:AddLine(L[w.stays], 0.6, 0.62, 0.66, true)
    GameTooltip:AddLine(L["Drag: move the buttons. Right click: back to their place."], 0.6, 0.62, 0.66, true)
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- The buttons
---------------------------------------------------------------------------
-- the badge's sign of the signal (UI/Extras.lua): a pause - hold, a gold coin - sell; two squares alike - the same things
local function Sign(b)
    local f = CreateFrame("Frame", nil, b)
    f:SetSize(12, 12)
    if b.way == "same" then
        for i, q in ipairs({ { 4, 0, 8, "blue", 0.55 }, { 0, -3, 9, "bg2", 1 }, { 0, -4, 8, "blue", 1 } }) do
            local t = UI.Tex(f, "ARTWORK", q[4], q[5], i)
            t:SetPoint("TOPLEFT", q[1], q[2])
            t:SetSize(q[3], q[3])
        end
    elseif b.way == "in" then
        local c = FT.BagMarks.PAUSE.bar
        for _, x in ipairs({ 2, 7 }) do
            local t = f:CreateTexture(nil, "ARTWORK")
            t:SetColorTexture(c[1], c[2], c[3], 1)
            t:SetPoint("TOPLEFT", x, -1)
            t:SetSize(3, 10)
        end
    else
        local t = f:CreateTexture(nil, "ARTWORK")
        t:SetTexture(FT.BagMarks.ICON.SELL)
        t:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        t:SetAllPoints()
    end
    return f
end

local function NewButton(way)
    local b = UI.Button(bar, "", W, H, "default")
    b.way = way
    b.sign = Sign(b)
    -- (the letters stay where they are when pressed: the sign stands beside them)
    b:SetScript("OnMouseDown", nil)
    b:SetScript("OnMouseUp", nil)
    b.label:ClearAllPoints()
    b.label:SetPoint("CENTER", 9, 0)
    b.sign:SetPoint("RIGHT", b.label, "LEFT", -5, 0)
    b:SetScript("OnClick", function(self, button)
        if button == "RightButton" then return Bar.Home() end
        if self.disabled or bar.dropped and GetTime() - bar.dropped < 0.2 then return end -- (let go of after a drag: no click)
        local busy = FT.Bank.Busy()
        if busy then
            if busy.way == self.way then FT.Bank.Stop() end
            return
        end
        FT.Bank.Start(self.way)
    end)
    b:HookScript("OnEnter", Tip)
    b:HookScript("OnLeave", function() GameTooltip:Hide() end)
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function() Bar.Grab() end)
    b:SetScript("OnDragStop", function() Bar.Drop() end)
    return b
end

local function Build()
    UI.ResolveFont()
    bar = CreateFrame("Frame", "ForeverTradingBankBar", UIParent)
    bar:SetSize(W, H)
    bar:SetMovable(true)
    bar:SetClampedToScreen(true)
    bar.back = UI.Panel(bar, "bg1", "line")
    bar.back:SetPoint("TOPLEFT", -6, 6)
    bar.back:SetPoint("BOTTOMRIGHT", 6, -6)
    bar.put, bar.take, bar.same = NewButton("in"), NewButton("out"), NewButton("same")
    bar.buttons = { bar.put, bar.take, bar.same }
    bar.back:SetFrameLevel(bar:GetFrameLevel())
end

-- the buttons switched on side by side, each as wide as its words need with a two-figure number (so they keep their places while the
-- numbers change); too much for the row: less room round the words, then smaller letters, the same in all. room: how wide at most
local function Arrange(room)
    local shown = {}
    for _, b in ipairs(bar.buttons) do
        local on = FT.Bank.On(b.way)
        b:SetShown(on)
        if on then shown[#shown + 1] = b end
    end
    local gaps, less, total = GAP * (#shown - 1), 0, nil
    repeat
        for _, pad in ipairs({ 31, 22 }) do -- (the sign, what is between it and the words, the edges)
            total = gaps
            for _, b in ipairs(shown) do
                local w = WORDS[b.way]
                b.words = #shown == 1 and w.alone or w.label
                b.label:SetText(string.format(L[b.words], 88))
                UI.Smaller(b.label, less)
                b.need, b.pad = math.ceil(UI.WidthOf(b.label)) + pad, pad
                total = total + b.need
            end
            if total <= room then break end
        end
        less = less + 1
    until total <= room or less > 8
    bar.less = less - 1
    -- room left over: up to W each
    local spare, x = math.max(0, math.floor((room - total) / #shown)), 0
    for _, b in ipairs(shown) do
        local w = math.max(b.need, math.min(W, b.need + spare))
        b:ClearAllPoints()
        b:SetPoint("LEFT", x, 0)
        b:SetWidth(w)
        b.label:ClearAllPoints()
        b.label:SetPoint("CENTER", b.pad > 22 and 9 or 8, 0)
        b.sign:SetPoint("RIGHT", b.label, "LEFT", b.pad > 22 and -5 or -4, 0)
        x = x + w + GAP
    end
    bar:SetWidth(x - GAP)
end
-- a label: in the letters of the others, smaller when it is longer than usual
local function Say(b, text)
    b.label:SetText(text)
    local less = bar.less
    repeat
        UI.Smaller(b.label, less)
        less = less + 1
    until UI.WidthOf(b.label) <= b:GetWidth() - b.pad or less > 8
end

---------------------------------------------------------------------------
-- Where they stand
---------------------------------------------------------------------------
-- the game's bank window, when it is really on the screen (another addon may keep it open out of sight)
local function GameBank()
    local f = BankFrame
    if not (type(f) == "table" and f.IsVisible and f:IsVisible() and f:GetEffectiveAlpha() > 0.1) then return nil end
    local left, right, top, s = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetEffectiveScale() / UIParent:GetEffectiveScale()
    if not (left and right and top) or right * s < 40 or left * s > UIParent:GetWidth() - 40 or top * s < 40 then return nil end
    return f
end

-- Bagnon's bank window, or Bagnonium's
local function TheirBank()
    for _, name in ipairs({ "Bagnon", "Bagnonium" }) do
        local addon = _G[name]
        local frames = type(addon) == "table" and addon.Frames
        local ok, f = pcall(function() return frames and frames:Get("bank") end)
        if ok and type(f) == "table" and f.IsVisible and f:IsVisible() then return f end -- (not made yet: a table that is no frame)
    end
end

local function Place()
    if bar.moving then return end
    local own = FT.db.bankBar -- { x, y }: where they were dragged, their middle from the middle of the screen
    local bank = not own and GameBank() or nil
    local theirs = not (own or bank) and TheirBank() or nil
    Arrange(bank and ROW or 3 * W + 2 * GAP)
    bar:ClearAllPoints()
    if bank then
        bar:SetParent(bank)
        bar:SetFrameLevel(bank:GetFrameLevel() + 50)
        local box = BankItemSearchBox
        if type(box) == "table" and box.IsVisible and box:IsVisible() then
            bar:SetPoint("RIGHT", box, "LEFT", -8, 0)
        else
            bar:SetPoint("TOPLEFT", bank, "TOPLEFT", 62, -31)
        end
    elseif theirs then
        bar:SetParent(theirs)
        bar:SetFrameStrata(theirs:GetFrameStrata())
        bar:SetFrameLevel(theirs:GetFrameLevel() + 50)
        bar:SetPoint("BOTTOMLEFT", theirs, "TOPLEFT", 10, 8)
    else
        bar:SetParent(UIParent)
        bar:SetFrameStrata("HIGH")
        bar:SetPoint("CENTER", UIParent, "CENTER", own and own.x or 0, own and own.y or 260)
    end
    bar.back:SetShown(not bank)
    UI.Settle(bar)
end

local Words
function Bar.Grab()
    if not bar then return end
    GameTooltip:Hide()
    bar.moving = true
    bar:StartMoving()
end
function Bar.Drop()
    if not (bar and bar.moving) then return end
    bar:StopMovingOrSizing()
    bar.moving, bar.dropped = nil, GetTime()
    local x, y = bar:GetCenter()
    local s = bar:GetEffectiveScale() / UIParent:GetEffectiveScale()
    if x then FT.db.bankBar = { x = x * s - UIParent:GetWidth() / 2, y = y * s - UIParent:GetHeight() / 2 } end
    Place()
    Words()
end
-- back to their place
function Bar.Home()
    FT.db.bankBar = nil
    if not bar then return end
    Place()
    Words()
end

---------------------------------------------------------------------------
-- What they say
---------------------------------------------------------------------------
Words = function()
    local busy = FT.Bank.Busy()
    for _, b in ipairs(bar.buttons) do
        if b:IsShown() then
            if busy then
                Say(b, busy.way == b.way and string.format(L["Stop %d/%d"], busy.done, busy.all) or L[WORDS[b.way].idle])
                b:SetActive(busy.way == b.way)
                b:SetUsable(busy.way == b.way)
            else
                local n = #FT.Bank.List(b.way)
                Say(b, string.format(L[b.words], n))
                b:SetActive(false)
                b:SetUsable(n > 0)
            end
            b.sign:SetAlpha(b.disabled and 0.4 or 1)
            if GameTooltip:IsOwned(b) then Tip(b) end
        end
    end
end

function Bar.Refresh()
    if not (FT.Bank.On() and FT.Bank.Here()) then
        if bar then bar:Hide() end
        return
    end
    if not bar then Build() end
    bar:Show()
    Place()
    Words()
end

local function Later() if FT.Bank.On() then FT.Debounce("bankBar", 0.2, Bar.Refresh) end end
FT.On("FT_BANK", Bar.Refresh)
-- the bank opened: its window comes a moment after that, the game's or another addon's; what is in it may come later still
FT.On("BANKFRAME_OPENED", function()
    if not FT.Bank.On() then return end
    for _, s in ipairs({ 0.05, 0.3, 1 }) do C_Timer.After(s, Bar.Refresh) end
end)
FT.On("BAG_UPDATE_DELAYED", function() if FT.Bank.Here() then Later() end end)
-- the signals follow the prices, the names, what you never sell and what you carry over
for _, event in ipairs({ "FT_PRICES_CHANGED", "FT_ITEMS_LOADED", "FT_HIDDEN_CHANGED", "FT_CARRY_CHANGED", "FT_JOURNAL_CHANGED", "FT_HOUSE_USE" }) do
    FT.On(event, function() if FT.Bank.Here() then Later() end end)
end
FT.On("FT_SETTINGS_CHANGED", Bar.Refresh)
