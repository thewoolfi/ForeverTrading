-- ForeverTrading: what your recipes cost and bring in.
-- Recipes come from Mastercraft (every character it knows) and from your own profession windows.
local ADDON, FT = ...
local L = FT.L

local C = {}
FT.Craft = C

local recipes = nil   -- list of recipes (one per output item and name)
local byOutput = nil  -- itemID -> recipes that make it
local evalCache = {}

local function Invalidate()
    recipes, byOutput = nil, nil
    wipe(evalCache)
end
FT.On("FT_RECIPES_CHANGED", Invalidate)
FT.On("FT_SOURCES_CHANGED", Invalidate)
FT.On("FT_PRICES_CHANGED", function() wipe(evalCache) end)
-- per auction house (an item window may look at the other one for a moment)
local evalCaches, evalKey = {}, nil
local function UseEvalCache()
    local key = FT.houseKey or "?"
    if key == evalKey then return end
    if evalKey then evalCaches[evalKey] = evalCache end
    evalCache = evalCaches[key] or {}
    evalKey = key
end
FT.On("FT_HOUSE_CHANGED", UseEvalCache)
FT.On("FT_HOUSE_USE", UseEvalCache)
FT.On("FT_LIVE_UPDATED", function() wipe(evalCache) end)
FT.On("FT_SCAN_DONE", function() wipe(evalCache) end)
FT.On("FT_SETTINGS_CHANGED", function() wipe(evalCache) end)

local function Build()
    local byKey = {}
    recipes, byOutput = {}, {}
    local nameIndex
    local function Add(prof, r, charName)
        if type(r) ~= "table" or type(r.reagents) ~= "table" or #r.reagents == 0 then return end
        -- The classic "craft" window (poisons) doesn't always say the item a recipe makes - Mastercraft reads it
        -- without one: then the item of the recipe's own name ("Deadly Poison" makes Deadly Poison).
        -- Enchantments make no item and stay out.
        local output = r.output
        if not output and type(r.name) == "string" then
            nameIndex = nameIndex or FT.NameIndex()
            output = nameIndex[r.name]
        end
        if type(output) ~= "number" then return end
        local key = output .. ":" .. tostring(r.name)
        local e = byKey[key]
        if not e then
            e = {
                key = key, name = r.name, icon = r.icon, prof = FT.ProfKey(prof), output = output,
                outputQty = (type(r.outputQty) == "number" and r.outputQty > 0) and r.outputQty or 1,
                reagents = r.reagents, incomplete = r.incomplete, knownBy = {},
            }
            byKey[key] = e
            recipes[#recipes + 1] = e
            byOutput[output] = byOutput[output] or {}
            table.insert(byOutput[output], e)
        elseif e.incomplete and not r.incomplete then
            e.reagents, e.incomplete = r.reagents, nil
        end
        -- the game's id of the recipe: it opens in the profession window by it
        local id = r.id or r.recipeID or r.spellID
        if type(id) == "number" and not e.id then e.id = id end
        if charName then e.knownBy[charName] = true end
    end
    if FT.MC.Loaded() then
        FT.MC.EachRecipe(function(_, prof, r, c) Add(prof, r, c.name) end)
    end
    for guid, profs in pairs(FT.db.recipes) do
        local c = FT.db.chars[guid]
        if c and c.side == FT.sideKey and type(profs) == "table" then
            for prof, data in pairs(profs) do
                for _, r in ipairs(type(data) == "table" and data.list or {}) do Add(prof, r, c.name) end
            end
        end
    end
end

function C.List()
    if not recipes then Build() end
    return recipes
end

function C.ByOutput(itemID)
    if not recipes then Build() end
    return byOutput[itemID]
end

-- every item your recipes make or use
function C.EachItem(fn)
    for _, r in ipairs(C.List()) do
        fn(r.output)
        for _, rg in ipairs(r.reagents) do
            if rg.itemID then fn(rg.itemID) end
        end
    end
end

-- of the recipes that make an item (several characters, ranks), the one that brings the most
function C.Best(itemID)
    local best, bestProfit
    for _, r in ipairs(C.ByOutput(itemID) or {}) do
        local p = C.Eval(r).profit or -math.huge
        if not best or p > bestProfit then best, bestProfit = r, p end
    end
    return best
end

-- the materials of a recipe bought at the auction house (or with no price yet): what live searches follow
function C.MarketMaterials(r)
    local out = {}
    for _, part in ipairs(C.Eval(r).parts or {}) do
        local id = part.itemID
        if id and id ~= r.output and (part.source == "ah" or not part.unit) and not FT.VENDOR_REAGENTS[id] then
            out[#out + 1] = id
        end
    end
    return out
end

-- professions present, sorted
function C.Professions()
    local seen, out = {}, {}
    for _, r in ipairs(C.List()) do
        if not seen[r.prof] then
            seen[r.prof] = true
            out[#out + 1] = r.prof
        end
    end
    table.sort(out)
    return out
end

---------------------------------------------------------------------------
-- Cost
---------------------------------------------------------------------------
local RecipeCost

-- the auction house price of `qty`: walked up the order book when the book is as fresh as the price (a few
-- cheap lots aren't the price of all you need), else the lowest price
local function AHUnit(itemID, qty)
    local p, t = FT.Price(itemID)
    if not p then return nil end
    if qty and qty > 1 then
        local book = FT.Hist.Book(itemID)
        if book and book.source ~= "mastercraft" and book.levels and #book.levels > 0 and (book.t or 0) >= (t or 0) - 600 then
            local cost = FT.Hist.CostToBuy(itemID, qty)
            if cost then return cost / qty end
        end
    end
    return p
end

-- the cheapest way to get `qty` (one by default): auction house, vendor or crafting it yourself
-- returns unit cost, source ("ah", "vendor", "vendor~", "craft"), the recipe when crafted
local function UnitCost(itemID, depth, visiting, qty)
    local best, src, via
    local p = AHUnit(itemID, qty)
    if p then best, src = p, "ah" end
    local v, how = FT.VendorBuy(itemID)
    if v and (not best or v < best) then best, src = v, (how == "estimate") and "vendor~" or "vendor" end
    if FT.S.cheapestWay and depth < 2 then
        for _, r in ipairs(byOutput[itemID] or {}) do
            if not visiting[r.key] then
                visiting[r.key] = true
                local cost, complete = RecipeCost(r, depth + 1, visiting)
                visiting[r.key] = nil
                if complete and cost then
                    local unit = cost / r.outputQty
                    if not best or unit < best then best, src, via = unit, "craft", r end
                end
            end
        end
    end
    return best, src, via
end

-- total cost of one craft, complete (every material has a price), parts, the first missing material
RecipeCost = function(r, depth, visiting)
    local total, complete, parts, missing = 0, not r.incomplete, {}, nil
    for _, rg in ipairs(r.reagents) do
        local qty = rg.qty or 1
        local unit, src, via = UnitCost(rg.itemID, depth, visiting, qty)
        parts[#parts + 1] = { itemID = rg.itemID, qty = qty, unit = unit, source = src, via = via,
            total = unit and unit * qty or nil }
        if unit then
            total = total + unit * qty
        else
            complete = false
            missing = missing or rg.itemID
        end
    end
    return total, complete, parts, missing
end

-- qty (optional): the price of that many - up the order book when it's fresh (a waylaid crate wants 12 at once)
function C.UnitCost(itemID, qty)
    if not recipes then Build() end
    return UnitCost(itemID, 0, {}, qty)
end

local function Cut()
    return FT.S.ahCut and (1 - FT.Cut()) or 1
end

-- the lowest closing price of the 7 days before today (nil: none of them known)
local function WeekLow(s)
    local today, low = FT.Day(), nil
    for _, c in ipairs(s.daily or {}) do
        local age = today - c.day
        if age >= 1 and age <= 7 and c.c and c.c > 0 then low = math.min(low or c.c, c.c) end
    end
    return low
end

-- A craft worth it on a shaky market: is the risk real? The price it is profitable above (breakEven), and the craft
-- tried at the price each risk points to - more listed or more sellers: the lowest close of the week; falling fast:
-- as far again; fallen since the check: as much again; falling for a week: another such week; far above what buyers
-- pay: sold at that; hardly bought or rarely listed: sold to a vendor. The worst of them: worstProfit, worstText; riskReal: a loss there (false: a profit still;
-- nil: nothing to try it against), riskTip: all of it for a tooltip.
local function Stress(e, qty, vendorUnit)
    local s, kinds, base = e.stats, e.riskKinds or {}, e.sellUnit
    e.breakEven = e.cost / (qty * Cut())
    local worst
    local function Try(profit, text)
        if not worst or profit < worst.profit then worst = { profit = profit, text = text } end
    end
    local function AtAH(unit, key)
        Try(unit * qty * Cut() - e.cost, string.format(L[key], FT.Money(unit, "short")))
    end
    if kinds.flood or kinds.crowd then
        local low = WeekLow(s)
        if low and low < base then
            AtAH(low, "The week's lowest close - %s")
        elseif low then
            Try(e.profit, L["No close of the week was lower than now"])
        end
    end
    if kinds.falling and s.fair and s.price and s.price < s.fair then
        AtAH(base * s.price / s.fair, "If it falls as far again - %s")
    end
    if kinds.dropped and s.sinceP and s.sinceP < 0 then AtAH(base * (1 + s.sinceP), "If it drops again as since the check - %s") end
    if kinds.week and s.ch7 and s.ch7 < 0 then AtAH(base * (1 + s.ch7), "Another week like this one - %s") end
    if kinds.dear then AtAH(s.paid, "At what buyers pay on average - %s") end
    if kinds.slow or kinds.rare then
        if vendorUnit and vendorUnit > 0 then
            Try(vendorUnit * qty - e.cost, string.format(L["If it doesn't sell, to a vendor - %s"], FT.Money(vendorUnit, "short")))
        else
            Try(-e.cost, L["If it doesn't sell (no vendor buys it)"])
        end
    end
    local lines = { string.format(L["Profitable while the price is above %s (counted now at %s)."],
        FT.Money(e.breakEven, "short"), FT.Money(base, "short")) }
    if worst then
        e.worstProfit, e.worstText = worst.profit, worst.text
        e.riskReal = worst.profit < 0
        lines[#lines + 1] = worst.text .. ": " .. (e.riskReal
            and string.format(L["a loss of %s"], FT.Money(-worst.profit, "short"))
            or string.format(L["still a profit of %s - it holds"], FT.Money(worst.profit, "short")))
    else
        lines[#lines + 1] = L["Nothing to try the risk against: no prices of the days before."]
    end
    e.riskTip = table.concat(lines, "\n")
end

---------------------------------------------------------------------------
-- One recipe, everything about it
---------------------------------------------------------------------------
-- { cost, complete, parts, missing, sellUnit, revenue, via ("ah"/"vendor"), profit, margin, roi, stats,
--   liquidity, risks, riskKinds, signal, strength, reason, sell (signal for the product), sellReason;
--   at risk (RISKY): breakEven, worstProfit, worstText, riskReal, riskTip }
function C.Eval(r)
    local e = evalCache[r.key]
    if e then return e end
    if not recipes then Build() end
    e = {}
    local visiting = { [r.key] = true }
    e.cost, e.complete, e.parts, e.missing = RecipeCost(r, 0, visiting)
    e.stats = FT.An.Stats(r.output)
    -- a price blown up by a buyout isn't counted on: the fair price is
    e.sellUnit = e.stats.sale or e.stats.price
    e.rawUnit, e.spike = e.stats.price, e.stats.spike
    local qty = r.outputQty
    local ahRevenue = e.sellUnit and e.sellUnit * qty * Cut() or nil
    local vendorUnit = FT.VendorSell(r.output)
    local vendorRevenue = vendorUnit and vendorUnit * qty or nil
    if ahRevenue and (not vendorRevenue or ahRevenue >= vendorRevenue) then
        e.revenue, e.via = ahRevenue, "ah"
    elseif vendorRevenue then
        e.revenue, e.via = vendorRevenue, "vendor"
    end
    e.vendorRevenue = vendorRevenue
    if e.complete and e.revenue then
        e.profit = e.revenue - e.cost
        e.margin = e.revenue > 0 and e.profit / e.revenue or nil
        e.roi = e.cost > 0 and e.profit / e.cost or nil
        -- a price jump counted at the fair price: what today's price would bring, to show beside it (not counted on)
        if e.spike and e.via == "ah" and e.rawUnit then
            e.rawProfit = e.rawUnit * qty * Cut() - e.cost
        end
    end
    e.liquidity = FT.An.Liquidity(e.stats)
    e.risks, e.riskKinds = FT.An.Risks(e.stats, e.liquidity)

    if not e.complete then
        e.signal, e.strength = "NODATA", 0
        local name = e.missing and FT.Item(e.missing)
        e.reason = string.format(L["No price for %s"], name or L["a material"])
    elseif not e.revenue then
        e.signal, e.strength, e.reason = "NODATA", 0, L["No price for the crafted item"]
    elseif e.profit <= 0 then
        e.signal, e.strength = "AVOID", 3
        e.reason = string.format(L["Loses %s per craft"], FT.Money(-e.profit, "short"))
    elseif e.profit < FT.S.minProfit or (e.margin or 0) * 100 < FT.S.minMargin then
        e.signal, e.strength = "WATCH", 1
        e.reason = string.format(L["Small profit: %s (%d%%)"], FT.Money(e.profit, "short"), math.floor((e.margin or 0) * 100 + 0.5))
    elseif e.via == "ah" and #e.risks > 0 then
        -- falling fast, fallen since the last check, flooded, more sellers, rarely listed, falling for a week:
        -- by the time yours is listed the price may be lower still, or it may not sell
        e.signal, e.strength = "RISKY", 2
        e.reason = table.concat(e.risks, "; ")
        Stress(e, qty, vendorUnit)
    else
        e.signal = "CRAFT"
        e.strength = ((e.margin or 0) >= 0.3) and 3 or 2
        e.reason = string.format(L["Profit %s (%d%%)"], FT.Money(e.profit, "short"), math.floor((e.margin or 0) * 100 + 0.5))
    end
    -- a price jump: which price the profit is of, and what today's would give - after the reason (reasonMain: the
    -- reason alone, for a narrow place), and in full for a tooltip (jumpTip)
    e.reasonMain = e.reason
    if e.spike and e.reason then
        local note = e.rawProfit
            and string.format(L["price jump: counted at the fair %s (today's %s would give %s)"], FT.Money(e.sellUnit, "short"),
                FT.Money(e.rawUnit, "short"), FT.Money(e.rawProfit, "short"))
            or string.format(L["price jump: counted at the fair %s"], FT.Money(e.sellUnit, "short"))
        e.reason = e.reason .. "  ||  " .. FT.C("accent", note)
        if e.sellUnit and e.rawUnit and e.profit then
            e.jumpTip = string.format(L["Now %s: %s above its fair price %s - a jump (a buyout, or few lots). The profit is counted at the fair price: %s; at today's it would be %s."],
                FT.Money(e.rawUnit, "short"), FT.Pct(e.rawUnit / e.sellUnit - 1, true), FT.Money(e.sellUnit, "short"),
                FT.Money(e.profit, "short"), FT.Money(e.rawProfit or e.profit, "short"))
        end
    end
    e.sell, e.sellStrength, e.sellReason = FT.An.SellSignal(e.stats)
    evalCache[r.key] = e
    return e
end

-- the badge of an evaluation: kind, label, strength - a craft at risk that would still make a profit if the risk came
-- true: CRAFT/RISK (the colour of a craft); a loss then: RISK, stronger
function C.Badge(e)
    if e.signal == "RISKY" then
        if e.riskReal == false then return "CRAFT", L["CRAFT/RISK"], 1 end
        return "RISKY", nil, e.riskReal and 3 or 2
    end
    return e.signal, nil, e.strength
end

function C.Find(key)
    for _, r in ipairs(C.List()) do
        if r.key == key then return r end
    end
end

function C.KnownByText(r)
    local names = {}
    for name in pairs(r.knownBy) do names[#names + 1] = name end
    table.sort(names)
    return table.concat(names, ", ")
end

---------------------------------------------------------------------------
-- Margin history: what one craft cost and brought in, day by day
---------------------------------------------------------------------------
local function DayMap(itemID, days)
    local map = {}
    for _, c in ipairs(FT.Hist.Daily(itemID, days)) do map[c.day] = c.c end
    return map
end

-- price on `day`, or the last one up to 3 days before
local function At(map, day)
    for d = day, day - 3, -1 do
        if map[d] then return map[d] end
    end
end

-- list of { t, day, revenue, cost, profit } (oldest first)
function C.History(r, days)
    days = days or 30
    local today = FT.Day()
    local productMap = DayMap(r.output, days + 3)
    local reagentMaps, fixed = {}, {}
    local now = C.Eval(r)
    for i, rg in ipairs(r.reagents) do
        reagentMaps[i] = DayMap(rg.itemID, days + 3)
        local part = now.parts[i]
        -- vendor and craft-it-yourself costs don't move with the auction house
        if part and part.source and part.source ~= "ah" then fixed[i] = part.unit end
    end
    local out = {}
    for day = today - days + 1, today do
        local p = At(productMap, day)
        if day == today and now.sellUnit then p = now.sellUnit end
        if p then
            local cost, ok = 0, true
            for i, rg in ipairs(r.reagents) do
                local unit = fixed[i] or At(reagentMaps[i], day)
                if day == today and now.parts[i] and now.parts[i].unit then unit = now.parts[i].unit end
                if not unit then
                    ok = false
                    break
                end
                cost = cost + unit * (rg.qty or 1)
            end
            if ok then
                local revenue = p * r.outputQty * Cut()
                out[#out + 1] = { t = FT.DayStart(day), day = day, revenue = revenue, cost = cost, profit = revenue - cost }
            end
        end
    end
    return out
end
