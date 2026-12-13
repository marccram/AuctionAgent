local S = AA.Scanner

test("scanner progress: full scan waiting has no fraction", function()
    local text, frac = S.ProgressInfo({ kind = "full", phase = "waiting" })
    assert(text:find("Requesting the auction list", 1, true), text)
    eq(frac, nil)
end)

test("scanner progress: full scan processing reports percent", function()
    local text, frac = S.ProgressInfo({ kind = "full", phase = "processing", done = 25000, total = 100000 })
    assert(text:find("25%", 1, true), text)
    eq(frac, 0.25)
    local _, zero = S.ProgressInfo({ kind = "full", phase = "processing", done = 0, total = 0 })
    eq(zero, 0)
end)

test("scanner progress: bag scan reports items done of total", function()
    local text, frac = S.ProgressInfo({ kind = "bags", phase = "querying", done = 7, total = 23 })
    assert(text:find("7/23", 1, true), text)
    assert(math.abs(frac - 7 / 23) < 1e-9)
end)

test("scanner progress: no scan, no info", function()
    eq(S.ProgressInfo(nil), nil)
end)

test("scanner: item search rows are priced per item, not divided by quantity", function()
    local P = AA.Prices
    local acc = P.NewAccumulator({})
    -- Small Silk Pack, as the AH listed it: 22s x97 auctions, 21s80 x36, 38s x107
    S.AddItemRow(acc, { buyoutAmount = 2200, quantity = 97 })
    S.AddItemRow(acc, { buyoutAmount = 2180, quantity = 36 })
    S.AddItemRow(acc, { buyoutAmount = 3800, quantity = 107 })
    S.AddItemRow(acc, { buyoutAmount = 0, quantity = 5 })     -- bid only: skipped
    S.AddItemRow(acc, nil)
    local r = acc:Result()
    eq(r.low, 2180)
    eq(r.market, 2180)          -- the 10 cheapest units are all 21s80
    eq(r.qty, 240)
    eq(r.count, 3)
end)

test("scanner: item search row with no quantity counts as one", function()
    local acc = AA.Prices.NewAccumulator({})
    S.AddItemRow(acc, { buyoutAmount = 100 })
    local r = acc:Result()
    eq(r.market, 100); eq(r.qty, 1)
end)

test("scanner: neutral AH is detected from the auctioneer's faction", function()
    eq(S.IsNeutralFaction(true, nil), true)          -- goblin auctioneer (Gadgetzan etc.)
    eq(S.IsNeutralFaction(true, "Neutral"), true)
    eq(S.IsNeutralFaction(true, "Alliance"), false)
    eq(S.IsNeutralFaction(true, "Horde"), false)
    eq(S.IsNeutralFaction(false, nil), false)        -- no auctioneer unit: assume faction AH
end)

test("scanner: no scan starts at a neutral AH", function()
    local called = false
    local saved = _G.C_AuctionHouse
    _G.C_AuctionHouse = { ReplicateItems = function() called = true end,
                          GetNumReplicateItems = function() return 100 end }
    local savedPrint = AA.Print
    local msgs = {}
    AA.Print = function(m) msgs[#msgs + 1] = m end
    S.ahOpen, S.neutral, S.state = true, true, nil
    S.StartFull(); S.StartCached(); S.StartBags()
    S.ahOpen, S.neutral = false, false
    _G.C_AuctionHouse, AA.Print = saved, savedPrint
    eq(called, false)
    eq(S.state, nil)
    eq(#msgs, 0)      -- no chat spam: the scan bar shows the notice
end)

test("scanner: Scan anyway at a neutral AH lifts the block until it closes", function()
    local called = false
    local saved = _G.C_AuctionHouse
    _G.C_AuctionHouse = { ReplicateItems = function() called = true end }
    local savedPrint, savedTimer = AA.Print, _G.C_Timer
    AA.Print = function() end
    _G.C_Timer = { After = function() end }
    local savedSettings = AA.settings
    AA.settings = { scanScope = "full" }
    S.ahOpen, S.neutral, S.neutralAllowed, S.state = true, true, false, nil
    eq(S.NeutralBlocked(), true)
    S.ScanAnyway()
    eq(S.NeutralBlocked(), false)
    eq(called, true)
    eq(S.state and S.state.kind, "full")
    S.ahOpen, S.neutral, S.neutralAllowed, S.state = false, false, false, nil
    AA.settings = savedSettings
    _G.C_AuctionHouse, AA.Print, _G.C_Timer = saved, savedPrint, savedTimer
end)
