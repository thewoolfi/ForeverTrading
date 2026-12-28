-- ForeverTrading: "What's new" - once a version, the first time the window opens after an update: a few lines on
-- what came, each with a button to where it is. On a first install the tour is offered instead (UI/Tour.lua).
-- Again any time: Settings > About, /ft news.
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local N = {}
FT.News = N

-- a line of thanks under an entry: those whose idea or report it was (where the name is from, in brackets)
local function Thanks(names)
    return "\n" .. FT.C("accent", string.format(L["Thanks: %s"], names))
end

-- per version: { title, text, where it is (a function, or nil) } - made when shown: the language is applied at
-- start, after the files are read (a table made with them would keep the English)
local function News()
    local list = {
        ["v1.1.2027.1"] = {
            { L["BUY goes by the usual price"], L["Signals and the item's page: cheap is told against the median of the last days, so after a day or two at a jump the usual price no longer looks like a dip. Cheap because far more is listed than usual gives WATCH: the price may fall further. RSI gives no signal any more - one odd day stayed in it for two weeks -, it is still on the item's page and in the tooltip."]
                .. Thanks("Dragoy (git)"),
                function() FT.Show("signals"); FT.Tabs.signals.SetView("signals") end },
            { L["One cheap lot isn't the price"], L["A piece or two put up for next to nothing no longer make the price, the chart, the signals and the crafts (Settings > Signals: how many). When a scan finds an item of yours far cheaper all at once, its order book is read first. A price alert can wait for a quantity: below 12s, at least 100 pieces."]
                .. Thanks("Dragoy, nabokov93 (git)"),
                function() FT.Show("market") end },
            { L["Max is remembered"], L["Selling: Max is a switch now - lit, the quantity is all you have in your bags, for this item and every one you pick after it, until you click it again. A quantity you type counts for that item only."]
                .. Thanks("Dragoy (git)"),
                function() FT.Show("sell"); FT.Tabs.sell.SetView("bags") end },
            { L["Lots' prices to the copper"], L["Order books, Selling, My auctions, undercut messages and tooltips show a lot's price whole: 12g 34s 56c. From 1 gold on the copper was left out, and lots a copper apart looked alike. Settings > Prices turns it off."]
                .. Thanks("MeyJase (git)"),
                function() FT.Show("sell"); FT.Tabs.sell.SetView("bags") end },
            { L["Guard against selling far too cheap"], L["Settings > Prices, off by default. One piece put up for next to nothing no longer sets your price: lots far under an item's usual price, or under what a vendor pays, are passed over when Selling fills in the price. When most of what is listed is that cheap, the price is left to you. A price that low is posted only by Shift+click."]
                .. Thanks("kernelplv, nabokov93 (git)"),
                function() FT.Show("settings") end },
            { L["Buying: no dearer than the price you click"], L["Click a price in the order book: all there is up to it is bought, and nothing dearer. If somebody took some of them first, ForeverTrading says how many are left, and the next click buys those. The limit stands above the buy box, the cross takes it off. Settings > Prices: a click can leave the quantity you typed."]
                .. Thanks("kernelplv (git)"),
                function() FT.Show("market") end },
            { L["Buttons at the bank, signals in Bagnon"], L["\"Similar to the bank\", in the bank's window, puts in everything from your bags that the bank already has some of. Two more (Settings > General switches them on) put in everything that says HOLD and take out everything that says SELL. Bagnon's and Bagnonium's windows have the buttons now too, and the badges with an item's signal on their slots."]
                .. Thanks("kernelplv (git)"),
                function() FT.Show("settings") end },
            { L["What sells, by TradeSkillMaster"], L["When TradeSkillMaster is on (Settings > Sources): until ForeverTrading has seen enough of an item's sales itself, TSM's figures of your region stand in - in the queue's days to sell, the risks, reselling and the advice in My auctions. A price far above what buyers pay on average is noted on the Craft and the Selling page."]
                .. Thanks("Dragoy (git)"),
                function() FT.Show("settings") end },
            { L["Your data"], L["To some players the game gives no realm name: their data of every server lay together, and the price exchange heard only others like them. Now the server is told by its region and kind, and what was saved moves there at the first login. And the saved file no longer grows too big for the game to load: only the item versions that matter to you are kept, and it is weighed at every logout."]
                .. Thanks("Dragoy (git)"),
                nil },
        },
        ["v1.1.2027"] = {
            { L["Styles for the holidays"], L["Settings > General > Style: By season, the default now in place of Dark - on the days of a holiday in the game's calendar (Winter Veil, Lunar Festival, Noblegarden, Hallow's End, the Darkmoon Faire and others) the windows take its colours and a garland, on the other days they are dark. Any style can be chosen for good."],
                function() FT.Show("settings") end },
            { L["Your own lots are not undercut"], L["Selling proposes the price of the cheapest lot that isn't yours - the same price, no copper less: at the same price the auction house sells the lot posted later first. Your own lots, your other characters' too, are left out: your second lot no longer undercuts your first. In the order book yours have a bar on the left."]
                .. Thanks("kernelplv (git)"),
                function() FT.Show("sell"); FT.Tabs.sell.SetView("bags") end },
            { L["TO VENDOR: a new signal"], L["In Selling, the portfolio, Signals, tooltips and on the marks in your bags: the auction house would bring no more than a vendor after its cut - or the item keeps coming back unsold, and the lost deposits eat what a sale would bring. How often it came back is told by the letters in your mailbox."]
                .. Thanks("kernelplv (git)"),
                function() FT.Show("sell"); FT.Tabs.sell.SetView("bags") end },
            { L["Font and text size"], L["Settings > General: the font - the game's narrow Arial, the game's own or Sofia Sans - and the size of the letters: normal, larger, largest."],
                function() FT.Show("settings") end },
            { L["Items in your bags"], L["The game could block using items from your bags (a campfire, food, a recipe) and name ForeverTrading, until a /reload: after a Shift+click on a stack and a visit to the bank. It was so since 1.1.5; in 1.1.7 we wrote it was fixed, but the cause was another one. If that window shows up again, please send the author the line \"The game blocked...\" from your chat."],
                nil },
            { L["Item versions"], L["Gear with a random enchantment (\"of the Monkey\"): while the game is still loading it, it no longer takes the price of another version; once you post it, the price of your version is read again at once; what you sold of it no longer goes into the deals journal as an unknown item."]
                .. Thanks("nabokov93 (git)"),
                function() FT.Show("sell"); FT.Tabs.sell.SetView("bags") end },
            { L["Deals journal"], L["A sale could be counted twice (the buyer's name comes a moment after the letter), several sold together as one, and of a letter with several stacks only the first. What was counted twice in the last 30 days is put right by itself."],
                function() FT.Show("portfolio"); FT.Tabs.portfolio.SetView("journal") end },
            { L["Good deals"], L["The carry list empties: an item leaves it once you have listed all you brought. The lots of your other characters are no longer offered: they can't be bought."],
                function() FT.Show("signals"); FT.Tabs.signals.SetView("deals") end },
            { L["Fixes"], L["- Taken out of the bank or a letter just before you closed it, a thing was counted twice in the portfolio; put into the bank then, not at all.\n- An item no longer listed could look listed the next day, or after a /reload.\n- My items could leave some unread when there are more than a hundred.\n- After a purchase the order book went on showing the lots bought for a few seconds.\n- Price exchange: prices lost on the way were never asked for again.\n- An item could show without its name, as [], in chat and in My auctions.\n- Gear could keep an old price: for two minutes when it had sold out and was listed again, or a dearer version's after a deep scan.\n- The sides of buttons and frames could vanish at some sizes and places of the window.\n- This window could be taller than a small screen.\n- Sofia Sans could fail to load after the game was started.\n- The warning of a price under the fair one had a plus before its percent.\n- Settings > About had an empty space in it."],
                nil },
        },
        -- a hotfix of v1.1.7 (HOTFIX_OF): its news are those of v1.1.7, then this
        ["v1.1.7.1"] = {
            { L["Crafting: risk and price jumps"], L["Signals > Worth crafting: a profitable recipe on a shaky market (more sellers, flooded, the price falling) is no longer under Hold / avoid - it has its own part below the sure ones, Craft at risk, tried at the price its risk points to: CRAFT/RISK - still a profit there, RISK - a loss; the tooltip gives the price it is profitable above. When today's price is a jump, the profit is counted at the fair price, and the item's tooltip, the Signals row and the Craft page say so; the Craft page's item price is today's at the auction house."],
                function() FT.Show("signals"); FT.Tabs.signals.SetView("signals") end },
        },
        ["v1.1.7"] = {
            { L["Item versions"], L["Gear with a random enchantment (\"of the Monkey\", \"of Nature Protection\"): each version at its own price - in the portfolio, on the Selling page, in your auctions, on the marks in your bags and in the tooltip (\"any version\" after it). The game tells an item's version at the auction house; one never seen there has no price."]
                .. Thanks("nabokov93 (git)"),
                function() FT.Show("portfolio") end },
            { L["Items you never sell"], L["Selling: right-click an item, or Never sell in its form - it leaves the Selling page, the sell signals and the bag marks (all its versions); the portfolio still counts it. \"Hidden\" above the list shows them, to bring one back."]
                .. Thanks("kernelplv (git)"),
                function() FT.Show("sell"); FT.Tabs.sell.SetView("bags") end },
            { L["Deals between the houses: where you buy"], L["Signals > Deals > Between houses > Buy at: only the deals bought at Blackwater (to sell at your faction's), or only those bought at your faction's (to sell at Blackwater). Kept between sessions."]
                .. Thanks("limonlim (git)"),
                function() FT.Show("signals"); FT.Tabs.signals.SetView("deals"); FT.Tabs.signals.SetDealKind("HOUSES") end },
            { L["Search by Shift+click"], L["Shift+click an item - in your bags, a profession window, a chat link - and its name goes into the Market's search box, as at the game's auction house. The calculator, when open, takes it first; with the game's auction house window on screen, click into the search box first."],
                function() FT.Show("market") end },
            { L["Market overview"], L["A scan that read only a part of the auction house (cut short, or another search's list in its way) no longer drops the chart of listed value to nothing: its prices are kept, but it doesn't count as a whole scan. The Listed value card counts items when a scan has no auction count."]
                .. Thanks("nabokov93 (git)"),
                function() FT.Show("market"); FT.Tabs.market.ClearSelection() end },
            { L["Buying and posting"], L["Buying takes no more than others sell (your own lots can't be bought), as the game's window does; gear whose version sold out is looked up by name; auctions of several copies are bought too. Posting: the versions of an item in your bags are each a row at its own price; of a posting of several, when one was bought, the rest can be taken off."],
                function() FT.Show("sell"); FT.Tabs.sell.SetView("bags") end },
            { L["Fixes"], L["The FT tab on the auction house window: short, at the end of the row (after other addons' tabs). A right-click on a bag item with ForeverTrading in place of the auction house window opens it on the Selling page; a blocked action is named in chat."],
                nil },
        },
        ["v1.1.6"] = {
            { L["Waylaid crates"], L["A waylaid crate's tooltip colours each set by its cost - green the cheapest, orange a little dearer, red the rest - with the cost after it, in every language of the game. Settings > General turns it off."],
                function() FT.Show("settings") end },
            { L["Signals on your items"], L["Settings > General > Signals on items in bags and bank: a round badge on each item that can go to the auction house - sell, hold or fair. Off by default."]
                .. Thanks("kernelplv (git)"),
                function() FT.Show("settings") end },
            { L["The reagent bag, the bank, ammo"], L["Selling counts the reagent bag and every bank tab; the search has Containers > Ammo (quivers and ammo pouches)."]
                .. Thanks("kernelplv (git)"),
                function() FT.Show("sell"); FT.Tabs.sell.SetView("bags") end },
            { L["Fixes"], L["The calculator's price row fits its window in the classic style; Settings > Thanks has no gap under its title."],
                nil },
        },
        ["v1.1.5"] = {
            { L["Sorting"], L["Click a column's title to sort the list by it, again for the other way. In the Item column \"by type\" puts the auction house's categories under headings. Kept between sessions."]
                .. Thanks("kernelplv (git)"),
                function() FT.Show("sell"); FT.Tabs.sell.SetView("bags") end },
            { L["Calculator"], L["The button in the header (or /ft calc): sums like 12g 50s * 20 - 15%. Shift+click an item (Alt+click in ForeverTrading): its price - the lowest lot, the median, the fair price or the vendor's. Under the result: what the cut leaves."],
                function() FT.Calc.Open() end },
            { L["The auction house cut"], L["Set in Settings > Prices: 5% at your faction's auction house, 15% at Blackwater, or numbers of your own. Blackwater's sales were counted at 5%."]
                .. Thanks("nabokov93 (git)"),
                function() FT.Show("settings") end },
            { L["Two prices, honest deals"], L["Item tooltips show your faction's auction house and Blackwater, each with its lowest lot and median. Deals between the houses count on the lower of the two, only where it sells, with the deposit there: no more 999g lots nobody buys."]
                .. Thanks("nabokov93 (git)"),
                function() FT.Show("signals"); FT.Tabs.signals.SetView("deals"); FT.Tabs.signals.SetDealKind("HOUSES") end },
            { L["Several at once"], L["Selling: identical items that don't stack are one row with how many - post several at once, each its own auction."],
                function() FT.Show("sell"); FT.Tabs.sell.SetView("bags") end },
            { L["Price history in the exchange"], L["Settings > Exchange > Price history too: someone new gets the closing prices of the last 3 days with the exchange, and signals work at once. Off by default."],
                function() FT.Show("settings") end },
            { L["Fixes"], L["With TradeSkillMaster installed a click on an item opens it in ForeverTrading (TSM took it), and \"Open ForeverTrading instead of the auction house window\" hides TSM's window too. Mastercraft is off by default (Settings > Sources)."],
                nil },
        },
        ["v1.1.4"] = {
            { L["Faster"], L["Saving a scan is three to four times as fast and far lighter on the game's memory: prices are written into the saved file once, when you log out. After a scan only the items that changed are counted again, a little each frame. /ft perf shows what each part took and the memory it takes."],
                function() FT.PerfReport() end },
            { L["Without Auctionator"], L["ForeverTrading goes by its own scans: top gainers and losers, the market mood, an item's changes, signals, liquidity and reselling work from the first days of scanning - while an auction house has been scanned on fewer days, fewer days of prices are asked for. Auctionator and Mastercraft only fill in what is missing."],
                function() FT.Show("market") end },
            { L["The carry list"], L["Signals > Deals > Between houses: a right click on a deal puts it on your carry list. It stays on the page (even when the deal is gone), and at the other auction house the Sell page marks what you brought and what it cost."],
                function() FT.Show("signals"); FT.Tabs.signals.SetView("deals"); FT.Tabs.signals.SetDealKind("HOUSES") end },
            { L["A smaller saved file"], L["Settings > Data: remove the history of items not seen on either auction house for 30 days - the ones that matter to you stay. Less for the game to load at login."],
                function() FT.Show("settings") end },
            { L["A lighter exchange"], L["About a third fewer messages between two players with 1.1.4: prices come sooner. /ft share test also checks that every character comes through."],
                nil },
            { L["Our own font"], L["Sofia Sans Condensed: narrow, with Cyrillic, no Mastercraft needed for it (the classic style keeps the game's). After updating, restart the game once."],
                nil },
        },
        ["v1.1.3"] = {
            { L["Hotfix"], L["The ForeverTrading tab on the auction house window works without Auctionator too."],
                nil },
        },
        ["v1.1.2"] = {
            { L["Blackwater apart"], L["The neutral auction house keeps its own prices, history, deals and your auctions: a scan there doesn't touch your faction's. Talking to an auctioneer picks its house; the chip next to the auction house status switches whose prices you see, the pencil on it puts a wrong auction house right."],
                nil },
            { L["Between the auction houses"], L["Signals > Deals > Between houses: cheaper at one auction house than the other sells it for - buy, carry it over, list it there; each house's cut counted, no more than sells there in two days."],
                function() FT.Show("signals"); FT.Tabs.signals.SetView("deals"); FT.Tabs.signals.SetDealKind("HOUSES") end },
            { L["Item windows"], L["More opens up to four item windows at once - two items side by side. Each has a compact mode (the charts alone) and its own auction house."],
                nil },
            { L["A faster exchange"], L["Prices go three times as fast between two players with 1.1.2 (three lanes at once). Exchange pressed again stops it; what has come stays."],
                nil },
            { L["Deals on any computer"], L["Signals > Deals asks the game for what vendors pay (a new computer or game knows hardly any), and says why there are none: old prices, too little history, the minimum profit."],
                function() FT.Show("signals"); FT.Tabs.signals.SetView("deals") end },
            { L["A tidier look"], L["Choices are one framed switch, tinted buttons have an edge, corners are slightly rounded, rows and filters line up; the light style shows hovered and chosen rows."],
                nil },
            { L["Fixes"], L["The deals journal counts what was sold (Forever's letters say 0) and keeps up with Collect all; no exchange during your own scan; the Settings columns stay; the ticker shows the market's most valuable listings while there are no moves yet."],
                nil },
        },
        ["v1.1.1"] = {
            { L["Good deals"], L["Signals > Deals: what to buy right now for a profit - under what a vendor pays, or far under the fair price on a steady market."],
                function() FT.Show("signals"); FT.Tabs.signals.SetView("deals") end },
            { L["What really sells"], L["How much really sells a day, on the Craft page, the Market and the item window (told from the listings); and risks: a flooded market, more sellers, hardly bought."],
                function() FT.Show("market") end },
            { L["Undercut"], L["A line in chat when an auction of yours is undercut; Sell > My auctions tells whether to wait or post it again."],
                function() FT.Show("sell"); FT.Tabs.sell.SetView("owned") end },
            { L["Deals journal"], L["Portfolio > Deals journal: what you really earned - from the auction house's letters."],
                function() FT.Show("portfolio"); FT.Tabs.portfolio.SetView("journal") end },
            { L["The craft queue"], L["Craft > Queue: the materials to buy for several crafts at once, at their cheapest, and how long it all takes to sell."],
                function() FT.Show("craft"); FT.Tabs.craft.SetView("queue") end },
            { L["Fixes"], L["The price exchange works (it didn't know your name), poisons are back on the Craft page, vendor prices of materials count, searching finds Russian names in any case."],
                nil },
        },
    }
    -- the New Year's card: on its days only (UI/Card.lua)
    if FT.Card and FT.Card.Holidays() then
        table.insert(list["v1.1.2027"], 1, { L["Happy New Year!"], L["This version's number is for 2027. The card with wishes opens the first time you open the window, up to January 14; again: the envelope at the top of the window, or /ft newyear."],
            function() FT.Card.Show() end })
    end
    -- TradeSkillMaster as a price source: while its link is in (Sources/TSM.lua)
    if FT.TSM then
        table.insert(list["v1.1.5"], 4, { "TradeSkillMaster", L["Settings > Sources > TradeSkillMaster (off by default): the prices TSM's desktop app downloads go into the history at each login, and while an item's own history is short TSM's market value and the region's sales stand in."]
            .. Thanks("Dragoy (git)"),
            function() FT.Show("settings") end })
    end
    return list
end

-- a hotfix: what's new is that of the version it fixes, then its own lines (seen already with that version: not shown
-- again by itself). Not every fourth number is one: 1.1.2027.1 has news of its own
local HOTFIX_OF = { ["v1.1.3"] = "v1.1.2", ["v1.1.7.1"] = "v1.1.7" }
local function ListFor(v)
    local all, list = News(), {}
    local base = HOTFIX_OF[v]
    for _, it in ipairs(base and all[base] or {}) do list[#list + 1] = it end
    for _, it in ipairs(all[v] or {}) do list[#list + 1] = it end
    return #list > 0 and list or nil
end

local win
local WIDTH, WIDEST = 560, 920 -- as wide as a long list needs to be on the screen (Layout)
-- the rows' texts have a fixed width (the window's less its sides and the Show button): their height is known at
-- once - measured with two anchors instead, a text not laid out yet measured wrong and spread over the next row
-- once the window was moved
local SIDES = 40 + 96
local Layout

local function Build()
    win = CreateFrame("Frame", "ForeverTradingNews", UIParent, UI.EdgeTemplate())
    win:SetFrameStrata("DIALOG")
    win:SetToplevel(true)
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:SetScale(FT.S.scale or 1)
    win:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    UI.Fill(win, "bg0")
    if not UI.ClassicEdge(win, "line", { edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 } }) then
        UI.Border(win, "line")
    end
    table.insert(UISpecialFrames, "ForeverTradingNews")
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", function(self) self:StartMoving() end)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        Layout()
    end)
    UI.Cornice(win)
    -- seen: not again for this version
    win:SetScript("OnHide", function()
        if FT.db then FT.db.newsSeen = FT.VERSION_TEXT end
    end)

    win.title = UI.Text(win, 16, "text")
    win.title:SetPoint("TOPLEFT", 20, -18)
    local close = UI.Button(win, "×", 26, 26, "ghost", function() win:Hide() end)
    UI.SetFont(close.label, 18)
    close:SetPoint("TOPRIGHT", -10, -10)
    win.sub = UI.Text(win, 11, "dim")
    win.sub:SetPoint("TOPLEFT", win.title, "BOTTOMLEFT", 0, -4)
    win.sub:SetText(L["Press Show to go there."])

    win.rows = {}
    win.tour = UI.Button(win, L["Take the tour"], 10, 26, "default", function()
        win:Hide()
        FT.Tour.Start()
    end)
    win.tour:FitText(28)
    win.tour:SetPoint("BOTTOMLEFT", 20, 16)
    win.ok = UI.Button(win, L["Got it"], 10, 26, "primary", function() win:Hide() end)
    win.ok:FitText(36)
    win.ok:SetPoint("BOTTOMRIGHT", -20, 16)
end

local function Row(i)
    local r = win.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, win)
    r.title = UI.Text(r, 13, "accent")
    r.title:SetPoint("TOPLEFT", 0, 0)
    r.title:SetJustifyH("LEFT")
    r.text = UI.Text(r, 11, "muted")
    r.text:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -3)
    if r.text.SetWordWrap then r.text:SetWordWrap(true) end
    r.text:SetJustifyH("LEFT")
    r.text:SetJustifyV("TOP")
    r.go = UI.Button(r, L["Show"], 10, 22, "default", function()
        if r.goFn then
            win:Hide()
            r.goFn()
        end
    end)
    r.go:FitText(20)
    r.go:SetPoint("TOPRIGHT", 0, -2)
    win.rows[i] = r
    return r
end

function N.Hide()
    if win then win:Hide() end
end

-- the window for this version (nothing new for it: nothing shown)
-- this version's news, or another's ("1.1.5" or "v1.1.5": /ft news 1.1.5)
function N.Show(version)
    local v = FT.VERSION_TEXT
    if type(version) == "string" and version:match("^[vV]?%d") then v = "v" .. (version:gsub("^[vV]", "")) end
    local list = ListFor(v)
    if not list then
        FT.Print(string.format(L["Nothing new written for %s."], v))
        return
    end
    if not win then Build() end
    win.title:SetText(string.format(L["What's new in ForeverTrading %s"], v))
    for i, item in ipairs(list) do
        local r = Row(i)
        r.title:SetText(item[1])
        r.text:SetText(item[2])
        r.goFn = item[3]
        r.go:SetShown(item[3] ~= nil)
        r:Show()
    end
    for i = #list + 1, #win.rows do win.rows[i]:Hide() end
    win.count = #list
    Layout()
    win:Show()
    win:Raise()
    -- once more when the game has laid the window out (a font loaded the first time measures anew)
    C_Timer.After(0, Layout)
    C_Timer.After(0.3, Layout)
end

-- the rows one under another, each as tall as its text, in a window so wide; how tall it is then
local function Place(width)
    local y = -64
    for i = 1, win.count or 0 do
        local r = win.rows[i]
        r.title:SetWidth(width - SIDES)
        r.text:SetWidth(width - SIDES)
        local h = math.ceil(r.title:GetStringHeight()) + 3 + math.max(14, math.ceil(r.text:GetStringHeight()))
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 20, y)
        r:SetPoint("RIGHT", win, "RIGHT", -20, 0)
        r:SetHeight(h)
        y = y - h - 12
    end
    return -y + 56
end

-- the window as tall as all of them. A list too long for the screen: wider first, so that it takes fewer lines; if that
-- isn't enough (big letters, a small screen), the whole window smaller
Layout = function()
    if not win then return end
    local scale, room = FT.S.scale or 1, UIParent:GetHeight() - 16
    local widest = math.max(WIDTH, math.min(WIDEST, UIParent:GetWidth() / scale - 40))
    local width, height = WIDTH, Place(WIDTH)
    while (height + UI.CorniceRoom()) * scale > room and width < widest do
        width = math.min(width + 40, widest)
        height = Place(width)
    end
    win:SetWidth(width)
    win:SetHeight(height)
    UI.Scale(win, math.min(scale, room / (height + UI.CorniceRoom())))
    UI.Settle(win)
end

FT.On("FT_FONT", function() if win and win:IsShown() then Layout() end end)

-- what's new for a version not seen yet - or, on a first install, the tour offered
local function Offer()
    if FT.freshInstall and not FT.db.tourOffered then
        FT.db.tourOffered = true
        FT.db.newsSeen = FT.VERSION_TEXT
        UI.Confirm({
            owner = "tourOffer",
            title = L["Welcome to ForeverTrading"],
            text = L["A short tour: where everything is and how to use it (a couple of minutes). It can be taken again any time: Settings > About, /ft tour."],
            ok = L["Take the tour"],
            cancel = L["Later"],
            onOK = function() FT.Tour.Start() end,
        })
        return
    end
    if FT.db.newsSeen ~= FT.VERSION_TEXT then
        if ListFor(FT.VERSION_TEXT) and FT.db.newsSeen ~= HOTFIX_OF[FT.VERSION_TEXT] then
            N.Show()
        else
            FT.db.newsSeen = FT.VERSION_TEXT
        end
    end
end

-- The main window opened: once a session, that - in the holidays the New Year's card first (UI/Card.lua). What's new is
-- behind a button of it; not pressed, what's new comes the next session. A first install is offered the tour once the
-- card is closed (closed with the main window: when that opens again).
function N.OnWindow()
    if N.checked or not FT.db then return end
    N.checked = true
    if not (FT.Card and FT.Card.Due()) then
        Offer()
        return
    end
    FT.Card.Show(function()
        if not FT.freshInstall then return end
        if FT.IsShown() then Offer() else N.checked = false end
    end)
end

