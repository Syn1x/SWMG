local T=...
local A,M,AH,test,eq,check=T.A,T.M,C_AuctionHouse,T.test,T.eq,T.check
local actions={'StartCommoditiesPurchase','ConfirmCommoditiesPurchase','PlaceBid','PostItem','PostCommodity','ConfirmPostItem','ConfirmPostCommodity','CancelAuction'}
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history};A.Mailbox.job=nil
    M.lastTradeCall=nil;M.ownTrade=false;A.OpenSuite('Shopping')
end
local function pack(...)return {n=select('#',...),...}end
-- Model a restricted native boundary. The outer test harness can still catch
-- assertions, but addon-origin pcall/xpcall frames cannot submit transactions.
local function nativeBoundary(body,implementations)
    local saved,counts,args={},{},{}
    local protected,depth=pcall,0;local extended=xpcall
    pcall=function(...)
        depth=depth+1;local result=pack(protected(...));depth=depth-1;return unpack(result,1,result.n)
    end
    xpcall=function(...)
        depth=depth+1;local result=pack(extended(...));depth=depth-1;return unpack(result,1,result.n)
    end
    for _,name in ipairs(actions)do
        local action=name;saved[action]=AH[action]
        AH[action]=function(...)
            check(depth==0,action..' submitted inside pcall/xpcall')
            counts[action]=(counts[action] or 0)+1;args[action]=pack(...)
            return (implementations and implementations[action] or saved[action])(...)
        end
    end
    local ok,err=protected(body,counts,args)
    pcall,xpcall=protected,extended
    for _,name in ipairs(actions)do AH[name]=saved[name]end
    check(ok,err)
end
local function commodity()
    local result=T.marketSearch(10940,true,{{unitPrice=100,quantity=20}})
    M:Buy(result.rows[1],5,100)
end
local function item()
    local result=T.marketSearch(101,false,{T.itemOffer(901,1000,1)})
    M:Buy(result.rows[1],1,0)
end
local function post(commodity)
    local id=commodity and 10940 or 101;T.setupItem(id,commodity and 1 or 2,commodity and 7 or 4,10)
    T.bag({itemID=id,hyperlink='item:'..id});M:ReadBags()
    M:PreparePost(M.bags[1],commodity and 5 or 1,1000,1)
end
local function cancel(body)
    local keys={'GetNumOwnedAuctions','GetOwnedAuctionInfo','CanCancelAuction','GetCancelCost'}
    local old={};for _,name in ipairs(keys)do old[name]=AH[name]end
    local row={auctionID=902,key=T.key(101),quantity=1,total=1000,name='Armor'}
    AH.GetNumOwnedAuctions=function()return 1 end
    AH.GetOwnedAuctionInfo=function()return {auctionID=902,itemKey=row.key,quantity=1,buyoutAmount=1000,status=0}end
    AH.CanCancelAuction=function()return true end;AH.GetCancelCost=function()return 50 end
    local ok,err=pcall(function()M:PrepareCancel(row);body(row)end)
    for _,name in ipairs(keys)do AH[name]=old[name]end
    check(ok,err)
end
local function confirm()A.suite.review.confirm.scripts.OnClick()end

test('posting and cancellation stay inline through every native submission',function()
    reset()
    local implementations={}
    for _,name in ipairs(actions)do
        if name~='StartCommoditiesPurchase' then
            local action=name
            implementations[action]=function()
                local f=A.suite
                if action=='PlaceBid' or action=='ConfirmCommoditiesPurchase' then
                    check(not f.review:IsShown(),'Purchase opened an unwanted dialog')
                else
                    check(not f.review:IsShown() and not f.reviewShade:IsShown(),action..' opened an unwanted dialog')
                end
                return action=='PostItem' or action=='PostCommodity'
            end
        end
    end
    cancel(function()
        nativeBoundary(function(counts)
            confirm();eq(counts.CancelAuction,1);check(not A.suite.review:IsShown());M:ClearTrade()
            commodity();T.event('COMMODITY_PRICE_UPDATED',100,500);confirm();eq(counts.ConfirmCommoditiesPurchase,1);M:ClearTrade()
            item();confirm();eq(counts.PlaceBid,1);M:ClearTrade()
            for _,isCommodity in ipairs({false,true})do
                post(isCommodity);confirm();eq(M.pending.state,'serverReview');confirm()
                local name=isCommodity and 'PostCommodity' or 'PostItem'
                eq(counts[name],1);eq(counts['Confirm'..name],1);M:ClearTrade()
            end
            eq(#A.FeatureState().ledger,0)
        end,implementations)
    end)
end)

test('all eight native auction submissions stay outside addon protected-call wrappers',function()
    reset()
    -- The fixture's cancellation setup protects its own cleanup, outside
    -- nativeBoundary. Only calls made by addon code enter the depth counter.
    cancel(function()
        nativeBoundary(function(counts,args)
            confirm();eq(counts.CancelAuction,1,M.status);eq(args.CancelAuction[1],902);M:ClearTrade()
            commodity();eq(counts.StartCommoditiesPurchase,1);eq(args.StartCommoditiesPurchase[3],100)
            T.event('COMMODITY_PRICE_UPDATED',100,500);confirm();eq(counts.ConfirmCommoditiesPurchase,1);M:ClearTrade()
            item();confirm();eq(counts.PlaceBid,1);eq(args.PlaceBid[2],1000);M:ClearTrade()
            for _,isCommodity in ipairs({false,true})do
                post(isCommodity);confirm();eq(M.pending.state,'serverReview');confirm()
                local name=isCommodity and 'PostCommodity' or 'PostItem'
                eq(counts[name],1);eq(counts['Confirm'..name],1);eq(args[name][3],isCommodity and 5 or 1)
                M:ClearTrade()
            end
            for _,name in ipairs({'PostItem','ConfirmPostItem'})do
                eq(args[name].n,5);eq(args[name][4],nil);eq(args[name][5],1000)
            end
            eq(args.PostCommodity.n,4);eq(args.PostCommodity[4],1000)
            eq(args.ConfirmPostCommodity.n,4);eq(args.ConfirmPostCommodity[4],1000)
            eq(#A.FeatureState().ledger,0)
        end,{PostItem=function()return true end,PostCommodity=function()return true end})
    end)
end)

test('native call return is only waiting and a matching receipt confirms the ledger once',function()
    reset();nativeBoundary(function(counts)
        commodity();eq(M.lastTradeCall.state,'Waiting for server');eq(#A.FeatureState().ledger,0)
        T.event('COMMODITY_PRICE_UPDATED',100,500);eq(M.lastTradeCall.state,'Waiting for server')
        for _=1,20 do A.RefreshSuite();T.tick(.1)end;eq(counts.ConfirmCommoditiesPurchase,1)
        confirm();eq(M.lastTradeCall.action,'ConfirmCommoditiesPurchase');eq(M.lastTradeCall.state,'Waiting for server')
        T.event('COMMODITY_PURCHASE_SUCCEEDED');eq(M.lastTradeCall.state,'Confirmed');eq(#A.FeatureState().ledger,1)
        T.event('COMMODITY_PURCHASE_SUCCEEDED');eq(#A.FeatureState().ledger,1);eq(counts.ConfirmCommoditiesPurchase,1)
    end)
end)

test('synchronous native quote confirmation and success retain the final receipt',function()
    reset();nativeBoundary(function()
        commodity();check(not M.pending);eq(M.lastTradeCall.state,'Confirmed');eq(#A.FeatureState().ledger,1)
    end,{StartCommoditiesPurchase=function()T.event('COMMODITY_PRICE_UPDATED',100,500)end,
        ConfirmCommoditiesPurchase=function()T.event('COMMODITY_PURCHASE_SUCCEEDED')end})
end)

test('blocked native postings and their second confirmations stop with visible feedback',function()
    for _,isCommodity in ipairs({false,true})do for _,second in ipairs({false,true})do
        reset();local action=(second and 'Confirm' or '')..(isCommodity and 'PostCommodity' or 'PostItem')
        local implementations={[action]=function()T.event('ADDON_ACTION_BLOCKED','SWMG','C_AuctionHouse.'..action..'()')end}
        if second then implementations[isCommodity and 'PostCommodity' or 'PostItem']=function()return true end end
        nativeBoundary(function()
            post(isCommodity);confirm();if second then confirm()end
            check(not M.pending);check(M.status:find('Posting not confirmed',1,true))
            eq(M.lastTradeCall.state,'Not confirmed');eq(#A.FeatureState().ledger,0)
        end,implementations)
    end end
end)

test('an unknown blocked action is attributed only during our own native submission',function()
    reset();nativeBoundary(function()
        commodity();check(not M.pending);check(M.status:find('WoW blocked StartCommoditiesPurchase',1,true))
        eq(M.lastTradeCall.state,'Not confirmed');eq(#A.FeatureState().ledger,0)
    end,{StartCommoditiesPurchase=function()T.event('ADDON_ACTION_FORBIDDEN','SWMG','UNKNOWN()')end})
    reset();commodity();local pending=M.pending
    T.event('ADDON_ACTION_BLOCKED','OtherAddon','StartCommoditiesPurchase()');eq(M.pending,pending)
    T.event('ADDON_ACTION_BLOCKED','SWMG','UNKNOWN()');eq(M.pending,pending)
    T.event('ADDON_ACTION_BLOCKED','SWMG','CastSpellByName()');eq(M.pending,pending)
    M:ClearTrade()
end)

test('missing native posting APIs release review state without pretending to submit',function()
    reset();post(false);local old=AH.PostItem;AH.PostItem=nil
    local ok,err=pcall(confirm);AH.PostItem=old;check(ok,err)
    check(not M.pending);check(M.status:find('Nothing submitted',1,true));eq(M.lastTradeCall.state,'Not confirmed')
    eq(#A.FeatureState().ledger,0)
end)

test('an interrupted direct call clears quote ownership and retains a late confirmed receipt',function()
    reset();local old=AH.PlaceBid
    AH.PlaceBid=function()error('A third-party hook interrupted return')end
    local ok=pcall(item);AH.PlaceBid=old;check(not ok);check(M.pending)
    T.tick(.1);eq(M.lastTradeCall.state,'Call interrupted');check(M.status:find('No confirmation received',1,true))
    check(not A.suite.review:IsShown() and not A.suite.reviewShade:IsShown())
    T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',901);eq(#A.FeatureState().ledger,1);eq(M.lastTradeCall.state,'Confirmed')
    reset();local start=AH.StartCommoditiesPurchase
    AH.StartCommoditiesPurchase=function()error('Quote call interrupted')end
    ok=pcall(commodity);AH.StartCommoditiesPurchase=start;check(not ok and M.ownTrade)
    T.tick(.1);check(not M.ownTrade);check(M.pending);T.tick(46);check(not M.pending)
    eq(#A.FeatureState().ledger,0);eq(M.lastTradeCall.state,'Not confirmed')
end)

test('native transaction diagnostics keep only the latest attempt in session memory',function()
    reset();nativeBoundary(function()
        commodity();local first=M.lastTradeCall;T.event('COMMODITY_PRICE_UPDATED',100,500);confirm()
        check(M.lastTradeCall~=first);T.event('COMMODITY_PURCHASE_FAILED')
        local text=A.DiagnosticsText();check(text:find('ConfirmCommoditiesPurchase / Not confirmed',1,true))
        check(not A.db.lastTradeCall);eq(#A.FeatureState().ledger,0)
    end)
end)
