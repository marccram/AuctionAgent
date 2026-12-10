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
