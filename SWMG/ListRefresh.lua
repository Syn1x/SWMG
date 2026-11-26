local _, A = ...
local M, AH = A.Market, C_AuctionHouse
local P = A.Profession
local GROUP = 50
local pages = {Scan=true, Shopping=true, Selling=true, Crafting=true, Deals=true, History=true,
    Materials=true, VendorFlips=true}
local professionPages = {['Craft -> DE']=true, Recipes=true, ['First Aid']=true, Writs=true, Crates=true,
    Materials=true, Queue=true, Restock=true, Leveling=true, Gathering=true}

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
    if not rows or #rows==0 then return nil,'No items match this list. Adjust its filters first.' end
    return {rows=rows,count=#rows,label=label}
end

local function add(s, key, exact)
    if type(key)=='number' then key=A.BasicKey(key) end
    if type(key)~='table' or type(key.itemID)~='number' or key.itemID<=0 then return end
    local token=A.Key(key)
    -- Preserve exact variants from market rows; resolve recipe/basic item IDs
    -- only when their relevant saved-key lookup has finished preparing.
    local tag=(exact and 'exact/' or 'item/')..token
    if s.seen[tag] then return end
    s.seen[tag]=true;s.pendingKeys[#s.pendingKeys+1]={key=M.CopyKey(key),exact=exact}
end
local function recipe(s, r)
    if not r then return end
    if not r.service then add(s,r.key or r.itemID) end
    for _, mat in ipairs(r.reagents or {}) do add(s,mat.id or mat.key) end
end
local function crate(s,c)
    if not c then return end
    add(s,c.id)
    for _,fill in ipairs(c.fills or {}) do add(s,fill.id) end
end
local function collect(s,row)
    if (s.label=='Shopping' or s.label=='Selling') and row.key then
        local token=A.Key(row.key);s.display[token]=s.display[token] or {}
        s.display[token][#s.display[token]+1]=row
    end
    if row.recipe then recipe(s,row.recipe)
    elseif row.crate then crate(s,row.crate)
    elseif row.writ then add(s,row.writ.id);add(s,row.writ.itemID)
    else add(s,row.key or row.item and row.item.key or row.itemID,true) end
    add(s,row.learnItemID)
    for _, r in ipairs(row.recipeOptions or {}) do recipe(s,r) end
    for _, mat in ipairs(row.materials or {}) do add(s,mat.key or mat.id) end
    for _, mat in ipairs(row.breakdown or {}) do add(s,mat.id) end
    if row.favorSource then crate(s,row.favorSource.crate) end
end

local function publish(s,key,price,quantity,starting)
    for _,row in ipairs(s.display[A.Key(key)] or {}) do
        row.price,row.seen,row.savedEstimate=price,time(),true
        row.starting,row.checked,row.historical=starting,not starting,false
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
    local state=(sent and "response/" or "throttle/")..second
    if s.waitStatus==state then return end
    s.waitStatus=state
    progress(s,string.format("%s: %d / %d items | %s (%ds)%s",s.label,s.done,s.total,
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
    local text=string.format('%s: %d prices updated',s.label,s.updated)
    if s.missing>0 then text=text..' | '..s.missing..' unavailable; saved prices kept' end
    if s.skipped>0 then text=text..' | '..s.skipped..' ambiguous variants skipped' end
    text=text..(reason and ' | '..reason or ' | List updated')
    progress(s,text);M:Status(text)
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
            if entry.allowed[token] and not received[token] and type(row.price)=='number'
                and row.price>0 and row.price<1e14 and type(row.quantity)=='number' and row.quantity>0 then
                received[token]=true
                local info=AH.GetItemKeyInfo(row.key)
                M:Remember(row.key,row.name,row.price,row.quantity,false,
                    {basis=info and info.isCommodity and 'unit' or 'starting',source='List refresh',commodity=info and info.isCommodity==true})
                publish(s,row.key,row.price,row.quantity,not (info and info.isCommodity))
                s.updated=s.updated+1
            end
        end
        for _,key in ipairs(entry.keys) do if not received[A.Key(key)] then missing[#missing+1]=key end end
        -- Forever can initially return zero quantities for valid grouped keys.
        -- Retry only missing keys, at most three times, and keep their old quotes.
        if #missing>0 and entry.attempt<3 then
            entry.keys,entry.allowed=missing,{}
            for _,key in ipairs(missing) do entry.allowed[A.Key(key)]=true end
            grouped(s,entry);return
        end
        s.missing=s.missing+#missing;s.done=s.done+entry.count
        progress(s,string.format('%s: refreshing %d / %d items',s.label,s.done,s.total))
        M:AdvanceSequence(s)
    end)
    M.job.allowed=entry.allowed
    M:Queue('SearchForItemKeys',entry.keys,{})
    progress(s,string.format('%s: refreshing %d / %d items%s',s.label,s.done,s.total,
        entry.attempt>1 and (' (retry '..entry.attempt..'/3)') or ''))
end

function A.ListRefreshTick(s)
    if s.phase=='queries' then return end
    local budget=A.WorkBudget(32,1)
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
            M:StartSequence(s,function(part,seq)
                if seq.grouped then grouped(seq,part)
                else
                    progress(seq,string.format('%s: checking %d / %d items (detailed fallback)',seq.label,seq.index,seq.total))
                    M:Search(part,function(result,reason)
                        if M.sequence~=seq then return end
                        if not result then A.FinishListRefresh(seq,reason or 'Refresh stopped');return end
                        local h=M.history[A.Key(part)]
                        publish(seq,part,result.minimum,h and h.quantity,false)
                        seq.updated=seq.updated+1;seq.done=seq.done+1;M:AdvanceSequence(seq)
                    end,true,true)
                end
            end,function(seq) A.FinishListRefresh(seq) end)
            return
        end
        local resolved,ambiguous=entry.key,false
        if not entry.exact and (resolved.itemLevel or 0)==0 and (resolved.battlePetSpeciesID or 0)==0 then
            local cache=A.SavedMarketIndex()
            local found
            if cache and cache.ready then found=cache.byItem[resolved.itemID..":"..(resolved.itemSuffix or 0)] end
            if found==nil and (not cache or cache.ready) and not A.LivePricesPending() then
                local recent,unclear=A.LiveItemKey(resolved.itemID,resolved.itemSuffix or 0)
                if unclear then found=false else found=recent end
            end
            local pending=cache and not cache.ready or found==nil and A.HistoryPending()
            if pending then
                -- A large archive may take longer than thirty seconds to index.
                -- Only time out a lookup that has stopped making progress.
                local h=A.archiveIndex
                local stamp=table.concat({tostring(cache),cache and cache.index or 0,tostring(h),h and h.record or 0,h and h.row or 0,
                    h and h.liveSource or 0,tostring(h and h.liveCursor)},'/')
                if s.waitProgress~=stamp then s.waitProgress,s.waitAt=stamp,GetTime() end
                if GetTime()-s.waitAt>30 then A.FinishListRefresh(s,'Saved item details are still loading; retry shortly')
                else progress(s,s.label..': '..(A.SavedPriceLoadingText() or 'Loading saved item keys...')) end
                return
            end
            resolved,ambiguous=A.SavedMarketKey(entry.key)
        end
        s.waitAt,s.waitProgress=nil,nil
        if ambiguous then s.skipped=s.skipped+1
        elseif not s.keys[A.Key(resolved)] then
            local key=M.CopyKey(resolved);s.keys[A.Key(key)]=true;s.total=s.total+1
            if s.grouped then
                local part=s.entries[#s.entries]
                if not part or #part.keys>=GROUP then part={keys={},allowed={},count=0};s.entries[#s.entries+1]=part end
                part.keys[#part.keys+1]=key;part.allowed[A.Key(key)]=true;part.count=part.count+1
            else s.entries[#s.entries+1]=key end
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
        M:Search(context.key,function(result,reason)
            if result then
                if context.kind=='offers' then A.ReplaceShoppingListings(context.result,result,true)
                elseif A.suite==f and f.itemView==context.viewer and context.viewer:IsShown()
                    and context.viewer.mode=='item' and context.viewer.item==context.item then
                    A.RenderHistoryChart()
                end
            end
            A.FinishViewRefresh(context,not result and (reason or 'Refresh failed; previous rows kept') or nil)
        end,false,true)
    end
    if M.job then M.job.viewRefresh=context;return true end
    return false
end
function A.RefreshCurrentList()
    local context,reason=A.ListRefreshContext()
    if context and context.kind=='accounting' then
        if InCombatLockdown() or M:Busy() or M.pending or A.Scanner:Busy() or A.cancelUndercutBatch or A.accountJob then return false end
        A.accountCache,A.profitLossCache,A.sortedTables=nil,nil,nil
        local f=A.suite
        f.offset,f.restorePlace=0,nil
        if f.tab=='GoldOverview' then f.goldOverview.offset=0
        elseif f.tab=='Accounts' then f.accountsUI.offset=0 end
        A.RefreshSuite();return true
    end
    if not M:Ready() then return false end
    if not context then M:Status(reason);return false end
    if context.kind=='owned' or context.kind=='offers' or context.kind=='item' then return refreshView(context) end
    if context.kind=='selling' then
        M.bagsDirty,M.bagRefreshAt=true,nil;M:RefreshDirtyBags()
        context.rows=A.suite.data or {}
        if #context.rows==0 then A.FinishViewRefresh(context);return true end
    end
    local s={listRefresh=true,label=context.label,rows=context.rows,count=context.count or #context.rows,row=1,
        tab=A.suite and A.suite.tab,page=A.professionPanel and A.professionPanel.page,
        phase='collect',seen={},keys={},pendingKeys={},entries={},display={},view=M.view,total=0,done=0,updated=0,missing=0,skipped=0,
        grouped=type(AH.SearchForItemKeys)=='function'}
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
    local localReport=context and context.kind=='accounting'
    local ready=(A.ahOpen or localReport) and not InCombatLockdown() and not M:Busy() and not M.pending and not A.Scanner:Busy() and not A.cancelUndercutBatch
    f.refreshList:Show();f.refreshList:SetEnabled(ready and context~=nil and (not localReport or not A.accountJob) or false)
end
