local addonName, A = ...
A.rows, A.offers, A.prices, A.marketSnapshot = {}, {}, {}, {}
A.sortField, A.offset = "profit", 0

function A.Print(message, chatFrame)
    (chatFrame or DEFAULT_CHAT_FRAME):AddMessage("|cff8be9dfSWMG:|r " .. message)
end

local function deSignature(prices)
    local s, values = A.db.settings, {}
    for id, quote in pairs(prices or A.prices or {}) do values[#values + 1] = id .. "=" .. tostring(quote.price) end
    for id, cap in pairs(A.db.priceCaps or {}) do values[#values + 1] = "c" .. id .. "=" .. tostring(cap) end
    table.sort(values)
    return table.concat({A.Market.scope or "", s.minProfit, s.minROI, s.maxBuyout, s.cut, s.haircut,
        A.deSearch or "", A.sortField or "profit", A.PriceRevision(),
        A.learningRevision or 0, A.purchaseRevision or 0, A.qualityRevision or 0, tostring(A.Option("useLearned")), A.Option("minDESamples"),
        tostring(A.Option("conservative")), math.floor(time() / 60), table.concat(values, ";")}, ":")
end
A.DESignature=deSignature
function A.NewDEPreload(view)
    return {source=view.offers,prices=view.prices,snapshot=view.snapshot,priceSource=A.LatestMarketRecord(),signature=deSignature(view.prices),
        count=#view.offers,index=1,rows={},unpriced=0,values={},quality={},top={},hidden=0,
        filter=(A.deSearch or ""):lower():match("^%s*(.-)%s*$")}
end
function A.HasDEResults()
    local cache = A.deCache
    return cache and cache.source == A.offers and cache.rows == A.rows
end
function A.DEPreparing()
    return A.loadJob or A.dePreviewJob or (A.deJob or A.CurrentPricesPending()) and not A.HasDEResults()
end
function A.DEVisible()
    return A.FrameVisible(A.window)
end
-- Restoring market data and changing shared prices must not start a hidden DE
-- analysis. The DE page consumes the latest inputs when the player opens it.
function A.RequestDERebuild(force,keepRows)
    A.deValuationDirty=true
    if not A.DEVisible() then return false end
    A.deValuationDirty=nil
    return A.Rebuild(force,keepRows)
end
function A.Rebuild(force, keepRows)
    if A.loadJob or A.dePreviewJob then return false end
    A.deValuationDirty=nil
    A.CurrentPricesPending()
    local signature = deSignature(); local cache = A.deCache
    if not force and cache and cache.source == A.offers and cache.count == #A.offers and cache.signature == signature and A.rows == cache.rows then
        if A.FrameVisible(A.window) then A.Refresh() end
        return true
    end
    if not force and A.deJob and A.deJob.source == A.offers and A.deJob.signature == signature then return false end
    keepRows = keepRows and A.HasDEResults()
    if not keepRows then
        A.ClearSelection()
        A.rows, A.unpriced, A.offset = {}, 0, 0
    end
    A.deJob = {visibleOnly=A.DEVisible(), source = A.offers, priceSource=A.LatestMarketRecord(), signature = signature, count = #A.offers, index = 1, rows = {}, unpriced = 0,
        values = {}, quality = {}, top = {}, hidden = 0, keepRows = keepRows, byOffer = keepRows and {},
        filter = (A.deSearch or ""):lower():match("^%s*(.-)%s*$")}
    A.DEWork(A.WorkBudget(256, 2))
    if A.Refresh and A.FrameVisible(A.window) then A.Refresh() end
    return A.deJob == nil
end
function A.DEWork(budget,preload)
    local job = preload or A.deJob; if not job then return end
    if not preload and job.source ~= A.offers or job.signature ~= deSignature(preload and job.prices) then
        if not preload then A.deJob = nil; A.Rebuild(nil,job.keepRows) end;return
    end
    if A.CurrentPricesPending() then return end
    local started = A.Milliseconds()
    local snapshot=preload and job.snapshot or A.snapshot
    local sourcePrices=preload and job.prices or A.prices
    if not job.materialPrices and snapshot and (snapshot.restored or snapshot.archiveID and not A.Scanner:Busy())
        and not snapshot.preview and not snapshot.explicitArchive then
        job.materialPrices=setmetatable({}, {__index=function(t,id)
            local q=A.SavedMaterialQuote(id,sourcePrices[id],snapshot.materialPricesAt or snapshot.completedAt)
            t[id]=q or false
            return t[id]
        end})
    end
    local prices=job.materialPrices or sourcePrices
    while job.index <= #job.source and budget() do
        A.backgroundWorked = true
        local offer = job.source[job.index]
        offer=A.RefreshedDEOffer(offer,preload and job.snapshot or A.snapshot,job.priceSource)
        local row,reason
        if offer then row,reason=A.Evaluate(offer,prices,A.db.settings,A.db.priceCaps,job.values)end
        if row and A.Passes(row, A.db.settings) and (job.filter == "" or tostring(row.item.id) == job.filter
            or (row.item.name or ""):lower():find(job.filter, 1, true)) then
            local k = A.Key(row.key)
            local accepted = job.quality[k]
            if accepted == nil then accepted = A.QualityDE(row,snapshot,prices); job.quality[k] = accepted end
            if accepted then
                row.deOfferIndex = job.index
                if job.byOffer then job.byOffer[job.index] = row end
                job.rows[#job.rows + 1] = row
                job.top[#job.top + 1] = row
                table.sort(job.top, function(a,b) return a.profit > b.profit end)
                if #job.top > 3 then job.top[4] = nil end
            else job.hidden = job.hidden + 1 end
        end
        if reason == "unpriced" then job.unpriced = job.unpriced + 1 end
        job.index = job.index + 1
    end
    if job.index > #job.source then
        if preload then
            if A.PreloadSort(job,budget,A.DERowOrder(A.sortField)) then job.done=true end
            A.RecordTiming("DE preload",started);return
        end
        A.SortRows(job.rows, A.sortField)
        A.rows, A.unpriced, A.deTop, A.deQualityHidden = job.rows, job.unpriced, job.top, job.hidden
        A.deCache = {source = job.source, count = #job.source, signature = job.signature, rows = job.rows}
        A.deJob,A.deValuationDirty = nil,nil
        if job.keepRows and A.selected then
            -- Resolve the selection at publication, including clicks made
            -- while the bounded background pass was running.
            local selected = A.selected
            local replacement = job.byOffer[selected.deOfferIndex]
            if replacement and A.Key(replacement.key) == A.Key(selected.key)
                and replacement.auctionID == selected.auctionID and replacement.quantity == selected.quantity then
                A.ShowDetails(replacement, A.window and A.window.breakdown.offset)
            else A.ClearSelection() end
        end
        if A.DEPreviewStatus then A.DEPreviewStatus() end
        if A.FrameVisible(A.window) then A.Refresh() end
    end
    A.RecordTiming("DE rebuild", started)
end

local function command(message)
    if not A.Market.scope then A.Print("Waiting for character information.");return end
    local cmd, rest = (message or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()
    if cmd == "stop" then A.Scanner:Stop("Stopped by you"); return end
    if cmd == "cap" then
        if A.Scanner:Busy() then A.Print("Stop or finish the scan before changing price caps."); return end
        local id, gold = rest:match("^(%d+)%s+([%d%.]+)$")
        id, gold = tonumber(id), tonumber(gold)
        if not id or not gold or gold < 0 or gold >= 1e8 then
            A.Print("Usage: /sw cap ITEM_ID GOLD (0 removes the cap)"); return
        end
        A.db.priceCaps[id] = gold > 0 and math.floor(gold * 10000) or nil
        A.RequestDERebuild()
        A.Print("Price cap updated. Caps lower fresh scan prices; they do not fill missing prices.")
        return
    end
    if cmd == "help" then
        A.Print("/sw opens Home. Use /sw scan to start a scan, /sw stop to stop it, or /sw materials for prices.")
        A.Print("/swf shows or hides the gold session tracker.")
        A.Print("/sw cap ITEM_ID GOLD sets a material price ceiling; use 0 to remove it.")
        A.Print("Set filters in the panel, then press Enter. Click a result for details; Shift-click to link.")
        return
    end
    if cmd == "" then
        A.OpenSuite("Home")
    elseif cmd == "scan" then
        A.OpenSuite("Disenchant")
        if A.ApplySettings() ~= false then A.Scanner:Start(A.scanMode) end
    elseif cmd == "materials" then A.ShowMaterials()
    else A.Print("Unknown command. Use /sw help.") end
end

local frame = CreateFrame("Frame")
A.eventFrame = frame
-- Some Forever builds omit the legacy bulk API/event entirely.
if C_AuctionHouse and type(C_AuctionHouse.ReplicateItems) == "function" then
    A.Scanner.bulkEventRegistered = pcall(frame.RegisterEvent, frame, "REPLICATE_ITEM_LIST_UPDATE")
end
for _, event in ipairs({"ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_LOGOUT", "PLAYER_MONEY", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED",
    "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
    "ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED",
    "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_ADDED", "PLAYER_REGEN_DISABLED",
    "OWNED_AUCTIONS_UPDATED", "COMMODITY_PRICE_UPDATED", "COMMODITY_PRICE_UNAVAILABLE",
    "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED", "ITEM_PURCHASED", "CHAT_MSG_SYSTEM",
    "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_CANCELED", "UI_ERROR_MESSAGE",
    "AUCTION_HOUSE_PURCHASE_COMPLETED", "AUCTION_HOUSE_SHOW_ERROR",
    "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED"}) do
    frame:RegisterEvent(event)
end
for _, event in ipairs({"BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED",
    "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED", "NEW_RECIPE_LEARNED", "SKILL_LINES_CHANGED",
    "MAIL_SHOW", "MAIL_CLOSED", "MAIL_INBOX_UPDATE", "MAIL_SUCCESS", "MAIL_FAILED", "MAIL_OPEN_ALL_CANCELED",
    "LOOT_READY", "LOOT_OPENED", "LOOT_SLOT_CLEARED", "LOOT_CLOSED"}) do pcall(frame.RegisterEvent, frame, event) end
local playerCastEvents={UNIT_SPELLCAST_START=true,UNIT_SPELLCAST_SUCCEEDED=true,
    UNIT_SPELLCAST_FAILED=true,UNIT_SPELLCAST_INTERRUPTED=true}
for event in pairs(playerCastEvents) do
    if not frame.RegisterUnitEvent or not pcall(frame.RegisterUnitEvent,frame,event,"player") then
        pcall(frame.RegisterEvent,frame,event)
    end
end
for _, event in ipairs({"TRADE_SKILL_CRAFT_BEGIN", "UPDATE_TRADESKILL_CAST_STOPPED", "TRADE_SKILL_ITEM_CRAFTED_RESULT", "TRADE_SKILL_DETAILS_UPDATE", "TRADE_SKILL_CLOSE", "TRADE_SKILL_DATA_SOURCE_CHANGING", "MERCHANT_SHOW", "MERCHANT_UPDATE", "MERCHANT_CLOSED"}) do pcall(frame.RegisterEvent, frame, event) end
for _, event in ipairs({"UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED"}) do pcall(frame.RegisterEvent, frame, event) end
for _, event in ipairs({"AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", "AUCTION_HOUSE_BROWSE_FAILURE"}) do pcall(frame.RegisterEvent, frame, event) end
pcall(frame.RegisterEvent,frame,"AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
pcall(frame.RegisterEvent,frame,"COMMODITY_PURCHASED")
for _, event in ipairs({"ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN"}) do pcall(frame.RegisterEvent, frame, event) end
pcall(frame.RegisterEvent, frame, "GLOBAL_MOUSE_DOWN")
pcall(frame.RegisterEvent, frame, "SPELLS_CHANGED")
pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_POST_ERROR")
pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_SHOW_NOTIFICATION")
pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION")
for _,event in ipairs({"QUEST_TURNED_IN","QUEST_ACCEPTED","QUEST_REMOVED","PLAYER_LEVEL_UP"})do pcall(frame.RegisterEvent,frame,event)end
local tradeReceipts={COMMODITY_PRICE_UPDATED=true,COMMODITY_PURCHASE_SUCCEEDED=true,COMMODITY_PURCHASE_FAILED=true,COMMODITY_PURCHASED=true,
    COMMODITY_PRICE_UNAVAILABLE=true,AUCTION_HOUSE_SHOW_ERROR=true,UI_ERROR_MESSAGE=true,AUCTION_HOUSE_AUCTION_CREATED=true,
    AUCTION_CANCELED=true,AUCTION_HOUSE_PURCHASE_COMPLETED=true,ITEM_PURCHASED=true,CHAT_MSG_SYSTEM=true}
local function loginCharacter()
    if not A.Market:Init() then A.retryCharacterAt=GetTime()+.25;return end
    A.retryCharacterAt=nil
    A.InitFeatures()
    local ok,err=pcall(A.ReconcileSaleReceipts,A.FeatureState())
    if not ok then A.RecordTaskError("Sale receipt repair",err) end
    A.walletLoggedIn=true
    A.GoldSession:Login()
    A.LootRolls:Configure()
    A.MageTrades:Login()
    A.MageRequests:Configure()
    A.RecordWallet()
    A.Profession:State()
    A.UseLatestMarketScan()
    A.RefreshCraftingSkills()
    A.Profession:QueueKnownRecipes()
    A.CaptureInventory(false,true)
    A.InstallTooltips()
    A.RegisterSkin()
end
frame:SetScript("OnEvent", function(_, event, arg, arg2, arg3)
    if playerCastEvents[event] and arg~="player" then return end
    if A.persistenceBlocked then return end
    if A.db and not A.Market.scope and event~="ADDON_LOADED" and event~="PLAYER_LOGIN" then return end
    if event=="AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
        local job=A.Market.job
        if job and job.action and job.action.interactive then A.Market:DispatchRead(job) end
        return
    end
    if event == "PLAYER_MONEY" then
        if A.walletLoggedIn then A.RecordWallet() end
        local order=A.craftMaterialOrder
        if order and (order.ready or order.goldRequired) then A.uiRevision=(A.uiRevision or 0)+1 end
        return
    end
    if event == "GLOBAL_MOUSE_DOWN" then A.WindowMouseDown(); return end
    if event == "AUCTION_HOUSE_SHOW_NOTIFICATION" or event == "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION" then
        if A.db then
            A.Market:TradeEvent(event,arg,arg2,arg3)
            A.AuctionSaleAlert(event,arg,arg2,arg3)
        end
        return
    end
    A.uiRevision=(A.uiRevision or 0)+1
    -- Confirm accounting before optional profession/mail observers or UI
    -- redraws can throw and discard this one-time server receipt.
    local receipt=A.db and tradeReceipts[event]
    if receipt and (event=="AUCTION_HOUSE_SHOW_ERROR" or event=="UI_ERROR_MESSAGE") then
        A.Market:SniperReadError(event,arg2 or arg)
    end
    if receipt then A.Market:TradeEvent(event,arg,arg2) end
    if event == "CHAT_MSG_SYSTEM" and A.db then A.AuctionSaleAlert(event,arg) end
    -- Capture receipts before optional stock observers or mailbox rendering.
    if A.db and (event == "MAIL_SHOW" or event == "MAIL_INBOX_UPDATE") then
        if event == "MAIL_SHOW" then
            A.mailOpen=true
            A.Mailbox.awaitingInbox=true
            A.Mailbox.emptyInboxAt=nil
        elseif A.Mailbox.awaitingInbox then
            -- Reopening can produce an empty update before the actual page.
            local count,total
            if GetInboxNumItems then count,total=GetInboxNumItems() end
            if count==0 and (not total or total==0) then A.Mailbox.emptyInboxAt=A.Mailbox.emptyInboxAt or GetTime()
            elseif count and count>0 then A.Mailbox.awaitingInbox=nil end
        end
        if A.mailOpen then
            A.Mailbox:InstallLedgerHooks()
            A.Mailbox:QueueLedgerScan()
            A.Mailbox:ReadLedger()
        end
    end
    if A.db then A.Mailbox:Event(event, arg2) end
    if A.db and event=="OWNED_AUCTIONS_UPDATED" then A.Market:CancelOwnedUpdate() end
    if A.db and A.Market.scope then A.Profession:Event(event, arg, arg2, arg3) end
    if A.db and event=="UNIT_SPELLCAST_SUCCEEDED" and arg=="player" then A.ObserveUseSpell(arg2,arg3) end
    if A.db and A.LearningEvent then A.LearningEvent(event, arg, arg2, arg3) end
    if event=="QUEST_TURNED_IN" or event=="QUEST_ACCEPTED" or event=="QUEST_REMOVED" or event=="PLAYER_LEVEL_UP"then A.WritQuestChanged(event,arg)end
    if event == "ADDON_LOADED" and arg == addonName then
        if not A.RestoreSavedData() then return end
        A.db.settings, A.db.priceCaps = A.db.settings or {}, A.db.priceCaps or {}
        for key, value in pairs(A.Defaults) do
            local saved = A.db.settings[key]
            if type(saved) ~= "number" or saved ~= saved or saved < 0 or saved >= 1e14 then
                A.db.settings[key] = value
            end
        end
        A.db.settings.cut = math.min(A.db.settings.cut, 99)
        A.db.settings.haircut = math.min(A.db.settings.haircut, 99)
        for id, cap in pairs(A.db.priceCaps) do
            if type(id) ~= "number" or type(cap) ~= "number" or cap ~= cap or cap <= 0 or cap >= 1e12 then
                A.db.priceCaps[id] = nil
            end
        end
        SLASH_FOREVERDISENCHANT1, SLASH_FOREVERDISENCHANT2 = "/sw", "/foreverde"
        SlashCmdList.FOREVERDISENCHANT = command
        SLASH_SWMGGOLDSESSION1 = "/swf"
        SlashCmdList.SWMGGOLDSESSION = function() A.GoldSession:Toggle() end
        if A.Market:Init() then
            A.InitFeatures()
            A.Profession:State()
        end
        A.Scanner:InstallHooks()
        A.Market:InstallHooks()
        A.RegisterSkin()
        A.Print("Loaded. Click the SWMG tab at the auction house to update market prices and manage auctions.")
    elseif event == "PLAYER_LOGIN" then
        loginCharacter()
    elseif event == "PLAYER_LOGOUT" then
        if A.walletLoggedIn then A.RecordWallet(); A.GoldSession:Checkpoint(); A.walletLoggedIn=nil end
        A.SaveWindowGeometry(A.auctionFloat); A.SaveWindowGeometry(A.professionHost)
        A.Scanner:Stop("Logout / reload"); A.CaptureInventory(false, true); A.PrunePriceHistory(true)
        A.PersistSavedData()
    elseif event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then A.RelayoutWindows()
    elseif event == "BAG_UPDATE_DELAYED" then
        A.CaptureInventory(false, true, true); if A.bankOpen then A.CaptureInventory(true, true) end
        if A.ahOpen then A.Market.bagsDirty,A.Market.bagRefreshAt = true,nil end
    elseif event == "BANKFRAME_OPENED" then A.bankOpen = true; A.CaptureInventory(true, true)
    elseif event == "BANKFRAME_CLOSED" then A.bankOpen = false
    elseif event == "PLAYERBANKSLOTS_CHANGED" and A.bankOpen then A.CaptureInventory(true, true)
    elseif event == "MAIL_SHOW" then
        A.Mailbox.status, A.Mailbox.summary, A.Mailbox.complete = nil, nil, false
        local inbox=A.Mailbox:Read()
        if inbox.count>0 then A.Profession:CaptureMail(inbox) end
        A.AttachMailbox()
    elseif event == "MAIL_CLOSED" then A.mailOpen = false
    elseif event == "MAIL_INBOX_UPDATE" then
        if A.mailOpen then A.Profession:CaptureMail(A.Mailbox:Read()); A.RefreshMailbox() end
    elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_UPDATE" or event == "TRADE_SKILL_LIST_UPDATE"
        or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then A.QueueRecipeImport(event)
    elseif event == "NEW_RECIPE_LEARNED" then A.Profession:LearnRecipe(arg); A.QueueRecipeImport(event)
    elseif event == "SKILL_LINES_CHANGED" then A.RefreshCraftingSkills()
    elseif event == "SPELLS_CHANGED" then A.Profession:QueueKnownRecipes(true)
    elseif event == "AUCTION_HOUSE_SHOW" then
        local firstVisit=not A.ahOpen
        A.ahOpen = true
        if firstVisit then A.VisitAuctionHouse(A.DetectNeutralHouse()) end
        A.Market.lastInteractiveKey,A.Market.unsupportedRefresh=nil,nil
        A.Market.liveAuctionInventory=nil
        A.Market.ownedDirty={db=A.db,scope=A.Market.scope}
        A.Scanner:InstallHooks()
        A.Market:InstallHooks()
        A.AttachAuctionButton()
        A.CaptureInventory(false, true)
        A.InstallTooltips()
        A.RelayoutWindows()
        -- Reopen the existing pop-out on a new AH visit. Keeping this here
        -- lets Close/Escape dismiss it for the rest of the current visit.
        if (A.suiteDetached or A.WindowState("auction").detached==true) and not A.FrameVisible(A.suite) then
            A.OpenSuite()
        end
    elseif event == "AUCTION_HOUSE_CLOSED" then
        A.ahOpen = false
        A.Scanner:Stop("Auction house closed")
        A.Market:Stop("Auction house closed. Refresh after reopening.")
        -- Hide the floating host without changing its saved pop-out preference.
        if A.suiteDetached and A.auctionFloat then A.auctionFloat:Hide() end
        if A.suite then A.suite:Hide() end
        A.VisitAuctionHouse(false)
        A.RelayoutWindows()
    elseif event == "PLAYER_REGEN_DISABLED" then A.Scanner:Stop("Combat started"); A.Market:Stop("Combat started")
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
        A.Scanner:BrowseEvent()
        A.Market:BrowseEvent()
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_ADDED" then
        A.Scanner:SearchEvent(false, arg)
        A.Market:SearchEvent(false, arg)
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_ADDED" then
        A.Scanner:SearchEvent(true, arg)
        A.Market:SearchEvent(true, arg)
    elseif event == "REPLICATE_ITEM_LIST_UPDATE" then A.Scanner:BulkEvent()
    elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" or event == "AUCTION_HOUSE_BROWSE_FAILURE" then
        A.Scanner:NetworkEvent(event)
        A.Market:ListBrowseFailed()
        A.Market:SniperReadError(event)
    elseif event == "OWNED_AUCTIONS_UPDATED" then
        A.CaptureSaleQuantities(true)
        A.Market:OwnedEvent()
    elseif event == "ITEM_DATA_LOAD_RESULT" or event == "GET_ITEM_INFO_RECEIVED" then A.ItemDataLoaded(arg, arg2)
    elseif event == "ADDON_LOADED" then A.RegisterSkin()
    elseif not receipt then
        A.Market:TradeEvent(event, arg, arg2)
    end
end)
local elapsed, refresh = 0, 0
frame:SetScript("OnUpdate", function(_, delta)
    if A.persistenceBlocked then return end
    if not A.Market.scope then
        if A.retryCharacterAt and GetTime()>=A.retryCharacterAt then loginCharacter() end
        return
    end
    -- Receipt timeouts must run even if optional saved-data work fails.
    if A.db and A.Market.pending then A.Market:TradeTick() end
    if A.Market.materialPricing then A.ResumeMaterialPricing() end
    A.BackgroundTick()
    elapsed, refresh = elapsed + delta, refresh + delta
    if A.db and A.Scanner:Busy() and (elapsed>=.1 or A.Scanner:HasLocalWork()) then
        local scanStart=A.Milliseconds();A.Scanner:Tick();A.RecordTiming("Scan slice",scanStart)
    end
    if elapsed >= .1 then
        elapsed = 0
        if A.db then
            if A.Market:Busy() or A.Market.pending then A.Market:Tick() end
            if A.Market.deferredHouse~=nil and not A.Market.pending then A.VisitAuctionHouse(A.Market.deferredHouse) end
            if A.Market.neutralScope then A.FactionLookupTick() end
            if A.Market.bagsDirty then A.Market:RefreshDirtyBags() end
            if A.Market.ownedDirty then A.Market:RefreshDirtyOwned() end
            if A.craftReservationsDirty then A.ReconcileCraftReservations() end
            if A.learningRun then A.TryFinishLearning() end
            if A.Mailbox.ledgerScan then A.Mailbox:LedgerTick() end
            if A.Mailbox.job then A.Mailbox:Tick() end
            local names=A.itemNameQueue
            if names and names.head<=names.tail then A.WarmItemNames() end
            if A.metadataRefreshPending then A.FlushMetadataRefresh() end
            local p=A.Profession
            local professionWork=p.knownRecipeSync or p.importJob or p.recipeSync and p.recipeSync.due
                or p.learnedRecipeJob or p.catalogue or p.metadata or p.resale and not p.resale.done
            if professionWork or p.craftRun or time()>=(p.nextReminder or 0) then
                p:Tick()
                if professionWork then A.uiRevision=(A.uiRevision or 0)+1 end
            end
        end
    end
    if refresh >= 1 then
        refresh = 0
        A.GoldSession:Tick()
        if A.Profession.requestedBatch then A.Profession:CraftBatchTick() end
        if A.db then A.PrunePriceHistory() end
        if A.DEVisible()
            and not A.Scanner:Busy() and not A.Market:Busy() and not A.Market.pending
            and (A.deValuationDirty or A.deRefreshMinute ~= math.floor(time() / 60)) then
            A.deValuationDirty, A.deRefreshMinute = nil, math.floor(time() / 60); A.Rebuild(nil, true)
        end
        local suiteVisible=A.FrameVisible(A.suite)
        local busy=A.Scanner:Busy() or A.Market:Busy() or A.Market.pending
        local professionLive=A.professionPanel and (A.professionPanel.page=="Cooldowns" or A.professionPanel.page=="Gathering")
        if suiteVisible then
            local tab=A.suite.tab
            local reportDue = A.AccountingPages[tab] and not A.accountJob and A.accountCache and time() >= A.accountCache.expires
            if A.UIRefreshNeeded(A.suite,busy or reportDue or A.ItemChartChanged(A.suite.itemView) or tab=="Diagnostics" or tab=="Profession" and professionLive) then A.RefreshSuite() end
            if tab=="Selling" then A.RefreshSellingDraft()
            elseif tab=="Crafting" and A.suite.bagCrafts and A.suite.bagCrafts.due and time()>=A.suite.bagCrafts.due then A.RefreshBagCrafting(A.suite)
            elseif tab=="My Auctions" and A.suite.auctionTotalsDue and time()>=A.suite.auctionTotalsDue then A.RefreshAuctionTotals(A.suite)
            elseif tab=="Home" then A.RefreshHomeTimers() end
        end
        if A.FrameVisible(A.professionHost) and A.UIRefreshNeeded(A.professionPanel,busy or professionLive) then A.RefreshProfessions() end
        if A.FrameVisible(A.window) then
            if (not suiteVisible or A.suite.tab~="Disenchant") and A.UIRefreshNeeded(A.window,busy) then A.Refresh() end
            A.RefreshDEAge()
        end
        if A.mailOpen then
            if not A.mailboxPanel then A.AttachMailbox() end
            A.RefreshMailbox()
        end
    end
end)
