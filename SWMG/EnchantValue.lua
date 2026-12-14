local _, A = ...
local P = A.Profession

local function catalogue(source)
    local entries = {}
    for _, packed in ipairs(source or {}) do
        local recipe = P:CatalogueEnchant(P:DecodeDERecipe(packed))
        if recipe then
            recipe.searchName = recipe.name:lower()
            entries[#entries + 1] = recipe
        end
    end
    table.sort(entries, function(a,b)
        if a.searchName == b.searchName then return a.id < b.id end
        return a.searchName < b.searchName
    end)
    return entries
end

local function matches(recipe, terms)
    for _, term in ipairs(terms) do
        if not recipe.searchName:find(term,1,true) and term ~= tostring(recipe.id) then return false end
    end
    return true
end

function A.FilterEnchantValues(view)
    local professions = P:DERecipeSource()
    local source = professions and professions.Enchanting
    local query = view.search:GetText():lower()
    if not view.catalogue or source ~= view.source then
        view.source, view.catalogue, view.lastQuery = source, catalogue(source), nil
    end
    if query == view.lastQuery then return end
    view.lastQuery, view.offset = query, 0
    local terms, results, materialIDs, seen = {}, {}, {}, {}
    for term in query:gmatch("%S+") do terms[#terms + 1] = term end
    local selected
    for _, recipe in ipairs(view.catalogue) do
        if matches(recipe,terms) then
            results[#results + 1] = recipe
            if view.selected and recipe.id == view.selected.id then selected = recipe end
            for _, mat in ipairs(recipe.reagents) do
                if mat.id and not seen[mat.id] then
                    seen[mat.id] = true
                    materialIDs[#materialIDs + 1] = mat.id
                end
            end
        end
    end
    view.results, view.materialIDs, view.selected = results, materialIDs, selected or results[1]
end

local function move(view, delta)
    local last = math.max(0, #view.results - view.visibleRows)
    local offset = math.max(0, math.min(last, view.offset + delta))
    if offset ~= view.offset then view.offset = offset; A.RefreshSuite() end
end

function A.BuildEnchantValue(f, label, button, input)
    local panel = f.panels["Enchant value"]
    local view = {rows={}, materialRows={}, baseRows=17, rowStep=27, offset=0}
    f.enchantValue = view
    A.TextRole(label(panel,"Search enchantments",24,-85,408), "heading")
    view.search = input(panel,24,-106,408,"")
    view.search:SetScript("OnTextChanged",function() if f.tab=="Enchant value" then A.RefreshSuite() end end)
    view.empty = A.TextRole(label(panel,"No enchantments match this search.",28,-152,405), "muted")

    function view:EnsureRows(count)
        for i=#self.rows+1,count do
            local row=CreateFrame("Button",nil,panel)
            row:SetPoint("TOPLEFT",24,-143-(i-1)*self.rowStep);row:SetSize(408,self.rowStep-1)
            A.ReadableRow(row,i)
            row.name=label(row,"",9,-5,393,21);A.SingleLineRowName(row)
            row:EnableMouseWheel(true)
            row:SetScript("OnMouseWheel",function(_,delta) move(view,-delta*3) end)
            row:SetScript("OnClick",function(self) view.selected=self.recipe;A.RefreshSuite() end)
            self.rows[i]=row
        end
    end
    view.footer=CreateFrame("Frame",nil,panel)
    view.footer:SetSize(1,1)
    local pager=CreateFrame("Frame",nil,view.footer)
    pager:SetPoint("TOPLEFT",24,-612);pager:SetSize(408,30)
    view.prev=button(pager,"<",0,0,36,function() move(view,-view.visibleRows) end)
    view.next=button(pager,">",42,0,36,function() move(view,view.visibleRows) end)
    view.range=A.TextRole(label(pager,"",94,-5,310), "muted")

    view.details=CreateFrame("Frame",nil,panel)
    view.details:SetPoint("TOPLEFT",456,-85);view.details:SetSize(600,470)
    local details=view.details
    view.title=A.TextRole(label(details,"",0,0,600,28), "title")
    label(details,"Est. material cost for one enchant",0,-38,252)
    view.total=label(details,"",260,-38,335)
    view.priceNote=A.TextRole(label(details,"",0,-65,598), "muted")
    for _, col in ipairs({{"Material",0,264},{"Qty",272,42},{"Unit price",328,125},{"Total",465,132}}) do
        A.TextRole(label(details,col[1],col[2],-112,col[3]), "heading")
    end
    function view:MaterialRow(i)
        if self.materialRows[i] then return self.materialRows[i] end
        local row=CreateFrame("Frame",nil,details)
        row:SetPoint("TOPLEFT",0,-141-(i-1)*30);row:SetSize(598,28)
        row.icon=A.CreateItemIcon(row,19)
        row.name=label(row,"",25,-2,240);A.SingleLineRowName(row)
        row.quantity=label(row,"",272,-2,46)
        row.unit=label(row,"",328,-2,131)
        row.cost=label(row,"",465,-2,133)
        self.materialRows[i]=row
        return row
    end
end

function A.RefreshEnchantValue(f)
    local view=f.enchantValue
    A.FilterEnchantValues(view)
    A.LayoutGrowingList(view,f)
    local count=#view.results
    view.offset=math.min(view.offset,math.max(0,count-view.visibleRows))
    for i,row in ipairs(view.rows) do
        local recipe=i<=view.visibleRows and view.results[i+view.offset]
        row.recipe=recipe
        row:SetShown(not not recipe)
        if recipe then
            A.UpdateText(row.name,recipe.name)
            A.SelectReadableRow(row,recipe==view.selected)
        end
    end
    view.prev:SetEnabled(view.offset>0);view.next:SetEnabled(view.offset+view.visibleRows<count)
    A.UpdateText(view.range,count>0 and string.format("%d-%d of %d",view.offset+1,math.min(view.offset+view.visibleRows,count),count) or "")
    view.empty:SetShown(count==0);view.details:SetShown(view.selected~=nil)
    if not view.selected then return end

    local quote=A.CraftQuote(view.selected,1,true)
    A.UpdateText(view.title,view.selected.name)
    A.UpdateText(view.total,A.MoneyText(quote.cost,"cost","Unknown"))
    local missing=0
    for i,mat in ipairs(quote.materials) do
        local row=view:MaterialRow(i)
        row:Show();A.SetItemIcon(row.icon,mat)
        A.UpdateText(row.name,A.ItemLabel(mat,mat.name or A.ResolveName(mat.key)))
        A.UpdateText(row.quantity,mat.quantity)
        A.UpdateText(row.unit,A.MoneyText(mat.price,"value","Unpriced"))
        A.UpdateText(row.cost,A.MoneyText(mat.cost,"cost"))
        if not mat.price then missing=missing+1 end
    end
    for i=#quote.materials+1,#view.materialRows do view.materialRows[i]:Hide() end
    local note
    if missing>0 then
        note=missing==1 and "Missing a saved price for one material." or string.format("Missing saved prices for %d materials.",missing)
    elseif quote.incomplete then note="Incomplete material quantities."
    elseif quote.priceAt then note="Oldest material price is "..A.PriceAge(quote.priceAt).."." end
    A.UpdateText(view.priceNote,note)
end
