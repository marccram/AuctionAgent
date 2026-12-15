# Changelog

## Unreleased

- **Faster bag scans when the Auction House opens.** Items priced in the last 15 minutes are skipped (new option, Scanning > "Skip items priced in the last"), so reopening the AH is quick. For the rest, one request checks all of them at once, and only items whose lowest price or quantity changed are looked up one by one (option "Check all bag items at once first"). Every item still gets a full lookup at least once a day. The scan button and `/aa scan bags` always look everything up.
- **Fixed bag scans that stopped partway.** When the server's answer came later than its "ready for the next request" signal, the scan waited forever, until the AH was closed.
- **Auto-mark rules are on by default** for new installs: greys get a `V*` mark and newly looted items worth auctioning get `AH*`. Marks are only labels; nothing sells or posts until you click. If you already use AuctionAgent your current setting is kept (options, Marks section).
- `/aa debug batch` shows what the all-at-once request returns.

## 1.1.3

- **Fixed "Could not post ...: item not in bags"** for items that were in your bags. Posting skipped any stack that was locked (in the Auction House's own sell slot, on your cursor, or still being posted), and said "not in bags" when that was the only stack. It now posts from an unlocked stack when there is one, puts the item back from your cursor, and otherwise says the item is locked and what to do. A locked stack also no longer hides the item from the Sell Panel for a moment.
- **No scanning at neutral Auction Houses** (Gadgetzan, Booty Bay, Everlook). Their prices differ from your faction's Auction House and were mixed into the same estimates. There a small yellow bar says "Neutral AH. Scan paused." with a **Scan anyway** button if you want those prices regardless (lasts until you close the AH). Deposits read there no longer change the learned deposit rates.
- **Fixed advice for items vendors won't buy** (enchanting shards and similar). The client reports a 1c sell price for them, so the tooltip said things like "Worth auctioning +579367%". The vendor price now comes from the Sell Price line the game shows in the item's tooltip, and the bag's "no sell price" flag always wins. These items now say **Worth auctioning (vendors won't buy)** with the profit, or **Vendors won't buy this** when the AH isn't worth it or has no data. They are never advised as "Vendor it", never auto-marked or sold as junk, and the Sell Panel shows "won't buy" as their vendor price. `/aa check` gains a test that such items read as having no vendor value.

## 1.1.2

- **Price trend ignores freak readings.** A reading more than 4 times above or below an item's 7-day average is left out of the average and gets no arrow, so one bad scan or troll listing can't drag a week of history with it. If prices stay that far out for a day, the move is taken as real and the average starts again from the new price. `/aa price` says when the latest reading was left out.
- **Fixed wrong prices for regular items listed many times at one price.** A bag scan divided the price of one item by the number of identical auctions at that price, so 97 Small Silk Packs at 22s each came out as 22c. Commodities (herbs, cloth, essences) were not affected. Run a bag scan at the Auction House to correct stored prices; the 7-day trend for these items will settle over the next few days.
- **Quick Start window** has a fourth box, **Sell Your Items**: one-click vendoring with Sell marked, and the Sell Panel at the Auction House with per-row Post and post-all buttons.
- The other boxes are up to date: the full-scan prompt repeats until a full scan is done, tooltips also show the 7-day trend and disenchant hint, the vendor mark is green, auto-mark rules and their asterisk, and Ctrl-click on the minimap button for settings. The boxes grow to fit their text.

## 1.1.1

- **Trend arrows look cleaner.** They're now proper triangles in the same green or red as the percentage, centred on the text instead of sitting high or low. In the Sell Panel the trend has its own **7d** column, so the arrows line up; click the header to sort by it.

## 1.1.0

- **Disenchant estimates** (options, Disenchanting; on for characters that know Disenchant):
  - Tooltips show **"Disenchant it (est. Xg)"** when an item's expected materials, sold on the AH after the 5% cut, beat both auctioning it and vendoring it by the minimum profit. This works for soulbound gear and gear with no AH data too. Otherwise full tooltips show the estimate as "Disenchant value (est.)".
  - The Sell Panel shows `DE` and the estimate in the Profit column for those items, and **Post all high-margin** skips them. The auto `AH` rule doesn't mark them either.
  - Bag scans also look up enchanting material prices that are missing or older than a day, but only when your bags hold something that can be disenchanted.
  - Estimates come from the Classic Era disenchant table by quality and item level. **`/aa de <item>`** shows the item level read, the expected materials with chances and AH prices, and the total, so the table can be checked against real disenchants on WoW Forever.
  - A setting chooses who sees them: only characters that know Disenchant (default), always (for an enchanter alt), or off.

- **Auto-mark rules** (options, Marks section; both off by default):
  - *Grey items for Vendor*: junk gets a `V` mark as it reaches your bags, so **Sell marked** clears junk and your own marks in one click. Greys the AH values above vendoring are left alone, and an optional cap skips stacks worth more than a set amount.
  - *Items worth auctioning for Auction*: items you loot or buy that pass the Worth auctioning test get an `AH` mark, and lose it again if a later scan says it no longer qualifies. What you were already carrying when you logged in is left alone.
  - Tools are never auto-marked: fishing poles, profession equipment, and the Classic tools (Mining Pick, Blacksmith Hammer, Skinning Knife, Arclight Spanner, Gyromatic Micro-Adjustor, the enchanting rods, Philosopher's Stone, Flint and Tinder).
  - **Your clicks always win.** Alt-clicking an item (or `/aa mark`) makes its mark yours, including clearing it, and the rules leave that item alone from then on. Auto marks show an asterisk (`V*`, `AH*`) in bags and the Sell Panel, and tooltips and `/aa marks` say which rule set them. `/aa marks clear` also lets the rules apply again.
  - Auto `AH` marks don't silence the "worth auctioning" alert; only your own marks do.
- **Price trend arrows.** Tooltips and the Sell Panel show how an item's latest price compares with its 7-day average, e.g. `1g 50s (+22% vs 7d avg)` with a green up or red down arrow. The average is kept per item and updated at every scan, weighted by time, so it costs one small set of numbers per item and no charts. Arrows appear once an item has 3 readings over at least a day, and only for moves of 5% or more (new options under "Price trend"). `/aa price` shows the average too.
- **Ctrl-click the minimap button** to open AuctionAgent's settings.

## 1.0.4

- First release on **CurseForge**. No changes in game.
- The install instructions now give the WoW Forever addons folder: `World of Warcraft\_forever_\Interface\AddOns`.

## 1.0.3

- **`/aa check`** for patch day: one command that tests everything the addon relies on in the live client (APIs, events, bag data, vendor prices, tooltips, bag and merchant frames, the Auction House frame, deposits against the formula, and the shape of scan results). It compares the results with the previous run and opens one report to copy. Run it with the Auction House and your bags open.

## 1.0.2

- **Deposit formula updated to the live client** (measured after the November 2026 hotfix): 5 / 20 / 60 percent of vendor value for 2 / 8 / 24 hours, rounded down, **minimum 1c** per listing (was 1s). Cheap items are no longer written off as "vendor it" because of a deposit that no longer exists.
- **Fixed tooltip deposits on older installs.** Settings saved by 1.0.0 kept the first, wrong deposit rate (15% per 12 hours), so tooltips showed a quarter of the real deposit (Hillman's Cloak: 51c instead of 2s 5c) while the Sell Panel, which asks the server, was right. Internal price constants are now always taken from the addon, never from saved settings.
- **Scan progress bar position** is now an option (Scanning > "Scan progress bar position"): above the Auction House window (new default), over its middle, or below it as before, where it could cover other addons' tabs.
- **Real deposits.** At the Auction House, the Sell Panel now uses the deposit the server reports for each listing instead of an estimate, and learns the live rates and minimum from it. Tooltips use the learned values. This covers the November 2026 deposit changes (minimum deposit 1s to 1c) without another update.
- **No more posting at a loss.** The price floor used to be vendor x 1.05, which after the 5% AH cut and the deposit earned *less* than vendoring. It now covers the cut and the deposit, then adds the 5% margin.
- **No posting on old prices.** Posting is refused when an item's price data is more than an hour old (new option), and Post all marked / Post all high-margin skip such items, along with any item that would earn less than vendoring it. Scan your bags to refresh.

## 1.0.1

- The vendor mark is now **green** (it was grey and hard to read); the AH mark stays gold.
- The **Sell marked** button moved below the merchant window so it no longer covers the repair buttons.
- **Scan progress bar** under the Auction House window: shows what a scan is doing (requesting the list from the server with an elapsed timer, reading auctions with a percentage, pricing bag items n/total), reminds you to keep the Auction House open, and ends with a green "you can close the Auction House" message or a red explanation if the scan failed, timed out or was cancelled.
- Closing the Auction House mid-scan now says so plainly in chat.
- The first-run scan prompt and Quick Start window mention that the Auction House has to stay open until the scan finishes.

## 1.0.0

First release, for the WoW Forever (Midnight retail) client.

- **Tooltips:** AH value (per unit, and per stack), estimated deposit, margin, and a "Worth auctioning" or "Vendor it" recommendation on item tooltips. Compact mode when Auctionator already prices the item.
- **Sell Panel** beside the Auction House Sell tab: sortable and filterable list of every sellable bag item with vendor, market and suggested price, profit net of deposit, margin and data age; one-click Post; Post all high-margin and Post all marked with a confirmation dialog; ignore list.
- **Scanner:** full auction house scan (chunked so the client does not freeze), scan of just your bag items, and reuse of the client's cached snapshot. Throttle-aware, with progress messages. Automatic bag scan when the AH opens.
- **Profit model** that includes the 5 percent AH cut and the listing deposit (measured: 60 percent of vendor value at 24 hours, 1 silver minimum per listing).
- **Marks:** Alt + left-click a bag item to cycle Auction, Vendor, none, with `AH` and `V` badges on the item. A "Sell marked" button below the merchant window sells exactly the vendor-marked items. Soulbound items can only be marked for the vendor.
- **Alerts:** minimap button with a count and a thin gold bag border for newly looted items worth auctioning; deferred during combat; de-duplicated; optional chat line and sound.
- **Options panel** (`/aa` or Game Menu > Options > AddOns) covering thresholds, deposit weighting, duration, pricing strategy, market value tuning, scanning, tooltips, alerts and marks.
- **First run:** a Quick Start window and an offer to run a full scan at the Auction House.
- Money shown with the game's gold, silver and copper icons.

Defaults: match market value, 8 hour listings, scan bag items automatically when the AH opens.
