# Changelog

## 0.9.378

- Fixed overlapping market pages counting the same item variant more than once. The scanner keeps the latest usable price and quantity for each exact variant.
- Preserved valid rows and flagged incomplete scans when a result has no usable item ID.
- Fixed repeated prices in older detailed scans giving extra weight to daily averages and stock counts.
- Automatic 24-hour charts now show the freshest price series. Longer ranges use the newest series when coverage is tied. Catalogue prices and verified unit buyouts stay separate.

## 0.9.377

- Added a Dungeon loot switch in Settings. Turning it off closes SW Loot and stops tracking dungeon rolls.
- Renamed the tooltip switch to Item tooltip values and placed it beside Dungeon loot. Existing tooltip preferences are preserved.

## 0.9.376

- Improved cost tracking for repeated crafting, delayed inventory changes and missing craft start events.
- Improved cost matching when a cancelled item is reposted at the same price or several sales share one payout.
- Added session counts and the latest missing cost to Settings → Runtime checks.
- Reduced the size of saved price checks while preserving the 90-day history, offline prices and existing daily averages.
- Added timings for individual tabs and a 15-second background task sample.
- Limited memory used by derived price estimates and released outdated scan views.
- Improved material price checks for incomplete, empty and repeated auction listings.
- Added upgrade, offline history and release validation checks.

The new compact save format requires SWMG 0.9.376 or later. Back up your save before upgrading if you plan to switch back to an older version.

## 0.9.375

- Reduced repeated work when completing a market scan and refreshing a list of recipes and materials.
- Spread local scan processing across frames while keeping auction house request limits in place.
- Fixed a delay when a bulk scan returned item variants missing from the original catalogue.
- Sped up matching purchases to crafting costs, sales and auction returns on characters with long histories.
- Kept cached reports and receipt lookups available when the hourly history check finds nothing to remove.
- Fixed one-copper rounding differences in fee and price buffer calculations, including disenchant batch estimates.
- Added checks for incomplete listings, empty price levels and invalid purchase quotes.

## 0.9.374

- Fixed missing costs when a single auction payout covers several listings of the same item at the same price.
- Matched repeated cancellation returns to their original costs so reposts can carry those costs forward.
- Prioritized delivered material orders for the recipe they were purchased for.
- Added a one-time check for previously unmatched invoices with exact sold-listing records. Existing sale amounts and manually entered costs stay intact.
- Home now flags incomplete daily profit and shows how many sales have full cost records. Hover for the net sales still missing costs.

## 0.9.373

- Centered the Avg/unit heading and prices in the highlighted Crafting column.

## 0.9.372

- Added a highlighted Avg/unit column beside Max/unit in Crafting. After Check prices, each ingredient shows the weighted average for the planned purchase, including any extra units from whole stacks.

## 0.9.371

- The crafting Max/unit tooltip now shows the average price per item across all planned purchases of that ingredient. A tilde marks averages rounded to the nearest copper.

## 0.9.370

- Hover over Max/unit after checking crafting prices to see the planned quantity and subtotal at each unit price, plus the total for that material. Scroll over the field to see additional prices.

## 0.9.369

- Crafting now recalculates each automatic Max/unit from the cheapest available live listing plus 20 copper every time you click Check prices. Manual limits stay fixed. Hover over a limit to see which mode it uses.

## 0.9.368

- In Shopping, expand a live price with the arrow after Status to see sellers and quantities. Hover a seller for the individual quantities WoW reported. Shared totals are labeled when the seller split is unavailable.

## 0.9.367

- Moved the faction and neutral auction house selector to the Auctions tab, immediately left of ETA.

## 0.9.366

- Selling shows a gold coin and quantity for faction listings and a silver coin and quantity for neutral listings. A tilde marks saved counts.

## 0.9.365

- Home and Accounting include the priced portion of settled sales, including historical invoices that saved partial costs. Missing costs stay unpriced.
- Late auction mail credits the observed sale day when available. When the sale day cannot be established, the invoice date is used.
- Improved cost tracking for repeat crafts, delayed bag updates and batches. Posted units retain their own costs through sale or return.
- Using a tracked consumable retires its cost without creating a sale or loss.

## 0.9.364

- Separated neutral and faction scans, live price checks, listing prices, auction totals and 90-day price history. Item tooltips and SW Farm continue to use faction prices.
- Added an AH / NH selector beside More for checking the detected house, correcting it for the current visit, or browsing either saved market offline.
- Selling shows the quantities listed at each house. A tilde marks saved counts. Auctions labels rows with the active house.
- Existing scans remain in faction history because earlier versions did not record the auction house.

## 0.9.363

- Sale alerts and test messages now start with the colored timestamp. Other addon messages keep the SWMG prefix.

## 0.9.362

- Sale alert timestamps cycle through SWMG’s rainbow colors, even when multiple items sell in the same second. Turn off **Rainbow accents** to keep the original light blue.

## 0.9.361

- Added **One only** beside Quantity in Selling. It remembers your choice per character and limits both manual and undercut posts to one copy per selected item. Unchecking it restores the maximum available quantity.

## 0.9.360

- Offline Shopping shows a sortable Saved ask column and opens scan history when detailed price levels are unavailable.
- Charts can find uniquely matching auction variants for recipes and items without a level. Automatic chart selection shows the series with more price history and keeps catalogue prices separate from verified unit prices.
- Retained more item names for offline searches and enabled saved price history from profession sales away from the auction house.

## 0.9.359

- Selling now undercuts a tied lowest price, including when the AH groups several sellers together. If only your auctions are lowest, **Match & post** keeps your price.
- The posting click checks for a new tie or a departed rival before submitting. Your undercut amount, minimum price and price gap warning still apply.

## 0.9.358

- Selling defaults to 2 hours and remembers your character's duration. Selecting an item no longer restores the duration from an old auction. Saved prices and minimums stay intact.
- To give an item its own duration, choose **Options > Advanced settings > Save item settings**. Older item records stored automatic and manual durations together, so any previous item-specific exceptions need to be saved once again. Selling groups and multi-selection durations still apply.

## 0.9.357

- Switch between Current and Safe prices above Options in Professions > Crafting. Current remains the default. Safe caps the estimated sale price at 125% of the 30-day median when prices are available for at least three days.
- SWMG remembers the choice for recipe profits, batches and Home. Hover over a recipe to compare the observed and capped prices. Material costs, purchase limits and disenchant settings stay the same.

## 0.9.356

- Crafting and batch profit now use the latest observed sale price less the AH fee. Loading older price history no longer lowers the sale price used for crafting.
- Recipe tooltips show the sale price before fees. Batch details flag estimates that rely on older observations when a current price is missing.

## 0.9.355

- Material orders now show “Not enough gold” with the remaining cost and your balance when you cannot afford the order. Missing and expired quotes keep their own messages.

## 0.9.354

- Hover over ETA beside Total on Auctions for estimated after-fee gold due within 5, 15 and 30 minutes. Scroll through upcoming payouts by local arrival time, with a countdown, item, quantity and estimated gold for each sale.
- Sales without a delivery timer appear last and stay in the overall estimate. Older snapshots show combined amounts until the next auction update.

## 0.9.353

- From bags keeps recipes, quantities and scroll position in place when the profession window opens. Newly available recipes appear at the bottom, and temporarily unavailable crafts stay disabled in their original slots.
- Craft and Craft all ignore clicks if the button switches recipes while the mouse is held down.

## 0.9.352

- Check prices and Check & undercut now use the same live, lowest-first search. The posting click checks WoW's current listings again and requests a new price if the lowest competitor changed or the results are incomplete.
- Selling shows the lowest competitor and proposed undercut together. The preview total and after-fee amount use the proposed unit price.

## 0.9.351

- Sale alerts now show a small item icon when available, a soft blue timestamp and a gold quantity. Preview the new colors and icon with Send test message in Settings.

## 0.9.350

- Shortened the chat prefix to SWMG. Sale alerts still show the timestamp, item link and quantity.

## 0.9.349

- Selling checks live listings for the current item before each undercut, including each item in a multi-selection. Click again within two seconds of the reply to post. An expired check or failed post requires a fresh lookup.
- Advanced price suggestions also refresh the selected item. Checking a batch no longer replaces your manual price with a suggested undercut.

## 0.9.348

- Pattern, plan, schematic and recipe tooltips show separate saved AH prices for the recipe itself and one crafted item. Learn Recipes and Merchant's Favor use the recipe's own tooltip.

## 0.9.347

- SW Loot’s thin top border now uses the same slow RGB wave as the progress bars. It follows the Rainbow accents, Glow speed and Glow brightness settings.

## 0.9.346

- Added SW Loot, a movable tracker that opens automatically for group loot rolls in dungeons. See each player's choice and reported roll, the winner or an all-pass result, and scroll between simultaneous drops. Results stay visible for 30 seconds. SWMG remembers the window position.

## 0.9.345

- Item lists keep one line per row at every font size. Longer names use spare space before the next value, with full item names available on hover.

## 0.9.344

- Shopping now shows individual pieces of gear with their buyout and seller, including auctions at the same price. Grouped copies share the server's purchase offer. Unavailable seller names are marked Unknown.

## 0.9.343

- All SWMG text uses the font size selected in Settings. Long item names wrap instead of switching to a smaller font.
- Tables and scrollbars adjust to larger text across Shopping, Selling, Auctions, Professions, Disenchant and Accounting.

## 0.9.342

- Long item and recipe names can use two lines in lists. Shopping quantities, price ranges and Accounting cost information have more room.
- Buttons, column headings and other labels now shrink individually when space is tight. Shorter text returns to your chosen font size.

## 0.9.341

- Settings now has a **Font size** box with down and up arrows. Enter a size from 9 to 18, or click an arrow to change it by one. The default is 13.

## 0.9.340

- Added a **Font size** slider in Settings. Adjust SWMG text from 11 to 15 independently of window scale. The middle setting, 13, keeps the original size. Changes apply immediately and are saved with your preferences.

## 0.9.339

- Item price history now plots hourly averages in the **24 hours** view and daily averages across longer ranges and item previews. Hover a point to see how many observations contributed. The table still shows the underlying saved prices.

## 0.9.338

- Fixed duplicate auction sales from cached mailbox contents and drifting mail expiry times. Matching receipts across refreshes preserves separate copies of identical invoices, including sales collected through the standard mailbox.

## 0.9.337

- In **Crafting** and **First Aid**, **Review remainder** shows the updated material total and enables **Buy now**. Your original unit limits still apply to future price checks. First Aid also keeps its vendor-profit ceiling.

## 0.9.336

- The **Professions** craft bar follows the cast time of each individual craft and starts over for the next one. Its text continues to show completed crafts and how many are left in the batch.

## 0.9.335

- **Accounting → Profit details** adds a **Daily** bar chart beside the existing **Cumulative** view. Both use your selected scope, range, and Profit / loss or Cash flow metric. Hover a day for its exact amount. SWMG remembers your chart choice.

## 0.9.334

- **Professions** shows a compact progress bar when you use **Craft** or **Craft all** in **From bags**. It tracks completed crafts and the number left as you move between profession pages.

## 0.9.333

- Merchant’s Favor writs use the December 8 rewards and level requirements. Each named writ can be completed once per character.
- Writs show the maximum Coin Pouch payout. Choose **Best case / rep** to compare costs after the maximum payout. **Lowest cost / rep** continues to rank by upfront spending.

## 0.9.332

- Crafting checks your material limits first. **Review remainder** shows the live cost of the unbought ingredients. If that quote exceeds a limit, the same button switches to **Ignore limits once** and unlocks **Approve & buy** for that quote.

## 0.9.331

- **Professions → Crafting → From bags** now shows the crafted item's icon beside its rarity-colored name. Available craft counts appear in green, with muted gold column headings.

## 0.9.330

- Professions → Crafting adds **From bags** beside **Market details**. See which learned recipes your carried materials cover, enter a number of crafts, or use **Craft all** for one recipe. Counts update when your bags change.

## 0.9.329

- Crafting adds **Ignore limits once** to quote the remaining materials at current market prices. **Approve & buy** uses that quote for the batch and preserves your usual material limits.
- Crafting keeps the selected recipe open during a material check. If a quote expires or stock is unavailable, the panel explains why and lets you recheck market prices directly.

## 0.9.328

- Crafting now shows the average profit or loss per craft for the selected batch size. Material costs, the AH cut and return use the same price tiers as the batch total. Recipes that produce multiple items also show the profit or loss per item.

## 0.9.327

- Added **More → Enchant value**. Search enchantments by name or spell ID to see the material quantities, unit prices and estimated cost of one enchant. Saved prices work away from the auction house. At the auction house, **Refresh list** updates the materials for the matching enchantments.

## 0.9.326

- Other addons can use SWMG's farm loot valuation to look up an item's auction or vendor price.

## 0.9.325

- Mage alerts recognize short portal requests that name a route and offer a tip. An unanswered popup can alert again when the customer reposts after it expires. Declines and successful invites still suppress repeat alerts.

## 0.9.324

- **Learn recipes** now includes eligible unlearned recipes with a loss or unknown profit. Search by craft or recipe item name or ID. Choose **Options → Profitable only** to narrow the list.

## 0.9.323

- A successful Crafting refresh now shows **List updated**. Recipe outputs and shared ingredients are still checked together in bulk. The status flags unavailable prices when needed.

## 0.9.322

- Fixed **Refresh list** appearing stuck at zero on Crafting, Craft to DE, First Aid, Writs and Crates. Refreshes request the relevant items in batches of up to 50 and retry missing prices together.
- Refreshes now read browse results when the auction house returns them immediately and retry a dropped request once. Clients that require catalogue paging show how many listings have arrived.

## 0.9.321

- **Writs → Refresh list** checks the writ, the required turn-in items and ingredients for known crafting routes in bulk. Writs default to lowest cost per reputation and keep your selected sort.
- **Crates → Refresh list** checks the empty crate and each accepted fill, then recalculates cost per Favor. Forged reputation also reprices every level-eligible source of Favor to include the receipt cost in its cost per reputation.

## 0.9.320

- **Craft to DE → Refresh list** bulk-refreshes crafting reagents and possible disenchant drops for all matching recipes before ranking the top 25. Recipes with missing prices can enter the list when listings become available.
- **First Aid → Refresh list** bulk-refreshes materials for all matching recipes, including bandages hidden by the Profitable filter, and recalculates profit using the vendor payout.

## 0.9.319

- Crafting’s **Refresh list** now uses the same auction catalogue prices as **Update market** for recipe outputs and ingredients. Shared materials are priced once, and only recipe-related prices are saved.
- **Profitable** and **Learn recipes** now refresh eligible recipes even when their old price showed a loss or a price was missing. Recipes can enter or leave the results after a single refresh.
- Conservative pricing keeps its last valid ceiling while a new scan rebuilds price history. Hover a crafting recipe to see the latest AH price and the lower price used for profit when the ceiling applies.

## 0.9.318

- Professions' **Refresh list** now requests recipe outputs and shared ingredients together in groups of up to 50. Missing keys share one bulk retry pass. On clients without grouped item searches, SWMG reads the catalogue once and saves prices only for items in the list.
- The refresh summary identifies starting-price estimates for non-commodities. Use **Check prices** on a selected recipe for exact listings and a quantity-specific quote.

## 0.9.317

- Professions' **Refresh list** checks buyouts for non-commodity recipe outputs and ingredients. Commodities still refresh in batches, with a targeted listing check if an item is missing from the batch. The status shows how many distinct ingredients received a price. A confirmed empty listing clears the old quote before profits are recalculated.

## 0.9.316

- Auctions now estimates **Items ahead** from all competing units at or below your unit price, including grouped listings. One undercut check is enough, even if you posted earlier. Hover a row for the cheaper and same-price counts. Older estimates stay visible, while cancellation still requires a fresh check.

## 0.9.315

- Tightened Mage water alerts and auto-invites to recognize requests for water. Price comparisons and casual questions about water are filtered out, while trade shorthand, quantities, item links and direct requests still work.

## 0.9.314

- **Invite / Decline** still expires after 20 seconds. Sent invites now follow WoW’s party invite window. Once the customer joins, **Leave group** stays available for the life of the party, and **Create portal** stays available while that customer is present. The group preview also stays open until dismissed or a live request arrives.

## 0.9.313

- Fixed **Keep request open** leaving Mage water and portal requests on screen indefinitely. Unanswered requests close after 20 seconds. Sending an invite starts a fresh 20-second wait. Once the customer joins, their location and group controls stay visible until they leave or you dismiss the popup.

## 0.9.312

- With **Keep request open** enabled, the Mage popup shows the customer's current city or zone beside their name once they join your group. The location updates while the popup is open. **Test popup → Invite** shows a sample.

## 0.9.311

- Moved market scan settings to the top of Preferences. The right column now groups Mage services together, with the water and portal auto-invite checkboxes directly beneath the request controls.

## 0.9.310

- Moved the water and portal auto-invite checkboxes exclusively to **Settings → Alerts and appearance**. Mage request popups return to their compact layout.

## 0.9.309

- Added separate **Auto-invite for water** and **Auto-invite for portals** checkboxes to Mage request popups and Settings. Enable either or both per mage. Invites use your existing chat and pickup-city filters.

## 0.9.308

- Click **Invite** in the Mage test popup to preview **Leave group** and **Create portal**. Both buttons are simulated.

## 0.9.307

- Added **Keep request open** to Mage settings. The visible request stays up before and after inviting the customer. Once they join, cast the requested city portal or leave your group directly from the popup. Dismissing the popup keeps you in the party.

## 0.9.306

- Fixed **Check recipe on AH** and **Refresh list** for recipe scrolls such as Recipe: Greater Stoneshield Potion. Shopping uses the scroll's auction-house item level and can find it by name when a saved scan lacks its exact listing key.

## 0.9.305

- Mage alerts check the requested portal destination against your faction's three capitals. Alliance mages see requests for Stormwind, Ironforge and Darnassus. Requests such as “SW to Dalaran” are skipped even when Stormwind is your selected pickup.

## 0.9.304

- Mage request popups show how long ago the chat message arrived and close when it reaches 20 seconds old. Queued requests keep their original message time.

## 0.9.303

- The Mage request popup has a 50% thicker RGB border. The request heading and service type now share its animated wave.

## 0.9.302

- Mage alerts now show destination-only portal requests such as “WTB port to Darn” even with a departure city selected. The popup marks them “Pickup unconfirmed” so you can decide whether to invite.

## 0.9.301

- Mage alerts recognize pickup notes such as “in IF” before or after a portal destination. The selected city also filters water and food requests when the customer names their pickup city.

## 0.9.300

- Added Test popup beside Ports from in Mage settings. Drag the sample to position future Mage requests, even with alerts turned off.

## 0.9.299

- Added a per-Mage departure city filter for portal requests, including routes written destination first and common city abbreviations.
- The Mage request popup can be dragged and remembers its screen position. A thin RGB wave follows all four edges and uses the existing glow controls.

## 0.9.298

- Mages can see a prompt when a player asks in chat for a portal, conjured water, or food. The prompt shows the sender and their message. Invite sends a group invitation and Decline dismisses it. Repeated requests from one player are suppressed for two minutes.
- Mage request alerts are enabled by default and can be toggled per Mage in Settings under Alerts and appearance.

## 0.9.297

- Selling’s Alchemy first sort now groups potions, elixirs, flasks, and draughts at the top. Fermenters and other Alchemy tools have their own group below the materials.

## 0.9.296

- Added a sortable Profit column between Net proceeds and Recorded in Accounting’s individual sales. It shows realized profit or loss for the full quantity sold. Click Profit to see the largest gains first, then click again for the largest losses. Sales with unknown costs stay at the bottom in either order.

## 0.9.295

- Fixed the profession cooldown list on Home and in Professions. Ordinary recipes with zero charges no longer appear. Existing saves keep their observed transmute timers, and active cooldowns appear first, soonest to finish first.

## 0.9.294

- Fixed the Crafting details panel so Price history and Market details no longer cover batch profit, material costs, or the AH cut. Longer purchase messages have a separate space below the totals.

## 0.9.293

- Mage water sales now retain the offered stacks when the buyer's gold arrives in a separate update within the same trade. SWMG checks carried water counts from the moment the trade opens and handles empty slots and late acceptance updates.
- On a mage, **Settings → Runtime checks → Last water trade** shows the latest receipt or the reason SWMG could not verify the sale.

## 0.9.292

- Fixed a missed mage water sale when the trade window cleared its slots or gold before the completion message arrived. SWMG keeps the accepted quantity and payment for the receipt.
- When the completion message is missing, SWMG can confirm a water sale from the agreed payment entering your wallet and the exact water quantities leaving your bags. Duplicate notifications count once.

## 0.9.291

- In a two-player party, SWMG automatically records a portal tip when your party member pays you in a gold-only trade within two minutes before or after your successful city portal cast. The receipt shows the destination and applies your configured rune cost once.
- Manual Water and Portal tags take priority. Clicking a selected tag to clear it opts that trade out of tracking.

## 0.9.290

- The mage Home card shows rolling 24-hour, 7-day and 30-day profit, with one bar per 24 hours. Hover a bar to see its period and exact profit or loss.
- Portal tips deduct 20 silver each by default. Change **Rune cost** on the card for future tips. Older tips without a recorded cost use 20 silver. Water payments count in full.

## 0.9.289

- Home shows mages their water income, portal tips, and combined earnings since local midnight. Click the card to open that character’s mage service receipts in Accounting.

## 0.9.288

- Mages can tag player trades as Water or Portal. Water-only trades select Water automatically. Accounting’s Mage services filter shows completed payments, water quantities, and separate income totals.

## 0.9.287

- Accounting’s Player gold graph shows one average balance per calendar day. The balance above the graph still shows the latest recorded gold.

## 0.9.286

- Clicking a price level or individual stack in Shopping fills the editable Max / unit field with its per-item price.

## 0.9.285

- In every Sniper buy mode, Refresh / Buy makes one purchase attempt when the selected item has eligible stock. A failed quote, missing listing, or completed purchase waits for your next click.

## 0.9.284

- Sniper's Leave two submits a repriced commodity quote immediately when the quoted total proves every unit is within your cap and the displayed stack still has the surplus.
- An above-cap or conflicting quote ends the attempt without another search. If the client already shows a smaller eligible stack, Sniper can request that quantity immediately.

## 0.9.283

- In Leave two, a Refresh / Buy click requests a commodity quote as soon as its matching listings arrive. Activity marks the request on the Stack found entry. Error 10 recovery still starts with a refresh-only click.
- When a within-cap quote disagrees with the listed total, Leave two retries a changed listing and stops if the discrepancy persists.

## 0.9.282

- After an internal auction error, the next Sniper press refreshes the selected commodity in the open auction house. The following buy uses the new listings, price cap and reserve.
- A refresh clicked while the auction house is briefly busy waits for the server to accept the item lookup.

## 0.9.281

- Leave two stops a buy when the whole server quote matches a higher tier above the cap and the visible cheap stack is unchanged. A smaller visible stack can still be bought at its matching price.
- Activity labels the listing estimate when WoW rejects a request before returning a purchase quote.

## 0.9.280

- In Leave two mode, Refresh shows the eligible stack. The next press requests the surplus directly and submits the buy on WoW's first matching quote.

## 0.9.279

- Leave two can buy the full surplus at one price in one purchase when the live listings and purchase quote agree. The stock check includes the two units to keep.

## 0.9.278

- Repeated Refresh / Buy clicks preserve the current listing check and let a split purchase continue after each receipt. A failed or timed-out price check can still be retried.

## 0.9.277

- A commodity buy can recheck the selected item and continue with the remaining stock on the original click. Leave two verifies two competing units before each purchase.
- Orders use smaller quotes whenever a bulk total could conceal a unit above the configured cap. Confirmed purchases count toward the original requested quantity and shopping budget.
- Late item-and-quantity receipts can reconcile timed-out purchases separately from a subsequent order.

## 0.9.276

- Added a **Leave two at each price** buy mode. One owned unit can count toward the two. The listing preview and purchase both adjust when that unit sells or another buyer takes some of the stack.

## 0.9.275

- Commodity buy requests now use the displayed unit price for the quote and enforce the configured spending cap on the response. When a quote moves to a visible higher price tier, a smaller order can be checked immediately.
- A button press can resume an interrupted partial quote with its quantity and reserve intact. Activity distinguishes an interrupted quote from a submitted purchase.

## 0.9.274

- Added **Reset session** beside Sniper's estimated resale profit. One click clears the character's Sniper purchase list, quantity bought, gold spent and estimated profit for all items. History and Accounting keep every recorded transaction.
- The session survives a reload or logout. Purchases count when WoW confirms them, including a receipt that arrives just after a reset.

## 0.9.273

- Sniper's Refresh / Buy button can request a fresh purchase quote while an item price recheck is waiting or after it fails. Repeated presses keep one order in flight. The retry respects the original quantity, unit cap, and Leave one setting.
- Sniper ignores auction errors from an earlier request while its price recheck is still waiting to be sent.

## 0.9.272

- Sniper validates changed commodity quotes in one pass through the game's listings. It now finds newly affordable tiers even if WoW returns them out of price order, and Leave one requires an actual owned unit before counting it as the reserve.
- Status updates reuse the displayed price rows and resale calculation. Closing Sniper releases the completed trade's listing data while keeping the receipt.
- Late quote events and Activity log errors no longer discard a submitted purchase. Interrupted quotes release the controls, and delayed quotes use the original Buy click's expiration.

## 0.9.271

- Sniper can buy a smaller quantity on the same click when fresh commodity listings look cheap but WoW still quotes the full stack above your cap. It halves the requested quantity until it can verify a fill. Leave one checks that a spare is available at the protected price and requests a separate quote for the quantity to buy.

## 0.9.270

- Sniper now rechecks the selected commodity once when a purchase quote exceeds your cap while the listings still show the requested quantity within it. The same Buy click uses the refreshed stock and honors Leave one. If the server still quotes above your cap, the listings panel marks the displayed price as an estimate.

## 0.9.269

- One Sniper Buy click now follows repeated drops in commodity stock. Each smaller order uses the current listings, your original unit cap and your Leave one setting. Only the final confirmed purchase is recorded.

## 0.9.268

- Sniper can buy a smaller quantity from the current commodity listings when some units disappear or move above your cap. The same Buy click requests a quote for the remaining eligible units and honors Leave one at each price. If stock shrinks again, the button shows the new quantity for a direct buy.

## 0.9.267

- Sniper reports how much a server quote exceeds the stack maximum and compares it with the latest competing listings for the requested quantity. Activity tooltips show fractional-copper averages between their two neighboring copper amounts.

## 0.9.266

- Sniper shows the listing quantities used to check a changed commodity quote. Activity identifies units above the cap, a protected last unit, or a difference between the server quote and the visible stack total.
- Leave one can fill across prices when your own listings cover the lower reserves. Each purchased unit must fit your cap, and the order stays within the quantity you clicked.

## 0.9.265

- Sniper shows quantity bought, total spent, the current competing resale price and estimated profit after the AH cut for the selected item.
- The estimate uses confirmed purchase costs, excludes your own listings and filters unusually cheap offers with little stock. It updates on purchases and listing checks.

## 0.9.264

- Sniper gives live listings, purchases and activity equal space.
- Sniper purchases now show the average paid per item beside the total for each confirmed purchase, including saved purchases.

## 0.9.263

- Sniper uses the entered maximum per unit for commodity purchases. A higher live quote can fill when the requested quantity is available within the cap and the selected buy mode.
- Activity shows the quoted unit price beside the cap when that check fails. If WoW's stack total exceeds the allowed total, the row shows the two totals instead. Hover for the original estimate and quote details.

## 0.9.262

- After a rejected Sniper purchase, the next click checks that item directly. An auction error or a busy server releases the controls immediately. An unanswered recheck expires after two seconds, including time spent loading additional price levels.
- The last price levels stay visible during the check. You can change items, adjust the cap or buy mode, or use Post 1 while it is running. A new purchase requires fresh listings.

## 0.9.261

- One Sniper buy click authorizes the displayed commodity order. SWMG requests the quote as soon as a completed listing check has a match on that click, and submits a qualifying quote on arrival. Extra clicks cannot duplicate an in-flight order.
- Activity shows the match, submission and server outcome. A more expensive quote shows WoW's offered total and distinguishes a price increase from a quote above the configured cap.

## 0.9.260

- Restored Sniper's ten lowest price levels as individual rows showing unit price, available quantity and buy status. The previous result stays visible during refreshes and purchase attempts.
- Sniper now submits a ready commodity quote from the same **Refresh / Buy** button and releases its quote after WoW explicitly rejects a purchase. Repeated clicks keep one order in flight, and you can check again from the same page.

## 0.9.259

- Sniper now shows live listings, confirmed purchases, and a scrollable Activity log side by side. Activity keeps the latest 100 events for the session, including matched stacks, submitted orders, changed stock, server rejections and confirmed buys. Hover an event for its price, quantity and available diagnostic details.

## 0.9.258

- Sniper's **Refresh / Buy** button supports repeated manual clicks. It requests a purchase immediately for a qualifying stack already available in the client, or checks the selected item once. A result that arrives during a click can be bought on that same click.
- Holding the button, finishing a purchase or post, and receiving a rejection no longer start another check. On the next manual refresh after a rejected commodity purchase, Sniper still compares stock before and after.

## 0.9.257

- When the auction house rejects a confirmed Sniper commodity order, Sniper rechecks that item once and shows how many units were available at or below the order price before and after. A new purchase requires a new click.

## 0.9.256

- Hold Sniper's Refresh listings button to keep checking one item. On a match the button shows the quantity and cost. Release to buy, or slide off to cancel. A quick tap still checks once when the result arrives later.
- Pressing an already-visible Buy submits immediately. Both paths use the selected buy mode, unit cap, budget and live stock checks.
- Sniper requests additional listing pages as soon as the auction house accepts another request.
- For stacks covered by the first price tier, Buy requests the quote after reading one listing. Before spending gold it checks the current tiers, including changes to the unit you chose to leave behind.
- Sniper errors now show whether the failure occurred requesting a price or confirming a purchase, along with elapsed time. A rejected or already-submitted order no longer sends a second cancellation to the auction house.

## 0.9.255

- Sniper releases failed or dropped price checks so you can retry from the same auction house visit. A silent listing request or throttle wait times out after eight seconds without progress.
- A missing Sniper commodity quote also times out after eight seconds. Submitted purchases continue waiting for their normal server receipt.
- During a recheck, Sniper labels the previous quantities as the last check. A fresh live result is required before the Buy button returns.

## 0.9.254

- In Selling, Shift-click selects a range of items. Alt-click copies the item name to the main auction house Buy search without changing your selection or draft.

## 0.9.253

- Shopping and market scans count listings correctly when a row has no auction ID. Gear without an ID still contributes to market prices and volume, and other gear listings remain available for disenchant deals.
- Crafting and disenchant tracking reuse bag observations while waiting for the game to confirm inventory changes. Nearby players' spellcasts no longer trigger auction UI updates.
- Mailbox accounting checks ordinary letters against active receipts in one pass, reducing work for characters with long sales histories.
- Sniper now explains when displayed prices have expired and a fresh stock check is needed.

## 0.9.252

- Sold rows in Auctions show the buyer's character name when WoW supplies it. Hover or select a sold row for the full name.
- New settled sale invoices retain the reported buyer. Hover a sale in History or select it in Accounting's individual sales view to see the name.

## 0.9.251

- Sniper now remembers a buy mode per character. Keep one at each price or buy all eligible stock at or below your unit cap. Switching modes updates the preview immediately.
- Buy all combines eligible commodity price tiers into one order and includes single remaining listings. Individual auctions still take one Buy click per lot.

## 0.9.250

- Single-item price checks send on click when the auction house is ready. Repeat checks use WoW's native listing refresh when available, including after a confirmed Sniper or Shopping purchase. A throttled lookup resumes when WoW signals readiness.
- Live listings skip a redundant sort when prices already arrive in order. Sniper checks the reserve once for an individual auction buyout and still rechecks commodity stock when the server returns the quote.

## 0.9.249

- Added a purchase log beside Sniper listings. Scroll through this character's last 50 confirmed Sniper buys, newest first, with item, quantity, total paid and purchase time. Tracking starts with this update and survives a reload.

## 0.9.248

- Fixed Sniper Buy returning to Refresh after the auction house throttled a click. A checked listing stays actionable for 30 seconds and is rechecked at purchase.
- If stock at the displayed commodity price shrinks, the same click buys the remaining surplus within the displayed quantity and total. A confirmed own listing counts toward the one unit kept at its price.
- Higher commodity prices now show which cheaper reserve blocks them.

## 0.9.247

- Sniper shows the ten lowest buyout levels. Changing the buy cap keeps those levels visible, grays out higher prices, and highlights surplus within the cap. **Next buy** marks the price a fresh purchase can reach.
- Added **Post 1** to Sniper. Set a separate posting price in gold, silver and copper to list one copy of the selected item from your bags. The addon remembers the preset and refreshes that item when the auction house confirms the post.

## 0.9.246

- Sniper can look up live listings with the price fields empty. Enter an item and click **Refresh listings** or press Enter to see prices and quantities. Set a positive maximum per unit to enable a purchase.
- Sniper now shows search feedback below the button. When all buyouts exceed the maximum, it shows the lowest live price.

## 0.9.245

- Added experimental **More → Sniper**. Set an item and a maximum unit buyout in gold, silver and copper. Use the same button to refresh its live listings and buy the surplus. Confirmed purchases update Accounting and refresh the item.
- Sniper keeps one unit at each price. Commodities stop when the cheapest eligible tier has one unit left. Individual auctions can skip reserved price tiers and keep the smallest whole lot when a stack cannot be split.

## 0.9.244

- Shift-click an item in Selling to fill the main auction house Buy search field with its name. Press Enter to search. Alt-click selects a range for selling, and Ctrl+Shift-click adds a range to the current selection.

## 0.9.243

- Crafting shows material cost, auction fees and estimated profit for the selected batch. Saved price tiers reveal how many crafts are individually profitable and when ingredient stock runs short.
- DE item metadata now uses a smaller format. Existing entries convert in the background and keep their original timestamps. Market scans and all 90 days of price history keep their existing retention rules.
- Home compares the last two complete market scans for Shopping list items that returned to stock or reached their target price and favorite crafts that became profitable after fees.

## 0.9.242

- Incomplete auction responses retry once and preserve saved prices if the server still has no result. Material scan retries count each listing once.
- Crafting and crate price checks use the full quantity of individually listed items at each price. Each purchase still checks the live auction ID and price limit.
- The Shopping “All at price” column sorts by the displayed total. Repainting the same price levels reuses the existing sort.
- Profession inventory keeps its last complete mailbox count while mail pages and attachments load. Repeated inbox updates with the same contents reuse the existing profession calculations.
- Accounting catches changes to a sender's item costs between previewing and recording an alt transfer.

## 0.9.241

- Shopping shows how many individual scrolls are listed at each price, the buyout for one, and the total value of that price level.
- Enter a quantity and use Buy next after each confirmed individual buyout. Shopping refreshes availability, counts down the remaining copies, and stops when the next auction exceeds the selected price.

## 0.9.240

- Shopping lists the lowest reported bid on the left and the lowest auction buyout on the right. Results sort by buyout. Commodities show the cost of one unit.
- Previously checked items reuse exact buyouts from saved listings. Refresh list fills in bids from the auction house.

## 0.9.239

- Shopping results show the starting ask on the left and the buyout per unit on the right. The default sort is lowest buyout first.

## 0.9.238

- Shopping shows the lowest recorded buyout per unit alongside the starting ask and sorts by lowest buyout by default. Items without a known buyout appear below priced items.
- Refresh list checks buyouts for matching items at the auction house, including auctions whose starting ask is a bid.

## 0.9.237

- SW Farm shows the selected mob’s mapped spawn points on the zone map and within minimap range. The Pins menu shows how many spawns are mapped in the current zone.
- A separate RGB glow follows a living mob when the client reports its position. Mapped spawns stay in place when a mob patrols, is pulled, or dies.

## 0.9.236

- SW Farm shows chest and mob pins only within the visible minimap. Distant chests no longer create a yellow-boxed marker at the edge. Detected chests with a known location still glow in RGB.

## 0.9.235

- Detected chests glow on the zone map and minimap while the client tracks them. The halo cycles through SW Farm’s RGB colors and clears when tracking ends. Hover a glowing chest to see its detection status.

## 0.9.234

- SW Farm chest spots now use a custom gold-banded arcane chest with an amethyst lock on the minimap and zone map. The minimap keeps a thin gold frame around the offscreen guide.

## 0.9.233

- Fixed chest pin artwork on the minimap and zone map. Chest markers have a gold outline and stay inside the visible edges of cropped minimaps.
- Added support for OpenMap's stitched terrain and a directional chest marker when the client cannot supply minimap measurements.

## 0.9.232

- SW Farm shows looted item counts from epic to common, with the same order in the recent drops tooltip.

## 0.9.231

- **Chest spots** now marks known spawns across the zone map, including zones you have never visited. When no chest spot is in minimap range, a gold-bordered icon points toward the nearest one. Hover for its coordinates and distance.
- Expanded chest coverage in Eastern Plaguelands, Zephras Isle, Riverglades and other zones. Nearby Solid Chests and footlockers retain their individual locations.

## 0.9.230

- Added a single **Pins** dropdown beside the SW Farm drops arrow with independent minimap checkboxes for chest spots and mob spots.
- Choose a mob from the current zone or track your target. Bundled outdoor spawn references work with Questie disabled. Personal loot locations and manually marked chests are saved across sessions and characters.

## 0.9.229

- SW Farm shows four colored item counts for common, uncommon, rare, and epic loot. Each item in a stack counts toward its rarity. Hover over the recent drops arrow for labeled counts and the session total.

## 0.9.228

- Selling fills the selected item's price when its saved quote arrives and preserves manually entered prices.
- Saved searches evaluate the price history of matching deals while older scans are still indexing. Writs, Crates, and vendor bargains update from the same saved prices.
- Market History shows the latest catalogue and recent checks while older price ranges load.
- Refresh list can resolve an item variant from its own saved history without waiting for every other item.

## 0.9.227

- Crafting, Craft → DE, Disenchant and other saved-price views share on-demand item lookups while older history loads. Recipes reuse reagent prices across pages and respect exact variants, sold-out observations and the selected price-quality settings.

## 0.9.226

- Shopping finds previously seen items while older prices load. Items absent from the latest complete scan show None listed and open their price history directly. Selected items can read their own saved scan and daily history before market-wide statistics finish indexing. Existing saves build the lookup once in the background and display matches as they are found.

## 0.9.225

- Each market keeps its five newest completed full scans in detail across characters. Older full scans contribute to weighted daily price and supply averages for 90 days. Consolidation runs in the background after a full scan and reuses daily summaries for unaffected dates.

## 0.9.224

- Item price charts show the latest saved scan and live price checks immediately when available. Older observations fill in as the archive loads. Charts reuse decoded observations when changing filters or paging through results.

## 0.9.223

- Gave the SW Farm Running wave richer colors and a lighter blue for readability at small sizes.

## 0.9.222

- SW Farm’s Running label now displays a satin rainbow wave. It follows the rainbow toggle, speed, and brightness in Settings.

## 0.9.221

- Removed the Source column from SW Farm’s recent drops. The compact list shows each item, its quantity, and its stack value.

## 0.9.220

- SW Farm combines Start and Stop into one button. P pauses or resumes the session, and CLR clears it.

## 0.9.219

- Item gold uses vendor sell prices for gray drops. Other drops use their latest saved AH price, falling back to their vendor sell price. Recent drops shows the source beside each stack value.
- The farm tracker and drop history now default to 20% background transparency. The session controls have even spacing and CLR has extra room on both sides.

## 0.9.218

- The farm tracker uses saved auction prices for dropped items, gold total, and gold per hour. New market prices revalue the whole session, including items that have scrolled out of recent drops. Items without a matching price are marked unpriced.
- The tracker and its drop history default to 80% background transparency. Adjust the Farm window transparency slider in Settings for a live preview.

## 0.9.217

- The gold tracker’s arrow opens a scrollable history of the last 100 personal item drops. Each entry shows the item, quantity, and vendor value of the stack.
- The compact controls now include P to pause or resume and CLR to clear the session. Paused sessions keep their drops, gold totals, and elapsed time across reloads.

## 0.9.216

- Added mobs killed to the top of the floating gold tracker. Solo and group kill credit count during a running session.
- Gold total and gold per hour now combine quest rewards, looted coins, and the vendor value of looted items. Existing sessions keep their elapsed time, quest rewards, and loot values.

## 0.9.215

- Made the floating gold tracker more compact with tighter row spacing and smaller Start, Stop, and Clear buttons. Unpriced loot counts appear beside Items looted.

## 0.9.214

- Added a movable gold session tracker. Use `/swf` anywhere to show or hide it. Start, Stop, and Clear control the current character’s session. The tracker shows elapsed play time, gold gained and spent, quest rewards, net gold per hour, and the vendor value of looted items. Tracking continues while hidden and resumes after a reload.

## 0.9.213

- Unit asks now display in gold, silver, and whole copper. An average below one copper shows as `<1c`. Shopping still compares exact per-item prices and uses the full stack buyout for purchases.

## 0.9.212

- Mailbox collection records a settled sale before taking its gold. Other ready mail can be collected while an invoice is loading, including when several sales look identical.
- Selling includes items in the reagent bag. Bag and bank stock use separate container ranges, and selling drafts survive a temporarily unavailable auction item key or quantity.
- Writ costs and reputation rankings use accessible vendor offers with enough stock and compare whole bundles against the AH price.
- Offline Shopping displays the newest saved price tiers from characters on the same market and identifies who checked them.
- Accounting keeps completed results visible while updates run. Unchanged ledgers can stay cached across minute boundaries.
- Full market scans skip preparing the on-demand market history overview. Item price history and charts remain available.

## 0.9.211

- Reunited character records created when the realm name was missing at login. History, purchases, sales, learned recipes and archived prices are available together.
- Material buying compares whole-stack totals. Large mixed-stack quotes are calculated across frames. First Aid can combine smaller cloth listings into a complete craft within its price limit.
- Reduced the work required to save and reload large scan histories. Offline prices and the 90-day retention period are preserved.
- Writs and crates reuse their results when bags and prices are unchanged. They refresh when prices expire, stock changes or a daily writ resets.
- Single-auction cancellation explains when the fee is unavailable. Accounting shows when a sale is missing its proceeds before a cost basis can be entered.

## 0.9.210

- Simplified History to a full-width chronological list of the current character's last 50 auction purchases and sales combined. Each transaction has its own row, including repeat trades of the same item.

## 0.9.209

- History supports sorting all six columns within the latest 50 matching transactions. Click a heading again to reverse the order.
- Select a purchase or sale to see its item prices, price chart, stock and sales in the right-hand panel.

## 0.9.208

- Restyled Shopping item details to match SWMG. Prices and trading figures use compact rows, and the price chart uses the same line and price labels as Stock & sales. Both scan medians stay visible when a Companion quote is available.

## 0.9.207

- Shopping shows SWMG's saved price, 7-day median and 30-day median when there is no Companion quote.
- Added an optional BBB daily market value line to item price charts. Turn on **BBB price history** in Settings to compare a compatible Companion's available history with your own scans. Hover a purple point for its UTC date and value.

## 0.9.206

- Added small arrows beside sortable column names. The active column shows the sort direction, including the default profit order in Accounting’s sales-by-item report. Click a heading to sort or click it again to reverse the order.

## 0.9.205

- Click a Shopping result to see how many units are listed at each unit price. The auction house checks live listings. Away from the AH, Shopping shows the last saved price levels for that item. Open a shared price to choose an exact auction stack. Back restores your place.

## 0.9.204

- Redesigned Shopping's item panel with a price comparison, a gold price chart, and trading statistics. The newest comparable SWMG or BBB quote is highlighted. Stock & sales opens the detailed activity view. BBB report provides the cross-house comparison and market-wide estimates.

## 0.9.203

- Moved History directly after Professions in the main navigation.

## 0.9.202

- Selected items show the latest SWMG observation alongside an optional BootyBayBroker value, with source and age. Click the price for item level, vendor value, observed stock and price history. Open the optional BBB Market in-game or copy the link to its full WoW Forever item report.
- Shopping shows item details as soon as you open listings, including while the search runs or when it returns no offers.

## 0.9.201

- Crafting and First Aid show how many units of an ingredient you have bought for the requested batch and how many remain. If the price limit cuts the batch short, the buy panel shows the next observed unit price and your limit. Hover an ingredient in Crafting to see its own counts.

## 0.9.200

- Opening SWMG from the auction house, reopening its pop-out, and typing `/sw` now land on Home. An outstanding auction transaction stays on its current page.

## 0.9.199

- Removed saved selling, cancel/repost and crafting queues, their dashboard links, and the material and alt-transfer plans built from queued crafts. Restock suggestions use actual inventory and listings. Selling, bulk cancellation and recipe material purchases work directly from their pages.

## 0.9.198

- Auctions now has one cancellation dropdown and one Cancel button at the top. Undercut + tied is the default. Choose Undercut only, Tied only, or Selected auction for a narrower action. SWMG remembers the choice per character.

## 0.9.197

- Restored a faded gray finish to action buttons across the addon, including disabled and pressed states.

## 0.9.196

- History now shows gold spent and sale proceeds received after AH fees for the latest 50 transactions matching the selected filter. The totals include all rows in the list and flag unknown amounts.

## 0.9.195

- Added a Both, Buys, and Sales dropdown to History. Each choice shows the latest 50 matching transactions and is remembered per character.

## 0.9.194

- Added a History tab for the current character's 50 most recent auction purchases and settled sales. Each receipt shows the item, quantity, unit price, total paid or received, and recorded time. Sales totals exclude the auction fee and returned deposit.

## 0.9.193

- Made item names, prices, tabs, buttons and input fields easier to read with a bundled semibold font. SWMG uses the same font with or without a UI skin. Chinese, Korean and Russian clients continue to use their localized game font.

## 0.9.192

- SWMG now uses its own flat charcoal buttons, input fields, panel backgrounds and typography in both docked and popped-out windows. The auction-house launcher tab still blends into the host UI and respects Auctionator's shared row.

## 0.9.191

- Fixed SWMG pushing Auctionator's Shopping, Selling, Cancelling and Auctionator tabs past the edge of the auction house. The shared tab row now follows the auction window when opening, resizing, docking or popping out SWMG.

## 0.9.190

First Release build for WoW Forever 1.60.1, promoted from 0.9.190-alpha.

- Open More > Accounting for gold activity, spending, individual sale receipts and totals by item.
- Filter Transactions by Purchases to see how much you spent on the items in your search.
- Use your saved auction and profession data across the release, including offline prices, scan history and character recipes.

## 0.9.190-alpha

- Moved auction sale history into More > Accounting > Sales. Switch between individual receipts with the seven-day chart and totals by item.
- Added transaction type filters and a spending subtotal for matching purchases. Cost entry appears when a sale is selected.
- Accounting reports share character and date filters, including recorded alts, and refresh from local records. Profit details now follows the same character history as Overview.

## 0.9.189-alpha

- Fixed More > Accounting failing to open after a reload because the Overview used an invalid vertical text alignment.

## 0.9.188-alpha

- Redesigned Accounting's Overview with a scrollable gold activity feed, a player-gold history chart, and Sales, Expenses and Profit summaries. Compare total and average daily amounts, top sale and purchase receipts, and the items that earned or cost the most.
- Switch the chart to Spending to see recorded purchases by hour or day. Existing receipts populate the trading summaries immediately. Wallet balances are sampled from login onward and retained for up to 90 days. Profit details still provides the fee, deposit and cash-flow breakdown.

## 0.9.187-alpha

- Show the estimated AH cut and fee percentage beside net sale value in Crafting, Learn recipes and Merchant's Favor recipe details. Multi-craft material estimates also show the batch's total AH cut beside its profit.

## 0.9.186-alpha

- Default new auction listings and selling groups to 2 hours. Existing character, item and group duration choices still apply.

## 0.9.185-alpha

- Keep the chosen auction duration across Ctrl- and Shift-selected items and when the saved selling queue advances. Changing the duration midway applies it to the remaining posts.

## 0.9.184-alpha

- Align the four Auctions amounts on one line. Total adds the estimated after-fee value of active listings to the gold on the way and updates as listings expire and payouts arrive.

## 0.9.183-alpha

- Show estimated gold on the way in the Auctions header beside active listed value. It totals pending sold portions after the configured AH fee and drops them as their delivery timers expire.

## 0.9.182-alpha

- Keep completed undercut checks when an auction sells during a check. Fully sold listings drop out of the check, and SWMG automatically rechecks affected items that still have active listings.

## 0.9.181-alpha

- Order the sold section of Auctions newest first beneath active listings. The order survives refreshes and reloads, including separate sales from the same stack. Sales first seen together use the payout countdown when available and otherwise keep their initial server order.

## 0.9.180-alpha

- Show the active listed value and estimated after-fee payout above Check undercuts on the Auctions tab.

## 0.9.179-alpha

- Show the number of units this character has listed next to the auction coin in Professions → Crafting. A plus sign marks a partial count.

## 0.9.178-alpha

- Clicking another WoW window moves the SWMG pop-out behind it and releases the active text field. Click the pop-out to bring it forward again. Dropdowns and price warnings stay within their window.

## 0.9.177-alpha

- Show this character’s active auction value and estimated proceeds after the AH fee at the top of Selling. The total follows remaining quantities, posts, sales, cancellations and expirations.

## 0.9.176-alpha

- Fix gear posting from Selling. Manual and undercut listings now submit the chosen buyout with the starting bid left empty, including when the server requests a second posting click.

## 0.9.175-alpha

- Replace the below-crafting-cost posting warning with a warning for a thin, low-priced listing at least 30% below the next competing price. Both manual and undercut posts show the two prices and quantities before you commit.
- When manual posting needs fresh prices, check only the selected item and keep the entered price and quantity.

## 0.9.174-alpha

- Include older sales in character reports when the realm label changes for the same player GUID.
- Show daily net sale proceeds when the entire week has unknown item costs. The chart returns to realized profit when a cost is recorded.

## 0.9.173-alpha

- Add **Alchemy first** to Selling. Alchemy crafts, ingredients, and recipe items appear together above other bag items, including transmutes and shared reagents.

## 0.9.172-alpha

- Add a Selling sort dropdown for item type, custom selling group, name, quantity, unit price, and bag order. Grouped views show the group beside each item and support Shift-click range selection.

## 0.9.171-alpha

- Give the below-cost selling warning an opaque, skin-matched background and align the listing price, crafting cost, and estimated loss for easy comparison.

## 0.9.170-alpha

- Warn before manual or undercut postings priced below estimated crafting material cost per item. The warning shows the shortfall for the listed quantity and offers Back or Post anyway.

## 0.9.169-alpha

- Reduce duplicate work when copying full market scans, looking up offline prices, and verifying compressed scan rows.
- Read exact bag counts for crafting, purchasing materials, bank updates, and logout without loading item details for every slot.
- Reuse archived observations across price and volume charts. Spread large accounting and sales history sorts across frames.
- Skip redundant recipe comparisons and progress bar repaints when refreshing a page.

## 0.9.168-alpha

- Place required Skill and Favor cost side by side on the Merchant's Favor recipe-learning list. Label the unlock cost explicitly in Favor, retain material cost and estimated profit, and keep column sorting aligned with the new order.

## 0.9.167-alpha

- Load the latest market catalogue and recent live price checks first. Crafting, Craft -> DE, First Aid, DE, Merchant's Favor, vendor bargains, Home and tooltips can use those prices while older history is still indexing.
- Show current-price profit estimates with a history-loading label while conservative historical checks are pending. Recalculate automatically when history finishes; keep minimum-history filters strict and provisional values out of permanent DE accounting.
- Publish recent offline Shopping results first, then add older matches to the existing list. Preserve visible rows during enrichment and handle intervening live price updates without duplicate results.
- Let recipe refreshes resolve recent live-only item variants without waiting for older scans. Retain exact-variant checks, sold-out observations, timestamps and auction purchase protections.
- Show "Latest prices ready" with background history progress. Prioritize current-price pages before history preloading, within the existing frame budget.
- Keep all 90 days of saved history and existing save formats. No new full scan or saved-data migration is needed.

## 0.9.166-alpha

- Fix Refresh list waiting for the entire price-history index before checking exact bag, Shopping, DE and other market items. Recipe and material refreshes use resolved variants from the latest scan as soon as that lookup is ready.
- Let saved-data indexing use unused time within the existing background frame budget so Crafting and other pages finish their initial loading sooner. Preserve visible-page priority, maintenance fairness and error retry limits.
- Show local saved-price loading progress in the shared status strip instead of leaving it on Market updated while lists are still preparing.
- Keep recipe-key preparation alive while indexing is making progress; retain the timeout for stalled work. Preserve in-progress catalogue indexing after an early live-price refresh.
- Preserve three months of history, offline prices, ambiguous-variant protections and existing auction query/transaction behavior. No saved-data migration or fresh market scan is required.

## 0.9.165-alpha

- Prepare recipe valuation inputs in the background history index so Crafting, Craft -> DE and other saved-price consumers do not repeatedly decompress archived scans. Preserve daily weighting, partial-scan rules, current quotes and sold-out states.
- Reuse price statistics across minute changes; refresh them when prices change or a real history/staleness boundary expires. Keep displayed quote ages current.
- Skip catalogue-only records when drawing unit-price history. Reuse immutable compressed blocks across unrelated scan revisions, with bounded caching that does not hold expired scan objects.
- Keep the existing 90-day saved-history formats, offline prices, search behavior and transaction handling unchanged.

## 0.9.164-alpha

- Keep individual price observations for seven complete days plus today; roll older history into weighted daily averages through 90 days, with sample counts and separate unit/starting-price series.
- Preserve latest actual prices, sold-out observations, exact item variants and the latest market/gear catalogues for offline searches, tooltips, Crafting and DE. Chart averages never replace current quotes.
- Compact arrays and deduplicate repeated saved strings, including item names and links. Read existing save formats and preserve unknown fields and shared table references.
- Compress completed scans in verified background blocks and reuse them during saving. Bound the decompression cache and preserve original scans if conversion fails or a reload interrupts it.
- Retain scan-weighted daily supply averages in history charts. No new AH queries or changes to search and transaction behavior.
- Storage format 2 and compressed scan format 3 require this release or newer. Keep a backup before downgrading.

## 0.9.163-alpha

- Defer DE profit analysis after login/reload, saved-market restoration, price-setting changes and scans until the DE page is opened. Pause page-started DE jobs when leaving the page.
- Remove hidden Disenchant and Craft -> DE stages from market-scan preloading so they cannot hold up ordinary Crafting and other saved-data pages. Craft -> DE still uses the latest shared prices when opened.
- Keep paused DE preparation out of the shared progress bar on other pages, and hide out-of-date DE dashboard opportunities until recalculated.
- Show when Refresh list is waiting for the auction server throttle or for a sent query response. End a continuously busy native-throttle wait after 30 seconds, preserve saved prices, and explain how to retry. Keep the shared query spacing, overall queue timeout and Stop protection.

## 0.9.162-alpha

- Add sold quantity (xN) to sale chat notifications when a new native sold-auction record confirms it. Use a short delay to combine companion notices while preserving the original timestamp, item link, chosen chat window and one sale sound.
- Keep prices out of sale alerts. Show quantity unavailable when the client has no unambiguous sold record; never assume an active stack sold in full. No extra AH queries, polling or saved-data changes.


## 0.9.161-alpha

- Add a muted local-time timestamp (HH:MM:SS) to auction sale chat notifications and the sale-chat test message. Preserve the receipt time when viewing an unfocused chat tab later.


## 0.9.160-alpha

- Isolate background worker errors, limit repeated retries, and show recent failures under Settings > Runtime checks. Release failed price-check sequences and material-check busy flags while preserving submitted transactions.
- Preserve the valid saved-market catalogue during Refresh list. Reuse completed crafting rows while new quotes are evaluated; refreshed prices remain shared across pages.
- Keep Crafting, Craft -> DE and First Aid results cached across minute changes. Recalculate when inputs change or relevant price-age and history-window boundaries are reached.
- Prioritize visible-page calculations under the shared background work budget, with rotating maintenance time for saved-data storage and tab preloading.
- Coalesce duplicate background redraws and show when refreshed prices are being recalculated locally. Keep searches, transaction confirmation rules, and the 90-day history format unchanged.

## 0.9.159-alpha

- Move Stop immediately left of Refresh list in the shared top bar, followed by Update market. Keep the group aligned when resizing, scaling, docking or popping out the window.
- Shift the docked Pop out, Help and Settings controls left to prevent overlap. Stop retains its existing visibility and behavior.

## 0.9.158-alpha

- Add Shift-click range selection to Selling: click an item, then Shift-click another to select both endpoints and every row between them in the current sort order, including offscreen rows.
- Keep Ctrl-click for individual selection and add Ctrl+Shift-click to extend an existing selection with a range. Repeated Shift-clicks adjust the range from the same anchor; bag movement preserves that anchor and a removed anchor starts a new selection.
- Keep drafts, selected-price checks and successful-post advancement working with range selections. Selling Shift-clicks no longer insert chat links, and selection adds no AH requests or background work.

## 0.9.157-alpha

- Allow freshly checked Tied lowest auctions with Unknown Items ahead in Cancel all tied and Cancel all tied + undercut. Continue skipping ties confirmed to have zero competing items ahead.
- Keep unknown queue positions distinct from zero, including combined commodity price buckets. Revalidate position changes, active auction identity, fees and check age before each cancellation.
- Update cancellation help text to explain the behavior. Single-auction cancellation remains independent of queue-position and price checks. No extra AH requests, polling or saved-data changes.

## 0.9.156-alpha

- Speed up cancellation verification when the normal server confirmation is missing: begin checking after 0.25 seconds instead of 2 seconds, then retry after 1.25 seconds if needed. Keep one later recovery check for slow server responses.
- Process native confirmations immediately and preserve server readiness checks, shared query spacing and a limit of three read-only recovery requests. Never resubmit a cancellation automatically.
- Reduce work for single-auction checks by indexing only the target auction and its sold portions, while retaining complete-result, identity and sale-race checks. Keep active and sold portions separate throughout cancellation.

## 0.9.155-alpha

- Fix active auction cancellation when sold portions share its auction ID. Use one active-first lookup for single cancellations, every cancellation batch, repost checks and undercut comparisons, regardless of native row order.
- Keep active and sold rows distinct when selecting, redrawing, returning to Auctions or refreshing the list. Identical sold portions also retain separate selection identities.
- Remove only the active remainder after cancellation and preserve existing sold records through subsequent list refreshes. Existing sold portions no longer block cancellation verification or make it falsely report a new sale.
- Continue rejecting changed quantities, conflicting active identities, new sale races, expired checks and changed fees. The fix adds no AH queries, background polling or saved-data changes.

## 0.9.154-alpha

- Add Cancel all tied + undercut beside the separate Auctions cancellation buttons. Combine freshly checked undercuts and eligible ties in one batch, without a confirmation popup.
- Keep front-of-line and unknown-position ties out of the combined batch, along with protected, sold and stale listings. Recheck tied positions and fees before each cancellation.
- Continue from the same combined button after each confirmed cancellation, with the existing progress, sound, list updates and Stop control.

## 0.9.153-alpha

- Add a sortable Items ahead column to Auctions, using the complete server-ordered results from Check undercuts. Count competing item quantities, excluding your own stock; hover a row for cheaper and same-price counts.
- Make Cancel all tied skip front-of-line listings and unknown positions. Only freshly checked ties with competing items ahead qualify, and each next cancellation rechecks the batch snapshot.
- Show Unknown for combined price buckets, missing auction identities, inconsistent results or checks older than two minutes. Position checks reuse existing searches, with no background polling or saved-data growth.
- Fit the additional column into Auctions and preserve the standard layout on other pages, including expanded row counts when resizing.

## 0.9.152-alpha

- Add Cancel all tied beside Cancel all undercut on Auctions. It targets freshly checked Tied lowest listings with equal competing unit prices, independent of posting order.
- Start the first tied cancellation directly, then use Cancel next tied for each remaining listing. Keep tied and undercut batches separate, with the existing receipt updates, sounds, Stop control, fee checks and protected-item exclusions.

## 0.9.151-alpha

- Add a seven-day profit bar chart above the History sales list, including today, with green profits, red losses, and exact amounts on hover.
- Calculate known sale profit after AH fees and recorded item costs. Flag and exclude unknown costs, use local recorded dates, and follow the selected character scope independently of the list date range.
- Update the chart from the existing budgeted account report without additional AH requests or saved-data storage. Keep sales rows and sorting controls aligned as the window resizes.

## 0.9.150-alpha

- Post and cancel directly from their page buttons without SWMG confirmation popups. Any extra posting click required by the server uses the same inline button.
- Ctrl-click Selling rows to select several bag items. Check selected prices together, then click Undercut & post for each posting. Successful posts advance through the selection; failed posts keep the current item.
- Keep grouped stacks, manual quantities, price floors and protected-item rules intact. Duplicate equipment copies remain selected until posted, and expired prices refresh only the current item.
- Keep cancellation batches click-driven: Cancel all undercut starts the first cancellation immediately, then Cancel next handles each remaining checked undercut.

## 0.9.149-alpha

- Restyle the Settings gear as a smaller, desaturated silver icon to match the dark title-bar controls. Use a muted teal tint on the active Settings page and retain dimming during pending transactions.

## 0.9.148-alpha

- Make More > History show individual auction sales, newest first, with quantity, gross unit price, net proceeds and recorded time.
- Add character/date filters and sale details with fees, returned deposits, cost basis and realized profit. Import sales from settled auction mail; keep missing costs unknown and exclude non-sale transactions.
- Reuse the budgeted accounting cache and update from newly recorded sales. Refresh list reloads sale records locally, including away from the AH; lists grow with the window.
- Keep item price charts and all retained market data. Move the market-history list and scan log to Settings > Scan options > Market history / Scan log.

## 0.9.147-alpha

- Move contextual Help immediately left of Dock in the floating title bar, and beside Pop out when docked.
- Add a Settings gear beside Help and remove Settings from More. Keep the same Settings page and preferences.
- Preserve control placement when resizing, scaling or docking, reserve title-drag space, and block Settings navigation during pending transactions.

## 0.9.146-alpha

- Play the native coin sound once alongside each confirmed sale alert, including when its chat tab is not focused.
- Enable sale sounds by default and add a separate mute toggle inside the existing sale-chat dropdown. Keep deal sounds independent and silence sale sounds when sale alerts are disabled.
- Preview the enabled sound with Send test message. Deduplicate server notices before playing audio and keep optional sound failures from interrupting chat or transaction handling.

## 0.9.145-alpha

- Recognize formatted auction-sale notifications, fixing sales that never reached the selected chat window on Forever.
- Deduplicate plain, formatted and system notices for one sale while retaining separate same-item sales.
- Add Send test message inside the existing sale-chat dropdown to verify the destination immediately, including fallback and alerts-off feedback. No extra market queries or accounting changes.

## 0.9.144-alpha

- Combine matching bag stacks into one Selling row showing total available stock, without double-counting the auction API count.
- Group identical equipment copies while keeping different variants separate and posting one copy at a time. Preserve selection, price and quantity drafts when the representative bag slot changes.
- Update grouped counts after confirmed postings, retain live bag validation and show the grouped quantity in selling value tooltips.

## 0.9.143-alpha

- Autofill the available quantity when selecting an item to sell instead of reusing the amount from an earlier posting.
- Keep automatic quantities in sync with bags and when returning to Selling. Preserve manually entered amounts, saved queue quantities and repost limits.
- Retain saved prices, price floors, duration, post confirmation and server availability checks.

## 0.9.142-alpha

- Buy a full requested material batch in Crafting and First Aid regardless of existing inventory. Keep Have visible as the bags-plus-incoming count.
- Count only confirmed purchases in the current batch toward its remaining Buy quantities. Rechecking partial batches and reviewing higher-priced remainders retain that progress; checking a completed order starts another full batch.
- Preserve unit-price limits, whole-stack and balanced-batch checks, budgets and click-to-purchase behavior. Reserve only confirmed purchases and keep automatic crafting cleanup.

## 0.9.141-alpha

- Color gold, silver and copper amounts consistently across lists, details, tooltips, charts and transaction messages, including fractional-copper DE estimates.
- Match editable coin fields and denomination labels to the same muted palette. Keep editable values free of formatting codes.
- Preserve green/red profit and loss labels, negative signs, warning colors and existing monetary rounding.

## 0.9.140-alpha

- Keep Learn Recipes skill fields and actions below the expanding recipe list when resizing or docking. Preserve the selected recipe, typed skill and search text.
- Reserve footer space for the Merchant's Favor recipe note so it cannot overlap growing lists.
- Keep search hints centered within their current field width, including when Import profession narrows the Crafting search box.

## 0.9.139-alpha

- Update cancelled auctions and enable the next batch action as soon as the native owned-auction list confirms removal, without waiting for the two-second fallback query.
- Use the client's readiness signal for the next batch click instead of an additional fixed pause. Keep conservative pacing for clients without that signal.
- Keep bounded fallback checks for missing updates, reject incomplete or unrelated results, and preserve one-click-per-cancellation, confirmation sounds and protection against late duplicate receipts.

## 0.9.138-alpha

- Automatically close the popped-out SWMG window when the auction house closes. Preserve pop-out mode, position, size, current page and entered values for automatic reopening on the next visit.
- Keep manual offline reopening through /sw available. Transactions already sent continue to be tracked while the window is hidden.

## 0.9.137-alpha

- Automatically reopen SWMG when visiting the auction house if the window is popped out, including after login with a saved pop-out preference.
- Preserve the current tab, window size, position and entered values. Closing the pop-out keeps it closed until the next AH visit; docked mode still opens manually.

## 0.9.136-alpha

- Expand every primary item list with the floating window: disenchant candidates, all profession tools, writs and crates, saved selling/repost queues, character reports, price observations and scan logs.
- Reclaim unused footer space in First Aid, Auctions, Selling, History and other shared lists. Keep required action controls below rows; show extra DE candidates while the material breakdown is closed.
- Resize paging and scrollbars with each viewport. Preserve selections and entered values, reuse row pools, clear hidden rows and keep DE probability work limited to visible candidates without additional auction queries.

## 0.9.135-alpha

- Use the Crafting page's unused footer space for additional recipe rows, including in the docked view. Keep pagination and the recipe summary together near the bottom.
- Reserve space for minimum-profit fields only while that editor is open. Resizing and toggling the editor preserve recipe selection, purchase quantities and entered minimums without new market requests.

## 0.9.134-alpha

- Show more rows when the floating Auctions, Shopping, Selling and other shared lists grow taller, instead of leaving them fixed at eight.
- Move list navigation and bottom actions below the extra rows. Preserve selections, entered prices and scroll position while resizing, and reuse existing rows without new auction queries.

## 0.9.133-alpha

- Keep material quotes and Approve & buy available when remainder price fields repaint. Programmatic text changes no longer count as manual price-limit edits or silently discard the quote.
- Show a clear explanation beside Buy when a real limit edit invalidates the quote. Higher prices still require explicit approval, and quantity, stock, budget and final-price checks remain enforced.

## 0.9.132-alpha

- Play the native coin sound once when a single or batch cancellation is confirmed, including removal verified through owned-auction results. Failed or pending cancellations stay silent.
- Remove confirmed cancellations from the auction list immediately and keep delayed owned-auction responses from bringing them back. Preserve remaining rows and undercut checks without extra market queries.

## 0.9.131-alpha

- Prevent large saved databases from exceeding the Lua compiler constant limit and appearing to reset market prices, history and character data after a restart. Save the database as versioned typed-data chunks instead of one large literal table.
- Preserve full scan history, exact prices, character recipes and settings. Existing readable saves migrate automatically on logout; the 90-day retention policy is unchanged.
- Validate stored data before initialization and preserve the previous snapshot if decoding or encoding fails. Stored text is never evaluated as Lua code.

## 0.9.130-alpha

- Restore saved character professions and learned recipes without reopening the profession window. Partial legacy profession lists can no longer hide previously imported professions; explicit unlearned data still applies.
- Detect available profession names and skill ranks at login. Check known recipe spells and recipe data in small background slices, using exact client ingredients, saved imports or the built-in catalogue.
- Recheck after spellbook changes and once after delayed login data. Only client-confirmed recipes are marked learned; unavailable data never erases saved ownership, and linked/NPC profession data is excluded.
- Reuse saved market prices and refresh crafting views when learned recipes are found. No profession windows or market scans are opened automatically.

## 0.9.129-alpha

- Fix cancellation waits shared by single-auction and undercut-batch actions. Handle cancellation receipts without an ID and formatted removal notifications, while checking IDs when supplied.
- If the receipt is missing, check your owned auctions after two seconds, with at most two read-only queries. A complete refreshed list can verify removal, clear the waiting state, remove the listing and enable Cancel next.
- Keep optional crafting-stock update failures from interrupting a confirmed cancellation.
- Keep remaining undercut checks and row positions intact. Never automatically submit or retry a cancellation; each next auction still requires a click.
- Reject partial owned results, stop if the auction sold or changed, and retain the bounded timeout if it remains listed. Verified disappearance alone does not invent accounting fees or lost deposits, and late generic receipts cannot confirm the next request.

## 0.9.128-alpha

- Add a small auction-house icon beside crafting recipes whose output this character already has listed. Hover the recipe to see the listed quantity and when it was last checked.
- Reuse cached owned-auction data, with one queued refresh when visiting Crafting at the auction house. Update stock after posting, cancellation and owned-auction changes; exclude sold and expired listings.
- Keep saved indicators available away from the auction house, with their age shown in the tooltip. Cache output counts so scrolling and changing recipes do not trigger individual auction searches.

## 0.9.127-alpha

- Change Disenchant and Craft -> DE profit-chance choices from 5/10/20 to 1/5/10 across the lists, batch plans, details and tooltips.
- Use shared batch sizes for the probability calculations and displays. Keep whole-stack rounding, recipe minimum outputs, fees, price buffers and unknown-drop handling.

## 0.9.126-alpha

- Remove the permanent Enchanting tab beside Crafting. Professions keeps Crafting and Merchant\'s Favor as its main sections.
- Show Disenchant and Craft -> DE controls when Enchanting is selected in the Crafting profession dropdown, and while viewing those nested tools. Hide them for other professions and unrelated pages.
- Keep Enchanting available in the dropdown even without imported recipes. Preserve Craft -> DE\'s separate profession filter, saved navigation, offline browsing and transaction guards.

## 0.9.125-alpha

- Retry delayed auction-mail invoices for up to ten seconds while the mailbox is open, including when using normal mail controls. Stop retry work after completion or closing the mailbox.
- Capture settled sale receipts before native mail collection can remove them, without changing or automatically repeating collection actions.
- Import ready sales even when another inbox header is loading; preserve duplicate-mail detection across incomplete reads and mailbox reopening.
- Record sale receipts before optional mailbox stock/UI observers, and only mark invoices imported after they reach the ledger. Keep unknown acquisition costs separate from sale proceeds.
- Refresh Accounting reports when new sales arrive. Existing mail can be imported by reopening the mailbox; already-collected unrecorded invoices cannot be reconstructed.

## 0.9.124-alpha

- Fix the Crafting profession dropdown collapsing to All professions and First Aid when learned/favorite-filtered recipe results are empty or still loading.
- Share the full profession index between Crafting and First Aid, preserving the selected profession and existing recipe-access/search filters. Keep learning and Merchant's Favor choices available while their results prepare.
- Open profession menus without running recipe analysis, decoding recipe data or querying the auction house.

## 0.9.123-alpha

- Use the shared header for list refreshes, removing duplicate Crafting, embedded First Aid, and Auctions refresh buttons.
- Return from item listings to the page that opened them with Back. Remember each page's scroll position, selected item and drafts during the session, including after background results finish loading.
- Merge recipe favorites, source notes and restock settings into Crafting Options; remove the duplicate Recipes tab.
- Use gold/silver/copper fields for Shopping ceilings, saved deal ceilings, material caps, transaction costs and the buying budget.
- Replace profession-page pagination with mouse-wheel and scrollbar navigation; keep selections while scrolling and adapt the scrollbar to window height.
- Group Overview, Transactions, Sales and Characters under Accounting, sharing date and character filters. Preserve original transaction references for cost corrections and distinguish matching IDs from different characters.
- Move material valuation caps into Enchanting Options and Vendor -> AH into the Deals dropdown. Remember the last profession, Accounting and Deals view.
- Avoid repeated search-control and scrollbar repositioning during background redraws; preserve protected trading clicks and existing price-limit checks.

## 0.9.122-alpha

- Open current Shopping listings directly when clicking a search result or saved-list item at the auction house.
- Add Back above the listings to restore the previous search or saved list, including search text, sort, scroll position and entered quantities/prices.
- Remove the extra View listings step from Shopping; Buy now is shown only in the listing view. Stale and empty results use the shared Refresh list button.
- Retain offline saved-price browsing, Shift-click links and protected purchase clicks. Back can stop a pending listing lookup but never abandons a submitted purchase.
- Guard against late lookup replies after leaving an item or changing pages, and handle metadata waits, missing offers and failed requests.

## 0.9.121-alpha

- Make Refresh list check the live Shopping listings currently on screen, including empty results, while retaining quantities, price ceilings and surviving selections.
- Refresh active and sold Auctions from the same header action; reload Selling bags before refreshing their prices.
- Refresh the exact item displayed in a price-history view without replacing a hidden list or changing pages.
- Keep existing rows visible during requests, reapply the selected sort on completion, and retain previous results on failures or Stop.
- Preserve filtered profession-list refreshes and shared saved prices. Refresh callbacks never purchase, post or cancel.
- Added regression coverage for empty results, exact variants, tab changes, manual drafts, timeouts and transaction guards.

## 0.9.120-alpha

- Automatically refresh the purchased item's live listings after confirmed Shopping and Disenchant purchases, retaining order quantities and price ceilings.
- Remove bought item auctions immediately and prevent delayed cache results from bringing them back; saved scan archives remain unchanged.
- Update Selling quantities immediately after confirmed postings, keep partial-stack selections and manual prices, and reconcile delayed bags with bounded local checks.
- Refresh owned auctions once when returning to Auctions after posting. Existing rows stay visible while the query completes.
- Retain crafting, First Aid, writ and crate material-order updates without adding competing queries or automatic purchases.
- Added regression checks for partial stacks, delayed bags, empty or failed refreshes, duplicate receipts, closed auction houses and late responses after tab changes.

## 0.9.119-alpha

- Recognize the auction-house AuctionRemoved notification and localized auction-removal chat message for a submitted cancellation, alongside auction-ID receipts.
- Remove confirmed cancellations from the Auctions list immediately, retaining other listings and their undercut checks without an extra owned-auction query.
- Apply the same receipt handling to single cancellations, undercut batches and repost queues; duplicate notices cannot record the completed action again.
- Process cancellation acknowledgements before optional chat alerts. Sold, expired and unrelated notifications never confirm a cancellation.
- Added regression coverage for alternate and synchronous receipts, list updates, duplicate notices, observer errors and unconfirmed timeouts.

## 0.9.118-alpha

- Check server readiness before submitting single-auction cancellations; a busy server leaves the review available for another click.
- Show a 15-second cancellation countdown and release waiting controls if no confirmation arrives, without retrying or recording an unconfirmed cancellation.
- Run transaction timeout recovery before optional background work, so a background error cannot prevent recovery.
- Report blocked auction actions that occur during SWMG's direct request even when WoW attributes the block to another addon.
- Added regression checks for busy servers, missing receipts, background errors and blocked cancellation requests.

## 0.9.117-alpha

- Removed Scan from the top navigation. The Home market shortcut now opens Shopping for saved-price browsing.
- Moved market scan modes and Load complete scan into More > Settings; the selected scan mode applies to Update market from every page.
- Market updates stay on the current page and use the shared progress bar, preserving crafting quantities and manual selling drafts.
- Retained saved-snapshot inspection through More > History > Scan log, with no change to the three-month price-history retention.
- Added navigation, mode-persistence and local-restore regression checks.

## 0.9.116-alpha

- Standardized shared actions across auction and profession pages: Check prices, View listings, Search, Recalculate, Price history and Import profession.
- Crafting, First Aid, writ and crate purchases use Buy now and Buy next consistently. Quoted First Aid quantities, Approve & buy and Buy all at this price retain their distinct meaning.
- Transaction reviews use Post now or Cancel auction for the action and Back to dismiss the review.
- Updated help and status text to match the buttons. Existing layouts, filters, calculations and transaction safeguards are preserved.

## 0.9.116-alpha7

- Added shared purchase and cancellation feedback showing confirmed progress, the current item, waiting states, the next click and stop reasons in existing status areas.
- Material orders track completed material types and required quantities covered, including First Aid, writs and crates. Cancellation batches retain confirmed auction counts and fees.
- Last action results remain visible through local refreshes and tab changes during the session; newer feedback remains readable alongside them.
- Progress advances only on matched server receipts. Duplicate events, timeouts and stopping a batch cannot claim unconfirmed actions succeeded or submit the next trade.
- Added transaction, partial-failure, character-isolation and shared-feedback regression checks. No saved-history data or auction query behavior changed.

## 0.9.116-alpha6

- Grouped Disenchant and Craft -> DE under Professions -> Enchanting, removing the separate top-level Disenchant tab.
- Reused the same profession navigation across both enchanting views and regular crafting, while retaining saved filters, refresh routes and transaction safeguards.
- Compacted the DE toolbar to make room for navigation without reducing result rows or the material/batch detail area.

## 0.9.116-alpha5

- Unified saved-price cache tracking across Crafting, Craft -> DE, First Aid, writs, crates, vendor comparisons, saved searches and item values.
- Scan and saved Shopping results now pick up prices checked on other pages; large lists reprice in bounded background work while keeping existing rows visible.
- Saved DE gear possibilities use newer observed asks and remove unavailable items without another market scan. Explicit archive views and checked auction quotes remain unchanged.
- Added cross-tab regression coverage and contributor guidance to apply shared fixes to all affected pages.

## 0.9.116-alpha4

- Refresh list rebuilds local price lookups and First Aid results even when live queries return no usable prices, while retaining saved scans and history.
- Crafting and First Aid material panels show saved cost estimates marked with ~ and update when prices change without another recipe click.
- First Aid fills an initially unavailable default material limit when prices arrive, preserving manually edited limits and quantities.
- Saved estimates do not authorize purchases or replace checked orders; live stock checks and price limits remain required.

## 0.9.116-alpha3

- Added a Settings dropdown to choose an existing chat window for auction sale alerts.
- The destination is saved per character, supports inactive docked tabs, and falls back to default chat if the selected window is unavailable.

## 0.9.116-alpha2

- Added chat alerts for server-confirmed auction sales, including away from the auction house.
- Added an enabled-by-default sale-alert toggle in Settings, with localized system-message compatibility and duplicate event handling.
- Sale alerts do not scan, infer sale prices or change accounting; mail collection does not repeat them.

## 0.9.116-alpha1

- Taller popped-out windows show more crafting, Craft -> DE, recipe and First Aid rows instead of only magnifying the page.
- Row controls are allocated on demand and reused; paging, scrolling, selected recipes and purchase drafts survive resizing.
- Footer controls move below the expanded list. Docking restores the standard AH layout.

## 0.9.115-beta1

Initial public beta candidate for WoW Forever.

- Audited the module manifest, public names, saved-data compatibility and release contents.
- Renamed the disenchant data and interface modules for clarity; made the base yield provider explicit.
- Replaced the development-log README with installation, feature and usage documentation.
- Added release and contributor guidance, source exclusions and maintained catalogue tools.
- Made ZIP builds version-driven, reproducible and restricted to declared runtime and documentation files.
- Preserved recent fixes for offline prices, saved recipe imports, material breakdowns, crate purchasing and list refresh sorting.

Includes auction scanning and trading, saved price history, crafting and disenchant analysis, Merchant's Favor comparisons, First Aid, mailbox collection and transaction tracking.

Offline tests cannot verify live server responses, protected transaction clicks or third-party skin behavior. In-game release checks remain required.
