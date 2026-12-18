local _, A = ...
local M, AH = A.Market, C_AuctionHouse
local P = A.Profession
local GROUP = 50
local recipePages = {Crafting=true, ['Craft -> DE']=true, ['First Aid']=true, Recipes=true}
local materialPages = {
    ['Craft -> DE']="Refresh the reagents and disenchant materials for all matching recipes, then rank the top 25 again.",
    ['First Aid']="Refresh the reagents for all matching First Aid recipes and compare their costs with vendor payouts.",
    Writs="Refresh matching writs, their required items and known crafting ingredients. Rank the updated turn-in costs using the selected sort.",
    Crates="Refresh matching crates and their fill options. Forged reputation also checks eligible sources of Favor for the receipt.",
}
local pages = {Scan=true, Shopping=true, Selling=true, Crafting=true, Deals=true, History=true,
    Materials=true, VendorFlips=true}
local professionPages = {['Craft -> DE']=true, Recipes=true, ['First Aid']=true, Writs=true, Crates=true,
    Restock=true, Leveling=true, Gathering=true}

-- Capture the filtered data, not just the rendered rows or a hidden page's old data.
function A.ListRefreshContext()
    local f, v = A.suite, A.professionPanel
    if not f then return nil, 'Open an item list first.' end
    if f.itemView and f.itemView:IsShown() then
        if f.itemView.mode=='item' and f.itemView.item then
            return {kind='item',rows={f.itemView.item},key=M.CopyKey(f.itemView.item.key),label='Item',
                item=f.itemView.item,viewer=f.itemView,description="Check the exact item shown in this price-history view."}
        end
        return nil, 'Select an item list first.'
    end
    if f.tab=='RecentTrades' then
        return {kind='recentTrades',description="Show this character's last 50 purchases and sales and return to the top. Available away from the auction house."}
    end
    if f.tab=='Sniper' then
        return {kind='sniper',description="Refresh live buyouts for the Sniper target."}
    end
    if f.tab=='Enchant value' then
        local view=f.enchantValue
        if view then
            A.FilterEnchantValues(view)
            if #view.materialIDs>0 then
                return {rows=view.materialIDs,count=#view.materialIDs,materialsOnly=true,label='Enchant value',
                    description="Refresh material prices for every enchantment matching your search."}
            end
        end
        return nil,'No matching enchantment materials to refresh.'
    end
    if A.AccountingPages[f.tab] then
        return {kind='accounting',label=A.AccountingPages[f.tab],description="Refresh this report from your saved transactions."}
    end
    if f.tab=='My Auctions' then
        return {kind='owned',rows=M.owned,label='Auctions',description="Refresh your active and sold auctions, even when the list is empty."}
    end
    if f.tab=='Shopping' and M.view=='offers' then
        local result=M.result
        if not result or not result.key then return nil,'Click an item to open its listings first.' end
        return {kind='offers',rows=M.rows,result=result,key=M.CopyKey(result.key),label='Shopping',
            description="Refresh all live listings for the item being viewed, including an empty result."}
    end
    if f.tab=='Selling' then
        return {kind='selling',rows=f.data or {},label='Selling',description="Reload your sellable bag items and refresh their market prices. Manual posting prices stay unchanged."}
    end
    local rows, label, preparing
    if f.tab=='Profession' and v and professionPages[v.page] then
        rows,label,preparing=v.data,v.page,v.listPreparing
    elseif f.tab=='Disenchant' then
        rows,label,preparing=A.rows,'Disenchant',A.dePreviewJob or A.deJob or A.loadJob
    elseif pages[f.tab] then
        rows,label=f.data,f.tab
        preparing=f.tab=='Scan' and (A.loadJob or A.scanViewJob and not A.scanViewJob.background)
            or f.tab=='Crafting' and f.craftPreparing or f.tab=='History' and f.historyPreparing
            or f.tab=='Shopping' and M.savedBrowse
    else return nil,'Choose a market or profession item list.' end
    if preparing then return nil,'Wait for this list to finish loading.' end
    if materialPages[label] then
        local ids=v.refreshMaterials
        if not ids or #ids==0 or label=='Crates' and #rows==0 then return nil,'No items to refresh with these filters.' end
        return {rows=ids,count=#ids,label=label,materialsOnly=true,description=materialPages[label]}
    end
    if label=='Crafting' then
        rows=f.craftStats and f.craftStats.refreshEntries or rows
        if rows and #rows>0 then
            return {rows=rows,count=#rows,label=label,learning=A.RecipeDiscovery(),
                description="Refresh outputs and ingredients for every recipe matching your profession, search and access filters. Recalculate profit after prices arrive."}
        end
    end
    if not rows or #rows==0 then return nil,'No items match this list. Adjust its filters first.' end
    return {rows=rows,count=#rows,label=label}
end

local function add(s, key, exact, recipeItem)
    if type(key)=='number' then key=A.BasicKey(key) end
    if type(key)~='table' or type(key.itemID)~='number' or key.itemID<=0 then return end
    if recipeItem then s.recipeItems[key.itemID]=true end
    local token=A.Key(key)
    -- Preserve exact variants from market rows; resolve recipe/basic item IDs
    -- only when their relevant saved-key lookup has finished preparing.
    local tag=(exact and 'exact/' or 'item/')..token
    if s.seen[tag] then return end
    s.seen[tag]=true;s.pendingKeys[#s.pendingKeys+1]={key=M.CopyKey(key),exact=exact}
end
local function recipe(s, r)
    if not r then return end
    if not r.service then add(s,r.key or r.itemID,false,true) end
    for _, mat in ipairs(r.reagents or {}) do add(s,mat.key or mat.id,false,true) end
end
local function collect(s,row)
    if s.materialsOnly then add(s,row,false,true);return end
    if (s.label=='Shopping' or s.label=='Selling') and row.key then
        local token=A.Key(row.key);s.display[token]=s.display[token] or {}
        s.display[token][#s.display[token]+1]=row
    end
    if row.recipe then recipe(s,row.recipe)
    else add(s,row.key or row.item and row.item.key or row.itemID,true) end
    add(s,row.learnItemID)
    if s.learning and row.catalogue then add(s,row.catalogue.ri) end
    for _, mat in ipairs(row.materials or {}) do add(s,mat.key or mat.id,false,row.recipe) end
    for _, mat in ipairs(row.breakdown or {}) do add(s,mat.id) end
end

local function publish(s,key,price,quantity,starting,result)
    for _,row in ipairs(s.display[A.Key(key)] or {}) do
        row.price,row.seen,row.savedEstimate=price,time(),true
        row.starting,row.checked,row.historical=starting,not starting,false
        if s.label=='Shopping' then
            row.noneListed=quantity==0
            if s.view=='catalogue' or s.view=='savedCatalogue' then
                if result then
                    row.shoppingBid,row.shoppingBuyout=result.listingBid,result.listingBuyout
                    quantity=result.listingUnits
                    row.noneListed=quantity==0
                elseif not starting then row.shoppingBid,row.shoppingBuyout=nil,price end
            elseif not starting then row.shoppingBuyout=price end
            row.buyoutAt=row.shoppingBuyout and row.seen
        end
        if s.label=='Selling' then row.livePriceAt=nil
        elseif s.view~='watch' and s.view~='saved' then row.quantity=quantity end
        if row.maximum then row.deal=price and (row.maximum==0 or price<=row.maximum) or false;row.failed=nil end
    end
end

local function progress(s,text)
    s.text=text;A.listRefreshStatus={text=text,at=time(),scope=M.scope}
end
function A.ListRefreshWaiting(s,elapsed,sent)
    local second=math.floor(elapsed)
    local catalogueCount=s.catalogueIDs and M.job and M.job.lastCount
    local state=(sent and "response/" or "throttle/")..second..'/'..(catalogueCount or '')
    if s.waitStatus==state then return end
    s.waitStatus=state
    local count=catalogueCount and string.format("reading auction catalogue for %d items (listings received: %d)",s.total,catalogueCount)
        or string.format("%d / %d items",s.done,s.total)
    progress(s,string.format("%s: %s | %s (%ds)%s",s.label,count,
        sent and "Waiting for server response" or "Auction server busy",second,
        sent and "" or "; saved prices available"))
end
function A.FinishListRefresh(s, reason)
    if M.sequence==s then M.sequence=nil;M.job=nil end
    if not reason then
        -- Explicit list refresh ends the temporary transaction ordering. Let
        -- each page rebuild using its existing sort mode and direction.
        A.sortedTables=nil
        if s.label=='Writs' then
            P.writOrder,P.writJob=nil,nil
            if P.writCache then P.writCache.revision=nil end
        elseif s.label=='Crates' then
            P.crateOrder,P.crateJob=nil,nil
            if P.crateCache then P.crateCache.revision=nil end
        end
        local f,v=A.suite,A.professionPanel
        if f and f.tab==s.tab and s.label~='Item' then
            if s.tab=='Profession' then
                if v and v.page==s.page then v.offset=0 end
            elseif s.tab=='Disenchant' then A.offset=0
            else f.offset=0 end
        end
    end
    A.ResetMarketPriceCache(true)
    -- Invalidate views once, without replacing any saved full-market snapshot.
    A.craftUseScanOnly,A.craftCandidateReport,A.craftSelectedReport=nil,nil,nil
    A.craftRefreshRevision=(A.craftRefreshRevision or 0)+1
    A.scanViewCache,A.scanViewJob=nil,nil
    A.dePreviewCache,A.dePreviewWarm,A.dePreloadedPreview=nil,nil,nil
    A.deValuationDirty=true
    if s.label=='Disenchant' and A.suite and A.suite.tab=='Disenchant' then A.BuildDEPreview(true) end
    if s.label=='Shopping' and s.view=='savedCatalogue' and M.view==s.view then M.savedBrowseRevision=A.historyRevision end
    local text=s.label..': '
    if not s.recipeBulk then text=text..s.updated..' prices updated | ' end
    if s.noBuyouts>0 then text=text..s.noBuyouts..' with no buyouts | ' end
    if s.missing>0 then text=text..s.missing..' unavailable; saved prices kept | ' end
    if s.skipped>0 then text=text..s.skipped..' ambiguous variants skipped | ' end
    text=text..(reason or 'List updated')
    progress(s,text);M:Status(text)
end

local function recordBrowsePrice(s,row)
    if type(row.price)~='number' or not (row.price>0 and row.price<1e14) or type(row.quantity)~='number'
        or not (row.quantity>0 and row.quantity<1e14) then return false end
    local info=AH.GetItemKeyInfo(row.key)
    local unit=info and info.isCommodity==true
    if not unit and not s.recipeBulk and s.recipeItems[row.key.itemID] then return false end
    local name=A.ResolveName(row.key,row.link,row.name,info or false)
    -- Every item in this refresh refers to the same preceding full scan.
    -- Cache absence as well, including the first refresh after installation.
    if s.priceSource==nil then s.priceSource=A.LatestMarketRecord() or false end
    M:Remember(row.key,name,row.price,row.quantity,false,
        {basis=unit and 'unit' or 'starting',source='List refresh',commodity=unit==true,market=s.priceSource})
    publish(s,row.key,row.price,row.quantity,not unit)
    s.updated=s.updated+1
    return true
end

local function addToGroup(s,part,key,retry)
    if not part or #part.keys>=GROUP then
        part={keys={},allowed={},count=0,retry=retry}
        s.entries[#s.entries+1]=part
    end
    part.keys[#part.keys+1]=key;part.allowed[A.Key(key)]=true;part.count=part.count+1
    return part
end

local function grouped(s, entry)
    if M.sequence~=s then return end
    entry.attempt=(entry.attempt or 0)+1
    M:Begin('listBrowse',function(rows,reason)
        if M.sequence~=s then return end
        if not rows then A.FinishListRefresh(s,reason or 'Refresh stopped');return end
        local missing, received={},{}
        for _,row in ipairs(rows) do
            local token=A.Key(row.key)
            if entry.allowed[token] and not received[token] and recordBrowsePrice(s,row) then
                received[token]=true
            end
        end
        for _,key in ipairs(entry.keys) do if not received[A.Key(key)] then missing[#missing+1]=key end end
        if s.recipeBulk then
            -- Finish all initial batches first. Pool misses across batches
            -- for one grouped retry pass, with no per-item query tail.
            s.done=s.done+entry.count
            if entry.retry then s.missing=s.missing+#missing
            else
                s.done=s.done-#missing
                for _,key in ipairs(missing) do s.retryGroup=addToGroup(s,s.retryGroup,key,true) end
            end
            M:AdvanceSequence(s);return
        end
        -- Forever can initially return zero quantities for valid grouped keys.
        -- Retry only missing keys. Successful prices need no further requests.
        if #missing>0 and entry.attempt<3 then
            entry.keys,entry.allowed=missing,{}
            for _,key in ipairs(missing) do entry.allowed[A.Key(key)]=true end
            grouped(s,entry);return
        end
        -- A grouped browse miss does not establish that an ingredient sold out.
        -- Queue one exact lookup per missing recipe key before rebuilding profits.
        local pending=0
        for _,key in ipairs(missing) do
            if s.recipeItems[key.itemID] then
                s.entries[#s.entries+1]=key
                pending=pending+1
            else s.missing=s.missing+1 end
        end
        s.done=s.done+entry.count-pending
        progress(s,string.format('%s: refreshing %d / %d items',s.label,s.done,s.total))
        M:AdvanceSequence(s)
    end)
    M.job.allowed=entry.allowed
    M:Queue('SearchForItemKeys',entry.keys,{})
    progress(s,string.format('%s: refreshing %d / %d items%s',s.label,s.done,s.total,
        entry.retry and ' (retrying missing prices)' or entry.attempt>1 and (' (retry '..entry.attempt..'/3)') or ''))
end

-- Use the market scan's browse prices for recipe lists. If every item class is
-- known, ask only for those classes; unknown classes require an unrestricted browse.
local function browseRecipeCatalogue(s)
    M:Begin('listBrowse',function(rows,reason)
        if M.sequence~=s then return end
        if not rows then A.FinishListRefresh(s,reason or 'Refresh stopped');return end
        s.catalogueRows,s.priceIndex,s.phase=rows,1,'cataloguePrices'
    end)
    M.job.allowed=s.keys
    M.job.allowedIDs=s.catalogueIDs
    M:Queue('SendBrowseQuery',{searchString='',sorts={},filters={},itemClassFilters=s.classesComplete and s.classFilters or {}})
    progress(s,s.label..': reading market pages for '..s.total..' items')
end

function A.ListRefreshTick(s)
    if s.phase=='queries' then return end
    local budget=A.WorkBudget(32,1)
    if s.phase=='cataloguePrices' then
        while s.priceIndex<=#s.catalogueRows and budget() do
            local row=s.catalogueRows[s.priceIndex];s.priceIndex=s.priceIndex+1
            local token=A.Key(row.key)
            if s.keys[token] and recordBrowsePrice(s,row) then s.keys[token]=nil;s.done=s.done+1 end
        end
        if s.priceIndex>#s.catalogueRows then
            s.missing=s.total-s.updated;s.done=s.total;A.FinishListRefresh(s)
        else progress(s,string.format('%s: pricing %d / %d items',s.label,s.done,s.total)) end
        return
    end
    if s.phase=='collect' then
        while s.row<=s.count and budget() do collect(s,s.rows[s.row]);s.row=s.row+1 end
        if s.row<=s.count then return end
        s.phase,s.keyIndex,s.rows='keys',1,nil
    end
    while budget() do
        local entry=s.pendingKeys[s.keyIndex]
        if not entry then
            s.pendingKeys,s.seen=nil,nil;s.phase='queries'
            if s.total==0 then A.FinishListRefresh(s,'No unambiguous items to refresh');return end
            if s.recipeBulk and not s.grouped then browseRecipeCatalogue(s);return end
            M:StartSequence(s,function(part,seq)
                if part.keys then grouped(seq,part)
                else
                    progress(seq,string.format('%s: checking buyouts for item %d / %d',seq.label,seq.done+1,seq.total))
                    M:Search(part,function(result,reason)
                        if M.sequence~=seq then return end
                        if result then
                            publish(seq,part,result.minimum,result.listedBuyoutUnits,false,result)
                            if seq.recipeItems[part.itemID] and not result.minimum then seq.noBuyouts=seq.noBuyouts+1
                            else seq.updated=seq.updated+1 end
                        elseif (seq.label=='Shopping' or seq.recipeItems[part.itemID]) and reason and reason:find('Item details unavailable',1,true)
                            or seq.recipeItems[part.itemID] and (reason=='The server did not load these listings. Previous prices kept'
                                or reason=='A listing disappeared during the query') then
                            seq.missing=seq.missing+1
                        else A.FinishListRefresh(seq,reason or 'Refresh stopped');return end
                        seq.done=seq.done+1;M:AdvanceSequence(seq)
                    end,true,true)
                end
            end,function(seq) A.FinishListRefresh(seq) end)
            return
        end
        local resolved,ambiguous=entry.key,false
        if not entry.exact and (resolved.itemLevel or 0)==0 and (resolved.battlePetSpeciesID or 0)==0 then
            local cache,pending
            resolved,ambiguous,cache,pending=A.SavedMarketKey(entry.key,true)
            if pending then
                local h=A.archiveIndex
                local quotes=h and h.quotes
                local stamp=table.concat({tostring(cache),cache and cache.index or 0,tostring(h),h and h.record or 0,h and h.row or 0,
                    h and h.liveSource or 0,tostring(h and h.liveCursor),quotes and quotes.progress or 0},'/')
                if s.waitProgress~=stamp then s.waitProgress,s.waitAt=stamp,GetTime() end
                if GetTime()-s.waitAt>30 then A.FinishListRefresh(s,'Saved item details are still loading; retry shortly')
                else progress(s,s.label..': resolving saved item keys. '..(A.SavedPriceLoadingText() or '')) end
                return
            end
        end
        s.waitAt,s.waitProgress=nil,nil
        if ambiguous then s.skipped=s.skipped+1
        elseif not s.keys[A.Key(resolved)] then
            local key=M.CopyKey(resolved);s.keys[A.Key(key)]=true;s.total=s.total+1
            if s.catalogueIDs and not s.catalogueIDs[key.itemID] then
                s.catalogueIDs[key.itemID]=true
                if s.classesComplete then
                    local classID=select(6,C_Item.GetItemInfoInstant(key.itemID))
                    if type(classID)~='number' or classID<0 then s.classesComplete=false
                    elseif not s.classes[classID] then
                        s.classes[classID]=true
                        s.classFilters[#s.classFilters+1]={classID=classID}
                    end
                end
            end
            local needsBuyout=s.label=='Shopping' or not s.recipeBulk and s.recipeItems[key.itemID]
            local info=s.grouped and needsBuyout and AH.GetItemKeyInfo(key)
            if s.grouped and (not needsBuyout or info and info.isCommodity) then
                s.group=addToGroup(s,s.group,key)
            elseif not s.recipeBulk then s.entries[#s.entries+1]=key end
        end
        s.keyIndex=s.keyIndex+1
    end
end
function A.FinishViewRefresh(context,reason)
    local text=context.label..(reason and (': '..reason) or ': List updated')
    progress(context,text);M:Status(text)
end
local function refreshView(context)
    local f=A.suite
    progress(context,context.label..': refreshing current view...')
    if context.kind=='owned' then
        local selected=f.selected
        M:LoadOwned(false,true,function(rows,reason)
            if rows and A.suite==f and f.tab=='My Auctions' then
                f.selected=nil;f.offset=0;A.sortedTables=nil
                for _,row in ipairs(rows)do
                    if selected and A.SameRow(selected,row) then f.selected=row;break end
                end
            end
            A.FinishViewRefresh(context,not rows and (reason or 'Refresh failed; previous rows kept') or nil)
        end)
    else
        local function finished(result,reason)
            if result then
                if context.kind=='offers' then A.ReplaceShoppingListings(context.result,result,true)
                elseif A.suite==f and f.itemView==context.viewer and context.viewer:IsShown()
                    and context.viewer.mode=='item' and context.viewer.item==context.item then
                    A.RenderHistoryChart()
                end
            elseif context.kind=='offers' and M.result==context.result then
                context.result.lookupError=reason
            end
            A.FinishViewRefresh(context,not result and (reason or 'Refresh failed; previous rows kept') or nil)
        end
        if context.kind=='offers' then return M:SearchShoppingTarget(context.result,finished,context)~=nil end
        return M:Search(context.key,finished,false,true,nil,{viewRefresh=context})~=nil
    end
    if M.job then M.job.viewRefresh=context;return true end
    return false
end
function A.RefreshCurrentList()
    local context,reason=A.ListRefreshContext()
    if context and context.kind=='recentTrades' then
        if InCombatLockdown() or M:Busy() or M.pending or A.Scanner:Busy() or A.cancelUndercutBatch then return false end
        local f=A.suite;f.offset,f.restorePlace=0,nil;A.RefreshSuite();return true
    end
    if context and context.kind=='accounting' then
        if InCombatLockdown() or M:Busy() or M.pending or A.Scanner:Busy() or A.cancelUndercutBatch or A.accountJob then return false end
        if A.accountCache then A.accountCache.refreshRequested=true end
        A.profitLossCache,A.sortedTables=nil,nil
        local f=A.suite
        f.offset,f.restorePlace=0,nil
        if f.tab=='GoldOverview' then f.goldOverview.offset=0
        elseif f.tab=='Accounts' then f.accountsUI.offset=0 end
        A.RefreshSuite();return true
    end
    if not M:Ready() then return false end
    if not context then M:Status(reason);return false end
    if context.kind=='sniper' then return A.SniperCheck() end
    if context.kind=='owned' or context.kind=='offers' or context.kind=='item' then return refreshView(context) end
    if context.kind=='selling' then
        M.bagsDirty,M.bagRefreshAt=true,nil;M:RefreshDirtyBags()
        context.rows=A.suite.data or {}
        if #context.rows==0 then A.FinishViewRefresh(context);return true end
    end
    local s={listRefresh=true,label=context.label,rows=context.rows,count=context.count or #context.rows,row=1,
        tab=A.suite and A.suite.tab,page=A.professionPanel and A.professionPanel.page,
        phase='collect',seen={},keys={},pendingKeys={},entries={},display={},view=M.view,total=0,done=0,updated=0,missing=0,skipped=0,
        recipeBulk=context.materialsOnly or recipePages[context.label],recipeItems={},noBuyouts=0,
        grouped=type(AH.SearchForItemKeys)=='function',learning=context.learning,materialsOnly=context.materialsOnly}
    if s.recipeBulk and not s.grouped then
        s.catalogueIDs,s.classes,s.classFilters={},{},{}
        s.classesComplete=C_Item and type(C_Item.GetItemInfoInstant)=='function'
    end
    if context.label=='Writs' then P:HoldWritOrder(A.professionPanel) end
    M.sequence=s
    progress(s,context.label..': preparing this list and its materials...')
    M:Status(s.text);return true
end
function A.UpdateEntireMarket()
    if not M:Ready() then return false end
    A.listRefreshStatus=nil
    A.Scanner:Start(A.scanMode)
    -- Do not navigate away or reset page drafts just to show scan progress.
    local started=A.Scanner:Busy()
    if A.suite then A.RefreshSuite() end
    return started
end
function A.UpdateListRefreshButton()
    local f=A.suite;if not f or not f.refreshList then return end
    local context=A.ListRefreshContext()
    local localReport=context and (context.kind=='accounting' or context.kind=='recentTrades')
    local ready=(A.ahOpen or localReport) and not InCombatLockdown() and not M:Busy() and not M.pending and not A.Scanner:Busy() and not A.cancelUndercutBatch
    f.refreshList:Show();f.refreshList:SetEnabled(ready and context~=nil and (context.kind~='accounting' or not A.accountJob) or false)
end
