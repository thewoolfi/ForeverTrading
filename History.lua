-- ForeverTrading: price history, kept by ForeverTrading itself.
--  * every item seen on the auction house gets a day candle (open, high, low, close of its lowest price,
--    the most listed and the most auctions that day) - for as long as Settings > Data says;
--  * the items that matter to you (your recipes and their materials, your watchlist, what you own, what you
--    opened) also get every single observation, for intraday candles;
--  * the last order book of every item seen this session (saved for the items that matter to you).
-- Everything is saved as short base-36 strings so the saved file stays small.
local ADDON, FT = ...

local H = {}
FT.Hist = H

local EPOCH = 1704067200 -- 2024-01-01: times inside the strings are minutes since then
local MERGE_WINDOW = 600 -- intraday: one record per 10 minutes of the clock (the newest look of them wins)
local PREV_GAP = 1800    -- "since the last check": the newest measurement at least half an hour older than now

---------------------------------------------------------------------------
-- base 36
---------------------------------------------------------------------------
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
-- every one- and two-digit number ready made: a number is put together two digits at a time
local ONE, TWO = {}, {}
for i = 0, 35 do ONE[i] = DIGITS:sub(i + 1, i + 1) end
for i = 0, 1295 do TWO[i] = ONE[math.floor(i / 36)] .. ONE[i % 36] end
local function Enc(n)
    n = math.floor((n or 0) + 0.5)
    if n <= 0 then return "0" end
    if n < 36 then return ONE[n] end
    if n < 1296 then return TWO[n] end
    local s = ""
    while n >= 1296 do
        s = TWO[n % 1296] .. s
        n = math.floor(n / 1296)
    end
    return (n < 36 and ONE[n] or TWO[n]) .. s
end
local function Dec(s)
    if not s or s == "" then return nil end
    return tonumber(s, 36)
end
local function Opt(n)
    return n and Enc(n) or ""
end
local function Minutes(t)
    return math.floor((t - EPOCH) / 60)
end
H.Enc, H.Dec = Enc, Dec

---------------------------------------------------------------------------
-- Items we keep every observation of
---------------------------------------------------------------------------
local universe = nil

function H.RebuildUniverse()
    local set = {}
    if FT.Craft and FT.Craft.EachItem then
        FT.Craft.EachItem(function(itemID) set[itemID] = true end)
    end
    for itemID in pairs(FT.db.watch) do set[itemID] = true end
    for _, itemID in ipairs(FT.db.viewed) do set[itemID] = true end
    if FT.Port and FT.Port.EachHolding then
        FT.Port.EachHolding(function(itemID) set[itemID] = true end)
    end
    universe = set
    local n = 0
    for _ in pairs(set) do n = n + 1 end
    H.universeSize = n
end

function H.UniverseSize()
    if not universe then H.RebuildUniverse() end
    return H.universeSize or 0
end

-- an item's version (Variants.lua: a negative key): as the item itself
local function ItemOf(key)
    if type(key) == "number" and key < 0 and FT.Var then return FT.Var.Base(key) end
    return key
end

-- it matters to you - your recipes and their materials, the watchlist, what you own, what you opened - or is a version of
-- such an item: whatever "intraday history for every item" says
function H.Matters(itemID)
    if not universe then H.RebuildUniverse() end
    return universe[ItemOf(itemID)] == true
end

-- every observation of it is kept: it matters to you, or that setting is on - for every item, but not for every version of
-- one (tens of thousands of them: H.Weight)
function H.Tracked(itemID)
    if FT.S.trackAll and not (type(itemID) == "number" and itemID < 0) then return true end
    return H.Matters(itemID)
end

function H.EachTracked(fn)
    if not universe then H.RebuildUniverse() end
    for itemID in pairs(universe) do fn(itemID) end
end

-- remember an item the user opened (it gets intraday history from now on)
function H.Viewed(itemID)
    local list = FT.db.viewed
    for i = #list, 1, -1 do
        if list[i] == itemID then table.remove(list, i) end
    end
    table.insert(list, 1, itemID)
    while #list > 40 do table.remove(list) end
    if universe then universe[itemID] = true end
end

FT.On("FT_RECIPES_CHANGED", function() universe = nil end)
FT.On("FT_INVENTORY_CHANGED", function() universe = nil end)
FT.On("FT_WATCH_CHANGED", function() universe = nil end)
FT.On("FT_SOURCES_CHANGED", function()
    universe = nil
    -- Auctionator or Mastercraft on or off: the prices read from them change everywhere
    if FT.Hist.MarkAll then FT.Hist.MarkAll() end
end)

---------------------------------------------------------------------------
-- Day candles: r.days[id] = finished days "d,o,h,l,c,q,n;...", r.today[id] = the newest day "d,o,h,l,c,q,n,m"
---------------------------------------------------------------------------
local todayCache = {} -- itemID -> { d, o, h, l, c, q, n, m }
local daysCache = {}  -- itemID -> parsed finished days
-- Written into the saved data at logout (the game saves it only then, or at a /reload): a price changes a table,
-- not the text - a full scan doesn't make a new text for every item (once a day two)
local dirtyToday = {}  -- itemID -> true: its newest day changed
local daysPending = {} -- itemID -> finished days not added to its text yet ("d,o,h,l,c,q,n;...")

local function ParseToday(str)
    if type(str) ~= "string" then return nil end
    local d, o, h, l, c, q, n, m = str:match("^(%w+),(%w+),(%w+),(%w+),(%w+),(%w*),(%w*),(%w*)$")
    if not d then return nil end
    return { d = Dec(d), o = Dec(o), h = Dec(h), l = Dec(l), c = Dec(c), q = Dec(q), n = Dec(n), m = Dec(m) or 0 }
end

local function DayRecord(t)
    return Enc(t.d) .. "," .. Enc(t.o) .. "," .. Enc(t.h) .. "," .. Enc(t.l) .. "," .. Enc(t.c) .. "," .. Opt(t.q) .. ","
        .. Opt(t.n)
end

local function ParseDays(str, out)
    out = out or {}
    if type(str) ~= "string" then return out end
    for rec in str:gmatch("([^;]+);") do
        local d, o, h, l, c, q, n = rec:match("^(%w+),(%w+),(%w+),(%w+),(%w+),(%w*),(%w*)$")
        if d then
            out[#out + 1] = { day = Dec(d), o = Dec(o), h = Dec(h), l = Dec(l), c = Dec(c), q = Dec(q), n = Dec(n) }
        end
    end
    return out
end

local function Today(itemID)
    local t = todayCache[itemID]
    if t then return t end
    t = ParseToday(FT.R().today[itemID])
    if t then todayCache[itemID] = t end
    return t
end

-- the finished days not written yet join its text (before the text is read)
local function FlushDaysOf(itemID)
    local add = daysPending[itemID]
    if not add then return end
    local r = FT.R()
    r.days[itemID] = (r.days[itemID] or "") .. add
    daysPending[itemID] = nil
end

local function Days(itemID)
    local p = daysCache[itemID]
    if p then return p end
    FlushDaysOf(itemID)
    p = ParseDays(FT.R().days[itemID])
    daysCache[itemID] = p
    return p
end

-- the last few finished days without reading the whole string
local function RecentDays(itemID, n)
    if daysCache[itemID] then
        local all, out = daysCache[itemID], {}
        for i = math.max(1, #all - n + 1), #all do out[#out + 1] = all[i] end
        return out
    end
    FlushDaysOf(itemID)
    local str = FT.R().days[itemID]
    if not str then return {} end
    local tail = str
    if #str > n * 44 then
        tail = str:sub(-n * 44)
        local cut = tail:find(";", 1, true)
        tail = cut and tail:sub(cut + 1) or ""
    end
    local out = ParseDays(tail)
    while #out > n do table.remove(out, 1) end
    return out
end

local function PruneDays(itemID)
    local keepFrom = FT.Day() - (FT.S.keepDaily or 90)
    local all = Days(itemID)
    local first = 1
    while all[first] and all[first].day < keepFrom do first = first + 1 end
    if first == 1 then return end
    local parts, kept = {}, {}
    for i = first, #all do
        local r = all[i]
        kept[#kept + 1] = r
        parts[#parts + 1] = DayRecord({ d = r.day, o = r.o, h = r.h, l = r.l, c = r.c, q = r.q, n = r.n }) .. ";"
    end
    daysCache[itemID] = kept
    FT.R().days[itemID] = #parts > 0 and table.concat(parts) or nil
    daysPending[itemID] = nil -- the days not written yet were among them
end

-- one price seen for one item: the day candle moves
local function ObserveDay(itemID, p, q, n, t)
    local r = FT.R()
    local d = FT.Day(t)
    local m = Minutes(t)
    local tr = Today(itemID)
    if tr and tr.d > d then return end -- an observation of a day already closed: leave the candles alone
    if tr and tr.d == d then
        if m >= tr.m then
            tr.c = p
            tr.m = m
        end
        if p > tr.h then tr.h = p end
        if p < tr.l then tr.l = p end
        if q and q > (tr.q or 0) then tr.q = q end
        if n and n > (tr.n or 0) then tr.n = n end
    else
        if tr then
            -- the old day is finished: it joins the history (its text at logout)
            local add = (daysPending[itemID] or "") .. DayRecord(tr) .. ";"
            daysPending[itemID] = add
            local cached = daysCache[itemID]
            if cached then
                cached[#cached + 1] = { day = tr.d, o = tr.o, h = tr.h, l = tr.l, c = tr.c, q = tr.q, n = tr.n }
            end
            if #(r.days[itemID] or "") + #add > ((FT.S.keepDaily or 90) + 10) * 30 then PruneDays(itemID) end
        end
        tr = { d = d, o = p, h = p, l = p, c = p, q = q, n = n, m = m }
        todayCache[itemID] = tr
    end
    if r.today[itemID] == nil then
        -- a new item: in the saved data at once (the lists of items go by it)
        r.today[itemID] = DayRecord(tr) .. "," .. Enc(tr.m)
    else
        dirtyToday[itemID] = true
    end
end

---------------------------------------------------------------------------
-- Intraday observations (the items that matter to you): r.snaps[id] = "t,p,q,n;..."
---------------------------------------------------------------------------
local cache = {}  -- itemID -> parsed { t = {}, p = {}, q = {}, n = {} }
local latest = {} -- itemID -> { p, q, n, sl, t, source, gone } this session, every item
local before = {} -- itemID -> the latest entry before the newest measurement (this session, every item)
local snapsFrom = {} -- itemID -> its first record not written into its text yet (at logout)

-- s = { t, p, q (listed), n (auctions), sl (sellers) }: "t,p,q,n,sl;" (sellers since 1.1.1, may be missing)
local function ParseSnaps(str)
    local s = { t = {}, p = {}, q = {}, n = {}, sl = {} }
    if type(str) ~= "string" then return s end
    for rec in str:gmatch("([^;]+);") do
        local a, b, c, d, e = rec:match("^(%w+),(%w+),(%w*),?(%w*),?(%w*)$")
        if a then
            local i = #s.t + 1
            s.t[i] = Dec(a) * 60 + EPOCH
            s.p[i] = Dec(b)
            s.q[i] = Dec(c)
            s.n[i] = Dec(d)
            s.sl[i] = Dec(e)
        end
    end
    return s
end

local function SnapRecord(t, p, q, n, sl)
    local rec = Enc(Minutes(t)) .. "," .. Enc(p) .. "," .. Opt(q) .. "," .. Opt(n)
    if sl then rec = rec .. "," .. Enc(sl) end
    return rec .. ";"
end

local function SerializeSnaps(s)
    local parts = {}
    for i = 1, #s.t do parts[#parts + 1] = SnapRecord(s.t[i], s.p[i], s.q[i], s.n[i], s.sl[i]) end
    return table.concat(parts)
end

function H.Snaps(itemID)
    local s = cache[itemID]
    if s then return s end
    local str = FT.R().snaps[itemID]
    if not str then return nil end
    s = ParseSnaps(str)
    cache[itemID] = s
    return s
end

local function PruneSnaps(itemID, s)
    local keep = FT.S.keepDays * 86400
    local maxN = FT.S.maxSnaps
    local now = time()
    local first = 1
    while first <= #s.t and (now - s.t[first] > keep or (#s.t - first + 1) > maxN) do
        first = first + 1
    end
    if first > 1 then
        local n = { t = {}, p = {}, q = {}, n = {}, sl = {} }
        for i = first, #s.t do
            local k = #n.t + 1
            n.t[k], n.p[k], n.q[k], n.n[k], n.sl[k] = s.t[i], s.p[i], s.q[i], s.n[i], s.sl[i]
        end
        cache[itemID] = n
        FT.R().snaps[itemID] = #n.t > 0 and SerializeSnaps(n) or nil
        snapsFrom[itemID] = nil -- written whole
        return n
    end
    return s
end

-- its records from `from` on into its text in `r` (the ones before are written already)
local function WriteSnaps(r, itemID, s, from)
    if not s then return end
    local str = r.snaps[itemID] or ""
    local pos, kept = 0, 0
    while kept < from - 1 do
        local nxt = str:find(";", pos + 1, true)
        if not nxt then break end
        pos, kept = nxt, kept + 1
    end
    local parts = { str:sub(1, pos) }
    for i = kept + 1, #s.t do parts[#parts + 1] = SnapRecord(s.t[i], s.p[i], s.q[i], s.n[i], s.sl[i]) end
    r.snaps[itemID] = #s.t > 0 and table.concat(parts) or nil
end

local function FlushSnapsOf(itemID)
    local from = snapsFrom[itemID]
    if not from then return end
    WriteSnaps(FT.R(), itemID, cache[itemID], from)
    snapsFrom[itemID] = nil
end

local function ObserveIntraday(itemID, p, q, n, t, sl)
    local s = H.Snaps(itemID)
    if not s then
        s = { t = {}, p = {}, q = {}, n = {}, sl = {} }
        cache[itemID] = s
    end
    local last = #s.t
    if last > 0 and t < s.t[last] then return end -- older than what we have
    -- one record per 10 minutes of the clock (a window that moved with every look would make the live updates
    -- of an hour one record, and nothing to compare with)
    if last > 0 and math.floor(t / MERGE_WINDOW) == math.floor(s.t[last] / MERGE_WINDOW) then
        -- the same moment of the market: the newest value wins
        s.t[last], s.p[last] = t, p
        if q then s.q[last] = q end
        if n then s.n[last] = n end
        if sl then s.sl[last] = sl end
        if not snapsFrom[itemID] or snapsFrom[itemID] > last then snapsFrom[itemID] = last end
    else
        last = last + 1
        s.t[last], s.p[last], s.q[last], s.n[last], s.sl[last] = t, p, q, n, sl
        if not snapsFrom[itemID] then snapsFrom[itemID] = last end
        if last > FT.S.maxSnaps then PruneSnaps(itemID, s) end
    end
end

-- Sources that tell the pages themselves when they are done (one item every few seconds, or a transfer
-- of thousands): no "prices changed" storm for each price
local QUIET = { live = true, peer = true }

---------------------------------------------------------------------------
-- What changed since a page last looked (the Market, the Deals, the item stats): the items whose prices came in -
-- they redo only those - or everything (a whole market came in, another auction house, history cleared).
-- A live update (the item you have open) the pages take in place by themselves.
---------------------------------------------------------------------------
local FOLLOW_MAX = 2000 -- more changed than this: everything again (cheaper than item by item)
local follows = {}       -- name -> { ids = { [itemID] = true }, n, all }

-- the items changed since the last call, how many, and whether everything is to be done again (the first call too)
function H.TakeChanged(name)
    local f = follows[name]
    follows[name] = { ids = {}, n = 0, all = false }
    if not f then return {}, 0, true end
    return f.ids, f.n, f.all
end

-- one item changed for one page (name), or for all of them (name nil); a version (a negative key) only for the item
-- stats - the market and the deals list items, not their versions
function H.MarkChanged(name, itemID)
    local version = type(itemID) == "number" and itemID < 0
    for key, f in pairs(follows) do
        if (name == nil or key == name) and not (version and key ~= "stats") and not f.all and not f.ids[itemID] then
            f.n = f.n + 1
            if f.n > FOLLOW_MAX then f.all, f.ids = true, {} else f.ids[itemID] = true end
        end
    end
end

-- everything to be done again, for one page or all of them
function H.MarkAll(name)
    for key, f in pairs(follows) do
        if name == nil or key == name then f.all, f.ids = true, {} end
    end
end

-- the source of the last prices: the one "prices changed" says
local pricesSource
local function FirePricesChanged() FT.Fire("FT_PRICES_CHANGED", pricesSource) end

---------------------------------------------------------------------------
-- One cheap lot isn't the price (Dragoy, issue #16: nabokov93). With the order book: a few lots far under the rest are passed
-- over. With the lowest price alone (a browse list, another player's prices): one far under the usual is doubted - the price
-- stays what it was - until its order book is read, or a look an hour later still finds it low. Only of the goods that matter
-- to you: theirs are read right after the scan (Scanner.lua) - and most sudden falls are real, so nothing is held back for long.
-- ("Intraday history for every item" doesn't make them matter: hundreds a scan would keep an old price, and nobody reads them.)
-- How many are a few: up to so many percent of all that is listed (Settings > Signals; 0: every lot counts).
---------------------------------------------------------------------------
local FEW_UNDER = 0.2    -- the few are passed over when they are cheaper than the rest by more than this
local SUDDEN = 0.6       -- a lowest price alone: doubted under this much of the last price and of the usual one
local STANDS = 3600      -- still low this much later: it is the price
local USUAL_DAYS = 3     -- the last price older than this says nothing about today's
local DOUBT_DAYS = 86400 -- a doubt older than this is another one

local function Few() return (FT.S and FT.S.fewLots or 3) / 100 end

-- the price by an order book's levels (cheapest first), and its cheapest lot when that isn't the price
function H.BookPrice(levels)
    local all, sum, solid, few = 0, 0, nil, Few()
    if few <= 0 then return levels[1][1] end
    for _, lv in ipairs(levels) do all = all + lv[2] end
    for _, lv in ipairs(levels) do
        sum = sum + lv[2]
        if sum > all * few then
            solid = lv[1]
            break
        end
    end
    local low = levels[1][1]
    for _, lv in ipairs(levels) do
        if not solid or lv[1] >= solid * (1 - FEW_UNDER) then return lv[1], lv[1] > low and low or nil end
    end
    return low
end

-- the middle close of its last days
local function UsualClose(itemID, tr)
    local closes = { tr.c }
    for _, c in ipairs(RecentDays(itemID, 5)) do closes[#closes + 1] = c.c end
    if #closes < 2 then return nil end
    table.sort(closes)
    return closes[math.ceil(#closes / 2)]
end

-- a lowest price alone: too low to be believed yet? (r.doubts[id] = when it was first seen so low: kept in the saved
-- data - the next look may come after a /reload)
local function Doubt(itemID, p, t)
    local r = FT.R()
    local since = r.doubts and r.doubts[itemID]
    local tr = Today(itemID)
    -- (gear sells one by one: its cheapest lot is the price)
    local usual = tr and p < tr.c * SUDDEN and Few() > 0 and FT.Day(t) - tr.d <= USUAL_DAYS and H.Matters(itemID)
        and not (FT.Var and FT.Var.Equipment(ItemOf(itemID))) and UsualClose(itemID, tr)
    local low = usual and p < usual * SUDDEN or false
    if tr and Minutes(t) < tr.m then return low end -- older than what we have
    if not low then
        if since then r.doubts[itemID] = nil end
        return false
    end
    if not since or t - since > DOUBT_DAYS then
        r.doubts = r.doubts or {}
        r.doubts[itemID] = t
        return true
    end
    if t - since < STANDS then return true end
    r.doubts[itemID] = nil
    return false
end

-- the items doubted now
function H.Doubted()
    local ids = {}
    for itemID in pairs(FT.R().doubts or {}) do
        local l = latest[itemID]
        if l and l.doubt then ids[#ids + 1] = itemID end
    end
    table.sort(ids)
    return ids
end

-- the cheapest lot of the newest look, the price or not (nil: none, or not looked at this session)
function H.Lowest(itemID)
    local l = latest[itemID]
    if not l or l.gone then return nil end
    return l.low or l.p
end

-- The one way prices come in: the lowest unit buyout `p` of an item, how many are listed `q`, in how many
-- auctions `n` by how many sellers `sl` (q, n and sl may be unknown), seen at time `t`, by `source`
-- ("full", "mine", "live", "auctionator"...); levels: its order book, when it was read
function H.Observe(itemID, p, q, n, t, source, sl, levels)
    itemID = type(itemID) == "number" and itemID or tonumber(itemID)
    if not itemID or type(p) ~= "number" or p <= 0 then return end
    t = t or time()
    local low, doubt
    if levels and levels[1] then
        p, low = H.BookPrice(levels)
        local r = FT.R()
        if r.doubts then r.doubts[itemID] = nil end
    elseif Doubt(itemID, p, t) then
        p, low, doubt = Today(itemID).c, p, true
    end
    local cur = latest[itemID]
    if not cur or t >= cur.t then
        -- the measurement before this one stays at hand (what changed since)
        if cur and not cur.gone and t - cur.t >= PREV_GAP then
            before[itemID] = cur
            cur = nil
        end
        if cur then
            -- the same table again (no new one for every price of a full scan)
            cur.p, cur.q, cur.n, cur.sl, cur.t, cur.source, cur.gone = p, q, n, sl, t, source, nil
            cur.low, cur.doubt = low, doubt
        else
            latest[itemID] = { p = p, q = q, n = n, sl = sl, t = t, source = source, low = low, doubt = doubt }
        end
    end
    ObserveDay(itemID, p, q, n, t)
    -- (a price in doubt is no measurement)
    if not doubt and H.Tracked(itemID) then ObserveIntraday(itemID, p, q, n, t, sl) end
    if source ~= "live" then H.MarkChanged(nil, itemID) end
    if not QUIET[source] then
        pricesSource = source
        FT.Debounce("pricesChanged", 1.0, FirePricesChanged)
    end
end

-- the prices seen since `since` (the newest of each item; not of its versions): fn(itemID, price, listed, t)
function H.EachSince(since, fn)
    local m0, doubts = Minutes(since), FT.R().doubts or {}
    for itemID in pairs(FT.R().today) do
        -- a version (Variants.lua: a negative key) is not given away, nor a price in doubt: it is an old one
        if type(itemID) == "number" and itemID > 0 and not doubts[itemID] then
            local l = latest[itemID]
            if l and l.p and l.t >= since then
                if not l.gone then fn(itemID, l.p, l.q, l.t) end
            else
                local tr = Today(itemID)
                if tr and tr.m >= m0 and not (l and l.gone and l.t >= tr.m * 60 + EPOCH) then
                    fn(itemID, tr.c, tr.q, tr.m * 60 + EPOCH)
                end
            end
        end
    end
end

-- a full scan didn't find it: none listed right now (its last price stays: today's, or of the last day it was seen)
function H.Gone(itemID, t, source)
    local cur = latest[itemID]
    local p = cur and cur.p
    if not p then
        local tr = Today(itemID)
        p = tr and tr.c
    end
    if not p then
        local last = RecentDays(itemID, 1)[1]
        p = last and last.c
    end
    latest[itemID] = { p = p, q = 0, n = 0, t = t or time(), source = source or "full", gone = true }
    local r = FT.R()
    if r.doubts then r.doubts[itemID] = nil end
    H.MarkChanged(nil, itemID)
end

function H.Latest(itemID)
    return latest[itemID]
end

-- when the item's price was last seen by any source (this session, or today's candle after a reload; nil: not today)
function H.LastSeen(itemID)
    local l = latest[itemID]
    local tr = Today(itemID)
    local t = tr and (tr.m * 60 + EPOCH) or nil
    if l and l.t and (not t or l.t > t) then t = l.t end
    return t
end

-- The measurement before the newest one, at least half an hour older: { t, p, q, n, sl } (nil: none known).
-- An item that matters to you has every measurement (the last scan, or the live update of half an hour ago);
-- any other one the one before the newest of this session.
function H.Previous(itemID)
    local cur = latest[itemID]
    local s = H.Snaps(itemID)
    local curT = (cur and cur.t) or (s and s.t[#s.t])
    if s and curT then
        for i = #s.t, 1, -1 do
            if s.t[i] <= curT - PREV_GAP then
                return { t = s.t[i], p = s.p[i], q = s.q[i], n = s.n[i], sl = s.sl[i] }
            end
        end
    end
    local b = before[itemID]
    if b and curT and b.t <= curT - PREV_GAP then return { t = b.t, p = b.p, q = b.q, n = b.n, sl = b.sl } end
    return nil
end

-- every item we have a day candle of (its versions not: H.EachVersion)
function H.EachItem(fn)
    local r = FT.R()
    local seen = {}
    for itemID in pairs(r.today) do
        seen[itemID] = true
        if type(itemID) == "number" and itemID > 0 then fn(itemID) end
    end
    for itemID in pairs(r.days) do
        if not seen[itemID] and type(itemID) == "number" and itemID > 0 then fn(itemID) end
    end
end

-- every version of an item (Variants.lua: a negative key) we have a day candle of
function H.EachVersion(fn)
    local r = FT.R()
    local seen = {}
    for key in pairs(r.today) do
        seen[key] = true
        if type(key) == "number" and key < 0 then fn(key) end
    end
    for key in pairs(r.days) do
        if not seen[key] and type(key) == "number" and key < 0 then fn(key) end
    end
end

-- its day candles of the days before today (of the house on), the last `n` finished ones and an open day left from
-- before (an item not seen since): { day, o, h, l, c, q, n }, oldest first
function H.PastDays(itemID, n)
    local out = RecentDays(itemID, n)
    local tr = Today(itemID)
    if tr and tr.d < FT.Day() then
        out[#out + 1] = { day = tr.d, o = tr.o, h = tr.h, l = tr.l, c = tr.c, q = tr.q, n = tr.n }
    end
    return out
end

-- Day candles from someone else (the exchange) into its history (of the house on): only the days it has nothing of
-- (its own stay), finished ones (before today), within the days kept. `recs`: { day, o, h, l, c, q, n }.
-- What came newer than its open day closes that day (it is finished then). The records taken in.
function H.MergeDays(itemID, recs)
    local today = FT.Day()
    local keepFrom = today - (FT.S.keepDaily or 90)
    local r = FT.R()
    local all = Days(itemID)
    local have = {}
    for _, x in ipairs(all) do have[x.day] = true end
    local tr = Today(itemID)
    if tr then have[tr.d] = true end
    local add, newest = {}, nil
    for _, x in ipairs(recs) do
        if x.day < today and x.day >= keepFrom and not have[x.day] and x.c and x.c > 0 then
            have[x.day] = true
            add[#add + 1] = x
            if not newest or x.day > newest then newest = x.day end
        end
    end
    if #add == 0 then return add end
    -- its open day is older than what came: that day is finished, it joins the others
    if tr and tr.d < newest then
        all[#all + 1] = { day = tr.d, o = tr.o, h = tr.h, l = tr.l, c = tr.c, q = tr.q, n = tr.n }
        todayCache[itemID], dirtyToday[itemID], r.today[itemID] = nil, nil, nil
    end
    for _, x in ipairs(add) do
        all[#all + 1] = { day = x.day, o = x.o or x.c, h = x.h or x.c, l = x.l or x.c, c = x.c, q = x.q, n = x.n }
    end
    table.sort(all, function(a, b) return a.day < b.day end)
    local parts = {}
    for _, x in ipairs(all) do
        parts[#parts + 1] = DayRecord({ d = x.day, o = x.o, h = x.h, l = x.l, c = x.c, q = x.q, n = x.n }) .. ";"
    end
    r.days[itemID] = table.concat(parts)
    daysCache[itemID], daysPending[itemID] = all, nil
    H.MarkChanged(nil, itemID)
    return add
end

-- the days (of the house on) with a whole-market scan logged - ours, Auctionator's or received: day -> true
function H.ScanDays()
    local out = {}
    for _, s in ipairs(FT.R().scans or {}) do
        if s.t then out[FT.Day(s.t)] = true end
    end
    return out
end

-- the last `n` day candles of an item (cheap: reads only the end of its history) and today's
function H.Recent(itemID, n)
    local out = RecentDays(itemID, n)
    local tr = Today(itemID)
    if tr then
        out[#out + 1] = { day = tr.d, o = tr.o, h = tr.h, l = tr.l, c = tr.c, q = tr.q, n = tr.n }
    end
    -- the days only Auctionator has (from before you scanned yourself): closing at their lowest price,
    -- the same as the day charts do
    if FT.Atr.On() then
        local atr = FT.Atr.Daily(itemID, FT.Day() - n + 1)
        if atr then
            local have, added = {}, false
            for _, r in ipairs(out) do have[r.day] = true end
            for d, row in pairs(atr) do
                if not have[d] then
                    out[#out + 1] = { day = d, o = row.low, h = row.high, l = row.low, c = row.low, q = row.qty }
                    added = true
                end
            end
            if added then table.sort(out, function(a, b) return a.day < b.day end) end
        end
    end
    return out
end

-- prune everything once after login (and an auction house's data the first time it is switched to), a little
-- each frame
local pruned = {}
local function PruneAll()
    local key = FT.houseKey
    if not key or pruned[key] then return end
    pruned[key] = true
    local r = FT.R()
    -- intraday records, then day candles (an item's versions have negative keys: no sign to tell them apart by)
    local ids = {}
    for itemID in pairs(r.snaps) do ids[#ids + 1] = itemID end
    local snaps = #ids
    for itemID in pairs(r.days) do ids[#ids + 1] = itemID end
    FT.Job("prune", #ids, function(i)
        -- the other house is on now: its own pruning follows
        if FT.houseKey ~= key then
            pruned[key] = nil
            return false
        end
        local id = ids[i]
        if i <= snaps then
            local s = H.Snaps(id)
            if s then PruneSnaps(id, s) end
            FlushSnapsOf(id) -- what isn't written yet is kept only in the parsed records
            cache[id] = nil
        else
            PruneDays(id)
            daysCache[id] = nil
        end
    end)
end
FT.On("FT_READY", PruneAll)

---------------------------------------------------------------------------
-- One auction house's saved data kept under two names (Core.lua, AdoptUnknown): put together, before any of it is read
---------------------------------------------------------------------------
-- two texts of "key,...;" records in the order of their keys (a day, a time); of a key in both a's stays
local function JoinRecords(a, b)
    if not a or a == "" then return b end
    if not b or b == "" then return a end
    local list, have = {}, {}
    for i, text in ipairs({ a, b }) do
        for rec in text:gmatch("[^;]+") do
            local key = rec:match("^%w+")
            if key and (have[key] or i) == i then
                have[key] = i
                list[#list + 1] = { at = Dec(key), n = #list, rec = rec }
            end
        end
    end
    table.sort(list, function(x, y)
        if x.at ~= y.at then return x.at < y.at end
        return x.n < y.n
    end)
    local parts = {}
    for i, x in ipairs(list) do parts[i] = x.rec end
    return table.concat(parts, ";") .. ";"
end

-- what is put together by its own rule: nothing more of it is taken as it lies
local JOINED = { days = true, today = true, snaps = true, books = true, sales = true, meta = true, scans = true, journalSeen = true }
-- `from`'s data into `into`'s, a day or a time in both stays as `into` has it; returns `into`
function H.JoinRealms(into, from)
    local function Each(field, join)
        into[field] = into[field] or {}
        for id, theirs in pairs(from[field] or {}) do
            local ours = into[field][id]
            into[field][id] = ours == nil and theirs or join(ours, theirs, id)
        end
    end
    for _, field in ipairs({ "days", "snaps", "sales" }) do
        Each(field, function(ours, theirs) return JoinRecords(ours, theirs) end)
    end
    -- the newest day: the later look's; the other one, when of an earlier day, is finished
    Each("today", function(ours, theirs, id)
        local a, b = ParseToday(ours), ParseToday(theirs)
        if not (a and b) then return a and ours or theirs end
        local newer = b.d > a.d or (b.d == a.d and b.m > a.m)
        if b.d > a.d then
            into.days[id] = JoinRecords(DayRecord(a) .. ";", into.days[id])
        elseif b.d < a.d then
            into.days[id] = JoinRecords(into.days[id], DayRecord(b) .. ";")
        end
        return newer and theirs or ours
    end)
    -- an open day must be after the finished ones: an older one joins them
    for id, text in pairs(into.days) do
        local tr, last = ParseToday(into.today[id]), text:sub(-60):match("(%w+),[^;]*;$")
        if tr and last and Dec(last) >= tr.d then
            into.days[id], into.today[id] = JoinRecords(text, DayRecord(tr) .. ";"), nil
        end
    end
    Each("books", function(ours, theirs)
        return (Dec(theirs:match("^%w+")) or 0) > (Dec(ours:match("^%w+")) or 0) and theirs or ours
    end)
    Each("meta", function(ours, theirs)
        return type(ours) == "number" and type(theirs) == "number" and math.max(ours, theirs) or ours
    end)
    local scans, at = into.scans or {}, {}
    for _, s in ipairs(scans) do at[s.t or 0] = true end
    for _, s in ipairs(from.scans or {}) do
        if not at[s.t or 0] then scans[#scans + 1] = s end
    end
    table.sort(scans, function(x, y) return (x.t or 0) < (y.t or 0) end)
    while #scans > 300 do table.remove(scans, 1) end
    into.scans = scans
    -- the deals journal: every deal of both, once
    if into.journal or from.journal then FT.Journal.Join(into, from) end
    -- the rest (the craft queue, the carry list, users met...): what `into` lacks
    for field, theirs in pairs(from) do
        local ours = into[field]
        if ours == nil then
            into[field] = theirs
        elseif type(ours) == "table" and type(theirs) == "table" and not JOINED[field] then
            for k, v in pairs(theirs) do
                if ours[k] == nil then ours[k] = v end
            end
        end
    end
    return into
end

---------------------------------------------------------------------------
-- Order books (the listings of an item at each price)
---------------------------------------------------------------------------
local books = {} -- this session, every item
local dirtyBooks = {} -- itemID -> true: its book goes into the saved data at logout (the items that matter to you)
local MAX_LEVELS = 30

local function BookText(book)
    local parts = { Enc(Minutes(book.t)) .. "," .. Enc(book.auctions or 0) .. "," .. Enc(book.qty or 0) .. ","
        .. Enc(book.sellers or 0) .. "," .. (book.source or "") .. ";" }
    for i = 1, math.min(#book.levels, MAX_LEVELS) do
        local lv = book.levels[i]
        parts[#parts + 1] = Enc(lv[1]) .. "," .. Enc(lv[2]) .. "," .. Enc(lv[3] or 0) .. ";"
    end
    return table.concat(parts)
end

-- book = { t, levels = { {price, qty, auctions, yours}, ... } cheapest first, auctions, qty, sellers, source, partial,
-- own = the auction house said which lots are yours (the 4th number of a level; not kept in the saved data) }
function H.SetBook(itemID, book)
    books[itemID] = book
    if H.Tracked(itemID) then dirtyBooks[itemID] = true end
end

local function ParseBook(str)
    local book
    for rec in str:gmatch("([^;]+);") do
        if not book then
            local t, a, q, s, src = rec:match("^(%w+),(%w+),(%w+),(%w+),(%w*)$")
            if not t then return nil end
            book = { t = Dec(t) * 60 + EPOCH, auctions = Dec(a), qty = Dec(q), sellers = Dec(s), source = src, levels = {} }
        else
            local p, q, n = rec:match("^(%w+),(%w+),(%w+)$")
            if p then book.levels[#book.levels + 1] = { Dec(p), Dec(q), Dec(n) } end
        end
    end
    return book
end

function H.Book(itemID)
    local b = books[itemID]
    if b then return b end
    local str = FT.R().books[itemID]
    if str then
        b = ParseBook(str)
        if b then
            books[itemID] = b
            return b
        end
    end
    -- Mastercraft's scan knows the price steps of the items on its shopping lists
    if FT.MC and FT.MC.Loaded() then
        local p, t, listed, tiers = FT.MC.Price(itemID)
        if p and type(tiers) == "table" and #tiers > 0 then
            local levels = {}
            for _, tier in ipairs(tiers) do levels[#levels + 1] = { tier[1], tier[2], 0 } end
            return { t = t, levels = levels, qty = listed, source = "mastercraft" }
        end
    end
    return nil
end

-- what buying `qty` costs walking up the book: total, enough, average
function H.CostToBuy(itemID, qty)
    local book = H.Book(itemID)
    if not book or #book.levels == 0 then return nil end
    local left, cost = qty, 0
    for _, lv in ipairs(book.levels) do
        local take = math.min(left, lv[2])
        cost = cost + take * lv[1]
        left = left - take
        if left <= 0 then break end
    end
    if left > 0 then
        cost = cost + left * book.levels[#book.levels][1]
        return cost, false, cost / qty
    end
    return cost, true, cost / qty
end

-- Each auction house's session caches apart: those of the house on are in use (the other house's prices on, or an
-- item window looking at the other house for a moment - FT.House.With - switches them there and back)
local sets, setKey = {}, nil
local function CurrentSet()
    return { cache = cache, latest = latest, before = before, books = books, today = todayCache, days = daysCache,
        dirtyToday = dirtyToday, daysPending = daysPending, snapsFrom = snapsFrom, dirtyBooks = dirtyBooks }
end
local function UseSet()
    local key = FT.houseKey or "?"
    if key == setKey then return end
    if setKey then sets[setKey] = CurrentSet() end
    local s = sets[key]
    if s then
        cache, latest, before, books, todayCache, daysCache = s.cache, s.latest, s.before, s.books, s.today, s.days
        dirtyToday, daysPending, snapsFrom, dirtyBooks = s.dirtyToday, s.daysPending, s.snapsFrom, s.dirtyBooks
    else
        cache, latest, before, books, todayCache, daysCache = {}, {}, {}, {}, {}, {}
        dirtyToday, daysPending, snapsFrom, dirtyBooks = {}, {}, {}, {}
    end
    setKey = key
end
-- what was read before is of the house on at login
FT.On("FT_LOGIN", function() setKey = FT.houseKey end)
FT.On("FT_HOUSE_USE", UseSet)
FT.On("FT_HOUSE_CHANGED", function()
    UseSet()
    H.MarkAll()
    C_Timer.After(5, PruneAll)
end)

-- what an auction house's set has not written into its saved data yet, written (`r`: its data); how many
local function FlushSet(s, r)
    local n = 0
    for id in pairs(s.dirtyToday) do
        local tr = s.today[id]
        if tr then r.today[id] = DayRecord(tr) .. "," .. Enc(tr.m) end
        n = n + 1
    end
    wipe(s.dirtyToday)
    for id, add in pairs(s.daysPending) do
        r.days[id] = (r.days[id] or "") .. add
        n = n + 1
    end
    wipe(s.daysPending)
    for id, from in pairs(s.snapsFrom) do
        WriteSnaps(r, id, s.cache[id], from)
        n = n + 1
    end
    wipe(s.snapsFrom)
    for id in pairs(s.dirtyBooks) do
        local b = s.books[id]
        if b then r.books[id] = BookText(b) end
        n = n + 1
    end
    wipe(s.dirtyBooks)
    return n
end

-- everything not written yet, of both auction houses: how many, in how many milliseconds
function H.FlushAll()
    local t0, n = FT.Clock(), 0
    local function One(s, r)
        if not (s and r and r.today and r.days and r.snaps and r.books) then return end
        local ok, k = pcall(FlushSet, s, r)
        if ok then n = n + k else geterrorhandler()(k) end
    end
    if setKey then One(CurrentSet(), FT.db.realms[setKey]) end
    for key, s in pairs(sets) do
        if key ~= setKey then One(s, FT.db.realms[key]) end
    end
    return n, FT.Clock() - t0
end

-- how many records wait to be written
function H.Unwritten()
    local n = 0
    local function Count(s)
        for _, t in ipairs({ s.dirtyToday, s.daysPending, s.snapsFrom, s.dirtyBooks }) do
            for _ in pairs(t) do n = n + 1 end
        end
    end
    Count(CurrentSet())
    for key, s in pairs(sets) do
        if key ~= setKey then Count(s) end
    end
    return n
end

-- the game saves the data now
FT.On("PLAYER_LOGOUT", function()
    if not FT.db then return end
    local n, ms = H.FlushAll()
    local t0 = FT.Clock()
    local ok, weight = pcall(H.Lighten)
    if not ok then geterrorhandler()(weight) end
    FT.db.perfLogout = { n = n, ms = ms, weight = ok and weight or nil, weighMs = FT.Clock() - t0 }
end)

-- forget all of our history of this server (of the auction house on)
function H.ClearAll()
    local r = FT.R()
    r.snaps, r.books, r.scans, r.days, r.today, r.listed, r.sales, r.doubts = {}, {}, {}, {}, {}, nil, nil, nil
    r.meta.listedAt = nil
    wipe(cache)
    wipe(latest)
    wipe(before)
    wipe(books)
    wipe(todayCache)
    wipe(daysCache)
    wipe(dirtyToday)
    wipe(daysPending)
    wipe(snapsFrom)
    wipe(dirtyBooks)
    H.MarkAll()
    FT.Fire("FT_DATA_CLEARED")
    FT.Fire("FT_PRICES_CHANGED", "clear")
end

---------------------------------------------------------------------------
-- Items long gone from the auction house: their history out (a smaller saved file, a quicker login)
---------------------------------------------------------------------------
-- the last day an item was seen in an auction house's data (`s`: that house's session caches, if any)
local function LastDay(r, s, itemID)
    local tr = (s and s.today[itemID]) or ParseToday(r.today[itemID])
    if tr then return tr.d end
    local all = (s and s.days[itemID]) or ParseDays(r.days[itemID])
    return #all > 0 and all[#all].day or nil
end

-- Items not seen on either auction house of this server for `days` days or more (none that matter to you): how
-- many, and how many characters of saved data they take. remove: their history goes (day candles, intraday
-- records, order books, what sold) - the other auction house's too.
function H.DropUnseen(days, remove)
    local cutoff = FT.Day() - days
    local items, chars, dropped = 0, 0, {}
    for _, house in ipairs({ "faction", "neutral" }) do
        local key = FT.HouseKey(house)
        local r = FT.db.realms[key]
        local s = (key == setKey) and CurrentSet() or sets[key]
        if r and r.today and r.days then
            local ids, seen = {}, {}
            for id in pairs(r.today) do
                seen[id] = true
                ids[#ids + 1] = id
            end
            for id in pairs(r.days) do
                if not seen[id] then ids[#ids + 1] = id end
            end
            for _, id in ipairs(ids) do
                local d = LastDay(r, s, id)
                if d and d < cutoff and not H.Matters(id) then
                    items = items + 1
                    chars = chars + #(r.today[id] or "") + #(r.days[id] or "") + #(r.snaps and r.snaps[id] or "")
                        + #(r.books and r.books[id] or "") + #(r.sales and r.sales[id] or "")
                    if remove then
                        r.today[id], r.days[id] = nil, nil
                        if r.snaps then r.snaps[id] = nil end
                        if r.books then r.books[id] = nil end
                        if r.sales then r.sales[id] = nil end
                        if r.listed then r.listed[id] = nil end
                        if r.doubts then r.doubts[id] = nil end
                        if s then
                            for _, t in ipairs({ s.today, s.days, s.cache, s.latest, s.before, s.books, s.dirtyToday,
                                s.daysPending, s.snapsFrom, s.dirtyBooks }) do
                                t[id] = nil
                            end
                        end
                        if key == FT.houseKey then dropped[id] = true end
                    end
                end
            end
        end
    end
    if remove and items > 0 then
        H.MarkAll()
        FT.Fire("FT_ITEMS_DROPPED", dropped)
        FT.Fire("FT_PRICES_CHANGED", "clear")
    end
    return items, chars
end

---------------------------------------------------------------------------
-- How much the game can load. To it the saved file is one piece of Lua, and one piece holds at most 262143 different numbers
-- and texts: with one more it isn't read at all, and all that is in it is lost. So it is weighed before the game writes it,
-- and what matters least goes when it comes near that. (1.1.7 - 1.1.2027 with "intraday history for every item" on: every
-- version of every piece of gear was kept too, 42 000 of them - from 63% to 85% of it in two days.)
---------------------------------------------------------------------------
H.MOST = 262143
local SAFE = 0.9
local VERSIONS_KEPT = 3000 -- versions of gear that don't matter to you: at most so many, the ones seen last
local NAMES_KEPT = 5000    -- names of versions learned: above this only of those kept
local UNSEEN = { 60, 30, 14, 7 } -- days

-- the different numbers and texts in the saved data
function H.Weight(data)
    local seen, n = {}, 0
    local function Walk(t)
        for k, v in pairs(t) do
            if not seen[k] then seen[k], n = true, n + 1 end
            local kind = type(v)
            if kind == "table" then
                Walk(v)
            elseif (kind == "string" or kind == "number") and not seen[v] then
                seen[v], n = true, n + 1
            end
        end
    end
    Walk(data)
    return n
end

local ALL = { "today", "days", "snaps", "books", "sales", "listed" }
local MORE = { "snaps", "books", "sales", "listed" } -- without the day candles
local function Drop(r, id, stores)
    for _, f in ipairs(stores) do
        if type(r[f]) == "table" then r[f][id] = nil end
    end
end
-- the items (keys) of an auction house's saved data
local function Keys(r)
    local ids, seen = {}, {}
    for _, f in ipairs(ALL) do
        for id in pairs(type(r[f]) == "table" and r[f] or {}) do
            if not seen[id] then
                seen[id] = true
                ids[#ids + 1] = id
            end
        end
    end
    return ids
end
local function IsVersion(id) return type(id) == "number" and id < 0 end

-- the versions of gear that don't matter to you, of this server and side (what matters elsewhere isn't known here): the
-- days they were seen last, the newest first, as many whole days as fit VERSIONS_KEPT; the others go
local function DropVersions(most)
    for _, house in ipairs({ "faction", "neutral" }) do
        local r = FT.db.realms[FT.HouseKey(house)]
        if r and r.today and r.days then
            local byDay, days, n = {}, {}, 0
            for _, id in ipairs(Keys(r)) do
                if IsVersion(id) and not H.Matters(id) then
                    local d = LastDay(r, nil, id) or 0
                    if not byDay[d] then byDay[d], days[#days + 1] = {}, d end
                    table.insert(byDay[d], id)
                    n = n + 1
                end
            end
            if n > most then
                table.sort(days, function(a, b) return a > b end)
                local kept, full = 0, false
                for _, d in ipairs(days) do
                    full = full or kept + #byDay[d] > most
                    if full then
                        for _, id in ipairs(byDay[d]) do Drop(r, id, ALL) end
                    else
                        kept = kept + #byDay[d]
                    end
                end
                FT.Debug("versions of gear:", n, "that don't matter to you, kept", kept)
            end
        end
    end
end

-- the names (and item levels) learned of versions nowhere kept, when there are very many
local function DropNames(most)
    local tables = { FT.db.vlevel }
    for _, t in pairs(FT.db.vnames or {}) do tables[#tables + 1] = t end
    local many = false
    for _, t in ipairs(tables) do
        local n = 0
        for _ in pairs(t) do n = n + 1 end
        many = many or n > most
    end
    if not many then return end
    local kept = {}
    for _, r in pairs(FT.db.realms) do
        for _, f in ipairs({ "today", "days" }) do
            for id in pairs(type(r[f]) == "table" and r[f] or {}) do kept[id] = true end
        end
    end
    for _, inv in pairs(FT.db.inv or {}) do
        for _, f in ipairs({ "bagsV", "bankV", "mailV" }) do
            for id in pairs(type(inv) == "table" and inv[f] or {}) do kept[id] = true end
        end
    end
    for _, t in ipairs(tables) do
        for id in pairs(t) do
            if not kept[id] and not H.Matters(id) then t[id] = nil end
        end
    end
end

-- what your characters of any server and side have, can make and need for it (H.Matters knows those of this side)
local function Everywhere()
    local set = {}
    local function Add(id) if type(id) == "number" then set[ItemOf(id)] = true end end
    local function List(t) return type(t) == "table" and t or {} end
    for _, inv in pairs(List(FT.db.inv)) do
        for _, f in ipairs({ "bags", "bank", "mail" }) do
            for id in pairs(List(List(inv)[f])) do Add(id) end
        end
    end
    for _, profs in pairs(List(FT.db.recipes)) do
        for _, data in pairs(List(profs)) do
            for _, recipe in ipairs(List(List(data).list)) do
                Add(recipe.output)
                for _, part in ipairs(List(recipe.reagents)) do Add(part.itemID) end
            end
        end
    end
    return set
end

-- Before the saved data is written: what the versions of gear take too much, then - only when the file comes near the most
-- the game can load - what matters least, step by step. Returns what it weighs then.
function H.Lighten()
    DropVersions(VERSIONS_KEPT)
    DropNames(NAMES_KEPT)
    local most = H.MOST * SAFE
    local n = H.Weight(FT.db)
    if n <= most then return n end
    local was = n
    local here = { [FT.HouseKey("faction")] = true, [FT.HouseKey("neutral")] = true }
    local yours = Everywhere()
    local function Other(id) return not (H.Matters(id) or yours[ItemOf(id)]) end
    local function Each(fn)
        for key, r in pairs(FT.db.realms) do
            if type(r) == "table" and type(r.today) == "table" and type(r.days) == "table" then
                for _, id in ipairs(Keys(r)) do fn(r, id, here[key]) end
            end
        end
    end
    local steps = {
        -- within the day, order books, sales: of the items that don't matter to you, here - then of the other servers' and sides'
        function() Each(function(r, id, mine) if mine and Other(id) then Drop(r, id, MORE) end end) end,
        function()
            DropVersions(0)
            DropNames(0)
        end,
        function() Each(function(r, id, mine) if not mine and Other(id) then Drop(r, id, IsVersion(id) and ALL or MORE) end end) end,
    }
    -- the items long not seen, wherever
    for _, days in ipairs(UNSEEN) do
        steps[#steps + 1] = function()
            local cutoff = FT.Day() - days
            Each(function(r, id) if Other(id) and (LastDay(r, nil, id) or 0) < cutoff then Drop(r, id, ALL) end end)
        end
    end
    -- very many servers looked at this week: here is what counts
    steps[#steps + 1] = function() Each(function(r, id, mine) if not mine and Other(id) then Drop(r, id, ALL) end end) end
    for _, step in ipairs(steps) do
        step()
        n = H.Weight(FT.db)
        if n <= most then break end
    end
    FT.db.lightened = { t = time(), from = was, to = n } -- (said at the next login)
    return n
end

FT.On("FT_READY", function()
    local x = FT.db.lightened
    if not x then return end
    FT.db.lightened = nil
    C_Timer.After(8, function()
        FT.Print(FT.L["The saved history had grown nearly too big for the game to load: the oldest of what doesn't matter to you was removed. Your recipes' items, the watchlist and what you own keep theirs."])
    end)
end)

-- items with history, and the size of what is saved (characters)
function H.Footprint()
    local r = FT.R()
    local items, size, seen = 0, 0, {}
    for id, str in pairs(r.today) do
        seen[id] = true
        items = items + 1
        size = size + #str
    end
    for id, str in pairs(r.days) do
        if not seen[id] then items = items + 1 end
        size = size + #str
    end
    for _, str in pairs(r.snaps) do size = size + #str end
    for _, str in pairs(r.books) do size = size + #str end
    return items, size
end

---------------------------------------------------------------------------
-- Scan log (the whole market after each full scan) and scan times
---------------------------------------------------------------------------
-- in time order (a scan received from someone else may be older than our last one)
local marketScans -- the log as the pages read it (H.MarketScans): { scans = the log it was made of, n, list }
function H.LogScan(entry)
    local scans = FT.R().scans
    local i = #scans + 1
    while i > 1 and (scans[i - 1].t or 0) > (entry.t or 0) do i = i - 1 end
    table.insert(scans, i, entry)
    while #scans > 300 do table.remove(scans, 1) end
    marketScans = nil
end

local function Median(list)
    if #list == 0 then return nil end
    table.sort(list)
    local m = #list
    if m % 2 == 1 then return list[(m + 1) / 2] end
    return (list[m / 2] + list[m / 2 + 1]) / 2
end

-- The scan log as the pages read it: without the points far off the scans around them (the median of up to 5 on
-- each side) - fewer than half their items (a scan cut short, a list another search replaced, a part of someone's
-- scan received: 1.1.6 and before logged those as whole ones) or under a quarter of their value (no whole market's).
H.PART_ITEMS, H.PART_VALUE = 0.5, 0.25
function H.MarketScans()
    local scans = FT.R().scans or {}
    local n = #scans
    local c = marketScans
    if c and c.scans == scans and c.n == n then return c.list end
    local list = {}
    for i, s in ipairs(scans) do
        local items, values = {}, {}
        for j = math.max(1, i - 5), math.min(n, i + 5) do
            local o = scans[j]
            if j ~= i then
                if o.items and o.items > 0 then items[#items + 1] = o.items end
                if o.value and o.value > 0 then values[#values + 1] = o.value end
            end
        end
        local mi, mv = Median(items), Median(values)
        local thin = mi and s.items and s.items < mi * H.PART_ITEMS
        local cheap = mv and (s.value or 0) < mv * H.PART_VALUE
        if not (thin or cheap) then list[#list + 1] = s end
    end
    marketScans = { scans = scans, n = n, list = list }
    return list
end

-- how many items a whole scan of this auction house finds: the median of its last ones (up to 10, of the last 7
-- days); nil while it has none
function H.UsualItems()
    local scans, list, now = H.MarketScans(), {}, time()
    for i = #scans, 1, -1 do
        local s = scans[i]
        if not s.t or now - s.t > 7 * 86400 then break end
        if s.items and s.items > 0 then list[#list + 1] = s.items end
        if #list >= 10 then break end
    end
    return Median(list)
end

-- Is a scan of `items` items the whole auction house? Under half of what its scans usually find it is a part (cut
-- short, or another search's list taken for the whole one): its prices count, but not as a scan of the whole market.
-- Any is while there are no scans to hold it against. Also: the usual count.
function H.WholeMarket(items)
    local usual = H.UsualItems()
    return usual == nil or (items or 0) >= usual * H.PART_ITEMS, usual
end

-- a logged scan within a minute of `t` (the same scan heard twice)
function H.HasScan(t)
    for _, s in ipairs(FT.R().scans) do
        if s.t and math.abs(s.t - t) < 60 then return true end
    end
    return false
end

-- kind: "full", "mine" or "peer" (a whole-market scan received from another ForeverTrading user)
function H.MarkScan(kind, t)
    local meta = FT.R().meta
    t = t or time()
    meta.lastScan = math.max(meta.lastScan or 0, t)
    if kind == "full" then meta.lastFull = t end
    if kind == "mine" then meta.lastMine = t end
    if kind == "peer" then meta.lastPeer = math.max(meta.lastPeer or 0, t) end
end

function H.LastScan(kind)
    local meta = FT.R().meta
    if kind == "full" then return meta.lastFull end
    if kind == "mine" then return meta.lastMine end
    if kind == "peer" then return meta.lastPeer end
    return meta.lastScan
end

-- On how many of the last `window` days the whole market of this auction house was seen (our full scans, received
-- ones, Auctionator's): how long it has been watched - the most history an item can have of our own. The pages ask
-- for fewer days of prices while it is less (a new auction house, Auctionator off: our own scans only).
local watched = {} -- window -> { house, day, count, last, n }
function H.WatchedDays(window)
    local scans = FT.R().scans or {}
    local today, count = FT.Day(), #scans
    local last = count > 0 and scans[count].t or 0
    local w = watched[window]
    if w and w.house == FT.houseKey and w.day == today and w.count == count and w.last == last then return w.n end
    local seen, n = {}, 0
    for _, s in ipairs(scans) do
        local d = s.t and FT.Day(s.t)
        if d and d > today - window and d <= today and not seen[d] then
            seen[d] = true
            n = n + 1
        end
    end
    watched[window] = { house = FT.houseKey, day = today, count = count, last = last, n = n }
    return n
end

-- the time of the newest prices of the whole market we have: our full scan or one received
function H.MarketTime()
    local meta = FT.R().meta
    return math.max(meta.lastFull or 0, meta.lastPeer or 0)
end

---------------------------------------------------------------------------
-- The price now: price, time it was seen, source, listed now, gone
---------------------------------------------------------------------------
-- An item not looked at in this session (a /reload, an item of the days before), seen last before `t`: true when the last
-- whole scan came after that - it found none (in the session of the scan H.Gone says so). Not of a version (Variants.lua):
-- a scan may have seen it without knowing it.
local function GoneBefore(itemID, t)
    local scan = type(itemID) == "number" and itemID > 0 and FT.R().meta.lastFull
    return scan and t < scan or nil
end

-- what the day candles say: price, time, listed, gone
local function OfTheDays(itemID)
    local tr = Today(itemID)
    if tr then
        local t = tr.m * 60 + EPOCH
        local gone = GoneBefore(itemID, t + 120)
        return tr.c, t, gone and 0 or tr.q, gone
    end
    local last = RecentDays(itemID, 1)[1]
    if last then
        local gone = GoneBefore(itemID, FT.DayStart(last.day + 1))
        return last.c, FT.DayStart(last.day) + 43200, gone and 0 or last.q, gone
    end
end

function FT.Price(itemID)
    if not itemID then return nil end
    local l = latest[itemID]
    if l and l.p then return l.p, l.t, l.source, l.q, l.gone end
    local dp, dt, dq, dgone = OfTheDays(itemID)
    if dp then return dp, dt, "history", dq, dgone end
    if FT.S.useAuctionator and FT.Atr.Loaded() then
        local e = FT.Atr.Entry(itemID)
        if e and type(e.m) == "number" and e.m > 0 then
            local lastDay = FT.Atr.LastDay(e)
            local t = lastDay and math.min(time(), FT.DayStart(lastDay) + 43200) or nil
            return e.m, t, "auctionator", e.a and lastDay and e.a[tostring(lastDay)]
        end
    end
    -- never seen by our scans: TSM's lowest buyout of your realm (its last download)
    if FT.TSM and FT.TSM.On() then
        local p, t = FT.TSM.Price(itemID)
        if p then return p, t, "tsm" end
    end
    return nil
end

---------------------------------------------------------------------------
-- Either auction house (House.lua): the one on as this session saw it, the other as it was saved (nothing of
-- it is in this session's caches) - for the deals between the two
---------------------------------------------------------------------------
local function TailDays(str, n)
    if type(str) ~= "string" then return {} end
    local tail = str
    if #str > n * 44 then
        tail = str:sub(-n * 44)
        local cut = tail:find(";", 1, true)
        tail = cut and tail:sub(cut + 1) or ""
    end
    local out = ParseDays(tail)
    while #out > n do table.remove(out, 1) end
    return out
end

-- the other auction house's data (nil: never scanned there) and this session's caches of it (nil: none)
local function OtherRealm(house)
    local key = FT.HouseKey(house)
    return FT.db.realms[key], sets[key]
end

-- its newest day there
local function TodayIn(house, itemID)
    if house == FT.house then return Today(itemID) end
    local r, s = OtherRealm(house)
    local tr = s and s.today[itemID]
    if tr then return tr end
    tr = r and r.today and ParseToday(r.today[itemID])
    -- kept with that house's caches: parsed from its saved data, the same as it would read itself
    if tr and s then s.today[itemID] = tr end
    return tr
end

-- its last `n` finished days there, oldest first
local function DaysIn(house, itemID, n)
    if house == FT.house then return RecentDays(itemID, n) end
    local r, s = OtherRealm(house)
    if not (r and r.days) then return {} end
    if s then
        local all = s.days[itemID]
        if all then
            local out = {}
            for i = math.max(1, #all - n + 1), #all do out[#out + 1] = all[i] end
            return out
        end
        local add = s.daysPending[itemID]
        if add then
            r.days[itemID] = (r.days[itemID] or "") .. add
            s.daysPending[itemID] = nil
        end
    end
    return TailDays(r.days[itemID], n)
end

-- the lowest price there, when it was seen, how many were listed (nil: not seen there, or none left)
function H.PriceIn(house, itemID)
    if house == FT.house then
        local l = latest[itemID]
        if l and l.p then
            if l.gone then return nil end
            return l.p, l.t, l.q
        end
        local p, t, q, gone = OfTheDays(itemID)
        if not p or gone then return nil end
        return p, t, q
    end
    local tr = TodayIn(house, itemID)
    if tr then return tr.c, tr.m * 60 + EPOCH, tr.q end
    local last = DaysIn(house, itemID, 1)[1]
    if last then return last.c, FT.DayStart(last.day) + 43200, last.q end
    return nil
end

-- the closes of its last `n` days there (today's the last), oldest first
function H.ClosesIn(house, itemID, n)
    local out = {}
    for _, d in ipairs(DaysIn(house, itemID, n)) do out[#out + 1] = d.c end
    local tr = TodayIn(house, itemID)
    if tr then out[#out + 1] = tr.c end
    while #out > n do table.remove(out, 1) end
    return out
end

-- its order book there (saved for the items that matter to you; of the house on, this session's too)
function H.BookIn(house, itemID)
    if house == FT.house then return H.Book(itemID) end
    local r, s = OtherRealm(house)
    local b = s and s.books[itemID]
    if b then return b end
    local str = r and r.books and r.books[itemID]
    return str and ParseBook(str) or nil
end

-- when the whole market there was last seen (a full scan, or one received), nil: never
function H.MarketTimeIn(house)
    local r = (house == FT.house) and FT.R() or OtherRealm(house)
    local meta = r and r.meta
    if not meta then return nil end
    local t = math.max(meta.lastFull or 0, meta.lastPeer or 0, meta.lastScan or 0)
    return t > 0 and t or nil
end

---------------------------------------------------------------------------
-- Candles
---------------------------------------------------------------------------
-- day candles for the last `days` days: { t, day, o, h, l, c, v, n, own }
-- Ours are complete; a day only Auctionator has (before you scanned yourself) gets its low and high,
-- closes at its low (what you could buy for) and opens at the close before it.
function H.Daily(itemID, days)
    local today = FT.Day()
    local from = today - (days or 60) + 1
    local map = {}
    for _, r in ipairs(Days(itemID)) do
        if r.day >= from then
            map[r.day] = { day = r.day, o = r.o, h = r.h, l = r.l, c = r.c, v = r.q, n = r.n, own = true }
        end
    end
    local tr = Today(itemID)
    if tr and tr.d >= from then
        map[tr.d] = { day = tr.d, o = tr.o, h = tr.h, l = tr.l, c = tr.c, v = tr.q, n = tr.n, own = true }
    end
    if FT.S.useAuctionator and FT.Atr.Loaded() then
        local atr = FT.Atr.Daily(itemID, from)
        if atr then
            for d, row in pairs(atr) do
                if not map[d] then map[d] = { day = d, h = row.high, l = row.low, v = row.qty } end
            end
        end
    end
    local keys = {}
    for d in pairs(map) do keys[#keys + 1] = d end
    table.sort(keys)
    local out, prevC = {}, nil
    for _, d in ipairs(keys) do
        local c = map[d]
        if not c.c then c.c = c.l end
        if not c.o then c.o = prevC or c.h end
        c.h = math.max(c.h or c.c, c.o, c.c)
        c.l = math.min(c.l or c.c, c.o, c.c)
        c.t = FT.DayStart(d)
        prevC = c.c
        out[#out + 1] = c
    end
    -- the newest price of today closes today's candle
    local last = out[#out]
    local l = latest[itemID]
    if last and last.day == today and l and l.p and not l.gone then
        last.c = l.p
        last.h = math.max(last.h, l.p)
        last.l = math.min(last.l, l.p)
    end
    return out
end

-- candles of `bucket` seconds from the intraday observations
function H.Intraday(itemID, bucket, maxCount)
    local s = H.Snaps(itemID)
    local out = {}
    if not s or #s.t == 0 then return out end
    local cur
    for i = 1, #s.t do
        local b = math.floor(s.t[i] / bucket) * bucket
        local p = s.p[i]
        if not cur or cur.t ~= b then
            cur = { t = b, o = p, h = p, l = p, c = p, v = s.q[i], n = s.n[i], own = true }
            out[#out + 1] = cur
        else
            cur.c = p
            if p > cur.h then cur.h = p end
            if p < cur.l then cur.l = p end
            if s.q[i] then cur.v = math.max(cur.v or 0, s.q[i]) end
            if s.n[i] then cur.n = s.n[i] end
        end
    end
    if maxCount and #out > maxCount then
        local trimmed = {}
        for i = #out - maxCount + 1, #out do trimmed[#trimmed + 1] = out[i] end
        out = trimmed
    end
    return out
end

-- week candles from day candles
local function Weekly(daily)
    local out, cur = {}, nil
    for _, d in ipairs(daily) do
        local w = math.floor((d.day + 2) / 7) -- weeks start on Monday (day 0 = Wed 2020-01-01, day 5 = Monday)
        if not cur or cur.week ~= w then
            cur = { week = w, t = d.t, o = d.o, h = d.h, l = d.l, c = d.c, v = d.v }
            out[#out + 1] = cur
        else
            cur.c = d.c
            cur.h = math.max(cur.h, d.h)
            cur.l = math.min(cur.l, d.l)
            if d.v then cur.v = math.max(cur.v or 0, d.v) end
        end
    end
    return out
end

-- candles for a chart: tf = "1H", "4H", "1D", "1W"
function H.Series(itemID, tf)
    if tf == "1H" then return H.Intraday(itemID, 3600, 240) end
    if tf == "4H" then return H.Intraday(itemID, 14400, 240) end
    if tf == "1W" then return Weekly(H.Daily(itemID, 365)) end
    return H.Daily(itemID, 120)
end
