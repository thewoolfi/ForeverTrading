-- ForeverTrading: order book - what is listed at each price, with the depth behind it, and what
-- buying a quantity really costs: of the others' lots, your own can't be bought. A click on a price: all there is up to it,
-- and no dearer - the limit stands above the box and as a line in the book until it is taken off (or another item is opened).
-- The number in the box never changes by itself. Settings > Prices: a click leaves the number you typed.
local ADDON, FT = ...
local UI = FT.UI
local C = UI.C
local L = FT.L

local ROW_H = 18


function UI.OrderBook(parent)
    local f = UI.Panel(parent, "bg1", "line")

    f.title = UI.Text(f, 13, "text")
    f.title:SetPoint("TOPLEFT", 12, -10)
    f.title:SetText(L["Order book"])
    f.sub = UI.Text(f, 11, "dim", "RIGHT")
    f.sub:SetPoint("TOPRIGHT", -12, -12)
    f.sub:SetText(L["asks"])

    -- the amounts as wide as they need (f:Columns), the prices get the rest
    local PAD, GAP = 10, 8
    local cols = {
        { key = "price", title = L["Price"], width = "fill", justify = "LEFT" },
        { key = "qty", title = L["Qty"], width = 52, justify = "RIGHT" },
        { key = "cum", title = L["Total"], width = 58, justify = "RIGHT" },
    }
    f.header = UI.Header(f, cols)
    f.header:SetPoint("TOPLEFT", 1, -32)
    f.header:SetPoint("TOPRIGHT", -1, -32)

    f.rowsArea = CreateFrame("Frame", nil, f)
    f.rowsArea:SetPoint("TOPLEFT", f.header, "BOTTOMLEFT", 0, -2)
    f.rowsArea:SetPoint("BOTTOMRIGHT", -1, 150)
    f.rows = {}

    -- summary
    f.sep = UI.HLine(f, "line")
    f.sep:SetPoint("BOTTOMLEFT", 1, 148)
    f.sep:SetPoint("BOTTOMRIGHT", -1, 148)
    f.best = UI.Text(f, 12, "muted")
    f.best:SetPoint("BOTTOMLEFT", 12, 124)
    f.best:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    f.listed = UI.Text(f, 11, "muted")
    f.listed:SetPoint("BOTTOMLEFT", 12, 106)
    f.listed:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    f.updated = UI.Text(f, 11, "dim")
    f.updated:SetPoint("BOTTOMLEFT", 12, 89)
    f.updated:SetPoint("RIGHT", f, "RIGHT", -12, 0)

    -- buying: its title, then the field and the button side by side (half the width each), then what it costs -
    -- each on its own line (the panel is narrow: a title and a field on one line ran into each other)
    f.calcTitle = UI.Text(f, 11, "muted")
    f.calcTitle:SetPoint("BOTTOMLEFT", 12, 68)
    f.calcTitle:SetPoint("RIGHT", -12, 0)
    f.calcTitle:SetText(L["Cost to buy"])
    -- the limit: no dearer than that each (nil: whatever they cost); typed: the number in the box is yours, not a click's
    f.limit, f.typed = nil, false
    f.noLimit = UI.Button(f, "×", 18, 18, "ghost", function()
        f.limit = nil
        f:Refresh()
    end)
    UI.SetFont(f.noLimit.label, 15)
    f.noLimit:SetPoint("BOTTOMRIGHT", -8, 65)
    f.noLimit:SetTip(L["At any price"], L["Takes the limit off: the cheapest that many, whatever they cost."])
    f.noLimit:Hide()
    -- (in a frame of its own: the rows' depth would cover it)
    f.limitLine = CreateFrame("Frame", nil, f.rowsArea)
    f.limitLine:SetFrameLevel(f.rowsArea:GetFrameLevel() + 10)
    f.limitLine:SetHeight(ROW_H)
    f.limitLine.line = UI.HLine(f.limitLine, "accent")
    f.limitLine.line:SetPoint("TOPLEFT")
    f.limitLine.line:SetPoint("TOPRIGHT")
    f.limitLine:Hide()
    f.calcRow = CreateFrame("Frame", nil, f)
    f.calcRow:SetHeight(22)
    f.calcRow:SetPoint("BOTTOMLEFT", 12, 40)
    f.calcRow:SetPoint("BOTTOMRIGHT", -12, 40)
    f.calc = UI.Input(f.calcRow, 70, 22, L["qty"], function(text)
        f.typed = text ~= ""
        f:UpdateCalc()
    end)
    f.calc:SetPoint("LEFT", 0, 0)
    f.calc:SetPoint("RIGHT", f.calcRow, "CENTER", -4, 0)
    f.calc:SetNumeric(true)
    -- at the auction house: buy what the box says
    f.buy = UI.Button(f.calcRow, L["Buy"], 70, 22, "primary", function() f:Buy() end)
    f.buy:SetPoint("LEFT", f.calcRow, "CENTER", 4, 0)
    f.buy:SetPoint("RIGHT", 0, 0)
    f.calcResult = UI.Text(f, 12, "text")
    f.calcResult:SetPoint("BOTTOMLEFT", 12, 22)
    f.calcResult:SetPoint("RIGHT", -12, 0)
    f.calcAvg = UI.Text(f, 11, "dim")
    f.calcAvg:SetPoint("BOTTOMLEFT", 12, 6)
    f.calcAvg:SetPoint("RIGHT", -12, 0)

    f.empty = UI.Text(f, 12, "dim", "CENTER")
    f.empty:SetPoint("CENTER", f.rowsArea, "CENTER", 0, 0)
    f.empty:SetWidth(200)
    if f.empty.SetWordWrap then f.empty:SetWordWrap(true) end

    local function Row(i)
        local r = f.rows[i]
        if r then return r end
        r = CreateFrame("Frame", nil, f.rowsArea)
        r:SetHeight(ROW_H)
        r:EnableMouse(true)
        r.depth = UI.Tex(r, "BACKGROUND", "down", 0.12)
        r.depth:SetPoint("TOPRIGHT")
        r.depth:SetPoint("BOTTOMRIGHT")
        -- lots of yours at this price: a bar at the left edge
        r.mineBar = UI.Tex(r, "ARTWORK", "accent", 1)
        r.mineBar:SetPoint("TOPLEFT", 1, -2)
        r.mineBar:SetPoint("BOTTOMLEFT", 1, 2)
        r.mineBar:SetWidth(3)
        r.price = UI.Text(r, 12, "down", "LEFT")
        r.qty = UI.Text(r, 12, "text", "RIGHT")
        r.cum = UI.Text(r, 12, "muted", "RIGHT")
        r.hl = UI.RoundTex(r, "BACKGROUND", "hl", 1, -1)
        r.hl:SetAllPoints()
        r.hl:Hide()
        r:SetScript("OnEnter", function(self)
            self.hl:Show()
            if self.cumQty then
                local text
                if self.cumQty > 0 then
                    text = string.format(L["%d pcs for %s (avg %s)"], self.cumQty, FT.Money(self.cumCost), FT.Money(self.cumCost / self.cumQty)) .. "\n\n"
                        .. (f:Keeps() and string.format(L["Click: no dearer than this. The quantity you typed stays: %s."], f.calc:GetText())
                            or L["Click: that many, no dearer than this."])
                else
                    text = L["Up to here all lots are yours: they can't be bought."] .. "\n\n" .. L["Click: no dearer than this."]
                end
                if self.mineQty then
                    text = FT.C("accent", string.format(L["Yours at this price: %s of %s"], FT.Num(self.mineQty), FT.Num(self.qtyHere)))
                        .. "\n" .. text
                end
                UI.TipText(self, string.format(L["Buy up to %s"], FT.Money(self.unit)), text)
            end
        end)
        -- a level clicked: buy everything up to its price, and no dearer
        r:SetScript("OnMouseUp", function(self)
            if not self.cumQty then return end
            f.limit = self.unit
            if self.cumQty > 0 and not f:Keeps() then
                f.calc:SetText(tostring(self.cumQty))
                f.typed = false
            end
            f.calc:ClearFocus()
            f:Refresh()
        end)
        r:SetScript("OnLeave", function(self)
            self.hl:Hide()
            GameTooltip:Hide()
        end)
        f.rows[i] = r
        return r
    end

    -- the columns by what is in them now: every price whole, to the copper. Thousands of gold beside six-figure amounts: all of
    -- the book in smaller letters - the titles give way first
    function f:Columns()
        local room = self.rowsArea:GetWidth() - 10 - 2 * PAD - GAP * (#cols - 1)
        local titles, wide, need = {}, {}, 0
        for _, c in ipairs(cols) do
            local t = self.header.cells[c.key].text
            UI.Smaller(t, 0)
            titles[c.key] = UI.WidthOf(t)
        end
        for less = 0, 8 do
            local own = 0
            need = 0
            for _, c in ipairs(cols) do
                local w = 0
                for _, r in ipairs(self.rows) do
                    if r:IsShown() then
                        UI.Smaller(r[c.key], less)
                        w = math.max(w, UI.WidthOf(r[c.key]))
                    end
                end
                wide[c.key] = math.ceil(w) + 1
                own, need = own + wide[c.key], need + math.max(wide[c.key], math.ceil(titles[c.key]) + 1)
            end
            if own <= room then break end
        end
        for _, c in ipairs(cols) do
            if c.width ~= "fill" then
                c.width = need <= room and math.max(wide[c.key], math.ceil(titles[c.key]) + 1) or wide[c.key]
            end
        end
        self.header:Layout()
        self:Layout()
    end

    function f:Layout()
        UI.LayoutColumns(cols, self.rowsArea:GetWidth() - 10, PAD, GAP)
        for i, r in ipairs(self.rows) do
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
            r:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
            for _, c in ipairs(cols) do
                local cell = r[c.key]
                cell:ClearAllPoints()
                cell:SetPoint("LEFT", r, "LEFT", c._x, 0)
                cell:SetWidth(c._w)
            end
        end
    end

    function f:SetItem(itemID)
        -- another item: the quantity typed for the last one doesn't carry over, nor the limit
        if itemID ~= self.itemID then
            self.calc:SetText("")
            self.limit, self.typed = nil, false
        end
        self.itemID = itemID
        self:Refresh()
    end

    -- a click on a price leaves the number in the box: it was typed, and the setting says so
    function f:Keeps()
        return FT.S.bookKeepQty == true and self.typed and self.calc:GetText() ~= ""
    end

    -- What that many cost by the book: of the others' lots, the cheapest first, none over the limit. How many of them that
    -- makes, their cost; nil: no lots known
    function f:Cost(qty)
        local book = self.itemID and FT.Hist.Book(self.itemID)
        if not (book and book.levels[1]) then return nil end
        local mine, n, cost = FT.Owned.MineIn(self.itemID, book), 0, 0
        for _, lv in ipairs(book.levels) do
            if self.limit and lv[1] > self.limit then break end
            local take = math.min(qty - n, lv[2] - (mine[lv[1]] or 0))
            n, cost = n + take, cost + take * lv[1]
        end
        return n, cost
    end

    function f:Refresh()
        local book = self.itemID and FT.Hist.Book(self.itemID)
        local maxRows = math.max(1, math.floor(self.rowsArea:GetHeight() / ROW_H))
        for i = #self.rows + 1, maxRows do Row(i) end
        local levels = book and book.levels or {}
        local mine = FT.Owned.MineIn(self.itemID, book)
        local total = 0
        for _, lv in ipairs(levels) do total = total + lv[2] end
        -- cum: all listed up to a price; free, cost: of others, what can be bought
        local cum, free, cost, within = 0, 0, 0, 0
        for i, r in ipairs(self.rows) do
            local lv = levels[i]
            if lv and i <= maxRows then
                local others = lv[2] - (mine[lv[1]] or 0)
                cum, free, cost = cum + lv[2], free + others, cost + lv[1] * others
                if self.limit and lv[1] <= self.limit then within = i end
                r.price:SetText(FT.LotMoney(lv[1]))
                r.qty:SetText(FT.Num(lv[2]))
                r.cum:SetText(FT.Num(cum))
                r.depth:SetWidth(math.max(1, (r:GetWidth() or 200) * (total > 0 and cum / total or 0)))
                r.unit, r.cumQty, r.cumCost = lv[1], free, cost
                r.qtyHere, r.mineQty = lv[2], mine[lv[1]]
                r.mineBar:SetShown(r.mineQty ~= nil)
                r:Show()
            else
                r.cumQty = nil
                r:Hide()
            end
        end
        self:Columns()
        -- under the last price within the limit
        self.limitLine:SetShown(self.limit ~= nil and #levels > 0)
        self.limitLine:ClearAllPoints()
        self.limitLine:SetPoint("TOPLEFT", 0, -within * ROW_H)
        self.limitLine:SetPoint("TOPRIGHT", 0, -within * ROW_H)
        if #levels == 0 then
            self.empty:SetText(self.itemID and L["No listings known yet. Search this item on the auction house or run a full scan."] or "")
            self.empty:Show()
        else
            self.empty:Hide()
        end
        if book and levels[1] then
            local own = mine[levels[1][1]]
            self.best:SetText(L["Best price"] .. ":  " .. FT.Money(levels[1][1])
                .. (own and FT.C("accent", "  " .. (own < levels[1][2] and L["yours too"] or L["your lot"])) or ""))
            -- partial: more auctions than the pages read (the cheapest were read): at least this many
            local qtyText = FT.Num(book.qty or total) .. (book.partial and "+" or "")
            -- two short lines that fit the narrow panel: how many / in how many auctions, then sellers / when
            local parts = { string.format(L["%s pcs listed"], qtyText) }
            if book.auctions and book.auctions > 0 then parts[#parts + 1] = UI.AuctionsText(self.itemID, book.auctions) end
            self.listed:SetText(table.concat(parts, "  ||  "))
            local when = string.format(L["Updated %s"], FT.Ago(book.t))
            if book.sellers and book.sellers > 0 then
                when = string.format(L["%d sellers"], book.sellers) .. "  ||  " .. when
            end
            self.updated:SetText(when)
        else
            self.best:SetText("")
            self.listed:SetText("")
            self.updated:SetText("")
        end
        for _, t in ipairs({ self.best, self.listed, self.updated }) do UI.Fit(t, self:GetWidth() - 24, 9) end
        self:UpdateCalc()
    end

    -- the Buy button: at the auction house, with a quantity (gear: its cheapest auction)
    function f:UpdateBuy()
        local id = self.itemID
        local qty = tonumber(self.calc:GetText())
        local commodity = id and FT.Buy.IsCommodity(id)
        local gear = commodity == false
        local can = id and FT.Buy.Possible() and commodity ~= nil and (gear or (qty and qty > 0))
        self.buy:SetUsable(can and true or false)
        if not FT.Buy.Possible() then
            self.buy:SetTip(L["Buy"], FT.House.Why(L["Talk to an auctioneer to buy."]))
        elseif commodity == nil then
            -- the game is loading the item: asked again in a moment
            self.buy:SetTip(L["Buy"], L["The item is still loading: try again in a moment."])
            if id and not self.recheck then
                self.recheck = true
                C_Timer.After(1, function()
                    self.recheck = false
                    if self.itemID == id then self:UpdateBuy() end
                end)
            end
        elseif gear then
            self.buy:SetTip(L["Buy"], L["Gear is bought one auction at a time: its cheapest with a buyout. You confirm its price first."])
        elseif not (qty and qty > 0) then
            self.buy:SetTip(L["Buy"], L["Type a quantity or click a price in the order book."])
        elseif self.limit then
            self.buy:SetTip(L["Buy"], string.format(L["As many as others sell at %s or less, that many at the most: the server tells their exact price first, you confirm."],
                FT.LotMoney(self.limit)))
        else
            self.buy:SetTip(L["Buy"], L["The cheapest that many: the server tells their exact price first, you confirm."])
        end
    end

    function f:Buy()
        local id = self.itemID
        if not id then return end
        local qty = tonumber(self.calc:GetText())
        local commodity = FT.Buy.IsCommodity(id)
        if commodity == nil then return end
        if not commodity then qty = 1 end
        if not (qty and qty > 0) then return end
        -- (what to expect: nothing when none of the others' are known)
        local n, cost = self:Cost(qty)
        local each
        if not n then each = FT.Price(id) elseif n > 0 then each = cost / n end
        FT.Buy.Start(id, qty, each, self.limit)
    end

    function f:UpdateCalc()
        self.noLimit:SetShown(self.limit ~= nil)
        self.calcTitle:SetText(self.limit and FT.C("accent", string.format(L["No dearer than %s each"], FT.LotMoney(self.limit))) or L["Cost to buy"])
        UI.Fit(self.calcTitle, self:GetWidth() - 24 - (self.limit and 18 or 0))
        self:UpdateBuy()
        local qty = tonumber(self.calc:GetText())
        if not (self.itemID and qty and qty > 0) then
            self.calcResult:SetText(FT.C("dim", L["Type a quantity"]))
            self.calcAvg:SetText("")
            return
        end
        local n, cost = self:Cost(qty)
        if not n then
            local p = FT.Price(self.itemID)
            if p then
                self.calcResult:SetText("~ " .. FT.Money(p * qty))
                self.calcAvg:SetText(L["by the lowest price (no listings known)"])
            else
                self.calcResult:SetText(FT.C("dim", L["No price"]))
                self.calcAvg:SetText("")
            end
            return
        end
        if n == 0 then
            self.calcResult:SetText(FT.C("dim", self.limit and L["None that cheap right now"] or L["Only your own lots"]))
            self.calcAvg:SetText("")
            return
        end
        -- fewer than asked for: what those cost
        self.calcResult:SetText(FT.Money(cost) .. (n < qty and "  " .. FT.C("down", string.format(L["only %s pcs"], FT.Num(n))) or ""))
        UI.Fit(self.calcResult, self:GetWidth() - 24)
        self.calcAvg:SetText(string.format(L["avg %s each"], FT.LotMoney(cost / n)))
        UI.Fit(self.calcAvg, self:GetWidth() - 24)
    end

    -- the house its numbers are of: an item window's own (nil: the one on)
    for _, name in ipairs({ "SetItem", "Refresh", "UpdateBuy", "UpdateCalc", "Buy", "Cost" }) do
        local fn = f[name]
        if fn then f[name] = function(self, ...) return FT.House.With(self.house, fn, self, ...) end end
    end
    f:HookScript("OnSizeChanged", function(self) self:Refresh() end)
    -- the prices to the copper, or short: an item's window may be open beside the Settings
    FT.On("FT_SETTINGS_CHANGED", function() if f:IsVisible() then f:Refresh() end end)
    return f
end
