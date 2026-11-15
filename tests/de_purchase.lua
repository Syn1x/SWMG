local T=...
local A,M,test,eq,check=T.A,T.M,T.test,T.eq,T.check
local function setup()
    T.reset();T.setupItem(101,2,4,10);T.setupItem(10940,1,7,1);T.setupItem(10938,1,7,1)
    M.history={};A.db.history={[M.scope]=M.history};T.archivePrice(1000)
    A.OpenSuite("Disenchant")
    for _=1,100 do A.BackgroundTick() end
    A.ShowDetails(A.rows[1])
    return A.rows[1]
end
local function offers(rows) T.scan.listings(101,rows,false,true) end
local function settle()
    T.tick();T.event("ITEM_SEARCH_RESULTS_UPDATED",T.key(101))
end
local function noBuy()
    for _,call in ipairs(T.calls()) do check(call.name~="buyItem" and call.name~="confirmPurchase") end
end
test("DE checks one variant then buys on its page without a confirmation dialog",function()
    setup();offers({T.itemOffer(1,1000,1)})
    check(A.window.reviewBuy.enabled);eq(#T.calls(),0)
    A.window.reviewBuy.scripts.OnClick();check(M:Busy());check(not M.pending);noBuy()
    settle();eq(A.suite.tab,"Disenchant");eq(#T.calls(),1);eq(T.calls()[1].name,"search")
    check(not M.pending);eq(A.dePurchase.row.total,1000);check(not A.suite.review:IsShown())
    check(T.plain(M.status):find("profit: 10s 52c",1,true));noBuy();eq(A.window.reviewBuy:GetText(),'Buy now')
    A.window.reviewBuy.scripts.OnClick();check(M.pending.dePurchase);eq(M.pending.state,'waiting')
    eq(T.calls()[#T.calls()].name,"buyItem");eq(T.calls()[#T.calls()].args[1],1)
    T.event("AUCTION_HOUSE_PURCHASE_COMPLETED",1);check(not M.pending);check(not A.selected)
    check(not A.window.reviewBuy.enabled);check(A.window.status:GetText():find("mailbox",1,true))
end)

test('DE direct buy keeps its clicked button intact and rechecks edited profit filters',function()
    local row=setup();offers({T.itemOffer(1,1000,1)});A.ReviewDEPurchase(row);settle()
    A.db.settings.minProfit=99999;A.ReviewDEPurchase(row);check(not A.dePurchase);noBuy()
    row=setup();offers({T.itemOffer(1,1000,1)});A.ReviewDEPurchase(row);settle()
    local old=C_AuctionHouse.PlaceBid;local sent=0
    C_AuctionHouse.PlaceBid=function(...)
        check(A.window.reviewBuy.enabled);eq(A.window.reviewBuy:GetText(),'Buy now')
        check(not A.suite.review:IsShown());sent=sent+1;return old(...)
    end
    local ok,err=pcall(A.window.reviewBuy.scripts.OnClick);C_AuctionHouse.PlaceBid=old;check(ok,err)
    eq(sent,1);check(M.pending);check(not A.dePurchase);eq(M.pending.state,'waiting')
end)

test('compact DE details preserve a checked buyout and display invalid profit input without queries',function()
    local row=setup();offers({T.itemOffer(1,1000,1)});A.ReviewDEPurchase(row);settle()
    local prepared=A.dePurchase;local requests=#T.calls();local f=A.window
    f.deDetailsExpanded=false;A.ShowDetails(row);A.Refresh()
    check(not f.breakdown:IsShown());check(f.reviewBuy.enabled)
    f.rows[1].scripts.OnClick(f.rows[1]);check(f.breakdown:IsShown());check(f.breakdown.rows[1]:IsShown())
    eq(A.dePurchase,prepared);eq(f.statusExpanded,true);eq(f.itemPane.details:GetText(),'Hide materials')
    f.itemPane.details.scripts.OnClick();check(not f.breakdown:IsShown());eq(f.itemPane.details:GetText(),'DE materials')
    A.ShowDetails(row);A.Refresh();check(not f.breakdown:IsShown()) -- passive updates retain the collapsed view
    for _=1,3 do
        f.itemPane.details.scripts.OnClick();check(f.breakdown:IsShown());check(f.status:IsShown())
        f.itemPane.details.scripts.OnClick();check(not f.breakdown:IsShown());check(f.status:IsShown())
    end
    eq(A.dePurchase,prepared);eq(A.selected,row);eq(#T.calls(),requests)
    f.profitInputs[2]:SetText('100');check(not A.ApplySettings())
    check(f.status:IsShown());check(f.status:GetText():find('whole amounts',1,true))
    f.profitInputs[2]:SetText('0');A.ApplySettings();check(not f.filterError);eq(#T.calls(),requests)
end)

test('a changed DE auction invalidates its prepared price and the next click only checks again',function()
    local row=setup();offers({T.itemOffer(1,1000,1)});A.ReviewDEPurchase(row);settle()
    offers({T.itemOffer(1,1001,1)});A.ReviewDEPurchase(row);check(not A.dePurchase);check(not M.pending);noBuy()
    A.ReviewDEPurchase(row);check(M:Busy());settle();eq(A.dePurchase.row.total,1001);noBuy()
    row.quantity=2;check(not A.PreparedDEPurchase(row))
end)
test('DE checked buyout resolves an empty auction hyperlink label inline',function()
    setup()
    local offer=T.itemOffer(1,1000,1);offer.itemLink='|cff1eff00|Hitem:101|h[]|h|r'
    offers({offer});A.window.reviewBuy.scripts.OnClick();settle()
    check(T.plain(M.status):find('Buy 1 x Armor',1,true),M.status)
    check(not M.status:find('|h[]|h',1,true));noBuy();M:ClearTrade()
end)
test("saved DE possibilities choose the cheapest matching available whole auction",function()
    local row=setup();row.snapshotOnly,row.savedEstimate,row.auctionID=true,true,nil
    offers({T.itemOffer(10,100,1,true),T.itemOffer(11,200,2),T.itemOffer(12,0,1),T.itemOffer(13,900,1),T.itemOffer(14,1100,1)})
    A.ReviewDEPurchase(row);settle();eq(A.dePurchase.row.auctionID,13);eq(A.dePurchase.row.total,900);eq(A.dePurchase.row.quantity,1);noBuy()
end)
test("an exact DE auction is never silently replaced by another listing or stack",function()
    local row=setup();offers({T.itemOffer(99,500,1)})
    A.ReviewDEPurchase(row);settle();check(not M.pending);check(A.window.status:GetText():find("no longer available",1,true));noBuy()
    offers({T.itemOffer(1,500,2)});A.ReviewDEPurchase(row);settle();check(not M.pending);noBuy()
end)
test("DE live price changes must still satisfy profit return and cost filters",function()
    local row=setup();A.db.settings.minProfit=1000;offers({T.itemOffer(1,1500,1)})
    A.ReviewDEPurchase(row);settle();check(not M.pending);check(A.window.status:GetText():find("filters",1,true));noBuy()
    A.db.settings.minProfit=0;A.db.settings.maxBuyout=800
    A.ReviewDEPurchase(row);settle();check(not M.pending);noBuy()
    A.db.settings.maxBuyout=0;A.db.settings.minROI=200
    A.ReviewDEPurchase(row);settle();check(not M.pending);noBuy()
end)
test("DE review rejects missing material prices and exceeded buying budgets",function()
    local row=setup();offers({T.itemOffer(1,1000,1)});A.prices[10940]=nil
    A.ReviewDEPurchase(row);settle();check(not M.pending);check(A.window.status:GetText():find("value is unavailable",1,true));noBuy()
    row=setup();offers({T.itemOffer(1,1000,1)});A.options.budget=500
    A.ReviewDEPurchase(row);settle();check(not M.pending);check(A.window.status:GetText():find("budget",1,true));noBuy()
end)
test("DE direct purchase rechecks changed auctions and only refreshes expired prices",function()
    local row=setup();offers({T.itemOffer(1,1000,1)})
    A.ReviewDEPurchase(row);settle();offers({T.itemOffer(1,1001,1)});A.ReviewDEPurchase(row);check(not M.pending);noBuy()
    row=setup();offers({T.itemOffer(1,1000,1)});A.ReviewDEPurchase(row);settle()
    T.advance(31);A.ReviewDEPurchase(row);check(not M.pending);check(M:Busy());settle();noBuy()
end)
test("leaving DE or stopping its live check cannot open a late purchase review",function()
    local row=setup();offers({T.itemOffer(1,1000,1)})
    A.ReviewDEPurchase(row);A.OpenSuite("Materials");settle();check(not M.pending);noBuy()
    row=setup();offers({T.itemOffer(1,1000,1)})
    A.ReviewDEPurchase(row);M:Stop("Stopped");settle();check(not M.pending);noBuy()
end)
test("DE purchase controls require a selection and an available auction house",function()
    setup();A.ClearSelection();check(not A.window.reviewBuy.enabled);check(not A.window.openListings.enabled)
    A.ShowDetails(A.rows[1]);check(A.window.reviewBuy.enabled)
    A.ahOpen=false;A.Refresh();check(not A.window.reviewBuy.enabled)
    A.ReviewDEPurchase(A.selected);check(not M:Busy());check(A.window.status:GetText():find("Open the auction house",1,true));noBuy()
end)

test('DE purchase automatically refreshes its variant and removes the bought row without changing saved offers',function()
    local row=setup();local source=A.offers;local count=#source
    offers({T.itemOffer(1,1000,1)});A.ReviewDEPurchase(row);settle()
    A.ReviewDEPurchase(row);T.event('AUCTION_HOUSE_PURCHASE_COMPLETED',1)
    check(M:Busy());check(not A.selected);eq(#A.rows,0)
    offers({});settle();for _=1,100 do A.BackgroundTick()end
    eq(A.suite.tab,'Disenchant');eq(#A.rows,0);eq(A.offers,source);eq(#source,count)
    check(not M.pending and not M:Busy())
    check(A.window.status:GetText():find('Listings updated',1,true))
    local searches,buys=0,0;for _,c in ipairs(T.calls())do
        if c.name=='search'then searches=searches+1 elseif c.name=='buyItem'then buys=buys+1 end
    end
    eq(searches,2);eq(buys,1)
end)
