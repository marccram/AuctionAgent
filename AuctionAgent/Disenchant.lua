local ADDON, AA = ...

-- Disenchant value: what an item is expected to yield in enchanting materials, priced from
-- the AH, compared with auctioning and vendoring it. The top half is pure (tested outside the
-- game); the in-game half reads item info and whether this character can disenchant.
--
-- The yield table is the Classic Era one (WoW Forever is built on Classic, level 60). It is
-- an ESTIMATE: Forever adds new items and may have changed yields. `/aa de <item>` shows what
-- the addon looked up for an item, so the table can be checked against real disenchants.

local P = AA.Prices
local D = {}
AA.Disenchant = D

local floor = math.floor

---------------------------------------------------------------------------
-- Materials
---------------------------------------------------------------------------

D.MAT = {
    strangeDust = 10940, soulDust = 11083, visionDust = 11137, dreamDust = 11176, illusionDust = 16204,
    lesserMagic = 10938, greaterMagic = 10939, lesserAstral = 10998, greaterAstral = 11082,
    lesserMystic = 11134, greaterMystic = 11135, lesserNether = 11174, greaterNether = 11175,
    lesserEternal = 16202, greaterEternal = 16203,
    smallGlimmering = 10978, largeGlimmering = 11084, smallGlowing = 11138, largeGlowing = 11139,
    smallRadiant = 11177, largeRadiant = 11178, smallBrilliant = 14343, largeBrilliant = 14344,
    nexus = 20725,
}
local M = D.MAT

---------------------------------------------------------------------------
-- Yield table: quality -> list of { lo, hi (item level), yields }
-- yield = { itemID, chance (0-1), min, max }. Uncommon rows are for ARMOR; weapons swap the
-- dust and essence chances (see D.Yield).
---------------------------------------------------------------------------

local function y(id, chance, lo, hi) return { id, chance, lo, hi or lo } end

D.TABLE = {
    [2] = {   -- uncommon (green), armor
        { 5, 15,  { y(M.strangeDust, 0.80, 1, 2), y(M.lesserMagic, 0.20, 1, 2) } },
        { 16, 20, { y(M.strangeDust, 0.75, 2, 3), y(M.greaterMagic, 0.20, 1, 2), y(M.smallGlimmering, 0.05, 1) } },
        { 21, 25, { y(M.strangeDust, 0.75, 4, 6), y(M.lesserAstral, 0.15, 1, 2), y(M.smallGlimmering, 0.10, 1) } },
        { 26, 30, { y(M.soulDust, 0.75, 1, 2), y(M.greaterAstral, 0.20, 1, 2), y(M.largeGlimmering, 0.05, 1) } },
        { 31, 35, { y(M.soulDust, 0.75, 2, 5), y(M.lesserMystic, 0.20, 1, 2), y(M.smallGlowing, 0.05, 1) } },
        { 36, 40, { y(M.visionDust, 0.75, 1, 2), y(M.greaterMystic, 0.20, 1, 2), y(M.largeGlowing, 0.05, 1) } },
        { 41, 45, { y(M.visionDust, 0.75, 2, 5), y(M.lesserNether, 0.20, 1, 2), y(M.smallRadiant, 0.05, 1) } },
        { 46, 50, { y(M.dreamDust, 0.75, 1, 2), y(M.greaterNether, 0.20, 1, 2), y(M.largeRadiant, 0.05, 1) } },
        { 51, 55, { y(M.dreamDust, 0.75, 2, 5), y(M.lesserEternal, 0.20, 1, 2), y(M.smallBrilliant, 0.05, 1) } },
        { 56, 60, { y(M.illusionDust, 0.75, 1, 2), y(M.greaterEternal, 0.20, 1, 2), y(M.largeBrilliant, 0.05, 1) } },
        { 61, 65, { y(M.illusionDust, 0.75, 2, 5), y(M.greaterEternal, 0.20, 2, 3), y(M.largeBrilliant, 0.05, 1) } },
    },
    [3] = {   -- rare (blue)
        { 11, 25, { y(M.smallGlimmering, 1, 1) } },
        { 26, 30, { y(M.largeGlimmering, 1, 1) } },
        { 31, 35, { y(M.smallGlowing, 1, 1) } },
        { 36, 40, { y(M.largeGlowing, 1, 1) } },
        { 41, 45, { y(M.smallRadiant, 1, 1) } },
        { 46, 50, { y(M.largeRadiant, 1, 1) } },
        { 51, 55, { y(M.smallBrilliant, 1, 1) } },
        { 56, 65, { y(M.largeBrilliant, 0.995, 1), y(M.nexus, 0.005, 1) } },
    },
    [4] = {   -- epic (purple)
        { 40, 45, { y(M.smallRadiant, 1, 2, 4) } },
        { 46, 50, { y(M.largeRadiant, 1, 2, 4) } },
        { 51, 55, { y(M.smallBrilliant, 1, 2, 4) } },
        { 56, 60, { y(M.nexus, 1, 1) } },
        { 61, 80, { y(M.nexus, 1, 1, 2) } },
    },
}

D.CLASS_WEAPON, D.CLASS_ARMOR = 2, 4

-- Expected yields for an item, or nil if it cannot be disenchanted (or is outside the table).
-- Returns an array of { itemID, chance, min, max } (a fresh copy; safe to change).
function D.Yield(quality, classID, ilvl)
    if classID ~= D.CLASS_WEAPON and classID ~= D.CLASS_ARMOR then return nil end
    local rows = D.TABLE[quality]
    if not rows or not P.IsNum(ilvl) then return nil end
    for _, row in ipairs(rows) do
        if ilvl >= row[1] and ilvl <= row[2] then
            local out = {}
            for i, e in ipairs(row[3]) do out[i] = { e[1], e[2], e[3], e[4] } end
            -- Uncommon weapons: dust and essence chances are swapped (mostly essence).
            if quality == 2 and classID == D.CLASS_WEAPON and #out >= 2 then
                out[1][2], out[2][2] = out[2][2], out[1][2]
            end
            return out
        end
    end
    return nil
end

-- Every material any yield could produce (for scanning their prices).
function D.AllMats()
    local seen, out = {}, {}
    for _, rows in pairs(D.TABLE) do
        for _, row in ipairs(rows) do
            for _, e in ipairs(row[3]) do
                if not seen[e[1]] then seen[e[1]] = true; out[#out + 1] = e[1] end
            end
        end
    end
    table.sort(out)
    return out
end

---------------------------------------------------------------------------
-- Value
---------------------------------------------------------------------------

-- Expected copper from disenchanting one item and selling the materials on the AH (after the
-- AH cut). priceOf(itemID) -> market value per unit or nil.
-- Returns value, missing (number of materials without a price), or nil when the most likely
-- material has no price (the estimate would mean nothing). Unpriced minor materials count as 0.
function D.Value(yields, priceOf, s)
    if type(yields) ~= "table" or #yields == 0 then return nil end
    local main = yields[1]
    for _, e in ipairs(yields) do if e[2] > main[2] then main = e end end
    local total, missing = 0, 0
    for _, e in ipairs(yields) do
        local price = priceOf(e[1])
        if P.IsNum(price) and price > 0 then
            total = total + e[2] * (e[3] + e[4]) / 2 * P.AhNet(price, s)
        elseif e == main then
            return nil
        else
            missing = missing + 1
        end
    end
    return floor(total), missing
end

-- Compares disenchanting with the other choices for ONE item.
--   deValue: from D.Value. vendor: vendor price per unit (or nil).
--   ahNet: what auctioning earns per unit after cut and deposit (nil if no AH data or bound).
-- Returns true when disenchanting beats the best other choice by at least minProfitCopper,
-- plus that margin in copper.
function D.Beats(deValue, vendor, ahNet, s)
    if not P.IsNum(deValue) or deValue <= 0 then return false end
    local best = P.IsNum(vendor) and vendor or 0
    if P.IsNum(ahNet) and ahNet > best then best = ahNet end
    local gain = deValue - best
    local need = (s and s.minProfitCopper) or P.DEFAULTS.minProfitCopper
    return gain >= need, gain
end

-- Everything the UIs need. info: { quality, classID, ilvl }. eval: Prices.Evaluate result for
-- one unit (or nil). bound: soulbound (so it cannot be auctioned).
-- Returns nil when the item cannot be disenchanted or its materials have no prices, else
-- { value, missing, beats, gain }.
function D.Evaluate(info, eval, bound, priceOf, s)
    if not info then return nil end
    local yields = D.Yield(info.quality, info.classID, info.ilvl)
    if not yields then return nil end
    local value, missing = D.Value(yields, priceOf, s)
    if not value then return nil end
    local ahNet
    if not bound and eval and eval.state == "ok" and P.IsNum(eval.profit) then
        ahNet = eval.profit + (P.IsNum(eval.vendor) and eval.vendor or 0)   -- profit is net of vendor
    end
    local beats, gain = D.Beats(value, eval and eval.vendor, ahNet, s)
    return { value = value, missing = missing, beats = beats, gain = gain }
end

-- deMode setting: "known" (only if this character can disenchant), "always", "off".
function D.Enabled(mode, canDisenchant)
    if mode == "off" then return false end
    if mode == "always" then return true end
    return canDisenchant and true or false
end

if not CreateFrame then return end

---------------------------------------------------------------------------
-- In game
---------------------------------------------------------------------------

local C = AA.Compat
D.SPELL = 13262   -- Disenchant

function D.CanDisenchant()
    local ok, known = C.Call("IsPlayerSpell", D.SPELL)
    if ok and known then return true end
    ok, known = C.Call("C_SpellBook.IsSpellKnown", D.SPELL)
    if ok and known then return true end
    ok, known = C.Call("IsSpellKnown", D.SPELL)
    return ok and known and true or false
end

function D.Active()
    local s = AA.settings
    return s ~= nil and D.Enabled(s.deMode, D.CanDisenchant())
end

-- { quality, classID, ilvl } from item info, or nil while the item is not cached.
function D.Info(item)
    local ok, _, _, quality, ilvl, _, _, _, _, _, _, _, classID =
        pcall(function() return C_Item.GetItemInfo(item) end)
    if not ok then return nil end
    quality, ilvl, classID = C.SafeNumber(quality), C.SafeNumber(ilvl), C.SafeNumber(classID)
    if not (quality and ilvl and classID) then return nil end
    return { quality = quality, classID = classID, ilvl = ilvl }
end

local function matPrice(id)
    local e = P.Get(AA.db, AA.RealmKey(), id)
    return e and e.market or nil
end
D.MatPrice = matPrice

-- D.Evaluate for an item in game (nil when off, not disenchantable, or no material prices).
function D.ForItem(item, eval, bound)
    if not D.Active() then return nil end
    return D.Evaluate(D.Info(item), eval, bound, matPrice, AA.settings)
end

-- Materials whose price is missing or older than staleSeconds, for the bag scan to look up.
-- Only when disenchanting is active and the bags hold something it applies to.
function D.MatsToScan()
    if not D.Active() then return {} end
    local any = false
    for _, e in ipairs(AA.Bags.Enumerate()) do
        local info = D.Info(e.link or e.itemID)
        if info and D.Yield(info.quality, info.classID, info.ilvl) then any = true break end
    end
    if not any then return {} end
    local out, now = {}, time()
    for _, id in ipairs(D.AllMats()) do
        local entry = P.Get(AA.db, AA.RealmKey(), id)
        if not entry or P.IsStale(entry.t, now, AA.settings) then out[#out + 1] = id end
    end
    return out
end

-- /aa de [item]: what the addon thinks an item disenchants into (for checking the table).
function D.Command(arg)
    local id = tonumber(arg) or tonumber((arg or ""):match("item:(%d+)"))
    local link = (arg or ""):match("(|c.-|h|r)")
    if not id and GameTooltip and GameTooltip:IsShown() then
        local ok, _, l = pcall(GameTooltip.GetItem, GameTooltip)
        if ok and l then link = l; id = tonumber(l:match("item:(%d+)")) end
    end
    if not id then AA.Print("Usage: /aa de <item link or id>  (no item: the one under your mouse)") return end
    local s = AA.settings
    AA.Print(("Disenchanting: %s (setting %s, this character %s)."):format(
        D.Active() and "on" or "off", tostring(s.deMode), D.CanDisenchant() and "can disenchant" or "cannot disenchant"))
    local info = D.Info(link or id)
    if not info then AA.Print("Item info not loaded yet; try again in a moment.") return end
    AA.Print(("%s: quality %d, class %d, item level %d."):format(link or ("item " .. id), info.quality, info.classID, info.ilvl))
    local yields = D.Yield(info.quality, info.classID, info.ilvl)
    if not yields then AA.Print("Not in the disenchant table (wrong type, quality or item level).") return end
    for _, e in ipairs(yields) do
        local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(e[1])) or ("item " .. e[1])
        local price = matPrice(e[1])
        AA.Print(("  %d%%  %s x%s  (%s)"):format(floor(e[2] * 1000 + 0.5) / 10, name,
            e[3] == e[4] and tostring(e[3]) or (e[3] .. "-" .. e[4]),
            price and (P.FormatMoney(price) .. " ea") or "no price yet"))
    end
    local value, missing = D.Value(yields, matPrice, s)
    if value then
        AA.Print(("Estimated value: %s%s."):format(P.FormatMoney(value),
            missing > 0 and (" (" .. missing .. " material(s) without a price counted as 0)") or ""))
    else
        AA.Print("No estimate: the main material has no AH price yet. Scan at the Auction House.")
    end
end
