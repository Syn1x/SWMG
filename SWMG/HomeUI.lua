local _, A = ...
local M=A.Market
for child,parent in pairs({Profiles="Settings",Quality="Settings"}) do A.WorkflowParents[child]=parent end
local gold={.93,.76,.39};local muted={.74,.77,.79};local green={.45,.88,.64}
local function label(p,t,x,y,w,h,color)
    local f=p:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    A.AnchorTableControl(f,p,x,y);f:SetSize(w,h or 22);f:SetJustifyH("LEFT");f:SetJustifyV("TOP");f:SetText(t)
    A.Style(f,"Font");if color then f:SetTextColor(unpack(color)) end;return f
end
local function button(p,t,x,y,w,fn)
    local b=A.CreateActionButton(p);A.AnchorTableControl(b,p,x,y);b:SetSize(w,26);b:SetText(t);b:SetScript("OnClick",fn)
    return b
end
local function input(p,t,x,y,w,max)
    local e=A.CreateTextField(p);A.AnchorTableControl(e,p,x,y);e:SetSize(w,26);e:SetAutoFocus(false);e:SetMaxLetters(max or 40);e:SetText(t or "")
    e:SetScript("OnEscapePressed",function(self) self:ClearFocus() end);e:SetScript("OnEnterPressed",function(self)self:ClearFocus()end)
    return e
end
local function surface(p,x,y,w,h)
    local f=CreateFrame("Button",nil,p);A.AnchorTableControl(f,p,x,y);f:SetSize(w,h)
    local bg=f:CreateTexture(nil,"BACKGROUND");bg:SetAllPoints(f);bg:SetColorTexture(1,.9,.7,.035)
    f:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight","ADD")
    return f
end
local function open(tab) return function() A.OpenSuite(tab) end end
local function signed(n) return A.ProfitText((n>0 and "+" or "")..A.Money(n),n) end
local function axis(n)
    local magnitude=math.abs(n)
    if magnitude>=10000 then return string.format("%.2fg",n/10000) end
    if magnitude>=100 then return string.format("%.1fs",n/100) end
    return tostring(n).."c"
end
function A.SyncSettingsFields()
    local f=A.window;if not f then return end
    local n=A.db.settings.minProfit
    if f.profitInputs then
        f.profitInputs[1]:SetText(tostring(math.floor(n/10000)));f.profitInputs[2]:SetText(tostring(math.floor(n/100)%100));f.profitInputs[3]:SetText(tostring(n%100))
    end
    for _,field in ipairs(f.inputs or {}) do field:SetText(tostring(A.db.settings[field.key]/field.factor)) end
end
local function editPortalCost(card)
    local editor=card.editor
    if not editor then
        editor=CreateFrame("Frame",nil,card)
        editor:SetAllPoints(card);editor:EnableMouse(true)
        editor:SetFrameLevel(card:GetFrameLevel()+5)
        local fill=editor:CreateTexture(nil,"BACKGROUND")
        fill:SetAllPoints(editor);fill:SetColorTexture(.08,.08,.08,1)
        editor.caption=label(editor,"Rune cost per new portal tip",12,-10,360,18,gold)
        editor.cost=A.CreateCoinInput(editor,12,-40,0)
        editor.save=button(editor,"Save",235,-40,64,function()
            local value=editor.cost:GetCopper()
            if value==nil then editor.caption:SetText("Enter a valid gold, silver and copper amount.");return end
            A.FeatureState().magePortalCost=value
            editor:Hide()
        end)
        button(editor,"Cancel",305,-40,66,function()editor:Hide()end)
        card.editor=editor
        card:SetScript("OnHide",function()editor:Hide()end)
    end
    editor.caption:SetText("Rune cost per new portal tip")
    editor.cost:SetCopper(A.MageTrades.PortalCost());editor:Show()
end

local function buildMageCard(f,p)
    local card=surface(p,672,-151,384,88)
    label(card,"Mage service profit",12,-7,148,18,gold)
    card.values={}
    for i,text in ipairs({"24h","7d","30d"}) do
        local y=-27-(i-1)*19
        label(card,text,12,y,31,18,muted)
        card.values[i]=label(card,"…",46,y,115,18)
    end
    label(card,"30-day profit",167,-7,126,18,muted)
    card.rune=button(card,"Rune cost",296,-3,82,function()editPortalCost(card)end)
    card.rune:SetHeight(20)
    A.HelpTip(card.rune,"Portal rune cost",function()
        return A.Money(A.MageTrades.PortalCost()).." per new portal tip. Click to change."
    end)
    local function history()
        A.OpenSuite("Ledger")
        if f.tab~="Ledger" then return end
        local filters=A.FeatureState().filters
        filters.ledgerType,filters.ledger="mage",""
        f.ledgerQuery:SetText("")
        A.SetAccountingFilters("character")
    end
    card:SetScript("OnClick",history)
    A.HelpTip(card,"Mage service profit","Water payments plus portal tips after rune costs. Click to open service receipts.")
    local plot=CreateFrame("Frame",nil,card)
    plot:SetPoint("TOPLEFT",167,-29);plot:SetSize(210,49)
    card.zero=plot:CreateTexture(nil,"BACKGROUND")
    card.zero:SetSize(210,1);card.zero:SetColorTexture(.55,.55,.55,.7)
    card.bars={}
    for i=1,30 do
        local bar=CreateFrame("Button",nil,plot)
        bar:SetPoint("BOTTOMLEFT",(i-1)*7,0);bar:SetSize(7,49)
        bar.fill=bar:CreateTexture(nil,"ARTWORK")
        bar:SetScript("OnClick",history)
        A.HelpTip(bar,function()
            local right=time()-(30-i)*86400
            return date("%b %d %H:%M",right-86400).." – "..date("%b %d %H:%M",right)
        end,function()
            return card.report and A.MoneyText(card.report.bars[i],"profit") or "Reading trades..."
        end)
        card.bars[i]=bar
    end
    return card
end

local function refreshMageCard(card)
    local report=A.MageTrades.TrendAt(card.trend,time())
    if card.report==report then return end
    card.report=report
    local scale=47/math.max(1,report and report.high-report.low or 0)
    local zero=1-(report and report.low or 0)*scale
    card.zero:ClearAllPoints();card.zero:SetPoint("BOTTOMLEFT",0,zero)
    local amounts=report and {report.bars[30],report.week,report.month}
    for i,value in ipairs(card.values) do A.UpdateText(value,amounts and A.MoneyText(amounts[i],"profit") or "…") end
    for i,bar in ipairs(card.bars) do
        local value=report and report.bars[i] or 0
        bar.fill:SetShown(value~=0)
        if value~=0 then
            local height=math.max(1,math.abs(value)*scale)
            bar.fill:ClearAllPoints()
            bar.fill:SetPoint(value>0 and "BOTTOM" or "TOP",bar,"BOTTOM",0,zero)
            bar.fill:SetSize(5,height);bar.fill:SetColorTexture(A.ValueRGB(A.ProfitRole(value)))
        end
    end
end

function A.BuildHomeUI(f)
    A.RegisterSuiteBuilder(f,"Home",function()
    local p=f.panels.Home;local v={};f.home=v
    label(p,"Your auction day",24,-66,680,28,gold)
    v.cards={}
    local mage=A.MageTrades.IsMage()
    local cardWidth=mage and 200 or 333
    for i,c in ipairs({{"Today's realized profit","ProfitLoss"},{"Market variants","Shopping"},{"Profitable recipes","Crafting"}}) do
        local card=surface(p,24+(i-1)*(cardWidth+16),-151,cardWidth,88)
        local textWidth=cardWidth-28
        card.title=label(card,c[1],14,-10,textWidth,20,muted);card.value=label(card,"Preparing...",14,-33,textWidth,25,gold);card.note=label(card,"",14,-62,textWidth,20,muted)
        local target=c[2]
        if target=="ProfitLoss" then
            A.HelpTip(card,c[1],function()
                local m=v.model
                local text="Counts recorded gains and losses on the sale day. Collecting mail later can change your gold balance."
                if m and m.pricedSales<m.sales then
                    text=text.."\n"..m.pricedSales.." of "..m.sales.." sales have complete costs. "
                        ..A.PlainMoney(math.floor(m.excludedNet+.5)).." in net sales is excluded until costs are known."
                end
                return text.."\nClick to open Profit / loss."
            end)
        else
            A.HelpTip(card,c[1],"Open "..(target=="Crafting" and "crafting profits" or "the saved market")..".")
        end
        card:SetScript("OnClick",function()if target=="ProfitLoss"then A.EnsureSuitePage(target);A.RestoreViewChoices(f,target);f.profitLoss.accountSelection=nil end;A.OpenSuite(target)end);v.cards[i]=card
    end
    if mage then v.mageCard=buildMageCard(f,p) end
    v.section=label(p,"Since last scan",24,-259,190,24,gold)
    v.toggle=button(p,"Opportunities",221,-254,145,function()
        v.showOpportunities=not v.showOpportunities;A.RefreshHome()
    end)
    local function page(delta) v.changeOffset=math.max(0,(v.changeOffset or 0)+delta);A.RefreshHome() end
    v.prev=button(p,"<",372,-254,32,function()page(-3)end)
    v.next=button(p,">",407,-254,32,function()page(3)end)
    button(p,"DE / craft filters",450,-254,188,open("Quality"))
    label(p,"Pick up where you left off",672,-259,378,24,gold)
    v.opportunities={}
    for i=1,3 do
        local row=surface(p,24,-290-(i-1)*59,614,53);row.icon=A.CreateItemIcon(row,28)
        row.name=label(row,"",42,-8,360,21);row.detail=label(row,"",42,-30,370,20,muted);row.profit=label(row,"",420,-16,184,22,green)
        row:SetScript("OnClick",function(self)
            local d=self.data;if not d then return end
            A.OpenSuite(d.kind)
            if A.suite.tab~=d.kind then return end
            if d.kind=="Disenchant" then A.ShowDetails(d.row)
            elseif d.kind=="Shopping" then M:OpenListings(d.row)
            elseif d.detail then
                local quote=A.CraftQuote(d.row.recipe)
                if quote then A.SelectItemRow(quote) end
            else A.SelectItemRow(d.row) end
        end)
        A.SingleLineRowName(row)
        v.opportunities[i]=row
    end
    v.empty=label(p,"Preparing opportunities from saved data...",38,-306,575,138,muted)
    v.tasks={}
    for i,c in ipairs({{"Review your auctions",open("My Auctions")},{"Sell from your bags",open("Selling")},{"Restock crafted sellers",function()A.OpenProfessions("Restock")end}}) do
        local b=surface(p,672,-290-(i-1)*59,384,53);b.name=label(b,c[1],14,-8,352,22);b.note=label(b,"",14,-30,352,20,muted);b:SetScript("OnClick",c[2]);v.tasks[i]=b
    end
    label(p,"Known realized profit - last 7 days",24,-482,490,24,gold)
    v.chart=CreateFrame("Frame",nil,p);v.chart:SetPoint("TOPLEFT",100,-515);v.chart:SetSize(530,82)
    v.low=label(p,"",24,-581,70,20,muted);v.high=label(p,"",24,-513,70,20,muted);v.lines={};v.points={}
    v.chartEmpty=label(v.chart,"No settled outcomes recorded yet.",20,-12,470,65,muted)
    for i=1,7 do
        local dot=CreateFrame("Button",nil,v.chart);dot:SetSize(8,8)
        local tex=dot:CreateTexture(nil,"OVERLAY");tex:SetAllPoints(dot);tex:SetColorTexture(A.ValueRGB("positive"));dot.fill=tex;dot:Hide()
        dot:SetScript("OnEnter",function(self)
            local b=self.data;if not b then return end
            GameTooltip:SetOwner(self,"ANCHOR_RIGHT");GameTooltip:AddLine(date("%b %d",b.at),unpack(gold));GameTooltip:AddLine("Known realized profit: "..signed(b.profit),unpack(green))
            GameTooltip:AddLine(A.WarningText(b.unknown.." outcomes with unknown costs",b.unknown),unpack(muted));GameTooltip:Show()
        end);dot:SetScript("OnLeave",function()GameTooltip:Hide()end);v.points[i]=dot
    end
    v.chartDates=label(p,"",100,-604,265,22,muted)
    v.chartEnd=label(p,"",365,-604,265,22,muted);v.chartEnd:SetJustifyH("RIGHT")
    label(p,"Profession cooldowns",672,-482,384,24,gold)
    v.cooldowns={}
    for i=1,3 do
        local row=surface(p,672,-512-(i-1)*33,384,30);row.text=label(row,"",10,-5,364,22)
        row:SetScript("OnClick",function()A.OpenProfessions("Cooldowns")end);v.cooldowns[i]=row
    end
    v.footer=label(p,"",24,-637,860,22,muted)
    end)
    A.RegisterSuiteBuilder(f,"Profiles",function() A.BuildProfilesUI(f) end)
    A.RegisterSuiteBuilder(f,"Quality",function() A.BuildQualityUI(f) end)
    A.RegisterSuiteBuilder(f,"Settings",function()
    button(f.panels.Settings,"Profiles / sharing",225,-620,190,open("Profiles"))
    button(f.panels.Settings,"Data quality",435,-620,180,open("Quality"))
    f.resetWindows = button(f.panels.Settings,"Reset window layouts",635,-620,220,function() A.ResetWindows() end)
    end)
end
function A.RefreshHome()
    local v=A.suite.home;local model=A.HomeData()
    local job=A.homeJob
    if not model and job and v.model and v.model.state==job.state and v.model.day==job.model.day then model=v.model end
    if v.mageCard then
        local trend=job and job.model.mageTrend
        v.mageCard.trend=trend and trend.ready and trend or model and model.mageTrend
    end
    local dePending=A.DEPreparing()
    local missing=model and model.unknown>0 and model.todayValued==0
    A.UpdateText(v.cards[1].title,model and model.unknown>0 and "Realized today (partial)" or "Today's realized profit")
    A.UpdateText(v.cards[1].value,missing and "Costs missing" or model and signed(model.today) or "Preparing...")
    v.cards[1].value:SetTextColor(A.ValueRGB(missing and "warning" or model and A.ProfitRole(model.today) or "muted"))
    A.UpdateText(v.cards[1].note,model and (model.pricedSales<model.sales
        and A.WarningText(model.pricedSales.."/"..model.sales.." sales costed",model.unknown)
        or model.sales.." sales"..(model.unknown>0 and (" | "..A.WarningText(model.unknown.." unpriced",model.unknown)) or "")) or "Reading recorded outcomes")
    local market=A.LatestMarketRecord()
    A.UpdateText(v.cards[2].value,tostring(market and A.ArchiveCount(market,"market") or 0));A.UpdateText(v.cards[2].note,market and A.PriceAge(market.meta.completedAt or market.meta.startedAt) or "Update market to collect prices")
    A.UpdateText(v.cards[3].value,model and tostring(model.crafts) or "Preparing...");A.UpdateText(v.cards[3].note,model and (model.learned.." learned recipes") or "Reading learned recipes")
    local changes=not v.showOpportunities and A.HomeScanChanges()
    if changes and changes~=v.changes then v.changes=changes;v.changeOffset=0 end
    local rows=changes and (changes.ready and changes.rows or {}) or A.HomeOpportunities(model)
    local offset=changes and math.min(v.changeOffset or 0,math.max(0,math.floor((#rows-1)/3)*3)) or 0
    A.UpdateText(v.section,changes and "Since last scan" or "Worth a closer look")
    v.toggle:SetText(changes and "Opportunities" or "Since last scan")
    v.prev:SetShown(changes and #rows>3 or false);v.next:SetShown(changes and #rows>3 or false)
    v.prev:SetEnabled(offset>0);v.next:SetEnabled(offset+3<#rows)
    for i,b in ipairs(v.opportunities) do
        local d=rows[offset+i];b.data=d;b:SetShown(d~=nil)
        if d then
            A.SetItemIcon(b.icon,d);A.UpdateText(b.name,A.ItemLabel(d))
            A.UpdateText(b.detail,d.detail or d.kind.." | Cost "..A.MoneyText(d.cost,"cost"))
            A.UpdateText(b.profit,d.value or signed(d.profit).." est.")
        end
    end
    v.empty:SetShown(#rows==0);A.UpdateText(v.empty,changes and (changes.message or "Comparing the last two complete market scans...")
        or (not model or dePending) and "Preparing saved opportunities..."
        or not market and "Use Update market once to collect prices."
        or "No opportunities pass the current filters.\nReview Disenchant or Professions using your saved prices.")
    v.tasks[1].note:SetText("Refresh listings / check undercuts")
    v.tasks[2].note:SetText("Open Selling to price and post items")
    v.tasks[3].note:SetText(model and model.restock.." profitable recipes below target" or "Checking restock targets...")
    A.RefreshHomeTimers()
    A.UpdateText(v.footer,A.HomeScanText())
    if v.model~=model then
        v.model=model
        for _,l in ipairs(v.lines) do l:Hide() end
        for _,dot in ipairs(v.points) do dot:Hide() end
        local outcomes,low,high=0,0,0
        for _,b in ipairs(model and model.buckets or {}) do outcomes=outcomes+b.outcomes;low=math.min(low,b.profit);high=math.max(high,b.profit) end
        local valued=model and model.valued or 0
        v.chartEmpty:SetShown(valued==0)
        v.chartEmpty:SetText(outcomes==0 and "No settled outcomes recorded yet."
            or "Profit unavailable: costs or deposits are missing.\nSales after AH fees: "..A.MoneyText(model.netSales)
                .."\nSelect a sale in Accounting > Transactions to enter its cost.")
        v.low:SetText(valued>0 and A.ProfitText(axis(low),low) or "");v.high:SetText(valued>0 and A.ProfitText(axis(high),high) or "")
        v.chartDates:SetText(model and date("%b %d",model.from) or "")
        v.chartEnd:SetText(model and date("%b %d",time()) or "")
        if valued>0 then
            if high==low then high=low+1 end
            local previous
            for i,b in ipairs(model.buckets) do
                if b.outcomes>0 and b.valued==0 then previous=nil else
                local x,y=(i-1)*530/6,(b.profit-low)/(high-low)*82
                local dot=v.points[i];dot.data=b;dot.fill:SetColorTexture(A.ValueRGB(A.ProfitRole(b.profit)));dot:ClearAllPoints();dot:SetPoint("CENTER",v.chart,"BOTTOMLEFT",x,y);dot:Show()
                if previous then
                    local l=v.lines[i-1] or v.chart:CreateLine(nil,"ARTWORK");v.lines[i-1]=l;l:SetThickness(2);l:SetColorTexture(A.ValueRGB(A.ProfitRole(b.profit)))
                    l:SetStartPoint("BOTTOMLEFT",previous[1],previous[2]);l:SetEndPoint("BOTTOMLEFT",x,y);l:Show()
                end
                previous={x,y}
                end
            end
        end
    end
end
function A.RefreshHomeTimers()
    local v=A.suite and A.suite.home; if not v then return end
    if v.mageCard then refreshMageCard(v.mageCard) end
    local cooldowns=A.Profession:CooldownRows()
    for i,b in ipairs(v.cooldowns) do local cd=cooldowns[i];A.UpdateText(b.text,cd and (A.ItemLabel(cd,cd.name).." | "..cd.status) or i==1 and "Open professions to observe cooldowns" or "");b:SetShown(cd~=nil or i==1) end
end
function A.BuildProfilesUI(f)
    local p=f.panels.Profiles;local v={};f.profilesUI=v
    label(p,"Profiles and sharing",24,-70,750,28,gold)
    label(p,"Save or share your settings and rules.",24,-108,1032,24,muted)
    label(p,"Profile name",30,-132,295,18,muted)
    v.name=input(p,"",30,-152,295)
    v.names=button(p,"Saved profiles",345,-152,200,function()
        local names,choices={},{};for name in pairs(A.db.profileLibrary or {})do names[#names+1]=name end;table.sort(names)
        for _,name in ipairs(names)do choices[#choices+1]={text=name,value=name}end
        A.ChoiceMenu(p,v.names,choices,v.name:GetText(),function(name)
            if A.db.profileLibrary and A.db.profileLibrary[name] then v.name:SetText(name);A.SaveViewChoice("savedProfile",name)end
        end,"ForeverProfileChoices",nil,"No saved profiles")
    end)
    A.MarkDropdown(v.names)
    button(p,"Save current",563,-152,155,function()local _,why=A.SaveNamedProfile(v.name:GetText());v.status:SetText(why)end)
    button(p,"Preview saved",734,-152,155,function()
        local saved=A.db.profileLibrary and A.db.profileLibrary[v.name:GetText()]
        local ok,why=A.StageProfile(saved and saved.data,v.name:GetText());v.status:SetText(why);A.RefreshSuite()
    end)
    button(p,"Export current",901,-152,155,function()
        local code,why=A.ExportProfile();if code then v.code:SetText(code);v.code:SetFocus();v.code:HighlightText();v.status:SetText("Current setup exported. Ctrl+C copies the selected code.")else v.status:SetText(why)end
    end)
    label(p,"Paste an FA1 profile code below, then preview it before applying.",24,-202,1020,24,muted)
    local background=p:CreateTexture(nil,"BACKGROUND");background:SetPoint("TOPLEFT",24,-231);background:SetSize(1032,202);background:SetColorTexture(0,0,0,.3)
    local scroll=CreateFrame("ScrollFrame",nil,p,"UIPanelScrollFrameTemplate");scroll:SetPoint("TOPLEFT",30,-237);scroll:SetSize(996,190)
    local edit=CreateFrame("EditBox",nil,scroll);edit:SetMultiLine(true);edit:SetAutoFocus(false);edit:SetFontObject("ChatFontNormal");A.Style(edit,"Font");edit:SetWidth(975);edit:SetHeight(190);edit:SetMaxLetters(266240)
    edit:SetScript("OnEscapePressed",function(self)self:ClearFocus()end)
    edit:SetScript("OnCursorChanged",function(self,_,y,_,h)
        local top=scroll:GetVerticalScroll() or 0
        if -y<top then scroll:SetVerticalScroll(-y)elseif -y+h>top+190 then scroll:SetVerticalScroll(-y+h-190)end
    end)
    scroll:SetScrollChild(edit);v.code=edit
    v.status=label(p,"Named profiles are shared on this WoW account. Import does not include history, ledger or learned recipes.",24,-484,1032,116,muted)
    button(p,"Preview import",24,-444,200,function()
        local data,why=A.DecodeProfile(v.code:GetText())
        if data then local _;_,why=A.StageProfile(data,v.name:GetText()~="" and v.name:GetText() or "Imported profile")else A.profilePreview=nil end
        v.status:SetText(why);A.RefreshSuite()
    end)
    v.apply=button(p,"Apply preview",24,-614,200,function()local _,why=A.ApplyProfile();v.status:SetText(why);A.RefreshSuite()end)
    v.undo=button(p,"Undo last apply",240,-614,200,function()local _,why=A.UndoProfile();v.status:SetText(why);A.RefreshSuite()end)
end
function A.BuildQualityUI(f)
    local p=f.panels.Quality;local v={};f.qualityUI=v
    label(p,"Opportunity data quality",24,-70,750,28,gold)
    label(p,"Filters affect DE, crafting, saved deals and resale opportunities. History and tooltips retain their data.",24,-112,1032,44,muted)
    local q=A.QualitySettings();v.fullScan=q.fullScan
    for i,field in ipairs({{"maxAgeHours","Maximum price age (hours; 0 = any)",2160},{"minDays","Minimum priced history days (0-30)",30},{"minSamples","Minimum observed DE results (0-1000)",1000}})do
        label(p,field[2],35,-181-(i-1)*73,660,26)
        v[field[1]]=input(p,tostring(q[field[1]]),740,-176-(i-1)*73,230,5)
    end
    v.complete=button(p,"",35,-408,570,function(self)v.fullScan=not v.fullScan;self:SetText((v.fullScan and "ON  " or "OFF  ").."Require complete market scan prices")end)
    v.complete:SetText((v.fullScan and "ON  " or "OFF  ").."Require complete market scan prices")
    label(p,"Age applies to all valued inputs and outputs. History days count priced observations from complete scans over 30 days.\nDE samples count your recorded results for that exact gear variant over 90 days. Zero leaves each restriction off.\nA complete-scan filter can hide newer individual price checks until another full scan. Filters never delete records.",35,-463,1000,100,muted)
    v.status=label(p,"",35,-568,1000,30,gold)
    button(p,"Apply filters",35,-614,200,function()
        local ok=A.SaveQuality({maxAgeHours=tonumber(v.maxAgeHours:GetText()),fullScan=v.fullScan,minDays=tonumber(v.minDays:GetText()),minSamples=tonumber(v.minSamples:GetText())})
        v.status:SetText(ok and "Filters saved. Opportunity lists will update from the saved data." or "Enter whole numbers within the displayed ranges.")
        if ok then A.RequestDERebuild()end
    end)
    button(p,"Reset filters",250,-614,200,function()
        v.fullScan=false;v.maxAgeHours:SetText("0");v.minDays:SetText("0");v.minSamples:SetText("0");v.complete:SetText("OFF  Require complete market scan prices")
        A.SaveQuality({maxAgeHours=0,fullScan=false,minDays=0,minSamples=0});v.status:SetText("Quality restrictions removed.");A.RequestDERebuild()
    end)
end
function A.SyncQualityUI()
    local v=A.suite and A.suite.qualityUI;if not v then return end
    local q=A.QualitySettings();v.fullScan=q.fullScan
    for _,key in ipairs({"maxAgeHours","minDays","minSamples"})do v[key]:SetText(tostring(q[key]))end
    v.complete:SetText((q.fullScan and "ON  " or "OFF  ").."Require complete market scan prices")
end
function A.RefreshDashboardPage(tab)
    if tab=="Home" then A.RefreshHome()
    elseif tab=="Profiles" then
        local v=A.suite.profilesUI;local busy=M.pending or M:Busy() or A.Scanner:Busy()
        v.apply:SetEnabled(not busy and A.profilePreview~=nil);v.undo:SetEnabled(not busy and A.db.profileUndo and A.db.profileUndo.scope==M.scope)
    end
end
