"""Optional Easy vendor coordination, tested without any game client."""
from pathlib import Path
import unittest
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
MOCK = r'''
timers, messages, stages, callbacks = {}, {}, {}, {}
MerchantFrame={IsShown=function() return true end}
SlashCmdList={}
function print(msg) messages[#messages+1]=msg end
function CreateFrame()
    local f={}
    function f:RegisterEvent() end
    function f:SetScript(_,cb) f.event=cb end
    return f
end
C_Timer={After=function(seconds,cb) timers[#timers+1]={seconds,cb} end}
function tick(seconds)
    for i,rec in ipairs(timers) do
        if rec[1]==seconds then table.remove(timers,i);rec[2]();return true end
    end
    return false
end
function participant(name,enabled)
    local p={on=enabled}
    p.enabled=function() return p.on end
    p.setEnabled=function(v) p.on=v end
    p.start=function(done) stages[#stages+1]=name;callbacks[name]=done end
    p.external=function() return false end
    p.cancel=function() stages[#stages+1]="cancel-"..name end
    EasyVendorSuite:Register(name,p)
    return p
end
'''
class VendorSuiteTest(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime()
        self.lua.execute(MOCK)
        self.lua.execute((ROOT/"VendorSuite.lua").read_text())
    def check(self,code): self.lua.execute(code)
    def test_reverse_registration_order_and_missing_stage(self):
        self.check("""
            participant("restock",true);participant("repair",false);participant("sell",false)
            EasyVendorSuite:Open();assert(#stages==0 and tick(0.35))
            assert(stages[1]=="sell" and #stages==1)
            callbacks.sell(true,24);assert(stages[2]=="repair")
            callbacks.repair(true,10,5);assert(stages[3]=="restock")
            callbacks.restock(true,3);assert(not EasyVendorSuite.active)
            assert(messages[#messages]:find("sold 24 copper",1,true))
            assert(messages[#messages]:find("personal repair 10 copper",1,true))
            EasyVendorSuite:Close()
            EasyVendorSuite.participants.repair=nil
            EasyVendorSuite:Open();tick(0.35);callbacks.sell(true,0)
            assert(stages[#stages]=="restock")
        """)
    def test_unconfirmed_stage_stops_and_never_retries(self):
        self.check("""
            participant("sell",true);participant("repair",false);participant("restock",false)
            EasyVendorSuite:Open();tick(0.35)
            callbacks.sell(false,24)
            assert(not EasyVendorSuite.active and stages[2]=="cancel-sell" and #stages==2)
            callbacks.sell(true,24);assert(#stages==2)
            EasyVendorSuite:Open();assert(#stages==2)
        """)
    def test_close_cancels_and_ignores_stale_callback(self):
        self.check("""
            participant("sell",true);participant("restock",true)
            EasyVendorSuite:Open();tick(0.35)
            local stale=callbacks.sell
            EasyVendorSuite:Close();assert(stages[2]=="cancel-sell")
            EasyVendorSuite:Open();tick(0.35)
            stale(true,24);assert(#stages==3)
            callbacks.sell(true,0);assert(stages[#stages]=="restock")
        """)
    def test_external_provider_or_old_version_stops_before_action(self):
        self.check("""
            participant("sell",true);local p=participant("repair",false)
            p.external=function() return true end
            EasyVendorSuite:Open();tick(0.35);assert(#stages==0 and not EasyVendorSuite.active)
            EasyVendorSuite:Close();p.external=function() return false end
            EasyAutoRepair={};EasyVendorSuite.participants.repair=nil
            EasyVendorSuite:Open();tick(0.35);assert(#stages==0 and not EasyVendorSuite.active)
        """)
    def test_opt_in_and_external_unknown_guard(self):
        self.check("""
            local p=participant("restock",false)
            EasyVendorSuite:Open();assert(#timers==0)
            SlashCmdList.EASYVENDOR("on");assert(not p.on)
            EasyVendorSuite:Close();SlashCmdList.EASYVENDOR("on");assert(p.on)
            ElvUI={};EasyVendorSuite:Open();tick(0.35);assert(#stages==0)
            EasyVendorSuite:Close();SlashCmdList.EASYVENDOR("off");assert(not p.on)
        """)
    def test_stage_timeout_cancels_without_advancing(self):
        self.check("""
            participant("sell",true);participant("repair",true)
            EasyVendorSuite:Open();tick(0.35)
            assert(tick(180) and not EasyVendorSuite.active and stages[2]=="cancel-sell")
            callbacks.sell(true,0);assert(#stages==2)
        """)
