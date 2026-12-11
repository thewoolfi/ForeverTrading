-- ForeverTrading: a calculator for trading, in a window of its own - the calculator button in the header, /ft calc,
-- or Alt+click on an item anywhere in ForeverTrading. It counts money: "12g 50s * 20 - 15%" (Russian units too:
-- з, с, м). An item shift-clicked into it (bags, the auction house, chat links, ForeverTrading's lists) or
-- Alt+clicked in ForeverTrading stands for its price - the lowest lot, the median, the fair price or what a vendor
-- pays, as chosen. Under the result: what is left of it after the auction house's cut. Enter (or =) keeps it in
-- the history.
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local C = {}
FT.Calc = C

---------------------------------------------------------------------------
-- Reading an expression. Numbers as the addon writes them: a comma before three digits groups thousands (1,204 -
-- prices are shown so), and so does one space (1 204); a point is a fraction, and so is a comma before one, two or
-- four and more digits (1,5); k / к after a number is a thousand, kk / кк a million (5к). Money: a number and its
-- unit - g s c or з с м, or a word (gold, зол, серебра, медь...) - "12g 50s" is one sum. Items: a link, or a name in
-- brackets. + - * / (also x × ÷ х : − – —), %, ( ). An = at the start or the end is left out.
---------------------------------------------------------------------------
local UNIT_COPPER = { g = 10000, s = 100, c = 1 }
-- unit words, folded (FT.Fold): what each is
local UNIT_WORD = {
    g = "g", gold = "g", ["з"] = "g", ["зол"] = "g", ["золото"] = "g", ["золота"] = "g", ["золотой"] = "g",
    ["золотых"] = "g", ["золотые"] = "g",
    s = "s", silver = "s", ["с"] = "s", ["сер"] = "s", ["серебро"] = "s", ["серебра"] = "s", ["серебряных"] = "s",
    ["серебряные"] = "s", ["серебряный"] = "s",
    c = "c", copper = "c", ["м"] = "c", ["мед"] = "c", ["медь"] = "c", ["меди"] = "c", ["медных"] = "c",
    ["медные"] = "c", ["медный"] = "c",
}
local TIMES_LETTER = { x = true, X = true, ["х"] = true, ["Х"] = true }
local OP1 = { ["+"] = "+", ["-"] = "-", ["*"] = "*", ["/"] = "/", [":"] = "/", ["x"] = "*", ["X"] = "*" }
local OP2 = { ["\195\151"] = "*", ["\195\183"] = "/", ["\209\133"] = "*", ["\208\165"] = "*", ["\194\183"] = "*" }
local OP3 = { ["\226\136\146"] = "-", ["\226\128\147"] = "-", ["\226\128\148"] = "-", ["\226\139\133"] = "*" }
C.TOO_BIG = 1e15

-- an item link at `i` ("|cff...|Hitem:123:...|h[Name]|h|r", colour and end optional): its last byte, id, name
local function MatchLink(text, i)
    local j = i
    if text:sub(j, j + 1) == "|c" then
        local h = text:find("|H", j + 2, true)
        if not h or h - j > 14 then return nil end
        j = h
    end
    local s, e, id, name = text:find("^|Hitem:(%d+)[^|]*|h%[(.-)%]|h", j)
    if not s then return nil end
    if text:sub(e + 1, e + 2) == "|r" then e = e + 2 end
    return e, tonumber(id), name
end
C.MatchLink = MatchLink

-- a number at `i`: its value and last byte (nil: none)
local function ReadNumber(text, i)
    local s, e = text:find("^%d+", i)
    local int, frac
    if s then
        int = text:sub(s, e)
        local pos = e + 1
        -- thousands: groups of exactly three digits after a comma or one space (the first part 1-3 digits, no lone 0)
        if #int <= 3 and int:sub(1, 1) ~= "0" then
            while true do
                local gs, ge, group = text:find("^[, ](%d%d%d)", pos)
                if not gs or text:sub(ge + 1, ge + 1):find("^%d") then break end
                int, pos = int .. group, ge + 1
            end
        end
        e = pos - 1
        local fs, fe = text:find("^[%.,]%d+", pos)
        if fs then
            frac, e = text:sub(fs + 1, fe), fe
        elseif text:sub(pos, pos) == "." or text:sub(pos, pos) == "," then
            e = pos -- "5." being typed
        end
    else
        local fs, fe = text:find("^[%.,]%d+", i)
        if not fs then return nil end
        int, frac, e = "0", text:sub(fs + 1, fe), fe
    end
    return tonumber(int .. (frac and ("." .. frac) or "")), e
end

-- the letters of a word at `i` (Latin, Cyrillic): the word and its last byte (nil: no letter there)
local function ReadWord(text, i)
    local j = i
    while true do
        local b = text:byte(j)
        if not b then break end
        if (b >= 65 and b <= 90) or (b >= 97 and b <= 122) then
            j = j + 1
        elseif (b == 208 or b == 209) and (text:byte(j + 1) or 0) >= 128 and (text:byte(j + 1) or 0) <= 191 then
            j = j + 2
        else
            break
        end
    end
    if j == i then return nil end
    return text:sub(i, j - 1), j - 1
end

-- the first letter of a word (one or two bytes)
local function FirstLetter(word)
    local b = word:byte(1)
    return (b == 208 or b == 209) and word:sub(1, 2) or word:sub(1, 1)
end

-- the unit words, longest first (a word may begin with one: "gx3", "золх3")
local UNIT_KEYS = {}
for k in pairs(UNIT_WORD) do UNIT_KEYS[#UNIT_KEYS + 1] = k end
table.sort(UNIT_KEYS, function(x, y) return #x > #y end)

-- a word (folded) after a number: k / к (one or two), then a unit word, then nothing or times (x, х). Returns how many
-- k, the unit (nil: none), the bytes of the word taken, the bytes the k took - or nil when it isn't one
local function SplitWord(f)
    local ks, pos = 0, 1
    while true do
        if f:sub(pos, pos) == "k" then
            pos = pos + 1
        elseif f:sub(pos, pos + 1) == "\208\186" then
            pos = pos + 2
        else
            break
        end
        ks = ks + 1
    end
    if ks > 2 then return nil end
    local rest, unit, ulen = f:sub(pos), nil, 0
    for _, key in ipairs(UNIT_KEYS) do
        if rest:sub(1, #key) == key then
            unit, ulen = UNIT_WORD[key], #key
            break
        end
    end
    local tail = rest:sub(ulen + 1)
    if tail ~= "" and not TIMES_LETTER[FirstLetter(tail)] then return nil end
    if ks == 0 and not unit then return nil end
    return ks, unit, pos - 1 + ulen, pos - 1
end

-- after a number at `i`: a thousands mark and a unit, as many letters as they take. Returns the multiplier, the
-- unit ("g" / "s" / "c" or nil), the unit word as written, the last byte taken (i - 1: nothing)
local function ReadSuffix(text, i)
    local function Word(at)
        local j = at
        while text:sub(j, j):find("^%s") do j = j + 1 end
        local w = ReadWord(text, j)
        return w, j
    end
    local w, at = Word(i)
    if not w then return 1, nil, nil, i - 1 end
    local ks, unit, taken, kbytes = SplitWord(FT.Fold(w))
    if not ks then return 1, nil, nil, i - 1 end
    local mult = (ks == 1 and 1e3) or (ks == 2 and 1e6) or 1
    local last = at + taken - 1
    if unit then
        local written = w:sub(kbytes + 1, taken)
        -- "зол." "сер.": an abbreviation's point (the whole word taken, longer than one letter)
        if taken == #w and #written > 2 and text:sub(last + 1, last + 1) == "." and not text:sub(last + 2, last + 2):find("^%d") then
            last = last + 1
        end
        return mult, unit, written, last
    end
    -- only k: the unit may be the next word ("5к з")
    if taken == #w then
        local w2, at2 = Word(last + 1)
        if w2 then
            local ks2, unit2, taken2 = SplitWord(FT.Fold(w2))
            if ks2 == 0 and unit2 then return mult, unit2, w2:sub(1, taken2), at2 + taken2 - 1 end
        end
    end
    return mult, nil, nil, last
end

local function Tokenize(text)
    local t, i, n = { info = {} }, 1, #text
    while i <= n do
        local ch = text:sub(i, i)
        if ch:find("^%s") then
            i = i + 1
        elseif ch == "|" then
            local e, id, name = MatchLink(text, i)
            if not e then return nil, L["Something here isn't an item link."] end
            t[#t + 1] = { k = "item", id = id, name = name, at = i }
            i = e + 1
        elseif ch == "[" then
            local e = text:find("]", i + 1, true)
            if not e then return nil, L["A [ has no ] after it."] end
            t[#t + 1] = { k = "item", name = text:sub(i + 1, e - 1), at = i }
            i = e + 1
        elseif ch:find("^%d") or ((ch == "." or ch == ",") and text:sub(i + 1, i + 1):find("^%d")) then
            local start = i
            local num, e = ReadNumber(text, i)
            if not num then return nil, L["That isn't a number."] end
            local mult, unit, written, last = ReadSuffix(text, e + 1)
            i = last + 1
            num = num * mult
            if unit then
                -- a Latin c (copper) where the Russian с (silver) may have been meant: said when it is shown
                if written and FT.Fold(written):sub(1, 1) == "c" then t.info.latinC = true end
                if written and (FT.Fold(written):sub(1, 1) == "g" or FT.Fold(written):sub(1, 1) == "s") then t.info.latinGS = true end
                local v = num * UNIT_COPPER[unit]
                local last_ = t[#t]
                if last_ and last_.k == "money" and last_.lit then
                    last_.v = last_.v + v -- "12g 50s": one sum
                else
                    t[#t + 1] = { k = "money", v = v, lit = true, at = start }
                end
            else
                t[#t + 1] = { k = "num", v = num, at = start }
            end
        else
            local op, size = OP1[ch], 1
            if not op then op, size = OP2[text:sub(i, i + 1)], 2 end
            if not op then op, size = OP3[text:sub(i, i + 2)], 3 end
            if op then
                t[#t + 1] = { k = "op", op = op, at = i }
                i = i + size
            elseif ch == "%" or ch == "(" or ch == ")" then
                t[#t + 1] = { k = ch, at = i }
                i = i + 1
            else
                -- the whole character (it may be several bytes), for the message
                local b = ch:byte()
                local len = (b >= 240 and 4) or (b >= 224 and 3) or (b >= 192 and 2) or 1
                local what = text:sub(i, i + len - 1)
                -- a unit with no number before it
                local word = ReadWord(text, i)
                if word and UNIT_WORD[FT.Fold(word)] then
                    return nil, string.format(L["A number goes before %s: 12%s."], word, word)
                end
                -- p and v are where з and м are on a Russian keyboard: the English layout is on
                if FT.Lang and FT.Lang() == "ru" and (ch == "p" or ch == "P" or ch == "v" or ch == "V") then
                    return nil, string.format(L["\"%s\": the English keyboard layout? Gold is з or g, silver с or s, copper м or c."], what)
                end
                return nil, string.format(L["What is \"%s\"?"], what)
            end
        end
    end
    return t
end

---------------------------------------------------------------------------
-- Counting it. A value: { v, m = money (copper), p = percent (a fraction), r = a ratio of two sums of money }.
--  money ± money; money × number (a number with money is gold when added: 100 - 3g is 97 gold); money ÷ money: a
--  ratio; x + 10% and x - 15%: x and 10% more, x less 15%; x × 15%: 15% of x (a number then; 15% × 2 is 30%).
---------------------------------------------------------------------------
local function Fail(msg) error({ calc = msg }, 0) end

local function AddSub(x, y, op)
    local sign = op == "-" and -1 or 1
    if y.p and not x.p then return { v = x.v * (1 + sign * y.v), m = x.m, r = x.r, gold = x.gold } end
    if x.p and y.p then return { v = x.v + sign * y.v, p = true } end
    local xv, yv, m, gold = x.v, y.v, x.m, false
    if x.m and not y.m then
        yv, gold = yv * 10000, true
    elseif y.m and not x.m then
        xv, m, gold = xv * 10000, true, true
    end
    return { v = xv + sign * yv, m = m, gold = gold or x.gold or y.gold }
end

local function MulDiv(x, y, op)
    if op == "*" then
        if x.m and y.m then Fail(L["Money times money means nothing: one of them should be a number."]) end
        -- a percent stays one only when it comes first and no money is in it (15% * 2 = 30%; 200 * 15% = 30)
        return { v = x.v * y.v, m = x.m or y.m, p = (x.p and not (x.m or y.m)) or nil, gold = x.gold or y.gold }
    end
    if y.v == 0 then Fail(L["Division by zero."]) end
    if x.m and y.m then return { v = x.v / y.v, r = true } end
    if y.m then Fail(L["A number divided by money means nothing."]) end
    return { v = x.v / y.v, m = x.m, p = (x.p and not y.p) or nil, gold = x.gold }
end

-- tokens -> a value; itemValue(token) -> copper or nil; missing(name) -> the message when an item has no price
local function Parse(t, itemValue, missing)
    local pos = 1
    local function Peek() return t[pos] end
    local function Take()
        pos = pos + 1
        return t[pos - 1]
    end
    local Expr
    local lastKind -- what the last factor was made of: "item", "(" (a group), "num", "money"
    local function Primary()
        local tk = Take()
        if not tk then Fail(L["Something is missing at the end."]) end
        lastKind = tk.k
        if tk.k == "num" then return { v = tk.v } end
        if tk.k == "money" then return { v = tk.v, m = true } end
        if tk.k == "item" then
            local v = itemValue(tk)
            if not v then Fail(missing(tk.name or "?")) end
            return { v = v, m = true }
        end
        if tk.k == "(" then
            local x = Expr()
            local close = Take()
            if not close or close.k ~= ")" then Fail(L["A ( has no ) after it."]) end
            lastKind = "("
            return x
        end
        Fail(L["Something is in the wrong place."])
    end
    local function Unary()
        local tk = Peek()
        if tk and tk.k == "op" and (tk.op == "-" or tk.op == "+") then
            Take()
            local x = Unary()
            if tk.op == "-" then x = { v = -x.v, m = x.m, p = x.p, r = x.r, gold = x.gold } end
            return x
        end
        local x = Primary()
        local nxt = Peek()
        if nxt and nxt.k == "%" then
            Take()
            if x.m then Fail(L["Money can't be a percent."]) end
            x = { v = x.v / 100, p = true }
        end
        return x
    end
    local function Term()
        local x = Unary()
        while true do
            local tk = Peek()
            local op
            if tk and tk.k == "op" and (tk.op == "*" or tk.op == "/") then
                Take()
                op = tk.op
            elseif tk and (tk.k == "item" or tk.k == "(") then
                op = "*" -- "20 [Wool]", "2(3 + 4)": times
            elseif tk and tk.k == "num" and (lastKind == "item" or lastKind == "(") then
                op = "*" -- "[Wool] 20", "(3 + 4)2": times
            else
                break
            end
            x = MulDiv(x, Unary(), op)
        end
        return x
    end
    Expr = function()
        local x = Term()
        while true do
            local tk = Peek()
            if not (tk and tk.k == "op" and (tk.op == "+" or tk.op == "-")) then break end
            Take()
            x = AddSub(x, Term(), tk.op)
        end
        return x
    end
    local x = Expr()
    local extra = Peek()
    if extra then
        if extra.k == "num" or extra.k == "money" or extra.k == "item" then
            Fail(L["Two values with no sign between them: a sign or a unit (з, с, м) missing?"])
        end
        Fail(L["Something is in the wrong place."])
    end
    return x
end

-- an = at the start or the end, and spaces around: left out; no-break and thin spaces (pasted text) are spaces
local function Trim(text)
    text = tostring(text or ""):gsub("\194\160", " "):gsub("\226\128[\128-\138\175]", " ")
    return (text:gsub("^[%s=]+", ""):gsub("[%s=]+$", ""))
end

-- text -> value (nil: empty), error text (nil: fine), the items in it ({ name, id, v } in order), what the reading
-- noticed ({ latinC, latinGS }). missing(name): the message for an item with no price (nil: the plain one)
function C.Eval(text, itemValue, missing)
    text = Trim(text)
    if text == "" then return nil, nil, {}, {} end
    local tokens, err = Tokenize(text)
    if not tokens then return nil, err, {}, {} end
    local used = {}
    local function Value(tk)
        local id = tk.id or C.ItemByName(tk.name)
        tk.id = id
        if not id then Fail(string.format(L["No item called %s is known (its exact name, or Shift+click it)."], tostring(tk.name))) end
        local v = itemValue(id)
        used[#used + 1] = { name = tk.name, id = id, v = v }
        return v
    end
    missing = missing or function(name) return string.format(L["No price known of %s."], name) end
    local ok, res = pcall(Parse, tokens, Value, missing)
    if not ok then
        if type(res) == "table" and res.calc then return nil, res.calc, used, tokens.info end
        if FT.Debug then FT.Debug("calc:", tostring(res)) end
        return nil, L["Couldn't count that."], used, tokens.info
    end
    if res.v ~= res.v or math.abs(res.v) >= C.TOO_BIG then return nil, L["Too big a number."], used, tokens.info end
    return res, nil, used, tokens.info
end

-- What is being typed, as far as it goes: an operator at the end, a [name] or a ( not closed yet don't make it a
-- mistake - the result so far is shown (and = takes it). Real mistakes are said as they are.
function C.Live(text, itemValue, missing)
    local x, err, used, info = C.Eval(text, itemValue, missing)
    if x or not err then return x, err, used, info end
    local t = Trim(text)
    -- a [name] not closed
    local open = t:match(".*()%[")
    if open and not t:find("]", open, true) then t = t:sub(1, open - 1) end
    -- signs (and an open "(") at the end, however they are written
    local tokens = Tokenize(t)
    while tokens and #tokens > 0 and (tokens[#tokens].k == "op" or tokens[#tokens].k == "(") do
        t = t:sub(1, tokens[#tokens].at - 1)
        tokens[#tokens] = nil
    end
    -- the ( not closed yet
    if tokens and #tokens > 0 then
        local depth = 0
        for _, tk in ipairs(tokens) do
            if tk.k == "(" then depth = depth + 1 elseif tk.k == ")" then depth = depth - 1 end
        end
        if depth > 0 then t = t .. string.rep(")", depth) end
    end
    if t == Trim(text) then return x, err, used, info end
    if Trim(t) == "" then return nil, nil, {}, {} end
    local x2, err2, used2, info2 = C.Eval(t, itemValue, missing)
    if x2 then return x2, nil, used2, info2 end
    return nil, err2 or err, used2 or used, info2 or info
end

-- an item named as written (any letter case): its id (nil: not known). The names are looked through once in a while,
-- not on every key pressed
local names, namesAt
function C.ItemByName(name)
    if type(name) ~= "string" or name == "" then return nil end
    if not names or time() - namesAt > 30 then
        local exact, folded = FT.NameIndex(), {}
        for n, id in pairs(exact) do
            local f = FT.Fold(n)
            if not folded[f] then folded[f] = id end
        end
        names, namesAt = { exact = exact, folded = folded }, time()
    end
    return names.exact[name] or names.folded[FT.Fold(name)]
end

---------------------------------------------------------------------------
-- An item's price, as the calculator counts it
---------------------------------------------------------------------------
C.MODES = { "low", "median", "fair", "vendor" }
local MODE_NAMES = { low = "lowest lot", median = "median", fair = "fair", vendor = "vendor" }

-- the money units as the game's language writes them
local function Units()
    if FT.Lang and FT.Lang() == "ru" then return "\208\183", "\209\129", "\208\188" end
    return "g", "s", "c"
end

local function ItemValue(id, mode)
    local v
    if mode == "vendor" then
        v = FT.SellPriceKnown(id)
    elseif mode == "fair" then
        local st = FT.An.Stats(id)
        v = st and st.fair or nil
    elseif mode == "median" then
        v = FT.Sales.Prices(FT.house, id).median
    else
        v = (FT.Price(id))
    end
    -- not known: the game is asked for the item (its vendor price, its name); the result follows when it comes
    if not v and FT.RequestItem then FT.RequestItem(id) end
    return v
end

local function DB()
    FT.db.calc = FT.db.calc or {}
    local d = FT.db.calc
    d.hist = d.hist or {}
    d.mode = d.mode or "low"
    return d
end

-- the message for an item with no price of the kind chosen
local function Missing(mode)
    return function(name) return string.format(L["No %s price of %s."], L[MODE_NAMES[mode] or "lowest lot"], name) end
end

---------------------------------------------------------------------------
-- Showing a result. On screen as the addon writes numbers (1,234.5); into the line (=, the history, chat) plain,
-- read back the same (1234.5; money 12g 50s / 12з 50с)
---------------------------------------------------------------------------
-- a number in digits: `decimals` after the point at most (none: 4 on screen, more for a tiny one), thousands grouped
-- or not - into the line it goes with 10, so that what = puts there counts on the same
local function Digits(v, grouped, decimals)
    local a = math.abs(v)
    decimals = decimals or ((a > 0 and a < 0.0001) and 10 or 4)
    if a < 0.5 * 10 ^ -decimals then return "0" end
    local int, frac
    if math.abs(a - math.floor(a + 0.5)) < 1e-9 then
        int = string.format("%.0f", a)
    else
        local f = string.format("%." .. decimals .. "f", a)
        int, frac = f:match("^(%d+)%.(%d+)$")
        frac = frac:gsub("0+$", "")
        if frac == "" then frac = nil end
    end
    if grouped then int = FT.Thousands(tonumber(int)) end
    return (v < 0 and "-" or "") .. int .. (frac and ("." .. frac) or "")
end

-- copper to a whole one, half away from zero (as FT.Money rounds): the screen and the line agree on -2.5
local function RoundCopper(c)
    return c < 0 and -math.floor(-c + 0.5) or math.floor(c + 0.5)
end

-- copper as people type it ("12g 50s 3c" / "12з 50с 3м")
local function MoneyWords(c)
    local ug, us, uc = Units()
    c = RoundCopper(c)
    local neg = c < 0
    c = math.abs(c)
    local g, s, cp = math.floor(c / 10000), math.floor(c % 10000 / 100), c % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = string.format("%.0f", g) .. ug end
    if s > 0 then parts[#parts + 1] = s .. us end
    if cp > 0 or #parts == 0 then parts[#parts + 1] = cp .. uc end
    return (neg and "-" or "") .. table.concat(parts, " ")
end
C.MoneyWords = MoneyWords

-- the result on screen
function C.ShowText(x)
    if x.m then return FT.Money(RoundCopper(x.v)) end
    if x.r then
        local pct = (x.v - 1) * 100
        return Digits(x.v, true) .. FT.C("dim", string.format("  (%s%s%%)", pct >= 0 and "+" or "", Digits(pct, true)))
    end
    if x.p then return Digits(x.v * 100, true) .. "%" end
    return Digits(x.v, true)
end

-- the result as it goes into the line (and the history, and chat)
function C.LineText(x)
    if x.m then return MoneyWords(x.v) end
    if x.p then return Digits(x.v * 100, false, 10) .. "%" end
    return Digits(x.v, false, 10)
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local win, box, result, after, itemsLine, modeSeg
local histRows = {}
local last      -- the value shown: { x, words, text }
local committed -- what = put into the line (a digit typed right after it starts a new number)
local HIST_SHOWN, HIST_KEPT = 6, 30
local RESULT_W, RESULT_SIZES = 268, { 22, 17, 14 }

function C.Update()
    if not win then return end
    local mode = DB().mode
    local x, err, used, info = C.Live(box:GetText(), function(id) return ItemValue(id, mode) end, Missing(mode))
    last = nil
    local shown
    local notes = {}
    if err then
        shown = FT.C("dim", "—")
        notes[#notes + 1] = FT.C("down", err)
    elseif not x then
        shown = FT.C("dim", "0")
        notes[#notes + 1] = FT.C("dim", L["Type a sum, or Shift+click an item for its price."])
    else
        shown = C.ShowText(x)
        last = { x = x, words = C.LineText(x), text = box:GetText() }
        if x.m and x.v > 0 then
            local cut = FT.Cut()
            notes[#notes + 1] = FT.C("dim", string.format(L["after the auction house's cut (%s): "], string.format("%g%%", cut * 100)))
                .. FT.Money(math.floor(x.v * (1 - cut) + 0.5))
        end
        if x.gold then notes[#notes + 1] = FT.C("dim", L["(a number added to money counts as gold)"]) end
    end
    -- a Latin c among Russian units: copper, maybe not what was meant
    if info and info.latinC and not info.latinGS and FT.Lang and FT.Lang() == "ru" then
        notes[#notes + 1] = FT.C("accent", L["c (Latin) is copper here; silver is с or s."])
    end
    -- the biggest font the result fits in
    for _, size in ipairs(RESULT_SIZES) do
        result:SetFont(UI.FONT, size, "")
        result:SetText(shown)
        if result:GetStringWidth() <= RESULT_W then break end
    end
    after:SetText(table.concat(notes, "\n"))
    -- the items in it and the price each counts at
    local parts = {}
    for _, u in ipairs(used or {}) do
        parts[#parts + 1] = (u.id and FT.ItemText(u.id, 24) or ("[" .. tostring(u.name) .. "]")) .. FT.C("dim", " = ")
            .. (u.v and FT.Money(u.v, "short") or FT.C("down", L["no price"]))
    end
    itemsLine:SetText(table.concat(parts, FT.C("dim", ",  ")))
end

-- an expression for the history: its item links as [names]
local function Plain(text)
    return (text:gsub("|c[^|]*", ""):gsub("|r", ""):gsub("|Hitem:[^|]*|h(%[.-%])|h", "%1"))
end

local function ShowHistory()
    local hist = DB().hist
    for i, row in ipairs(histRows) do
        local h = hist[i]
        row.entry = h
        if h then
            row.text:SetText(FT.C("dim", h.e .. "  =  ") .. h.w)
            row:Show()
        else
            row:Hide()
        end
    end
end

-- the line is what = put there, untouched
local function Fresh()
    return committed ~= nil and box:GetText() == committed
end

-- Enter or "=": kept in the history, and the result is what is typed on from (the result left untouched: nothing
-- again - no "4 = 4" in the history)
function C.Commit()
    if not (last and win) or Fresh() then return end
    local hist = DB().hist
    local e = Trim(Plain(last.text))
    if not (hist[1] and hist[1].e == e and hist[1].w == last.words) then
        table.insert(hist, 1, { e = e, w = last.words })
        while #hist > HIST_KEPT do table.remove(hist) end
    end
    local words = last.words
    box:SetText(words)
    box:SetCursorPosition(#words)
    committed = words
    ShowHistory()
    C.Update()
end

-- text at the cursor (the keys, an item, a result)
function C.Insert(text)
    if not win then return end
    box:SetFocus()
    box:Insert(text)
    C.Update()
end

-- What goes between the text before the cursor and a value put in there (a line of the history, an item): nothing
-- at the start, after a sign or "(" (a space when there is none); " * " after a number (20 of it); " + " after money
-- or an item (a sum); after ")" or "%" by what it all counts to - money: " + ", a number or percent: " * ".
function C.Joint(before)
    if before:find("^%s*$") then return "" end
    local tokens = Tokenize(before)
    local lastTk = tokens and tokens[#tokens]
    if not lastTk then return " + " end
    if lastTk.k == "op" or lastTk.k == "(" then return before:find("%s$") and "" or " " end
    if lastTk.k == "num" then return " * " end
    if lastTk.k == "money" or lastTk.k == "item" then return " + " end
    local x = C.Eval(before, function() return 1 end)
    if x and not x.m then return " * " end
    return " + "
end

-- a value at the cursor, joined to what is before it (C.Joint)
local function InsertValue(text)
    if not win then return end
    C.Insert(C.Joint(box:GetText():sub(1, box:GetCursorPosition())) .. text)
end

-- where an item link that ends the text begins (nil: it doesn't end with one)
local function LinkEndingAt(before)
    if not (before:find("|h$") or before:find("|h|r$")) then return nil end
    local s, from = nil, 1
    while true do
        local a = before:find("|Hitem:", from, true)
        if not a then break end
        s, from = a, a + 1
    end
    if not s then return nil end
    -- its colour, right before it
    local c = before:sub(1, s - 1):match(".*()|c[^|]*$")
    local start = (c and s - c <= 14) and c or s
    local e = MatchLink(before, start)
    return e == #before and start or nil
end
C.LinkEndingAt = LinkEndingAt

-- the character before the cursor out (an item link: the whole link)
local function Backspace()
    local text, pos = box:GetText(), box:GetCursorPosition()
    if pos <= 0 then return end
    local before, rest = text:sub(1, pos), text:sub(pos + 1)
    local cut
    local s = LinkEndingAt(before)
    if s then
        cut = s - 1
    else
        cut = #before - 1
        -- a character of several bytes: all of them
        while cut > 0 do
            local b = before:byte(cut + 1)
            if b < 128 or b >= 192 then break end
            cut = cut - 1
        end
    end
    box:SetText(before:sub(1, cut) .. rest)
    box:SetCursorPosition(cut)
    C.Update()
end

-- one line of text in the addon's font at `size`, as the game measures it (a guess when it can't)
local function LineHeight(parent, size)
    local probe = parent:CreateFontString(nil, "OVERLAY")
    probe:SetFont(UI.FONT, size, "")
    probe:SetText("Ag\nAg\nAg")
    local h = (probe:GetStringHeight() or 0) / 3
    probe:Hide()
    if not (h >= size * 0.8 and h <= size * 2) then h = size + 3 end
    return h
end

-- a line break typed into the text (Enter, should the game put one in): the text before it, one "\n" more
local function NewlineTyped(old, new)
    if #new ~= #old + 1 then return false end
    local p = new:find("\n", 1, true)
    return p ~= nil and new:sub(1, p - 1) .. new:sub(p + 1) == old
end

-- what starts a new number when typed right after = (an operator goes on from the result)
local function StartsNumber(ch)
    return ch:find("^[%d%.,%(]$") ~= nil
end

local function Build()
    win = CreateFrame("Frame", "ForeverTradingCalc", UIParent, UI.EdgeTemplate())
    win:SetSize(300, 452)
    win:SetFrameStrata("DIALOG")
    win:SetToplevel(true)
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    local p = DB().point
    if p and p[1] then
        win:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        win:SetPoint("CENTER", UIParent, "CENTER", 360, 40)
    end
    UI.Fill(win, "bg0")
    if not UI.ClassicEdge(win, "line", { edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 } }) then
        UI.Border(win, "line")
    end
    -- Esc closes it (once the line has let the keyboard go)
    table.insert(UISpecialFrames, "ForeverTradingCalc")
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", function(self) self:StartMoving() end)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local a, _, b, x, y = self:GetPoint(1)
        DB().point = { a, b, x, y }
    end)

    local title = UI.Text(win, 14, "text")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText(L["Calculator"])
    local close = UI.Button(win, "×", 24, 24, "ghost", function() win:Hide() end)
    close.label:SetFont(UI.FONT, 17, "")
    close:SetPoint("TOPRIGHT", -8, -7)
    local help = UI.Button(win, "?", 24, 24, "ghost")
    help:SetPoint("RIGHT", close, "LEFT", -2, 0)
    help:SetTip(L["Calculator"], C.HelpLines())

    -- the line: three lines tall, the text wrapping in it and scrolling - with the wheel, and to wherever the cursor is
    local lineH = LineHeight(win, 14)
    local inputH = math.ceil(lineH * 3) + 10
    local shift = inputH - 30 -- what is under the line moves down by what it grew
    win:SetHeight(452 + shift)
    local holder = CreateFrame("Frame", nil, win)
    holder:SetPoint("TOPLEFT", 14, -40)
    holder:SetSize(272, inputH)
    UI.Fill(holder, "bg2")
    UI.Border(holder, "line")
    holder:EnableMouse(true)
    holder:EnableMouseWheel(true)
    local sf = CreateFrame("ScrollFrame", nil, holder)
    sf:SetPoint("TOPLEFT", 8, -5)
    sf:SetSize(272 - 18, inputH - 10)
    if sf.SetClipsChildren then sf:SetClipsChildren(true) end
    sf:EnableMouse(true)
    sf:EnableMouseWheel(true)
    box = CreateFrame("EditBox", nil, sf)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:EnableMouse(true)
    box:SetFont(UI.FONT, 14, "")
    box:SetTextColor(UI.RGB("text"))
    box:SetJustifyH("LEFT")
    box:SetTextInsets(0, 0, 0, 0)
    box:SetWidth(272 - 18)
    box:SetMaxLetters(1000)
    sf:SetScrollChild(box)
    local placeholder = UI.Text(holder, 12, "dim")
    placeholder:SetPoint("TOPLEFT", 8, -5 - math.floor((lineH - 12) / 2))
    placeholder:SetText(L["e.g. 12g 50s * 20 - 15%"])
    -- a thin bar on the right while there is more than three lines of it
    local thumb = UI.RoundTex(holder, "OVERLAY", "muted", 0.6)
    thumb:SetWidth(3)
    thumb:Hide()
    local function MaxScroll()
        return math.max(0, (box:GetHeight() or 0) - (sf:GetHeight() or 0))
    end
    local function UpdateThumb()
        local max = MaxScroll()
        if max < 1 then
            thumb:Hide()
            return
        end
        local view = sf:GetHeight()
        local th = math.max(8, view * view / (view + max))
        local pos = ((sf:GetVerticalScroll() or 0) / max) * (view - th)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOPRIGHT", holder, "TOPRIGHT", -3, -5 - pos)
        thumb:SetHeight(th)
        thumb:Show()
    end
    local function ScrollTo(v)
        sf:SetVerticalScroll(math.max(0, math.min(MaxScroll(), v)))
        UpdateThumb()
    end
    local function Wheel(_, delta)
        ScrollTo((sf:GetVerticalScroll() or 0) - delta * lineH)
    end
    sf:SetScript("OnMouseWheel", Wheel)
    holder:SetScript("OnMouseWheel", Wheel)
    -- a click in the line where there is no text: the cursor at its end
    local function FocusEnd()
        box:SetFocus()
        box:SetCursorPosition(#box:GetText())
    end
    sf:SetScript("OnMouseUp", FocusEnd)
    holder:SetScript("OnMouseUp", FocusEnd)
    -- the text grew or shrank (a multi-line box is as tall as its text): the scroll stays within it
    box:SetScript("OnSizeChanged", function()
        if sf.UpdateScrollChildRect then sf:UpdateScrollChildRect() end
        ScrollTo(sf:GetVerticalScroll() or 0)
    end)
    -- the line the cursor is on kept in sight
    box:SetScript("OnCursorChanged", function(_, _, y, _, h)
        y, h = math.abs(y or 0), h or lineH
        local top, view = sf:GetVerticalScroll() or 0, sf:GetHeight() or 0
        if y < top then
            ScrollTo(y)
        elseif y + h > top + view then
            ScrollTo(y + h - view)
        end
    end)
    box:SetScript("OnEditFocusGained", function()
        if holder.SetBorderColor then holder:SetBorderColor("accent", 0.9) end
        placeholder:Hide()
    end)
    box:SetScript("OnEditFocusLost", function(self)
        if holder.SetBorderColor then holder:SetBorderColor("line", 1) end
        placeholder:SetShown(self:GetText() == "")
    end)
    -- one line of text, however it wraps: Enter counts it (with OnEnterPressed set the game puts no line break in);
    -- a line break that comes anyway - typed (Enter) it counts as =, pasted it is a space
    local lastText = ""
    box:SetScript("OnTextChanged", function(self, userInput)
        local text = self:GetText()
        if text:find("[\r\n]") then
            local typed = userInput and NewlineTyped(lastText, text)
            local pos = self:GetCursorPosition()
            local clean
            if typed then
                clean = text:gsub("\n", "")
                pos = pos - select(2, text:sub(1, pos):gsub("\n", ""))
            else
                clean = text:gsub("[\r\n]", " ")
            end
            self:SetText(clean)
            self:SetCursorPosition(pos)
            if typed then C.Commit() end
            return
        end
        lastText = text
        placeholder:SetShown(text == "" and not self:HasFocus())
        C.Update()
    end)
    -- typed: = counts it; a digit right after = starts a new number
    box:SetScript("OnChar", function(self, ch)
        local text, pos = self:GetText(), self:GetCursorPosition()
        local before = text:sub(1, pos - #ch) .. text:sub(pos + 1)
        if ch == "=" then
            self:SetText(before)
            self:SetCursorPosition(pos - #ch)
            C.Commit()
        elseif StartsNumber(ch) and committed and before == committed and pos == #text then
            committed = nil
            self:SetText(ch)
        end
    end)
    box:SetScript("OnEnterPressed", function() C.Commit() end)
    -- Esc: the keyboard back to the game (the line stays); again: the window closes
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    result = UI.Text(win, 22, "text", "RIGHT")
    result:SetPoint("TOPRIGHT", -16, -78 - shift)
    result:SetPoint("LEFT", win, "LEFT", 16, 0)
    if result.SetWordWrap then result:SetWordWrap(false) end
    after = UI.Text(win, 10, "dim", "RIGHT")
    after:SetPoint("TOPRIGHT", result, "BOTTOMRIGHT", 0, -6)
    after:SetPoint("LEFT", win, "LEFT", 16, 0)
    if after.SetWordWrap then after:SetWordWrap(true) end

    -- what an item counts at
    local options = {}
    for _, m in ipairs(C.MODES) do options[#options + 1] = { m, L[MODE_NAMES[m]] } end
    modeSeg = UI.Segmented(win, options, function(v)
        DB().mode = v
        C.Update()
    end, 20)
    modeSeg:SetPoint("TOPLEFT", 14, -144 - shift)
    modeSeg:SetValue(DB().mode)
    itemsLine = UI.Text(win, 10, "muted")
    itemsLine:SetPoint("TOPLEFT", modeSeg, "BOTTOMLEFT", 2, -5)
    itemsLine:SetPoint("RIGHT", win, "RIGHT", -14, 0)
    if itemsLine.SetWordWrap then itemsLine:SetWordWrap(false) end

    -- the keys
    local KW, KH, GAP = 51, 28, 4
    local ug, us, uc = Units()
    local fancy = type(UI.FONT) == "string" and UI.FONT:find("SofiaSans", 1, true) ~= nil
    local times, divide, minus = fancy and "\195\151" or "*", fancy and "\195\183" or "/", fancy and "\226\136\146" or "-"
    -- { label, what goes in, a coin shown instead of the label }: the units are the game's coins (their letter goes in);
    -- the point is a point in both languages (a comma before three digits is thousands, as the addon writes them)
    local keys = {
        { "C", "clear" }, { "<", "back" }, { "(", "(" }, { ")", ")" }, { divide, "/" },
        { "7", "7" }, { "8", "8" }, { "9", "9" }, { times, "*" }, { "", ug, "Gold" },
        { "4", "4" }, { "5", "5" }, { "6", "6" }, { minus, "-" }, { "", us, "Silver" },
        { "1", "1" }, { "2", "2" }, { "3", "3" }, { "+", "+" }, { "", uc, "Copper" },
        { "0", "0" }, { ".", "." }, { "%", "%" }, { "=", "=" },
    }
    for i, k in ipairs(keys) do
        local col, row = (i - 1) % 5, math.floor((i - 1) / 5)
        local digit = k[2]:find("^%d$") ~= nil
        local style = (k[2] == "=" and "primary") or (digit and "default") or "ghost"
        local w = k[2] == "=" and (KW * 2 + GAP) or KW
        local b = UI.Button(win, k[1], w, KH, style, function()
            if k[2] == "clear" then
                committed = nil
                box:SetText("")
                box:SetFocus()
            elseif k[2] == "back" then
                Backspace()
                box:SetFocus()
            elseif k[2] == "=" then
                C.Commit()
                box:SetFocus()
            else
                -- right after =: a digit starts a new number, an operator goes on from the result
                if StartsNumber(k[2]) and Fresh() then
                    committed = nil
                    box:SetText("")
                end
                C.Insert(k[2])
            end
        end)
        b.label:SetFont(UI.FONT, 13, "")
        b:SetPoint("TOPLEFT", 14 + col * (KW + GAP), -190 - shift - row * (KH + GAP))
        if style == "ghost" then UI.Border(b, "line") end
        if k[3] then
            -- the coin, as on the prices; pressed, it sinks a pixel like a label does
            local coin = b:CreateTexture(nil, "OVERLAY")
            coin:SetTexture("Interface\\MoneyFrame\\UI-" .. k[3] .. "Icon")
            coin:SetSize(16, 16)
            coin:SetPoint("CENTER")
            b.coin = coin
            b:HookScript("OnMouseDown", function(self)
                if not self.disabled then coin:SetPoint("CENTER", 0, -1) end
            end)
            b:HookScript("OnMouseUp", function() coin:SetPoint("CENTER", 0, 0) end)
        end
    end

    -- the last results, right under the keys
    local histTitle = UI.Text(win, 10, "dim")
    histTitle:SetPoint("TOPLEFT", 16, -354 - shift)
    histTitle:SetText(L["History (click: use it again)"])
    for i = 1, HIST_SHOWN do
        local row = CreateFrame("Button", nil, win)
        row:SetHeight(12)
        row:SetPoint("TOPLEFT", 16, -356 - shift - i * 12)
        row:SetPoint("RIGHT", win, "RIGHT", -14, 0)
        row.text = UI.Text(row, 10, "muted")
        row.text:SetAllPoints()
        if row.text.SetWordWrap then row.text:SetWordWrap(false) end
        row:SetScript("OnClick", function(self)
            if self.entry then InsertValue(self.entry.w) end
        end)
        -- the whole of it (a long one is cut on the row)
        row:SetScript("OnEnter", function(self)
            UI.SetTextColor(self.text, "text")
            if self.entry then UI.TipText(self, self.entry.w, { self.entry.e, L["Click: put it in the line."] }) end
        end)
        row:SetScript("OnLeave", function(self)
            UI.SetTextColor(self.text, "muted")
            GameTooltip:Hide()
        end)
        histRows[i] = row
    end
    win:SetScript("OnShow", function()
        ShowHistory()
        C.Update()
        FT.Fire("FT_CALC_SHOWN", true)
    end)
    -- closed: the keyboard goes back to the game; a result = left in the line goes (it is in the history)
    win:SetScript("OnHide", function()
        box:ClearFocus()
        if Fresh() then
            committed = nil
            box:SetText("")
        end
        FT.Fire("FT_CALC_SHOWN", false)
    end)
    ShowHistory()
    C.parts = { box = box, result = result, after = after, items = itemsLine, holder = holder, scroll = sf, thumb = thumb }
end

-- the help: one thing a line - { what you type or press, what it does } (plain signs: tooltips are in the game's
-- font, which has no x, division or minus signs)
function C.HelpLines()
    return {
        { L["12g 50s"], L["money: g s c or words (12 gold 50 silver); Russian з с м too"] },
        { L["1,204  1.5  5k"], L["thousands with a comma as the addon writes them (1,204 = 1204), a fraction with a point (1,5 too), k = a thousand"] },
        { "+ - * / ( )", L["as usual; a number added to money counts as gold: 100 - 3g = 97g"] },
        { "x - 15%", L["x less 15%; x + 15%: x and 15% more"] },
        { "x * 15%", L["15% of x"] },
        { L["30g / 24g"], L["how many times, and by how many percent: 1.25 (+25%)"] },
        { L["Shift+click"], L["an item (bags, chat, ForeverTrading's lists): its price; at the auction house put the cursor in the line first"] },
        { L["Alt+click"], L["an item in ForeverTrading: into the calculator (it opens by itself)"] },
        { L["An item, a history line"], L["after a number it goes in with * (20 of it), after money with +, after a sign as it is"] },
        { L["lowest lot"] .. " / " .. L["median"] .. " / " .. L["fair"] .. " / " .. L["vendor"], L["which price an item counts at"] },
        { L["Under the result"], L["what is left after the auction house's cut"] },
        { L["Enter or ="], L["keeps the result in the history; a digit typed after it starts a new number"] },
        { "Esc", L["the keyboard back to the game (the line stays); again: closes the window"] },
    }
end

function C.Open()
    if not win then Build() end
    win:SetScale(FT.S.scale or 1)
    win:Show()
    win:Raise()
    box:SetFocus()
    C.Update()
end

function C.Toggle()
    if win and win:IsShown() then win:Hide() else C.Open() end
end

function C.IsOpen()
    return win ~= nil and win:IsShown()
end

-- an item into the calculator (opened when it isn't): its link; one the game hasn't loaded yet goes by its id
function C.InsertItem(itemID)
    if not itemID then return end
    if not C.IsOpen() then C.Open() end
    local _, _, _, _, link = FT.Item(itemID)
    if not link then
        if FT.RequestItem then FT.RequestItem(itemID) end
        link = "|Hitem:" .. itemID .. "|h[" .. (FT.Name(itemID) or tostring(itemID)) .. "]|h"
    end
    InsertValue(link)
end

---------------------------------------------------------------------------
-- Shift+click on an item while the calculator is open: the item goes in. Its line has the keyboard: it gets the item
-- first (before the game's chat line or auction house search); open without the keyboard: after them, when neither
-- took it (the split stack window doesn't open then). Only a chat-link click (Shift): ForeverTrading's lists ask the
-- game's handler about every click, and a plain one must go on to open the item.
---------------------------------------------------------------------------
local function TakeLink(link, focused)
    if not (win and win:IsShown() and type(link) == "string" and link:find("|Hitem:", 1, true)) then return false end
    local chatLink = (IsModifiedClick and IsModifiedClick("CHATLINK")) or (IsShiftKeyDown and IsShiftKeyDown())
    if not chatLink then return false end
    if focused and not box:HasFocus() then return false end
    InsertValue(link)
    return true
end
C.TakeLink = TakeLink

FT.On("FT_READY", function()
    if type(HandleModifiedItemClick) == "function" then
        local orig = HandleModifiedItemClick
        HandleModifiedItemClick = function(link, ...)
            if TakeLink(link, true) then return true end
            return orig(link, ...) or TakeLink(link, false)
        end
    end
    if type(ChatEdit_InsertLink) == "function" then
        local orig = ChatEdit_InsertLink
        ChatEdit_InsertLink = function(link, ...)
            if TakeLink(link, true) then return true end
            return orig(link, ...) or TakeLink(link, false)
        end
    end
end)

-- a click anywhere else lets the keyboard go (to move, to type in chat) - not a Shift+click: that brings an item
FT.On("GLOBAL_MOUSE_DOWN", function()
    if not (win and win:IsShown() and box:HasFocus()) then return end
    if (IsShiftKeyDown and IsShiftKeyDown()) or (IsAltKeyDown and IsAltKeyDown()) or (IsControlKeyDown and IsControlKeyDown()) then
        return
    end
    if not win:IsMouseOver() then box:ClearFocus() end
end)

-- prices, items, the auction house or the cut changed: the result follows at once
local function Refresh()
    if C.IsOpen() then C.Update() end
end
for _, event in ipairs({ "FT_PRICES_CHANGED", "FT_LIVE_UPDATED", "FT_SCAN_DONE", "FT_HOUSE_CHANGED", "FT_SETTINGS_CHANGED" }) do
    FT.On(event, Refresh)
end
FT.On("FT_ITEMS_LOADED", function()
    names = nil
    Refresh()
end)

---------------------------------------------------------------------------
-- The calculator's sign for the header button: a body, its screen, two rows of keys
---------------------------------------------------------------------------
function UI.CalcGlyph(parent, size, color)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size, size)
    f.lines = {}
    function f:SetColor(c)
        local s = self:GetWidth()
        local i = 0
        local function Line(x1, y1, x2, y2, w)
            i = i + 1
            local l = self.lines[i]
            if not l then
                l = UI.NewLine(self, "OVERLAY")
                self.lines[i] = l
            end
            UI.PlaceLine(l, x1, y1, x2, y2, w, c, 1)
        end
        local x1, x2, y1, y2 = s * 0.2, s * 0.8, s * 0.06, s * 0.94
        local t = math.max(1, s * 0.08)
        Line(x1, y1, x2, y1, t)
        Line(x2, y1, x2, y2, t)
        Line(x2, y2, x1, y2, t)
        Line(x1, y2, x1, y1, t)
        -- the screen
        Line(s * 0.32, s * 0.72, s * 0.68, s * 0.72, s * 0.14)
        -- the keys: 2 x 2
        local d = s * 0.11
        for _, kx in ipairs({ s * 0.38, s * 0.62 }) do
            for _, ky in ipairs({ s * 0.46, s * 0.24 }) do
                Line(kx - d / 2, ky, kx + d / 2, ky, d)
            end
        end
    end
    f:SetColor(color or "muted")
    return f
end
