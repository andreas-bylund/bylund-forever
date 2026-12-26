local ADDON, root = ...
local ns = root.RS   -- modulens namnrymd (Modules\Module.lua); koden nedan kommer från RestedAlts
-- En rad i pop-upen (rotens UI\Away.lua) för en karaktär som är full eller snart full: klassikon, namn i klassfärg,
-- konto, nivå och hur länge den har varit full (eller när den blir det).
local W, L, Store = ns.W, ns.L, ns.Store
local UI_Ready = {}
ns.UI_Ready = UI_Ready

function UI_Ready.Fill(row, e)
  local now = ns.Now()
  row.icon:SetTexture(ns.UI_List.ClassIcon(e.char.class))
  row.title:SetText(ns.UI_List.ClassColor(e.char.class) .. e.char.name .. "|r  " .. (e.full and root.L.HOME_RESTED or root.L.AWAY_ALMOST))
  local when
  if e.full then
    when = L.POPUP_SINCE:format(W.Ago(math.min(e.est.fullAt > 0 and e.est.fullAt or now, now), now))
  else
    when = L.POPUP_IN:format(Store.FormatRemaining(e.remaining), ns.UI_List.Clock(e.est.fullAt))
  end
  row.sub:SetText(ns.AccountLabel(e.char.account) .. "  |  " .. L.POPUP_LINE:format(e.char.level or 0, when))
  if e.full then row:SetBadge(L.FULL, "good") else row:SetBadge(L.POPUP_SOON, "warn") end
end
