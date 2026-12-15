# AuctionAgent

A World of Warcraft addon for the **WoW Forever (Midnight retail) client** that answers one question quickly: *should I auction this, or vendor it?*

It prices your bag items from the Auction House, shows the answer in item tooltips, lists everything sellable in a panel beside the AH, and lets you mark items while you quest so a vendor visit or an AH visit takes one click.

- Item tooltips with AH value, margin, and a "Worth auctioning" or "Vendor it" hint
- **Disenchant estimates**: what a green, blue or purple item should disenchant into at current AH prices, and "Disenchant it" when that beats auctioning and vendoring
- Price trend arrows: how the latest price compares with the item's 7-day average (e.g. up 22%)
- A **Sell Panel** docked beside the Auction House: vendor price, market price, 7-day trend, suggested price, profit, margin and data age for every sellable item, with one-click posting
- **Profit that accounts for the AH cut and the listing deposit**, so cheap items that would lose money on the AH are not recommended
- **Marks**: Alt + left-click a bag item to mark it for the AH or the vendor, then sell or post everything marked in one click
- **Auto-mark rules** (on by default, can be turned off): grey items marked for the vendor and items worth auctioning marked for the AH as they reach your bags; your own clicks always win
- **Quiet alerts** while questing: a minimap button and a thin gold bag border when a looted item is worth auctioning (never in combat, no popups)
- An options panel, a first-run welcome, and a taint-conscious design (hooks only; no Blizzard functions are replaced)

<p align="center">
  <img src="screenshots/aa-welcome.jpg" alt="The AuctionAgent Quick Start window shown on first login" width="760">
</p>

## Install

1. Download `AuctionAgent-<version>-forever.zip` from the [latest release](../../releases/latest).
2. Extract it so the `AuctionAgent` folder sits in the WoW Forever addons folder: `World of Warcraft\_forever_\Interface\AddOns\AuctionAgent`.
3. Start the game. On first login a Quick Start window explains the basics.

Requires the WoW Forever client (`## Interface: 16001`). Auctionator and VendorPricePlus are optional and supported.

## Quick start

1. **Get pricing.** Open the Auction House. The first time, AuctionAgent offers a full scan of the whole auction house, which gives every item a price in its tooltip while you quest. After that, the items in your bags are re-priced when the AH opens (skipping any priced in the last 15 minutes). **Keep the Auction House open while a scan runs**: a progress bar above the window shows how far along it is (it can also sit over the middle or below; see the options), and turns green with "you can close the Auction House" when it is done. Closing the window early cancels the scan.
2. **Mark your items.** Alt + left-click an item in your bags to cycle its mark: `AH` (gold) means auction it, `V` (green) means vendor it, a third click clears it. Soulbound items can only be marked `V`. Greys are marked `V` and newly looted items worth auctioning are marked `AH` for you (tools such as fishing poles are never marked); nothing sells or posts until you click, and you can turn this off in the options (Marks). Auto marks show an asterisk (`V*`, `AH*`), and once you click an item its mark is yours and the rules leave it alone.
3. **Sell.** At a vendor, press **Sell marked** (the button just below the merchant window). At the AH, open the Sell tab and use the Sell Panel's **Post all marked** or **Post all high-margin** buttons (both ask for confirmation first).
4. **Tune it.** Type `/aa`, or Ctrl-click the minimap button, to open the options.

## The Sell Panel

Open the Auction House's Sell tab and the Sell Panel docks beside it, listing everything in your bags that can be auctioned. Click a column header to sort; use the filter box, "High margin only" and "Marked only" to narrow it. The icon buttons across the top scan your bags, run a full scan, and post everything flagged high-margin or marked (each asks for confirmation first). Profit is already net of the AH cut and the listing deposit.

![The Sell Panel listing bag items with vendor, market and suggested prices, profit and margin](screenshots/aa-sell.jpg)

## How the numbers work

- **Market value** is the median of the cheapest listings (the lowest 15 percent, between 1 and 10 of them), so a single absurd listing does not move it.
- **Profit** = market value after the 5 percent AH cut, minus the vendor price, minus the deposit. **Margin** = profit divided by vendor price. The vendor price is the Sell Price the game shows in the item's tooltip. Items with no Sell Price (vendors won't buy them, such as enchanting shards) never get "Vendor it" or a margin percentage: the tooltip says "Vendors won't buy this", and they are never marked or sold as junk.
- An item is **worth auctioning** when margin is at least 50 percent *and* profit is at least 10 silver (both adjustable).
- **Deposit** is `max(1c, vendor price x quantity x rate)` per listing, rounded down, with rate 5 / 20 / 60 percent for 2 / 8 / 24 hours (measured on the live client after the November 2026 hotfix, which lowered the minimum from 1s to 1c). While the Auction House is open, AuctionAgent uses the exact deposit the server reports and re-learns the rates and minimum from it, so a later change is picked up without an update. The deposit is refunded when the auction sells and lost when it expires, so by default the full deposit counts against profit (change "Deposit counted as a cost" to relax that).
- **Suggested price** never goes below the price that, after the 5 percent cut and the deposit, still earns 5 percent more than vendoring (the "Vendor floor" option). AuctionAgent refuses to post an item whose price data is more than an hour old (option "Do not post on prices older than") or that would earn less than the vendor pays.
- Prices are stored per connected realm and faction, dimmed after a day, and deleted after two weeks.

## Commands

| Command | What it does |
|---|---|
| `/aa` | Open the options panel |
| `/aa scan [bags\|cached]` | At the AH: full scan (default), bag items only, or reuse the snapshot the client already holds |
| `/aa list` | Sellable bag items with AH value, vendor price and profit |
| `/aa price <item>` | AH data for an item link or ID |
| `/aa de [item]` | What an item is estimated to disenchant into, with material prices and total value |
| `/aa mark auction\|vendor\|clear [item]` | Mark an item (no item: the one under your mouse) |
| `/aa marks [clear]` | List or clear all marks |
| `/aa set [key value]` | List or change any setting |
| `/aa panel` | Show or hide the Sell Panel |
| `/aa unignore [id\|all]` | List or clear ignored items |
| `/aa status` | Scanner state and data age |
| `/aa welcome` | Show the Quick Start window again |
| `/aa check` | After a game patch: test everything the addon needs and show a report to copy (run it at the AH with your bags open) |
| `/aa debug` | API probe (see `/aa debug help`), useful for bug reports |

## Working with other addons

If **Auctionator** already shows a price for an item, AuctionAgent adds only its margin and recommendation, so you do not get duplicate price lines. For items Auctionator has no price for (it keeps its own database, filled by its own scans), AuctionAgent shows its full AH value line. Turn this behavior off in the options ("Compact when Auctionator already shows a price"). VendorPricePlus works alongside without changes.

## Known limitations

- Auction House posting needs a click per post, so **Post all** posts the first item and then **Post next** advances the queue. An experimental "post a whole queue from one click" option exists; Blizzard may block it.
- A scan only runs while the Auction House window is open (closing it cancels the scan). A full scan downloads the whole auction house and the server limits how often it can run. If a scan reports a timeout, try again later or use `/aa scan cached`.
- Gear is priced by base item ID, since bulk scan data carries no item level or bonuses.
- Disenchant estimates use the Classic Era disenchant table (by quality and item level) and average results. Green items checked in game on WoW Forever matched the table; blues, purples and Forever's new items are not confirmed yet; use `/aa de` to see what the addon assumed for an item. By default estimates only show on a character that knows Disenchant.
- Soulbound items cannot be auctioned, so they are only ever marked for the vendor.
- No cancel/relist management, no auto-buying or sniping, no external price sources.

## Development

Pure logic (price math, filtering, marks, alert rules, option parsing) is tested outside the game with plain Lua:

```
luajit tests/run.lua
```

To work on the addon in game, link the `AuctionAgent` folder into your addons folder so `/reload` picks up edits:

```powershell
New-Item -ItemType Junction -Path "<WoW>\_forever_\Interface\AddOns\AuctionAgent" -Target "<this repo>\AuctionAgent"
```

Build the release zip (`dist/AuctionAgent-<version>-forever.zip`) with:

```
python tools/package.py
```

UI and API behavior has to be verified in game; `TESTING.md` is the manual checklist. `docs/` holds the original spec (`SPEC.md`) and the notes from probing the client's API.

## License

[MIT](LICENSE)
