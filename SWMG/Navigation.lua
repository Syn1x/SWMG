local _, A = ...
local M=A.Market
local function state()
    local s=A.pageMemory
    if not s or s.owner~=A.FeatureState() or s.suite~=A.suite then
        s={owner=A.FeatureState(),suite=A.suite,main={},profession={}};A.pageMemory=s;A.restoreDEPlace=nil
    end
    return s
end
function A.RememberProfessionPlace()
    local v=A.professionPanel;if not v or not v.page or v.memoryOwner~=A.FeatureState() then return end
    local s={offset=v.offset,selected=v.selected,query=v.queryText,fill=v.crateFillID,fields={},
        detail=v.detailScroll:GetVerticalScroll()}
    for i,field in ipairs(v.fields)do s.fields[i]=field:GetText()end
    state().profession[v.page]=s;state().lastProfession=v.page
end
function A.RestoreProfessionPlace(page)
    local memory=state();memory.lastProfession=page
    local s=memory.profession[page];local v=A.professionPanel;v.memoryOwner=A.FeatureState();v.restorePlace=s
    if s then v.offset,v.selected,v.queryText,v.crateFillID=s.offset,s.selected,s.query,s.fill end
    return s
end
function A.LastProfessionPage()
    local s=state();local f=A.suite
    if f and (f.tab=="Crafting" or f.tab=="Disenchant") then return f.tab end
    if A.FrameVisible(A.professionHost) and A.professionPanel then return A.professionPanel.page end
    return s.lastProfession
end
function A.LastAccountingPage()return state().lastAccounting or "ProfitLoss"end
function A.LastDealsPage()return state().lastDeals or "Deals"end
function A.PrepareSuiteMemory()
    local f=A.suite;local owner=A.FeatureState()
    if f.memoryOwner~=owner then f.selected,f.offset,f.restoreSelection,f.restorePlace=nil,0,nil,nil;f.memoryOwner=owner end
end
function A.RememberSuitePlace()
    local f=A.suite;if not f or not f.tab then return end
    if not A.pageMemory or A.pageMemory.owner~=A.FeatureState() then state();return end
    if f.tab=="Profession" then A.RememberProfessionPlace();state().lastProfession=A.professionPanel and A.professionPanel.page
    elseif f.tab=="Crafting" or f.tab=="Disenchant" then state().lastProfession=f.tab end
    if A.AccountingPages[f.tab] then state().lastAccounting=f.tab end
    if f.tab=="Deals" or f.tab=="VendorFlips" then state().lastDeals=f.tab end
    state().main[f.tab]={offset=f.offset,selected=f.selected,
        deOffset=f.tab=="Disenchant" and A.offset or nil,deSelected=f.tab=="Disenchant" and A.selected or nil}
end
function A.RestoreSuitePlace(tab)
    local f=A.suite;local s=state().main[tab]
    f.offset,f.selected=s and s.offset or 0,s and s.selected or nil
    f.restoreSelection=f.selected;f.restorePlace=s
    if tab=="Disenchant" then f.pendingDEPlace=s end
end
function A.RestoreDEPlace()
    local place=A.restoreDEPlace
    if not place or A.DEPreparing() or not A.suite or A.suite.tab~="Disenchant" then return end
    A.restoreDEPlace=nil;A.offset=place.deOffset or 0
    A.ClearSelection()
    if place.deSelected then
        for _,row in ipairs(A.rows)do
            if A.SameRow(place.deSelected,row) then A.ShowDetails(row);break end
        end
    end
end
function A.RestoreListSelection(f,rows,preparing)
    local old=f.restoreSelection
    if preparing then if f.restorePlace then f.selected=nil end;return end
    if f.restorePlace then f.offset=f.restorePlace.offset or 0;f.restorePlace=nil end
    if not old then return end
    f.restoreSelection=nil;f.selected=nil
    for _,row in ipairs(rows or {})do
        local same=old.auctionID and row.auctionID==old.auctionID
            or old.entry and row.entry and old.entry.id==row.entry.id and old.accountScope==row.accountScope
            or not old.auctionID and not old.entry and A.SameRow(old,row)
        if same then f.selected=row;break end
    end
end
function A.ShoppingOrigin()
    local f=A.suite
    if not f or f.tab=="Shopping" then return end
    return {scope=M.scope,tab=f.tab,page=f.tab=="Profession" and A.professionPanel and A.professionPanel.page,
        history=f.itemView and f.itemView:IsShown() and f.itemView.mode=="item" and f.itemView.item}
end
function A.VisitShopping(origin)
    if M.pending then return false end
    origin=origin or A.ShoppingOrigin()
    A.shoppingVisit=true;A.OpenSuite("Shopping");A.shoppingVisit=nil
    M.shoppingOrigin=origin
    return A.suite and A.suite.tab=="Shopping"
end
function A.ReturnFromShopping()
    local origin=M.shoppingOrigin
    if not origin or origin.scope~=M.scope then M.shoppingOrigin=nil;return false end
    M.shoppingOrigin,M.shoppingBack=nil,nil
    if origin.page then A.OpenProfessions(origin.page)else A.OpenSuite(origin.tab)end
    if origin.history then A.ShowPriceHistory(origin.history)end
    return true
end

function A.Profession:ListScrollView(v,count,firstAid)
    v.writDisplay=nil
    local maximum=math.max(0,#v.data-count)
    v.offset=math.max(0,math.min(v.offset or 0,maximum))
    v.previousPage:Hide();v.nextPage:Hide();v.writWheel:Show()
    local compact=firstAid
    local top,step,width=compact and -199 or -173,compact and 28 or 25,compact and 610 or 650
    local bar=v.writScroll;local layout=top..":"..count
    if v.listScrollLayout~=layout then
        v.listScrollLayout=layout
        v.writWheel:ClearAllPoints();v.writWheel:SetPoint("TOPLEFT",20,top);v.writWheel:SetSize(width,count*step)
        bar:ClearAllPoints();bar:SetPoint("TOPLEFT",compact and 636 or 678,top);bar:SetHeight(count*step)
    end
    bar.updating=true;bar:SetMinMaxValues(0,maximum);bar:SetValue(v.offset);bar.updating=false
    bar:SetShown(maximum>0);bar:SetEnabled(maximum>0)
    if bar.thumb then bar.thumb:SetHeight(math.max(24,count*step*math.min(1,count/math.max(1,#v.data))))end
end
function A.Profession:ScrollList(v,offset)
    if M.pending or type(offset)~="number" or offset~=offset then return end
    if v.page=="Writs" or v.page=="Crates" then self:ScrollWrits(v,offset);return end
    offset=math.floor(math.max(0,math.min(math.max(0,#v.data-(v.visibleRows or 15)),offset))+.5)
    if v.offset==offset then return end
    v.restorePlace=nil;v.offset=offset;if GameTooltip then GameTooltip:Hide()end;A.RefreshProfessions()
end
