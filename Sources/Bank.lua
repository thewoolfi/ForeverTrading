-- ForeverTrading: at the character's bank, each on a click of yours (UI/BankBar.lua, Settings > General):
--   same: out of your bags into the bank all that it already has some of, bound things too - on by default
--   in, out: by the signals (issue #9, kernelplv): what says HOLD into the bank, what says SELL out of it - off by default.
--       Bound items and items you never sell stay where they are
-- In your bags stays, whatever the way, what you brought to sell at the other auction house and what you took off this one to
-- post again; of the same things also what is in use: the ammunition you shoot, soul shards, quest items.
-- A thing is moved as by hand - picked up, put into a slot -, never "used": that would drink it or put it on, should the bank
-- have closed a moment before. A started stack of the same is filled first. The server answers a moment later: a few moves are
-- under way at a time, each with its slots kept for it. One it refuses is tried once more, then left.
local ADDON, FT = ...
local L = FT.L

local B = {}
FT.Bank = B

local Bags = C_Container or {}
local ItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local AT_ONCE = 5     -- moves under way at a time
local TICK = 0.1
local SETTLED = 0.3   -- not locked any more and unchanged after this long: refused
local LATE = 4        -- seconds the server has for an answer
local PATIENCE = 30   -- looks at a slot somebody else keeps locked
local open = false    -- the bank's window is
local run             -- the moving under way: { way, todo, flights, kept = slots spoken for, moved, left, all, done }

local function Character()
    return Enum and Enum.BankType and Enum.BankType.Character
end

local WAYS = {
    ["in"] = { into = true, signal = "HOLD", setting = "bankButtons", room = "No room in the bank: %d more would go there." },
    out = { signal = "SELL", setting = "bankButtons", room = "No room in your bags: %d more in the bank to take." },
    same = { into = true, setting = "bankSame", room = "No room in the bank: %d more would go there." },
}
-- the bags a thing comes from, those it goes to
local function From(way) return WAYS[way].into and FT.BagIDs() or FT.BankIDs() end
local function To(way) return WAYS[way].into and FT.BankIDs() or FT.BagIDs() end

-- switched on: that way (none said: any)
function B.On(way)
    if not FT.S then return false end
    if way then return FT.S[WAYS[way].setting] == true end
    return FT.S.bankButtons == true or FT.S.bankSame == true
end

-- at the bank, the character's own within reach
function B.Here()
    if not (open and Bags.PickupContainerItem and Bags.GetContainerItemInfo) then return false end
    if C_Bank and C_Bank.CanUseBank and Character() then
        local ok, can = pcall(C_Bank.CanUseBank, Character())
        if ok and not can then return false end
    end
    return true
end

local function Slots(bag)
    return Bags.GetContainerNumSlots and Bags.GetContainerNumSlots(bag) or 0
end
local function Info(bag, slot)
    local info = Bags.GetContainerItemInfo(bag, slot)
    return type(info) == "table" and info.itemID and info or nil
end
local function Fighting()
    return InCombatLockdown and InCombatLockdown() and true or false
end

---------------------------------------------------------------------------
-- What there is to move
---------------------------------------------------------------------------
-- meant for something else: to be sold at the other auction house, or posted again here
local function Meant(itemID)
    return FT.Carry.Get(itemID) ~= nil or FT.Owned.Waiting(itemID) ~= nil
end

local function Allowed(bag, slot)
    if not (C_Bank and C_Bank.IsItemAllowedInBankType and Character() and ItemLocation and ItemLocation.CreateFromBagAndSlot) then return true end
    local ok, can = pcall(C_Bank.IsItemAllowedInBankType, Character(), ItemLocation:CreateFromBagAndSlot(bag, slot))
    return not ok or can ~= false
end

-- in use: in a quiver, an ammo pouch, a soul bag (families 1, 2, 4), the ammunition you shoot, a soul shard, a quest's
local SOUL_SHARD = 6265
local function InUse(bag, slot, info)
    local _, family = Bags.GetContainerNumFreeSlots(bag)
    if bit.band(family or 0, 7) ~= 0 or info.itemID == SOUL_SHARD then return true end
    if GetInventoryItemID and GetInventoryItemID("player", INVSLOT_AMMO or 0) == info.itemID then return true end
    local quest = Bags.GetContainerItemQuestInfo and Bags.GetContainerItemQuestInfo(bag, slot)
    return type(quest) == "table" and quest.isQuestItem == true
end

-- what makes two things the same: the item - gear by its version too ("of the Monkey"). nil: the game is still loading it
local function Kind(info)
    if not (FT.Var and type(info.hyperlink) == "string" and FT.Var.Equipment(info.itemID)) then return info.itemID end
    if FT.Var.Nameless(info.hyperlink) then
        FT.RequestItem(info.itemID)
        return nil
    end
    return FT.VersionKey(info.itemID, info.hyperlink)
end

local function Entry(bag, slot, info, key)
    return { bag = bag, slot = slot, id = info.itemID, key = key, link = info.hyperlink, count = info.stackCount or 1,
        bound = info.isBound and true or false }
end

-- of the bags, what the bank has some of
local function Same()
    local out, has = {}, {}
    for _, bag in ipairs(To("same")) do
        for slot = 1, Slots(bag) do
            local info = Info(bag, slot)
            local kind = info and Kind(info)
            if kind then has[kind] = true end
        end
    end
    for _, bag in ipairs(From("same")) do
        for slot = 1, Slots(bag) do
            local info = Info(bag, slot)
            local kind = info and Kind(info)
            if kind and has[kind] and not InUse(bag, slot, info) and not Meant(info.itemID) and Allowed(bag, slot) then
                local key, known = info.itemID, true
                if kind ~= info.itemID then key, known = FT.Var.ForSlot(bag, slot, info.itemID, info.hyperlink) end
                out[#out + 1] = Entry(bag, slot, info, known and key or info.itemID)
            end
        end
    end
    return out
end

-- what goes that way: { bag, slot, id, key (its price's: a version's own), link, count, bound }... (Of what the game is still
-- loading, its version isn't known: told anew when names have come, FT_ITEMS_LOADED)
function B.List(way)
    if not B.Here() then return {} end
    if way == "same" then return Same() end
    local w, out = WAYS[way], {}
    for _, bag in ipairs(From(way)) do
        for slot = 1, Slots(bag) do
            local info = Info(bag, slot)
            local signal, key = FT.SlotSignal(bag, slot, info)
            if signal == w.signal and (not w.into or not Meant(info.itemID) and Allowed(bag, slot)) then
                out[#out + 1] = Entry(bag, slot, info, key)
            end
        end
    end
    return out
end

-- the same by item (gear by its version), the most valuable first: { key, link, count }...
function B.ByItem(list)
    local by, out = {}, {}
    for _, e in ipairs(list) do
        local x = by[e.key]
        if not x then
            x = { key = e.key, link = e.link, count = 0 }
            by[e.key] = x
            out[#out + 1] = x
        end
        x.count = x.count + e.count
    end
    for _, x in ipairs(out) do x.value = (FT.Price(x.key) or 0) * x.count end
    table.sort(out, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.key < b.key
    end)
    return out
end

-- free slots of the bags or of the bank (those anything goes into)
function B.Free(way)
    local n = 0
    for _, bag in ipairs(To(way)) do
        local free, family = Bags.GetContainerNumFreeSlots(bag)
        if (family or 0) == 0 and not (Enum and Enum.BagIndex and bag == Enum.BagIndex.ReagentBag) then n = n + (free or 0) end
    end
    return n
end

---------------------------------------------------------------------------
-- Where a thing goes
---------------------------------------------------------------------------
local function Key(bag, slot) return bag * 1000 + slot end

-- the family an item is of: a quiver takes arrows, a herb bag herbs (a bag itself is of none: asked, the game names what
-- it holds)
local function Family(itemID)
    local class = FT.ItemClass(itemID)
    if class == 1 or class == 11 then return 0 end
    local get = (C_Item and C_Item.GetItemFamily) or GetItemFamily
    return get and get(itemID) or 0
end

-- which bags take it, the ones made for it first: { bag... }
local function Takers(e, way)
    local special, reagent, plain = {}, {}, {}
    local family = Family(e.id)
    for _, bag in ipairs(To(way)) do
        local _, of = Bags.GetContainerNumFreeSlots(bag)
        if e.no[bag] or Slots(bag) == 0 then -- (said no already, or no bag there)
        elseif (of or 0) ~= 0 then
            if bit.band(of, family) ~= 0 then special[#special + 1] = bag end
        elseif Enum and Enum.BagIndex and bag == Enum.BagIndex.ReagentBag then
            if select(17, ItemInfo(e.id)) then reagent[#reagent + 1] = bag end
        else
            plain[#plain + 1] = bag
        end
    end
    for _, list in ipairs({ reagent, plain }) do
        for _, bag in ipairs(list) do special[#special + 1] = bag end
    end
    return special
end

-- the slot for (a part of) a stack: bag, slot, how many; nil: no room
local function Room(e, count)
    local takers = Takers(e, run.way)
    local stack = select(8, ItemInfo(e.id)) or 1
    if stack > 1 then
        for _, bag in ipairs(takers) do
            for slot = 1, Slots(bag) do
                local info = Info(bag, slot)
                if info and info.itemID == e.id and not info.isLocked and (info.isBound and true or false) == e.bound
                    and not run.kept[Key(bag, slot)] and (info.stackCount or 1) < stack then
                    return bag, slot, math.min(count, stack - (info.stackCount or 1))
                end
            end
        end
    end
    for _, bag in ipairs(takers) do
        for slot = 1, Slots(bag) do
            if not Info(bag, slot) and not run.kept[Key(bag, slot)] then return bag, slot, count end
        end
    end
end

---------------------------------------------------------------------------
-- Moving
---------------------------------------------------------------------------
local function Changed() FT.Fire("FT_BANK") end

local function Names(list)
    local parts = {}
    for i = 1, math.min(#list, 5) do
        parts[i] = FT.LinkText(list[i].link, list[i].key, 40) .. (list[i].count > 1 and " x" .. FT.Num(list[i].count) or "")
    end
    if #list > 5 then parts[#parts + 1] = string.format(L["and %d more"], #list - 5) end
    return table.concat(parts, ", ")
end

local function Finish(why)
    local r = run
    if not r then return end
    run = nil
    if r.ticker then r.ticker:Cancel() end
    local room, other = 0, #r.todo + #r.flights
    for _, reason in ipairs(r.left) do if reason == "full" then room = room + 1 else other = other + 1 end end
    if #r.moved > 0 then
        FT.Print(string.format(WAYS[r.way].into and L["Put into the bank: %s."] or L["Taken out of the bank: %s."], Names(B.ByItem(r.moved))))
    end
    if room > 0 then FT.Print(string.format(L[WAYS[r.way].room], room)) end
    if why == "fight" then
        FT.Print(L["In a fight nothing is moved: press the button again after it."])
    elseif other > 0 and why ~= "stopped" then
        FT.Print(string.format(L["Not moved: %d - the bank was closed, or the server didn't let them."], other))
    end
    Changed()
end

-- one thing on its way: "gone" (somebody took it), "wait" (busy), "later" (what is under way may make room for it), "full",
-- "again" (that bag doesn't take it) or "sent"
local function Launch(e)
    local info = Info(e.bag, e.slot)
    if not info or info.itemID ~= e.id or (info.isBound and true or false) ~= e.bound then return "gone" end
    if info.isLocked then return "wait" end
    local count = info.stackCount or 1
    -- a started stack while another of the same is under way: that one will be there to fill
    if count < (select(8, ItemInfo(e.id)) or 1) then
        for _, f in ipairs(run.flights) do if f.e.id == e.id then return "later" end end
    end
    local bag, slot, n = Room(e, count)
    if not bag then return #run.flights > 0 and "later" or "full" end
    if n < count then Bags.SplitContainerItem(e.bag, e.slot, n) else Bags.PickupContainerItem(e.bag, e.slot) end
    if GetCursorInfo() ~= "item" then
        ClearCursor()
        return "wait"
    end
    Bags.PickupContainerItem(bag, slot)
    if GetCursorInfo() then
        ClearCursor()
        e.no[bag] = true
        return "again"
    end
    local key = Key(bag, slot)
    run.kept[key] = true
    table.insert(run.flights, { e = e, count = count, key = key, at = GetTime() })
    return "sent"
end

-- what has arrived, what was refused
local function Land()
    for i = #run.flights, 1, -1 do
        local f = run.flights[i]
        local e, info = f.e, Info(f.e.bag, f.e.slot)
        local there = info and info.itemID == e.id
        local rest = there and (info.stackCount or 1) or 0
        local age = GetTime() - f.at
        if not there or rest < f.count and not info.isLocked then
            table.remove(run.flights, i)
            run.kept[f.key] = nil
            run.moved[#run.moved + 1] = { key = e.key, link = e.link, count = f.count - rest }
            if rest > 0 then table.insert(run.todo, 1, e) else run.done = run.done + 1 end -- (the rest of a stack: another slot)
        elseif not info.isLocked and age >= SETTLED or age >= LATE then
            table.remove(run.flights, i)
            run.kept[f.key] = nil
            e.tries = e.tries + 1
            if e.tries < 2 and age < LATE then run.todo[#run.todo + 1] = e else run.left[#run.left + 1] = "refused" end
        end
    end
end

local function Step()
    if not run then return end
    if not B.Here() then return Finish("closed") end
    if Fighting() then return Finish("fight") end
    local before = run.done + #run.left
    Land()
    -- something of yours on the cursor: not touched, the next look sees
    if not GetCursorInfo() then
        for _ = 1, #run.todo do
            if #run.flights >= AT_ONCE then break end
            local e = table.remove(run.todo, 1)
            local how = Launch(e)
            if how == "gone" then
                run.done = run.done + 1
            elseif how == "full" then
                run.left[#run.left + 1] = "full"
            elseif how ~= "sent" then
                if how == "wait" then e.waits = e.waits + 1 end
                if e.waits < PATIENCE then run.todo[#run.todo + 1] = e else run.left[#run.left + 1] = "busy" end
            end
        end
    end
    if #run.todo == 0 and #run.flights == 0 then return Finish("done") end
    if run.done + #run.left ~= before then Changed() end
end

-- { way, done, all } while it goes on
function B.Busy()
    return run and { way = run.way, done = run.done + #run.left, all = run.all } or nil
end

function B.Start(way)
    if run or not B.On(way) or not B.Here() then return false end
    if Fighting() then
        FT.Print(L["In a fight nothing is moved: press the button again after it."])
        return false
    end
    if GetCursorInfo() then
        FT.Print(L["Put down what you hold first."])
        return false
    end
    local list = B.List(way)
    if #list == 0 then return false end
    for _, e in ipairs(list) do e.no, e.tries, e.waits = {}, 0, 0 end
    run = { way = way, todo = list, flights = {}, kept = {}, moved = {}, left = {}, all = #list, done = 0 }
    run.ticker = C_Timer.NewTicker(TICK, Step)
    Changed()
    Step()
    return true
end

function B.Stop()
    Finish("stopped")
end

FT.On("BANKFRAME_OPENED", function()
    open = true
    Changed()
end)
FT.On("BANKFRAME_CLOSED", function()
    open = false
    Finish("closed")
    Changed()
end)
