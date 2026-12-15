local ADDON, AA = ...

-- /aa check: one command that tests everything AuctionAgent relies on in the live client
-- (APIs, events, frames, bag data, tooltips, the AH and its deposits), compares the result
-- with the previous run, and shows one copyable report. Run it after every game patch, with
-- the Auction House and your bags open and a few tradable items in your bags.
--
-- The top half of this file is pure (report building, deposit expectations, diffing) and is
-- unit tested. The bottom half reads the live client; every probe is wrapped so a broken
-- API turns into a FAIL line instead of a Lua error.

local C, P = AA.Compat, AA.Prices
local K = {}
AA.Check = K

-- APIs the addon calls. Missing one of these breaks a feature.
-- Must equal "## Interface:" in AuctionAgent.toc (tests/test_check.lua enforces it).
K.TOC_INTERFACE = 16001

-- Keep in step with the code: add an API here when the addon starts calling it.
K.REQUIRED_APIS = {
    "C_AuctionHouse.SendSearchQuery", "C_AuctionHouse.MakeItemKey",
    "C_AuctionHouse.ReplicateItems", "C_AuctionHouse.GetNumReplicateItems",
    "C_AuctionHouse.GetReplicateItemInfo",
    "C_AuctionHouse.GetNumCommoditySearchResults", "C_AuctionHouse.GetCommoditySearchResultInfo",
    "C_AuctionHouse.GetNumItemSearchResults", "C_AuctionHouse.GetItemSearchResultInfo",
    "C_AuctionHouse.PostItem", "C_AuctionHouse.PostCommodity",
    "C_AuctionHouse.GetItemCommodityStatus",
    "C_AuctionHouse.CalculateItemDeposit", "C_AuctionHouse.CalculateCommodityDeposit",
    "C_AuctionHouse.IsThrottledMessageSystemReady",
    "C_Container.GetContainerNumSlots", "C_Container.GetContainerItemInfo", "C_Container.UseContainerItem",
    "C_Item.GetItemInfo", "C_Item.GetItemInfoInstant", "C_Item.IsBound",
    "ItemLocation.CreateFromBagAndSlot",
    "TooltipDataProcessor.AddTooltipPostCall", "Enum.TooltipDataType.Item", "C_TooltipInfo.GetBagItem",
    "C_TooltipInfo.GetItemByID",
    "Settings.RegisterCanvasLayoutCategory", "Settings.RegisterAddOnCategory", "Settings.OpenToCategory",
    "C_AddOns.IsAddOnLoaded", "C_AddOns.GetAddOnMetadata",
    "C_Timer.After", "C_Timer.NewTicker",
    "hooksecurefunc", "GetBuildInfo", "GetNormalizedRealmName", "UnitFactionGroup",
    "StaticPopup_Show", "GetCursorInfo", "ClearCursor",
}

-- Used when present (or not used yet); absent on this client when the addon was written.
-- A change either way is worth knowing about (the addon may want to switch to it).
K.OPTIONAL_APIS = {
    "C_AuctionHouse.SearchForItemKeys", "C_AuctionHouse.GetBrowseResults", "C_AuctionHouse.HasFullBrowseResults",
    "C_Item.GetItemSellPrice", "C_AuctionHouse.GetAuctionHouseDuration", "GetItemInfo",
    "Enum.TooltipDataLineType.SellPrice",
    "C_Item.GetItemNameByID",
    "issecretvalue", "issecrettable", "canaccessvalue", "hasanysecretvalues", "C_Secrets",
}

-- Every event the addon registers.
K.EVENTS = {
    "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_ENABLED", "BAG_UPDATE_DELAYED",
    "MERCHANT_SHOW", "MERCHANT_CLOSED",
    "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "REPLICATE_ITEM_LIST_UPDATE",
    "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED",
    "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
    "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED",
    "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_FAILURE",
    "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_POST_ERROR",
}

-- Fields of C_Container.GetContainerItemInfo the addon reads.
K.BAG_FIELDS = { "itemID", "hyperlink", "stackCount", "isBound", "hasNoValue", "quality", "itemName", "iconFileID" }

-- Listing durations: hours -> the enum CalculateDeposit/Post take.
K.DURATIONS = { { hours = 2, enum = 1 }, { hours = 8, enum = 2 }, { hours = 24, enum = 3 } }

K.AH_MODES = { "ItemSell", "CommoditiesSell" }

---------------------------------------------------------------------------
-- Pure part
---------------------------------------------------------------------------

local ORDER = { FAIL = 1, WARN = 2, SKIP = 3, ok = 4 }

function K.NewReport()
    return { results = {}, details = {}, snap = { status = {}, apis = {} } }
end

-- status: "ok" | "WARN" | "FAIL" | "SKIP". id is a stable short name used for diffing.
function K.Add(r, id, status, msg)
    r.results[#r.results + 1] = { id = id, status = status, msg = msg }
    r.snap.status[id] = status
end

function K.Detail(r, fmt, ...)
    local ok, s = pcall(string.format, fmt, ...)
    r.details[#r.details + 1] = ok and s or tostring(fmt)
end

function K.Counts(r)
    local n = { FAIL = 0, WARN = 0, SKIP = 0, ok = 0 }
    for _, x in ipairs(r.results) do n[x.status] = (n[x.status] or 0) + 1 end
    return n
end

-- What the shipped deposit model (Prices.DEFAULTS, ignoring anything learned in play)
-- predicts for one listing.
function K.ExpectedDeposit(vendor, qty, hours)
    return P.Deposit(vendor, qty, { duration = hours })
end

-- Compare a list of server deposit readings { name, vendor, qty, hours, actual } with the
-- model. Returns the list of mismatching readings, each with .expected filled in.
function K.DepositMismatches(readings)
    local bad = {}
    for _, x in ipairs(readings) do
        x.expected = K.ExpectedDeposit(x.vendor, x.qty, x.hours)
        if x.actual ~= x.expected then bad[#bad + 1] = x end
    end
    return bad
end

-- Choose up to `max` deposit samples from candidates { status = 1|2, ... }, half
-- commodities (status 2) and half regular items, topping up from either kind when the
-- bags hold too few of one. Keeps bag order within each kind.
function K.PickDepositSamples(cands, max)
    local com, reg = {}, {}
    for _, c in ipairs(cands) do
        if c.status == 2 then com[#com + 1] = c else reg[#reg + 1] = c end
    end
    local half = math.floor(max / 2)
    local nReg = math.min(#reg, math.max(half, max - #com))
    local nCom = math.min(#com, max - nReg)
    local out = {}
    for i = 1, nCom do out[#out + 1] = com[i] end
    for i = 1, nReg do out[#out + 1] = reg[i] end
    return out
end

local function keys(t)
    local out = {}
    for k in pairs(t or {}) do out[#out + 1] = k end
    table.sort(out, function(a, b) return tostring(a) < tostring(b) end)
    return out
end

-- Differences between the previous snapshot and this one, as readable lines.
function K.Diff(old, new)
    local out = {}
    if type(old) ~= "table" then return out end
    local function add(fmt, ...) out[#out + 1] = fmt:format(...) end
    if old.build ~= new.build then add("client build %s -> %s", tostring(old.build), tostring(new.build)) end
    if old.toc ~= new.toc then add("client interface %s -> %s", tostring(old.toc), tostring(new.toc)) end
    if old.version ~= new.version then add("addon version %s -> %s", tostring(old.version), tostring(new.version)) end
    local ids = {}
    for _, k in ipairs(keys(old.status)) do ids[k] = true end
    for _, k in ipairs(keys(new.status)) do ids[k] = true end
    for _, id in ipairs(keys(ids)) do
        local a, b = (old.status or {})[id], new.status[id]
        -- a skipped check says nothing about whether it changed; a new check that passes is noise
        if a ~= b and b ~= nil and b ~= "SKIP" and a ~= "SKIP" and not (a == nil and b == "ok") then
            add("%s: %s -> %s", id, tostring(a or "new"), tostring(b))
        end
    end
    for _, path in ipairs(keys(new.apis)) do
        local a, b = (old.apis or {})[path], new.apis[path]
        if a ~= nil and a ~= b then add("%s %s", path, b and "appeared" or "disappeared") end
    end
    for _, f in ipairs({ "bagFields", "ahModes", "ahChildren" }) do
        if old[f] and new[f] and old[f] ~= new[f] then add("%s changed:\n    was %s\n    now %s", f, old[f], new[f]) end
    end
    return out
end

-- The snapshot to save: AH-only data from an earlier run is kept when this run had no AH.
function K.Merge(old, new)
    if type(old) == "table" and not new.ahModes then
        new.ahModes, new.ahChildren = old.ahModes, old.ahChildren
        for id, st in pairs(old.status or {}) do
            if new.status[id] == "SKIP" or new.status[id] == nil then new.status[id] = st end
        end
    end
    return new
end

function K.Format(r, old, header)
    local lines = {}
    local function add(s) lines[#lines + 1] = s end
    for _, h in ipairs(header or {}) do add(h) end
    local n = K.Counts(r)
    add(("Result: %d FAIL, %d WARN, %d skipped, %d ok"):format(n.FAIL, n.WARN, n.SKIP, n.ok))
    add("")
    local sorted = {}
    for i, x in ipairs(r.results) do sorted[i] = x; x.i = i end
    table.sort(sorted, function(a, b)
        local oa, ob = ORDER[a.status] or 9, ORDER[b.status] or 9
        if oa ~= ob then return oa < ob end
        return a.i < b.i
    end)
    for _, x in ipairs(sorted) do
        add(("%-4s  %-14s %s"):format(x.status, x.id, x.msg))
    end
    add("")
    if type(old) == "table" then
        local d = K.Diff(old, r.snap)
        add(("== Changes since last check (%s, build %s) =="):format(tostring(old.when), tostring(old.build)))
        if #d == 0 then add("(none)") end
        for _, s in ipairs(d) do add(s) end
    else
        add("== Changes since last check ==")
        add("(first run: this one becomes the baseline)")
    end
    if #r.details > 0 then
        add("")
        add("== Details ==")
        for _, s in ipairs(r.details) do add(s) end
    end
    return table.concat(lines, "\n")
end

---------------------------------------------------------------------------
-- Live client probes
---------------------------------------------------------------------------

local function describe(v)
    local t = type(v)
    if C.IsSecret(v) then return t .. "(SECRET)" end
    if t == "string" then return '"' .. v:sub(1, 30) .. '"' end
    if t == "number" or t == "boolean" or t == "nil" then return tostring(v) end
    return t
end

local function ahOpen()
    local ah = _G.AuctionHouseFrame
    return ah ~= nil and ah:IsShown()
end

-- All bag items as { bag, slot, info }.
local function bagItems()
    local list = {}
    AA.Debug.EachBagItem(1000, function(bag, slot, info) list[#list + 1] = { bag = bag, slot = slot, info = info } end)
    return list
end

local function tradable(x)
    local i = x.info
    return not i.isBound and not i.hasNoValue and C.SafeNumber(i.itemID) ~= nil
end

local probes = {}

probes[#probes + 1] = function(r)
    -- This client does not expose "Interface" through GetAddOnMetadata (it returns nil), so
    -- fall back to the copy above, which a unit test keeps equal to the .toc.
    local tocAddon = tonumber((select(2, C.Call("C_AddOns.GetAddOnMetadata", ADDON, "Interface"))))
        or K.TOC_INTERFACE
    if not r.snap.toc then
        K.Add(r, "interface", "WARN", "GetBuildInfo gave no interface number")
    elseif tocAddon ~= r.snap.toc then
        K.Add(r, "interface", "WARN", ("client is %d, AuctionAgent.toc says %d (bump ## Interface once the rest passes)")
            :format(r.snap.toc, tocAddon))
    else
        K.Add(r, "interface", "ok", "TOC interface " .. tostring(tocAddon) .. " matches the client")
    end
end

probes[#probes + 1] = function(r)
    local missing = {}
    for _, path in ipairs(K.REQUIRED_APIS) do
        local present = C.Resolve(path) ~= nil
        r.snap.apis[path] = present
        if not present then missing[#missing + 1] = path end
    end
    if #missing > 0 then
        K.Add(r, "apis", "FAIL", ("%d required APIs missing: %s"):format(#missing, table.concat(missing, ", ")))
    else
        K.Add(r, "apis", "ok", ("all %d required APIs present"):format(#K.REQUIRED_APIS))
    end
    local present = {}
    for _, path in ipairs(K.OPTIONAL_APIS) do
        local v = C.Resolve(path)
        r.snap.apis[path] = v ~= nil
        if v ~= nil then present[#present + 1] = path end
    end
    K.Detail(r, "Optional APIs present: %s", #present > 0 and table.concat(present, ", ") or "(none)")
end

probes[#probes + 1] = function(r)
    local f = CreateFrame("Frame")
    local bad = {}
    for _, e in ipairs(K.EVENTS) do
        if not pcall(f.RegisterEvent, f, e) then bad[#bad + 1] = e end
    end
    f:UnregisterAllEvents()
    if #bad > 0 then
        K.Add(r, "events", "FAIL", "client rejects: " .. table.concat(bad, ", "))
    else
        K.Add(r, "events", "ok", ("all %d events register"):format(#K.EVENTS))
    end
end

probes[#probes + 1] = function(r, items)
    if #items == 0 then
        K.Add(r, "bag-data", "SKIP", "bags are empty: put a few tradable items in your bags")
        return
    end
    local seen, secret = {}, {}
    for _, x in ipairs(items) do
        for k, v in pairs(x.info) do
            seen[k] = true
            if C.IsSecret(v) then secret[k] = true end
        end
    end
    local missing = {}
    for _, f in ipairs(K.BAG_FIELDS) do if not seen[f] then missing[#missing + 1] = f end end
    r.snap.bagFields = table.concat(keys(seen), ",")
    K.Detail(r, "Bag item fields: %s", r.snap.bagFields)
    local sec = keys(secret)
    if #missing > 0 then
        K.Add(r, "bag-data", "FAIL", "GetContainerItemInfo no longer returns: " .. table.concat(missing, ", "))
    elseif #sec > 0 then
        K.Add(r, "bag-data", "FAIL", "secret values in bag item fields: " .. table.concat(sec, ", "))
    else
        K.Add(r, "bag-data", "ok", ("%d bag items, all expected fields, no secret values"):format(#items))
    end
end

probes[#probes + 1] = function(r, items)
    local priced, unpriced, tried = 0, {}, 0
    for _, x in ipairs(items) do
        if tradable(x) and tried < 20 then
            tried = tried + 1
            local v = C.GetVendorPrice(x.info.itemID)
            if v and v > 0 then priced = priced + 1 else unpriced[#unpriced + 1] = tostring(x.info.itemName or x.info.itemID) end
        end
    end
    if tried == 0 then
        K.Add(r, "vendor-price", "SKIP", "no tradable items with vendor value in bags")
    elseif priced == 0 then
        K.Add(r, "vendor-price", "FAIL", ("no vendor price for any of %d items (tooltip Sell Price line missing or moved?)"):format(tried))
    elseif #unpriced > 0 then
        K.Add(r, "vendor-price", "WARN", ("%d of %d items had no vendor price (uncached? run again): %s")
            :format(#unpriced, tried, table.concat(unpriced, ", ")))
    else
        K.Add(r, "vendor-price", "ok", ("vendor price read for %d items"):format(tried))
    end
    -- Items vendors refuse (hasNoValue) must read as 0, whatever C_Item.GetItemInfo claims.
    local refused, leaked = 0, {}
    for _, x in ipairs(items) do
        local i = x.info
        if i.hasNoValue and not i.isBound and C.SafeNumber(i.itemID) then
            refused = refused + 1
            local v = C.GetVendorPrice(i.itemID)
            if v and v > 0 then leaked[#leaked + 1] = ("%s=%dc"):format(tostring(i.itemName or i.itemID), v) end
        end
    end
    if #leaked > 0 then
        K.Add(r, "no-vendor-value", "FAIL", ("%d of %d items vendors refuse still read a vendor price: %s")
            :format(#leaked, refused, table.concat(leaked, ", ")))
    elseif refused > 0 then
        K.Add(r, "no-vendor-value", "ok", ("%d items vendors refuse read as no vendor value"):format(refused))
    end
    local x
    for _, y in ipairs(items) do if tradable(y) then x = y break end end
    if x then
        local vals = { pcall(C_Item.GetItemInfo, x.info.itemID) }
        local parts = {}
        for j = 2, math.min(#vals, 18) do parts[#parts + 1] = (j - 1) .. ":" .. describe(vals[j]) end
        K.Detail(r, "C_Item.GetItemInfo(%s) -> %s", tostring(x.info.itemID), table.concat(parts, " "))
    end
end

probes[#probes + 1] = function(r, items)
    local checked, mismatch = 0, {}
    for _, x in ipairs(items) do
        if checked >= 10 then break end
        checked = checked + 1
        local ok, b = C.Call("C_Item.IsBound", ItemLocation:CreateFromBagAndSlot(x.bag, x.slot))
        if not ok or C.IsSecret(b) or (b == true) ~= (x.info.isBound == true) then
            mismatch[#mismatch + 1] = ("%s (IsBound=%s, info.isBound=%s)"):format(tostring(x.info.itemName), describe(b), describe(x.info.isBound))
        end
    end
    if checked == 0 then
        K.Add(r, "soulbound", "SKIP", "bags are empty")
    elseif #mismatch > 0 then
        K.Add(r, "soulbound", "WARN", "C_Item.IsBound disagrees with bag info: " .. table.concat(mismatch, "; "))
    else
        K.Add(r, "soulbound", "ok", ("bound state consistent for %d items"):format(checked))
    end
end

probes[#probes + 1] = function(r, items)
    local x = items[1]
    if not x then K.Add(r, "tooltip-data", "SKIP", "bags are empty") return end
    local ok, data = C.Call("C_TooltipInfo.GetBagItem", x.bag, x.slot)
    if ok and type(data) == "table" and type(data.lines) == "table" and #data.lines > 0 then
        K.Add(r, "tooltip-data", "ok", ("C_TooltipInfo.GetBagItem returns %d lines, type %s"):format(#data.lines, describe(data.type)))
    else
        K.Add(r, "tooltip-data", "FAIL", ("C_TooltipInfo.GetBagItem -> ok=%s %s"):format(tostring(ok), describe(data)))
    end
end

probes[#probes + 1] = function(r)
    local frames = { _G.ContainerFrameCombinedBags }
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do frames[#frames + 1] = _G["ContainerFrame" .. i] end
    local usable, shown, button = 0, false, nil
    for _, f in ipairs(frames) do
        if f and f.EnumerateValidItems then
            usable = usable + 1
            if f:IsShown() then
                shown = true
                if not button then
                    pcall(function() for _, b in f:EnumerateValidItems() do button = b break end end)
                end
            end
        end
    end
    local hasCombined = _G.ContainerFrameCombinedBags ~= nil
    K.Detail(r, "Bag frames: ContainerFrameCombinedBags=%s, frames with EnumerateValidItems=%d, any shown=%s",
        tostring(hasCombined), usable, tostring(shown))
    if usable == 0 then
        K.Add(r, "bag-frames", "FAIL", "no bag frame has EnumerateValidItems (marks and alert borders will not draw)")
    elseif not shown then
        K.Add(r, "bag-frames", "SKIP", ("%d bag frames found; open your bags to check the item buttons"):format(usable))
    elseif not button then
        K.Add(r, "bag-frames", "WARN", "bags are open but no item button was enumerated")
    else
        local need = {}
        for _, m in ipairs({ "GetID", "HookScript", "CreateFontString" }) do
            if type(button[m]) ~= "function" then need[#need + 1] = m end
        end
        if type(button.GetBagID) ~= "function" and not pcall(function() return button:GetParent():GetID() end) then
            need[#need + 1] = "GetBagID"
        end
        if #need > 0 then
            K.Add(r, "bag-frames", "FAIL", "bag item buttons lack: " .. table.concat(need, ", "))
        else
            K.Add(r, "bag-frames", "ok", "bag item buttons can be hooked and marked")
        end
    end
end

probes[#probes + 1] = function(r)
    if _G.MerchantFrame and _G.MerchantFrame.GetFrameLevel then
        K.Add(r, "merchant", "ok", "MerchantFrame present")
    else
        K.Add(r, "merchant", "FAIL", "MerchantFrame missing (the Sell marked button anchors to it)")
    end
end

probes[#probes + 1] = function(r)
    local problems = {}
    if AA.SellPanel and AA.SellPanel.createFailed then problems[#problems + 1] = "the Sell panel failed to build this session" end
    if not (AA.OptionsUI and AA.OptionsUI.Open) then problems[#problems + 1] = "options UI module missing" end
    if #problems > 0 then
        K.Add(r, "addon-state", "FAIL", table.concat(problems, "; "))
    else
        K.Add(r, "addon-state", "ok", "no internal failures recorded this session")
    end
end

-- Auction House probes (skipped when it is closed)

local function ahFrame(r)
    local ah = _G.AuctionHouseFrame
    local okM, mode = pcall(ah.GetDisplayMode, ah)
    local dm = _G.AuctionHouseFrameDisplayMode
    if type(dm) ~= "table" then
        K.Add(r, "ah-frame", "FAIL", "AuctionHouseFrameDisplayMode missing (the Sell panel cannot tell when the Sell tab is active)")
        return
    end
    local miss = {}
    for _, m in ipairs(K.AH_MODES) do if dm[m] == nil then miss[#miss + 1] = m end end
    r.snap.ahModes = table.concat(keys(dm), ",")
    local kids = {}
    for k, v in pairs(ah) do
        if type(k) == "string" and type(v) == "table" and v.GetObjectType then kids[#kids + 1] = k end
    end
    table.sort(kids)
    r.snap.ahChildren = table.concat(kids, ",")
    K.Detail(r, "AH display modes: %s", r.snap.ahModes)
    if not okM then
        K.Add(r, "ah-frame", "FAIL", "AuctionHouseFrame:GetDisplayMode() errors: " .. tostring(mode))
    elseif #miss > 0 then
        K.Add(r, "ah-frame", "FAIL", "display modes gone: " .. table.concat(miss, ", "))
    else
        K.Add(r, "ah-frame", "ok", "AH frame, display modes and GetDisplayMode work")
    end
end

local function ahThrottle(r)
    local ok, ready = C.Call("C_AuctionHouse.IsThrottledMessageSystemReady")
    if ok and type(ready) == "boolean" then
        K.Add(r, "ah-throttle", "ok", "IsThrottledMessageSystemReady -> " .. tostring(ready))
    else
        K.Add(r, "ah-throttle", "FAIL", ("IsThrottledMessageSystemReady -> ok=%s %s"):format(tostring(ok), describe(ready)))
    end
end

local function ahDeposit(r, items)
    -- Candidates: one per itemID, with a vendor price and a commodity status.
    local cands, statusBad, seen = {}, {}, {}
    for _, x in ipairs(items) do
        local id = tradable(x) and x.info.itemID
        if id and not seen[id] then
            seen[id] = true
            local vendor = C.GetVendorPrice(id)
            if vendor then
                local loc = ItemLocation:CreateFromBagAndSlot(x.bag, x.slot)
                local _, status = C.Call("C_AuctionHouse.GetItemCommodityStatus", loc)
                if status ~= 1 and status ~= 2 then statusBad[#statusBad + 1] = ("%s=%s"):format(tostring(x.info.itemName), describe(status)) end
                cands[#cands + 1] = { x = x, id = id, vendor = vendor, loc = loc, status = status }
            end
        end
    end
    local picked = K.PickDepositSamples(cands, 8)
    local n, regular = #picked, 0
    local readings = {}
    for _, c in ipairs(picked) do
        if c.status ~= 2 then regular = regular + 1 end
        local qty = C.SafeNumber(c.x.info.stackCount) or 1
        for _, d in ipairs(K.DURATIONS) do
            for _, q in ipairs(qty > 1 and { 1, qty } or { 1 }) do
                local ok, dep
                if c.status == 2 then
                    ok, dep = C.Call("C_AuctionHouse.CalculateCommodityDeposit", c.id, d.enum, q)
                else
                    ok, dep = C.Call("C_AuctionHouse.CalculateItemDeposit", c.loc, d.enum, q)
                end
                readings[#readings + 1] = { name = tostring(c.x.info.itemName), id = c.id, status = c.status,
                    vendor = c.vendor, qty = q, hours = d.hours, actual = ok and C.SafeNumber(dep) or nil,
                    raw = ok and describe(dep) or ("error " .. tostring(dep)) }
            end
        end
    end
    if #statusBad > 0 then
        K.Add(r, "ah-commodity", "FAIL", "GetItemCommodityStatus not 1/2: " .. table.concat(statusBad, ", "))
    elseif n > 0 then
        K.Add(r, "ah-commodity", "ok", ("commodity status read for %d items"):format(n))
    end
    if n == 0 then
        K.Add(r, "ah-deposit", "SKIP", "no tradable items with a vendor price in bags")
        return
    end
    local unread = {}
    local valid = {}
    for _, x in ipairs(readings) do
        if x.actual then valid[#valid + 1] = x else unread[#unread + 1] = x end
    end
    local bad = K.DepositMismatches(valid)
    K.Detail(r, "Deposit readings (vendor x qty @ hours: server / model):")
    for _, x in ipairs(readings) do
        K.Detail(r, "  %s (id %s, status %s) %dc x%d @%dh: %s / %s%s", x.name, tostring(x.id), describe(x.status),
            x.vendor, x.qty, x.hours, x.actual and tostring(x.actual) or x.raw,
            tostring(x.expected or K.ExpectedDeposit(x.vendor, x.qty, x.hours)),
            (x.actual and x.expected and x.actual ~= x.expected) and "  <-- MISMATCH" or "")
    end
    if #unread == #readings then
        K.Add(r, "ah-deposit", "FAIL", "the AH returned no deposit numbers (see details)")
    elseif #bad > 0 then
        K.Add(r, "ah-deposit", "FAIL", ("deposit model wrong for %d of %d readings (Prices.lua deposit formula)"):format(#bad, #valid))
    elseif #unread > 0 then
        K.Add(r, "ah-deposit", "WARN", ("%d of %d deposit readings failed (see details)"):format(#unread, #readings))
    else
        K.Add(r, "ah-deposit", "ok", ("deposit model matches the server on %d readings%s"):format(#valid,
            regular == 0 and " (commodities only: put a piece of tradable gear in your bags to cover regular items)"
                or (" (%d commodities, %d regular items)"):format(n - regular, regular)))
    end
end

local function ahReplicate(r)
    local _, n = C.Call("C_AuctionHouse.GetNumReplicateItems")
    n = C.SafeNumber(n)
    if not n or n == 0 then
        K.Add(r, "ah-snapshot", "SKIP", "no AH snapshot in the client yet (run /aa scan, then /aa check again to include it)")
        return
    end
    local vals = { C.Call("C_AuctionHouse.GetReplicateItemInfo", 0) }
    local ok = table.remove(vals, 1)
    local parts = {}
    for j = 1, math.min(#vals, 20) do parts[#parts + 1] = j .. ":" .. describe(vals[j]) end
    K.Detail(r, "GetReplicateItemInfo(0) of %d -> %s", n, table.concat(parts, " "))
    local problems = {}
    if not ok then problems[#problems + 1] = "call errors" end
    if ok then
        if #vals < 18 then problems[#problems + 1] = ("%d returns, expected 18"):format(#vals) end
        if not C.SafeNumber(vals[3]) then problems[#problems + 1] = "3 (count) not a number" end
        if not C.SafeNumber(vals[10]) then problems[#problems + 1] = "10 (buyout) not a number" end
        if not C.SafeNumber(vals[17]) then problems[#problems + 1] = "17 (itemID) not a number" end
    end
    if #problems > 0 then
        K.Add(r, "ah-snapshot", "FAIL", "replicate row shape changed: " .. table.concat(problems, "; "))
    else
        K.Add(r, "ah-snapshot", "ok", ("replicate rows readable (%d rows)"):format(n))
    end
end

local AH_IDS = { "ah-frame", "ah-throttle", "ah-commodity", "ah-deposit", "ah-snapshot" }

---------------------------------------------------------------------------
-- Command
---------------------------------------------------------------------------

function K.Run()
    local r = K.NewReport()
    local okB, ver, build, _, toc = pcall(GetBuildInfo)
    r.snap.when = date("%Y-%m-%d %H:%M")
    r.snap.version = AA.version
    r.snap.build = okB and (tostring(ver) .. "." .. tostring(build)) or "?"
    r.snap.toc = okB and tonumber(toc) or nil

    local items = {}
    local okI, err = pcall(function() items = bagItems() end)
    if not okI then K.Add(r, "bag-read", "FAIL", "reading bags errors: " .. tostring(err)) end

    for i, probe in ipairs(probes) do
        local ok, e = pcall(probe, r, items)
        if not ok then K.Add(r, "probe-" .. i, "FAIL", "check crashed: " .. tostring(e)) end
    end
    local ah = ahOpen()
    if ah then
        for _, step in ipairs({ ahFrame, ahThrottle, ahDeposit, ahReplicate }) do
            local ok, e = pcall(step, r, items)
            if not ok then K.Add(r, "ah-crash", "FAIL", "AH check crashed: " .. tostring(e)) end
        end
    else
        for _, id in ipairs(AH_IDS) do r.snap.status[id] = "SKIP" end
        K.Add(r, "ah", "SKIP", "Auction House closed: open it and run /aa check again for the AH checks")
    end

    local addons = {}
    for _, n in ipairs({ "Auctionator", "VendorPricePlus", "TradeSkillMaster", "Baganator", "Bagnon", "AdiBags", "ElvUI", "BugSack" }) do
        if C.IsAddOnLoaded(n) then addons[#addons + 1] = n end
    end
    local stored = 0
    pcall(function() for _ in pairs(AA.db.prices[AA.RealmKey()] or {}) do stored = stored + 1 end end)
    local s = AA.settings or {}
    local header = {
        ("AuctionAgent check %s, %s"):format(tostring(AA.version), r.snap.when),
        ("Client %s, interface %s, project %s. AH %s, bags %d items, %d prices stored, last scan %s.")
            :format(r.snap.build, tostring(r.snap.toc), tostring(_G.WOW_PROJECT_ID), ah and "open" or "closed", #items,
                stored, (s.lastScan or 0) > 0 and P.AgeString(s.lastScan, time()) or "never"),
        ("Other addons: %s. Settings: duration %sh, strategy %s, depositWeight %s."):format(
            #addons > 0 and table.concat(addons, ", ") or "none", tostring(s.duration), tostring(s.strategy),
            tostring(s.depositWeight)),
    }

    local db = AuctionAgentDB or {}
    local old = db.check
    local text = K.Format(r, old, header)
    db.check = K.Merge(old, r.snap)
    db.checkReport = text

    local n = K.Counts(r)
    AA.Print(("Check done: %d FAIL, %d WARN, %d skipped. Click the text in the window, Ctrl+A, Ctrl+C, and paste it to Claude.")
        :format(n.FAIL, n.WARN, n.SKIP))
    AA.Debug.ShowText(text, "AuctionAgent check  (click text, Ctrl+A, Ctrl+C)")
    return r, text
end
