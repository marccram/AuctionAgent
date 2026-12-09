local ADDON, AA = ...

-- Marks: tag an item "auction" or "vendor" while questing. State lives in AuctionAgentDB.marks
-- (itemID -> kind). AuctionAgentDB.markSource (itemID -> source) says who set it: "manual"
-- (a click or /aa mark; also kept for a mark the player cleared, so rules leave it alone) or the
-- name of the auto-mark rule ("junk", "margin"). A mark with no source predates auto-marking
-- and counts as manual. The pure helpers at the top are tested outside the game. The second half
-- hooks the bag buttons (modifier-click to cycle the mark), draws a small badge on marked
-- items and adds a tooltip line. All of it is under pcall and uses only hooks, never
-- replaces Blizzard functions.

local C = AA.Compat
local M = {}
AA.Marks = M

local KINDS = { auction = true, vendor = true }
M.LABEL = { auction = "Auction", vendor = "Vendor" }

---------------------------------------------------------------------------
-- Pure helpers
---------------------------------------------------------------------------

function M.Get(db, id)
    return db and db.marks and db.marks[id] or nil
end

-- kind nil clears. Returns true on success, false for an invalid kind or missing input.
function M.Set(db, id, kind)
    if not (db and id) then return false end
    db.marks = db.marks or {}
    if kind == nil then db.marks[id] = nil return true end
    if not KINDS[kind] then return false end
    db.marks[id] = kind
    return true
end

-- nil -> auction -> vendor -> nil. Soulbound items cannot be auctioned: nil -> vendor -> nil.
function M.Cycle(kind, bound)
    if kind == nil then return bound and "vendor" or "auction" end
    if kind == "auction" and not bound then return "vendor" end
    return nil
end

-- Slash-command word -> "auction" | "vendor" | "clear" | nil
function M.ParseKind(word)
    word = (word or ""):lower()
    if word == "auction" or word == "ah" or word == "a" then return "auction" end
    if word == "vendor" or word == "v" or word == "sell" then return "vendor" end
    if word == "clear" or word == "none" or word == "off" or word == "unmark" then return "clear" end
    return nil
end

-- spec like "alt", "ctrl", "alt+ctrl". A plain click (no modifier in the spec) never matches,
-- so a bad setting can never turn every bag click into a mark.
function M.ModifierMatches(spec, alt, ctrl, shift)
    local want = {}
    for tok in tostring(spec or ""):lower():gmatch("%a+") do want[tok] = true end
    if not (want.alt or want.ctrl or want.shift) then return false end
    return (want.alt or false) == (alt and true or false)
        and (want.ctrl or false) == (ctrl and true or false)
        and (want.shift or false) == (shift and true or false)
end

function M.NormalizeButton(s)
    if tostring(s or ""):lower():find("right", 1, true) then return "RightButton" end
    return "LeftButton"
end

-- Removes marks (and their sources) for items that are not in `present` (a set of itemIDs).
-- Returns how many marks were removed.
function M.Prune(db, present)
    local n = 0
    if not db then return 0 end
    for id in pairs(db.marks or {}) do
        if not present[id] then db.marks[id] = nil; n = n + 1 end
    end
    for id in pairs(db.markSource or {}) do
        if not present[id] then db.markSource[id] = nil end
    end
    return n
end

---------------------------------------------------------------------------
-- Auto-mark rules
---------------------------------------------------------------------------

M.RULE_LABEL = { junk = "junk", margin = "worth auctioning" }

function M.Source(db, id)
    local src = db and db.markSource and db.markSource[id]
    if src then return src end
    if M.Get(db, id) then return "manual" end   -- marked before auto-marking existed
    return nil
end

function M.IsAuto(db, id)
    local src = M.Source(db, id)
    return src ~= nil and src ~= "manual"
end

-- The marks the player set (an auto mark is not "you already decided", so it must not silence
-- an alert). Returns a new itemID -> kind table.
function M.ManualMarks(db)
    local out = {}
    for id, kind in pairs(db and db.marks or {}) do
        if M.Source(db, id) == "manual" then out[id] = kind end
    end
    return out
end

-- A mark set by the player (click, slash command). kind nil = cleared, and stays cleared.
function M.SetManual(db, id, kind)
    if not M.Set(db, id, kind) then return false end
    db.markSource = db.markSource or {}
    db.markSource[id] = "manual"
    return true
end

-- Which mark the rules want for one item. it: { quality, bound (any stack), noValue, count,
-- vendor (per unit, nil = not loaded yet), rec ("auction" | "vendor" | nil, from
-- Prices.Evaluate) }. s: settings. Returns kind, rule; nil = no mark; false = cannot tell yet
-- (vendor price still loading), so leave whatever is there.
--   margin: worth auctioning by the usual thresholds -> auction (never for soulbound items)
--   junk:   grey with a vendor price -> vendor, unless the AH says it is worth auctioning
--           (some greys sell for transmog), and within the optional value cap per stack
function M.AutoKind(it, s)
    if not s then return nil end
    if it.tool then return nil end   -- a fishing pole or profession tool is kept, not sold
    if s.autoMarkMargin and not it.bound and it.rec == "auction" then
        return "auction", "margin"
    end
    if s.autoMarkJunk and it.quality == 0 and not it.noValue and it.rec ~= "auction" then
        if it.vendor == nil then return false end
        local cap = s.autoMarkVendorMax or 0
        if it.vendor > 0 and (cap <= 0 or it.vendor * (it.count or 1) <= cap) then
            return "vendor", "junk"
        end
    end
    return nil
end

-- Tools players carry to use: never auto-marked. Classic item IDs (WoW Forever is built on
-- Classic), plus anything the client classes as a fishing pole or profession equipment.
M.TOOL_IDS = {
    [2901] = true,   -- Mining Pick
    [5956] = true,   -- Blacksmith Hammer
    [7005] = true,   -- Skinning Knife
    [6219] = true,   -- Arclight Spanner
    [10498] = true,  -- Gyromatic Micro-Adjustor
    [6218] = true, [6339] = true, [11130] = true, [11145] = true, [16207] = true,   -- Runed enchanting rods
    [9149] = true,   -- Philosopher's Stone
    [4471] = true,   -- Flint and Tinder
}
local CLASS_WEAPON, SUBCLASS_FISHING_POLE, CLASS_PROFESSION = 2, 20, 19

function M.IsTool(itemID, classID, subclassID)
    if M.TOOL_IDS[itemID] then return true end
    if classID == CLASS_WEAPON and subclassID == SUBCLASS_FISHING_POLE then return true end
    return classID == CLASS_PROFESSION
end

-- items: array of rule inputs as for AutoKind, plus itemID (one per item, stacks merged).
-- Applies the rules to items the player has not marked by hand: sets the wanted mark, or
-- removes an auto mark that no longer applies. Ignored items are left alone.
-- newOnly (optional set of itemIDs): only these items may get a NEW Auction auto mark. In game
-- this is what was looted or bought this session, so things the player already carries (gear
-- kept on purpose) are never put up for auction behind their back. Greys already in the bags
-- still get the junk mark. Items that already carry an auto mark are always re-checked.
-- Returns the number of items whose mark changed.
function M.ApplyRules(db, items, s, ignore, newOnly)
    if not db then return 0 end
    db.markSource = db.markSource or {}
    local changed = 0
    for _, it in ipairs(items) do
        local id = it.itemID
        local src = M.Source(db, id)
        if src ~= "manual" and not (ignore and ignore[id]) then
            local kind, rule = M.AutoKind(it, s)
            if kind == "auction" and src == nil and newOnly and not newOnly[id] then
                kind = false   -- carried before this session: leave it unmarked
            end
            if kind then
                if M.Get(db, id) ~= kind or src ~= rule then
                    M.Set(db, id, kind); db.markSource[id] = rule
                    changed = changed + 1
                end
            elseif kind == nil and src then   -- an auto mark that no longer applies
                M.Set(db, id, nil); db.markSource[id] = nil
                changed = changed + 1
            end
        end
    end
    return changed
end

-- Bags.Enumerate() output -> one rule input per itemID (counts summed, bound if any stack is).
-- vendorOf(itemID, link) -> copper or nil; recOf(itemID, vendor, count) -> rec or nil;
-- isTool(itemID) -> true for tools (optional).
function M.RuleInputs(entries, vendorOf, recOf, isTool)
    local byID, list = {}, {}
    for _, e in ipairs(entries) do
        local it = byID[e.itemID]
        if not it then
            it = { itemID = e.itemID, link = e.link, quality = e.quality, count = 0,
                   bound = false, noValue = e.noValue }
            byID[e.itemID] = it
            list[#list + 1] = it
        end
        it.count = it.count + (e.count or 1)
        it.bound = it.bound or e.bound
    end
    for _, it in ipairs(list) do
        it.vendor = vendorOf(it.itemID, it.link)
        it.tool = isTool and isTool(it.itemID) or nil
        if recOf and not it.bound then it.rec = recOf(it.itemID, it.vendor, it.count) end
    end
    return list
end

function M.Counts(db)
    local c = { auction = 0, vendor = 0 }
    for _, kind in pairs(db and db.marks or {}) do
        if c[kind] then c[kind] = c[kind] + 1 end
    end
    return c
end

-- entries: Bags.Enumerate() output. marks: itemID -> kind. vendorOf(itemID, link) -> copper or nil.
-- Returns plan (array of {bag, slot, itemID, count, vendor, value, link, name}), total value,
-- and how many marked stacks were skipped because the vendor price is not loaded yet.
-- Locked stacks and items without a vendor value are never planned.
function M.VendorPlan(entries, marks, vendorOf)
    local plan, total, unknown = {}, 0, 0
    for _, e in ipairs(entries) do
        if marks[e.itemID] == "vendor" and not e.locked and not e.noValue then
            local v = vendorOf(e.itemID, e.link)
            if v == nil then
                unknown = unknown + 1
            elseif v > 0 then
                local value = v * e.count
                plan[#plan + 1] = { bag = e.bag, slot = e.slot, itemID = e.itemID, count = e.count,
                    vendor = v, value = value, link = e.link, name = e.name }
                total = total + value
            end
        end
    end
    return plan, total, unknown
end

---------------------------------------------------------------------------
-- Slash command: /aa mark auction|vendor|clear [itemlink|id]   (no item = the one in the tooltip)
---------------------------------------------------------------------------

local function resolveItem(arg)
    local id = tonumber(arg) or tonumber((arg or ""):match("item:(%d+)"))
    local link = (arg or ""):match("(|c.-|h|r)")
    if id then return id, link end
    if (arg or "") == "" and GameTooltip and GameTooltip:IsShown() then
        local ok, _, l = pcall(GameTooltip.GetItem, GameTooltip)
        if ok and l then return tonumber(l:match("item:(%d+)")), l end
    end
end

local function label(id, link) return link or ("item " .. id) end

function M.Command(rest)
    local word, arg = (rest or ""):match("^(%S*)%s*(.-)$")
    local kind = M.ParseKind(word)
    if not kind then
        AA.Print("Usage: /aa mark auction|vendor|clear [item link or id]  (no item: the one under your mouse)")
        AA.Print("In bags: " .. (AA.settings.markModifier or "alt") .. "+click cycles the mark: Auction, Vendor, none.")
        return
    end
    local id, link = resolveItem(arg)
    if not id then
        AA.Print("No item given. Shift-click an item link into the command, or point at an item first.")
        return
    end
    if kind == "auction" then
        for _, e in ipairs(AA.Bags.Enumerate()) do
            if e.itemID == id and e.bound then
                AA.Print(label(id, link) .. " is soulbound and cannot be auctioned; marking it for Vendor instead.")
                kind = "vendor"
                break
            end
        end
    end
    M.SetManual(AA.db, id, kind ~= "clear" and kind or nil)
    AA.Print(("%s: %s"):format(label(id, link), kind == "clear" and "mark cleared" or ("marked for " .. M.LABEL[kind])))
    AA.Fire("MARKS_CHANGED")
end

function M.List()
    local counts = M.Counts(AA.db)
    local ids = {}
    for id in pairs(AA.db.marks) do ids[#ids + 1] = id end
    table.sort(ids)
    AA.Print(("%d marked for Auction, %d marked for Vendor."):format(counts.auction, counts.vendor))
    for _, id in ipairs(ids) do
        local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or ("item " .. id)
        local src = M.Source(AA.db, id)
        AA.Print(("  %s: %s%s"):format(name, M.LABEL[AA.db.marks[id]] or "?",
            src ~= "manual" and (" (auto: " .. (M.RULE_LABEL[src] or src) .. ")") or ""))
    end
    if AA.Merchant then
        local plan, total, unknown = AA.Merchant.Plan()
        AA.Print(("Sellable at a vendor right now: %d stack(s) worth %s%s."):format(#plan,
            AA.Prices.FormatMoney(total), unknown > 0 and (", " .. unknown .. " still loading") or ""))
    end
    if not AA.settings.rememberMarks then
        AA.Print("Marks clear when the item leaves your bags (/aa set rememberMarks true to keep them).")
    end
end

function M.ClearAll()
    wipe(AA.db.marks)
    if AA.db.markSource then wipe(AA.db.markSource) end   -- auto-mark rules apply again
    AA.Print("All marks cleared.")
    AA.Fire("MARKS_CHANGED")
end

if not CreateFrame then return end

---------------------------------------------------------------------------
-- Bag buttons: click handler and badge
---------------------------------------------------------------------------

local overlays = setmetatable({}, { __mode = "k" })
local hooked = setmetatable({}, { __mode = "k" })

local function buttonItem(btn)
    local ok, id, link, bound = pcall(function()
        local bag = btn.GetBagID and btn:GetBagID() or btn:GetParent():GetID()
        local info = C_Container.GetContainerItemInfo(bag, btn:GetID())
        if type(info) ~= "table" then return nil end
        return C.SafeNumber(info.itemID), C.SafeString(info.hyperlink), info.isBound == true
    end)
    if ok then return id, link, bound end
end

local borders = setmetatable({}, { __mode = "k" })

-- Thin gold border on bag slots the alerts flagged as worth auctioning.
local function setBorder(btn, on)
    local b = borders[btn]
    if not on then
        if b then for _, t in ipairs(b) do t:Hide() end end
        return
    end
    if not b then
        b = {}
        for i = 1, 4 do
            b[i] = btn:CreateTexture(nil, "OVERLAY", nil, 6)
            b[i]:SetColorTexture(1, 0.82, 0, 0.95)
        end
        b[1]:SetPoint("TOPLEFT"); b[1]:SetPoint("TOPRIGHT"); b[1]:SetHeight(2)
        b[2]:SetPoint("BOTTOMLEFT"); b[2]:SetPoint("BOTTOMRIGHT"); b[2]:SetHeight(2)
        b[3]:SetPoint("TOPLEFT"); b[3]:SetPoint("BOTTOMLEFT"); b[3]:SetWidth(2)
        b[4]:SetPoint("TOPRIGHT"); b[4]:SetPoint("BOTTOMRIGHT"); b[4]:SetWidth(2)
        borders[btn] = b
    end
    for _, t in ipairs(b) do t:Show() end
end

local function refreshButton(btn)
    local id, _, bound = buttonItem(btn)
    local flagged = id and AA.settings and AA.settings.alertBagBorder
        and AA.Alerts and AA.Alerts.IsFlagged(id)
    pcall(setBorder, btn, flagged and true or false)
    local mark = id and M.Get(AA.db, id)
    if mark == "auction" and bound then   -- e.g. marked before it became soulbound
        mark = "vendor"
        M.Set(AA.db, id, mark)
    end
    local o = overlays[btn]
    if not mark then
        if o then o:Hide() end
        return
    end
    if not o then
        o = btn:CreateFontString(nil, "OVERLAY")
        o:SetDrawLayer("OVERLAY", 7)
        o:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
        o:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
        overlays[btn] = o
    end
    -- Auto marks get an asterisk. (Dimming them was unreadable on grey item icons.)
    local star = M.IsAuto(AA.db, id) and "*" or ""
    if mark == "auction" then
        o:SetText("AH" .. star); o:SetTextColor(1, 0.82, 0)
    else
        o:SetText("V" .. star); o:SetTextColor(0.3, 1, 0.3)
    end
    o:Show()
end

local function onClick(btn, button)
    local s = AA.settings
    if not s or button ~= M.NormalizeButton(s.markButton) then return end
    if not M.ModifierMatches(s.markModifier, IsAltKeyDown(), IsControlKeyDown(), IsShiftKeyDown()) then return end
    local id, _, bound = buttonItem(btn)
    if not id then return end
    -- A plain left click would have picked the item up; put it straight back.
    if button == "LeftButton" and GetCursorInfo and GetCursorInfo() == "item" then ClearCursor() end
    -- A click always makes the mark yours: auto-mark rules leave it alone from now on.
    M.SetManual(AA.db, id, M.Cycle(M.Get(AA.db, id), bound))   -- the badge is the feedback; no chat output
    AA.Fire("MARKS_CHANGED")
end

local function hookButton(btn)
    if hooked[btn] then return end
    hooked[btn] = true
    pcall(btn.HookScript, btn, "PostClick", onClick)
end

local function bagFrames()
    local list = { _G.ContainerFrameCombinedBags }
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do list[#list + 1] = _G["ContainerFrame" .. i] end
    return list
end

local function refreshFrame(frame)
    if not (frame and frame.EnumerateValidItems) then return end
    for _, btn in frame:EnumerateValidItems() do
        hookButton(btn)
        refreshButton(btn)
    end
end

function M.RefreshAll()
    for _, frame in ipairs(bagFrames()) do pcall(refreshFrame, frame) end
end

local function setupHooks()
    for _, frame in ipairs(bagFrames()) do
        if frame.UpdateItems then
            pcall(hooksecurefunc, frame, "UpdateItems", function(self) pcall(refreshFrame, self) end)
        end
        pcall(frame.HookScript, frame, "OnShow", function(self) pcall(refreshFrame, self) end)
    end
end

local function later() C_Timer.After(0.05, M.RefreshAll) end
AA.Register("MARKS_CHANGED", later)
AA.Register("ALERTS_CHANGED", later)

---------------------------------------------------------------------------
-- Drop marks for items that left the bags (unless rememberMarks)
---------------------------------------------------------------------------

M.pruneReady = false   -- becomes true shortly after login, once bags are surely loaded

AA.Register("BAGS_CHANGED", function()
    later()
    if M.pruneReady and AA.settings and not AA.settings.rememberMarks then
        local present, any = {}, false
        for _, e in ipairs(AA.Bags.Enumerate()) do present[e.itemID] = true; any = true end
        if any and M.Prune(AA.db, present) > 0 then AA.Fire("MARKS_CHANGED") end
    end
end)

---------------------------------------------------------------------------
-- Auto-mark rules: run (debounced) when bags change, prices or vendor info arrive, or a
-- rule setting changes
---------------------------------------------------------------------------

local function anyAuto(db)
    for _, src in pairs(db.markSource or {}) do
        if src ~= "manual" then return true end
    end
    return false
end

-- Items that arrived in the bags this session (looted, bought, mailed...): the only ones
-- the rules may newly mark. The first bag event after login is a baseline, so what you log
-- in with is never in here.
M.gained = {}
AA.Register("ITEMS_GAINED", function(gained)
    for _, g in ipairs(gained or {}) do M.gained[g.itemID] = true end
end)

local function isToolItem(id)
    local ok, _, _, _, _, _, classID, subclassID = C.Call("C_Item.GetItemInfoInstant", id)
    if not ok then return M.TOOL_IDS[id] or false end
    return M.IsTool(id, C.SafeNumber(classID), C.SafeNumber(subclassID))
end

function M.RunRules()
    local db, s = AA.db, AA.settings
    if not (db and s) then return 0 end
    -- With every rule off there is nothing to do, except removing auto marks left behind.
    if not (s.autoMarkJunk or s.autoMarkMargin) and not anyAuto(db) then return 0 end
    local P, rk, now = AA.Prices, AA.RealmKey(), time()
    local items = M.RuleInputs(AA.Bags.Enumerate(),
        function(id, link) return AA.Bags.VendorPrice(id, link) end,
        function(id, vendor, count)
            local eval = P.Evaluate(P.Get(db, rk, id), vendor, count, now, s)
            -- Worth more disenchanted: neither an AH nor a junk mark (RuleInputs only asks for
            -- items that are not soulbound).
            local de = AA.Disenchant and AA.Disenchant.ForItem(id, eval, false)
            if de and de.beats then return "disenchant" end
            return eval.rec
        end,
        isToolItem)
    local changed = M.ApplyRules(db, items, s, db.ignore, M.gained)
    if changed > 0 then AA.Fire("MARKS_CHANGED") end
    return changed
end

local rulesQueued = false
local function queueRules()
    if rulesQueued then return end
    rulesQueued = true
    C_Timer.After(0.5, function()
        rulesQueued = false
        local ok, err = pcall(M.RunRules)
        if not ok and AA.settings and AA.settings.debug then AA.Print("Auto-mark error: " .. tostring(err)) end
    end)
end

local RULE_SETTINGS = { autoMarkJunk = true, autoMarkMargin = true, autoMarkVendorMax = true,
    marginThreshold = true, minProfitCopper = true, depositWeight = true, duration = true,
    ignore = true, reset = true }

AA.Register("BAGS_CHANGED", queueRules)
AA.Register("SCAN_DONE", queueRules)
AA.Register("ITEM_INFO_LOADED", queueRules)
AA.Register("SETTINGS_CHANGED", function(key) if RULE_SETTINGS[key] then queueRules() end end)

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function()
    pcall(setupHooks)
    C_Timer.After(15, function() M.pruneReady = true end)
end)

---------------------------------------------------------------------------
-- Tooltip line for marked items
---------------------------------------------------------------------------

if TooltipDataProcessor and Enum and Enum.TooltipDataType then
    pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, function(tt, data)
        pcall(function()
            if tt ~= GameTooltip or not AA.db then return end
            local id = data and C.SafeNumber(data.id)
            local mark = id and M.Get(AA.db, id)
            if mark then
                local src = M.Source(AA.db, id)
                local why = src ~= "manual" and (" (auto: " .. (M.RULE_LABEL[src] or src) .. ")") or ""
                tt:AddLine("AuctionAgent: marked for " .. M.LABEL[mark] .. why, 1, 0.82, 0)
            end
        end)
    end)
end
