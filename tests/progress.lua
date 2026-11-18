local T=...
local A,M,test,eq,check=T.A,T.M,T.test,T.eq,T.check
local function reset()
    T.reset();M.history={};A.db.history={[M.scope]=M.history};M.listName='Default';A.db.lists={Default={}}
end
local function drain()for _=1,2000 do A.BackgroundTick() end;A.RefreshSuite() end
test('market completion stays visible with exactly one DE bar during active and idle work',function()
    reset();A.OpenSuite('Disenchant');A.Scanner:Start()
    A.RefreshSuite();check(A.suite.progress:IsShown());eq(A.window.progress,A.suite.progress)
    local bar=A.suite.progress
    local run=A.Scanner.run;local tabs={'Home','Crafting','Professions','Settings','Shopping'}
    for i=1,5 do
        T.advance(.7);run.marketCount=i*20;A.OpenSuite(tabs[i]);A.RefreshSuite()
        eq(A.Scanner.run,run);eq(A.suite.progress,bar);check(bar:IsShown())
        eq(bar.value,1);check(bar.text:GetText():find(tostring(i*20)..' variants',1,true))
        for _,s in ipairs(bar.faSegments)do check(s.texture:IsShown())end
    end
    A.ShowPriceHistory({key=T.key(101),name='Progress review'});A.RefreshSuite()
    check(bar:IsShown());eq(A.Scanner.run,run);check(bar.text:GetText():find('100 variants',1,true));A.HideItemHistory()
    A.Scanner:Stop('test');T.scan.start({T.setupItem(10940,1,7,1),T.setupItem(10938,1,7,1)},'summary');drain()
    local requests=#T.calls()
    for _,tab in ipairs({'Home','Scan','Disenchant','Shopping','Crafting','Settings','Ledger','Accounts','Professions','Disenchant'})do
        A.OpenSuite(tab);drain()
        check(bar:IsShown());eq(bar.value,1);eq(bar.text:GetText(),'Market updated')
    end
    eq(#T.calls(),requests)
end)
test('an interrupted market update never displays a successful completion bar',function()
    reset();T.archivePrice(1000);A.OpenSuite('Disenchant');drain()
    A.Scanner:Start();A.Scanner:Stop('Stopped by you');drain()
    check(A.suite.progress:IsShown());eq(A.window.progress,A.suite.progress)
    eq(A.suite.progress.text:GetText(),'Market update incomplete');eq(A.suite.progress.value,1)
end)
test('RGB progress fills only the measured portion and animates with bounded allocation-free work',function()
    reset();local create=CreateColor;local allocations=0
    CreateColor=function(r,g,b,a)allocations=allocations+1;return {r=r,g=g,b=b,a=a or 1}end
    local bar=A.CreateProgress(T.widget(),0,0,600);CreateColor=create
    bar.GetWidth=function()return 600 end;bar.GetHeight=function()return 16 end
    local paints=0
    for _,s in ipairs(bar.faSegments)do
        s.texture.SetGradient=function()paints=paints+1 end
        s.texture.SetSize=function(self,w,h)self.width,self.height=w,h end
    end
    A.SetProgressValue(bar,.25);bar:Show()
    local width=0;for _,s in ipairs(bar.faSegments)do if s.texture:IsShown()then width=width+s.texture.width end end
    eq(width,150);local initialAllocations=allocations;paints=0
    for _=1,4 do bar.scripts.OnUpdate(bar,.01) end;eq(paints,0)
    bar.scripts.OnUpdate(bar,.011);check(paints>0);check(paints<=#bar.faSegments);eq(allocations,initialAllocations)
    for _,s in ipairs(bar.faSegments)do if s.texture:IsShown()then
        check(s.left.r<=.74 and s.left.g<=.74 and s.left.b<=.74);check(s.left.a<=.60)
    end end
    bar:Hide();paints=0;bar.scripts.OnUpdate(bar,1);eq(paints,0)
    A.options.glow=false;bar:Show();paints=0;bar.scripts.OnUpdate(bar,1);eq(paints,0)
    A.SetProgressValue(bar,1);eq(bar.value,1);eq(bar.faSegments[1].left.r,.2)
end)


test('shared status shows local saved-price loading on every page without decoding more rows',function()
    reset();A.OpenSuite('Home');drain()
    local r={id=91,interface=16001,meta={status='Complete',complete=true,fullMarket=true,startedAt=time(),completedAt=time()},market={},offers={},prices={}}
    for i=1,4000 do r.market[i]={key=T.key(i),price=100,checked=true,quantity=10,seen=time()}end
    A.db.scanArchive[M.scope]={schema=1,migrated=true,nextID=92,scans={r}}
    A.archiveIndex,A.savedMarketIndex=nil,nil;A.archiveRevision=A.archiveRevision+1;A.lastHistoryPrune=time()
    check(A.HistoryPending());A.SavedMarketIndex()
    for _,tab in ipairs({'Selling','Crafting','Shopping','Home','Settings'})do
        A.OpenSuite(tab);A.UpdateProgress(A.suite.progress)
        check(A.suite.progress.text:GetText():find('Loading saved market prices',1,true),tab)
        eq(A.suite.progress.value,1)
    end
    while not A.SavedMarketIndex().ready do A.SavedMarketWork(A.WorkBudget(1000,100))end
    A.HistoryWork(A.WorkBudget(1000,100));local count=A.archiveIndex.done
    A.UpdateProgress(A.suite.progress)
    check(A.suite.progress.text:GetText():find('Latest prices ready | Older history: '..math.floor(count/4000*100)..'%',1,true))
    eq(A.archiveIndex.done,count);eq(#T.calls(),0)
    drain();A.UpdateProgress(A.suite.progress);eq(A.suite.progress.text:GetText(),'Market updated')
end)
