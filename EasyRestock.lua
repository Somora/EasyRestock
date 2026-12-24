-- Client adapter and independent vendor panel for World of Warcraft: Forever.
local addon, ER = ...
local C,E=ER.Catalog,ER.Engine
local safe,int,str,ordinary=ER.SafeCall,ER.Int,ER.String,ER.Ordinary
local api={}
ER.API=api

local function itemID(link)
    if not ordinary(link) then return nil end
    if type(link)=="number" then return int(link,1,2147483647) end
    if type(link)~="string" then return nil end
    local id=link:match("item:(%d+)") or link:match("^%s*(%d+)%s*$")
    return id and int(tonumber(id),1,2147483647) or nil
end
ER.ItemID=itemID

function api.Visible()
    return MerchantFrame and MerchantFrame.IsShown and MerchantFrame:IsShown()==true or false
end
function api.InCombat()
    if type(InCombatLockdown)~="function" then return nil end
    return InCombatLockdown() and true or false
end
function api.Level() return safe(UnitLevel,"player") end
function api.Class()
    local _,class=safe(UnitClass,"player")
    return class
end
function api.Money() return safe(GetMoney) end
function api.NumOffers() return safe(GetMerchantNumItems) end

function api.Count(id)
    if C_Item and type(C_Item.GetItemCount)=="function" then
        return safe(C_Item.GetItemCount,id,false,false,false,false)
    end
    return safe(GetItemCount,id,false,false)
end

local requested={}
function api.Item(id)
    local f=C_Item and C_Item.GetItemInfo or GetItemInfo
    local name,_,_,itemLevel,minLevel,_,_,_,_,_,_,classID,subclassID=safe(f,id)
    if not str(name) then
        if C_Item and C_Item.RequestLoadItemDataByID and not requested[id] then
            requested[id]=true; safe(C_Item.RequestLoadItemDataByID,id)
        end
        return nil
    end
    return {name=name,itemLevel=itemLevel,minLevel=minLevel,classID=classID,subclassID=subclassID}
end

function api.ItemClass(id)
    local f=C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    local _,_,_,_,_,classID,subclassID=safe(f,id)
    return classID,subclassID
end

function api.Offer(index)
    -- Modern Forever merchant API. Accept legacy tuple only if the fields
    -- needed for all safety checks actually exist.
    local v
    if C_MerchantFrame and type(C_MerchantFrame.GetItemInfo)=="function" then
        v=safe(C_MerchantFrame.GetItemInfo,index)
        if type(v)~="table" then return nil end
        if not ordinary(v) then return nil end
    elseif type(GetMerchantItemInfo)=="function" then
        local name,texture,price,pack,stock,purchasable,usable,extended,currency,spellID=safe(GetMerchantItemInfo,index)
        v={name=name,texture=texture,price=price,stackCount=pack,numAvailable=stock,
            isPurchasable=purchasable,isUsable=usable,hasExtendedCost=extended,currencyID=currency,spellID=spellID}
    else return nil end
    local id=itemID(safe(GetMerchantItemLink,index))
    return {id=id,name=v.name,price=v.price,pack=v.stackCount,stock=v.numAvailable,
        purchasable=v.isPurchasable,usable=v.isUsable,extended=v.hasExtendedCost,
        currency=v.currencyID,spellID=v.spellID,questStart=v.isQuestStartItem,
        maxUnits=safe(GetMerchantItemMaxStack,index)}
end

function api.BagIDs()
    local n=C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots
    local get=C_Container and C_Container.GetContainerItemID or GetContainerItemID
    if type(n)~="function" or type(get)~="function" then return nil end
    local total=int(NUM_BAG_SLOTS,0,20) or 4
    local result,seen={},{}
    for bag=0,total do
        local slots=int(safe(n,bag),0,1000)
        if not slots then return nil end
        for slot=1,slots do
            local ok,id=pcall(get,bag,slot)
            if not ok or not ordinary(id) or (id~=nil and not int(id,1,2147483647)) then return nil end
            if id and not seen[id] then result[#result+1]=id; seen[id]=true end
        end
    end
    return result
end
function api.AmmoCategory()
    local ranged=int(INVSLOT_RANGED,0,30) or 18
    local link=safe(GetInventoryItemLink,"player",ranged)
    if not ordinary(link) or not link then return nil end
    local f=C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    local _,_,_,_,_,classID,subclassID=safe(f,link)
    if not ordinary(classID) or not ordinary(subclassID) or classID~=2 then return nil end
    if subclassID==2 or subclassID==18 then return "arrows" end
    if subclassID==3 then return "bullets" end
end
function api.Buy(index,units)
    if type(BuyMerchantItem)~="function" or not api.Visible() or api.InCombat()~=false then return false end
    BuyMerchantItem(index,units)
    return true
end
if C_Timer and type(C_Timer.After)=="function" then
    function api.After(seconds,callback) C_Timer.After(seconds,callback); return true end
end

local engine,profile,frame,mode,shownPlan
local page=1
local ROWS=6
local function money(copper)
    if copper==nil then return "?" end
    local g=math.floor(copper/10000)
    local s=math.floor((copper%10000)/100)
    return string.format("%dg %02ds %02dc",g,s,copper%100)
end
ER.FormatMoney=money
local function notify(text)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|cff49dfaaEasyRestock:|r "..text)
    end
end

local function button(parent,text,width,height)
    local b=CreateFrame("Button",nil,parent,"UIPanelButtonTemplate")
    b:SetSize(width,height); b:SetText(text)
    return b
end
local function label(parent,text,x,y,width,font)
    local f=parent:CreateFontString(nil,"OVERLAY",font or "GameFontHighlightSmall")
    f:SetPoint("TOPLEFT",parent,"TOPLEFT",x,y); f:SetWidth(width)
    f:SetJustifyH("LEFT"); f:SetText(text or "")
    return f
end
local function edit(parent,width)
    local e=CreateFrame("EditBox",nil,parent,"InputBoxTemplate")
    e:SetAutoFocus(false); e:SetSize(width,22)
    return e
end

local function commitTarget(key,value)
    if not engine or engine.running then return false end
    value=int(tonumber(value),0,C.maxTarget)
    if not value then return false end
    if key=="food" or key=="water" or key=="ammo" then profile.targets[key]=value
    elseif key:sub(1,1)=="r" then profile.reagents[tonumber(key:sub(2))]=value
    elseif key:sub(1,1)=="c" then
        local id=tonumber(key:sub(2))
        profile.custom[id]=value>0 and value or nil
    else return false end
    engine.attempted=true -- editing settings never triggers a purchase
    return true
end

local function sortedCustom()
    local ids={}
    for id in pairs(profile.custom) do ids[#ids+1]=id end
    table.sort(ids); return ids
end
local function targetRows()
    local class=api.Class()
    local rows={
        {key="food",name="Food (best eligible tier)",value=profile.targets.food},
        {key="water",name="Water (best eligible tier)",value=profile.targets.water},
        {key="ammo",name="Ammunition (weapon-compatible)",value=profile.targets.ammo},
    }
    for _, r in ipairs(C.class[class] or {}) do
        rows[#rows+1]={key="r"..r.id,name=r.name.." (level "..r.level..")",value=profile.reagents[r.id] or 0}
    end
    for _,id in ipairs(sortedCustom()) do
        local m=api.Item(id)
        rows[#rows+1]={key="c"..id,name=(m and m.name or "Item #"..id).." (custom)",value=profile.custom[id]}
    end
    return rows
end

local refresh,switch
local function createUI()
    if frame then return frame end
    local template=BackdropTemplateMixin and "BackdropTemplate" or nil
    frame=CreateFrame("Frame","EasyRestockFrame",UIParent,template)
    frame:SetSize(430,460); frame:SetFrameStrata("DIALOG"); frame:SetClampedToScreen(true)
    frame:EnableMouse(true); frame:SetMovable(true); frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart",function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop",function(self) self:StopMovingOrSizing(); self.userMoved=true end)
    if frame.SetBackdrop then
        frame:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",edgeSize=14,
            insets={left=5,right=5,top=5,bottom=5},tile=true,tileSize=32})
        frame:SetBackdropColor(0.06,0.07,0.09,0.98)
    else
        local bg=frame:CreateTexture(nil,"BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0.06,0.07,0.09,0.98)
    end
    local title=label(frame,"|cff49dfaaEasyRestock|r",15,-14,310,"GameFontNormalLarge")
    local close=CreateFrame("Button",nil,frame,"UIPanelCloseButton"); close:SetPoint("TOPRIGHT",-2,-2)
    close:SetScript("OnClick",function() frame:Hide(); if engine then engine.attempted=true; if engine.running then engine:Stop("Panel closed.") end end end)
    frame.preview=button(frame,"Restock",112,24); frame.preview:SetPoint("TOPLEFT",14,-43)
    frame.settings=button(frame,"Targets",112,24); frame.settings:SetPoint("LEFT",frame.preview,"RIGHT",4,0)
    frame.preview:SetScript("OnClick",function() switch("preview") end)
    frame.settings:SetScript("OnClick",function() switch("settings") end)
    frame.info=label(frame,"",15,-77,394,"GameFontHighlightSmall")
    if frame.info.SetMaxLines then frame.info:SetMaxLines(3) end
    frame.rows={}
    for i=1,ROWS do
        local row={}
        row.name=label(frame,"",15,-123-(i-1)*34,300)
        row.detail=label(frame,"",15,-138-(i-1)*34,395)
        row.input=edit(frame,60); row.input:SetPoint("TOPRIGHT",-84,-118-(i-1)*34)
        row.input:SetNumeric(true); row.input:SetMaxLetters(5)
        row.apply=button(frame,"Set",56,22); row.apply:SetPoint("LEFT",row.input,"RIGHT",5,0)
        row.apply:SetScript("OnClick",function()
            if row.key and commitTarget(row.key,row.input:GetText()) then refresh() else notify("Enter a quantity from 0 to "..C.maxTarget..".") end
        end)
        row.input:SetScript("OnEnterPressed",function() row.apply:Click(); row.input:ClearFocus() end)
        frame.rows[i]=row
    end
    frame.prev=button(frame,"<",30,22); frame.prev:SetPoint("BOTTOMLEFT",15,91)
    frame.next=button(frame,">",30,22); frame.next:SetPoint("LEFT",frame.prev,"RIGHT",4,0)
    frame.page=label(frame,"",84,-347,230)
    frame.prev:SetScript("OnClick",function() page=math.max(1,page-1);refresh() end)
    frame.next:SetScript("OnClick",function() page=page+1;refresh() end)
    frame.total=label(frame,"",15,-374,395)
    frame.buy=button(frame,"Buy all listed",147,28); frame.buy:SetPoint("BOTTOMLEFT",15,17)
    frame.rescan=button(frame,"Refresh",110,28); frame.rescan:SetPoint("LEFT",frame.buy,"RIGHT",6,0)
    frame.stop=button(frame,"Stop",110,28); frame.stop:SetPoint("LEFT",frame.rescan,"RIGHT",6,0)
    frame.buy:SetScript("OnClick",function() if engine and shownPlan then engine:Start(shownPlan.signature,false) end end)
    frame.rescan:SetScript("OnClick",function() refresh() end)
    frame.stop:SetScript("OnClick",function() engine:Stop("Stopped by player. Check bags for any in-flight purchase.") end)

    frame.capTitle=label(frame,"Visit limit (gold)",15,-374,114)
    frame.capInput=edit(frame,79); frame.capInput:SetPoint("LEFT",frame.capTitle,"RIGHT",4,0); frame.capInput:SetMaxLetters(10)
    frame.capApply=button(frame,"Set",48,22); frame.capApply:SetPoint("LEFT",frame.capInput,"RIGHT",4,0)
    frame.capApply:SetScript("OnClick",function()
        if engine.running then return end
        local g=tonumber(frame.capInput:GetText())
        local cap=g and ordinary(g) and g==g and g>=0 and g<=C.maxCap/10000 and int(math.floor(g*10000+0.5),0,C.maxCap)
        if not cap then notify("Enter a gold limit from 0 to 10000."); return end
        profile.cap=cap; engine.attempted=true; refresh()
    end)
    frame.auto=button(frame,"Auto: OFF",135,25); frame.auto:SetPoint("BOTTOMRIGHT",-15,61)
    frame.auto:SetScript("OnClick",function()
        if engine.running then return end
        profile.auto=not profile.auto
        engine.attempted=true -- opt-in only applies on the next visit
        notify(profile.auto and "Auto restock enabled for future merchant visits, within your visit limit." or "Auto restock disabled.")
        refresh()
    end)
    frame.ammo=button(frame,"Ammo: auto",135,25); frame.ammo:SetPoint("BOTTOMRIGHT",-15,91)
    frame.ammo:SetScript("OnClick",function()
        if engine.running then return end
        local modes={auto="arrows",arrows="bullets",bullets="auto"}
        profile.ammoMode=modes[profile.ammoMode] or "auto"; engine.attempted=true; refresh()
    end)
    frame.custom=edit(frame,199); frame.custom:SetPoint("BOTTOMLEFT",15,17); frame.custom:SetMaxLetters(256)
    frame.customAdd=button(frame,"Add item ID / link",167,23); frame.customAdd:SetPoint("LEFT",frame.custom,"RIGHT",6,0)
    frame.customAdd:SetScript("OnClick",function()
        if engine.running then return end
        local id=itemID(frame.custom:GetText())
        if not id then notify("Enter an item ID or paste an item link."); return end
        if C.OwnReagent(api.Class(),id) then notify("That reagent already has a class target."); return end
        local ids=sortedCustom()
        if not profile.custom[id] and #ids>=C.maxCustom then notify("Maximum custom targets reached."); return end
        profile.custom[id]=profile.custom[id] or 5; frame.custom:SetText(""); frame.custom:ClearFocus()
        engine.attempted=true; page=math.ceil(#targetRows()/ROWS); refresh()
    end)
    frame.custom:SetScript("OnEnterPressed",function() frame.customAdd:Click() end)
    frame:Hide()
    return frame
end

switch=function(newMode) mode=newMode; page=1; refresh() end
refresh=function()
    if not frame or not engine or not frame:IsShown() then return end
    local settings=mode=="settings"
    local rows
    if settings then
        rows=targetRows()
        frame.info:SetText("Set carried-stock targets; 0 disables a target. Add custom item IDs/links (e.g. pet food). Changes apply next visit.")
    else
        shownPlan=engine:Plan()
        rows=shownPlan.rows
        local message=engine.message or shownPlan.reason or
            "Only usable, gold-priced vendor items. Preview never spends gold."
        frame.info:SetText(message)
    end
    local pages=math.max(1,math.ceil(#rows/ROWS))
    page=math.max(1,math.min(page,pages))
    frame.page:SetText(string.format("Page %d / %d",page,pages))
    frame.prev:SetEnabled(page>1); frame.next:SetEnabled(page<pages)
    for i,row in ipairs(frame.rows) do
        local item=rows[(page-1)*ROWS+i]
        row.key=item and item.key or nil
        row.name:SetShown(item~=nil); row.detail:SetShown(item~=nil and not settings)
        row.input:SetShown(item~=nil and settings); row.apply:SetShown(item~=nil and settings)
        if item then
            if settings then
                row.name:SetWidth(255); row.name:SetText(item.name)
                if not row.input:HasFocus() then row.input:SetText(tostring(item.value)) end
                row.input:SetEnabled(not engine.running); row.apply:SetEnabled(not engine.running)
            else
                row.name:SetWidth(395)
                row.name:SetText(item.label..": "..(item.name or "—"))
                row.detail:SetText("Have "..(item.count==nil and "?" or item.count).." / "..item.target..
                    "   Buy "..item.units.."   "..(item.units>0 and money(item.cost) or item.status))
            end
        end
    end
    frame.total:SetShown(not settings); frame.buy:SetShown(not settings); frame.rescan:SetShown(not settings); frame.stop:SetShown(not settings)
    frame.capTitle:SetShown(settings); frame.capInput:SetShown(settings); frame.capApply:SetShown(settings)
    frame.auto:SetShown(settings); frame.ammo:SetShown(settings); frame.custom:SetShown(settings); frame.customAdd:SetShown(settings)
    if settings then
        if not frame.capInput:HasFocus() then frame.capInput:SetText(string.format("%.4f",profile.cap/10000)) end
        frame.auto:SetText("Auto: "..(profile.auto and "ON" or "OFF"))
        frame.ammo:SetText("Ammo: "..profile.ammoMode)
        frame.auto:SetEnabled(not engine.running);frame.ammo:SetEnabled(not engine.running);frame.capApply:SetEnabled(not engine.running);frame.customAdd:SetEnabled(not engine.running)
    else
        frame.total:SetText("List ("..#shownPlan.actions.."): "..money(shownPlan.total).."  |  Visit reserved: "..money(engine.reserved))
        frame.buy:SetEnabled(not engine.running and #shownPlan.actions>0)
        frame.stop:SetEnabled(engine.running)
    end
end

local function positionPanel()
    if not frame.userMoved then
        frame:ClearAllPoints()
        if api.Visible() then frame:SetPoint("TOPLEFT",MerchantFrame,"TOPRIGHT",8,0)
        else frame:SetPoint("CENTER",UIParent,"CENTER") end
    end
end

local function openPanel(which)
    createUI(); positionPanel()
    frame:Show(); switch(which or "preview")
end

local function startAuto(visit,tries)
    if not engine or engine.visit~=visit or not engine.open or engine.attempted or not profile.auto then return end
    if not engine:Compatible() then
        if tries<4 and api.After then api.After(0.5,function() startAuto(visit,tries+1) end) end
        return
    end
    local plan=engine:Plan()
    if (plan.loading or #plan.rows==0) and tries<4 and api.After then
        api.After(0.5,function() startAuto(visit,tries+1) end)
        return
    end
    if not plan.loading then engine:Start(plan.signature,true) else engine.attempted=true; refresh() end
end

local events=CreateFrame("Frame")
ER.EventFrame=events
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("MERCHANT_SHOW")
events:RegisterEvent("MERCHANT_CLOSED")
events:RegisterEvent("MERCHANT_UPDATE")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("PLAYER_MONEY")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:SetScript("OnEvent",function(_,event,arg)
    if event=="ADDON_LOADED" and arg==addon then
        profile=ER.NormalizeProfile(EasyRestockDB,api.Class())
        EasyRestockDB=profile
        engine=E.New(api,profile,function() refresh() end)
        ER.Instance=engine
        SLASH_EASYRESTOCK1="/er"; SLASH_EASYRESTOCK2="/easyrestock"
        SlashCmdList.EASYRESTOCK=function(command)
            if command=="resetpending" then
                if engine:ClearUncertain() then notify("Previous purchase acknowledged. Verify bags and review the preview.") end
                return
            end
            if engine.running then engine:Stop("Stopped by player.") end
            if engine.open then engine.attempted=true end
            openPanel(command=="preview" and "preview" or "settings")
        end
    elseif engine and event=="MERCHANT_SHOW" then
        if not engine:Open() then return end
        openPanel("preview")
        local visit=engine.visit
        if api.After then
            api.After(0.5,function()
                if engine.visit==visit and engine.open then positionPanel(); refresh(); startAuto(visit,1) end
            end)
        end
    elseif engine and event=="MERCHANT_CLOSED" then
        engine:Close()
        if frame then frame:Hide() end
    elseif engine and event=="PLAYER_REGEN_DISABLED" then
        engine.attempted=true
        if engine.running then engine:Stop("Combat began. Stopped.") end
        refresh()
    elseif engine and engine.open and (event=="MERCHANT_UPDATE" or event=="BAG_UPDATE_DELAYED" or
        event=="PLAYER_MONEY" or event=="GET_ITEM_INFO_RECEIVED") then refresh()
    end
end)
