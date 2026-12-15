# Manual test checklist

## After a game patch

1. Log in, open the Auction House **and** your bags, with a few tradable items in them (a stack of a trade good and a piece of gear is ideal).
2. Type `/aa check`. A window opens with the report, already marked FAIL / WARN / ok and compared with your last run.
3. Click the text, Ctrl+A, Ctrl+C, and paste it to Claude to review and fix.
4. Optional, for scan coverage: run `/aa scan` once and then `/aa check` again so the scan-result check runs too.

The report is also saved as `checkReport` in `WTF/Account/<acct>/SavedVariables/AuctionAgent.lua` after `/reload`. The rest of this list covers what `/aa check` cannot: clicks, posting and selling.

Pure logic is covered by `luajit tests/run.lua`. Everything below needs the game. Turn on error display first: `/console scriptErrors 1` (or use BugSack).

## 1. Load

- [ ] Log in: no Lua errors, a one-line loaded message appears in chat.
- [ ] First login on a fresh install shows the Quick Start window with four boxes (pricing, marks, selling, settings), no text spilling out of a box; `/aa welcome` shows it again.
- [ ] `/aa` opens the options panel; it is also listed under Game Menu > Options > AddOns.

## 2. Auction House, Sell panel, scanning

- [ ] First AH visit offers a full scan (Scan now / Later / Don't ask again) until one completes.
- [ ] A full scan shows progress, completes, and says how many items were priced. Prices survive `/reload` (`/aa status`).
- [ ] While a scan runs, a bar under the AH shows progress (elapsed time while waiting for the server, then a percentage) and says to keep the AH open; it turns green with "you can close the Auction House" when done, and red with a reason if the scan fails or times out. Closing the AH mid-scan cancels it with a chat message.
- [ ] With the AH open, `/aa scan bags` prices the bag items without a throttle error.
- [ ] `/aa debug batch` at the AH, then `/aa debug copy`: one `AUCTION_HOUSE_BROWSE_RESULTS_UPDATED` with a row per listed bag item. The commodity rows' minPrice matches the cheapest listing from `/aa debug query <itemID>`.
- [ ] Close and reopen the AH right after a bag scan: the bar says "Bag prices are up to date" and nothing is scanned. With `/aa set rescanSeconds 0`, reopening scans only items that changed.
- [ ] After an automatic scan, searching and buying on the Buy tab work normally, with no "action blocked" message.
- [ ] On the Sell tab the Sell Panel docks beside the AH and lists all sellable items with vendor, market, suggested price, profit, margin, age.
- [ ] Items vendors won't buy (e.g. Large Glimmering Shard): the tooltip says "Worth auctioning (vendors won't buy)" or "Vendors won't buy this", never a percentage or "Vendor it"; the Sell Panel's Vendor column says "won't buy"; `/aa check` shows `no-vendor-value ok`. A normal item (Nightcrawlers) still shows its vendor price (25c).
- [ ] Sorting by clicking headers, the filter box, "High margin only" and "Marked only" work.
- [ ] Post on a cheap commodity (e.g. cloth): the Auctions tab shows the right quantity, per-unit price and duration; the deposit matches the Sell tab's estimate.
- [ ] Post on a non-commodity (e.g. gear): one item, buyout equals the suggested price.
- [ ] "Post all high-margin" and "Post all marked" show a confirmation with count, total value and total deposit; the first post goes through and Post next advances the queue.

## 3. Tooltips

- [ ] Bag items, quest rewards and loot show an "AH value" line, deposit estimate and a recommendation.
- [ ] Soulbound items show no recommendation.
- [ ] With Auctionator loaded: items Auctionator prices show only margin and recommendation; items it shows as Unknown still get the AuctionAgent AH value line. No duplicate price lines.
- [ ] Hovering an item with no data shows "No AH data yet", never an error.

## 4. Marks and the vendor

- [ ] Alt + left-click a bag item cycles AH, V, none with a badge; no item stays stuck on the cursor and nothing prints to chat.
- [ ] A soulbound item cycles V, none (never AH).
- [ ] At a vendor, "Sell marked (N)" shows the right count; hovering lists the items and total; clicking sells exactly the V items and prints a summary. Unmarked items are untouched.
- [ ] Marks are dropped when the item leaves the bags (unless "Keep marks" is on).
- [ ] At the AH, AH-marked items sit at the top of the Sell Panel.

## 5. Alerts

- [ ] Loot an item that clears the thresholds (lower them with `/aa set marginThreshold 0.05` and `/aa set minProfitCopper 1` to force it): the minimap button turns red with a count and the bag slot gets a gold border.
- [ ] Hovering the minimap button lists the items; clicking marks them seen.
- [ ] Nothing alerts during combat; flagged items appear after combat ends.
- [ ] The same item does not alert twice unless its price moves a lot.
- [ ] No popups, sounds or chat unless enabled.

## 6. Settings

- [ ] Changing the margin threshold changes which items are flagged immediately.
- [ ] Money fields accept `1g 50s`, `20s` and plain copper; percent fields are typed as percent; out of range values clamp.
- [ ] Reset to defaults asks for confirmation and keeps marks and prices.

## 7. Taint and errors

- [ ] With Auctionator (and VendorPricePlus) loaded: opening bags, the AH and a vendor, posting, selling and hovering items produce no "action blocked" popup and no Lua errors.
- [ ] The Sell Panel and Auctionator's own tabs both work.
