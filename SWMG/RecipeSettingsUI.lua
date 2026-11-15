local _, A = ...
local P,M=A.Profession,A.Market
local function recipe(row)return row and (P:OwnDECraft(row) or row.recipe)end
function A.RecipeFavorite(entry)
    local r=entry and (entry.currentRecipe or entry.recipe)
    return r and (r.favorite==true or (P:State().recipeFavorites or {})[tostring(r.id)]==true) or false
end
function A.SelectedRecipeFavorite()
    return A.suite and A.RecipeFavorite({recipe=recipe(A.suite.selected)})
end
function A.ToggleRecipeFavorite()
    local f=A.suite;local r=f and recipe(f.selected)
    if not r or M.pending then return end
    local s=P:State();s.recipeFavorites=s.recipeFavorites or {}
    local value=not A.SelectedRecipeFavorite();s.recipeFavorites[tostring(r.id)]=value or nil
    local own=P:OwnDECraft(f.selected);if own then own.favorite=value or nil end
    P:Changed();A.RefreshSuite()
end
local function label(p,text,x,y,w)
    local f=p:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall");f:SetPoint("TOPLEFT",x,y);f:SetSize(w,24);f:SetText(text);f:SetJustifyH("LEFT");return A.Style(f,"Font")
end
local function input(p,x,y,w,text)
    local f=CreateFrame("EditBox",nil,p,"InputBoxTemplate");f:SetPoint("TOPLEFT",x,y);f:SetSize(w,25);f:SetAutoFocus(false);f:SetText(text or "")
    f:SetScript("OnEscapePressed",function(self)self:ClearFocus()end);return A.Style(f,"EditBox")
end
local function button(p,text,x,y,w,fn)
    local f=CreateFrame("Button",nil,p,"UIPanelButtonTemplate");f:SetPoint("TOPLEFT",x,y);f:SetSize(w,25);f:SetText(text);f:SetScript("OnClick",fn);return A.Style(f,"Button")
end
function A.CloseRecipeSettings()
    local f=A.suite
    if f and f.craftRecipeSettings then f.craftRecipeSettings:Hide();f.craftRecipeSettings.row=nil end
end
function A.OpenRecipeSettings()
    local f=A.suite;local row=f and f.selected;local r=recipe(row)
    if not r or M.pending or f.tab~="Crafting" then return end
    local v=f.craftRecipeSettings
    if not v then
        v=CreateFrame("Frame",nil,f.panels.Crafting);v:SetPoint("TOPLEFT",655,-164);v:SetSize(395,370);f.craftRecipeSettings=v
        v.title=label(v,"Recipe settings",0,0,395)
        label(v,"Source / personal note",0,-36,395);v.note=input(v,0,-63,390);v.note:SetMaxLetters(500)
        label(v,"Restock target (finished items)",0,-106,395);v.target=input(v,0,-133,120,"0")
        label(v,"Minimum profit / item",0,-176,395);v.minimum=A.CreateCoinInput(v,0,-203,0)
        label(v,"Batch cap (crafts)",0,-246,395);v.cap=input(v,0,-273,120,"20")
        v.message=label(v,"",135,-270,255);v.message:SetHeight(52);v.message:SetWordWrap(true)
        v.save=button(v,"Save settings",0,-329,180,function()
            if M.pending or not v.row or f.selected~=v.row then return end
            local own=P:OwnDECraft(v.row);local current=recipe(v.row)
            if not current then return end
            if own then
                local ok,why=P:SaveRestock(own.id,tonumber(v.target:GetText()),v.minimum:GetCopper(),tonumber(v.cap:GetText()))
                if not ok then v.message:SetText(why or "Enter a whole target/cap and valid coins.");return end
            end
            P:State().recipeNotes[tostring(current.id)]=v.note:GetText();P:Changed()
            A.CloseRecipeSettings();M:Status("Recipe settings saved.")
        end)
        button(v,"Back",195,-329,195,function()A.CloseRecipeSettings();A.RefreshSuite()end)
    end
    local own=P:OwnDECraft(row);local s=P:State();local rule=own and s.craftRestock[tostring(own.id)] or {}
    rule=rule or {};v.row=row
    v.title:SetText(A.ItemLabel(row));v.note:SetText(s.recipeNotes[tostring(r.id)] or "")
    v.target:SetText(tostring(rule.target or 0));v.minimum:SetCopper(rule.minimum or 0);v.cap:SetText(tostring(rule.cap or 20))
    v.target:SetEnabled(own~=nil);v.cap:SetEnabled(own~=nil);for _,field in ipairs(v.minimum.fields)do field:SetEnabled(own~=nil)end
    v.message:SetText(own and "0 target disables restocking." or "Learn this recipe to set restock targets.")
    f.craftRangeOpen=false;f.craftMarketView=false;v:Show();A.RefreshSuite()
end
function A.RefreshRecipeSettings()
    local f=A.suite;local v=f and f.craftRecipeSettings
    if not v or not v:IsShown() then return end
    if f.tab~="Crafting" or not f.selected or not A.SameRow(v.row,f.selected) then v:Hide();return end
    v.row=f.selected;v.save:SetEnabled(not M.pending)
    f.itemPane:Hide();f.craftMaterials:Hide();if f.craftRangeEditor then f.craftRangeEditor:Hide();f.craftRangeTitle:Hide()end
end
