local _,A=...
local M=A.Market
A.AccountPages={Accounts=true,AccountExport=true,AccountTransfers=true,Repost=true}
for child,parent in pairs({Accounts="Ledger",AccountExport="Ledger",AccountTransfers="Ledger",Repost="My Auctions"})do A.WorkflowParents[child]=parent end
local gold,muted,green={.93,.76,.39},{.74,.77,.79},{.45,.88,.64}
local function label(p,t,x,y,w,h,color)
    local f=p:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall");f:SetPoint("TOPLEFT",x,y);f:SetSize(w,h or 22)
    f:SetJustifyH("LEFT");f:SetJustifyV("TOP");f:SetText(t);A.Style(f,"Font");if color then f:SetTextColor(unpack(color))end;return f
end
local function button(p,t,x,y,w,fn)
    local b=CreateFrame("Button",nil,p,"UIPanelButtonTemplate");b:SetPoint("TOPLEFT",x,y);b:SetSize(w,26);b:SetText(t);b:SetScript("OnClick",fn);return A.Style(b,"Button")
end
local function input(p,t,x,y,w)
    local e=CreateFrame("EditBox",nil,p,"InputBoxTemplate");e:SetPoint("TOPLEFT",x,y);e:SetSize(w,26);e:SetAutoFocus(false);e:SetMaxLetters(250);e:SetText(t)
    e:SetScript("OnEscapePressed",function(s)s:ClearFocus()end);e:SetScript("OnEnterPressed",function(s)s:ClearFocus()end);return A.Style(e,"EditBox")
end
local function open(tab)return function()A.OpenSuite(tab)end end
local function signed(n)return A.ProfitText((n>0 and "+"or "")..A.Money(n),n)end
local function surface(p,x,y,w,h)
    local b=CreateFrame("Button",nil,p);b:SetPoint("TOPLEFT",x,y);b:SetSize(w,h)
    local bg=b:CreateTexture(nil,"BACKGROUND");bg:SetAllPoints(b);bg:SetColorTexture(1,.9,.7,.035)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight","ADD");return b
end
function A.AccountScopeText(selection)
    return selection=="all" and "All recorded characters" or selection=="market" and "Current market" or selection and A.CharacterLabel(selection) or "Current character"
end
function A.AccountScopeChoices(current)
    local choices={{text="Current character"},{text="Current market",value="market"},{text="All recorded characters",value="all"}}
    if current and current~="all" and current~="market" then
        choices[#choices+1]={text=A.CharacterLabel(current),value=current}
    end
    return choices
end
function A.OpenAccountChart(selection,days)
    A.SaveViewChoice("accountingScope",selection or "character");if days then A.SaveViewChoice("accountingDays",days)end
    A.EnsureSuitePage("ProfitLoss")
    A.RestoreViewChoices(A.suite,"ProfitLoss")
    local v=A.suite.profitLoss;v.accountSelection=selection;v.days=days or v.days;A.OpenSuite("ProfitLoss")
end
local function exportPage(v,page)
    local text,index,total=A.AccountCSV(v.report,page);if not text then return end
    v.page,v.total=index,total;v.code:SetText(text);v.code:SetCursorPosition(0);v.scroll:SetVerticalScroll(0)
    v.caption:SetText("Page "..index.." / "..total.." | "..#v.report.transactions.." transactions | "..A.AccountScopeText(v.report.selection).." | "..v.report.days.." days")
    v.previous:SetEnabled(index>1);v.next:SetEnabled(index<total)
end
function A.BuildAccountUI(f)
    A.RegisterSuiteBuilder(f,"Ledger",function()
    -- Accounting view selector replaces the separate reports shortcut.
    end)
    A.RegisterSuiteBuilder(f,"My Auctions",function()
    button(f.panels["My Auctions"],"Cancel / repost queue",820,-65,235,open("Repost"))
    end)
    A.RegisterSuiteBuilder(f,"Selling",function()
    button(f.sellAdvanced,"Cancel / repost queue",730,-607,190,open("Repost"))
    end)
    A.RegisterSuiteBuilder(f,"Accounts",function()
    local p=f.panels.Accounts;local v={days=30,selection="all",offset=0,rows={}};f.accountsUI=v
    label(p,"Recorded activity from characters on this WoW account. Unknown costs remain unknown.",24,-106,1032,25,muted)
    v.scope=button(p,"",24,-142,370,function()
        local current=v.selection;if current==M.scope then current=nil end
        A.ChoiceMenu(p,v.scope,A.AccountScopeChoices(current),current,function(value)
            v.selection=value or M.scope;A.SaveViewChoice("accountScope",value or "character");v.offset=0;v.selected=nil;A.SetAccountingFilters(value or "character")
        end,"ForeverAccountChoices")
    end)
    A.MarkDropdown(v.scope)
    v.range=button(p,A.RangeLabel(v.days),414,-142,160,function()
        A.ChoiceMenu(p,v.range,A.RangeChoices(true),v.days,function(days)v.days=days;v.offset=0;v.selected=nil;A.SetAccountingFilters(nil,days)end,"ForeverAccountChoices")
    end);A.MarkDropdown(v.range)
    v.cards={}
    for i,title in ipairs({"Known realized profit","Recorded cash change","Settled sales","Unknown cost outcomes"})do
        local c=surface(p,24+(i-1)*262,-190,246,80);label(c,title,12,-12,222,23,muted);c.value=label(c,"",12,-42,222,27,green);v.cards[i]=c
    end
    label(p,"Character / market",34,-292,430,22,muted);label(p,"Known profit",470,-292,180,22,muted)
    label(p,"Cash change",668,-292,180,22,muted);label(p,"Sales / unknown",865,-292,180,22,muted)
    function v:EnsureRows(count)
    for i=#self.rows+1,count do
        local r=surface(p,24,-322-(i-1)*38,1032,35);r.name=label(r,"",10,-3,424,34);r.profit=label(r,"",446,-9,180);r.cash=label(r,"",644,-9,180);r.count=label(r,"",841,-9,180)
        r:SetScript("OnClick",function(s)v.selected=s.data;A.RefreshSuite()end);v.rows[i]=r
    end
    end
    v:EnsureRows(6)
    v.baseRows,v.rowStep=6,38
    v.footer=CreateFrame("Frame",nil,p);v.footer:SetSize(1080,660);v.footer:SetPoint("TOPLEFT",0,0)
    local p=v.footer
    button(p,"<",24,-561,36,function()v.offset=math.max(0,v.offset-v.visibleRows);A.RefreshSuite()end)
    button(p,">",66,-561,36,function()v.offset=v.offset+v.visibleRows;A.RefreshSuite()end)
    v.status=label(p,"",120,-562,930,42,muted)
    v.chart=button(p,"Scope chart",24,-614,160,function()A.OpenAccountChart(v.selection,v.days)end)
    v.character=button(p,"Character chart",199,-614,185,function()if v.selected then A.OpenAccountChart(v.selected.scope,v.days)end end)
    v.export=button(p,"Export CSV",404,-614,180,function()
        if not v.report then return end
        A.EnsureSuitePage("AccountExport")
        local e=f.accountExport;e.report=v.report;exportPage(e,1);A.OpenSuite("AccountExport")
    end)
    button(p,"Reconcile transfer",810,-614,246,open("AccountTransfers"))

    end)
    A.RegisterSuiteBuilder(f,"AccountExport",function()
    local p=f.panels.AccountExport;local e={};f.accountExport=e
    label(p,"Export recorded transactions",24,-69,720,28,gold);button(p,"Back to reports",870,-66,185,open("Accounts"))
    label(p,"Copy each page into a .csv file or spreadsheet. Each page includes a header; money is in copper.\nExports contain recorded activity only, with character and market IDs. Missing cost and profit fields stay blank.",24,-108,1032,48,muted)
    e.caption=label(p,"Prepare an account report, then choose Export CSV.",24,-174,1032,25,gold)
    local bg=p:CreateTexture(nil,"BACKGROUND");bg:SetPoint("TOPLEFT",24,-217);bg:SetSize(1032,337);bg:SetColorTexture(0,0,0,.3)
    local sc=CreateFrame("ScrollFrame",nil,p,"UIPanelScrollFrameTemplate");sc:SetPoint("TOPLEFT",30,-223);sc:SetSize(996,325);e.scroll=sc
    e.code=CreateFrame("EditBox",nil,sc);e.code:SetMultiLine(true);e.code:SetAutoFocus(false);e.code:SetFontObject("ChatFontNormal");e.code:SetWidth(975);e.code:SetHeight(325)
    e.code:SetScript("OnEscapePressed",function(s)s:ClearFocus()end)
    e.code:SetScript("OnCursorChanged",function(_,_,y,_,h)local top=sc:GetVerticalScroll()or 0;if -y<top then sc:SetVerticalScroll(-y)elseif -y+h>top+325 then sc:SetVerticalScroll(-y+h-325)end end)
    sc:SetScrollChild(e.code)
    e.previous=button(p,"Previous page",24,-579,180,function()if e.report then exportPage(e,e.page-1)end end)
    e.next=button(p,"Next page",220,-579,180,function()if e.report then exportPage(e,e.page+1)end end)
    button(p,"Select page for Ctrl+C",790,-579,266,function()e.code:SetFocus();e.code:HighlightText()end)
    label(p,"500 records per page keeps copying responsive. SWMG cannot write an external file directly from inside WoW.",24,-624,860,25,muted)

    end)
    A.RegisterSuiteBuilder(f,"AccountTransfers",function()
    local p=f.panels.AccountTransfers;local t={};f.accountTransfers=t
    label(p,"Reconcile a completed transfer",24,-69,760,28,gold);button(p,"Back to reports",870,-66,185,open("Accounts"))
    label(p,"Use this after moving items or gold between your characters. This records both ledger sides and carries known\nitem costs to the recipient. It does not send mail, move inventory, create a sale or create profit.",24,-110,1032,55,muted)
    local function chooseCharacter(field)
        local choices={};for _,r in ipairs(A.AccountCharacters("market"))do choices[#choices+1]={text=A.CharacterLabel(r.scope),value=r.scope}end
        A.ChoiceMenu(p,t[field.."Button"],choices,t[field],function(value)
            t[field]=value;A.SaveViewChoice(field=="from" and "transferFrom" or "transferTo",value);A.transferPreview=nil;A.RefreshSuite()
        end,"ForeverTransferChoices",nil,"No recorded characters")
    end
    label(p,"From character",30,-190,480,25,muted);label(p,"To character",570,-190,480,25,muted)
    t.fromButton=button(p,"",30,-220,480,function()chooseCharacter("from")end);t.toButton=button(p,"",570,-220,480,function()chooseCharacter("to")end)
    A.MarkDropdown(t.fromButton);A.MarkDropdown(t.toButton);t.toButton.faMenuAlignRight=true
    label(p,"Item link or ID (blank for gold only)",30,-285,620,25,muted);t.item=input(p,"",30,-316,620)
    label(p,"Item quantity",700,-285,350,25,muted);t.quantity=input(p,"0",700,-316,350)
    label(p,"Money transferred (for example 2g 15s 4c; 0 for items only)",30,-375,1020,25,muted);t.money=input(p,"0",30,-408,450)
    t.status=label(p,"Only visited characters in the same region, realm, faction and client ruleset are offered.",30,-470,1020,114,muted)
    local function invalidate()A.transferPreview=nil;if t.confirm then t.confirm:SetEnabled(false)end end
    for _,field in ipairs({t.item,t.quantity,t.money})do field:SetScript("OnTextChanged",invalidate)end
    t.preview=button(p,"Preview transfer",30,-612,220,function()
        local text=t.item:GetText();local quantity=tonumber(t.quantity:GetText());local money=A.Profession:ParseMoney(t.money:GetText());local key,ambiguous
        if quantity and quantity>0 then
            key,ambiguous=A.KeyForLink(tonumber(text)and("item:"..text)or text,true)
            if not key or ambiguous then t.status:SetText("The exact item variant is unknown or ambiguous. Use its item link after scanning or opening your bags.");A.transferPreview=nil;A.RefreshSuite();return end
        end
        local _,why=A.PreviewTransfer(t.from,t.to,key,quantity,money);t.status:SetText(why);A.RefreshSuite()
    end)
    t.confirm=button(p,"Confirm ledger transfer",760,-612,290,function()local _,why=A.ConfirmTransfer();t.status:SetText(why);A.RefreshSuite()end)
    end)
    A.RegisterSuiteBuilder(f,"Repost",function() A.BuildRepostUI(f) end)
end
function A.RefreshAccountPage(tab)
    local f=A.suite;local busy=M.pending or M:Busy()or A.Scanner:Busy()
    if tab=="Repost"then A.RefreshRepostUI();return end
    if tab=="AccountTransfers"then
        local t=f.accountTransfers;t.from=t.from or M.scope
        t.fromButton:SetText(t.from and A.CharacterLabel(t.from)or "Choose source")
        t.toButton:SetText(t.to and A.CharacterLabel(t.to)or "Choose recipient")
        t.preview:SetEnabled(not busy);t.confirm:SetEnabled(not busy and A.transferPreview~=nil);return
    end
    if tab~="Accounts"then return end
    local v=f.accountsUI;A.LayoutGrowingList(v,f);local report=A.AccountReport(v.days,v.selection);v.report=report
    v.scope:SetText(A.AccountScopeText(v.selection))
    v.range:SetText(A.RangeLabel(v.days))
    local values=report and {signed(report.totals.profit),signed(report.totals.cash),tostring(report.totals.sales),A.WarningText(tostring(report.totals.unknown),report.totals.unknown)}
    for i,c in ipairs(v.cards)do c.value:SetText(values and values[i]or "Preparing...")end
    local rows=report and report.characters or {};v.offset=math.max(0,math.min(v.offset,math.max(0,#rows-v.visibleRows)))
    local selected
    if v.selected then for _,d in ipairs(rows)do if v.selected.scope==d.scope then selected=d;break end end end
    for i,r in ipairs(v.rows)do local d=i<=v.visibleRows and rows[v.offset+i] or nil;r.data=d;r:SetShown(d~=nil);if d then
        r.name:SetText((selected==d and "> "or "")..d.name.."\n"..d.market);r.profit:SetText(signed(d.result.profit));r.cash:SetText(signed(d.result.cash));r.count:SetText(d.result.sales.." / "..A.WarningText(tostring(d.result.unknown),d.result.unknown))
    end end
    v.selected=selected
    v.status:SetText(report and (#rows.." characters | "..#report.transactions.." transactions | "..report.days.." days\nKnown-profit subtotal; transfers balance in combined cash. Records older than 90 days expire.")or "Preparing recorded activity in small background steps...")
    v.chart:SetEnabled(report~=nil);v.character:SetEnabled(report~=nil and selected~=nil);v.export:SetEnabled(report~=nil)
end
function A.BuildRepostUI(f)
    local p=f.panels.Repost;local v={offset=0,rows={}};f.repostUI=v
    label(p,"Cancel and repost",24,-69,750,28,gold)
    label(p,"Check undercuts, queue candidates, then cancel each listing. Collect returns at a mailbox and post\neach return at today's price. Fees and forfeited deposits still apply. This queue is saved per character.",24,-108,1032,52,muted)
    v.check=button(p,"Check undercuts",24,-176,190,function()M:LoadOwned(true)end)
    v.add=button(p,"Queue checked undercuts",234,-176,280,function()A.QueueUndercuts();A.RefreshSuite()end)
    label(p,"Item / original auction",34,-224,525,22,muted);label(p,"Remaining",575,-224,130,22,muted);label(p,"Stage",730,-224,310,22,muted)
    function v:EnsureRows(count)
    for i=#self.rows+1,count do
        local r=surface(p,24,-254-(i-1)*38,1032,35);r.icon=A.CreateItemIcon(r,24);r.name=label(r,"",38,-7,500);r.quantity=label(r,"",551,-7,130);r.stage=label(r,"",706,-7,310)
        r:SetScript("OnClick",function(s)v.selected=s.data;A.RefreshSuite()end);v.rows[i]=r
    end
    end
    v:EnsureRows(7)
    v.baseRows,v.rowStep=7,38
    v.footer=CreateFrame("Frame",nil,p);v.footer:SetSize(1080,660);v.footer:SetPoint("TOPLEFT",0,0)
    local p=v.footer
    button(p,"<",24,-528,36,function()v.offset=math.max(0,v.offset-v.visibleRows);A.RefreshSuite()end);button(p,">",66,-528,36,function()v.offset=v.offset+v.visibleRows;A.RefreshSuite()end)
    v.status=label(p,"",120,-530,930,66,muted)
    v.review=button(p,"Check & cancel",24,-612,200,function()if v.selected then A.ReviewRepostCancel(v.selected.id)end end)
    v.bags=button(p,"Use available bags",238,-612,190,function()if v.selected then A.UseRepostBags(v.selected.id);A.RefreshSuite()end end)
    v.post=button(p,"Select for repost",443,-612,180,function()if v.selected then A.SelectRepost(v.selected.id)end end)
    v.remove=button(p,"Remove entry",873,-612,183,function()if v.selected then A.RemoveRepost(v.selected.id);v.selected=nil;A.RefreshSuite()end end)
    v.retry=button(p,"I checked: retry",24,-576,200,function()if v.selected then A.ReconcileRepost(v.selected.id,false);A.RefreshSuite()end end)
    v.done=button(p,"I checked: posted",238,-576,200,function()if v.selected then A.ReconcileRepost(v.selected.id,true);A.RefreshSuite()end end)
end
function A.RefreshRepostUI()
    local v=A.suite.repostUI;A.LayoutGrowingList(v,A.suite);local rows=A.RepostQueue();local busy=M.pending or M:Busy()or A.Scanner:Busy()
    v.offset=math.max(0,math.min(v.offset,math.max(0,#rows-v.visibleRows)));local selected
    if v.selected then for _,e in ipairs(rows)do if v.selected.id==e.id then selected=e;break end end end
    for i,r in ipairs(v.rows)do local e=i<=v.visibleRows and rows[v.offset+i] or nil;r.data=e;r:SetShown(e~=nil);if e then
        A.SetItemIcon(r.icon,e);r.name:SetText((selected==e and "> "or "")..A.ItemLabel(e).." | #"..e.auctionID)
        r.quantity:SetText(tostring(e.remaining));r.stage:SetText(e.stage);r.stage:SetTextColor(unpack(e.stage=="Complete"and green or gold))
    end end
    v.selected=selected;local stage=selected and selected.stage
    v.status:SetText(selected and selected.sentAt and "Result unconfirmed. Check your live auctions and mail before marking a retry or a completed posting."
        or selected and stage=="Collect return"and "Visit a mailbox and use SWMG Returns. If you already collected elsewhere, Use available bags reserves matching items."
        or M.status or (#rows.." saved entries. Choose an entry to continue; nothing is cancelled or posted automatically."))
    v.status:SetHeight(selected and selected.sentAt and 40 or 66)
    v.check:SetEnabled(not busy and A.ahOpen);v.add:SetEnabled(not busy and A.ahOpen)
    local prepared=M.pending and M.pending.kind=="cancel" and M.pending.state=="review" and selected and M.pending.repostID==selected.id
    v.review:SetText(prepared and "Cancel auction" or "Check & cancel")
    v.review:SetEnabled(A.ahOpen and (prepared or not busy and (stage=="Review cancellation"or stage=="No longer undercut"or stage=="Auction changed")) or false)
    v.bags:SetEnabled(not busy and A.ahOpen and stage=="Collect return");v.post:SetEnabled(not busy and A.ahOpen and stage=="Ready to repost")
    v.remove:SetEnabled(not busy and selected~=nil);v.retry:SetShown(selected and selected.sentAt~=nil);v.done:SetShown(selected and stage=="Post sent")
    v.retry:SetEnabled(not busy);v.done:SetEnabled(not busy)
end
