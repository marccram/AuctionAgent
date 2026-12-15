# CurseForge listing

Everything to paste into the CurseForge project form. Create the project at
https://authors.curseforge.com (Create Project > World of Warcraft > Addon).

## Project form

| Field | Value |
|---|---|
| Name | AuctionAgent |
| Summary | Should you auction it or vendor it? AH value and net profit in tooltips, a Sell Panel beside the AH, and one-click selling of marked items. |
| Primary category | Auction & Economy |
| Other categories | Bags & Inventory, Tooltip |
| License | MIT License |
| Source | GitHub: https://github.com/marccram/AuctionAgent |
| Issues | https://github.com/marccram/AuctionAgent/issues |
| Avatar | `screenshots/curseforge-avatar.png` (400 x 400) |

## Description (Markdown)

Set the description editor to Markdown, then paste everything between the lines.

---

**AuctionAgent answers one question quickly: should I auction this, or vendor it?**

It prices your bag items from the Auction House, shows the answer in item tooltips, lists everything sellable in a panel beside the AH, and lets you mark items while you quest so a vendor visit or an AH visit takes one click.

Made for the **WoW Forever** client.

## Features

- **Tooltips** with AH value, margin, and a *Worth auctioning* or *Vendor it* hint
- **Auto-mark rules** (on by default, can be turned off): greys marked for the vendor, items worth auctioning marked for the AH, and your own clicks always win
- **Disenchant estimates**: "Disenchant it (est. Xg)" when the materials are worth more than auctioning or vendoring the item
- **Price trend arrows**: how the latest price compares with the item's 7-day average (e.g. up 22%)
- **Sell Panel** docked beside the Auction House: vendor price, market price, 7-day trend, suggested price, profit, margin and data age for every sellable item, with one-click posting
- **Real profit**: accounts for the 5% AH cut and the listing deposit (the exact deposit the server reports), so cheap items that would lose money on the AH are not recommended
- **Marks**: Alt + left-click a bag item to mark it for the AH (gold) or the vendor (green), then sell or post everything marked in one click
- **Quiet alerts** while questing: a minimap button and a thin gold bag border when a looted item is worth auctioning. Never in combat, no popups
- **Safe posting**: refuses to post on stale prices or below what a vendor would pay
- Works alongside **Auctionator** (no duplicate price lines) and **VendorPricePlus**
- Taint-conscious: hooks only, no Blizzard functions replaced

## Quick start

1. **Get pricing.** Open the Auction House. Until you've done one, AuctionAgent offers a full scan each time the AH opens; keep the AH open until the progress bar turns green. After that, your bag items are re-priced each time the AH opens.
2. **Mark your items.** Alt + left-click an item in your bags: `AH` means auction it, `V` means vendor it, a third click clears it. Greys and newly looted items worth auctioning are marked for you (shown as `V*` and `AH*`; can be turned off in the options), and nothing sells or posts until you click; tools such as fishing poles are never marked.
3. **Sell.** At a vendor, press **Sell marked** below the merchant window. At the AH, open the Sell tab: the Sell Panel beside it lists your items with suggested price and profit. Click **Post** on a row, or use **Post all marked** / **Post all high-margin**.
4. **Tune it.** Type `/aa`, or Ctrl-click the minimap button, to open the options.

## How the numbers work

- **Market value** is the median of the cheapest listings, so one absurd listing does not move it.
- **Profit** = market value after the 5% AH cut, minus vendor price, minus deposit. **Margin** = profit / vendor price.
- An item is **worth auctioning** when margin is at least 50% *and* profit is at least 10 silver (both adjustable).
- **Suggested price** never goes below the price that still beats vendoring by 5% after the cut and the deposit.
- **Disenchant value** is the expected materials for the item's quality and item level, priced at the AH after the 5% cut. *Disenchant it* shows when that beats both auctioning and vendoring by the minimum profit. By default only characters that know Disenchant see it.
- **Trend arrows** compare the latest price with a time-weighted 7-day average kept for each item. They appear once an item has 3 readings over at least a day, and only for moves of 5% or more. A reading more than 4× off the average is left out of it, so one bad scan can't skew the trend; if prices stay there for a day, the average restarts at the new price.

## Commands

- `/aa` options
- `/aa scan [bags|cached]` scan the AH (full by default)
- `/aa list` sellable bag items with value and profit
- `/aa price <item>` AH data for an item, including its 7-day average
- `/aa de [item]` estimated disenchant results and value
- `/aa mark auction|vendor|clear [item]`, `/aa marks [clear]`
- `/aa panel` show or hide the Sell Panel
- `/aa check` after a game patch: tests everything the addon relies on and gives you a report to paste into a bug report

## Known limitations

- Blizzard requires a click per auction post, so **Post all** posts one item per click (**Post next**).
- Scans only run while the AH window is open, and the server limits how often a full scan can run.
- Gear is priced by base item ID; scan data carries no item level.
- Disenchant estimates use the Classic disenchant table. Greens have been checked on WoW Forever; blues, purples and Forever's new items are not confirmed yet. `/aa de` shows what the addon assumed.
- Trend arrows need a few days of scans before they appear.
- No cancel/relist, sniping or external price sources.

Bugs and ideas: [GitHub issues](https://github.com/marccram/AuctionAgent/issues). Please include the output of `/aa check`.

---

## Screenshots

Upload under the project's Images tab:

- `screenshots/aa-sell.jpg`: The Sell Panel beside the Auction House
- `screenshots/aa-welcome.jpg`: The Quick Start window shown on first login

## Releasing (automatic)

Project ID 1858700 is in the TOC (`## X-Curse-Project-ID`). Pushing a version tag runs
`.github/workflows/release.yml`: the tests, then the BigWigs packager, which builds
`AuctionAgent-<tag>-forever.zip` (layout set by `.pkgmeta`), uploads it to CurseForge as a
Forever file with `CHANGELOG.md` as the changelog, and attaches it to a GitHub release.

1. Bump `## Version:` in the TOC and add a section to `CHANGELOG.md`; commit.
2. `git tag v1.1.3` and `git push origin main v1.1.3`.

The `CF_API_KEY` repository secret must hold a CurseForge API token
(https://authors.curseforge.com/account/api-tokens). Without it the CurseForge upload is skipped.

## Uploading a file (by hand)

1. Run `python tools/package.py` and upload `dist/AuctionAgent-<version>-forever.zip`.
2. Display name: `AuctionAgent <version>`. Release type: Release.
3. Game version: the **Forever** version (interface 16001). Do not tick Retail or Classic.
4. Changelog: paste that version's section of `CHANGELOG.md` (Markdown).
