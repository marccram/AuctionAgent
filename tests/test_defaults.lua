-- The shipped defaults. The pure-logic tests that follow pin their own settings (see run.lua).
local P = AA.Prices

test("defaults: shipped pricing defaults", function()
    eq(P.DEFAULTS.strategy, "match")
    eq(P.DEFAULTS.duration, 8)
    eq(P.DEFAULTS.marginThreshold, 0.5)
end)

test("defaults: match strategy suggests the market value; 8h deposit is a fifth of vendor value", function()
    eq(P.SuggestPrice(990, 1000, 100), 1000)
    eq(P.Deposit(10000, 1), 2000)    -- 8h = 20% (assumed linear from the measured 24h = 60%)
end)

-- Core.lua needs the game to load, so its defaults are read from the source.
test("defaults: auto-marking is on, selling without a click is off", function()
    local f = assert(io.open("AuctionAgent/Core.lua"))
    local src = f:read("*a"); f:close()
    eq(src:match("\n%s*autoMarkJunk = (%a+)"), "true")
    eq(src:match("\n%s*autoMarkMargin = (%a+)"), "true")
    eq(src:match("\n%s*autoSellMarked = (%a+)"), "false")
    eq(src:match("\n%s*batchPost = (%a+)"), "false")
end)
