local T=...
local A,M,P,F,test,eq,check=T.A,T.M,T.A.Profession,T.scan,T.test,T.eq,T.check
local AH=C_AuctionHouse
local function reset(tab)
    A.CloseActionMenu();T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history}
    P.importJob,P.craftRun,P.status=nil,nil,nil;A.Mailbox.job=nil
    A.craftMaterialOrder=nil;A.options.conservative=false
    T.setupItem(101,2,4,10);F.item(101).name='Named Armor'
    A.OpenSuite(tab or 'Shopping')
end
local blank='|cff1eff00|Hitem:101|h[]|h|r'
local function reviewName(name)
    local text=T.plain(M.status)
    check(text:find(name,1,true),text);check(not text:find('|h[]|h',1,true),text)
    check(not A.suite.review:IsShown() and not A.suite.reviewShade:IsShown())
end
local function count(name)local n=0;for _,c in ipairs(T.calls())do if c.name==name then n=n+1 end end;return n end
local function restore(fn,cleanup)local ok,err=pcall(fn);cleanup();check(ok,err)end

test('direct Shopping purchases resolve blank links in inline status without a popup',function()
    reset();local offer=T.itemOffer(11,1000,1);offer.itemLink=blank
    local r=T.marketSearch(101,false,{offer}).rows[1];r.name='';F.item(101).name='Named Armor'
    M:Buy(r,1,1000);T.tick();T.event('ITEM_SEARCH_RESULTS_UPDATED',T.key(101))
    check(M.status:find('Named Armor',1,true));check(not M.status:find('|h[]|h',1,true))
    eq(count('buyItem'),1);eq(M.pending.total,1000);check(not A.suite.review:IsShown())
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',11);check(not A.suite.reviewShade:IsShown())
end)

test('commodity purchase status resolves missing names without a confirmation dialog',function()
    reset();T.setupItem(10940,1,7,1);F.item(10940).name='Strange Dust'
    local r=T.marketSearch(10940,true,{{unitPrice=100,quantity=30}}).rows[1];r.name='';F.item(10940).name='Strange Dust'
    M:Buy(r,3,100);check(M.status:find('Strange Dust',1,true));eq(count('startPurchase'),1)
    T.event('COMMODITY_PRICE_UPDATED',100,300);check(M.status:find('Strange Dust',1,true));check(not A.suite.review:IsShown())
    eq(count('confirmPurchase'),1);T.event('COMMODITY_PURCHASE_SUCCEEDED');check(not A.suite.reviewShade:IsShown())
end)

test('selling and server-required posting inline prompts resolve blank names without changing the source link',function()
    reset('Selling');local row={key=T.key(101),itemID=101,link=blank,name='',quantity=1,commodity=false,location={}}
    local validate,post=M.ValidatePost,AH.PostItem
    M.ValidatePost=function()return 100 end
    AH.PostItem=function(...)post(...);return true end
    restore(function()
        M:PreparePost(row,1,1000,2);reviewName('Named Armor');eq(count('postItem'),0)
        A.suite.review.confirm.scripts.OnClick();eq(count('postItem'),1);eq(M.pending.state,'serverReview')
        reviewName('Named Armor');eq(row.link,blank);eq(count('confirmPostItem'),0);M:ClearTrade()
    end,function()M.ValidatePost,AH.PostItem=validate,post end)
end)

test('auction cancellation preparation recovers missing names and preserves exact auction identity',function()
    reset('My Auctions');local own,can=M.OwnedAuction,AH.CanCancelAuction
    local row={auctionID=11,key=T.key(101),link=blank,name='',quantity=2,total=1000}
    M.OwnedAuction=function()return {auctionID=11,itemKey=T.key(101),quantity=2,buyoutAmount=1000,status=0}end
    AH.CanCancelAuction=function()return true end
    restore(function()
        M:PrepareCancel(row);reviewName('Named Armor');eq(M.pending.row,row)
        eq(M.pending.row.total,1000);eq(row.link,blank);eq(count('cancelAuction'),0);M:ClearTrade()
    end,function()M.OwnedAuction,AH.CanCancelAuction=own,can end)
end)

test('ledger labels use item data when saved transaction names are absent or empty',function()
    reset('Ledger')
    for _,name in ipairs({'','[]'})do
        local row={entry={kind='Purchase',key=T.key(101),link=blank,name=name}}
        eq(T.plain(A.LedgerLabel(row)),'Purchase: Named Armor')
    end
    eq(T.plain(A.LedgerLabel({entry={kind='Sale',key=T.key(101),link=blank}})),'Sale: Named Armor')
    eq(A.ItemLabel({name='Service only'}),'Service only');eq(A.ItemLabel({name=''},''),'Loading item name...')
    eq(#T.calls(),0)
end)

test('dropdown layers follow raised windows and reused menus remain above their click blocker',function()
    reset();local f=A.suite;local level,strata=f:GetFrameLevel(),f:GetFrameStrata()
    restore(function()
        for _,base in ipairs({650,950})do
            f:SetFrameLevel(base);f:SetFrameStrata('DIALOG')
            A.ToggleActionMenu(f,f.moreTabs,{{text='Test option',action=function()end}},'CrossAuditMenu')
            local menu=A.actionMenu;eq(menu:GetFrameStrata(),'FULLSCREEN_DIALOG')
            check(menu:GetFrameLevel()>base);check(menu.dismiss:GetFrameLevel()>menu:GetFrameLevel())
            check(menu.panel:GetFrameLevel()>menu.dismiss:GetFrameLevel());check(menu.rows[1]:GetFrameLevel()>menu.panel:GetFrameLevel())
            menu.dismiss.scripts.OnClick();check(not A.actionMenu and not menu:IsShown())
        end
    end,function()A.CloseActionMenu();f:SetFrameLevel(level);f:SetFrameStrata(strata)end)
    eq(#T.calls(),0)
end)

test('inline transaction status closes dropdowns and cancellation removes every modal blocker',function()
    reset();local f=A.suite
    A.ToggleActionMenu(f,f.moreTabs,{{text='Test option',action=function()end}},'CrossAuditMenu')
    local menu=A.actionMenu
    M.pending={kind='item',state='review',at=GetTime()};M:Review('Review fixture')
    check(not menu:IsShown() and not A.actionMenu);check(not f.reviewShade:IsShown())
    f.review.cancel.scripts.OnClick();check(not M.pending and not f.review:IsShown() and not f.reviewShade:IsShown())
    eq(#T.calls(),0)
end)

test('blocked market actions and client errors reach the embedded profession status line',function()
    reset();A.OpenProfessions('Craft -> DE');local v=A.professionPanel
    A.ahOpen=false;check(not M:Ready());check(v.status:GetText():find('Open the auction house',1,true))
    A.ahOpen=true;M.pending={kind='commodity',state='quote',at=GetTime(),key=T.key(101)}
    T.event('UI_ERROR_MESSAGE',1,ERR_AUCTION_DATABASE_ERROR)
    check(v.status:GetText():find('Test auction failure',1,true));check(not M.pending)
    eq(count('startPurchase'),0);eq(count('confirmPurchase'),0)
end)

test('standalone profession errors remain visible while the auction suite is hidden',function()
    reset();A.suite:Hide();A.ahOpen=false;A.OpenProfessions('Craft -> DE')
    check(A.FrameVisible(A.professionHost));check(not M:Ready())
    check(A.professionPanel.status:GetText():find('Open the auction house',1,true));eq(#T.calls(),0)
end)
