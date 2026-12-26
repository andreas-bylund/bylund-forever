local ADDON, root = ...
local ns = root.CD   -- modulens namnrymd (Modules\Module.lua); koden nedan kommer från CraftCooldowns
-- Alerts: chattnotiserna när cooldowns är klara, och vad pop-upen (rotens UI\Away.lua) ska visa av dem.
--   Chatt: vid inloggning en rad med allt som är klart; medan du spelar en rad per cooldown som blir klar.
--   Pop-up: "sett" sparas per cooldown med dess expiresAt, så nästa gång den används och blir klar kommer den igen.
local L, Store = ns.L, ns.Store
local Alerts = {}
ns.Alerts = Alerts

Alerts.SCOPES = { "all", "account", "character" }

function Alerts.Id(e) return e.key .. "|" .. e.cdKey end

function Alerts.InScope(e, scope, accountId, playerKey)
  if scope == "character" then return e.key == playerKey end
  if scope == "account" then return e.char.account == accountId end
  return true
end

-- Klara cooldowns inom vald omfattning, den här karaktärens först.
function Alerts.ReadyList(db, defs, now, playerKey)
  local s = db.settings
  local out = {}
  for _, e in ipairs(Store.Entries(db, defs, now, { readyOnly = true, showShort = s.showShort, hidden = db.hidden })) do
    if Alerts.InScope(e, s.popupScope, db.account.id, playerKey) then out[#out + 1] = e end
  end
  table.sort(out, function(a, b)
    local am, bm = a.key == playerKey, b.key == playerKey
    if am ~= bm then return am end
    local aa, ba = a.char.account == db.account.id, b.char.account == db.account.id
    if aa ~= ba then return aa end
    if a.char.name ~= b.char.name then return a.char.name < b.char.name end
    return a.cdKey < b.cdKey
  end)
  return out
end

-- De som inte är stängda med samma expiresAt.
function Alerts.Fresh(list, seen)
  local out = {}
  for _, e in ipairs(list) do
    if (seen or {})[Alerts.Id(e)] ~= e.expiresAt then out[#out + 1] = e end
  end
  return out
end

-- Markera listan som sedd.
function Alerts.Dismiss(db, list)
  db.popupSeen = db.popupSeen or {}
  for _, e in ipairs(list or {}) do db.popupSeen[Alerts.Id(e)] = e.expiresAt end
end

-- Glöm "sett" för det som inte längre är klart (använt, borttaget). Räknas på allt som är klart, oavsett vald
-- omfattning, annars glömdes andra karaktärers cooldowns när pop-upen bara visar den inloggade.
function Alerts.Prune(db, defs, now)
  local ready = {}
  for _, e in ipairs(Store.Entries(db, defs, now, { readyOnly = true, showShort = true })) do ready[Alerts.Id(e)] = true end
  for id in pairs(db.popupSeen or {}) do
    if not ready[id] then db.popupSeen[id] = nil end
  end
end

-- Ljudet delas med pop-upen, så att en notis och ett fönster i samma kontroll låter en gång (UI\Away.lua).
local function sound()
  if ns.db.settings.sound then root.Away.Sound() end
end

local lastCheck
local function readyText(list)
  local t = {}
  for _, e in ipairs(list) do t[#t + 1] = ("%s (%s)"):format(e.char.name, e.def.name) end
  return table.concat(t, ", ")
end

function Alerts.Check(isLogin)
  local db = ns.db
  if not db then return end
  local now = ns.Now()
  if isLogin then
    local ready = Store.Entries(db, ns.COOLDOWNS, now, { readyOnly = true, showShort = db.settings.showShort, hidden = db.hidden })
    if db.settings.alerts and #ready > 0 then ns.Print(L.LOGIN_READY:format(readyText(ready))) end
  elseif lastCheck then
    local list = Store.BecameReady(db, ns.COOLDOWNS, lastCheck, now)
    local any = false
    for _, e in ipairs(list) do
      if not db.hidden[e.key] and db.settings.alerts then
        ns.Print(L.READY_NOW:format(e.char.name, e.def.name))
        any = true
      end
    end
    if any then sound() end
    if #list > 0 then ns:Fire("DataChanged") end
  end
  lastCheck = now
end
