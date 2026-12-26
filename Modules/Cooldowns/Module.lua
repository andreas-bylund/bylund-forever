local ADDON, root = ...
local ns = root.CD
-- Cooldowns-modulen: det som CraftCooldowns Core.lua gjorde (händelser, timers, flik), kopplat till Bylund Forever.
-- Övriga filer i mappen är CraftCooldowns egna (Scanner, Store, Prices, Alerts, UI_List, UI_Ready), se Modules\Module.lua.
local W = root.W

root.RegisterModuleDataset(ns, {
  onMerge = function(db, key, rec)
    rec.cds = rec.cds or {}
    ns.Store.FixWrapped(rec, root.Now())   -- en peer med en tid sparad ett GetTime-varv för sent
  end,
})
root.UI.SetPage("cooldowns", function(page) return ns.UI_List.Build(page) end)

-- Notiser bara när CraftCooldowns själv inte är igång.
local function check(isLogin)
  if ns.OldLoaded() then return end
  if not root.UI.TabOn("cooldowns") then return end   -- fliken avstängd under Settings: inga notiser
  ns.Alerts.Check(isLogin)
end

root:On("Loaded", function() ns.Store.FixAllWrapped(ns.db, root.Now()) end)
root:On("Login", function()
  if C_Timer and C_Timer.After then
    -- yrkesdata och cooldowns är inte alltid klara vid PLAYER_LOGIN
    C_Timer.After(3, function() ns.Scanner.Scan("login"); check(true) end)
  end
end)
root:On("Tick", function() check(false) end)
root:On("Reset", function() ns.Scanner.Scan("manual") end)

local f = CreateFrame("Frame")
ns.eventFrame = f
ns.failedEvents = W.RegisterEvents(f, { "PLAYER_LOGOUT", "SPELL_UPDATE_COOLDOWN", "UNIT_SPELLCAST_SUCCEEDED",
  "BAG_UPDATE_COOLDOWN", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_CLOSE", "SKILL_LINES_CHANGED",
  "AUCTION_HOUSE_CLOSED" })
f:SetScript("OnEvent", function(self, event, ...)
  if not root.db then return end
  if event == "AUCTION_HOUSE_CLOSED" then
    root:Fire("DataChanged")   -- Auctionator kan ha nya priser efter en skanning
    ns.Debounce("PriceLog", 2, function() ns.PriceLog.Check("ah") end)
  elseif event == "PLAYER_LOGOUT" then
    ns.Scanner.Scan("logout")
  else
    ns.Scanner.OnEvent(event, ...)
  end
end)

-- /ccd som i CraftCooldowns, när den addonen är avstängd (annars är kommandot dess).
root:On("Login", function()
  if ns.OldLoaded() then return end
  W.Slash("BYLUNDFOREVERCD", { "/ccd", "/cc" }, function(cmd)
    if cmd == "ready" then root.Away.Popup(true) else root.UI:ShowTab("cooldowns") end
  end)
end)
