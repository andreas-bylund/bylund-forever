local ADDON, root = ...
local ns = root.RS   -- modulens namnrymd (Modules\Module.lua); koden nedan kommer från RestedAlts
-- Alerts: chattnotiserna när karaktärer slår i rested-taket, och vad pop-upen (rotens UI\Away.lua) ska visa av dem.
--   Chatt: vid inloggning en rad med alla som är fulla; medan du spelar en rad per karaktär som blir full.
--   Pop-up: de som är fulla, eller inom settings.warnHours timmar från taket. "Sett" sparas per karaktär som "snart"
--   eller "full", så den kommer igen först när karaktären går från "snart" till "full", eller har spelats ner under
--   gränsen och närmar sig taket på nytt.
--   Den inloggade karaktären räknas aldrig: den ser du redan.
local L, Store = ns.L, ns.Store
local Alerts = {}
ns.Alerts = Alerts

Alerts.WARN_CHOICES = { 0, 12, 24, 48 }       -- timmar före taket

-- Märke för "sett": full eller snart full. Inte bildens tid: den flyttas vid varje läsning av en karaktär som är
-- inloggad på ett annat konto, och då såg en stängd pop-up ny ut var 30:e sekund.
function Alerts.Mark(e) return e.full and "F" or "S" end

-- Fulla och snart fulla karaktärer (inte den inloggade, inte dolda), fulla först.
function Alerts.List(db, now, playerKey)
  local warn = (tonumber(db.settings.warnHours) or 0) * 3600
  local out = {}
  for _, e in ipairs(Store.Entries(db, now, { hidden = db.hidden, hideMaxed = true })) do
    if e.key ~= playerKey and (e.full or (e.est.perSec > 0 and e.remaining <= warn)) then out[#out + 1] = e end
  end
  return out   -- Store.Entries sorterar på tid till taket: fulla först
end

-- De som inte är stängda med samma märke.
function Alerts.Fresh(list, seen)
  local out = {}
  for _, e in ipairs(list) do
    if (seen or {})[e.key] ~= Alerts.Mark(e) then out[#out + 1] = e end
  end
  return out
end

-- Markera listan som sedd.
function Alerts.Dismiss(db, list)
  db.popupSeen = db.popupSeen or {}
  for _, e in ipairs(list or {}) do db.popupSeen[e.key] = Alerts.Mark(e) end
end

-- Glöm "sett" för dem som inte längre är nära taket (spelade, dolda, borttagna): nästa gång är de nya igen.
-- all = listan med den inloggade karaktären medräknad, annars glömdes den varje gång du loggade in på den.
function Alerts.Prune(db, all)
  local near = {}
  for _, e in ipairs(all) do near[e.key] = true end
  for key in pairs(db.popupSeen or {}) do
    if not near[key] then db.popupSeen[key] = nil end
  end
end

-- Ljudet delas med pop-upen, så att en notis och ett fönster i samma kontroll låter en gång (UI\Away.lua).
local function sound()
  if ns.db.settings.sound then root.Away.Sound() end
end

local lastCheck
local function names(list)
  local t = {}
  for _, e in ipairs(list) do t[#t + 1] = e.char.name end
  return table.concat(t, ", ")
end

function Alerts.Check(isLogin)
  local db = ns.db
  if not db then return end
  local now = ns.Now()
  local me = ns.Scanner.PlayerKey()
  if isLogin then
    local full = {}
    for _, e in ipairs(Alerts.List(db, now, me)) do if e.full then full[#full + 1] = e end end
    if db.settings.alerts and #full > 0 then ns.Print(L.LOGIN_FULL:format(names(full))) end
  elseif lastCheck then
    local any = false
    for _, e in ipairs(Store.BecameFull(db, lastCheck, now, { hidden = db.hidden })) do
      if e.key ~= me and db.settings.alerts then
        ns.Print(L.FULL_NOW:format(e.char.name, Store.Percent(e.est.capShare)))
        any = true
      end
    end
    if any then sound() end
  end
  lastCheck = now
end
