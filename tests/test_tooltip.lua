local T, P = AA.Tooltip, AA.Prices

local function eval(entry, vendor, qty)
    return P.Evaluate(entry, vendor, qty, 1000)
end

test("tooltip: nodata shows hint in full mode only", function()
    eq(#T.BuildLines(eval(nil, 5), "full"), 1)
    eq(T.BuildLines(eval(nil, 5), "full")[1][1], "No AH data yet")
    eq(#T.BuildLines(eval(nil, 5), "compact"), 0)
end)

test("tooltip: full mode shows value row then recommendation", function()
    local lines = T.BuildLines(eval({ market = 50000, t = 1000 }, 10000, 1), "full")
    eq(#lines, 3)
    assert(lines[1][1]:find("AH value"))
    assert(lines[2][1]:find("deposit"))
    assert(lines[3][1]:find("Worth auctioning"))
end)

test("tooltip: stack shows per-unit and total, labeled", function()
    local lines = T.BuildLines(eval({ market = 500, t = 1000 }, 100, 5), "full")
    assert(lines[1][2]:find("ea"), lines[1][2])
    assert(lines[1][2]:find("x5"), lines[1][2])
end)

test("tooltip: compact mode omits the price row (no duplicates with Auctionator)", function()
    local lines = T.BuildLines(eval({ market = 50000, t = 1000 }, 10000, 1), "compact")
    eq(#lines, 1)
    assert(lines[1][1]:find("Worth auctioning"))
end)

test("tooltip: compact marginal item still shows margin", function()
    local lines = T.BuildLines(eval({ market = 22000, t = 1000 }, 10000, 1), "compact")
    eq(#lines, 1)
    assert(lines[1][1]:find("AH vs vendor"), lines[1][1])
end)

test("tooltip: soulbound items get no recommendation", function()
    local lines = T.BuildLines(eval({ market = 50000, t = 1000 }, 10000, 1), "full", true)
    eq(#lines, 1)
    assert(lines[1][1]:find("AH value"))
end)

test("tooltip: vendor hint", function()
    local lines = T.BuildLines(eval({ market = 10000, t = 1000 }, 10000, 1), "full")
    eq(lines[3][1], "Vendor it")
end)

test("tooltip: no listings", function()
    local lines = T.BuildLines(eval({ count = 0, t = 1000 }, 10000, 1), "full")
    assert(lines[1][1]:find("No listings"))
end)

test("tooltip: effective mode off without settings", function()
    AA.settings = nil
    eq(T.EffectiveMode(), "off")
end)

test("tooltip mode: compact only when Auctionator already has a price", function()
    local s = { tooltipMode = "full", autoCompact = true }
    eq(T.ChooseMode(s, true), "compact")
    eq(T.ChooseMode(s, false), "full")          -- Auctionator says Unknown: show our own price
    eq(T.ChooseMode({ tooltipMode = "full", autoCompact = false }, true), "full")
    eq(T.ChooseMode({ tooltipMode = "off", autoCompact = true }, true), "off")
    eq(T.ChooseMode({ tooltipMode = "compact" }, false), "compact")
    eq(T.ChooseMode(nil, true), "off")
end)

test("tooltip: trend is appended to the AH value line, or its own line in compact mode", function()
    local entry = { market = 1300, t = 1000, avgRef = 1000, avgN = 3, avgT = 1000, avgSince = 1000 - 86400 }
    local lines = T.BuildLines(eval(entry, 100, 1), "full")
    assert(lines[1][2]:find("+30%", 1, true), lines[1][2])
    assert(lines[1][2]:find("vs 7d avg", 1, true), lines[1][2])
    lines = T.BuildLines(eval(entry, 100, 1), "compact")
    eq(lines[1][1], "AH price trend")
    lines = T.BuildLines(eval({ market = 1300, t = 1000 }, 100, 1), "full")
    assert(not lines[1][2]:find("avg"), lines[1][2])
end)

test("tooltip: disenchant wins over the recommendation", function()
    local de = { value = 90000, beats = true }
    local lines = T.BuildLines(eval({ market = 50000, t = 1000 }, 10000, 1), "full", false, de)
    eq(lines[#lines][1], "Disenchant it")
    assert(lines[#lines][2]:find("est."), lines[#lines][2])
    for _, l in ipairs(lines) do assert(not l[1]:find("Worth auctioning"), l[1]) end
end)

test("tooltip: disenchant value shown in full mode when it does not win", function()
    local de = { value = 900, beats = false }
    local lines = T.BuildLines(eval({ market = 50000, t = 1000 }, 10000, 1), "full", false, de)
    eq(lines[3][1], "Disenchant value (est.)")
    assert(lines[4][1]:find("Worth auctioning"))
    lines = T.BuildLines(eval({ market = 50000, t = 1000 }, 10000, 1), "compact", false, de)
    eq(#lines, 1)
    assert(lines[1][1]:find("Worth auctioning"))
end)

test("tooltip: soulbound and no-data items still get a disenchant verdict", function()
    local de = { value = 90000, beats = true }
    local lines = T.BuildLines(eval({ market = 50000, t = 1000 }, 10000, 1), "full", true, de)
    eq(lines[#lines][1], "Disenchant it")
    lines = T.BuildLines(eval(nil, 10000), "compact", true, de)
    eq(#lines, 1); eq(lines[1][1], "Disenchant it")
    lines = T.BuildLines(eval(nil, 10000), "full", true, { value = 5, beats = false })
    eq(lines[2][1], "Disenchant value (est.)")
end)

-- Large Glimmering Shard: 61s on the AH, vendors won't buy it. Was "Worth auctioning +579367%".
test("tooltip: item vendors won't buy shows no percentage", function()
    local e = eval({ market = 6100, t = 1000 }, 0, 3)
    eq(e.noVendor, true)
    eq(e.rec, "auction")
    local lines = T.BuildLines(e, "full")
    local last = lines[#lines]
    eq(last[1], "Worth auctioning (vendors won't buy)")
    for _, l in ipairs(lines) do assert(not l[1]:find("%%"), l[1]) end
end)

test("tooltip: cheap item vendors won't buy says so instead of Vendor it", function()
    local e = eval({ market = 20, t = 1000 }, 0, 1)
    eq(e.rec, nil)
    local lines = T.BuildLines(e, "full")
    eq(lines[#lines][1], "Vendors won't buy this")
    for _, l in ipairs(lines) do assert(l[1] ~= "Vendor it", l[1]) end
end)

test("tooltip: no AH data on an item vendors won't buy still warns", function()
    local lines = T.BuildLines(eval(nil, 0), "full")
    eq(lines[#lines][1], "Vendors won't buy this")
    lines = T.BuildLines(eval({ t = 1000 }, 0), "full")   -- no listings
    eq(lines[#lines][1], "Vendors won't buy this")
end)

test("tooltip: vendor price not loaded is not treated as unsellable", function()
    local e = eval({ market = 6100, t = 1000 }, nil, 1)
    eq(e.noVendor, nil)
    for _, l in ipairs(T.BuildLines(e, "full")) do assert(not l[1]:find("won't buy"), l[1]) end
end)

test("tooltip: soulbound item vendors won't buy gets no hint", function()
    eq(#T.BuildLines(eval(nil, 0), "full", true), 1)   -- just "No AH data yet"
end)
