local C = AA.Compat

test("SafeNumber accepts plain numbers only", function()
    eq(C.SafeNumber(5), 5)
    eq(C.SafeNumber("5"), nil)
    eq(C.SafeNumber(nil), nil)
    eq(C.SafeNumber(0 / 0), nil)
    eq(C.SafeNumber(math.huge), nil)
end)

test("SafeNumber rejects values flagged secret", function()
    local saved = _G.issecretvalue
    _G.issecretvalue = function(v) return v == 42 end
    eq(C.SafeNumber(42), nil)
    eq(C.SafeNumber(41), 41)
    _G.issecretvalue = saved
end)

test("Resolve walks dotted paths and tolerates absence", function()
    _G.FakeNS = { fn = function() return 7 end }
    eq(type(C.Resolve("FakeNS.fn")), "function")
    eq(C.Resolve("FakeNS.nope"), nil)
    eq(C.Resolve("Missing.thing.deep"), nil)
    local ok, v = C.Call("FakeNS.fn")
    eq(ok, true)
    eq(v, 7)
    local ok2 = C.Call("FakeNS.nope")
    eq(ok2, false)
    _G.FakeNS = nil
end)

-- Probe on the Forever client: Large Glimmering Shard (11084) reports sellPrice 1 from
-- C_Item.GetItemInfo, but its tooltip has no Sell Price line (type 11) and its bag slot has
-- hasNoValue = true; Nightcrawlers (6530) has a type 11 line with price 25.
test("vendor price: tooltip Sell Price line gives the price", function()
    local data = { lines = { { type = 0, leftText = "Nightcrawlers" }, { type = 44, leftText = "Use: ..." },
                             { type = 11, price = 25 } } }
    eq(C.SellPriceFromTooltipData(data, 11), 25)
end)

test("vendor price: no Sell Price line means vendors won't buy (0)", function()
    local data = { lines = { { type = 0, leftText = "Large Glimmering Shard" }, { type = 0, leftText = "Crafting Reagent" } } }
    eq(C.SellPriceFromTooltipData(data, 11), 0)
end)

test("vendor price: missing or empty tooltip data is unknown, not 0", function()
    eq(C.SellPriceFromTooltipData(nil, 11), nil)
    eq(C.SellPriceFromTooltipData({}, 11), nil)
    eq(C.SellPriceFromTooltipData({ lines = {} }, 11), nil)
end)

local function withItemAPIs(sellPrice, lines, name, fn)
    local savedItem, savedTip = _G.C_Item, _G.C_TooltipInfo
    _G.C_Item = { GetItemInfo = function() return name, nil, nil, nil, nil, nil, nil, nil, nil, nil, sellPrice end }
    _G.C_TooltipInfo = { GetItemByID = function() return lines and { lines = lines } or nil end }
    local ok, err = pcall(fn)
    _G.C_Item, _G.C_TooltipInfo = savedItem, savedTip
    if not ok then error(err, 0) end
end

test("vendor price: tooltip beats GetItemInfo's bogus 1c for the shard", function()
    withItemAPIs(1, { { type = 0, leftText = "Large Glimmering Shard" } }, "Large Glimmering Shard", function()
        eq(C.GetVendorPrice(11084), 0)
        eq(C.GetVendorPrice("|cff1eff00|Hitem:11084::::::::35:::::|h[Large Glimmering Shard]|h|r"), 0)
    end)
end)

test("vendor price: normal item reads the tooltip price", function()
    withItemAPIs(25, { { type = 0, leftText = "Nightcrawlers" }, { type = 11, price = 25 } }, "Nightcrawlers", function()
        eq(C.GetVendorPrice(6530), 25)
    end)
end)

test("vendor price: item not cached yet is unknown, never 0", function()
    withItemAPIs(nil, { { type = 0, leftText = "Retrieving item information" } }, nil, function()
        eq(C.GetVendorPrice(11084), nil)
    end)
end)

test("vendor price: without tooltip data, falls back to GetItemInfo", function()
    withItemAPIs(81, nil, "Crystal Basilisk Spine", function()
        eq(C.GetVendorPrice(1703), 81)
    end)
end)
