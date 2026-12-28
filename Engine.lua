-- Pure planning and fail-closed asynchronous purchase engine.
-- Engine depends only on the supplied client adapter and profile.
local _, ER = ...
local C = ER.Catalog
local E = {}
ER.Engine = E
E.__index = E

local function ordinary(v)
    if type(issecretvalue) == "function" then
        local ok, secret = pcall(issecretvalue, v)
        if not ok or secret then return false end
    end
    return true
end
ER.Ordinary = ordinary

local function int(v, lo, hi)
    if not ordinary(v) or type(v) ~= "number" or v ~= v or
       v ~= math.floor(v) or v < lo or v > hi then
        return nil
    end
    return v
end
ER.Int = int

local function str(v)
    return ordinary(v) and type(v) == "string" and v ~= "" and v or nil
end
ER.String = str

function ER.SafeCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a,b,c,d,e,f,g,h,i,j,k,l,m,n,o = pcall(fn, ...)
    if not ok then return nil end
    return a,b,c,d,e,f,g,h,i,j,k,l,m,n,o
end
local safe = ER.SafeCall

function ER.NormalizeProfile(raw, class)
    local p = C.Defaults(class)
    if type(raw) ~= "table" then return p end
    p.auto = raw.auto == true
    p.cap = int(raw.cap, 0, C.maxCap) or p.cap
    -- Older profiles lack reserve. Invalid saved reserves disable auto and
    -- retain the highest configurable reserve until a manual review.
    p.reserve = raw.reserve == nil and 0 or (int(raw.reserve, 0, C.maxCap) or C.maxCap)
    if raw.reserve~=nil and not int(raw.reserve,0,C.maxCap) then p.auto=false end
    if ordinary(raw.theme) and (raw.theme=="teal" or raw.theme=="classic" or raw.theme=="contrast"
        or raw.theme=="wow" or raw.theme=="class") then
        p.theme=raw.theme
    end
    if raw.ammoMode == "arrows" or raw.ammoMode == "bullets" or raw.ammoMode == "auto" then
        p.ammoMode = raw.ammoMode
    end
    for key, default in pairs(p.targets) do
        local value = type(raw.targets) == "table" and raw.targets[key]
        p.targets[key] = int(value, 0, C.maxTarget) or default
    end
    if type(raw.reagents) == "table" then
        for _, entry in ipairs(C.class[class] or {}) do
            p.reagents[entry.id] = int(raw.reagents[entry.id], 0, C.maxTarget) or 0
        end
    end
    if type(raw.custom) == "table" then
        local ids = {}
        for id, quantity in pairs(raw.custom) do
            if int(id, 1, 2147483647) and int(quantity, 1, C.maxTarget) and not C.OwnReagent(class, id) then
                ids[#ids+1] = id
            end
        end
        table.sort(ids)
        for i=1,math.min(#ids,C.maxCustom) do p.custom[ids[i]] = raw.custom[ids[i]] end
    end
    return p
end

-- Profile targets are character-local. The active profile retains the legacy
-- top-level shape so existing settings migrate without changing quantities.
ER.ProfileNames={"Leveling","Raid","PvP"}
local function snapshot(p)
    local r={targets={},reagents={},custom={},ammoMode=p.ammoMode}
    for _,k in ipairs({"targets","reagents","custom"}) do
        for id,v in pairs(p[k]) do r[k][id]=v end
    end
    return r
end
local categories={food=true,water=true,arrows=true,bullets=true}
local function vendorRecord(v)
    if not ordinary(v) or type(v)~="table" or not str(v.name) or #v.name>120 then return nil end
    local zone=str(v.zone)
    local x,y=int(v.x,0,1000),int(v.y,0,1000)
    return {name=v.name,zone=zone and #zone<=120 and zone or nil,
        x=x and y and x or nil,y=x and y and y or nil,
        category=ordinary(v.category) and categories[v.category] and v.category or nil,
        seen=int(v.seen,0,10000000000) or 0}
end
local function pruneVendors(history)
    local ids={}; for id in pairs(history) do ids[#ids+1]=id end
    table.sort(ids,function(a,b)
        local va,vb=history[a],history[b]
        if va.seen~=vb.seen then return va.seen>vb.seen end
        return a<b
    end)
    for i=151,#ids do history[ids[i]]=nil end
end
function ER.NormalizeDatabase(raw,class)
    local p=ER.NormalizeProfile(raw,class)
    p.vendorSuite=type(raw)=="table" and raw.vendorSuite==true or false
    p.activeProfile="Leveling"
    p.warningPercent=0
    p.profiles={}
    p.vendorHistory={}
    if type(raw)=="table" and type(raw.vendorHistory)=="table" then
        for id,v in pairs(raw.vendorHistory) do
            if int(id,1,2147483647) then p.vendorHistory[id]=vendorRecord(v) end
        end
        pruneVendors(p.vendorHistory)
    end
    if type(raw)=="table" then
        p.warningPercent=int(raw.warningPercent,0,100) or 0
        for _,name in ipairs(ER.ProfileNames) do
            if raw.activeProfile==name then p.activeProfile=name end
        end
    end
    for _,name in ipairs(ER.ProfileNames) do
        if name~=p.activeProfile then
            local saved=type(raw)=="table" and type(raw.profiles)=="table" and raw.profiles[name]
            local candidate=ER.NormalizeProfile(type(saved)=="table" and saved or nil,class)
            if type(saved)~="table" then
                local factor=name=="Raid" and 2 or name=="PvP" and 1.5 or 1
                for _,key in ipairs({"food","water","ammo"}) do
                    candidate.targets[key]=math.floor(candidate.targets[key]*factor)
                end
            end
            p.profiles[name]=snapshot(candidate)
        end
    end
    return p
end
function ER.SwitchProfile(p,name,class)
    if name==p.activeProfile or type(p.profiles[name])~="table" then return false end
    local nextProfile=snapshot(ER.NormalizeProfile(p.profiles[name],class))
    p.profiles[p.activeProfile]=snapshot(p)
    p.profiles[name]=nil
    for _,k in ipairs({"targets","reagents","custom","ammoMode"}) do p[k]=nextProfile[k] end
    p.activeProfile=name
    -- A new set of targets must not inherit automatic spending authorization.
    p.auto=false
    return true
end

-- A profile clipboard contains target values only, never automatic spending authorization.
function ER.CopyProfile(p)
    return snapshot(p)
end
function ER.PasteProfile(p,source,class)
    if type(source)~="table" or type(source.targets)~="table" then return false end
    local nextProfile=snapshot(ER.NormalizeProfile(source,class))
    for _,k in ipairs({"targets","reagents","custom","ammoMode"}) do p[k]=nextProfile[k] end
    p.auto=false
    return true
end

function E.New(adapter, profile, onChange)
    return setmetatable({
        api=adapter, profile=profile, onChange=onChange or function() end,
        visit=0, open=false, attempted=false, reserved=0,
        running=false, excluded={}, token=0, sessionCost=0, sessionUnits=0, sessionOrders=0,
    }, E)
end

function E:Notify() safe(self.onChange,self) end

function E:Compatible()
    return self.open and safe(self.api.Visible) == true and safe(self.api.InCombat) == false
end

function E:Open()
    if self.open then return false end
    self.token = self.token + 1
    self.visit = self.visit + 1
    self.open, self.attempted, self.running = true, false, false
    self.reserved, self.pending, self.queue = 0, nil, nil
    self.message = nil
    self.excluded={}
    self:Notify()
    return true
end

function E:Stop(message,success)
    if self.pending then
        self.uncertain={id=self.pending.id,before=self.pending.before,units=self.pending.units,beforeMoney=self.pending.beforeMoney,cost=self.pending.cost}
        message=(message or "Stopped.").." Previous purchase unconfirmed; verify bags before retry."
    end
    self.token = self.token + 1
    self.running, self.pending, self.queue = false, nil, nil
    self.message = message
    self:Notify()
    local done=self.suiteDone;self.suiteDone=nil
    if done then done(success==true,self.sessionCost-(self.suiteBefore or self.sessionCost)) end
end

function E:ClearUncertain()
    if self.running then return false end
    self.uncertain=nil; self.attempted=true
    self.message="Previous purchase acknowledged. Review a new preview."
    self:Notify(); return true
end

function E:Close()
    self.open = false
    self:Stop("Merchant closed.")
end

local function compareRank(a,b)
    if a.minLevel ~= b.minLevel then return a.minLevel > b.minLevel end
    return a.itemLevel > b.itemLevel
end

local function sameOrBetter(a,b)
    return a.minLevel == b.minLevel and a.itemLevel == b.itemLevel or compareRank(a,b)
end

local function metadata(api,id)
    local m = safe(api.Item, id)
    if type(m) ~= "table" or not str(m.name) or not int(m.minLevel,0,1000) or
        not int(m.itemLevel,0,100000) or not int(m.classID,0,10000) or
        not int(m.subclassID,0,10000) then return nil end
    return m
end

function E:Offer(index, level)
    local v = safe(self.api.Offer,index)
    if type(v) ~= "table" or not ordinary(v) then return nil,true,"Vendor data loading" end
    local id=int(v.id,1,2147483647)
    if not str(v.name) or not int(v.price,1,2147483647) or not int(v.pack,1,100000) or
        not int(v.stock,-1,100000000) or not int(v.maxUnits,1,1000000) or v.maxUnits<v.pack then
        return nil,false,"Invalid vendor price / pack / stock",id
    end
    if not ordinary(v.extended) or v.extended~=false or not ordinary(v.currency) or v.currency~=nil
        or not ordinary(v.spellID) or v.spellID~=nil then return nil,false,"Non-gold or extended cost",id end
    if not ordinary(v.questStart) or v.questStart~=false then return nil,false,"Quest item / unknown safety",id end
    if not ordinary(v.purchasable) or v.purchasable~=true or not ordinary(v.usable) or v.usable~=true then
        return nil,false,"Cannot buy or use item",id
    end
    if v.stock ~= -1 and v.stock < v.pack then return nil,false,"Vendor sold out",id end
    -- Readable non-item or ineligible offers do not block valid auto plans.
    if not id then return nil,true,"Item data loading" end
    local m=metadata(self.api,id)
    if not m then return nil,true,"Item data loading",id end
    if m.minLevel>level then return nil,false,"Required level too high",id end
    return {
        id=id,name=m.name,index=index,price=v.price,pack=v.pack,
        stock=v.stock,maxUnits=v.maxUnits,minLevel=m.minLevel,
        itemLevel=m.itemLevel,category=C.Category(id,m.classID,m.subclassID),
    }
end

local function available(offer)
    return offer.stock == -1 and C.maxTarget or offer.stock
end

-- Selection belongs to this merchant visit, not to the saved targets.
function E:ToggleSelection(key)
    if not self:Compatible() or self.running or type(key)~="string" then return false end
    local selectable=false
    for _,row in ipairs(self:Plan().rows) do
        if row.key==key and row.selectable then selectable=true;break end
    end
    if not selectable then return false end
    self.excluded[key]=not self.excluded[key] or nil
    self.attempted=true -- manual selection cancels any delayed auto attempt
    self.message=nil
    self:Notify()
    return true
end
function E:RememberVendor(offers)
    local location=vendorRecord(safe(self.api.Vendor))
    if not location then return end
    local history=self.profile.vendorHistory
    if type(history)~="table" then history={}; self.profile.vendorHistory=history end
    for _,offer in ipairs(offers) do
        history[offer.id]={name=location.name,zone=location.zone,x=location.x,y=location.y,
            seen=location.seen,category=offer.category}
    end
    pruneVendors(history)
end
function E:LastVendor(id,category)
    local history=self.profile.vendorHistory or {}
    if id then return history[id],id end
    local best,bestID
    for itemID,v in pairs(history) do
        if v.category==category and (not best or v.seen>best.seen or (v.seen==best.seen and itemID<bestID)) then
            best,bestID=v,itemID
        end
    end
    return best,bestID
end

function E:Count(id)
    return int(safe(self.api.Count,id),0,100000000)
end

-- Count same or better rank carried in bags. Existing lower-tier supplies
-- remain untouched and do not block an intentional level-appropriate upgrade.
-- Unknown bag metadata/counts prevent purchasing that family.
function E:FamilyCount(category, chosen, level)
    local ids = {}
    for id in pairs(C[category] or {}) do ids[id] = true end
    ids[chosen.id] = true
    local carried = safe(self.api.BagIDs)
    if type(carried) ~= "table" then return nil end
    for _, id in ipairs(carried) do
        if not int(id,1,2147483647) then return nil end
        if not ids[id] then
            local classID,subclassID=safe(self.api.ItemClass,id)
            if not int(classID,0,10000) or not int(subclassID,0,10000) then return nil end
            if C.Category(id,classID,subclassID)==category then ids[id]=true end
        end
    end
    local total, better = 0, false
    for id in pairs(ids) do
        local count = self:Count(id)
        if not count then return nil end
        if count > 0 then
            local m = metadata(self.api,id)
            if not m then return nil end
            if m.minLevel <= level and C.Category(id,m.classID,m.subclassID) == category and sameOrBetter(m,chosen) then
                total = total + count
                if compareRank(m,chosen) then better = true end
            end
        end
    end
    return total,better
end

-- Independent advisory scan: count all usable ranks carried, even away from
-- a merchant. This is intentionally not used for purchase eligibility.
function E:StockRows(includeDisabled)
    local p,api=self.profile,self.api
    local result={}

    local level,class=int(safe(api.Level),1,1000),str(safe(api.Class))
    if not level or not class then return result end
    local counts={food=0,water=0,arrows=0,bullets=0}
    local representative={}
    local valid=true
    local ids=safe(api.BagIDs)
    if type(ids)~="table" then valid=false else
        local seen={}
        for _,id in ipairs(ids) do
            if not int(id,1,2147483647) then valid=false; break end
            if not seen[id] then
                seen[id]=true
                local c,sc=safe(api.ItemClass,id)
                if not int(c,0,10000) or not int(sc,0,10000) then valid=false;break end
                local cat=C.Category(id,c,sc)
                if cat then
                    local m,n=metadata(api,id),self:Count(id)
                    if not m or n==nil then valid=false;break end
                    if m.minLevel<=level then
                        counts[cat]=counts[cat]+n
                        local old=representative[cat]
                        if not old or compareRank(m,old) or (m.minLevel==old.minLevel and m.itemLevel==old.itemLevel and id<old.id) then
                            representative[cat]={id=id,minLevel=m.minLevel,itemLevel=m.itemLevel}
                        end
                    end
                end
            end
        end
    end
    local function add(key,label,target,count,id,category)
        if includeDisabled or target>0 then
            local vendor,seenID=self:LastVendor(id,category)
            if not vendor and category then vendor,seenID=self:LastVendor(nil,category) end
            result[key]={label=label,target=target,count=count,id=id or seenID,vendor=vendor,vendorID=seenID}
        end
    end
    do
        add("food","Food",p.targets.food,valid and counts.food or nil,valid and representative.food and representative.food.id,"food")
        add("water","Water",p.targets.water,valid and counts.water or nil,valid and representative.water and representative.water.id,"water")
        local cat=p.ammoMode=="auto" and safe(api.AmmoCategory) or p.ammoMode
        add("ammo","Ammo",p.targets.ammo,valid and counts[cat] or nil,valid and representative[cat] and representative[cat].id,cat)
    end
    for _,r in ipairs(C.class[class] or {}) do
        if includeDisabled or level>=r.level then add("r"..r.id,r.name,p.reagents[r.id] or 0,self:Count(r.id),r.id) end
    end
    for id,target in pairs(p.custom) do
        local m=metadata(api,id)
        add("c"..id,m and m.name or ("Item #"..id),target,self:Count(id),id)
    end
    return result
end
function E:LowStock()
    local result={}
    if not self.profile.warningPercent or self.profile.warningPercent==0 then return result end
    for key,v in pairs(self:StockRows()) do
        if v.count~=nil and v.count*100<v.target*self.profile.warningPercent then result[key]=v end
    end
    return result
end
function E:ShoppingList()
    local rows={}
    for key,v in pairs(self:StockRows()) do
        if v.count==nil or v.count<v.target then
            rows[#rows+1]={key=key,label=v.label,target=v.target,count=v.count,
                need=v.count and v.target-v.count or nil,id=v.id,vendor=v.vendor,vendorID=v.vendorID}
        end
    end
    table.sort(rows,function(a,b) return a.key<b.key end)
    return rows
end

local function fingerprint(plan)
    local tokens = { tostring(plan.visit or 0), tostring(plan.total or 0), tostring(plan.cap or 0), tostring(plan.reserve or 0) }
    for _, a in ipairs(plan.actions) do
        tokens[#tokens+1] = table.concat({a.key,a.id,a.index,a.units,a.price,a.pack,a.count,a.target},":")
    end
    return table.concat(tokens,"|")
end

-- Preview is a bounded plan, not an instruction to spend. A later manual
-- click must re-plan and match this fingerprint before any purchase.
function E:Plan()
    local plan = {rows={},actions={},total=0,visit=self.visit,cap=self.profile.cap,reserve=self.profile.reserve or 0}
    if not self:Compatible() then plan.reason="Open a merchant outside combat."; plan.signature=fingerprint(plan); return plan end
    local api, p = self.api,self.profile
    if self.uncertain then
        local count=self:Count(self.uncertain.id)
        local funds=int(safe(self.api.Money),0,1000000000000)
        if count and count==self.uncertain.before+self.uncertain.units and funds and self.uncertain.beforeMoney and funds==self.uncertain.beforeMoney-self.uncertain.cost then self.uncertain=nil
        else
            plan.reason="Previous purchase unconfirmed. Check your bags; /er resetpending acknowledges it."
            plan.signature=fingerprint(plan)
            return plan
        end
    end
    local level = int(safe(api.Level),1,1000)
    local class = str(safe(api.Class))
    local funds = int(safe(api.Money),0,1000000000000)
    local n = int(safe(api.NumOffers),0,1000)
    if not level or not class or not funds or not n then
        plan.reason="Merchant or player data unavailable; nothing will be bought."
        plan.signature=fingerprint(plan)
        return plan
    end
    local offers,byID,skipped,skippedCategory={},{},{},{}
    local loading=false
    for i=1,n do
        local o,missing,reason,id=self:Offer(i,level)
        if id and reason then
            skipped[id]=reason
            local m=metadata(api,id)
            local category=m and C.Category(id,m.classID,m.subclassID)
            if category then skippedCategory[category]=skippedCategory[category] or reason end
        end
        if missing then loading=true end
        if o then
            offers[#offers+1]=o
            if not byID[o.id] or (o.price*byID[o.id].pack < byID[o.id].price*o.pack) then
                byID[o.id]=o
            end
        end
    end
    plan.loading=loading
    if loading then plan.reason="Item data is loading; refresh for more offers." end
    if n == 0 then plan.reason="This merchant has no visible items." end

    self:RememberVendor(offers)
    local reserve=p.reserve or 0
    local availableFunds=math.max(0,funds-reserve)
    local capFunds=math.max(0,p.cap-self.reserved)
    local budget=math.min(availableFunds,capFunds)
    local advisory=self:StockRows()
    local used={}
    local function add(key,label,target,offer,count,countCategory,unavailable,exactID)
        local stock=advisory[key]
        local id=offer and offer.id or exactID or stock and stock.id
        local vendor,vendorID=self:LastVendor(id,countCategory)
        if not vendor and not offer and stock then vendor,vendorID=stock.vendor,stock.vendorID end
        local row={key=key,label=label,target=target,count=offer and count or (count~=nil and count or stock and stock.count),units=0,cost=0,
            id=id,name=offer and offer.name or nil,status=unavailable,vendor=vendor,vendorID=vendorID}
        if offer then row.count=count end
        plan.rows[#plan.rows+1]=row
        if row.status then return end
        if target <= 0 then row.status="Disabled"; return end
        if not offer and row.count~=nil and row.count>=target then row.status="Target met (carried)"; return end
        if not offer then row.status=skipped[id] or skippedCategory[countCategory] or (loading and "Vendor data loading" or "Not available / eligible here"); return end
        if used[offer.id] then row.status="Already covered by another target"; return end
        used[offer.id]=true
        if count == nil then row.status="Stock count unavailable"; return end
        if count >= target then row.status="Stocked"; return end
        local need=target-count
        row.selectable=need>=offer.pack
        row.selected=not self.excluded[key]
        if not row.selected then row.status="Skipped this visit"; return end
        local remainingCash=math.max(0,availableFunds-plan.total)
        local remainingCap=math.max(0,capFunds-plan.total)
        local function limitingReason()
            if need<offer.pack then return "Vendor pack exceeds target" end
            if available(offer)<offer.pack then return "Vendor stock insufficient" end
            if remainingCash<offer.price then return reserve>0 and "Gold reserve / low funds" or "Not enough gold" end
            if remainingCap<offer.price then return "Visit spending limit" end
            return "Vendor stock insufficient"
        end
        local packs=math.min(math.floor(need/offer.pack),math.floor(available(offer)/offer.pack),
            math.floor(budget/offer.price))
        if packs <= 0 then
            row.status=limitingReason()
            return
        end
        local units=packs*offer.pack
        local cost=packs*offer.price
        row.units,row.cost,row.status=units,cost,"Ready"
        if units<need then
            local remainder=need-units
            local reason=remainder<offer.pack and "Pack rounding"
                or available(offer)-units<offer.pack and "Limited vendor stock"
                or remainingCash-cost<offer.price and (reserve>0 and "Gold reserve / low funds" or "Not enough gold")
                or remainingCap-cost<offer.price and "Visit spending limit" or "Partial stock"
            row.status="Partial: "..reason
        end
        budget,plan.total=budget-cost,plan.total+cost
        plan.actions[#plan.actions+1]={
            key=key,id=offer.id,index=offer.index,name=offer.name,units=units,
            price=offer.price,pack=offer.pack,count=count,target=target,
            category=countCategory,cost=cost,minLevel=offer.minLevel,itemLevel=offer.itemLevel,
            manual=false,
        }
    end
    local function best(category)
        local choice
        for _, o in ipairs(offers) do
            if o.category==category and (not choice or compareRank(o,choice) or
                (o.minLevel==choice.minLevel and o.itemLevel==choice.itemLevel and o.price*choice.pack<choice.price*o.pack)) then
                choice=o
            end
        end
        return choice
    end
    local function family(key,label,category,target)
        if target<=0 then add(key,label,target,nil,nil,nil,"Disabled"); return end
        if not category then add(key,label,target,nil,nil,nil,"Select arrows or bullets / equip ranged weapon"); return end
        local o=best(category)
        if not o then add(key,label,target,nil,nil,category); return end
        local count,better=self:FamilyCount(category,o,level)
        if better then add(key,label,target,o,count,category,"Better tier already in bags"); return end
        add(key,label,target,o,count,category)
    end
    family("food","Food","food",p.targets.food)
    family("water","Water","water",p.targets.water)
    local ammo=p.ammoMode=="auto" and safe(api.AmmoCategory) or p.ammoMode
    if ammo~="arrows" and ammo~="bullets" then ammo=nil end
    family("ammo","Ammo",ammo,p.targets.ammo)
    for _, entry in ipairs(C.class[class] or {}) do
        local t=p.reagents[entry.id] or 0
        if t>0 then
            if level<entry.level then add("r"..entry.id,entry.name,t,nil,nil,nil,"Below suggested class level")
            else add("r"..entry.id,entry.name,t,byID[entry.id],self:Count(entry.id),nil,nil,entry.id) end
        end
    end
    local ids={}
    for id in pairs(p.custom) do ids[#ids+1]=id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local m=metadata(api,id)
        add("c"..id,m and m.name or ("Item #"..id),p.custom[id],byID[id],self:Count(id),nil,nil,id)
    end
    plan.signature=fingerprint(plan)
    return plan
end

function E:Start(signature, automatic)
    if self.running or not self:Compatible() then return false end
    local plan=self:Plan()
    if automatic and (self.attempted or not self.profile.auto or plan.loading) then return false end
    self.attempted=true
    if not automatic and signature~=plan.signature then
        self.message="Merchant stock changed. Review the refreshed preview and click Buy again."
        self:Notify()
        return false
    end
    if #plan.actions==0 then self.message=plan.reason or "Nothing eligible to buy."; self:Notify(); return false end
    -- Require the asynchronous confirmation mechanism before spending.
    if type(self.api.After)~="function" or type(self.api.Buy)~="function" then
        self.message="Purchase API unavailable."; self:Notify(); return false
    end
    self.queue=plan.actions
    self.running=true
    self.message="Restocking..."
    self.token=self.token+1
    self:Notify()
    self:Step(self.token)
    return true
end

function E:Schedule(token)
    local ok = safe(self.api.After,0.25,function() self:Step(token) end)
    if ok~=true then self:Stop("Purchase confirmation timer unavailable. Stopped.") end
end

function E:Step(token)
    if token~=self.token or not self.running then return end
    if not self:Compatible() or (self.suiteDone and EasyVendorSuite and EasyVendorSuite:ExternalRisk()) then self:Stop("Merchant, combat or provider changed. Stopped."); return end
    local pending=self.pending
    if pending then
        local count=self:Count(pending.id)
        local funds=int(safe(self.api.Money),0,1000000000000)
        if count and count==pending.before+pending.units and funds and funds==pending.beforeMoney-pending.cost then
            self.sessionCost=self.sessionCost+pending.cost; self.sessionUnits=self.sessionUnits+pending.units; self.sessionOrders=self.sessionOrders+1
            self.pending=nil
            pending.action.units=pending.action.units-pending.units
            if pending.action.units<=0 then table.remove(self.queue,1) end
        else
            pending.waits=pending.waits+1
            if pending.waits>=12 then
                self:Stop("Purchase was not confirmed. No retry; check your bags.")
            else self:Schedule(token) end
            return
        end
    end
    local a=self.queue[1]
    if not a then self:Stop("Restock complete.",true); return end
    local level=int(safe(self.api.Level),1,1000)
    local funds=int(safe(self.api.Money),0,1000000000000)
    if not level or not funds then self:Stop("Player data unavailable. Stopped."); return end
    local o=self:Offer(a.index,level)
    if not o or o.id~=a.id or o.price~=a.price or o.pack~=a.pack or o.minLevel~=a.minLevel or o.itemLevel~=a.itemLevel then
        self:Stop("Merchant offer changed. Review a new preview."); return
    end
    local count,better
    if a.category then
        count,better=self:FamilyCount(a.category,o,level)
    else count=self:Count(a.id) end
    local before=self:Count(a.id)
    if not count or not before or better then self:Stop("Stock changed or unavailable. Stopped."); return end
    local capLeft=math.max(0,self.profile.cap-self.reserved)
    local packs=math.min(math.floor(a.units/o.pack),math.floor(math.max(0,a.target-count)/o.pack),
        math.floor(available(o)/o.pack),math.floor(o.maxUnits/o.pack),
        math.floor(math.min(math.max(0,funds-(self.profile.reserve or 0)),capLeft)/o.price))
    if packs<=0 then
        if count>=a.target then table.remove(self.queue,1); self:Schedule(token)
        else self:Stop("Target, stock or spending limit reached. Stopped.") end
        return
    end
    local units,cost=packs*o.pack,packs*o.price
    -- Reserve entire cost at dispatch, even if the purchase later fails.
    self.reserved=self.reserved+cost
    self.pending={id=a.id,before=before,beforeMoney=funds,cost=cost,units=units,waits=0,action=a}
    local result=safe(self.api.Buy,o.index,units)
    if result~=true then self:Stop("Purchase could not be sent. Check your bags."); return end
    self:Notify()
    self:Schedule(token)
end
