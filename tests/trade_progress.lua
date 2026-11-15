local T=...
local A,M,test,eq,check=T.A,T.M,T.test,T.eq,T.check

test('shared material feedback covers First Aid writs and crates without extra market requests',function()
    for _,page in ipairs({'First Aid','Writs','Crates'})do
        T.reset();A.OpenProfessions(page)
        local entry={key=T.key(201),name='Needed item',need=10}
        local covered={key=T.key(202),name='Already owned',need=0}
        local plan={entries={entry,covered}}
        local g=A.MaterialProgress(plan);eq(g.page,page);eq(g.total,1);eq(g.unitTotal,10)
        local p={kind='commodity',quantity=4,total=100,key=entry.key,name=entry.name,craftOrder={plan=plan,entry=entry}}
        A.TradeProgressBegin(p,'StartCommoditiesPurchase');eq(g.done,0)
        A.TradeProgressConfirmed(p);eq(g.done,0);eq(g.units,4);eq(g.spent,100)
        A.TradeProgressConfirmed(p);eq(g.units,4);eq(g.spent,100)
        p={kind='commodity',quantity=8,total=200,key=entry.key,name=entry.name,craftOrder={plan=plan,entry=entry}}
        A.TradeProgressBegin(p,'ConfirmCommoditiesPurchase');A.TradeProgressConfirmed(p)
        eq(g.done,1);eq(g.units,10);eq(g.spent,300);eq(g.state,'Complete')
        local text=A.TradeProgressText(page,'Other feedback',plan)
        check(T.plain(text):find('1/1 materials',1,true));check(text:find('mailbox',1,true))
        eq(A.TradeProgressText(page,'Different recipe',{entries={}}),'Different recipe')
        local before=#T.calls()
        for _=1,1000 do eq(A.TradeProgressText(page,'Other feedback',plan),text)end
        eq(#T.calls(),before)
    end
end)

test('action results are session and character scoped and do not enter saved data',function()
    T.reset();A.OpenSuite('Shopping')
    local p={kind='item',row={key=T.key(101),name='Gear',quantity=1},total=100}
    A.TradeProgressBegin(p,'PlaceBid');A.TradeProgressConfirmed(p)
    check(T.plain(A.TradeProgressText('Shopping','Idle')):find('Complete',1,true))
    check(not A.db.tradeProgress);check(not A.FeatureState().tradeProgress)
    local scope=M.scope;M.scope='Another character'
    eq(A.TradeProgressText('Shopping','Idle'),'Idle');M.scope=scope
    eq(A.TradeProgressText('Shopping','Idle'),'Idle')
end)

test('new feedback remains readable alongside the last completed action',function()
    T.reset();A.OpenSuite('Disenchant')
    local p={kind='item',row={key=T.key(101),name='Gear',quantity=1},total=100}
    A.TradeProgressBegin(p,'PlaceBid');A.TradeProgressConfirmed(p)
    M:Status('That gear auction is no longer available. Check listings again.')
    local text=A.window.status:GetText()
    check(T.plain(text):find('Complete',1,true));check(text:find('no longer available',1,true))
    eq(p.tradeProgress.done,1);check(not M.pending);eq(#T.calls(),0)
end)
