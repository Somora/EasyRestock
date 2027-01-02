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
function api.Icon(id)
    if not id then return nil end
    local texture=safe(C_Item and C_Item.GetItemIconByID or GetItemIcon,id)
    if not int(texture,1,2147483647) and not str(texture) then
        local _,_,_,_,icon=safe(C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant,id)
        texture=icon
    end
    if int(texture,1,2147483647) or str(texture) then return texture end
end
function api.Vendor()
    -- The NPC unit is the actual interaction, not the player's selected target.
    if not api.Visible() then return nil end
    local name=str(safe(UnitName,"npc"))
    if not name then return nil end
    local zone=str(safe(GetRealZoneText)) or str(safe(GetZoneText))
    local x,y
    local map=C_Map and safe(C_Map.GetBestMapForUnit,"player")
    if int(map,1,2147483647) then
        local pos=safe(C_Map.GetPlayerMapPosition,map,"player")
        if ordinary(pos) and type(pos)=="table" then
            local px,py=safe(pos.GetXY,pos)
            if ordinary(px) and ordinary(py) and type(px)=="number" and type(py)=="number"
                and px>=0 and px<=1 and py>=0 and py<=1 then x,y=math.floor(px*1000+0.5),math.floor(py*1000+0.5) end
        end
    end
    return {name=name,zone=zone,x=x,y=y,seen=int(safe(GetServerTime),0,10000000000) or int(safe(time),0,10000000000) or 0}
end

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
local pendingPanelVisit
local page=1
local ROWS, WIDTH=5,374
local draft,dirty,updating=nil,false,false
local refresh,switch,positionPanel,updateDockLabel,checkStock
local pasteArmed=false
local themeNames={teal="Dark teal",classic="Classic gold",contrast="High contrast",wow="Classic WoW",class="Class colored"}
local themeNext={teal="classic",classic="contrast",contrast="wow",wow="class",class="teal"}
local palettes={
    teal={
        bg={0.075,0.085,0.10,1}, card={0.12,0.135,0.15,1},
        hover={0.19,0.23,0.25,1}, edge={0.25,0.29,0.31,1},
        teal={0.20,0.66,0.58,1}, active={0.12,0.35,0.32,1},
        text={0.94,0.96,0.96,1}, muted={0.68,0.73,0.76,1},
        amber={1,0.78,0.40,1}, outline={0,0,0,0}, onHex="6de0bd", offHex="b3bbc1",
    },
    classic={
        bg={0.12,0.09,0.06,1}, card={0.22,0.17,0.10,1},
        hover={0.36,0.26,0.10,1}, edge={0.56,0.37,0.12,1},
        teal={1,0.78,0.35,1}, active={0.48,0.20,0.09,1},
        text={1,0.93,0.76,1}, muted={0.85,0.75,0.59,1},
        amber={1,0.52,0.27,1}, outline={0.66,0.46,0.17,1}, onHex="ffd77a", offHex="d4c2a4",
    },
    contrast={
        bg={0.015,0.025,0.045,1}, card={0.07,0.11,0.18,1},
        hover={0.17,0.29,0.45,1}, edge={0.44,0.63,0.82,1},
        teal={0.51,0.83,1,1}, active={0.10,0.29,0.57,1},
        text={1,1,1,1}, muted={0.82,0.91,1,1},
        amber={1,0.86,0.35,1}, outline={0.44,0.63,0.82,1}, onHex="82d4ff", offHex="d1e8ff",
    },
    wow={
        bg={0.075,0.055,0.035,1}, card={0.10,0.073,0.045,0.95},
        hover={0.35,0.21,0.10,1}, edge={0.48,0.32,0.16,1},
        teal={1,0.82,0.28,1}, active={0.38,0.12,0.06,1},
        text={1,0.96,0.84,1}, buttonText={1,0.82,0,1}, title={1,0.82,0,1},
        muted={0.80,0.75,0.65,1}, amber={1,0.70,0.32,1},
        outline={0.62,0.43,0.20,1}, onHex="ffdb62", offHex="c7bfa8",
    },
}

local function component(v)
    return ordinary(v) and type(v)=="number" and v==v and v>=0 and v<=1
end
local function classRGB(c)
    if ordinary(c) and type(c)=="table" and component(c.r) and component(c.g) and component(c.b) then
        return c.r,c.g,c.b
    end
end
local function classPalette()
    local class=str(api.Class())
    local candidate=class and C_ClassColor and safe(C_ClassColor.GetClassColor,class)
    local r,g,b=classRGB(candidate)
    if not r and type(class)=="string" and RAID_CLASS_COLORS then
        r,g,b=classRGB(RAID_CLASS_COLORS[class])
    end
    if not r then return palettes.teal end

    local function tint(base,strength)
        return {base+r*strength,base+g*strength,base+b*strength,1}
    end
    -- Keep large surfaces dark and small text bright even for darker class
    -- colors (for example shaman blue). Only decorative accents use raw RGB.
    local accent=tint(0.54,0.46)
    return {
        bg=tint(0.035,0.085), card=tint(0.07,0.12),
        hover=tint(0.13,0.22), edge=tint(0.16,0.58),
        teal=accent, stripe={r,g,b,1}, active=tint(0.09,0.26),
        text={0.97,0.97,0.97,1}, title=accent, muted=tint(0.72,0.15),
        amber={1,0.79,0.43,1}, outline=tint(0.10,0.75),
        onHex=string.format("%02x%02x%02x",math.floor(accent[1]*255+0.5),
            math.floor(accent[2]*255+0.5),math.floor(accent[3]*255+0.5)),
        offHex="d0d4da",
    }
end

local activeTheme="teal"
local colors=palettes.teal
local textStyles,textureStyles,nativeSurfaces,nativeButtons={},{},{},{}
local function paletteColor(c)
    if c=="good" then return {0.50,0.94,0.57,1} end
    return colors[c] or (c=="stripe" and colors.teal) or colors.text
end
local function color(o,c)
    textStyles[o]=c; o:SetTextColor(unpack(paletteColor(c)))
end
local function fill(o,c)
    textureStyles[o]=c; o:SetColorTexture(unpack(paletteColor(c)))
end

-- Built-in game art, not a reskinned copy of another addon's UI.
-- Native backdrops are optional: retain the opaque palette on clients
-- where the backdrop template is not available.
local classicBackdrop={
    bgFile="Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile="Interface\\DialogFrame\\UI-DialogBox-Border",
    tile=true, tileSize=32, edgeSize=18,
    insets={left=5,right=5,top=5,bottom=5},
}
local classicInputBackdrop={
    bgFile="Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",
    tile=true, tileSize=16, edgeSize=12,
    insets={left=3,right=3,top=3,bottom=3},
}
local function backdropTemplate()
    return BackdropTemplateMixin and "BackdropTemplate" or nil
end
local function styleSurface(s)
    local native=activeTheme=="wow" and type(s.frame.SetBackdrop)=="function"
    if native then
        s.frame:SetBackdrop(s.panel and classicBackdrop or classicInputBackdrop)
        if s.panel then s.frame:SetBackdropColor(1,1,1,1)
        else s.frame:SetBackdropColor(0.12,0.08,0.045,1) end
        s.frame:SetBackdropBorderColor(1,0.89,0.65,1)
    elseif s.native then
        s.frame:SetBackdrop(nil)
    end
    s.native=native
    for _,art in ipairs(s.flat) do art:SetShown(not native) end
end
local function addSurface(o,flat,panel)
    local s={frame=o,flat=flat,panel=panel}
    nativeSurfaces[#nativeSurfaces+1]=s
    styleSurface(s)
end

local nativeButtonArt={
    card="Interface\\Buttons\\UI-Panel-Button-Up",
    hover="Interface\\Buttons\\UI-Panel-Button-Up",
    active="Interface\\Buttons\\UI-Panel-Button-Down",
    bg="Interface\\Buttons\\UI-Panel-Button-Disabled",
}
local function styleButtonArt(b)
    local native=activeTheme=="wow"
    b.bg:SetShown(not native)
    local role=textureStyles[b.bg] or "card"
    local path=nativeButtonArt[role] or nativeButtonArt.card
    for _,t in ipairs(b.nativeArt) do
        t:SetShown(native)
        if native then t:SetTexture(path) end
    end
    b.nativeHighlight:SetShown(native and b:IsEnabled() and b.over==true)
end

local function applyTheme(theme)
    activeTheme=themeNames[theme] and theme or "teal"
    colors=activeTheme=="class" and classPalette() or palettes[activeTheme] or palettes.teal
    for o,c in pairs(textStyles) do o:SetTextColor(unpack(paletteColor(c))) end
    for o,c in pairs(textureStyles) do o:SetColorTexture(unpack(paletteColor(c))) end
    for _,s in ipairs(nativeSurfaces) do styleSurface(s) end
    for _,b in ipairs(nativeButtons) do styleButtonArt(b) end
end
local function box(parent,c,layer)
    local t=parent:CreateTexture(nil,layer or "BACKGROUND")
    t:SetAllPoints(parent); fill(t,c); return t
end
local function place(o,parent,x,y,w,h)
    o:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y); o:SetSize(w,h)
end
local function money(copper)
    if copper==nil then return "?" end
    local g=math.floor(copper/10000)
    local s=math.floor((copper%10000)/100)
    local c=copper%100
    if g>0 then return string.format("%dg %02ds %02dc",g,s,c) end
    if s>0 then return string.format("%ds %02dc",s,c) end
    return c.."c"
end
ER.FormatMoney=money
local function gold(copper)
    return (string.format("%.4f",copper/10000):gsub("0+$",""):gsub("%.$",""))
end
local function notify(text)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|cff49dfaaEasyRestock:|r "..text)
    end
end
local function label(parent,text,x,y,w,font)
    local f=parent:CreateFontString(nil,"OVERLAY",font or "GameFontHighlightSmall")
    f:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y); f:SetWidth(w)
    f:SetJustifyH("LEFT"); f:SetText(text or ""); color(f,"text")
    return f
end
local function button(parent,text,x,y,w,h,primary)
    local b=CreateFrame("Button",nil,parent)
    place(b,parent,x,y,w,h)
    b.bg=box(b,primary and "active" or "card")
    -- Three pieces preserve the bevel/corners on both small paging buttons
    -- and wide purchase buttons. The classic client art occupies 80x22
    -- pixels of its 128x32 texture.
    local left=b:CreateTexture(nil,"ARTWORK")
    left:SetPoint("TOPLEFT"); left:SetPoint("BOTTOMLEFT"); left:SetWidth(8)
    left:SetTexCoord(0,8/128,0,22/32)
    local right=b:CreateTexture(nil,"ARTWORK")
    right:SetPoint("TOPRIGHT"); right:SetPoint("BOTTOMRIGHT"); right:SetWidth(8)
    right:SetTexCoord(72/128,80/128,0,22/32)
    local middle=b:CreateTexture(nil,"ARTWORK")
    middle:SetPoint("TOPLEFT",left,"TOPRIGHT"); middle:SetPoint("BOTTOMRIGHT",right,"BOTTOMLEFT")
    middle:SetTexCoord(8/128,72/128,0,22/32)
    b.nativeArt={left,middle,right}
    b.nativeHighlight=b:CreateTexture(nil,"ARTWORK",nil,1)
    b.nativeHighlight:SetAllPoints(b)
    b.nativeHighlight:SetTexture("Interface\\Buttons\\UI-Panel-Button-Highlight")
    b.nativeHighlight:SetTexCoord(0,80/128,0,22/32); b.nativeHighlight:SetBlendMode("ADD")
    nativeButtons[#nativeButtons+1]=b
    local fs=b:CreateFontString(nil,"OVERLAY","GameFontHighlight")
    fs:SetAllPoints(b); b:SetFontString(fs); b:SetText(text); color(fs,"buttonText")
    local function paint(self)
        fill(self.bg,not self:IsEnabled() and "bg" or self.over and "hover" or
            (self.active or primary) and "active" or "card")
        color(fs,self:IsEnabled() and "buttonText" or "muted")
        styleButtonArt(self)
    end
    b:SetScript("OnEnter",function(self) self.over=true; paint(self) end)
    b:SetScript("OnLeave",function(self) self.over=false; paint(self) end)
    b:SetScript("OnEnable",paint); b:SetScript("OnDisable",paint)
    b.paint=paint; paint(b)
    return b
end
local function edit(parent,x,y,w,h)
    local e=CreateFrame("EditBox",nil,parent,backdropTemplate())
    place(e,parent,x,y,w,h); addSurface(e,{box(e,"card")})
    e:SetFontObject(GameFontHighlight); color(e,"text"); e:SetAutoFocus(false)
    e:SetTextInsets(7,7,0,0)
    e:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    return e
end
local function sortedCustom()
    local ids={}
    for id in pairs(profile.custom) do ids[#ids+1]=id end
    table.sort(ids); return ids
end
local familyIcon={food=4540,water=159,ammo=2512}
local function targetRows()
    local rows={
        {key="food",name="Food",detail="Best usable tier",value=profile.targets.food},
        {key="water",name="Water",detail="Best usable tier",value=profile.targets.water},
        {key="ammo",name="Ammunition",detail="Matches your ranged weapon",value=profile.targets.ammo},
    }
    for _,r in ipairs(C.class[api.Class()] or {}) do
        rows[#rows+1]={key="r"..r.id,name=r.name,detail="Class reagent · level "..r.level,value=profile.reagents[r.id] or 0,id=r.id}
    end
    for _,id in ipairs(sortedCustom()) do
        local m=api.Item(id)
        rows[#rows+1]={key="c"..id,name=m and m.name or "Item #"..id,detail="Custom item · 0 removes it",value=profile.custom[id],id=id}
    end
    return rows
end
local function newDraft()
    -- Clear focus so a discarded or saved draft cannot display stale field text.
    if frame then
        for _,row in ipairs(frame.rows or {}) do row.input:ClearFocus() end
        if frame.capInput then frame.capInput:ClearFocus() end
        if frame.reserveInput then frame.reserveInput:ClearFocus() end
        if frame.warningInput then frame.warningInput:ClearFocus() end
    end
    draft={quantities={},cap=gold(profile.cap),reserve=gold(profile.reserve or 0),auto=profile.auto,ammo=profile.ammoMode,warning=tostring(profile.warningPercent)}
    dirty=false
end
local function changed()
    if updating or not draft or engine.running then return end
    dirty=true
    engine.attempted=true -- editing settings cancels this visit's auto attempt
    frame.save:SetEnabled(true); frame.discard:SetEnabled(true)
    frame.settingsStatus:SetText("Unsaved changes · Save targets to apply.")
    color(frame.settingsStatus,"amber")
end
local function saveDraft()
    if not draft or engine.running then return false end
    local g=tonumber(draft.cap)
    local cap=g and ordinary(g) and g==g and g>=0 and g<=C.maxCap/10000 and int(math.floor(g*10000+0.5),0,C.maxCap)
    if not cap then
        frame.settingsStatus:SetText("Enter a gold limit from 0 to 10000.")
        color(frame.settingsStatus,"amber"); return false
    end
    local r=tonumber(draft.reserve)
    local reserve=r and ordinary(r) and r==r and r>=0 and r<=C.maxCap/10000 and int(math.floor(r*10000+0.5),0,C.maxCap)
    if not reserve then
        frame.settingsStatus:SetText("Enter a gold reserve from 0 to 10000.")
        color(frame.settingsStatus,"amber");return false
    end
    local warning=int(tonumber(draft.warning),0,100)
    if warning==nil then
        frame.settingsStatus:SetText("Low-stock warning must be 0–100%.")
        color(frame.settingsStatus,"amber"); return false
    end
    local validated={}
    for key,raw in pairs(draft.quantities) do
        local n=int(tonumber(raw),0,C.maxTarget)
        if not n then
            frame.settingsStatus:SetText("Quantities must be whole numbers from 0 to "..C.maxTarget..".")
            color(frame.settingsStatus,"amber"); return false
        end
        validated[key]=n
    end
    -- All fields validated before any saved value is changed.
    for key,n in pairs(validated) do
        if key=="food" or key=="water" or key=="ammo" then profile.targets[key]=n
        elseif key:sub(1,1)=="r" then profile.reagents[tonumber(key:sub(2))]=n
        elseif key:sub(1,1)=="c" then
            local id=tonumber(key:sub(2)); profile.custom[id]=n>0 and n or nil
        end
    end
    profile.cap=cap; profile.reserve=reserve; profile.auto=draft.auto; profile.ammoMode=draft.ammo; profile.warningPercent=warning
    engine.attempted=true; newDraft(); refresh(); checkStock(true)
    frame.settingsStatus:SetText("Saved. Auto changes apply next merchant visit.")
    return true
end
local function closePanel()
    pendingPanelVisit=nil
    if dirty then notify("Unsaved targets discarded.") end
    draft=nil; dirty=false
    frame:Hide()
    if frame.vendorPicker then frame.vendorPicker:Hide() end
    if engine then
        engine.attempted=true
        if engine.running then engine:Stop("Panel closed.") end
    end
end
local function createUI()
    if frame then return frame end
    frame=CreateFrame("Frame","EasyRestockFrame",UIParent,backdropTemplate())
    frame:SetSize(WIDTH,405); frame:SetFrameStrata("LOW"); frame:SetClampedToScreen(true)
    frame:EnableMouse(true); frame:SetMovable(true)
    applyTheme(profile.theme)
    local background=box(frame,"bg")
    local line=frame:CreateTexture(nil,"ARTWORK"); place(line,frame,0,0,WIDTH,3); fill(line,"stripe")
    local leftEdge=frame:CreateTexture(nil,"ARTWORK")
    leftEdge:SetPoint("TOPLEFT",frame,"TOPLEFT",0,-3);leftEdge:SetPoint("BOTTOMLEFT",frame,"BOTTOMLEFT",0,0);leftEdge:SetWidth(2);fill(leftEdge,"outline")
    local rightEdge=frame:CreateTexture(nil,"ARTWORK")
    rightEdge:SetPoint("TOPRIGHT",frame,"TOPRIGHT",0,-3);rightEdge:SetPoint("BOTTOMRIGHT",frame,"BOTTOMRIGHT",0,0);rightEdge:SetWidth(2);fill(rightEdge,"outline")
    local bottomEdge=frame:CreateTexture(nil,"ARTWORK")
    bottomEdge:SetPoint("BOTTOMLEFT",frame,"BOTTOMLEFT");bottomEdge:SetPoint("BOTTOMRIGHT",frame,"BOTTOMRIGHT");bottomEdge:SetHeight(2);fill(bottomEdge,"outline")
    addSurface(frame,{background,line,leftEdge,rightEdge,bottomEdge},true)
    local header=CreateFrame("Frame",nil,frame); place(header,frame,0,3,WIDTH-45,39)
    header:EnableMouse(true); header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart",function()
        -- Stop tracking before StartMoving, not after, so dragging never fights the vendor.
        frame.userMoved=true; frame.docked=false; frame.anchorX=nil;frame.anchorY=nil
        updateDockLabel()
        frame:StartMoving()
    end)
    header:SetScript("OnDragStop",function() frame:StopMovingOrSizing() end)
    frame:SetScript("OnUpdate",function(self,elapsed)
        if not engine or not engine.open or self.userMoved or not self.docked then return end
        self.followElapsed=(self.followElapsed or 0)+elapsed
        if self.followElapsed<1/30 then return end
        self.followElapsed=0
        -- Only move when the actual screen-relative merchant coordinates changed.
        -- Invalid transient geometry never clears an already valid anchor.
        positionPanel(true)
    end)
    local title=label(header,"EasyRestock",13,10,250,"GameFontNormalLarge")
    color(title,"title")
    frame.close=button(frame,"×",WIDTH-38,8,28,28)
    frame.close:SetScript("OnClick",closePanel)
    frame.preview=button(frame,"Restock",12,44,112,28)
    frame.settings=button(frame,"Targets",130,44,112,28)
    frame.shopping=button(frame,"Shopping",248,44,114,28)
    frame.shopping:SetScript("OnClick",function() switch("shopping") end)
    frame.preview:SetScript("OnClick",function() switch("preview") end)
    frame.settings:SetScript("OnClick",function() switch("settings") end)
    frame.info=label(frame,"",13,80,348)
    if frame.info.SetMaxLines then frame.info:SetMaxLines(3) end
    frame.rows={}
    for i=1,ROWS do
        local row={}
        local y=119+(i-1)*35
        row.container=CreateFrame("Frame",nil,frame); place(row.container,frame,12,y,350,34)
        box(row.container,i%2==1 and "card" or "bg")
        row.icon=row.container:CreateTexture(nil,"ARTWORK");place(row.icon,row.container,3,2,30,30)
        row.icon:SetTexCoord(0.06,0.94,0.06,0.94)
        row.name=label(row.container,"",40,3,268,"GameFontHighlight")
        if row.name.SetMaxLines then row.name:SetMaxLines(1) end
        row.detail=label(row.container,"",40,19,268)
        color(row.detail,"muted")
        if row.detail.SetMaxLines then row.detail:SetMaxLines(1) end
        row.select=CreateFrame("CheckButton",nil,row.container,"UICheckButtonTemplate")
        place(row.select,row.container,318,3,28,28)
        row.select:SetScript("OnClick",function() if row.selectionKey then engine:ToggleSelection(row.selectionKey) end end)
        row.input=edit(row.container,265,3,77,28)
        row.input:SetNumeric(true); row.input:SetMaxLetters(5);row.input:SetJustifyH("CENTER")
        row.input:SetScript("OnTextChanged",function(self)
            if not updating and draft and row.key and mode=="settings" and not engine.running then
                draft.quantities[row.key]=self:GetText(); changed()
            end
        end)
        row.input:SetScript("OnEnterPressed",function(self) self:ClearFocus(); saveDraft() end)
        row.container:EnableMouse(true)
        row.container:SetScript("OnEnter",function(self)
            if GameTooltip and row.tooltip then
                GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
                local added=false
                if row.itemID and type(GameTooltip.SetItemByID)=="function" then
                    added=pcall(GameTooltip.SetItemByID,GameTooltip,row.itemID)
                elseif row.itemID and type(GameTooltip.SetHyperlink)=="function" then
                    added=pcall(GameTooltip.SetHyperlink,GameTooltip,"item:"..row.itemID)
                end
                if not added then GameTooltip:SetText(row.name:GetText(),1,1,1) end
                GameTooltip:AddLine(row.tooltip,0.8,0.85,0.85,true)
                GameTooltip:Show()
            end
        end)
        row.container:SetScript("OnLeave",function()
            if GameTooltip and GameTooltip:IsOwned(row.container) then GameTooltip:Hide() end
        end)
        frame.rows[i]=row
    end
    frame.prev=button(frame,"<",12,307,28,26)
    frame.next=button(frame,">",42,307,28,26)
    frame.page=label(frame,"",80,313,125)
    frame.prev:SetScript("OnClick",function() page=math.max(1,page-1);refresh() end)
    frame.next:SetScript("OnClick",function() page=page+1;refresh() end)
    frame.total=label(frame,"",13,344,348,"GameFontHighlight")
    frame.buy=button(frame,"Buy listed",12,374,182,30,true)
    frame.rescan=button(frame,"Refresh",198,374,80,30)
    frame.stop=button(frame,"Stop",282,374,80,30)
    frame.buy:SetScript("OnClick",function() if engine and shownPlan and not (EasyVendorSuite and EasyVendorSuite.active) then engine:Start(shownPlan.signature,false) end end)
    frame.rescan:SetScript("OnClick",refresh)
    frame.stop:SetScript("OnClick",function() engine:Stop("Stopped by player. Check bags for any in-flight purchase.") end)

    frame.ammo=button(frame,"Ammo: auto",218,307,144,26)
    frame.ammo:SetScript("OnClick",function()
        if engine.running then return end
        local modes={auto="arrows",arrows="bullets",bullets="auto"}
        draft.ammo=modes[draft.ammo] or "auto"; changed(); refresh()
    end)
    frame.capTitle=label(frame,"Limit (g)",13,348,62)
    frame.capInput=edit(frame,65,340,60,29); frame.capInput:SetMaxLetters(10)
    frame.capInput:SetScript("OnTextChanged",function(self)
        if not updating and draft and mode=="settings" and not engine.running then
            draft.cap=self:GetText(); changed()
        end
    end)
    frame.capInput:SetScript("OnEnterPressed",function(self) self:ClearFocus(); saveDraft() end)
    frame.reserveTitle=label(frame,"Reserve (g)",130,348,75)
    frame.reserveInput=edit(frame,207,340,64,29);frame.reserveInput:SetMaxLetters(10)
    frame.reserveInput:SetScript("OnTextChanged",function(self)
        if not updating and draft and mode=="settings" and not engine.running then draft.reserve=self:GetText();changed() end
    end)
    frame.reserveInput:SetScript("OnEnterPressed",function(self) self:ClearFocus();saveDraft() end)
    frame.auto=button(frame,"Auto: OFF",276,340,86,29)
    frame.auto:SetScript("OnClick",function()
        if engine.running then return end
        draft.auto=not draft.auto;changed();refresh()
    end)
    frame.customHint=label(frame,"Custom: drop item, paste link or ID.",13,380,246)
    color(frame.customHint,"muted")
    frame.custom=edit(frame,12,399,243,29);frame.custom:SetMaxLetters(256)
    frame.customAdd=button(frame,"Add item",259,399,103,29)
    local function addCustom(id)
        if engine.running or mode~="settings" or not draft then return end
        if not id then notify("Enter an item ID or paste an item link."); return end
        if C.OwnReagent(api.Class(),id) then notify("That reagent already has a class target."); return end
        local ids=sortedCustom()
        if not profile.custom[id] and #ids>=C.maxCustom then notify("Maximum custom targets reached."); return end
        -- Preserve edited fields and require Save targets for additions as well.
        local key="c"..id
        if not profile.custom[id] then
            draft.newItems=draft.newItems or {}
            local count=0; for _ in pairs(draft.newItems) do count=count+1 end
            if not draft.newItems[id] and count+#ids>=C.maxCustom then notify("Maximum custom targets reached."); return end
            draft.newItems[id]=true
        end
        draft.quantities[key]=draft.quantities[key] or tostring(profile.custom[id] or 5)
        frame.custom:SetText(""); frame.custom:ClearFocus(); changed()
        local rows=targetRows()
        local itemIndex=#rows
        if draft.newItems then
            local fresh={};for newID in pairs(draft.newItems) do fresh[#fresh+1]=newID end;table.sort(fresh)
            for i,newID in ipairs(fresh) do if newID==id then itemIndex=#rows+i end end
        end
        for i,r in ipairs(rows) do if r.key==key then itemIndex=i end end
        page=math.max(1,math.ceil(itemIndex/ROWS));refresh()
        return true
    end
    frame.vendor=button(frame,"Vendor list",260,370,102,25)
    local picker=CreateFrame("Frame",nil,frame,backdropTemplate())
    frame.vendorPicker=picker;picker:SetSize(350,248);picker:SetFrameStrata("LOW");picker:SetFrameLevel(frame:GetFrameLevel()+20)
    picker:SetPoint("TOPLEFT",frame,"TOPLEFT",12,-78);picker:SetClampedToScreen(true);picker:EnableMouse(true)
    addSurface(picker,{box(picker,"bg")},true)
    local pickerTitle=label(picker,"Choose a vendor item (adds draft only)",10,10,330)
    local pickerRows,offerPage,offers={},1,{}
    local function displayOffers()
        local pages=math.max(1,math.ceil(#offers/5));offerPage=math.max(1,math.min(offerPage,pages))
        for i,b in ipairs(pickerRows) do
            local offer=offers[(offerPage-1)*5+i]
            b.offer=offer;b:SetShown(offer~=nil)
            if offer then b:SetText(offer.name.." · "..money(offer.price).." / "..offer.pack) end
        end
        pickerTitle:SetText("Choose vendor item · "..offerPage.."/"..pages)
    end
    for i=1,5 do
        local b=button(picker,"",10,32+(i-1)*33,330,30)
        b:SetScript("OnClick",function(self)
            local old=self.offer
            local level=int(api.Level(),1,1000)
            local v=old and level and engine:Compatible() and engine:Offer(old.index,level)
            if not old or old.visit~=engine.visit or not v or v.id~=old.id or v.price~=old.price or v.pack~=old.pack then
                notify("Vendor list changed; reopen and review.");picker:Hide();return
            end
            if addCustom(v.id) then picker:Hide() end
        end)
        pickerRows[i]=b
    end
    button(picker,"<",10,199,60,30):SetScript("OnClick",function() offerPage=offerPage-1;displayOffers() end)
    button(picker,">",76,199,60,30):SetScript("OnClick",function() offerPage=offerPage+1;displayOffers() end)
    button(picker,"Close",240,199,100,30):SetScript("OnClick",function() picker:Hide() end)
    picker:Hide()
    frame.vendor:SetScript("OnClick",function()
        if not engine:Compatible() or mode~="settings" or engine.running then notify("Open a vendor to choose an item.");return end
        offers={};offerPage=1
        local level,n=int(api.Level(),1,1000),int(api.NumOffers(),0,1000)
        if level and n then
            for i=1,n do
                local v=engine:Offer(i,level)
                if v then v.visit=engine.visit;offers[#offers+1]=v end
            end
        end
        displayOffers();picker:Show()
    end)
    local function dropCustom()
        local kind,id=safe(GetCursorInfo)
        if not ordinary(kind) or kind~="item" then return false end
        id=itemID(id)
        if not id then notify("Only bag items can be added."); return false end
        if addCustom(id) then safe(ClearCursor); return true end
        return false
    end
    frame.customAdd:SetScript("OnClick",function()
        if safe(GetCursorInfo)=="item" then dropCustom();return end
        addCustom(itemID(frame.custom:GetText()))
    end)
    frame.customAdd:SetScript("OnReceiveDrag",dropCustom)
    frame.custom:SetScript("OnReceiveDrag",dropCustom)
    frame.custom:SetScript("OnMouseUp",function() if safe(GetCursorInfo)=="item" then dropCustom() end end)
    frame.custom:SetScript("OnEnterPressed",function() frame.customAdd:Click() end)
    frame.theme=button(frame,"Style: "..themeNames[profile.theme],12,437,186,29)
    frame.theme:SetScript("OnClick",function()
        profile.theme=themeNext[profile.theme] or "teal"
        applyTheme(profile.theme)
        frame.theme:SetText("Style: "..themeNames[profile.theme])
        frame.settingsStatus:SetText(dirty and "Style saved. Save targets to apply other changes." or "Style saved. Click again to try another.")
        color(frame.settingsStatus,dirty and "amber" or "muted")
    end)
    frame.dock=button(frame,"Follow vendor: ON",202,437,160,29)
    frame.dock:SetScript("OnClick",function()
        if frame.userMoved then
            frame.userMoved=false;frame.docked=true;frame.anchorX=nil;frame.anchorY=nil
            if engine.open then positionPanel(true) end
        else
            frame.userMoved=true;frame.docked=false;frame.anchorX=nil;frame.anchorY=nil
        end
        updateDockLabel()
    end)
    frame.profile=button(frame,"Profile: "..profile.activeProfile,12,475,150,29)
    frame.profile:SetScript("OnClick",function()
        if engine.running or engine.uncertain then return end
        if dirty then
            frame.settingsStatus:SetText("Save or discard before switching profile.")
            color(frame.settingsStatus,"amber");return
        end
        local current=1
        for i,name in ipairs(ER.ProfileNames) do if name==profile.activeProfile then current=i end end
        if ER.SwitchProfile(profile,ER.ProfileNames[current%#ER.ProfileNames+1],api.Class()) then
            engine.attempted=true; page=1;pasteArmed=false;frame.pasteProfile:SetText("Paste targets");newDraft();refresh();checkStock(true)
            frame.settingsStatus:SetText("Profile switched. Auto purchases are OFF.")
        end
    end)
    frame.warningTitle=label(frame,"Low stock %",169,484,121)
    frame.warningInput=edit(frame,298,475,64,29)
    frame.warningInput:SetNumeric(true);frame.warningInput:SetMaxLetters(3)
    frame.warningInput:SetScript("OnTextChanged",function(self)
        if not updating and draft and mode=="settings" and not engine.running then draft.warning=self:GetText();changed() end
    end)
    frame.warningInput:SetScript("OnEnterPressed",function(self) self:ClearFocus();saveDraft() end)
    frame.settingsStatus=label(frame,"",13,513,348)
    frame.save=button(frame,"Save targets",12,534,238,30,true)
    frame.discard=button(frame,"Discard",254,534,108,30)
    frame.save:SetScript("OnClick",saveDraft)
    frame.discard:SetScript("OnClick",function() newDraft();refresh() end)
    frame.copyProfile=button(frame,"Copy targets to alts",12,570,170,28)
    frame.copyProfile:SetScript("OnClick",function()
        if dirty or engine.running then notify("Save or discard edits first.");return end
        EasyRestockSharedDB={clipboard=ER.CopyProfile(profile)}
        pasteArmed=false;frame.pasteProfile:SetText("Paste targets")
        notify("Saved active targets to account clipboard.")
    end)
    frame.pasteProfile=button(frame,"Paste targets",188,570,174,28)
    frame.pasteProfile:SetScript("OnClick",function()
        if dirty or engine.running or engine.uncertain then notify("Finish or discard pending changes first.");return end
        if pasteArmed~=profile.activeProfile then pasteArmed=profile.activeProfile;frame.pasteProfile:SetText("Confirm overwrite");return end
        pasteArmed=false;frame.pasteProfile:SetText("Paste targets")
        if ER.PasteProfile(profile,EasyRestockSharedDB and EasyRestockSharedDB.clipboard,api.Class()) then
            engine.attempted=true;newDraft();refresh();checkStock(true)
            notify("Active targets copied. Auto purchases OFF.")
        else notify("Account clipboard is empty.") end
    end)
    frame:Hide(); return frame
end

updateDockLabel=function()
    if not frame or not frame.dock then return end
    frame.dock:SetText(frame.userMoved and "Follow vendor: OFF" or "Follow vendor: ON")
    frame.dock.active=not frame.userMoved;frame.dock:paint()
end

switch=function(newMode)
    if mode=="settings" and newMode~="settings" and dirty then
        frame.settingsStatus:SetText("Save or discard your changes before leaving Targets.")
        color(frame.settingsStatus,"amber"); return
    end
    if newMode=="settings" and mode~="settings" then newDraft();engine.attempted=true end
    if newMode=="settings" and not draft then newDraft() end
    if newMode~=mode then page=1;pasteArmed=false;frame.pasteProfile:SetText("Paste targets");frame.vendorPicker:Hide() end
    mode=newMode; refresh()
end
local function draftRows()
    local rows=targetRows()
    local fresh={}
    for id in pairs(draft.newItems or {}) do fresh[#fresh+1]=id end
    table.sort(fresh)
    for _,id in ipairs(fresh) do
        local m=api.Item(id)
        rows[#rows+1]={key="c"..id,name=m and m.name or "Item #"..id,detail="Custom item · 0 removes it",value=5,id=id}
    end
    return rows
end
local function vendorTip(item)
    local v=item.vendor
    if not v then return "" end
    local suffix=v.zone and (" / "..v.zone) or ""
    if v.x and v.y then suffix=suffix..string.format(" (%.1f, %.1f)",v.x/10,v.y/10) end
    local different=item.vendorID and item.id~=item.vendorID and (" for item #"..item.vendorID) or ""
    return "\nLast observed vendor"..different..": "..v.name..suffix.." (availability not guaranteed)."
end
refresh=function()
    if not frame or not engine or not frame:IsShown() then return end
    local settings=mode=="settings"
    local shopping=mode=="shopping"
    local rows
    local advisory=settings and engine:StockRows(true) or nil
    if settings then
        if not draft then newDraft() end
        rows=draftRows()
        frame.info:SetText("Keep this many in your bags. 0 disables a target or low-stock warning. Save changes to apply.")
    elseif shopping then
        shownPlan=nil;rows=engine:ShoppingList()
        for _,r in ipairs(rows) do r.units=0;r.cost=0;r.status=r.need and ("Need "..r.need) or "Stock unknown" end
        frame.info:SetText("Advisory: missing usable supplies in bags. Open a vendor for buyable offers.")
    else
        local raw=engine:Plan()
        shownPlan=raw
        rows={}
        for _,r in ipairs(raw.rows) do if r.target>0 then rows[#rows+1]=r end end
        local msg=raw.reason or engine.message
        if engine.running then msg=engine.message or "Restocking…" end
        if not msg then
            msg=#rows==0 and "No active targets. Open Targets to choose supplies."
                or #raw.actions==0 and "Nothing to buy here. Review item status or your targets."
                or "Tick items to buy this visit. Review selected total."
        end
        frame.info:SetText((profile.auto and "|cff"..colors.onHex.."Auto ON|r" or "|cff"..colors.offHex.."Auto OFF|r").." · "..profile.activeProfile.." · Limit "..money(profile.cap).." / Reserve "..money(profile.reserve or 0).."\n"..msg)
    end
    local pages=math.max(1,math.ceil(#rows/ROWS))
    page=math.max(1,math.min(page,pages))
    local visible=math.max(1,math.min(ROWS,#rows-(page-1)*ROWS))
    -- Footer follows the visible rows (no giant empty list on short targets).
    local shift=8+(ROWS-visible)*35
    local function move(o,x,y)
        o:ClearAllPoints();o:SetPoint("TOPLEFT",frame,"TOPLEFT",x,-(y-shift))
    end
    for _,v in ipairs({
        {frame.prev,12,307},{frame.next,42,307},{frame.page,80,313},
        {frame.total,13,344},{frame.buy,12,374},{frame.rescan,198,374},{frame.stop,282,374},
        {frame.ammo,218,307},{frame.capTitle,13,348},{frame.capInput,65,340},{frame.auto,276,340},
        {frame.reserveTitle,130,348},{frame.reserveInput,207,340},
        {frame.customHint,13,380},{frame.custom,12,399},{frame.customAdd,259,399},{frame.vendor,260,370},
        {frame.theme,12,437},{frame.dock,202,437},
        {frame.profile,12,475},{frame.warningTitle,169,484},{frame.warningInput,298,475},
        {frame.settingsStatus,13,513},{frame.save,12,534},{frame.discard,254,534},{frame.copyProfile,12,570},{frame.pasteProfile,188,570},
    }) do move(v[1],v[2],v[3]) end
    frame:SetSize(WIDTH,(settings and 610 or 416)-shift)
    frame.preview.active=not settings and not shopping;frame.preview:paint();frame.shopping.active=shopping;frame.shopping:paint()
    frame.settings.active=settings;frame.settings:paint(); frame.settings:SetEnabled(not engine.running)
    frame.page:SetText(string.format("%d–%d / %d",#rows>0 and (page-1)*ROWS+1 or 0,math.min(page*ROWS,#rows),#rows))
    frame.prev:SetEnabled(page>1); frame.next:SetEnabled(page<pages)
    updating=true
    for i,row in ipairs(frame.rows) do
        local item=rows[(page-1)*ROWS+i]
        local nextKey=settings and item and item.key or nil
        if row.key~=nextKey and row.input:HasFocus() then row.input:ClearFocus() end
        row.key=nextKey
        row.selectionKey=item and not settings and not shopping and item.selectable and item.key or nil
        row.select:SetShown(row.selectionKey~=nil)
        row.select:SetEnabled(row.selectionKey~=nil and not engine.running and not (EasyVendorSuite and EasyVendorSuite.active))
        row.select:SetChecked(item and item.selected==true or false)
        row.itemID=nil;row.tooltip=nil
        row.container:SetShown(item~=nil)
        row.input:SetShown(item~=nil and settings)
        if item then
            local stock=advisory and advisory[item.key]
            local actual=item.id or stock and stock.id
            local fallback=familyIcon[item.key]
            if item.key=="ammo" and ((draft and draft.ammo=="bullets") or profile.ammoMode=="bullets") then fallback=2516 end
            row.itemID=actual
            row.icon:SetTexture(api.Icon(actual or fallback) or "Interface\\Icons\\INV_Misc_QuestionMark")
            if settings then
                row.name:SetWidth(216);row.name:SetText(item.name)
                local current=stock and stock.count or (item.id and engine:Count(item.id))
                local target=int(tonumber(draft.quantities[item.key] or item.value),0,C.maxTarget)
                row.detail:SetWidth(216);row.detail:SetText("Have "..(current~=nil and current or "?").." / "..(target or "?").."  |  "..item.detail)
                color(row.detail,target and target>0 and current~=nil and (current>=target and "good" or "amber") or "muted")
                row.tooltip=item.detail.." · Set a quantity to keep in your bags."..(stock and vendorTip(stock) or "")
                if not row.input:HasFocus() then row.input:SetText(draft.quantities[item.key] or tostring(item.value)) end
                row.input:SetEnabled(not engine.running)
            else
                row.name:SetWidth(row.selectionKey and 270 or 302);row.detail:SetWidth(row.selectionKey and 270 or 302)
                local name=item.name and (item.label==item.name and item.name or item.label.." · "..item.name) or item.label
                row.name:SetText(name)
                local stock=(item.count==nil and "?" or item.count).." / "..item.target
                local detail=item.units>0 and ("Have "..stock.."  |  +"..item.units.."  |  "..money(item.cost))
                    or ("Have "..stock.."  |  "..(item.status or "Not available here"))
                if item.units>0 and item.status and item.status:find("^Partial") then detail=detail.."  |  Partial" end
                if shopping and item.vendor then detail=detail.." · "..item.vendor.name end
                row.detail:SetText(detail);color(row.detail,item.count~=nil and (item.count>=item.target and "good" or "amber") or "muted")
                row.tooltip=detail.." | "..(item.status or "")..vendorTip(item)
            end
        end
    end
    frame.total:SetShown(not settings); for _,w in ipairs({frame.buy,frame.rescan,frame.stop}) do w:SetShown(not settings and not shopping) end
    for _,w in ipairs({frame.capTitle,frame.capInput,frame.reserveTitle,frame.reserveInput,frame.auto,frame.ammo,frame.customHint,frame.custom,frame.customAdd,frame.vendor,frame.copyProfile,frame.pasteProfile,frame.theme,frame.dock,frame.profile,frame.warningTitle,frame.warningInput,frame.settingsStatus,frame.save,frame.discard}) do w:SetShown(settings) end
    if settings then
        if not frame.capInput:HasFocus() then frame.capInput:SetText(draft.cap) end
        if not frame.reserveInput:HasFocus() then frame.reserveInput:SetText(draft.reserve) end
        frame.reserveInput:SetEnabled(not engine.running)
        frame.auto:SetText("Auto: "..(draft.auto and "ON" or "OFF"))
        frame.auto.active=draft.auto;frame.auto:paint()
        frame.ammo:SetText("Ammo: "..draft.ammo)
        frame.theme:SetText("Style: "..themeNames[profile.theme]);updateDockLabel()
        frame.profile:SetText("Profile: "..profile.activeProfile)
        frame.profile:SetEnabled(not engine.running and not engine.uncertain)
        if not frame.warningInput:HasFocus() then frame.warningInput:SetText(draft.warning) end
        frame.warningInput:SetEnabled(not engine.running)
        frame.settingsStatus:SetText(dirty and "Unsaved changes · Save targets to apply." or "Auto buys only on future visits, within your limit.")
        color(frame.settingsStatus,dirty and "amber" or "muted")
        for _,w in ipairs({frame.auto,frame.ammo,frame.capInput,frame.custom,frame.customAdd,frame.vendor,frame.copyProfile,frame.pasteProfile}) do w:SetEnabled(not engine.running) end
        frame.save:SetEnabled(dirty and not engine.running)
        frame.discard:SetEnabled(dirty and not engine.running)
    elseif shopping then
        frame.total:SetText("Session: "..engine.sessionUnits.." items / "..money(engine.sessionCost))
    else
        frame.total:SetText("Selected "..money(shownPlan.total).."  ·  Visit spent "..money(engine.reserved))
        frame.buy:SetText(#shownPlan.actions>0 and "Buy selected ("..#shownPlan.actions..")" or "Nothing to buy")
        frame.buy:SetEnabled(not engine.running and not (EasyVendorSuite and EasyVendorSuite.active) and #shownPlan.actions>0)
        frame.stop:SetEnabled(engine.running)
    end
    updating=false
end
local function finite(value)
    return ordinary(value) and type(value)=="number" and value==value and math.abs(value)<math.huge
end
positionPanel=function(requireMerchant)
    if frame.userMoved then return true end
    -- Anchor to UIParent only: avoid reciprocal anchors with merchant skins.
    local rootScale=safe(UIParent.GetEffectiveScale,UIParent)
    local merchantScale=MerchantFrame and safe(MerchantFrame.GetEffectiveScale,MerchantFrame)
    local right=MerchantFrame and safe(MerchantFrame.GetRight,MerchantFrame)
    local left=MerchantFrame and safe(MerchantFrame.GetLeft,MerchantFrame)
    local top=MerchantFrame and safe(MerchantFrame.GetTop,MerchantFrame)
    local bottom=MerchantFrame and safe(MerchantFrame.GetBottom,MerchantFrame)
    local width=safe(UIParent.GetWidth,UIParent)
    local height=safe(UIParent.GetHeight,UIParent)
    if api.Visible() and finite(rootScale) and rootScale>0 and finite(merchantScale) and merchantScale>0
        and finite(right) and finite(left) and right>left and finite(top) and finite(bottom) and top>bottom
        and finite(width) and width>0 and finite(height) and height>0 then
        local ratio=merchantScale/rootScale
        local x=right*ratio+8
        if not finite(x) or not finite(top*ratio) or not finite(left*ratio) then return false end
        if x+WIDTH>width and left*ratio-WIDTH-8>=0 then x=left*ratio-WIDTH-8 end
        x=math.max(0,math.min(x,width-WIDTH))
        -- Root-relative screen coordinates are independent of any merchant skin.
        -- Keep a stable anchor unless the merchant actually moved/scaled.
        local y=math.min(height,top*ratio)
        frame.docked=true
        if frame.anchorX~=x or frame.anchorY~=y then
            frame:ClearAllPoints()
            frame:SetPoint("TOPLEFT",UIParent,"BOTTOMLEFT",x,y)
            frame.anchorX=x;frame.anchorY=y
        end
        return true
    end
    if requireMerchant then return false end
    -- The centered fallback is only for a deliberate slash-command open.
    frame.docked=false;frame.anchorX=nil;frame.anchorY=nil
    frame:ClearAllPoints()
    frame:SetPoint("CENTER",UIParent,"CENTER")
    return true
end
local function showPanel(which)
    if dirty then notify("Unsaved targets discarded.") end
    pasteArmed=false;frame.pasteProfile:SetText("Paste targets");frame.vendorPicker:Hide()
    draft=nil; dirty=false; mode=nil;page=1
    frame:Show(); switch(which or "preview")
end
local function openPanel(which)
    pendingPanelVisit=nil
    createUI()
    if not positionPanel(false) then return end
    showPanel(which)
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

-- Merchant skins can finish their layout after MERCHANT_SHOW. Never show a
-- temporary centered panel; retry the hidden panel for up to one second.
local function openVendorPanel(visit,tries)
    if not engine or not engine.open or engine.visit~=visit or pendingPanelVisit~=visit then return end
    if positionPanel(true) then
        pendingPanelVisit=nil
        showPanel("preview")
        -- Keep the original data-settling delay for auto restocking, without
        -- repositioning the visible panel. Do not start auto while it is hidden.
        if api.After then
            api.After(0.5,function()
                if engine.visit==visit and engine.open then refresh(); if not (EasyVendorSuite and EasyVendorSuite:Enabled()) then startAuto(visit,1) end end
            end)
        end
    elseif tries<10 and api.After then
        api.After(0.1,function() openVendorPanel(visit,tries+1) end)
    else
        pendingPanelVisit=nil
        engine.attempted=true
        notify("Merchant layout unavailable. Open EasyRestock with /er preview.")
    end
end

local warned={}
checkStock=function(reset)
    if reset then warned={} end
    if not engine then return end
    local low=engine:LowStock()
    local labels={}
    for key,v in pairs(low) do
        if not warned[key] then labels[#labels+1]=v.label.." "..v.count.."/"..v.target end
    end
    warned=low
    if #labels>0 then table.sort(labels);notify("Low stock: "..table.concat(labels,", ")) end
end

local events=CreateFrame("Frame")
ER.EventFrame=events
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("MERCHANT_SHOW")
events:RegisterEvent("MERCHANT_CLOSED")
events:RegisterEvent("MERCHANT_UPDATE")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_LEVEL_UP")
events:RegisterEvent("PLAYER_MONEY")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:SetScript("OnEvent",function(_,event,arg)
    if event=="ADDON_LOADED" and arg==addon then
        profile=ER.NormalizeDatabase(EasyRestockDB,api.Class())
        EasyRestockDB=profile
        if type(EasyRestockSharedDB)~="table" then EasyRestockSharedDB={} end
        engine=E.New(api,profile,function() refresh() end)
        ER.Instance=engine
        SLASH_EASYRESTOCK1="/er"; SLASH_EASYRESTOCK2="/easyrestock"
        SlashCmdList.EASYRESTOCK=function(command)
            if command=="session" then
                notify("Confirmed session: "..engine.sessionUnits.." items, "..engine.sessionOrders.." purchases, "..money(engine.sessionCost)..".")
                return
            end
            if command=="resetpending" then
                if engine:ClearUncertain() then notify("Previous purchase acknowledged. Verify bags and review the preview.") end
                return
            end
            if engine.running then engine:Stop("Stopped by player.") end
            if engine.open then engine.attempted=true end
            openPanel(command=="shopping" and "shopping" or command=="preview" and "preview" or "settings")
        end
    elseif engine and event=="MERCHANT_SHOW" then
        if not engine:Open() then return end
        createUI()
        frame:Hide()
        if not frame.userMoved then frame.anchorX=nil;frame.anchorY=nil;frame.docked=false end
        pendingPanelVisit=engine.visit
        openVendorPanel(engine.visit,0)
    elseif engine and event=="MERCHANT_CLOSED" then
        engine:Close()
        if frame then closePanel() end
    elseif engine and event=="PLAYER_REGEN_DISABLED" then
        engine.attempted=true
        if engine.running then engine:Stop("Combat began. Stopped.") end
        refresh()
    elseif engine and (event=="BAG_UPDATE_DELAYED" or event=="PLAYER_ENTERING_WORLD" or event=="PLAYER_LEVEL_UP" or event=="GET_ITEM_INFO_RECEIVED") then
        checkStock()
        refresh()
    elseif engine and engine.open and (event=="MERCHANT_UPDATE" or event=="BAG_UPDATE_DELAYED" or
        event=="PLAYER_MONEY" or event=="GET_ITEM_INFO_RECEIVED") then refresh()
    end
end)

function ER.RunCoordinated(done)
    local visit=engine and engine.visit
    local function attempt(tries)
        if not engine or not engine.open or engine.visit~=visit or not EasyVendorSuite.active then done(false,0);return end
        if not profile.auto or engine.attempted then done(true,0);return end
        if not engine:Compatible() then done(false,0);return end
        local plan=engine:Plan()
        if (plan.loading or not frame or not frame:IsShown()) and tries<6 and api.After then
            api.After(0.25,function() attempt(tries+1) end);return
        end
        if plan.loading or engine.uncertain or not frame or not frame:IsShown() then done(false,0);return end
        if #plan.actions==0 then engine.attempted=true;done(true,0);return end
        engine.suiteBefore=engine.sessionCost
        engine.suiteDone=done
        if not engine:Start(plan.signature,true) then engine.suiteDone=nil;done(false,0) end
    end
    attempt(0)
end
function ER.RefreshPanel() refresh() end
