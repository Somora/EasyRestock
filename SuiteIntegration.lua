local _,ER=...
EasyVendorSuite:Register("restock",{
    enabled=function() return EasyRestockDB and EasyRestockDB.vendorSuite==true end,
    setEnabled=function(v) if EasyRestockDB then EasyRestockDB.vendorSuite=v end end,
    refresh=function() ER.RefreshPanel() end,
    stats=function() return ER.Instance and ER.Instance.sessionCost or 0 end,
    start=function(done) ER.RunCoordinated(done) end,
    cancel=function() if ER.Instance and ER.Instance.running then ER.Instance:Stop("Coordination stopped.") end end,
})