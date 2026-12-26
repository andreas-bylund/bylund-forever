local ADDON, root = ...
local ns = root.RS
-- Rested-modulen: det som RestedAlts Core.lua gjorde (händelser, timers, flik), kopplat till Bylund Forever.
-- Övriga filer i mappen är RestedAlts egna (Scanner, Store, Alerts, UI_List, UI_Ready), se Modules\Module.lua.
local W = root.W

root.RegisterModuleDataset(ns, {
  onMerge = function(db, key, rec)
    -- en synkad rad bär inte "maxed": räknas ut från högsta nivån
    local maxLevel = ns.Store.maxLevel
    if rec.maxed == nil and maxLevel and rec.level then rec.maxed = rec.level >= maxLevel or nil end
  end,
})
root.UI.SetPage("rested", function(page) return ns.UI_List.Build(page) end)

-- Notiser bara när RestedAlts själv inte är igång.
local function check(isLogin)
  if ns.OldLoaded() then return end
  if not root.UI.TabOn("rested") then return end   -- fliken avstängd under Settings: inga notiser
  ns.Alerts.Check(isLogin)
end

root:On("Loaded", function() ns.Store.DropBad(ns.db) end)
root:On("Login", function()
  ns.Store.maxLevel = ns.Scanner.MaxLevel()
  if C_Timer and C_Timer.After then
    -- XP och Legacy-trädet är inte alltid klara vid PLAYER_LOGIN
    C_Timer.After(3, function() ns.Scanner.Scan("login"); check(true) end)
  end
end)
-- var 30:e s: ny bild av den inloggade (rested växer i en inn även när inget händer)
root:On("Tick", function() ns.Scanner.Scan("tick"); check(false) end)
root:On("Reset", function() ns.Scanner.Scan("manual") end)

-- Inte PLAYER_LOGOUT: där svarar XP-API:t med nollor på Forever (sett i spelet 2026-12-03).
local f = CreateFrame("Frame")
ns.eventFrame = f
ns.failedEvents = W.RegisterEvents(f, { "PLAYER_ENTERING_WORLD", "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION",
  "PLAYER_UPDATE_RESTING", "PLAYER_LEVEL_UP", "TRAIT_CONFIG_UPDATED", "TRAIT_CONFIG_LIST_UPDATED",
  "TRAIT_TREE_CURRENCY_INFO_UPDATED" })
f:SetScript("OnEvent", function(self, event, ...)
  if not root.db then return end
  ns.Scanner.OnEvent(event, ...)
end)

-- /rested som i RestedAlts, när den addonen är avstängd (annars är kommandot dess).
root:On("Login", function()
  if ns.OldLoaded() then return end
  W.Slash("BYLUNDFOREVERRS", { "/rested" }, function(cmd)
    if cmd == "ready" then root.Away.Popup(true) else root.UI:ShowTab("rested") end
  end)
end)
