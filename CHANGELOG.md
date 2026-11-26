# Changelog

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
