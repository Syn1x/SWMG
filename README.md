# Shadow Wizard Money Gang (SWMG)

Shadow Wizard Money Gang is an auction house and professions addon built for WoW Forever. Scan the market once, compare opportunities using saved prices, and check live listings when you are ready to trade.

In **Shopping** at the auction house, click an item and use the arrow after **Status** to see who is selling at that price. Sellers are sorted by quantity. Hover a name to see the quantities WoW reported. **Shared** means WoW only provided a combined count for those sellers. Click the price row itself to select it for purchase.

Away from the auction house, open **/sw → Shopping** and search by name or item ID. Click an item to see its recorded price levels or, when those are unavailable, its scan history. **Automatic** shows the series covering more days within the selected range. **Catalogue starting** shows the starting prices seen in scans. **Unit asks** shows verified per-item prices from detailed checks.

### Faction and neutral auction houses

On **Auctions**, the selector immediately left of **ETA** shows **AH** for the faction market and **NH** for the neutral market. SWMG checks the auctioneer and nearby town when you open the auction house. If detection misses a location, choose the correct house before scanning or checking prices. This changes where SWMG reads and saves prices for the visit. Only the auctioneer you opened can process trades.

Use the same selector with **/sw** to review either market offline. Each house has its own live checks, price levels, scan history and five most recent detailed scans. Closing the auction house returns to faction prices. Item tooltips and SW Farm always use the faction market. Older scans have no house tag, so they remain in faction history until they age out.

In **Selling**, gold coins show faction quantities and silver coins show neutral quantities. A tilde marks the last saved count. A saved count can change before you revisit that auction house. The listed value and auction controls apply to the selected house.

## Features

- Market scans, offline item searches, three months of price history and auction supply charts.
- Buying, selling, configurable undercuts, undercut checks, auction cancellation and sale chat alerts.
- Disenchant opportunities with material probabilities, expected returns and profit chances for batches of 1, 5 and 10.
- Crafting and Craft -> DE comparisons for known recipes, alts and the built-in recipe catalogue.
- Material purchasing with inventory reservations, per-material price limits and partial-fill handling.
- Unlearned recipe discovery, Merchant's Favor recipe vendors and First Aid vendor-profit comparisons.
- Writ and crate comparisons by total cost, reputation or Favor, with per-character writ completion and best-case costs after Coin Pouch rewards.
- Vendor bargains, mailbox collection, transaction records and profit/loss tracking.
- Optional item tooltips with saved auction values and applicable disenchant values.
- Optional SW Loot tracker for dungeon roll choices, numbers and winners.
- A shared auction-house interface with a home dashboard, detachable window, resizing and consistent colors.

Open **Settings → Items, pricing and loot** to switch **Item tooltip values** and **Dungeon loot** on or off independently. Both default to on. Turning off SW Loot leaves WoW's own roll prompts available.

## SW Farm

Open `/swf` and choose **Pins** beside the recent drops arrow. Check **Chest spots**, **Mob spots**, or both. Search the current zone for a mob or use **Track target**. With **Chest spots** checked, open a zone on the world map to see mapped chest and footlocker locations before your first visit. The minimap shows nearby spots. When they are all out of range, a gold-bordered chest icon on the rim points toward the nearest known spot in your zone. Hover for coordinates and distance. Pins mark possible spawns, including outdoor locations you have looted. Use **Mark chest here** for a chest the client cannot identify. Discovered spots are shared across your characters and survive clearing a farm session. Questie is optional.

## Install

1. Fully exit WoW for a new installation.
2. Extract the release ZIP into your WoW Forever `Interface/AddOns` directory.
3. Check that the manifest is at `Interface/AddOns/SWMG/SWMG.toc`, with no extra enclosing folder.
4. Enable **Shadow Wizard Money Gang** in the character-selection AddOns list.

This build targets WoW Forever interface **16001**. It does not claim compatibility with Retail or other Classic clients. OneForAll is not required. SWMG's docked and popped-out windows use the same built-in dark theme. The launcher tab can match EllesmereUI and join Auctionator's shared auction-house tab row.

## Get started

Select SWMG at the auction house to open the Home dashboard. Type `/sw` to go to Home, including away from the auction house if you use the pop-out. The Settings gear and contextual **?** Help button sit beside Dock (or Pop out when docked). Use **Update market** for a market scan without leaving your current page; the shared progress bar stays visible. **Refresh list** checks prices relevant to the current list. Use **Shopping** to search saved prices. Scan modes and **Load complete scan** are under **Settings (gear button)**; saved snapshots remain available under **Settings > Scan options > Market history / Scan log**. Open **History** for this character's last 50 purchases and settled sales, newest first. **More > Accounting > Sales** shows individual settled auction sales with quantity, unit sale price, net proceeds, recorded time, and character/date filters. Choose **By item** for sales totals. Open your mailbox to import sales. Those records remain available offline. Saved-price searches and comparisons work away from the auction house; live quotes and transactions require it. Prices refreshed on one page feed the other saved-price lists and comparisons automatically; switching tabs does not require another full scan or reload.

History also shows **Profit by day** for the last seven local calendar dates, including today. Green bars show gains and red bars show losses from settled sales after the AH fee and recorded item costs. Hover a bar for exact amounts and cost coverage. Unknown-cost sales are excluded from profit and flagged. When none of the week's sales have a recorded cost, the chart shows the actual net proceeds instead. The chart follows the character filter and uses the date the sale mail was recorded; the sales list keeps its own date range.

Open your normal profession window once to import known recipes. SWMG saves them per character and updates them when profession data changes. Choose **All recipes** to explore professions or recipes your character does not know. Check search, profession, level, skill and profit filters if a list appears empty.

On a mage, the player trade window has **Water** and **Portal** buttons. Offering only conjured water selects Water automatically. Click either category to assign the payment, or click the selected category again to clear it. SWMG records completed trades with incoming gold, subtracts any change you give back, and counts the water handed over. Open **More → Accounting → Transactions → Mage services** for individual payments and separate water and portal totals over the selected dates.

The **Mage service profit** card on Home shows the last 24 hours, 7 days and 30 days. Each of the 30 bars shows profit for one 24-hour period. Water payments count in full. Each portal tip deducts a 20-silver rune cost by default. **Rune cost** sets the amount for future tips on this mage. Older tips without a saved cost use 20 silver. Hover a bar for its dates and exact amount, or click the card for the receipts in Accounting.

For automatic portal tips, party with just your customer. Cast a city portal and complete a gold-only trade with that same player within two minutes, in either order. SWMG logs the destination, payment, and one rune cost when it has a single matching pair. Use **Portal** in the trade window for larger groups or overlapping orders. Your manual tags take priority, and clearing a selected tag opts that trade out.

SWMG restores saved professions and recipes at login and checks for client-confirmed learned recipes in the background. If a new character\'s client does not expose its recipe data, opening that profession once still supplies the initial import; subsequent visits reuse saved recipes.

Under **Professions -> Crafting**, choose **Enchanting** from the profession dropdown to reveal **Disenchant** and **Craft -> DE**. These controls hide when another profession is selected; there is no permanent Enchanting tab. Craft -> DE still includes recipes from every crafting profession through its own filter.

Use **Pop out** and drag the bottom-right corner to make the window taller. Crafting, Craft -> DE and First Aid show more rows as space becomes available; docking restores the standard auction-house layout.

A small auction-house icon beside a crafting recipe means this character already has its output listed. Hover the recipe for the listed quantity and last check time. Opening Crafting at the auction house updates your owned listings once; away from the AH, the indicator uses saved listings, which may have sold since the last check.

Crafting **Options** contains recipe favorites, source notes and restock settings. **More > Accounting > Overview** shows gold activity, player balances, purchase spending and realized profit. Choose **Spending** above the chart for purchases by hour or day. The **Player gold** line shows the average recorded balance for each day. The heading shows the latest balance. Recorded trades already populate the Sales and Expenses sections. Accounting reports share character and date filters. In **Transactions**, select **Purchases** to see spending for the matching rows. **Refresh list** updates the report from saved records. Material valuation caps are under Enchanting **Options**; Vendor -> AH is a mode in **Deals**. Profession lists support scrolling, and pages remember your position and selection during the session. **Back** from item listings returns to the page that opened them.

Matching bag stacks share one Selling row with their total available quantity. Different gear variants remain separate, and equipment still posts one copy per click. Check **One only** beside Quantity to list one copy of each selected item. SWMG remembers this setting for each character. Uncheck it to fill the maximum available quantity and follow bag changes until you type a smaller amount.

Both **Selling** and **Auctions** show the total value of this character’s active auctions and estimated proceeds after the configured AH fee. The amount uses remaining units at your listing price and the reported bid for bid-only auctions. **Last listed** marks a saved snapshot. A **known** subtotal includes verified prices only.

In **Selling**, use **Sort** to group by item type or custom selling group, or choose name, quantity, unit price, or bag order. Choose **Alchemy first** to put finished Alchemy crafts, ingredients, and recipe items above other bag items. Items you can both make and use, such as Blackmouth Oil, appear once under Crafted. SWMG remembers the choice for this character. Within each group items are alphabetical. Click an item, then Shift-click another to select both and everything between them in the current sort order, including offscreen rows. Alt-click an item to fill the main auction house Buy search field, then press Enter to search. Ctrl-click toggles individual items and Ctrl+Shift-click adds a range to the existing selection. **Check selected prices** previews the batch and preserves your manual unit price. Ordinary clicking clears the multi-selection, and **Options > Clear selection** clears it explicitly.

Click **Check & undercut** to compare the lowest live price. If another seller is cheaper or tied with you, **Undercut & post** subtracts your configured amount. When only your listings are at the lowest price, **Match & post** keeps your price. Confirm within two seconds of the reply. If the check expires or the order changes, the next click checks again. After a successful post, repeat the live check for the next item. Advanced **Match lowest** and **Use undercut** also fetch a live price. For manual listings, **Check price gap** keeps the price you typed and checks the item if the last detailed check is missing or over 30 seconds old. Posting warns when both the lowest competing unit price and your proposed price are at least 30% below the next distinct price. The lowest price must have a single unit or fewer units than the higher prices combined. The warning shows both asks and the quantities at each price. Choose **Back** to change your price or **Post anyway** to keep it. If the server requires an extra posting click, the same button changes to **Complete posting**. Price floors, protected items and purchase limits still apply.

On **Auctions**, run **Check undercuts**, choose a cancellation type, then click **Cancel**. The dropdown defaults to **Undercut + tied** and remembers your choice for this character. **Items ahead** estimates all competing units at or below your unit price, assuming you posted first at that price. Hover over a row for the cheaper and same-price counts. **Undercut only** targets cheaper competing listings. **Tied only** includes equal lowest prices when the check finds competing units at your price. Batches skip ties with zero units ahead, protected or sold listings, and checks older than two minutes. Click **Cancel next** for each remaining auction or **Stop** to end the batch. To cancel one active listing without a price check, choose **Selected auction**, click its row, then click **Cancel**. Each cancellation forfeits its original deposit.

Select a row for details, history and its available actions. Material panels show saved cost estimates marked with `~`; **Check prices** obtains live prices and stock. Crafting and First Aid purchase materials for the full requested batch; **Have** shows existing bags and incoming purchases without reducing the buy quantity. The Buy panel tracks confirmed purchases for each ingredient against the original batch size. If a price limit cuts the batch short, the panel shows the next observed tier and your per-unit limit. Hover a Crafting ingredient to see its individual progress. Confirmed purchases within the current batch count toward it, and rechecking a partial batch resumes its remainder. After completion, **Check prices** starts another full batch. Each **Check prices** click sets automatic **Max/unit** limits for recipe ingredients to the lowest available live price plus 20 copper. Enter an amount for a fixed limit. Clear the field or type `Auto` to return to automatic pricing. After **Check prices**, **Avg/unit** shows the planned cost for each ingredient divided by the quantity being bought, including whole-stack extras. A tilde marks a rounded average. Hover over **Max/unit** for the limit mode and the full price breakdown. Scroll over the field to see more prices. The game can require a separate click for each protected purchase, posting or cancellation. Purchase and cancellation feedback shows server-confirmed progress, waiting states and the next action. Last results remain visible during the session, including after switching tabs; a sent request is not counted as completed until confirmed.

When you select an item, its details show SWMG's last observation and, if installed and enabled, BootyBayBroker's value for that item. Each source shows its age. The newer comparable figure appears first, with SWMG first on a tie or when BBB's age is unknown. A catalogue starting ask that could be a bid or stack total is labeled separately. Hover the price for the game tooltip and the source, or click it for price history and **BBB item link**. The history view includes item and vendor information and the last observed stock when available. Use **Open BBB Market** to search the item in the installed broker, or click **BBB item link** and press Ctrl+C for the full WoW Forever report in your browser. The optional BootyBayBroker addon (0.79.0 or later, price API v1) supplies its own scan or desktop-delivered value. SWMG reads it only for the selected item. These comparison values do not change sale, purchase or crafting calculations.

## Understand the numbers

In **Professions > Crafting**, click **Prices: Current** above **Options** to switch to **Prices: Safe**. Current uses the latest observed AH sale price. Safe uses the lower of that price and 125% of the 30-day median once at least three days have prices. Hover over a recipe to see both prices when the cap applies. SWMG remembers your choice for crafting profits, batches and Home. Neither mode changes material costs, the configured AH fee rate or purchase limits.

**More → Sniper** shows up to ten live price levels for the selected item. Set a maximum unit price and click **Refresh / Buy**. The first eligible result starts one purchase attempt. **Refresh list** and pressing Enter in the item field only display listings.

**Leave one at each price** and **Leave two at each price** buy the surplus at the lowest eligible tier. With 50 competing Runecloth and **Leave two** selected, Sniper requests 48. **Buy all within cap** includes all eligible units up to the available gold and shopping budget. When a mixed-price quote could hide a unit above your cap, Sniper requests the cheapest eligible tier. Individual auctions sell as whole lots.

For commodities, WoW returns a purchase quote before accepting confirmation. Sniper submits immediately when the quote and displayed stock satisfy your cap and reserve. An unavailable, expired or conflicting quote ends the attempt. Your next **Refresh / Buy** click can search again. If WoW requires a physical press, click **Buy** to continue.

**Post 1** lists a single copy from your bags at a separate preset price. **Sniper purchases** shows your character's last 50 confirmed buys. Beside it, **Activity** shows the latest 100 events for the current session. Hover a row for the item, quantity, order value and available server details. After a rejected commodity purchase, your next manual check records how much stock remains at or below the attempted price.

**Est. profit if all resold** uses all recorded Sniper buys of the selected item, including older receipts outside the visible list. It shows quantity bought, gold spent and estimated profit after the AH cut. The going price comes from competing buyouts in the last listing check. Sniper looks just past the cheapest 10% of competing units and skips offers at least 30% below that reference price. In small markets, a lone cheap unit needs at least two competing units above it to qualify. **Refresh list** updates the price without placing an order.

Saved prices describe the latest observations, not a promise that stock remains available. Summary scans can supply starting prices; purchase checks use live listings. Missing or unsupported prices stay unknown instead of being treated as zero.

Disenchant values are probability-weighted estimates. Fees, the price buffer and settings affect the displayed return; a positive expected return does not guarantee a profitable individual disenchant. Batch chances are estimates based on the available yield model.

Price history covers 90 days. Each market shares its five newest completed full scans across characters. Earlier full scans contribute to daily averages for each exact item variant and price type. Focused checks and partial scans use the current UTC day plus the previous seven days of detail before consolidation. Daily points retain sample counts; supply averages are weighted by recorded scans. The oldest retained day expires when its final observation reaches the 90-day limit. Latest actual quotes and market catalogues remain separate from chart averages for offline searches, tooltips, crafting and DE. Supply charts show observed auction availability, not confirmed sales volume. Realized profit depends on recorded proceeds and known costs; untracked costs cannot establish a reliable realized margin.

Sale proceeds are recorded from settled auction-mail invoices when you open the mailbox or collect mail, including with the normal mailbox controls. Delayed invoice details are retried briefly while the mailbox stays open. **More > Accounting** updates automatically; unknown acquisition costs do not hide a sale or count its entire proceeds as profit. Mail already collected before an invoice was recorded cannot be reconstructed.

Sale chat alerts are enabled by default and work away from the AH while you are online. Each message includes your local receipt time in HH:MM:SS format and the quantity (xN) when a new native sold-auction record confirms it. With **Rainbow accents** enabled, each sale or preview gets the next timestamp color. Older messages keep their original color. If the client has not supplied an unambiguous sold record, it says quantity unavailable. A brief delay combines companion notices; alerts do not query the AH or use an active stack size as the sold quantity. Toggle them under Settings (gear button) -> Auction sale chat alerts, and use the Sale alerts dropdown to choose the receiving chat window. The native coin sound plays once per sale by default; mute it with **Sale sound: ON/OFF** in the same dropdown. Choose **Send test message** to verify delivery and preview the enabled sound immediately. The destination is saved per character and falls back to default chat if the selected tab is unavailable. They report confirmed sales without estimating proceeds; collecting sale mail does not repeat the alert.

## Updating and saved data

Replace the `SWMG` addon folder with the new release while WoW is closed. Keep your `WTF` saved data. Back up any manual edits to `Overrides.lua` before replacing addon files.

The internal saved-data variable remains `ForeverDisenchantDB` for compatibility. The game saves it in the account's `SavedVariables/SWMG.lua`; these personal files are never included in releases.

SWMG 0.9.376 reads earlier saves and automatically compacts repeated live price checks when WoW saves the UI. The five most recent full scans stay detailed. Older full scans use weighted daily averages within the same 90-day window. You can still look up prices offline. **Back up your save before upgrading if you may need to downgrade.** Older versions cannot read format 4. SWMG pauses on an unreadable save to protect the original.

For an old installation still named `ForeverDisenchant`: close WoW, back up its addon and saved files, and copy each account's `ForeverDisenchant.lua` save to `SWMG.lua` only if an SWMG save does not already exist. Install the new SWMG folder and disable the old addon. Restart the client.

## License, feedback and credits

**Settings → Runtime checks** shows the slowest tabs, craft cost coverage, the latest missing cost, saved data size and recent errors. To investigate a slowdown, click **Sample 15 seconds**, repeat the slow action, then return and click **Refresh checks**. Local timings measure addon work. Server response time is separate.

**Refresh list** keeps the existing scan catalogue and updates shared quotes. The top bar distinguishes price checks from local result recalculation. Recipe pages retain completed results until prices, filters, recipe data or relevant price-age limits change.

When reporting a problem, include the SWMG version, the page/action involved, any Lua error, and whether the issue occurs at the auction house or offline. Please do not post your full saved data publicly.

SWMG's original code is Copyright (C) 2026 Syn1x and licensed under the GNU General Public License, version 3 or (at your option) any later version (GPL-3.0-or-later). See `LICENSE.txt`. It is provided without warranty.

Bundled recipe data is adapted from OneForAll by Smoergi and retains its upstream license and attribution. See `THIRD-PARTY-NOTICES.txt` and `COPYING-RECIPES.txt` in the addon folder. Catalogue snapshots may lag server changes. A private, dependency-free LibDeflate 1.0.2 copy provides scan compression under its zlib license; its original notice is retained in LibDeflate.lua and THIRD-PARTY-NOTICES.txt.

For source contributors, build and test instructions are in `docs/DEVELOPMENT.md`; release preparation is in `docs/RELEASE.md`.
