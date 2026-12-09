local M = AA.Marks

test("marks: set, get and clear", function()
    local db = {}
    eq(M.Get(db, 5), nil)
    eq(M.Set(db, 5, "vendor"), true)
    eq(M.Get(db, 5), "vendor")
    eq(M.Set(db, 5, nil), true)
    eq(M.Get(db, 5), nil)
    eq(M.Set(db, 5, "bogus"), false)
    eq(M.Get(db, 5), nil)
end)

test("marks: cycle goes auction, vendor, none", function()
    eq(M.Cycle(nil), "auction")
    eq(M.Cycle("auction"), "vendor")
    eq(M.Cycle("vendor"), nil)
end)

test("marks: soulbound items skip the auction mark", function()
    eq(M.Cycle(nil, true), "vendor")
    eq(M.Cycle("vendor", true), nil)
    eq(M.Cycle("auction", true), nil)   -- a stale auction mark on a bound item just clears
end)

test("marks: slash words", function()
    eq(M.ParseKind("Auction"), "auction"); eq(M.ParseKind("ah"), "auction")
    eq(M.ParseKind("vendor"), "vendor"); eq(M.ParseKind("v"), "vendor")
    eq(M.ParseKind("clear"), "clear"); eq(M.ParseKind("zzz"), nil); eq(M.ParseKind(nil), nil)
end)

test("marks: modifier matching is exact and never matches a plain click", function()
    eq(M.ModifierMatches("alt", true, false, false), true)
    eq(M.ModifierMatches("alt", true, true, false), false)    -- extra modifier held
    eq(M.ModifierMatches("alt", false, false, false), false)
    eq(M.ModifierMatches("ALT+CTRL", true, true, false), true)
    eq(M.ModifierMatches("alt+ctrl", true, false, false), false)
    eq(M.ModifierMatches("", false, false, false), false)     -- bad setting must not mark every click
    eq(M.ModifierMatches("nonsense", false, false, false), false)
    eq(M.ModifierMatches(nil, false, false, false), false)
end)

test("marks: button normalizing", function()
    eq(M.NormalizeButton("RightButton"), "RightButton")
    eq(M.NormalizeButton("right"), "RightButton")
    eq(M.NormalizeButton("LeftButton"), "LeftButton")
    eq(M.NormalizeButton(nil), "LeftButton")
end)

test("marks: prune drops items no longer present", function()
    local db = { marks = { [1] = "vendor", [2] = "auction", [3] = "vendor" } }
    eq(M.Prune(db, { [2] = true }), 2)
    eq(M.Get(db, 1), nil); eq(M.Get(db, 3), nil); eq(M.Get(db, 2), "auction")
    eq(M.Prune({}, {}), 0)
end)

test("marks: counts", function()
    local c = M.Counts({ marks = { [1] = "vendor", [2] = "auction", [3] = "vendor" } })
    eq(c.vendor, 2); eq(c.auction, 1)
    eq(M.Counts(nil).vendor, 0)
end)

local function e(bag, slot, id, count, extra)
    local t = { bag = bag, slot = slot, itemID = id, count = count, link = "link" .. id, name = "n" .. id }
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
end

test("vendor plan: only vendor-marked, unlocked stacks with a known price", function()
    local entries = {
        e(0, 1, 10, 5),                        -- marked vendor, 5 x 20
        e(0, 2, 11, 1),                        -- marked auction: never sold
        e(0, 3, 12, 1),                        -- unmarked: never sold
        e(0, 4, 10, 3),                        -- second stack of 10
        e(0, 5, 13, 1, { locked = true }),     -- marked vendor but locked
        e(0, 6, 14, 1, { noValue = true }),    -- marked vendor but cannot be sold
        e(0, 7, 15, 2),                        -- marked vendor, price not loaded yet
        e(0, 8, 16, 2),                        -- marked vendor, vendor price 0
    }
    local marks = { [10] = "vendor", [11] = "auction", [13] = "vendor", [14] = "vendor",
        [15] = "vendor", [16] = "vendor" }
    local prices = { [10] = 20, [16] = 0 }
    local plan, total, unknown = M.VendorPlan(entries, marks, function(id) return prices[id] end)
    eq(#plan, 2)
    eq(plan[1].value, 100); eq(plan[2].value, 60)
    eq(total, 160)
    eq(unknown, 1)
    eq(plan[1].bag, 0); eq(plan[1].slot, 1)
end)

-- Auto-mark rules ---------------------------------------------------------------

local ON = { autoMarkJunk = true, autoMarkMargin = true, autoMarkVendorMax = 0 }

local function grey(id, vendor, extra)
    local it = { itemID = id, quality = 0, count = 1, vendor = vendor }
    for k, v in pairs(extra or {}) do it[k] = v end
    return it
end

test("auto-mark: grey with a vendor price -> vendor (junk)", function()
    local k, rule = M.AutoKind(grey(1, 50), ON)
    eq(k, "vendor"); eq(rule, "junk")
    eq(M.AutoKind(grey(1, 0), ON), nil)                         -- worth nothing
    eq(M.AutoKind(grey(1, 50, { noValue = true }), ON), nil)
    eq(M.AutoKind({ itemID = 1, quality = 1, vendor = 50 }, ON), nil)   -- white: not junk
    eq(M.AutoKind(grey(1, nil), ON), false)                     -- vendor price still loading
end)

test("auto-mark: rules off do nothing", function()
    eq(M.AutoKind(grey(1, 50), {}), nil)
    eq(M.AutoKind({ itemID = 1, quality = 2, vendor = 50, rec = "auction" }, {}), nil)
    eq(M.AutoKind(grey(1, 50), nil), nil)
end)

test("auto-mark: worth auctioning -> auction, wins over junk; never soulbound", function()
    local k, rule = M.AutoKind({ itemID = 2, quality = 2, vendor = 50, rec = "auction" }, ON)
    eq(k, "auction"); eq(rule, "margin")
    eq(M.AutoKind(grey(3, 50, { rec = "auction" }), ON), "auction")       -- transmog grey
    eq(M.AutoKind(grey(3, 50, { rec = "auction" }), { autoMarkJunk = true }), nil)  -- not junked either
    eq(M.AutoKind({ itemID = 2, quality = 2, vendor = 50, rec = "auction", bound = true }, ON), nil)
end)

test("auto-mark: vendor value cap per stack", function()
    local s = { autoMarkJunk = true, autoMarkVendorMax = 1000 }
    eq(M.AutoKind(grey(1, 400, { count = 2 }), s), "vendor")
    eq(M.AutoKind(grey(1, 400, { count = 3 }), s), nil)
end)

test("auto-mark: apply sets marks with their rule as source", function()
    local db = {}
    eq(M.ApplyRules(db, { grey(1, 50), { itemID = 2, quality = 2, vendor = 9, rec = "auction" } }, ON), 2)
    eq(M.Get(db, 1), "vendor"); eq(M.Source(db, 1), "junk"); eq(M.IsAuto(db, 1), true)
    eq(M.Get(db, 2), "auction"); eq(M.Source(db, 2), "margin")
    eq(M.ApplyRules(db, { grey(1, 50) }, ON), 0)               -- already right: no change
end)

test("auto-mark: an auto mark that no longer applies is removed", function()
    local db = {}
    M.ApplyRules(db, { { itemID = 2, quality = 2, vendor = 9, rec = "auction" } }, ON)
    eq(M.ApplyRules(db, { { itemID = 2, quality = 2, vendor = 9, rec = nil } }, ON), 1)   -- price dropped
    eq(M.Get(db, 2), nil); eq(M.Source(db, 2), nil)
    M.ApplyRules(db, { grey(1, 50) }, ON)
    eq(M.ApplyRules(db, { grey(1, 50) }, {}), 1)               -- rule turned off
    eq(M.Get(db, 1), nil)
end)

test("auto-mark: a grey that turns out worth auctioning switches to auction", function()
    local db = {}
    M.ApplyRules(db, { grey(1, 50) }, ON)
    M.ApplyRules(db, { grey(1, 50, { rec = "auction" }) }, ON)
    eq(M.Get(db, 1), "auction"); eq(M.Source(db, 1), "margin")
end)

test("auto-mark: unknown vendor price leaves an existing auto mark alone", function()
    local db = {}
    M.ApplyRules(db, { grey(1, 50) }, ON)
    eq(M.ApplyRules(db, { grey(1, nil) }, ON), 0)
    eq(M.Get(db, 1), "vendor")
end)

test("auto-mark: manual marks and manual clears are never touched", function()
    local db = {}
    M.SetManual(db, 1, "auction")                               -- a grey you want to auction
    M.SetManual(db, 2, nil)                                     -- a grey you un-marked
    eq(M.ApplyRules(db, { grey(1, 50), grey(2, 50) }, ON), 0)
    eq(M.Get(db, 1), "auction"); eq(M.Get(db, 2), nil); eq(M.Source(db, 2), "manual")
end)

test("auto-mark: marks from before auto-marking count as manual", function()
    local db = { marks = { [1] = "auction" } }
    eq(M.Source(db, 1), "manual"); eq(M.IsAuto(db, 1), false)
    eq(M.ApplyRules(db, { grey(1, 50) }, ON), 0)
    eq(M.Get(db, 1), "auction")
end)

test("auto-mark: clicking an auto mark makes it yours", function()
    local db = {}
    M.ApplyRules(db, { grey(1, 50) }, ON)
    M.SetManual(db, 1, M.Cycle(M.Get(db, 1), false))           -- vendor -> none
    eq(M.Get(db, 1), nil); eq(M.Source(db, 1), "manual")
    eq(M.ApplyRules(db, { grey(1, 50) }, ON), 0)
    eq(M.Get(db, 1), nil)
end)

test("auto-mark: ignored items are left alone", function()
    local db = {}
    eq(M.ApplyRules(db, { grey(1, 50) }, ON, { [1] = true }), 0)
    eq(M.Get(db, 1), nil)
end)

test("auto-mark: manual marks only are passed to alerts", function()
    local db = {}
    M.ApplyRules(db, { { itemID = 2, quality = 2, vendor = 9, rec = "auction" } }, ON)
    M.SetManual(db, 3, "vendor")
    M.SetManual(db, 4, nil)
    local m = M.ManualMarks(db)
    eq(m[2], nil); eq(m[3], "vendor"); eq(m[4], nil)
end)

test("auto-mark: prune drops sources (and manual clears) with the item", function()
    local db = {}
    M.ApplyRules(db, { grey(1, 50) }, ON)
    M.SetManual(db, 2, nil)
    M.SetManual(db, 3, "vendor")
    eq(M.Prune(db, { [3] = true }), 1)
    eq(M.Source(db, 1), nil); eq(db.markSource[2], nil); eq(M.Source(db, 3), "manual")
end)

test("auto-mark: rule inputs merge stacks and skip pricing bound items", function()
    local entries = {
        { itemID = 1, quality = 0, count = 3, link = "L1" },
        { itemID = 1, quality = 0, count = 2 },
        { itemID = 5, quality = 2, count = 1, bound = true },
        { itemID = 5, quality = 2, count = 1 },
    }
    local asked = {}
    local items = M.RuleInputs(entries, function(id) return id * 10 end,
        function(id, vendor, count) asked[id] = count; return "auction" end)
    eq(#items, 2)
    eq(items[1].count, 5); eq(items[1].vendor, 10); eq(items[1].rec, "auction"); eq(asked[1], 5)
    eq(items[2].bound, true); eq(items[2].rec, nil); eq(asked[5], nil)
end)

test("auto-mark: tools are never marked, and an old auto mark on one is removed", function()
    local db = {}
    local pole = { itemID = 6256, quality = 1, vendor = 4, rec = "auction" }
    M.ApplyRules(db, { pole }, ON)
    eq(M.Get(db, 6256), "auction")                               -- what the first version did
    pole.tool = true
    eq(M.ApplyRules(db, { pole }, ON), 1)
    eq(M.Get(db, 6256), nil); eq(M.Source(db, 6256), nil)
    eq(M.AutoKind(grey(1, 50, { tool = true }), ON), nil)
end)

test("auto-mark: tool detection", function()
    eq(M.IsTool(2901), true)                  -- Mining Pick by ID
    eq(M.IsTool(6256, 2, 20), true)           -- any fishing pole
    eq(M.IsTool(999, 19, 0), true)            -- profession equipment
    eq(M.IsTool(999, 2, 7), false)            -- a sword
    eq(M.IsTool(999, nil, nil), false)
end)

test("auto-mark: only items gained this session get a new Auction mark", function()
    local db = {}
    local carried = { itemID = 10, quality = 2, vendor = 9, rec = "auction" }
    local looted = { itemID = 11, quality = 2, vendor = 9, rec = "auction" }
    eq(M.ApplyRules(db, { carried, looted }, ON, nil, { [11] = true }), 1)
    eq(M.Get(db, 10), nil); eq(M.Get(db, 11), "auction")
end)

test("auto-mark: greys already in the bags still get the junk mark", function()
    local db = {}
    eq(M.ApplyRules(db, { grey(1, 50) }, ON, nil, {}), 1)
    eq(M.Get(db, 1), "vendor")
end)

test("auto-mark: existing auto marks are re-checked even when not new", function()
    local db = {}
    M.ApplyRules(db, { { itemID = 11, quality = 2, vendor = 9, rec = "auction" } }, ON, nil, { [11] = true })
    eq(M.ApplyRules(db, { { itemID = 11, quality = 2, vendor = 9, rec = nil } }, ON, nil, {}), 1)
    eq(M.Get(db, 11), nil)
end)

test("auto-mark: rule inputs carry the tool flag", function()
    local items = M.RuleInputs({ { itemID = 6256, quality = 1, count = 1 }, { itemID = 5, quality = 2, count = 1 } },
        function() return 4 end, nil, function(id) return id == 6256 end)
    eq(items[1].tool, true); eq(items[2].tool, nil)
end)
