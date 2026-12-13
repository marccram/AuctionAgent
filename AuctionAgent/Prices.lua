local ADDON, AA = ...

-- Pure Lua: no WoW API calls in this file, so it can be unit tested outside the game
-- (see tests/). All money values are copper. Per-unit unless a name says otherwise.

local P = {}
AA.Prices = P

P.DEFAULTS = {
    ahCut = 0.05,             -- verify against the live client (deposit rules also apply)
    marginThreshold = 0.50,   -- 0.50 = 50%
    minProfitCopper = 1000,   -- 10 silver
    strategy = "match",       -- "undercut" | "match" | "percent"
    undercutMode = "larger",  -- "copper" | "percent" | "larger"
    undercutCopper = 1,
    undercutPercent = 1,      -- percent of the base price
    percentOfMarket = 95,     -- used by the "percent" strategy
    minListingPrice = 1,
    vendorFloorMult = 1.05,
    duration = 8,             -- listing duration in hours (2/8/24 on this client)
    -- Deposit = max(minDeposit, floor(vendor * qty * depositRate * hours / 24)), per LISTING.
    -- Measured on the live client 2026-11-25 (after the Nov 2026 hotfix), 10 items, all three
    -- durations: 2h / 8h / 24h = exactly 5% / 20% / 60% of total vendor value, rounded down,
    -- minimum 1c per listing (was 1s before the hotfix).
    -- Deposit is refunded when the auction sells and lost if it expires, so depositWeight
    -- is how much of it counts as a cost: 1 = all (conservative), 0 = ignore it.
    -- While the AH is open the real deposit is read from the server and the rates/minimum are
    -- re-learned from it (P.LearnDeposit), so a later Blizzard change is picked up too.
    depositRate = 0.6,        -- fraction of vendor value per 24 hours
    minDeposit = 1,           -- copper floor per listing
    depositWeight = 1.0,
    postMaxAge = 3600,        -- refuse to post on price data older than this (seconds); 0 = off
    outlierFraction = 0.15,   -- market value = median of the lowest 15% of listings
    outlierMax = 10,
    staleSeconds = 86400,     -- dim data older than this
    maxAgeDays = 14,          -- prune data older than this
    -- Price trend: a time-weighted moving average of each item's market value, updated on
    -- every scan, so tooltips and the Sell Panel can say "up 22% vs the 7-day average".
    showTrend = true,
    trendThreshold = 0.05,    -- show an arrow only when the price moved at least this much
    trendDays = 7,            -- time constant of the average, in days
    trendMinSamples = 3,      -- no arrow until the average has this many readings...
    trendMinSpan = 86400,     -- ...covering at least this many seconds
    -- A reading this many times above or below the average is held out of it (a scan bug, a
    -- troll listing or a one-off flood must not wreck a week of history). If prices stay that
    -- far out for trendOutlierConfirm seconds, the move is real and the average restarts there.
    trendOutlierRatio = 4,
    trendOutlierConfirm = 86400,
}

local floor, ceil, max = math.floor, math.ceil, math.max

local function opt(s, key)
    if s and s[key] ~= nil then return s[key] end
    return P.DEFAULTS[key]
end

local function isNum(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end
P.IsNum = isNum

---------------------------------------------------------------------------
-- Market value (swap this function to change the algorithm)
---------------------------------------------------------------------------

-- prices: array of per-unit buyout prices, one entry per unit-weighted listing.
-- Lowest ~15% of listings (min 1, max 10), take the median. Fewer than 3 listings
-- falls back to the lowest. Returns copper (integer) or nil.
function P.MarketValue(prices, s)
    if type(prices) ~= "table" then return nil end
    local list = {}
    for _, p in ipairs(prices) do
        if isNum(p) and p > 0 then list[#list + 1] = p end
    end
    local n = #list
    if n == 0 then return nil end
    table.sort(list)
    if n < 3 then return floor(list[1]) end

    local k = ceil(n * opt(s, "outlierFraction"))
    if k < 1 then k = 1 end
    if k > opt(s, "outlierMax") then k = opt(s, "outlierMax") end
    if k > n then k = n end

    if k % 2 == 1 then
        return floor(list[(k + 1) / 2])
    end
    return floor((list[k / 2] + list[k / 2 + 1]) / 2)
end

-- Streaming, unit-weighted version of MarketValue for scans. Add(unitPrice, quantity)
-- once per auction row; only the lowest `outlierMax` units are kept, so folding in a
-- 96k-row bulk scan stays cheap. Equivalent to MarketValue over the expanded unit list.
local Acc = {}
Acc.__index = Acc

function P.NewAccumulator(s)
    return setmetatable({ s = s, cap = opt(s, "outlierMax"), low = {}, units = 0, rows = 0 }, Acc)
end

function Acc:Add(unitPrice, quantity)
    if not isNum(unitPrice) or unitPrice <= 0 then return end
    quantity = (isNum(quantity) and quantity >= 1) and floor(quantity) or 1
    self.units = self.units + quantity
    self.rows = self.rows + 1
    local low, cap = self.low, self.cap
    for _ = 1, math.min(quantity, cap) do
        if #low >= cap and unitPrice >= low[#low] then break end
        local i = #low + 1
        while i > 1 and low[i - 1] > unitPrice do
            low[i] = low[i - 1]
            i = i - 1
        end
        low[i] = unitPrice
        if #low > cap then low[#low] = nil end
    end
end

-- Returns { market, low, count (rows), qty (units) } or nil if nothing was added.
function Acc:Result()
    local low, n = self.low, self.units
    if n == 0 or #low == 0 then return nil end
    local market
    if n < 3 then
        market = floor(low[1])
    else
        local k = ceil(n * opt(self.s, "outlierFraction"))
        if k < 1 then k = 1 end
        if k > self.cap then k = self.cap end
        if k > #low then k = #low end
        if k % 2 == 1 then
            market = floor(low[(k + 1) / 2])
        else
            market = floor((low[k / 2] + low[k / 2 + 1]) / 2)
        end
    end
    return { market = market, low = floor(low[1]), count = self.rows, qty = n }
end

---------------------------------------------------------------------------
-- Profit math
---------------------------------------------------------------------------

function P.AhNet(market, s)
    if not isNum(market) then return nil end
    return floor(market * (1 - opt(s, "ahCut")))
end

-- Learned deposit model (kept in settings.depositLearned):
--   { v = LEARN_VERSION, min = copper, rates = { [hours] = rate } }
-- Models saved by an older version are ignored (1.0.2 could store a wrong minimum).
local LEARN_VERSION = 2
local function learned(s)
    local l = s and s.depositLearned
    return (type(l) == "table" and l.v == LEARN_VERSION) and l or nil
end

local function learnedRate(hours, s)
    local l = learned(s)
    local r = l and type(l.rates) == "table" and l.rates[hours]
    return (isNum(r) and r >= 0) and r or nil
end

-- Deposit rate (fraction of total vendor value) for a listing duration in hours.
function P.DepositRate(hours, s)
    return learnedRate(hours, s) or opt(s, "depositRate") * hours / 24
end

function P.MinDeposit(s)
    local l = learned(s)
    if l and isNum(l.min) and l.min >= 0 then return l.min end
    return opt(s, "minDeposit")
end

-- Deposit before the minimum is applied (rounded down, as the server does).
local function rawDeposit(value, hours, s)
    local r = learnedRate(hours, s)
    if r then return floor(value * r + 1e-6) end
    return floor(value * opt(s, "depositRate") * hours / 24 + 1e-6)
end

-- Estimated deposit for ONE listing of `qty` units, in copper (before depositWeight).
function P.Deposit(vendor, qty, s)
    local v = isNum(vendor) and vendor or 0
    local n = (isNum(qty) and qty >= 1) and qty or 1
    return max(rawDeposit(v * n, opt(s, "duration"), s), P.MinDeposit(s))
end

-- Fold one real deposit reading from the server into the learned model (stored in s).
--   Rate: from a reading on a listing worth at least 10s of vendor value that is above the
--         minimum, snapped to 0.1% (server rounding down skews small samples slightly).
--   Minimum: a reading above what the rate gives IS the minimum; a reading below the known
--         minimum only proves the minimum is no higher than that.
-- Returns true if the model changed.
function P.LearnDeposit(s, vendor, qty, hours, actual)
    if type(s) ~= "table" or not isNum(actual) or actual < 0 or not isNum(hours) then return false end
    -- No vendor value (vendors refuse the item): the server's deposit basis for it is unknown,
    -- so the reading says nothing about the rate or the minimum.
    if not isNum(vendor) or vendor <= 0 then return false end
    local l = learned(s)
    if not l then l = { v = LEARN_VERSION, rates = {} }; s.depositLearned = l end
    l.rates = type(l.rates) == "table" and l.rates or {}
    local changed = false
    local value = (isNum(vendor) and vendor or 0) * ((isNum(qty) and qty >= 1) and qty or 1)

    if value >= 1000 and actual > P.MinDeposit(s) then
        local rate = floor(actual / value * 1000 + 0.5) / 1000
        if floor(value * rate + 1e-6) == actual and l.rates[hours] ~= rate then
            l.rates[hours] = rate
            changed = true
        end
    end

    local minNow = P.MinDeposit(s)
    if actual > rawDeposit(value, hours, s) then
        if l.min ~= actual then l.min = actual; changed = true end   -- exact minimum
    elseif actual < minNow then
        l.min = actual; changed = true                               -- upper bound
    end
    return changed
end

-- `extra` below is an optional per-unit cost of listing (the weighted deposit share).

-- Margin of selling on the AH vs vendoring. nil = unknown, math.huge = vendor price 0
-- with a positive take (any AH value is unbounded profit).
function P.Margin(market, vendor, s, extra)
    if not isNum(market) or market <= 0 then return nil end
    if not isNum(vendor) then return nil end
    local net = P.AhNet(market, s) - (extra or 0)
    if vendor <= 0 then return net > 0 and math.huge or 0 end
    return (net - vendor) / vendor
end

-- Per-unit profit of auctioning instead of vendoring. nil if market unknown.
function P.Profit(market, vendor, s, extra)
    if not isNum(market) or market <= 0 then return nil end
    local net = P.AhNet(market, s)
    return net - (isNum(vendor) and vendor or 0) - (extra or 0)
end

-- Returns isHigh, margin, profitPerUnit
function P.IsHighMargin(market, vendor, s, extra)
    local margin = P.Margin(market, vendor, s, extra)
    if margin == nil then return false, nil, nil end
    local profit = P.Profit(market, vendor, s, extra)
    local ok = margin >= opt(s, "marginThreshold") and profit >= opt(s, "minProfitCopper")
    return ok, margin, profit
end

-- Everything a UI needs to describe one item. entry is a price DB entry (or nil),
-- vendor is per-unit copper (or nil if not cached yet), qty is the stack size.
-- state: "nodata" (never scanned) | "nolistings" | "ok"
-- rec: "auction" | "vendor" | nil (marginal)
-- noVendor: vendor price is 0, i.e. vendors will not buy the item. Never "vendor" then; the
-- margin is math.huge, which UIs must not show as a percentage.
-- deposit (optional): the exact deposit for this listing, read from the AH; else estimated.
function P.Evaluate(entry, vendor, qty, now, s, deposit)
    qty = (isNum(qty) and qty >= 1) and qty or 1
    local r = { vendor = vendor, qty = qty }
    r.noVendor = isNum(vendor) and vendor <= 0 or nil
    if not entry then
        r.state = "nodata"
        return r
    end
    r.age = P.AgeString(entry.t, now)
    r.stale = P.IsStale(entry.t, now, s)
    if not entry.market then
        r.state = "nolistings"
        return r
    end
    r.state = "ok"
    r.market, r.low = entry.market, entry.low
    r.marketTotal = entry.market * qty
    if opt(s, "showTrend") then r.trend, r.trendDir = P.Trend(entry, s) end
    -- One listing of the whole stack: its deposit, weighted, spread per unit.
    r.deposit = isNum(deposit) and deposit or P.Deposit(vendor, qty, s)
    r.depositExact = isNum(deposit) or nil
    local extra = r.deposit * opt(s, "depositWeight") / qty
    r.margin = P.Margin(entry.market, vendor, s, extra)
    r.profit = P.Profit(entry.market, vendor, s, extra)   -- per unit, net of deposit
    r.profitTotal = r.profit and r.profit * qty or nil
    r.high = P.IsHighMargin(entry.market, vendor, s, extra)
    if r.high then
        r.rec = "auction"
    elseif isNum(vendor) and vendor > 0 and r.profit and r.profit <= 0 then
        r.rec = "vendor"
    end
    return r
end

---------------------------------------------------------------------------
-- Suggested listing price
---------------------------------------------------------------------------

-- Lowest per-unit price worth posting: after the AH cut and the (weighted) deposit share
-- it still beats vendoring by vendorFloorMult. depositPerUnit defaults to the estimate for
-- one unit. (The old floor, vendor x 1.05, lost money to the 5% cut plus the deposit.)
function P.PriceFloor(vendor, s, depositPerUnit)
    local v = isNum(vendor) and vendor or 0
    local dep = isNum(depositPerUnit) and depositPerUnit or P.Deposit(v, 1, s)
    local need = v * opt(s, "vendorFloorMult") + dep * opt(s, "depositWeight")
    return max(ceil(need / (1 - opt(s, "ahCut"))), opt(s, "minListingPrice"))
end

local function undercutAmount(base, s)
    local mode = opt(s, "undercutMode")
    local c = opt(s, "undercutCopper")
    local pct = floor(base * opt(s, "undercutPercent") / 100)
    if mode == "copper" then return c end
    if mode == "percent" then return pct end
    return max(c, pct)
end

-- lowest: lowest current buyout per unit (or nil), market: market value per unit (or nil).
-- Returns price (copper per unit) or nil, note. note: "nodata" | "floor" | nil
-- depositPerUnit (optional) is passed on to PriceFloor.
function P.SuggestPrice(lowest, market, vendor, s, depositPerUnit)
    local strategy = opt(s, "strategy")
    local price
    if strategy == "match" then
        price = isNum(market) and market or nil
    elseif strategy == "percent" then
        price = isNum(market) and floor(market * opt(s, "percentOfMarket") / 100) or nil
    else
        local base = isNum(lowest) and lowest or (isNum(market) and market or nil)
        if base then price = base - undercutAmount(base, s) end
    end
    if not price then return nil, "nodata" end

    local fl = P.PriceFloor(vendor, s, depositPerUnit)
    if price < fl then return fl, "floor" end
    return floor(price), nil
end

---------------------------------------------------------------------------
-- Staleness and formatting
---------------------------------------------------------------------------

function P.IsStale(t, now, s)
    if not isNum(t) or not isNum(now) then return true end
    return (now - t) > opt(s, "staleSeconds")
end

-- True if price data is too old to post on (postMaxAge seconds; 0 turns the check off).
function P.TooOldToPost(t, now, s)
    local limit = opt(s, "postMaxAge")
    if not isNum(limit) or limit <= 0 then return false end
    if not isNum(t) or not isNum(now) then return true end
    return (now - t) > limit
end

function P.AgeString(t, now)
    if not isNum(t) or not isNum(now) then return "never" end
    local d = now - t
    if d < 60 then return "just now" end
    if d < 3600 then return floor(d / 60) .. "m ago" end
    if d < 86400 then return floor(d / 3600) .. "h ago" end
    return floor(d / 86400) .. "d ago"
end

-- Money with the game's coin icons, e.g. "12 [gold] 34 [silver] 56 [copper]". The |T escapes
-- render in tooltips, fontstrings, chat and popups; size 0 means "match the text height".
local ICON = {
    g = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t",
    s = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t",
    c = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t",
}
P.ICON = ICON

function P.FormatMoneyIcons(copper)
    if not isNum(copper) then return "?" end
    local neg = copper < 0
    copper = floor(math.abs(copper))
    local g, sv, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. ICON.g end
    if sv > 0 then parts[#parts + 1] = sv .. ICON.s end
    if c > 0 or #parts == 0 then parts[#parts + 1] = c .. ICON.c end
    return (neg and "-" or "") .. table.concat(parts, " ")
end

-- Money text. In the game P.icons is true (set in Core) and this returns the icon form;
-- plain "12g 34s 56c" otherwise (tests, any non-UI use).
function P.FormatMoney(copper)
    if P.icons then return P.FormatMoneyIcons(copper) end
    if not isNum(copper) then return "?" end
    local neg = copper < 0
    copper = floor(math.abs(copper))
    local g, sv, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if sv > 0 then parts[#parts + 1] = sv .. "s" end
    if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
    return (neg and "-" or "") .. table.concat(parts, " ")
end

---------------------------------------------------------------------------
-- Price trend (moving average)
---------------------------------------------------------------------------

-- Each price entry carries a running average of its market value. The price DB keeps only
-- the latest reading per item, so the average is folded in at every store instead of being
-- computed from history:
--   avg      the average, copper (includes the latest reading)
--   avgRef   the average just BEFORE the latest reading (what the latest price is compared to,
--            so a spike is not watered down by itself)
--   avgT     time of the last reading folded in
--   avgN     number of readings folded in
--   avgSince time of the first reading
--   avgHeld  set when the latest reading was held out of the average as an outlier
--   heldSince time of the first reading in the current run of held-out readings
--   heldDir  "up" | "down": which side of the average that run is on
-- The weight of a new reading grows with the time since the previous one:
-- 1 - exp(-dt / trendDays), so five scans in one evening barely move it, a scan after a week
-- away counts heavily, and no fixed scan schedule is needed.

local TREND_KEYS = { "avg", "avgRef", "avgT", "avgN", "avgSince", "heldSince", "heldDir" }

local function copyTrend(from, to)
    for _, k in ipairs(TREND_KEYS) do to[k] = from[k] end
end

-- Folds the new entry's market value into the average carried by `old` (the entry it
-- replaces, or nil) and writes the result into `e`. Entries without a market value
-- ("no listings") keep the old average unchanged.
function P.FoldTrend(old, e, now, s)
    if type(old) ~= "table" then old = nil end
    local prev = old and isNum(old.avg) and old.avg > 0 and isNum(old.avgT) and old or nil
    if not (isNum(e.market) and e.market > 0 and isNum(now)) then
        if prev then copyTrend(prev, e) end
        return e
    end
    if not prev then
        e.avg, e.avgT, e.avgN, e.avgSince = e.market, now, 1, now
        return e
    end
    -- Outlier guard: hold a wildly different reading out of the average, unless readings on
    -- the same side have kept coming for long enough that the price really moved.
    local ratio = opt(s, "trendOutlierRatio")
    local dir = (isNum(ratio) and ratio > 1)
        and ((e.market > prev.avg * ratio and "up") or (e.market * ratio < prev.avg and "down")) or nil
    if dir then
        local since = (prev.heldDir == dir and isNum(prev.heldSince)) and prev.heldSince or now
        if now - since < opt(s, "trendOutlierConfirm") then
            copyTrend(prev, e)
            e.avgHeld, e.heldSince, e.heldDir = true, since, dir
            return e
        end
        -- Confirmed: start over from the new price level.
        e.avg, e.avgT, e.avgN, e.avgSince = e.market, now, 1, now
        return e
    end
    local dt = max(0, now - prev.avgT)
    local tau = max(1, opt(s, "trendDays") * 86400)
    local w = 1 - math.exp(-dt / tau)
    e.avgRef = prev.avg
    e.avg = floor(prev.avg + w * (e.market - prev.avg) + 0.5)
    e.avgT = now
    e.avgN = (isNum(prev.avgN) and prev.avgN or 1) + 1
    e.avgSince = isNum(prev.avgSince) and prev.avgSince or prev.avgT
    return e
end

-- Change of the latest market value against the average before it, as a fraction
-- (0.22 = 22% above). Returns delta, dir ("up" | "down" | nil when the move is under
-- trendThreshold), or nil while the average is too young to mean anything.
function P.Trend(entry, s)
    if type(entry) ~= "table" or not isNum(entry.market) then return nil end
    if entry.avgHeld then return nil end   -- held out as an outlier: no arrow for it
    local ref = entry.avgRef
    if not (isNum(ref) and ref > 0) then return nil end
    if not (isNum(entry.avgN) and entry.avgN >= opt(s, "trendMinSamples")) then return nil end
    if not (isNum(entry.avgT) and isNum(entry.avgSince)
        and entry.avgT - entry.avgSince >= opt(s, "trendMinSpan")) then return nil end
    local delta = (entry.market - ref) / ref
    local dir
    if delta >= opt(s, "trendThreshold") and delta > 0 then
        dir = "up"
    elseif -delta >= opt(s, "trendThreshold") and delta < 0 then
        dir = "down"
    end
    return delta, dir
end

-- Arrow textures (the font has no triangle glyphs): the addon's own white triangles
-- (Media/, made by tools/make_trend_textures.py), square and centred in a 32x32 file,
-- tinted to the same green/red as the text. Size 0 = a square the height of the text,
-- no offset, so the arrow sits on the text's centre line.
local function trendIcon(file, r, g, b)
    return ("|TInterface\\AddOns\\AuctionAgent\\Media\\%s:0:0:0:0:32:32:0:32:0:32:%d:%d:%d|t")
        :format(file, r, g, b)
end
P.TREND_ICON = {
    up = trendIcon("TrendUp", 0x4d, 0xff, 0x4d),
    down = trendIcon("TrendDown", 0xff, 0x59, 0x59),
}

-- "22%" with a colored arrow, e.g. for "1g 50s (^22% vs 7d avg)". long adds " vs 7d avg".
-- Without icons (tests, P.icons unset) the arrow is "+" / "-". Returns "" for no trend.
function P.TrendText(delta, dir, long, s)
    if not (dir and isNum(delta)) then return "" end
    local n = floor(math.abs(delta) * 100 + 0.5)
    local num = n >= 1000 and ">999" or tostring(n)
    local arrow
    if P.icons then
        arrow = P.TREND_ICON[dir]
    else
        arrow = dir == "up" and "+" or "-"
    end
    local color = dir == "up" and "|cff4dff4d" or "|cffff5959"
    local text = color .. arrow .. num .. "%|r"
    if long then text = text .. " vs " .. opt(s, "trendDays") .. "d avg" end
    return text
end

---------------------------------------------------------------------------
-- Price database
---------------------------------------------------------------------------

function P.MakeRealmKey(realm, faction)
    return (realm or "?") .. "-" .. (faction or "Neutral")
end

function P.Get(db, realmKey, itemID)
    local r = db and db.prices and db.prices[realmKey]
    return r and r[itemID] or nil
end

-- listings: array of per-unit prices. Stores {market, low, count, qty, t, source}.
-- Returns the stored entry, or nil if there were no usable listings.
function P.Update(db, realmKey, itemID, listings, qty, now, source, s)
    local market = P.MarketValue(listings, s)
    if not market then return nil end
    local low
    for _, p in ipairs(listings) do
        if isNum(p) and p > 0 and (not low or p < low) then low = p end
    end
    db.prices = db.prices or {}
    db.prices[realmKey] = db.prices[realmKey] or {}
    local e = { market = market, low = floor(low), count = #listings, qty = qty or #listings,
                t = now, source = source or "search" }
    P.FoldTrend(db.prices[realmKey][itemID], e, now, s)
    db.prices[realmKey][itemID] = e
    return e
end

-- Record that an item was checked and has no listings (so UIs can say "No listings").
-- The price trend average is kept as it was.
function P.StoreNone(db, realmKey, itemID, now, source)
    db.prices = db.prices or {}
    db.prices[realmKey] = db.prices[realmKey] or {}
    local e = { count = 0, qty = 0, t = now, source = source or "scan" }
    P.FoldTrend(db.prices[realmKey][itemID], e, now)
    db.prices[realmKey][itemID] = e
    return e
end

-- Store an accumulator result ({market, low, count, qty}). Returns the entry.
-- s (optional) is the settings table, for the trend average's time constant.
function P.Store(db, realmKey, itemID, result, now, source, s)
    if not result then return nil end
    db.prices = db.prices or {}
    db.prices[realmKey] = db.prices[realmKey] or {}
    local e = { market = result.market, low = result.low, count = result.count,
                qty = result.qty, t = now, source = source or "scan" }
    P.FoldTrend(db.prices[realmKey][itemID], e, now, s)
    db.prices[realmKey][itemID] = e
    return e
end

-- Remove entries older than maxAgeDays. Returns number removed.
function P.Prune(db, now, maxAgeDays)
    if not (db and db.prices and isNum(now)) then return 0 end
    local cutoff = now - (maxAgeDays or P.DEFAULTS.maxAgeDays) * 86400
    local removed = 0
    for _, realm in pairs(db.prices) do
        for id, e in pairs(realm) do
            if not isNum(e.t) or e.t < cutoff then
                realm[id] = nil
                removed = removed + 1
            end
        end
    end
    return removed
end
