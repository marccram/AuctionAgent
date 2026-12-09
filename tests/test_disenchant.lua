local D, P = AA.Disenchant, AA.Prices
local M = D.MAT
local ARMOR, WEAPON = D.CLASS_ARMOR, D.CLASS_WEAPON

local function prices(t) return function(id) return t[id] end end

test("disenchant: only green-to-epic weapons and armor in the table", function()
    eq(D.Yield(2, 0, 20), nil)          -- consumable
    eq(D.Yield(1, ARMOR, 20), nil)      -- white
    eq(D.Yield(5, ARMOR, 60), nil)      -- legendary
    eq(D.Yield(2, ARMOR, 4), nil)       -- below the first bracket
    eq(D.Yield(2, ARMOR, nil), nil)
    assert(D.Yield(2, ARMOR, 5)); assert(D.Yield(3, WEAPON, 60)); assert(D.Yield(4, ARMOR, 60))
end)

test("disenchant: brackets pick the right materials", function()
    eq(D.Yield(2, ARMOR, 15)[1][1], M.strangeDust)
    eq(D.Yield(2, ARMOR, 26)[1][1], M.soulDust)
    eq(D.Yield(2, ARMOR, 58)[1][1], M.illusionDust)
    eq(D.Yield(3, ARMOR, 33)[1][1], M.smallGlowing)
    eq(D.Yield(4, ARMOR, 60)[1][1], M.nexus)
end)

test("disenchant: uncommon weapons swap dust and essence chances", function()
    local a, w = D.Yield(2, ARMOR, 30), D.Yield(2, WEAPON, 30)
    eq(a[1][2], 0.75); eq(a[2][2], 0.20)
    eq(w[1][2], 0.20); eq(w[2][2], 0.75)
    eq(w[3][2], 0.05)
    eq(D.Yield(2, ARMOR, 30)[1][2], 0.75)   -- the table itself was not changed
    eq(D.Yield(3, WEAPON, 30)[1][2], 1)     -- rares are not swapped
end)

test("disenchant: every bracket's chances add up to 1", function()
    for q, rows in pairs(D.TABLE) do
        for _, row in ipairs(rows) do
            local sum = 0
            for _, e in ipairs(row[3]) do sum = sum + e[2]; assert(e[3] <= e[4]) end
            assert(math.abs(sum - 1) < 1e-9, ("quality %d, %d-%d sums to %s"):format(q, row[1], row[2], sum))
        end
    end
end)

test("disenchant: value is chance x average quantity x price after the AH cut", function()
    -- 26-30 green armor: 75% 1-2 soul dust, 20% 1-2 greater astral, 5% 1 large glimmering
    local y = D.Yield(2, ARMOR, 28)
    local v, missing = D.Value(y, prices({ [M.soulDust] = 1000, [M.greaterAstral] = 4000, [M.largeGlimmering] = 10000 }))
    -- net 950 / 3800 / 9500: 0.75*1.5*950 + 0.2*1.5*3800 + 0.05*1*9500 = 1068.75 + 1140 + 475
    eq(v, 2683); eq(missing, 0)
end)

test("disenchant: missing prices", function()
    local y = D.Yield(2, ARMOR, 28)
    eq(D.Value(y, prices({ [M.greaterAstral] = 4000 })), nil)        -- main material unpriced
    local v, missing = D.Value(y, prices({ [M.soulDust] = 1000 }))
    eq(v, 1068); eq(missing, 2)                                       -- minor ones count as 0
    eq(D.Value(nil, prices({})), nil)
end)

test("disenchant: beats the best other choice by the minimum profit", function()
    local s = { minProfitCopper = 1000 }
    eq(D.Beats(5000, 1000, 3000, s), true)            -- 2000 over the AH
    eq(D.Beats(3500, 1000, 3000, s), false)           -- only 500 over the AH
    eq(D.Beats(2500, 1000, nil, s), true)             -- no AH data: vs vendor
    local ok, gain = D.Beats(1500, 1000, nil, s)
    eq(ok, false); eq(gain, 500)
    eq(D.Beats(nil, 1000, nil, s), false)
    eq(D.Beats(2000, nil, nil, s), true)              -- no vendor price known: vs 0
end)

test("disenchant: evaluate compares with AH net and vendor", function()
    local info = { quality = 3, classID = ARMOR, ilvl = 33 }   -- 1 small glowing shard
    local pr = prices({ [M.smallGlowing] = 20000 })             -- net 19000
    local s = { minProfitCopper = 1000 }
    -- AH value 10000 for this item, vendor 2000
    local eval = P.Evaluate({ market = 10000, t = 0 }, 2000, 1, 0, s)
    local r = D.Evaluate(info, eval, false, pr, s)
    eq(r.value, 19000); eq(r.beats, true)
    eq(r.gain, 19000 - (eval.profit + 2000))
    -- the same item at a high AH price: auction wins
    eval = P.Evaluate({ market = 40000, t = 0 }, 2000, 1, 0, s)
    eq(D.Evaluate(info, eval, false, pr, s).beats, false)
    -- soulbound: the AH does not count, only vendor
    eq(D.Evaluate(info, eval, true, pr, s).beats, true)
    -- no AH data for the item at all: vs vendor
    eq(D.Evaluate(info, P.Evaluate(nil, 2000, 1, 0, s), true, pr, s).beats, true)
    -- not disenchantable or no material price
    eq(D.Evaluate({ quality = 1, classID = ARMOR, ilvl = 33 }, eval, false, pr, s), nil)
    eq(D.Evaluate(info, eval, false, prices({}), s), nil)
    eq(D.Evaluate(nil, eval, false, pr, s), nil)
end)

test("disenchant: mode setting", function()
    eq(D.Enabled("known", true), true); eq(D.Enabled("known", false), false)
    eq(D.Enabled("always", false), true); eq(D.Enabled("off", true), false)
    eq(D.Enabled(nil, true), true)
end)

test("disenchant: all materials listed once", function()
    local all = D.AllMats()
    local n = 0
    for _ in pairs(D.MAT) do n = n + 1 end
    eq(#all, n)
end)
