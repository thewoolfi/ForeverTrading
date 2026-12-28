-- ForeverTrading: what we read from the game ourselves, so it also works without Mastercraft:
-- the recipes of your profession windows, your bags and bank, and what merchants charge.
local ADDON, FT = ...
local L = FT.L

local G = {}
FT.Game = G

---------------------------------------------------------------------------
-- Professions (English key <- the game's name), to merge Mastercraft's names with ours
---------------------------------------------------------------------------
local PROF_EN = {
    ["Alchemy"] = "Alchemy", ["Алхимия"] = "Alchemy", ["Alchimie"] = "Alchemy", ["Alquimia"] = "Alchemy",
    ["Blacksmithing"] = "Blacksmithing", ["Кузнечное дело"] = "Blacksmithing", ["Schmiedekunst"] = "Blacksmithing",
    ["Enchanting"] = "Enchanting", ["Наложение чар"] = "Enchanting", ["Verzauberkunst"] = "Enchanting",
    ["Engineering"] = "Engineering", ["Инженерное дело"] = "Engineering", ["Ingenieurskunst"] = "Engineering",
    ["Leatherworking"] = "Leatherworking", ["Кожевничество"] = "Leatherworking", ["Lederverarbeitung"] = "Leatherworking",
    ["Tailoring"] = "Tailoring", ["Портняжное дело"] = "Tailoring", ["Schneiderei"] = "Tailoring",
    ["Cooking"] = "Cooking", ["Кулинария"] = "Cooking", ["Kochkunst"] = "Cooking",
    ["First Aid"] = "First Aid", ["Первая помощь"] = "First Aid", ["Erste Hilfe"] = "First Aid",
    ["Mining"] = "Mining", ["Горное дело"] = "Mining", ["Bergbau"] = "Mining",
    ["Smelting"] = "Mining", ["Выплавка металлов"] = "Mining", ["Verhüttung"] = "Mining",
    ["Jewelcrafting"] = "Jewelcrafting", ["Ювелирное дело"] = "Jewelcrafting",
    ["Poisons"] = "Poisons", ["Яды"] = "Poisons",
    ["Inscription"] = "Inscription", ["Начертание"] = "Inscription", ["Inschriftenkunde"] = "Inscription",
    ["Fishing"] = "Fishing", ["Рыбная ловля"] = "Fishing", ["Angeln"] = "Fishing",
    ["Skinning"] = "Skinning", ["Снятие шкур"] = "Skinning", ["Kürschnerei"] = "Skinning",
    ["Herbalism"] = "Herbalism", ["Травничество"] = "Herbalism", ["Kräuterkunde"] = "Herbalism",
    ["Lockpicking"] = "Lockpicking", ["Взлом замков"] = "Lockpicking", ["Вскрытие замков"] = "Lockpicking",
    ["Schlossknacken"] = "Lockpicking",
}
function FT.ProfKey(name)
    return name and (PROF_EN[name] or name) or "?"
end

local function ItemID(link)
    return link and tonumber(link:match("item:(%d+)"))
end

-- the player really has this profession (a linked window of another player must not be saved as ours)
local function HasSkill(name)
    if not (name and GetNumSkillLines and GetSkillLineInfo) then return true end
    local collapsed = false
    for i = 1, GetNumSkillLines() do
        local skillName, isHeader, isExpanded = GetSkillLineInfo(i)
        if isHeader and not isExpanded then collapsed = true end
        if not isHeader and skillName == name then return true end
    end
    -- a collapsed header (Skills tab) hides its lines from the game's list: then we can't tell
    return collapsed
end

-- complete: the list is every recipe learned (the newer API gives them all, whatever the window shows).
-- The older one reads what the window shows: with a search or "have materials" on that is a part, so the
-- recipes read before stay (a recipe once learned isn't lost) - the poisons vanished that way.
local function Store(prof, list, complete)
    if not (FT.charKey and prof and list and #list > 0) then return end
    FT.db.recipes[FT.charKey] = FT.db.recipes[FT.charKey] or {}
    local key = FT.ProfKey(prof)
    local old = FT.db.recipes[FT.charKey][key]
    local kept = 0
    if not complete and type(old) == "table" and type(old.list) == "table" then
        local seen = {}
        for _, r in ipairs(list) do seen[tostring(r.output) .. ":" .. tostring(r.name)] = true end
        for _, r in ipairs(old.list) do
            if type(r) == "table" and not seen[tostring(r.output) .. ":" .. tostring(r.name)] then
                list[#list + 1] = r
                kept = kept + 1
            end
        end
    end
    FT.db.recipes[FT.charKey][key] = { scanned = time(), list = list, name = prof }
    FT.Debug("recipes:", prof, #list - kept, "read,", kept, "kept from before")
    FT.Debounce("recipesChanged", 0.5, function() FT.Fire("FT_RECIPES_CHANGED") end)
end

local function ScanTradeClassic()
    if not (GetTradeSkillLine and GetNumTradeSkills) then return end
    if IsTradeSkillLinked and IsTradeSkillLinked() then return end
    local prof = GetTradeSkillLine()
    if not prof or prof == "UNKNOWN" or not HasSkill(prof) then return end
    local list = {}
    for i = 1, GetNumTradeSkills() do
        local name, kind = GetTradeSkillInfo(i)
        if name and kind ~= "header" and kind ~= "subheader" then
            local r = { name = name, icon = GetTradeSkillIcon and GetTradeSkillIcon(i), reagents = {},
                output = ItemID(GetTradeSkillItemLink(i)), outputQty = 1, diff = kind }
            if GetTradeSkillNumMade then
                local lo, hi = GetTradeSkillNumMade(i)
                r.outputQty = math.max(1, ((lo or 1) + (hi or lo or 1)) / 2)
            end
            if GetTradeSkillCooldown then r.cooldown = GetTradeSkillCooldown(i) end
            for j = 1, GetTradeSkillNumReagents(i) do
                local _, _, qty = GetTradeSkillReagentInfo(i, j)
                local id = ItemID(GetTradeSkillReagentItemLink(i, j))
                if id then
                    r.reagents[#r.reagents + 1] = { itemID = id, qty = qty or 1 }
                else
                    r.incomplete = true -- not loaded yet: read the window again in a moment
                    G.retry = true
                end
            end
            list[#list + 1] = r
        end
    end
    Store(prof, list)
end

local function ScanCraftClassic()
    if not (GetCraftDisplaySkillLine and GetNumCrafts) then return end
    local prof = GetCraftDisplaySkillLine()
    if not prof or not HasSkill(prof) then return end
    local list = {}
    for i = 1, GetNumCrafts() do
        local name, _, kind = GetCraftInfo(i)
        if name and kind ~= "header" then
            local link = GetCraftItemLink and GetCraftItemLink(i)
            local r = { name = name, icon = GetCraftIcon and GetCraftIcon(i), reagents = {}, output = ItemID(link),
                outputQty = 1, diff = kind }
            for j = 1, GetCraftNumReagents(i) do
                local _, _, qty = GetCraftReagentInfo(i, j)
                local id = ItemID(GetCraftReagentItemLink(i, j))
                if id then
                    r.reagents[#r.reagents + 1] = { itemID = id, qty = qty or 1 }
                else
                    r.incomplete = true
                    G.retry = true
                end
            end
            list[#list + 1] = r
        end
    end
    Store(prof, list)
end

local function ScanTradeModern()
    local T = C_TradeSkillUI
    if not (T and T.GetAllRecipeIDs and T.GetRecipeInfo) then return false end
    if (T.IsTradeSkillLinked and T.IsTradeSkillLinked()) or (T.IsTradeSkillGuild and T.IsTradeSkillGuild()) then return true end
    local base = T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()
    local prof = base and base.professionName
    if not prof or prof == "" then return false end -- not this client's window: the classic API reads it
    local ids = T.GetAllRecipeIDs() or {}
    -- Switching windows, the game names the new profession while it still lists the previous one's recipes
    -- for a moment (Mastercraft's author saw it too): saved under the new name, they overwrote its recipes and
    -- the previous profession's were lost on the next read (poisons, 18 Nov 2026). Read again in a moment.
    if T.GetProfessionInfoByRecipeID and ids[1] then
        local ok, pinfo = pcall(T.GetProfessionInfoByRecipeID, ids[1])
        if ok and type(pinfo) == "table" then
            local known, match = false, false
            for _, n in ipairs({ pinfo.professionName or "", pinfo.parentProfessionName or "" }) do
                if type(n) == "string" and n ~= "" then
                    known = true
                    if n == prof or n:find(prof, 1, true) or prof:find(n, 1, true) then match = true end
                end
            end
            if known and not match then
                G.mismatch = (G.mismatch or 0) + 1
                FT.Debug("recipes: the window is", prof, "but its recipes are still", tostring(pinfo.professionName),
                    "- read again", G.mismatch <= 5 and "in a moment" or "no more")
                if G.mismatch <= 5 then G.retry = true end
                return true
            end
        end
    end
    G.mismatch = 0
    local list = {}
    for _, id in ipairs(ids) do
        local info = T.GetRecipeInfo(id)
        if info and info.learned then
            local r = { id = id, name = info.name, icon = info.icon, reagents = {}, outputQty = 1 }
            local s = T.GetRecipeSchematic and T.GetRecipeSchematic(id, false)
            if s then
                r.output = s.outputItemID
                if s.quantityMin and s.quantityMin > 0 then
                    r.outputQty = ((s.quantityMin or 1) + (s.quantityMax or s.quantityMin or 1)) / 2
                end
                for _, slot in ipairs(s.reagentSlotSchematics or {}) do
                    local reagent = slot.reagents and slot.reagents[1]
                    if reagent and reagent.itemID then
                        r.reagents[#r.reagents + 1] = { itemID = reagent.itemID, qty = slot.quantityRequired or 1 }
                    end
                end
            end
            list[#list + 1] = r
        end
    end
    FT.Debug("recipes: window", prof, "-", #ids, "recipes listed,", #list, "learned")
    if #list == 0 then return false end
    Store(prof, list, true)
    return true
end

local function ScanTrade()
    G.retry = false
    local ok, handled = pcall(ScanTradeModern)
    if not (ok and handled) then pcall(ScanTradeClassic) end
    if G.retry then FT.Debounce("tradeRetry", 2, ScanTrade) end
end

local function ScanCraft()
    G.retry = false
    pcall(ScanCraftClassic)
    if G.retry then FT.Debounce("craftRetry", 2, ScanCraft) end
end

---------------------------------------------------------------------------
-- Open a recipe in the game's profession window
---------------------------------------------------------------------------
local pending -- { name, at }: chosen as soon as the classic profession window opens

-- the classic windows (trade skills, enchanting): choose the recipe in the open one and scroll to it
local function SelectIn(count, info, setSelection, select, scroll, shown, height, update, expand)
    if expand then pcall(expand, 0) end
    local n = count()
    for i = 1, n do
        local name, kind = info(i)
        if name == pending.name and kind ~= "header" and kind ~= "subheader" then
            if setSelection then pcall(setSelection, i) elseif select then pcall(select, i) end
            if scroll and FauxScrollFrame_SetOffset then
                local offset = math.max(0, math.min(i - 1, n - (shown or 8)))
                pcall(FauxScrollFrame_SetOffset, scroll, offset)
                local bar = scroll.ScrollBar or _G[(scroll:GetName() or "") .. "ScrollBar"]
                if bar and bar.SetValue then pcall(bar.SetValue, bar, offset * (height or 16)) end
            end
            if update then pcall(update) end
            return true
        end
    end
    return false
end

local function SelectPending()
    if not pending or GetTime() - pending.at > 120 then return false end
    if TradeSkillFrame and TradeSkillFrame:IsShown() and GetNumTradeSkills and GetTradeSkillInfo then
        if SelectIn(GetNumTradeSkills, GetTradeSkillInfo, TradeSkillFrame_SetSelection, SelectTradeSkill,
            TradeSkillListScrollFrame, TRADE_SKILLS_DISPLAYED, TRADE_SKILL_HEIGHT, TradeSkillFrame_Update,
            ExpandTradeSkillSubClass) then
            pending = nil
            return true
        end
    end
    if CraftFrame and CraftFrame:IsShown() and GetNumCrafts and GetCraftInfo then
        local function Info(i)
            local name, _, kind = GetCraftInfo(i)
            return name, kind
        end
        if SelectIn(GetNumCrafts, Info, CraftFrame_SetSelection, SelectCraft, CraftListScrollFrame, CRAFTS_DISPLAYED,
            CRAFT_SKILL_HEIGHT, CraftFrame_Update, ExpandCraftSkillLine) then
            pending = nil
            return true
        end
    end
    return false
end

-- r: a recipe of FT.Craft. The modern profession window opens right at it; the classic one has it chosen
-- when it is open or as soon as you open it (the game lets only you open a profession)
function FT.OpenRecipeInGame(r)
    if not r then return false end
    if InCombatLockdown and InCombatLockdown() then
        FT.Print(L["Not during a fight."])
        return false
    end
    local T = C_TradeSkillUI
    if r.id and T and T.OpenRecipe and pcall(T.OpenRecipe, r.id) then return true end
    pending = { name = r.name, at = GetTime() }
    if SelectPending() then return true end
    FT.Print(string.format(L["Open the %s window: the recipe is chosen there by itself."], L[r.prof] or r.prof))
    return false
end

FT.On("TRADE_SKILL_SHOW", function() C_Timer.After(0.3, SelectPending) end)
FT.On("CRAFT_SHOW", function() C_Timer.After(0.3, SelectPending) end)

FT.On("TRADE_SKILL_SHOW", function() C_Timer.After(0.5, ScanTrade) end)
FT.On("TRADE_SKILL_UPDATE", function() FT.Debounce("tradeScan", 0.6, ScanTrade) end)
FT.On("TRADE_SKILL_LIST_UPDATE", function() FT.Debounce("tradeScan", 0.6, ScanTrade) end)
FT.On("CRAFT_SHOW", function() C_Timer.After(0.5, ScanCraft) end)
FT.On("CRAFT_UPDATE", function() FT.Debounce("craftScan", 0.6, ScanCraft) end)

---------------------------------------------------------------------------
-- Bags and bank
---------------------------------------------------------------------------
local Container = C_Container
local NumSlots = (Container and Container.GetContainerNumSlots) or GetContainerNumSlots

-- itemID, count, bound (nil: ask the item), link
local function SlotInfo(bag, slot)
    if Container and Container.GetContainerItemInfo then
        local info = Container.GetContainerItemInfo(bag, slot)
        if info then return info.itemID, info.stackCount or 1, info.isBound, info.hyperlink end
        return nil
    end
    if GetContainerItemInfo then
        local _, count, _, _, _, _, link, _, _, itemID = GetContainerItemInfo(bag, slot)
        return itemID or ItemID(link), count or 1, nil, link
    end
end

local function IsBound(bag, slot, known)
    if known ~= nil then return known end
    if C_Item and C_Item.IsBound and ItemLocation and ItemLocation.CreateFromBagAndSlot then
        local ok, bound = pcall(function() return C_Item.IsBound(ItemLocation:CreateFromBagAndSlot(bag, slot)) end)
        if ok then return bound end
    end
    return false
end

-- An item the game hasn't loaded yet has no name in its link: gear of any version. Asked for; what was read with it is read
-- again once names have come (FT_ITEMS_LOADED)
local waiting = false
local function Await(id, link)
    if not (FT.Var and FT.Var.Nameless(link)) then return false end
    FT.RequestItem(id)
    waiting = true
    return true
end

-- what bags hold: count by item (not bound), the bound items, and gear by its version ("of the Monkey": Variants.lua) -
-- versions: version key -> count, unknown: item -> how many are of a version not known yet (no price: not another's);
-- the last answer: how many slots there are
local function ReadBags(bags)
    local counts, bound, versions, unknown, slots = {}, {}, {}, {}, 0
    for _, bag in ipairs(bags) do
        for slot = 1, (NumSlots and NumSlots(bag) or 0) do
            slots = slots + 1
            local id, count, isBound, link = SlotInfo(bag, slot)
            if id then
                if IsBound(bag, slot, isBound) then
                    bound[id] = true
                else
                    counts[id] = (counts[id] or 0) + count
                    if FT.Var and link and FT.Var.Equipment(id) then
                        Await(id, link)
                        local key, known = FT.Var.ForSlot(bag, slot, id, link)
                        if not known then
                            unknown[id] = (unknown[id] or 0) + count
                        elseif FT.Var.Is(key) then
                            versions[key] = (versions[key] or 0) + count
                        end
                    end
                end
            end
        end
    end
    return counts, bound, versions, unknown, slots
end

local function MyInv()
    local inv = FT.db.inv[FT.charKey] or {}
    FT.db.inv[FT.charKey] = inv
    return inv
end

-- The bags you carry: the backpack, the bags and the reagent bag (WoW Forever: 0-4 and 5; a client without a
-- reagent bag: 0-4)
local function BagList()
    local out = {}
    local last = NUM_BAG_SLOTS or 4
    for b = 0, last do out[#out + 1] = b end
    local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
    if type(reagent) == "number" and reagent > last then out[#out + 1] = reagent end
    return out
end
FT.BagIDs = BagList

-- The character's bank. WoW Forever keeps it in tabs, each a bag of its own (6-14: after the reagent bag - and its
-- -1 is the keyring, not the bank); a client without bank tabs: the bank's own slots and its bags after yours.
local function BankList()
    local kind = Enum and Enum.BankType and Enum.BankType.Character
    if C_Bank and C_Bank.FetchPurchasedBankTabIDs and kind then
        local ok, ids = pcall(C_Bank.FetchPurchasedBankTabIDs, kind)
        local out = {}
        if ok and type(ids) == "table" then
            for _, id in ipairs(ids) do
                if type(id) == "number" then out[#out + 1] = id end
            end
        end
        if #out > 0 then return out end
    end
    local out = {}
    if BANK_CONTAINER then out[#out + 1] = BANK_CONTAINER end
    local first = (ITEM_INVENTORY_BANK_BAG_OFFSET or NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) + 1
    for b = first, first + (NUM_BANKBAGSLOTS or 6) - 1 do out[#out + 1] = b end
    return out
end
FT.BankIDs = BankList

-- What this character carries that the auction house could take (not bound): stackable goods one entry per
-- item (all its stacks together), everything else one entry per bag slot.
-- { id, count, gear, bag, slot (the first), link, slots = { { bag, slot, count }, ... }, loading (by the game, still) }
local GetItem = (C_Item and C_Item.GetItemInfo) or GetItemInfo
-- an item that doesn't stack, as one version of it: its link up to its suffix ("of the Bear") - its unique number and
-- what follows (the level it was seen at...) left out - and the name it shows: a random enchantment ("of the Monkey")
-- is in the name whatever field of the link holds it (WoW Forever's links keep it elsewhere: its versions went as one
-- and were posted at one price); copies alike in this go as one, the auction house lists them so. No name yet (the game
-- is loading the item): each copy by itself, with its unique number
local function VersionKey(id, link)
    local str = type(link) == "string" and link:match("|H(item:[^|]+)|h")
    if not str then return tostring(id) end
    if link:find("|h[]|h", 1, true) then return str end
    local parts, n = {}, 0
    for field in (str .. ":"):gmatch("([^:]*):") do
        n = n + 1
        if n > 8 then break end -- item, id, enchant, four gems, suffix
        parts[n] = field
    end
    local shown = link:match("|h%[(.-)%]|h")
    return table.concat(parts, ":") .. (shown and ("[" .. shown .. "]") or "")
end
FT.VersionKey = VersionKey

function FT.BagItems()
    local byID, byVersion, out = {}, {}, {}
    for _, bag in ipairs(BagList()) do
        for slot = 1, (NumSlots and NumSlots(bag) or 0) do
            local id, count, isBound, link = SlotInfo(bag, slot)
            if id and not IsBound(bag, slot, isBound) then
                local stack = select(8, GetItem(id))
                -- (weapons and armor never stack: known before the game has loaded the item)
                local loading = Await(id, link) or not stack
                if stack == 1 or (not stack and FT.Var and FT.Var.Equipment(id)) then
                    -- one row per version: its copies together (another version has its own)
                    local key = "v:" .. VersionKey(id, link)
                    local e = byVersion[key]
                    if not e then
                        local guid
                        if C_Item and C_Item.GetItemGUID and ItemLocation and ItemLocation.CreateFromBagAndSlot then
                            local ok, g = pcall(C_Item.GetItemGUID, ItemLocation:CreateFromBagAndSlot(bag, slot))
                            if ok then guid = g end
                        end
                        e = { id = id, count = 0, gear = true, key = key, bag = bag, slot = slot, link = link, guid = guid,
                            slots = {} }
                        byVersion[key] = e
                        out[#out + 1] = e
                    end
                    e.count = e.count + 1
                    e.loading = e.loading or loading
                    e.slots[#e.slots + 1] = { bag, slot, 1 }
                else
                    local e = byID[id]
                    if not e then
                        e = { id = id, count = 0, bag = bag, slot = slot, link = link, slots = {} }
                        byID[id] = e
                        out[#out + 1] = e
                    end
                    e.count = e.count + count
                    e.loading = e.loading or loading
                    e.slots[#e.slots + 1] = { bag, slot, count }
                end
            end
        end
    end
    return out
end

-- The Selling page's signal ("SELL", "HOLD"...) of what is in a slot of your bags or bank - info: what the game says is there - and its
-- price's key; nil for a bound item, one you never sell (FT.IsHidden), a version not seen on the auction house yet. The third
-- answer: the game is still loading it (ask again when names have come). No bag and slot: gear by the name in its link
function FT.SlotSignal(bag, slot, info)
    if type(info) ~= "table" or type(info.itemID) ~= "number" or info.isBound then return nil, nil, false end
    local key, known, loading = info.itemID, true, false
    -- gear by its version ("of the Monkey": Variants.lua)
    if FT.Var and type(info.hyperlink) == "string" and FT.Var.Equipment(info.itemID) then
        if FT.Var.Nameless(info.hyperlink) then
            FT.RequestItem(info.itemID)
            loading = true
        end
        if bag and slot then
            key, known = FT.Var.ForSlot(bag, slot, info.itemID, info.hyperlink)
        else
            key, known = FT.Var.FromLink(info.hyperlink)
        end
    end
    if not (known and key) or (FT.IsHidden and FT.IsHidden(info.itemID)) then return nil, nil, loading end
    local ok, signal = pcall(FT.An.HoldingSignal, key)
    return ok and signal or nil, key, loading
end

---------------------------------------------------------------------------
-- What is where: the bags, and the bank or the mailbox you stand at, read together half a second after the last thing
-- moved. Leaving it sooner (a click and Escape), its content can't be read any more - what the bags got came from there
-- then, what they lost went into the bank (before 1.1.2027 it was counted twice, or not at all, until the next visit).
---------------------------------------------------------------------------
local at              -- the window open: "bank", "mail", "other" (a merchant, the guild's bank...) or nil
local left            -- the one left a moment ago: { where, at }
local due = false     -- something moved, not read yet
local movedAt         -- when the bags last changed (nil: read since)
local lettersCame = false -- the mailbox's list has come since it was opened
local LATE = 1.5      -- seconds the server's answer to your last click there may come after you have left

local function InvChanged()
    FT.Debounce("invChanged", 1, function() FT.Fire("FT_INVENTORY_CHANGED") end)
end

-- was: what the bags held before; where: "bank" or "mail"
local function Moved(inv, was, where)
    if not inv[where] then return end -- (never seen)
    for _, part in ipairs({ "", "V", "U" }) do -- the items, their versions, the copies of a version not known
        local before, now, there = was[part] or {}, inv["bags" .. part] or {}, inv[where .. part]
        local ids = {}
        for id in pairs(before) do ids[id] = true end
        for id in pairs(now) do ids[id] = true end
        for id in pairs(there and ids or {}) do
            local got = (now[id] or 0) - (before[id] or 0)
            if got > 0 and there[id] or got < 0 and where == "bank" then
                local n = (there[id] or 0) - got
                there[id] = n > 0 and n or nil
            end
        end
    end
    -- never more of a version there than of the item
    for key, n in pairs(inv[where .. "V"] or {}) do
        local all = FT.Var and inv[where][FT.Var.Base(key)] or 0
        if n > all then inv[where .. "V"][key] = all > 0 and all or nil end
    end
end

function G.ScanBags()
    if not FT.charKey then return end
    local inv = MyInv()
    local was = { [""] = inv.bags, V = inv.bagsV, U = inv.bagsU }
    inv.bags, inv.bagsBound, inv.bagsV, inv.bagsU = ReadBags(BagList())
    inv.t = time()
    if left and movedAt and movedAt - left.at < LATE then Moved(inv, was, left.where) end
    movedAt = nil
    InvChanged()
end

function G.ScanBank()
    if not (FT.charKey and at == "bank") then return end
    local counts, bound, versions, unknown, slots = ReadBags(BankList())
    if slots == 0 then return end -- nothing told of it: what was known stays
    local inv = MyInv()
    inv.bank, inv.bankBound, inv.bankV, inv.bankU = counts, bound, versions, unknown
    inv.bankT = time()
    InvChanged()
end

function G.Scan()
    due = false
    G.ScanBags()
    G.ScanBank()
    G.ScanMail()
end
local function Later()
    due = true
    FT.Debounce("bagScan", 0.5, G.Scan)
end

local function Leave(where)
    if at and at ~= where then return end -- somewhere else already: seen to when you came there
    at = nil
    left = { where = where, at = GetTime() }
    if due then G.Scan() end
end
-- another window opens (before the last one closes, or after): what moves from here on has nothing to do with that one
local function Arrive(where)
    if at and at ~= where then Leave(at) elseif due then G.Scan() end
    left, at = nil, where
end

FT.On("PLAYER_ENTERING_WORLD", function() C_Timer.After(3, G.Scan) end)
-- at the auction house the game tells each item's version for sure (its sell window's key): the bags read again
FT.On("AUCTION_HOUSE_SHOW", function() C_Timer.After(1, G.Scan) end)
FT.On("BAG_UPDATE_DELAYED", function()
    movedAt = GetTime()
    Later()
end)
FT.On("BANKFRAME_OPENED", function()
    Arrive("bank")
    C_Timer.After(0.3, function() if at == "bank" then G.Scan() end end)
end)
FT.On("BANKFRAME_CLOSED", function() Leave("bank") end)
FT.On("PLAYERBANKSLOTS_CHANGED", Later)
-- a bank tab (its bags come after yours): the game may tell what is in it only now
FT.On("BAG_UPDATE", function(bag)
    if at == "bank" and type(bag) == "number" and bag > (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) then Later() end
end)
FT.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind)
    local T = Enum and Enum.PlayerInteractionType or {}
    if kind ~= T.Banker and kind ~= T.CharacterBanker and kind ~= T.AccountBanker and kind ~= T.MailInfo then Arrive("other") end
end)

---------------------------------------------------------------------------
-- Mailbox (what you bought waits there) and gold
---------------------------------------------------------------------------
function G.ScanMail()
    if not (FT.charKey and at == "mail" and lettersCame and GetInboxNumItems and GetInboxItem) then return end
    local counts, versions, unknown = {}, {}, {}
    local slots = ATTACHMENTS_MAX_RECEIVE or 12
    for i = 1, GetInboxNumItems() do
        for j = 1, slots do
            local _, itemID, _, count = GetInboxItem(i, j)
            local link = GetInboxItemLink and GetInboxItemLink(i, j)
            if not itemID then itemID = ItemID(link) end
            if type(itemID) == "number" and count and count > 0 then
                counts[itemID] = (counts[itemID] or 0) + count
                -- gear by its version: known by its name here (no auction house key for a letter)
                if FT.Var and link and FT.Var.Equipment(itemID) then
                    Await(itemID, link)
                    local key, known = FT.Var.FromLink(link)
                    if not known then
                        unknown[itemID] = (unknown[itemID] or 0) + count
                    elseif FT.Var.Is(key) then
                        versions[key] = (versions[key] or 0) + count
                    end
                end
            end
        end
    end
    local inv = MyInv()
    inv.mail, inv.mailT, inv.mailV, inv.mailU = counts, time(), versions, unknown
    InvChanged()
end

FT.On("MAIL_SHOW", function()
    Arrive("mail")
    lettersCame = false
end)
FT.On("MAIL_CLOSED", function() Leave("mail") end)
FT.On("MAIL_INBOX_UPDATE", function()
    if at ~= "mail" then return end
    lettersCame = true
    Later()
end)
-- names have come: what was read without them once more
FT.On("FT_ITEMS_LOADED", function()
    if not waiting then return end
    waiting = false
    G.Scan()
end)

local function SaveMoney()
    local c = FT.charKey and FT.db.chars[FT.charKey]
    if c then
        c.money = GetMoney()
        c.moneyT = time()
    end
end
FT.On("PLAYER_MONEY", SaveMoney)
FT.On("FT_LOGIN", SaveMoney)

---------------------------------------------------------------------------
-- Merchants: what a vendor really charges for a material
---------------------------------------------------------------------------
-- price, stack size, paid in something other than money: the newer clients (Forever among them) answer with
-- C_MerchantFrame.GetItemInfo, the older ones with GetMerchantItemInfo
local function MerchantItem(i)
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local ok, info = pcall(C_MerchantFrame.GetItemInfo, i)
        if ok and type(info) == "table" then return info.price, info.stackCount, info.hasExtendedCost end
        return nil
    end
    if GetMerchantItemInfo then
        local _, _, price, stack, _, _, _, extendedCost = GetMerchantItemInfo(i)
        return price, stack, extendedCost
    end
end

local function ScanMerchant()
    if not GetMerchantNumItems then return end
    local n = 0
    for i = 1, GetMerchantNumItems() do
        local price, stack, extendedCost = MerchantItem(i)
        local id = (GetMerchantItemID and GetMerchantItemID(i)) or ItemID(GetMerchantItemLink and GetMerchantItemLink(i))
        if id and price and price > 0 and not extendedCost then
            local unit = math.floor(price / math.max(1, stack or 1) + 0.5)
            if FT.db.vendor[id] ~= unit then n = n + 1 end
            FT.db.vendor[id] = unit
        end
    end
    -- new vendor prices: craft costs count them
    if n > 0 then
        FT.Debug("merchant:", n, "prices recorded")
        FT.Fire("FT_PRICES_CHANGED", "vendor")
    end
end
FT.On("MERCHANT_SHOW", function() C_Timer.After(0.3, ScanMerchant) end)
FT.On("MERCHANT_UPDATE", function() FT.Debounce("merchant", 0.5, ScanMerchant) end)
