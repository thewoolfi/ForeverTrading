-- ForeverTrading: Selling page. On the left what you carry that the auction house takes, at market prices with
-- a signal; in the middle one item to post: the market (the cheapest listing, the fair price, the vendor's, the
-- signal), the quantity, the price per unit (the others' cheapest to begin with), how long, and what it
-- comes to - deposit, the auction house's cut, what you get - with warnings (under the vendor price, far under the fair one,
-- above the cheapest, a price jump or a fast fall). Post asks once more with everything. Its order book on the
-- right, live at the auction house.
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs.sell = T

local LEFT_W, RIGHT_W = 440, 232
local page, list, form, book, center, totalText
-- the chip that shows the items you never sell (FT.IsHidden)
local hiddenChip
-- My auctions: their list, its header, the detail of one, the buttons under the list
local olist, oform, viewSeg, bagsHeader, ownHeader, ownButtons
-- view: "bags" (post from your bags) or "owned" (your auctions); okey: the auction chosen
-- showHidden: the items you never sell shown too (to bring one back)
-- max: the quantity follows all there is of the item, until you type one
local state = { key = nil, search = "", auto = true, max = false, view = "bags", okey = nil, showHidden = false }
local entries = {}
-- the lists' orders by their columns (UI.Sorter): made with the page
local bagsSort, ownSort
-- a sell signal as a number to sort by: worth selling first, the strongest first
local SIGNAL_RANK = { SELL = 5, JUNK = 4, HOLD = 3, FAIR = 2, NODATA = 1 }
local function SignalRank(signal, strength)
    return (SIGNAL_RANK[signal] or 0) * 10 + (strength or 0)
end

-- goods by item; items that don't stack by their version (its copies are one row), not by the bag slot they are in
local function KeyOf(e)
    if e.gear then return e.key or e.guid or ((e.link or e.id) .. "@" .. e.bag .. ":" .. e.slot) end
    return e.id
end

local function Current()
    for _, e in ipairs(entries) do
        if KeyOf(e) == state.key then return e end
    end
    return nil
end

-- The key a row's prices are of: gear by its version ("of the Monkey": Variants.lua - at the auction house the game
-- tells it), goods by the item. nil: a version not seen on the auction house yet - no price (not another version's).
local function PK(e)
    if e.pkey == nil then
        local key, known = e.id, true
        if e.gear and e.link and FT.Var then key, known = FT.Var.ForSlot(e.bag, e.slot, e.id, e.link) end
        e.pkey = known and key or false
    end
    return e.pkey or nil
end

---------------------------------------------------------------------------
-- The bags
---------------------------------------------------------------------------
-- a row's price, worth and signal as they are now
local function Priced(e)
    local key = PK(e)
    -- (the cheapest lot's; with the guard on not that of lots far too cheap to count)
    local g = key and FT.Owned.Guard(key)
    local price = g and g.price or key and FT.Price(key)
    e.price = price
    e.value = price and price * e.count or nil
    e.hidden = FT.IsHidden(e.id)
    -- the same signal as the marks on the items in your bags (UI/Extras.lua); none for an item never sold
    if key and not e.hidden then
        e.signal, e.strength, e.reason = FT.An.HoldingSignal(key)
    else
        e.signal, e.strength, e.reason = "NODATA", 0, nil
    end
end

-- what all of it is worth, without the items you never sell
local function ShowWorth()
    local sum = 0
    for _, e in ipairs(entries) do
        if e.value and not e.hidden then sum = sum + e.value end
    end
    totalText:SetText(sum > 0 and string.format(L["worth %s"], FT.Money(sum, "short")) or "")
end

-- the rows of your bags: the items you never sell (FT.IsHidden) left out unless asked for, and how many were
local function Rows()
    entries = FT.BagItems()
    local out, hidden = {}, 0
    local search = state.search ~= "" and FT.Fold(state.search) or nil
    for _, e in ipairs(entries) do
        Priced(e)
        if e.hidden then hidden = hidden + 1 end
        local name = FT.Name(e.id)
        if (not e.hidden or state.showHidden) and (not search or (name and FT.Fold(name):find(search, 1, true))) then
            out[#out + 1] = e
        end
    end
    -- taken off to post again and back from the mail: first; then what you brought from the other auction house
    -- (the carry list) to sell here
    for _, e in ipairs(out) do
        e.repost = FT.Owned.Waiting(e.id) ~= nil
        local c = FT.Carry.Get(e.id)
        e.carry = (c and c.sell == FT.house) and c or nil
    end
    -- by the column clicked, else its own order: to post again, brought, then the most valuable
    if not (bagsSort and bagsSort:Sort(out)) then
        table.sort(out, function(a, b)
            if a.repost ~= b.repost then return a.repost end
            if (a.carry ~= nil) ~= (b.carry ~= nil) then return a.carry ~= nil end
            local va, vb = a.value or -1, b.value or -1
            if va ~= vb then return va > vb end
            if a.id ~= b.id then return a.id < b.id end
            return tostring(KeyOf(a)) < tostring(KeyOf(b))
        end)
    end
    return out, hidden
end

local function NameCell(row)
    local f = CreateFrame("Frame", nil, row)
    f:SetHeight(24)
    f.icon = UI.Icon(f, 18)
    f.icon:SetPoint("LEFT", 0, 0)
    f.text = UI.Text(f, 12, "text")
    f.text:SetPoint("LEFT", f.icon, "RIGHT", 6, 0)
    f.text:SetPoint("RIGHT", 0, 0)
    return f
end

local function BuildList(p)
    local panel = UI.Panel(p, "bg1", "line")
    panel:SetPoint("TOPLEFT", 8, -8)
    panel:SetPoint("BOTTOMLEFT", 8, 8)
    panel:SetWidth(LEFT_W)
    -- your bags or your auctions
    viewSeg = UI.Segmented(panel, { { "bags", L["Your bags"] }, { "owned", L["My auctions"] } }, function(v) T.SetView(v) end, 24)
    T.viewSeg = viewSeg
    viewSeg:SetPoint("TOPLEFT", 8, -7)
    viewSeg:SetValue(state.view)
    totalText = UI.Text(panel, 11, "dim", "RIGHT")
    totalText:SetPoint("TOPRIGHT", -12, -13)

    local search = UI.Input(panel, LEFT_W - 20 - 92, 26, L["Search item..."], function(text)
        state.search = text or ""
        FT.Debounce("sellSearch", 0.25, function() T.RefreshList() end)
    end)
    search:SetPoint("TOPLEFT", 10, -36)
    -- the items you never sell: how many, and shown on a click (to bring one back)
    hiddenChip = UI.Chip(panel, "", function()
        state.showHidden = not state.showHidden
        T.RefreshList()
    end)
    hiddenChip:SetPoint("LEFT", search, "RIGHT", 8, 0)
    hiddenChip:HookScript("OnEnter", function(self)
        UI.TipText(self, L["Items you never sell"], L["Right-click an item in the list (or Never sell in its form): it leaves this list, the sell signals and the bag marks. Click here to show them, to bring one back."])
    end)
    hiddenChip:HookScript("OnLeave", function() GameTooltip:Hide() end)
    UI.ClearButton(search, function()
        state.search = ""
        T.RefreshList()
    end)

    local cols = {
        UI.TypeSortColumn({ key = "name", title = L["Item"], width = "fill", sort = "name", make = NameCell, cellHeight = 24 }),
        { key = "count", title = L["Qty"], width = 42, justify = "RIGHT", sort = "count" },
        { key = "price", title = L["Price"], width = 84, justify = "RIGHT", sort = "price" },
        { key = "signal", title = L["Signal"], width = 80, justify = "CENTER", sort = "signal",
            make = function(row) return UI.Badge(row, 78, 18) end, cellHeight = 18 },
    }
    bagsSort = UI.ItemSorter("sell.bags", function(e) return e.id end, {
        keys = {
            name = function(e) return FT.Name(e.id) end,
            count = function(e) return e.count end,
            price = function(e) return e.price end,
            signal = function(e) return SignalRank(e.signal, e.strength) end,
        },
        text = { name = true },
        -- alike: the most valuable first, then one item's pieces of gear in a steady order
        tie = function(a, b)
            local va, vb = a.value or -1, b.value or -1
            if va ~= vb then return va > vb end
            if a.id ~= b.id then return a.id < b.id end
            return tostring(KeyOf(a)) < tostring(KeyOf(b))
        end,
        own = L["to post again and brought first, then the most valuable"],
    })
    local header = bagsSort:Header(panel, cols, function() T.RefreshList() end)
    header:SetPoint("TOPLEFT", 1, -70)
    header:SetPoint("TOPRIGHT", -1, -70)
    bagsHeader = header
    T.bagsHeader = header -- the tour points at it

    list = UI.List(panel, {
        rowHeight = 26,
        cols = cols,
        liveID = function(e) return PK(e) or e.id end,
        update = function(row, e)
            local c = row.cells.name
            c.icon:SetItem(e.id)
            -- an item that doesn't stack: its version shows ("of the Bear")
            c.text:SetText((e.gear and FT.LinkText(e.link, PK(e) or e.id) or FT.ItemText(e.id)) .. (e.repost and FT.C("accent", " " .. L["post again"]) or "")
                .. (e.carry and FT.C("accent", " " .. L["brought"]) or "") .. (e.hidden and FT.C("dim", " " .. L["never sold"]) or ""))
            row.cells.count:SetText(FT.Num(e.count))
            row.cells.price:SetText(e.price and FT.LotMoney(e.price) or FT.C("dim", "—"))
            row.cells.signal:Set(e.signal, nil, e.strength)
        end,
        isSelected = function(e) return KeyOf(e) == state.key end,
        onClick = function(e, button)
            -- a right click: never sold (off this list), or back on sale
            if button == "RightButton" then return T.ToggleHidden(e) end
            if UI.ItemClick(e.id) then return end
            T.Select(KeyOf(e))
        end,
        onEnter = function(row, e)
            UI.TipItem(row, e.id)
            GameTooltip:AddLine(" ")
            if e.value then
                GameTooltip:AddLine(string.format(L["You have %s: worth %s"], FT.Num(e.count), FT.Money(e.value)), 0.85, 0.87, 0.9)
            end
            -- why a vendor: the signal alone would be a riddle
            if e.signal == "JUNK" and e.reason then GameTooltip:AddLine(e.reason, 0.96, 0.27, 0.36, true) end
            GameTooltip:AddLine(e.hidden and L["Right click: back on sale."]
                or L["Right click: never sell it (it leaves this list, the sell signals and the bag marks)."], 0.6, 0.62, 0.66, true)
            GameTooltip:Show()
        end,
    })
    list:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
    list:SetPoint("BOTTOMRIGHT", -1, 4)
    T.BuildOwnedList(panel)
end

function T.RefreshList()
    if not list then return end
    if hiddenChip then hiddenChip:SetShown(false) end
    if state.view == "owned" then return T.RefreshOwned() end
    local rows, hidden = Rows()
    list:SetEmptyText(state.search ~= "" and L["Nothing matches"] or L["Nothing in your bags the auction house would take."])
    list:SetItems(bagsSort:Shown(rows), true)
    ShowWorth()
    -- the items never sold: the chip that shows them (none of them in your bags: no chip, and shown again as before)
    if hidden == 0 then state.showHidden = false end
    if hiddenChip then
        hiddenChip:SetLabel(string.format(L["Hidden: %d"], hidden))
        hiddenChip:SetOn(state.showHidden)
        hiddenChip:SetShown(hidden > 0)
    end
end

-- an item never sold, or back on sale (all its versions): said in chat
function T.ToggleHidden(e)
    if not e then return end
    local on = not FT.IsHidden(e.id)
    FT.SetHidden(e.id, on)
    local what = FT.ItemText(e.id, 40)
    if on then
        FT.Print(string.format(L["%s: never sold - off the Selling page, the sell signals and the bag marks. \"Hidden\" above the list shows it again."], what))
    else
        FT.Print(string.format(L["%s: back on sale."], what))
    end
    T.RefreshList()
    T.ShowForm(true)
end

---------------------------------------------------------------------------
-- The posting form
---------------------------------------------------------------------------
local function Label(f, text, x, y)
    local l = UI.Text(f, 11, "muted")
    l:SetPoint("TOPLEFT", x, y)
    l:SetText(text)
    return l
end

-- a market fact: its name, the value, a small line under it (how many, how old...)
local function Fact(f, label)
    local c = CreateFrame("Frame", nil, f)
    c:SetSize(120, 46)
    c.label = UI.Text(c, 10, "dim")
    c.label:SetPoint("TOPLEFT", 0, 0)
    c.label:SetText(label)
    c.value = UI.Text(c, 13, "text")
    c.value:SetPoint("TOPLEFT", 0, -15)
    c.sub = UI.Text(c, 10, "dim")
    c.sub:SetPoint("TOPLEFT", 0, -32)
    function c:Fit(w)
        self:SetWidth(w)
        self.label:SetWidth(w)
        self.value:SetWidth(w)
        self.sub:SetWidth(w)
    end
    return c
end

local function SumLine(f, label, y, big)
    local l = UI.Text(f, 12, big and "text" or "muted")
    l:SetPoint("TOPLEFT", 16, y)
    l:SetText(label)
    local v = UI.Text(f, big and 15 or 13, "text", "RIGHT")
    v:SetPoint("TOPRIGHT", -16, y + (big and 1 or 0))
    return v
end

local function BuildForm(p)
    local f = UI.Panel(p, "bg1", "line")
    form = f
    f.icon = UI.Icon(f, 40)
    f.icon:SetPoint("TOPLEFT", 16, -14)
    f.icon:EnableMouse(true)
    f.icon:SetScript("OnEnter", function(self)
        local e = Current()
        if e then UI.TipItem(self, e.id) end
    end)
    f.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- never sell it (it leaves the list), or back on sale
    f.hide = UI.Button(f, L["Never sell"], 10, 22, "ghost", function() T.ToggleHidden(Current()) end)
    f.hide:SetPoint("TOPRIGHT", -16, -14)
    f.name = UI.Text(f, 16, "text")
    f.name:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, -2)
    f.name:SetPoint("RIGHT", f.hide, "LEFT", -10, 0)
    f.sub = UI.Text(f, 11, "dim")
    f.sub:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -6)
    f.sub:SetPoint("RIGHT", f, "RIGHT", -16, 0)

    -- the market
    f.marketTitle = UI.Text(f, 12, "accent")
    f.marketTitle:SetPoint("TOPLEFT", 16, -70)
    f.marketTitle:SetText(L["Market"])
    f.best = Fact(f, L["Cheapest listed"])
    f.fair = Fact(f, L["Fair price"])
    f.vendor = Fact(f, L["Vendor pays"])
    f.badge = UI.Badge(f, 84, 18)
    f.badge:SetPoint("TOPLEFT", 16, -144)
    f.reason = UI.Text(f, 11, "muted")
    f.reason:SetPoint("LEFT", f.badge, "RIGHT", 10, 0)
    f.reason:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    local sep1 = UI.HLine(f, "line")
    sep1:SetPoint("TOPLEFT", 1, -172)
    sep1:SetPoint("TOPRIGHT", -1, -172)

    -- quantity
    Label(f, L["Quantity"], 16, -190)
    f.qty = UI.Input(f, 70, 24, "", function()
        state.max = false -- typed: for this item only
        T.UpdateSummary()
    end)
    f.qty:SetNumeric(true)
    -- a click into the box selects its number: the one typed takes its place (5 over 57 is 5, not 575)
    f.qty:HookScript("OnEditFocusGained", function(self) self:HighlightText() end)
    f.qty:HookScript("OnEditFocusLost", function(self) self:HighlightText(0, 0) end)
    f.qty:SetPoint("TOPLEFT", 170, -185)
    f.qtyOf = UI.Text(f, 11, "dim")
    f.qtyOf:SetPoint("LEFT", f.qty, "RIGHT", 8, 0)
    -- a switch, remembered: lit, the box holds all there is of this item and of every one picked after it
    f.max = UI.Button(f, L["Max"], 10, 22, "default", function()
        state.max = not state.max
        FT.S.sellMax = state.max
        if not state.max then f.qty:SetValue("1") end
        T.UpdateSummary()
    end)
    f.max:FitText(20)
    f.max:SetTip(L["Max"], L["All you have in your bags, for this item and every one you pick after it, until you click again: then they start with one. A quantity you type counts for that item only. Kept between sessions."])
    f.max:SetPoint("LEFT", f.qtyOf, "RIGHT", 10, 0)

    -- price per unit
    Label(f, L["Price per unit"], 16, -226)
    f.price = UI.MoneyInput(f, function() T.UpdateSummary() end)
    f.price:SetPoint("TOPLEFT", 170, -221)
    for _, box in ipairs(f.price.boxes) do
        box:HookScript("OnTextChanged", function(_, user)
            if user then state.auto = false end
            T.UpdateSummary()
        end)
    end
    -- the price in one click: a copper under the others' cheapest, the same as the cheapest, the fair price
    f.under = UI.Button(f, string.format(L["1%s under"], FT.COIN.copper), 10, 22, "default", function() T.SetPrice("under") end)
    f.under:FitText(20)
    f.under:SetPoint("TOPLEFT", 170, -252)
    f.under:SetTip(L["A copper under the others' cheapest"], L["Hardly ever needed: at the same price the auction house sells the lot posted later first. A copper less only brings the price down for everyone."])
    f.same = UI.Button(f, L["At the cheapest"], 10, 22, "default", function() T.SetPrice("same") end)
    f.same:FitText(20)
    f.same:SetPoint("LEFT", f.under, "RIGHT", 6, 0)
    f.same:SetTip(L["At the cheapest"], L["The same price as the cheapest listing now, yours or somebody's: the lot posted later sells first."])
    f.fairBtn = UI.Button(f, L["Fair price"], 10, 22, "default", function() T.SetPrice("fair") end)
    f.fairBtn:FitText(20)
    f.fairBtn:SetPoint("LEFT", f.same, "RIGHT", 6, 0)
    f.fairBtn:SetTip(L["Fair price"], L["The median of the last days' prices, weighted by how many were listed and how recent."])

    -- how long
    Label(f, L["Duration"], 16, -292)
    local lengths = {}
    for i = 1, 3 do lengths[i] = { i, string.format(L["%dh"], FT.Sell.Hours(i)) } end
    f.dur = UI.Segmented(f, lengths, function(v)
        FT.S.sellDuration = v
        -- how dear a deposit is weighs in the signal "to a vendor": in the list, on the badge, on the marks in the bags
        FT.Fire("FT_DURATION_CHANGED")
        T.RefreshList()
        T.ShowForm(true)
    end)
    f.dur:SetPoint("TOPLEFT", 170, -288)
    local sep2 = UI.HLine(f, "line")
    sep2:SetPoint("TOPLEFT", 1, -320)
    sep2:SetPoint("TOPRIGHT", -1, -320)

    -- what it comes to
    f.total = SumLine(f, L["For all"], -334)
    f.deposit = SumLine(f, L["Deposit (back when it sells)"], -354)
    f.cut = SumLine(f, L["Auction house cut"], -374)
    f.net = SumLine(f, L["You get"], -398, true)

    f.warn = UI.Text(f, 11, "accent")
    f.warn:SetPoint("TOPLEFT", 16, -428)
    f.warn:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    if f.warn.SetWordWrap then f.warn:SetWordWrap(true) end
    f.warn:SetJustifyV("TOP")

    f.post = UI.Button(f, L["Post"], 10, 30, "primary", function() T.Post() end)
    UI.SetFont(f.post.label, 13)
    f.post:FitText(40)
    f.post:SetPoint("BOTTOMRIGHT", -16, 16)
    f.hint = UI.Text(f, 10, "dim")
    f.hint:SetPoint("BOTTOMLEFT", 16, 24)
    f.hint:SetPoint("RIGHT", f.post, "LEFT", -12, 0)
    f.hint:SetText(L["Post asks once more with everything before anything happens."])
    -- the warnings take the room down to the button
    f.warn:SetPoint("BOTTOM", f.post, "TOP", 0, 10)

    UI.OnSize(f, function(self, w)
        local cw = math.floor((w - 32) / 3)
        for i, c in ipairs({ self.best, self.fair, self.vendor }) do
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", 16 + (i - 1) * cw, -92)
            c:Fit(cw - 8)
        end
    end)

    f.empty = UI.EmptyState(f, L["Pick an item"], L["What you carry is on the left: pick one to post it."])
    f.empty:SetPoint("CENTER")
end

-- the most that can go in one posting: stackable goods all your stacks; anything else one item per auction
-- how many can go in one posting: goods all their stacks; items that don't stack all their copies alike (each its
-- own auction - as many as the auction house says it would take); other items one
-- Several at once only of this version: the auction house takes the copies of a posting by itself, and where it would
-- take more than this version has (it counts other versions alike: "of the Monkey" and "of the Eagle"), they would go
-- at this one's price - one at a time then (T.OneByOne)
function T.OneByOne(e)
    if not (e and e.gear and (e.count or 1) >= 1) then return false end
    local can = FT.Sell.AvailableCount(FT.Sell.Location(e.bag, e.slot))
    return can ~= nil and can > (e.count or 1)
end

function T.MaxQty(e)
    local loc = FT.Sell.Location(e.bag, e.slot)
    if e.gear then
        if T.OneByOne(e) then return 1 end
        local n = e.count or 1
        local can = FT.Sell.AvailableCount(loc)
        if can and can > 0 then n = math.min(n, can) end
        return math.max(1, n)
    end
    if FT.Sell.Kind(loc) == "item" then return 1 end
    return e.count
end

-- what is listed (FT.Owned.Market); with the guard on the others' first lot that counts, a lot or two before it left out
local function MarketOf(key, g)
    local m = FT.Owned.Market(key, g and g.counts)
    if m and m.low and g and g.price and g.price > m.low then m.low = g.price end
    return m
end

-- The price of a posting (gear: of its version; a version not seen: none). To begin with (how: nil) the others' cheapest,
-- the same price: at one price the auction house sells the lot posted later first - going under it brings nothing, and
-- under your own lots least of all. When the cheapest is yours: the fair price as far as it is between yours and the
-- others' (their only lot may be at a wild price), when only yours are listed: as yours. A button: a copper under the
-- others' cheapest ("under"), as the cheapest, whoever's it is ("same"), the fair price ("fair"). None listed: the fair
-- price, else the last one known. With the guard on (FT.Owned.Guard) lots far too cheap don't count, and when most of what is
-- listed is that cheap there is no price to begin with: it is yours to say, a button does it.
local function Suggestion(e, how)
    local key = PK(e)
    if not key then return nil end
    local g = FT.Owned.Guard(key)
    if g and g.most and not how then return nil end
    local fair = g and g.usual or FT.An.Stats(key).fair
    local m = how ~= "fair" and MarketOf(key, g) or nil
    if not (m and (m.low or m.mine)) then return FT.Sell.Price(fair or (FT.Price(key))) end
    if how == "same" then return FT.Sell.Price(m.mine or m.low) end
    if how == "under" then return FT.Sell.Price(m.low and m.low - 1 or m.mine) end
    if m.mine and m.low and m.mine < m.low then
        return FT.Sell.Price(math.max(m.mine, math.min(m.low, fair or m.mine)))
    end
    return FT.Sell.Price(m.low or m.mine)
end

-- what you get of a sale: the auction house keeps its cut, whole coppers
local function Net(total)
    return total - math.floor(total * FT.Cut())
end

-- the lots the guard passed over, or that most of what is listed is that cheap. empty: no price is set yet
local function Passed(g, empty)
    if not g.most and g.byVendor then
        return string.format(L["Passed over: %s pcs from %s - a vendor pays more (%s)."], FT.Num(g.skipped), FT.LotMoney(g.from), FT.LotMoney(g.vendor))
    elseif not g.most then
        return string.format(L["Passed over as far too cheap: %s pcs from %s (a bait or a slip)."], FT.Num(g.skipped), FT.LotMoney(g.from))
    end
    local against = g.byVendor and string.format(L["a vendor pays %s"], FT.LotMoney(g.vendor)) or string.format(L["the usual price is %s"], FT.LotMoney(math.floor(g.usual + 0.5)))
    local text = g.skipped > 0 and string.format(L["Most of what is listed is far too cheap: %s pcs from %s, %s."], FT.Num(g.skipped), FT.LotMoney(g.from), against)
        or string.format(L["The cheapest lot is far too cheap: %s, %s. How many there are isn't known yet."], FT.LotMoney(g.from), against)
    return text .. (empty and " " .. L["Set the price yourself."] or "")
end

-- what to watch out for at this price; severe: a reason to slow the click down; low: far too cheap, by the guard (T.Post)
local function Warnings(e, unit, qty)
    local warns, severe = {}, false
    local key = PK(e)
    local g = key and FT.Owned.Guard(key) or nil
    if not (unit and unit > 0) then
        if g and g.most then warns[1] = FT.C("accent", Passed(g, true)) end
        return warns, severe, false
    end
    if not key then
        warns[#warns + 1] = FT.C("accent", L["This version hasn't been seen on the auction house yet: no price of it (another version's is another price)."])
        return warns, severe, false
    end
    local _, t, _, _, gone = FT.Price(key)
    local s = FT.An.Stats(key)
    local vendor = FT.VendorSell(e.id)
    local net = unit * (1 - FT.Cut())
    -- far too cheap: said once, in what you would lose
    local low = g ~= nil and unit < g.floor
    if low then
        local n, each = math.max(1, qty or 1), math.floor((g.usual or 0) + 0.5)
        local got, usual, pays = Net(unit * n), Net(each * n), (g.vendor or 0) * n
        if usual >= pays and unit < g.usual * g.share then
            warns[#warns + 1] = FT.C("down", string.format(L["Far too cheap: you would get %s, at the usual price (%s each) %s."], FT.Money(got),
                FT.LotMoney(each), FT.Money(usual)))
        else
            warns[#warns + 1] = FT.C("down", string.format(L["Far too cheap: you would get %s, a vendor pays %s at once."], FT.Money(got), FT.Money(pays)))
        end
        severe = true
    end
    if g and (g.most or g.price and not low) then warns[#warns + 1] = FT.C("accent", Passed(g)) end
    -- (what follows goes by the lots that count)
    s = FT.An.Selling(s, key)
    local fair = s.fair
    if low then -- (said)
    elseif vendor and vendor > 0 and net < vendor then
        warns[#warns + 1] = FT.C("down", string.format(L["Less than a vendor pays (%s each, no cut, no waiting)."], FT.LotMoney(vendor)))
        severe = true
    elseif vendor and vendor > 0 and net - vendor <= vendor * FT.DepositShare(nil, 1) then
        warns[#warns + 1] = FT.C("accent", string.format(L["Hardly more than a vendor pays (%s each, no cut, no waiting)."], FT.LotMoney(vendor)))
    end
    -- it keeps coming back: what that cost, what a sale would bring over the vendor, and the next deposit
    local v = FT.An.ToVendor(key, s)
    if v and v.why == "back" then
        warns[#warns + 1] = FT.C("down", string.format(L["It came back unsold, times in a row: %d (up for %s h in all, deposits lost: %s). A sale would bring %s each over a vendor's price, one more deposit is %s: better to a vendor with it."],
            v.back.n, FT.Num(math.floor(v.back.hours + 0.5)), (v.back.sure and "" or "~") .. FT.LotMoney(v.back.lost),
            FT.LotMoney(math.floor(math.max(0, v.gain) + 0.5)), FT.LotMoney(math.floor(v.deposit + 0.5))))
        severe = true
    end
    if fair and unit < fair * 0.8 and not low then
        warns[#warns + 1] = FT.C("down", string.format(L["%s under the fair price (%s)."], (FT.Pct(1 - unit / fair, true):gsub("^%+", "")),
            FT.LotMoney(math.floor(fair + 0.5))))
        severe = true
    end
    -- far above what buyers pay (TSM): the lots listed may all be dear, and none of them sell
    local paid = FT.An.PaidUnder(s, unit)
    if paid then
        warns[#warns + 1] = FT.C("accent", string.format(L["%.1f times what buyers pay on average in the region (~%s, TSM): it may not sell."],
            unit / paid, FT.LotMoney(paid)))
    end
    -- your own lots: under them while nobody else is; over them, up to the others' (what comes first is yours too)
    local m = not gone and MarketOf(key, g) or nil
    if m and m.mine and unit < m.mine then
        warns[#warns + 1] = FT.C("down", string.format(L["Under your own lot (%s), and nobody else is under it. At the same price this one sells first anyway."], FT.LotMoney(m.mine)))
    elseif m and m.mine and unit > m.mine and not (m.low and unit > m.low) then
        warns[#warns + 1] = FT.C("muted", string.format(L["The cheapest lot is your own (%s): it sells first, then this one."], FT.LotMoney(m.mine)))
    end
    if m and m.low and unit > m.low then
        warns[#warns + 1] = FT.C("accent", string.format(L["Dearer than the cheapest listing (%s): yours sells after it."], FT.LotMoney(m.low)))
    end
    if s.spike then
        warns[#warns + 1] = FT.C("accent", string.format(L["A price jump right now (buyout?): the fair price is ~%s - it may not last."], FT.LotMoney(s.fair)))
    elseif s.falling then
        warns[#warns + 1] = FT.C("down", string.format(L["The price is falling fast: %s vs its fair price."], FT.Pct(s.price / s.fair - 1, true)))
        severe = true
    end
    -- the competition: since the last check, and against what is usual
    if s.dropped and not s.falling and not (g and g.price) then
        warns[#warns + 1] = FT.C("accent", string.format(L["The price went %s since the check %s: others undercut."], FT.Pct(s.sinceP, true), FT.Ago(s.prev.t)))
    end
    if s.flood then
        warns[#warns + 1] = FT.C("accent", string.format(L["Flooded: %s listed, usually ~%s - it may sell slowly, and undercuts come."],
            FT.Num(s.listed), FT.Num(math.floor(s.typicalQ + 0.5))))
    end
    if s.crowd then
        warns[#warns + 1] = FT.C("accent", string.format(L["More sellers than usual: %d, usually ~%d - expect undercuts."],
            s.sellersNow, math.floor(s.typicalS + 0.5)))
    end
    -- the market as last seen, not right now
    if t and time() - t > 1800 then
        warns[#warns + 1] = FT.C("accent", string.format(L["The market prices are from %s: wait for the live update at the auction house."], FT.Ago(t)))
    end
    return warns, severe, low
end

function T.SetPrice(how)
    local e = Current()
    if not e then return end
    if how then state.auto = false end
    local price = Suggestion(e, how)
    form.price:SetValue(price)
    T.UpdateSummary()
end

local function Shown(show)
    local f = form
    for _, r in ipairs({ f.icon, f.name, f.sub, f.marketTitle, f.best, f.fair, f.vendor, f.badge, f.reason, f.qty, f.qtyOf,
        f.max, f.price, f.under, f.same, f.fairBtn, f.dur, f.total, f.deposit, f.cut, f.net, f.warn, f.post, f.hint, f.hide }) do
        r:SetShown(show)
    end
    f.empty:SetShown(not show)
end

-- the market facts of the item (live: they follow the auction house)
local function Facts(e)
    local f = form
    local key = PK(e)
    local p, t, _, listed, gone
    local s = {}
    if key then
        p, t, _, listed, gone = FT.Price(key)
        s = FT.An.Stats(key)
    end
    if p and not gone then
        f.best.value:SetText(FT.LotMoney(p))
        local parts = {}
        -- the cheapest is yours: said in place of how many are listed (there is room for one)
        local m = FT.Owned.Market(key)
        if m and m.mine and m.mine <= math.ceil(p) then
            parts[#parts + 1] = FT.C("accent", m.low == m.mine and L["yours too"] or L["your lot"])
        elseif s.low then
            -- a cheaper lot or two that aren't the price (its age: no room)
            parts[#parts + 1] = FT.C("accent", string.format(L["a lot at %s aside"], FT.LotMoney(s.low)))
            t = nil
        elseif listed then
            parts[#parts + 1] = FT.Num(listed) .. " " .. L["pcs"]
        end
        if t then parts[#parts + 1] = FT.Ago(t) end
        f.best.sub:SetText(table.concat(parts, "  ||  "))
    else
        f.best.value:SetText(FT.C("dim", L["none listed"]))
        f.best.sub:SetText("")
    end
    local fair = key and FT.An.Selling(s, key).fair
    f.fair.value:SetText(fair and FT.LotMoney(math.floor(fair + 0.5)) or FT.C("dim", "—"))
    f.fair.sub:SetText(fair and L["of the last days"] or "")
    local vendor = FT.VendorSell(e.id)
    f.vendor.value:SetText(vendor and vendor > 0 and FT.LotMoney(vendor) or FT.C("dim", "—"))
    f.vendor.sub:SetText(vendor and vendor > 0 and L["no cut, no waiting"] or "")
    local sig, strength, reason = FT.An.SellSignal(s, key)
    f.badge:Set(sig, nil, strength)
    f.reason:SetText(reason or "")
end

-- keep: the same item again (a refresh) - what you typed stays
function T.ShowForm(keep)
    if not form then return end
    if oform then oform:SetShown(state.view == "owned") end
    form:SetShown(state.view ~= "owned")
    if state.view == "owned" then return T.ShowOwned() end
    local e = Current()
    if not e then
        Shown(false)
        book:SetItem(nil)
        return
    end
    Shown(true)
    local f = form
    f.hide:SetLabel(FT.IsHidden(e.id) and L["Back on sale"] or L["Never sell"])
    f.hide:FitText(22)
    f.icon:SetItem(e.id)
    f.name:SetText(e.gear and FT.LinkText(e.link, PK(e) or e.id, 40) or FT.ItemText(e.id, 40))
    local kind = FT.Sell.Kind(FT.Sell.Location(e.bag, e.slot))
    local parts = { string.format(L["in your bags: %s"], FT.Num(e.count)) }
    if e.gear and e.count > 1 and T.OneByOne(e) then
        parts[#parts + 1] = L["one at a time: other versions of it in your bags"]
    elseif e.gear and e.count > 1 then
        parts[#parts + 1] = L["several at once, each its own auction"]
    elseif e.gear or kind == "item" then
        parts[#parts + 1] = L["posted one at a time"]
    else
        parts[#parts + 1] = L["all your stacks in one posting"]
    end
    -- brought from the other auction house (the carry list): what it cost there, what the deal counted on here
    local carry = FT.Carry.Get(e.id)
    if carry and carry.sell == FT.house and carry.unit and carry.target then
        parts[#parts + 1] = FT.C("accent", string.format(L["bought at %s for %s each: list at ~%s"], FT.House.Name(carry.buy),
            FT.LotMoney(math.floor(carry.unit + 0.5)), FT.LotMoney(math.floor(carry.target + 0.5))))
    end
    f.sub:SetText(table.concat(parts, FT.C("dim", "  ||  ")))
    Facts(e)
    local max = T.MaxQty(e)
    f.qtyOf:SetText(string.format(L["of %s"], FT.Num(max)))
    if f.qty.SetEnabled then f.qty:SetEnabled(max > 1) end
    f.max:SetShown(max > 1)
    if not keep then
        state.auto = true
        state.max = FT.S.sellMax
        f.qty:SetValue("1")
        f.dur:SetValue(FT.S.sellDuration or 2)
        T.SetPrice(nil)
    else
        local qty = tonumber(f.qty:GetText()) or 0
        if qty > max then f.qty:SetValue(tostring(max)) end
        -- the price follows the market until you change it
        if state.auto then T.SetPrice(nil) end
    end
    book:SetItem(PK(e) or e.id)
    T.UpdateSummary()
end

-- what the posting comes to, and what to watch out for
function T.UpdateSummary()
    local f = form
    local e = Current()
    if not (f and e) then return end
    local max = T.MaxQty(e)
    local typed = tonumber(f.qty:GetText()) or 0
    -- Max on: the box follows all there is; more than there is: it shows the most (not while you type)
    if (state.max and typed ~= max) or (typed > max and not f.qty:HasFocus()) then
        f.qty:SetValue(tostring(max))
        typed = max
    end
    f.max:SetActive(state.max)
    local qty = math.min(typed, max)
    local unit = f.price:GetValue()
    local dur = f.dur.value or FT.S.sellDuration or 2
    local loc = FT.Sell.Location(e.bag, e.slot)
    local kind = FT.Sell.Kind(loc) or (e.gear and "item" or "commodity")
    local total = unit and unit * qty or nil
    local cut = total and math.floor(total * FT.Cut())
    local deposit = qty > 0 and FT.Sell.Deposit(kind, e.id, loc, dur, qty) or nil
    if deposit then FT.LearnDeposit(e.id, qty, dur, deposit) end
    f.total:SetText(total and FT.Money(total) or FT.C("dim", "—"))
    f.deposit:SetText(deposit and FT.Money(deposit) or FT.C("dim", "—"))
    f.cut:SetText(cut and FT.Money(cut) or FT.C("dim", "—"))
    f.net:SetText(total and FT.C("up", FT.Money(total - cut)) or FT.C("dim", "—"))

    local warns, _, low = Warnings(e, unit, qty)
    f.warn:SetText(table.concat(warns, "\n"))
    -- far too cheap: the button says what it takes
    if (f.tooLow or false) ~= low then
        f.tooLow = low
        f.post.style = UI.ButtonStyle(low and "down" or "primary")
        f.post:SetLabel(low and L["Post: Shift+click"] or L["Post"])
        f.post:FitText(40)
        f.hint:SetText(low and L["Far too cheap: only with Shift held down."] or L["Post asks once more with everything before anything happens."])
    end

    local never = FT.IsHidden(e.id)
    local can = FT.Sell.Possible() and unit and unit > 0 and qty > 0 and not FT.Sell.Busy() and not FT.Buy.Busy() and not never
    f.post:SetUsable(can and true or false)
    if never then
        f.post:SetTip(L["Post"], L["You never sell this item: press Back on sale to post it."])
    elseif not FT.Sell.Possible() then
        f.post:SetTip(L["Post"], FT.House.Why(L["Talk to an auctioneer to sell."]))
    elseif low then
        f.post:SetTip(L["Post: Shift+click"], L["A price this low isn't posted by a plain click: hold Shift down and click, if that is what you want. Settings > Prices."])
    else
        f.post:SetTip(L["Post"], L["Post asks once more with everything before anything happens."])
    end
end

-- the bag slot of the entry as it is now (things move in bags): the same item - for one that doesn't stack a copy of
-- the same version
local function FindLocation(e)
    for _, s in ipairs(e.slots) do
        local l = FT.Sell.Location(s[1], s[2])
        if l and (not (C_Item and C_Item.GetItemID) or C_Item.GetItemID(l) == e.id) then
            if not e.gear then return l end
            local link = C_Item and C_Item.GetItemLink and C_Item.GetItemLink(l)
            if not (link and e.key) or ("v:" .. FT.VersionKey(e.id, link)) == e.key then return l end
        end
    end
    return nil
end

function T.Post()
    local e = Current()
    FT.Debug("sell: Post pressed, entry", e and e.id, e and e.count)
    if not e then return end
    local loc = FindLocation(e)
    if not loc then
        FT.Print(L["The item isn't in that bag slot any more."])
        T.Refresh()
        return
    end
    local kind = FT.Sell.Kind(loc)
    FT.Debug("sell: kind", kind, "valid", FT.Sell.Valid(loc))
    if not kind or not FT.Sell.Valid(loc) then
        FT.Print(L["The auction house doesn't take this item."])
        return
    end
    -- goods by quantity; copies of an item that doesn't stack several at once (each its own auction); others one
    local qty = (kind == "commodity" or e.gear) and math.min(tonumber(form.qty:GetText()) or 0, T.MaxQty(e)) or 1
    local unit = FT.Sell.Price(form.price:GetValue())
    local dur = form.dur.value or FT.S.sellDuration or 2
    FT.Debug("sell: qty", qty, "unit", unit, "duration", dur)
    if not (unit and unit > 0 and qty > 0) then return end
    local warnings, severe, low = Warnings(e, unit, qty)
    -- far too cheap: not by a plain click, a soft sound instead (with Shift it is meant: no waiting then)
    if low and not IsShiftKeyDown() then
        FT.Debug("sell: far too cheap, no Shift")
        pcall(PlaySound, (SOUNDKIT and SOUNDKIT.LFG_DENIED) or 17341)
        return
    end
    -- what the question shows comes from the slot itself (its link, its GUID)
    local link = C_Item and C_Item.GetItemLink and C_Item.GetItemLink(loc) or e.link
    local guid
    if kind ~= "commodity" and C_Item and C_Item.GetItemGUID then
        local ok, g = pcall(C_Item.GetItemGUID, loc)
        if ok then guid = g end
    end
    FT.Sell.Post({
        kind = kind, itemID = e.id, key = PK(e), loc = loc, guid = guid, qty = qty, unit = unit, duration = dur, link = link,
        deposit = FT.Sell.Deposit(kind, e.id, loc, dur, qty), warnings = warnings, severe = severe and not low, low = low,
        multi = kind ~= "commodity" and qty > 1,
    })
end

-- a posting started, done or cancelled: the Post button follows
FT.On("FT_SELL_STATE", function() if form and form:IsVisible() then T.UpdateSummary() end end)
-- a letter of the auction house read (a lot came back unsold, or sold): the signals follow
FT.On("FT_JOURNAL_CHANGED", function()
    if page and page:IsVisible() and state.view ~= "owned" then
        T.RefreshList()
        T.ShowForm(true)
    end
end)
-- the carry list changed: what you brought shows
FT.On("FT_CARRY_CHANGED", function()
    if page and page:IsVisible() and state.view ~= "owned" then
        T.RefreshList()
        T.ShowForm(true)
    end
end)

---------------------------------------------------------------------------
-- Page
---------------------------------------------------------------------------
function T.Build(p)
    page = p
    BuildList(p)
    center = CreateFrame("Frame", nil, p)
    BuildForm(center)
    form:SetAllPoints(center)
    T.BuildOwnedForm(center)
    oform:SetAllPoints(center)
    oform:Hide()
    book = UI.OrderBook(p)
    book:SetPoint("TOPRIGHT", -8, -8)
    book:SetPoint("BOTTOMRIGHT", -8, 8)
    book:SetWidth(RIGHT_W)
    T.OnLayout()
end

-- the compact window: no order book on the side
function T.OnLayout()
    if not page then return end
    local compact = FT.Compact()
    book:SetShown(not compact)
    center:ClearAllPoints()
    center:SetPoint("TOPLEFT", LEFT_W + 18, -8)
    center:SetPoint("BOTTOMRIGHT", compact and -8 or -(RIGHT_W + 18), 8)
end

function T.Select(key)
    state.key = key
    if list then list:Refresh() end
    T.ShowForm(false)
    local e = Current()
    if e then
        FT.Hist.Viewed(e.id)
        FT.Scanner.LiveNow(PK(e) or e.id)
    end
end

function T.Refresh()
    T.RefreshList()
    if state.key and not Current() then state.key = nil end
    T.ShowForm(true)
end

T.OnShow = T.Refresh

-- open an item to sell (from elsewhere): the Selling page with it chosen
function FT.OpenSell(itemID)
    FT.Show("sell")
    for _, e in ipairs(entries) do
        if e.id == itemID then
            T.Select(KeyOf(e))
            return
        end
    end
end

-- open an item to sell by the bag slot it is in: the Selling page (your bags) with it chosen; false: not there
function FT.OpenSellSlot(bag, slot)
    FT.Show("sell")
    if state.view ~= "bags" and T.SetView then T.SetView("bags") end
    for _, e in ipairs(entries) do
        for _, s in ipairs(e.slots or {}) do
            if s[1] == bag and s[2] == slot then
                T.Select(KeyOf(e))
                return true
            end
        end
    end
    return false
end

-- A right-click on an item in your bags at the auction house puts it into the game's selling window (its own code,
-- as without ForeverTrading). That window hidden behind ForeverTrading (Settings: ForeverTrading in its place), the
-- item went there unseen - and wasn't used (a recipe not learned): the Selling page opens with it instead, and a line
-- (once a session) says why. A post-hook: the game's code runs as it would.
local toldRightClick = false
local function OnGamePostItem(_, itemLocation)
    if not (FT.GameAHHidden and FT.GameAHHidden()) then return end
    if not (type(itemLocation) == "table" and itemLocation.IsBagAndSlot and itemLocation:IsBagAndSlot()) then return end
    local ok, valid = pcall(C_AuctionHouse.IsSellItemValid, itemLocation, false)
    if not (ok and valid) then return end
    local bag, slot = itemLocation:GetBagAndSlot()
    -- after the game's click, outside its code
    C_Timer.After(0, function()
        FT.OpenSellSlot(bag, slot)
        if not toldRightClick then
            toldRightClick = true
            FT.Print(L["At the auction house a right-click on an item in your bags puts it up for sale, as in the game's own window: it is on the Selling page now. To use the item - learn a recipe, open a bag - close the auction house (ForeverTrading's window) first."])
        end
    end)
end
T.OnGamePostItem = OnGamePostItem

local hookedPost = false
local function HookPostItem()
    local f = AuctionHouseFrame
    if hookedPost or not (f and type(f.SetPostItem) == "function" and hooksecurefunc) then return end
    hookedPost = true
    hooksecurefunc(f, "SetPostItem", OnGamePostItem)
end
FT.On("ADDON_LOADED", function(name) if name == "Blizzard_AuctionHouseUI" then HookPostItem() end end)
FT.On("AUCTION_HOUSE_SHOW", HookPostItem)
FT.On("FT_READY", HookPostItem)

-- kept live at the auction house: the item you are posting (or the auction you look at)
function T.LiveItem()
    if state.view == "owned" then
        local a = oform and oform:IsVisible() and T.CurrentOwned()
        return a and FT.Owned.Key(a) or nil
    end
    local e = form and form:IsVisible() and Current()
    return e and (PK(e) or e.id) or nil
end

-- a live price (id), or the auction house opened or closed (nil)
function T.OnLive(_, id)
    if state.view == "owned" then
        -- who is cheaper now: told anew, not as it was when the page was opened
        if olist then T.RefreshOwned() end
        local a = T.CurrentOwned()
        if a and (id == nil or id == a.itemID or id == FT.Owned.Key(a)) then T.ShowOwned() end
        return
    end
    local e = Current()
    -- (the rows stay in their places)
    for _, x in ipairs(entries) do
        if id == nil or id == x.id or id == PK(x) then Priced(x) end
    end
    if list then
        list:Refresh()
        ShowWorth()
    end
    if e and (id == nil or id == e.id or id == PK(e)) then
        Facts(e)
        if state.auto then T.SetPrice(nil) end
        book:SetItem(PK(e) or e.id)
        T.UpdateSummary()
    end
end

-- names and colours of items have come. One in your bags was still being loaded: its version, its price, its row are told
-- now - the row chosen stays the one of that bag slot
function T.OnItems()
    if olist then olist:Refresh() end
    if state.view == "owned" then
        if oform and oform:IsVisible() then T.ShowOwned() end
        return
    end
    local loading, was = false, Current()
    for _, e in ipairs(entries) do loading = loading or e.loading end
    if not loading then
        if list then list:Refresh() end
        return
    end
    T.RefreshList()
    if was and not Current() then
        state.key = nil
        for _, e in ipairs(entries) do
            for _, s in ipairs(e.slots) do
                if s[1] == was.bag and s[2] == was.slot and e.id == was.id then state.key = KeyOf(e) end
            end
        end
        if list then list:Refresh() end
    end
    T.ShowForm(true)
end

---------------------------------------------------------------------------
-- My auctions
---------------------------------------------------------------------------
local BANDS = { [0] = "under 30 min", [1] = "30 min - 2 h", [2] = "2 - 8 h", [3] = "8 - 24 h" }

-- how long it has left: the seconds when the server tells them (counted on from when it was read), else a band
local function TimeLeft(a, readAt)
    if a.sold then return FT.C("up", L["sold"]) end
    if a.seconds and a.seconds > 0 then
        -- counted from when it was read (or posted, for one added at once)
        local from = a.at or readAt
        local left = a.seconds - (from and (time() - from) or 0)
        if left <= 0 then return FT.C("dim", L["ended?"]) end
        local h, m = math.floor(left / 3600), math.floor(left % 3600 / 60)
        if h > 0 then return string.format(L["%dh %dm"], h, m) end
        return string.format(L["%dm"], m)
    end
    local band = a.timeLeft and BANDS[a.timeLeft]
    return band and L[band] or FT.C("dim", "—")
end

-- the auction chosen: by its row (FT.Owned.RowKey - a part of it sold and the part still up are two)
function T.CurrentOwned()
    local items = FT.Owned.List()
    for _, a in ipairs(items) do
        if FT.Owned.RowKey(a) == state.okey then return a end
    end
    return nil
end

local function OwnedRows()
    local items, readAt = FT.Owned.List()
    local out, value, under = {}, 0, 0
    local search = state.search ~= "" and FT.Fold(state.search) or nil
    for _, a in ipairs(items) do
        a.low = FT.Owned.Undercut(a)
        if a.low then under = under + 1 end
        if a.unit and not a.sold then value = value + a.unit * a.qty end
        local name = FT.Name(a.itemID)
        if not search or (name and FT.Fold(name):find(search, 1, true)) then out[#out + 1] = a end
    end
    -- by the column clicked, else its own order: undercut first, then the most valuable
    if not (ownSort and ownSort:Sort(out)) then
        table.sort(out, function(x, y)
            if (x.low ~= nil) ~= (y.low ~= nil) then return x.low ~= nil end
            local vx, vy = (x.unit or 0) * x.qty, (y.unit or 0) * y.qty
            if vx ~= vy then return vx > vy end
            if (x.auctionID or 0) ~= (y.auctionID or 0) then return (x.auctionID or 0) < (y.auctionID or 0) end
            -- of one auction: the part still up before the part sold
            return (not x.sold) and y.sold and true or false
        end)
    end
    return out, value, under, readAt
end

-- what the Lowest column shows: the lowest under yours (undercut), else the market's lowest; nothing once sold
local function OwnedLow(a)
    if a.sold then return nil end
    if a.low then return a.low end
    local p, _, _, _, gone = FT.Price(FT.Owned.Key(a))
    return (p and not gone) and p or nil
end

-- seconds it has left (TimeLeft's count; a band: its longest), nil once sold or ended
local BAND_SECONDS = { [0] = 1800, [1] = 7200, [2] = 28800, [3] = 86400 }
local function OwnedSecondsLeft(a, readAt)
    if a.sold then return nil end
    if a.seconds and a.seconds > 0 then
        local from = a.at or readAt
        local left = a.seconds - (from and (time() - from) or 0)
        return left > 0 and left or nil
    end
    return a.timeLeft and BAND_SECONDS[a.timeLeft] or nil
end

function T.BuildOwnedList(panel)
    local cols = {
        UI.TypeSortColumn({ key = "name", title = L["Item"], width = "fill", sort = "name", make = NameCell, cellHeight = 24 }),
        { key = "price", title = L["Yours"], width = 84, justify = "RIGHT", sort = "price" },
        { key = "low", title = L["Lowest"], width = 84, justify = "RIGHT", sort = "low" },
        { key = "time", title = L["Left"], width = 62, justify = "RIGHT", size = 11, sort = "time" },
    }
    ownSort = UI.ItemSorter("sell.owned", function(a) return a.itemID end, {
        keys = {
            name = function(a) return FT.Name(a.itemID) end,
            price = function(a) return a.unit end,
            low = OwnedLow,
            time = function(a) return OwnedSecondsLeft(a, select(2, FT.Owned.List())) end,
        },
        text = { name = true },
        asc = { time = true },
        tie = function(x, y)
            local vx, vy = (x.unit or 0) * x.qty, (y.unit or 0) * y.qty
            if vx ~= vy then return vx > vy end
            if (x.auctionID or 0) ~= (y.auctionID or 0) then return (x.auctionID or 0) < (y.auctionID or 0) end
            -- of one auction: the part still up before the part sold
            return (not x.sold) and y.sold and true or false
        end,
        own = L["undercut first, then the most valuable"],
    })
    ownHeader = ownSort:Header(panel, cols, function() T.RefreshList() end)
    ownHeader:SetPoint("TOPLEFT", 1, -70)
    ownHeader:SetPoint("TOPRIGHT", -1, -70)
    olist = UI.List(panel, {
        rowHeight = 26,
        cols = cols,
        liveID = function(a) return FT.Owned.Key(a) end,
        update = function(row, a)
            local c = row.cells.name
            c.icon:SetItem(a.itemID)
            c.text:SetText(FT.LinkText(a.link, FT.Owned.Key(a)) .. (a.qty > 1 and FT.C("dim", " x" .. FT.Num(a.qty)) or ""))
            row.cells.price:SetText(a.unit and FT.LotMoney(a.unit) or FT.C("dim", "—"))
            if a.sold then
                row.cells.low:SetText("")
            elseif a.low then
                row.cells.low:SetText(FT.C("down", FT.LotMoney(a.low)))
            else
                local p = OwnedLow(a)
                row.cells.low:SetText(p and FT.C("up", FT.LotMoney(p)) or FT.C("dim", "—"))
            end
            local _, readAt = FT.Owned.List()
            row.cells.time:SetText(TimeLeft(a, readAt))
        end,
        isSelected = function(a) return FT.Owned.RowKey(a) == state.okey end,
        onClick = function(a)
            if UI.ItemClick(a.itemID) then return end
            T.SelectOwned(FT.Owned.RowKey(a))
        end,
        onEnter = function(row, a)
            UI.TipItem(row, a.itemID)
            GameTooltip:AddLine(" ")
            if a.low then
                GameTooltip:AddLine(string.format(L["Undercut: the lowest is %s, yours %s."], FT.Money(a.low), FT.Money(a.unit)), 0.96, 0.27, 0.36)
                local advice = FT.Owned.Advice(a)
                if advice then GameTooltip:AddLine(advice.text, 0.85, 0.87, 0.9, true) end
            elseif not a.sold then
                GameTooltip:AddLine(L["Yours is the cheapest (as far as is known)."], 0.05, 0.8, 0.5)
            end
            GameTooltip:Show()
        end,
    })
    olist:SetPoint("TOPLEFT", ownHeader, "BOTTOMLEFT", 0, -2)
    olist:SetPoint("BOTTOMRIGHT", -1, 40)

    -- read them again; look at the order books of all of them
    ownButtons = CreateFrame("Frame", nil, panel)
    ownButtons:SetPoint("BOTTOMLEFT", 10, 8)
    ownButtons:SetPoint("BOTTOMRIGHT", -10, 8)
    ownButtons:SetHeight(24)
    ownButtons.refresh = UI.Button(ownButtons, L["Refresh"], 10, 24, "default", function()
        if not FT.Owned.Query() then FT.Print(FT.House.Why(L["Talk to an auctioneer to see your auctions as they are now."])) end
    end)
    ownButtons.refresh:FitText(24)
    ownButtons.refresh:SetPoint("LEFT", 0, 0)
    ownButtons.check = UI.Button(ownButtons, L["Check the prices"], 10, 24, "default", function()
        local ids, seen = {}, {}
        for _, a in ipairs((FT.Owned.List())) do
            -- gear by its version (its own order book)
            local key = FT.Owned.Key(a)
            if not a.sold and not seen[key] then
                seen[key] = true
                ids[#ids + 1] = key
            end
        end
        if #ids > 0 then FT.Scanner.StartMine(false, ids) end
    end)
    ownButtons.check:FitText(24)
    ownButtons.check:SetPoint("LEFT", ownButtons.refresh, "RIGHT", 6, 0)
    ownButtons.check:SetTip(L["Check the prices"], L["Reads the order book of every item you have up: who undercut you, now. One search each."])

    ownHeader:Hide()
    olist:Hide()
    ownButtons:Hide()
end

function T.RefreshOwned()
    local rows, value, under, readAt = OwnedRows()
    olist:SetEmptyText(state.search ~= "" and L["Nothing matches"] or L["No auctions of yours known. Post something, or open the auction house."])
    olist:SetItems(ownSort:Shown(rows), true)
    local parts = {}
    if #rows > 0 then parts[#parts + 1] = string.format(L["%d up, worth %s"], #rows, FT.Money(value, "short")) end
    if under > 0 then parts[#parts + 1] = FT.C("down", string.format(L["%d undercut"], under)) end
    if readAt and not FT.ahOpen then parts[#parts + 1] = string.format(L["as of %s"], FT.Ago(readAt)) end
    totalText:SetText(table.concat(parts, "  ||  "))
    if state.okey and not T.CurrentOwned() then state.okey = nil end
end

-- the view on the left (and the form in the middle that goes with it)
function T.SetView(view)
    state.view = view
    viewSeg:SetValue(view)
    local owned = view == "owned"
    bagsHeader:SetShown(not owned)
    list:SetShown(not owned)
    ownHeader:SetShown(owned)
    olist:SetShown(owned)
    ownButtons:SetShown(owned)
    if owned then FT.Owned.Query() end
    T.RefreshList()
    T.ShowForm(true)
end

-- key: an auction's row (FT.Owned.RowKey), or its number (the part still up: from the Signals page)
function T.SelectOwned(key)
    if type(key) == "number" then key = tostring(key) end
    state.okey = key
    if olist then olist:Refresh() end
    T.ShowOwned()
    local a = T.CurrentOwned()
    if a then
        FT.Hist.Viewed(a.itemID)
        FT.Scanner.LiveNow(FT.Owned.Key(a))
    end
end

function T.BuildOwnedForm(p)
    local f = UI.Panel(p, "bg1", "line")
    oform = f
    f.icon = UI.Icon(f, 40)
    f.icon:SetPoint("TOPLEFT", 16, -14)
    f.icon:EnableMouse(true)
    f.icon:SetScript("OnEnter", function(self)
        local a = T.CurrentOwned()
        if a then UI.TipItem(self, a.itemID) end
    end)
    f.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.name = UI.Text(f, 16, "text")
    f.name:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, -2)
    f.name:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    f.sub = UI.Text(f, 11, "dim")
    f.sub:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -6)
    f.sub:SetPoint("RIGHT", f, "RIGHT", -16, 0)

    f.yours = Fact(f, L["Your price"])
    f.low = Fact(f, L["Cheapest listed"])
    f.fair = Fact(f, L["Fair price"])
    f.verdict = UI.Text(f, 13, "text")
    f.verdict:SetPoint("TOPLEFT", 16, -150)
    f.verdict:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    f.advice = UI.Text(f, 11, "muted")
    f.advice:SetPoint("TOPLEFT", f.verdict, "BOTTOMLEFT", 0, -8)
    f.advice:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    if f.advice.SetWordWrap then f.advice:SetWordWrap(true) end
    f.advice:SetJustifyV("TOP")
    f.advice:SetHeight(48)

    f.cancel = UI.Button(f, L["Cancel the auction"], 10, 30, "down", function()
        local a = T.CurrentOwned()
        if a then FT.Owned.Cancel(a) end
    end)
    UI.SetFont(f.cancel.label, 13)
    f.cancel:FitText(36)
    f.cancel:SetPoint("BOTTOMRIGHT", -16, 16)
    -- undercut: take it off to post it again at the lowest (back from the mail, the Sell page has it first)
    f.repost = UI.Button(f, L["Take off to post cheaper"], 10, 30, "primary", function()
        local a = T.CurrentOwned()
        if a then FT.Owned.CancelToRepost(a) end
    end)
    UI.SetFont(f.repost.label, 13)
    f.repost:FitText(36)
    f.repost:SetPoint("BOTTOMRIGHT", f.cancel, "TOPRIGHT", 0, 8)
    f.repost:SetTip(L["Take off to post cheaper"], L["The auction is taken off (the deposit is lost) and the item comes back by mail; back in your bags, the Sell page has it first, at the lowest price then. Posting again needs your click there."])
    f.hint = UI.Text(f, 10, "dim")
    f.hint:SetPoint("BOTTOMLEFT", 16, 24)
    f.hint:SetPoint("RIGHT", f.cancel, "LEFT", -12, 0)
    f.hint:SetText(L["It comes back by mail; the deposit isn't returned."])

    UI.OnSize(f, function(self, w)
        local cw = math.floor((w - 32) / 3)
        for i, c in ipairs({ self.yours, self.low, self.fair }) do
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", 16 + (i - 1) * cw, -80)
            c:Fit(cw - 8)
        end
    end)
    f.empty = UI.EmptyState(f, L["Pick an auction"], L["Your auctions are on the left: undercut ones first."])
    f.empty:SetPoint("CENTER")
end

-- the auction chosen: your price against the market, and what to do
function T.ShowOwned()
    local f = oform
    if not f then return end
    local a = T.CurrentOwned()
    local show = a ~= nil
    for _, r in ipairs({ f.icon, f.name, f.sub, f.yours, f.low, f.fair, f.verdict, f.advice, f.cancel, f.hint }) do r:SetShown(show) end
    f.repost:Hide()
    f.empty:SetShown(not show)
    if not a then
        book:SetItem(nil)
        return
    end
    local _, readAt, live = FT.Owned.List()
    f.icon:SetItem(a.itemID)
    f.name:SetText(FT.LinkText(a.link, FT.Owned.Key(a), 40) .. (a.qty > 1 and FT.C("dim", " x" .. FT.Num(a.qty)) or ""))
    local parts = { a.sold and FT.C("up", L["sold: the gold comes by mail"]) or (L["left"] .. ": " .. TimeLeft(a, readAt)) }
    if not live and readAt then parts[#parts + 1] = string.format(L["as of %s"], FT.Ago(readAt)) end
    f.sub:SetText(table.concat(parts, FT.C("dim", "  ||  ")))

    f.yours.value:SetText(a.unit and FT.LotMoney(a.unit) or "—")
    f.yours.sub:SetText(a.unit and a.qty > 1 and string.format(L["all: %s"], FT.LotMoney(a.unit * a.qty)) or "")
    local p, t, _, listed, gone = FT.Price(FT.Owned.Key(a))
    if p and not gone then
        f.low.value:SetText(a.low and FT.C("down", FT.LotMoney(p)) or FT.LotMoney(p))
        local bits = {}
        if listed then bits[#bits + 1] = FT.Num(listed) .. " " .. L["pcs"] end
        if t then bits[#bits + 1] = FT.Ago(t) end
        f.low.sub:SetText(table.concat(bits, "  ||  "))
    else
        f.low.value:SetText(FT.C("dim", "—"))
        f.low.sub:SetText("")
    end
    local s = FT.An.Stats(FT.Owned.Key(a))
    f.fair.value:SetText(s.fair and FT.LotMoney(s.fair) or FT.C("dim", "—"))
    f.fair.sub:SetText(s.fair and L["of the last days"] or "")

    -- what it means
    if a.sold then
        f.verdict:SetText(FT.C("up", L["Sold."]))
        f.advice:SetText("")
    elseif a.low then
        local share = a.low / a.unit - 1
        f.verdict:SetText(FT.C("down", string.format(L["Undercut by %s (%s)."], FT.LotMoney(a.unit - a.low),
            share > -0.0005 and "<0.1%" or FT.Pct(share, true))))
        -- wait or post again: what is under yours against what sells in the time yours has left
        local advice = FT.Owned.Advice(a)
        local color = advice and ((advice.kind == "repost" and "down") or (advice.kind == "wait" and "up") or "muted") or "muted"
        f.advice:SetText(advice and FT.C(color, advice.text) or "")
        f.repost:SetShown(advice ~= nil and advice.kind ~= "low")
        f.repost:SetUsable(FT.Owned.Possible() and not FT.Owned.Blocked())
    elseif p and not gone then
        f.verdict:SetText(FT.C("up", L["Yours is the cheapest."]))
        -- others at the very same price: which of them came later isn't told
        local c = FT.Owned.Competition(a)
        local bits = {}
        if c and (c.same or 0) > 0 then
            bits[1] = string.format(L["Others have %s at the same price: those posted after yours sell before it."], FT.Num(c.same))
        end
        if t and time() - t > 1800 then bits[#bits + 1] = string.format(L["As of %s: Check the prices for now."], FT.Ago(t)) end
        f.advice:SetText(table.concat(bits, "\n"))
    else
        f.verdict:SetText(FT.C("dim", L["No market price known."]))
        f.advice:SetText(L["Check the prices: one search for each of your items."])
    end
    f.cancel:SetUsable(FT.Owned.Possible() and not a.sold)
    f.cancel:SetLabel(FT.Owned.Blocked() and L["Cancel in the game's window"] or L["Cancel the auction"])
    f.cancel:FitText(36)
    if not FT.Owned.Possible() then
        f.cancel:SetTip(L["Cancel the auction"], FT.House.Why(L["Talk to an auctioneer to cancel."]))
    elseif FT.Owned.Blocked() then
        f.cancel:SetTip(L["Cancel in the game's window"], L["WoW Forever lets only its own auction house window cancel auctions: open its Auctions tab and cancel there."])
    else
        f.cancel:SetTip(nil)
    end
    book:SetItem(FT.Owned.Key(a))
end

-- the bags changed (posted, bought, looted): the page follows at once
FT.On("BAG_UPDATE_DELAYED", function()
    if page and page:IsVisible() and state.view ~= "owned" then
        T.RefreshList()
        if state.key and not Current() then state.key = nil end
        T.ShowForm(true)
    end
end)

-- your auctions read again: the view follows
FT.On("FT_OWNED_CHANGED", function()
    if page and page:IsVisible() and state.view == "owned" then
        T.RefreshOwned()
        T.ShowOwned()
    elseif page and page:IsVisible() then
        -- an item taken off to post again: its mark in the bags follows
        T.RefreshList()
    end
end)

-- an auction of yours from elsewhere (the Signals page): My auctions with it chosen
function T.OpenOwned(auctionID)
    if state.view ~= "owned" then T.SetView("owned") end
    T.SelectOwned(auctionID)
end
