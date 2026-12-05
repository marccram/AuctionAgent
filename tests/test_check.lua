local K = AA.Check

test("check: TOC_INTERFACE matches ## Interface in the .toc", function()
    local f = assert(io.open("AuctionAgent/AuctionAgent.toc", "r"))
    local toc = f:read("*a")
    f:close()
    eq(K.TOC_INTERFACE, tonumber(toc:match("## Interface:%s*(%d+)")), "bump Check.lua K.TOC_INTERFACE with the .toc")
end)

test("check: deposit expectation matches the November 2026 server readings", function()
    eq(K.ExpectedDeposit(25, 1, 2), 1, "Nightcrawlers x1 @2h")
    eq(K.ExpectedDeposit(25, 5, 2), 6, "Nightcrawlers x5 @2h")
    eq(K.ExpectedDeposit(75, 1, 2), 3, "Scroll of Imbue Frost @2h")
    for _, h in ipairs({ 2, 8, 24 }) do eq(K.ExpectedDeposit(1, 3, h), 1, "minimum @" .. h) end
    eq(K.ExpectedDeposit(180, 1, 2), 9)
    eq(K.ExpectedDeposit(180, 1, 8), 36)
    eq(K.ExpectedDeposit(180, 1, 24), 108)
end)

test("check: deposit mismatches list only the wrong readings", function()
    local bad = K.DepositMismatches({
        { vendor = 180, qty = 1, hours = 24, actual = 108 },
        { vendor = 180, qty = 1, hours = 8, actual = 50 },
    })
    eq(#bad, 1)
    eq(bad[1].hours, 8)
    eq(bad[1].expected, 36)
end)

test("check: report lists failures first and counts each status", function()
    local r = K.NewReport()
    K.Add(r, "apis", "ok", "fine")
    K.Add(r, "ah", "SKIP", "closed")
    K.Add(r, "events", "FAIL", "broken")
    K.Add(r, "vendor-price", "WARN", "odd")
    local n = K.Counts(r)
    eq(n.FAIL, 1); eq(n.WARN, 1); eq(n.SKIP, 1); eq(n.ok, 1)
    local text = K.Format(r, nil, { "HEADER" })
    eq(text:sub(1, 6), "HEADER")
    assert(text:find("Result: 1 FAIL, 1 WARN, 1 skipped, 1 ok", 1, true))
    assert(text:find("FAIL", 1, true) < text:find("WARN  vendor", 1, true), "FAIL before WARN")
    assert(text:find("WARN  vendor", 1, true) < text:find("SKIP", 1, true), "WARN before SKIP")
    assert(text:find("first run", 1, true), "first run note")
end)

test("check: diff reports build, status and API changes, ignoring skips", function()
    local old = { build = "1.60.1.70790", toc = 16001, version = "1.0.2",
        status = { apis = "ok", events = "ok", ["ah-deposit"] = "ok", ["bag-frames"] = "ok" },
        apis = { ["C_Item.IsBound"] = true, ["C_Item.GetItemSellPrice"] = false },
        bagFields = "a,b", ahModes = "ItemSell" }
    local new = { build = "1.61.0.71000", toc = 16100, version = "1.0.2",
        status = { apis = "FAIL", events = "ok", ["ah-deposit"] = "SKIP", ["bag-frames"] = "ok",
            ["new-check"] = "WARN", ["new-pass"] = "ok" },
        apis = { ["C_Item.IsBound"] = false, ["C_Item.GetItemSellPrice"] = true },
        bagFields = "a,b,c" }
    local d = table.concat(K.Diff(old, new), "\n")
    assert(d:find("client build 1.60.1.70790 -> 1.61.0.71000", 1, true), d)
    assert(d:find("client interface 16001 -> 16100", 1, true), d)
    assert(d:find("apis: ok -> FAIL", 1, true), d)
    assert(d:find("new-check: new -> WARN", 1, true), d)
    assert(not d:find("new-pass", 1, true), "a new check that passes is not listed")
    assert(not d:find("ah-deposit", 1, true), "a skipped check is not a change")
    assert(not d:find("events", 1, true), "unchanged check not listed")
    assert(d:find("C_Item.IsBound disappeared", 1, true), d)
    assert(d:find("C_Item.GetItemSellPrice appeared", 1, true), d)
    assert(d:find("bagFields changed", 1, true), d)
    assert(not d:find("ahModes", 1, true), "AH data absent this run is not a change")
    eq(#K.Diff(nil, new), 0)
end)

test("check: merge keeps the last AH results when the AH was closed", function()
    local old = { status = { ["ah-deposit"] = "ok", apis = "ok" }, ahModes = "M", ahChildren = "C" }
    local new = { status = { ["ah-deposit"] = "SKIP", apis = "FAIL" } }
    local m = K.Merge(old, new)
    eq(m.ahModes, "M"); eq(m.ahChildren, "C")
    eq(m.status["ah-deposit"], "ok")
    eq(m.status.apis, "FAIL")
    local fresh = K.Merge(old, { status = {}, ahModes = "N" })
    eq(fresh.ahModes, "N")
end)

test("check: deposit samples mix commodities and regular items", function()
    local function cands(nc, nr)
        local t = {}
        for i = 1, nc do t[#t + 1] = { status = 2, i = "c" .. i } end
        for i = 1, nr do t[#t + 1] = { status = 1, i = "r" .. i } end
        return t
    end
    local function kinds(list)
        local c, r = 0, 0
        for _, x in ipairs(list) do if x.status == 2 then c = c + 1 else r = r + 1 end end
        return c, r
    end
    local c, r = kinds(K.PickDepositSamples(cands(10, 10), 8)); eq(c, 4); eq(r, 4)
    c, r = kinds(K.PickDepositSamples(cands(10, 1), 8)); eq(c, 7); eq(r, 1)
    c, r = kinds(K.PickDepositSamples(cands(2, 10), 8)); eq(c, 2); eq(r, 6)
    c, r = kinds(K.PickDepositSamples(cands(3, 0), 8)); eq(c, 3); eq(r, 0)
    eq(#K.PickDepositSamples({}, 8), 0)
end)
