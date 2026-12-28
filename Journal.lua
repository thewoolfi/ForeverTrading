-- ForeverTrading: the deals journal - what you really bought and sold at the auction house, and what it brought.
-- The auction house's mail says it exactly (its invoice: the price, the cut, the deposit back, how many, who),
-- read when you open your mailbox; the deposits of what you post here are written when you post. Kept per server
-- and side (all your characters, both auction houses), 90 days.
--   S sold: v = the price, f = the cut          B bought: v = the price paid
--   D deposit paid: v, f = for how long (1-3: as you post; 0: not known), 4 more at Blackwater
--   R deposit back (with a sale): v
--   X expired, C cancelled (came back by mail): how many; f = 1: a letter of Blackwater's
-- An item's version ("of the Monkey": Variants.lua) is written after it (its suffix): what came back is told by it.
local ADDON, FT = ...
local L = FT.L

local J = {}
FT.Journal = J

local KEEP = 90 * 86400
local MAX_EVENTS = 4000

local events      -- parsed: { { t, k, id, q, v, f, key = its version's (none: the item) }, ... } oldest first
local byKey       -- the same, by item or version (made when first asked)
local backs = {}  -- J.Returns' answers, until the next event
local Enc, Dec = FT.Hist.Enc, FT.Hist.Dec

local function Forget()
    byKey = nil
    wipe(backs)
end

-- A letter is known by what it is (LetterKey) and by when it runs out, which the client counts anew each time: within so
-- many seconds it is the same one
local SAME = 300
-- what a letter is: its kind, the item, the money of the deal. Not who bought or sold - that name comes a moment after
-- the letter - nor what the client may say later of it
local function LetterKey(kind, name, value)
    return kind .. "|" .. tostring(name) .. "|" .. tostring(value)
end

-- Before 1.1.2027 the other player's name was a part of it: read before that name came, then with it, a letter was counted
-- twice. The letters read in the last 30 days are still known: the second count of each goes out of the journal.
local function Repair(r)
    r.journalV = 2
    local seen, nameless, twice = {}, {}, {}
    for old, list in pairs(r.journalSeen) do
        local kind, name, who, value = old:match("^(%a+)|(.+)|([^|]*)|([^|]*)|[^|]*$")
        if kind then
            local key, into = LetterKey(kind, name, value), who == "" and nameless or seen
            into[key] = into[key] or {}
            for _, e in ipairs(list) do table.insert(into[key], e) end
        end
    end
    for key, list in pairs(nameless) do
        local named, used, alone = seen[key] or {}, {}, {}
        for _, e in ipairs(list) do
            local found
            for i, x in ipairs(named) do
                if not found and not used[i] and math.abs(x - e) < SAME then found = i end
            end
            if found then
                used[found] = true
                twice[#twice + 1] = { kind = key:match("^%a+"), value = tonumber(key:match("[^|]*$")), t = e - 30 * 86400 }
            else
                alone[#alone + 1] = e
            end
        end
        for _, e in ipairs(alone) do named[#named + 1] = e end
        seen[key] = named
    end
    r.journalSeen = seen
    if #twice == 0 then return end
    local records = {}
    for rec in r.journal:gmatch("[^;]+") do records[#records + 1] = rec end
    -- of two records alike about that time the second goes; its item
    local function Drop(k, t, value, id)
        local first = {}
        for i, rec in ipairs(records) do
            local at, kind, item, _, v = rec:match("^(%w+),(%a),(%w*),(%w*),(%w*)")
            if kind == k and math.abs(Dec(at) - t) < SAME and (not value or Dec(v) == value) and (not id or item == id) then
                local what = rec:match(",(.*)$")
                if first[what] then
                    table.remove(records, i)
                    return item
                end
                first[what] = true
            end
        end
    end
    for _, x in ipairs(twice) do
        if x.kind == "sold" then
            local item = Drop("S", x.t, x.value)
            if item then Drop("R", x.t, nil, item) end -- its deposit, given back twice too
        elseif x.kind == "won" then
            Drop("B", x.t, x.value)
        end
    end
    r.journal = #records > 0 and table.concat(records, ";") .. ";" or ""
    FT.Debug("journal:", #twice, "letters had been counted twice")
end

-- One side's journal kept under two names of its server (History.lua, H.JoinRealms): `from`'s into `into`'s. A letter lies in
-- the mailbox for days and was read under both: one deal all the same.
function J.Join(into, from)
    -- of `list` those not among the `known`: alike and less than `within` seconds apart, each known one stands for one
    local function NewOnes(known, list, within)
        local function Earlier(x, y) return x.t < y.t end
        table.sort(known, Earlier)
        table.sort(list, Earlier)
        local k, out = 1, {}
        for _, e in ipairs(list) do
            while known[k] and known[k].t <= e.t - within do k = k + 1 end
            if known[k] and known[k].t < e.t + within then k = k + 1 else out[#out + 1] = e end
        end
        return out
    end
    for _, r in ipairs({ into, from }) do
        r.journal, r.journalSeen = r.journal or "", r.journalSeen or {}
        if (r.journalV or 1) < 2 then Repair(r) end
    end
    -- the letters known
    local function Times(list)
        local out = {}
        for i, t in ipairs(list or {}) do out[i] = { t = t } end
        return out
    end
    for key, list in pairs(from.journalSeen) do
        local known = into.journalSeen[key] or {}
        for _, e in ipairs(NewOnes(Times(known), Times(list), SAME)) do known[#known + 1] = e.t end
        into.journalSeen[key] = known
    end
    -- the deals. Alike: of one kind and item, for the same money (what came back unsold: as many) - not the count of a sale,
    -- written wrong before 1.1.7. A deposit is written as it is paid: the same one to the second
    local alike, all, n = {}, {}, 0
    for i, r in ipairs({ into, from }) do
        for rec in r.journal:gmatch("[^;]+") do
            local at, kind, id, q, v = rec:match("^(%w+),(%a),(%w*),(%w*),(%w*)")
            if at then
                local key = kind .. "," .. id .. "," .. ((kind == "X" or kind == "C") and q or v)
                alike[key] = alike[key] or { within = kind == "D" and 1 or SAME, {}, {} }
                n = n + 1
                table.insert(alike[key][i], { t = Dec(at), n = n, rec = rec })
            end
        end
    end
    for _, a in pairs(alike) do
        for _, list in ipairs({ a[1], NewOnes(a[1], a[2], a.within) }) do
            for _, e in ipairs(list) do all[#all + 1] = e end
        end
    end
    table.sort(all, function(x, y)
        if x.t ~= y.t then return x.t < y.t end
        return x.n < y.n
    end)
    local parts = {}
    for i, e in ipairs(all) do parts[i] = e.rec end
    into.journal = #parts > 0 and table.concat(parts, ";") .. ";" or ""
end

local function R()
    local r = FT.Side()
    r.journal = r.journal or ""
    r.journalSeen = r.journalSeen or {}
    if (r.journalV or 1) < 2 then Repair(r) end
    return r
end

local function Load()
    if events then return events end
    events = {}
    Forget()
    for rec in R().journal:gmatch("([^;]+);") do
        local t, k, id, q, v, f, s = rec:match("^(%w+),(%a),(%w*),(%w*),(%w*),(%w*),?(%w*)$")
        if t then
            local e = { t = Dec(t), k = k, id = Dec(id), q = Dec(q) or 0, v = Dec(v) or 0, f = Dec(f) or 0 }
            if e.id and s ~= "" then e.key = FT.Var.Key(e.id, Dec(s) - FT.Var.HALF) end
            -- a sale or a purchase written with no count (before 1.1.7): one
            if (k == "S" or k == "B") and e.q <= 0 then e.q = 1 end
            events[#events + 1] = e
        end
    end
    return events
end

local function Save()
    local cutoff = time() - KEEP
    local first = 1
    while events[first] and (events[first].t < cutoff or #events - first + 1 > MAX_EVENTS) do first = first + 1 end
    local kept, parts = {}, {}
    for i = first, #events do
        local e = events[i]
        kept[#kept + 1] = e
        parts[#parts + 1] = Enc(e.t) .. "," .. e.k .. "," .. (e.id and Enc(e.id) or "") .. "," .. Enc(e.q) .. ","
            .. Enc(e.v) .. "," .. Enc(e.f) .. (e.key and ("," .. Enc(FT.Var.Suffix(e.key) + FT.Var.HALF)) or "") .. ";"
    end
    events = kept
    Forget()
    R().journal = table.concat(parts)
end

-- one event (kind as above; key: the item's version, when it is one); said to the pages
function J.Add(k, itemID, qty, value, fee, t, key)
    Load()
    local e = { t = t or time(), k = k, id = itemID, q = math.floor((qty or 0) + 0.5), v = math.floor((value or 0) + 0.5),
        f = math.floor((fee or 0) + 0.5), key = itemID and FT.Var.Is(key) and FT.Var.Base(key) == itemID and key or nil }
    -- in time order (a mail read late is of its own time)
    local i = #events
    while i > 0 and events[i].t > e.t do i = i - 1 end
    table.insert(events, i + 1, e)
    Save()
    FT.Debounce("journalChanged", 0.5, function() FT.Fire("FT_JOURNAL_CHANGED") end)
end

---------------------------------------------------------------------------
-- The auction house's mail
---------------------------------------------------------------------------
-- "Auction successful: %s" and the others, as patterns (the game's own words, in its language)
local function Pattern(fmt)
    if type(fmt) ~= "string" then return nil end
    local p = fmt:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    return "^" .. p:gsub("%%%%s", "(.+)") .. "$"
end
local SUBJECTS = {
    { "sold", Pattern(AUCTION_SOLD_MAIL_SUBJECT) }, { "won", Pattern(AUCTION_WON_MAIL_SUBJECT) },
    { "expired", Pattern(AUCTION_EXPIRED_MAIL_SUBJECT) }, { "cancelled", Pattern(AUCTION_REMOVED_MAIL_SUBJECT) },
}

local function Classify(subject)
    if type(subject) ~= "string" then return nil end
    for _, s in ipairs(SUBJECTS) do
        if s[2] then
            local name = subject:match(s[2])
            if name then return s[1], name end
        end
    end
    return nil
end

-- Of the letters in the mailbox ({ key, expires }...) those not read before, now known: of letters alike (several lots of
-- an item sold at one price) as many are new as there are more of them than were known
local function Unread(letters)
    local seen, by, out = R().journalSeen, {}, {}
    for _, m in ipairs(letters) do
        by[m.key] = by[m.key] or {}
        table.insert(by[m.key], m)
    end
    for key, list in pairs(by) do
        local known, k, new = seen[key] or {}, 1, {}
        table.sort(known)
        table.sort(list, function(x, y) return x.expires < y.expires end)
        for _, m in ipairs(list) do
            while known[k] and known[k] <= m.expires - SAME do k = k + 1 end
            if known[k] and known[k] < m.expires + SAME then k = k + 1 else new[#new + 1] = m end
        end
        for _, m in ipairs(new) do
            known[#known + 1] = m.expires
            out[#out + 1] = m
        end
        if #known > 0 then seen[key] = known end
    end
    return out
end

-- letters run out within 30 days: what they were known by goes after that
local function PruneSeen()
    local seen, now = R().journalSeen, time()
    for key, list in pairs(seen) do
        for i = #list, 1, -1 do
            if list[i] < now - 86400 then table.remove(list, i) end
        end
        if #list == 0 then seen[key] = nil end
    end
end

-- every item's name -> the item: made once for a reading of the mailbox (thousands of names)
local nameIndex
local function Named(name)
    nameIndex = nameIndex or FT.NameIndex()
    return nameIndex[name]
end

-- the item a name is of (a sale's letter has nothing else), and its version when the name is one's
local function ByName(name)
    if type(name) ~= "string" then return nil end
    local id = Named(name)
    if id then return id end
    local key = FT.Var.ByName(name)
    if FT.Var.Is(key) then return FT.Var.Base(key), key end
    return key
end

-- "Devilsaur Leather (27)": the subject says how many came back; the name without it, and the number (nil: none said)
local function NameAndCount(name)
    if type(name) ~= "string" or Named(name) then return name, nil end
    local bare, n = name:match("^(.-)%s*%((%d+)%)$")
    if bare and bare ~= "" then return bare, tonumber(n) end
    return name, nil
end

-- the item of a letter: its attachment, else the item of the name in the subject; how many (in all its stacks: a letter
-- holds several), and its version
local MAX_ATTACHED = 16
local function ItemOf(i, name)
    -- the link says the item for sure; the count is the 4th answer of newer clients (name, itemID, texture,
    -- count), told by their 2nd being the same item
    local link = GetInboxItemLink and GetInboxItemLink(i, 1)
    local id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
    if id then
        local n, key, known = 0, FT.Var.FromLink(link)
        for a = 1, GetInboxItem and MAX_ATTACHED or 0 do
            local _, b, _, d = GetInboxItem(i, a)
            if b == id and type(d) == "number" then n = n + d end
        end
        if not (known and FT.Var.Is(key)) then key = select(2, ByName(name)) end
        return id, n > 0 and n or nil, FT.Var.Is(key) and FT.Var.Base(key) == id and key or nil
    end
    local a = GetInboxItem and GetInboxItem(i, 1)
    if type(a) == "string" then name = a end
    local item, key = ByName(name)
    return item, nil, key
end

-- Blackwater signs its letters with its name (the words of the languages known)
local BLACKWATER = { "Blackwater", "Черновод" }
local function OfBlackwater(sender)
    if type(sender) ~= "string" then return false end
    for _, word in ipairs(BLACKWATER) do
        if sender:find(word, 1, true) then return true end
    end
    return false
end

local function ReadMail()
    if not (GetInboxNumItems and GetInboxHeaderInfo and FT.db) then return end
    local now, letters, added = time(), {}, 0
    nameIndex = nil
    for i = 1, GetInboxNumItems() or 0 do
        local _, _, sender, subject, money, _, daysLeft = GetInboxHeaderInfo(i)
        local kind, name = Classify(subject)
        if kind and type(daysLeft) == "number" then
            local m = { i = i, kind = kind, sender = sender, money = money, expires = now + math.floor(daysLeft * 86400) }
            -- its invoice: what for, the item, who, the price, the buyout, the deposit, the cut, when the gold comes (the
            -- delay, hours, minutes) and how many
            if GetInboxInvoiceInfo then
                m.invoice, m.name, _, m.bid, _, m.deposit, m.cut, _, _, _, m.count = GetInboxInvoiceInfo(i)
            end
            m.name = m.name or name
            m.key = LetterKey(kind, m.name, m.bid or money)
            letters[#letters + 1] = m
        end
    end
    for _, m in ipairs(Unread(letters)) do
        -- the letter came about when it would run out less the time letters keep (30 days)
        local at = math.min(now, m.expires - 30 * 86400)
        local bare, said = NameAndCount(m.name)
        local count = type(m.count) == "number" and m.count > 0 and m.count or nil
        if m.kind == "sold" then
            local id, version = ByName(bare)
            if m.invoice and m.bid then
                J.Add("S", id, count or said or 1, m.bid, m.cut, at, version)
                if m.deposit and m.deposit > 0 then J.Add("R", id, 0, m.deposit, 0, at, version) end
            elseif type(m.money) == "number" and m.money > 0 then
                -- no invoice to read: the gold that came (the price less the cut, with the deposit back)
                J.Add("S", id, said or 1, m.money, 0, at, version)
            end
            added = added + 1
        elseif m.kind == "won" then
            local id, qty, version = ItemOf(m.i, bare)
            if m.invoice and m.bid then
                J.Add("B", id, count or qty or said or 1, m.bid, 0, at, version)
                added = added + 1
            end
        else
            local id, qty, version = ItemOf(m.i, bare)
            J.Add(m.kind == "expired" and "X" or "C", id, said or qty or 1, 0, OfBlackwater(m.sender) and 1 or 0, at, version)
            added = added + 1
        end
    end
    if added > 0 then FT.Debug("journal:", added, "letters of the auction house written") end
    nameIndex = nil
    PruneSeen()
end

-- Read at once whenever the inbox changes, and the moment a letter is taken or deleted - before it goes ("Open all"
-- and mail addons' "Collect all" take letters faster than any wait); a letter read before isn't written twice.
FT.On("MAIL_INBOX_UPDATE", function() ReadMail() end)
FT.On("MAIL_SHOW", function()
    ReadMail()
    C_Timer.After(1, ReadMail)
end)
local hooked = false
FT.On("FT_READY", function()
    if hooked then return end
    hooked = true
    for _, name in ipairs({ "TakeInboxMoney", "TakeInboxItem", "AutoLootMailItem", "DeleteInboxItem" }) do
        if type(_G[name]) == "function" then
            hooksecurefunc(name, function() pcall(ReadMail) end)
        end
    end
end)

-- what you post here: its deposit, for how long (1-3), its version
function J.Posted(itemID, qty, deposit, duration, key)
    if not (deposit and deposit > 0) then return end
    J.Add("D", itemID, qty, deposit, (duration or 0) + (FT.house == "neutral" and 4 or 0), nil, key)
end

---------------------------------------------------------------------------
-- What came back unsold since the last sale: how many times in a row, and how long it was up for nothing
---------------------------------------------------------------------------
local BACK_DAYS = 30      -- a lot back longer ago says little of the market now
local END_SLACK = 1800    -- a lot ends about when its time runs out: the letter's and the posting's clocks apart at most
local NEXT_SLACK = 600    -- posted again so little before the last one's end is told: the next try all the same

-- the posting a letter is of: an expired lot's ran out at that time, a cancelled one's is the last before it. How long a
-- posting written before 1.1.2027 was for isn't known: any of the three.
local function PostingOf(posts, e)
    local best, off
    for _, p in ipairs(posts) do
        if p.left > 0 and p.t < e.t then
            for d = 1, 3 do
                local ends = p.t + FT.Sell.Hours(d) * 3600
                if p.duration == 0 or p.duration == d then
                    if e.k == "X" then
                        local away = math.abs(ends - e.t)
                        if away <= END_SLACK and (not off or away < off) then best, off = p, away end
                    elseif ends + END_SLACK >= e.t then
                        best = p
                    end
                end
            end
        end
    end
    return best
end

-- the lots up one after another (several up at once are one try) and the hours at least one was up
local function Tries(lots)
    local n, ended = 0, nil
    table.sort(lots, function(a, b) return a.to < b.to end)
    for _, x in ipairs(lots) do
        if not ended or x.from >= ended - NEXT_SLACK then n, ended = n + 1, x.to end
    end
    local seconds, upTo = 0, nil
    table.sort(lots, function(a, b) return a.from < b.from end)
    for _, x in ipairs(lots) do
        local from = upTo and math.max(upTo, x.from) or x.from
        if x.to > from then seconds = seconds + x.to - from end
        upTo = math.max(upTo or x.to, x.to)
    end
    return n, seconds / 3600
end

-- Of an item (or its version: key) at an auction house (the one on when not said), of the last 30 days, since it last
-- sold there: { n = times in a row it came back unsold - expired, or taken off by you -, hours = how long it was up in
-- them, lost = the deposits of those lots, sure = every one of them known (not told by the vendor's price) }; nil: none
function J.Returns(key, house)
    if not key then return nil end
    house = house or FT.house
    if house ~= "neutral" then house = "faction" end
    local all = Load() -- (read anew: what was made of them is forgotten)
    if not byKey then
        byKey = {}
        for _, e in ipairs(all) do
            local k = e.key or e.id
            if k then
                byKey[k] = byKey[k] or {}
                table.insert(byKey[k], e)
            end
        end
    end
    local list = byKey[key]
    if not list then return nil end
    -- (how long you usually post is in the answer)
    local usual = FT.S.sellDuration or 2
    local cached = backs[key]
    if not cached or cached.usual ~= usual then
        cached = { usual = usual }
        local since = time() - BACK_DAYS * 86400
        local posts, sold, lots = {}, {}, { faction = {}, neutral = {} }
        for _, e in ipairs(list) do
            if e.k == "S" then
                -- (the cut tells the house: 15% at Blackwater, 5% at your faction's)
                sold[(e.v > 0 and e.f > e.v * 0.1) and "neutral" or "faction"] = e.t
            elseif e.k == "D" then
                local q = math.max(1, e.q)
                posts[#posts + 1] = { t = e.t, left = q, each = e.v / q, duration = e.f % 4, house = e.f >= 4 and "neutral" or "faction" }
            elseif (e.k == "X" or e.k == "C") and e.t >= since then
                local q = math.max(1, e.q)
                local p = PostingOf(posts, e)
                if p then
                    p.left = p.left - q
                    table.insert(lots[p.house], { from = p.t, to = e.t, lost = p.each * q, sure = true })
                elseif e.k == "X" then
                    -- posted in the game's own window: as long as you usually post
                    local at = e.f == 1 and "neutral" or "faction"
                    table.insert(lots[at], { from = e.t - FT.Sell.Hours(usual) * 3600, to = e.t,
                        lost = (FT.SellPriceKnown(key) or 0) * FT.DepositShare(at, usual) * q })
                end
                -- (cancelled, its posting not known: no telling how long it was up)
            end
        end
        for at, back in pairs(lots) do
            local last, kept, lost, sure = sold[at] or 0, {}, 0, true
            for _, x in ipairs(back) do
                -- up while another one sold: only what came after the sale counts
                if x.to > last then
                    kept[#kept + 1] = { from = math.max(x.from, last), to = x.to }
                    lost, sure = lost + x.lost, sure and x.sure == true
                end
            end
            if #kept > 0 then
                local n, hours = Tries(kept)
                cached[at] = { n = n, hours = hours, lost = math.floor(lost + 0.5), sure = sure }
            end
        end
        backs[key] = cached
    end
    return cached[house]
end

---------------------------------------------------------------------------
-- What it brought
---------------------------------------------------------------------------
-- Since `from` (time): totals { income (sold, the cut taken off), cut, spent (bought), deposits (paid), back
-- (deposits back), result, sold, bought, expired, cancelled } and per item rows { id, sold, income, bought, spent,
-- expired, cancelled, result, avgBuy, avgSell }
function J.Summary(from)
    local tot = { income = 0, cut = 0, spent = 0, deposits = 0, back = 0, sold = 0, bought = 0, expired = 0, cancelled = 0 }
    local byID, rows = {}, {}
    local function Row(id)
        local key = id or 0
        local r = byID[key]
        if not r then
            r = { id = id, sold = 0, income = 0, bought = 0, spent = 0, expired = 0, cancelled = 0, deposits = 0 }
            byID[key] = r
            rows[#rows + 1] = r
        end
        return r
    end
    for _, e in ipairs(Load()) do
        if e.t >= from then
            local r = Row(e.id)
            if e.k == "S" then
                local net = e.v - e.f
                r.sold, r.income = r.sold + e.q, r.income + net
                tot.sold, tot.income, tot.cut = tot.sold + e.q, tot.income + net, tot.cut + e.f
            elseif e.k == "B" then
                r.bought, r.spent = r.bought + e.q, r.spent + e.v
                tot.bought, tot.spent = tot.bought + e.q, tot.spent + e.v
            elseif e.k == "D" then
                r.deposits = r.deposits + e.v
                tot.deposits = tot.deposits + e.v
            elseif e.k == "R" then
                r.deposits = r.deposits - e.v
                tot.back = tot.back + e.v
            elseif e.k == "X" then
                r.expired, tot.expired = r.expired + e.q, tot.expired + e.q
            elseif e.k == "C" then
                r.cancelled, tot.cancelled = r.cancelled + e.q, tot.cancelled + e.q
            end
        end
    end
    for _, r in ipairs(rows) do
        r.result = r.income - r.spent - math.max(0, r.deposits)
        r.avgBuy = r.bought > 0 and r.spent / r.bought or nil
        r.avgSell = r.sold > 0 and r.income / r.sold or nil
    end
    -- deposits: what was paid and not given back (one posted in the game's window was never seen paid: its
    -- deposit back is no income)
    tot.lost = math.max(0, tot.deposits - tot.back)
    tot.result = tot.income - tot.spent - tot.lost
    return tot, rows
end

-- any event at all (the page says how to start when there are none)
function J.Empty()
    return #Load() == 0
end

FT.On("FT_DATA_CLEARED", function() events = nil; Forget() end)
FT.On("FT_LOGIN", function() events = nil; Forget() end)
