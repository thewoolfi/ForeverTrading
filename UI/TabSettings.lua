-- ForeverTrading: Settings page.
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs.settings = T

local controls = {}
local ROW = 30
local UNSEEN_DAYS = 30 -- Data > Remove: items not seen on the auction house this long

local function Changed()
    FT.Fire("FT_SETTINGS_CHANGED")
end

local function Section(parent, title, rows)
    local s = UI.Panel(parent, "bg1", "line")
    s.title = UI.Text(s, 13, "text")
    s.title:SetPoint("TOPLEFT", 14, -12)
    s.title:SetText(title)
    s:SetHeight(44 + rows * ROW)
    s.y = -40
    return s
end

local function Label(s, text, tip)
    local l = UI.Text(s, 12, "muted")
    l:SetPoint("TOPLEFT", 14, s.y - 6)
    l:SetText(text)
    if tip then
        local hit = CreateFrame("Frame", nil, s)
        hit:SetAllPoints(l)
        hit:EnableMouse(true)
        hit:SetScript("OnEnter", function(self) UI.TipText(self, text, type(tip) == "function" and tip() or tip) end)
        hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    return l
end

local function Next(s)
    s.y = s.y - ROW
end

local function Check(s, key, text, tip, after)
    local c = UI.Check(s, text, function(on)
        FT.S[key] = on
        if after then after(on) end
        Changed()
    end)
    c:SetPoint("TOPLEFT", 14, s.y - 4)
    if tip then c:SetTip(text, tip) end
    controls[#controls + 1] = function() c:SetChecked(FT.S[key]) end
    Next(s)
    return c
end

-- shown: which option stands for the setting (when it isn't its value)
local function Choice(s, key, text, options, tip, after, width, shown)
    Label(s, text, tip)
    local dd = UI.Dropdown(s, width or 170, options, function(v)
        FT.S[key] = v
        if after then after(v) end
        Changed()
    end)
    dd:SetPoint("TOPRIGHT", -14, s.y)
    controls[#controls + 1] = function() dd:SetValue(shown and shown() or FT.S[key]) end
    Next(s)
    return dd
end

-- number field; money = true takes "12g 50s"; min / max clamp
-- an amount of money: gold, silver and copper boxes
local function MoneyField(s, key, text, tip)
    Label(s, text, tip)
    local m
    m = UI.MoneyInput(s, function(v)
        v = v or 0
        if v ~= FT.S[key] then
            FT.S[key] = v
            Changed()
        end
        m:SetValue(FT.S[key])
    end)
    m:SetPoint("TOPRIGHT", -14, s.y)
    controls[#controls + 1] = function() if not m:HasFocus() then m:SetValue(FT.S[key]) end end
    Next(s)
    return m
end

local function Number(s, key, text, suffix, tip, money, min, max)
    Label(s, text, tip)
    local e
    local function Show()
        e:SetValue(money and FT.MoneyPlain(FT.S[key]) or tostring(FT.S[key]))
    end
    local function Apply()
        local v
        if money then v = FT.ParseMoney(e:GetText()) else v = tonumber((tostring(e:GetText() or ""):gsub(",", "."))) end
        if v then
            if min then v = math.max(min, v) end
            if max then v = math.min(max, v) end
            if v ~= FT.S[key] then
                FT.S[key] = v
                Changed()
            end
        end
        Show()
    end
    e = UI.Input(s, 90, 24, "", nil, Apply)
    e:SetPoint("TOPRIGHT", -14 - (suffix and 34 or 0), s.y)
    e:HookScript("OnEditFocusLost", Apply)
    if suffix then
        local u = UI.Text(s, 12, "dim")
        u:SetPoint("LEFT", e, "RIGHT", 8, 0)
        u:SetText(suffix)
    end
    -- a refresh never overwrites what you are typing
    controls[#controls + 1] = function() if not e:HasFocus() then Show() end end
    Next(s)
    return e
end

-- Thanks: { name, where the name is from - git: GitHub, curse: CurseForge, YT: YouTube... }
function FT.Credits()
    return {
        people = { { "nabokov93", "git" }, { "Dragoy", "git" }, { "limonlim", "git" }, { "MeyJase", "git" } },
        special = { { "Tyoma", "YT" }, { "kernelplv", "git" } },
    }
end

-- Style: what each is, the holiday now and the next one
local function StyleTip()
    local out = { L["Dark: an exchange terminal at night. Light: the same by day. Classic: the game's own look."],
        L["By season: it changes by itself - on the days of a holiday in the game's calendar the holiday's own style (dark, in its colours, with a garland over each window), dark on the others. Any holiday's style can be chosen for good."] }
    local S = FT.Season
    if S and UI.HolidayName then
        local now, last = S.Now()
        out[#out + 1] = { L["Now"], now and string.format(L["%s, up to %s"], UI.HolidayName(now), S.Date(last))
            or L["no holiday"] }
        local nxt, first = S.Next()
        if nxt then
            out[#out + 1] = { L["Coming up"], string.format(L["%s, from %s"], UI.HolidayName(nxt), S.Date(first)) }
        end
    end
    out[#out + 1] = L["Takes effect after a reload."]
    return out
end

-- Font: the names, what each is, and when the one chosen isn't the one on the screen, which is
local FONT_NAMES = { arial = "Narrow Arial", game = "The game's font", sofia = "Sofia Sans" }
local function FontTip()
    local out = { L["Narrow Arial: the game's own, clear in small letters. The game's font: Friz Quadrata, as in the game's windows. Sofia Sans: narrower, some of its Russian letters have other shapes."] }
    local want = UI.FontOf(FT.S.font)
    if want ~= UI.fontKey then
        out[#out + 1] = { L["Now"], L[FONT_NAMES[UI.fontKey]] }
    end
    out[#out + 1] = L["Takes effect after a reload."]
    return out
end

-- "reload now?" after a change that only shows after a reload (language, style, font, ticker tape)
function FT.AskReload(text)
    UI.Confirm({
        title = L["Reload UI"],
        text = text or L["This change shows after the interface reloads. Reload now?"],
        ok = L["Reload UI"],
        cancel = L["Later"],
        onOK = function() ReloadUI() end,
    })
end

function T.Build(p)
    local scroll, content = UI.ScrollArea(p)
    scroll:SetPoint("TOPLEFT", 8, -8)
    scroll:SetPoint("BOTTOMRIGHT", -8, 8)

    local left = CreateFrame("Frame", nil, content)
    local right = CreateFrame("Frame", nil, content)

    -- general
    local g = Section(left, L["General"], 15)
    local WIDE = 210 -- room for "By season:" and a holiday's name; the three under one another alike
    Choice(g, "lang", L["Language"], { { "auto", L["Game language"] }, { "ru", "Русский" }, { "en", "English" } },
        L["Takes effect after /reload."], function()
            FT.AskReload(L["The new language shows after the interface reloads. Reload now?"])
        end, WIDE)
    local season = UI.HolidayName and UI.HolidayName(UI.SeasonTheme()) or L["Dark"]
    local styles = { { "auto", string.format(L["By season: %s"], season) }, { "dark", L["Dark"] }, { "light", L["Light"] },
        { "classic", L["Classic"] } }
    for _, h in ipairs(UI.HolidayStyles and UI.HolidayStyles() or {}) do styles[#styles + 1] = h end
    Choice(g, "theme", L["Style"], styles, StyleTip,
        function(v)
            -- the same look as now (by season, and the day's own style): nothing to reload for
            if UI.ThemeOf(v) == UI.theme then return end
            FT.AskReload(L["The new style shows after the interface reloads. Reload now?"])
        end, WIDE)
    -- each drawn as it will look
    local fonts, sizes = {}, {}
    for i, key in ipairs(UI.FONTS) do
        fonts[i] = { key, L[FONT_NAMES[key]], look = function(fs) UI.TryFont(fs, key, 12) end }
        UI.AskFont(key) -- asked for now: read by the time the list is opened
    end
    for i, name in ipairs({ "Normal", "Larger", "Largest" }) do
        sizes[i] = { i - 1, L[name], look = function(fs) UI.TryFont(fs, UI.fontKey, 12, i - 1) end }
    end
    local textUp = FT.S.textUp -- on the screen now
    Choice(g, "font", L["Font"], fonts, FontTip, function(v)
        if v ~= UI.fontKey then FT.AskReload(L["The new font shows after the interface reloads. Reload now?"]) end
    end, WIDE, function() return UI.FontOf(FT.S.font) end)
    Choice(g, "textUp", L["Text size"], sizes, L["The letters alone; the window and everything in it: Window scale. Takes effect after a reload."],
        function(v)
            if v ~= textUp then FT.AskReload(L["The new text size shows after the interface reloads. Reload now?"]) end
        end, WIDE)
    Choice(g, "scale", L["Window scale"], { { 0.8, "80%" }, { 0.9, "90%" }, { 1.0, "100%" }, { 1.1, "110%" }, { 1.2, "120%" } },
        nil, function(v)
            local w = FT.Window()
            if w then
                UI.Scale(w, v)
                FT.ResetWindow()
            end
            FT.Detail.Rescale(v)
        end, WIDE)
    Check(g, "ticker", L["Ticker tape under the header"], L["Your watchlist and the day's biggest movers, scrolling. Takes effect after /reload."],
        function() FT.AskReload() end)
    Check(g, "minimap", L["Minimap button"], nil, function() if FT.UpdateMinimap then FT.UpdateMinimap() end end)
    Check(g, "ahButton", L["Button on the auction house"], L["Opens ForeverTrading next to the auction house window."])
    Check(g, "replaceAH", L["Open ForeverTrading instead of the auction house window"],
        L["Talking to an auctioneer opens ForeverTrading; the game's window stays open behind it, unseen. The \"AH: online\" pill in the header brings it back for buying and selling (and Auctionator). Walking away: the terminal goes offline with the last known prices."])
    Check(g, "tooltip", L["Lines in item tooltips"], L["Price change, RSI, the signal and the craft profit of the item."])
    Check(g, "bagSignals", L["Signals on items in bags and bank"],
        L["A small round badge in the corner of each item in your bags and bank that can go to the auction house: the Selling page's signal. A gold coin on green - sell (the price is high now), a pause sign on amber - hold (the price is low: better wait), a silver coin on grey - fair (near its average), a copper coin on red - to a vendor (the auction house brings no more, or it keeps coming back unsold). No badge on bound items, nor while an item's price history is too short. Bagnon's windows have them too."])
    Check(g, "bankSame", L["Button at the bank: similar items in"],
        L["A button in the bank's window: puts in everything from your bags that the bank already has some of, bound items too, filling started stacks first. Hover it to see what it will be before you click. The ammunition you shoot, soul shards, quest items and what you brought to sell at the other auction house stay in your bags. The button can be dragged anywhere, a right click brings it back."])
    Check(g, "bankButtons", L["Buttons at the bank: HOLD in, SELL out"],
        L["Two buttons in the bank's window. \"To the bank\" puts in everything from your bags that says HOLD, \"To the bags\" takes out everything that says SELL. Hover one to see what it will be before you click. Bound items and items you never sell stay where they are. The buttons can be dragged anywhere, a right click brings them back."])
    Check(g, "crateColors", L["Waylaid crates: each set's colour and cost"],
        L["In a waylaid crate's tooltip each set is coloured by what it costs - green the cheapest, orange up to a quarter dearer, red the rest, grey not known - with its cost after it: the cheapest way to get it (the auction house, a vendor or your craft)."])
    Check(g, "versionCheck", L["Tell me about new versions"],
        L["ForeverTrading users in your guild and group tell each other which version they have (a hidden addon message): a newer one shows in chat and in the status bar."])

    -- scanning
    local sc = Section(left, L["Scanning"], 4)
    Check(sc, "liveRefresh", L["Live price of the open item"],
        L["While the auction house is open, the item you have open (on the Market or in its own window) is searched again every 8 seconds: its price and order book stay fresh. On the Craft page the recipe's item and its materials take turns, so its cost and profit stay fresh too. It pauses while you search, buy or sell yourself, and slows down when the server is busy."])
    Check(sc, "autoFull", L["Full scan when the auction house opens"], L["At most once an hour."])
    Check(sc, "deepFull", L["Deep full scan (every auction)"],
        L["Reads every single auction (the game allows it once every 15 minutes): order books and auction counts of every item, not only the lowest price. The game freezes for a few seconds while it is read. In between, the quick full scan runs."])
    Choice(sc, "scanPages", L["My items: pages per item"], { { 1, "1 (50)" }, { 2, "2 (100)" }, { 5, "5 (250)" }, { 10, "10 (500)" } },
        L["Auctions read per item, cheapest first (50 a page). More pages: a deeper order book, a slower scan."])

    -- sources
    local so = Section(left, L["Sources"], 3)
    Check(so, "useAuctionator", "Auctionator",
        L["Its full scans and searches go into ForeverTrading's history, and the days you haven't scanned yourself come from its price database."],
        function() FT.Fire("FT_SOURCES_CHANGED") end)
    Check(so, "useMastercraft", "Mastercraft",
        L["Its price scans go into ForeverTrading's history; the recipes and holdings of alts you haven't logged in with ForeverTrading come from it."],
        function() FT.Fire("FT_SOURCES_CHANGED"); FT.Fire("FT_RECIPES_CHANGED"); FT.Fire("FT_INVENTORY_CHANGED") end)
    Check(so, "useTSM", "TradeSkillMaster",
        L["At each login (and /reload) the latest prices TSM's desktop app downloaded for your realm go into ForeverTrading's history - a whole auction house at a time, without scanning (your own newer scans stand). While an item's own history is short, TSM's market value stands in for its average, and the region's sales for its liquidity. Until enough of its sales were seen here, TSM tells how many sell a day, what hardly sells and what is priced far above what buyers pay. Your faction's auction house only."],
        function(on)
            FT.Fire("FT_SOURCES_CHANGED")
            if on then FT.TSM.Import() end
        end)

    -- prices
    local pr = Section(left, L["Prices"], 8)
    Check(pr, "lotCopper", L["Lots' prices to the copper"],
        L["Order books, the Selling page, your auctions, undercuts and tooltips show a lot's price whole: 12g 34s 56c, not 12g 34s. One copper decides who sells first. Off: no copper from 1 gold on, no silver from 1000."])
    Check(pr, "bookKeepQty", L["Order book: keep the quantity you typed"],
        L["A click on a price in the order book puts all there is up to it into the buy box, and nothing dearer is bought. With this on a quantity you typed yourself stays: the click sets the highest price alone. Off by default."])
    Check(pr, "lowGuard", L["Guard against selling far too cheap"],
        L["Somebody puts up one piece for next to nothing, and whoever goes by the cheapest lot sells everything at that price. With this on, lots far under what the item usually costs, or bringing less than a vendor pays, are passed over when the Selling page fills in the price; when most of what is listed is that cheap, the price is left to you. A price that low is posted only by Shift+click. The sell signals leave such lots out too. Off by default."])
    Number(pr, "lowBelow", L["Far too cheap: under the usual price by"], "%",
        L["The usual price is the fair price. Should cheap lots have stood so long that it sank to them, it is what the days before and most of the lots listed now say."], false, 10, 95)
    Check(pr, "ahCut", L["Take the auction house cut off profits"],
        L["Craft profits, the Sell page, your auctions and the deals count what the auction house keeps of a sale: its cut as set below."])
    Number(pr, "cutFaction", L["Cut: your faction's auction house"], "%",
        L["What your faction's auction house keeps of a sale. 5% by default; set your own when the server takes another."], false, 0, 50)
    Number(pr, "cutNeutral", L["Cut: Blackwater (neutral)"], "%",
        L["What the neutral auction house (Blackwater: Booty Bay, Gadgetzan) keeps of a sale. 15% by default; set your own when the server takes another."], false, 0, 50)
    Check(pr, "cheapestWay", L["Count materials you can craft cheaper at their craft cost"],
        L["Bars from ore, cloth bolts from cloth...: when one of your characters knows the recipe and it costs less than buying."])

    -- alerts
    local al = Section(left, L["Alerts"], 3)
    Check(al, "alertSound", L["Sound on a price alert"])
    Check(al, "alertChat", L["Message in chat on a price alert"])
    Check(al, "undercutAlert", L["Say in chat when you are undercut"],
        L["At the auction house: when an auction of yours is no longer the cheapest (your own other lots aside) - once per auction and price. Sell > My auctions tells whether to wait or post it again."])

    -- signals
    local sg = Section(right, L["Signals"], 12)
    MoneyField(sg, "minProfit", L["Craft: minimum profit"], L["A recipe with less profit gets WATCH instead of CRAFT."])
    Number(sg, "minMargin", L["Craft: minimum margin"], "%", nil, false, 0, 500)
    Number(sg, "sellAbove", L["Sell when the price is above average by"], "%", nil, false, 1, 500)
    Number(sg, "buyBelow", L["Buy when the price is below the median by"], "%", nil, false, 1, 95)
    Choice(sg, "avgDays", L["Average over"], { { 7, L["7 days"] }, { 14, L["14 days"] }, { 30, L["30 days"] } })
    Choice(sg, "fewLots", L["Cheap lots that aren't the price: up to"], { { 0, L["Off"] }, { 1, "1%" }, { 3, "3%" }, { 5, "5%" }, { 10, "10%" } },
        L["Somebody lists a piece or two for next to nothing: they aren't what the item costs. Up to so much of what is listed, more than 20% cheaper than the rest, is left out of the price, the charts, the signals and the crafts. When a scan finds an item of yours 40% cheaper all at once, its order book is read first, or it counts once it is still that low an hour later. Good deals and price alerts go by the cheapest lots all the same. Off: the cheapest lot is the price. Counts from the next prices on."])
    Check(sg, "spikeGuard", L["Don't trust buyouts"],
        L["Someone bought out the cheap lots and listed them far higher: the lowest price then says little. The fair price is the median of the prices of the last days up to an hour ago, each weighted by how many were listed at it and how recent it is. When the price is far above it, profits and signals count the fair price."])
    Choice(sg, "spikeAbove", L["Jump: above the fair price by"], { { 30, "30%" }, { 50, "50%" }, { 100, "100%" }, { 200, "200%" } })
    Choice(sg, "fallBelow", L["Falling fast: below the fair price by"], { { 10, "10%" }, { 20, "20%" }, { 30, "30%" }, { 50, "50%" } },
        L["Other crafters undercut: a craft of an item falling this fast gets RISKY - by the time yours is listed the price may be lower still."])
    Choice(sg, "floodAbove", L["Flooded: more than usual by"], { { 30, "30%" }, { 50, "50%" }, { 100, "100%" }, { 200, "200%" } },
        L["More listed than usual, or more sellers than usual, by this much: competitors have come, and a price that holds now may not hold long. A craft of it gets RISKY and the Sell page warns. Usual: the average of the last days up to an hour ago (sellers are counted from the searches of an item: My items, live prices, the items you open). A price 10% lower than at the last check half an hour or more ago is RISKY too."])
    Choice(sg, "dealBelow", L["Deals: resale under the fair price by"], { { 20, "20%" }, { 30, "30%" }, { 40, "40%" }, { 50, "50%" } },
        L["Signals > Good deals: a lot this far under its fair price, on a market that sells most days and isn't flooded, is worth buying to list again."])
    MoneyField(sg, "dealMin", L["Deals: minimum profit"], L["Deals that bring less are not shown (a vendor deal too)."])

    -- exchange
    local ex = Section(right, L["Exchange"], 4)
    Check(ex, "shareAuto", L["Ask guild and group for fresh prices"],
        L["When your prices of the whole market are more than an hour old, ForeverTrading asks its users in your guild (then your group) who has fresher ones; the freshest sends its last full scan in the background. At most once an hour."])
    Check(ex, "shareSend", L["Share my scans"],
        L["When someone in your guild or group asks, your full scan (less than 3 days old and fresher than theirs) goes to them in the background: hidden addon messages, one a second, paused in a fight."])
    Check(ex, "shareHistory", L["Price history too"],
        L["Ask the exchange for the closing prices and amounts listed of the last 3 days when you haven't seen the market on them (you have just installed ForeverTrading, say): buy and sell signals and resale deals work at once. Only the days you lack, some 1-2 minutes after the prices; your own prices stay. Whoever shares its scans gives them (ForeverTrading 1.1.5 or newer)."])
    T.shareText = UI.Text(ex, 11, "dim")
    T.shareText:SetPoint("TOPLEFT", 14, ex.y - 6)
    local askNow = UI.Button(ex, L["Ask now"], 10, 24, "default", function() FT.Share.Ask(true) end)
    askNow:FitText(24)
    askNow:SetPoint("TOPRIGHT", -14, ex.y)
    T.shareText:SetPoint("RIGHT", askNow, "LEFT", -10, 0)
    Next(ex)

    -- data
    local dt = Section(right, L["Data"], 6)
    Choice(dt, "keepDaily", L["Keep day candles for"], { { 30, L["30 days"] }, { 60, L["60 days"] }, { 90, L["90 days"] }, { 180, L["180 days"] } },
        L["Every item seen on the auction house keeps one candle a day."])
    Check(dt, "trackAll", L["Intraday history for every item"],
        L["Normally only the items that matter to you get intraday candles (your recipes and materials, watchlist, what you own, what you open). For every item the saved file grows a lot."],
        function() FT.Fire("FT_WATCH_CHANGED") end)
    Choice(dt, "keepDays", L["Keep intraday history for"], { { 14, L["14 days"] }, { 30, L["30 days"] }, { 45, L["45 days"] }, { 90, L["90 days"] } })
    T.footprint = UI.Text(dt, 11, "dim")
    T.footprint:SetPoint("TOPLEFT", 14, dt.y - 6)
    local clear = UI.Button(dt, L["Clear history"], 10, 24, "down", function()
        UI.Confirm({
            title = L["Clear history"],
            text = string.format(L["Clear ForeverTrading's price history (day candles, intraday, order books) of this server's auction house: %s? The other auction house's, Auctionator's and Mastercraft's data stay."],
                FT.House.Name()),
            ok = L["Clear history"],
            okStyle = "down",
            onOK = function()
                FT.Hist.ClearAll()
                FT.Print(L["Price history cleared."])
                T.Refresh()
            end,
        })
    end)
    clear:FitText(24)
    clear:SetPoint("TOPRIGHT", -14, dt.y)
    Next(dt)
    -- items long gone from the auction house: their history out (a smaller saved file, a quicker login)
    T.unseen = UI.Text(dt, 11, "dim")
    T.unseen:SetPoint("TOPLEFT", 14, dt.y - 6)
    local drop = UI.Button(dt, L["Remove"], 10, 24, "default", function()
        local items, chars = FT.Hist.DropUnseen(UNSEEN_DAYS, false)
        if items == 0 then
            FT.Print(string.format(L["Nothing to remove: every item was seen in the last %d days (or matters to you)."], UNSEEN_DAYS))
            return
        end
        UI.Confirm({
            title = L["Remove items long gone"],
            text = string.format(L["Remove the history of %s items not seen on the auction house for %d days or more (both auction houses, about %s KB)? Those that matter to you stay: your recipes and their materials, watchlist, what you own."],
                FT.Num(items), UNSEEN_DAYS, FT.Num(math.ceil(chars / 1024))),
            ok = L["Remove"],
            okStyle = "down",
            onOK = function()
                local n, c = FT.Hist.DropUnseen(UNSEEN_DAYS, true)
                FT.Print(string.format(L["Removed the history of %s items not seen for %d days (about %s KB): the saved file is smaller from the next logout or /reload."],
                    FT.Num(n), UNSEEN_DAYS, FT.Num(math.ceil(c / 1024))))
                T.unseenAt = nil
                T.Refresh()
            end,
        })
    end)
    drop:FitText(24)
    drop:SetPoint("TOPRIGHT", -14, dt.y)
    T.unseen:SetPoint("RIGHT", drop, "LEFT", -10, 0)
    Next(dt)
    local reload = UI.Button(dt, L["Reload UI"], 10, 24, "default", function() ReloadUI() end)
    reload:FitText(24)
    reload:SetPoint("TOPRIGHT", -14, dt.y)
    local rl = UI.Text(dt, 11, "dim")
    rl:SetPoint("TOPLEFT", 14, dt.y - 6)
    rl:SetText(L["Language and ticker changes need a reload."])
    Next(dt)

    -- about: as tall as its text and its buttons are
    local ab = Section(right, L["About"], 1)
    T.about = UI.Text(ab, 11, "muted")
    T.about:SetPoint("TOPLEFT", 14, -40)
    if T.about.SetWordWrap then T.about:SetWordWrap(true) end
    T.about:SetJustifyV("TOP")
    ab.buttons = {
        UI.Button(ab, L["What's new"], 10, 24, "default", function() FT.News.Show() end),
        UI.Button(ab, L["Take the tour again"], 10, 24, "default", function() FT.Tour.Start() end),
        UI.Button(ab, L["Support on Boosty"], 10, 24, "primary", function() FT.ShowSupport() end),
        UI.Button(ab, "GitHub", 10, 24, "default", function() FT.ShowGitHub() end),
    }
    -- the buttons right under the text, in one row - with less room round their texts where the column is narrow or the
    -- letters big; two and two where not even that fits
    function ab:Fit(width)
        T.about:SetWidth(math.max(40, width - 28))
        local function Row(pad)
            local x = 14
            for _, b in ipairs(self.buttons) do
                b:FitText(pad)
                x = x + b:GetWidth() + 8
            end
            return x - 8 <= width - 14
        end
        local one = Row(28) or Row(20) or Row(14)
        if not one then Row(28) end
        local x, y = 14, -40 - math.ceil(T.about:GetStringHeight()) - 12
        for i, b in ipairs(self.buttons) do
            if i == 3 and not one then x, y = 14, y - 24 - 8 end
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", x, y)
            x = x + b:GetWidth() + 8
        end
        self:SetHeight(-y + 24 + 12)
    end

    -- thanks: those whose ideas and reports made ForeverTrading better, and special thanks - the names separated by
    -- commas, where each is from in brackets
    local th = Section(right, L["Thanks"], 1)
    local credits = FT.Credits()
    local function Names(list)
        local out = {}
        for _, c in ipairs(list) do out[#out + 1] = c[1] .. " (" .. c[2] .. ")" end
        return table.concat(out, ", ")
    end
    local function Wrapped(color, text)
        local fs = UI.Text(th, 11, color)
        if fs.SetWordWrap then fs:SetWordWrap(true) end
        fs:SetJustifyH("LEFT")
        fs:SetJustifyV("TOP")
        fs:SetText(text)
        return fs
    end
    th.lines = { Wrapped("text", Names(credits.people)), Wrapped("muted", L["Special thanks"]),
        Wrapped("text", Names(credits.special)) }
    -- one under another at the column's width (given each its own: a long list wraps, and its height is known at
    -- once); the section as tall as they are. The names right under the section's title, as the special ones under
    -- their heading (4 apart); 12 between the two groups.
    function th:Fit(width)
        local y = -12 - math.ceil(self.title:GetStringHeight()) - 4
        for i, fs in ipairs(self.lines) do
            fs:SetWidth(math.max(40, width - 28))
            fs:ClearAllPoints()
            fs:SetPoint("TOPLEFT", 14, y)
            y = y - math.ceil(fs:GetStringHeight()) - (i == 1 and 12 or 4)
        end
        self:SetHeight(-y + 10)
    end
    th:Fit(400)

    local function Stack(col, sections)
        local y = 0
        for _, s in ipairs(sections) do
            s:ClearAllPoints()
            s:SetPoint("TOPLEFT", col, "TOPLEFT", 0, y)
            s:SetPoint("TOPRIGHT", col, "TOPRIGHT", 0, y)
            y = y - s:GetHeight() - 10
        end
        return -y
    end
    -- two columns as wide as the page is now. A window changing size passes through sizes on the way (down to
    -- nothing): those are let go, and it is laid out again once the window has settled. The scroll stays inside
    -- the page (never sideways, never past the end).
    local function Layout()
        local w = scroll:GetWidth()
        if not w or w < 200 then return end
        local cw = math.floor((w - 10) / 2)
        content:SetWidth(w)
        left:ClearAllPoints()
        left:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0)
        left:SetWidth(cw)
        right:ClearAllPoints()
        right:SetPoint("TOPLEFT", content, "TOPLEFT", cw + 10, 0)
        right:SetWidth(cw)
        local h1 = Stack(left, { g, sc, so, pr, al })
        ab:Fit(cw)
        th:Fit(cw)
        local h2 = Stack(right, { sg, ex, dt, ab, th })
        left:SetHeight(h1)
        right:SetHeight(h2)
        content:SetHeight(math.max(h1, h2))
        if scroll.SetHorizontalScroll then scroll:SetHorizontalScroll(0) end
        local maxS = math.max(0, content:GetHeight() - scroll:GetHeight())
        if scroll:GetVerticalScroll() > maxS then scroll:SetVerticalScroll(maxS) end
        if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
    end
    local function Settled()
        Layout()
        C_Timer.After(0, Layout)
        C_Timer.After(0.2, Layout)
    end
    scroll:HookScript("OnSizeChanged", Settled)
    p:HookScript("OnShow", Settled)
    -- the window's size mode changed (compact, standard, full screen)
    T.OnLayout = Settled
    T.Place = Layout
    Layout()
end

function T.Refresh()
    for _, fn in ipairs(controls) do fn() end
    local items, size = FT.Hist.Footprint()
    T.footprint:SetText(string.format(L["%d items, about %s KB saved"], items, FT.Num(math.ceil(size / 1024))))
    -- counted at most once a minute (it reads both auction houses' data)
    if not T.unseenAt or GetTime() - T.unseenAt > 60 then
        T.unseenAt = GetTime()
        local n = FT.Hist.DropUnseen(UNSEEN_DAYS, false)
        T.unseen:SetText(string.format(L["Not seen for %d+ days: %s items"], UNSEEN_DAYS, FT.Num(n)))
    end
    local meta = FT.R().meta
    if meta.lastPeer then
        T.shareText:SetText(string.format(L["Last received: %s from %s"], FT.Ago(meta.lastPeer), meta.lastPeerFrom or "?"))
    else
        T.shareText:SetText(L["Nothing received yet"])
    end
    local lines = {
        "ForeverTrading  ||  " .. string.format(L["version %s"], FT.C("text", FT.VERSION_TEXT)),
        "Auctionator: " .. (FT.Atr.Loaded() and FT.C("up", L["connected"]) or FT.C("down", L["not loaded"])) ..
            "    Mastercraft: " .. (FT.MC.Loaded() and FT.C("up", L["connected"]) or FT.C("down", L["not loaded"])) ..
            "    TSM: " .. (FT.TSM.Loaded() and FT.C("up", L["connected"]) or FT.C("down", L["not loaded"])),
        L["Prices come from ForeverTrading's own scans (and Auctionator's and Mastercraft's when they are on); recipes from your profession windows and Mastercraft."],
        "/ft  ||  /ft scan  ||  /ft scan mine  ||  /ft stop  ||  /ft reset",
    }
    lines = table.concat(lines, "\n")
    if T.about:GetText() ~= lines then
        T.about:SetText(lines)
        T.Place() -- the block is as tall as this text
    end
end

T.OnShow = T.Refresh
