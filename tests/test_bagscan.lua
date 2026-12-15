-- Bag scans against a fake server with a fake clock. The scanner is loaded again in its own
-- namespace, because it only registers its events when CreateFrame exists.

local T0 = 1000000

-- o: items (ids), prices (existing entries by id), lat / thr (seconds until the answer / the
-- throttle's ready event), browse(keys) -> rows or nil (no answer), summary (setting), noReady
local function world(o)
    local w = { now = T0, sent = {}, batches = 0, timers = {}, ended = {} }
    local G = { "C_Timer", "time", "CreateFrame", "C_AuctionHouse", "UnitExists", "UnitFactionGroup" }
    local saved = {}
    for _, k in ipairs(G) do saved[k] = _G[k] end
    local onEvent
    local seq, ready = 0, true
    local function after(d, fn)
        seq = seq + 1
        w.timers[#w.timers + 1] = { t = w.now + d, n = seq, fn = fn }
    end
    function w.fire(e, a) onEvent(nil, e, a) end
    local function respond(event, arg)
        ready = false
        if event then after(o.lat or 0.15, function() w.fire(event, arg) end) end
        if not o.noReady then
            after(o.thr or 0.4, function() ready = true; w.fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") end)
        end
    end
    _G.C_Timer = { After = after }
    _G.time = function() return math.floor(w.now) end
    _G.UnitExists = function() return false end
    _G.UnitFactionGroup = function() return nil end
    _G.CreateFrame = function()
        return { RegisterEvent = function() end, SetScript = function(_, _, fn) onEvent = fn end }
    end
    local rows
    _G.C_AuctionHouse = {
        MakeItemKey = function(id) return { itemID = id } end,
        IsThrottledMessageSystemReady = function() return ready end,
        SendSearchQuery = function(key)
            w.sent[#w.sent + 1] = key.itemID
            respond("COMMODITY_SEARCH_RESULTS_UPDATED", key.itemID)
        end,
        GetNumCommoditySearchResults = function() return 1 end,
        GetCommoditySearchResultInfo = function() return { unitPrice = 500, quantity = 10 } end,
        SearchForItemKeys = o.browse and function(keys)
            w.batches = w.batches + 1
            assert(#keys <= 100, "too many keys")
            rows = o.browse(keys)
            respond(rows and "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        end or nil,
        GetBrowseResults = function() return rows end,
        HasFullBrowseResults = function() return not o.partial end,
    }
    local ns = { Compat = AA.Compat, Prices = AA.Prices, Print = function() end,
        settings = { rescanSeconds = 900, scanSummary = o.summary ~= false },
        db = { prices = { r = o.prices or {} } }, RealmKey = function() return "r" end }
    ns.Fire = function(name, ok, msg) if name == "SCAN_ENDED" then w.ended = { ok = ok, msg = msg } end end
    ns.Bags = { Enumerate = function() return {} end, Summarize = function()
        local out = {}
        for i, id in ipairs(o.items) do out[i] = { itemID = id } end
        return out
    end }
    assert(loadfile("AuctionAgent/Scanner.lua"))("AuctionAgent", ns)
    w.S, w.prices = ns.Scanner, ns.db.prices.r
    w.S.ahOpen = true
    function w.run()
        while w.S.state do
            local b
            for i, t in ipairs(w.timers) do
                local c = w.timers[b]
                if not b or t.t < c.t or (t.t == c.t and t.n < c.n) then b = i end
            end
            if not b then error("scan is stuck") end
            local t = table.remove(w.timers, b)
            w.now = t.t
            t.fn()
        end
        return w.now - T0
    end
    function w.close() for _, k in ipairs(G) do _G[k] = saved[k] end end
    return w
end

local function scan(name, o, fn)
    test("bag scan: " .. name, function()
        local w = world(o)
        local ok, err = pcall(fn, w)
        w.close()
        if not ok then error(err, 0) end
    end)
end

local function near(a, b) assert(math.abs(a - b) < 1e-6, ("expected about %s, got %s"):format(b, a)) end

-- Every requested item listed at 500c x10.
local function listed(keys)
    local rows = {}
    for i, k in ipairs(keys) do rows[i] = { itemKey = k, minPrice = 500, totalQuantity = 10 } end
    return rows
end
local function known(age, extra)
    local e = { market = 500, low = 500, count = 1, qty = 10, t = T0 - age,
                sumLow = 500, sumQty = 10, detailT = T0 - age }
    for k, v in pairs(extra or {}) do e[k] = v end
    return e
end
local function many(n)
    local t = {}
    for i = 1, n do t[i] = i end
    return t
end

scan("answer before the throttle is ready", { items = many(5), summary = false }, function(w)
    w.S.StartBags()
    near(w.run(), 5 * 0.4)
    eq(#w.sent, 5)
end)

scan("answer after the throttle is ready does not get stuck", { items = many(5), lat = 0.8, summary = false }, function(w)
    w.S.StartBags()
    near(w.run(), 5 * 0.8)
    eq(#w.sent, 5); eq(w.prices[5].market, 500)
end)

scan("a ready event that never comes does not get stuck", { items = many(2), noReady = true, summary = false }, function(w)
    w.S.StartBags()
    near(w.run(), 12)
    eq(#w.sent, 2)
end)

scan("automatic scan skips recently priced items", { items = { 1, 2, 3 }, summary = false,
    prices = { [1] = known(60), [2] = known(901), [3] = known(60, { neutral = true }) } }, function(w)
    w.S.StartBags(true)
    w.run()
    eq(table.concat(w.sent, ","), "2,3")
end)

scan("automatic scan with nothing old sends no request", { items = { 1 }, browse = listed,
    prices = { [1] = known(60) } }, function(w)
    w.S.StartBags(true)
    eq(w.S.state, nil); eq(w.batches, 0); eq(#w.sent, 0); eq(w.ended.ok, true)
end)

scan("unchanged items need only the summary", { items = { 1, 2, 3 }, browse = listed,
    prices = { [1] = known(3600), [2] = known(3600, { sumQty = 9 }) } }, function(w)
    w.S.StartBags(true)
    w.run()
    eq(w.batches, 1)
    eq(table.concat(w.sent, ","), "2,3")       -- 2 changed, 3 is new
    eq(w.prices[1].t, T0)                      -- checked now...
    eq(w.prices[1].detailT, T0 - 3600)         -- ...but not looked up in detail
    eq(w.prices[1].market, 500)
    eq(w.prices[3].sumLow, 500); eq(w.prices[3].sumQty, 10)
end)

scan("a detailed lookup is still due once a day", { items = { 1 }, browse = listed,
    prices = { [1] = known(86400) } }, function(w)
    w.S.StartBags(true); w.run()
    eq(#w.sent, 1)
end)

scan("a scan the player asks for looks everything up", { items = { 1, 2 }, browse = listed,
    prices = { [1] = known(60), [2] = known(3600) } }, function(w)
    w.S.StartBags(); w.run()
    eq(#w.sent, 2)
end)

scan("no summary answer falls back to one by one", { items = { 1, 2 }, browse = function() return nil end,
    prices = { [1] = known(3600) } }, function(w)
    w.S.StartBags(true)
    near(w.run(), 4 + 2 * 0.4)
    eq(#w.sent, 2)
end)

scan("a partial summary is not trusted", { items = { 1 }, browse = listed, partial = true,
    prices = { [1] = known(3600) } }, function(w)
    w.S.StartBags(true); w.run()
    eq(#w.sent, 1); eq(w.prices[1].sumLow, nil)
end)

scan("more than 100 items are split over several summaries", { items = many(150), browse = listed }, function(w)
    w.S.StartBags(true); w.run()
    eq(w.batches, 2); eq(#w.sent, 150)
end)

test("summary: rows are merged per item, foreign rows reject the lot", function()
    local rows = { { itemKey = { itemID = 7, itemLevel = 10 }, minPrice = 900, totalQuantity = 2 },
                   { itemKey = { itemID = 7, itemLevel = 12 }, minPrice = 700, totalQuantity = 1 } }
    local sums = AA.Scanner.ReadSummary(rows, { [7] = true })
    eq(sums[7].low, 700); eq(sums[7].qty, 3)
    eq(AA.Scanner.ReadSummary(rows, { [8] = true }), nil)
end)
