# Shadow Wizard Money Gang (SWMG)

Shadow Wizard Money Gang is an auction house and professions addon built for WoW Forever. Scan the market once, compare opportunities using saved prices, and check live listings when you are ready to trade.

## Features

- Market scans, offline item searches, three months of price history and auction supply charts.
- Buying, selling, configurable undercuts, undercut checks, auction cancellation and sale chat alerts.
- Disenchant opportunities with material probabilities, expected returns and profit chances for batches of 1, 5 and 10.
- Crafting and Craft -> DE comparisons for known recipes, alts and the built-in recipe catalogue.
- Material purchasing with inventory reservations, per-material price limits and partial-fill handling.
- Unlearned recipe discovery, Merchant's Favor recipe vendors and First Aid vendor-profit comparisons.
- Writ and crate comparisons by total cost, reputation or Favor, with daily writ tracking.
- Vendor bargains, mailbox collection, transaction records and profit/loss tracking.
- Item tooltips with saved auction values and applicable disenchant values.
- A shared auction-house interface with a home dashboard, detachable window, resizing and consistent colors.

## Install

1. Fully exit WoW for a new installation.
2. Extract the release ZIP into your WoW Forever `Interface/AddOns` directory.
3. Check that the manifest is at `Interface/AddOns/SWMG/SWMG.toc`, with no extra enclosing folder.
4. Enable **Shadow Wizard Money Gang** in the character-selection AddOns list.

This build targets WoW Forever interface **16001**. It does not claim compatibility with Retail or other Classic clients. OneForAll is not required. SWMG's docked and popped-out windows use the same built-in dark theme. The launcher tab can match EllesmereUI and join Auctionator's shared auction-house tab row.

## Get started

Open the auction house and select SWMG, or type `/sw` to open its window anywhere. The Settings gear and contextual **?** Help button sit beside Dock (or Pop out when docked). Use **Update market** for a market scan without leaving your current page; the shared progress bar stays visible. **Refresh list** checks prices relevant to the current list. Use **Shopping** to search saved prices. Scan modes and **Load complete scan** are under **Settings (gear button)**; saved snapshots remain available under **Settings > Scan options > Market history / Scan log**. **More > Accounting > Sales** shows individual settled auction sales with quantity, unit sale price, net proceeds, recorded time, and character/date filters. Choose **By item** for sales totals. Open your mailbox to import sales. Those records remain available offline. Saved-price searches and comparisons work away from the auction house; live quotes and transactions require it. Prices refreshed on one page feed the other saved-price lists and comparisons automatically; switching tabs does not require another full scan or reload.

History also shows **Profit by day** for the last seven local calendar dates, including today. Green bars show gains and red bars show losses from settled sales after the AH fee and recorded item costs. Hover a bar for exact amounts and cost coverage. Unknown-cost sales are excluded from profit and flagged. When none of the week's sales have a recorded cost, the chart shows the actual net proceeds instead. The chart follows the character filter and uses the date the sale mail was recorded; the sales list keeps its own date range.

Open your normal profession window once to import known recipes. SWMG saves them per character and updates them when profession data changes. Choose **All recipes** to explore professions or recipes your character does not know. Check search, profession, level, skill and profit filters if a list appears empty.

SWMG restores saved professions and recipes at login and checks for client-confirmed learned recipes in the background. If a new character\'s client does not expose its recipe data, opening that profession once still supplies the initial import; subsequent visits reuse saved recipes.

Under **Professions -> Crafting**, choose **Enchanting** from the profession dropdown to reveal **Disenchant** and **Craft -> DE**. These controls hide when another profession is selected; there is no permanent Enchanting tab. Craft -> DE still includes recipes from every crafting profession through its own filter.

Use **Pop out** and drag the bottom-right corner to make the window taller. Crafting, Craft -> DE and First Aid show more rows as space becomes available; docking restores the standard auction-house layout.

A small auction-house icon beside a crafting recipe means this character already has its output listed. Hover the recipe for the listed quantity and last check time. Opening Crafting at the auction house updates your owned listings once; away from the AH, the indicator uses saved listings, which may have sold since the last check.

Crafting **Options** contains recipe favorites, source notes and restock settings. **More > Accounting > Overview** shows gold activity, player balances, purchase spending and realized profit. Choose **Spending** above the chart for purchases by hour or day. Wallet history starts when you log in with this version. Recorded trades already populate the Sales and Expenses sections. Accounting reports share character and date filters. In **Transactions**, select **Purchases** to see spending for the matching rows. **Refresh list** updates the report from saved records. Material valuation caps are under Enchanting **Options**; Vendor -> AH is a mode in **Deals**. Profession lists support scrolling, and pages remember your position and selection during the session. **Back** from item listings returns to the page that opened them.

Matching bag stacks share one Selling row with their total available quantity. Different gear variants remain separate, and equipment still posts one copy per click. Selecting an item in Selling fills its available quantity and follows bag changes until you enter a manual amount. Earlier posting quantities do not limit a new selection; saved queue and repost quantities remain fixed.

Both **Selling** and **Auctions** show the total value of this character’s active auctions and estimated proceeds after the configured AH fee. The amount uses remaining units at your listing price and the reported bid for bid-only auctions. **Last listed** marks a saved snapshot. A **known** subtotal includes verified prices only.

In **Selling**, use **Sort** to group by item type or custom selling group, or choose name, quantity, unit price, or bag order. Choose **Alchemy first** to put finished Alchemy crafts, ingredients, and recipe items above other bag items. Items you can both make and use, such as Blackmouth Oil, appear once under Crafted. SWMG remembers the choice for this character. Within each group items are alphabetical. Click an item and Shift-click another to select everything between them in the current sort order, including offscreen rows. Ctrl-click toggles individual items; Ctrl+Shift-click adds a range to the existing selection. **Check selected prices** checks their competing asks; click **Undercut & post** for each posting. The next selected item becomes active only after success. Ordinary clicking clears the multi-selection, and **Options > Clear selection** clears it explicitly. If the last detailed check is over 30 seconds old or missing, **Check price gap** checks just that item and keeps your manual price. **Post now** and **Undercut & post** warn when both the lowest competing unit price and your proposed price are at least 30% below the next distinct price. The lowest price must have a single unit or fewer units than the higher prices combined. The warning shows both asks and the quantities at each price. Choose **Back** to change your price or **Post anyway** to keep it. If the server requires an extra posting click, the same button changes to **Complete posting**. Price floors, protected items and purchase limits still apply.

On **Auctions**, run **Check undercuts** to identify lower competing prices and **Tied lowest** listings. **Cancel all undercut** and **Cancel all tied** start separate batches. **Cancel all tied + undercut** combines both eligible groups in one batch, with the same confirmed front-of-line exclusion for ties. The first cancellation sends immediately; click the same button for each remaining auction. **Items ahead** counts competing units before your auction in the last complete check; hover the row for cheaper and same-price counts. **Cancel all tied** includes freshly checked ties even when **Items ahead** is **Unknown**; it skips confirmed front-of-line listings (0). Single-auction cancellation does not require a queue count or an undercut check. Combined price buckets or missing auction identities cannot establish a position; checks expire after two minutes. These are search snapshots, not a continuously monitored queue. Protected, sold, stale and unchecked listings are excluded.

Select a row for details, history and its available actions. Material panels show saved cost estimates marked with `~`; **Check prices** obtains live prices and stock. Crafting and First Aid purchase materials for the full requested batch; **Have** shows existing bags and incoming purchases without reducing the buy quantity. Confirmed purchases within the current batch count toward it, and rechecking a partial batch resumes its remainder. After completion, **Check prices** starts another full batch. Configured price limits still apply. The game can require a separate click for each protected purchase, posting or cancellation. Purchase and cancellation feedback shows server-confirmed progress, waiting states and the next action. Last results remain visible during the session, including after switching tabs; a sent request is not counted as completed until confirmed.

## Understand the numbers

Saved prices describe the latest observations, not a promise that stock remains available. Summary scans can supply starting prices; purchase checks use live listings. Missing or unsupported prices stay unknown instead of being treated as zero.

Disenchant values are probability-weighted estimates. Fees, the price buffer and settings affect the displayed return; a positive expected return does not guarantee a profitable individual disenchant. Batch chances are estimates based on the available yield model.

History is retained for 90 days: individual observations for seven complete UTC days plus today, then one daily average per exact item variant and price basis. Daily points retain sample counts; supply averages are weighted by recorded scans. The oldest retained day expires when its final observation reaches the 90-day limit. Latest actual quotes and market catalogues remain separate from chart averages for offline searches, tooltips, crafting and DE. Supply charts show observed auction availability, not confirmed sales volume. Realized profit depends on recorded proceeds and known costs; untracked costs cannot establish a reliable realized margin.

Sale proceeds are recorded from settled auction-mail invoices when you open the mailbox or collect mail, including with the normal mailbox controls. Delayed invoice details are retried briefly while the mailbox stays open. **More > Accounting** updates automatically; unknown acquisition costs do not hide a sale or count its entire proceeds as profit. Mail already collected before an invoice was recorded cannot be reconstructed.

Sale chat alerts are enabled by default and work away from the AH while you are online. Each message includes your local receipt time in HH:MM:SS format and the quantity (xN) when a new native sold-auction record confirms it. If the client has not supplied an unambiguous sold record, it says quantity unavailable. A brief delay combines companion notices; alerts do not query the AH or use an active stack size as the sold quantity. Toggle them under Settings (gear button) -> Auction sale chat alerts, and use the Sale alerts dropdown to choose the receiving chat window. The native coin sound plays once per sale by default; mute it with **Sale sound: ON/OFF** in the same dropdown. Choose **Send test message** to verify delivery and preview the enabled sound immediately. The destination is saved per character and falls back to default chat if the selected tab is unavailable. They report confirmed sales without estimating proceeds; collecting sale mail does not repeat the alert.

## Updating and saved data

Replace the `SWMG` addon folder with the new release while WoW is closed. Keep your `WTF` saved data. Back up any manual edits to `Overrides.lua` before replacing addon files.

The internal saved-data variable remains `ForeverDisenchantDB` for compatibility. The game saves it in the account's `SavedVariables/SWMG.lua`; these personal files are never included in releases.

Large saves use versioned typed chunks so scan history cannot exceed Lua's constant limit. Version 0.9.164 adds compact arrays and repeated-string references, plus verified compressed scan blocks prepared in bounded background work. Previously readable saves remain supported; interrupted migration retains its original scan. Daily history keeps price sums and sample counts so future merges remain weighted correctly. Completed compressed blocks are reused at logout. Keep a backup before downgrading: releases before 0.9.164 cannot read storage format 2 or compressed scan format 3. Unknown or unreadable saves pause the addon rather than overwriting the file.

For an old installation still named `ForeverDisenchant`: close WoW, back up its addon and saved files, and copy each account's `ForeverDisenchant.lua` save to `SWMG.lua` only if an SWMG save does not already exist. Install the new SWMG folder and disable the old addon. Restart the client.

## License, feedback and credits

**Settings > Runtime checks** shows background timings and recent task errors for the current session. Refresh list keeps the existing scan catalogue and updates shared quotes; the top bar distinguishes price checks from local result recalculation. Recipe pages retain completed results until prices, filters, recipe data or relevant price-age limits change.

When reporting a problem, include the SWMG version, the page/action involved, any Lua error, and whether the issue occurs at the auction house or offline. Please do not post your full saved data publicly.

SWMG's original code is Copyright (C) 2026 Syn1x and licensed under the GNU General Public License, version 3 or (at your option) any later version (GPL-3.0-or-later). See `LICENSE.txt`. It is provided without warranty.

Bundled recipe data is adapted from OneForAll by Smoergi and retains its upstream license and attribution. See `THIRD-PARTY-NOTICES.txt` and `COPYING-RECIPES.txt` in the addon folder. Catalogue snapshots may lag server changes. A private, dependency-free LibDeflate 1.0.2 copy provides scan compression under its zlib license; its original notice is retained in LibDeflate.lua and THIRD-PARTY-NOTICES.txt.

For source contributors, build and test instructions are in `docs/DEVELOPMENT.md`; release preparation is in `docs/RELEASE.md`.
