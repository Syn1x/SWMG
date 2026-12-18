local T = ...
local A, M, test, eq, check, near = T.A, T.M, T.test, T.eq, T.check, T.near
local originalCreate, originalParent, originalAH, originalLib = CreateFrame, UIParent, AuctionHouseFrame, LibStub
local function geometry(f, width, height)
    f.width, f.height, f.scale = width, height, 1
    f.SetJustifyH=function(self,value)self.justifyH=value end
    f.SetWordWrap=function(self,value)self.wrap=value end
    f.SetMaxLines=function(self,value)self.maxLines=value end
    local createFontString=f.CreateFontString
    f.CreateFontString=function(self,...)return geometry(createFontString(self,...))end
    f.SetSize = function(self, w, h)
        local changed = self.width ~= w or self.height ~= h; self.width, self.height = w, h
        if changed and self.scripts.OnSizeChanged then self.scripts.OnSizeChanged(self, w, h) end
    end
    f.SetWidth = function(self, w) self.width = w end; f.SetHeight = function(self, h) self.height = h end
    f.SetAllPoints = function(self, parent) self.allPoints = parent or self.parent end
    f.GetWidth = function(self) return self.width or self.allPoints and self.allPoints:GetWidth() or 0 end
    f.GetHeight = function(self) return self.height or self.allPoints and self.allPoints:GetHeight() or 0 end
    f.SetScale = function(self, value) self.scale = value end; f.GetScale = function(self) return self.scale end
    f.GetEffectiveScale = function(self) return self.scale * (self.parent and self.parent:GetEffectiveScale() or 1) end
    f.GetCenter = function(self)
        if self.centerX then return self.centerX, self.centerY end
        if self.point and self.point[1] == 'CENTER' and self.point[3] == 'BOTTOMLEFT' then return self.point[4], self.point[5] end
        return UIParent:GetWidth() / 2, UIParent:GetHeight() / 2
    end
    f.SetResizeBounds = function(self, ...) self.bounds = {...} end
    f.StartSizing = function(self, edge) self.sizing = edge end
    f.StartMoving = function(self) self.moving = true end
    f.StopMovingOrSizing = function(self) self.sizing, self.moving = nil, nil end
    f.Raise = function(self) self.raised = true end
    return f
end
CreateFrame = function(...)
    local f = geometry(originalCreate(...))
    return f
end
local function reset(library)
    T.reset(); M.history = {}; A.db.history = {[M.scope] = M.history}; A.db.windows = {}
    A.suiteDetached, A.movingSuite, A.activatingSuite, A.layingOutSuite = false, nil, nil, nil
    A.suite, A.suiteHost, A.auctionFloat, A.dockProxy, A.auctionButton, A.window, A.priceWindow = nil, nil, nil, nil, nil, nil, nil
    A.professionHost, A.professionPanel, A.sectionGlow, A.tabLibrary, A.auctionTabHost = nil, nil, nil, nil, nil
    A.skin, A.skinRegistered = nil, nil; A.Profession.status = nil
    UIParent = geometry(T.widget(), 1920, 1080)
    AuctionHouseFrame = geometry(T.widget(), 1200, 800)
    AuctionHouseFrame.Tabs = {geometry(T.widget(), 90, 28), geometry(T.widget(), 90, 28), geometry(T.widget(), 90, 28)}
    AuctionHouseFrame.SetDisplayMode = function(self, mode) self.displayMode = mode end
    AuctionHouseFrame.SetTitle = function(self, title) self.title = title end
    LibStub = nil
    if library then
        local lib = {}
        function lib:CreateTab(_, proxy)
            self.frame, self.button = proxy, T.widget()
            hooksecurefunc(AuctionHouseFrame, 'SetDisplayMode', function(_, mode) if mode and #mode > 0 then proxy:Hide() end end)
        end
        function lib:GetButton() return self.button end
        function lib:SetSelected()
            self.selections = (self.selections or 0) + 1
            AuctionHouseFrame:SetDisplayMode({}); self.frame:Hide(); self.frame:Show()
        end
        LibStub = {GetLibrary = function() return lib end}
    end
    T.bag(nil)
end
local function open(tab)
    A.OpenSuite(tab or 'Scan')
    -- Model the resolved dual-anchor AH body dimensions, which the basic
    -- harness intentionally does not compute.
    A.suiteHost:SetSize(1196, 743); A.LayoutSuite()
end
local function fits(host, canvas)
    local scale = canvas:GetScale()
    check(1080 * scale <= host:GetWidth() - 16 + .0001)
    check(660 * scale <= host:GetHeight() - 56 + .0001)
    near(canvas:GetEffectiveScale(), UIParent:GetEffectiveScale() * scale)
end
-- Drive the same global event as the client. Mouse focus can list a hover-only
-- region before the button which actually receives the press.
local function withMouse(run)
    local modern,legacy,keyboard=GetMouseFoci,GetMouseFocus,GetCurrentKeyBoardFocus
    local target,edit
    local function click(frame,field,oldAPI,overlay)
        target,edit=frame,field
        GetCurrentKeyBoardFocus=function()return edit end
        GetMouseFoci=nil
        if oldAPI then GetMouseFocus=function()return target end
        else GetMouseFoci=function()return overlay and {overlay,target} or {target}end end
        T.event('GLOBAL_MOUSE_DOWN','LeftButton')
    end
    local ok,why=xpcall(function()run(click)end,debug.traceback)
    GetMouseFoci,GetMouseFocus,GetCurrentKeyBoardFocus=modern,legacy,keyboard
    check(ok,why)
end
test('a single outside click releases a popped-out Selling field and leaves other windows usable',function()
    reset();open('Selling');A.SetSuiteDetached(true)
    local f,host=A.suite,A.auctionFloat
    local bag=CreateFrame('Frame',nil,UIParent)
    local slot=CreateFrame('Button',nil,bag)
    local overlay=CreateFrame('Frame',nil,host);overlay.IsMouseClickEnabled=function()return false end
    local blurred=0;f.sellQty.ClearFocus=function()blurred=blurred+1 end
    f.sellQty:SetText('7')
    local calls=#T.calls()
    withMouse(function(click)
        click(f.sellQty,f.sellQty);eq(blurred,0)
        f.sellOptions.scripts.OnClick();local menu=A.actionMenu
        eq(menu.dismiss.allPoints,menu)
        click(menu.rows[1],f.sellQty);eq(A.actionMenu,menu);eq(blurred,0)
        local revision=A.uiRevision
        click(slot,f.sellQty,false,overlay)
        eq(blurred,1);eq(A.uiRevision,revision);check(not A.actionMenu)
        eq(host:GetFrameStrata(),'LOW');eq(f:GetFrameStrata(),'LOW');eq(f.help:GetFrameStrata(),'LOW')
        eq(f.review:GetFrameStrata(),'LOW');eq(bag:GetFrameStrata(),'MEDIUM')
        check(host:IsShown() and f:IsShown());eq(f.sellQty:GetText(),'7');eq(f.tab,'Selling')
        A.LayoutSuite();eq(host:GetFrameStrata(),'LOW')
        local chat=CreateFrame('EditBox',nil,UIParent);chat.ClearFocus=function()error('Cleared native chat focus')end
        click(f.sellOptions,chat);eq(host:GetFrameStrata(),'HIGH');eq(f.review:GetFrameStrata(),'HIGH')
        eq(f.settingsButton:GetFrameStrata(),'HIGH')
    end)
    eq(#T.calls(),calls)
end)
test('docked SWMG releases its input without changing the native owner or submitting a warning',function()
    reset();open('Selling');local f=A.suite
    local external=CreateFrame('Frame',nil,UIParent);external.IsForbidden=function()return true end
    external.GetParent=function()error('Inspected forbidden parent')end
    local cleared=0;f.sellQty.ClearFocus=function()cleared=cleared+1 end
    local pending={kind='post',state='priceGapWarning'}
    M.pending=pending;f.reviewShade:Show();f.review:Show()
    local old,calls=AuctionHouseFrame:GetFrameStrata(),#T.calls()
    withMouse(function(click)
        click(external,f.sellQty,true)
        eq(cleared,1);check(f.reviewShade:IsShown() and f.review:IsShown());eq(M.pending,pending)
        eq(AuctionHouseFrame:GetFrameStrata(),old);eq(f:GetFrameStrata(),old)
    end)
    M.pending=nil;A.HideReview();eq(#T.calls(),calls)
end)
test('standalone profession window yields focus and can be brought back with one click',function()
    reset();A.ahOpen=false;A.OpenProfessions('Recipes')
    local v,host=A.professionPanel,A.professionHost
    local calls=#T.calls()
    withMouse(function(click)
        click(UIParent);eq(host:GetFrameStrata(),'LOW');eq(v:GetFrameStrata(),'LOW')
        click(v.options);eq(host:GetFrameStrata(),'HIGH');eq(v:GetFrameStrata(),'HIGH');check(host:IsShown())
        click(nil);eq(host:GetFrameStrata(),'LOW')
        A.OpenProfessions('Recipes');eq(host:GetFrameStrata(),'HIGH')
    end)
    eq(#T.calls(),calls)
end)

test('pop out and dock preserve the selected view and input fields without new AH queries', function()
    reset(); open('Selling'); local f = A.suite
    f.sellQty:SetText('17'); f.sellPrice:SetCopper(12345); local calls = #T.calls()
    check(A.SetSuiteDetached(true)); eq(A.suite, f); eq(f:GetParent(), A.auctionFloat.body); eq(f.tab, 'Selling')
    eq(f.sellQty:GetText(), '17'); eq(f.sellPrice:GetCopper(), 12345); check(A.auctionFloat:IsShown()); check(not A.suiteHost:IsShown()); fits(A.auctionFloat, f)
    check(A.SetSuiteDetached(false)); eq(f:GetParent(), A.suiteHost); check(A.suiteHost:IsShown()); check(not A.auctionFloat:IsShown())
    eq(f.sellQty:GetText(), '17'); eq(f.sellPrice:GetCopper(), 12345); eq(#T.calls(), calls)
end)
test('shared Auctionator tab owns a proxy so native tab selection never hides the popped out suite', function()
    reset(true); open('History'); local lib, f = A.tabLibrary, A.suite
    eq(lib.frame, A.dockProxy); check(lib.frame ~= f)
    A.SetSuiteDetached(true); A.NativeBuy(); lib.frame:Hide(); check(f:IsShown()); check(A.auctionFloat:IsShown())
    check(A.SetSuiteDetached(false)); check(f:IsShown()); check(A.suiteHost:IsShown()); eq(f.tab, 'History')
    A.NativeBuy(); check(not f:IsShown()); check(not A.suiteHost:IsShown())
end)
test('native item search brings Buy in front of detached Selling and fills the editable search box',function()
    reset(true);open('Selling');A.SetSuiteDetached(true)
    local box=T.widget();box.SetFocus=function(self)self.focused=true end
    AuctionHouseFrame.SearchBar={SearchBox=box}
    AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.ItemSell)
    A.FillAuctionSearch({key=T.key(10940),name='Strange Dust'})
    eq(AuctionHouseFrame.displayMode,AuctionHouseFrameDisplayMode.Buy)
    eq(box:GetText(),'Strange Dust');check(box.focused)
    check(A.auctionFloat:IsShown());eq(A.auctionFloat:GetFrameStrata(),'LOW');eq(A.suite.tab,'Selling')
end)
test('shared AH tabs keep their library anchors through opening, skin layout, pop-out and docking', function()
    for _,swmgFirst in ipairs({true,false}) do
        reset(true)
        local lib=LibStub:GetLibrary('LibAHTab-1-0')
        local native=AuctionHouseFrame.Tabs
        local root=CreateFrame('Frame',nil,AuctionHouseFrame)
        root:SetPoint('TOPLEFT',native[#native],'TOPRIGHT')
        local last=root
        local function append(tab)
            tab:SetPoint('TOPLEFT',last,last==root and 'TOPLEFT' or 'TOPRIGHT',3,0)
            last=tab
        end
        if not swmgFirst then append(CreateFrame('Button',nil,root)) end
        local before=last
        local create=lib.CreateTab
        function lib:CreateTab(...)
            create(self,...)
            self.button=geometry(self.button,70,32)
            append(self.button)
        end
        open('Home')
        local after=CreateFrame('Button',nil,root);append(after)
        local function checkRow()
            eq(root.point[2],native[#native])
            eq(lib.button.point[1],'TOPLEFT');eq(lib.button.point[2],before)
            eq(lib.button.point[4],3);eq(lib.button:GetHeight(),32)
            eq(after.point[2],lib.button);eq(#native,3)
        end
        checkRow()
        native[1]:SetPoint('BOTTOMLEFT',AuctionHouseFrame,'BOTTOMLEFT',20,-28)
        native[1]:SetHeight(36);AuctionHouseFrame:Hide();AuctionHouseFrame:Show();checkRow()
        check(A.SetSuiteDetached(true));A.auctionFloat:SetSize(1350,900);A.RelayoutWindows();checkRow()
        check(A.SetSuiteDetached(false));checkRow()
    end
end)
test('detaching and docking do not cancel an in-progress market query', function()
    reset(true); open('Shopping'); M:Browse('dust'); local job, requests = M.job, #T.calls(); check(job)
    check(A.SetSuiteDetached(true)); eq(M.job, job); check(A.SetSuiteDetached(false)); eq(M.job, job); eq(#T.calls(), requests)
    M:Stop('Test cleanup')
end)
test('transaction reviews block window movement and closing a sent trade keeps its confirmation tracking', function()
    reset(); open(); M.pending = {kind = 'item', state = 'review', at = GetTime()}
    check(not A.SetSuiteDetached(true)); check(M.pending); check(not A.suiteDetached)
    M.pending = nil; A.SetSuiteDetached(true); M.pending = {kind = 'item', state = 'waiting', at = GetTime()}
    check(not A.SetSuiteDetached(false)); A.auctionFloat.close.scripts.OnClick(); check(M.pending); check(not A.suite:IsShown())
    M.pending = nil
end)
test('closing the AH hides the pop-out and stops live work while allowing manual offline reopening', function()
    reset(); open('Shopping'); A.SetSuiteDetached(true); M:Browse('dust'); check(M.job)
    T.event('AUCTION_HOUSE_CLOSED'); check(not M.job); check(not A.suite:IsShown()); check(not A.auctionFloat:IsShown()); check(not A.auctionFloat.dock.enabled)
    local calls = #T.calls(); check(not A.SetSuiteDetached(false)); eq(#T.calls(), calls)
    A.auctionFloat.close.scripts.OnClick(); check(not A.suite:IsShown()); check(A.WindowState('auction').detached)
    A.auctionButton.scripts.OnClick(); check(A.suite:IsShown()); check(A.auctionFloat:IsShown()); eq(#T.calls(), calls)
end)
test('a saved popped-out preference can open offline and later attach an AH tab without reparenting the window', function()
    reset(); A.ahOpen = false; A.WindowState('auction').detached = true
    A.OpenSuite('Ledger'); check(A.suiteDetached); eq(A.suite.tab, 'Ledger'); eq(A.suite:GetParent(), A.auctionFloat.body)
    T.event('AUCTION_HOUSE_SHOW'); check(A.auctionButton); eq(A.suite:GetParent(), A.auctionFloat.body); check(A.auctionFloat:IsShown())
    A.auctionButton.scripts.OnClick(); eq(A.suite.tab, 'Ledger'); eq(#T.calls(), 0)
end)
test('the docked launcher opens Home again after leaving SWMG',function()
    for _,library in ipairs({false,true})do
        reset(library);T.event('AUCTION_HOUSE_SHOW');local calls=#T.calls()
        A.auctionButton.scripts.OnClick()
        local f=A.suite;eq(f.tab,'Home');check(f.panels.Home:IsShown())
        open('Selling')
        if library then A.dockProxy:Hide() else A.NativeBuy() end
        check(not f:IsShown());A.auctionButton.scripts.OnClick()
        eq(f.tab,'Home');check(f.panels.Home:IsShown());eq(#T.calls(),calls)
    end
end)

test('the offline slash command opens Home and explicit materials navigation still works',function()
    reset();open('Selling');A.SetSuiteDetached(true);T.event('AUCTION_HOUSE_CLOSED')
    local calls=#T.calls()
    SlashCmdList.FOREVERDISENCHANT('')
    eq(A.suite.tab,'Home');check(A.auctionFloat:IsShown() and A.suite.panels.Home:IsShown())
    SlashCmdList.FOREVERDISENCHANT('materials')
    eq(A.suite.tab,'Materials');eq(#T.calls(),calls)
end)

test('opening the AH reopens a closed pop-out on Home and preserves its size and selling draft',function()
    for _,library in ipairs({false,true})do
        reset(library);open('Selling');A.SetSuiteDetached(true)
        local f,host=A.suite,A.auctionFloat
        host:SetSize(1300,960);A.SaveWindowGeometry(host)
        f.sellQty:SetText('7');f.sellPrice:SetCopper(23456)
        T.event('AUCTION_HOUSE_CLOSED')
        check(not host:IsShown());check(not f:IsShown());local calls=#T.calls()
        T.event('AUCTION_HOUSE_SHOW')
        check(host:IsShown() and f:IsShown());eq(f:GetParent(),host.body);eq(f.tab,'Home');check(f.panels.Home:IsShown())
        eq(host:GetWidth(),1300);eq(host:GetHeight(),960)
        eq(f.sellQty:GetText(),'7');eq(f.sellPrice:GetCopper(),23456);eq(#T.calls(),calls)
    end
end)

test('saved pop-out preference opens the first AH visit without manually opening SWMG',function()
    reset();A.ahOpen=false
    local saved=A.WindowState('auction');saved.detached=true;saved.width=1300;saved.height=900
    local calls=#T.calls();T.event('AUCTION_HOUSE_SHOW')
    check(A.suiteDetached and A.auctionFloat:IsShown() and A.suite:IsShown())
    eq(A.suite:GetParent(),A.auctionFloat.body);eq(A.suite.tab,'Home')
    eq(A.auctionFloat:GetWidth(),1300);eq(A.auctionFloat:GetHeight(),900);eq(#T.calls(),calls)
end)

test('docked preference stays manual and closing a pop-out keeps it closed until the next AH visit',function()
    reset();T.event('AUCTION_HOUSE_SHOW')
    check(not A.suite:IsShown());check(not A.auctionFloat)
    open('History');A.SetSuiteDetached(true);local f,host=A.suite,A.auctionFloat
    host.close.scripts.OnClick();A.RefreshSuite();A.RelayoutWindows();T.tick()
    check(not host:IsShown());check(not f:IsShown())
    T.event('AUCTION_HOUSE_CLOSED');T.event('AUCTION_HOUSE_SHOW')
    check(host:IsShown() and f:IsShown());eq(f.tab,'Home')
    A.SetSuiteDetached(false);T.event('AUCTION_HOUSE_CLOSED');T.event('AUCTION_HOUSE_SHOW')
    check(not host:IsShown());check(not f:IsShown());check(not A.suiteDetached)
end)

test('AH auto-opening restores a hidden pop-out without resetting a pending trade',function()
    reset(true);open('Shopping');A.SetSuiteDetached(true)
    local f,host=A.suite,A.auctionFloat
    local pending={kind='item',state='waiting',at=GetTime()};M.pending=pending
    host.close.scripts.OnClick();local calls=#T.calls()
    T.event('AUCTION_HOUSE_SHOW')
    eq(M.pending,pending);eq(f.tab,'Shopping');check(host:IsShown() and f:IsShown())
    eq(#T.calls(),calls);M.pending=nil
end)

test('AH close hides a pop-out during a sent trade and preserves it through the next visit',function()
    reset(true);open('Shopping');A.SetSuiteDetached(true)
    local f,host=A.suite,A.auctionFloat
    local pending={kind='item',state='waiting',at=GetTime()};M.pending=pending
    host:SetSize(1200,920);f.buyQty:SetText('4');f.maximum:SetText('1.2345')
    local calls=#T.calls();T.event('AUCTION_HOUSE_CLOSED')
    check(not host:IsShown());check(not f:IsShown());eq(M.pending,pending)
    check(A.suiteDetached);check(A.WindowState('auction').detached)
    T.event('AUCTION_HOUSE_SHOW')
    check(host:IsShown() and f:IsShown());eq(M.pending,pending);eq(f.tab,'Shopping')
    eq(host:GetWidth(),1200);eq(host:GetHeight(),920)
    eq(f.buyQty:GetText(),'4');eq(f.maximum:GetText(),'1.2345');eq(#T.calls(),calls)
    M.pending=nil
end)

test('all auction pages charts and profession pages stay within the resized canvas at several sizes and UI scales', function()
    reset(); open(); A.SetSuiteDetached(true); local host, f = A.auctionFloat, A.suite
    local calls = #T.calls()
    for _, size in ipairs({{660, 430}, {1096, 716}, {1600, 980}, {900, 900}, {1400, 500}}) do
        for _, scale in ipairs({.7, .85, 1}) do
            A.options.uiScale = scale; host:SetSize(size[1], size[2]); A.LayoutSuite(); fits(host, f)
            for _, tab in ipairs({'Scan', 'Shopping', 'Selling', 'My Auctions', 'Disenchant', 'Materials', 'History', 'Deals', 'Crafting', 'Ledger', 'Settings', 'ProfitLoss', 'Workbench', 'Performance', 'Diagnostics'}) do
                A.OpenSuite(tab); fits(host, f)
                if tab=='Disenchant' then eq(A.window:GetParent(), f); near(A.window:GetEffectiveScale(), f:GetEffectiveScale()) end
            end
            A.ShowPriceHistory({key = T.key(101), name = 'Test item'}); fits(host, f); eq(f.itemView:GetParent(), f); A.HideItemHistory()
            A.OpenProfessions('Recipes'); fits(host, f); eq(A.professionPanel:GetScale(), 1); near(A.professionPanel:GetEffectiveScale(), f:GetEffectiveScale())
        end
    end
    eq(#T.calls(), calls)
end)
test('standalone professions resize and apply the UI scale once then return to the AH without an extra scale', function()
    reset(); A.ahOpen = false; A.options.uiScale = .8; A.OpenProfessions('Recipes')
    local v, host = A.professionPanel, A.professionHost
    host:SetSize(900, 600); fits(host, v); near(v:GetScale(), math.min(884 / 1080, 544 / 660) * .8)
    v.query:SetText('Potion'); v.queryText = 'Potion'
    A.ahOpen = true; A.OpenProfessions(); A.suiteHost:SetSize(1196, 743); A.LayoutSuite()
    eq(v:GetParent(), A.suite.panels.Profession); eq(v:GetScale(), 1); eq(v.query:GetText(), 'Potion')
    A.options.uiScale = .7; A.RelayoutWindows(); eq(v:GetParent(), A.suite.panels.Profession); eq(v:GetScale(), 1)
    near(v:GetEffectiveScale(), A.suite:GetEffectiveScale())
end)
test('resize and title drag save dimensions and normalized position and reset recovers the default layout', function()
    reset(); open(); A.SetSuiteDetached(true); local host = A.auctionFloat
    host.grip.scripts.OnMouseDown(host.grip, 'LeftButton'); eq(host.sizing, 'BOTTOMRIGHT'); check(host.faResizing)
    host:SetSize(1300, 800); host.centerX, host.centerY = 1200, 600
    host.grip.scripts.OnMouseUp(); local s = A.WindowState('auction'); eq(s.width, 1300); eq(s.height, 800); near(s.x, 1200 / 1920)
    check(not host.faResizing and not host.sizing)
    host.drag.scripts.OnDragStart(); check(host.moving); host.drag.scripts.OnDragStop(); check(not host.moving)
    host.centerX, host.centerY = nil, nil; host.reset.scripts.OnClick(); eq(s.width, 1096); eq(s.height, 716); eq(s.x, .5); eq(s.y, .5)
end)
test('corrupt saved geometry and changed display size cannot strand a window beyond the screen', function()
    reset(); local state = {width = math.huge, height = 0 / 0, x = -50, y = 99}
    local w, h, x, y = A.WindowGeometry(state, 1024, 768)
    check(w <= 1008 and h <= 752); check(x * 1024 - w / 2 >= 0); check(y * 768 + h / 2 <= 768)
    open(); A.SetSuiteDetached(true); local host = A.auctionFloat
    host:SetSize(1800, 1000); host.centerX, host.centerY = 960, 540; A.SaveWindowGeometry(host); host.centerX, host.centerY = nil, nil
    UIParent:SetSize(1024, 768); UIParent:SetScale(.75); T.event('DISPLAY_SIZE_CHANGED'); T.event('UI_SCALE_CHANGED')
    check(host:GetWidth() <= 1008 and host:GetHeight() <= 752); fits(host, A.suite)
    local cx, cy = host:GetCenter(); check(cx - host:GetWidth() / 2 >= 0); check(cy + host:GetHeight() / 2 <= 768)
end)
test('layout callbacks avoid recursive scale writes and a hidden floating host cannot reanchor docked content', function()
    reset(); open(); A.SetSuiteDetached(true); local f, host = A.suite, A.auctionFloat
    local writes, original = 0, f.SetScale
    f.SetScale = function(self, scale) writes = writes + 1; check(writes < 5); original(self, scale); A.LayoutSuite(); A.LayoutFloatingWindow(host) end
    host:SetSize(900, 600); eq(writes, 1); A.LayoutSuite(); eq(writes, 1)
    A.SetSuiteDetached(false); local parent, point, scale = f:GetParent(), f.faLayoutHost, f:GetScale()
    host:SetSize(700, 500); A.LayoutFloatingWindow(host); eq(f:GetParent(), parent); eq(f.faLayoutHost, point); eq(f:GetScale(), scale)
end)
test('popping out and docking an item chart preserves its selected item and history controls', function()
    reset(); open('History'); local row = {key = T.key(101), name = 'Selected item'}
    A.ShowPriceHistory(row); local chart = A.suite.itemView; local selected = chart.item; chart.seconds = 604800
    A.SetSuiteDetached(true); check(chart:IsShown()); eq(chart.item, selected); eq(chart.seconds, 604800)
    A.auctionButton.scripts.OnClick(); check(chart:IsShown()); eq(chart.item, selected)
    A.SetSuiteDetached(false); check(chart:IsShown()); eq(chart.item, selected); eq(chart.seconds, 604800)
end)
test('craft DE profession menu and level skill editor fit docked floating and resized layouts',function()
    reset();open('Crafting')
    for _,scale in ipairs({.7,.85,1})do
        A.options.uiScale=scale
        for _,detached in ipairs({false,true})do
            check(A.SetSuiteDetached(detached));A.OpenProfessions('Craft -> DE');local v=A.professionPanel
            A.LayoutSuite();check(v.professionFilter:IsShown());eq(v.query:GetWidth(),210)
            for _,size in ipairs({{900,620},{1300,800}})do
                if detached then A.auctionFloat:SetSize(size[1],size[2]);fits(A.auctionFloat,A.suite)end
                v.professionFilter.scripts.OnClick();check(A.actionMenu and A.actionMenu.anchor==v.professionFilter)
                A.CloseActionMenu()
                v.levelFilters.scripts.OnClick();check(v.craftDEFilters:IsShown());v.craftDEFilters.cancel.scripts.OnClick()
                A.OpenProfessions('Recipes');eq(v.query:GetWidth(),345);check(not v.professionFilter:IsShown());A.OpenProfessions('Craft -> DE')
            end
        end
    end
    eq(#T.calls(),0)
end)

local originalRecipes=A.BuiltinRecipes
local function recipeViewport(firstAid)
    reset();A.options.uiScale=1;A.options.conservative=false
    local profession=firstAid and 'First Aid' or 'Tailoring'
    A.BuiltinRecipes={[profession]={}}
    for _,id in ipairs({201,10940,10938})do T.setupItem(id,1,7,1);M:Remember(T.key(id),'Material '..id,100,1000)end
    for i=1,40 do
        local id=69000+i
        T.setupItem(id,firstAid and 1 or 2,firstAid and 7 or 4,10)
        T.scan.item(id).requiredLevel=1;T.scan.item(id).vendor=500
        M:Remember(T.key(id),'Resize craft '..i,1000+i,100)
        A.BuiltinRecipes[profession][i]={s=89000+i,i=id,n='Resize craft '..i,c=1,q=firstAid and 1 or 2,req=1,r={{201,1}}}
    end
    A.FeatureState().filters.craftProfitOnly=false;A.FeatureState().filters.craftAccess='All recipes'
    A.Profession:Changed();open('Crafting');A.SetSuiteDetached(true)
    A.auctionFloat:SetSize(1096,716)
    if firstAid then A.OpenProfessions('First Aid')end
    for _=1,300 do A.BackgroundTick()end
    if firstAid then A.RefreshProfessions()else A.RefreshSuite()end
    return A.suite,A.auctionFloat,A.professionPanel
end
local function shownRows(rows)
    local count=0;for _,row in ipairs(rows)do if row:IsShown()then count=count+1 end end;return count
end

test('crafting uses the unused footer for recipes with only a compact summary below navigation',function()
    local f,host=recipeViewport();host:SetSize(1096,912)
    local height=f.faCanvasHeight;local footer=height-81
    eq(f.visibleRows,math.floor((footer-209)/28));eq(shownRows(f.rows),f.visibleRows)
    eq(f.previousPage.point[3],-footer);eq(f.craftSummary.point[3],49-height)
    local gap=footer-(199+f.visibleRows*28)
    check(gap>=10 and gap<38);check(height+f.craftSummary.point[3]<=49)
    check(f.craftSummary:GetHeight()<=49)
end)

test('taller crafting windows show additional real recipe rows at normal text size',function()
    local f,host=recipeViewport()
    eq(#f.data,40);eq(shownRows(f.rows),13)
    local cache=A.craftCache;local requests=#T.calls()
    host:SetSize(1400,1000)
    eq(f:GetScale(),1);check(f.visibleRows>8);eq(shownRows(f.rows),f.visibleRows)
    check(f.faCanvasHeight*f:GetScale()<=host.body:GetHeight()+.001)
    local row=f.rows[12];check(row:IsShown());row.scripts.OnClick(row)
    eq(f.selected,row.data);eq(f.selected.recipe.id,row.data.recipe.id)
    eq(A.craftCache,cache);eq(#T.calls(),requests)
end)

test('expanded crafting paging and wheel scrolling reach the last recipe and hide spare controls',function()
    local f,host=recipeViewport();host:SetSize(1096,1000)
    local size=f.visibleRows;check(size>8)
    f.nextPage.scripts.OnClick();eq(f.offset,math.min(size,#f.data-size))
    f.tablePanel.scripts.OnMouseWheel(f.tablePanel,-100)
    eq(f.offset,#f.data-size);eq(f.rows[size].data,f.data[#f.data])
    check(not f.nextPage.enabled);check(f.count:GetText():find('40 of 40',1,true))
    local pool=#f.rows
    host:SetSize(1096,716)
    eq(f.visibleRows,13);eq(shownRows(f.rows),13);eq(#f.rows,pool)
    for i=14,#f.rows do check(not f.rows[i]:IsShown());check(f.rows[i].data==nil)end
    f.tablePanel.scripts.OnMouseWheel(f.tablePanel,-100);eq(f.rows[13].data,f.data[40])
end)

test('craft material headings and single-line prices fit the panel across scales and font sizes',function()
    local f,host=recipeViewport();f.rows[1].scripts.OnClick(f.rows[1])
    local v=f.craftMaterials;local old=A.options.fontSize
    local before=#T.calls()
    for _,size in ipairs({9,13,18})do
        A.options.fontSize=size;A.ApplyFontSize()
        host:SetSize(size==18 and 1400 or 900,size==18 and 1000 or 620)
        A.RefreshSuite()
        eq(v.headings.average:GetText(),'Avg/unit')
        eq(v.headings.average.justifyH,'CENTER');eq(v.headings.cost.justifyH,'RIGHT')
        for _,row in ipairs(v.rows)do
            eq(row.average.justifyH,'CENTER');eq(row.cost.justifyH,'RIGHT')
            local x=0
            for _,key in ipairs({'name','have','buy','limit','average','cost'})do
                local cell,h=row[key],v.headings[key]
                check(cell.point[2]>=x,key..' overlaps previous column')
                x=cell.point[2]+cell:GetWidth()
                check(x<=row:GetWidth())
                if key~='name' then eq(cell.point[2],h.point[2]);eq(cell:GetWidth(),h:GetWidth()) end
                if key~='limit' then eq(cell.wrap,false);eq(cell.maxLines,1) end
            end
        end
    end
    A.options.fontSize=old;A.ApplyFontSize()
    eq(#T.calls(),before)
end)

test('resizing and docking preserve selected craft drafts and transaction state',function()
    local f,host=recipeViewport();f.rows[2].scripts.OnClick(f.rows[2]);f.craftCount:SetText('7')
    local selected=f.selected;local requests=#T.calls();local pending={state='waiting',kind='commodity'}
    M.pending=pending
    host:SetSize(1300,960);eq(M.pending,pending);eq(f.selected,selected);eq(f.craftCount:GetText(),'7')
    host:SetSize(780,540);eq(M.pending,pending);eq(f.selected,selected);eq(f.craftCount:GetText(),'7')
    M.pending=nil;check(A.SetSuiteDetached(false));eq(f.visibleRows,13);eq(f.faCanvasHeight,660)
    eq(f.selected,selected);eq(f.craftCount:GetText(),'7');eq(#T.calls(),requests)
end)

test('craft minimum controls and summary move below expanded rows without reallocating on repeat resizes',function()
    local f,host=recipeViewport();host:SetSize(1096,1000)
    local pool=#f.rows;local first=f.rows[1];local last=f.rows[pool];local cache=A.craftCache;local requests=#T.calls()
    local extra=f.faCanvasHeight-660
    eq(f.previousPage.point[3],-579-extra);eq(f.craftSummary.point[3],-611-extra)
    eq(f.craftAdvanced.point[5],-543-extra);check(199+f.visibleRows*28<579+extra)
    for _=1,10 do host:SetSize(1096,716);host:SetSize(1096,1000)end
    eq(#f.rows,pool);eq(f.rows[1],first);eq(f.rows[pool],last);eq(A.craftCache,cache);eq(#T.calls(),requests)
end)

test('crafting reserves a compact editor only while minimum profit is open without losing drafts',function()
    local f,host=recipeViewport();host:SetSize(1096,912)
    f.rows[2].scripts.OnClick(f.rows[2]);local selected=f.selected
    f.craftCount:SetText('7');f.craftProfitInputs[2]:SetText('23')
    local count=f.visibleRows;local cache=A.craftCache;local requests=#T.calls()
    local function choose(label)
        f.craftOptions.scripts.OnClick()
        for _,r in ipairs(A.actionMenu.rows)do
            if r:IsShown() and r:GetText()==label then r.scripts.OnClick(r);return end
        end
        error('Missing menu action: '..label)
    end
    choose('Minimum profit');check(f.craftAdvanced:IsShown());check(f.visibleRows<count)
    local footer=-f.previousPage.point[3];local editor=-f.craftAdvanced.point[5]
    check(199+f.visibleRows*28+10<=footer);check(footer+25<editor)
    check(editor+48<-f.craftSummary.point[3]);check(editor+48<f.faCanvasHeight)
    eq(f.selected,selected);eq(f.craftCount:GetText(),'7');eq(f.craftProfitInputs[2]:GetText(),'23')
    host:SetSize(1096,716);eq(f.visibleRows,10);eq(f.craftAdvanced.point[5],-543)
    choose('Hide minimum profit');eq(f.visibleRows,13);eq(f.craftCount:GetText(),'7')
    eq(f.craftProfitInputs[2]:GetText(),'23');eq(A.craftCache,cache);eq(#T.calls(),requests)
end)

test('switching between compact crafting and auction lists restores each footer at the same height',function()
    local f,host=recipeViewport();host:SetSize(1096,912)
    local count=f.visibleRows;local footer=f.previousPage.point[3];local requests=#T.calls()
    A.OpenSuite('My Auctions');eq(f.previousPage.point[3],-576-A.CanvasExtraHeight(f))
    A.OpenSuite('Crafting');eq(f.visibleRows,count);eq(f.previousPage.point[3],footer)
    check(A.SetSuiteDetached(false));eq(f.visibleRows,13);eq(f.previousPage.point[3],-579)
    check(199+f.visibleRows*28<-f.previousPage.point[3]);eq(#T.calls(),requests)
end)

test('Craft to DE and recipe pages gain rows with footer controls kept below the viewport',function()
    local f,host=recipeViewport();A.OpenProfessions('Craft -> DE')
    for _=1,300 do A.BackgroundTick()end;A.RefreshProfessions()
    local v=A.professionPanel;local originalCount=v.visibleRows;local requests=#T.calls()
    host:SetSize(1096,1000)
    check(v.visibleRows>originalCount);eq(v.faCanvasHeight,f.faCanvasHeight)
    check(shownRows(v.rows)>originalCount);check(173+v.visibleRows*25<=-v.previousPage.point[3])
    check(-v.actions[1].point[3]>=578+(v.formExtra or 0))
    local pool=#v.rows
    host:SetSize(1096,1005);eq(v.actions[1].point[3],-578-v.formExtra)
    A.OpenProfessions('Recipes');check(v.visibleRows>12)
    host:SetSize(1096,716);check(v.visibleRows<=15);eq(#v.rows,pool)
    A.OpenProfessions('Writs');check(v.visibleRows<=15);eq(#T.calls(),requests)
end)

test('First Aid expands its actual rows and counter while retaining the material purchase panel',function()
    local f,host,v=recipeViewport(true);eq(#v.data,40);eq(v.visibleRows,13)
    local requests=#T.calls();host:SetSize(1096,1000)
    check(v.visibleRows>8);eq(shownRows(v.rows),v.visibleRows)
    check(v.count:GetText():find('1-'..v.visibleRows..' of 40',1,true))
    check(199+v.visibleRows*28<-v.previousPage.point[3])
    v.rows[12].scripts.OnClick(v.rows[12]);check(v.selected);check(v.firstAid.materials:IsShown())
    local selected=v.selected
    host:SetSize(1096,1005);eq(v.firstAid.count.point[3],-611-(v.faCanvasHeight-660))
    eq(v.previousPage.point[3],-579-(v.faCanvasHeight-660))
    host:SetSize(1096,716);eq(v.selected,selected);eq(v.visibleRows,13)
    eq(shownRows(v.rows),13);eq(#T.calls(),requests)
end)


local function auctionViewport(count)
    reset()
    for i=1,(count or 40)do
        T.setupItem(90000+i,2,4,10)
        M.owned[i]={auctionID=i,key=T.key(90000+i),name='Auction '..i,quantity=1,total=1000+i,price=1000+i,check='Lowest'}
    end
    open('My Auctions');A.SetSuiteDetached(true)
    A.auctionFloat:SetSize(1096,716);A.RefreshSuite()
    return A.suite,A.auctionFloat
end
test('auction house selector fits between totals and ETA when docked, popped out or resized',function()
    reset();open('Home')
    local f=A.suite
    check(not f.house)
    A.OpenSuite('My Auctions')
    local function placement()
        local totals,house,eta=f.auctionTotals,f.house,f.auctionETA
        eq(house:GetParent(),f.panels['My Auctions']);eq(house:GetParent(),eta:GetParent())
        eq(house.point[1],'TOPLEFT');eq(house.point[3],eta.point[3]);eq(house:GetHeight(),eta:GetHeight())
        eq(totals.point[2]+totals:GetWidth()+8,house.point[2])
        eq(house.point[2]+house:GetWidth()+8,eta.point[2])
        near(house:GetEffectiveScale(),eta:GetEffectiveScale())
        check(eta.point[2]+eta:GetWidth()<=f:GetWidth())
    end
    placement()
    check(A.SetSuiteDetached(true))
    for _,size in ipairs({{660,430},{1096,716},{1600,1000}})do
        A.auctionFloat:SetSize(size[1],size[2]);A.LayoutSuite();placement()
    end
    check(A.SetSuiteDetached(false));placement()
    A.OpenSuite('Selling');check(not f.house:GetParent():IsShown())
end)

test('expanded auction windows use the freed cancellation footer space for listings',function()
    local f,host=auctionViewport(16);eq(shownRows(f.rows),13)
    local calls=#T.calls();host:SetSize(1096,1000)
    check(f.visibleRows>8);eq(shownRows(f.rows),16);eq(f.rows[16].data.auctionID,16)
    check(f.count:GetText():find('1-16 of 16',1,true));eq(#T.calls(),calls)
end)


test('auction list growth preserves selection and leaves cancellation controls in the top row',function()
    local f,host=auctionViewport()
    f.rows[3].scripts.OnClick(f.rows[3]);local selected=f.selected
    local requests=#T.calls();host:SetSize(1096,1000)
    local extra=f.faCanvasHeight-660;local pool=#f.rows
    eq(f.selected,selected);eq(f.cancel.point[3],-127);eq(f.cancelType.point[3],-127)
    eq(f.previousPage.point[3],-576-extra);eq(f.detail.point[3],-615-extra)
    check(199+f.visibleRows*28<-f.previousPage.point[3])
    for _=1,30 do f.tablePanel.scripts.OnMouseWheel(f.tablePanel,-1)end
    eq(f.offset,40-f.visibleRows);eq(f.rows[f.visibleRows].data.auctionID,40)
    host:SetSize(1096,716);eq(f.visibleRows,13);eq(shownRows(f.rows),13);eq(f.selected,selected)
    eq(f.cancel.point[3],-127);eq(#f.rows,pool)
    host:SetSize(1096,1000);eq(#f.rows,pool);eq(f.selected,selected)
    check(A.SetSuiteDetached(false));eq(f.visibleRows,13);eq(shownRows(f.rows),13)
    eq(f.cancel.point[3],-127);eq(#T.calls(),requests)
end)

test('opening Shopping in an expanded window places new purchase controls beneath its extra rows',function()
    local f,host=auctionViewport();host:SetSize(1096,1000)
    A.OpenSuite('Shopping');M.rows={};M.view='offers'
    for i=1,40 do M.rows[i]={key=T.key(90000+i),name='Item '..i,price=100,quantity=1,total=100}end
    A.RefreshSuite();local extra=f.faCanvasHeight-660
    check(f.visibleRows>8);eq(shownRows(f.rows),f.visibleRows)
    eq(f.buy.point[3],-557-extra);eq(f.buyQty.point[3],-557-extra)
    eq(f.maximum.point[3],-557-extra);eq(f.listCaption.point[3],-616-extra)
    local row=f.rows[10];row.scripts.OnClick(row);local selected=f.selected
    f.buyQty:SetText('7');f.maximum:SetText('1.2345');local calls=#T.calls()
    host:SetSize(1096,716);eq(f.selected,selected);eq(f.buyQty:GetText(),'7');eq(f.maximum:GetText(),'1.2345')
    eq(f.buy.point[3],-557);eq(shownRows(f.rows),8);eq(#T.calls(),calls)
end)

test('expanded Selling shows more bag items without moving or clearing the price editor',function()
    local f,host=auctionViewport();host:SetSize(1096,1000)
    A.OpenSuite('Selling');M.bags={}
    for i=1,40 do M.bags[i]={key=T.key(90000+i),name='Bag '..i,quantity=2,bag=0,slot=i}end
    A.RefreshSuite();check(f.visibleRows>8);eq(shownRows(f.rows),f.visibleRows)
    local count=f.visibleRows;local extra=f.faCanvasHeight-660
    eq(f.suggestUndercut.point[3],-633-extra)
    check(f.sellQty.point[2]+f.sellQty:GetWidth()<=f.sellOneOnly.point[2])
    check(f.sellOneOnly.point[2]+f.sellOneOnly:GetWidth()<=f.sellPrice.point[2])
    check(f.sellPrice.point[2]+f.sellPrice:GetWidth()<=f.sellOrder:GetWidth())
    f.sellQty:SetText('9');f.sellPrice:SetCopper(23456)
    local x,y=f.sellOrder.point[2],f.sellOrder.point[3];local calls=#T.calls()
    host:SetSize(1096,1005);eq(f.visibleRows,count);eq(f.sellOrder.point[2],x);eq(f.sellOrder.point[3],y)
    host:SetSize(1096,716);eq(f.sellQty:GetText(),'9');eq(f.sellPrice:GetCopper(),23456)
    eq(f.suggestUndercut.point[3],-633);eq(shownRows(f.rows),14);eq(#T.calls(),calls)
end)

test('shared list expansion keeps the same row pool across tabs and restores selected auction position',function()
    local f,host=auctionViewport();host:SetSize(1096,1000)
    f.offset=5;A.RefreshSuite();f.rows[4].scripts.OnClick(f.rows[4]);local id=f.selected.auctionID
    local pool=#f.rows;local calls=#T.calls()
    A.OpenSuite('Shopping');M.rows={};A.RefreshSuite();eq(#f.rows,pool)
    A.OpenSuite('My Auctions');eq(#f.rows,pool);eq(f.offset,5);eq(f.selected.auctionID,id)
    eq(shownRows(f.rows),f.visibleRows);eq(#T.calls(),calls)
end)


test('all shared table pages use added height and leave their actual footer controls clear',function()
    local f,host=auctionViewport();local calls=#T.calls()
    for _,page in ipairs({'History','Shopping','Selling','My Auctions','Materials','Deals','VendorFlips','Workbench','Performance','Ledger'})do
        A.OpenSuite(page);host:SetSize(1096,716);A.RefreshSuite();local base=f.visibleRows
        host:SetSize(1096,1000);check(f.visibleRows>base,page)
        local bottom=199+f.visibleRows*28;check(bottom+5<=-f.previousPage.point[3],page)
        if page=='History' or page=='VendorFlips' or page=='Selling'then check(base>=14,page)end
        if page=='My Auctions'then check(-f.cancel.point[3]+25<-f.tableHeader.point[3])end
        local pool=#f.rows;host:SetSize(1096,716);eq(f.visibleRows,base);eq(#f.rows,pool)
    end
    eq(#T.calls(),calls)
end)

test('selling advanced controls reduce the viewport only while shown and keep price drafts',function()
    local f,host=auctionViewport();A.OpenSuite('Selling');host:SetSize(1096,1000)
    local count=f.visibleRows;f.sellQty:SetText('7');f.sellPrice:SetCopper(23456);local calls=#T.calls()
    f.sellAdvancedToggle.scripts.OnClick();check(f.visibleRows<count)
    check(199+f.visibleRows*28<-f.previousPage.point[3])
    f.sellAdvancedToggle.scripts.OnClick();eq(f.visibleRows,count)
    eq(f.sellQty:GetText(),'7');eq(f.sellPrice:GetCopper(),23456);eq(#T.calls(),calls)
end)

test('writs crates and every profession list gain rows and extend their scrollbars without scans',function()
    local f,host=recipeViewport();local P=A.Profession;local calls=#T.calls()
    for _,page in ipairs({'Writs','Crates','Restock','Cooldowns','Leveling','Groups','Gathering','Sales','Services'})do
        A.OpenProfessions(page);local v=A.professionPanel;host:SetSize(1096,716);A.RefreshProfessions()
        local count=v.visibleRows;host:SetSize(1096,1000);check(v.visibleRows>count,page)
        check(173+v.visibleRows*25<=-v.previousPage.point[3],page)
        eq(v.writWheel:GetHeight(),v.visibleRows*25);eq(v.writScroll:GetHeight(),v.visibleRows*25)
        if page=='Writs' or page=='Crates'then
            eq(v.status.point[3],-616-A.CanvasExtraHeight(v))
            check(185+v.detailScroll:GetHeight()<500)
        end
        local pool=#v.rows;host:SetSize(1096,716);eq(v.visibleRows,count);eq(#v.rows,pool)
    end
    eq(#T.calls(),calls)
end)

test('DE list fills the hidden breakdown space and grows with materials and batch details visible',function()
    local f,host=auctionViewport();A.OpenSuite('Disenchant');A.ClearSelection()
    local rows={}
    for i=1,50 do
        local r=A.Evaluate({item=T.armor(101),key=T.key(101),quantity=1,buyout=1000},
            {[10940]={price=1000},[10938]={price=4000}},A.db.settings,A.db.priceCaps)
        rows[i]=r
    end
    A.rows=rows;A.Refresh();local v=A.window;eq(v.visibleRows,12);eq(shownRows(v.rows),12)
    local calls=#T.calls();host:SetSize(1096,1000);check(v.visibleRows>12)
    local pool=#v.rows
    v.rows[2].scripts.OnClick(v.rows[2]);local selected=A.selected
    check(v.breakdown:IsShown());check(v.visibleRows>5);check(v.visibleRows<pool)
    check(228+v.visibleRows*28<=-v.previousPage.point[3])
    check(-v.breakdown.point[3]+584<=v:GetHeight())
    local model=selected.deBatchModel;v.breakdown.batchButton.scripts.OnClick()
    host:SetSize(1096,716);eq(v.visibleRows,5);eq(shownRows(v.rows),5)
    eq(A.selected,selected);eq(selected.deBatchModel,model);eq(#v.rows,pool)
    for i=6,#v.rows do check(v.rows[i].data==nil)end
    v.itemPane.details.scripts.OnClick();v.itemPane.details.scripts.OnClick()
    check(not v.deDetailsExpanded);eq(v.visibleRows,12);eq(A.selected,selected)
    v.scripts.OnMouseWheel(v,-100);eq(A.offset,#rows-v.visibleRows)
    eq(v.rows[v.visibleRows].data,rows[#rows]);eq(#T.calls(),calls)
end)

test('character reports grow actual rows and preserve selection on shrink',function()
    local report=A.AccountReport
    local ok,why=xpcall(function()
        local characters={}
        for i=1,40 do
            characters[i]={scope='scope'..i,name='Character '..i,market='Market',result={profit=10,cash=20,sales=1,unknown=0}}
        end
        A.AccountReport=function()return {characters=characters,transactions={},days=30,totals={profit=10,cash=20,sales=40,unknown=0}}end
        local f,host=auctionViewport();local calls=#T.calls()
        do
            A.OpenSuite("Accounts");host:SetSize(1096,716);A.RefreshSuite()
            local v=A.GrowingPage(f);eq(shownRows(v.rows),v.baseRows)
            host:SetSize(1096,1000);check(v.visibleRows>v.baseRows);eq(shownRows(v.rows),v.visibleRows)
            v.rows[v.visibleRows].scripts.OnClick(v.rows[v.visibleRows]);local selected=v.selected
            local pool=#v.rows;eq(v.footer.point[3],-A.CanvasExtraHeight(f))
            host:SetSize(1096,716);eq(v.selected,selected);eq(shownRows(v.rows),v.baseRows);eq(#v.rows,pool)
            for i=v.baseRows+1,pool do check(v.rows[i].data==nil)end
            host:SetSize(1096,1000);eq(#v.rows,pool)
        end
        eq(#T.calls(),calls)
    end,debug.traceback)
    A.AccountReport=report
    check(ok,why)
end)

test('price observations and scan logs expand their real rows and keep hidden pool entries clear',function()
    local history,scans=A.PriceHistory,A.ScanLog
    local ok,why=xpcall(function()
        local observations,records={},{}
        for i=1,40 do
            observations[i]={at=time()-40+i,price=100+i,quantity=1,source='Live'}
            records[i]={id=i,meta={startedAt=time()-i,marketCount=1,checked=1,status='Complete'},market={},offers={}}
        end
        A.PriceHistory=function()return observations,false end;A.ScanLog=function()return records end
        local f,host=auctionViewport();A.OpenSuite('History');A.ShowPriceHistory({key=T.key(90001),name='Item'})
        local v=f.itemView;eq(shownRows(v.observations),5);local calls=#T.calls()
        host:SetSize(1096,1000);check(v.observationPageSize>5);eq(shownRows(v.observations),v.observationPageSize)
        eq(v.observations[6]:GetParent(),v.pricePanel);check(436+v.observationPageSize*21<=-v.prev.point[3])
        v.next.scripts.OnClick();check(v.offset>0)
        host:SetSize(1096,716);eq(shownRows(v.observations),5)
        for i=6,#v.observations do check(v.observations[i].data==nil)end
        A.ShowScanLog();host:SetSize(1096,1000);check(v.logPageSize>12)
        eq(shownRows(v.logRows),v.logPageSize);eq(v.logRows[13]:GetParent(),v.logPanel)
        check(92+v.logPageSize*30<=-v.logDetail.point[3])
        v.logRows[13].scripts.OnClick(v.logRows[13]);local selected=v.logSelected
        host:SetSize(1096,716);eq(v.logSelected,selected);eq(shownRows(v.logRows),12)
        for i=13,#v.logRows do check(v.logRows[i].data==nil)end
        eq(#T.calls(),calls)
    end,debug.traceback)
    A.PriceHistory,A.ScanLog=history,scans;check(ok,why)
end)


local function discoveryViewport(mode)
    local f,host=recipeViewport()
    for i,r in ipairs(A.BuiltinRecipes.Tailoring)do
        r.ri=91000+i;r.rn='Pattern: '..r.n;T.setupItem(r.ri,1,9,1)
    end
    A.Profession:Changed();A.FeatureState().filters.craftProfession='Tailoring'
    A.Profession:SetDiscoverySkill(300);A.SetCraftResultMode(mode)
    for _=1,300 do A.BackgroundTick()end;A.RefreshSuite()
    return f,host
end
local function footerWidgetTop(widget,canvas)
    if widget.allPoints then return 0 end
    local point=widget.point
    check(point and point[1]=='BOTTOMLEFT' and point[3]=='BOTTOMLEFT','Footer lacks a bottom anchor')
    return canvas.faCanvasHeight-point[5]-widget:GetHeight()
end

test('Learn recipes keeps its skill actions below growing rows and preserves drafts on every resize',function()
    local f,host=discoveryViewport('learn');eq(#f.data,40)
    f.rows[2].scripts.OnClick(f.rows[2]);local selected=f.selected
    local v=f.learnControls;v.skill:SetText('295');f.craftQuery:SetText('Draft search')
    local cache=A.craftCache;local calls=#T.calls();local smallRows=f.visibleRows
    for _,scale in ipairs({1,.85,.7})do
        A.options.uiScale=scale
        for _,size in ipairs({{1096,716},{1096,912},{1096,917},{1400,1000},{900,620}})do
            host:SetSize(size[1],size[2]);A.LayoutSuite()
            local actions=footerWidgetTop(v,f)-v.skill.point[3]
            local label=actions-22;local pager=-f.previousPage.point[3]
            check(199+f.visibleRows*28+10<=pager,'Rows overlap navigation')
            check(pager+25+8<=label,'Skill controls overlap recipe rows or navigation')
            check(actions+25+8<-f.craftSummary.point[3],'Skill actions overlap summary')
            for _,control in ipairs({v.apply,v.mine,v.range,v.shop})do eq(control.point[3],v.skill.point[3])end
            eq(shownRows(f.rows),f.visibleRows);eq(f.selected,selected)
            eq(v.skill:GetText(),'295');eq(f.craftQuery:GetText(),'Draft search')
            eq(A.craftCache,cache);eq(#T.calls(),calls)
        end
    end
    A.options.uiScale=1;host:SetSize(1096,1000);check(f.visibleRows>smallRows)
    check(A.SetSuiteDetached(false));eq(f.visibleRows,smallRows);eq(f.selected,selected)
    local actions=footerWidgetTop(v,f)-v.skill.point[3]
    check(-f.previousPage.point[3]+25+8<=actions-22)
    eq(v.skill:GetText(),'295');eq(#T.calls(),calls)
end)

test('Favor recipes reserve their footer note and restore the normal craft row capacity',function()
    local original=A.FavorRecipes
    local ok,why=xpcall(function()
        local f,host=discoveryViewport('learn');A.FavorRecipes={}
        for _,r in ipairs(A.BuiltinRecipes.Tailoring)do A.FavorRecipes[r.s]={r.ri,45,1,'Tailoring','Neutral'}end
        A.Profession:Changed();A.SetCraftResultMode('favor')
        for _=1,300 do A.BackgroundTick()end;A.RefreshSuite();eq(#f.data,40)
        local calls=#T.calls();local cache=A.craftCache
        for _,height in ipairs({716,912,917,1000,716})do
            host:SetSize(1096,height)
            local note=footerWidgetTop(f.favorControls,f)-f.favorControls.note.point[3]
            local pager=-f.previousPage.point[3]
            check(199+f.visibleRows*28+10<=pager)
            check(pager+25+8<=note,'Favor note overlaps rows or navigation')
            check(note+25+5<-f.craftSummary.point[3],'Favor note overlaps summary')
            eq(A.craftCache,cache);eq(#T.calls(),calls)
        end
        local favorRows=f.visibleRows
        A.SetCraftResultMode(false);for _=1,300 do A.BackgroundTick()end;A.RefreshSuite()
        check(f.visibleRows>favorRows);check(not f.favorControls:IsShown());check(not f.learnControls:IsShown())
        eq(f.craftQuery:GetWidth(),335);eq(#T.calls(),calls)
    end,debug.traceback)
    A.FavorRecipes=original;check(ok,why)
end)


test('Help and Settings follow Dock and Pop out through resizing scaling and repeated docking',function()
    reset();open('Selling');local f=A.suite
    f.sellQty:SetText('7');f.sellPrice:SetCopper(23456);local calls=#T.calls()
    local function placement(parent,anchor)
        eq(f.help:GetParent(),parent);eq(f.settingsButton:GetParent(),parent)
        eq(f.help.point[1],'RIGHT');eq(f.help.point[2],anchor);eq(f.help.point[3],'LEFT');eq(f.help.point[4],-8)
        eq(f.settingsButton.point[1],'RIGHT');eq(f.settingsButton.point[2],f.help);eq(f.settingsButton.point[4],-8)
        eq(f.help:GetWidth(),28);eq(f.settingsButton:GetWidth(),28)
        check(f.help:IsShown() and f.settingsButton:IsShown())
        near(f.help:GetEffectiveScale(),parent:GetEffectiveScale())
        near(f.settingsButton:GetEffectiveScale(),parent:GetEffectiveScale())
        eq(f.stop:GetParent(),f);eq(f.stop.point[1],'RIGHT');eq(f.stop.point[2],f.refreshList)
        eq(f.stop.point[3],'LEFT');eq(f.stop.point[4],-8);eq(f.stop.point[5],0)
        eq(f.floatToggle.point[1],'RIGHT');eq(f.floatToggle.point[2],f.stop)
        eq(f.floatToggle.point[3],'LEFT');eq(f.floatToggle.point[4],-12)
        near(f.stop:GetEffectiveScale(),f.refreshList:GetEffectiveScale())
    end
    placement(f,f.floatToggle)
    -- The docked controls fit between the section tabs and the Stop/refresh group.
    local stopLeft=f:GetWidth()+f.refreshList.point[2]-f.refreshList:GetWidth()-8-f.stop:GetWidth()
    local gearLeft=stopLeft-12-f.floatToggle:GetWidth()-8-28-8-28
    check(gearLeft>=f.moreTabs.point[2]+f.moreTabs:GetWidth()+8)
    for _=1,2 do
        check(A.SetSuiteDetached(true));local host=A.auctionFloat
        for _,scale in ipairs({.7,1})do
            A.options.uiScale=scale
            for _,size in ipairs({{660,430},{1096,716},{1600,1000}})do
                host:SetSize(size[1],size[2]);A.LayoutSuite();placement(host,host.dock)
                local gearLeft=host:GetWidth()+host.dock.point[2]-host.dock:GetWidth()-8-28-8-28
                local dragRight=host:GetWidth()+host.drag.point[2]
                check(dragRight+8<=gearLeft,'Title drag area overlaps Settings')
                check(gearLeft>=0,'Window controls leave the smallest frame')
                eq(f.sellQty:GetText(),'7');eq(f.sellPrice:GetCopper(),23456)
            end
        end
        check(A.SetSuiteDetached(false));placement(f,f.floatToggle)
    end
    eq(#T.calls(),calls)
end)

test('Settings gear opens the existing page locally and More has no Settings entry',function()
    reset();open('Home');local f=A.suite;local calls=#T.calls()
    check(not f.tabs.Settings:IsShown());check(f.settingsButton.icon)
    f.moreTabs.scripts.OnClick()
    for _,row in ipairs(A.actionMenu.rows)do if row:IsShown()then check(row:GetText()~='Settings')end end
    A.CloseActionMenu();f.settingsButton.scripts.OnClick()
    eq(f.tab,'Settings');check(f.panels.Settings:IsShown());eq(f.moreTabs:GetText(),'More')
    check(not A.sectionGlow or A.sectionGlow.owner~=f.tabs.Settings)
    A.options.saleSound=false
    A.SetSuiteDetached(true);A.OpenSuite('Home');f.settingsButton.scripts.OnClick()
    eq(f.tab,'Settings');eq(A.Option('saleSound'),false);eq(#T.calls(),calls)
end)

test('font box resizes existing and future SWMG text without changing scale, edit values or custom colors',function()
    reset();open('Settings')
    local f=A.suite
    local box,field=f.fontSize,f.optionFields[1]
    local button=f.refreshList:GetFontString()
    local scale,text,calls=f:GetScale(),field:GetText(),#T.calls()
    eq(box:GetText(),'13')
    eq(field.fontSize,13);eq(button.fontSize,13)
    check(f.fontDown.point[2]+f.fontDown:GetWidth()<box.point[2])
    check(box.point[2]+box:GetWidth()<f.fontUp.point[2])
    check(f.fontUp.point[2]+f.fontUp:GetWidth()<f.farmTransparency.point[2])
    local colors=0
    button.SetTextColor=function() colors=colors+1 end
    box:SetText('18');box.scripts.OnEnterPressed(box)
    eq(A.db.options.fontSize,18);eq(box:GetText(),'18');eq(f.fontUp.enabled,false)
    eq(field.fontSize,18);eq(button.fontSize,18);eq(colors,0)
    eq(field:GetText(),text);eq(f:GetScale(),scale);eq(#T.calls(),calls)
    local title=A.TextRole(f:CreateFontString(),'title')
    eq(title.fontSize,18)
    A.InitFeatures();eq(A.Option('fontSize'),18)
    A.OpenSuite('Selling');eq(f.sellQty.fontSize,18)
    A.OpenSuite('Settings');box:SetText('9');box.scripts.OnEditFocusLost(box)
    eq(field.fontSize,9);eq(title.fontSize,9);eq(f.sellQty.fontSize,9);eq(f.fontDown.enabled,false)
    box:SetText('13');box.scripts.OnEnterPressed(box)
    eq(title.fontSize,13);eq(field.fontSize,13);eq(button.fontSize,13)
end)

test('short and long names keep the chosen size when reused, resized and shown on other pages',function()
    reset();open('Settings')
    local f=A.suite
    local box=f.fontSize
    for _,size in ipairs({18,15,9,13}) do
        box:SetText(tostring(size));box.scripts.OnEnterPressed(box)
        for _,tab in ipairs({'Shopping','Selling','Crafting','My Auctions','SaleHistory'}) do
            A.OpenSuite(tab)
            local a,b=f.rows[1].cells[1],f.rows[2].cells[1]
            a.IsTruncated=function()return true end
            a:SetText('Elixir of Shadow Power');b:SetText('Elixir of the Mongoose')
            eq(a.fontSize,size);eq(b.fontSize,size);eq(f.headers[1].fontSize,size)
            eq(f.rows[1].cells[3].fontSize,size)
            eq(a.wrap,false);eq(a.maxLines,1);eq(a:GetHeight(),26);eq(f.tableStep,28)
            check(f.rows[1]:GetHeight()*f.visibleRows+199+A.SuiteTableInset(f)<=A.SuiteTableFooter(f))
            a:SetText('Mongoose');eq(a.fontSize,size)
        end
        A.OpenSuite('Disenchant')
        local de=A.window
        eq(de.rows[1].fields[1].fontSize,size)
        eq(de.rows[1].fields[1].wrap,false);eq(de.rows[1].fields[1].maxLines,1);eq(de.listStep,28)
        for _,page in ipairs({'Craft -> DE','First Aid','Writs','Crates'}) do
            A.OpenProfessions(page)
            local v=A.professionPanel
            eq(v.rows[1].name.fontSize,size);eq(v.rows[1].amount.fontSize,size)
            eq(v.writWheel:GetHeight(),v.visibleRows*v.listStep)
            eq(v.rows[1].name.wrap,false);eq(v.rows[1].name.maxLines,1)
            eq(v.listStep,page=='First Aid' and 28 or 25)
        end
        A.OpenSuite('Settings')
    end
end)

test('one-line item names use the available space and release it for wider numbers and font changes',function()
    reset();open('Settings')
    local box=A.suite.fontSize
    box:SetText('18');box.scripts.OnEnterPressed(box)
    local name,amount=geometry(T.widget(),180,26),geometry(T.widget(),52,26)
    local text='|cff1eff00Recipe: Greater Shadow Protection Potion|r'
    A.SingleLineItemCell(name);name:SetText(text)
    local measured=0
    amount.GetUnboundedStringWidth=function(self)
        measured=measured+1
        return #self:GetText()*A.Option('fontSize')/2
    end
    amount:SetText('1')
    A.FitItemName(name,amount,180);eq(name:GetWidth(),221)
    A.FitItemName(name,amount,180);eq(measured,1)
    amount:SetText('10000')
    A.FitItemName(name,amount,180);eq(name:GetWidth(),185)
    box:SetText('12');box.scripts.OnEnterPressed(box)
    A.FitItemName(name,amount,180);eq(name:GetWidth(),200)
    amount:SetWidth(30)
    A.FitItemName(name,amount,152);eq(name:GetWidth(),152)
    eq(name:GetText(),text);eq(name.wrap,false);eq(name.maxLines,1)
    local n,step=A.ItemListSize(28,152)
    eq(n,5);eq(step,28)
end)

test('long labels expose the full text on hover and reuse the row without stale tooltips',function()
    local row=T.widget()
    row.name=geometry(T.widget(),120,21)
    local title='Recipe: Greater Shadow Protection Potion'
    row.name.IsTruncated=function(self)return self:GetText()==title end
    A.SingleLineRowName(row);eq(row.name.maxLines,1);eq(row.name.wrap,false)
    local saved=GameTooltip
    local tip=T.widget()
    tip.SetOwner=function(self,owner)self.owner=owner end
    tip.IsOwned=function(self,owner)return self.owner==owner end
    GameTooltip=tip
    row.name:SetText(title);row.scripts.OnEnter(row)
    eq(tip:GetText(),title);check(tip:IsShown())
    row.scripts.OnLeave(row);check(not tip:IsShown())
    row.name:SetText('Mana Potion');row.scripts.OnEnter(row);check(not tip:IsShown())
    GameTooltip=saved
end)

test('Shopping seller toggle clears Status and recycles at the bottom of the current page',function()
    reset();open('Shopping')
    local f,offers=A.suite,{}
    for i=1,50 do offers[i]={quantity=3,unitPrice=i*100,owners={'Seller'..i}} end
    M.result=M:ReadListingBook(T.key(10940),true,'Test item',#offers,nil,offers)
    M.view,M.rows='offers',M.result.rows
    A.RefreshSuite()
    local n=A.SuitePageSize(f)
    local row=f.rows[n]
    local button=row.sellerToggle
    eq(button.point[1],'RIGHT');eq(button.point[2],row);eq(button.point[3],'RIGHT')
    check(row.cells[5].point[2]+row.cells[5]:GetWidth() < row:GetWidth()+button.point[4]-button:GetWidth())
    check(row:GetHeight()>=button:GetHeight())
    local price=row.data
    button.scripts.OnClick(button)
    eq(f.offset,1);eq(f.rows[n-1].data,price);check(row.sellerDetail);check(not button:IsShown())
    f.rows[n-1].sellerToggle.scripts.OnClick()
    eq(row.sellerDetail,nil);check(button:IsShown());check(row.data)
end)

test('listing and accounting columns give headers and rows matching room without leaking onto other tabs',function()
    reset();open('Shopping')
    local f=A.suite
    local function verify(tab,view,columns)
        f.tab,M.view=tab,view
        A.LayoutSuiteTable(f)
        eq(f.tableColumns,columns)
        for i=1,5 do
            local col=columns[i]
            eq(f.headerButtons[i]:GetWidth(),col[2])
            eq(f.rows[1].cells[i]:GetWidth(),col[2]-(i==1 and 26 or 0))
            check(col[1]+col[2]<=columns[i+1][1])
        end
        check(not f.headers[6]:IsShown() and not f.rows[1].cells[6]:IsShown())
    end
    verify('Shopping','offers',f.offerColumns);check(f.offerColumns[2][2]>=110)
    verify('Shopping','catalogue',f.columns)
    verify('History',nil,f.historyColumns);check(f.historyColumns[4][2]>=160)
    verify('Performance',nil,f.performanceColumns);check(f.performanceColumns[5][2]>=140)
    verify('Crafting',nil,f.columns)
end)

test('font arrows step once, preserve typing across refreshes and handle focus changes and limits',function()
    reset();open('Settings')
    local f=A.suite
    local box=f.fontSize
    box.HasFocus=function(self) return self.editing end
    box.ClearFocus=function(self)
        if self.editing then self.editing=false;self.scripts.OnEditFocusLost(self) end
    end
    f.fontUp.scripts.OnClick();eq(box:GetText(),'14');eq(A.Option('fontSize'),14)
    f.fontDown.scripts.OnClick();eq(box:GetText(),'13');eq(A.Option('fontSize'),13)
    box.editing=true;box.scripts.OnEditFocusGained(box)
    box:SetText('1');A.RefreshSettings();eq(box:GetText(),'1');eq(A.Option('fontSize'),13)
    box:SetText('16');f.fontUp.scripts.OnClick();eq(box:GetText(),'17');eq(A.Option('fontSize'),17)
    box.editing=true;box:SetText('10');box.scripts.OnEscapePressed(box)
    eq(A.Option('fontSize'),17);eq(box:GetText(),'17')
    box:SetText('');box.scripts.OnEnterPressed(box);eq(box:GetText(),'17')
    box:SetText('99');box.scripts.OnEnterPressed(box);eq(box:GetText(),'18')
    box:SetText('0');box.scripts.OnEnterPressed(box);eq(box:GetText(),'9')
    f.fontUp.scripts.OnClick();eq(A.Option('fontSize'),10);check(f.fontDown.enabled)
end)

test('font size follows profile changes and undo while old profiles preserve the current choice',function()
    reset();A.db.lists={Default={}};M.listName='Default';open('Settings')
    local f=A.suite
    f.fontUp.scripts.OnClick()
    local profile=A.CaptureProfile()
    eq(profile.options.fontSize,14)
    profile.options.fontSize=nil;profile.options.farmTransparency=nil
    check(A.StageProfile(profile,'Older settings'));check(A.ApplyProfile())
    eq(A.Option('fontSize'),14)
    profile.options.fontSize=19;check(not A.ValidateProfile(profile))
    profile.options.fontSize=12.5;check(not A.ValidateProfile(profile))
    profile.options.fontSize=12
    check(A.StageProfile(profile,'Compact'));check(A.ApplyProfile());A.RefreshSettings()
    eq(f.fontSize:GetText(),'12');eq(f.optionFields[1].fontSize,12)
    check(A.UndoProfile());A.RefreshSettings()
    eq(f.fontSize:GetText(),'14');eq(f.optionFields[1].fontSize,14)
    f.fontDown.scripts.OnClick()
end)

test('title-bar Settings cannot bypass a pending trade and Help retains the current page context',function()
    reset();open('Selling');A.SetSuiteDetached(true);local f=A.suite
    local oldLine=GameTooltip.AddLine;local lines={}
    GameTooltip.AddLine=function(_,text)lines[#lines+1]=text end
    local ok,why=pcall(function()f.help.scripts.OnEnter(f.help)end)
    GameTooltip.AddLine=oldLine;check(ok,why);eq(lines[1],'Selling help')
    local pending={kind='item',state='waiting',at=GetTime()};M.pending=pending
    A.RefreshSuite();check(not f.settingsButton.enabled)
    f.settingsButton.scripts.OnClick();eq(f.tab,'Selling');eq(M.pending,pending)
    M.pending=nil;A.RefreshSuite();check(f.settingsButton.enabled)
    f.settingsButton.scripts.OnClick();eq(f.tab,'Settings');eq(#T.calls(),0)
end)

A.BuiltinRecipes=originalRecipes
reset()
CreateFrame, UIParent, AuctionHouseFrame, LibStub = originalCreate, originalParent, originalAH, originalLib
A.suite, A.suiteHost, A.auctionButton, A.auctionFloat, A.dockProxy, A.window, A.priceWindow, A.tabLibrary = nil, nil, nil, nil, nil, nil, nil, nil
