"""Offline Lua 5.1 tests for the planner, purchase queue and addon entry point."""
from pathlib import Path
import unittest
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = r'''
local ER=...
local F={}
function F.new(class, level)
    local f={class=class or "MAGE", level=level or 20, money=1000000, visible=true,
        combat=false, stock={}, items={}, offers={}, calls={}, timers={}, ammo="arrows", confirm=true}
    local api={}
    function api.Visible() return f.visible end
    function api.InCombat() return f.combat end
    function api.Class() return f.class end
    function api.Level() return f.level end
    function api.Money() return f.money end
    function api.NumOffers() return #f.offers end
    function api.Offer(i) return f.offers[i] end
    function api.Count(id) return f.stock[id] or 0 end
    function api.Item(id) return f.items[id] end
    function api.ItemClass(id) local m=f.items[id]; if m then return m.classID,m.subclassID end end
    function api.BagIDs() local ids={}; for id,n in pairs(f.stock) do if n>0 then ids[#ids+1]=id end end; return ids end
    function api.AmmoCategory() return f.ammo end
    function api.After(_,cb) f.timers[#f.timers+1]=cb; return true end
    function api.Buy(index,units)
        local offer=f.offers[index]
        assert(units>0 and units%offer.pack==0 and units<=offer.maxUnits)
        if offer.stock~=-1 then assert(units<=offer.stock); offer.stock=offer.stock-units end
        local cost=(units/offer.pack)*offer.price
        assert(cost<=f.money); f.money=f.money-cost
        f.calls[#f.calls+1]={index=index,id=offer.id,units=units,cost=cost}
        if f.confirm then f.stock[offer.id]=(f.stock[offer.id] or 0)+units end
        return true
    end
    function f:add(id,name,minLevel,itemLevel,classID,subclassID,price,pack,stock,maxUnits)
        self.items[id]={name=name,minLevel=minLevel,itemLevel=itemLevel,classID=classID,subclassID=subclassID}
        local v={id=id,name=name,price=price or 100,pack=pack or 1,stock=stock==nil and -1 or stock,
            maxUnits=maxUnits or 20,purchasable=true,usable=true,extended=false,questStart=false}
        self.offers[#self.offers+1]=v; return v
    end
    function f:next()
        local cb=table.remove(self.timers,1)
        if cb then cb(); return true end
        return false
    end
    function f:drain()
        local n=0
        while self:next() do n=n+1; assert(n<1000,"timer loop") end
    end
    local p=ER.NormalizeProfile(nil,f.class)
    p.targets.food=0; p.targets.water=0; p.targets.ammo=0
    f.api=api; f.profile=p; f.engine=ER.Engine.New(api,p)
    f.engine:Open()
    return f
end
return F
'''

class RestockTests(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime(unpack_returned_tuples=True)
        self.er=self.lua.table()
        for name in ("Catalog.lua","Engine.lua"):
            self.lua.execute((ROOT/name).read_text(),"EasyRestock",self.er)
        self.fixture=self.lua.execute(FIXTURE,self.er)

    def test_shopping_and_profile_clipboard(self):
        self.lua.execute(r'''
        local F,ER=...
        local f=F.new("MAGE",20)
        f.profile.targets.food=10;f.profile.custom[70001]=5
        f:add(4540,"Bread",1,5,0,5)
        f:add(70001,"Supply",0,1,7,0)
        f.stock[4540]=3;f.stock[70001]=2
        f.engine:Close()
        local list=f.engine:ShoppingList()
        assert(#list==2 and #f.calls==0)
        assert(list[1].need==3 and list[2].need==7)
        local copied=ER.CopyProfile(f.profile)
        local alt=ER.NormalizeDatabase(nil,"HUNTER");alt.auto=true
        assert(ER.PasteProfile(alt,copied,"HUNTER"))
        assert(not alt.auto and alt.targets.food==10 and alt.custom[70001]==5)
        alt.targets.food=1;assert(copied.targets.food==10)
        ''',self.fixture,self.er)

    def test_session_purchase_counters_require_stock_and_money(self):
        self.lua.execute(r'''
        local F=...
        local f=F.new();local e=f.engine
        f.profile.custom[70001]=10
        f:add(70001,"Supply",0,1,7,0,100,5,-1,5)
        e:Start(e:Plan().signature,false)
        f:drain()
        assert(e.sessionUnits==10 and e.sessionCost==200 and e.sessionOrders==2)
        e:Close();e:Open();f.profile.custom[70001]=15
        e:Start(e:Plan().signature,false);f.money=f.money+1
        f:drain()
        assert(e.sessionUnits==10 and e.uncertain)
        ''',self.fixture)
    def test_selected_plan_reallocates_cap_and_resets_on_new_visit(self):
        self.lua.execute(r'''
        local F=...
        local f=F.new();local e,p=f.engine,f.profile
        p.cap=200
        p.custom[70001]=2;p.custom[70002]=2
        f:add(70001,"One",0,1,7,0,100,1,-1,1)
        f:add(70002,"Two",0,1,7,0,100,1,-1,1)
        assert(e:Plan().actions[1].id==70001)
        local old=e:Plan().signature
        assert(e:ToggleSelection("c70001") and e.attempted)
        local plan=e:Plan()
        assert(plan.actions[1].id==70002 and plan.total==200)
        assert(not e:Start(old,false) and #f.calls==0)
        assert(e:Start(plan.signature,false));f:drain()
        assert((f.stock[70001] or 0)==0 and f.stock[70002]==2)
        e:Close();e:Open()
        assert(e:Plan().actions[1].id==70001 and not e.excluded.c70001)
        ''',self.fixture)

    def test_gold_reserve_applies_to_manual_and_auto_purchase_and_reread(self):
        self.lua.execute(r'''
        local F,ER=...
        local f=F.new();local e,p=f.engine,f.profile
        p.custom[70001]=10;p.reserve=800;f.money=1000
        f:add(70001,"Supply",0,1,7,0,100,1,-1,1)
        assert(e:Plan().total==200)
        assert(e:Start(e:Plan().signature,false));f:drain()
        assert(f.money==800 and #f.calls==2)
        assert(e:Plan().rows[4].status=="Gold reserve / low funds")
        e:Close();e:Open();p.auto=true;f.money=900
        assert(e:Start(e:Plan().signature,true));f:drain()
        assert(f.money==800 and #f.calls==3)
        e:Close();e:Open();f.money=1100
        assert(e:Start(e:Plan().signature,false))
        p.reserve=1000;f:drain()
        assert(f.money==1000 and #f.calls==4)
        local migrated=ER.NormalizeDatabase({reserve=12345},"MAGE")
        assert(migrated.reserve==12345)
        assert(ER.SwitchProfile(migrated,"Raid","MAGE") and migrated.reserve==12345)
        assert(ER.NormalizeProfile({},"MAGE").reserve==0)
        local invalid=ER.NormalizeProfile({reserve=-1,auto=true},"MAGE")
        assert(invalid.reserve==ER.Catalog.maxCap and not invalid.auto)
        ''',self.fixture,self.er)

    def test_vendor_memory_local_bounded_and_advisory(self):
        self.lua.execute(r'''
        local F,ER=...
        local f=F.new();local e,p=f.engine,f.profile
        p.targets.food=10;p.custom[70001]=5
        f:add(4540,"Bread",0,1,0,0)
        f:add(70001,"Supply",0,1,7,0)
        f.api.Vendor=function() return {name="Merchant",zone="Elwynn",x=543,y=321,seen=123} end
        local plan=e:Plan()
        assert(plan.rows[1].id==4540 and plan.rows[1].vendor.name=="Merchant")
        assert(p.vendorHistory[70001].zone=="Elwynn")
        e:Close()
        local shopping=e:ShoppingList()
        assert(#shopping==2 and shopping[1].vendor.name=="Merchant")
        assert(shopping[2].id==4540 and shopping[2].vendor.x==543)
        local saved=ER.NormalizeDatabase(p,"MAGE")
        assert(saved.vendorHistory[70001].seen==123)
        for id=1,151 do saved.vendorHistory[id]={name="Vendor",seen=id} end
        saved.vendorHistory[152]={name="",seen=200}
        local normalized=ER.NormalizeDatabase(saved,"MAGE")
        local count=0;for _ in pairs(normalized.vendorHistory) do count=count+1 end
        assert(count==150 and not normalized.vendorHistory[152])
        ''',self.fixture,self.er)

    def test_known_nonitem_offer_does_not_block_auto_restock(self):
        self.lua.execute(r'''
        local F=...
        local f=F.new();f.profile.custom[70001]=2;f.profile.auto=true
        f:add(70001,"Supply",0,1,7,0)
        f.offers[2]={name="Other currency",price=100,pack=1,stock=-1,maxUnits=1,
            extended=true,questStart=false,purchasable=true,usable=true}
        local plan=f.engine:Plan()
        assert(not plan.loading and #plan.actions==1)
        assert(f.engine:Start(plan.signature,true));f:drain()
        assert(f.stock[70001]==2)
        ''',self.fixture)
    def test_specific_skip_reasons(self):
        self.lua.execute(r'''
        local F=...
        local f=F.new();f.profile.custom[70001]=5
        local v=f:add(70001,"Supply",0,1,7,0,100,5,0,5)
        local e=f.engine
        assert(e:Plan().rows[4].status=="Vendor sold out")
        v.stock=10;v.extended=true
        assert(e:Plan().rows[4].status=="Non-gold or extended cost")
        v.extended=false;f.profile.custom[70001]=1
        assert(e:Plan().rows[4].status=="Vendor pack exceeds target")
        ''',self.fixture)

    def test_best_food_and_water_use_live_required_level_and_price(self):
        self.lua.execute(r'''
        local F=...
        local f=F.new("MAGE",15)
        local e,p=f.engine,f.profile; p.targets.food=20; p.targets.water=20
        f:add(4540,"Bread",1,5,0,5,20,1,-1,20)
        f:add(4541,"Fine Bread",5,15,0,5,45,1,-1,20)
        f:add(4542,"Cornbread",15,25,0,5,100,5,-1,20)
        f:add(4544,"Spice Bread",25,35,0,5,150,5,-1,20)
        f:add(159,"Spring Water",1,5,0,5,10,1,-1,20)
        f:add(1205,"Melon Juice",15,25,0,5,80,5,-1,20)
        f.stock[4540]=10; f.stock[4542]=5; f.stock[1205]=10
        local plan=e:Plan()
        assert(#plan.actions==2)
        assert(plan.actions[1].id==4542 and plan.actions[1].units==15)
        assert(plan.actions[2].id==1205 and plan.actions[2].units==10)
        assert(#f.calls==0)
        assert(e:Start(plan.signature,false)); f:drain()
        assert(f.stock[4540]==10 and f.stock[4542]==20 and f.stock[1205]==20)
        assert(f.engine.reserved==460 and #f.calls==2)
        ''',self.fixture)

    def test_no_downgrade_and_uncached_stock_fails_closed(self):
        self.lua.execute(r'''
        local F=...
        local f=F.new("MAGE",30); f.profile.targets.food=20
        f:add(4541,"Old bread",5,15,0,5)
        f.items[4544]={name="Better bread",minLevel=25,itemLevel=35,classID=0,subclassID=5}
        f.stock[4544]=1
        local plan=f.engine:Plan()
        assert(#plan.actions==0 and plan.rows[1].status=="Better tier already in bags")
        f.items[4544]=nil
        plan=f.engine:Plan()
        assert(#plan.actions==0 and plan.rows[1].status=="Stock count unavailable")
        ''',self.fixture)

    def test_ammo_mode_and_class_targets(self):
        self.lua.execute(r'''
        local F=...
        local f=F.new("HUNTER",20); f.profile.targets.ammo=200
        f:add(2515,"Arrow",5,10,6,2,100,200,-1,200)
        f:add(2519,"Bullet",5,10,6,3,200,200,-1,200)
        local p=f.engine:Plan(); assert(#p.actions==1 and p.actions[1].id==2515)
        f.ammo="bullets"; p=f.engine:Plan(); assert(p.actions[1].id==2519)
        f.ammo=nil; p=f.engine:Plan(); assert(#p.actions==0)
        f.profile.ammoMode="arrows"; p=f.engine:Plan(); assert(p.actions[1].id==2515)
        local m=F.new("MAGE",19); m.profile.reagents[17031]=20
        m:add(17031,"Rune of Teleportation",0,10,5,0)
        assert(#m.engine:Plan().actions==0)
        m.level=20; assert(m.engine:Plan().actions[1].id==17031)
        m.class="ROGUE"; assert(#m.engine:Plan().actions==0)
        ''',self.fixture)

    def test_unknown_extended_currency_invalid_and_unusable_never_buy(self):
        self.lua.execute(r'''
        local F=...
        local f=F.new()
        local v=f:add(70001,"Custom",0,1,7,0)
        f.profile.custom[70001]=10
        local bad={
            {"extended",true}, {"currency",123}, {"spellID",123}, {"questStart",true},
            {"purchasable",false}, {"usable",false}, {"price",0}, {"price",-1},
            {"pack",0}, {"stock",0}, {"maxUnits",0}, {"minLevel",nil},
        }
        local original={}
        for k,x in pairs(v) do original[k]=x end
        for _,value in ipairs(bad) do
            if value[1]~="minLevel" then
                v[value[1]]=value[2]
                assert(#f.engine:Plan().actions==0,value[1])
                v[value[1]]=original[value[1]]
            end
        end
        f.items[70001]=nil
        local plan=f.engine:Plan()
        assert(#plan.actions==0 and plan.loading==true)
        assert(not f.engine:Start(plan.signature,false) and #f.calls==0)
        ''',self.fixture)

    def test_pack_rounding_finite_stock_and_max_stack_chunks(self):
        self.lua.execute(r'''
        local F=...
        local f=F.new(); local e=f.engine
        f.profile.custom[70001]=13; f.profile.cap=250
        f:add(70001,"Supply",0,1,7,0,100,5,14,5)
        local plan=e:Plan(); assert(plan.total==200 and plan.actions[1].units==10)
        assert(e:Start(plan.signature,false)); assert(#f.calls==1); f:drain()
        assert(#f.calls==2 and f.calls[1].units==5 and f.calls[2].units==5)
        assert(e.reserved==200 and f.stock[70001]==10 and not e.running)
        assert(#e:Plan().actions==0)
        ''',self.fixture)

    def test_cap_aggregates_across_targets_and_repeated_manual_purchase(self):
        self.lua.execute(r'''
        local F=...
        local f=F.new(); local e=f.engine
        f.profile.cap=500; f.money=700
        f.profile.custom[70001]=10;f.profile.custom[70002]=10
        f:add(70001,"One",0,1,7,0,100,2,-1,10)
        f:add(70002,"Two",0,1,7,0,100,2,-1,10)
        local plan=e:Plan(); assert(plan.total==500)
        e:Start(plan.signature,false);f:drain()
        assert(e.reserved==500 and f.money==200 and #e:Plan().actions==0)
        assert(not e:Start(e:Plan().signature,false))
        assert(not e:Open() and e.reserved==500)
        e:Close(); f.money=200; e:Open(); assert(e.reserved==0)
        ''',self.fixture)

    def test_stale_preview_and_price_change_before_second_call(self):
        self.lua.execute(r'''
        local F=...
        local f=F.new(); local e=f.engine; f.profile.custom[70001]=10
        local v=f:add(70001,"Supply",0,1,7,0,100,5,-1,5)
        local plan=e:Plan(); v.price=200
        assert(not e:Start(plan.signature,false) and #f.calls==0)
        plan=e:Plan(); assert(e:Start(plan.signature,false)); assert(#f.calls==1)
        v.price=300; f:drain()
        assert(#f.calls==1 and not e.running)
        ''',self.fixture)

    def test_merchant_close_and_combat_cancel_pending_timer(self):
        self.lua.execute(r'''
        local F=...
        local f=F.new();f.profile.custom[70001]=20
        f:add(70001,"Supply",0,1,7,0,100,5,-1,5)
        local e=f.engine; e:Start(e:Plan().signature,false)
        assert(#f.calls==1); f.visible=false; e:Close(); f:drain()
        assert(#f.calls==1 and not e.running)
        f.visible=true; e:Open(); e:Start(e:Plan().signature,false)
        assert(#f.calls==2); f.combat=true; f:drain()
        assert(#f.calls==2 and not e.running)
        ''',self.fixture)

    def test_unconfirmed_transaction_is_not_retried_even_after_reopen(self):
        self.lua.execute(r'''
        local F=...
        local f=F.new();f.profile.custom[70001]=20;f.confirm=false
        f:add(70001,"Supply",0,1,7,0,100,5,-1,5)
        local e=f.engine;e:Start(e:Plan().signature,false);f:drain()
        assert(#f.calls==1 and e.uncertain and not e.running)
        assert(#e:Plan().actions==0)
        e:Close();e:Open();assert(#e:Plan().actions==0)
        f.stock[70001]=5
        assert(#e:Plan().actions==1 and not e.uncertain)
        ''',self.fixture)

    def test_automatic_requires_opt_in_and_runs_once_per_visit(self):
        self.lua.execute(r'''
        local F=...
        local f=F.new();f.profile.custom[70001]=10
        f:add(70001,"Supply",0,1,7,0,100,5,-1,5)
        local e=f.engine
        assert(not e:Start(e:Plan().signature,true) and #f.calls==0)
        f.profile.auto=true;e:Start(e:Plan().signature,true);f:drain()
        assert(#f.calls==2 and not e:Start(e:Plan().signature,true))
        f.stock[70001]=0;assert(not e:Start(e:Plan().signature,true))
        ''',self.fixture)

    def test_duplicate_custom_and_family_not_double_bought(self):
        self.lua.execute(r'''
        local F=...
        local f=F.new();f.profile.targets.food=10;f.profile.custom[4540]=10
        f:add(4540,"Bread",1,5,0,5,100,1,-1,10)
        local plan=f.engine:Plan();assert(#plan.actions==1 and plan.rows[4].status=="Already covered by another target")
        f.engine:Start(plan.signature,false);f:drain();assert(f.stock[4540]==10)
        ''',self.fixture)

    def test_malformed_profile_and_secret_fields(self):
        self.lua.execute(r'''
        local ER,F=...
        local p=ER.NormalizeProfile({auto="yes",cap=-5,ammoMode="x",targets={food=-1,water=50000,ammo=0},reagents={x=50},custom={[123]=100000,[-1]=50,[456]=2}},"MAGE")
        assert(p.auto==false and p.cap==10000 and p.targets.food==20 and p.targets.ammo==0)
        assert(p.custom[123]==nil and p.custom[456]==2)
        local f=F.new();f.profile.custom[70001]=10
        local v=f:add(70001,"Supply",0,1,7,0)
        local secret={};issecretvalue=function(x) return x==secret end
        v.price=secret
        assert(#f.engine:Plan().actions==0)
        v.price=100;f.api.Count=function() return secret end
        assert(#f.engine:Plan().actions==0)
        issecretvalue=nil
        ''',self.er,self.fixture)


UI_MOCKS = r'''
local objects,timers={},{}
Mock={objects=objects,timers=timers,counts={},purchases={},money=10000,visible=true,combat=false,class="HUNTER"}
local methods={}
function methods:SetScript(event,fn) self.scripts[event]=fn end
function methods:RegisterEvent(event) self.events[event]=true end
function methods:SetText(text)
    self.text=text
    if self.kind=="EditBox" and self.scripts.OnTextChanged then self.scripts.OnTextChanged(self,false) end
end
function methods:UserText(text)
    self.text=text
    if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self,true) end
end
function methods:SetPoint(...) self.point={...}; self.pointCalls=(self.pointCalls or 0)+1 end
function methods:ClearAllPoints() self.point=nil end
function methods:SetColorTexture(...) self.rgba={...} end
function methods:SetTexture(path) self.texture=path end
function methods:SetChecked(value) self.checked=value end
function methods:GetChecked() return self.checked end
function methods:SetTexCoord(...) self.texCoord={...} end
function methods:SetBackdrop(value) self.backdrop=value end
function methods:SetBackdropColor(...) self.backdropRGBA={...} end
function methods:SetBackdropBorderColor(...) self.backdropBorderRGBA={...} end
function methods:SetTextColor(...) self.textRGBA={...} end
function methods:SetFrameStrata(v) self.strata=v end
function methods:GetFrameStrata() return rawget(self,"strata") or "MEDIUM" end
function methods:SetFrameLevel(v) self.level=v end
function methods:GetFrameLevel() return rawget(self,"level") or 0 end
function methods:SetSize(w,h) self.width=w;self.height=h end
function methods:GetWidth() return self.width end
function methods:GetHeight() return self.height end
function methods:GetEffectiveScale() return self.scale or 1 end
function methods:GetLeft() return self.left end
function methods:GetRight() return self.right end
function methods:GetTop() return self.top end
function methods:GetBottom() return self.bottom end
function methods:ClearFocus() self.focus=false end
function methods:GetText() return self.text or "" end
function methods:Show() self.shown=true; self.shows=(self.shows or 0)+1;self.showPoint=self.point and self.point[1] end
function methods:Hide() self.shown=false end
function methods:IsShown() return self.shown==true end
function methods:SetShown(v) self.shown=v end
function methods:SetEnabled(v)
    local changed=self.enabled~=v
    self.enabled=v
    local script=self.scripts[v and "OnEnable" or "OnDisable"]
    if changed and script then script(self) end
end
function methods:IsEnabled() return self.enabled~=false end
function methods:HasFocus() return self.focus==true end
function methods:Click() if self.enabled~=false and self.scripts.OnClick then self.scripts.OnClick(self) end end
function methods:CreateFontString() return CreateFrame("FontString") end
function methods:CreateTexture() return CreateFrame("Texture") end
local function new(kind,name)
    local f=setmetatable({kind=kind,scripts={},events={},shown=true,enabled=true},{__index=function(_,k)
        if Mock.noBackdrop and k=="SetBackdrop" then return nil end
        if methods[k] then return methods[k] end
        if k=="backdrop" or k=="texture" or k=="texCoord" then return nil end
        if k=="userMoved" or k=="left" or k=="right" or k=="top" or k=="bottom" or k=="shows" or k=="point" or k=="pointCalls" or k=="followElapsed" or k=="docked" or k=="anchorX" or k=="anchorY" or k=="scale" or k=="active" or k=="over" or k=="focus" then return nil end
        return function() end
    end})
    objects[#objects+1]=f
    if name then _G[name]=f end
    return f
end
function CreateFrame(kind,name) return new(kind,name) end
UIParent=new("Frame"); UIParent:SetSize(1920,1080)
MerchantFrame=new("Frame"); MerchantFrame.left=100; MerchantFrame.right=500; MerchantFrame.top=900; MerchantFrame.bottom=500
BackdropTemplateMixin={}
SlashCmdList={}
DEFAULT_CHAT_FRAME={AddMessage=function() end}
NUM_BAG_SLOTS=4
INVSLOT_RANGED=18
function InCombatLockdown() return Mock.combat end
function UnitClass() return Mock.class,Mock.class end
RAID_CLASS_COLORS={HUNTER={r=0.67,g=0.83,b=0.45},SHAMAN={r=0,g=0.44,b=0.87}}
function UnitLevel() return 20 end
function GetMoney() return Mock.money end
function GetMerchantNumItems() return 2 end
function GetMerchantItemLink(index) return "item:"..({4540,2515})[index] end
function GetMerchantItemMaxStack(index) return index==1 and 20 or 200 end
function GetInventoryItemLink() return "item:10000" end
C_MerchantFrame={GetItemInfo=function(index)
    return {name=index==1 and "Bread" or "Arrows", price=100,stackCount=index==1 and 5 or 200,
      numAvailable=-1,isPurchasable=true,isUsable=true,hasExtendedCost=false,isQuestStartItem=false}
end}
local function info(id)
    id=tonumber(id) or tonumber(id:match("item:(%d+)"))
    local names={[4540]="Bread",[2515]="Arrows",[10000]="Bow"}
    local cls={[4540]=0,[2515]=6,[10000]=2}
    local sub={[4540]=5,[2515]=2,[10000]=2}
    if not names[id] then return nil end
    return names[id],"item:"..id,1,5,1,"Type","Subtype",20,"",1,1,cls[id],sub[id]
end
C_Item={GetItemInfo=info,GetItemCount=function(id) return Mock.counts[id] or 0 end,
 GetItemInfoInstant=function(link)
    local id=tonumber(link) or tonumber(link:match("item:(%d+)"))
    local _,_,_,_,_,_,_,_,_,_,_,classID,subclassID=info(id)
    return id,"","",nil,nil,classID,subclassID
 end}
C_Container={GetContainerNumSlots=function() return 0 end,GetContainerItemID=function() return nil end}
C_Timer={After=function(seconds,cb) timers[#timers+1]=cb end}
function BuyMerchantItem(index,units)
    local id=tonumber(GetMerchantItemLink(index):match("item:(%d+)"))
    local pack=C_MerchantFrame.GetItemInfo(index).stackCount
    assert(units%pack==0)
    Mock.money=Mock.money-units/pack*100
    Mock.counts[id]=(Mock.counts[id] or 0)+units
    Mock.purchases[#Mock.purchases+1]={index=index,units=units}
end
function Mock.fire(ER,event,arg) ER.EventFrame.scripts.OnEvent(ER.EventFrame,event,arg) end
function Mock.next() local cb=table.remove(timers,1);if cb then cb();return true end;return false end
function Mock.drain() local n=0;while #timers>0 do n=n+1;assert(n<100);table.remove(timers,1)() end end
'''

class AddonEntryTests(unittest.TestCase):
    def test_restock_and_picker_stay_below_standard_windows(self):
        self._entry(r'''
        local ER=...
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        Mock.fire(ER,"MERCHANT_SHOW");Mock.drain()
        local f=EasyRestockFrame
        assert(f:GetFrameStrata()=="LOW")
        assert(f.vendorPicker:GetFrameStrata()=="LOW")
        assert(f.vendorPicker:GetFrameLevel()>f:GetFrameLevel())
        f.settings:Click();f.vendor:Click()
        assert(f.vendorPicker:IsShown() and f.vendorPicker:GetFrameStrata()=="LOW")
        Mock.fire(ER,"MERCHANT_CLOSED");Mock.fire(ER,"MERCHANT_SHOW");Mock.drain()
        assert(f:GetFrameStrata()=="LOW" and not f.vendorPicker:IsShown())
        ''')

    def test_item_icons_selection_reserve_and_vendor_tooltip_entrypoint(self):
        self._entry(r'''
        local ER=...
        C_Item.GetItemIconByID=function(id) return 100000+id end
        UnitName=function(unit) assert(unit=="npc");return "Helpful vendor" end
        GetRealZoneText=function() return "Elwynn" end
        GetServerTime=function() return 12345 end
        C_Map={GetBestMapForUnit=function()return 1 end,
            GetPlayerMapPosition=function()return {GetXY=function()return 0.543,0.321 end} end}
        local tip
        GameTooltip={SetOwner=function()end,SetItemByID=function(_,id)tip=id end,SetText=function()end,
            AddLine=function(_,line) Mock.tipLine=line end,Show=function()end}
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        Mock.fire(ER,"MERCHANT_SHOW");Mock.drain()
        local f=EasyRestockFrame
        assert(f.rows[1].itemID==4540 and f.rows[1].icon.texture==104540)
        assert(f.rows[1].select:GetChecked() and f.rows[1].select:IsShown())
        assert(f.rows[1].detail.textRGBA[1]==1 and f.rows[1].detail.textRGBA[2]>0)
        f.rows[1].container.scripts.OnEnter(f.rows[1].container)
        assert(tip==4540 and Mock.tipLine:find("Helpful vendor",1,true))
        assert(Mock.tipLine:find("54.3, 32.1",1,true))
        f.rows[1].select:Click()
        assert(not f.rows[1].select:GetChecked() and f.rows[1].detail:GetText():find("Skipped",1,true))
        assert(f.buy:GetText()=="Buy selected (1)")
        f.buy:Click();Mock.drain()
        assert(#Mock.purchases==1 and Mock.purchases[1].index==2)
        assert(f.rows[3].detail.textRGBA[2]>f.rows[3].detail.textRGBA[1])
        f.settings:Click()
        assert(f.reserveInput:GetText()=="0")
        f.reserveInput:UserText("-1");f.save:Click();assert(EasyRestockDB.reserve==0)
        f.reserveInput:UserText("0.96");f.save:Click();assert(EasyRestockDB.reserve==9600)
        assert(f.rows[1].icon.texture==104540)
        f.shopping:Click()
        local found=false
        for _,r in ipairs(f.rows) do
            if r.container:IsShown() and r.itemID==4540 then
                assert(r.icon.texture==104540 and r.tooltip:find("Helpful vendor",1,true));found=true
            end
        end
        assert(found)
        f.preview:Click()
        Mock.fire(ER,"MERCHANT_CLOSED");Mock.fire(ER,"MERCHANT_SHOW");Mock.drain()
        assert(f.rows[1].select:GetChecked())
        f.buy:Click();Mock.drain()
        assert(Mock.money>=9600)
        ''')
    def test_coordinated_purchase_respects_reserve(self):
        self._entry(r'''
        local ER=...
        EasyVendorSuite={active=true,Enabled=function()return true end,ExternalRisk=function()return false end}
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        EasyRestockDB.reserve=9800;EasyRestockDB.auto=true
        Mock.fire(ER,"MERCHANT_SHOW");Mock.drain()
        local completed,cost,calls
        calls=0
        ER.RunCoordinated(function(ok,spent) completed=ok;cost=spent;calls=calls+1 end)
        Mock.drain()
        assert(completed==true and cost==200 and Mock.money==9800 and calls==1)
        ''')
    def test_vendor_picker_shopping_tab_and_account_clipboard(self):
        lua=LuaRuntime(unpack_returned_tuples=True)
        lua.execute(UI_MOCKS)
        er=lua.table()
        for name in ("Catalog.lua","Engine.lua","EasyRestock.lua"):
            lua.execute((ROOT/name).read_text(),"EasyRestock",er)
        lua.execute(r'''
        local ER=...
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        Mock.fire(ER,"MERCHANT_SHOW");Mock.drain()
        local f=EasyRestockFrame
        f.shopping:Click();assert(f.shopping.active and not f.buy:IsShown())
        assert(f.rows[1].detail:GetText():find("Need",1,true))
        f.settings:Click();f.vendor:Click();assert(f.vendorPicker:IsShown())
        local found=nil
        for _,w in ipairs(Mock.objects) do if w.kind=="Button" and w:GetText():find("Bread",1,true) then found=w end end
        assert(found);found:Click()
        assert(EasyRestockDB.custom[4540]==nil and not f.vendorPicker:IsShown())
        f.save:Click();assert(EasyRestockDB.custom[4540]==5 and #Mock.purchases==0)
        f.copyProfile:Click();assert(EasyRestockSharedDB.clipboard.custom[4540]==5)
        f.profile:Click();assert(EasyRestockDB.activeProfile=="Raid")
        f.pasteProfile:Click();assert(EasyRestockDB.custom[4540]==nil)
        f.pasteProfile:Click();assert(EasyRestockDB.custom[4540]==5 and not EasyRestockDB.auto)
        assert(#Mock.purchases==0)
        ''',er)
    def test_actual_merchant_events_and_buttons(self):
        lua=LuaRuntime(unpack_returned_tuples=True)
        lua.execute(UI_MOCKS)
        er=lua.table()
        for name in ("Catalog.lua","Engine.lua","EasyRestock.lua"):
            lua.execute((ROOT/name).read_text(),"EasyRestock",er)
        lua.execute(r'''
        local ER=...
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        assert(EasyRestockDB.auto==false)
        Mock.fire(ER,"MERCHANT_SHOW"); Mock.drain()
        assert(EasyRestockFrame:IsShown() and #Mock.purchases==0 and EasyRestockFrame.buy:IsEnabled())
        EasyRestockFrame.buy:Click(); Mock.drain()
        assert(#Mock.purchases==2 and Mock.counts[4540]==20 and Mock.counts[2515]==200)
        EasyRestockFrame.settings:Click()
        local input=EasyRestockFrame.rows[1].input; input:UserText("25");EasyRestockFrame.save:Click()
        assert(EasyRestockDB.targets.food==25 and #Mock.purchases==2)
        EasyRestockFrame.auto:Click();assert(EasyRestockDB.auto==false);EasyRestockFrame.save:Click();assert(EasyRestockDB.auto==true)
        Mock.fire(ER,"MERCHANT_CLOSED"); assert(not EasyRestockFrame:IsShown())
        Mock.fire(ER,"MERCHANT_SHOW");Mock.drain()
        assert(Mock.counts[4540]==25 and #Mock.purchases==3)
        Mock.fire(ER,"MERCHANT_CLOSED"); Mock.drain()
        assert(not ER.Instance.open and #Mock.purchases==3)
        ''',er)

    def test_draft_pagination_validation_close_and_anchor(self):
        lua=LuaRuntime(unpack_returned_tuples=True)
        lua.execute(UI_MOCKS)
        er=lua.table()
        for name in ("Catalog.lua","Engine.lua","EasyRestock.lua"):
            lua.execute((ROOT/name).read_text(),"EasyRestock",er)
        lua.execute(r'''
        local ER=...
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        Mock.fire(ER,"MERCHANT_SHOW")
        local f=EasyRestockFrame
        assert(f.point[2]==UIParent and f.point[4]==508)
        f.settings:Click()
        assert(ER.Instance.attempted and f.capInput:GetText()=="1")
        assert(f.height<535)
        f.rows[1].input:UserText("42")
        Mock.fire(ER,"BAG_UPDATE_DELAYED")
        assert(f.rows[1].input:GetText()=="42" and EasyRestockDB.targets.food~=42)
        f.auto:Click(); f.capInput:UserText("-1")
        f.save:Click()
        assert(not EasyRestockDB.auto and EasyRestockDB.targets.food~=42)
        f.capInput:UserText("0.5")
        f.custom:UserText("70001");f.customAdd:Click()
        f.custom:UserText("70002");f.customAdd:Click()
        f.custom:UserText("70003");f.customAdd:Click()
        assert(f.prev:IsEnabled())
        f.prev:Click()
        assert(f.rows[1].input:GetText()=="42")
        f.preview:Click()
        assert(f.save:IsShown())  -- dirty draft cannot silently vanish
        f.save:Click()
        assert(EasyRestockDB.targets.food==42 and EasyRestockDB.cap==5000 and EasyRestockDB.auto)
        assert(EasyRestockDB.custom[70001]==5 and EasyRestockDB.custom[70003]==5)
        assert(#Mock.purchases==0)
        f.next:Click()
        f.rows[1].input:UserText("0")
        f.save:Click()
        assert(EasyRestockDB.custom[70003]==nil)
        local old=EasyRestockDB.targets.food
        f.rows[1].input:UserText("9")
        f.rows[1].input.focus=true
        f.discard:Click()
        assert(f.rows[1].input:GetText()==tostring(old))
        f.rows[1].input:UserText("9")
        f.close:Click()
        assert(not f:IsShown() and #Mock.purchases==0)
        Mock.fire(ER,"MERCHANT_CLOSED")
        MerchantFrame.left=1300;MerchantFrame.right=1900
        Mock.fire(ER,"MERCHANT_SHOW")
        assert(f.point[2]==UIParent and f.point[4]==918)
        Mock.fire(ER,"MERCHANT_CLOSED");Mock.drain()
        assert(#Mock.purchases==0)
        ''',er)

    def _entry(self,script):
        lua=LuaRuntime(unpack_returned_tuples=True)
        lua.execute(UI_MOCKS)
        er=lua.table()
        for name in ("Catalog.lua","Engine.lua","EasyRestock.lua"):
            lua.execute((ROOT/name).read_text(),"EasyRestock",er)
        lua.execute(script,er)

    def test_delayed_vendor_geometry_never_shows_center(self):
        self._entry(r'''
        local ER=...
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        EasyRestockDB.auto=true
        MerchantFrame.right=nil
        Mock.fire(ER,"MERCHANT_SHOW")
        local f=EasyRestockFrame
        assert(not f:IsShown() and f.shows==nil and #Mock.purchases==0)
        Mock.next()
        assert(not f:IsShown() and f.shows==nil and #Mock.purchases==0)
        MerchantFrame.right=MerchantFrame.left -- degenerate bounds
        Mock.next()
        assert(not f:IsShown())
        MerchantFrame.right=500
        MerchantFrame.scale=0
        Mock.next()
        assert(not f:IsShown())
        MerchantFrame.scale=1
        Mock.next()
        assert(f:IsShown() and f.showPoint=="TOPLEFT" and f.shows==1 and f.point[4]==508)
        Mock.drain()
        assert(f.shows==1 and #Mock.purchases==2 and f.point[4]==508)
        ''')

    def test_delayed_vendor_close_reopen_guards_old_callbacks(self):
        self._entry(r'''
        local ER=...
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        EasyRestockDB.auto=true
        MerchantFrame.right=nil
        Mock.fire(ER,"MERCHANT_SHOW")
        local f=EasyRestockFrame
        Mock.fire(ER,"MERCHANT_CLOSED")
        Mock.drain()
        assert(not f:IsShown() and f.shows==nil and #Mock.purchases==0)
        Mock.fire(ER,"MERCHANT_SHOW")
        Mock.fire(ER,"MERCHANT_CLOSED")
        MerchantFrame.right=500
        Mock.fire(ER,"MERCHANT_SHOW")
        assert(f:IsShown() and f.shows==1)
        Mock.drain()
        assert(f.shows==1 and #Mock.purchases==2)
        ''')

    def test_manual_slash_center_and_cancels_pending_open(self):
        self._entry(r'''
        local ER=...
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        MerchantFrame:Hide()
        SlashCmdList.EASYRESTOCK("")
        local f=EasyRestockFrame
        assert(f:IsShown() and f.point[1]=="CENTER" and f.save:IsShown())
        f.close:Click()
        MerchantFrame:Show()
        MerchantFrame.right=nil
        Mock.fire(ER,"MERCHANT_SHOW")
        assert(not f:IsShown())
        SlashCmdList.EASYRESTOCK("")
        assert(f:IsShown() and f.point[1]=="CENTER" and f.save:IsShown())
        MerchantFrame.right=500
        Mock.drain()
        assert(f:IsShown() and f.point[1]=="CENTER" and f.save:IsShown() and #Mock.purchases==0)
        ''')

    def test_normal_merchant_and_user_moved_position_do_not_jump(self):
        self._entry(r'''
        local ER=...
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        Mock.fire(ER,"MERCHANT_SHOW")
        local f=EasyRestockFrame
        assert(f:IsShown() and f.point[4]==508 and f.shows==1)
        MerchantFrame.right=700
        Mock.drain()
        assert(f.shows==1 and f.point[4]==508)
        f.userMoved=true
        f:SetPoint("TOPLEFT",UIParent,"BOTTOMLEFT",60,700)
        Mock.fire(ER,"MERCHANT_CLOSED")
        MerchantFrame.right=nil
        Mock.fire(ER,"MERCHANT_SHOW")
        assert(f:IsShown() and f.point[4]==60)
        Mock.drain()
        assert(f.shows==2 and f.point[4]==60)
        ''')

    def test_layout_timeout_hides_panel_and_never_spends(self):
        self._entry(r'''
        local ER=...
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        EasyRestockDB.auto=true
        MerchantFrame.right=nil
        Mock.fire(ER,"MERCHANT_SHOW")
        Mock.drain()
        assert(not EasyRestockFrame:IsShown() and ER.Instance.attempted and #Mock.purchases==0)
        MerchantFrame.right=500
        SlashCmdList.EASYRESTOCK("preview")
        assert(EasyRestockFrame:IsShown() and EasyRestockFrame.point[4]==508)
        ''')

    def test_follow_moves_with_merchant_scaling_and_avoids_reanchors(self):
        self._entry(r'''
        local ER=...
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        Mock.fire(ER,"MERCHANT_SHOW"); Mock.drain()
        local f=EasyRestockFrame; local ticks=f.scripts.OnUpdate
        assert(f.docked and f.point[2]==UIParent and f.point[4]==508 and f.point[5]==900)
        local calls=f.pointCalls
        ticks(f,0.04);assert(f.pointCalls==calls)
        MerchantFrame.right=800;MerchantFrame.left=400;MerchantFrame.top=800
        ticks(f,0.04)
        assert(f.point[4]==808 and f.point[5]==800 and f.point[2]==UIParent and f.pointCalls==calls+1)
        MerchantFrame.scale=0.8;UIParent.scale=1.2
        ticks(f,0.04)
        assert(math.abs(f.point[4]-(800*0.8/1.2+8))<0.0001)
        assert(math.abs(f.point[5]-(800*0.8/1.2))<0.0001)
        local x,y=f.point[4],f.point[5];calls=f.pointCalls
        MerchantFrame.right=nil;ticks(f,0.04)
        assert(f.point[4]==x and f.point[5]==y and f.pointCalls==calls and f:IsShown())
        MerchantFrame.scale=1;UIParent.scale=1
        MerchantFrame.left=1400;MerchantFrame.right=1900
        ticks(f,0.04)
        assert(f.point[4]==1018 and f.shows==1)
        Mock.fire(ER,"MERCHANT_CLOSED"); MerchantFrame.right=1600
        calls=f.pointCalls;ticks(f,0.04); assert(f.pointCalls==calls)
        assert(#Mock.purchases==0)
        ''')

    def test_manual_drag_detaches_and_follow_toggle_reattaches(self):
        self._entry(r'''
        local ER=...
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        Mock.fire(ER,"MERCHANT_SHOW");Mock.drain()
        local f=EasyRestockFrame
        local header
        for _,w in ipairs(Mock.objects) do if w.scripts.OnDragStart then header=w;break end end
        assert(header)
        header.scripts.OnDragStart()
        assert(f.userMoved and not f.docked)
        f:SetPoint("TOPLEFT",UIParent,"BOTTOMLEFT",100,500)
        MerchantFrame.right=700
        f.scripts.OnUpdate(f,0.1); assert(f.point[4]==100)
        header.scripts.OnDragStop()
        f.settings:Click()
        assert(f.dock:GetText()=="Follow vendor: OFF")
        f.dock:Click();assert(f.docked and not f.userMoved and f.point[4]==708)
        assert(f.dock:GetText()=="Follow vendor: ON")
        MerchantFrame.right=800;f.scripts.OnUpdate(f,0.1);assert(f.point[4]==808)
        f.dock:Click()
        MerchantFrame.right=900;f.scripts.OnUpdate(f,0.1);assert(f.point[4]==808)
        Mock.fire(ER,"MERCHANT_CLOSED")
        Mock.fire(ER,"MERCHANT_SHOW");Mock.drain()
        assert(f.point[4]==808 and f.userMoved and #Mock.purchases==0)
        ''')

    def test_style_cycles_and_persists_without_editing_targets_or_spending(self):
        self._entry(r'''
        local ER=...
        EasyRestockDB={theme="classic",targets={food=17,water=12,ammo=200}}
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        assert(EasyRestockDB.theme=="classic" and EasyRestockDB.targets.food==17)
        Mock.fire(ER,"MERCHANT_SHOW");Mock.drain()
        local f=EasyRestockFrame
        f.settings:Click()
        assert(f.theme:IsShown() and f.theme:GetText()=="Style: Classic gold")
        local classicR=f.settings.bg.rgba[1]
        f.rows[1].input:UserText("35")
        f.theme:Click()
        assert(EasyRestockDB.theme=="contrast" and f.theme:GetText()=="Style: High contrast")
        assert(f.settings.bg.rgba[1]~=classicR and EasyRestockDB.targets.food==17)
        assert(f.rows[1].input:GetText()=="35" and f.save:IsEnabled())
        f.discard:Click()
        assert(f.rows[1].input:GetText()=="17" and EasyRestockDB.theme=="contrast")
        f.theme:Click()
        assert(EasyRestockDB.theme=="wow" and f.theme:GetText()=="Style: Classic WoW")
        f.theme:Click()
        assert(EasyRestockDB.theme=="class" and f.theme:GetText()=="Style: Class colored")
        f.theme:Click()
        assert(EasyRestockDB.theme=="teal")
        f.theme:Click()
        assert(EasyRestockDB.theme=="classic")
        f.preview:Click()
        assert(not f.theme:IsShown() and not f.dock:IsShown() and #Mock.purchases==0)
        Mock.fire(ER,"MERCHANT_CLOSED")
        Mock.fire(ER,"MERCHANT_SHOW")
        f.settings:Click()
        assert(f.theme:GetText()=="Style: Classic gold")
        assert(ER.NormalizeProfile(EasyRestockDB,"HUNTER").theme=="classic")
        assert(ER.NormalizeProfile({theme="invalid"},"HUNTER").theme=="teal")
        assert(ER.NormalizeProfile(nil,"HUNTER").theme=="teal")
        assert(ER.NormalizeProfile({theme="wow"},"HUNTER").theme=="wow")
        assert(ER.NormalizeProfile({theme="class"},"HUNTER").theme=="class")
        ''')

    def test_profile_migration_switching_and_no_implicit_auto_spend(self):
        self._entry(r'''
        local ER=...
        EasyRestockDB={targets={food=17,water=12,ammo=200},auto=true,cap=1000,custom={[42]=3}}
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        assert(EasyRestockDB.activeProfile=="Leveling" and EasyRestockDB.targets.food==17)
        SlashCmdList.EASYRESTOCK("")
        local f=EasyRestockFrame
        f.rows[1].input:UserText("35")
        f.profile:Click()
        assert(EasyRestockDB.activeProfile=="Leveling" and f.save:IsEnabled())
        f.discard:Click();f.profile:Click()
        assert(EasyRestockDB.activeProfile=="Raid" and EasyRestockDB.targets.food==40 and not EasyRestockDB.auto)
        f.rows[1].input:UserText("55");f.save:Click()
        f.profile:Click()
        assert(EasyRestockDB.activeProfile=="PvP" and EasyRestockDB.targets.food==30)
        f.profile:Click()
        assert(EasyRestockDB.targets.food==17 and EasyRestockDB.custom[42]==3 and EasyRestockDB.cap==1000)
        f.profile:Click()
        assert(EasyRestockDB.targets.food==55 and #Mock.purchases==0)
        local restored=ER.NormalizeDatabase(EasyRestockDB,"HUNTER")
        assert(restored.activeProfile=="Raid" and restored.targets.food==55)
        assert(ER.SwitchProfile(restored,"Leveling","HUNTER") and restored.targets.food==17)
        ''')

    def test_drag_custom_item_requires_save_and_preserves_non_items(self):
        self._entry(r'''
        local ER=...
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        SlashCmdList.EASYRESTOCK("")
        local f=EasyRestockFrame
        local kind,id="item",10000
        GetCursorInfo=function() return kind,id end
        local clears=0
        ClearCursor=function() clears=clears+1;kind=nil end
        assert(f.customAdd.scripts.OnReceiveDrag())
        assert(clears==1 and EasyRestockDB.custom[10000]==nil)
        f.save:Click()
        assert(EasyRestockDB.custom[10000]==5)
        kind,id="spell",42
        assert(not f.customAdd.scripts.OnReceiveDrag() and clears==1)
        assert(#Mock.purchases==0)
        ''')

    def test_low_stock_warning_outside_merchant_and_single_transition(self):
        self._entry(r'''
        local ER=...
        EasyRestockDB={warningPercent=50,targets={food=20,water=0,ammo=0}}
        local messages={}
        DEFAULT_CHAT_FRAME.AddMessage=function(_,msg) messages[#messages+1]=msg end
        C_Container.GetContainerNumSlots=function(bag) return bag==0 and 1 or 0 end
        C_Container.GetContainerItemID=function() return 4540 end
        Mock.counts[4540]=9
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        Mock.fire(ER,"PLAYER_ENTERING_WORLD")
        assert(#messages==1 and messages[1]:find("Food 9/20"))
        Mock.fire(ER,"BAG_UPDATE_DELAYED"); assert(#messages==1)
        Mock.counts[4540]=10;Mock.fire(ER,"BAG_UPDATE_DELAYED")
        Mock.counts[4540]=8;Mock.fire(ER,"BAG_UPDATE_DELAYED");assert(#messages==2)
        SlashCmdList.EASYRESTOCK("")
        local f=EasyRestockFrame
        f.warningInput:UserText("101");f.save:Click();assert(EasyRestockDB.warningPercent==50)
        f.warningInput:UserText("0");f.save:Click();assert(EasyRestockDB.warningPercent==0)
        Mock.fire(ER,"BAG_UPDATE_DELAYED");assert(#messages==2 and #Mock.purchases==0)
        ''')

    def test_native_classic_art_and_theme_reversal(self):
        self._entry(r'''
        local ER=...
        EasyRestockDB={theme="wow"}
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        Mock.fire(ER,"MERCHANT_SHOW"); Mock.drain()
        local f=EasyRestockFrame
        assert(f.backdrop and f.backdrop.bgFile=="Interface\\DialogFrame\\UI-DialogBox-Background")
        assert(f.backdrop.edgeFile=="Interface\\DialogFrame\\UI-DialogBox-Border")
        assert(f.buy.nativeArt[1].texture=="Interface\\Buttons\\UI-Panel-Button-Down")
        assert(f.buy.nativeArt[1]:IsShown() and not f.buy.bg:IsShown())
        assert(f.rescan.nativeArt[2].texture=="Interface\\Buttons\\UI-Panel-Button-Up")
        assert(f.stop.nativeArt[3].texture=="Interface\\Buttons\\UI-Panel-Button-Disabled")
        f.rescan.scripts.OnEnter(f.rescan); assert(f.rescan.nativeHighlight:IsShown())
        f.rescan.scripts.OnLeave(f.rescan); assert(not f.rescan.nativeHighlight:IsShown())
        f.settings:Click()
        assert(f.theme:GetText()=="Style: Classic WoW")
        assert(f.rows[1].input.backdrop.edgeFile=="Interface\\Tooltips\\UI-Tooltip-Border")
        assert(f.capInput.backdrop and f.custom.backdrop)
        assert(EasyRestockDB.theme=="wow" and #Mock.purchases==0)
        f.theme:Click()
        assert(EasyRestockDB.theme=="class" and f.backdrop==nil)
        assert(f.rows[1].input.backdrop==nil and f.capInput.backdrop==nil)
        assert(f.buy.bg:IsShown() and not f.buy.nativeArt[1]:IsShown())
        assert(not f.buy.nativeHighlight:IsShown())
        f.preview:Click()
        assert(f.buy:IsEnabled() and #Mock.purchases==0)
        f.buy:Click(); Mock.drain()
        assert(#Mock.purchases==2)
        ''')

    def test_class_colors_and_fallbacks(self):
        self._entry(r'''
        local ER=...
        EasyRestockDB={theme="class"}
        Mock.class="SHAMAN"
        -- Modern class color first, then the legacy class color map.
        C_ClassColor={GetClassColor=function(class)
            assert(class=="SHAMAN"); return {r=0.1,g=0.4,b=0.9}
        end}
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        SlashCmdList.EASYRESTOCK("")
        local f=EasyRestockFrame
        assert(f.theme:GetText()=="Style: Class colored")
        local active=f.settings.bg.rgba
        assert(active[3]>active[2] and active[2]>active[1])
        assert(math.abs(active[1]-(0.09+0.1*0.26))<0.0001)
        local title
        for _,w in ipairs(Mock.objects) do if w.kind=="FontString" and w:GetText()=="EasyRestock" then title=w end end
        assert(title and title.textRGBA[3]>title.textRGBA[2] and title.textRGBA[2]>title.textRGBA[1])
        assert(title.textRGBA[1]>=0.54)
        local function cycle()
            for i=1,5 do f.theme:Click() end
            assert(EasyRestockDB.theme=="class")
        end
        C_ClassColor.GetClassColor=function() return {r=0/0,g=0,b=1} end
        cycle()
        assert(math.abs(f.settings.bg.rgba[1]-0.09)<0.0001)
        assert(math.abs(f.settings.bg.rgba[3]-(0.09+0.87*0.26))<0.0001)
        C_ClassColor=nil; RAID_CLASS_COLORS=nil
        cycle()
        assert(math.abs(f.settings.bg.rgba[1]-0.12)<0.0001) -- Dark teal fallback
        assert(EasyRestockDB.theme=="class" and #Mock.purchases==0)
        ''')

    def test_classic_palette_without_backdrop_support(self):
        self._entry(r'''
        local ER=...
        Mock.noBackdrop=true; BackdropTemplateMixin=nil
        EasyRestockDB={theme="wow"}
        Mock.fire(ER,"ADDON_LOADED","EasyRestock")
        SlashCmdList.EASYRESTOCK("")
        local f=EasyRestockFrame
        assert(f:IsShown() and f.backdrop==nil and f.theme:GetText()=="Style: Classic WoW")
        assert(f.rows[1].input.backdrop==nil and f.theme.nativeArt[1]:IsShown())
        f.theme:Click()
        assert(f.theme:GetText()=="Style: Class colored" and f.theme.bg:IsShown())
        assert(#Mock.purchases==0)
        ''')


if __name__ == "__main__":
    unittest.main(verbosity=2)
