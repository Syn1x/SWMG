local T=...
local A,M,P,F,test,eq,check=T.A,T.M,T.A.Profession,T.scan,T.test,T.eq,T.check
local function reset()
    T.reset();T.bag(nil);M.history={};A.db.history={[M.scope]=M.history}
    GetProfessions,GetProfessionInfo,GetNumSkillLines,GetSkillLineInfo=nil,nil,nil,nil
    P.craftRun,P.importJob,P.metadata,P.status=nil,nil,nil,nil
    A.options.conservative=false;A.Mailbox.job=nil
    T.setupItem(101,2,4,10)
end
local function link(text)return '|cff1eff00|Hitem:101:0:0:0:0:0:0|h['..text..']|h|r'end
local function label(r,name)return T.plain(A.ItemLabel(r,name))end

test('blank recipe hyperlinks use the saved name instead of displaying empty brackets',function()
    reset();local original=link('');local r={key=T.key(101),link=original,name='Lesser Mana Potion'}
    eq(label(r),'Lesser Mana Potion');eq(r.link,original);eq(r.name,'Lesser Mana Potion')
    eq(A.ItemLabel(r),'|cff1eff00Lesser Mana Potion|r');eq(#T.calls(),0)
end)

test('whitespace and placeholder hyperlink labels cannot hide a real item name',function()
    reset()
    for _,text in ipairs({'','  ','Item 101','Loading item name...'})do
        local r={key=T.key(101),link=link(text),name='Elixir of Agility'}
        eq(label(r),'Elixir of Agility');eq(r.link,link(text))
    end
end)

test('invalid explicit recipe labels resolve from item data and do not pollute the name cache',function()
    reset();F.item(101).name='Catseye Draught'
    for _,text in ipairs({'','  ','[]',link(''),'|cffffffff|r','Item 101'})do
        A.nameCache[A.Key(T.key(101))]=text
        local r={key=T.key(101),link=link(''),name=text}
        eq(label(r,text),'Catseye Draught');eq(A.nameCache[A.Key(T.key(101))],'Catseye Draught')
    end
    eq(#T.calls(),0)
end)

test('named suffix hyperlinks and deliberate display names retain their formatting',function()
    reset();local text=link('Armor of the Eagle');local r={key=T.key(101),link=text,name='Generic armor'}
    eq(A.ItemLabel(r),text);eq(r.name,'Armor of the Eagle')
    eq(label(r,'Requested: Armor of the Eagle'),'Requested: Armor of the Eagle')
    eq(r.link,text)
end)

test('unavailable names show loading then resolve from an item event without auction queries',function()
    reset();F.item(101).uncached=true;F.info(101,nil)
    local r={key=T.key(101),link=link('')};local original=C_Item.RequestLoadItemDataByID;local requests=0
    C_Item.RequestLoadItemDataByID=function()requests=requests+1 end
    local ok,err=pcall(function()
        for _=1,20 do eq(label(r),'Loading item name...')end
        eq(requests,1);F.item(101).uncached=false;F.item(101).name='Restored recipe name'
        T.event('GET_ITEM_INFO_RECEIVED',101,true)
        eq(label(r),'Restored recipe name');eq(#T.calls(),0)
    end)
    C_Item.RequestLoadItemDataByID=original;check(ok,err)
end)

test('crafting and craft DE lists and details recover saved blank links without reimport or scans',function()
    reset();local original=link('')
    local r={id=1,itemID=101,key=T.key(101),link=original,name='Linen Robe',output=1,
        ownerVerified=true,profession='Tailoring',reagents={{id=201,quantity=2}}}
    P:State().recipes['1']=r;P:Changed()
    for id,price in pairs({[101]=1000,[201]=100,[10940]=1000,[10938]=4000})do
        if id~=101 then T.setupItem(id,1,7,1)end
        M:Remember(T.key(id),'Material '..id,price,200)
    end
    A.OpenSuite('Crafting');for _=1,2000 do A.BackgroundTick();if not A.craftCatalogueJob then break end end
    eq(#A.suite.data,1);check(label(A.suite.data[1]):find('Linen Robe',1,true))
    check(T.plain(A.suite.rows[1].cells[1]:GetText()):find('Linen Robe',1,true))
    A.SelectItemRow(A.suite.data[1]);eq(T.plain(A.suite.itemPane.title:GetText()),'Linen Robe')
    A.OpenProfessions('Craft -> DE');for _=1,2000 do A.BackgroundTick();if not P.craftDEJob then break end end
    local v=A.professionPanel;eq(#v.data,1);check(T.plain(v.rows[1].name:GetText()):find('Linen Robe',1,true))
    v.rows[1].scripts.OnClick(v.rows[1]);eq(T.plain(v.detailTitle:GetText()),'Linen Robe')
    eq(r.link,original);eq(#T.calls(),0);check(not M.pending)
end)
