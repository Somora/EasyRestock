-- Shared optional coordination protocol. Identical original code in each addon.
-- A standalone addon never needs any other Easy addon.
if EasyVendorSuite and EasyVendorSuite.version == 1 then return end
local S = {version=1, participants={}, serial=0, active=false}
EasyVendorSuite = S
local order = {"sell","repair","restock"}
local function say(msg) print("|cff33ff99Easy vendor|r: "..msg) end
local function visible()
    return MerchantFrame and MerchantFrame:IsShown() and
       (not InCombatLockdown or not InCombatLockdown())
end
local function call(fn,...)
    if type(fn) ~= "function" then return nil end
    local ok,a,b=pcall(fn,...)
    if ok then return a,b end
end
local function coin(n)
    local f=(C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
    return call(f,n) or (n.." copper")
end
function S:Register(name,p)
    self.participants[name]=p
end
function S:Enabled()
    for _,p in pairs(self.participants) do
        if call(p.enabled)==true then return true end
    end
    return false
end
function S:Finish(reason)
    if not self.active then return end
    self.active=false; self.serial=self.serial+1
    for _,p in pairs(self.participants) do call(p.refresh) end
    local t=self.totals or {}
    for name,p in pairs(self.participants) do
        local before=self.before and self.before[name]
        if before and p.stats then
            local a,b=call(p.stats)
            if type(a)=="number" and a>=before[1] then
                if name=="repair" then
                    t.personal=a-before[1]
                    if type(b)=="number" and b>=before[2] then t.guild=b-before[2] end
                else t[name]=a-before[1] end
            end
        end
    end
    if reason=="Visit complete." and not ((t.sell or 0)+(t.personal or 0)+(t.guild or 0)+(t.restock or 0)>0) then return end
    say("Confirmed: sold "..coin(t.sell or 0).."; personal repair "..coin(t.personal or 0)..
        "; guild repair "..coin(t.guild or 0).."; restock "..coin(t.restock or 0)..". "..reason)
end
function S:Abort(reason)
    if not self.active then return end
    local p=self.participants[self.stage]
    -- Invalidate callbacks before cancellation.
    self:Finish(reason)
    if p then call(p.cancel) end
end
function S:ExternalRisk()
    -- A loaded external provider with unknown configuration is not safe to
    -- coordinate around. If its corresponding Easy addon is absent, skip.
    local function addonLoaded(name)
        return (C_AddOns and call(C_AddOns.IsAddOnLoaded,name)) or call(IsAddOnLoaded,name)
    end
    if (EasySell or addonLoaded("EasySell")) and not self.participants.sell then return true end
    if (EasyAutoRepair or addonLoaded("EasyAutoRepair")) and not self.participants.repair then return true end
    if addonLoaded("EasyRestock") and not self.participants.restock then return true end
    local external=ElvUI or ZGV or ZygorGuidesViewer or addonLoaded("ElvUI") or
        addonLoaded("ZygorGuidesViewer") or addonLoaded("ZygorGuidesViewerForever")
    if external and (not self.participants.sell or not self.participants.repair) then return true end
    for _,p in pairs(self.participants) do
        if p.external and call(p.external)~=false then return true end
    end
    return false
end
function S:Next(token,index)
    if not self.active or token~=self.serial then return end
    if not visible() or not self:Enabled() then self:Abort("Stopped."); return end
    if self:ExternalRisk() then self:Abort("External vendor provider active or unknown; no further automatic actions."); return end
    local name=order[index]
    if not name then self:Finish("Visit complete."); return end
    local p=self.participants[name]
    if not p then self:Next(token,index+1); return end
    self.stage=name
    local completed=false
    local function done(ok,a,b)
        if completed or not self.active or token~=self.serial then return end
        completed=true
        if name=="repair" then self.totals.personal=a or 0; self.totals.guild=b or 0
        else self.totals[name]=a or 0 end
        if not ok then self:Abort(name.." was stopped or unconfirmed; remaining stages skipped."); return end
        self:Next(token,index+1)
    end
    if type(p.start)~="function" then done(false); return end
    local ok=pcall(p.start,done)
    if not ok then done(false) end
    if self.active and token==self.serial and not completed then
        C_Timer.After(180,function()
            if self.active and token==self.serial and not completed then
                self:Abort(name.." stage timed out.")
            end
        end)
    end
end
function S:Open()
    if self.open then return end
    self.open=true
    if not self:Enabled() then return end
    if not C_Timer or type(C_Timer.After)~="function" then
        say("Coordination unavailable: no timer."); return
    end
    self.serial=self.serial+1
    local token=self.serial
    self.active=true; self.stage=nil;self.totals={};self.before={}
    for name,p in pairs(self.participants) do
        local a,b=call(p.stats)
        if type(a)=="number" then self.before[name]={a,b or 0} end
    end
    for _,p in pairs(self.participants) do call(p.refresh) end
    C_Timer.After(0.35,function() self:Next(token,1) end)
end
function S:Close()
    self.open=false
    self:Abort("Merchant closed or combat began.")
end
function S:Command(msg)
    msg=(msg or ""):match("^%s*(.-)%s*$"):lower()
    if msg=="on" or msg=="off" then
        if self.open then say("Close the merchant first."); return end
        for _,p in pairs(self.participants) do call(p.setEnabled,msg=="on") end
        say("Coordination "..msg..". Settings of loaded Easy vendor addons updated.")
    else
        say("Coordination "..(self:Enabled() and "ON" or "OFF")..". /evendor on or /evendor off with merchant closed.")
    end
end
SLASH_EASYVENDOR1="/evendor"
SlashCmdList.EASYVENDOR=function(msg) S:Command(msg) end
local frame=CreateFrame("Frame")
frame:RegisterEvent("MERCHANT_SHOW")
frame:RegisterEvent("MERCHANT_CLOSED")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_LEAVING_WORLD")
frame:SetScript("OnEvent",function(_,event)
    if event=="MERCHANT_SHOW" then S:Open()
    elseif event=="PLAYER_REGEN_DISABLED" then S:Abort("Combat began.")
    else S:Close() end
end)
