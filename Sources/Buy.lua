-- ForeverTrading: buying from the order book, at the auction house.
--  * Stackable goods: the server is asked what that many of the cheapest cost right now; you see its exact
--    price (and a warning when it is dearer than the book showed, or changed meanwhile) and confirm. As the game's
--    own window, no more than others sell (your own lots can't be bought, and the book may be a little old).
--  * No dearer than a price (the one clicked in the order book; issue #15, kernelplv): the server sells by the quantity,
--    whatever it comes to - 25 at a copper, 15 of them gone meanwhile, and the rest are the next lots at 25 coppers each.
--    So as many are asked for as there are up to that price, and when the server's price says that some are gone, the
--    question doesn't come: it is said how many are left, the next click buys those.
--  * Gear: the cheapest auction of exactly that version with a buyout (not yours) is found; you confirm it. Nothing
--    under the key known for it (that version sold out since the scan): the item is looked up by name, its cheapest
--    key searched.
-- A purchase that fails is kept (FT.db.buyLog, the last 20) for a report.
-- Nothing is bought without your click on the question that shows the server's price. One purchase at a time; a
-- purchase the server doesn't answer is dropped after a while.
local ADDON, FT = ...
local L = FT.L

local B = {}
FT.Buy = B

local AH = C_AuctionHouse
-- the game's own functions as they are when we load, called straight (never through a hook: the game allows
-- them only right in your click, and a wrapper around them loses that)
local Game = {}
for _, name in ipairs({ "StartCommoditiesPurchase", "ConfirmCommoditiesPurchase", "CancelCommoditiesPurchase", "PlaceBid" }) do
    Game[name] = AH and AH[name]
end
local WAIT = 15          -- seconds the server has to answer (a quote, a search, a purchase)
local pending            -- the purchase: { kind = "commodity" | "item", itemID, qty, expected, key, ... }

local function Name(id)
    return FT.ItemText(id, 40)
end

local function PriceSort()
    local order = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0
    return { { sortOrder = order, reverseSort = false } }
end

-- a failed purchase kept for a report: what was asked, what the game knew, why (the last 20)
local function Log(p, why, extra)
    if not (FT.db and p) then return end
    FT.db.buyLog = FT.db.buyLog or {}
    local log = FT.db.buyLog
    local k = type(p.key) == "table" and p.key or nil
    local e = { t = time(), item = p.itemID, kind = p.kind, qty = p.qty, asked = p.asked, why = why,
        key = k and ((k.itemLevel or 0) .. ":" .. (k.itemSuffix or 0)) or nil, how = p.how, byName = p.byName or nil }
    for name, v in pairs(extra or {}) do e[name] = v end
    log[#log + 1] = e
    while #log > 20 do table.remove(log, 1) end
end
B.Log = Log

-- A price as the auction house takes it: whole silver where it takes no copper (as the game's window rounds it)
local function Sanitize(price)
    local copper = not (AH and AH.SupportsCopperValues) or AH.SupportsCopperValues()
    if copper then return math.ceil(price) end
    return math.ceil(price / 100) * 100
end

-- What others sell of a stackable good, the cheapest first: { { price, how many }... }, and whether that is all of it - by the
-- search results the game has for it, counted as its own window counts them. With a limit, what the server's price has told
-- since goes before them (known), and our order book when the game has none (an item window's turn came after). nil: not known
local known -- { id, lots, full, at }
local function Lots(itemID, limit)
    if limit and known and known.id == itemID and GetTime() - known.at < 10 then return known.lots, known.full end
    local ok, has
    if AH and AH.HasSearchResults and AH.MakeItemKey and AH.GetNumCommoditySearchResults and AH.GetCommoditySearchResultInfo then
        ok, has = pcall(AH.HasSearchResults, AH.MakeItemKey(itemID))
    end
    local lots = {}
    if ok and has then
        for i = 1, AH.GetNumCommoditySearchResults(itemID) or 0 do
            local r = AH.GetCommoditySearchResultInfo(itemID, i)
            if r and r.quantity and r.unitPrice then
                local free = r.quantity - (r.numOwnerItems or 0)
                if free > 0 then lots[#lots + 1] = { r.unitPrice, free } end
            end
        end
        local full = not AH.HasFullCommoditySearchResults or AH.HasFullCommoditySearchResults(itemID)
        return lots, full and true or false
    end
    local book = limit and FT.Hist.Book(itemID)
    if not (book and book.levels and book.source ~= "mastercraft" and time() - (book.t or 0) <= 60) then return nil end
    local mine = FT.Owned.MineIn(itemID, book)
    for _, lv in ipairs(book.levels) do
        local free = lv[2] - (mine[lv[1]] or 0)
        if free > 0 then lots[#lots + 1] = { lv[1], free } end
    end
    return lots, not book.partial
end

-- What the game's own window would buy of a stackable good: the cheapest `qty` not of yours - none over the limit, when there
-- is one. got, cost of them, all others sell (up to the limit), whether that is all there are; nil: not known
function B.Available(itemID, qty, limit)
    local lots, full = Lots(itemID, limit)
    if not lots then return nil end
    local left, got, cost, all = qty or 0, 0, 0, 0
    for _, l in ipairs(lots) do
        if limit and l[1] > limit then
            full = true
            break
        end
        local take = math.min(l[2], left)
        got, cost, left, all = got + take, cost + take * l[1], left - take, all + l[2]
    end
    return got, cost, all, full
end

-- what `n` of these lots cost once the first `gone` pieces aren't there any more; nil: not that many known
local function CostAfter(lots, gone, n)
    local cost = 0
    for _, l in ipairs(lots) do
        local here = math.max(0, l[2] - gone)
        gone = math.max(0, gone - l[2])
        local take = math.min(here, n)
        cost, n = cost + take * l[1], n - take
        if n == 0 then return cost end
    end
    return nil
end
local function After(lots, gone)
    local out = {}
    for _, l in ipairs(lots) do
        if l[2] > gone then out[#out + 1] = { l[1], l[2] - gone } end
        gone = math.max(0, gone - l[2])
    end
    return out
end

-- The server asks `total` for p.qty of them: is every one within the limit? It doesn't say which lots these are; but whoever
-- buys takes the cheapest first, so of those known when you clicked as many are gone since as makes the next ones cost that
-- much. true and how many are gone; false, how many are left within the limit and how many are gone (nil: can't be told)
local function Within(p, total)
    local under, all = 0, p.full
    for _, l in ipairs(p.lots or {}) do
        if l[1] > p.limit then
            all = true
            break
        end
        under = under + l[2]
    end
    -- (there may be more of them than known: by their price together)
    if not (p.lots and all) then return total <= p.qty * p.limit end
    local gone, most = 0, under
    while gone < most do
        local half = math.floor((gone + most) / 2)
        local cost = CostAfter(p.lots, half, p.qty)
        if cost and cost < total then gone = half + 1 else most = half end
    end
    if under - gone >= p.qty and total <= p.qty * p.limit then return true, gone end
    local cost = CostAfter(p.lots, gone, p.qty)
    if cost and (cost == total or gone == under and cost < total) then return false, under - gone, gone end
    return false
end

-- Stackable goods are bought by quantity (the cheapest first), gear one auction at a time.
-- nil: not known yet (the game is loading the item) - it is asked for.
function B.IsCommodity(itemID)
    -- an item's version (Variants.lua): gear, bought one auction at a time
    if FT.Var and FT.Var.Is(itemID) then return false end
    if AH and AH.MakeItemKey and AH.GetItemKeyInfo then
        local ok, info = pcall(AH.GetItemKeyInfo, AH.MakeItemKey(itemID))
        if ok and type(info) == "table" and info.isCommodity ~= nil then return info.isCommodity end
    end
    local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local stack = select(8, GetInfo(itemID))
    if stack then return stack > 1 end
    FT.RequestItem(itemID)
    return nil
end

function B.Possible()
    return FT.ahOpen and AH ~= nil and AH.StartCommoditiesPurchase ~= nil
end

function B.Busy()
    return pending ~= nil
end

-- it is over: its order book read at once (searches wait only while the server is asked: p.held)
local function ReadAgain(p)
    if not FT.ahOpen then return end
    local S = FT.Scanner
    if S.otherAt == p.held then S.otherAt = 0 end
    S.LiveNow(p.itemID)
end

local function Done(refresh)
    local p = pending
    pending = nil
    if refresh and p then ReadAgain(p) end
end

-- its lots looked at again for the next click: once a second at the most (the game allows a hundred searches a minute)
local lookedAt = 0
local function Look(p)
    if not FT.ahOpen or GetTime() - lookedAt < 1 then return end
    lookedAt = GetTime()
    if FT.S.liveRefresh then return ReadAgain(p) end
    local S = FT.Scanner
    S.sending = true
    pcall(AH.SendSearchQuery, (S.KeyFor(p.itemID)), PriceSort(), false)
    S.sending = false
end
-- new results: they go before what the server's price told
local function News(itemID) if known and known.id == itemID then known = nil end end
FT.On("COMMODITY_SEARCH_RESULTS_UPDATED", News)
FT.On("COMMODITY_SEARCH_RESULTS_ADDED", News)

-- the server's price is over the limit: not asked about - how many are left within it is said, the next click is for those
local function Over(p, total, left, gone)
    pending = nil
    FT.UI.CloseConfirm(p)
    if Game.CancelCommoditiesPurchase then pcall(Game.CancelCommoditiesPurchase) end
    local at = FT.LotMoney(p.limit)
    if left then
        known = { id = p.itemID, lots = After(p.lots, gone), full = p.full, at = GetTime() }
        if left > 0 then
            FT.Print(string.format(L["At %s or less only %s are left, the others were bought meanwhile: press Buy again."], at, FT.Num(left)))
        else
            FT.Print(string.format(L["At %s or less there are none left: they were bought meanwhile."], at))
        end
    else
        FT.Print(string.format(L["Not all of them cost %s or less any more: the lots changed. Press Buy again in a moment."], at))
    end
    Log(p, "limit", { limit = p.limit, total = total, left = left })
    Look(p)
end

-- the server has WAIT seconds to answer, or the purchase is dropped (not while the question waits for you)
local function Arm(p)
    p.deadline = GetTime() + WAIT
    C_Timer.After(WAIT + 0.1, function()
        if pending ~= p or p.asking or GetTime() < p.deadline then return end
        if p.confirmed then FT.Print(L["No answer from the server about the purchase: check your bags and mailbox."]) end
        Done(true)
    end)
end

-- the question for this purchase; OK held back a moment when the price just changed
local function Ask(p, text, hold)
    p.asking = true
    FT.UI.Confirm({
        owner = p,
        title = L["Buy"],
        text = text,
        ok = L["Buy"],
        okDelay = hold and 1.2 or nil,
        onOK = function()
            if pending ~= p then return end
            p.asking, p.confirmed = false, true
            -- the first call of your click, nothing around it (the game wants it so)
            if p.kind == "commodity" then
                Game.ConfirmCommoditiesPurchase(p.itemID, p.qty)
            else
                Game.PlaceBid(p.auctionID, p.price)
            end
            Arm(p)
        end,
        onCancel = function()
            if pending ~= p then return end
            p.asking = false
            if p.kind == "commodity" and Game.CancelCommoditiesPurchase then
                pcall(Game.CancelCommoditiesPurchase)
            end
            pending = nil
        end,
    })
end

local function Dearer(p, unit)
    if p.expected and p.expected > 0 and unit and unit > p.expected * 1.05 then
        return "\n\n" .. FT.C("down", string.format(L["Dearer than the order book showed (%s each): some lots were bought meanwhile."],
            FT.Money(p.expected)))
    end
    return ""
end

-- Buy: qty of itemID (gear: one auction); expectedUnit: what the book showed, to warn when it went up; limit: no dearer than
-- that each (nil: whatever they cost)
function B.Start(itemID, qty, expectedUnit, limit)
    if not B.Possible() then
        FT.Print(FT.House.Why(L["Talk to an auctioneer to buy."]))
        return false
    end
    if pending then
        FT.Print(pending.asking and L["Answer the question about the purchase first."] or L["A purchase is waiting for the server."])
        return false
    end
    if (FT.Sell and FT.Sell.Busy()) or (FT.Owned and FT.Owned.Busy()) then
        FT.Print(L["Finish the purchase or posting under way first."])
        return false
    end
    if FT.Scanner.AHBusy() then
        FT.Print(L["The game's auction house window is busy buying or selling: finish there first."])
        return false
    end
    local commodity = B.IsCommodity(itemID)
    if commodity == nil then
        FT.Print(L["The item is still loading: try again in a moment."])
        return false
    end
    qty = math.floor(qty or 1)
    if not itemID or qty < 1 then return false end
    -- live searches wait while we talk to the server
    local held = GetTime()
    FT.Scanner.otherAt = held
    local p
    if commodity then
        p = { kind = "commodity", itemID = itemID, qty = qty, expected = expectedUnit, held = held, limit = limit }
        -- as the game's window: no more than others sell now (the server refuses more - "the price isn't available")
        local got, cost, all, full = B.Available(itemID, qty, limit)
        if limit then p.lots, p.full = Lots(itemID, limit) end
        local unit
        if got then
            if got == 0 and full then
                FT.Print(limit and string.format(L["Nobody else sells it at %s or less right now."], FT.LotMoney(limit))
                    or L["None of it for sale by others right now (your own lots can't be bought)."])
                Log(p, "none", { all = all, limit = limit })
                if limit then Look(p) end
                return false
            end
            if got < qty and full then p.asked, qty, p.qty = qty, got, got end
            if got >= qty and got > 0 then
                unit = Sanitize(cost / got)
                p.expected = p.expected or unit
            end
        end
        pending = p
        Arm(p)
        -- the unit price as the game's window gives it (when the game's results tell it)
        local ok
        if unit then ok = pcall(Game.StartCommoditiesPurchase, itemID, qty, unit)
        else ok = pcall(Game.StartCommoditiesPurchase, itemID, qty) end
        if not ok then
            pending = nil
            FT.Print(L["The purchase didn't go through."])
            Log(p, "call")
            return false
        end
    else
        local S = FT.Scanner
        local key, how = S.KeyFor(itemID)
        p = { kind = "item", itemID = itemID, qty = 1, expected = expectedUnit, key = key, how = how, held = held, limit = limit }
        -- a version of an item: only that version (its suffix) when looked up by name
        if FT.Var and FT.Var.Is(itemID) then p.base, p.suffix = FT.Var.Base(itemID), FT.Var.Suffix(itemID) end
        pending = p
        Arm(p)
        if not key then
            -- a version whose item level isn't known yet: by name
            if not B.ByName(p) then
                pending = nil
                FT.Print(L["No auction of it to buy out right now."])
                Log(p, "nokey")
                return false
            end
            return true
        end
        S.sending = true
        local ok = pcall(AH.SendSearchQuery, key, PriceSort(), false)
        S.sending = false
        if not ok then
            pending = nil
            FT.Print(L["The purchase didn't go through."])
            Log(p, "call")
            return false
        end
    end
    return true
end

---------------------------------------------------------------------------
-- Stackable goods: the server's price, then the purchase
---------------------------------------------------------------------------
FT.On("COMMODITY_PRICE_UPDATED", function(unit, total)
    local p = pending
    if not (p and p.kind == "commodity") or type(total) ~= "number" then return end
    local before = p.total
    -- the same price again after you confirmed: nothing to ask (the purchase goes on)
    if p.confirmed and before == total then return end
    if p.limit then
        local ok, a, b = Within(p, total)
        if not ok then return Over(p, total, a, b) end
        p.gone = a
    end
    p.unit, p.total = unit, total
    -- a new price after you confirmed: the server asks again
    p.confirmed = false
    if GetMoney() < total then
        FT.Print(string.format(L["Not enough gold: %s needed."], FT.Money(total)))
        pending = nil
        FT.UI.CloseConfirm(p)
        if Game.CancelCommoditiesPurchase then pcall(Game.CancelCommoditiesPurchase) end
        return
    end
    local text = string.format(L["Buy %s x %s for %s?"], FT.Num(p.qty), Name(p.itemID), FT.Money(total)) .. "\n"
        .. string.format(L["%s each - the server's price right now."], FT.Money(unit or total / p.qty))
    local changed = before ~= nil and before ~= total
    if changed then
        text = text .. "\n\n" .. FT.C("down", string.format(L["The price changed: it was %s, now %s."], FT.Money(before), FT.Money(total)))
    else
        -- (by what they cost together: the price of one is told in whole coppers, 55 for 35 is 2 each)
        text = text .. Dearer(p, total / p.qty)
    end
    -- fewer than you asked for: as many as others sell now
    if p.asked and p.limit then
        text = text .. "\n\n" .. FT.C("accent", string.format(L["At %s or less only %s are for sale now (you asked for %s)."],
            FT.LotMoney(p.limit), FT.Num(p.qty), FT.Num(p.asked)))
    elseif p.asked then
        text = text .. "\n\n" .. FT.C("accent", string.format(L["Only %s for sale by others now (you asked for %s)."], FT.Num(p.qty), FT.Num(p.asked)))
    end
    Ask(p, text, changed)
    -- the server's price holds for a while: when it runs out, the question goes
    if AH.GetQuoteDurationRemaining then
        local ok, left = pcall(AH.GetQuoteDurationRemaining)
        if ok and type(left) == "number" and left > 0 then
            p.quote = (p.quote or 0) + 1
            local quote = p.quote
            C_Timer.After(left, function()
                if pending == p and p.asking and p.quote == quote then
                    FT.Print(L["The server's price ran out: press Buy again."])
                    FT.UI.CloseConfirm(p)
                end
            end)
        end
    end
end)

FT.On("COMMODITY_PRICE_UNAVAILABLE", function()
    local p = pending
    if not (p and p.kind == "commodity") then return end
    pending = nil
    FT.UI.CloseConfirm(p)
    -- how many others sell now, as the game knows it: fewer than asked - said so
    local _, _, all, full = B.Available(p.itemID, p.qty)
    if all and full and all < p.qty then
        if all > 0 then
            FT.Print(string.format(L["Only %s of it for sale by others right now (your own lots can't be bought): buy that many or fewer."], FT.Num(all)))
        else
            FT.Print(L["None of it for sale by others right now (your own lots can't be bought)."])
        end
    else
        FT.Print(L["The price isn't available any more: the lots changed. Try again."])
    end
    Log(p, "unavailable", { all = all, full = full })
    ReadAgain(p)
end)

FT.On("COMMODITY_PURCHASE_SUCCEEDED", function()
    local p = pending
    if not (p and p.kind == "commodity" and p.confirmed) then return end
    FT.Print(string.format(L["Bought: %s x %s for %s."], FT.Num(p.qty), Name(p.itemID), FT.Money(p.total)))
    -- what is left of the lots known, until they are read again
    if p.limit and p.lots then
        known = { id = p.itemID, lots = After(p.lots, (p.gone or 0) + p.qty), full = p.full, at = GetTime() }
    end
    Done(true)
end)

FT.On("COMMODITY_PURCHASE_FAILED", function()
    local p = pending
    if not (p and p.kind == "commodity" and p.confirmed) then return end
    FT.Print(L["The purchase didn't go through."])
    Log(p, "failed")
    Done(true)
end)

---------------------------------------------------------------------------
-- Gear: the cheapest auction of exactly that version, then the buyout
---------------------------------------------------------------------------
local function SameKey(a, b)
    return type(a) == "table" and type(b) == "table" and a.itemID == b.itemID and (a.itemLevel or 0) == (b.itemLevel or 0)
        and (a.itemSuffix or 0) == (b.itemSuffix or 0) and (a.battlePetSpeciesID or 0) == (b.battlePetSpeciesID or 0)
end

-- Nothing to buy under the key known for it (that version sold since the scan, or a key not of its listings): the
-- item looked up by name, as you would in the game's window - its cheapest key with a buyout searched next. Not while
-- a scan reads the browse list, nor with the game's window on the screen (its list is yours). true: asked.
function B.ByName(p)
    local S = FT.Scanner
    if p.byName or (S.Running and S.Running()) or (S.WindowOnScreen and S.WindowOnScreen()) then return false end
    local name = FT.Name(p.base or p.itemID)
    if not (name and AH.SendBrowseQuery) then return false end
    p.byName, p.tried = true, p.tried or {}
    if p.key then p.tried[#p.tried + 1] = p.key end
    S.sending = true
    local ok = pcall(AH.SendBrowseQuery, { searchString = name, sorts = PriceSort(), filters = {}, itemClassFilters = {} })
    S.sending = false
    if not ok then return false end
    p.browsing = true
    Arm(p)
    return true
end

local function NoneToBuy(p, n, skipped)
    pending = nil
    if n > 0 and skipped >= n then
        FT.Print(L["Its auctions right now are yours or bid-only: none to buy out."])
    else
        FT.Print(L["No auction of it to buy out right now."])
    end
    Log(p, "noauction", { n = n, skipped = skipped })
end

local function OnItemResults(itemKey)
    local p = pending
    if not (p and p.kind == "item" and not p.asking and not p.confirmed and not p.browsing) or not SameKey(itemKey, p.key) then
        return
    end
    local n = AH.GetNumItemSearchResults and AH.GetNumItemSearchResults(itemKey) or 0
    local best, skipped = nil, 0
    for i = 1, n do
        local info = AH.GetItemSearchResultInfo(itemKey, i)
        -- with a buyout, not yours - an auction of several copies too (a posting of several is one auction on WoW Forever:
        -- the game's window buys it with its buyout, as here)
        if info and info.auctionID and info.buyoutAmount and info.buyoutAmount > 0
            and not info.containsOwnerItem and not info.containsAccountItem then
            if not best or info.buyoutAmount < best.buyoutAmount then best = info end
        else
            skipped = skipped + 1
        end
    end
    local full = not AH.HasFullItemSearchResults or AH.HasFullItemSearchResults(itemKey)
    if not best then
        if full then
            -- nothing under this key: by name once (another version, a key the scan didn't know)
            if not B.ByName(p) then NoneToBuy(p, n, skipped) end
        end
        return -- more results may come
    end
    if p.limit and best.buyoutAmount > p.limit then
        pending = nil
        FT.Print(string.format(L["Its cheapest auction is %s now, over your %s: not bought."], FT.LotMoney(best.buyoutAmount), FT.LotMoney(p.limit)))
        Log(p, "limit", { limit = p.limit, total = best.buyoutAmount })
        return
    end
    p.auctionID, p.price = best.auctionID, best.buyoutAmount
    if GetMoney() < p.price then
        FT.Print(string.format(L["Not enough gold: %s needed."], FT.Money(p.price)))
        pending = nil
        return
    end
    -- (its link has no name while the game is loading the item)
    local what = best.itemLink and FT.LinkText(best.itemLink, p.itemID, 40) or Name(p.itemID)
    local text = string.format(L["Buy out %s for %s?"], what, FT.Money(p.price)) .. "\n"
        .. L["Its cheapest auction with a buyout right now."] .. Dearer(p, p.price)
    Ask(p, text, false)
end

FT.On("ITEM_SEARCH_RESULTS_UPDATED", OnItemResults)
FT.On("ITEM_SEARCH_RESULTS_ADDED", OnItemResults)

-- the item looked up by name: its cheapest key with listings (a version bought: that version's), not one tried
local function OnBrowse()
    local p = pending
    if not (p and p.kind == "item" and p.browsing) then return end
    local id = p.base or p.itemID
    local best
    for _, r in ipairs((AH.GetBrowseResults and AH.GetBrowseResults()) or {}) do
        local k = r.itemKey
        if k and k.itemID == id and r.minPrice and r.minPrice > 0 and (not p.suffix or (k.itemSuffix or 0) == p.suffix) then
            local tried = false
            for _, t in ipairs(p.tried or {}) do
                if SameKey(t, k) then tried = true end
            end
            if not tried and (not best or r.minPrice < best.minPrice) then best = r end
        end
    end
    if not best then
        if not AH.HasFullBrowseResults or AH.HasFullBrowseResults() then
            p.browsing = false
            NoneToBuy(p, 0, 0)
        end
        return
    end
    p.browsing, p.key = false, best.itemKey
    Arm(p)
    local S = FT.Scanner
    S.sending = true
    local ok = pcall(AH.SendSearchQuery, p.key, PriceSort(), false)
    S.sending = false
    if not ok then
        pending = nil
        FT.Print(L["The purchase didn't go through."])
        Log(p, "call")
    end
end
FT.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", OnBrowse)
FT.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", OnBrowse)

FT.On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(auctionID)
    local p = pending
    if not (p and p.kind == "item" and p.confirmed) then return end
    if auctionID and auctionID ~= p.auctionID then return end
    FT.Print(string.format(L["Bought out: %s for %s."], Name(p.itemID), FT.Money(p.price)))
    Done(true)
end)

FT.On("AUCTION_HOUSE_SHOW_ERROR", function(code)
    local p = pending
    if not (p and p.kind == "item" and p.confirmed) then return end
    FT.Print(L["The purchase didn't go through."])
    Log(p, "error", { code = code })
    Done(true)
end)

---------------------------------------------------------------------------
-- The server too busy for our question; walking away
---------------------------------------------------------------------------
-- the game blocked our purchase: the game's window it is
FT.On("FT_BLOCKED", function(func)
    if not (type(func) == "string" and (func:find("Purchase", 1, true) or func:find("PlaceBid", 1, true))) then return end
    FT.ShowGameAH()
    FT.Print(L["WoW Forever lets only its own auction house window buy: buy there (the order book here shows what it costs)."])
    pending = nil
end)

FT.On("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function()
    local p = pending
    if not p or p.asking or p.confirmed then return end
    FT.Print(L["The auction house is busy: try again in a few seconds."])
    pending = nil
end)

FT.On("AUCTION_HOUSE_CLOSED", function()
    local p = pending
    if p then
        pending = nil
        FT.UI.CloseConfirm(p)
    end
end)
