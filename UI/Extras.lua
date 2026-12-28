-- ForeverTrading: minimap button, the button on the auction house, item tooltip lines, alert toasts.
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local ICON = "Interface\\Icons\\INV_Misc_Coin_02"

---------------------------------------------------------------------------
-- Minimap button (and a launcher for broker bars when one is loaded)
---------------------------------------------------------------------------
local mb

local function PlaceMinimap()
    local a = math.rad(FT.S.minimapAngle or 205)
    local r = (Minimap:GetWidth() or 140) / 2 + 8
    mb:ClearAllPoints()
    mb:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

local function MinimapTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("|cfff0b90bForever|r|cffeaecefTrading|r")
    local last = FT.Hist.LastScan()
    GameTooltip:AddLine(L["Scan"] .. ": " .. (last and FT.Ago(last) or L["never"]), 0.6, 0.64, 0.7)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L["Click: open / close"], 0.8, 0.8, 0.8)
    GameTooltip:AddLine(L["Right-click: signals"], 0.8, 0.8, 0.8)
    GameTooltip:AddLine(L["Drag: move"], 0.8, 0.8, 0.8)
    GameTooltip:Show()
end

local function BuildMinimap()
    mb = CreateFrame("Button", "ForeverTradingMinimapButton", Minimap)
    mb:SetSize(31, 31)
    mb:SetFrameStrata("MEDIUM")
    mb:SetFrameLevel(8)
    mb:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    mb:RegisterForDrag("LeftButton")
    mb:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local bg = mb:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(22, 22)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetPoint("CENTER")
    local icon = mb:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetTexture(ICON)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetPoint("CENTER")
    local border = mb:CreateTexture(nil, "OVERLAY")
    border:SetSize(52, 52)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")
    mb:SetScript("OnClick", function(_, button)
        if button == "RightButton" then FT.Show("signals") else FT.Toggle() end
    end)
    mb:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local px, py = GetCursorPosition()
            local s = Minimap:GetEffectiveScale()
            FT.S.minimapAngle = math.deg(math.atan2(py / s - my, px / s - mx))
            PlaceMinimap()
        end)
    end)
    mb:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    mb:SetScript("OnEnter", MinimapTooltip)
    mb:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

function FT.UpdateMinimap()
    if not FT.S.minimap then
        if mb then mb:Hide() end
        return
    end
    if not mb then BuildMinimap() end
    PlaceMinimap()
    mb:Show()
end

local function MakeBroker()
    local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
    if not (ldb and ldb.NewDataObject) then return end
    ldb:NewDataObject("ForeverTrading", {
        type = "launcher", label = "ForeverTrading", text = "ForeverTrading", icon = ICON,
        OnClick = function(_, button)
            if button == "RightButton" then FT.Show("signals") else FT.Toggle() end
        end,
        OnTooltipShow = function(tt)
            if not (tt and tt.AddLine) then return end
            tt:AddLine("ForeverTrading")
            local last = FT.Hist.LastScan()
            tt:AddLine(L["Scan"] .. ": " .. (last and FT.Ago(last) or L["never"]), 0.6, 0.64, 0.7)
        end,
    })
end

---------------------------------------------------------------------------
-- Auction house: a button that opens ForeverTrading right next to it
---------------------------------------------------------------------------
local ahButton
local docked = false

local function AHFrame()
    return AuctionFrame or AuctionHouseFrame
end

local function Dock()
    if FT.WindowMaximized() then return end
    local win = FT.Window()
    local ah = AHFrame()
    if not (win and ah and ah:IsShown()) then return end
    local scale = win:GetEffectiveScale()
    local right = (ah:GetRight() or 0) * ah:GetEffectiveScale()
    local room = GetScreenWidth() * UIParent:GetEffectiveScale() - right
    if room >= win:GetWidth() * scale then
        win:ClearAllPoints()
        win:SetPoint("TOPLEFT", ah, "TOPRIGHT", 6, -2)
        UI.Settle(win)
        docked = true
    end
end

local function ToggleFromAH()
    if FT.IsShown() then
        FT.Window():Hide()
    else
        FT.Show("market")
        if FT.S.dockAH then Dock() end
    end
end

local function TipAH(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("|cfff0b90bForever|r|cffeaecefTrading|r")
    GameTooltip:AddLine(L["Charts, order books, craft profit and signals"], 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
end

-- the text of the button (with how far a scan got): short - "FT" - for the row of tabs has room for few (other addons'
-- tabs too) and a long name overran its own tab; the whole name is in its tooltip
local function AHLabel()
    local frac = FT.Scanner.Running() and FT.Scanner.Progress()
    return frac and string.format("FT %d%%", math.floor(frac * 100)) or "FT"
end

-- The row of tabs under the game's auction house window: its own (its Tabs list) and other addons' - each in a frame
-- of its own on the window with a Tabs list (the game's tab template fills its parent's Tabs): ForeverNet's, the
-- LibAHTab library's (TradeSkillMaster's, Auctionator's). Shown ones, ours left out. No tab of ours in the window's
-- own list: an addon's entry there taints the window (the game then blocks actions after it).
local function RowTabs(ah, mine)
    local out, seen = {}, {}
    local function Add(list)
        if type(list) ~= "table" then return end
        for _, t in ipairs(list) do
            if type(t) == "table" and t ~= mine and not seen[t] and t.IsShown and t:IsShown() then
                seen[t] = true
                out[#out + 1] = t
            end
        end
    end
    Add(ah.Tabs)
    local holder = mine and mine.GetParent and mine:GetParent()
    if ah.GetChildren then
        for _, child in ipairs({ ah:GetChildren() }) do
            if child ~= holder and type(child) == "table" and type(child.Tabs) == "table" then Add(child.Tabs) end
        end
    end
    return out
end

-- the tab of `row` (a set) a region hangs on - through the frames between (LibAHTab's tabs hang on a frame of its
-- own, anchored to the game's last tab); nil: none
local function AnchorTab(region, row)
    local r = region
    for _ = 1, 6 do
        if not (r and r.GetPoint) then return nil end
        local ok, _, rel = pcall(r.GetPoint, r, 1)
        if not ok or type(rel) ~= "table" then return nil end
        if row[rel] then return rel end
        r = rel
    end
    return nil
end

-- The tab ours goes after: the end of the row - from the game's last tab along the tabs hung one after another (where
-- several hang on one tab, the farthest end: by where they end on the screen, else by how many tabs); never through
-- ours (a tab hung after ours is no place for ours: no loop)
function FT.AHRowEnd(ah, mine)
    local tabs = RowTabs(ah, mine)
    local set = {}
    for _, t in ipairs(tabs) do set[t] = true end
    if mine then set[mine] = true end
    local after = {}
    for _, t in ipairs(tabs) do
        local to = AnchorTab(t, set)
        if to and to ~= t then
            after[to] = after[to] or {}
            table.insert(after[to], t)
        end
    end
    local start
    for i = #(ah.Tabs or {}), 1, -1 do
        local t = ah.Tabs[i]
        if type(t) == "table" and t ~= mine and t.IsShown and t:IsShown() then
            start = t
            break
        end
    end
    if not start then return nil end
    local ends, guard = {}, { [start] = true }
    local function Walk(t, depth)
        local went = false
        for _, n in ipairs(after[t] or {}) do
            if n ~= mine and not guard[n] and depth < 30 then
                guard[n], went = true, true
                Walk(n, depth + 1)
            end
        end
        if not went then ends[#ends + 1] = { tab = t, depth = depth } end
    end
    Walk(start, 0)
    local best, byScreen = nil, true
    for _, e in ipairs(ends) do
        local ok, right = pcall(e.tab.GetRight, e.tab)
        e.right = ok and type(right) == "number" and right or nil
        if not e.right then byScreen = false end
    end
    for _, e in ipairs(ends) do
        if not best or (byScreen and e.right > best.right) or (not byScreen and e.depth > best.depth) then best = e end
    end
    return best and best.tab or start
end

-- ours after the end of the row (looked at again and again while the window shows: other addons add theirs later)
local function PlaceAHTab(tab, ah)
    local last = FT.AHRowEnd(ah, tab)
    local ok, _, current = pcall(tab.GetPoint, tab, 1)
    if not ok then current = nil end
    if last then
        if current == last then return end
        tab:ClearAllPoints()
        if pcall(tab.SetPoint, tab, "TOPLEFT", last, "TOPRIGHT", 3, 0) then return end
    elseif current == ah then
        return
    end
    tab:ClearAllPoints()
    tab:SetPoint("TOPRIGHT", ah, "BOTTOMRIGHT", -4, 2)
end

-- The modern auction house: a tab at the end of its row of tabs, the game's look - in a frame of our own (its template
-- puts it in its parent's Tabs list), never in the window's own list
local function BuildAHTab(ah)
    local holder = CreateFrame("Frame", nil, ah)
    holder:SetAllPoints(ah)
    local ok, tab = pcall(CreateFrame, "Button", "ForeverTradingAHTab", holder, "AuctionHouseFrameTabTemplate")
    if not ok or not tab then return nil end
    tab:SetText(AHLabel())
    PlaceAHTab(tab, ah)
    tab.Place = function(self) PlaceAHTab(self, ah) end
    -- it opens our window; it never becomes the auction house's chosen tab
    tab:SetScript("OnClick", function(self)
        ToggleFromAH()
        if PanelTemplates_DeselectTab then PanelTemplates_DeselectTab(self) end
    end)
    tab:HookScript("OnEnter", TipAH)
    tab:HookScript("OnLeave", function() GameTooltip:Hide() end)
    if PanelTemplates_TabResize then PanelTemplates_TabResize(tab, 20, nil, 70) end
    if PanelTemplates_DeselectTab then PanelTemplates_DeselectTab(tab) end
    tab.SetLabel = function(self, text)
        self:SetText(text)
        if PanelTemplates_TabResize then PanelTemplates_TabResize(self, 20, nil, 70) end
    end
    tab.GetLabel = function(self) return self:GetText() end
    return tab
end

-- The classic auction house (or no tab template): our own button
local function BuildAHPlainButton(ah)
    local b = UI.Button(ah, AHLabel(), 10, 22, "default", ToggleFromAH)
    b.style = { bg = "bg0", bgA = 0.92, hover = "bg2", hoverA = 1, text = "accent", border = "line" }
    b:SetActive(false)
    b:FitText(24)
    b:SetFrameStrata("HIGH")
    if ah == AuctionFrame then
        b:SetPoint("TOPRIGHT", ah, "TOPRIGHT", -40, -13)
    else
        b:SetPoint("TOPRIGHT", ah, "BOTTOMRIGHT", -4, -2)
    end
    b:SetTip("ForeverTrading", L["Charts, order books, craft profit and signals"])
    local set = b.SetLabel
    b.SetLabel = function(self, text)
        set(self, text)
        self:FitText(24)
    end
    b.GetLabel = function(self) return self.label:GetText() end
    return b
end

local function BuildAHButton()
    local ah = AHFrame()
    if not ah or ahButton then return end
    if ah == AuctionHouseFrame then ahButton = BuildAHTab(ah) end
    ahButton = ahButton or BuildAHPlainButton(ah)
    -- while ForeverTrading scans, the button shows how far it got
    ahButton.ftElapsed = 0
    ahButton:HookScript("OnUpdate", function(self, elapsed)
        self.ftElapsed = self.ftElapsed + elapsed
        if self.ftElapsed < 0.3 then return end
        self.ftElapsed = 0
        local label = AHLabel()
        if self:GetLabel() ~= label then self:SetLabel(label) end
        -- at the end of the row of tabs (another addon's may have come)
        if self.Place then self:Place() end
    end)
end

FT.On("AUCTION_HOUSE_SHOW", function()
    -- a moment later: other addons add their tabs first (ours keeps after the end of the row anyway)
    C_Timer.After(0.4, function()
        if not FT.S.ahButton then
            if ahButton then ahButton:Hide() end
            return
        end
        BuildAHButton()
        if ahButton then ahButton:Show() end
    end)
end)

FT.On("AUCTION_HOUSE_CLOSED", function()
    if docked then
        docked = false
        local win = FT.Window()
        if win and win:IsShown() then
            win:Hide()
            FT.ResetWindow()
        end
    end
end)

---------------------------------------------------------------------------
-- Item tooltips
---------------------------------------------------------------------------
-- how old a price is, short; nothing under an hour
local function AgeShort(t)
    local d = t and (time() - t)
    if not d or d < 3600 then return nil end
    if d < 86400 then return string.format(L["%dh"], math.floor(d / 3600)) end
    return string.format(L["%dd"], math.floor(d / 86400))
end

-- one auction house's two prices: the lowest lot (its age when an hour old and more) and the median
local function HouseLine(p)
    local low
    if p.low then
        local age = AgeShort(p.t)
        low = FT.LotMoney(p.low) .. (age and FT.C("dim", " (" .. age .. ")") or "")
    else
        low = FT.C("dim", "—")
    end
    local med = p.median and FT.Money(p.median, "short") or FT.C("dim", "—")
    return string.format(L["lowest %s  ||  median %s"], low, med)
end

-- The price key of the item a tooltip shows (its link): gear by its version ("of the Monkey": Variants.lua), and whether
-- that version is known (seen on the auction house)
local function TipKey(itemID, link)
    if not (link and FT.Var and FT.Var.Equipment(itemID)) or FT.Var.Nameless(link) then return itemID, true end
    local key, known = FT.Var.FromLink(link)
    if not key or FT.Var.Base(key) ~= itemID then return itemID, true end
    return key, known
end

local TITLE = "|cfff0b90bForever|r|cffeaecefTrading|r"

local function AddLines(tt, itemID, link)
    if not (FT.S and FT.S.tooltip and itemID) then return end
    local ok, err = pcall(function()
        local key, known = TipKey(itemID, link)
        -- a version (or one not known yet): the item's own price after its own - that of any version, the cheapest
        local anyLine
        if (FT.Var and FT.Var.Is(key)) or not known then
            local p, _, _, _, gone = FT.Price(itemID)
            if p and not gone then anyLine = string.format(L["Any version: from %s"], FT.LotMoney(p)) end
        end
        if not known then
            tt:AddDoubleLine(TITLE, FT.C("dim", L["this version not seen yet"]))
            if anyLine then tt:AddLine(anyLine, 0.8, 0.82, 0.86) end
            return
        end
        local s = FT.An.Stats(key)
        local rs = FT.Craft.ByOutput(itemID)
        -- both auction houses, your faction's first: the lowest lot and the median of each
        local prices, any = {}, false
        for i, house in ipairs({ "faction", "neutral" }) do
            prices[i] = FT.Sales.Prices(house, key)
            if prices[i].low or prices[i].median then any = true end
        end
        if not s.price and not rs and not any then
            if anyLine then
                tt:AddDoubleLine(TITLE, FT.C("dim", L["no data"]))
                tt:AddLine(anyLine, 0.8, 0.82, 0.86)
            end
            return
        end
        local right = s.price and (FT.LotMoney(s.price) .. "  " .. FT.Pct(s.ch1)) or ""
        tt:AddDoubleLine(TITLE, right)
        if any then
            for i, house in ipairs({ "faction", "neutral" }) do
                local p = prices[i]
                tt:AddDoubleLine(FT.House.Name(house), (p.low or p.median) and HouseLine(p) or FT.C("dim", L["no data"]),
                    0.8, 0.82, 0.86, 0.85, 0.87, 0.9)
            end
        end
        local parts = {}
        if s.ch7 then parts[#parts + 1] = L["7d"] .. " " .. FT.Pct(s.ch7) end
        if s.rsi then parts[#parts + 1] = "RSI " .. string.format("%.0f", s.rsi) end
        local sig = FT.An.SellSignal(s, key)
        if sig ~= "NODATA" then
            parts[#parts + 1] = FT.C(FT.SIGNAL_COLORS[sig] or "muted", FT.SignalText(sig))
        end
        if #parts > 0 then tt:AddLine(table.concat(parts, FT.C("dim", "  ||  ")), 0.8, 0.82, 0.86) end
        if anyLine then tt:AddLine(anyLine, 0.8, 0.82, 0.86) end
        if rs and rs[1] then
            local e = FT.Craft.Eval(rs[1])
            if e.profit then
                tt:AddLine(string.format(L["Craft: costs %s, profit %s (%d%%)"], FT.Money(e.cost, "short"),
                    FT.C(e.profit >= 0 and "up" or "down", FT.Money(e.profit, "short")),
                    math.floor((e.margin or 0) * 100 + 0.5)), 0.8, 0.82, 0.86)
                -- counted at the fair price, today's being a jump: which price, and what today's would give
                if e.spike and e.sellUnit then
                    local line = e.rawProfit
                        and string.format(L["Counted at the fair price %s: today's %s is a jump (it would give %s)"],
                            FT.Money(e.sellUnit, "short"), FT.Money(e.rawUnit, "short"), FT.Money(e.rawProfit, "short"))
                        or string.format(L["Counted at the fair price %s: today's is a jump"], FT.Money(e.sellUnit, "short"))
                    tt:AddLine(FT.C("accent", line), 0.8, 0.82, 0.86, true)
                end
            end
        end
    end)
    if not ok then FT.Debug(err) end
    tt:Show()
end

---------------------------------------------------------------------------
-- Waylaid crates ("fill the crate with any one of these sets"): each set in the tooltip coloured by what it costs -
-- green the cheapest, orange up to a quarter dearer, red the rest, grey an item not recognised or without a price -
-- and its cost after it on the same line (the cheapest way to get them: auction house up its order book, vendor, or
-- your craft); the tooltip widened for that, up to Crates.MAX_WIDTH, and narrowed back once it is cleared or hidden.
-- The sets are read from the crate's own text, in the client's language: "- 8 железных балок" is 8 of the item
-- "Железная балка" - its words are matched without their endings, as Russian declines them; "- 20 pousses
-- d’églantine" is 20 of "Eglantine" (accents, small words and counting words left out, plurals of Romance tongues
-- undone); "- 20份寧神花" is 20 of "寧神花". A text worded unlike its item (a translation slip) is a grey line;
-- Crates.ALIAS ties such a text to its item.
---------------------------------------------------------------------------
local Crates = {}
FT.Crates = Crates
Crates.CLOSE = 1.25 -- orange: up to 25% dearer than the cheapest set
-- best: the game's bright green (an uncommon item's)
Crates.COLOR = { best = "1eff00", close = "f0a020", dear = "f6465d", unknown = "848e9c" }
Crates.MAX_WIDTH = 420 -- a set and its cost kept on one line: the tooltip widened up to this (wider: it wraps)
Crates.INSET = 24      -- the tooltip's margins round its text, both sides
-- a set's words as the crate writes them (folded as Crates.Words folds them: lower case, no accents, ё as е, the small
-- words of Crates.STOP left out; a word in front that only counts left out too) -> the itemID it means: the crate
-- texts worded unlike their items (the 30 crates of WoW Forever checked in Russian, English, German, French, Spanish,
-- Mexican Spanish, Portuguese, Korean and both Chinese; Italian not, Wowhead doesn't have it)
Crates.ALIAS = {
    ["земляной корень"] = 2449, ["земляных корня"] = 2449, ["земляных корней"] = 2449, -- Землекорень
    ["льняной ткани"] = 2589, ["льняная ткань"] = 2589,                                  -- Льняной материал
    ["шелка"] = 4306, ["шелк"] = 4306,                                                    -- Шелковый материал
    ["рунической ткани"] = 14047, ["руническая ткань"] = 14047,                          -- Рунная ткань
    ["горсть медных болтов"] = 4359, ["горсти медных болтов"] = 4359,                    -- Горсть медных винтов
    ["горстей медных болтов"] = 4359,
    ["bergsilbersalbei"] = 13465,                                                         -- Bergsilberweisling
    ["grands eclats irradiants"] = 11178, ["grand eclat irradiant"] = 11178,             -- Gros éclat irradiant
    ["chapeglace"] = 13467,                                                               -- Calot de glace
    ["armatures mithril"] = 10561, ["armature mithril"] = 10561,                         -- Caisse en mithril
    ["loto cardeno"] = 8831,                                                              -- Loto morado (es)
    ["pano tejido magico"] = 4338,                                                        -- Tela de paño mágico (es)
    ["activador inestable"] = 10560,                                                      -- Disparador inestable (es)
    ["trasto torio"] = 15994,                                                             -- Trastos wow de torio (es)
    ["brezoespinas"] = 2450, ["brezoespina"] = 2450,                                     -- Brezospina (mx)
    ["鬼魂菇"] = 8845, ["瘟疫之花"] = 13466, ["把螺栓"] = 4359,                           -- 幽靈菇, 瘟疫花, 一把螺栓
    ["小塊魔光裂片"] = 14343, ["大塊魔光裂片"] = 14344,                                   -- 小塊魔光碎片, 大塊...
}
-- the small words of a name, left out of the names and of the sets alike ("de mena de cobre", "Pó d'Alma", "Eine Hand
-- voll ..."): the crate and its item word them each its own way. Never a name's last word ("de Lã": lã)
Crates.STOP = {}
for w in ([[a an the of and de d del della di du des da do das dos en con y e et el il la le les l lo los las o os
    un una une um uma al au aux ein eine]]):gmatch("%S+") do Crates.STOP[w] = true end
-- stems that mean the same in item names (a Spanish crate's "menas de cobre" and "barras de cobre" are the items
-- "Mineral de cobre" and "Lingote de cobre" in Spain, "Mena de cobre" and "Barra de cobre" in Mexico)
Crates.SAME = { mena = "mineral", barra = "lingote" }
local BULLETS = { "- ", "-", "–", "—", "•", "·", "* " }
local TIMES = { "x", "×", "х" } -- 8 x Iron Strut; the last one is the Russian letter
-- Russian endings taken off a word, longest first (a stem keeps 3 letters at least)
local ENDINGS = {
    "ыми", "ими", "ого", "его", "ому", "ему", "ами", "ями",
    "ых", "их", "ый", "ий", "ой", "ая", "яя", "ое", "ее", "ые", "ие", "ую", "юю", "ым", "им",
    "ов", "ев", "ей", "ок", "ек", "ам", "ям", "ом", "ем", "ах", "ях",
    "а", "я", "ы", "и", "у", "ю", "о", "е", "ь", "й",
}

local function Letters(s)
    return #(s:gsub("[\128-\191]", ""))
end

-- which letters a word is written in: "ru" (Cyrillic: Russian, declined), "latin" (accents folded already), or "other"
-- (Chinese, Korean: no endings, and a Chinese name is a single word)
local function Script(word)
    local b = word:byte(1)
    if not b or b < 128 then return "latin" end
    if b == 208 or b == 209 then return "ru" end
    return "other"
end

function Crates.Stem(word)
    local script = Script(word)
    if script == "ru" then
        -- a reflexive participle (светящихся, светящийся): its -ся first, then its ending
        if word:sub(-4) == "ся" and Letters(word) >= 6 then word = word:sub(1, -5) end
        local n = Letters(word)
        for _, e in ipairs(ENDINGS) do
            if #word > #e and word:sub(-#e) == e and n - Letters(e) >= 3 then return word:sub(1, #word - #e) end
        end
    elseif script == "latin" then
        -- a plural's s (struts, flores, barres, raízes); the -e and -es left are a letter or two (Prefixed)
        if #word >= 4 and word:sub(-1) == "s" and word:sub(-2) ~= "ss" then return word:sub(1, -2) end
    end
    return word
end

-- Latin letters with marks as their plain letters (é - e, ñ - n, ß - ss, œ - oe), capitals too: French, Spanish,
-- Portuguese and German names written with and without them alike (Etoffe, étoffe)
local ACCENT = {}
do
    local plain = { "a", "a", "a", "a", "a", "a", "ae", "c", "e", "e", "e", "e", "i", "i", "i", "i",
        "d", "n", "o", "o", "o", "o", "o", " ", "o", "u", "u", "u", "u", "y", "th", "ss" }
    for i, p in ipairs(plain) do
        ACCENT["\195" .. string.char(0x7F + i)] = p -- À..ß (U+00C0..U+00DF)
        ACCENT["\195" .. string.char(0x9F + i)] = p -- à..ÿ (U+00E0..U+00FF)
    end
    ACCENT["\195\191"] = "y"
    ACCENT["\197\146"], ACCENT["\197\147"], ACCENT["\197\184"] = "oe", "oe", "y" -- Œ œ Ÿ
end

-- a name's words, folded (lower case, no accents, ё as е, marks and dashes as spaces) without the small ones
function Crates.Words(name)
    local s = FT.Fold(name or ""):gsub("ё", "е"):gsub("[\195\197][\128-\191]", ACCENT)
    -- typographic spaces, dashes and quotes (’ « »), Chinese marks; then the plain ones
    s = s:gsub("\194[\160-\191]", " "):gsub("\226\128[\128-\191]", " "):gsub("\227\128[\128-\191]", " "):gsub("%p", " ")
    local all, out = {}, {}
    for w in s:gmatch("%S+") do all[#all + 1] = w end
    for i, w in ipairs(all) do
        if i == #all or not Crates.STOP[w] then out[#out + 1] = w end
    end
    return out
end

-- a word without its ending, as one of the same meaning
local function StemOf(word)
    local s = Crates.Stem(word)
    return Crates.SAME[s] or s
end

-- a name's words without their endings
function Crates.Stems(name)
    local out = {}
    for i, w in ipairs(Crates.Words(name)) do out[i] = StemOf(w) end
    return out
end

-- two stems are one word when the shorter begins the longer and they differ by two letters at most (a short word, as
-- the "ус" of "Кадгаров ус": by one)
local function Prefixed(a, b)
    local la, lb = Letters(a), Letters(b)
    if la > lb then a, b, la, lb = b, a, lb, la end
    if b:sub(1, #a) ~= a then return false end
    if la >= 3 then return lb - la <= 2 end
    return la >= 1 and lb - la <= 1
end
-- a stem as its word may also be written: Russian drops a vowel as it declines (корень - корней, уголь - угля: е, о
-- or ё among its last letters - not its first, not its last - left out); Spanish and Portuguese change a plural's end
-- (raíces - raíz, botões - botão, reais - real, instáveis - instável), French too (métaux - métal). One of two words
-- so changed, never both (гор and гром: гр and грм, not one word)
local FLEETING = { ["е"] = true, ["о"] = true, ["ё"] = true }
local LATIN = { { "ce", "z" }, { "oe", "ao" }, { "ae", "ao" }, { "ai", "al" }, { "ei", "el" }, { "ei", "il" },
    { "oi", "ol" }, { "ui", "ul" }, { "aux", "al" } }
local function Variants(stem)
    local out = { stem }
    local script = Script(stem)
    if script == "ru" then
        local ch = {}
        for c in stem:gmatch("[%z\1-\127\194-\244][\128-\191]*") do ch[#ch + 1] = c end
        for i = math.max(2, #ch - 2), #ch - 1 do
            if FLEETING[ch[i]] then out[#out + 1] = table.concat(ch, "", 1, i - 1) .. table.concat(ch, "", i + 1) end
        end
    elseif script == "latin" then
        for _, r in ipairs(LATIN) do
            if #stem - #r[1] >= 2 and stem:sub(-#r[1]) == r[1] then out[#out + 1] = stem:sub(1, -#r[1] - 1) .. r[2] end
        end
    end
    return out
end
local function SameWord(a, b)
    -- another first letter: never one word (a dropped vowel is never the first) - most names end here
    local a1, a2 = a:byte(1, 2)
    local b1, b2 = b:byte(1, 2)
    if a1 ~= b1 or (a1 and a1 >= 194 and a2 ~= b2) then return false end
    -- Chinese, Korean: the word as it is written (a Chinese word is a whole name: 銅礦石 is not 銅礦石塊)
    if Script(a) == "other" then return a == b end
    if Prefixed(a, b) then return true end
    for _, va in ipairs(Variants(a)) do
        if va ~= a and Prefixed(va, b) then return true end
    end
    for _, vb in ipairs(Variants(b)) do
        if vb ~= b and Prefixed(a, vb) then return true end
    end
    return false
end

-- words in front of a name that count it or say what it is (herbs come in bunches: "10 пучков бледнолиста" is 10 of
-- "Бледнолист"; "unités de minerai de cuivre", "pousses de pacifique"; Spanish ore "mena de hierro" is the item
-- "Hierro"), left out when the whole wording names no item
local MEASURES = { "пучок", "пучков", "кусок", "кусков", "порция", "порций", "штука", "штук", "связка", "связок",
    "лоскут", "лоскутов", "отрез", "отрезов", "bunch", "bunches", "piece", "pieces", "pousse", "pousses", "unite",
    "unites", "dose", "doses", "morceau", "morceaux", "unidad", "unidades", "unidade", "mineral" }
-- the Chinese counting characters written before a name ("份寧神花" is 寧神花, "個銅礦石" 銅礦石)
local COUNTERS = {}
for c in ("份個个塊块張张把根瓶束片枚顆颗條条捆卷撮盒堆組组串包袋罐"):gmatch("[\228-\233][\128-\191][\128-\191]") do
    COUNTERS[c] = true
end
local measureStems
local function IsMeasure(stem)
    if not measureStems then
        measureStems = {}
        for _, w in ipairs(MEASURES) do measureStems[#measureStems + 1] = Crates.Stem(w) end
    end
    for _, m in ipairs(measureStems) do
        if SameWord(stem, m) then return true end
    end
    return false
end

-- the items known by name, their stems: made the first time, and again when a set isn't found while names have come
-- since (at most every 30 seconds: the game's item data arrives all the time)
local index, indexAt, namesCame
local matched = {}
FT.On("FT_ITEMS_LOADED", function() namesCame = true end)
local function Index(missed)
    local stale = missed and namesCame and GetTime() - (indexAt or 0) >= 30
    if index and not stale then return index, false end
    index, indexAt, namesCame, matched = {}, GetTime(), false, {}
    for name, id in pairs(FT.NameIndex()) do
        local stems = Crates.Stems(name)
        index[#index + 1] = { id = id, stems = stems, joined = table.concat(stems) }
    end
    return index, true
end

-- the wordings a set is looked for by: its words, then without each word in front that counts ("кусков шелка":
-- "шелка") or a counting character (Chinese) - { words, stems } each
local function Wordings(words)
    local stems = {}
    for i, w in ipairs(words) do stems[i] = StemOf(w) end
    local out = { { words = words, stems = stems } }
    while true do
        local w, s = out[#out].words, out[#out].stems
        local first = w[1]
        local head = first:match("^[\228-\233][\128-\191][\128-\191]")
        if #s > 1 and IsMeasure(s[1]) then
            w, s = { unpack(w, 2) }, { unpack(s, 2) }
        elseif head and COUNTERS[head] and #first > #head and Script(first) == "other" then
            local rest = first:sub(#head + 1)
            w, s = { rest, unpack(w, 2) }, { rest, unpack(s, 2) }
        else
            break
        end
        out[#out + 1] = { words = w, stems = s }
    end
    return out
end

local function Alias(key)
    local own = FT.db and FT.db.crateAlias
    return Crates.ALIAS[key] or (own and own[key])
end

-- the item a set's words mean (nil: none known): an alias, else every word matched in order (the closest wins), else
-- the words run together ("Handvoll Kupferbolzen" is "Eine Hand voll Kupferbolzen")
function Crates.Match(words)
    local list = Crates.Words(words)
    local key = table.concat(list, " ")
    if key == "" then return nil end
    local wordings = Wordings(list)
    for _, wd in ipairs(wordings) do
        local alias = Alias(table.concat(wd.words, " "))
        if alias then return alias end
    end
    local idx = Index()
    if matched[key] then return matched[key] end
    if matched[key] == false then
        local rebuilt
        idx, rebuilt = Index(true)
        if not rebuilt then return nil end
    end
    local best
    for _, joined in ipairs({ false, true }) do
        for _, wd in ipairs(wordings) do
            best = best or Crates.Find(idx, wd.stems, joined)
        end
    end
    matched[key] = best or false
    return best
end

-- the closest names (joined: the words run together, as written); of names alike (a quest item named as the goods)
-- the one with a price, then the lowest id
function Crates.Find(idx, want, joined)
    local ties, bestScore = {}, nil
    local together = joined and table.concat(want)
    for _, it in ipairs(idx) do
        local s = it.stems
        local score
        if joined then
            score = it.joined == together and #s ~= #want and 0 or nil
        elseif #s == #want and #s > 0 then
            score = 0
            for i = 1, #s do
                if not SameWord(s[i], want[i]) then score = nil; break end
                score = score + math.abs(#s[i] - #want[i])
            end
        end
        if score and (not bestScore or score < bestScore) then
            ties, bestScore = { it.id }, score
        elseif score and score == bestScore then
            ties[#ties + 1] = it.id
        end
    end
    table.sort(ties)
    local best = ties[1]
    for _, id in ipairs(ties) do
        if FT.Price(id) then best = id; break end
    end
    return best
end

-- one line of the crate's text as a set: "- 8 железных балок" -> 8, "железных балок" (nil: not one); a stray mark
-- after the bullet let by ("-: 20 schweres Leder", a German crate), the French no-break space after the number too
function Crates.ParseLine(line)
    local s = line:gsub("\194\160", " "):gsub("\226\128\175", " "):gsub("^%s+", "")
    local bulleted = false
    for _, b in ipairs(BULLETS) do
        if s:sub(1, #b) == b then s, bulleted = s:sub(#b + 1), true; break end
    end
    if not bulleted then return nil end
    local qty, rest = s:match("^[%s:.]*(%d+)%s*(.-)%s*$")
    if not qty then return nil end
    for _, x in ipairs(TIMES) do
        if rest:sub(1, #x) == x and rest:sub(#x + 1, #x + 1):match("%s") then
            rest = rest:sub(#x + 1):gsub("^%s+", "")
            break
        end
    end
    if rest == "" or rest:find("|", 1, true) then return nil end
    return tonumber(qty), rest
end

-- what a set costs: nil when its item or a price of it isn't known
function Crates.SetCost(qty, words)
    local id = Crates.Match(words)
    if not id then return nil end
    local unit = FT.Craft.UnitCost(id, qty)
    return unit and unit * qty or nil, id
end

-- a line's colour codes round its text, as the game writes some crates ("...списка:|cnIQ1:" then the sets, the last
-- one ending "|r"): "|cnIQ1:- 20 ...|r" -> "|cnIQ1:", "- 20 ...", "|r"
local function Unwrap(line)
    local pre, rest = "", line
    while true do
        local code = rest:match("^|c%x%x%x%x%x%x%x%x") or rest:match("^|cn[^:|]*:")
        if not code then break end
        pre, rest = pre .. code, rest:sub(#code + 1)
    end
    local post = ""
    while rest:sub(-2) == "|r" do post, rest = "|r" .. post, rest:sub(1, -3) end
    return pre, rest, post
end

-- a line we coloured already (the tooltip shown again without being rebuilt): it begins with one of our colours
local function Ours(line)
    local head = line:sub(1, 10):lower()
    for _, c in pairs(Crates.COLOR) do
        if head == "|cff" .. c:lower() then return true end
    end
    return false
end

-- the tooltip's text lines that are sets: { fs, lines (its text split), i (which line), qty, words, and the colour
-- codes round the set (pre, post) and its \r }
local function SetLines(tt)
    local name = tt.GetName and tt:GetName()
    if not (name and tt.NumLines) then return {} end
    local out = {}
    for n = 1, tt:NumLines() do
        local fs = _G[name .. "TextLeft" .. n]
        local ok, text = pcall(function() return fs and fs:GetText() end)
        if ok and type(text) == "string" and not (issecretvalue and issecretvalue(text)) then
            local lines = {}
            for l in (text .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = l end
            for i, l in ipairs(lines) do
                -- the game's text breaks its lines with \r\n: what is added goes before the \r, or onto a line of its own
                local body, cr = l:match("^(.-)(\r?)$")
                if not Ours(body) then
                    local pre, inner, post = Unwrap(body)
                    local qty, words = Crates.ParseLine(inner)
                    if qty then
                        out[#out + 1] = { fs = fs, lines = lines, i = i, body = inner, pre = pre, post = post, cr = cr,
                            qty = qty, words = words }
                    end
                end
            end
        end
    end
    return out
end

-- how wide a line of text is in a font string's font (a hidden one of ours measures it)
local measure
local function TextWidth(fs, text)
    if not measure then
        measure = UIParent:CreateFontString(nil, "OVERLAY")
        measure:Hide()
    end
    local font, size, flags = fs:GetFont()
    if font then measure:SetFont(font, size, flags or "") end
    measure:SetText(text)
    return (measure.GetUnboundedStringWidth and measure:GetUnboundedStringWidth()) or measure:GetStringWidth() or 0
end

-- a tooltip made wider for a crate's sets: its minimum width as it was, given back when it is cleared or hidden (the
-- game widens it the same way for what it puts in; nothing of the tooltip's own is written)
local widened = setmetatable({}, { __mode = "k" })
local hookedTips = setmetatable({}, { __mode = "k" })
local function Narrow(tt)
    local prev = widened[tt]
    if prev then
        widened[tt] = nil
        tt:SetMinimumWidth(prev)
    end
end
local function Widen(tt, width)
    if not (tt.SetMinimumWidth and tt.GetMinimumWidth) then return end
    if not hookedTips[tt] and tt.HookScript then
        hookedTips[tt] = true
        tt:HookScript("OnTooltipCleared", Narrow)
        tt:HookScript("OnHide", Narrow)
    end
    local current = tt:GetMinimumWidth() or 0
    if current >= width then return end
    if widened[tt] == nil then widened[tt] = current end
    tt:SetMinimumWidth(width)
end

-- colour the sets of a crate's tooltip (a tooltip with fewer than two sets is not a crate's); not when Settings >
-- General turns it off
function Crates.Color(tt)
    if not (FT.S and FT.S.crateColors) then return false end
    local sets = SetLines(tt)
    if #sets < 2 then return false end
    local cheapest
    for _, s in ipairs(sets) do
        s.cost = Crates.SetCost(s.qty, s.words)
        if s.cost and (not cheapest or s.cost < cheapest) then cheapest = s.cost end
    end
    for _, s in ipairs(sets) do
        local kind
        if not s.cost then kind = "unknown"
        elseif s.cost <= cheapest then kind = "best"
        elseif s.cost <= cheapest * Crates.CLOSE then kind = "close"
        else kind = "dear" end
        s.kind = kind
        local c = Crates.COLOR[kind]
        local tail = s.cost and ("  " .. FT.Money(s.cost, "short")) or "  ?"
        s.shown = "|cff" .. c .. s.body .. tail .. "|r"
        s.lines[s.i] = s.pre .. s.shown .. s.post .. s.cr
    end
    local done = {}
    for _, s in ipairs(sets) do
        if not done[s.fs] then
            done[s.fs] = true
            s.fs:SetText(table.concat(s.lines, "\n"))
        end
    end
    -- each set and its cost on one line: the tooltip as wide as the widest of them needs, when that fits
    local widest = 0
    for _, s in ipairs(sets) do widest = math.max(widest, TextWidth(s.fs, s.shown)) end
    local need = math.ceil(widest) + Crates.INSET
    if need <= Crates.MAX_WIDTH then Widen(tt, need) end
    return true, sets
end

local function OnItemTooltip(tt, itemID, link)
    local ok, colored = pcall(Crates.Color, tt)
    if ok and colored then tt:Show() end
    if not ok then FT.Debug("crate tooltip:", colored) end
    AddLines(tt, itemID, link)
end

local function HookTooltips()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
            if (tt == GameTooltip or tt == ItemRefTooltip) and data and data.id then
                -- the item shown, as its link (its version)
                local link = type(data.hyperlink) == "string" and data.hyperlink or nil
                if not link and tt.GetItem then
                    local ok, _, l = pcall(tt.GetItem, tt)
                    if ok and type(l) == "string" then link = l end
                end
                OnItemTooltip(tt, data.id, link)
            end
        end)
        return
    end
    local function OnSet(tt)
        local _, link = tt:GetItem()
        local id = FT.ItemIDFromLink(link)
        if id then OnItemTooltip(tt, id, link) end
    end
    GameTooltip:HookScript("OnTooltipSetItem", OnSet)
    if ItemRefTooltip then ItemRefTooltip:HookScript("OnTooltipSetItem", OnSet) end
end

---------------------------------------------------------------------------
-- Alert toasts
---------------------------------------------------------------------------
local toasts = {}

local function Restack()
    local y = -120
    for _, t in ipairs(toasts) do
        if t:IsShown() then
            t:ClearAllPoints()
            t:SetPoint("TOP", UIParent, "TOP", 0, y)
            UI.Settle(t)
            y = y - t:GetHeight() - 6
        end
    end
end

local TOAST_W, TOAST_H = 360, 56
local function NewToast()
    local t = CreateFrame("Button", nil, UIParent)
    t:SetSize(TOAST_W, TOAST_H)
    t:SetFrameStrata("FULLSCREEN_DIALOG")
    UI.Fill(t, "bg1")
    UI.Border(t, "line")
    local bar = UI.RoundTex(t, "ARTWORK", "accent", 1, nil, "left", UI.RADIUS - 1)
    bar:SetWidth(3)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("BOTTOMLEFT", 1, 1)
    t.icon = UI.Icon(t, 34)
    t.icon:SetPoint("LEFT", 14, 0)
    t.title = UI.Text(t, 11, "accent")
    t.title:SetPoint("TOPLEFT", 58, -11)
    t.title:SetText(L["Price alert"])
    t.text = UI.Text(t, 12, "text")
    t.text:SetPoint("TOPLEFT", t.title, "BOTTOMLEFT", 0, -4)
    t.text:SetWidth(TOAST_W - 58 - 12)
    t.text:SetWordWrap(true) -- (what doesn't fit one line: in two or three, the toast as high as they need)
    t.text:SetMaxLines(3)
    t:SetScript("OnClick", function(self)
        if self.itemID then FT.OpenItem(self.itemID) end
        self:Hide()
        Restack()
    end)
    t:SetScript("OnUpdate", function(self, elapsed)
        self.age = (self.age or 0) + elapsed
        if self:IsMouseOver() then
            self.age = math.min(self.age, 6)
            self:SetAlpha(1)
            return
        end
        if self.age > 7 then
            self:SetAlpha(math.max(0, 1 - (self.age - 7)))
            if self.age > 8 then
                self:Hide()
                Restack()
            end
        end
    end)
    return t
end

function FT.Toast(itemID, text)
    UI.ResolveFont()
    local t
    for _, x in ipairs(toasts) do
        if not x:IsShown() then
            t = x
            break
        end
    end
    if not t then
        if #toasts >= 4 then
            t = toasts[1]
            table.remove(toasts, 1)
        else
            t = NewToast()
        end
        toasts[#toasts + 1] = t
    end
    t.itemID = itemID
    t.icon:SetItem(itemID)
    t.text:SetText(FT.ItemText(itemID, 30) .. " " .. text)
    t:SetHeight(math.max(TOAST_H, 11 + math.ceil(t.title:GetStringHeight()) + 4 + math.ceil(t.text:GetStringHeight()) + 9))
    t.age = 0
    t:SetAlpha(1)
    t:Show()
    Restack()
end

---------------------------------------------------------------------------
-- Bags and bank: the Selling page's signal on each item (Settings > General, off at first) - a small round badge
-- in the slot's lower left corner, the way ForeverNet marks crafting materials (a game icon in a round frame with a
-- coloured ring): a gold coin on green - sell, a pause sign on amber - hold (wait), a silver coin on grey - fair, a
-- copper coin on red - to a vendor with it.
-- The pause sign is drawn, not an icon: the game's icons blur into blots at 13 pixels. Nothing on
-- bound items, nor while an item's price history is too short (NO DATA). The other corners are taken: the game's
-- upgrade arrow and junk coin top left, the stack count bottom right, ForeverNet's crafting hammer top right.
-- The game's bag and bank windows stay as they are: the badge is a frame of ours on the slot, found through a table
-- of ours (nothing written into the game's frames), and their redraws are followed with hooksecurefunc - the game's
-- code runs first and as it was, ours after it, calling only what reads (an addon that changes the game's frames
-- or drives its windows taints them, and the game then blocks using items from the bags).
---------------------------------------------------------------------------
local Marks = {}
FT.BagMarks = Marks
Marks.MAX_SLOTS = 400
Marks.ICON = {
    SELL = "Interface\\Icons\\INV_Misc_Coin_17", -- a gold coin
    FAIR = "Interface\\Icons\\INV_Misc_Coin_18", -- a silver coin
    JUNK = "Interface\\Icons\\INV_Misc_Coin_19", -- a copper coin
    -- HOLD: a pause sign of our own (Marks.PAUSE)
}
-- the pause sign: two bars of the ring's amber on a dark disc
Marks.PAUSE = { disc = { 0.102, 0.086, 0.071, 1 }, bar = { 0.949, 0.600, 0.149, 1 } }
-- the ring round the icon (the dark style's green whatever the style: the game's bags are dark)
Marks.RING = {
    SELL = { 0.055, 0.796, 0.506, 0.95 },
    HOLD = { 0.949, 0.600, 0.149, 0.95 },
    FAIR = { 0.702, 0.729, 0.780, 0.95 },
    JUNK = { 0.965, 0.275, 0.365, 0.95 },
}
Marks.RING_WIDTH = 2
local ROUND_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local marks = setmetatable({}, { __mode = "k" })             -- the game's item button -> our badge on it
local hookedContainers = setmetatable({}, { __mode = "k" })
local hookedBankSlots = setmetatable({}, { __mode = "k" })
local bankHooked = false

local function MarksOn()
    return FT.S and FT.S.bagSignals == true
end

-- a texture cut round (the client's portrait mask)
local function Round(frame, tex)
    if not (frame.CreateMaskTexture and tex.AddMaskTexture) then return end
    local mask = frame:CreateMaskTexture()
    if not mask then return end
    mask:SetTexture(ROUND_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(tex)
    tex:AddMaskTexture(mask)
end

-- the badge's size: as ForeverNet's hammer, 42% of the slot (13 on a bag's 37), at least 8
local function MarkSize(button)
    local w = button.GetWidth and button:GetWidth()
    if type(w) ~= "number" or w <= 0 then w = 37 end
    return math.max(8, math.min(13, w * 0.42))
end

local function NewMark(button)
    if type(button) ~= "table" or not button.GetFrameLevel then return nil end
    local m = CreateFrame("Frame", nil, button)
    local size, ring = MarkSize(button), Marks.RING_WIDTH
    m:SetSize(size, size)
    -- just outside the corner, as ForeverNet's hammer sits at the other one
    m:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", -1, 1)
    m.ring = m:CreateTexture(nil, "OVERLAY", nil, 5)
    m.ring:SetPoint("TOPLEFT", m, "TOPLEFT", -ring, ring)
    m.ring:SetPoint("BOTTOMRIGHT", m, "BOTTOMRIGHT", ring, -ring)
    m.ring:SetColorTexture(1, 1, 1, 1)
    m.icon = m:CreateTexture(nil, "OVERLAY", nil, 6)
    m.icon:SetAllPoints(m)
    m.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    -- the pause sign: a dark disc and two bars (13: bars 2 wide, 7 tall, their middles 4 apart)
    m.pause = m:CreateTexture(nil, "OVERLAY", nil, 6)
    m.pause:SetAllPoints(m)
    local d, b = Marks.PAUSE.disc, Marks.PAUSE.bar
    m.pause:SetColorTexture(d[1], d[2], d[3], d[4])
    local barW, barH = math.max(1, math.floor(size * 0.15 + 0.5)), math.max(3, math.floor(size * 0.55 + 0.5))
    local apart = math.max(1, math.floor(size * 0.15 + 0.5))
    m.bars = {}
    for i, x in ipairs({ -apart, apart }) do
        local bar = m:CreateTexture(nil, "OVERLAY", nil, 7)
        bar:SetSize(barW, barH)
        bar:SetPoint("CENTER", m, "CENTER", x, 0)
        bar:SetColorTexture(b[1], b[2], b[3], b[4])
        m.bars[i] = bar
    end
    Round(m, m.ring)
    Round(m, m.icon)
    Round(m, m.pause)
    m:Hide()
    marks[button] = m
    return m
end

-- the badge of one slot: info is what the game says is in it (C_Container.GetContainerItemInfo; nil: empty)
-- info: the slot's item (the game's container item info); bag, slot: where it is (gear: its version told by the game)
local function SetMark(button, info, bag, slot)
    local kind
    if MarksOn() then
        local signal, _, loading = FT.SlotSignal(bag, slot, info)
        if signal and Marks.RING[signal] then kind = signal end
        if loading then Marks.waiting = true end -- (marked when its name has come)
    end
    local m = marks[button]
    if not kind then
        if m then m:Hide() end
        return
    end
    m = m or NewMark(button)
    if not m then return end
    -- just above its slot (the cooldown swirl included); a slot of the bank's pool may change
    m:SetFrameLevel(button:GetFrameLevel() + 3)
    if m.signal ~= kind then
        local c = Marks.RING[kind]
        m.ring:SetColorTexture(c[1], c[2], c[3], c[4])
        local icon = Marks.ICON[kind]
        if icon then
            m.icon:SetTexture(icon)
            m.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        end
        m.icon:SetShown(icon ~= nil)
        m.pause:SetShown(icon == nil)
        for _, bar in ipairs(m.bars) do bar:SetShown(icon == nil) end
        m.signal = kind
    end
    m:Show()
end

local function SlotInfo(bag, slot)
    local get = C_Container and C_Container.GetContainerItemInfo
    if not (get and type(bag) == "number" and type(slot) == "number") then return nil end
    local ok, info = pcall(get, bag, slot)
    return ok and type(info) == "table" and info or nil
end

-- a bag slot's bag and slot, as the game's own button reads them
local function BagSlot(button, container)
    local bag, slot
    if button.GetBagID then
        local ok, v = pcall(button.GetBagID, button)
        if ok then bag = v end
    end
    if type(bag) ~= "number" and container and container.GetID then bag = container:GetID() end
    if button.GetID then
        local ok, v = pcall(button.GetID, button)
        if ok then slot = v end
    end
    return bag, slot
end

-- the item buttons of one bag window, through the game's own iterator (else its Items list), at most MAX_SLOTS
function Marks.Buttons(container)
    local out = {}
    if type(container) ~= "table" then return out end
    if container.EnumerateValidItems then
        pcall(function()
            for _, button in container:EnumerateValidItems() do
                if #out >= Marks.MAX_SLOTS then break end
                if type(button) == "table" then out[#out + 1] = button end
            end
        end)
        return out
    end
    if type(container.Items) == "table" then
        for i = 1, Marks.MAX_SLOTS do
            local button = container.Items[i]
            if button == nil then break end
            if type(button) == "table" then out[#out + 1] = button end
        end
    end
    return out
end

-- one bag window, when it shows (the combined bag and the single ones can list the same buttons: a hidden one is
-- left alone - its marks are hidden with it)
function Marks.RefreshContainer(container)
    if type(container) ~= "table" or not (container.IsShown and container:IsShown()) then return end
    if not MarksOn() and not next(marks) then return end
    for _, button in ipairs(Marks.Buttons(container)) do
        local info, bag, slot
        if MarksOn() then
            bag, slot = BagSlot(button, container)
            info = SlotInfo(bag, slot)
        end
        SetMark(button, info, bag, slot)
    end
end

-- the bag windows: the combined bag and the single ones (WoW Forever: ContainerFrame1-7, the reagent bag's is 6)
function Marks.Containers()
    local out = {}
    if type(ContainerFrameCombinedBags) == "table" then out[#out + 1] = ContainerFrameCombinedBags end
    for i = 1, math.max(NUM_CONTAINER_FRAMES or 0, 20) do
        local f = _G["ContainerFrame" .. i]
        if type(f) == "table" then out[#out + 1] = f end
    end
    return out
end

local function BankPanelFrame()
    return _G.BankPanel or (_G.BankFrame and _G.BankFrame.BankPanel)
end

local function MarkBankSlot(button)
    local info, tab, slot
    if MarksOn() then
        if button.GetBankTabID then
            local ok, v = pcall(button.GetBankTabID, button)
            if ok then tab = v end
        end
        if button.GetContainerSlotID then
            local ok, v = pcall(button.GetContainerSlotID, button)
            if ok then slot = v end
        end
        info = SlotInfo(tab, slot)
    end
    SetMark(button, info, tab, slot)
end

-- the bank's slots come from a pool: a slot shown again for another tab or page is drawn again by its own Refresh
local function WatchBankSlot(button)
    if hookedBankSlots[button] or type(button.Refresh) ~= "function" or not hooksecurefunc then return end
    hookedBankSlots[button] = true
    hooksecurefunc(button, "Refresh", function(self)
        if MarksOn() or next(marks) then pcall(MarkBankSlot, self) end
    end)
end

function Marks.RefreshBank()
    local panel = BankPanelFrame()
    if type(panel) ~= "table" or not panel.EnumerateValidItems then return end
    if not MarksOn() and not next(marks) then return end
    pcall(function()
        local n = 0
        for button in panel:EnumerateValidItems() do
            n = n + 1
            if n > Marks.MAX_SLOTS then break end
            if type(button) == "table" then
                WatchBankSlot(button)
                MarkBankSlot(button)
            end
        end
    end)
end

-- follow the game's redraws: of each bag window (UpdateItems), of the bank's slots (made for a tab or page, or all
-- drawn again) - each hooked once
function Marks.Hook()
    if not hooksecurefunc then return end
    for _, container in ipairs(Marks.Containers()) do
        if not hookedContainers[container] and type(container.UpdateItems) == "function" then
            hookedContainers[container] = true
            hooksecurefunc(container, "UpdateItems", function(self) pcall(Marks.RefreshContainer, self) end)
        end
    end
    local panel = BankPanelFrame()
    if type(panel) == "table" and not bankHooked then
        for _, method in ipairs({ "GenerateItemSlotsForSelectedTab", "RefreshAllItemsForSelectedTab" }) do
            if type(panel[method]) == "function" then
                bankHooked = true
                hooksecurefunc(panel, method, function() Marks.RefreshBank() end)
            end
        end
    end
end

-- Bagnon's windows in place of the game's, and Bagnonium's: the same code by another name (issue #11, kernelplv). A slot of theirs
-- is drawn by its Update whenever something else may be in it. Their buttons get a copy of their methods when they are made, as
-- the player enters the world: followed before that, badges on or off.
-- Your own bank seen from afar is what they remember of it, without what is bound: that the addon remembers itself. Another
-- character's things have no badge: they can't be sold from here.
local theirs = setmetatable({}, { __mode = "k" }) -- their slots drawn so far
local followed = {}
local function MarkTheirs(button)
    local info, bag, slot = button.info, button:GetBag(), button:GetID()
    if button:IsCached() then
        local inv, id = FT.db.inv[FT.charKey] or {}, type(info) == "table" and info.itemID
        local free = (inv.bank or {})[id] and not (inv.bankBound or {})[id]
        if button:GetOwner().offline or not free or type(info.hyperlink) ~= "string" then info = nil end
        bag, slot = nil, nil
    end
    SetMark(button, info, bag, slot)
end

FT.On("ADDON_LOADED", function() -- (theirs before ours or after)
    for _, name in ipairs({ "Bagnon", "Bagnonium" }) do
        local addon = _G[name]
        local item = type(addon) == "table" and addon.ContainerItem
        if type(item) == "table" and type(item.Update) == "function" and hooksecurefunc and not followed[item] then
            followed[item] = true
            hooksecurefunc(item, "Update", function(self)
                theirs[self] = true
                if MarksOn() then pcall(MarkTheirs, self) end
            end)
        end
    end
end)

-- everything shown again: the setting switched, prices or settings changed
function Marks.Refresh()
    if not MarksOn() then
        for _, m in pairs(marks) do m:Hide() end
        return
    end
    Marks.Hook()
    for _, container in ipairs(Marks.Containers()) do pcall(Marks.RefreshContainer, container) end
    Marks.RefreshBank()
    for button in pairs(theirs) do if button:IsVisible() then pcall(MarkTheirs, button) end end
end

-- new prices or signals: once they settle (a scan saves thousands of prices in a few frames)
local function MarksLater()
    if MarksOn() then FT.Debounce("bagMarks", 1, Marks.Refresh) end
end
FT.On("FT_PRICES_CHANGED", MarksLater)
FT.On("FT_LIVE_UPDATED", MarksLater)
FT.On("FT_HIDDEN_CHANGED", MarksLater)
FT.On("FT_JOURNAL_CHANGED", MarksLater) -- a lot came back unsold, or one sold
FT.On("FT_ITEMS_LOADED", function()
    if not Marks.waiting then return end
    Marks.waiting = false
    MarksLater()
end)
FT.On("FT_DURATION_CHANGED", MarksLater) -- another deposit
FT.On("FT_HOUSE_USE", MarksLater)
FT.On("FT_SETTINGS_CHANGED", function() FT.Debounce("bagMarks", 0.1, Marks.Refresh) end)

---------------------------------------------------------------------------
-- Start and /ft debug
---------------------------------------------------------------------------
FT.On("FT_READY", function()
    UI.ResolveFont()
    FT.UpdateMinimap()
    pcall(MakeBroker)
    pcall(HookTooltips)
    if MarksOn() then pcall(Marks.Refresh) end
end)

-- a percent as people write it: 5%, 7.5%
local function Pct(v)
    return (string.format("%.2f", v * 100):gsub("0+$", ""):gsub("%.$", "")) .. "%"
end

-- /ft cut: each house's cut (as Settings > Prices has it)
local function CutLine(house)
    local name = FT.House and FT.House.Name and FT.House.Name(house) or house
    local key = (house == "neutral") and "cutNeutral" or "cutFaction"
    local own = tonumber(FT.S[key]) ~= FT.DEFAULTS[key]
    return string.format(own and L["%s: cut %s - set in Settings > Prices"] or L["%s: cut %s - the default"], name, Pct(FT.Cut(house)))
end

-- the deposit's share there for the posting duration set (learned when posting, or WoW's own)
local function DepositLine(house)
    local dur = FT.S.sellDuration or 2
    local share, seen = FT.DepositShare(house, dur)
    local name = FT.House and FT.House.Name and FT.House.Name(house) or house
    local pct = Pct(share)
    if seen then
        return string.format(L["%s: deposit %s of the vendor price for %d h - as the game asked %s"], name, pct,
            FT.Sell.Hours(dur), FT.Ago(seen.at))
    end
    return string.format(L["%s: deposit %s of the vendor price for %d h - the default, nothing posted there yet"], name, pct,
        FT.Sell.Hours(dur))
end

function FT.CutReport()
    FT.Print(CutLine("faction"))
    FT.Print(CutLine("neutral"))
    FT.Print(DepositLine("faction"))
    FT.Print(DepositLine("neutral"))
end

function FT.DebugReport()
    FT.Print("side " .. tostring(FT.sideKey) .. ", house " .. tostring(FT.house) .. " (" .. tostring(FT.houseKey)
        .. "), cut " .. string.format("%.1f%%", FT.Cut() * 100) .. ", char " .. tostring(FT.charKey) .. ", the game calls the realm \""
        .. tostring(GetRealmName and GetRealmName()) .. "\", region " .. tostring(GetCurrentRegion and GetCurrentRegion()))
    FT.CutReport()
    FT.Print("Auctionator " .. tostring(FT.Atr.Loaded()) .. ", days " .. tostring(FT.Atr.HistoryDays()))
    FT.Print("Mastercraft " .. tostring(FT.MC.Loaded()) .. ", last scan " .. tostring(FT.MC.LastScan()))
    local tsmT = FT.TSM.RealmTime()
    FT.Print("TSM " .. tostring(FT.TSM.Loaded()) .. ", realm data " .. (tsmT and FT.Ago(tsmT) or "?")
        .. ", imported " .. tostring(FT.R().meta.tsmImport and FT.Ago(FT.R().meta.tsmImport) or "never"))
    FT.Print("recipes " .. #FT.Craft.List() .. ", tracked " .. FT.Hist.UniverseSize())
    -- recipes by profession: how many the Craft page has, how many ForeverTrading read itself (Mastercraft: the rest)
    local all, own = {}, {}
    for _, r in ipairs(FT.Craft.List()) do all[r.prof] = (all[r.prof] or 0) + 1 end
    for _, profs in pairs(FT.db.recipes or {}) do
        for prof, data in pairs(type(profs) == "table" and profs or {}) do
            local n = type(data) == "table" and type(data.list) == "table" and #data.list or 0
            own[prof] = (own[prof] or 0) + n
            all[prof] = all[prof] or 0
        end
    end
    local parts = {}
    for prof, n in pairs(all) do parts[#parts + 1] = string.format("%s %d (own %d)", L[prof] or prof, n, own[prof] or 0) end
    table.sort(parts)
    FT.Print("by profession: " .. table.concat(parts, ", "))
    local items, size = FT.Hist.Footprint()
    FT.Print("history items " .. items .. ", saved " .. size .. " chars, font " .. tostring(UI.FONT))
    local lo = FT.db.perfLogout or {}
    FT.Print(string.format("saved file at the last logout: %s of %d values, weighed in %.0f ms", tostring(lo.weight), FT.Hist.MOST, lo.weighMs or 0))
    for i = math.max(1, #(FT.db.fontLog or {}) - 2), #(FT.db.fontLog or {}) do FT.Print("font, " .. FT.db.fontLog[i]) end
    local rows = FT.Market.Rows()
    FT.Print("market rows " .. tostring(rows and #rows) .. (FT.Market.Building() and ", building" or "")
        .. ((FT.Market.errors or 0) > 0 and (", errors " .. FT.Market.errors .. " (" .. tostring(FT.Market.firstError) .. ")") or ""))
    -- the good deals: what the last look saw
    local list, at, building = FT.Deals.List()
    local info = FT.Deals.Info()
    local kinds = {}
    for _, d in ipairs(list) do kinds[d.kind] = (kinds[d.kind] or 0) + 1 end
    FT.Print(string.format("deals %d (vendor %d, resell %d, between houses %d), looked %s%s", #list, kinds.VENDOR or 0,
        kinds.RESELL or 0, kinds.HOUSES or 0, at and FT.Ago(at) or "never", building and ", looking now" or ""))
    if info then
        FT.Print(string.format("deals: items %d, newest price %s, 3+ days %d, under the minimum %d, vendor prices to load %d, errors %d%s",
            info.items, FT.Ago(info.newest), info.history, info.small, FT.Deals.Loading(), info.errors,
            info.firstError and (" (" .. info.firstError .. ")") or ""))
    end
    FT.Print(FT.Scanner.LiveState())
end

---------------------------------------------------------------------------
-- A link to copy (the game can't open a browser): support the author, the project on GitHub
---------------------------------------------------------------------------
local linkDialog

local function LinkDialog()
    if linkDialog then return linkDialog end
    UI.ResolveFont()
    local d = CreateFrame("Frame", "ForeverTradingLinkDialog", UIParent)
    d:SetSize(440, 150)
    d:SetPoint("CENTER", 0, 120)
    d:SetFrameStrata("FULLSCREEN_DIALOG")
    d:SetToplevel(true)
    d:EnableMouse(true)
    d:SetMovable(true)
    d:RegisterForDrag("LeftButton")
    d:SetScript("OnDragStart", d.StartMoving)
    d:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        UI.Settle(self)
    end)
    UI.Settle(d)
    UI.Fill(d, "bg1")
    UI.Border(d, "line")
    local bar = UI.RoundTex(d, "ARTWORK", "accent", 1, nil, "top", UI.RADIUS - 1)
    bar:SetHeight(2)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("TOPRIGHT", -1, -1)
    d.title = UI.Text(d, 14, "text")
    d.title:SetPoint("TOPLEFT", 16, -16)
    d.body = UI.Text(d, 11, "muted")
    d.body:SetPoint("TOPLEFT", 16, -40)
    d.body:SetPoint("RIGHT", d, "RIGHT", -16, 0)
    d.input = UI.Input(d, 408, 26, "")
    d.input:SetPoint("TOPLEFT", 16, -64)
    -- read only: whatever is typed, the link comes back, selected
    d.input:SetScript("OnTextChanged", function(self, user)
        if user then
            self:SetText(d.url or "")
            self:HighlightText()
        end
    end)
    d.input:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    d.input:SetScript("OnEscapePressed", function() d:Hide() end)
    d.input:SetScript("OnEnterPressed", function() d:Hide() end)
    d.hint = UI.Text(d, 11, "dim")
    d.hint:SetPoint("TOPLEFT", 16, -100)
    d.hint:SetText(L["Ctrl+C to copy"])
    d.close = UI.Button(d, L["Close"], 10, 24, "default", function() d:Hide() end)
    d.close:FitText(28)
    d.close:SetPoint("BOTTOMRIGHT", -16, 14)
    tinsert(UISpecialFrames, "ForeverTradingLinkDialog")
    d:Hide()
    linkDialog = d
    return d
end

function FT.ShowLink(title, body, url)
    local d = LinkDialog()
    d.url = url
    d.title:SetText(title)
    d.body:SetText(body)
    d.input:SetText(url)
    d:Show()
    d:Raise()
    d.input:SetFocus()
    d.input:HighlightText()
end

function FT.ShowSupport()
    FT.ShowLink(L["Support ForeverTrading"], L["If the addon is useful to you - thank you for your support! Copy the link and open it in your browser:"],
        FT.URL_SUPPORT)
end

function FT.ShowGitHub()
    FT.ShowLink(L["ForeverTrading on GitHub"], L["Source code, releases and bug reports. Copy the link and open it in your browser:"],
        FT.URL_GITHUB)
end
